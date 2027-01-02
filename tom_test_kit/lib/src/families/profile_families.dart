/// The families a test profile runs instead of the project's tests:
///
/// - `memcheck:` — per target the program and its sanitizer build (clean,
///   same output) and a leak checker;
/// - `companion-app:` — the app built and started, the stages before, the
///   test files driven one by one under an idle watchdog (each test
///   recorded), the stages after; a stage's `skip:` is a D4rt eval callback
///   on the process's one warm interpreter;
/// - `platform:` — the command (after its `setup:` commands) in a Linux
///   container, or on Windows under Wine, with the workspace and the run's
///   folder mounted; with `reporter: json` each test of its dart test JSON
///   report recorded.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:glob/list_local_fs.dart';
import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/d4rt.dart' show EvalContext, ScriptEngine;
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show
        CompanionApp,
        CompanionStage,
        MemcheckTarget,
        PlatformTarget,
        TestProfile;
import 'package:tom_build_base/tom_build_base_v2.dart'
    show findWorkspaceRootOrNull;

import '../model/test_run.dart';
import '../model/test_run_results.dart';
import '../parser/dart_test_parser.dart';
import '../runner/project_test_runner.dart'
    show FamilyRunner, mergeTesterResults;
import '../util/file_helpers.dart' show trackingDirName;
import 'family_support.dart';

/// The runner of [profile]'s family, or null when it runs none. [docker] is
/// the Docker command a platform profile uses.
FamilyRunner? profileFamilyRunner(
  TestProfile profile, {
  required String projectKey,
  String docker = 'docker',
  DateTime Function()? now,
  List<String> drive = const [],
  String? runId,
}) {
  if (profile.memcheck.isNotEmpty) {
    return FamilyRunner(
      'memcheck',
      (dir, env, verbose) => runMemcheck(dir, profile.memcheck, env: env),
    );
  }
  final app = profile.companionApp;
  if (app != null) {
    return FamilyRunner(
      'companion-app',
      (dir, env, verbose) => runCompanionApp(
        dir,
        profile.name,
        app,
        env: env,
        now: now ?? DateTime.now,
        drive: drive,
        runId: runId,
        allSkippedFails: profile.allSkippedFails,
      ),
    );
  }
  final platform = profile.platform;
  if (platform != null) {
    return FamilyRunner(
      'platform',
      (dir, env, verbose) => runPlatform(
        dir,
        profile.name,
        platform,
        projectKey: projectKey,
        docker: docker,
        env: env,
      ),
    );
  }
  return null;
}

void _report(String family, FamilyItem item) {
  final mark = switch (item.result) {
    TestResult.ok => 'PASS',
    TestResult.fail => 'FAIL',
    _ => 'SKIP',
  };
  print(
    '  [$family] $mark ${item.name}'
    '${item.reason == null ? '' : ' — ${item.reason}'}',
  );
}

// --------------------------------------------------------------- memcheck

/// The sanitizer options of the sanitizer run: the first error ends it,
/// leaks are the leak checker's.
const sanitizerEnvironment = {
  'UBSAN_OPTIONS': 'halt_on_error=1:print_stacktrace=1',
  'ASAN_OPTIONS': 'detect_leaks=0',
};

