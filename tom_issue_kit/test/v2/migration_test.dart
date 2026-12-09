// issuekit: fixture-ids — the test ids in this file's sources are data.
/// The migration of the old layout's issues into the quests (build_tom
/// `issues_in_quests.md` § 8): `:migrate-issues`, the automatic first run
/// before an issue command, the `migrated:` marker, `:show` by the old
/// reference, through issuekit's parser and ToolRunner on tom_github_api's
/// FakeGitHubServer.
///
/// The fixture: the old repositories `o/issues` and `o/tests`; the quest
/// alpha (product `parser` with the projects PARSE, a Dart package, and LEX,
/// a Go module) and the quests beta and gamma, which both work on the
/// repository holding the project BETA. The old issues (created 2026-07-27
/// 12:00:01–04 UTC by the fake's clock):
/// - #1 open, `testing`, `severity:high`, `regression`, test entries PARSE
///   (module parser) and LEX; its tests `PARSE-1-X-1` and `LEX-1-X-1` share
///   the part `X-1`, `LEX-1` is a stub;
/// - #2 closed, test entry PARSE;
/// - #3 open, no test entry;
/// - #4 open, test entry BETA: its quest is not unique.
///
/// Test IDs: IK-MIG-1..8.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart'
    hide ListExecutor, SyncExecutor;
import 'package:tom_github_api/testing.dart';
import 'package:tom_github_api/tom_github_api.dart';
import 'package:tom_issue_kit/src/config/issuekit_config.dart';
import 'package:tom_issue_kit/src/quests/issue_migration.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';

import '../helpers/fixtures.dart';
import '../helpers/quest_fixture.dart';

const _issuesRepo = 'o/issues';
const _testsRepo = 'o/tests';

/// The ids the migration allocates from the old issues' creation times.
const _id1 = 'ALP-agßmAB';
const _id2 = 'ALP-agßmAC';
const _id4 = 'BET-agßmAE';

const _master = '''
# The workspace.
issuekit:
  # The old layout.
  issue_tracking:
    issues_repo: o/issues # the reports
    tests_repo: o/tests
  github_auth:
    env_variable: GITHUB_TOKEN
other: 1
''';

