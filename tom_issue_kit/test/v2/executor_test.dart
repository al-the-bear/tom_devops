/// Unit tests for issuekit command executors.
///
/// Tests that the wired executors correctly delegate to TestWorkflowService
/// and handle arguments, errors, and result formatting.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart' hide ListExecutor, SyncExecutor;
import 'package:tom_github_api/tom_github_api.dart';
import 'package:tom_issue_kit/src/services/test_workflow_service.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';

import '../helpers/fixtures.dart';

void main() {
  late MockTestWorkflowService mockService;

  setUp(() {
    mockService = MockTestWorkflowService();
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

