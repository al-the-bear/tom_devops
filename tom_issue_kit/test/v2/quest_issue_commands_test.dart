// issuekit: fixture-ids — the test ids in this file's sources are data.
/// The issue commands on quest items (build_tom `issues_in_quests.md` § 10),
/// each through issuekit's real parser and ToolRunner on a fixture
/// workspace: the quests `alpha` (product `parser`) and `beta`, and the
/// retired quest `gone`.
///
/// Test IDs: IK-QCMD-1..14.
@TestOn('vm')
library;

import 'dart:async';

import 'package:path/path.dart' as p;

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart'
    hide ListExecutor, SyncExecutor;
import 'package:tom_issue_kit/src/quests/quest_issue_service.dart';
import 'package:tom_issue_kit/src/services/project_ids.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';
import 'package:tom_todo_model/tom_todo_model.dart';

import '../helpers/fixtures.dart';
import '../helpers/quest_fixture.dart';

void main() {
  late QuestFixture fx;
  late QuestIssueService issues;

  setUp(() {
    fx = QuestFixture();
    issues = fx.service();
  });
  tearDown(() => fx.dispose());

  /// The project `D4SRC` (folder `d4src`) with a test file holding
  /// [tests] (`test('<id>: x', ...)`) and a baseline of [results] (test id
  /// to `OK` / `X`).
  String project(List<String> tests, [Map<String, String> results = const {}]) {
    fx.write('d4src/pubspec.yaml', 'name: d4src\n');
    fx.write('d4src/buildkit.yaml', 'project_id: D4SRC\n');
    fx.write(
      'd4src/test/a_test.dart',
      [
        'void main() {',
        for (final t in tests) "  test('$t: x', () {});",
        '}',
        '',
      ].join('\n'),
    );
    fx.write(
      'd4src/testlog/baseline_1209_1000.csv',
      [
        'ID,Groups,Description,Baseline [12-09 10:00]',
        for (final MapEntry(:key, :value) in results.entries) '$key,,x,$value',
        '',
      ].join('\n'),
    );
    return p.join(fx.root.path, 'd4src');
  }

  /// Runs issuekit; what it printed and reported, and its result.
  Future<(String, ToolResult)> run(
    List<String> args, {
    ProjectIdResolver? projects,
  }) async {
    final out = StringBuffer();
    final result = await runZoned(
      () => ToolRunner(
        tool: issuekitTool,
        executors: createIssuekitExecutors(
          service: MockTestWorkflowService(),
          issues: (_) => issues,
          projects: projects,
          projectFolders: (_) async => {'D4SRC': p.join(fx.root.path, 'd4src')},
        ),
      ).run([...args, '-R', fx.root.path, '-s', fx.root.path]),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => out.writeln(line),
      ),
    );
    final reported = [
      for (final r in result.itemResults) ...[?r.message, ?r.error],
      ?result.errorMessage,
    ];
    return ('$out${reported.join('\n')}', result);
  }

  /// Creates an issue with `:new`; its id.
  Future<String> newIssue(List<String> args) async {
    final (out, result) = await run([':new', ...args]);
    expect(result.success, isTrue, reason: out);
    fx.now = fx.now.add(const Duration(seconds: 1));
    return RegExp(r'Created issue (\S+):').firstMatch(out)!.group(1)!;
  }

  test('IK-QCMD-1: :new needs a quest, writes the product\'s file, and '
      'refuses an unknown product [2026-12-09]', () async {
    final (noQuest, r1) = await run([':new', 'Crash']);
    expect(r1.success, isFalse);
    expect(noQuest, contains('--quest'));
    final id = await newIssue([
      'Crash',
      '--quest',
      'alpha',
      '--product',
      'parser',
      '--severity',
      'high',
      '--symptom',
      'It crashes',
      '--tags',
      'parser,crash',
      '--by',
      'agent',
    ]);
    final i = issues.get(id);
    expect(i.product, 'parser');
    expect(i.item.description, 'It crashes');
    expect(i.item.tags, ['parser', 'crash']);
    expect(i.flow!.history.single.by, 'agent');
    final (bad, r2) = await run([
      ':new',
      'X',
      '--quest',
      'alpha',
      '--product',
      'lexer',
    ]);
    expect(r2.success, isFalse);
    expect(bad, contains('has no product "lexer"'));
    final (dry, r3) = await run([':new', 'Y', '--quest', 'beta', '-n']);
    expect(r3.success, isTrue);
    expect(dry, contains('[DRY RUN] Would create issue "Y" in quest beta'));
    expect(issues.issues(quest: 'beta'), isEmpty);
  });

  test('IK-QCMD-2: the transition commands move the flow; a move the flow '
      'refuses fails with its reason [2026-12-09]', () async {
    final id = await newIssue(['Leak', '--quest', 'beta']);
    final (refused, r) = await run([':close', id]);
    expect(r.success, isFalse);
    expect(refused, contains('no transition from "new" to "closed"'));
    for (final (cmd, status) in [
      ('analyze', 'analyzed'),
      ('testing', 'testing'),
    ]) {
      final (out, result) = await run([':$cmd', id]);
      if (cmd == 'testing') {
        expect(result.success, isFalse, reason: 'analyzed → testing: $out');
        continue;
      }
      expect(result.success, isTrue, reason: out);
      expect(issues.get(id).status, status);
    }
    await run([':assign', id, '--project', 'D4SRC', '--module', 'parser']);
    project(['$id-PAR-1'], {'$id-PAR-1': 'OK/OK'});
    for (final (cmd, status) in [
      ('block', 'blocked'),
      ('testing', 'testing'),
      ('verify', 'verifying'),
    ]) {
      final (out, result) = await run([':$cmd', id, '--note', 'step $cmd']);
      expect(result.success, isTrue, reason: out);
      expect(out, contains('→ $status'));
      expect(issues.get(id).status, status);
    }
    final (agent, ra) = await run([':resolve', id, '--by', 'agent']);
    expect(ra.success, isFalse);
    expect(agent, contains('not by an agent'));
    final (_, rr) = await run([':resolve', id, '--fix', 'Null check added']);
    expect(rr.success, isTrue);
    final (_, rc) = await run([':close', id]);
    expect(rc.success, isTrue);
    final closed = issues.get(id);
    expect(closed.status, 'closed');
    expect(closed.item.status, TomTodoStatus.completed);
    expect(closed.issue.resolution, 'Null check added');
    expect(closed.item.notes, contains('(user): step block'));
    final (bad, rb) = await run([':status', id, 'testing', '--by', 'robot']);
    expect(rb.success, isFalse);
    expect(bad, contains('Unknown --by "robot"'));
  });

  test('IK-QCMD-3: :duplicate names its original, :wontfix ends the issue, '
      ':status moves by name [2026-12-09]', () async {
    final a = await newIssue(['A', '--quest', 'beta']);
    final b = await newIssue(['B', '--quest', 'beta']);
    final c = await newIssue(['C', '--quest', 'beta']);
    final (missing, r1) = await run([':duplicate', b]);
    expect(r1.success, isFalse);
    expect(missing, contains('--of'));
    final (_, r2) = await run([':duplicate', b, '--of', a]);
    expect(r2.success, isTrue);
    expect(issues.get(b).issue.duplicateOf, a);
    expect(issues.get(b).item.status, TomTodoStatus.cancelled);
    final (_, r3) = await run([':wontfix', c, '--note', 'works as specified']);
    expect(r3.success, isTrue);
    expect(issues.get(c).status, 'wontfix');
    final (out, r4) = await run([':status', a, 'assigned']);
    expect(r4.success, isTrue, reason: out);
    expect(out, contains('$a: new → assigned'));
  });

  test('IK-QCMD-4: :archive moves ended issues; :reopen brings an archived '
      'one back to its live file [2026-12-09]', () async {
    final open = await newIssue(['Open', '--quest', 'alpha']);
    final ended = await newIssue([
      'Ended',
      '--quest',
      'alpha',
      '--product',
      'parser',
    ]);
    await run([':wontfix', ended]);
    final (dry, _) = await run([':archive', '--quest', 'alpha', '-n']);
    expect(dry, contains('Would archive 1 issue(s): $ended'));
    final (out, result) = await run([':archive', '--quest', 'alpha']);
    expect(result.success, isTrue, reason: out);
    expect(out, contains('Archived 1 issue(s): $ended'));
    expect(
      fx.read('_ai/quests/alpha/issues-archived.parser.alpha.todo.yaml'),
      contains(ended),
    );
    final (notEnded, r2) = await run([':archive', open]);
    expect(r2.success, isFalse);
    expect(notEnded, contains('only a closed, duplicate or wontfix issue'));
    final (listed, _) = await run([':list', '--quest', 'alpha', '--all']);
    expect(listed, isNot(contains('Ended')));
    final (withArchive, _) = await run([':list', '--all', '--archived']);
    expect(withArchive, contains('Ended'));
    final (_, r3) = await run([':reopen', ended, '--note', 'not intended']);
    expect(r3.success, isTrue);
    expect(issues.get(ended).archived, isFalse);
    expect(issues.get(ended).status, 'new');
  });

  test('IK-QCMD-5: :show prints the item, also an archived one, and names a '
      'retired quest\'s id [2026-12-09]', () async {
    final id = await newIssue([
      'Crash',
      '--quest',
      'alpha',
      '--context',
      'in CI',
      '--expected',
      'no crash',
    ]);
    await run([':assign', id, '--project', 'D4SRC', '--module', 'parser']);
    await run([':link', id, '--candidate', 'alpha/04_cand_alix-crash']);
    final (out, result) = await run([':show', id]);
    expect(result.success, isTrue, reason: out);
    expect(out, contains('$id: Crash'));
    expect(out, contains('Status: assigned (in-progress)'));
    expect(out, contains('Context: in CI'));
    expect(out, contains('Candidate: alpha/04_cand_alix-crash'));
    expect(out, contains('D4SRC (parser) — no test yet'));
    expect(out, contains('History:'));
    final (retired, r2) = await run([':show', 'GON-aliolU']);
    expect(r2.success, isTrue);
    expect(retired, contains('belongs to the retired quest gone'));
    final (unknown, r3) = await run([':show', 'ZZ-aliolU']);
    expect(r3.success, isFalse);
    expect(unknown, contains('no quest has the key ZZ'));
  });

  test('IK-QCMD-6: :move-issue moves between a product\'s file and the '
      'quest\'s own [2026-12-09]', () async {
    final id = await newIssue(['Move', '--quest', 'alpha']);
    final (none, r0) = await run([':move-issue', id]);
    expect(r0.success, isFalse);
    expect(none, contains('--product <product> or --own'));
    final (out, r1) = await run([':move-issue', id, '--product', 'parser']);
    expect(r1.success, isTrue, reason: out);
    expect(out, contains('issues.parser.alpha.todo.yaml'));
    final (_, r2) = await run([':move-issue', id, '--own']);
    expect(r2.success, isTrue);
    expect(issues.get(id).product, isNull);
  });

  test('IK-QCMD-7: :rename-issue renames and refuses a taken id '
      '[2026-12-09]', () async {
    final a = await newIssue(['A', '--quest', 'beta']);
    final b = await newIssue(['B', '--quest', 'beta']);
    final (taken, r1) = await run([':rename-issue', a, b]);
    expect(r1.success, isFalse);
    expect(taken, contains('is taken'));
    final (out, r2) = await run([':rename-issue', a, '${a}k']);
    expect(r2.success, isTrue, reason: out);
    expect(issues.get('${a}k').item.notes, contains('renamed from $a'));
  });

  test('IK-QCMD-8: :link records the candidate and change items '
      '[2026-12-09]', () async {
    final id = await newIssue(['Link', '--quest', 'alpha']);
    final (none, r0) = await run([':link', id]);
    expect(r0.success, isFalse);
    expect(none, contains('--candidate or a --change-item'));
    final (out, r1) = await run([
      ':link',
      id,
      '--change-item',
      'parser@1.2.0#CHI-ITEM-4',
    ]);
    expect(r1.success, isTrue, reason: out);
    expect(issues.get(id).issue.changeItems, ['parser@1.2.0#CHI-ITEM-4']);
  });

  test('IK-QCMD-9: :list filters by status, severity, product and tags, and '
      'hides ended issues unless --all [2026-12-09]', () async {
    final a = await newIssue([
      'Alpha crash',
      '--quest',
      'alpha',
      '--severity',
      'high',
      '--tags',
      'crash',
    ]);
    final b = await newIssue([
      'Parser hang',
      '--quest',
      'alpha',
      '--product',
      'parser',
    ]);
    await newIssue(['Beta leak', '--quest', 'beta']);
    await run([':wontfix', b]);
    final (all, _) = await run([':list']);
    expect(all, contains('Alpha crash'));
    expect(all, contains('Beta leak'));
    expect(all, isNot(contains('Parser hang')));
    final (high, _) = await run([':list', '--severity', 'high']);
    expect(high, contains(a));
    expect(high, isNot(contains('Beta leak')));
    final (product, _) = await run([':list', '--product', 'parser', '--all']);
    expect(product, contains('Parser hang'));
    expect(product, isNot(contains('Alpha crash')));
    final (tagged, _) = await run([':list', '--tags', 'crash']);
    expect(tagged, contains('Alpha crash'));
    expect(tagged, isNot(contains('Beta leak')));
    final (byState, _) = await run([':list', '--state', 'wontfix']);
    expect(byState, contains('Parser hang'));
  });

  test('IK-QCMD-10: :validate reports the issue findings after the '
      'traversal, with the project ids of the projects it visited '
      '[2026-12-09]', () async {
    await newIssue(['A', '--quest', 'alpha']);
    fx.write('tom_beta/pubspec.yaml', 'name: tom_beta\n');
    fx.write('tom_beta/buildkit.yaml', 'project_id: BET\n');
    final (out, result) = await run([':validate']);
    expect(result.success, isFalse, reason: out);
    expect(out, contains('key-is-project BET'));
    fx.write('tom_beta/buildkit.yaml', 'project_id: TBETA\n');
    final (clean, r2) = await run([':validate']);
    expect(r2.success, isTrue, reason: clean);
    expect(
      clean,
      contains(
        'the issue files, ids, quest keys, incoming repositories and test ids are in order',
      ),
    );
    expect(clean, contains('not listed (no GitHub token)'));
  });

  test('IK-QCMD-11: :testing needs a full test of the issue, :verify every '
      'one passing; the moves are the tool\'s [2026-12-09]', () async {
    final id = await newIssue(['Crash', '--quest', 'alpha']);
    await run([':status', id, 'assigned']);
    final (none, r0) = await run([':testing', id]);
    expect(r0.success, isFalse);
    expect(none, contains('has no test entries'));
    await run([':assign', id, '--project', 'D4SRC']);

    project([id]);
    final (stub, r1) = await run([':testing', id]);
    expect(r1.success, isFalse);
    expect(stub, contains('$id has no full test in D4SRC'));

    project(['$id-PAR-1', '$id-PAR-2'], {'$id-PAR-1': 'OK/OK'});
    final (moved, r2) = await run([':testing', id]);
    expect(r2.success, isTrue, reason: moved);
    expect(moved, contains('Full test $id-PAR-1, $id-PAR-2 found'));
    expect(issues.get(id).flow!.history.last.by, 'tool');

    final (notAll, r3) = await run([':verify', id]);
    expect(r3.success, isFalse);
    expect(notAll, contains('$id-PAR-2 not run'));

    project(
      ['$id-PAR-1', '$id-PAR-2'],
      {'$id-PAR-1': 'OK/OK', '$id-PAR-2': 'X/OK'},
    );
    final (fails, r4) = await run([':verify', id]);
    expect(r4.success, isFalse);
    expect(fails, contains('$id-PAR-2 fails'));

    project(
      ['$id-PAR-1', '$id-PAR-2'],
      {'$id-PAR-1': 'OK/OK', '$id-PAR-2': 'OK/X'},
    );
    final (verified, r5) = await run([':verify', id]);
    expect(r5.success, isTrue, reason: verified);
    expect(issues.get(id).status, 'verifying');
    expect(issues.get(id).item.notes, contains('All 2 test(s) pass'));
  });

  test('IK-QCMD-12: :assign --spec-sections records the specification '
      'sections, :show prints them [2026-12-09]', () async {
    final id = await newIssue(['Crash', '--quest', 'alpha']);
    await run([
      ':assign',
      id,
      '--project',
      'D4SRC',
      '--spec-sections',
      'CLAR-PARSE-3,CLAR-PARSE-4',
    ]);
    await run([
      ':assign',
      id,
      '--project',
      'D4SRC',
      '--spec-sections',
      'CLAR-PARSE-4,CLAR-LEX-1',
    ]);
    expect(issues.get(id).issue.tests.single['spec_sections'], [
      'CLAR-PARSE-3',
      'CLAR-PARSE-4',
      'CLAR-LEX-1',
    ]);
    final (out, _) = await run([':show', id]);
    expect(
      out,
      contains(
        'Specification sections: CLAR-PARSE-3, CLAR-PARSE-4, CLAR-LEX-1',
      ),
    );
  });

  test('IK-QCMD-13: :scan --update writes the entries\' ids and scanned, '
      'adds an entry for a project whose tests name the issue; '
      '--missing-tests lists the entries without a full test '
      '[2026-12-09]', () async {
    final a = await newIssue(['A', '--quest', 'alpha']);
    final b = await newIssue(['B', '--quest', 'alpha']);
    final c = await newIssue(['C', '--quest', 'alpha']);
    await run([':assign', b, '--project', 'D4SRC']);
    await run([':assign', c, '--project', 'D4SRC']);
    project(['$a-PAR-2', '$a-PAR-1', b]);

    final (missing, _) = await run([':scan', '--missing-tests']);
    expect(missing, contains('Missing tests (2):'));
    expect(missing, contains('$b D4SRC: stub only (assigned)'));
    expect(missing, contains('$c D4SRC: no test (assigned)'));

    final (dry, _) = await run([':scan', '--update', '-n']);
    expect(dry, contains('Would update the test entries of 3 issue(s)'));
    expect(issues.get(a).issue.tests, isEmpty);

    final (out, r) = await run([':scan', '--update']);
    expect(r.success, isTrue, reason: out);
    expect(out, contains('$a — D4SRC: $a-PAR-1, $a-PAR-2'));
    final entry = issues.get(a).issue.tests.single;
    expect(entry['project'], 'D4SRC');
    expect(entry['ids'], ['$a-PAR-1', '$a-PAR-2']);
    expect(entry['scanned'], isA<String>());
    expect(issues.get(b).issue.tests.single['ids'], [b]);
    expect(issues.get(c).issue.tests.single['ids'], isEmpty);
    final (show, _) = await run([':show', a]);
    expect(show, contains('D4SRC: $a-PAR-1, $a-PAR-2 (scanned '));
  });

  test('IK-QCMD-14: :rename-issue rewrites the tests\' ids in code and in '
      'the entries [2026-12-09]', () async {
    final a = await newIssue(['A', '--quest', 'alpha']);
    await run([':assign', a, '--project', 'D4SRC']);
    final folder = project([a, '$a-PAR-1', '${a}x-PAR-1']);
    await run([':scan', '--update']);

    final (dry, _) = await run([':rename-issue', a, '${a}k', '-n']);
    expect(dry, contains('$a-PAR-1 → ${a}k-PAR-1'));

    final (out, r) = await run([':rename-issue', a, '${a}k']);
    expect(r.success, isTrue, reason: out);
    expect(out, contains('Rewrote 2 test id(s) in 1 file(s)'));
    final source = fx.read(
      p.relative(p.join(folder, 'test', 'a_test.dart'), from: fx.root.path),
    );
    expect(source, contains("test('${a}k: x'"));
    expect(source, contains("test('${a}k-PAR-1: x'"));
    expect(source, contains("test('${a}x-PAR-1: x'"), reason: 'another issue');
    expect(issues.get('${a}k').issue.tests.single['ids'], [
      '${a}k',
      '${a}k-PAR-1',
    ]);
  });
}
