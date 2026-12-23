/// The services of a test profile (`test-profiles: <name>: services:`):
/// containers started from an image or the services of a Docker Compose
/// file, waited for, and removed after the tests — also when the run is
/// stopped. Containers are named per run and labelled per project and
/// profile, so a container a crashed run left is removed by the next run of
/// the same profile.
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/d4rt.dart' show EvalContext, ScriptEngine;
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show ComposeService, ImageService, ServiceReadiness, TestService;

/// The label every container of a profile carries: `<project>.<profile>`.
const profileLabel = 'tom.testkit.profile';

/// How often readiness is checked.
const readyPollInterval = Duration(milliseconds: 500);

/// A service that did not start or did not become ready: what failed and
/// the service's last log lines.
class ServiceException implements Exception {
  ServiceException(this.service, this.message, {this.logs = const []});

  final String service;
  final String message;
  final List<String> logs;

  @override
  String toString() => [
    '$service: $message',
    if (logs.isNotEmpty) ...[
      '  its last output:',
      for (final l in logs) '    $l',
    ],
  ].join('\n');
}

/// The started services of one profile run.
class ProfileServices {
  ProfileServices({
    required this.docker,
    required this.projectPath,
    required this.projectKey,
    required this.profile,
    String? runId,
    this.log,
  }) : runId = runId ?? _newRunId();

  /// The `docker` executable.
  final String docker;
  final String projectPath;

  /// The project's key in names and labels (its id, lower case).
  final String projectKey;
  final String profile;

  /// This run's part of the container names.
  final String runId;

  /// Progress messages; null: silent.
  final void Function(String message)? log;

  final List<String> _containers = [];

  /// The container of each image service, by its index in the profile.
  final Map<int, String> _containerOf = {};
  final List<({String file, String project})> _composes = [];

  /// The label value of this profile's containers.
  String get labelValue => '$projectKey.$profile';

  /// The containers and Compose projects started so far.
  List<String> get started => [
    ..._containers,
    for (final c in _composes) 'compose project ${c.project} (${c.file})',
  ];

  /// The Compose project name of this profile: one per project and
  /// profile, so the next run takes down what a crashed one left.
  String get composeProject => _safe('tk-$projectKey-$profile');

  /// Removes what an earlier run of this profile left: containers with its
  /// label and its Compose projects.
  Future<void> removeLeftovers(List<TestService> services) async {
    final left = await _docker([
      'ps',
      '-aq',
      '--filter',
      'label=$profileLabel=$labelValue',
    ]);
    final ids = '${left.stdout}'
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (ids.isNotEmpty) {
      log?.call('removing ${ids.length} container(s) an earlier run left');
      await _docker(['rm', '-fv', ...ids]);
    }
    for (final s in services.whereType<ComposeService>()) {
      await _docker([
        'compose',
        '-p',
        composeProject,
        '-f',
        _composeFile(s),
        'down',
        '-v',
        '--remove-orphans',
      ]);
    }
  }

  /// Starts [services] in order, each waited for before the next; throws
  /// [ServiceException] when one does not start or become ready (what was
  /// started stays registered for [stop]).
  Future<void> start(
    List<TestService> services, {
    required Map<String, String> environment,
  }) async {
    for (final (i, service) in services.indexed) {
      switch (service) {
        case ImageService():
          await _startImage(service, i);
        case ComposeService():
          await _startCompose(service);
      }
    }
    for (final (i, service) in services.indexed) {
      await _waitReady(service, i, environment);
    }
  }

  /// Removes every started container and Compose project.
  Future<void> stop() async {
    if (_containers.isNotEmpty) {
      await _docker(['rm', '-fv', ..._containers]);
    }
    for (final c in _composes) {
      await _docker([
        'compose',
        '-p',
        c.project,
        '-f',
        c.file,
        'down',
        '-v',
        '--remove-orphans',
      ]);
    }
    _containers.clear();
    _containerOf.clear();
    _composes.clear();
  }

  /// The commands that remove the started services (for `--services-keep`).
  List<String> removeCommands() => [
    if (_containers.isNotEmpty) 'docker rm -fv ${_containers.join(' ')}',
    for (final c in _composes)
      'docker compose -p ${c.project} -f ${c.file} down -v',
  ];

  Future<void> _startImage(ImageService s, int index) async {
    final name = _safe('tk-$projectKey-$profile-${s.label}-$index-$runId');
    log?.call('starting ${s.label} (${s.image}) as $name');
    final result = await _docker([
      'run',
      '-d',
      '--name',
      name,
      '--label',
      '$profileLabel=$labelValue',
      for (final e in s.ports.entries) ...[
        '-p',
        '127.0.0.1:${e.value}:${e.key}',
      ],
      for (final e in s.env.entries) ...['-e', '${e.key}=${e.value}'],
      s.image,
      ...s.args,
    ]);
    if (result.exitCode != 0) {
      throw ServiceException(
        s.label,
        'docker run failed (exit ${result.exitCode}): ${_lines(result.stderr).join(' ')}',
      );
    }
    _containers.add(name);
    _containerOf[index] = name;
  }

