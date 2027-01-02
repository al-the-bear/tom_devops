/// The test families on fixture projects: `conformance:` (a runner per
/// language over the corpus, a skip for a missing program, the parity
/// gate), `golden:` (logs against the reference writer's, against the
/// committed log), `examples:` (output with placeholders, the exit code),
/// `--family`, and the profile families `memcheck:` (a C program and its
/// sanitizer build, leaks), `companion-app:` (start, stages skipped by a
/// D4rt callback on one warm interpreter, driven files, the idle watchdog)
/// and `platform:` (the container command, closure, Wine's amd64, setup
/// commands, a JSON report, a Dockerfile as a file); examples judged by
/// their exit code, per file, per zone, under a timeout; a driven file whose
/// every test skipped.
///
/// Test IDs: TK-FAM-1..22.
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/d4rt.dart' show ScriptEngine;
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show PlatformTarget, TestProfile;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_test_kit/src/families/profile_families.dart';
import 'package:tom_test_kit/src/v2/testkit_executors.dart';
import 'package:tom_test_kit/src/v2/testkit_tool.dart';
import 'package:tom_test_kit/tom_test_kit.dart';

const _tk =
    r'''tk() { printf '{"test":"%s","result":"%s"}\n' "$1" "$2" >> "$TESTKIT_REPORT"; }''';

/// A drive script: prints the package:test JSON events of one passing test
/// named after the file (`slow` files sleep silently first).
const _drive = r'''
case "$1" in *slow*) sleep 5;; esac
name="$(basename "$1" .dart)"
echo '{"protocolVersion":"0.1.1","runnerVersion":"1","pid":1,"type":"start","time":0}'
echo '{"suite":{"id":0,"platform":"vm","path":"'"$1"'"},"type":"suite","time":0}'
echo '{"test":{"id":1,"name":"'"$name"' works","suiteID":0,"groupIDs":[],"metadata":{"skip":false,"skipReason":null},"line":1,"column":1,"url":null},"type":"testStart","time":1}'
echo '{"testID":1,"result":"success","skipped":false,"hidden":false,"type":"testDone","time":2}'
echo '{"success":true,"type":"done","time":3}'
''';

CliArgs _parse(List<String> argv) =>
    CliArgParser(toolDefinition: testkitTool).parse(argv);

