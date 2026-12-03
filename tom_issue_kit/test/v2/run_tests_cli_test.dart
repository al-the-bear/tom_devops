/// `issuekit :run-tests` without `--github` runs testkit locally, so it needs
/// neither a GitHub token nor the `issuekit:` section; `--github` still does.
/// The same holds for the commands that touch only the workspace (`:scan`,
/// `:promote`, `:aggregate`).
///
/// Test IDs: IK-RTCLI-1..5.
@TestOn('vm')
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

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
    final project = Directory(p.join(root.path, 'calc'))..createSync();
    File(
      p.join(project.path, 'go.mod'),
    ).writeAsStringSync('module example.com/calc\n');
    final source = File(p.join(project.path, 'calc_test.go'))
      ..writeAsStringSync(
        'package calc\n\n// test-id: ZZ-1-X-1\nfunc TestA(t *testing.T) {}\n'
        '\n// test-id: ZZ-X-2\nfunc TestB(t *testing.T) {}\n',
      );

    final scan = await issuekit([':scan', '-s', project.path]);
    final scanOut = '${scan.stdout}${scan.stderr}';
    expect(scan.exitCode, 0, reason: scanOut);
    expect(scanOut, contains('ZZ-1-X-1'));
    expect(scanOut, isNot(contains('No GitHub token')));

    final promote = await issuekit([
      ':promote',
      'ZZ-X-2',
      '--issue',
      '1',
      '-s',
      project.path,
    ]);
    expect(promote.exitCode, 0, reason: '${promote.stdout}${promote.stderr}');
    expect(source.readAsStringSync(), contains('// test-id: ZZ-1-X-2'));
  });

  test('IK-RTCLI-4: a command that reaches a tracker still needs the token, '
      'also beside a workspace-only one [2026-12-03]', () async {
    for (final args in [
      [':verify', '1'],
      [':scan', ':sync'],
    ]) {
      final r = await issuekit(args);
      final out = '${r.stdout}${r.stderr}';
      expect(r.exitCode, isNot(0), reason: '$args: $out');
      expect(out, contains('No GitHub token'), reason: '$args');
    }
  });

  test('IK-RTCLI-5: :scan --state reads the tracker, so it needs the token '
      '[2026-12-03]', () async {
    final r = await issuekit([':scan', '--state', 'testing']);
    final out = '${r.stdout}${r.stderr}';
    expect(r.exitCode, isNot(0), reason: out);
    expect(out, contains('No GitHub token'));
  });
}
