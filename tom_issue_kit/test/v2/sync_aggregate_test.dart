// issuekit: fixture-ids — the test ids in this file's sources are data.
/// `:sync` and `:aggregate` across projects: the real scanner on a temporary
/// workspace with an `_ai` folder (the quest `alpha`, key `AL`), each command
/// run through issuekit's ToolRunner traversal; `:snapshot` on IssueService
/// over tom_github_api's FakeGitHubServer.
///
/// `:sync` reads each issue item's flow status and suggests only the moves
/// the tests call for: a regression of a `resolved` or `closed` issue
/// (reopened, an archived one moved back to its live file), `testing` for an
/// `assigned` issue with a full test, `verifying` for an issue in `testing`
/// whose tests all pass; `--auto` makes them, by the tool. `:aggregate` merges the baselines'
/// runs into the consolidated baseline and writes it, with the regression
/// report, into the tests clone. `:snapshot` writes the trackers' issues
/// there, in the form `:import` reads back.
///
/// Test IDs: IK-SYN-1..6, IK-AGG-1..5, IK-SNP-1..3.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart'
    hide ListExecutor, SyncExecutor;
import 'package:tom_github_api/testing.dart';
import 'package:tom_github_api/tom_github_api.dart';
import 'package:tom_issue_kit/src/quests/issue_flow.dart';
import 'package:tom_issue_kit/src/quests/quest_issue_service.dart';
import 'package:tom_issue_kit/src/services/issue_service.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';

const _issues = 'o/issues';