void main() {
  late QuestFixture fx;
  late FakeGitHubServer server;
  late GitHubApiClient client;

  String folder(String rel) => p.join(fx.root.path, rel);

  setUp(() {
    fx = QuestFixture();
    fx.write('buildkit_master.yaml', _master);
    fx.write('repos.yaml', '''
version: 1
root: {url: git@github.com:o/root.git, branch: main}
repos:
  - {path: alpha_repo, url: git@github.com:o/alpha.git, kind: code, branch: main}
  - {path: beta_repo, url: git@github.com:o/beta.git, kind: code, branch: main}
''');
    fx.write('_ai/quests/alpha/quest.yaml', '''
type: folder
key: ALP
products:
  - {id: parser, name: The parser, projects: [PARSE, LEX]}
''');
    fx.write(
      '_ai/quests/beta/quest.yaml',
      'type: folder\nkey: BET\nrepositories: [beta_repo]\n',
    );
    fx.write(
      '_ai/quests/gamma/quest.yaml',
      'type: folder\nkey: GAM\nrepositories: [beta_repo]\n',
    );
    fx.write('alpha_repo/parser/pubspec.yaml', 'name: parser\n');
    fx.write('alpha_repo/parser/test/parser_test.dart', '''
void main() {
  test('PARSE-1-X-1: parses empty arrays', () {});
  test('PARSE-7-Z-1: an issue that is not migrated', () {});
  test('YFK-1: a regular test', () {});
  test('PARSE-1X: not the issue', () {});
}
''');
    fx.write('alpha_repo/lex/go.mod', 'module example.com/lex\n');
    fx.write('alpha_repo/lex/lex_test.go', '''
package lex

// test-id: LEX-1-X-1
func TestLex(t *testing.T) {}

// test-id: LEX-1
func TestStub(t *testing.T) {}
''');
    fx.write('beta_repo/pkg/pubspec.yaml', 'name: pkg\n');
    fx.write(
      'beta_repo/pkg/test/pkg_test.dart',
      "void main() { test('BETA-4-B-1: b', () {}); }\n",
    );
    server = FakeGitHubServer();
    client = GitHubApiClient(
      token: 'x',
      httpClient: server.client,
      minMutativeInterval: Duration.zero,
    );
    server.actor = 'octocat';
    server.seedIssue(
      _issuesRepo,
      title: 'Array parser crashes',
      body: '## Symptom\nIt crashes on [].',
      labels: {'testing', 'severity:high', 'regression'},
    );
    server.seedIssue(
      _issuesRepo,
      title: 'Old lexer bug',
      labels: {'resolved'},
      state: 'closed',
    );
    server.seedIssue(_issuesRepo, title: 'Never assigned', labels: {'new'});
    server.seedIssue(_issuesRepo, title: 'Shared repo bug', labels: {'new'});
    server.seedIssue(
      _testsRepo,
      title: '[PARSE-1] Array parser crashes',
      labels: {'project:PARSE', 'module:parser'},
    );
    server.seedIssue(
      _testsRepo,
      title: '[LEX-1] Array parser crashes',
      labels: {'project:LEX'},
    );
    server.seedIssue(
      _testsRepo,
      title: '[PARSE-2] Old lexer bug',
      labels: {'project:PARSE'},
      state: 'closed',
    );
    server.seedIssue(
      _testsRepo,
      title: '[BETA-4] Shared repo bug',
      labels: {'project:BETA'},
    );
  });
  tearDown(() => fx.dispose());

  MigrationFor migration() =>
      (args, issues) => IssueMigration(
        client: client,
        issuesRepo: _issuesRepo,
        testsRepo: _testsRepo,
        issues: issues,
        workspaceRoot: fx.root.path,
        projectFolders: () async => {
          'PARSE': folder('alpha_repo/parser'),
          'LEX': folder('alpha_repo/lex'),
          'BETA': folder('beta_repo/pkg'),
        },
        clock: () => DateTime(2026, 12, 9, 10),
      );

  /// Runs issuekit; what it printed and reported, and its result. Without
  /// [token] there is no migration.
  Future<(String, ToolResult)> run(
    List<String> args, {
    bool token = true,
  }) async {
    final out = StringBuffer();
    final service = fx.service();
    final result = await runZoned(
      () => ToolRunner(
        tool: issuekitTool,
        executors: createIssuekitExecutors(
          service: MockTestWorkflowService(),
          issues: (_) => service,
          migration: token ? migration() : null,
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

  bool writes(String r) =>
      r.startsWith('POST') || r.startsWith('PATCH') || r.startsWith('DELETE');

  String source(String rel) => File(folder(rel)).readAsStringSync();

  Set<String> labelsOf(String repo, int n) =>
      server.repo(repo).issues[n]!.labels;

  test('IK-MIG-1: --dry-run says what a run would do and writes nothing '
      '[2026-12-09]', () async {
    server.requestLog.clear();
    final (out, result) = await run([':migrate-issues', '--dry-run']);

    expect(result.success, isTrue, reason: out);
    expect(out, contains('2 migrated, 2 left, 3 test id(s) rewritten'));
    expect(out, contains('#1 → $_id1 (quest alpha, testing)'));
    expect(out, contains('#2 → $_id2 (quest alpha, closed, archived)'));
    expect(server.requestLog.where(writes), isEmpty);
    expect(fx.service().issues(includeArchived: true), isEmpty);
    expect(
      source('alpha_repo/parser/test/parser_test.dart'),
      contains("'PARSE-1-X-1:"),
    );
    expect(fx.read('buildkit_master.yaml'), _master);
    expect(Directory(fx.ai).listSync().whereType<File>(), isEmpty);
  });

  test('IK-MIG-2: a run migrates the open and the closed issue, rewrites '
      'their test ids in Dart and Go (a shared part keeps one project\'s '
      'name), leaves the unassigned and the ambiguous issue, marks GitHub, '
      'writes the report and migrated: [2026-12-09]', () async {
    final (out, result) = await run([':migrate-issues']);
    expect(result.success, isTrue, reason: out);

    final service = fx.service();
    final one = service.get(_id1);
    expect(one.archived, isFalse);
    expect(one.product, 'parser');
    expect(one.status, 'testing');
    expect(one.item.headline, 'Array parser crashes');
    expect(one.item.description, contains('It crashes on [].'));
    expect(one.issue.severity, 'high');
    expect(one.issue.labels, ['regression']);
    expect(one.issue.reporter, {'login': 'octocat'});
    expect(one.issue.migratedFrom, {
      'repo': _issuesRepo,
      'number': 1,
      'ids': ['PARSE-1', 'LEX-1'],
    });
    expect(one.flow!.history.map((h) => (h.status, h.by)), [
      ('new', 'tool'),
      ('testing', 'tool'),
    ]);
    final tests = {for (final t in one.issue.tests) t['project']: t};
    expect(tests['PARSE']!['module'], 'parser');
    expect(tests['PARSE']!['ids'], ['$_id1-PARSE-X-1']);
    expect(tests['LEX']!['ids'], [_id1, '$_id1-X-1']);

    final two = service.get(_id2);
    expect(two.archived, isTrue);
    expect(two.status, 'closed');

    // The rewrite: LEX (first by name) keeps the shared part, PARSE's test
    // takes its project's name; the stub becomes the issue id; the other ids
    // stay.
    final dart = source('alpha_repo/parser/test/parser_test.dart');
    expect(dart, contains("'$_id1-PARSE-X-1:"));
    expect(dart, contains("'PARSE-7-Z-1:"));
    expect(dart, contains("'YFK-1:"));
    expect(dart, contains("'PARSE-1X:"));
    final go = source('alpha_repo/lex/lex_test.go');
    expect(go, contains('// test-id: $_id1-X-1\n'));
    expect(go, contains('// test-id: $_id1\n'));
    expect(
      source('beta_repo/pkg/test/pkg_test.dart'),
      contains("'BETA-4-B-1:"),
    );

    // GitHub: the old issue marked as an accepted report is, its test
    // entries closed with a comment; the left issues untouched.
    expect(labelsOf(_issuesRepo, 1), contains('tom-issue:$_id1'));
    final old = server.repo(_issuesRepo).issues[1]!;
    expect(old.body, endsWith('Tom issue: $_id1 (quest alpha)'));
    expect(old.comments.single.body, contains('`$_id1`'));
    final entry = server.repo(_testsRepo).issues[1]!;
    expect(entry.state, 'closed');
    expect(entry.comments.single.body, contains('`$_id1`'));
    expect(labelsOf(_issuesRepo, 3).any((l) => l.startsWith('tom-')), isFalse);
    expect(server.repo(_testsRepo).issues[4]!.state, 'open');

    expect(out, contains('#3 left: no test entry'));
    expect(out, contains('#4 left: quest not unique (beta, gamma)'));
    final report = File(
      p.join(
        fx.ai,
        'workspaces',
        '${p.basename(fx.root.path)}.issues_migration.20261209.md',
      ),
    );
    final text = report.readAsStringSync();
    expect(text, contains('| #1 | `$_id1` | alpha (parser) | testing |'));
    expect(
      text,
      contains('| #2 | `$_id2` | alpha (parser) | closed (archived) |'),
    );
    expect(text, contains('`PARSE-1-X-1` | `$_id1-PARSE-X-1`'));
    expect(text, contains('| #4 | Shared repo bug | quest not unique'));

    final master = fx.read('buildkit_master.yaml');
    expect(master, contains('# The old layout.'));
    expect(master, contains('issues_repo: o/issues # the reports'));
    expect(
      master,
      matches(
        RegExp(r'    tests_repo: o/tests\n    migrated: \d{4}-\d\d-\d\d\n'),
      ),
    );
    expect(
      (await IssueKitConfig.load(fx.root.path)).issueTracking!.migrated,
      isNotNull,
    );
  });

  test(
    'IK-MIG-3: --issue --quest places an issue whose quest is not '
    'unique; a later run leaves the migrated issues alone [2026-12-09]',
    () async {
      await run([':migrate-issues']);
      final (refused, r0) = await run([':migrate-issues', '--quest', 'beta']);
      expect(r0.success, isFalse);
      expect(refused, contains('--quest places one issue: give --issue'));

      final (out, r1) = await run([
        ':migrate-issues',
        '--issue',
        '4',
        '--quest',
        'beta',
      ]);
      expect(r1.success, isTrue, reason: out);
      final four = fx.service().get(_id4);
      expect(four.quest, 'beta');
      expect(four.issue.migratedFrom!['ids'], ['BETA-4']);
      expect(
        source('beta_repo/pkg/test/pkg_test.dart'),
        contains("'$_id4-B-1:"),
      );

      final (again, _) = await run([':migrate-issues', '-n']);
      expect(again, contains('0 migrated, 1 left'));
      expect(
        File(
          p.join(
            fx.ai,
            'workspaces',
            '${p.basename(fx.root.path)}.issues_migration.20261209.md',
          ),
        ).readAsStringSync(),
        contains('---'),
        reason: 'the second run of the day is appended',
      );
    },
  );

  test(
    'IK-MIG-4: the first command that works on issues migrates once; the '
    'marker keeps a later command from running it again [2026-12-09]',
    () async {
      final (first, r1) = await run([':list']);
      expect(r1.success, isTrue, reason: first);
      expect(first, contains('Issues migration: 2 migrated, 2 left'));
      expect(first, contains('Report: '));
      expect(fx.read('buildkit_master.yaml'), contains('migrated: '));
      expect(first, contains(_id1), reason: ':list shows the migrated issue');

      server.seedIssue(_issuesRepo, title: 'Late', labels: {'new'});
      server.seedIssue(_testsRepo, title: '[PARSE-5] Late');
      server.requestLog.clear();
      final (second, _) = await run([':list']);
      expect(second, isNot(contains('Issues migration')));
      expect(server.requestLog, isEmpty);
    },
  );

  test(
    'IK-MIG-5: without GitHub access the migration is pending: an issue '
    'command says so and goes on, :migrate-issues is refused [2026-12-09]',
    () async {
      final (out, r1) = await run([':list'], token: false);
      expect(r1.success, isTrue, reason: out);
      expect(out, contains('not migrated into the quests yet'));
      expect(fx.read('buildkit_master.yaml'), _master);

      final (refused, r2) = await run([':migrate-issues'], token: false);
      expect(r2.success, isFalse);
      expect(refused, contains('reaches GitHub'));
    },
  );

  test('IK-MIG-6: :show finds a migrated issue by its old test entry id and '
      'by <repo>#<number> [2026-12-09]', () async {
    await run([':migrate-issues']);
    for (final ref in ['PARSE-1', 'LEX-1', 'o/issues#1', 'issues#1']) {
      final (out, r) = await run([':show', ref]);
      expect(r.success, isTrue, reason: '$ref: $out');
      expect(out, contains('$_id1: Array parser crashes'), reason: ref);
      expect(
        out,
        contains('Migrated from: o/issues#1 (test entries PARSE-1, LEX-1)'),
      );
    }
    final (none, r) = await run([':show', 'PARSE-9']);
    expect(r.success, isFalse, reason: none);
  });

  test('IK-MIG-7: a workspace without issue_tracking: has nothing to migrate '
      '[2026-12-09]', () async {
    fx.write('buildkit_master.yaml', '');
    server.requestLog.clear();
    final (out, r1) = await run([':list']);
    expect(r1.success, isTrue);
    expect(out, isNot(contains('migrat')));
    expect(server.requestLog, isEmpty);
    final (refused, r2) = await run([':migrate-issues']);
    expect(r2.success, isFalse);
    expect(refused, contains('no old repositories to migrate'));
  });

  test('IK-MIG-8: writeMigratedMarker writes migrated: under issue_tracking:, '
      'keeps the comments and replaces an earlier one [2026-12-09]', () {
    final file = File(folder('m.yaml'))..writeAsStringSync(_master);
    writeMigratedMarker(file, '2026-12-09');
    expect(
      file.readAsStringSync(),
      _master.replaceFirst(
        '    tests_repo: o/tests\n',
        '    tests_repo: o/tests\n    migrated: 2026-12-09\n',
      ),
    );
    writeMigratedMarker(file, '2026-12-10');
    expect(file.readAsStringSync(), contains('    migrated: 2026-12-10\n'));
    expect('migrated:'.allMatches(file.readAsStringSync()), hasLength(1));
    file.writeAsStringSync('other: 1\n');
    expect(() => writeMigratedMarker(file, '2026-12-09'), throwsStateError);
  });
}