/// Each target of [targets]: `memcheck > <target> > sanitizers` (with a
/// sanitizer build) and `memcheck > <target> > leaks` (unless `leaks:
/// none`).
Future<TestRunResults> runMemcheck(
  String projectPath,
  Map<String, MemcheckTarget> targets, {
  Map<String, String> env = const {},
}) async {
  final items = <FamilyItem>[];
  void add(FamilyItem item) {
    _report('memcheck', item);
    items.add(item);
  }

  for (final e in targets.entries) {
    final t = e.value;
    final names = [
      if (t.sanitized != null) '${e.key} > sanitizers',
      if (t.leaks != 'none') '${e.key} > leaks',
    ];
    void all(TestResult r, String reason) {
      for (final n in names) {
        add(FamilyItem(n, r, reason: reason));
      }
    }

    final missing = missingPrograms(t.needs);
    if (missing.isNotEmpty) {
      all(TestResult.skip, '${missing.join(', ')} not on the PATH');
      continue;
    }
    final dir = p.normalize(p.join(projectPath, t.dir));
    if (!Directory(dir).existsSync()) {
      all(TestResult.fail, '${t.dir} does not exist');
      continue;
    }
    final transcript = StringBuffer();
    var built = true;
    for (final step in t.build) {
      final r = await runFamilyCommand(step, dir, env: env);
      transcript.write('\$ $step\n${r.stdout}${r.stderr}');
      if (!r.ok) {
        all(TestResult.fail, r.describe('`$step`'));
        built = false;
        break;
      }
    }
    if (!built) {
      writeFamilyLog(projectPath, 'memcheck_${e.key}.log', '$transcript');
      continue;
    }
    final program = _command(t.program, t.args);
    final plain = await runFamilyCommand(program, dir, env: env);
    transcript.write('\$ $program\n${plain.stdout}${plain.stderr}');
    if (!plain.ok) {
      all(TestResult.fail, plain.describe('the program'));
      writeFamilyLog(projectPath, 'memcheck_${e.key}.log', '$transcript');
      continue;
    }
    if (t.sanitized != null) {
      final sanitized = _command(t.sanitized!, t.args);
      final r = await runFamilyCommand(
        sanitized,
        dir,
        env: {...env, ...sanitizerEnvironment},
      );
      transcript.write('\$ $sanitized\n${r.stdout}${r.stderr}');
      add(
        !r.ok
            ? FamilyItem(
                '${e.key} > sanitizers',
                TestResult.fail,
                reason: r.describe('the sanitizer build'),
              )
            : r.stdout != plain.stdout
            ? FamilyItem(
                '${e.key} > sanitizers',
                TestResult.fail,
                reason: 'the sanitizer build printed different output',
              )
            : FamilyItem('${e.key} > sanitizers', TestResult.ok),
      );
    }
    if (t.leaks != 'none') {
      final item = await _leakCheck(e.key, t, dir, env, transcript);
      add(item);
    }
    writeFamilyLog(projectPath, 'memcheck_${e.key}.log', '$transcript');
  }
  return familyResults('memcheck', items);
}

/// The leak checker of [t] on its program: `leaks --atExit` (macOS),
/// valgrind, or LeakSanitizer through the sanitizer build (Linux).
Future<FamilyItem> _leakCheck(
  String target,
  MemcheckTarget t,
  String dir,
  Map<String, String> env,
  StringBuffer transcript,
) async {
  final name = '$target > leaks';
  bool on(String program) => missingPrograms([program]).isEmpty;
  var checker = t.leaks;
  if (checker == 'auto') {
    checker = Platform.isMacOS && on('leaks')
        ? 'leaks'
        : on('valgrind')
        ? 'valgrind'
        : Platform.isLinux && t.sanitized != null
        ? 'lsan'
        : '';
  }
  if (checker.isEmpty) {
    return FamilyItem(
      name,
      TestResult.skip,
      reason: 'no leak checker (leaks, valgrind or LeakSanitizer) on this host',
    );
  }
  if (checker == 'lsan' && t.sanitized == null) {
    return FamilyItem(
      name,
      TestResult.fail,
      reason: 'LeakSanitizer needs the sanitizer build (`sanitized:`)',
    );
  }
  if (checker != 'lsan' && !on(checker)) {
    return FamilyItem(
      name,
      TestResult.skip,
      reason: '$checker not on the PATH',
    );
  }
  final program = _command(t.program, t.args);
  final command = switch (checker) {
    'leaks' => 'leaks --atExit -- $program',
    'valgrind' =>
      'valgrind -q --leak-check=full '
          '--errors-for-leak-kinds=definite,indirect --error-exitcode=1 '
          '$program',
    _ => _command(t.sanitized!, t.args),
  };
  final r = await runFamilyCommand(
    command,
    dir,
    env: {...env, if (checker == 'lsan') 'ASAN_OPTIONS': 'detect_leaks=1'},
  );
  transcript.write('\$ $command\n${r.stdout}${r.stderr}');
  if (r.ok) return FamilyItem(name, TestResult.ok);
  return FamilyItem(name, TestResult.fail, reason: r.describe(checker));
}

/// [program] (relative to its folder: `./build/sample`) with [args].
String _command(String program, List<String> args) => [
  program.contains('/') || p.isAbsolute(program) ? program : './$program',
  ...args,
].join(' ');

// ---------------------------------------------------------- companion app

