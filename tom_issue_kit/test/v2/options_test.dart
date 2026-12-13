// issuekit: fixture-ids — the test ids in this file's sources are data.
/// The options that were declared but read by no command, and `--project`
/// as a project's id, name or folder name: each through issuekit's real
/// parser and ToolRunner — the issues kept in the quests of the temporary
/// workspace's `_ai`, the project resolver on the same workspace.
///
/// Test IDs: IK-OPTS-1..9.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart'
    hide ListExecutor, SyncExecutor;
import 'package:tom_issue_kit/src/quests/quest_issue_service.dart';
import 'package:tom_issue_kit/src/services/project_ids.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';

import '../helpers/fixtures.dart';

void main() {
  late Directory ws;
  late QuestIssueService quests;
  late DateTime now;

  void write(String rel, String text) => File(p.join(ws.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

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
    write('_ai/quests/alpha/quest.yaml', 'type: folder\nkey: ALP\n');
    now = DateTime.utc(2026, 12, 9, 14, 37, 20);
    quests = QuestIssueService(
      aiRoot: p.join(ws.path, '_ai'),
      clock: () => now,
    );
  });

  /// Three issues of quest alpha: high/testing, normal/resolved, low/new.
  Future<List<String>> seed() async {
    final ids = <String>[];
    for (final (title, severity, path) in [
      ('Array parser crashes', 'high', ['assigned', 'testing']),
      (
        'Build fails',
        'normal',
        ['assigned', 'testing', 'verifying', 'resolved'],
      ),
      ('Docs typo', 'low', <String>[]),
    ]) {
      final i = await quests.create(
        quest: 'alpha',
        title: title,
        severity: severity,
      );
      for (final s in path) {
        await quests.transition(i.id, s);
      }
      ids.add(i.id);
      now = now.add(const Duration(seconds: 1));
    }
    return ids;
  }

  tearDown(() => ws.deleteSync(recursive: true));

  /// Runs issuekit; what it printed and its result.
  Future<(String, ToolResult)> run(List<String> args) async {
    final out = StringBuffer();
    final result = await runZoned(
      () => ToolRunner(
        tool: issuekitTool,
        executors: createIssuekitExecutors(
          service: MockTestWorkflowService(),
          projects: ProjectIdResolver(ws.path),
          issues: (_) => quests,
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
      'when named [2026-12-09]', () async {
    final ids = await seed();
    final (csv, _) = await run([':list', '--output=csv', '--all']);
    expect(csv, contains('id,status,severity,quest,product,title,archived'));
    expect(
      csv,
      contains('${ids[0]},testing,high,alpha,,Array parser crashes,false'),
    );

    final file = p.join(ws.path, 'issues.json');
    final (wrote, _) = await run([':list', '--output=json:$file', '--all']);
    expect(wrote, contains('Wrote 3 issue(s) as json to $file'));
    final json = jsonDecode(File(file).readAsStringSync()) as List;
    expect([for (final r in json) (r as Map)['id']], ids);

    final (_, badOut) = await run([':list', '--output=xml']);
    expect(badOut.errorMessage, contains('Unknown --output format "xml"'));
  });

  test('IK-OPTS-2: :search --output writes the matches in a format '
      '[2026-12-09]', () async {
    final ids = await seed();
    final (md, _) = await run([':search', 'parser', '--output=md']);
    expect(
      md,
      contains('| id | status | severity | quest | product | title |'),
    );
    expect(md, contains('| ${ids[0]} | testing | high | alpha |'));
  });

  test('IK-OPTS-3: :summary --output gives the counts as JSON or rows, and '
      'the dashboard as plain [2026-12-09]', () async {
    await seed();
    final (json, _) = await run([':summary', '--output=json']);
    final counts = jsonDecode(json.trim().split('\nDone').first) as Map;
    expect(counts['total'], 3);
    expect(counts['byStatus'], {'testing': 1, 'resolved': 1, 'new': 1});
    expect(counts['byQuest'], {'alpha': 3});

    final (csv, _) = await run([':summary', '--output=csv']);
    expect(csv, contains('group,name,count'));
    expect(csv, contains('severity,high,1'));

    final file = p.join(ws.path, 'summary.txt');
    await run([':summary', '--output=plain:$file']);
    expect(File(file).readAsStringSync(), startsWith('Issue Tracking Summary'));
  });

  /// The seeded issues' tests in tom_alpha: one of the issue in testing,
  /// one of the resolved issue.
  Future<List<String>> seedTests() async {
    final ids = await seed();
    write('tom_alpha/test/a_test.dart', '''
void main() {
  test('${ids[0]}-PAR-7: parses', () {});
  test('${ids[1]}-PAR-8: builds', () {});
}
''');
    return ids;
  }

  test('IK-OPTS-4: :scan --output writes every project\'s tests as one table '
      'after the traversal [2026-12-03]', () async {
    final ids = await seedTests();
    final (csv, result) = await run([':scan', '--output=csv']);
    expect(result.success, isTrue, reason: csv);
    expect(csv, contains('project,testId,issue,file,line'));
    expect(csv, contains('ALPHA,${ids[0]}-PAR-7,${ids[0]},test/a_test.dart,2'));

    final file = p.join(ws.path, 'scan.md');
    final (wrote, _) = await run([':scan', '--output=md:$file']);
    expect(wrote, contains('Wrote 2 test(s) as md to $file'));
    expect(File(file).readAsStringSync(), contains('| ${ids[1]}-PAR-8 |'));
  });

  test('IK-OPTS-5: :scan --state keeps the tests of the issues at that flow '
      'status, read from the issue items [2026-12-09]', () async {
    final ids = await seedTests();
    final (out, _) = await run([':scan', '--state', 'testing']);

    expect(out, contains('${ids[0]}-PAR-7'));
    expect(out, isNot(contains('${ids[1]}-PAR-8')), reason: 'it is resolved');
    final (none, _) = await run([':scan', '--state', 'verifying']);
    expect(none, contains('No tests of issues in state verifying'));
  });

  test('IK-OPTS-6: :edit sets the fields given and refuses an edit with none '
      '[2026-12-09]', () async {
    final ids = await seed();
    final (out, result) = await run([
      ':edit',
      ids[2],
      '--severity',
      'critical',
      '--labels',
      'regression,docs',
    ]);
    expect(result.success, isTrue, reason: out);
    final issue = quests.get(ids[2]);
    expect(issue.issue.severity, 'critical');
    expect(issue.issue.labels, ['regression', 'docs']);
    final (none, failed) = await run([':edit', ids[2]]);
    expect(failed.success, isFalse);
    expect(none, contains('Nothing to edit'));
  });

  test('IK-OPTS-7: --project takes a project\'s id, name or folder name and '
      'stores its project_id; anything else is refused [2026-12-09]', () async {
    final ids = await seed();
    for (final (value, id) in [
      ('tom_alpha', 'ALPHA'),
      ('ALPHA', 'ALPHA'),
      ('tom_beta', 'BETA'),
      ('beta_pkg', 'BETA'),
    ]) {
      final (out, result) = await run([':assign', ids[2], '--project', value]);
      expect(result.success, isTrue, reason: '$value: $out');
      expect(
        quests.get(ids[2]).issue.tests.map((t) => t['project']),
        contains(id),
        reason: value,
      );
    }
    expect(quests.get(ids[2]).issue.tests, hasLength(2));

    final (unknown, refused) = await run([
      ':assign',
      ids[2],
      '--project',
      'nope',
    ]);
    expect(refused.success, isFalse);
    expect(unknown, contains('`nope` is no project of this workspace'));

    final (noId, _) = await run([':assign', ids[2], '--project', 'gamma']);
    expect(noId, contains('has no project_id in its buildkit.yaml'));
  });
  test('IK-OPTS-8: a transition takes only the options its command declares: '
      ':resolve --fix, :duplicate --of; --fix on :close and --root-cause on a '
      'transition are refused (build_tom unkopt1) [2026-12-12]', () {
    List<String> errors(List<String> args) =>
        CliArgParser(toolDefinition: issuekitTool).parse(args).argumentErrors;
    expect(errors([':resolve', 'X-1', '--fix', 'patched']), isEmpty);
    expect(errors([':duplicate', 'X-1', '--of', 'X-2']), isEmpty);
    expect(errors([':close', 'X-1', '--fix', 'patched']), [
      contains('`:close` has no option `--fix`'),
    ]);
    expect(errors([':resolve', 'X-1', '--root-cause', 'x']), [
      contains('`:resolve` has no option `--root-cause`'),
    ]);
  });
  test('IK-OPTS-9: a command\'s own --dry-run is a dry run in either position: '
      ':sync --auto --dry-run applies nothing (build_tom optcoll1) '
      '[2026-12-13]', () {
    CliArgs parse(List<String> args) =>
        CliArgParser(toolDefinition: issuekitTool).parse(args);
    for (final command in ['sync', 'promote', 'migrate-issues']) {
      final after = parse([':$command', '--dry-run']);
      expect(after.argumentErrors, isEmpty, reason: command);
      expect(after.flagFor(command, 'dry-run'), isTrue, reason: command);
      expect(
        parse(['--dry-run', ':$command']).flagFor(command, 'dry-run'),
        isTrue,
        reason: 'before $command',
      );
    }
    expect(
      parse([':sync', '--auto', '--dry-run']).flagFor('sync', 'dry-run'),
      isTrue,
    );
  });
}
