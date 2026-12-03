/// The options that were declared but read by no command, and `--project`
/// as a project's id, name or folder name: each through issuekit's real
/// parser and ToolRunner, IssueService on tom_github_api's FakeGitHubServer,
/// the project resolver on a temporary workspace.
///
/// Test IDs: IK-OPTS-1..7.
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
import 'package:tom_issue_kit/src/services/project_ids.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';

const _issues = 'o/issues';
const _tests = 'o/tests';

void main() {
  late Directory ws;
  late FakeGitHubServer server;
  late IssueService service;

  void write(String rel, String text) => File(p.join(ws.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void issue(int number, String title, Set<String> labels) {
    server.repo(_issues).nextIssueNumber = number;
    server.seedIssue(_issues, title: title, labels: labels);
  }

  setUp(() {
    ws = Directory(
      Directory.systemTemp
          .createTempSync('ik_opts_')
          .resolveSymbolicLinksSync(),
    );
    write('buildkit_master.yaml', '');
    write('tom_alpha/pubspec.yaml', 'name: tom_alpha\n');
    write('tom_alpha/buildkit.yaml', 'project_id: ALPHA\n');
    write('tom_alpha/test/a_test.dart', '''
void main() {
  test('ALPHA-42-PAR-7: parses', () {});
  test('ALPHA-56-PAR-8: builds', () {});
}
''');
    write('beta_pkg/pubspec.yaml', 'name: tom_beta\n');
    write('beta_pkg/buildkit.yaml', 'project_id: BETA\n');
    write('gamma/pubspec.yaml', 'name: gamma\n');
    server = FakeGitHubServer();
    issue(42, 'Array parser crashes', {
      'testing',
      'severity:high',
      'project:ALPHA',
    });
    issue(56, 'Build fails', {'resolved', 'severity:normal', 'project:ALPHA'});
    issue(78, 'Docs typo', {'new', 'severity:low'});
    server.repo(_tests).nextIssueNumber = 1;
    server.seedIssue(
      _tests,
      title: '[ALPHA-42] Array parser crashes',
      body:
          '## Test Entry\n\n- **Issue**: #42\n- **Project**: ALPHA\n'
          '- **Status**: Stub (no test yet)\n\nCreate a test with ID '
          '`ALPHA-42-XXX-N` to link it.\n',
      labels: {'stub', 'project:ALPHA'},
    );
    service = IssueService(
      client: GitHubApiClient(token: 'x', httpClient: server.client),
      issuesRepo: _issues,
      testsRepo: _tests,
    );
  });
  tearDown(() => ws.deleteSync(recursive: true));

  /// Runs issuekit; what it printed and its result.
  Future<(String, ToolResult)> run(List<String> args) async {
    final out = StringBuffer();
    final result = await runZoned(
      () => ToolRunner(
        tool: issuekitTool,
        executors: createIssuekitExecutors(
          service: service,
          projects: ProjectIdResolver(ws.path),
        ),
      ).run([...args, '-R', ws.path, '-s', ws.path]),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => out.writeln(line),
      ),
    );
    // The run prints the projects' results through its own sink, not
    // print(): their messages and errors are read from the result.
    final reported = [
      for (final r in result.itemResults) ...[?r.message, ?r.error],
      ?result.errorMessage,
    ];
    return ('$out${reported.join('\n')}', result);
  }

  test('IK-OPTS-1: :list --output writes the issues in a format, to a file '
      'when named; --repo tests lists the test entries [2026-12-03]', () async {
    final (csv, _) = await run([':list', '--output=csv', '--all']);
    expect(csv, contains('number,severity,project,state,title,labels'));
    expect(csv, contains('42,high,ALPHA,testing,Array parser crashes,'));

    final file = p.join(ws.path, 'issues.json');
    final (wrote, _) = await run([':list', '--output=json:$file', '--all']);
    expect(wrote, contains('Wrote 3 issue(s) as json to $file'));
    final json = jsonDecode(File(file).readAsStringSync()) as List;
    expect([for (final r in json) (r as Map)['number']], [42, 56, 78]);

    final (tests, _) = await run([':list', '--repo', 'tests']);
    expect(tests, contains('#1'));
    expect(tests, contains('[ALPHA-42] Array parser crashes'));

    final (_, bad) = await run([':list', '--repo', 'nope']);
    expect(bad.success, isFalse);
    final (_, badOut) = await run([':list', '--output=xml']);
    expect(badOut.errorMessage, contains('Unknown --output format "xml"'));
  });

  test('IK-OPTS-2: :search --output writes the matches in a format '
      '[2026-12-03]', () async {
    final (md, _) = await run([':search', 'parser', '--output=md']);
    expect(md, contains('| number | title | state | labels | url |'));
    expect(md, contains('| 42 | Array parser crashes | open |'));
  });

  test('IK-OPTS-3: :summary --output gives the counts as JSON or rows, and '
      'the dashboard as plain [2026-12-03]', () async {
    final (json, _) = await run([':summary', '--output=json']);
    final counts = jsonDecode(json.trim().split('\nDone').first) as Map;
    expect(counts['total'], 3);
    expect(counts['byState'], {'testing': 1, 'resolved': 1, 'new': 1});
    expect(counts['byProject'], {'ALPHA': 2});

    final (csv, _) = await run([':summary', '--output=csv']);
    expect(csv, contains('group,name,count'));
    expect(csv, contains('severity,high,1'));

    final file = p.join(ws.path, 'summary.txt');
    await run([':summary', '--output=plain:$file']);
    expect(File(file).readAsStringSync(), startsWith('Issue Tracking Summary'));
  });

  test('IK-OPTS-4: :scan --output writes every project\'s tests as one table '
      'after the traversal [2026-12-03]', () async {
    final (csv, result) = await run([':scan', '--output=csv']);
    expect(result.success, isTrue, reason: csv);
    expect(csv, contains('project,testId,issue,file,line'));
    expect(csv, contains('tom_alpha,ALPHA-42-PAR-7,42,test/a_test.dart,2'));

    final file = p.join(ws.path, 'scan.md');
    final (wrote, _) = await run([':scan', '--output=md:$file']);
    expect(wrote, contains('Wrote 2 test(s) as md to $file'));
    expect(File(file).readAsStringSync(), contains('| ALPHA-56-PAR-8 |'));
  });

  test('IK-OPTS-5: :scan --state keeps the tests of the issues in that state, '
      'listing the issues once [2026-12-03]', () async {
    server.requestLog.clear();
    final (out, _) = await run([':scan', '--state', 'testing']);

    expect(out, contains('ALPHA-42-PAR-7'));
    expect(out, isNot(contains('ALPHA-56-PAR-8')), reason: '#56 is resolved');
    expect(
      server.requestLog.where(
        (r) => r.startsWith('GET /repos/$_issues/issues'),
      ),
      hasLength(1),
    );
    final (none, _) = await run([':scan', '--state', 'verifying']);
    expect(none, contains('No tests of issues in state verifying'));
  });

  test('IK-OPTS-6: :edit --module and --project move the test entry; an issue '
      'without one changes nothing [2026-12-03]', () async {
    final (out, result) = await run([
      ':edit',
      '42',
      '--module',
      'parser',
      '--project',
      'BETA',
    ]);
    expect(result.success, isTrue, reason: out);
    expect(
      out,
      contains('Updated test entry #1: [BETA-42] Array parser crashes'),
    );
    final entry = server.repo(_tests).issues[1]!;
    expect(entry.labels, {'stub', 'project:BETA', 'module:parser'});
    expect(entry.body, contains('- **Project**: BETA\n- **Module**: parser\n'));
    expect(entry.body, contains('`BETA-42-XXX-N`'));
    expect(server.repo(_issues).issues[42]!.labels, contains('project:BETA'));

    await run([':edit', '42', '--module', 'lexer']);
    expect(server.repo(_tests).issues[1]!.labels, contains('module:lexer'));
    expect(
      server.repo(_tests).issues[1]!.body,
      contains('- **Module**: lexer\n'),
    );

    final (missing, failed) = await run([':edit', '78', '--module', 'docs']);
    expect(failed.success, isFalse);
    expect(missing, contains('issue #78 has no test entry in tom_tests'));
  });

  test('IK-OPTS-7: --project takes a project\'s id, name or folder name and '
      'stores its project_id; anything else is refused [2026-12-03]', () async {
    for (final (value, id) in [
      ('tom_alpha', 'ALPHA'),
      ('ALPHA', 'ALPHA'),
      ('tom_beta', 'BETA'),
      ('beta_pkg', 'BETA'),
    ]) {
      server.repo(_issues).nextIssueNumber = 100;
      final (out, result) = await run([':new', 'Issue', '--project', value]);
      expect(result.success, isTrue, reason: '$value: $out');
      final created = server.repo(_issues).issues.values.last;
      expect(created.labels, contains('project:$id'), reason: value);
      expect(
        server.repo(_tests).issues.values.last.title,
        startsWith('[$id-${created.number}]'),
        reason: value,
      );
    }

    final (unknown, refused) = await run([':list', '--project', 'nope']);
    expect(refused.success, isFalse);
    expect(unknown, contains('`nope` is no project of this workspace'));

    final (noId, _) = await run([':assign', '78', '--project', 'gamma']);
    expect(noId, contains('has no project_id in its buildkit.yaml'));
    expect(
      server.repo(_issues).issues[78]!.labels,
      isNot(contains('assigned')),
    );
  });
}