/// The companion-app run of [profile]: `companion-app > build`, `> start`
/// (when it starts the app), `> stage > <name>` per stage, and each test of
/// the driven files (a file that does not report is `> drive > <file>`).
/// [drive] narrows the driven files to those it names (`--drive`); [runId]
/// is the run's id instead of the app's `run-id:` (`--run-id`). Each driven
/// file is recorded in `drives.json` of the run's folder: its exit code,
/// whether a limit killed it, its duration and test counts. With
/// [allSkippedFails] (`all-skipped: fail`) a driven file whose every test
/// skipped fails as `> drive > <file>`: its services never answered, even
/// when the other files ran.
Future<TestRunResults?> runCompanionApp(
  String projectPath,
  String profile,
  CompanionApp app, {
  Map<String, String> env = const {},
  DateTime Function() now = DateTime.now,
  List<String> drive = const [],
  String? runId,
  bool allSkippedFails = false,
}) async {
  final t = now();
  final date =
      '${t.year}${_two(t.month)}${_two(t.day)}-${_two(t.hour)}${_two(t.minute)}';
  final id = runId ?? app.runId.replaceAll('{date}', date);
  final out = p.normalize(
    p.join(
      projectPath,
      fillFamilyPlaceholders(app.logs, {'profile': profile, 'id': id}),
    ),
  );
  Directory(out).createSync(recursive: true);
  final appDir = p.normalize(p.join(projectPath, app.app));
  final values = {'app': app.app, 'out': out, 'id': id};
  final items = <FamilyItem>[];
  void add(FamilyItem item) {
    _report('companion-app', item);
    items.add(item);
  }

  final drives = <(String, TestRunResults)>[];
  TestRunResults finish() =>
      mergeTesterResults(familyResults('companion-app', items), drives);

  if (!Directory(appDir).existsSync()) {
    add(
      FamilyItem('build', TestResult.fail, reason: '${app.app} does not exist'),
    );
    return finish();
  }
  for (final step in app.build) {
    final r = await runFamilyCommand(step, appDir, env: env);
    File(p.join(out, 'build.log')).writeAsStringSync(
      '\$ $step\n${r.stdout}${r.stderr}',
      mode: FileMode.append,
    );
    if (!r.ok) {
      add(FamilyItem('build', TestResult.fail, reason: r.describe('`$step`')));
      return finish();
    }
  }
  if (app.build.isNotEmpty) add(const FamilyItem('build', TestResult.ok));

  _Started? started;
  try {
    if (app.start != null) {
      started = await _start(app, appDir, env, out);
      add(started.item);
      if (started.item.result != TestResult.ok) return finish();
    }
    for (final stage in app.stages.where((s) => s.at == 'before')) {
      add(await _stage(stage, projectPath, env, values, out));
    }
    final all = <String>{
      for (final g in app.drive)
        for (final f in Glob(g, context: p.posix).listSync(root: projectPath))
          if (f is File) p.relative(f.path, from: projectPath),
    }.toList()..sort();
    final files = drive.isEmpty
        ? all
        : [
            for (final f in all)
              if (drive.any((d) => driveNames(d, f))) f,
          ];
    if (all.isEmpty) {
      add(
        FamilyItem(
          'drive',
          TestResult.fail,
          reason: 'no file matches ${app.drive.join(', ')}',
        ),
      );
    } else if (files.isEmpty) {
      add(
        FamilyItem(
          'drive',
          TestResult.fail,
          reason:
              'no driven file matches --drive ${drive.join(', ')} '
              '(the profile drives ${all.length})',
        ),
      );
    }
    final records = <Map<String, Object?>>[];
    for (final file in files) {
      final base = p.basenameWithoutExtension(file);
      final command = fillFamilyPlaceholders(app.driveCommand, {
        ...values,
        'file': file,
        'base': base,
      });
      final lines = <String>[];
      print('  [companion-app] drive $file');
      final started = DateTime.now();
      // Each driven file gets a temp folder of its own, removed when its
      // command ends, killed or not: `flutter test` leaves a flutter_tools
      // folder of some 600 MB in the temp folder per run, which filled a
      // disk in two days of corpus runs (d4rt ghissues44).
      final tmp = Directory.systemTemp.createTempSync('testkit_drive.');
      final CommandOutcome r;
      try {
        r = await runFamilyCommand(
          command,
          projectPath,
          env: {...env, ...tempFolderEnv(tmp.path)},
          idle: app.idleTimeout,
          timeout: app.timeout,
          onLine: lines.add,
        );
      } finally {
        try {
          tmp.deleteSync(recursive: true);
        } on FileSystemException {
          // Gone already, or held by a process the kill left behind: the
          // system's temp cleanup takes it.
        }
      }
      final seconds = DateTime.now().difference(started).inMilliseconds / 1000;
      final killedNote = switch (r.killed) {
        'idle' =>
          '\n== testkit: killed after ${app.idleTimeout.inSeconds}s without '
              'output ==\n',
        'timeout' =>
          '\n== testkit: killed after ${app.timeout.inSeconds}s in all ==\n',
        _ => '',
      };
      File(
        p.join(out, '$base.log.txt'),
      ).writeAsStringSync('${r.stdout}${r.stderr}$killedNote');
      final report = _reportLines(app, projectPath, {
        ...values,
        'file': file,
        'base': base,
      });
      final parsed = DartTestParser.parseJsonOutput(report ?? lines);
      if (parsed.totalTests > 0) drives.add((base, parsed));
      records.add({
        'file': file,
        'base': base,
        'exitCode': r.exitCode,
        'killed': r.killed,
        'seconds': seconds,
        'passed': parsed.passedTests,
        'skipped': parsed.skippedTests,
        'failed': parsed.failedTests,
      });
      File(p.join(out, drivesRecordName)).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(records),
      );
      if (r.killed != null || parsed.totalTests == 0 && !r.ok) {
        add(
          FamilyItem(
            'drive > $file',
            TestResult.fail,
            reason: r.killed == 'idle'
                ? 'killed after ${app.idleTimeout.inSeconds}s without output'
                : r.killed == 'timeout'
                ? 'killed after ${app.timeout.inSeconds}s'
                : r.describe('`$command`'),
          ),
        );
      } else if (parsed.totalTests == 0) {
        add(
          FamilyItem(
            'drive > $file',
            TestResult.fail,
            reason: 'it reported no test',
          ),
        );
      } else if (allSkippedFails &&
          parsed.skippedTests == parsed.totalTests) {
        add(
          FamilyItem(
            'drive > $file',
            TestResult.fail,
            reason:
                'every test of it skipped (all-skipped: fail): what it '
                'drives never answered',
          ),
        );
      }
    }
    for (final stage in app.stages.where((s) => s.at == 'after')) {
      add(await _stage(stage, projectPath, env, values, out));
    }
  } finally {
    await started?.stop();
  }
  return finish();
}

