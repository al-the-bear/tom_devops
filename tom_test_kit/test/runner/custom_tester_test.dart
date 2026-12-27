/// Custom testers (`testkit: testers:` of buildkit.yaml): external test
/// programs run after the project's runner, their results recorded in the
/// same run, in the same format as the project's own tests.
///
/// Test IDs: TK-CT-1..4.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_test_kit/tom_test_kit.dart';

/// A test script in testkit's line protocol: `<name> <result>` per argument
/// pair.
String _script(List<(String, String)> tests) => [
  r'''tk() { printf '{"test":"%s","result":"%s"}\n' "$1" "$2" >> "$TESTKIT_REPORT"; }''',
  for (final (name, result) in tests)
    'echo "running $name"; tk "$name" $result',
].join('\n');

void main() {
  late Directory project;
  late FsFolder folder;

  setUp(() {
    project = Directory(
      Directory.systemTemp.createTempSync('tk_ct_').resolveSymbolicLinksSync(),
    );
    folder = FsFolder(path: project.path);
  });
  tearDown(() => project.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(project.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  List<RunFolder> make() => [
    CFolder(
      folder,
      buildSystem: NativeBuildSystem.make,
      projectFile: 'Makefile',
    ),
  ];

  test('TK-CT-1: testers: adds testers after the project\'s runner; a '
      'project without one runs only its testers; a bad entry is refused', () {
    write('buildkit.yaml', '''
test: sh run_tests.sh
testkit:
  testers:
    - {name: golden, command: sh golden.sh, report: tap}
    - {name: conformance, tool: conformance, args: ["{report}"]}
''');
    final both = ProjectTestRunner.resolve(project.path, make());
    expect(both, isA<CompositeRunner>());
    final composite = both as CompositeRunner;
    expect(composite.primary, isA<CommandRunner>());
    expect(composite.testers.map((t) => t.name), ['golden', 'conformance']);
    expect(composite.testers.first.format, ReportFormat.tap);
    expect(composite.testers.last.args, ['{report}']);
    expect(composite.selectsTestsByName, isFalse);
    expect(composite.label, contains('+ tester golden + tester conformance'));
    write('buildkit.yaml', '''
testkit:
  testers:
    - {name: only, command: sh only.sh}
''');
    final only =
        ProjectTestRunner.resolve(project.path, const []) as CompositeRunner;
    expect(only.primary, isNull);
    for (final (bad, reason) in [
      ('- {name: x}', 'either tool:, command: or each:'),
      ('- {name: x, tool: a, command: b}', 'either tool:, command: or each:'),
      ('- {command: b}', 'a tester has a name'),
      ('- {name: x, command: b, report: xunit}', 'unknown report'),
      ('- {name: x, command: b, args: [a]}', 'args: goes with tool:'),
      ('- {name: x, command: b}\n    - {name: x, command: c}', 'taken twice'),
    ]) {
      write('buildkit.yaml', 'testkit:\n  testers:\n    $bad\n');
      expect(
        (ProjectTestRunner.resolve(project.path, make()) as RunnerUnavailable)
            .reason,
        contains(reason),
        reason: bad,
      );
    }
  });

  test('TK-CT-2: :baseline records the project\'s tests and a command '
      'tester\'s in one run; a name both report is qualified by the tester; '
      'each output is kept on its own', () async {
    write('run_tests.sh', _script([('tests/a_test.sh', 'ok')]));
    write(
      'golden.sh',
      _script([('tests/a_test.sh', 'ok'), ('golden/logo', 'fail')]),
    );
    write('buildkit.yaml', '''
test: sh run_tests.sh
testkit:
  testers:
    - {name: golden, command: sh golden.sh}
''');
    final runner = ProjectTestRunner.resolve(project.path, make());
    // golden/logo fails: the baseline records it and says so.
    expect(
      await BaselineCommand.run(projectPath: project.path, runner: runner),
      isFalse,
    );
    final tracking = TrackingFile.load(findLatestTrackingFile(project.path)!)!;
    expect(tracking.entries.keys.toSet(), {
      'tests/a_test.sh',
      'golden > tests/a_test.sh',
      'golden/logo',
    });
    expect(tracking.runs.single.getResult('golden/logo'), TestResult.fail);
    expect(
      File(
        p.join(project.path, 'testlog', 'last_testrun.txt'),
      ).readAsStringSync(),
      allOf(contains('running tests/a_test.sh'), isNot(contains('golden'))),
    );
    expect(
      File(
        p.join(project.path, 'testlog', 'last_tester_golden.txt'),
      ).readAsStringSync(),
      contains('running golden/logo'),
    );
  });

  test('TK-CT-3: a tool: tester is the project\'s own program, compiled AOT '
      'by the build tools\' cache; its failing test fails :test', () async {
    write('buildkit_master.yaml', '');
    write('pkg/pubspec.yaml', 'name: pkg\nenvironment:\n  sdk: ^3.5.0\n');
    write('pkg/tool/conformance.dart', r'''
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final fail = Platform.environment['CONFORMANCE_FAIL'] == '1';
  File(args.first).writeAsStringSync([
    jsonEncode({'test': 'conformance: parse', 'result': 'ok'}),
    jsonEncode({'test': 'conformance: emit', 'result': fail ? 'fail' : 'ok'}),
  ].join('\n'));
}
''');
    write('pkg/buildkit.yaml', '''
project_id: PKG
tools:
  conformance: {entry: tool/conformance.dart}
testkit:
  testers:
    - {name: conformance, tool: conformance, args: ["{report}"]}
''');
    final pkg = p.join(project.path, 'pkg');
    final runner = ProjectTestRunner.resolve(pkg, const []);
    expect(await BaselineCommand.run(projectPath: pkg, runner: runner), isTrue);
    expect(
      File(
        p.join(
          project.path,
          '.dart_tool/buildkit/tools/PKG/conformance/conformance',
        ),
      ).existsSync(),
      isTrue,
    );
    final tracking = TrackingFile.load(findLatestTrackingFile(pkg)!)!;
    expect(tracking.entries.keys.toSet(), {
      'conformance: parse',
      'conformance: emit',
    });
    // The compiled program from the cache, run with its failure switched
    // on: the failing test fails :test.
    final failing = CompositeRunner(null, [
      const TesterSpec(
        name: 'conformance',
        command:
            'CONFORMANCE_FAIL=1 ../.dart_tool/buildkit/tools/PKG/conformance/conformance {report}',
      ),
    ]);
    expect(await TestCommand.run(projectPath: pkg, runner: failing), isFalse);
    final after = TrackingFile.load(findLatestTrackingFile(pkg)!)!;
    expect(after.runs.last.getResult('conformance: emit'), TestResult.fail);
  });

  test('TK-CT-4: merging: counts summed, the first failing exit code, the '
      'base\'s raw output kept, diagnostics named by tester', () {
    TestRunResults results(Map<String, TestResult> tests, {int exit = 0}) {
      final c = ResultCollector();
      for (final e in tests.entries) {
        c.add(ReportedTest(name: e.key, result: e.value));
      }
      return c.build(
        rawOutput: ['base output'],
        rawOutputName: 'last_testrun.json',
        exitCode: exit,
        diagnostic: tests.isEmpty ? 'nothing ran' : null,
      );
    }

    final merged = mergeTesterResults(
      results({'a': TestResult.ok, 'b': TestResult.skip}),
      [
        ('one', results({'a': TestResult.fail, 'c': TestResult.ok}, exit: 3)),
        ('two', results(const {}, exit: 1)),
      ],
    );
    expect(merged.totalTests, 4);
    expect(merged.passedTests, 2);
    expect(merged.failedTests, 1);
    expect(merged.skippedTests, 1);
    expect(merged.run.results['one > a'], TestResult.fail);
    expect(merged.exitCode, 3);
    expect(merged.rawOutput, ['base output']);
    expect(merged.rawOutputName, 'last_testrun.json');
    expect(merged.diagnostic, contains('tester two:\nnothing ran'));
    final alone = mergeTesterResults(null, [
      ('one', results({'x': TestResult.ok})),
    ]);
    expect(alone.rawOutput, ['=== tester one', 'base output']);
  });
}