void main() {
  late Directory ws;
  late FakeGitHubServer server;
  late IssueService service;

  void write(String rel, String text) => File(p.join(ws.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// Seeds issue [number] with [labels].
  void issue(int number, Set<String> labels, {String state = 'open'}) {
    server.repo(_issues).nextIssueNumber = number;
    server.seedIssue(
      _issues,
      title: 'Issue $number',
      labels: labels,
      state: state,
    );
  }

  setUp(() {
    ws = Directory(
      Directory.systemTemp
          .createTempSync('ik_sync_agg_')
          .resolveSymbolicLinksSync(),
    );
    write('buildkit_master.yaml', '');
    write('_ai/quests/alpha/quest.yaml', 'type: folder\nkey: AL\n');
    write('alpha/pubspec.yaml', 'name: alpha\n');
    write('alpha/buildkit.yaml', 'project_id: AL\n');
    write('alpha/test/a_test.dart', '''
void main() {
  test('AL-alfkAB-X-1: one passes again', () {});
  test('AL-alfkAC-X-2: two fails', () {});
  test('AL-alfkAD-X-3: three passes', () {});
  test('AL-alfkAE-X-4: four, new failure', () {});
  test('AL-alfkAF: five is a stub', () {});
}
''');
    write('alpha/testlog/baseline_0211_0800.csv', '''
ID,Groups,Description,Baseline [02-10 08:00],[02-11 08:00]
AL-alfkAB-X-1,,one passes again,X/OK,OK/OK
AL-alfkAC-X-2,,two fails,OK/OK,X/OK
AL-alfkAD-X-3,,three passes,OK/OK,OK/OK
AL-alfkAE-X-4,,"four, new failure",,X/OK

''');
    write('beta/go.mod', 'module example.com/beta\n');
    write('beta/buildkit.yaml', 'project_id: BE\n');
    write(
      'beta/b_test.go',
      'package beta\n\n// test-id: AL-alfkAD-Y-1\nfunc TestY(t *testing.T) {}\n',
    );
    write('beta/testlog/baseline_0211_0900.csv', '''
ID,Groups,Description,Baseline [02-11 09:00]
,example.com/beta,TestY,OK/OK

''');
    server = FakeGitHubServer();
    service = IssueService(
      client: GitHubApiClient(token: 'x', httpClient: server.client),
      issuesRepo: _issues,
      testsRepo: 'o/tests',
    );
  });
  tearDown(() => ws.deleteSync(recursive: true));

  /// Runs issuekit over the workspace; what it printed and its result.
  Future<(String, ToolResult)> run(
    List<String> args, {
    String? testsClone,
  }) async {
    final out = StringBuffer();
    final result = await runZoned(
      () => ToolRunner(
        tool: issuekitTool,
        executors: createIssuekitExecutors(
          service: service,
          testsClone: testsClone,
        ),
      ).run([...args, '-R', ws.path, '-s', ws.path]),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => out.writeln(line),
      ),
    );
    return (out.toString(), result);
  }

  /// The issues of the workspace, created at [at].
  QuestIssueService quests([DateTime? at]) => QuestIssueService(
    aiRoot: p.join(ws.path, '_ai'),
    clock: () => at ?? DateTime.utc(2026, 12, 9),
  );

  /// Creates the issue `AL-alfkA<T[second]>` (created 2026-12-06 10:00:<second>
  /// UTC) and moves it along [path] by the user.
  Future<String> issueAt(int second, List<String> path) async {
    final service = quests(DateTime.utc(2026, 12, 6, 10, 0, second));
    final id = (await service.create(
      quest: 'alpha',
      title: 'Issue $second',
    )).id;
    for (final to in path) {
      await service.transition(id, to);
    }
    return id;
  }

  const toTesting = ['assigned', 'testing'];
  const toResolved = ['assigned', 'testing', 'verifying', 'resolved'];

  group('IK-SYN: :sync [2026-12-09]', () {
    setUp(() async {
      expect(await issueAt(1, toTesting), 'AL-alfkAB');
      expect(await issueAt(2, toResolved), 'AL-alfkAC');
      expect(await issueAt(3, toTesting), 'AL-alfkAD');
      expect(await issueAt(4, ['assigned']), 'AL-alfkAE');
    });

    test('IK-SYN-1: the report suggests only the moves the tests call '
        'for', () async {
      final (out, result) = await run([':sync']);

      expect(result.success, isTrue, reason: out);
      expect(out, contains('Sync Report'));
      expect(
        out,
        matches(
          RegExp(r'AL-alfkAB +testing +→ verifying +All 1 test\(s\) pass'),
        ),
      );
      expect(
        out,
        matches(
          RegExp(
            r'AL-alfkAC +resolved +→ new +Regression: AL-alfkAC-X-2 fails',
          ),
        ),
      );
      expect(
        out,
        matches(
          RegExp(r'AL-alfkAD +testing +→ verifying +All 2 test\(s\) pass'),
        ),
        reason: 'one test in each project',
      );
      expect(
        out,
        matches(
          RegExp(
            r'AL-alfkAE +assigned +→ testing +Full test AL-alfkAE-X-4 found',
          ),
        ),
      );
      expect(out, contains('Run with --auto to apply changes.'));
      expect(quests().get('AL-alfkAC').status, 'resolved');
    });

    test('IK-SYN-2: an issue in testing whose reproduction test still fails '
        'is left alone, also with --auto', () async {
      expect(await issueAt(5, toTesting), 'AL-alfkAF');
      write(
        'alpha/test/c_test.dart',
        "void main() { test('AL-alfkAF-Z-1: still fails', () {}); }\n",
      );
      write('alpha/testlog/baseline_0211_0800.csv', '''
ID,Groups,Description,Baseline [02-11 08:00]
AL-alfkAF-Z-1,,still fails,X/OK

''');

      final (out, _) = await run([':sync', '--auto']);

      expect(out, isNot(contains('AL-alfkAF ')), reason: out);
      expect(quests().get('AL-alfkAF').status, 'testing');
    });

    test('IK-SYN-3: --auto makes the moves by the tool: a regression is '
        'reopened, the others take their new status', () async {
      final (out, result) = await run([':sync', '--auto']);

      expect(result.success, isTrue, reason: out);
      expect(out, contains('Applied 4 change(s).'));
      final service = quests();
      expect(service.get('AL-alfkAB').status, 'verifying');
      expect(service.get('AL-alfkAD').status, 'verifying');
      expect(service.get('AL-alfkAE').status, 'testing');
      final reopened = service.get('AL-alfkAC');
      expect(reopened.status, 'new');
      expect(reopened.flow!.history.last.by, FlowActor.tool.name);
      expect(reopened.item.notes, contains('Regression: AL-alfkAC-X-2 fails'));
    });

    test('IK-SYN-4: --auto under -n applies nothing', () async {
      final (out, _) = await run([':sync', '--auto', '-n']);

      expect(out, contains('Dry run: nothing applied.'));
      expect(quests().get('AL-alfkAC').status, 'resolved');
      expect(quests().get('AL-alfkAE').status, 'assigned');
    });

    test('IK-SYN-5: an archived closed issue whose test fails is a '
        'regression, reopened into its live file; an id that names no issue '
        'is named, the rest still reported', () async {
      expect(await issueAt(6, [...toResolved, 'closed']), 'AL-alfkAG');
      await quests().archive(quest: 'alpha');
      expect(quests().get('AL-alfkAG').archived, isTrue);
      write(
        'alpha/test/d_test.dart',
        "void main() {\n  test('AL-alfkAG-W-1: w', () {});\n"
            "  test('AL-alfkBR-V-1: v', () {});\n}\n",
      );
      write('alpha/testlog/baseline_0211_0800.csv', '''
ID,Groups,Description,Baseline [02-11 08:00]
AL-alfkAG-W-1,,w,X/OK

''');

      final (out, _) = await run([':sync']);
      expect(
        out,
        matches(
          RegExp(
            r'AL-alfkAG +closed \(archived\) +→ new +Regression: '
            r'AL-alfkAG-W-1 fails',
          ),
        ),
      );
      expect(out, contains('Not checked (no such issue): AL-alfkBR: no issue'));

      await run([':sync', '--auto']);
      final reopened = quests().get('AL-alfkAG');
      expect(reopened.status, 'new');
      expect(reopened.archived, isFalse);
    });

    test('IK-SYN-6: a verifying issue whose test fails again goes back to '
        'testing [2026-12-09]', () async {
      expect(
        await issueAt(7, ['assigned', 'testing', 'verifying']),
        'AL-alfkAH',
      );
      write(
        'alpha/test/e_test.dart',
        "void main() { test('AL-alfkAH-V-1: v', () {}); }\n",
      );
      write('alpha/testlog/baseline_0211_0800.csv', '''
ID,Groups,Description,Baseline [02-11 08:00]
AL-alfkAH-V-1,,v,X/OK

''');

      final (out, _) = await run([':sync', '--auto']);

      expect(out, matches(RegExp(r'AL-alfkAH +verifying +→ testing')));
      expect(quests().get('AL-alfkAH').status, 'testing');
    });
  });

  group('IK-AGG: :aggregate [2026-12-03]', () {
    test('IK-AGG-1: one row per linked test, one column per run across the '
        'projects, the changes between the last two results', () async {
      final (out, result) = await run([':aggregate']);

      expect(result.success, isTrue, reason: out);
      expect(
        out,
        matches(
          RegExp(
            r'Project +Test ID +Description +Issue +0210_0800 +0211_0800 '
            r'+0211_0900',
          ),
        ),
      );
      expect(
        out,
        matches(
          RegExp(r'AL +AL-alfkAB-X-1 +one passes again +AL-alfkAB +X +OK'),
        ),
      );
      expect(out, matches(RegExp(r'BE +AL-alfkAD-Y-1 +TestY +AL-alfkAD +OK')));
      expect(
        out,
        isNot(contains('AL-alfkAF ')),
        reason: 'a stub has no results',
      );
      expect(out, contains('Regression: AL-alfkAC-X-2 (AL-alfkAC) OK → X'));
      expect(out, contains('Fix: AL-alfkAB-X-1 (AL-alfkAB) X → OK'));
      expect(out, contains('New failure: AL-alfkAE-X-4 (AL-alfkAE) -- → X'));
      expect(out, isNot(contains('AL-alfkAD-X-3 (AL-alfkAD)')));
      expect(out, contains('No tests clone configured'));
      expect(
        out.split('\n').where((l) => l != l.trimRight()),
        isEmpty,
        reason: 'no trailing spaces',
      );
    });

    test('IK-AGG-2: with a tests clone it writes the consolidated baseline '
        'and the regression report', () async {
      final clone = p.join(ws.path, 'tom_tests');
      final (out, _) = await run([':aggregate'], testsClone: clone);

      final csv =
          Directory(p.join(clone, 'baselines')).listSync().single as File;
      expect(
        p.basename(csv.path),
        matches(RegExp(r'^consolidated_\d{4}_\d{4}\.csv$')),
      );
      final lines = csv.readAsLinesSync();
      expect(
        lines.first,
        'Project,Test ID,Description,Issue,0210_0800,0211_0800,0211_0900',
      );
      expect(
        lines,
        contains('AL,AL-alfkAE-X-4,"four, new failure",AL-alfkAE,,X,'),
      );
      expect(
        File(
          p.join(clone, 'reports', 'regression_report.md'),
        ).readAsStringSync(),
        contains('- Regression: AL-alfkAC-X-2 (AL-alfkAC) OK → X'),
      );
      expect(out, contains('Wrote ${csv.path}'));
    });

    test('IK-AGG-3: -n writes nothing and says what it would write', () async {
      final clone = p.join(ws.path, 'tom_tests');
      final (out, _) = await run([':aggregate', '-n'], testsClone: clone);

      expect(out, contains('Would write $clone'));
      expect(Directory(clone).existsSync(), isFalse);
    });

    test('IK-AGG-4: --output writes the table in a format, to a file when '
        'named', () async {
      final file = p.join(ws.path, 'agg.json');
      final (out, _) = await run([':aggregate', '--output=json:$file']);

      expect(out, contains('Wrote json to $file'));
      expect([
        for (final r in jsonDecode(File(file).readAsStringSync()) as List)
          (r as Map)['testId'],
      ], contains('AL-alfkAB-X-1'));
      final (md, _) = await run([':aggregate', '--output=md']);
      expect(
        md,
        contains(
          '| AL | AL-alfkAB-X-1 | one passes again | AL-alfkAB | X | OK |',
        ),
      );
    });

    test('IK-AGG-5: an unknown --output is refused', () async {
      final (_, result) = await run([':aggregate', '--output=xml']);

      expect(result.success, isFalse);
      expect(
        result.itemResults.map((r) => r.error).join(),
        contains('Unknown --output format "xml"'),
      );
    });
  });

  group('IK-SNP: :snapshot [2026-12-03]', () {
    setUp(() {
      issue(42, {'testing', 'severity:high'});
      server.repo('o/tests').nextIssueNumber = 1;
      server.seedIssue(
        'o/tests',
        title: '[D4-alfkAq] Issue 42',
        labels: {'stub'},
      );
    });

    test('IK-SNP-1: writes the issues and the test entries into the tests '
        'clone, in the documented form', () async {
      final clone = p.join(ws.path, 'tom_tests');
      final (out, result) = await run([':snapshot'], testsClone: clone);

      expect(result.success, isTrue, reason: out);
      expect(out, contains('Snapshot created: 1 issues, 1 tests'));
      final issues =
          Directory(p.join(clone, 'snapshots', 'issues')).listSync().single
              as File;
      expect(
        p.basename(issues.path),
        matches(RegExp(r'^snapshot_\d{8}\.json$')),
      );
      final json = jsonDecode(issues.readAsStringSync()) as Map;
      expect(json['source'], _issues);
      expect(json['exported_at'], isA<String>());
      final first = (json['issues'] as List).single as Map;
      expect(first['number'], 42);
      expect(first['title'], 'Issue 42');
      expect(first['labels'], ['testing', 'severity:high']);
      expect(
        first.keys,
        containsAll(['state', 'body', 'created_at', 'updated_at']),
      );
      expect(
        Directory(p.join(clone, 'snapshots', 'tests')).listSync(),
        hasLength(1),
      );
      expect(out, contains('Wrote ${issues.path}'));
    });

    test('IK-SNP-2: --output names the folder; --issues-only writes the issues '
        'only; without a folder or under -n nothing is written', () async {
      final dir = p.join(ws.path, 'snaps');
      await run([':snapshot', '--issues-only', '--output', dir]);
      expect(Directory(p.join(dir, 'issues')).existsSync(), isTrue);
      expect(Directory(p.join(dir, 'tests')).existsSync(), isFalse);

      final (none, _) = await run([':snapshot']);
      expect(none, contains('nothing written'));

      final clone = p.join(ws.path, 'tom_tests');
      final (dry, _) = await run([':snapshot', '-n'], testsClone: clone);
      expect(dry, contains('Would create snapshot of issues and tests in'));
      expect(Directory(clone).existsSync(), isFalse);
    });

    test('IK-SNP-3: :import recreates the issues of a snapshot file', () async {
      final clone = p.join(ws.path, 'tom_tests');
      await run([':snapshot', '--issues-only'], testsClone: clone);
      final file = Directory(
        p.join(clone, 'snapshots', 'issues'),
      ).listSync().single.path;

      final (out, _) = await run([':import', file, '--repo', 'tests']);

      expect(out, contains('Imported: #2 Issue 42'));
      expect(server.repo('o/tests').issues[2]!.labels, {
        'testing',
        'severity:high',
      });
    });
  });
}
