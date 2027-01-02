/// The services of a test profile (`test-profiles: <name>: services:`):
/// containers started from an image, the services of a Docker Compose file
/// and processes, each started and waited for before the next, and removed
/// after the tests — also when the run is stopped. Containers are named per
/// run and labelled per project and profile, so a container a crashed run
/// left is removed by the next run of the same profile.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/d4rt.dart' show EvalContext, ScriptEngine;
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show
        ComposeService,
        ImageService,
        ProcessService,
        ServiceReadiness,
        TestService;

/// The label every container of a profile carries: `<project>.<profile>`.
const profileLabel = 'tom.testkit.profile';

/// How often readiness is checked.
const readyPollInterval = Duration(milliseconds: 500);

/// How long a stopped process service has to end after SIGTERM before it
/// is killed.
const processStopGrace = Duration(seconds: 5);

/// The output lines of a process service kept for its readiness and its
/// failure message.
const _keptLines = 2000;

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
    this.env = const {},
    String? runId,
    this.log,
  }) : runId = runId ?? _newRunId();

  /// The `docker` executable; null when the profile starts no image and no
  /// Compose file (processes need none).
  final String? docker;
  final String projectPath;

  /// The profile's `env:`: docker and its Compose files see it (an image
  /// override, `${SERVER_IMAGE:-...}`), as the processes do.
  final Map<String, String> env;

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
  final List<_RunningProcess> _processes = [];

  /// The running background process of each process service, by its index.
  final Map<int, _RunningProcess> _processOf = {};

  /// The label value of this profile's containers.
  String get labelValue => '$projectKey.$profile';

  /// The containers, Compose projects and processes started so far.
  List<String> get started => [
    ..._containers,
    for (final c in _composes) 'compose project ${c.project} (${c.file})',
    for (final r in _processes) 'process ${r.label} (pid ${r.process.pid})',
  ];

  /// The Compose project name of this profile: one per project and
  /// profile, so the next run takes down what a crashed one left.
  String get composeProject => _safe('tk-$projectKey-$profile');

  /// Removes what an earlier run of this profile left: containers with its
  /// label and its Compose projects.
  Future<void> removeLeftovers(List<TestService> services) async {
    if (docker == null) return;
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
        case ProcessService(background: false):
          await _runProcess(service, environment);
          continue;
        case ProcessService():
          await _startProcess(service, i, environment);
      }
      await _waitReady(service, i, environment);
    }
  }

  /// Stops every started process (the last started first) and removes
  /// every started container and Compose project.
  Future<void> stop() async {
    for (final r in _processes.reversed) {
      await r.stop();
    }
    _processes.clear();
    _processOf.clear();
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
    for (final r in _processes) 'kill ${r.process.pid}  # ${r.label}',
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

  /// Starts [s] in the background; its output is kept for its readiness
  /// and for the message when it fails.
  Future<void> _startProcess(
    ProcessService s,
    int index,
    Map<String, String> environment,
  ) async {
    log?.call('starting ${s.label}');
    final running = await _launch(s, environment);
    _processes.add(running);
    _processOf[index] = running;
  }

  /// Runs [s] to completion (`background: false`), within its
  /// `ready.timeout`; a non-zero exit fails the profile.
  Future<void> _runProcess(
    ProcessService s,
    Map<String, String> environment,
  ) async {
    log?.call('running ${s.label}');
    final running = await _launch(s, environment);
    final watch = Stopwatch()..start();
    final code = await running.process.exitCode.timeout(
      s.ready.timeout,
      onTimeout: () async {
        await running.stop();
        return -1;
      },
    );
    await running.drained;
    if (code == 0) {
      log?.call('${s.label} done after ${_seconds(watch.elapsed)}');
      return;
    }
    throw ServiceException(
      s.label,
      code == -1
          ? 'did not finish within ${_seconds(s.ready.timeout)}'
          : 'exited with $code',
      logs: running.tail(20),
    );
  }

  Future<_RunningProcess> _launch(
    ProcessService s,
    Map<String, String> environment,
  ) async {
    final cwd = s.cwd == null
        ? projectPath
        : p.normalize(p.join(projectPath, s.cwd));
    if (!Directory(cwd).existsSync()) {
      throw ServiceException(s.label, 'its folder $cwd does not exist');
    }
    try {
      final process = await Process.start(
        s.command.first,
        s.command.skip(1).toList(),
        workingDirectory: cwd,
        // A `docker compose` step of a process (`compose run --rm <job>`)
        // joins the profile's Compose project, where its services run.
        environment: {
          'COMPOSE_PROJECT_NAME': composeProject,
          ...environment,
          ...s.env,
        },
        runInShell: Platform.isWindows,
      );
      return _RunningProcess(s.label, process);
    } on ProcessException catch (e) {
      throw ServiceException(s.label, 'did not start: ${e.message}');
    }
  }

  Future<void> _waitReady(
    TestService s,
    int index,
    Map<String, String> environment,
  ) async {
    final ready = s.ready;
    if (ready.http == null &&
        ready.eval == null &&
        ready.port == null &&
        ready.log == null) {
      return;
    }
    final label = switch (s) {
      ImageService() => s.label,
      ComposeService() => s.file,
      ProcessService() => s.label,
    };
    final process = _processOf[index];
    final watch = Stopwatch()..start();
    while (true) {
      if (await _isReady(ready, environment, process)) {
        log?.call('$label ready after ${_seconds(watch.elapsed)}');
        return;
      }
      final exited = process?.exitCode;
      if (exited != null) {
        throw ServiceException(
          label,
          'exited with $exited before it was ready',
          logs: process!.tail(20),
        );
      }
      if (watch.elapsed > ready.timeout) {
        throw ServiceException(
          label,
          'not ready within ${_seconds(ready.timeout)} (${_checks(ready)})',
          logs: process != null
              ? process.tail(20)
              : _containerOf[index] == null
              ? const []
              : await _logs(_containerOf[index]!),
        );
      }
      await Future<void>.delayed(readyPollInterval);
    }
  }

  static String _checks(ServiceReadiness ready) => [
    if (ready.http != null) 'http ${ready.http}',
    if (ready.port != null) 'port ${ready.port}',
    if (ready.log != null) 'log /${ready.log}/',
    if (ready.eval != null) 'eval ${ready.eval}',
  ].join(', ');

  Future<bool> _isReady(
    ServiceReadiness ready,
    Map<String, String> environment,
    _RunningProcess? process,
  ) async {
    if (ready.http != null && !await httpAnswers(ready.http!)) return false;
    if (ready.port != null && !await portAccepts(ready.port!)) return false;
    if (ready.log != null &&
        !(process?.printed(RegExp(ready.log!)) ?? false)) {
      return false;
    }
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
    docker!,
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
      docker!,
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
    ...env,
    'PATH':
        '${p.dirname(docker!)}${Platform.isWindows ? ';' : ':'}'
        '${env['PATH'] ?? Platform.environment['PATH'] ?? ''}',
  };

  static String _newRunId() {
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.month)}${two(t.day)}${two(t.hour)}${two(t.minute)}'
        '${two(t.second)}-$pid';
  }
}

