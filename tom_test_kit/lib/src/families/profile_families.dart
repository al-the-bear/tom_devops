/// The families a test profile runs instead of the project's tests:
///
/// - `memcheck:` — per target the program and its sanitizer build (clean,
///   same output) and a leak checker;
/// - `companion-app:` — the app built and started, the stages before, the
///   test files driven one by one under an idle watchdog (each test
///   recorded), the stages after; a stage's `skip:` is a D4rt eval callback
///   on the process's one warm interpreter;
/// - `platform:` — the command in a Linux container, or on Windows under
///   Wine, with the workspace and the run's folder mounted.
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
Future<TestRunResults?> runCompanionApp(
  String projectPath,
  String profile,
  CompanionApp app, {
  Map<String, String> env = const {},
  DateTime Function() now = DateTime.now,
}) async {
  final t = now();
  final id =
      '${t.year}${_two(t.month)}${_two(t.day)}-${_two(t.hour)}${_two(t.minute)}';
  final out = p.join(
    projectPath,
    trackingDirName,
    familyLogDirName,
    'companion_${profile}_$id',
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
    final files = <String>{
      for (final g in app.drive)
        for (final f in Glob(g, context: p.posix).listSync(root: projectPath))
          if (f is File) p.relative(f.path, from: projectPath),
    }.toList()..sort();
    if (files.isEmpty) {
      add(
        FamilyItem(
          'drive',
          TestResult.fail,
          reason: 'no file matches ${app.drive.join(', ')}',
        ),
      );
    }
    for (final file in files) {
      final command = fillFamilyPlaceholders(app.driveCommand, {
        ...values,
        'file': file,
      });
      final lines = <String>[];
      print('  [companion-app] drive $file');
      final r = await runFamilyCommand(
        command,
        projectPath,
        env: env,
        idle: app.idleTimeout,
        timeout: app.timeout,
        onLine: lines.add,
      );
      final base = p.basenameWithoutExtension(file);
      File(
        p.join(out, '$base.log.txt'),
      ).writeAsStringSync('${r.stdout}${r.stderr}');
      final parsed = DartTestParser.parseJsonOutput(lines);
      if (parsed.totalTests > 0) drives.add((base, parsed));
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
  if (target.closure) {
    File(
      p.join(out, 'closure.txt'),
    ).writeAsStringSync('${pathClosure(root, [project]).join('\n')}\n');
  }
  final amd64 = target.os == 'windows'
      ? const ['--platform', 'linux/amd64']
      : const <String>[];
  var image = target.image;
  if (target.dockerfile != null) {
    image = 'testkit-$projectKey-$profile';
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
      p.join(project, target.dockerfile!),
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
    image!,
    'sh',
    '-c',
    target.command,
  ];
  print('  [platform] ${target.os}: ${target.command}');
  final r = await runFamilyCommand(_shellLine(run), project, env: env);
  transcript.write('\$ ${run.join(' ')}\n${r.stdout}${r.stderr}');
  keep();
  return familyResults('platform', [
    r.ok
        ? result(TestResult.ok)
        : result(TestResult.fail, r.describe('the container command')),
  ], output: const LineSplitter().convert('${r.stdout}${r.stderr}'));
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
