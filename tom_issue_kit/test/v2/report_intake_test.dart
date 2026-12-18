/// The intake from GitHub and the status mirror (build_tom
/// `issues_in_quests.md` § 7): `:incoming`, `:accept`, `:reject`, `:mirror`,
/// the mirror on every flow move, `:validate`'s claims, through issuekit's
/// parser and ToolRunner on tom_github_api's FakeGitHubServer.
///
/// The fixture: repos.yaml with `o/alpha` (projects of the products `parser`
/// and `lexer` of quest alpha), `o/parser` (only `parser`'s), `o/shared`
/// (added to the intake of the quests beta and gamma) and `o/loose` (no
/// quest takes it in).
///
/// Test IDs: IK-RPT-1..13.
@TestOn('vm')
library;

import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart'
    hide ListExecutor, SyncExecutor;
import 'package:tom_github_api/testing.dart';
import 'package:tom_github_api/tom_github_api.dart';
import 'package:tom_issue_kit/src/quests/issue_flow.dart';
import 'package:tom_issue_kit/src/quests/issue_intake.dart';
import 'package:tom_issue_kit/src/quests/quest_issue_service.dart';
import 'package:tom_issue_kit/src/quests/report_desk.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';

import '../helpers/fixtures.dart';
import '../helpers/quest_fixture.dart';