/// A started process service: its output lines kept, its exit watched.
class _RunningProcess {
  _RunningProcess(this.label, this.process) {
    void keep(String line) {
      _lines.add(line);
      if (_lines.length > _keptLines) _lines.removeAt(0);
    }

    final out = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(keep)
        .asFuture<void>();
    final err = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(keep)
        .asFuture<void>();
    drained = Future.wait([out, err]).then((_) {}, onError: (_) {});
    process.exitCode.then((c) => exitCode = c);
  }

  final String label;
  final Process process;
  final List<String> _lines = [];

  /// Completes when both output streams ended.
  late final Future<void> drained;

  /// Its exit code once it ended; null while it runs.
  int? exitCode;

  /// Whether a line it printed so far matches [pattern].
  bool printed(RegExp pattern) => _lines.any(pattern.hasMatch);

  /// Its last [n] output lines.
  List<String> tail(int n) =>
      _lines.length <= n ? [..._lines] : _lines.sublist(_lines.length - n);

  /// SIGTERM (to its children first, so a `dart run` wrapper's VM ends
  /// too), SIGKILL after [processStopGrace].
  Future<void> stop() async {
    if (exitCode != null) return;
    if (!Platform.isWindows) {
      await Process.run('pkill', ['-TERM', '-P', '${process.pid}']);
    }
    process.kill();
    final ended = await process.exitCode
        .then((_) => true)
        .timeout(processStopGrace, onTimeout: () => false);
    if (!ended) {
      if (!Platform.isWindows) {
        await Process.run('pkill', ['-KILL', '-P', '${process.pid}']);
      }
      process.kill(ProcessSignal.sigkill);
      await process.exitCode;
    }
    await drained;
  }
}

/// Whether a TCP connection to 127.0.0.1:[port] opens within a second.
Future<bool> portAccepts(int port) async {
  try {
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: const Duration(seconds: 1),
    );
    socket.destroy();
    return true;
  } on Object {
    return false;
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
