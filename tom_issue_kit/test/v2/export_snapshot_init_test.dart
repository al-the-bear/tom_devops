/// `:export`, `:snapshot` and `:init` on the issues kept in the quests
/// (build_tom `issues_in_quests.md` § 10, 02c_rcy6), through issuekit's
/// parser and ToolRunner: `:export` and `:snapshot` read the issue items of
/// the fixture `_ai` (live and archived issues in the quests alpha and beta)
/// and need no GitHub token; `:init` creates the intake's and the mirror's
/// labels in the incoming repositories, on tom_github_api's
/// FakeGitHubServer behind a client that serves the repository labels the
/// fake does not have. `:import` is no command any more.
///
/// Test IDs: IK-XSI-1..8.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart'
    hide ListExecutor, SyncExecutor;
import 'package:tom_github_api/testing.dart';
import 'package:tom_github_api/tom_github_api.dart';
import 'package:tom_issue_kit/src/quests/issue_intake.dart';
import 'package:tom_issue_kit/src/quests/report_desk.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';

import '../helpers/fixtures.dart';
import '../helpers/quest_fixture.dart';

/// Serves `GET|POST /repos/{o}/{r}/labels` and `PATCH .../labels/{name}`
/// from [labels] (per repository); every other request goes to [inner].
/// [unreadable] repositories answer 404.
class _LabelServer extends http.BaseClient {
  _LabelServer(this.inner);

  final http.Client inner;
  final labels = <String, Map<String, Map<String, Object?>>>{};
  final unreadable = <String>{};
  final writes = <String>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final s = request.url.pathSegments;
    if (s.length >= 4 && s[0] == 'repos' && s[3] == 'labels') {
      final repo = '${s[1]}/${s[2]}';
      if (unreadable.contains(repo)) {
        return _json(404, {'message': 'Not Found'});
      }
      final mine = labels[repo] ??= {};
      final body = request is http.Request && request.body.isNotEmpty
          ? jsonDecode(request.body) as Map<String, dynamic>
          : const <String, dynamic>{};
      if (request.method == 'GET') return _json(200, mine.values.toList());
      if (request.method == 'POST') {
        writes.add('POST $repo ${body['name']}');
        final label = {...body};
        mine['${body['name']}'] = label;
        return _json(201, label);
      }
      if (request.method == 'PATCH' && s.length == 5) {
        final name = Uri.decodeComponent(s[4]);
        writes.add('PATCH $repo $name');
        final label = {...?mine[name], ...body, 'name': name};
        mine[name] = label;
        return _json(200, label);
      }
    }
    return inner.send(request);
  }

  static http.StreamedResponse _json(int status, Object body) =>
      http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(body))),
        status,
        headers: {'content-type': 'application/json'},
      );
}