  Future<void> _startCompose(ComposeService s) async {
    final file = _composeFile(s);
    if (!File(file).existsSync()) {
      throw ServiceException(s.file, 'the Compose file does not exist');
    }
    log?.call(
      'starting ${s.services.isEmpty ? 'the services' : s.services.join(', ')} '
      'of ${s.file} (compose project $composeProject)',
    );
    _composes.add((file: file, project: composeProject));
    // --wait: the services' health checks are their readiness; the
    // profile's timeout bounds it.
    final result = await _dockerWithin([
      'compose',
      '-p',
      composeProject,
      '-f',
      file,
      'up',
      '-d',
      '--wait',
      ...s.services,
    ], s.ready.timeout);
    if (result.exitCode != 0) {
      final logs = await _docker([
        'compose',
        '-p',
        composeProject,
        '-f',
        file,
        'logs',
        '--tail',
        '20',
      ]);
      throw ServiceException(
        s.file,
        result.exitCode == -1
            ? 'not healthy within ${_seconds(s.ready.timeout)}'
            : 'docker compose up failed (exit ${result.exitCode}): '
                  '${_lines(result.stderr).take(5).join(' ')}',
        logs: _lines(logs.stdout).toList(),
      );
    }
  }

  Future<void> _waitReady(
    TestService s,
    int index,
    Map<String, String> environment,
  ) async {
    final ready = s.ready;
    if (ready.http == null && ready.eval == null) return;
    final label = switch (s) {
      ImageService() => s.label,
      ComposeService() => s.file,
    };
    final watch = Stopwatch()..start();
    while (true) {
      if (await _isReady(ready, environment)) {
        log?.call('$label ready after ${_seconds(watch.elapsed)}');
        return;
      }
      if (watch.elapsed > ready.timeout) {
        throw ServiceException(
          label,
          'not ready within ${_seconds(ready.timeout)} '
          '(${ready.http != null ? 'http ${ready.http}' : 'eval ${ready.eval}'})',
          logs: _containerOf[index] == null
              ? const []
              : await _logs(_containerOf[index]!),
        );
      }
      await Future<void>.delayed(readyPollInterval);
    }
  }

  Future<bool> _isReady(
    ServiceReadiness ready,
    Map<String, String> environment,
  ) async {
    if (ready.http != null && !await httpAnswers(ready.http!)) return false;
    if (ready.eval != null) {
      return ScriptEngine.instance.condition(
        ready.eval!,
        EvalContext(folder: projectPath, env: environment),
      );
    }
    return true;
  }

  Future<List<String>> _logs(String container) async {
    final r = await _docker(['logs', '--tail', '20', container]);
    return [..._lines(r.stdout), ..._lines(r.stderr)];
  }

  String _composeFile(ComposeService s) =>
      p.normalize(p.join(p.absolute(projectPath), s.file));

  /// Runs docker with its own folder first on the PATH, so the Compose
  /// plugin and credential helpers beside it are found.
  Future<ProcessResult> _docker(List<String> args) => Process.run(
    docker,
    args,
    workingDirectory: projectPath,
    environment: _environment,
  );

  /// [_docker] with [args], stopped after [timeout]: then its exit code is
  /// -1.
  Future<ProcessResult> _dockerWithin(
    List<String> args,
    Duration timeout,
  ) async {
    final process = await Process.start(
      docker,
      args,
      workingDirectory: projectPath,
      environment: _environment,
    );
    final out = process.stdout.transform(systemEncoding.decoder).join();
    final err = process.stderr.transform(systemEncoding.decoder).join();
    final code = await process.exitCode.timeout(
      timeout,
      onTimeout: () {
        process.kill();
        return -1;
      },
    );
    return ProcessResult(process.pid, code, await out, await err);
  }

  Map<String, String> get _environment => {
    'PATH':
        '${p.dirname(docker)}${Platform.isWindows ? ';' : ':'}'
        '${Platform.environment['PATH'] ?? ''}',
  };

  static String _newRunId() {
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.month)}${two(t.day)}${two(t.hour)}${two(t.minute)}'
        '${two(t.second)}-$pid';
  }
}

/// Whether [url] answers with a 2xx status within 5 seconds.
Future<bool> httpAnswers(String url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final request = await client
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 5));
    final response = await request.close().timeout(const Duration(seconds: 5));
    await response.drain<void>();
    return response.statusCode >= 200 && response.statusCode < 300;
  } on Object {
    return false;
  } finally {
    client.close(force: true);
  }
}

String _safe(String name) =>
    name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_.-]'), '-');

String _seconds(Duration d) =>
    '${(d.inMilliseconds / 1000).toStringAsFixed(d.inSeconds < 10 ? 1 : 0)} s';

Iterable<String> _lines(Object? text) => '$text'
    .split('\n')
    .map((l) => l.trimRight())
    .where((l) => l.trim().isNotEmpty);
