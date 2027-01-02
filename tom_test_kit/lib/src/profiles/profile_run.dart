/// One run of a test profile (`testkit :test --profile <name>`): whether it
/// can run here (its tokens, its `when:` callback, Docker for its images
/// and Compose files), its `write:` files written and removed, its services
/// started and removed, and its tests (or those of `tests-in:`) run with its
/// environment, tags, PATH and time zones.
library;

import 'dart:async';
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:glob/list_local_fs.dart';
import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/d4rt.dart' show EvalContext, ScriptEngine;
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show ConfigProblem, TestProfile, testProfilesKey;
import 'package:tom_build_base/tom_build_base.dart' show TomBuildConfig;
import 'package:yaml/yaml.dart';

import '../model/test_entry.dart';
import '../model/test_run.dart';
import '../model/test_run_results.dart';
import '../parser/test_description_parser.dart';
import '../runner/project_test_runner.dart';
import '../families/profile_families.dart';
import 'docker_host.dart';
import 'profile_services.dart';

/// The test profiles of the project in [projectPath] and the problems of
/// its `test-profiles:` section.
({Map<String, TestProfile> profiles, List<ConfigProblem> problems})
readTestProfiles(String projectPath) {
  final file = File(p.join(projectPath, TomBuildConfig.projectFilename));
  final problems = <ConfigProblem>[];
  if (!file.existsSync()) return (profiles: const {}, problems: problems);
  Object? doc;
  try {
    doc = loadYaml(file.readAsStringSync());
  } on YamlException catch (e) {
    problems.add(ConfigProblem(file.path, '', e.message));
    return (profiles: const {}, problems: problems);
  }
  final profiles = TestProfile.read(
    doc is Map ? doc[testProfilesKey] : null,
    file: file.path,
    problems: problems,
  );
  return (profiles: profiles, problems: problems);
}

/// Why a profile does not run here: a named skip, counted apart from pass
/// and fail.
class ProfileSkip {
  const ProfileSkip(this.profile, this.reason);

  final String profile;
  final String reason;

  @override
  String toString() => 'profile $profile skipped: $reason';
}

/// A run of [profile] in [projectPath].
class ProfileRun {
  ProfileRun({
    required this.profile,
    required this.projectPath,
    required this.projectKey,
    this.keepServices = false,
    this.verbose = false,
    this.drive = const [],
    this.runId,
    Map<String, String>? environment,
    Future<DockerHost> Function()? docker,
  }) : environment = environment ?? Platform.environment,
       _docker = docker ?? DockerHost.probe;

  final TestProfile profile;
  final String projectPath;

  /// The project's key in container names (its id, lower case).
  final String projectKey;

  /// `--services-keep`: leave the services up after the run, for debugging.
  final bool keepServices;
  final bool verbose;

  /// `--drive`: narrows a companion-app profile to the driven files these
  /// name (a path relative to the project, a file name, or a glob of
  /// either); empty: every file of the profile.
  final List<String> drive;

  /// `--run-id`: the id of a companion-app run instead of its `run-id:`, so
  /// two runs (one per twin) share one log folder name.
  final String? runId;

  /// The process's environment the profile adds to.
  final Map<String, String> environment;
  final Future<DockerHost> Function() _docker;

  /// Why the profile cannot run here, or null when it can: a token it needs
  /// is not set, its `when:` callback answers false, or it needs Docker (an
  /// image, a Compose file, a platform) and this host has none. A `when:` that cannot be evaluated throws its
  /// `ScriptException`.
  Future<ProfileSkip?> skip() async {
    for (final token in profile.needsToken) {
      if ((environment[token] ?? '').isEmpty) {
        return ProfileSkip(profile.name, 'needs the token $token (not set)');
      }
    }
    final when = profile.when;
    if (when != null &&
        !await ScriptEngine.instance.condition(
          when,
          EvalContext(folder: p.absolute(projectPath), env: environment),
        )) {
      return ProfileSkip(profile.name, 'when: $when is false');
    }
    if (profile.needsDocker) {
      final docker = await _docker();
      if (docker.unavailable != null) {
        return ProfileSkip(profile.name, docker.unavailable!);
      }
    }
    return null;
  }