String _two(int n) => n.toString().padLeft(2, '0');

/// The environment that makes [folder] a command's temp folder: `TMPDIR`,
/// on Windows `TEMP` and `TMP`.
Map<String, String> tempFolderEnv(String folder) => Platform.isWindows
    ? {'TEMP': folder, 'TMP': folder}
    : {'TMPDIR': folder};

/// The lines of [app]'s `drive-report:` for one driven file ([values] fill
/// its words), relative to [projectPath]; empty when the command wrote none;
/// null when the app has no drive report (the command reports on stdout).
List<String>? _reportLines(
  CompanionApp app,
  String projectPath,
  Map<String, String> values,
) {
  final report = app.driveReport;
  if (report == null) return null;
  final file = File(
    p.normalize(p.join(projectPath, fillFamilyPlaceholders(report, values))),
  );
  return file.existsSync() ? file.readAsLinesSync() : const [];
}

/// The record of a companion-app run's driven files, in its log folder.
const drivesRecordName = 'drives.json';

/// Whether the `--drive` value [name] names the driven [file] (relative to
/// the project): the path itself, its file name, or a glob matching either.
bool driveNames(String name, String file) {
  if (name == file || name == p.basename(file)) return true;
  final glob = Glob(name, context: p.posix);
  return glob.matches(file) || glob.matches(p.basename(file));
}

/// A stage: skipped when its `skip:` callback answers true (evaluated on
/// the process's one D4rt interpreter), else its command run.
Future<FamilyItem> _stage(
  CompanionStage stage,
  String projectPath,
  Map<String, String> env,
  Map<String, String> values,
  String out,
) async {
  final name = 'stage > ${stage.name}';
  final skip = stage.skip;
  if (skip != null) {
    final bool skipped;
    try {
      skipped = await ScriptEngine.instance.condition(
        skip,
        EvalContext(
          folder: p.absolute(projectPath),
          env: {...Platform.environment, ...env},
        ),
      );
    } on Exception catch (e) {
      return FamilyItem(name, TestResult.fail, reason: 'skip: $e');
    }
    if (skipped) {
      return FamilyItem(name, TestResult.skip, reason: 'skip: $skip is true');
    }
  }
  final command = fillFamilyPlaceholders(stage.command, values);
  final r = await runFamilyCommand(command, projectPath, env: env);
  File(
    p.join(out, 'stage_${stage.name}.log'),
  ).writeAsStringSync('\$ $command\n${r.stdout}${r.stderr}');
  // What a stage says is for the person watching the run (a header naming
  // what the run measures, a summary): shown as the stage ends.
  final said = '${r.stdout}${r.stderr}'.trimRight();
  if (said.isNotEmpty) {
    print('  [companion-app] stage ${stage.name}:');
    for (final line in said.split('\n')) {
      print('    $line');
    }
  }
  return r.ok
      ? FamilyItem(name, TestResult.ok)
      : FamilyItem(name, TestResult.fail, reason: r.describe('`$command`'));
}

