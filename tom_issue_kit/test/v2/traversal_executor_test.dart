// issuekit: fixture-ids — the test ids in this file's sources are data.
/// Unit tests for traversal-based issuekit command executors.
///
/// Tests for ScanExecutor, PromoteExecutor,
/// ValidateExecutor and ShowExecutor. These executors use [TestScanner] for
/// filesystem operations and process projects during workspace traversal.
/// SyncExecutor and AggregateExecutor, which report over all projects, are
/// tested in `sync_aggregate_test.dart`.
@TestOn('vm')
library;

import 'dart:io';

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart'
    hide ListExecutor, SyncExecutor;
import 'package:tom_issue_kit/src/quests/quest_issue_service.dart';
import 'package:tom_issue_kit/src/services/test_scanner.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';

import '../helpers/fixtures.dart';
import '../helpers/quest_fixture.dart';

// =============================================================================
// Test Helpers
// =============================================================================

/// Create a [CommandContext] for testing with a temporary directory.
CommandContext createTestContext({
  required String path,
  String executionRoot = '/workspace',
}) {
  return CommandContext(
    fsFolder: FsFolder(path: path),
    natures: [],
    executionRoot: executionRoot,
  );
}

/// Create a [TestIdMatch] fixture for mocking scanner results.
/// A test match of [testId], its parts read by the grammar.
TestIdMatch createTestIdMatch({
  String testId = 'D4-alfkAq-PAR-7',
  String filePath = '/projects/d4rt/test/parser_test.dart',
  int line = 15,
  String description = 'D4-alfkAq-PAR-7: Parser handles nested arrays',
}) {
  final parts = parseTestId(testId)!;
  return TestIdMatch(
    testId: testId,
    prefix: parts.prefix,
    issueId: parts.issueId,
    part: parts.part,
    filePath: filePath,
    line: line,
    description: description,
  );
}