  /// Starts the services, runs [runner] once (once per zone with `zones:`)
  /// with the profile's environment, tags and PATH, and removes the
  /// services; null when a service did not start or become ready, or the
  /// runner could not run (the reason is on stderr).
  Future<TestRunResults?> run(
    ProjectTestRunner runner, {
    List<String> testArgs = const [],
    String? pubCachePath,
    String? coveragePath,
  }) async {
    final env = {...profile.env};
    Directory? narrowed;
    if (!profile.path.isEmpty) {
      final path = _path();
      narrowed = path.folder;
      env['PATH'] = path.value;
    }
    // A profile with a family (memcheck, companion app, platform) runs it
    // instead of the project's tests.
    final family = profile.runsFamily
        ? profileFamilyRunner(
            profile,
            projectKey: projectKey,
            docker: profile.platform == null
                ? 'docker'
                : (await _docker()).command ?? 'docker',
            drive: drive,
            runId: runId,
          )
        : null;
    if (profile.companionApp == null && (drive.isNotEmpty || runId != null)) {
      print(
        '  [${profile.name}] --drive and --run-id narrow a companion-app '
        'profile; this one runs as it is',
      );
    }
    final effective = family ?? runner;
    final testsPath = profile.testsIn == null
        ? projectPath
        : p.normalize(p.join(projectPath, profile.testsIn));
    if (!Directory(testsPath).existsSync()) {
      stderr.writeln(
        '[$projectPath] profile ${profile.name}: tests-in '
        '${profile.testsIn} is no folder',
      );
      return null;
    }
    ProfileServices? services;
    final written = <File>[];
    final signals = <StreamSubscription<ProcessSignal>>[];
    try {
      if (!_writeFiles(written)) return null;
      if (profile.services.isNotEmpty) {
        services = ProfileServices(
          docker: profile.needsDocker ? (await _docker()).command! : null,
          projectPath: p.absolute(projectPath),
          projectKey: projectKey,
          profile: profile.name,
          env: env,
          log: (m) => print('  [${profile.name}] $m'),
        );
        await services.removeLeftovers(profile.services);
        signals.addAll(_removeOnStop(services));
        try {
          await services.start(
            profile.services,
            environment: {...environment, ...env},
          );
        } on ServiceException catch (e) {
          stderr.writeln('[$projectPath] profile ${profile.name}: $e');
          return null;
        }
      }
      final List<String> args;
      if (family != null) {
        args = testArgs;
      } else {
        final files = _fileArgs(runner, testsPath);
        if (files == null) return null;
        args = [
          ...testArgs,
          ..._tagArgs(runner),
          ..._concurrencyArgs(runner),
          ...files,
        ];
      }
      final zones = profile.zones.isEmpty ? [null] : profile.zones;
      final runs = <(String?, TestRunResults)>[];
      for (final zone in zones) {
        if (zone != null) print('  [${profile.name}] time zone $zone');
        final results = await effective.run(
          projectPath: family != null ? projectPath : testsPath,
          testArgs: args,
          verbose: verbose,
          pubCachePath: pubCachePath,
          coveragePath: zone == zones.first ? coveragePath : null,
          environment: {...env, 'TZ': ?zone},
        );
        if (results == null) return null;
        runs.add((zone, results));
      }
      final merged = profile.zones.isEmpty
          ? runs.single.$2
          : mergeZoneResults(runs.map((r) => (r.$1!, r.$2)).toList());
      return profile.allSkippedFails ? failWhenAllSkipped(merged) : merged;
    } finally {
      for (final s in signals) {
        await s.cancel();
      }
      if (services != null) {
        if (keepServices) {
          print(
            '  [${profile.name}] --services-keep: the services stay up; '
            'remove them with:',
          );
          for (final c in services.removeCommands()) {
            print('    $c');
          }
        } else {
          await services.stop();
        }
      }
      for (final f in written.reversed) {
        if (f.existsSync()) f.deleteSync();
      }
      if (narrowed != null && narrowed.existsSync()) {
        narrowed.deleteSync(recursive: true);
      }
    }
  }

  /// Writes the profile's `write:` files into the project, adding each to
  /// [written] (removed after the run); false when one already exists (it
  /// is never overwritten: the reason is on stderr).
  bool _writeFiles(List<File> written) {
    for (final entry in profile.write.entries) {
      final file = File(p.join(projectPath, entry.key));
      if (file.existsSync()) {
        stderr.writeln(
          '[$projectPath] profile ${profile.name}: ${entry.key} exists; the '
          'profile writes it for the run and removes it after, so it is not '
          'overwritten — remove it, or take it out of `write:`',
        );
        return false;
      }
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(entry.value);
      written.add(file);
      print('  [${profile.name}] wrote ${entry.key}');
    }
    return true;
  }