/// A started app: its result item and how to stop it.
class _Started {
  _Started(this.item, this.stop);

  final FamilyItem item;
  final Future<void> Function() stop;
}

Future<_Started> _start(
  CompanionApp app,
  String appDir,
  Map<String, String> env,
  String out,
) async {
  final Process process;
  try {
    process = await Process.start(
      Platform.isWindows ? 'cmd' : 'sh',
      Platform.isWindows ? ['/c', app.start!] : ['-c', app.start!],
      workingDirectory: appDir,
      environment: env.isEmpty ? null : env,
    );
  } on ProcessException catch (e) {
    return _Started(
      FamilyItem('start', TestResult.fail, reason: e.message),
      () async {},
    );
  }
  final log = File(p.join(out, 'app.log')).openWrite();
  final ready = Completer<bool>();
  final pattern = app.ready == null ? null : RegExp(app.ready!);
  void line(String l) {
    log.writeln(l);
    if (pattern != null && !ready.isCompleted && pattern.hasMatch(l)) {
      ready.complete(true);
    }
  }

  final subs = [
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(line),
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(line),
  ];
  unawaited(
    process.exitCode.then((_) {
      if (!ready.isCompleted) ready.complete(false);
    }),
  );
  Future<void> stop() async {
    if (Platform.isWindows) {
      Process.runSync('taskkill', ['/T', '/F', '/PID', '${process.pid}']);
    } else {
      Process.runSync('pkill', ['-TERM', '-P', '${process.pid}']);
      process.kill();
    }
    await process.exitCode.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
    for (final s in subs) {
      await s.cancel();
    }
    await log.close();
  }

  if (pattern == null) {
    return _Started(const FamilyItem('start', TestResult.ok), stop);
  }
  final isReady = await ready.future.timeout(
    app.readyTimeout,
    onTimeout: () => false,
  );
  return _Started(
    isReady
        ? const FamilyItem('start', TestResult.ok)
        : FamilyItem(
            'start',
            TestResult.fail,
            reason:
                'the app did not print /${app.ready}/ within '
                '${app.readyTimeout.inSeconds}s',
          ),
    stop,
  );
}

// --------------------------------------------------------------- platform

