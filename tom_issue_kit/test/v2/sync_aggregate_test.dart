/// `:sync` and `:aggregate` across projects: the real scanner on a temporary
/// workspace, IssueService on tom_github_api's FakeGitHubServer, each command
/// run through issuekit's ToolRunner traversal.
///
/// `:sync` reads each issue's state and suggests only the changes the tests
/// call for: a regression of a RESOLVED or CLOSED issue (reopened), TESTING
/// for an issue with a full test, VERIFYING for an issue in TESTING whose
/// tests all pass; `--auto` applies them. `:aggregate` merges the baselines'
/// runs into the consolidated baseline and writes it, with the regression
/// report, into the tests clone. `:snapshot` writes the trackers' issues
/// there, in the form `:import` reads back.
///
/// Test IDs: IK-SYN-1..5, IK-AGG-1..5, IK-SNP-1..3.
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

  Set<String> labelsOf(int number) =>
      server.repo(_issues).issues[number]!.labels;

  setUp(() {
    ws = Directory(
      Directory.systemTemp
          .createTempSync('ik_sync_agg_')
          .resolveSymbolicLinksSync(),
    );
    write('buildkit_master.yaml', '');
    write('alpha/pubspec.yaml', 'name: alpha\n');
    write('alpha/buildkit.yaml', 'project_id: AL\n');
    write('alpha/test/a_test.dart', '''
void main() {
  test('AL-1-X-1: one passes again', () {});
  test('AL-2-X-2: two fails', () {});
  test('AL-3-X-3: three passes', () {});
  test('AL-4-X-4: four, new failure', () {});
  test('AL-5: five is a stub', () {});
}
''');
    write('alpha/testlog/baseline_0211_0800.csv', '''
ID,Groups,Description,Baseline [02-10 08:00],[02-11 08:00]
AL-1-X-1,,one passes again,X/OK,OK/OK
AL-2-X-2,,two fails,OK/OK,X/OK
AL-3-X-3,,three passes,OK/OK,OK/OK
AL-4-X-4,,"four, new failure",,X/OK

''');
    write('beta/go.mod', 'module example.com/beta\n');
    write('beta/buildkit.yaml', 'project_id: BE\n');
    write(
      'beta/b_test.go',
      'package beta\n\n// test-id: BE-3-Y-1\nfunc TestY(t *testing.T) {}\n',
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

  group('IK-SYN: :sync [2026-12-03]', () {
    setUp(() {
      issue(1, {'testing', 'project:AL'});
      issue(2, {'resolved', 'severity:high', 'project:AL'});
      issue(3, {'testing', 'project:AL', 'project:BE'});
      issue(4, {'assigned', 'project:AL'});
    });

    test('IK-SYN-1: the report suggests only the changes the tests call '
        'for', () async {
      final (out, result) = await run([':sync']);

      expect(result.success, isTrue, reason: out);
      expect(out, contains('Sync Report'));
      expect(
        out,
        matches(RegExp(r'#1 +TESTING +→ VERIFYING +All 1 test\(s\) pass')),
      );
      expect(
        out,
        matches(RegExp(r'#2 +RESOLVED +→ NEW +Regression: AL-2-X-2 fails')),
      );
      expect(
        out,
        matches(RegExp(r'#3 +TESTING +→ VERIFYING +All 2 test\(s\) pass')),
        reason: 'one test in each project',
      );
      expect(
        out,
        matches(RegExp(r'#4 +ASSIGNED +→ TESTING +Full test AL-4-X-4 found')),
      );
      expect(out, contains('Run with --auto to apply changes.'));
      expect(labelsOf(2), contains('resolved'), reason: 'nothing applied');
    });

    test('IK-SYN-2: an issue in TESTING whose reproduction test still fails '
        'is left alone, also with --auto', () async {
      issue(5, {'testing'});
      write(
        'alpha/test/c_test.dart',
        "void main() { test('AL-5-Z-1: still fails', () {}); }\n",
      );
      write('alpha/testlog/baseline_0211_0800.csv', '''
ID,Groups,Description,Baseline [02-11 08:00]
AL-5-Z-1,,still fails,X/OK

''');

      final (out, _) = await run([':sync', '--auto']);

      expect(out, isNot(contains('#5 ')), reason: out);
      expect(labelsOf(5), {'testing'});
    });

    test('IK-SYN-3: --auto applies the changes: a regression is reopened, '
        'the others take their new state', () async {
      final (out, result) = await run([':sync', '--auto']);

      expect(result.success, isTrue, reason: out);
      expect(out, contains('Applied 4 change(s).'));
      expect(labelsOf(1), contains('verifying'));
      expect(labelsOf(1), isNot(contains('testing')));
      expect(labelsOf(2), containsAll(['new', 'severity:high', 'project:AL']));
      expect(labelsOf(2), isNot(contains('resolved')));
      expect(
        server.repo(_issues).issues[2]!.comments.single.body,
        contains('Regression: AL-2-X-2 fails'),
      );
      expect(labelsOf(4), contains('testing'));
    });

    test('IK-SYN-4: --auto under -n applies nothing', () async {
      final (out, _) = await run([':sync', '--auto', '-n']);

      expect(out, contains('Dry run: nothing applied.'));
      expect(labelsOf(2), contains('resolved'));
      expect(labelsOf(4), contains('assigned'));
    });

    test(
      'IK-SYN-5: a closed issue whose test fails is a regression; an '
      'issue that cannot be read is named, the rest still reported',
      () async {
        issue(6, {'resolved'}, state: 'closed');
        write(
          'alpha/test/d_test.dart',
          "void main() {\n  test('AL-6-W-1: w', () {});\n"
              "  test('AL-77-V-1: v', () {});\n}\n",
        );
        write('alpha/testlog/baseline_0211_0800.csv', '''
ID,Groups,Description,Baseline [02-11 08:00]
AL-6-W-1,,w,X/OK

''');

        final (out, _) = await run([':sync']);

        expect(
          out,
          matches(RegExp(r'#6 +CLOSED +→ NEW +Regression: AL-6-W-1 fails')),
        );
        expect(out, contains('Not checked (issue not read): #77'));
      },
    );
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
        matches(RegExp(r'AL +AL-1-X-1 +one passes again +#1 +X +OK')),
      );
      expect(out, matches(RegExp(r'BE +BE-3-Y-1 +TestY +#3 +OK')));
      expect(out, isNot(contains('AL-5 ')), reason: 'a stub has no results');
      expect(out, contains('Regression: AL-2-X-2 (#2) OK → X'));
      expect(out, contains('Fix: AL-1-X-1 (#1) X → OK'));
      expect(out, contains('New failure: AL-4-X-4 (#4) -- → X'));
      expect(out, isNot(contains('AL-3-X-3 (#3)')));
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
      expect(lines, contains('AL,AL-4-X-4,"four, new failure",#4,,X,'));
      expect(
        File(
          p.join(clone, 'reports', 'regression_report.md'),
        ).readAsStringSync(),
        contains('- Regression: AL-2-X-2 (#2) OK → X'),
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
      ], contains('AL-1-X-1'));
      final (md, _) = await run([':aggregate', '--output=md']);
      expect(
        md,
        contains('| AL | AL-1-X-1 | one passes again | #1 | X | OK |'),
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
      server.seedIssue('o/tests', title: '[D4-42] Issue 42', labels: {'stub'});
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