  /// `--tags` / `--exclude-tags` for a runner that is `dart test` /
  /// `flutter test`; other runners have no tags, which is said once.
  List<String> _tagArgs(ProjectTestRunner runner) {
    if (profile.tags.isEmpty && profile.excludeTags.isEmpty) return const [];
    if (!_isDart(runner)) {
      print(
        '  [${profile.name}] tags apply to dart test / flutter test only; '
        '${runner.label} runs every test',
      );
      return const [];
    }
    return [
      if (profile.tags.isNotEmpty) ...['--tags', profile.tags.join(',')],
      if (profile.excludeTags.isNotEmpty) ...[
        '--exclude-tags',
        profile.excludeTags.join(','),
      ],
    ];
  }

  /// The test files of `files:` (each glob expanded in [testsPath], the
  /// project or its `tests-in:` folder; sorted, relative paths) for a
  /// runner that is `dart test` / `flutter test`; null when a glob matches
  /// no file (the run fails, naming it), empty without `files:`. Other
  /// runners take no files, which is said once.
  List<String>? _fileArgs(ProjectTestRunner runner, String testsPath) {
    if (profile.files.isEmpty) return const [];
    if (!_isDart(runner)) {
      print(
        '  [${profile.name}] files apply to dart test / flutter test only; '
        '${runner.label} runs every test',
      );
      return const [];
    }
    final files = <String>{};
    final unmatched = <String>[];
    for (final pattern in profile.files) {
      final matched = [
        for (final f in Glob(
          pattern,
          context: p.posix,
        ).listSync(root: testsPath))
          if (f is File) p.relative(f.path, from: testsPath),
      ];
      if (matched.isEmpty) unmatched.add(pattern);
      files.addAll(matched);
    }
    if (unmatched.isNotEmpty) {
      stderr.writeln(
        '[$projectPath] profile ${profile.name}: no test file matches '
        '${unmatched.join(', ')}',
      );
      return null;
    }
    return files.toList()..sort();
  }

  /// `--concurrency` for a runner that is `dart test` / `flutter test`.
  List<String> _concurrencyArgs(ProjectTestRunner runner) {
    final n = profile.concurrency;
    if (n == null || !_isDart(runner)) return const [];
    return ['--concurrency=$n'];
  }

  bool _isDart(ProjectTestRunner runner) =>
      runner is DartRunner ||
      (runner is CompositeRunner && runner.primary is DartRunner);

  /// The PATH of `path:`: its `prepend:` folders, then — with `exclude:` — a
  /// folder linking every executable of the PATH whose name no exclude glob
  /// matches, else the PATH itself.
  ({String value, Directory? folder}) _path() {
    final sep = Platform.isWindows ? ';' : ':';
    final original = environment['PATH'] ?? '';
    final prepend = [
      for (final d in profile.path.prepend)
        p.normalize(p.isAbsolute(d) ? d : p.join(p.absolute(projectPath), d)),
    ];
    if (profile.path.exclude.isEmpty) {
      return (value: [...prepend, original].join(sep), folder: null);
    }
    final excluded = [for (final g in profile.path.exclude) Glob(g)];
    final folder = Directory.systemTemp.createTempSync('testkit_path_');
    for (final dir in original.split(sep)) {
      if (dir.isEmpty || !Directory(dir).existsSync()) continue;
      for (final entity in Directory(dir).listSync(followLinks: false)) {
        final name = p.basename(entity.path);
        if (excluded.any((g) => g.matches(name))) continue;
        final link = Link(p.join(folder.path, name));
        // The first of a name on the PATH wins, as the shell finds it.
        if (link.existsSync() || File(link.path).existsSync()) continue;
        try {
          link.createSync(entity.path);
        } on FileSystemException {
          // A name that cannot be linked is not reachable; nothing to do.
        }
      }
    }
    return (value: [...prepend, folder.path].join(sep), folder: folder);
  }