/// The platform run of [profile]: `platform > <profile>`, passed when the
/// command in the container exits 0; its output in the run's folder
/// (`testlog/families/platform_<profile>/`).
Future<TestRunResults> runPlatform(
  String projectPath,
  String profile,
  PlatformTarget target, {
  required String projectKey,
  String docker = 'docker',
  Map<String, String> env = const {},
  String? Function() flutterVersion = hostFlutterVersion,
}) async {
  final out = p.normalize(
    p.absolute(
      p.join(
        projectPath,
        trackingDirName,
        familyLogDirName,
        'platform_$profile',
      ),
    ),
  );
  Directory(out).createSync(recursive: true);
  final project = p.normalize(p.absolute(projectPath));
  final root = findWorkspaceRootOrNull(project) ?? project;
  final values = {'out': out, 'dart-version': _dartVersion()};
  FamilyItem result(TestResult r, [String? reason]) {
    final item = FamilyItem(profile, r, reason: reason);
    _report('platform', item);
    return item;
  }

  // `{flutter-version}` is read only when the profile uses it: a Dart-only
  // profile runs on a host without Flutter.
  const flutterPlaceholder = '{flutter-version}';
  if ([
    ...target.prepare,
    ...target.buildArgs.values,
  ].any((v) => v.contains(flutterPlaceholder))) {
    final version = flutterVersion();
    if (version == null || version.isEmpty) {
      return familyResults('platform', [
        result(
          TestResult.skip,
          'the profile uses $flutterPlaceholder, but no flutter is on the '
          'PATH',
        ),
      ]);
    }
    values['flutter-version'] = version;
  }

  final transcript = StringBuffer();
  void keep() =>
      File(p.join(out, '$profile.log')).writeAsStringSync('$transcript');
  for (final step in target.prepare) {
    final command = fillFamilyPlaceholders(step, values);
    final r = await runFamilyCommand(command, project, env: env);
    transcript.write('\$ $command\n${r.stdout}${r.stderr}');
    if (!r.ok) {
      keep();
      return familyResults('platform', [
        result(TestResult.fail, r.describe('`$command`')),
      ]);
    }
  }
  // With a closure the container gets copies, never a mount: on Docker for
  // Mac a read through a bind mount costs a round trip per file.
  final closure = target.closure
      ? closureArchive(root, [
          for (final x in pathClosure(root, [project])) p.join(root, x),
        ])
      : null;
  if (closure != null) {
    File(p.join(out, 'closure.txt'))
        .writeAsStringSync('${closure.folders.join('\n')}\n');
  }
  final amd64 = target.os == 'windows'
      ? const ['--platform', 'linux/amd64']
      : const <String>[];
  var image = target.image;
  if (target.dockerfile != null) {
    image = 'testkit-$projectKey-$profile';
    // A folder holds its Dockerfile; a file is built with its folder as
    // the context (`tool/Dockerfile.softhsm`).
    final dockerfile = p.join(project, target.dockerfile!);
    final isFile = FileSystemEntity.isFileSync(dockerfile);
    final build = [
      docker,
      'build',
      '-q',
      ...amd64,
      for (final e in target.buildArgs.entries) ...[
        '--build-arg',
        '${e.key}=${fillFamilyPlaceholders(e.value, values)}',
      ],
      '-t',
      image,
      if (isFile) ...['-f', dockerfile, p.dirname(dockerfile)] else dockerfile,
    ];
    final r = await runFamilyCommand(_shellLine(build), project, env: env);
    transcript.write('\$ ${build.join(' ')}\n${r.stdout}${r.stderr}');
    if (!r.ok) {
      keep();
      return familyResults('platform', [
        result(TestResult.fail, r.describe('the image build')),
      ]);
    }
  }
  print('  [platform] ${target.os}: ${target.command}');
  final r = closure == null
      ? await _runMounted(
          docker,
          target,
          image!,
          amd64,
          root: root,
          project: project,
          out: out,
          env: env,
          transcript: transcript,
        )
      : await _runCopied(
          docker,
          target,
          image!,
          amd64,
          closure,
          root: root,
          project: project,
          out: out,
          profile: profile,
          env: env,
          transcript: transcript,
        );
  if (target.dockerfile != null) {
    // The image was built for this run only: removed by its name, passed or
    // failed (never -f, never a prune: an image a container still uses
    // stays). Its layers stay in the build cache for the next build.
    final rmi = [docker, 'rmi', image];
    final removed = await runFamilyCommand(_shellLine(rmi), project, env: env);
    transcript.write('\$ ${rmi.join(' ')}\n${removed.stdout}${removed.stderr}');
  }
  keep();
  final output = const LineSplitter().convert('${r.stdout}${r.stderr}');
  if (target.reporter == 'json') {
    return _platformJsonResults(target, r, output);
  }
  return familyResults('platform', [
    r.ok
        ? result(TestResult.ok)
        : result(TestResult.fail, r.describe('the container command')),
  ], output: output);
}

/// The results of a `reporter: json` platform run: each test of the dart
/// test JSON report on its stdout, plus `platform > <os>` failing when the
/// command failed without a failing test to say so (it broke, or reported
/// nothing).
TestRunResults _platformJsonResults(
  PlatformTarget target,
  CommandOutcome r,
  List<String> output,
) {
  final parsed = DartTestParser.parseJsonOutput(
    const LineSplitter().convert(r.stdout),
  );
  final items = <FamilyItem>[
    if (parsed.totalTests == 0)
      FamilyItem(
        target.os,
        TestResult.fail,
        reason: r.ok
            ? 'the container command reported no test'
            : r.describe('the container command'),
      )
    else if (!r.ok && parsed.failedTests == 0)
      FamilyItem(
        target.os,
        TestResult.fail,
        reason: r.describe('the container command'),
      ),
  ];
  // No item of its own when the report speaks for the run: a passing item
  // would hide a run whose every test skipped (`all-skipped: fail`).
  return mergeTesterResults(
    items.isEmpty ? null : familyResults('platform', items, output: output),
    [if (parsed.totalTests > 0) (target.os, parsed)],
  );
}

/// The shell command the container runs: the `setup:` commands, then the
/// platform's command, each only after the one before succeeded;
/// `{project}` in them is the project's folder in the container,
/// `/src/<its path from the workspace root>`.
String containerCommand(PlatformTarget target, {String project = '/src'}) =>
    [
      ...target.setup,
      target.command,
    ].map((c) => fillFamilyPlaceholders(c, {'project': project})).join(' && ');

/// The project's folder in the container: the workspace root is `/src`.
String _containerProject(String root, String project) {
  final relative = p.relative(project, from: root);
  return relative == '.'
      ? '/src'
      : '/src/${p.split(relative).join('/')}';
}

