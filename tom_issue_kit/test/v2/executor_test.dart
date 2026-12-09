/// Unit tests for issuekit command executors.
///
/// Tests that the wired executors correctly delegate to IssueService
/// and handle arguments, errors, and result formatting.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart' hide ListExecutor, SyncExecutor;
import 'package:tom_github_api/tom_github_api.dart';
import 'package:tom_issue_kit/src/services/issue_service.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';

import '../helpers/fixtures.dart';

void main() {
  late MockIssueService mockService;

  setUp(() {
    mockService = MockIssueService();
  });

  // ===========================================================================
  // IK-EXE-NEW: NewIssueExecutor
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-EDT: EditIssueExecutor
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-SHW: ShowExecutor
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-LST: ListExecutor
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-SRC: SearchExecutor
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-CLS: CloseExecutor
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-ROP: ReopenExecutor
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-ANZ: AnalyzeExecutor
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-ASN: AssignExecutor
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-RSV: ResolveExecutor
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-SUM: SummaryExecutor
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-LNK: LinkExecutor
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-EXP: ExportExecutor
  // ===========================================================================

  group('IK-EXE-EXP: ExportExecutor [2026-02-13]', () {
    late ExportExecutor executor;

    setUp(() {
      executor = ExportExecutor(mockService);
    });

    test('IK-EXE-EXP-1: exports issues and builds result', () async {
      when(() => mockService.exportIssues(
            repo: any(named: 'repo'),
            state: any(named: 'state'),
            severity: any(named: 'severity'),
            project: any(named: 'project'),
            tags: any(named: 'tags'),
            includeAll: any(named: 'includeAll'),
          )).thenAnswer((_) async => [
            createTestIssue(number: 1, title: 'Bug A'),
            createTestIssue(number: 2, title: 'Bug B'),
          ]);

      late ToolResult result;
      final printed = await _printedLines(
        () async => result = await executor.executeWithoutTraversal(
          const CliArgs(extraOptions: {'output': 'json'}),
        ),
      );

      expect(result.success, isTrue);
      expect(result.processedCount, 2);
      final data = jsonDecode(printed.join('\n')) as List;
      expect([for (final r in data) r['number']], [1, 2]);
    });

    test('IK-EXE-EXP-2: passes filters to service', () async {
      when(() => mockService.exportIssues(
            repo: any(named: 'repo'),
            state: any(named: 'state'),
            severity: any(named: 'severity'),
            project: any(named: 'project'),
            tags: any(named: 'tags'),
            includeAll: any(named: 'includeAll'),
          )).thenAnswer((_) async => []);

      await executor.executeWithoutTraversal(
        const CliArgs(
          extraOptions: {
            'output': 'json',
            'repo': 'tests',
            'severity': 'high',
            'project': 'D4',
            'all': true,
          },
        ),
      );

      verify(() => mockService.exportIssues(
            repo: 'tests',
            state: null,
            severity: 'high',
            project: 'D4',
            tags: null,
            includeAll: true,
          )).called(1);
    });

    test('IK-EXE-EXP-3: fails on service exception', () async {
      when(() => mockService.exportIssues(
            repo: any(named: 'repo'),
            state: any(named: 'state'),
            severity: any(named: 'severity'),
            project: any(named: 'project'),
            tags: any(named: 'tags'),
            includeAll: any(named: 'includeAll'),
          )).thenThrow(Exception('API error'));

      final result = await executor.executeWithoutTraversal(
        const CliArgs(extraOptions: {'output': 'json'}),
      );

      expect(result.success, isFalse);
    });
  });

  // ===========================================================================
  // IK-EXE-IMP: ImportExecutor
  // ===========================================================================

  group('IK-EXE-IMP: ImportExecutor [2026-02-13]', () {
    late ImportExecutor executor;

    setUp(() {
      executor = ImportExecutor(mockService);
    });

    test('IK-EXE-IMP-1: fails when file not found', () async {
      final result = await executor.executeWithoutTraversal(
        const CliArgs(
          positionalArgs: ['issues.yaml'],
        ),
      );

      expect(result.success, isFalse);
      expect(result.errorMessage, contains('File not found'));
      expect(result.errorMessage, contains('issues.yaml'));
    });

    test('IK-EXE-IMP-2: fails without file path', () async {
      final result = await executor.executeWithoutTraversal(
        const CliArgs(),
      );

      expect(result.success, isFalse);
      expect(result.errorMessage, contains('file path'));
    });

    test('IK-EXE-IMP-3: reports dry-run in message', () async {
      final result = await executor.executeWithoutTraversal(
        const CliArgs(
          positionalArgs: ['issues.yaml'],
          extraOptions: {'dry-run': true},
        ),
      );

      expect(result.success, isTrue);
      expect(result.itemResults.first.message, contains('Dry-run'));
    });
  });

  // ===========================================================================
  // IK-EXE-INIT: InitExecutor
  // ===========================================================================

  group('IK-EXE-INIT: InitExecutor [2026-02-13]', () {
    late InitExecutor executor;

    setUp(() {
      executor = InitExecutor(mockService);
    });

    test('IK-EXE-INIT-1: initializes labels on success', () async {
      when(() => mockService.initLabels(
            repo: any(named: 'repo'),
            force: any(named: 'force'),
          )).thenAnswer((_) async => InitResult(
            issuesLabelsCreated: 14,
            testsLabelsCreated: 4,
          ));

      final result = await executor.executeWithoutTraversal(
        const CliArgs(),
      );

      expect(result.success, isTrue);
      expect(result.processedCount, 18);
      expect(result.itemResults.first.message, contains('14 issue labels'));
      expect(result.itemResults.first.message, contains('4 test labels'));
    });

    test('IK-EXE-INIT-2: passes repo and force options', () async {
      when(() => mockService.initLabels(
            repo: any(named: 'repo'),
            force: any(named: 'force'),
          )).thenAnswer((_) async => InitResult(
            issuesLabelsCreated: 14,
            testsLabelsCreated: 0,
          ));

      await executor.executeWithoutTraversal(
        const CliArgs(
          extraOptions: {'repo': 'issues', 'force': true},
        ),
      );

      verify(() => mockService.initLabels(
            repo: 'issues',
            force: true,
          )).called(1);
    });

    test('IK-EXE-INIT-3: fails on service exception', () async {
      when(() => mockService.initLabels(
            repo: any(named: 'repo'),
            force: any(named: 'force'),
          )).thenThrow(Exception('Permission denied'));

      final result = await executor.executeWithoutTraversal(
        const CliArgs(),
      );

      expect(result.success, isFalse);
      expect(result.errorMessage, contains('initialize'));
    });
  });

  // ===========================================================================
  // IK-EXE-SNP: SnapshotExecutor
  // ===========================================================================

  group('IK-EXE-SNP: SnapshotExecutor [2026-02-13]', () {
    late SnapshotExecutor executor;

    setUp(() {
      executor = SnapshotExecutor(mockService);
    });

    test('IK-EXE-SNP-1: creates snapshot on success', () async {
      when(() => mockService.createSnapshot(
            issuesOnly: any(named: 'issuesOnly'),
            testsOnly: any(named: 'testsOnly'),
          )).thenAnswer((_) async => SnapshotResult(
            issues: [createTestIssue(), createTestIssue()],
            tests: [createTestIssue()],
            snapshotDate: DateTime(2026, 2, 13),
          ));

      final result = await executor.executeWithoutTraversal(
        const CliArgs(),
      );

      expect(result.success, isTrue);
      expect(result.processedCount, 3);
      expect(result.itemResults.first.message, contains('2 issues'));
      expect(result.itemResults.first.message, contains('1 tests'));
    });

    test('IK-EXE-SNP-2: passes filter options', () async {
      when(() => mockService.createSnapshot(
            issuesOnly: any(named: 'issuesOnly'),
            testsOnly: any(named: 'testsOnly'),
          )).thenAnswer((_) async => SnapshotResult(
            issues: [],
            tests: null,
            snapshotDate: DateTime(2026, 2, 13),
          ));

      await executor.executeWithoutTraversal(
        const CliArgs(
          extraOptions: {'issues-only': true},
        ),
      );

      verify(() => mockService.createSnapshot(
            issuesOnly: true,
            testsOnly: false,
          )).called(1);
    });

    test('IK-EXE-SNP-3: fails on service exception', () async {
      when(() => mockService.createSnapshot(
            issuesOnly: any(named: 'issuesOnly'),
            testsOnly: any(named: 'testsOnly'),
          )).thenThrow(Exception('Timeout'));

      final result = await executor.executeWithoutTraversal(
        const CliArgs(),
      );

      expect(result.success, isFalse);
    });
  });

  // ===========================================================================
  // IK-EXE-RT: RunTestsExecutor
  // ===========================================================================

  group('IK-EXE-RT: RunTestsExecutor [2026-11-17]', () {
    late List<(List<String>, String)> testkitRuns;
    var testkitExit = 0;
    Object? testkitError;

    RunTestsExecutor executor() => RunTestsExecutor(
      mockService,
      workspaceRoot: '/ws',
      runTestkit: (args, dir) async {
        if (testkitError != null) throw testkitError!;
        testkitRuns.add((args, dir));
        return testkitExit;
      },
    );

    void dispatch(Future<GitHubWorkflowRun?> Function() answer) => when(
      () => mockService.triggerTestWorkflow(
        workflow: any(named: 'workflow'),
        ref: any(named: 'ref'),
        wait: any(named: 'wait'),
      ),
    ).thenAnswer((_) => answer());

    setUp(() {
      testkitRuns = [];
      testkitExit = 0;
      testkitError = null;
      when(() => mockService.testsRepo).thenReturn('al-the-bear/tom_tests');
    });

    test('IK-EXE-RT-1: by default runs testkit :test over the workspace, '
        'touching no GitHub', () async {
      final result = await executor().executeWithoutTraversal(const CliArgs());
      expect(result.success, isTrue);
      expect(testkitRuns, hasLength(1));
      expect(testkitRuns.single.$1, ['-R', '/ws', ':test']);
      expect(testkitRuns.single.$2, '/ws');
      verifyNever(
        () => mockService.triggerTestWorkflow(
          workflow: any(named: 'workflow'),
          ref: any(named: 'ref'),
          wait: any(named: 'wait'),
        ),
      );
    });

    test('IK-EXE-RT-2: a failing local run fails; a missing testkit is '
        'named', () async {
      testkitExit = 1;
      var result = await executor().executeWithoutTraversal(const CliArgs());
      expect(result.success, isFalse);
      expect(result.errorMessage, contains('testkit :test failed (exit 1)'));

      testkitError = const ProcessException('testkit', [], 'not found');
      result = await executor().executeWithoutTraversal(const CliArgs());
      expect(result.success, isFalse);
      expect(result.errorMessage, contains('testkit'));
      expect(result.errorMessage, contains('PATH'));
    });

    test('IK-EXE-RT-3: --wait, --workflow and --ref apply to --github only',
        () async {
      for (final option in ['wait', 'workflow', 'ref']) {
        final result = await executor().executeWithoutTraversal(
          CliArgs(extraOptions: {option: option == 'wait' ? true : 'x'}),
        );
        expect(result.success, isFalse, reason: option);
        expect(result.errorMessage, contains('--github'), reason: option);
      }
      expect(testkitRuns, isEmpty);
    });

    test('IK-EXE-RT-4: --github dispatches the workflow on the tests '
        'repository', () async {
      dispatch(() async => null);
      final result = await executor().executeWithoutTraversal(
        const CliArgs(
          extraOptions: {'github': true, 'workflow': 'smoke.yml', 'ref': 'dev'},
        ),
      );
      expect(result.success, isTrue);
      expect(result.itemResults.first.message, contains('smoke.yml'));
      expect(result.itemResults.first.message, contains('dispatched'));
      verify(
        () => mockService.triggerTestWorkflow(
          workflow: 'smoke.yml',
          ref: 'dev',
          wait: false,
        ),
      ).called(1);
      expect(testkitRuns, isEmpty);
    });

    test('IK-EXE-RT-5: --github refuses with a clear message when Actions is '
        'off', () async {
      dispatch(() async => throw const ActionsDisabledException(
        'al-the-bear/tom_tests',
      ));
      final result = await executor().executeWithoutTraversal(
        const CliArgs(extraOptions: {'github': true}),
      );
      expect(result.success, isFalse);
      expect(
        result.errorMessage,
        contains('GitHub Actions is off on al-the-bear/tom_tests'),
      );
      expect(result.errorMessage, contains('without --github'));
    });

    test('IK-EXE-RT-6: --github --wait reports the run\'s conclusion', () async {
      dispatch(
        () async => const GitHubWorkflowRun(
          id: 7,
          status: 'completed',
          conclusion: 'failure',
          htmlUrl: 'https://github.com/x/runs/7',
        ),
      );
      var result = await executor().executeWithoutTraversal(
        const CliArgs(extraOptions: {'github': true, 'wait': true}),
      );
      expect(result.success, isFalse);
      expect(result.errorMessage, contains('failure'));
      expect(result.errorMessage, contains('https://github.com/x/runs/7'));

      dispatch(
        () async => const GitHubWorkflowRun(
          id: 8,
          status: 'completed',
          conclusion: 'success',
        ),
      );
      result = await executor().executeWithoutTraversal(
        const CliArgs(extraOptions: {'github': true, 'wait': true}),
      );
      expect(result.success, isTrue);
      expect(result.itemResults.first.message, contains('success'));
      verify(
        () => mockService.triggerTestWorkflow(
          workflow: 'nightly_tests.yml',
          ref: 'main',
          wait: true,
        ),
      ).called(2);
    });

    test('IK-EXE-RT-7: a dry run names what it would do and does nothing',
        () async {
      var result = await executor().executeWithoutTraversal(
        const CliArgs(dryRun: true),
      );
      expect(result.success, isTrue);
      expect(
        result.itemResults.first.message,
        contains('[DRY RUN] Would run testkit -R /ws :test'),
      );
      result = await executor().executeWithoutTraversal(
        const CliArgs(dryRun: true, extraOptions: {'github': true}),
      );
      expect(
        result.itemResults.first.message,
        contains(
          '[DRY RUN] Would dispatch nightly_tests.yml (main) on '
          'al-the-bear/tom_tests',
        ),
      );
      expect(testkitRuns, isEmpty);
      verifyNever(
        () => mockService.triggerTestWorkflow(
          workflow: any(named: 'workflow'),
          ref: any(named: 'ref'),
          wait: any(named: 'wait'),
        ),
      );
    });
  });

  // ===========================================================================
  // IK-EXE-NEW: NewIssueExecutor (generic exception path)
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-EDT: EditIssueExecutor (exception paths + edge cases)
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-SHW: ShowExecutor (output format)
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-SRC: SearchExecutor (exception paths)
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-CLS: CloseExecutor (non-numeric)
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-ROP: ReopenExecutor (non-numeric)
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-ANZ: AnalyzeExecutor (non-numeric)
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-SUM: SummaryExecutor (edge cases)
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-LNK: LinkExecutor (additional)
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-EXP: ExportExecutor (additional)
  // ===========================================================================

  group('IK-EXE-EXP-ADD: ExportExecutor additional [2026-02-15]', () {
    late ExportExecutor executor;

    setUp(() {
      executor = ExportExecutor(mockService);
    });

    test('IK-EXE-EXP-4: --state filter passed to service', () async {
      when(() => mockService.exportIssues(
            repo: any(named: 'repo'),
            state: any(named: 'state'),
            severity: any(named: 'severity'),
            project: any(named: 'project'),
            tags: any(named: 'tags'),
            includeAll: any(named: 'includeAll'),
          )).thenAnswer((_) async => []);

      await executor.executeWithoutTraversal(
        const CliArgs(extraOptions: {'output': 'json', 'state': 'testing'}),
      );

      verify(() => mockService.exportIssues(
            repo: 'issues',
            state: 'testing',
            severity: null,
            project: null,
            tags: null,
            includeAll: false,
          )).called(1);
    });

    test('IK-EXE-EXP-5: --tags with comma-separated parsing', () async {
      when(() => mockService.exportIssues(
            repo: any(named: 'repo'),
            state: any(named: 'state'),
            severity: any(named: 'severity'),
            project: any(named: 'project'),
            tags: any(named: 'tags'),
            includeAll: any(named: 'includeAll'),
          )).thenAnswer((_) async => []);

      await executor.executeWithoutTraversal(
        const CliArgs(extraOptions: {'output': 'json', 'tags': 'parser,regression'}),
      );

      verify(() => mockService.exportIssues(
            repo: 'issues',
            state: null,
            severity: null,
            project: null,
            tags: ['parser', 'regression'],
            includeAll: false,
          )).called(1);
    });

    test('IK-EXE-EXP-6: empty export result', () async {
      when(() => mockService.exportIssues(
            repo: any(named: 'repo'),
            state: any(named: 'state'),
            severity: any(named: 'severity'),
            project: any(named: 'project'),
            tags: any(named: 'tags'),
            includeAll: any(named: 'includeAll'),
          )).thenAnswer((_) async => []);

      final result = await executor.executeWithoutTraversal(
        const CliArgs(extraOptions: {'output': 'json'}),
      );

      expect(result.success, isTrue);
      expect(result.processedCount, 0);
    });

    test('IK-EXE-EXP-7: default options verified', () async {
      when(() => mockService.exportIssues(
            repo: any(named: 'repo'),
            state: any(named: 'state'),
            severity: any(named: 'severity'),
            project: any(named: 'project'),
            tags: any(named: 'tags'),
            includeAll: any(named: 'includeAll'),
          )).thenAnswer((_) async => []);

      await executor.executeWithoutTraversal(
        const CliArgs(extraOptions: {'output': 'json'}),
      );

      verify(() => mockService.exportIssues(
            repo: 'issues',
            state: null,
            severity: null,
            project: null,
            tags: null,
            includeAll: false,
          )).called(1);
    });

    void exportReturns(List<GitHubIssue> issues) => when(
      () => mockService.exportIssues(
        repo: any(named: 'repo'),
        state: any(named: 'state'),
        severity: any(named: 'severity'),
        project: any(named: 'project'),
        tags: any(named: 'tags'),
        includeAll: any(named: 'includeAll'),
      ),
    ).thenAnswer((_) async => issues);

    final twoIssues = [
      createTestIssue(number: 1, title: 'Bug, with comma'),
      createTestIssue(number: 2, title: 'Bug B'),
    ];

    test('IK-EXE-EXP-8: --output is required; an unknown format is refused; '
        'nothing is fetched [2026-11-17]', () async {
      exportReturns(twoIssues);
      var result = await executor.executeWithoutTraversal(const CliArgs());
      expect(result.success, isFalse);
      expect(result.errorMessage, contains('--output'));
      result = await executor.executeWithoutTraversal(
        const CliArgs(extraOptions: {'output': 'xml'}),
      );
      expect(result.success, isFalse);
      expect(result.errorMessage, contains('xml'));
      verifyNever(
        () => mockService.exportIssues(
          repo: any(named: 'repo'),
          state: any(named: 'state'),
          severity: any(named: 'severity'),
          project: any(named: 'project'),
          tags: any(named: 'tags'),
          includeAll: any(named: 'includeAll'),
        ),
      );
    });

    test('IK-EXE-EXP-9: json:<file> writes the issues to the file and says '
        'so [2026-11-17]', () async {
      exportReturns(twoIssues);
      final dir = Directory.systemTemp.createTempSync('ik_export_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/issues.json';
      final result = await executor.executeWithoutTraversal(
        CliArgs(extraOptions: {'output': 'json:$path'}),
      );
      expect(result.success, isTrue, reason: result.errorMessage);
      final data = jsonDecode(File(path).readAsStringSync()) as List;
      expect(data, hasLength(2));
      expect(data.first['number'], 1);
      expect(data.first['title'], 'Bug, with comma');
      expect(data.first.keys, containsAll(['state', 'labels', 'url']));
      expect(
        result.itemResults.single.message,
        'Exported 2 issue(s) as json to $path',
      );
    });

    test('IK-EXE-EXP-10: csv and md go to stdout with a header row, csv '
        'quoted where needed [2026-11-17]', () async {
      exportReturns(twoIssues);
      final csv = await _printedLines(
        () => executor.executeWithoutTraversal(
          const CliArgs(extraOptions: {'output': 'csv'}),
        ),
      );
      expect(csv.first, startsWith('number,title,state'));
      expect(csv.join('\n'), contains('1,"Bug, with comma",open'));
      final md = await _printedLines(
        () => executor.executeWithoutTraversal(
          const CliArgs(extraOptions: {'output': 'md'}),
        ),
      );
      expect(md.first, startsWith('| number | title | state'));
      expect(md.join('\n'), contains('| 2 | Bug B | open'));
    });

    test('IK-EXE-EXP-11: a dry run names what it would write and writes '
        'nothing [2026-11-17]', () async {
      exportReturns(twoIssues);
      final dir = Directory.systemTemp.createTempSync('ik_export_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/issues.csv';
      final result = await executor.executeWithoutTraversal(
        CliArgs(dryRun: true, extraOptions: {'output': 'csv:$path'}),
      );
      expect(result.success, isTrue);
      expect(
        result.itemResults.single.message,
        '[DRY RUN] Would export 2 issue(s) as csv to $path',
      );
      expect(File(path).existsSync(), isFalse);
    });
  });

  // ===========================================================================
  // IK-EXE-IMP: ImportExecutor (additional)
  // ===========================================================================

  group('IK-EXE-IMP-ADD: ImportExecutor additional [2026-02-15]', () {
    late ImportExecutor executor;
    late Directory tempDir;

    setUp(() {
      executor = ImportExecutor(mockService);
      tempDir = Directory.systemTemp.createTempSync('issuekit_test_');
    });

    tearDown(() {
      tempDir.deleteSync(recursive: true);
    });

    test('IK-EXE-IMP-4: successful import from JSON file', () async {
      final file = File('${tempDir.path}/issues.json');
      file.writeAsStringSync('[{"title":"Bug A"},{"title":"Bug B"}]');

      when(() => mockService.importIssues(
            entries: any(named: 'entries'),
            repo: any(named: 'repo'),
          )).thenAnswer((_) async => [
            createTestIssue(number: 1, title: 'Bug A'),
            createTestIssue(number: 2, title: 'Bug B'),
          ]);

      final result = await executor.executeWithoutTraversal(
        CliArgs(positionalArgs: [file.path]),
      );

      expect(result.success, isTrue);
      expect(result.processedCount, 2);
      verify(() => mockService.importIssues(
            entries: any(named: 'entries'),
            repo: 'issues',
          )).called(1);
    });

    test('IK-EXE-IMP-6: --repo option passed to service', () async {
      final file = File('${tempDir.path}/tests.json');
      file.writeAsStringSync('[{"title":"Test entry"}]');

      when(() => mockService.importIssues(
            entries: any(named: 'entries'),
            repo: any(named: 'repo'),
          )).thenAnswer((_) async => [
            createTestIssue(number: 1, title: 'Test entry'),
          ]);

      await executor.executeWithoutTraversal(
        CliArgs(
          positionalArgs: [file.path],
          extraOptions: {'repo': 'tests'},
        ),
      );

      verify(() => mockService.importIssues(
            entries: any(named: 'entries'),
            repo: 'tests',
          )).called(1);
    });

    test('IK-EXE-IMP-7: IssueServiceException during import', () async {
      final file = File('${tempDir.path}/issues.json');
      file.writeAsStringSync('[{"title":"Bug"}]');

      when(() => mockService.importIssues(
            entries: any(named: 'entries'),
            repo: any(named: 'repo'),
          )).thenThrow(IssueServiceException('Import quota exceeded'));

      final result = await executor.executeWithoutTraversal(
        CliArgs(positionalArgs: [file.path]),
      );

      expect(result.success, isFalse);
      expect(result.errorMessage, contains('Import quota exceeded'));
    });

    test('IK-EXE-IMP-9: empty JSON file imports zero entries', () async {
      final file = File('${tempDir.path}/empty.json');
      file.writeAsStringSync('[]');

      when(() => mockService.importIssues(
            entries: any(named: 'entries'),
            repo: any(named: 'repo'),
          )).thenAnswer((_) async => []);

      final result = await executor.executeWithoutTraversal(
        CliArgs(positionalArgs: [file.path]),
      );

      expect(result.success, isTrue);
      expect(result.processedCount, 0);
    });
  });

  // ===========================================================================
  // IK-EXE-INIT: InitExecutor (defaults)
  // ===========================================================================

  group('IK-EXE-INIT-ADD: InitExecutor additional [2026-02-15]', () {
    late InitExecutor executor;

    setUp(() {
      executor = InitExecutor(mockService);
    });

    test('IK-EXE-INIT-4: default options verified', () async {
      when(() => mockService.initLabels(
            repo: any(named: 'repo'),
            force: any(named: 'force'),
          )).thenAnswer((_) async => InitResult(
            issuesLabelsCreated: 14,
            testsLabelsCreated: 4,
          ));

      await executor.executeWithoutTraversal(
        const CliArgs(),
      );

      verify(() => mockService.initLabels(
            repo: 'both',
            force: false,
          )).called(1);
    });
  });

  // ===========================================================================
  // IK-EXE-SNP: SnapshotExecutor (additional)
  // ===========================================================================

  group('IK-EXE-SNP-ADD: SnapshotExecutor additional [2026-02-15]', () {
    late SnapshotExecutor executor;

    setUp(() {
      executor = SnapshotExecutor(mockService);
    });

    test('IK-EXE-SNP-4: tests-only filter', () async {
      when(() => mockService.createSnapshot(
            issuesOnly: any(named: 'issuesOnly'),
            testsOnly: any(named: 'testsOnly'),
          )).thenAnswer((_) async => SnapshotResult(
            issues: null,
            tests: [createTestIssue()],
            snapshotDate: DateTime(2026, 2, 13),
          ));

      await executor.executeWithoutTraversal(
        const CliArgs(extraOptions: {'tests-only': true}),
      );

      verify(() => mockService.createSnapshot(
            issuesOnly: false,
            testsOnly: true,
          )).called(1);
    });

    test('IK-EXE-SNP-5: default options verified', () async {
      when(() => mockService.createSnapshot(
            issuesOnly: any(named: 'issuesOnly'),
            testsOnly: any(named: 'testsOnly'),
          )).thenAnswer((_) async => SnapshotResult(
            issues: [],
            tests: [],
            snapshotDate: DateTime(2026, 2, 13),
          ));

      await executor.executeWithoutTraversal(
        const CliArgs(),
      );

      verify(() => mockService.createSnapshot(
            issuesOnly: false,
            testsOnly: false,
          )).called(1);
    });
  });

  // ===========================================================================
  // IK-EXE-LST: ListExecutor (additional)
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-NEW-SPEC: NewIssueExecutor spec-driven tests
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-RSV-SPEC: ResolveExecutor spec-driven tests
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-CLS-SPEC: CloseExecutor spec-driven tests
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-EDT-SPEC: EditIssueExecutor spec-driven tests
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-ANZ-SPEC: AnalyzeExecutor spec-driven tests
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-ROP-SPEC: ReopenExecutor spec-driven tests
  // ===========================================================================

  // ===========================================================================
  // IK-EXE-FAC: Factory function
  // ===========================================================================

  group('IK-EXE-FAC: createIssuekitExecutors [2026-02-13]', () {
    test('IK-EXE-FAC-1: creates all executors matching commands', () {
      final executors = _unwrapped(createIssuekitExecutors(service: mockService));
      expect(executors.length, issuekitTool.commands.length);
    });

    test('IK-EXE-FAC-2: wired executors have correct types', () {
      final executors = _unwrapped(createIssuekitExecutors(service: mockService));
      expect(executors['new'], isA<NewIssueExecutor>());
      expect(executors['edit'], isA<EditIssueExecutor>());
      expect(executors['show'], isA<ShowExecutor>());
      expect(executors['list'], isA<ListExecutor>());
      expect(executors['search'], isA<SearchExecutor>());
      for (final c in ['testing', 'verify']) {
        expect(executors[c], isA<TestedTransitionExecutor>(), reason: c);
      }
      for (final c in [
        'resolve', 'close', 'reopen', 'block', 'duplicate', 'wontfix',
      ]) {
        expect(executors[c], isA<TransitionExecutor>(), reason: c);
      }
      expect(executors['status'], isA<StatusExecutor>());
      expect(executors['analyze'], isA<AnalyzeExecutor>());
      expect(executors['assign'], isA<AssignExecutor>());
      expect(executors['archive'], isA<ArchiveExecutor>());
      expect(executors['move-issue'], isA<MoveIssueExecutor>());
      expect(executors['rename-issue'], isA<RenameIssueExecutor>());
      expect(executors['summary'], isA<SummaryExecutor>());
      expect(executors['link'], isA<LinkExecutor>());
      expect(executors['export'], isA<ExportExecutor>());
      expect(executors['import'], isA<ImportExecutor>());
      expect(executors['init'], isA<InitExecutor>());
      expect(executors['snapshot'], isA<SnapshotExecutor>());
      expect(executors['run-tests'], isA<RunTestsExecutor>());
    });

    test('IK-EXE-FAC-3: traversal executors have correct types', () {
      final executors = _unwrapped(createIssuekitExecutors(service: mockService));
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

/// The lines [body] prints.
Future<List<String>> _printedLines(Future<void> Function() body) async {
  final lines = <String>[];
  await runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) => lines.addAll(line.split('\n')),
    ),
  );
  return lines;
}
