/// testkit's per-file runner (`testkit: each:` of buildkit.yaml): after
/// `build:`, each entry runs its command once per file its globs match (or
/// once), one test per run, passed when it exits 0.
///
/// Test IDs: TK-EF-1..5.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_test_kit/tom_test_kit.dart';

void main() {
  late Directory project;

  setUp(() {
    project = Directory(
      Directory.systemTemp.createTempSync('tk_ef_').resolveSymbolicLinksSync(),
    );
  });
  tearDown(() => project.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(project.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  ProjectTestRunner resolve([List<RunFolder> natures = const []]) =>
      ProjectTestRunner.resolve(project.path, natures);

  Map<String, String> results(TestRunResults r) => {
    for (final e in r.entries)
      e.fullDescription: r.run.getResult(e.fullDescription).name,
  };

  test('TK-EF-1: each: is the runner, its entries read; a bad section is '
      'refused, naming what is wrong', () {
    write('buildkit.yaml', '''
testkit:
  build: make
  env: {A: b}
  each:
    - files: tests/*.py
      command: python3 {file}
    - files: [dist/tests/*.js]
      command: node {file}
      name: tests/{file-name}.ts
    - {command: make test, name: tests/conformance.c}
''');
    final runner = resolve() as EachFileRunner;
    expect(runner.build, 'make');
    expect(runner.env, {'A': 'b'});
    expect(runner.entries.map((e) => e.files), [
      ['tests/*.py'],
      ['dist/tests/*.js'],
      <String>[],
    ]);
    expect(runner.entries.map((e) => e.name), [
      '{file}',
      'tests/{file-name}.ts',
      'tests/conformance.c',
    ]);
    expect(runner.selectsTestsByName, isFalse);
    expect(runner.label, contains('tests/*.py'));
    for (final (yaml, reason) in [
      ('  command: x\n  each: [{command: y, name: y}]', 'command'),
      ('  runner: pytest\n  each: [{command: y, name: y}]', 'runner'),
      ('  each: []', 'non-empty list'),
      ('  each: [{files: a}]', 'needs a command:'),
      ('  each: [{command: y}]', 'needs a name:'),
      ('  each: [{command: y, name: y, report: tap}]', 'unknown key report'),
      ('  each: [{command: y, files: 3}]', 'a glob or a list'),
      ('  build: [a, b]\n  each: [{command: y, name: y}]', 'build:'),
    ]) {
      write('buildkit.yaml', 'testkit:\n$yaml\n');
      final refused = resolve();
      expect(refused, isA<RunnerUnavailable>(), reason: yaml);
      expect((refused as RunnerUnavailable).reason, contains(reason));
    }
  });

  test(
    'TK-EF-2: the build runs first, then one test per file and one per '
    'entry without files:, named by name:, with env: and {file-name}',
    () async {
      write('tests/a_test.sh', 'exit 0\n');
      write('tests/b_test.sh', 'echo "B is red"; exit 3\n');
      write('tests/c test.sh', 'test "\$GREETING" = hello\n');
      write('buildkit.yaml', '''
testkit:
  build: echo built > built.txt
  env: {GREETING: hello}
  each:
    - files: tests/*.sh
      command: test -f built.txt && sh {file}
      name: tests/{file-name}.shell
    - {command: echo once, name: the once test}
''');
      final run = await resolve().run(projectPath: project.path);
      expect(results(run!), {
        'tests/a_test.shell': 'ok',
        'tests/b_test.shell': 'fail',
        'tests/c test.shell': 'ok',
        'the once test': 'ok',
      });
      expect(run.exitCode, 3);
      expect(
        run.rawOutput,
        containsAllInOrder(['=== tests/b_test.shell', 'B is red']),
      );
    },
  );

  test('TK-EF-3: a failing build and a glob that matches no file run no '
      'test', () async {
    write('buildkit.yaml', '''
testkit:
  build: exit 2
  each: [{command: echo x, name: x}]
''');
    expect(await resolve().run(projectPath: project.path), isNull);
    write('buildkit.yaml', '''
testkit:
  each:
    - files: [tests/*.none]
      command: echo {file}
''');
    final runner = resolve();
    expect(runner, isA<EachFileRunner>());
    expect(await runner.run(projectPath: project.path), isNull);
  });

  test('TK-EF-4: each: wins over the test: step and a Dart project\'s '
      'dart test', () {
    write('buildkit.yaml', '''
test: sh run_tests.sh
testkit:
  each: [{command: echo x, name: x}]
''');
    expect(resolve(), isA<EachFileRunner>());
    expect(
      resolve([
        DartProjectFolder(FsFolder(path: project.path), projectName: 'x'),
      ]),
      isA<EachFileRunner>(),
    );
  });

  test('TK-EF-5: a tester with each: runs after the project\'s runner, its '
      'runs recorded in the same run; build: and env: go with each:', () async {
    write('run_tests.sh', '''
printf '{"test":"unit","result":"ok"}\\n' >> "\$TESTKIT_REPORT"
''');
    write('examples/a.sh', 'test "\$WHO" = sample\n');
    write('examples/b.sh', 'exit 1\n');
    write('buildkit.yaml', '''
test: sh run_tests.sh
testkit:
  testers:
    - name: samples
      build: echo built
      env: {WHO: sample}
      each:
        - files: examples/*.sh
          command: sh {file}
''');
    final runner = resolve() as CompositeRunner;
    expect(runner.testers.single.each, isA<EachFileRunner>());
    final run = await runner.run(projectPath: project.path);
    expect(results(run!), {
      'unit': 'ok',
      'examples/a.sh': 'ok',
      'examples/b.sh': 'fail',
    });
    for (final (tester, reason) in [
      ('{name: x, command: y, each: [{command: z, name: z}]}', 'either'),
      ('{name: x, command: y, build: b}', 'build: and env: go with each:'),
      ('{name: x, report: tap, each: [{command: z, name: z}]}', 'exit codes'),
      ('{name: x, each: [{command: z}]}', 'needs a name:'),
    ]) {
      write('buildkit.yaml', 'testkit:\n  testers:\n    - $tester\n');
      final refused = resolve();
      expect(refused, isA<RunnerUnavailable>(), reason: tester);
      expect((refused as RunnerUnavailable).reason, contains(reason));
    }
  });
}