/// The platform command in a container with the workspace mounted
/// read-only at `/src`, the run's folder at `/check` and [PlatformTarget.mounts]
/// mounted read-only: a profile without a closure.
Future<CommandOutcome> _runMounted(
  String docker,
  PlatformTarget target,
  String image,
  List<String> amd64, {
  required String root,
  required String project,
  required String out,
  required Map<String, String> env,
  required StringBuffer transcript,
}) async {
  final run = [
    docker,
    'run',
    '--rm',
    ...amd64,
    '-v',
    '$root:/src:ro',
    '-v',
    '$out:/check',
    for (final m in target.mounts.entries) ...[
      '-v',
      '${p.normalize(p.join(project, m.key))}:${m.value}:ro',
    ],
    for (final e in target.env.entries) ...['-e', '${e.key}=${e.value}'],
    image,
    'sh',
    '-c',
    containerCommand(target, project: _containerProject(root, project)),
  ];
  final r = await runFamilyCommand(_shellLine(run), project, env: env);
  transcript.write('\$ ${run.join(' ')}\n${r.stdout}${r.stderr}');
  return r;
}

/// Where the closure archive is copied into the container; unpacked at
/// `/src` before the command runs.
const platformClosureArchive = '/packages.tar';

/// The platform command in a container that mounts nothing from the host:
/// created, then given copies (`docker cp`) of the [closure] archive at
/// [platformClosureArchive], the run's folder at `/check` and each of
/// [PlatformTarget.mounts]; started with the archive unpacked at `/src`
/// before the command; `/check` copied back into [out]; removed.
Future<CommandOutcome> _runCopied(
  String docker,
  PlatformTarget target,
  String image,
  List<String> amd64,
  ClosureArchive closure, {
  required String root,
  required String project,
  required String out,
  required String profile,
  required Map<String, String> env,
  required StringBuffer transcript,
}) async {
  Future<CommandOutcome> step(List<String> args) async {
    final r = await runFamilyCommand(_shellLine(args), project, env: env);
    transcript.write('\$ ${args.join(' ')}\n${r.stdout}${r.stderr}');
    return r;
  }

  // Outside the run's folder, which is copied in whole.
  final archive = File(p.join(p.dirname(out), 'platform_$profile.tar'));
  try {
    final packed = await closure.write(archive.path);
    if (!packed.ok) return packed;
    final create = await step([
      docker,
      'create',
      ...amd64,
      for (final e in target.env.entries) ...['-e', '${e.key}=${e.value}'],
      image,
      'sh',
      '-c',
      'mkdir -p /src && tar -xf $platformClosureArchive -C /src && '
          'rm -f $platformClosureArchive && '
          '${containerCommand(target, project: _containerProject(root, project))}',
    ]);
    if (!create.ok) return create;
    final lines = const LineSplitter().convert(create.stdout.trim());
    final container = lines.isEmpty ? '' : lines.last.trim();
    try {
      final copies = [
        (archive.path, platformClosureArchive),
        (out, '/check'),
        for (final m in target.mounts.entries)
          (p.normalize(p.join(project, m.key)), m.value),
      ];
      for (final (from, to) in copies) {
        final r = await step([docker, 'cp', from, '$container:$to']);
        if (!r.ok) return r;
      }
      final r = await step([docker, 'start', '-a', container]);
      await step([docker, 'cp', '$container:/check/.', out]);
      return r;
    } finally {
      await step([docker, 'rm', container]);
    }
  } finally {
    if (archive.existsSync()) archive.deleteSync();
  }
}

/// A platform profile's closure as the container gets it: the [folders]
/// (relative to [base], which is unpacked at `/src`) and the [files] of the
/// archive, relative to [base].
class ClosureArchive {
  const ClosureArchive(this.base, this.folders, this.files);

  final String base;
  final List<String> folders;
  final List<String> files;

  /// Writes the archive to [path] with the host's `tar`, without extended
  /// attributes or macOS metadata files.
  Future<CommandOutcome> write(String path) async {
    final list = File('$path.files');
    try {
      list.writeAsStringSync(files.map((f) => '$f\u0000').join());
      final r = await Process.run(
        'tar',
        ['--null', '-T', list.path, '--no-xattrs', '-cf', path],
        workingDirectory: base,
        environment: const {'COPYFILE_DISABLE': '1'},
      );
      return CommandOutcome(r.exitCode, '${r.stdout}', '${r.stderr}');
    } on ProcessException catch (e) {
      return CommandOutcome(127, '', 'the closure archive: ${e.message}');
    } finally {
      if (list.existsSync()) list.deleteSync();
    }
  }
}

