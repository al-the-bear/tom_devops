/// `:validate`'s quest phase over a fixture quest tree (build_tom
/// 02_wst16): it lists the workspace's projects for the incoming
/// repositories, and that walk once followed a DMG staging folder's
/// `Applications` link into the machine's applications (25 minutes, no
/// output). The walk stays in the workspace and finishes in bounded time;
/// `--no-quests` checks only the projects scanned.
///
/// Test IDs: IK-VQP-1..3.
@TestOn('vm')
library;

import 'dart:io';

import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_issue_kit/src/services/test_scanner.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';

import '../helpers/quest_fixture.dart';

class _MockScanner extends Mock implements TestScanner {}

void main() {
  late QuestFixture fx;
  late Directory outside;
  setUp(() {
    fx = QuestFixture();
    // The product `parser` of alpha lists the project PARSE.
    fx.write('_ai/quests/alpha/quest.yaml', '''
type: folder
key: ALP
products:
  - id: parser
    name: The parser
    projects: [PARSE]
''');
    fx.write('parser_repo/pkg/pubspec.yaml', 'name: pkg\n');
    fx.write('parser_repo/pkg/buildkit.yaml', 'project_id: PARSE\n');
    // A DMG staging folder links the machine's applications, holding a
    // project of the same id; a link back up the tree loops.
    outside = Directory.systemTemp.createTempSync('ik_vqp_outside_');
    final app = p.join(outside.path, 'Big.app', 'pkg');
    Directory(app).createSync(recursive: true);
    File(p.join(app, 'pubspec.yaml')).writeAsStringSync('name: pkg\n');
    File(p.join(app, 'buildkit.yaml')).writeAsStringSync('project_id: OUT\n');
    Directory(
      p.join(fx.root.path, 'release', 'dmg'),
    ).createSync(recursive: true);
    Link(
      p.join(fx.root.path, 'release', 'dmg', 'Applications'),
    ).createSync(outside.path);
    Link(p.join(fx.root.path, 'release', 'loop')).createSync(fx.root.path);
  });
  tearDown(() {
    fx.dispose();
    outside.deleteSync(recursive: true);
  });

  test('IK-VQP-1: the projects the quest phase lists stay in the workspace, '
      'within a bound [2026-12-24]', () async {
    final root = fx.root.resolveSymbolicLinksSync();
    final folders = await workspaceProjectFolders(
      CliArgs(root: root),
    ).timeout(const Duration(seconds: 60));
    expect(folders.keys, contains('PARSE'));
    expect(folders.keys, isNot(contains('OUT')));
    for (final f in folders.values) {
      expect(p.isWithin(root, f), isTrue, reason: f);
    }
  });

  test('IK-VQP-2: the whole quest phase finishes within a bound over the '
      'fixture quest tree [2026-12-24]', () async {
    final root = fx.root.resolveSymbolicLinksSync();
    final executor = ValidateExecutor(_MockScanner(), (_) => fx.service());
    final result = await executor
        .afterTraversal(const [], CliArgs(root: root))
        .timeout(const Duration(seconds: 60));
    expect(result, isNotNull);
    expect(result!.success, isTrue, reason: result.message ?? result.error);
    expect(result.message, contains('Issues: the issue files'));
  });

  test(
    'IK-VQP-3: --no-quests reads no quest: without issue-linked tests in '
    'the scanned projects the phase has nothing to say [2026-12-24]',
    () async {
      var issuesRead = 0;
      var intakeRead = 0;
      final executor = ValidateExecutor(
        _MockScanner(),
        (_) {
          issuesRead++;
          return fx.service();
        },
        intake: (args, service) async {
          intakeRead++;
          return workspaceIntake(args, service);
        },
      );
      final result = await executor.afterTraversal(
        const [],
        CliArgs(
          root: fx.root.resolveSymbolicLinksSync(),
          extraOptions: const {'no-quests': true},
        ),
      );
      expect(result, isNull);
      expect(issuesRead, 0);
      expect(intakeRead, 0);
    },
  );
}
