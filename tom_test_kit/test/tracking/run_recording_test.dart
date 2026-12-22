/// testkit's runs in the build tools' one result format: the tests of a
/// `:baseline` / `:test` as items of the process's run record.
///
/// Test IDs: TK-RRC-1..2.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_test_kit/tom_test_kit.dart';

void main() {
  late Directory ws;
  late String project;

  setUp(() {
    TestRunRecording.reset();
    RunRecorder.takeContributed();
    ws = Directory(
      Directory.systemTemp.createTempSync('tk_rrc_').resolveSymbolicLinksSync(),
    );
    File(p.join(ws.path, 'buildkit_master.yaml')).writeAsStringSync('');
    project = p.join(ws.path, 'pkg');
    File(p.join(project, 'run_tests.sh'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(r'''
tk() { printf '{"test":"%s","result":"%s"}\n' "$1" "$2" >> "$TESTKIT_REPORT"; }
tk "TK-A-1: adds" ok
tk "TK-A-2: subtracts (FAIL)" fail
tk "TK-A-3: later" skip
''');
  });
  tearDown(() {
    TestRunRecording.reset();
    RunRecorder.takeContributed();
    ws.deleteSync(recursive: true);
  });

  const runner = CommandRunner(
    command: 'sh run_tests.sh',
    format: ReportFormat.testkit,
    origin: 'test',
  );

  test('TK-RRC-1: :baseline contributes the run record: one test item per '
      'test with its status, project scope and details; an expected failure '
      'is marked and does not fail the record [2026-12-22]', () async {
    await BaselineCommand.run(projectPath: project, runner: runner);
    final record = RunRecorder.takeContributed()!;
    expect(record.tool, 'testkit');
    expect(record.command, ':baseline');
    expect(record.root, ws.path);
    expect(record.exitCode, 0);
    final byId = {for (final i in record.items) i.id: i};
    expect(byId.keys.toSet(), {'TK-A-1', 'TK-A-2', 'TK-A-3'});
    expect(byId['TK-A-1']!.status, ResultStatus.pass);
    expect(byId['TK-A-1']!.kind, ResultItemKind.test);
    expect(byId['TK-A-1']!.scope.path, 'pkg');
    expect(byId['TK-A-1']!.test!.name, 'adds');
    expect(byId['TK-A-1']!.test!.result, 'OK');
    expect(byId['TK-A-2']!.status, ResultStatus.fail);
    expect(byId['TK-A-2']!.subStatus, ResultSubStatus.expectedFailure);
    expect(byId['TK-A-3']!.status, ResultStatus.skip);
  });

  test('TK-RRC-2: the record of several runs holds all their tests and is '
      'stored in the project\'s testlog/results/ [2026-12-22]', () async {
    await BaselineCommand.run(projectPath: project, runner: runner);
    await TestCommand.run(projectPath: project, runner: runner);
    final record = RunRecorder.takeContributed()!;
    expect(record.command, ':baseline');
    expect(record.items, hasLength(6));
    final written = const ResultStore().store(record, workspaceRoot: ws.path);
    expect(written.single, startsWith(p.join(project, 'testlog', 'results')));
    expect(const ResultStore().last(project)!.items, hasLength(6));
  });
}