void main() {
  late Directory project;

  setUp(() {
    project = Directory(
      Directory.systemTemp.createTempSync('tk_fam_').resolveSymbolicLinksSync(),
    );
    TestRunRecording.reset();
    RunRecorder.takeContributed();
  });
  tearDown(() => project.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(project.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  CommandContext context() {
    final folder = FsFolder(path: project.path);
    return CommandContext(
      fsFolder: folder,
      natures: [
        CFolder(
          folder,
          buildSystem: NativeBuildSystem.make,
          projectFile: 'Makefile',
        ),
      ],
      executionRoot: project.path,
    );
  }

  Future<ItemResult> run(List<String> argv) =>
      TestExecutor().execute(context(), _parse([':test', ...argv]));

  /// The tracking file's result per test of the last column.
  Map<String, String> results() {
    final file = Directory(p.join(project.path, 'testlog'))
        .listSync()
        .whereType<File>()
        .singleWhere((f) => p.basename(f.path).startsWith('baseline_'));
    final lines = file.readAsLinesSync();
    return {
      for (final l in lines.skip(1))
        if (l.trim().isNotEmpty)
          [
            l.split(',')[1],
            l.split(',')[2],
          ].where((c) => c.isNotEmpty).join(' > '): l
              .split(',')
              .last
              .split('/')
              .first,
    };
  }

  void conformanceProject() {
    write('run_tests.sh', '$_tk\ntk own ok\n');
    write('corpus/cases.json', '{"want": 1}\n');
    write('corpus/other.json', '{"other": 1}\n');
    write('corpus/all.json', '{"all": 1}\n');
    const grep = r'''grep -q '"want": 1' "$1/cases.json"
''';
    write('runner_a.sh', grep);
    write('b/check.sh', grep);
    write('buildkit.yaml', '''
test: sh run_tests.sh
conformance:
  corpus: corpus
  runners:
    a: sh runner_a.sh {corpus}
    b: {dir: b, command: "sh check.sh {corpus}"}
    c: {command: "true", needs: [no-such-program-tk-fam]}
  parity:
    other.json: [a]
    cases.json: [a, b]
''');
  }

  test('TK-FAM-1: conformance runners join :test beside the project\'s '
      'tests; a runner without its program is skipped [2026-12-25]', () async {
    conformanceProject();
    final r = await run(['--baseline']);
    expect(r.success, isTrue, reason: r.error);
    expect(results(), {
      'own': 'OK',
      'conformance > a': 'OK',
      'conformance > b': 'OK',
      'conformance > c': '-',
    });
    write('corpus/cases.json', '{"want": 2}\n');
    final failed = await run([]);
    expect(failed.success, isFalse);
    expect(results()['conformance > b'], 'X');
  });

  test('TK-FAM-2: the parity gate requires every runner the table names to '
      'fail and restores the corpus [2026-12-25]', () async {
    conformanceProject();
    Future<ItemResult> parity(String file, String from, String to) =>
        ParityExecutor().execute(
          context(),
          _parse([':parity', '--file', file, '--from', from, '--to', to]),
        );
    final ok = await parity('cases.json', '"want": 1', '"want": 9');
    expect(ok.success, isTrue, reason: ok.error);
    expect(ok.message, contains('a, b read cases.json'));
    expect(
      File(p.join(project.path, 'corpus/cases.json')).readAsStringSync(),
      '{"want": 1}\n',
    );
    final green = await parity('other.json', '"other": 1', '"other": 2');
    expect(green.success, isFalse);
    expect(green.error, contains('a stayed green'));
    final skipped = await parity('all.json', '"all": 1', '"all": 2');
    expect(skipped.success, isFalse);
    expect(skipped.error, contains('c skipped'));
    final twice = await parity('cases.json', '1|want', 'x');
    expect(twice.error, contains('matches 2 time(s)'));
  });

  test('TK-FAM-16: --runner names the runners the parity gate requires to '
      'fail, in place of the parity table; an unknown one is refused '
      '[2026-12-28]', () async {
    conformanceProject();
    Future<ItemResult> parity(List<String> extra) => ParityExecutor().execute(
      context(),
      _parse([
        ':parity',
        '--file',
        'cases.json',
        '--from',
        '"want": 1',
        '--to',
        '"want": 9',
        ...extra,
      ]),
    );
    // The table names a and b for cases.json; --runner b alone runs only b.
    final one = await parity(['--runner', 'b']);
    expect(one.success, isTrue, reason: one.error);
    expect(one.message, 'parity: b read cases.json');
    final unknown = await parity(['--runner', 'b', '--runner', 'z']);
    expect(unknown.success, isFalse);
    expect(
      unknown.error,
      contains('z is no runner of the conformance section'),
    );
    expect(
      File(p.join(project.path, 'corpus/cases.json')).readAsStringSync(),
      '{"want": 1}\n',
    );
  });

  test('TK-FAM-3: golden logs are compared byte for byte with the '
      'reference writer\'s [2026-12-25]', () async {
    write('buildkit.yaml', '''
golden:
  reference: dart
  writers:
    dart: {command: "printf 'a\\\\nb\\\\n' > golden/dart.log", output: golden/dart.log}
    python: {command: "printf 'a\\\\nb\\\\n' > golden/python.log", output: golden/python.log}
    go: {command: "printf 'a\\\\nc\\\\n' > golden/go.log", output: golden/go.log}
    rust: {command: "true", output: golden/rust.log}
''');
    Directory(p.join(project.path, 'golden')).createSync();
    final r = await run(['--baseline']);
    expect(r.success, isFalse);
    expect(results(), {
      'golden > dart': 'OK',
      'golden > python': 'OK',
      'golden > go': 'X',
      'golden > rust': 'X',
    });
    final log = File(p.join(project.path, 'testlog/families/golden_go.log'))
        .existsSync();
    expect(log, isTrue);
  });

  test('TK-FAM-4: without a reference a golden log is compared with its '
      'committed version [2026-12-25]', () async {
    Future<void> git(List<String> a) async {
      final r = await Process.run('git', a, workingDirectory: project.path);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }

    write('golden/x.log', 'one\n');
    write('buildkit.yaml', '''
golden:
  writers:
    x: {command: "cat seed > golden/x.log", output: golden/x.log}
''');
    write('seed', 'one\n');
    await git(['init', '-q']);
    await git(['add', '.']);
    await git([
      '-c',
      'user.email=t@e',
      '-c',
      'user.name=T',
      'commit',
      '-qm',
      'i',
    ]);
    expect((await run(['--baseline'])).success, isTrue);
    expect(results(), {'golden > x': 'OK'});
    write('seed', 'two\n');
    expect((await run([])).success, isFalse);
    expect(results(), {'golden > x': 'X'});
  });

  test('TK-FAM-5: examples compare their output with the expected output, '
      'placeholders matched, and their exit code [2026-12-25]', () async {
    write('expected.txt', 'version {{v}}\nhello\n');
    write('buildkit.yaml', r'''
examples:
  expect: expected.txt
  placeholders: {v: '\d+\.\d+\.\d+'}
  run:
    good: "echo version 1.2.3; echo hello"
    wrong: "echo version x; echo hello"
    code: {command: "echo version 1.0.0; echo hello; exit 2", exit: 2}
    missing: {command: "echo", expect: nope.txt}
''');
    expect((await run(['--baseline'])).success, isFalse);
    expect(results(), {
      'example > good': 'OK',
      'example > wrong': 'X',
      'example > code': 'OK',
      'example > missing': 'X',
    });
  });

  test('TK-FAM-6: --family runs only the families named; none runs the '
      'project\'s tests alone [2026-12-25]', () async {
    conformanceProject();
    expect(
      (await run(['--baseline', '--family', 'conformance'])).success,
      isTrue,
    );
    expect(results().keys, isNot(contains('own')));
    expect(results().keys, contains('conformance > a'));
    project
        .listSync()
        .whereType<Directory>()
        .where((d) => p.basename(d.path) == 'testlog')
        .single
        .deleteSync(recursive: true);
    expect((await run(['--baseline', '--family', 'none'])).success, isTrue);
    expect(results(), {'own': 'OK'});
    final bad = await run(['--family', 'golden']);
    expect(bad.success, isFalse);
  });

  group('memcheck', () {
    final cc = Process.runSync('which', ['cc']).exitCode == 0;

    test('TK-FAM-7: a clean program passes its sanitizer build and the leak '
        'check; a leaking one fails the leak check [2026-12-25]', () async {
      if (!cc) {
        markTestSkipped('no C compiler');
        return;
      }
      write(
        'c/main.c',
        '#include <stdio.h>\nint main(void){puts("hi");return 0;}\n',
      );
      write(
        'c/leak.c',
        '#include <stdlib.h>\n#include <stdio.h>\nint main(void){void *p=malloc(64);p=0;puts("hi");return 0;}\n',
      );
      write('buildkit.yaml', '''
test-profiles:
  mem:
    memcheck:
      clean:
        dir: c
        build:
          - mkdir -p build
          - cc -g -o build/sample main.c
          - cc -g -fsanitize=address,undefined -fno-omit-frame-pointer -o build/sample_asan main.c
        program: build/sample
        sanitized: build/sample_asan
      leaky:
        dir: c
        build: [mkdir -p build, cc -g -o build/leak leak.c]
        program: build/leak
''');
      final r = await run(['--baseline', '--profile', 'mem']);
      final res = results();
      expect(res['memcheck > clean > sanitizers'], 'OK', reason: r.error);
      final checker =
          Platform.isMacOS ||
          Process.runSync('which', ['valgrind']).exitCode == 0;
      if (checker) {
        expect(res['memcheck > clean > leaks'], 'OK');
        expect(res['memcheck > leaky > leaks'], 'X');
        expect(r.success, isFalse);
      } else {
        expect(res['memcheck > clean > leaks'], '-');
      }
    });
  });

  test('TK-FAM-8: a companion app is built and started; stages skipped by a '
      'D4rt callback share one interpreter; each driven test is recorded; '
      'the idle watchdog kills a silent file [2026-12-25]', () async {
    write('app/server.sh', 'echo booting; sleep 1; echo READY; sleep 60\n');
    write('drive.sh', _drive);
    write('test/a_test.dart', '');
    write('test/b_test.dart', '');
    write('test/slow_test.dart', '');
    write('buildkit.yaml', '''
test-profiles:
  app:
    companion-app:
      app: app
      build: [touch built]
      start: sh server.sh
      ready: READY
      ready-timeout: 20s
      drive: test/*_test.dart
      drive-command: sh drive.sh {file}
      idle-timeout: 2s
      stages:
        never: {command: "false", skip: "1 + 1 == 2"}
        notes: {command: "echo {id} > {out}/before.txt"}
        twice: {command: "false", skip: "exists('app/built')"}
        report: {at: after, command: "ls {out} > {out}/after.txt"}
''');
    final r = await run(['--baseline', '--profile', 'app']);
    expect(r.success, isFalse);
    final res = results();
    expect(res['companion-app > build'], 'OK');
    expect(res['companion-app > start'], 'OK');
    expect(res['companion-app > stage > never'], '-');
    expect(res['companion-app > stage > twice'], '-');
    expect(res['companion-app > stage > notes'], 'OK');
    expect(res['companion-app > stage > report'], 'OK');
    expect(res['a_test works'], 'OK');
    expect(res['b_test works'], 'OK');
    expect(res['companion-app > drive > test/slow_test.dart'], 'X');
    expect(ScriptEngine.instance.interpreters, 1);
  });

  test('TK-FAM-9: a companion app that never becomes ready fails start and '
      'drives nothing [2026-12-25]', () async {
    write('app/server.sh', 'echo booting; sleep 30\n');
    write('drive.sh', _drive);
    write('test/a_test.dart', '');
    write('buildkit.yaml', '''
test-profiles:
  app:
    companion-app:
      app: app
      start: sh server.sh
      ready: READY
      ready-timeout: 1s
      drive: test/*_test.dart
      drive-command: sh drive.sh {file}
''');
    expect((await run(['--baseline', '--profile', 'app'])).success, isFalse);
    expect(results(), {'companion-app > start': 'X'});
  });

  test('TK-FAM-10: a platform run without a closure builds its image and '
      'runs the command with the workspace, the run folder and the mounts; '
      'Windows runs on amd64 [2026-12-25]', () async {
    write(
      'docker.sh',
      r'echo "$@" >> "$(dirname "$0")/docker_calls.txt"'
          '\n',
    );
    final q = Directory(
      p.join(project.parent.path, '${p.basename(project.path)}_q'),
    )..createSync();
    addTearDown(() => q.deleteSync(recursive: true));
    write(
      'pubspec.yaml',
      'name: p\ndependencies:\n  q:\n    path: ../${p.basename(q.path)}\n',
    );
    File(p.join(q.path, 'pubspec.yaml')).writeAsStringSync('name: q\n');
    Directory(p.join(project.path, 'docker/win')).createSync(recursive: true);
    final docker = p.join(project.path, 'docker.sh');
    Process.runSync('chmod', ['+x', docker]);
    final linux = await runPlatform(
      project.path,
      'linux',
      const PlatformTarget(
        os: 'linux',
        image: 'debian:bookworm-slim',
        prepare: ['echo prepared > {out}/prep.txt'],
        mounts: {'docker': '/platform'},
        command: 'sh /platform/check.sh',
      ),
      projectKey: 'p',
      docker: docker,
    );
    expect(linux.passedTests, 1);
    final out = p.join(project.path, 'testlog/families/platform_linux');
    expect(File(p.join(out, 'prep.txt')).readAsStringSync(), 'prepared\n');
    expect(File(p.join(out, 'closure.txt')).existsSync(), isFalse);
    final win = await runPlatform(
      project.path,
      'windows',
      const PlatformTarget(
        os: 'windows',
        dockerfile: 'docker/win',
        buildArgs: {'DART_VERSION': '{dart-version}'},
        command: 'wine x.exe',
      ),
      projectKey: 'p',
      docker: docker,
    );
    expect(win.passedTests, 1);
    final calls = File(p.join(project.path, 'docker_calls.txt'))
        .readAsLinesSync();
    expect(calls[0], startsWith('run --rm -v '));
    expect(
      calls[0],
      contains(
        ':/check -v ${p.join(project.path, 'docker')}:/platform:ro debian:bookworm-slim sh -c sh /platform/check.sh',
      ),
    );
    expect(
      calls[1],
      startsWith('build -q --platform linux/amd64 --build-arg DART_VERSION='),
    );
    expect(
      calls[1],
      endsWith('-t testkit-p-windows ${p.join(project.path, 'docker/win')}'),
    );
    expect(calls[2], startsWith('run --rm --platform linux/amd64 '));
    expect(calls[2], contains('testkit-p-windows sh -c wine x.exe'));
  });

  test('TK-FAM-19: with closure: true a platform run mounts nothing: the '
      'closure (the files git does not ignore, committed build output '
      'included, and the root markers) is archived on the host and copied '
      'into the created container with the run folder and the mounts, '
      'unpacked at /src before the command, /check copied back, the '
      'container removed after a passing and after a failing run '
      '[2026-12-31]', () async {
    // The fake docker answers `create` with a container id, keeps the
    // archive it is given and leaves a file in /check when it is copied
    // back; `start` fails when FAIL_START is set.
    write(
      'docker.sh',
      r'''
echo "$@" >> "$(dirname "$0")/docker_calls.txt"
case "$1" in
  create) echo cid1 ;;
  start) [ -z "$FAIL_START" ] || exit 4 ;;
  cp) case "$2" in
        cid1:*) echo from-container > "$3/from_container.txt" ;;
        *.tar) cp "$2" "$(dirname "$0")/captured.tar" ;;
      esac ;;
esac
''',
    );
    final docker = p.join(project.path, 'docker.sh');
    Process.runSync('chmod', ['+x', docker]);
    // The workspace ws/ holds the repository ws/r: the package app reaches
    // lib through a path: dependency; other is no part of the closure.
    final ws = p.join(project.path, 'ws');
    void put(String rel, String text) => (File(p.join(ws, rel))
          ..parent.createSync(recursive: true))
        .writeAsStringSync(text);
    put('buildkit_master.yaml', 'name: ws\n');
    put('r/tom_repository.yaml', 'name: r\n');
    put('r/app/pubspec.yaml', 'name: app\ndependencies:\n  lib:\n    path: ../lib\n');
    put('r/app/.gitignore', 'build/\ntestlog/\n');
    put('r/app/build/out.txt', 'ignored\n');
    put('r/app/payload/check.sh', 'true\n');
    put('r/lib/pubspec.yaml', 'name: lib\n');
    put('r/lib/build/asset.js', 'committed\n');
    put('r/lib/.gitignore', 'build/\n');
    put('r/other/pubspec.yaml', 'name: other\n');
    final repo = p.join(ws, 'r');
    ProcessResult git(List<String> args) => Process.runSync('git', [
      '-c',
      'user.email=t@t',
      '-c',
      'user.name=t',
      ...args,
    ], workingDirectory: repo);
    git(['init', '-q']);
    git(['add', '.']);
    git(['add', '-f', 'lib/build/asset.js']);
    git(['commit', '-q', '-m', 'fixture']);
    put('r/app/new.dart', 'untracked, not ignored\n');
    final app = p.join(repo, 'app');
    const target = PlatformTarget(
      os: 'linux',
      image: 'debian:bookworm-slim',
      closure: true,
      mounts: {'payload': '/platform'},
      env: {'K': 'v'},
      command: 'sh /platform/check.sh',
    );
    final callsFile = File(p.join(project.path, 'docker_calls.txt'));
    List<String> calls() {
      final lines = callsFile.readAsLinesSync();
      callsFile.deleteSync();
      return lines;
    }

    final passed = await runPlatform(app, 'linux', target,
        projectKey: 'app', docker: docker);
    expect(passed.passedTests, 1);
    final out = p.join(app, 'testlog/families/platform_linux');
    final c = calls();
    expect(c.where((l) => l.contains('-v ')), isEmpty);
    expect(c, [
      'create -e K=v debian:bookworm-slim sh -c mkdir -p /src && tar -xf '
          '/packages.tar -C /src && rm -f /packages.tar && sh '
          '/platform/check.sh',
      'cp ${p.join(app, 'testlog/families/platform_linux.tar')} '
          'cid1:/packages.tar',
      'cp $out cid1:/check',
      'cp ${p.join(app, 'payload')} cid1:/platform',
      'start -a cid1',
      'cp cid1:/check/. $out',
      'rm cid1',
    ]);
    final listed = Process.runSync('tar', [
      '-tf',
      p.join(project.path, 'captured.tar'),
    ]);
    expect(const LineSplitter().convert('${listed.stdout}')..sort(), [
      'buildkit_master.yaml',
      'r/app/.gitignore',
      'r/app/new.dart',
      'r/app/payload/check.sh',
      'r/app/pubspec.yaml',
      'r/lib/.gitignore',
      'r/lib/build/asset.js',
      'r/lib/pubspec.yaml',
      'r/tom_repository.yaml',
    ]);
    expect(File(p.join(out, 'closure.txt')).readAsLinesSync(), [
      'r/app',
      'r/lib',
    ]);
    expect(
      File(p.join(out, 'from_container.txt')).readAsStringSync(),
      'from-container\n',
    );
    expect(File(p.join(out, 'linux.log')).existsSync(), isTrue);
    expect(
      File(p.join(app, 'testlog/families/platform_linux.tar')).existsSync(),
      isFalse,
    );

    final failed = await runPlatform(app, 'linux', target,
        projectKey: 'app', docker: docker, env: const {'FAIL_START': '1'});
    expect(failed.failedTests, 1);
    expect(calls().last, 'rm cid1');
  });

  test('TK-FAM-18: a platform run removes the image it built, by name, '
      'after a passing and after a failing run; an image the target names '
      'is not removed [2026-12-31]', () async {
    // The fake docker fails `run` when FAIL_RUN is in the command line.
    write(
      'docker.sh',
      'echo "\$@" >> "\$(dirname "\$0")/docker_calls.txt"\n'
          'case "\$*" in run*FAIL_RUN*) exit 3 ;; esac\n',
    );
    Directory(p.join(project.path, 'docker/linux')).createSync(recursive: true);
    final docker = p.join(project.path, 'docker.sh');
    Process.runSync('chmod', ['+x', docker]);
    final callsFile = File(p.join(project.path, 'docker_calls.txt'));
    List<String> calls() {
      final lines = callsFile.readAsLinesSync();
      callsFile.deleteSync();
      return lines;
    }

    final passed = await runPlatform(
      project.path,
      'linux',
      const PlatformTarget(
        os: 'linux',
        dockerfile: 'docker/linux',
        command: 'true',
      ),
      projectKey: 'p',
      docker: docker,
    );
    expect(passed.passedTests, 1);
    var c = calls();
    expect(c.first, startsWith('build '));
    expect(c.last, 'rmi testkit-p-linux');
    expect(c.where((l) => l.contains('prune')), isEmpty);
    expect(c.where((l) => l.startsWith('rmi -f')), isEmpty);

    final failed = await runPlatform(
      project.path,
      'linux',
      const PlatformTarget(
        os: 'linux',
        dockerfile: 'docker/linux',
        command: 'FAIL_RUN',
      ),
      projectKey: 'p',
      docker: docker,
    );
    expect(failed.failedTests, 1);
    c = calls();
    expect(c.last, 'rmi testkit-p-linux');

    final pulled = await runPlatform(
      project.path,
      'linux',
      const PlatformTarget(
        os: 'linux',
        image: 'debian:bookworm-slim',
        command: 'true',
      ),
      projectKey: 'p',
      docker: docker,
    );
    expect(pulled.passedTests, 1);
    c = calls();
    expect(c.where((l) => l.startsWith('rmi')), isEmpty);
  });

  test('TK-FAM-17: a platform profile\'s {flutter-version} is the host\'s '
      'Flutter version in build-args and prepare commands; without flutter '
      'on the PATH the profile is skipped with the reason and docker is not '
      'run; the host\'s version is what flutter --version reports '
      '[2026-12-31]', () async {
    write(
      'docker.sh',
      r'echo "$@" >> "$(dirname "$0")/docker_calls.txt"'
          '\n',
    );
    Directory(p.join(project.path, 'docker/linux')).createSync(recursive: true);
    final docker = p.join(project.path, 'docker.sh');
    Process.runSync('chmod', ['+x', docker]);
    const target = PlatformTarget(
      os: 'linux',
      dockerfile: 'docker/linux',
      buildArgs: {'FLUTTER_VERSION': '{flutter-version}'},
      prepare: ['echo {flutter-version} > {out}/flutter.txt'],
      command: 'flutter --version',
    );
    final r = await runPlatform(
      project.path,
      'flutter',
      target,
      projectKey: 'p',
      docker: docker,
      flutterVersion: () => '3.50.3',
    );
    expect(r.passedTests, 1);
    final calls = File(p.join(project.path, 'docker_calls.txt'))
        .readAsLinesSync();
    expect(
      calls[0],
      startsWith('build -q --build-arg FLUTTER_VERSION=3.50.3 '),
    );
    expect(
      File(
        p.join(project.path, 'testlog/families/platform_flutter/flutter.txt'),
      ).readAsStringSync(),
      '3.50.3\n',
    );

    File(p.join(project.path, 'docker_calls.txt')).deleteSync();
    final skipped = await runPlatform(
      project.path,
      'flutter',
      target,
      projectKey: 'p',
      docker: docker,
      flutterVersion: () => null,
    );
    expect(skipped.skippedTests, 1);
    expect(skipped.passedTests, 0);
    expect(
      File(p.join(project.path, 'docker_calls.txt')).existsSync(),
      isFalse,
    );

    // A profile that does not use it does not need flutter.
    final dartOnly = await runPlatform(
      project.path,
      'dart',
      const PlatformTarget(os: 'linux', image: 'x', command: 'y'),
      projectKey: 'p',
      docker: docker,
      flutterVersion: () => throw StateError('not asked'),
    );
    expect(dartOnly.passedTests, 1);

    final host = Process.runSync('flutter', ['--version']);
    if (host.exitCode == 0) {
      final reported = RegExp(r'Flutter (\S+)')
          .firstMatch('${host.stdout}')![1];
      expect(hostFlutterVersion(), reported);
    }
  });

  test('TK-FAM-11: a failing container command fails the platform row '
      '[2026-12-25]', () async {
    write('docker.sh', 'exit 3\n');
    Process.runSync('chmod', ['+x', p.join(project.path, 'docker.sh')]);
    final r = await runPlatform(
      project.path,
      'linux',
      const PlatformTarget(os: 'linux', image: 'x', command: 'y'),
      projectKey: 'p',
      docker: p.join(project.path, 'docker.sh'),
    );
    expect(r.failedTests, 1);
  });

  test('TK-FAM-12: a profile without a family runs the project\'s tests; one '
      'with a family has a family runner [2026-12-25]', () {
    expect(
      profileFamilyRunner(const TestProfile(name: 'x'), projectKey: 'p'),
      isNull,
    );
    final runner = profileFamilyRunner(
      const TestProfile(
        name: 'linux',
        platform: PlatformTarget(os: 'linux', image: 'x', command: 'y'),
      ),
      projectKey: 'p',
    );
    expect(runner!.label, 'family platform');
  });

  test(
    'TK-FAM-13: --drive narrows a companion app to the files it names; '
    '--run-id and logs: place the run; the drive command sees {base}; '
    'drives.json records each file, a killed one marked [2026-12-27]',
    () async {
      write('drive.sh', _drive);
      for (final name in ['a', 'b', 'c', 'slow']) {
        write('test/${name}_test.dart', '');
      }
      write('app/.keep', '');
      write('buildkit.yaml', '''
test-profiles:
  app:
    companion-app:
      app: app
      drive: test/*_test.dart
      drive-command: sh drive.sh {file} > {out}/{base}.copy; sh drive.sh {file}
      idle-timeout: 2s
      run-id: "{date}-app"
      logs: testlog/applog_{id}
''');
      final narrowed = await run([
        '--baseline',
        '--profile',
        'app',
        '--drive',
        'a_test.dart,test/slow*',
        '--run-id',
        'shared',
      ]);
      expect(narrowed.success, isFalse);
      final res = results();
      expect(res['a_test works'], 'OK');
      expect(res.keys, isNot(contains('b_test works')));
      expect(res.keys, isNot(contains('c_test works')));
      expect(res['companion-app > drive > test/slow_test.dart'], 'X');
      final out = Directory(p.join(project.path, 'testlog', 'applog_shared'));
      expect(File(p.join(out.path, 'a_test.copy')).existsSync(), isTrue);
      expect(
        File(p.join(out.path, 'slow_test.log.txt')).readAsStringSync(),
        contains('== testkit: killed after 2s without output =='),
      );
      final records = (jsonDecode(
        File(p.join(out.path, drivesRecordName)).readAsStringSync(),
      ) as List).cast<Map<String, Object?>>();
      expect(records.map((r) => r['base']), ['a_test', 'slow_test']);
      expect(records.first['exitCode'], 0);
      expect(records.first['killed'], isNull);
      expect(records.first['passed'], 1);
      expect(records.last['killed'], 'idle');

      TestRunRecording.reset();
      final none = await run([
        '--baseline',
        '--profile',
        'app',
        '--drive',
        'zzz_test.dart',
      ]);
      expect(none.success, isFalse);
      expect(driveNames('test/a_*', 'test/a_test.dart'), isTrue);
      expect(driveNames('a_test.dart', 'test/a_test.dart'), isTrue);
      expect(driveNames('b_test.dart', 'test/a_test.dart'), isFalse);
    },
  );

  test('TK-FAM-14: drive-report: the results come from the file the drive '
      'command reports to; its output, readable, stays the log; a file that '
      'wrote no report reported no test; a stage\'s output is shown '
      '[2026-12-27]', () async {
    write('drive.sh', _drive);
    write('test/a_test.dart', '');
    write('test/quiet_test.dart', '');
    write('app/.keep', '');
    write('buildkit.yaml', '''
test-profiles:
  app:
    companion-app:
      app: app
      drive: test/*_test.dart
      drive-command: >-
        case {base} in quiet*) echo quiet;; *) sh drive.sh {file} >
        {out}/{base}.result.json; echo "00:01 +1: All tests passed!";; esac
      drive-report: "{out}/{base}.result.json"
      logs: testlog/rep_{id}
      run-id: r
      stages:
        header:
          command: echo 'run {id}'
''');
    final printed = <String>[];
    final result = await runZoned(
      () => run(['--baseline', '--profile', 'app']),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => printed.add(line),
      ),
    );
    expect(
      printed,
      containsAllInOrder(['  [companion-app] stage header:', '    run r']),
    );
    expect(result.success, isFalse);
    final res = results();
    expect(res['a_test works'], 'OK');
    expect(res['companion-app > drive > test/quiet_test.dart'], 'X');
    final out = p.join(project.path, 'testlog', 'rep_r');
    expect(
      File(p.join(out, 'a_test.log.txt')).readAsStringSync().trim(),
      '00:01 +1: All tests passed!',
    );
    final records = (jsonDecode(
      File(p.join(out, drivesRecordName)).readAsStringSync(),
    ) as List).cast<Map<String, Object?>>();
    expect(records.first['passed'], 1);
    expect(records.last['passed'], 0);
  });

  test('TK-FAM-15: each driven file runs with a temp folder of its own, '
      'removed when its command ends, also when it is killed '
      '[2026-12-27]', () async {
    write('drive.sh', _drive);
    write('test/a_test.dart', '');
    write('test/slow_test.dart', '');
    write('app/.keep', '');
    write('buildkit.yaml', '''
test-profiles:
  app:
    companion-app:
      app: app
      drive: test/*_test.dart
      drive-command: >-
        echo "\$TMPDIR" >> tmpdirs.txt; touch "\$TMPDIR/leak";
        sh drive.sh {file}
      idle-timeout: 2s
''');
    await run(['--baseline', '--profile', 'app']);
    final folders = File(p.join(project.path, 'tmpdirs.txt')).readAsLinesSync();
    expect(folders, hasLength(2));
    expect(folders.toSet(), hasLength(2));
    for (final folder in folders) {
      expect(p.basename(folder), startsWith('testkit_drive.'));
      expect(Directory(folder).existsSync(), isFalse, reason: folder);
    }
    expect(
      tempFolderEnv('/x'),
      Platform.isWindows ? {'TEMP': '/x', 'TMP': '/x'} : {'TMPDIR': '/x'},
    );
  }, skip: Platform.isWindows ? 'the drive script is a POSIX shell' : false);

  test('TK-FAM-20: examples with check: exit pass on their exit code alone; '
      'files: runs one item per matched file, zones: one per zone with TZ '
      'set; timeout: fails an item that runs longer [2027-01-02]', () async {
    write('samples/01_a.dart', '');
    write('samples/02_b.dart', '');
    write('samples/helper.dart', '');
    write('buildkit.yaml', r'''
examples:
  run:
    each:
      command: "test -f {file}"
      check: exit
      files: ["samples/[0-9][0-9]_*.dart"]
    zoned:
      command: 'test "$TZ" = UTC || test "$TZ" = Asia/Tokyo'
      check: exit
      zones: [UTC, Asia/Tokyo]
    slow: {command: "sleep 5", check: exit, timeout: 1s}
    nothing: {command: "test -f {file}", check: exit, files: ["none/*.dart"]}
''');
    expect((await run(['--baseline'])).success, isFalse);
    expect(results(), {
      'example > each > samples/01_a.dart': 'OK',
      'example > each > samples/02_b.dart': 'OK',
      'example > zoned > TZ=UTC': 'OK',
      'example > zoned > TZ=Asia/Tokyo': 'OK',
      'example > slow': 'X',
      'example > nothing': 'X',
    });
  }, skip: Platform.isWindows ? 'the commands are POSIX shell' : false);

  test('TK-FAM-21: with all-skipped: fail a driven file whose every test '
      'skipped fails as drive > <file>, though the other files passed '
      '[2027-01-02]', () async {
    write('drive.sh', _drive);
    write('skipdrive.sh', _drive.replaceAll(
      '"result":"success","skipped":false',
      '"result":"success","skipped":true',
    ));
    write('test/a_test.dart', '');
    write('test/skipped_test.dart', '');
    write('app/.keep', '');
    write('buildkit.yaml', '''
test-profiles:
  app:
    all-skipped: fail
    companion-app:
      app: app
      drive: test/*_test.dart
      drive-command: >-
        case {base} in skipped*) sh skipdrive.sh {file};; *) sh drive.sh
        {file};; esac
      logs: testlog/skip_{id}
      run-id: r
''');
    expect((await run(['--baseline', '--profile', 'app'])).success, isFalse);
    final res = results();
    expect(res['a_test works'], 'OK');
    expect(res['companion-app > drive > test/skipped_test.dart'], 'X');
  }, skip: Platform.isWindows ? 'the drive script is a POSIX shell' : false);

  test('TK-FAM-22: a platform run builds a Dockerfile given as a file with '
      'its folder as the context, runs the setup commands before the '
      'command ({project} the project in the container), and with '
      'reporter: json records each test of the report; '
      'all skipped is one more failure [2027-01-02]', () async {
    // The fake docker prints a JSON report of two tests for `run`.
    write('docker.sh', '''
echo "\$@" >> "\$(dirname "\$0")/docker_calls.txt"
case "\$1" in run) cat "\$(dirname "\$0")/report.json";; esac
''');
    write('tool/Dockerfile.softhsm', 'FROM debian:bookworm-slim\n');
    final docker = p.join(project.path, 'docker.sh');
    Process.runSync('chmod', ['+x', docker]);
    String report(bool skipped) => [
      '{"protocolVersion":"0.1.1","runnerVersion":"1","pid":1,"type":"start","time":0}',
      '{"suite":{"id":0,"platform":"vm","path":"test/p_test.dart"},"type":"suite","time":0}',
      for (final (id, name) in [(1, 'signs'), (2, 'verifies')]) ...[
        '{"test":{"id":$id,"name":"$name","suiteID":0,"groupIDs":[],"metadata":{"skip":$skipped,"skipReason":null},"line":1,"column":1,"url":null},"type":"testStart","time":1}',
        '{"testID":$id,"result":"success","skipped":$skipped,"hidden":false,"type":"testDone","time":2}',
      ],
      '{"success":true,"type":"done","time":3}',
    ].join('\n');
    const target = PlatformTarget(
      os: 'linux',
      dockerfile: 'tool/Dockerfile.softhsm',
      setup: ['softhsm2-util --init-token --slot 0', 'cp -r /src/p /work'],
      command: 'cd {project} && dart test --reporter json --tags pkcs11',
      reporter: 'json',
    );
    write('report.json', report(false));
    final passed = await runPlatform(
      project.path,
      'pkcs11',
      target,
      projectKey: 'p',
      docker: docker,
    );
    expect(passed.passedTests, 2);
    expect(passed.failedTests, 0);
    final calls = File(p.join(project.path, 'docker_calls.txt'))
        .readAsLinesSync();
    expect(
      calls[0],
      endsWith(
        '-t testkit-p-pkcs11 -f ${p.join(project.path, 'tool/Dockerfile.softhsm')} '
        '${p.join(project.path, 'tool')}',
      ),
    );
    expect(
      calls[1],
      endsWith(
        'sh -c softhsm2-util --init-token --slot 0 && cp -r /src/p /work && '
        'cd /src && dart test --reporter json --tags pkcs11',
      ),
    );

    write('report.json', report(true));
    final skipped = await runPlatform(
      project.path,
      'pkcs11',
      target,
      projectKey: 'p',
      docker: docker,
    );
    expect(skipped.skippedTests, 2);
    expect(failWhenAllSkipped(skipped).failedTests, 1);
  }, skip: Platform.isWindows ? 'the fake docker is a POSIX shell' : false);

}