void main() {
  late MockTestScanner mockScanner;
  late MockIssueService mockService;
  late CommandContext context;

  setUp(() {
    mockScanner = MockTestScanner();
    mockService = MockIssueService();
    context = createTestContext(path: '/projects/d4rt');
  });

  // ===========================================================================
  // IK-EXE-SCN: ScanExecutor
  // ===========================================================================

  group('IK-EXE-SCN: ScanExecutor [2026-02-14]', () {
    late ScanExecutor executor;

    setUp(() {
      executor = ScanExecutor(mockScanner, _noIssues);
    });

    test('IK-EXE-SCN-1: finds issue-linked tests in project', () async {
      final matches = [
        createTestIdMatch(
          testId: 'D4-alfkAq-PAR-7',
          filePath: '/projects/d4rt/test/parser_test.dart',
          line: 15,
        ),
        createTestIdMatch(
          testId: 'D4-alfkBn-LEX-3',
          filePath: '/projects/d4rt/test/lexer_test.dart',
          line: 42,
        ),
      ];

      when(() => mockScanner.scanProject(any())).thenReturn(matches);

      final result = await executor.execute(
        context,
        const CliArgs(),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('Found 2 test(s)'));
      expect(result.message, contains('D4-alfkAq-PAR-7'));
      expect(result.message, contains('D4-alfkBn-LEX-3'));
      verify(() => mockScanner.scanProject('/projects/d4rt')).called(1);
    });

    test('IK-EXE-SCN-2: filters by issue id', () async {
      when(() => mockScanner.scanProject(any())).thenReturn([
        createTestIdMatch(testId: 'D4-alfkAq-PAR-7'),
        createTestIdMatch(testId: 'D4-alfkBn-LEX-3'),
      ]);

      final result = await executor.execute(
        context,
        const CliArgs(positionalArgs: ['D4-alfkAq']),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('Found 1 test(s)'));
      expect(result.message, contains('D4-alfkAq-PAR-7'));
      expect(result.message, isNot(contains('D4-alfkBn-LEX-3')));
    });

    test('IK-EXE-SCN-3: returns empty when no issue-linked tests', () async {
      when(() => mockScanner.scanProject(any())).thenReturn([]);

      final result = await executor.execute(
        context,
        const CliArgs(),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('No issue-linked tests found'));
    });

    test('IK-EXE-SCN-4: marks a stub, the issue id alone', () async {
      when(() => mockScanner.scanProject(any())).thenReturn([
        createTestIdMatch(testId: 'D4-alfkAq-PAR-7'),
        createTestIdMatch(
          testId: 'D4-alfkBn',
          filePath: '/projects/d4rt/test/stub_test.dart',
          line: 5,
        ),
      ]);

      final result = await executor.execute(context, const CliArgs());

      expect(result.success, isTrue);
      expect(result.message, contains('Found 2 test(s)'));
      expect(
        result.message,
        matches(RegExp(r'D4-alfkBn +test/stub_test\.dart:5 \(stub\)')),
      );
    });
  });

  // ===========================================================================
  // IK-EXE-PRM: PromoteExecutor
  // ===========================================================================

  group('IK-EXE-PRM: PromoteExecutor [2026-02-14]', () {
    late PromoteExecutor executor;
    late Directory tempDir;
    late QuestFixture fx;
    late String issueId;

    setUp(() async {
      fx = QuestFixture();
      issueId = (await fx.service().create(quest: 'alpha', title: 'Bug')).id;
      executor = PromoteExecutor(mockScanner, (_) => fx.service());
      tempDir = Directory.systemTemp.createTempSync('issuekit_promote_');
    });

    tearDown(() {
      tempDir.deleteSync(recursive: true);
      fx.dispose();
    });

    test('IK-EXE-PRM-1: promotes test ID with dry-run', () async {
      final match = createTestIdMatch(
        testId: 'D4-PAR-7',
        filePath: '/projects/d4rt/test/parser_test.dart',
        line: 15,
      );

      when(() => mockScanner.scanProject(any())).thenReturn([match]);

      final result = await executor.execute(
        context,
        CliArgs(
          positionalArgs: const ['D4-PAR-7'],
          extraOptions: {'issue': issueId},
          dryRun: true,
        ),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('Would rename'));
      expect(result.message, contains('D4-PAR-7 → $issueId-PAR-7'));
    });

    test('IK-EXE-PRM-2: applies the rename and records the id in the '
        "issue's entry for the project", () async {
      final testFile = File('${tempDir.path}/test/parser_test.dart');
      testFile.parent.createSync(recursive: true);
      testFile.writeAsStringSync(
        "test('D4-PAR-7: Parser handles arrays', () {});\n",
      );
      File('${tempDir.path}/buildkit.yaml').writeAsStringSync(
        'project_id: D4\n',
      );

      final tempContext = createTestContext(path: tempDir.path);
      final match = createTestIdMatch(
        testId: 'D4-PAR-7',
        filePath: testFile.path,
        line: 1,
      );

      when(() => mockScanner.scanProject(any())).thenReturn([match]);

      final result = await executor.execute(
        tempContext,
        CliArgs(
          positionalArgs: const ['D4-PAR-7'],
          extraOptions: {'issue': issueId},
        ),
      );

      expect(result.success, isTrue, reason: result.error);
      expect(result.message, contains('Promoted'));

      final content = testFile.readAsStringSync();
      expect(content, contains("'$issueId-PAR-7:"));
      expect(content, isNot(contains("'D4-PAR-7:")));
      expect(fx.service().get(issueId).issue.tests, [
        {
          'project': 'D4',
          'ids': ['$issueId-PAR-7'],
        },
      ]);
    });

    test('IK-EXE-PRM-3: reports not found in project', () async {
      when(() => mockScanner.scanProject(any())).thenReturn([]);

      final result = await executor.execute(
        context,
        CliArgs(
          positionalArgs: const ['D4-PAR-99'],
          extraOptions: {'issue': issueId},
        ),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('not found in project'));
    });

    test('IK-EXE-PRM-4: fails when missing test-id', () async {
      final result = await executor.execute(
        context,
        CliArgs(extraOptions: {'issue': issueId}),
      );

      expect(result.success, isFalse);
      expect(result.error, contains('Missing required argument: test-id'));
    });

    test('IK-EXE-PRM-5: fails when missing --issue', () async {
      final result = await executor.execute(
        context,
        const CliArgs(positionalArgs: ['D4-PAR-7']),
      );

      expect(result.success, isFalse);
      expect(result.error, contains('Missing required option: --issue'));
    });

    test('IK-EXE-PRM-6: refuses a test that is already an issue\'s', () async {
      when(() => mockScanner.scanProject(any())).thenReturn([
        createTestIdMatch(testId: '$issueId-PAR-7'),
      ]);

      final result = await executor.execute(
        context,
        CliArgs(
          positionalArgs: ['$issueId-PAR-7'],
          extraOptions: {'issue': issueId},
          dryRun: true,
        ),
      );

      expect(result.success, isFalse);
      expect(result.error, contains('already a test of issue $issueId'));
    });

    test('IK-EXE-PRM-7: handles multiple occurrences in file', () async {
      final testFile = File('${tempDir.path}/test/parser_test.dart');
      testFile.parent.createSync(recursive: true);
      testFile.writeAsStringSync(
        "// Reference: D4-PAR-7\n"
        "test('D4-PAR-7: Parser handles arrays', () {\n"
        "  // linked to D4-PAR-7\n"
        "});\n",
      );

      final tempContext = createTestContext(path: tempDir.path);
      final match = createTestIdMatch(
        testId: 'D4-PAR-7',
        filePath: testFile.path,
        line: 2,
      );

      when(() => mockScanner.scanProject(any())).thenReturn([match]);

      final result = await executor.execute(
        tempContext,
        CliArgs(
          positionalArgs: const ['D4-PAR-7'],
          extraOptions: {'issue': issueId},
        ),
      );

      expect(result.success, isTrue);
      final content = testFile.readAsStringSync();
      expect(content.contains('$issueId-PAR-7'), isTrue);
      expect(content.contains("'D4-PAR-7"), isFalse);
    });

    test('IK-EXE-PRM-8: refuses a module part the issue has in another '
        'project, and takes another with --as [2026-12-09]', () async {
      await fx.service().recordScan(issueId, {
        'OTHER': ['$issueId-PAR-7'],
      }, DateTime.utc(2026, 12, 9));
      when(() => mockScanner.scanProject(any())).thenReturn([
        createTestIdMatch(testId: 'D4-PAR-7'),
      ]);

      final refused = await executor.execute(
        context,
        CliArgs(
          positionalArgs: const ['D4-PAR-7'],
          extraOptions: {'issue': issueId},
          dryRun: true,
        ),
      );
      expect(refused.success, isFalse);
      expect(
        refused.error,
        contains('$issueId already has the module part PAR-7 (in OTHER)'),
      );

      final renamed = await executor.execute(
        context,
        CliArgs(
          positionalArgs: const ['D4-PAR-7'],
          extraOptions: {'issue': issueId, 'as': 'PAR-7B'},
          dryRun: true,
        ),
      );
      expect(renamed.success, isTrue, reason: renamed.error);
      expect(renamed.message, contains('D4-PAR-7 → $issueId-PAR-7B'));
    });

    test('IK-EXE-PRM-9: refuses an issue id that does not resolve and a '
        'part out of the grammar [2026-12-09]', () async {
      when(() => mockScanner.scanProject(any())).thenReturn([
        createTestIdMatch(testId: 'D4-PAR-7'),
      ]);
      final unknown = await executor.execute(
        context,
        const CliArgs(
          positionalArgs: ['D4-PAR-7'],
          extraOptions: {'issue': 'ZZ-alfkqd'},
        ),
      );
      expect(unknown.success, isFalse);
      expect(unknown.error, contains('Issue ZZ-alfkqd not found'));

      final badPart = await executor.execute(
        context,
        CliArgs(
          positionalArgs: const ['D4-PAR-7'],
          extraOptions: {'issue': issueId, 'as': 'par-7'},
        ),
      );
      expect(badPart.success, isFalse);
      expect(badPart.error, contains('"par-7" is no module part'));
    });
  });

  // ===========================================================================
  // IK-EXE-VAL: ValidateExecutor
  // ===========================================================================

  group('IK-EXE-VAL: ValidateExecutor [2026-02-14]', () {
    late ValidateExecutor executor;
    late Directory tempDir;

    setUp(() {
      executor = ValidateExecutor(mockScanner, _noIssues);
      tempDir = Directory.systemTemp.createTempSync('issuekit_validate_');
    });

    tearDown(() {
      tempDir.deleteSync(recursive: true);
    });

    test('IK-EXE-VAL-1: validates clean project', () async {
      final matches = [
        createTestIdMatch(
          testId: 'D4-PAR-7',
        ),
        createTestIdMatch(
          testId: 'D4-alfkAq-LEX-3',
        ),
      ];

      when(() => mockScanner.scanProject(any())).thenReturn(matches);
      // Check 3: issue #42 exists
      when(() => mockService.getIssue(42))
          .thenAnswer((_) async => createTestIssue(number: 42));

      final result = await executor.execute(
        context,
        const CliArgs(),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('2 tests validated'));
      expect(result.message, contains('no issues'));
    });

    test('IK-EXE-VAL-2: detects duplicate project-specific IDs', () async {
      final matches = [
        createTestIdMatch(
          testId: 'D4-PAR-7',
          filePath: '/projects/d4rt/test/parser_test.dart',
          line: 10,
        ),
        createTestIdMatch(
          testId: 'D4-PAR-7',
          filePath: '/projects/d4rt/test/parser_v2_test.dart',
          line: 20,
        ),
      ];

      when(() => mockScanner.scanProject(any())).thenReturn(matches);

      final result = await executor.execute(
        context,
        const CliArgs(),
      );

      expect(result.success, isFalse);
      expect(result.message, contains('Duplicate D4-PAR-7'));
    });

    test('IK-EXE-VAL-3: detects regular+promoted conflict', () async {
      final matches = [
        createTestIdMatch(
          testId: 'D4-PAR-7',
        ),
        createTestIdMatch(
          testId: 'D4-alfkAq-PAR-7',
        ),
      ];

      when(() => mockScanner.scanProject(any())).thenReturn(matches);
      // Check 3: issue #42 exists (but conflict takes precedence)
      when(() => mockService.getIssue(42))
          .thenAnswer((_) async => createTestIssue(number: 42));

      final result = await executor.execute(
        context,
        const CliArgs(),
      );

      expect(result.success, isFalse);
      expect(result.message, contains('Conflict'));
      expect(result.message, contains('D4-PAR-7'));
      expect(result.message, contains('D4-alfkAq-PAR-7'));
    });

    test('IK-EXE-VAL-4: returns empty for no tests', () async {
      when(() => mockScanner.scanProject(any())).thenReturn([]);

      final result = await executor.execute(
        context,
        const CliArgs(),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('No tests found'));
    });

    test('IK-EXE-VAL-6: reports both errors and warnings together', () async {
      // Per spec: output has Errors section and Warnings section
      final matches = [
        createTestIdMatch(
          testId: 'D4-PAR-7',
          filePath: '/projects/d4rt/test/parser_test.dart',
          line: 10,
        ),
        createTestIdMatch(
          testId: 'D4-PAR-7',
          filePath: '/projects/d4rt/test/other_test.dart',
          line: 20,
        ),
        createTestIdMatch(
          testId: 'D4-alfkQn-LEX-3',
        ),
      ];

      when(() => mockScanner.scanProject(any())).thenReturn(matches);
      when(() => mockService.getIssue(999))
          .thenThrow(Exception('Issue not found'));

      final result = await executor.execute(
        context,
        const CliArgs(),
      );

      // Has errors → failure
      expect(result.success, isFalse);
      expect(result.message, contains('error(s)'));
      expect(result.message, contains('Duplicate D4-PAR-7'));
    });

    test('IK-EXE-VAL-8: reports multiple duplicate groups separately', () async {
      // Multiple groups of duplicates should all be reported
      final matches = [
        createTestIdMatch(
          testId: 'D4-PAR-7',
          filePath: '/projects/d4rt/test/file_a.dart',
          line: 10,
        ),
        createTestIdMatch(
          testId: 'D4-PAR-7',
          filePath: '/projects/d4rt/test/file_b.dart',
          line: 20,
        ),
        createTestIdMatch(
          testId: 'D4-LEX-3',
          filePath: '/projects/d4rt/test/file_a.dart',
          line: 30,
        ),
        createTestIdMatch(
          testId: 'D4-LEX-3',
          filePath: '/projects/d4rt/test/file_c.dart',
          line: 40,
        ),
      ];

      when(() => mockScanner.scanProject(any())).thenReturn(matches);

      final result = await executor.execute(
        context,
        const CliArgs(),
      );

      expect(result.success, isFalse);
      expect(result.message, contains('Duplicate D4-PAR-7'));
      expect(result.message, contains('Duplicate D4-LEX-3'));
      expect(result.message, contains('2 error(s)'));
    });

    test('IK-EXE-VAL-9: multiple conflicts reported separately', () async {
      // Multiple regular+promoted conflicts - different file paths
      final matches = [
        createTestIdMatch(
          testId: 'D4-PAR-7',
          filePath: '/projects/d4rt/test/parser_a.dart',
          line: 10,
        ),
        createTestIdMatch(
          testId: 'D4-alfkAq-PAR-7',
          filePath: '/projects/d4rt/test/parser_b.dart',
          line: 20,
        ),
        createTestIdMatch(
          testId: 'D4-LEX-3',
          filePath: '/projects/d4rt/test/lexer_a.dart',
          line: 30,
        ),
        createTestIdMatch(
          testId: 'D4-alfkBn-LEX-3',
          filePath: '/projects/d4rt/test/lexer_b.dart',
          line: 40,
        ),
      ];

      when(() => mockScanner.scanProject(any())).thenReturn(matches);
      when(() => mockService.getIssue(42))
          .thenAnswer((_) async => createTestIssue(number: 42));
      when(() => mockService.getIssue(99))
          .thenAnswer((_) async => createTestIssue(number: 99));

      final result = await executor.execute(
        context,
        const CliArgs(),
      );

      expect(result.success, isFalse);
      expect(result.message, contains('Conflict: regular D4-PAR-7'));
      expect(result.message, contains('Conflict: regular D4-LEX-3'));
      // Regular+promoted pairs are reported as conflicts only, not duplicates
      expect(result.message, contains('2 error(s)'));
    });

    test('IK-EXE-VAL-11: --fix with dry-run reports would-remove', () async {
      // Regular+promoted conflict with --fix and --dry-run
      final matches = [
        createTestIdMatch(
          testId: 'D4-PAR-7',
          filePath: '/projects/d4rt/test/parser_a.dart',
          line: 10,
        ),
        createTestIdMatch(
          testId: 'D4-alfkAq-PAR-7',
          filePath: '/projects/d4rt/test/parser_b.dart',
          line: 20,
        ),
      ];

      when(() => mockScanner.scanProject(any())).thenReturn(matches);
      when(() => mockService.getIssue(42))
          .thenAnswer((_) async => createTestIssue(number: 42));

      final result = await executor.execute(
        context,
        const CliArgs(
          extraOptions: {'fix': true},
          dryRun: true,
        ),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('fix(es)'));
      expect(result.message, contains('Would remove D4-PAR-7'));
      expect(result.message, contains('promoted D4-alfkAq-PAR-7 exists'));
    });

    test('IK-EXE-VAL-12: --fix applies to source file', () async {
      // Create a temp test file with regular ID
      final testFile = File('${tempDir.path}/test/parser_test.dart');
      testFile.parent.createSync(recursive: true);
      testFile.writeAsStringSync(
        "test('D4-PAR-7: Parser handles arrays', () {});\n",
      );

      final tempContext = createTestContext(path: tempDir.path);

      final regularMatch = createTestIdMatch(
        testId: 'D4-PAR-7',
        filePath: testFile.path,
        line: 1,
      );
      final promotedMatch = createTestIdMatch(
        testId: 'D4-alfkAq-PAR-7',
        filePath: '${tempDir.path}/test/other_test.dart',
        line: 5,
      );

      when(() => mockScanner.scanProject(any()))
          .thenReturn([regularMatch, promotedMatch]);
      when(() => mockService.getIssue(42))
          .thenAnswer((_) async => createTestIssue(number: 42));

      final result = await executor.execute(
        tempContext,
        const CliArgs(extraOptions: {'fix': true}),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('fix(es)'));
      expect(result.message, contains('Removed D4-PAR-7'));

      // Verify file was modified
      final content = testFile.readAsStringSync();
      expect(content, contains('// REMOVED by :validate --fix'));
      expect(content, contains('promoted version exists'));
    });

    test('IK-EXE-VAL-13: --fix without conflicts has no fixes', () async {
      // No conflicts to fix
      final matches = [
        createTestIdMatch(
          testId: 'D4-PAR-7',
          filePath: '/projects/d4rt/test/parser_a.dart',
          line: 10,
        ),
        createTestIdMatch(
          testId: 'D4-alfkAq-LEX-3',
          filePath: '/projects/d4rt/test/lexer_b.dart',
          line: 20,
        ),
      ];

      when(() => mockScanner.scanProject(any())).thenReturn(matches);
      when(() => mockService.getIssue(42))
          .thenAnswer((_) async => createTestIssue(number: 42));

      final result = await executor.execute(
        context,
        const CliArgs(extraOptions: {'fix': true}),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('validated'));
      expect(result.message, contains('no issues'));
    });
  });

  // ===========================================================================
  // IK-EXE-SHW-TRV: ShowExecutor (traversal path)
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-SCN: ScanExecutor (additional spec-driven tests)
  // ===========================================================================

  group('IK-EXE-SCN: ScanExecutor additional [2026-02-15]', () {
    late ScanExecutor executor;

    setUp(() {
      executor = ScanExecutor(mockScanner, _noIssues);
    });

    test('IK-EXE-SCN-5: a positional that is no issue id filters to nothing '
        'of it', () async {
      when(() => mockScanner.scanProject(any())).thenReturn([
        createTestIdMatch(testId: 'D4-alfkAq-PAR-7'),
      ]);

      final result = await executor.execute(
        context,
        const CliArgs(positionalArgs: ['abc']),
      );

      expect(result.success, isTrue);
      expect(result.message, 'No tests for issue abc');
      verify(() => mockScanner.scanProject('/projects/d4rt')).called(1);
    });

    test('IK-EXE-SCN-6: output contains relative file paths', () async {
      final matches = [
        createTestIdMatch(
          testId: 'D4-alfkAq-PAR-7',
          filePath: '/projects/d4rt/test/parser_test.dart',
          line: 15,
        ),
      ];

      when(() => mockScanner.scanProject(any())).thenReturn(matches);

      final result = await executor.execute(
        context,
        const CliArgs(),
      );

      expect(result.success, isTrue);
      // File path should be relative (stripped of context.path prefix)
      expect(result.message, contains('test/parser_test.dart'));
      expect(result.message, contains(':15'));
    });

    test('IK-EXE-SCN-7: output contains line numbers', () async {
      final matches = [
        createTestIdMatch(
          testId: 'D4-alfkAq-PAR-7',
          filePath: '/projects/d4rt/test/parser_test.dart',
          line: 42,
        ),
      ];

      when(() => mockScanner.scanProject(any())).thenReturn(matches);

      final result = await executor.execute(
        context,
        const CliArgs(),
      );

      expect(result.success, isTrue);
      expect(result.message, contains(':42'));
    });
  });

  // ===========================================================================
  // IK-EXE-FAC: Factory function (updated for traversal executors)
  // ===========================================================================

  group('IK-EXE-FAC-TRV: factory with TestScanner [2026-02-14]', () {
    test('IK-EXE-FAC-TRV-1: factory accepts custom TestScanner', () {
      final executors = _unwrapped(
        createIssuekitExecutors(service: mockService, scanner: mockScanner),
      );

      expect(executors['scan'], isA<ScanExecutor>());
      expect(executors['promote'], isA<PromoteExecutor>());
      expect(executors['validate'], isA<ValidateExecutor>());
      expect(executors['sync'], isA<SyncExecutor>());
      expect(executors['aggregate'], isA<AggregateExecutor>());
    });

    test('IK-EXE-FAC-TRV-2: factory creates default TestScanner', () {
      final executors = _unwrapped(createIssuekitExecutors(service: mockService));

      // All traversal executors should be created even without explicit scanner
      expect(executors['scan'], isA<ScanExecutor>());
      expect(executors['promote'], isA<PromoteExecutor>());
      expect(executors['validate'], isA<ValidateExecutor>());
      expect(executors['sync'], isA<SyncExecutor>());
      expect(executors['aggregate'], isA<AggregateExecutor>());
    });
  });
}

/// The factory's executors without their [ResultPrintingExecutor] wrapper:
/// the command's own executor.
Map<String, CommandExecutor> _unwrapped(Map<String, CommandExecutor> map) => {
  for (final MapEntry(:key, :value) in map.entries)
    key: value is ResultPrintingExecutor ? value.inner : value,
};

/// The issues of a run, never read by the per-project checks these tests
/// call.
QuestIssueService _noIssues(CliArgs args) =>
    throw StateError('the quest issues are not read here');
