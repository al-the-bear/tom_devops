/// `:test` / `:baseline` repair the tested project's repository's library
/// locks before they run (build_tom lockrep3, lock_currency_proposal § 4.3):
/// stale `tom_*` resolutions get tom_aibuild_base's targeted repair, a
/// tracked lock is reported and never moved, one summary line, once per
/// repository and run; offline it is skipped and says so; a nested clone's
/// locks are not this repository's; `--no-lock-repair` turns it off.
///
/// Test IDs: TK-LRS-1..6.
@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_test_kit/src/runner/lock_repair_step.dart';
import 'package:tom_test_kit/src/v2/testkit_tool.dart';

String lock(String tomX) =>
    'packages:\n'
    '  tom_x:\n'
    '    dependency: "direct main"\n'
    '    description:\n'
    '      name: tom_x\n'
    '    source: hosted\n'
    '    version: "$tomX"\n'
    'sdks:\n  dart: ">=3.0.0 <4.0.0"\n';

final index = MapPubDevIndex([
  PubPackage('tom_x', const [PubVersion('1.0.0'), PubVersion('1.2.0')]),
]);

class _Offline implements PubDevIndex {
  @override
  Future<PubPackage?> package(String name) async =>
      throw const PubDevUnavailable('offline');
}

void git(String dir, List<String> args) {
  final r = Process.runSync('git', [
    '-C',
    dir,
    '-c',
    'user.name=t',
    '-c',
    'user.email=t@example.org',
    ...args,
  ]);
  if (r.exitCode != 0) throw StateError('git ${args.join(' ')}: ${r.stderr}');
}

void main() {
  late Directory tmp;
  late String repo;
  late List<(String, List<String>)> calls;
  late StringBuffer out;

  String package(String rel, String tomX) {
    final dir = p.join(repo, rel);
    File(p.join(dir, 'pubspec.yaml'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('name: ${p.basename(rel)}\n');
    File(p.join(dir, 'pubspec.lock')).writeAsStringSync(lock(tomX));
    return dir;
  }

  Future<(int, String)> pub(List<String> command, String cwd) async {
    calls.add((p.relative(cwd, from: repo), command));
    File(p.join(cwd, 'pubspec.lock')).writeAsStringSync(lock('1.2.0'));
    return (0, 'Changed 1 dependency!');
  }

  LockRepairStep step({PubDevIndex? with_}) =>
      LockRepairStep(index: with_ ?? index, runner: pub, out: out);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('tk_lrs_');
    repo = p.join(tmp.resolveSymbolicLinksSync(), 'repo');
    Directory(repo).createSync();
    git(repo, ['init', '-q']);
    calls = [];
    out = StringBuffer();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('TK-LRS-1: a stale library lock of the repository moves before the '
      'run; one summary line [2026-12-28]', () async {
    final tested = package('a', '1.2.0');
    package('b', '1.0.0');
    await step().run(tested, dryRun: false);
    expect(calls.map((c) => '${c.$1} ${c.$2.join(' ')}'), [
      'b dart pub upgrade --unlock-transitive tom_x',
    ]);
    expect(
      File(p.join(repo, 'b', 'pubspec.lock')).readAsStringSync(),
      contains('"1.2.0"'),
    );
    expect(out.toString().trim().split('\n'), [
      'locks: 1 moved, 0 held in repo (b: tom_x 1.0.0 -> 1.2.0)',
    ]);
  });

  test(
    'TK-LRS-2: a tracked lock is reported, never moved [2026-12-28]',
    () async {
      final app = package('app', '1.0.0');
      git(repo, ['add', '-f', 'app/pubspec.yaml', 'app/pubspec.lock']);
      git(repo, ['commit', '-qm', 'app']);
      await step().run(app, dryRun: false);
      expect(calls, isEmpty);
      expect(
        out.toString(),
        contains(
          'locks: tracked app/pubspec.lock is stale (tom_x 1.0.0 -> 1.2.0), '
          'not moved: buildkit :locks --upgrade --path app, then commit it',
        ),
      );
      expect(
        out.toString(),
        contains('locks: 0 moved, 0 held, 1 tracked stale in repo'),
      );
    },
  );

  test('TK-LRS-3: once per repository and run; a nested clone\'s locks '
      'belong to it [2026-12-28]', () async {
    final a = package('a', '1.0.0');
    final nested = p.join(repo, 'nested');
    Directory(nested).createSync();
    git(nested, ['init', '-q']);
    package('nested/c', '1.0.0');
    final s = step();
    await s.run(a, dryRun: false);
    await s.run(a, dryRun: false);
    expect(calls.map((c) => c.$1), ['a']);
    await s.run(p.join(nested, 'c'), dryRun: false);
    expect(calls.map((c) => c.$1), ['a', 'nested/c']);
  });

  test('TK-LRS-4: offline the step is skipped and says so; outside a '
      'repository it does nothing [2026-12-28]', () async {
    final a = package('a', '1.0.0');
    await step(with_: _Offline()).run(a, dryRun: false);
    expect(calls, isEmpty);
    expect(out.toString(), contains('locks: skipped in repo, not measured'));
    out.clear();
    final loose = Directory(p.join(tmp.path, 'loose'))..createSync();
    await step().run(loose.path, dryRun: false);
    expect(out.toString(), isEmpty);
  });

  test('TK-LRS-5: a dry run plans and moves nothing [2026-12-28]', () async {
    final a = package('a', '1.0.0');
    await step().run(a, dryRun: true);
    expect(calls, isEmpty);
    expect(
      out.toString(),
      contains('locks: 1 to move, 0 held in repo, dry run'),
    );
  });

  test('TK-LRS-6: --no-lock-repair is an option of :test and :baseline '
      '[2026-12-28]', () {
    for (final command in [':test', ':baseline']) {
      final args = CliArgParser(toolDefinition: testkitTool)
          .parse([command, '--no-lock-repair']);
      expect(lockRepairOff(args), isTrue, reason: command);
    }
    expect(
      lockRepairOff(CliArgParser(toolDefinition: testkitTool).parse([':test'])),
      isFalse,
    );
  });
}