void main() {
  late QuestFixture fx;
  late FakeGitHubServer server;
  late GitHubApiClient client;
  late QuestIssueService issues;
  late QuestIssueService unmirrored;

  setUp(() {
    fx = QuestFixture();
    fx.write('repos.yaml', '''
version: 1
root: {url: git@github.com:o/root.git, branch: main}
repos:
  - {path: alpha_repo, url: git@github.com:o/alpha.git, kind: code, branch: main}
  - {path: parser_repo, url: https://github.com/o/parser.git, kind: code, branch: main}
  - {path: shared_repo, url: git@github.com:o/shared.git, kind: code, branch: main}
  - {path: loose_repo, url: git@github.com:o/loose.git, kind: code, branch: main}
''');
    fx.write('_ai/quests/alpha/quest.yaml', '''
type: folder
key: ALP
products:
  - {id: parser, name: The parser, projects: [PARSE, PARSE2]}
  - {id: lexer, name: The lexer, projects: [LEX]}
''');
    fx.write(
      '_ai/quests/beta/quest.yaml',
      'type: folder\nkey: BET\nissue_intake: {add: [o/shared]}\n',
    );
    server = FakeGitHubServer();
    client = GitHubApiClient(
      token: 'x',
      httpClient: server.client,
      minMutativeInterval: Duration.zero,
    );
    issues = QuestIssueService(
      aiRoot: fx.ai,
      clock: () => fx.now,
      mirror: GitHubReportMirror(
        client,
        FlowFacets(fx.ai),
        clock: () => fx.now,
      ),
    );
    unmirrored = fx.service();
  });
  tearDown(() => fx.dispose());

  Future<IssueIntake> intake(QuestIssueService s) => IssueIntake.load(
    s.records,
    workspaceRoot: fx.root.path,
    projectFolders: () async => {
      'PARSE': p.join(fx.root.path, 'parser_repo', 'pkg'),
      'PARSE2': p.join(fx.root.path, 'alpha_repo', 'p2'),
      'LEX': p.join(fx.root.path, 'alpha_repo', 'lex'),
    },
  );

  /// Runs issuekit; what it printed and reported, and its result. Without
  /// [token] the reports have no desk and the issues no mirror.
  Future<(String, ToolResult)> run(
    List<String> args, {
    bool token = true,
  }) async {
    final out = StringBuffer();
    final service = token ? issues : unmirrored;
    final result = await runZoned(
      () => ToolRunner(
        tool: issuekitTool,
        executors: createIssuekitExecutors(
          service: MockTestWorkflowService(),
          issues: (_) => service,
          intake: (_, s) => intake(s),
          reports: token
              ? (_, s) async => ReportDesk(
                  client: client,
                  issues: s,
                  intake: await intake(s),
                )
              : null,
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

  FakeIssue report(String repo, String title, {String body = 'It breaks.'}) {
    server.actor = 'octocat';
    return server.seedIssue(repo, title: title, body: body);
  }

  /// Accepts [ref]; the new issue's id.
  Future<String> accept(String ref, [List<String> more = const []]) async {
    final (out, result) = await run([':accept', ref, ...more]);
    expect(result.success, isTrue, reason: out);
    fx.now = fx.now.add(const Duration(seconds: 1));
    return RegExp(r'as (\S+?)[ ,)]').firstMatch(out)!.group(1)!;
  }

  bool writes(String r) =>
      r.startsWith('POST') || r.startsWith('PATCH') || r.startsWith('DELETE');

  test('IK-RPT-1: incoming repositories: products\' repositories plus '
      'issue_intake.add, minus exclude; a GitHub slug from either URL form '
      '[2026-12-09]', () async {
    final i = await intake(issues);
    expect(i.byQuest['alpha'], {'o/alpha', 'o/parser'});
    expect(i.byQuest['beta'], {'o/shared'});
    expect(i.productsIn('alpha', 'o/alpha'), {'parser', 'lexer'});
    expect(i.productsIn('alpha', 'o/parser'), {'parser'});
    expect(i.known, containsAll(['o/root', 'o/loose']));
    expect(githubSlug('https://github.com/o/r'), 'o/r');
    expect(githubSlug('git@gitlab.com:o/r.git'), isNull);
    fx.write(
      '_ai/quests/alpha/quest.yaml',
      '${fx.read('_ai/quests/alpha/quest.yaml')}'
          'issue_intake: {exclude: [o/alpha]}\n',
    );
    final again = await intake(fx.service());
    expect(again.byQuest['alpha'], {'o/parser'});
  });

  test('IK-RPT-2: :incoming lists the open reports not yet taken in, with '
      'their quest [2026-12-09]', () async {
    report('o/parser', 'Parser crash');
    report('o/shared', 'Shared hang');
    final closed = report('o/parser', 'Old one');
    closed.state = 'closed';
    final (out, result) = await run([':incoming']);
    expect(result.success, isTrue, reason: out);
    expect(out, contains('o/parser#1'));
    expect(out, contains('alpha'));
    expect(out, isNot(contains('Old one')));
    expect(out, contains('o/shared#1'));
    final (onlyAlpha, _) = await run([':incoming', '--quest', 'alpha']);
    expect(onlyAlpha, isNot(contains('Shared hang')));
  });

  test(
    'IK-RPT-3: :accept creates the issue item in the product\'s file and '
    'marks the report; a second :accept changes nothing [2026-12-09]',
    () async {
      final r = report('o/parser', 'Parser crash', body: 'Line one\nLine two');
      final id = await accept('o/parser#${r.number}', ['--severity', 'high']);
      final item = issues.get(id);
      expect(item.quest, 'alpha');
      expect(item.product, 'parser');
      expect(item.status, 'new');
      expect(item.item.headline, 'Parser crash');
      expect(item.item.description, contains('> Line one\n> Line two'));
      expect(item.item.description, contains('Reported by @octocat'));
      expect(item.issue.reporter, {'login': 'octocat'});
      expect(item.issue.report, {
        'repo': 'o/parser',
        'number': r.number,
        'url': r.toJson()['html_url'],
      });
      expect(item.issue.severity, 'high');
      expect(item.issue.mirror?['status'], 'new');
      expect(r.labels, {'tom-issue:$id', 'tom-status:new'});
      expect(r.body, endsWith('Tom issue: $id (quest alpha)'));
      expect(r.comments.single.body, contains('Accepted as `$id`'));

      server.requestLog.clear();
      final (again, result) = await run([':accept', 'o/parser#${r.number}']);
      expect(result.success, isTrue);
      expect(again, contains('accepted as $id already'));
      expect(server.requestLog.where(writes), isEmpty);
      expect(issues.issues(quest: 'alpha'), hasLength(1));
    },
  );

  test('IK-RPT-4: a repository holding projects of two products needs '
      '--product [2026-12-09]', () async {
    final r = report('o/alpha', 'Lexer bug');
    final (out, refused) = await run([':accept', 'o/alpha#${r.number}']);
    expect(refused.success, isFalse);
    expect(out, contains('lexer, parser of quest alpha: give --product'));
    expect(r.labels, isEmpty);
    final id = await accept('o/alpha#${r.number}', ['--product', 'lexer']);
    expect(issues.get(id).product, 'lexer');
    expect(issues.get(id).file.path, endsWith('issues.lexer.alpha.todo.yaml'));
  });

  test(
    'IK-RPT-5: :reject comments the reason, labels and closes the report; '
    'a rejected report is neither listed nor accepted [2026-12-09]',
    () async {
      final r = report('o/parser', 'Not a bug');
      final (missing, r0) = await run([':reject', 'o/parser#${r.number}']);
      expect(r0.success, isFalse);
      expect(missing, contains('--reason'));
      final (out, r1) = await run([
        ':reject',
        'o/parser#${r.number}',
        '--reason',
        'Works as specified',
      ]);
      expect(r1.success, isTrue, reason: out);
      expect(r.state, 'closed');
      expect(r.labels, {'tom-rejected'});
      expect(r.comments.single.body, 'Rejected: Works as specified');
      final (listed, _) = await run([':incoming']);
      expect(listed, isNot(contains('Not a bug')));
      final (refused, r2) = await run([':accept', 'o/parser#${r.number}']);
      expect(r2.success, isFalse);
      expect(refused, contains('was rejected'));
    },
  );

  test(
    'IK-RPT-6: a status round trip: every move sets tom-status (the old one '
    'removed), closing closes the report with the resolution [2026-12-09]',
    () async {
      final r = report('o/parser', 'Crash');
      r.labels.add('needs-info');
      final id = await accept('o/parser#${r.number}');
      // :testing and :verify check the tests first; :status makes the same
      // moves without them.
      for (final args in [
        [':assign', id, '--project', 'PARSE'],
        [':status', id, 'testing'],
        [':status', id, 'verifying'],
      ]) {
        final (out, res) = await run(args);
        expect(res.success, isTrue, reason: out);
      }
      expect(r.labels, {'tom-issue:$id', 'tom-status:verifying', 'needs-info'});
      expect(r.state, 'open');
      await run([':resolve', id, '--fix', 'Null check added']);
      final (out, closed) = await run([':close', id]);
      expect(closed.success, isTrue, reason: out);
      expect(r.state, 'closed');
      expect(r.labels, contains('tom-status:closed'));
      expect(r.comments.last.body, contains('Closed as fixed'));
      expect(r.comments.last.body, contains('Resolution: Null check added'));
      expect(issues.get(id).issue.mirror?['status'], 'closed');
    },
  );

  test('IK-RPT-7: a reopen reopens the report with a comment; an archived '
      'issue\'s report stays closed [2026-12-09]', () async {
    final r = report('o/parser', 'Crash');
    final id = await accept('o/parser#${r.number}');
    await run([':wontfix', id, '--note', 'Works as specified']);
    expect(r.state, 'closed');
    expect(r.comments.last.body, contains('as not to be fixed'));
    expect(r.comments.last.body, contains('Works as specified'));
    final (archived, _) = await run([':archive', id]);
    expect(archived, contains('Archived 1 issue(s)'));
    final (mirrored, _) = await run([':mirror']);
    expect(mirrored, contains('Every report is in step'));
    expect(r.state, 'closed');
    final (out, reopened) = await run([':reopen', id, '--note', 'It is a bug']);
    expect(reopened.success, isTrue, reason: out);
    expect(issues.get(id).archived, isFalse);
    expect(r.state, 'open');
    expect(r.labels, contains('tom-status:new'));
    expect(r.comments.last.body, contains('Reopened'));
    expect(r.comments.last.body, contains('It is a bug'));
  });

  test('IK-RPT-8: an internal issue has no report and reaches no GitHub '
      '[2026-12-09]', () async {
    server.requestLog.clear();
    final (out, result) = await run([':new', 'Internal', '--quest', 'beta']);
    expect(result.success, isTrue, reason: out);
    final id = RegExp(r'Created issue (\S+):').firstMatch(out)!.group(1)!;
    await run([':analyze', id]);
    expect(issues.get(id).issue.report, isNull);
    expect(issues.get(id).issue.reporter?['name'], isNotNull);
    expect(server.requestLog, isEmpty);
  });

  test('IK-RPT-9: :mirror brings a report level that was changed by hand, '
      'and a second run changes nothing [2026-12-09]', () async {
    final r = report('o/parser', 'Crash');
    final id = await accept('o/parser#${r.number}');
    await run([':analyze', id]);
    r.labels
      ..remove('tom-status:analyzed')
      ..add('tom-status:closed')
      ..add('triage');
    r.state = 'closed';
    final (out, first) = await run([':mirror']);
    expect(first.success, isTrue, reason: out);
    expect(out, contains('Mirrored 1 report(s): $id'));
    expect(r.labels, {'tom-issue:$id', 'tom-status:analyzed', 'triage'});
    expect(r.state, 'open');
    server.requestLog.clear();
    final (second, _) = await run([':mirror']);
    expect(second, contains('Every report is in step'));
    expect(server.requestLog.where(writes), isEmpty);
  });

  test(
    'IK-RPT-10: without a token a move leaves the report and says so; '
    ':mirror catches up; the report commands need the token [2026-12-09]',
    () async {
      final r = report('o/parser', 'Crash');
      final id = await accept('o/parser#${r.number}');
      final (out, moved) = await run([':analyze', id], token: false);
      expect(moved.success, isTrue, reason: out);
      expect(out, contains('not mirrored (no GitHub token)'));
      expect(r.labels, contains('tom-status:new'));
      final (refused, r2) = await run([':incoming'], token: false);
      expect(r2.success, isFalse);
      expect(refused, contains('reaches GitHub'));
      await run([':mirror']);
      expect(r.labels, contains('tom-status:analyzed'));
    },
  );

  test('IK-RPT-11: :rename-issue moves the report\'s label and body line '
      '[2026-12-09]', () async {
    final r = report('o/parser', 'Crash');
    final id = await accept('o/parser#${r.number}');
    final (out, renamed) = await run([':rename-issue', id, '${id}k']);
    expect(renamed.success, isTrue, reason: out);
    expect(r.labels, contains('tom-issue:${id}k'));
    expect(r.labels, isNot(contains('tom-issue:$id')));
    expect(r.body, contains('Tom issue: ${id}k (quest alpha)'));
  });

  test('IK-RPT-12: a repository two quests take in is refused by :validate '
      'and by :accept without --quest; unowned repositories with open '
      'reports are listed [2026-12-09]', () async {
    fx.write(
      '_ai/quests/gamma/quest.yaml',
      'type: folder\nkey: GAM\nissue_intake: {add: [o/shared]}\n',
    );
    issues = QuestIssueService(
      aiRoot: fx.ai,
      clock: () => fx.now,
      mirror: GitHubReportMirror(client, FlowFacets(fx.ai)),
    );
    report('o/loose', 'Nobody owns me');
    final shared = report('o/shared', 'Shared');
    final (out, validated) = await run([':validate']);
    expect(validated.success, isFalse, reason: out);
    expect(out, contains('intake-claimed-twice o/shared'));
    expect(out, contains('Unowned: o/loose has 1 open report(s)'));
    final (refused, r1) = await run([':accept', 'o/shared#${shared.number}']);
    expect(r1.success, isFalse);
    expect(refused, contains('claimed by beta and gamma: give --quest'));
    final id = await accept('o/shared#${shared.number}', ['--quest', 'gamma']);
    expect(issues.get(id).quest, 'gamma');
  });

  test('IK-RPT-13: :forward labels the report tom-quest:<quest> and comments '
      'it: it leaves its quest\'s :incoming and shows in the target\'s, even '
      'from a repository the target does not take in; :accept there takes it '
      'into the target [2026-12-18]', () async {
    fx.write('_ai/quests/gamma/quest.yaml', 'type: folder\nkey: GAM\n');
    issues = QuestIssueService(
      aiRoot: fx.ai,
      clock: () => fx.now,
      mirror: GitHubReportMirror(client, FlowFacets(fx.ai)),
    );
    final r = report('o/parser', 'Wrong quest');
    final stays = report('o/parser', 'Right quest');
    fx.write('analysis.md', '## Analysis\n\nThe owning product is beta\'s.');
    final (out, forwarded) = await run([
      ':forward',
      'o/parser#${r.number}',
      '--quest',
      'beta',
      '--analysis',
      p.join(fx.root.path, 'analysis.md'),
    ]);
    expect(forwarded.success, isTrue, reason: out);
    expect(out, contains('Forwarded o/parser#${r.number} to quest beta'));
    expect(r.labels, {'tom-quest:beta'});
    expect(r.comments.single.body, contains('Forwarded to quest beta'));
    expect(r.comments.single.body, contains('The owning product is beta'));
    expect(r.state, 'open');
    // Gone from alpha's incoming reports, there in beta's (beta takes in only
    // o/shared), with beta as its quest.
    final (alpha, _) = await run([':incoming', '--quest', 'alpha']);
    expect(alpha, isNot(contains('Wrong quest')));
    expect(alpha, contains('Right quest'));
    final (beta, _) = await run([':incoming', '--quest', 'beta']);
    expect(beta, contains('Wrong quest'));
    expect(beta, isNot(contains('Right quest')));
    final (all, _) = await run([':incoming']);
    expect(RegExp(r'o/parser#\d+\s+beta').hasMatch(all), isTrue, reason: all);
    // Again: changes nothing. Another quest: the label replaced.
    server.requestLog.clear();
    final (again, _) = await run([
      ':forward',
      'o/parser#${r.number}',
      '--quest',
      'beta',
    ]);
    expect(again, contains('forwarded to quest beta already'));
    expect(server.requestLog.where(writes), isEmpty);
    final (_, toGamma) = await run([
      ':forward',
      'o/parser#${r.number}',
      '--quest',
      'gamma',
    ]);
    expect(toGamma.success, isTrue);
    expect(r.labels, {'tom-quest:gamma'});
    expect(r.comments.last.body, contains('(before: quest beta)'));
    // Accept takes it into the quest it was forwarded to.
    final id = await accept('o/parser#${r.number}');
    expect(issues.get(id).quest, 'gamma');
    // Refused: an unknown quest, an accepted or a rejected report, no --quest.
    final (unknown, u) = await run([
      ':forward',
      'o/parser#${stays.number}',
      '--quest',
      'nowhere',
    ]);
    expect(u.success, isFalse, reason: unknown);
    final (_, acc) = await run([
      ':forward',
      'o/parser#${r.number}',
      '--quest',
      'beta',
    ]);
    expect(acc.success, isFalse);
    final (noQuest, nq) = await run([':forward', 'o/parser#${stays.number}']);
    expect(nq.success, isFalse);
    expect(noQuest, contains('--quest'));
    expect(stays.labels, isEmpty);
  });
}
