/// SCF13 — an issuekit option means the same thing wherever it is written
/// relative to its command name.
///
/// tom_build_base's parser routes by position: an option before the command
/// lands in `CliArgs.extraOptions`, one after it in
/// `commandArgs[<command>].options`. issuekit's executors read only
/// `extraOptions`, so every one of its 27 options was silently ignored in the
/// TRAILING position — the form its own help and the workspace docs use.
/// `issuekit :list --state closed` listed issues in every state.
///
/// The executor tests beside this one build `CliArgs` by hand with
/// `extraOptions`, which is exactly the position that already worked, so they
/// could not see it. These cases go through the real parser.
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart'
    hide ListExecutor, SyncExecutor;
import 'package:tom_issue_kit/src/quests/quest_issue_service.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';

import '../helpers/quest_fixture.dart';

CliArgs _parse(List<String> argv) =>
    CliArgParser(toolDefinition: issuekitTool).parse(argv);

void main() {
  late QuestFixture fx;
  late QuestIssueService issues;

  setUp(() async {
    fx = QuestFixture();
    issues = fx.service();
    final a = await issues.create(quest: 'alpha', title: 'Crash', severity: 'high');
    fx.now = fx.now.add(const Duration(seconds: 1));
    final b = await issues.create(quest: 'alpha', title: 'Parser hangs');
    await issues.transition(a.id, 'analyzed');
    await issues.transition(b.id, 'wontfix');
  });
  tearDown(() => fx.dispose());

  /// What `:list` printed for [argv].
  Future<String> list(List<String> argv) async {
    final result = await ListExecutor(
      (_) => issues,
    ).executeWithoutTraversal(_parse(argv));
    return [for (final r in result.itemResults) ?r.message].join('\n');
  }

  group('SCF13: options after the command name reach the executor', () {
    test('F-SCF13-1: `:list --state analyzed --severity high` filters by both '
        '[2026-09-29] (PASS)', () async {
      final args = _parse([':list', '--state', 'analyzed', '--severity', 'high']);
      expect(
        args.extraOptions['state'],
        isNull,
        reason: 'the fixture must exercise the trailing position',
      );
      final out = await list([':list', '--state', 'analyzed', '--severity', 'high']);
      expect(out, contains('Crash'));
      expect(out, isNot(contains('Parser hangs')));
      expect(await list([':list', '--state', 'analyzed', '--severity', 'low']), isEmpty);
    });

    test('F-SCF13-2: the leading position still works, and per-command wins '
        'when both are given [2026-09-29] (PASS)', () async {
      expect(await list(['--state', 'wontfix', ':list']), contains('Parser hangs'));
      final both = await list(['--state', 'wontfix', ':list', '--state', 'analyzed']);
      expect(both, contains('Crash'));
      expect(both, isNot(contains('Parser hangs')));
    });

    test('F-SCF13-5: `--project` reaches a command that visits no projects, '
        'before or after its name, although the parser files it as the '
        'project filter [2026-12-03]', () async {
      final id = issues.issues(quest: 'alpha').firstWhere((i) => i.status == 'analyzed').id;
      for (final (argv, project) in [
        ([':assign', id, '--project', 'D4'], 'D4'),
        (['--project', 'BK', ':assign', id], 'BK'),
        ([':assign', id, '-p', 'CR'], 'CR'),
      ]) {
        final result = await AssignExecutor(
          (_) => issues,
        ).executeWithoutTraversal(_parse(argv));
        expect(result.success, isTrue, reason: '$argv: ${result.errorMessage}');
        expect(
          issues.get(id).issue.tests.map((t) => t['project']),
          contains(project),
        );
      }
    });

    test(
      'F-SCF13-4: `:search parser --quest alpha` — a positional and a '
      'trailing option together, the documented shape [2026-09-29] (PASS)',
      () async {
        final result = await SearchExecutor(
          (_) => issues,
        ).executeWithoutTraversal(_parse([':search', 'parser', '--quest', 'alpha']));
        final out = [for (final r in result.itemResults) ?r.message].join();
        expect(out, contains('Parser hangs'));
        final none = await SearchExecutor(
          (_) => issues,
        ).executeWithoutTraversal(_parse([':search', 'parser', '--quest', 'beta']));
        expect(none.itemResults, isEmpty);
      },
    );

    test('F-SCF13-3: no executor reads `args.extraOptions` directly '
        '[2026-09-29] (PASS)', () {
      // Every site goes through `CliArgs.optionsFor(<command>)`, so the
      // trailing position counts.
      for (final file in [
        'lib/src/v2/issuekit_executors.dart',
        'lib/src/v2/quest_issue_executors.dart',
      ]) {
        final source = File(file).readAsStringSync();
        final direct = RegExp(r'args\.extraOptions').allMatches(source).length;
        expect(
          direct,
          0,
          reason:
              '$file: read options with args.optionsFor(<command>) so the '
              'trailing position counts; extraOptions alone is only the '
              'leading one',
        );
      }
    });
  });
}