  /// Removes the services when the process is stopped (Ctrl-C, SIGTERM),
  /// then exits as the signal asks.
  List<StreamSubscription<ProcessSignal>> _removeOnStop(
    ProfileServices services,
  ) {
    if (Platform.isWindows) {
      return [
        ProcessSignal.sigint.watch().listen((_) async {
          await services.stop();
          exit(130);
        }),
      ];
    }
    return [
      for (final (signal, code) in [
        (ProcessSignal.sigint, 130),
        (ProcessSignal.sigterm, 143),
      ])
        signal.watch().listen((_) async {
          stderr.writeln('  [${profile.name}] stopped: removing the services');
          await services.stop();
          exit(code);
        }),
    ];
  }
}

/// The runs of a time-zone matrix as one run: every test recorded per zone
/// (`<zone> > <test>`), the counts summed, the first failing exit code.
TestRunResults mergeZoneResults(List<(String, TestRunResults)> runs) {
  final run = TestRun(
    timestamp: runs.first.$2.run.timestamp,
    coverage: runs.first.$2.run.coverage,
  );
  final entries = <TestEntry>[];
  for (final (zone, r) in runs) {
    for (final e in r.entries) {
      final result = r.run.results[e.fullDescription];
      if (result == null) continue;
      final key = '$zone > ${e.fullDescription}';
      entries.add(
        TestDescriptionParser.parse(
          key,
          suite: e.suite,
          groups: [
            zone,
            if (e.groups?.isNotEmpty ?? false) e.groups,
          ].join(' > '),
        ),
      );
      run.setResult(key, result);
    }
  }
  final values = run.results.values;
  final passed = values.where((x) => x == TestResult.ok).length;
  final failed = values.where((x) => x == TestResult.fail).length;
  final skipped = values.where((x) => x == TestResult.skip).length;
  return TestRunResults(
    entries: entries,
    run: run,
    totalTests: passed + failed + skipped,
    passedTests: passed,
    failedTests: failed,
    skippedTests: skipped,
    rawOutput: [
      for (final (zone, r) in runs) ...['=== TZ=$zone', ...r.rawOutput],
    ],
    rawOutputName: lastTestRunTextName,
    loadFailures: [for (final (_, r) in runs) ...r.loadFailures],
    exitCode: runs
        .map((r) => r.$2.exitCode)
        .firstWhere((c) => c != 0, orElse: () => 0),
    diagnostic: [
      for (final (zone, r) in runs)
        if (r.diagnostic != null) 'TZ=$zone:\n${r.diagnostic}',
    ].join('\n').nullIfEmpty,
  );
}

/// The name of the failing result `all-skipped: fail` adds.
const allSkippedTest = 'every test of the profile skipped';

/// The name of the failing result `all-skipped: fail` adds for a test file
/// whose every test skipped while others ran.
String allSkippedInSuite(String suite) => 'every test of $suite skipped';

/// [results] with a failing result added when every test of it skipped
/// (`all-skipped: fail`: the services never answered), else one per test
/// file (suite) whose every test skipped: a live suite that could not reach
/// its services, though the others ran.
TestRunResults failWhenAllSkipped(TestRunResults results) {
  if (results.totalTests == 0) return results;
  final failing = results.skippedTests == results.totalTests
      ? [allSkippedTest]
      : [
          for (final suite in _suitesAllSkipped(results))
            allSkippedInSuite(suite),
        ];
  if (failing.isEmpty) return results;
  final entries = [
    for (final name in failing)
      TestDescriptionParser.parse(name, suite: 'buildkit.yaml'),
  ];
  for (final name in failing) {
    results.run.setResult(name, TestResult.fail);
  }
  return TestRunResults(
    entries: [...results.entries, ...entries],
    run: results.run,
    totalTests: results.totalTests + failing.length,
    passedTests: results.passedTests,
    failedTests: results.failedTests + failing.length,
    skippedTests: results.skippedTests,
    rawOutput: results.rawOutput,
    rawOutputName: results.rawOutputName,
    loadFailures: results.loadFailures,
    exitCode: results.exitCode,
    diagnostic: results.diagnostic,
  );
}

/// The suites of [results] (sorted) that have tests, every one skipped.
List<String> _suitesAllSkipped(TestRunResults results) {
  final bySuite = <String, List<TestResult>>{};
  for (final e in results.entries) {
    final suite = e.suite;
    final result = results.run.results[e.fullDescription];
    if (suite == null || suite.isEmpty || result == null) continue;
    (bySuite[suite] ??= []).add(result);
  }
  return [
    for (final e in bySuite.entries)
      if (e.value.every((r) => r == TestResult.skip)) e.key,
  ]..sort();
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}