void main() {
  late QuestFixture fx;
  late FakeGitHubServer server;
  late _LabelServer labels;
  late GitHubApiClient client;
  late List<String> ids;

  setUp(() async {
    fx = QuestFixture();
    fx.write('repos.yaml', '''
version: 1
root: {url: git@github.com:o/root.git, branch: main}
repos:
  - {path: alpha_repo, url: git@github.com:o/alpha.git, kind: code, branch: main}
''');
    fx.write('_ai/quests/alpha/quest.yaml', '''
type: folder
key: ALP
products:
  - {id: parser, name: The parser, projects: [PARSE]}
issue_intake: {add: [o/extra, o/gone]}
''');
    server = FakeGitHubServer();
    labels = _LabelServer(server.client);
    client = GitHubApiClient(
      token: 'x',
      httpClient: labels,
      minMutativeInterval: Duration.zero,
    );
    // Four issues: alpha/parser high and testing with a test entry, alpha's
    // own normal and new, beta's low and closed then archived, beta's new.
    final s = fx.service();
    ids = [];
    Future<String> make(
      String quest,
      String title, {
      String? product,
      String? severity,
      List<String> tags = const [],
    }) async {
      final id = (await s.create(
        quest: quest,
        product: product,
        title: title,
        severity: severity,
        tags: tags,
      )).id;
      fx.now = fx.now.add(const Duration(seconds: 1));
      ids.add(id);
      return id;
    }

    final a = await make(
      'alpha',
      'Parser crash',
      product: 'parser',
      severity: 'high',
      tags: ['parser'],
    );
    await s.assign(a, project: 'PARSE', module: 'arrays');
    await s.recordScan(a, {
      'PARSE': ['$a-PAR-1'],
    }, fx.now);
    await s.transition(a, 'testing');
    await make('alpha', 'Docs typo');
    final c = await make('beta', 'Old leak', severity: 'low');
    for (final to in [
      'assigned',
      'testing',
      'verifying',
      'resolved',
      'closed',
    ]) {
      await s.transition(c, to);
    }
    await s.archive(quest: 'beta');
    await make('beta', 'Slow start');
  });
  tearDown(() => fx.dispose());

  /// Runs issuekit; what it printed and reported, and its result. Without
  /// [token] there is no report desk.
  Future<(String, ToolResult)> run(
    List<String> args, {
    bool token = true,
    String? testsClone,
  }) async {
    final out = StringBuffer();
    final service = fx.service();
    Future<IssueIntake> intake(s) => IssueIntake.load(
      s.records,
      workspaceRoot: fx.root.path,
      projectFolders: () async => {
        'PARSE': p.join(fx.root.path, 'alpha_repo', 'parser'),
      },
    );
    final result = await runZoned(
      () => ToolRunner(
        tool: issuekitTool,
        executors: createIssuekitExecutors(
          service: MockTestWorkflowService(),
          issues: (_) => service,
          intake: (_, s) => intake(s),
          testsClone: testsClone,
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

  test('IK-XSI-1: :export writes the open issue items in every format, '
      'without a token [2026-12-09]', () async {
    final (csv, r1) = await run([':export', '--output=csv'], token: false);
    expect(r1.success, isTrue, reason: csv);
    final lines = csv.trim().split('\n');
    expect(
      lines.first,
      'id,status,severity,quest,product,title,archived,tags,labels,reporter,'
      'report,tests,created,updated',
    );
    expect(lines, hasLength(4), reason: 'three open issues and the header');
    expect(
      csv,
      contains(
        '${ids[0]},testing,high,alpha,parser,Parser crash,false,parser,,,,'
        'PARSE(arrays): ${ids[0]}-PAR-1,',
      ),
    );
    expect(csv, isNot(contains(ids[2])), reason: 'ended and archived');

    final (md, _) = await run([':export', '--output=md'], token: false);
    expect(md, contains('| ${ids[1]} | new | normal | alpha |'));
    final (plain, _) = await run([':export', '--output=plain'], token: false);
    expect(plain, contains(ids[3]));

    final file = p.join(fx.root.path, 'out.json');
    final (wrote, r2) = await run([
      ':export',
      '--output=json:$file',
    ], token: false);
    expect(r2.success, isTrue, reason: wrote);
    expect(wrote, contains('Wrote 3 issue(s) as json to $file'));
    final json = jsonDecode(File(file).readAsStringSync()) as List;
    final first = json.firstWhere((r) => r['id'] == ids[0]) as Map;
    expect(first['tests'], [
      {
        'project': 'PARSE',
        'module': 'arrays',
        'ids': ['${ids[0]}-PAR-1'],
      },
    ]);
    expect(first['tags'], ['parser']);
    expect(first['archived'], isFalse);
  });

  test(
    'IK-XSI-2: :export filters by quest, product, status, severity, tags '
    'and test entry project; --archived adds the archive [2026-12-09]',
    () async {
      Future<List<String>> exported(List<String> more) async {
        final (out, r) = await run([
          ':export',
          '--output=json',
          ...more,
        ], token: false);
        expect(r.success, isTrue, reason: out);
        return [
          for (final rec in jsonDecode(out) as List) '${(rec as Map)['id']}',
        ];
      }

      expect(await exported(['--quest', 'beta']), [ids[3]]);
      expect(await exported(['--product', 'parser']), [ids[0]]);
      expect(await exported(['--state', 'new']), [ids[1], ids[3]]);
      expect(await exported(['--severity', 'high']), [ids[0]]);
      expect(await exported(['--tags', 'parser']), [ids[0]]);
      expect(await exported(['--project', 'PARSE']), [ids[0]]);
      expect(await exported(['--archived']), ids);
      expect(await exported(['--quest', 'beta', '--archived']), [
        ids[2],
        ids[3],
      ]);
    },
  );

  test('IK-XSI-3: :export needs --output and refuses an unknown format; '
      '-n names the file it would write [2026-12-09]', () async {
    final (none, r1) = await run([':export'], token: false);
    expect(r1.success, isFalse);
    expect(none, contains('Missing required option: --output'));
    final (bad, r2) = await run([':export', '--output=xml'], token: false);
    expect(r2.success, isFalse);
    expect(bad, contains('Unknown --output format "xml"'));
    final file = p.join(fx.root.path, 'x.csv');
    final (dry, _) = await run([
      ':export',
      '--output=csv:$file',
      '-n',
    ], token: false);
    expect(dry, contains('Would write 3 issue(s) as csv to $file'));
    expect(File(file).existsSync(), isFalse);
  });

  test('IK-XSI-4: :snapshot writes every quest\'s issue items, archived ones '
      'included, as stored, into one file per run [2026-12-09]', () async {
    final clone = p.join(fx.root.path, 'tom_tests');
    final (out, r) = await run([':snapshot'], token: false, testsClone: clone);
    expect(r.success, isTrue, reason: out);
    final file =
        Directory(p.join(clone, 'snapshots')).listSync().single as File;
    expect(
      p.basename(file.path),
      matches(RegExp(r'^issues_\d{8}_\d{4}\.json$')),
    );
    expect(out, contains('Wrote a snapshot of 4 issue(s) to ${file.path}'));
    final doc = jsonDecode(file.readAsStringSync()) as Map;
    expect(doc['format'], 'tom-issue-snapshot');
    expect(doc['format_version'], 1);
    expect(doc['exported_at'], isA<String>());
    expect(
      [for (final q in doc['quests'] as List) (q as Map)['id']],
      ['alpha', 'beta'],
    );
    final issues = doc['issues'] as List;
    expect([for (final i in issues) (i as Map)['item']['id']], ids);
    final archived =
        issues.firstWhere((i) => (i as Map)['item']['id'] == ids[2]) as Map;
    expect(archived['archived'], isTrue);
    expect(archived['quest'], 'beta');
    expect(archived['file'], 'quests/beta/issues-archived.beta.todo.yaml');
    expect(archived['item']['processes'], isA<List>());
  });

  test('IK-XSI-5: :snapshot --output names the folder; without a folder or '
      'under -n nothing is written [2026-12-09]', () async {
    final dir = p.join(fx.root.path, 'backups');
    await run([':snapshot', '--output', dir], token: false);
    expect(Directory(dir).listSync(), hasLength(1));

    final (none, _) = await run([':snapshot'], token: false);
    expect(none, contains('nothing written'));

    final clone = p.join(fx.root.path, 'tom_tests');
    final (dry, _) = await run(
      [':snapshot', '-n'],
      token: false,
      testsClone: clone,
    );
    expect(dry, contains('Would write a snapshot of 4 issue(s) to $clone'));
    expect(Directory(clone).existsSync(), isFalse);
  });

  test('IK-XSI-6: :init creates the intake\'s and the mirror\'s labels in the '
      'incoming repositories, keeps those there, skips one it cannot read '
      '[2026-12-09]', () async {
    labels.labels['o/alpha'] = {
      'tom-rejected': {
        'name': 'tom-rejected',
        'color': '000000',
        'description': 'mine',
      },
    };
    labels.unreadable.add('o/gone');
    final (out, r) = await run([':init']);
    expect(r.success, isTrue, reason: out);
    final statuses = [
      'new',
      'analyzed',
      'assigned',
      'testing',
      'verifying',
      'resolved',
      'blocked',
      'closed',
      'duplicate',
      'wontfix',
    ];
    expect(labels.labels['o/extra']!.keys, {
      'tom-rejected',
      for (final s in statuses) 'tom-status:$s',
    });
    expect(
      labels.labels['o/extra']!['tom-status:testing'],
      containsPair('description', 'Tom issue status: Testing'),
    );
    expect(out, contains('o/alpha: Created 10 label(s), 1 there already'));
    expect(out, contains('o/extra: Created 11 label(s), 0 there already'));
    expect(out, contains('Not readable (skipped): o/gone'));
    expect(
      labels.labels['o/alpha']!['tom-rejected']!['color'],
      '000000',
      reason: 'a label that is there is kept',
    );
  });

  test('IK-XSI-7: :init --force sets the colour and description of the '
      'labels there; -n writes nothing; --quest names one quest\'s '
      'repositories; without a token it is refused [2026-12-09]', () async {
    labels.labels['o/alpha'] = {
      'tom-rejected': {
        'name': 'tom-rejected',
        'color': '000000',
        'description': 'mine',
      },
    };
    final (dry, _) = await run([':init', '--force', '-n']);
    expect(dry, contains('o/alpha: Would create 10 label(s), would update 1'));
    expect(labels.writes, isEmpty);

    final (forced, _) = await run([':init', '--force', '--quest', 'alpha']);
    expect(forced, contains('o/alpha: Created 10 label(s), updated 1'));
    expect(labels.labels['o/alpha']!['tom-rejected']!['color'], 'b60205');

    final (beta, _) = await run([':init', '--quest', 'beta']);
    expect(beta, contains('Quest beta has no incoming repository'));

    final (refused, r) = await run([':init'], token: false);
    expect(r.success, isFalse);
    expect(refused, contains('needs a GitHub token'));
  });

  test('IK-XSI-8: :import is no command any more; :export and :snapshot '
      'need no issue_tracking: either [2026-12-09]', () async {
    expect(issuekitTool.commands.map((c) => c.name), isNot(contains('import')));
    expect(
      createIssuekitExecutors(service: MockTestWorkflowService()).keys,
      isNot(contains('import')),
    );
    expect(
      intakeLabels(fx.service().facets.issue).keys,
      contains('tom-rejected'),
    );
  });
}
