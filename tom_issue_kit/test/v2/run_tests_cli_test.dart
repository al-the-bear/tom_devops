// issuekit: fixture-ids — the test ids in this file's sources are data.
/// `issuekit :run-tests` without `--github` runs testkit locally, so it needs
/// neither a GitHub token nor the `issuekit:` section; `--github` still does.
/// The same holds for the commands that touch only the workspace (`:scan`,
/// `:promote`, `:sync`, `:aggregate`) and for the issues kept in the quests.
///
/// Test IDs: IK-RTCLI-1..6.
@TestOn('vm')
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_issue_kit/src/quests/quest_issue_service.dart';

final _issuekit = p.join(Directory.current.path, 'bin', 'issuekit.dart');

void main() {
  late Directory root;
  late Map<String, String> env;

  setUp(() {
    root = Directory(
      Directory.systemTemp
          .createTempSync('ik_run_tests_')
          .resolveSymbolicLinksSync(),
    );
    File(p.join(root.path, 'buildkit_master.yaml')).writeAsStringSync('');
    env = Map.of(Platform.environment)
      ..remove('GITHUB_TOKEN')
      ..remove('GH_TOKEN')
      ..['TOM_WORKSPACE_ROOT'] = root.path;
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<ProcessResult> issuekit(List<String> args) => Process.run(
    'dart',
    ['run', _issuekit, ...args],
    workingDirectory: root.path,
    environment: env,
    includeParentEnvironment: false,
  );

  test('IK-RTCLI-1: a local :run-tests needs no token and no issuekit '
      'section [2026-11-17]', () async {
    final r = await issuekit([':run-tests', '-n']);
    final out = '${r.stdout}${r.stderr}';
    expect(r.exitCode, 0, reason: out);
    expect(out, contains('[DRY RUN] Would run testkit -R ${root.path} :test'));
    expect(out, isNot(contains('No GitHub token')));
  });

  test(
    'IK-RTCLI-2: :run-tests --github still needs the token [2026-11-17]',
    () async {
      final r = await issuekit([':run-tests', '--github', '-n']);
      final out = '${r.stdout}${r.stderr}';
      expect(r.exitCode, isNot(0), reason: out);
      expect(out, contains('No GitHub token'));
    },
  );

  test('IK-RTCLI-3: :scan and :promote need no token and no issuekit '
      'section [2026-12-03]', () async {
    File(p.join(root.path, '_ai', 'quests', 'zz', 'quest.yaml'))
      ..createSync(recursive: true)
      ..writeAsStringSync('type: folder\nkey: ZZ\n');
    final id = (await QuestIssueService(
      aiRoot: p.join(root.path, '_ai'),
      clock: () => DateTime.utc(2026, 12, 6, 10, 0, 1),
    ).create(quest: 'zz', title: 'A')).id;
    expect(id, 'ZZ-alfkAB');
    final project = Directory(p.join(root.path, 'calc'))..createSync();
    File(
      p.join(project.path, 'go.mod'),
    ).writeAsStringSync('module example.com/calc\n');
    final source = File(p.join(project.path, 'calc_test.go'))
      ..writeAsStringSync(
        'package calc\n\n// test-id: $id-X-1\nfunc TestA(t *testing.T) {}\n'
        '\n// test-id: ZZ-X-2\nfunc TestB(t *testing.T) {}\n',
      );

    final scan = await issuekit([':scan', '-s', project.path]);
    final scanOut = '${scan.stdout}${scan.stderr}';
    expect(scan.exitCode, 0, reason: scanOut);
    expect(scanOut, contains('$id-X-1'));
    expect(scanOut, isNot(contains('No GitHub token')));

    final promote = await issuekit([
      ':promote',
      'ZZ-X-2',
      '--issue',
      id,
      '-s',
      project.path,
    ]);
    expect(promote.exitCode, 0, reason: '${promote.stdout}${promote.stderr}');
    expect(source.readAsStringSync(), contains('// test-id: $id-X-2'));
  });

  test('IK-RTCLI-4: a command that reaches a tracker still needs the token, '
      'also beside a workspace-only one [2026-12-03]', () async {
    for (final args in [
      [':export', '--output=json'],
      [':scan', ':snapshot'],
    ]) {
      final r = await issuekit(args);
      final out = '${r.stdout}${r.stderr}';
      expect(r.exitCode, isNot(0), reason: '$args: $out');
      expect(out, contains('No GitHub token'), reason: '$args');
    }
  });

  test('IK-RTCLI-5: :scan --state and :sync read the issue items, so they '
      'need no token [2026-12-09]', () async {
    File(p.join(root.path, '_ai', 'quests', 'alpha', 'quest.yaml'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('type: folder\nkey: ALP\n');
    for (final args in [
      [':scan', '--state', 'testing'],
      [':sync'],
    ]) {
      final r = await issuekit(args);
      final out = '${r.stdout}${r.stderr}';
      expect(r.exitCode, 0, reason: '$args: $out');
      expect(out, isNot(contains('No GitHub token')), reason: '$args');
    }
  });

  test('IK-RTCLI-6: the issues kept in the quests need no token and no '
      'issuekit section [2026-12-09]', () async {
    File(p.join(root.path, '_ai', 'quests', 'alpha', 'quest.yaml'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('type: folder\nkey: ALP\n');
    final created = await issuekit([
      ':new',
      'Crash on start',
      '--quest',
      'alpha',
    ]);
    final out = '${created.stdout}${created.stderr}';
    expect(created.exitCode, 0, reason: out);
    expect(out, contains(RegExp(r'Created issue ALP-[a-z]')));
    final listed = await issuekit([':list', '--quest', 'alpha']);
    expect(listed.exitCode, 0, reason: '${listed.stdout}${listed.stderr}');
    expect('${listed.stdout}', contains('Crash on start'));
  });
}