/// The closure archive of [folders] (absolute) in the workspace [root]: in
/// each folder the files git does not ignore (`git ls-files --cached
/// --others --exclude-standard`, so committed build output stays; every
/// file of a folder outside git), plus the markers the suites find their
/// roots by — each repository's `tom_repository.yaml` and the workspace's
/// `buildkit_master.yaml`. Its base is [root], or the folder holding [root]
/// and every closure folder when one lies outside it.
ClosureArchive closureArchive(String root, List<String> folders) {
  final absolute = [for (final f in folders) p.normalize(p.absolute(f))];
  var base = p.normalize(p.absolute(root));
  for (final f in absolute) {
    while (!p.equals(base, f) && !p.isWithin(base, f)) {
      base = p.dirname(base);
    }
  }
  final files = <String>{};
  void add(String path) {
    if (!p.isWithin(base, path)) return;
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type == FileSystemEntityType.file ||
        type == FileSystemEntityType.link) {
      files.add(p.posix.joinAll(p.split(p.relative(path, from: base))));
    }
  }

  for (final folder in absolute) {
    final listed = Process.runSync('git', [
      '-C',
      folder,
      'ls-files',
      '-z',
      '--cached',
      '--others',
      '--exclude-standard',
    ]);
    if (listed.exitCode == 0) {
      for (final f in '${listed.stdout}'.split('\u0000')) {
        if (f.isNotEmpty) add(p.join(folder, f));
      }
      // The repository's top as this path reaches it (git would answer the
      // resolved path, which a symlinked workspace does not share).
      for (var dir = folder; ; dir = p.dirname(dir)) {
        if (FileSystemEntity.typeSync(p.join(dir, '.git')) !=
            FileSystemEntityType.notFound) {
          add(p.join(dir, 'tom_repository.yaml'));
          break;
        }
        if (p.equals(dir, base) || p.dirname(dir) == dir) break;
      }
    } else if (Directory(folder).existsSync()) {
      for (final e in Directory(
        folder,
      ).listSync(recursive: true, followLinks: false)) {
        add(e.path);
      }
    }
  }
  add(p.join(root, 'buildkit_master.yaml'));
  return ClosureArchive(
    base,
    [for (final f in absolute) p.relative(f, from: base)]..sort(),
    files.toList()..sort(),
  );
}

/// The folders, relative to [root], that [packages] reach through `path:`
/// dependencies (pubspec.yaml and pubspec_overrides.yaml, dev dependencies
/// included), [packages] among them: what a container needs to resolve
/// them.
List<String> pathClosure(String root, List<String> packages) {
  final pathLine = RegExp(r'''^\s+path:\s*['"]?([./][^'"\s#]*)''');
  final seen = <String>{};
  final todo = [for (final x in packages) p.normalize(p.absolute(x))];
  while (todo.isNotEmpty) {
    final package = todo.removeLast();
    if (seen.contains(package) ||
        !File(p.join(package, 'pubspec.yaml')).existsSync()) {
      continue;
    }
    seen.add(package);
    for (final name in const ['pubspec.yaml', 'pubspec_overrides.yaml']) {
      final file = File(p.join(package, name));
      if (!file.existsSync()) continue;
      for (final line in file.readAsLinesSync()) {
        if (line.trimLeft().startsWith('#')) continue;
        final m = pathLine.firstMatch(line);
        if (m != null) todo.add(p.normalize(p.join(package, m[1]!)));
      }
    }
  }
  return [for (final x in seen) p.relative(x, from: root)]..sort();
}

/// This host's Flutter version, as `flutter --version` reports it (its
/// `frameworkVersion`, e.g. `3.50.3`), or null when no flutter is on the
/// PATH or its answer cannot be read.
String? hostFlutterVersion() {
  final ProcessResult r;
  try {
    r = Process.runSync('flutter', [
      '--version',
      '--machine',
    ], runInShell: Platform.isWindows);
  } on ProcessException {
    return null;
  }
  if (r.exitCode != 0) return null;
  final text = '${r.stdout}';
  return RegExp(r'"frameworkVersion"\s*:\s*"([^"]+)"').firstMatch(text)?[1] ??
      RegExp(r'Flutter (\d+\.\d+\.\d+\S*)').firstMatch(text)?[1];
}

String _dartVersion() {
  final r = Process.runSync('dart', ['--version']);
  final m = RegExp(
    r'Dart SDK version: (\S+)',
  ).firstMatch('${r.stdout}${r.stderr}');
  return m?[1] ?? '';
}

/// [args] as one shell line, each quoted where it needs it.
String _shellLine(List<String> args) => args
    .map((a) {
      if (RegExp(r'^[\w@%+=:,./-]+$').hasMatch(a)) return a;
      return "'${a.replaceAll("'", r"'\''")}'";
    })
    .join(' ');
