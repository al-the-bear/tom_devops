/// Unit tests for issuekit tool definition.
///
/// Tests that the CLI tool definition is correctly structured.
@TestOn('vm')
library;

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_issue_kit/src/services/test_workflow_service.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';

/// Mock TestWorkflowService for executor registration tests.
class _MockIssueService extends Mock implements TestWorkflowService {}

void main() {
  group('IK-CLI-G1: Tool Definition [2026-02-13]', () {
    test('IK-CLI-1: Tool has correct name and version', () {
      expect(issuekitTool.name, 'issuekit');
      expect(issuekitTool.version, isNotEmpty);
      expect(issuekitTool.mode, ToolMode.multiCommand);
    });

    test('IK-CLI-2: Tool has all required commands', () {
      final commandNames = issuekitTool.commands.map((c) => c.name).toSet();

      // Issue Management
      expect(commandNames, contains('new'));
      expect(commandNames, contains('edit'));
      expect(commandNames, contains('analyze'));
      expect(commandNames, contains('assign'));
      expect(commandNames, contains('testing'));
      expect(commandNames, contains('verify'));
      expect(commandNames, contains('resolve'));
      expect(commandNames, contains('close'));
      expect(commandNames, contains('reopen'));

      // Discovery and Querying
      expect(commandNames, contains('list'));
      expect(commandNames, contains('show'));
      expect(commandNames, contains('search'));
      expect(commandNames, contains('scan'));
      expect(commandNames, contains('summary'));

      // Test Management
      expect(commandNames, contains('promote'));
      expect(commandNames, contains('validate'));
      expect(commandNames, contains('link'));

      // Workflow Integration
      expect(commandNames, contains('sync'));
      expect(commandNames, contains('aggregate'));
      expect(commandNames, contains('export'));
      expect(commandNames, isNot(contains('import')));
      expect(commandNames, contains('migrate-issues'));
      expect(commandNames, contains('init'));
      expect(commandNames, contains('snapshot'));
      expect(commandNames, contains('run-tests'));
    });

    test('IK-CLI-3: All commands have descriptions', () {
      for (final command in issuekitTool.commands) {
        expect(
          command.description,
          isNotEmpty,
          reason: ':${command.name} should have a description',
        );
      }
    });

    test('IK-CLI-4: Project traversal commands are marked correctly', () {
      // Commands that need workspace scanning
      const traversalCommands = [
        'scan',
        'promote',
        'validate',
        'sync',
        'aggregate',
      ];

      // Commands that don't visit projects: the issues kept in the quests,
      // and those on the GitHub repositories
      const noTraversalCommands = [
        'new',
        'edit',
        'analyze',
        'assign',
        'testing',
        'verify',
        'resolve',
        'close',
        'reopen',
        'block',
        'duplicate',
        'wontfix',
        'status',
        'archive',
        'move-issue',
        'rename-issue',
        'incoming',
        'accept',
        'reject',
        'mirror',
        'list',
        'show',
        'search',
        'summary',
        'link',
        'export',
        'init',
        'snapshot',
        'run-tests',
      ];

      for (final command in issuekitTool.commands) {
        if (traversalCommands.contains(command.name)) {
          expect(
            command.supportsProjectTraversal,
            isTrue,
            reason: ':${command.name} should support project traversal',
          );
        }
        if (noTraversalCommands.contains(command.name)) {
          expect(
            command.supportsProjectTraversal,
            isFalse,
            reason: ':${command.name} should not support project traversal',
          );
        }
      }
    });

    test('IK-CLI-5: Navigation features are configured correctly', () {
      expect(issuekitTool.features.projectTraversal, isTrue);
      expect(issuekitTool.features.recursiveScan, isTrue);
      expect(issuekitTool.features.verbose, isTrue);
    });
  });

  group('IK-CLI-G2: Command Options [2026-02-13]', () {
    test('IK-CLI-6: :new command has required options', () {
      final cmd = issuekitTool.commands.firstWhere((c) => c.name == 'new');
      final optionNames = cmd.options.map((o) => o.name).toSet();

      expect(optionNames, contains('quest'));
      expect(optionNames, contains('product'));
      expect(optionNames, contains('severity'));
      expect(optionNames, contains('context'));
      expect(optionNames, contains('expected'));
      expect(optionNames, contains('tags'));
      expect(optionNames, contains('labels'));
      expect(optionNames, contains('reporter'));
      expect(optionNames, contains('by'));
    });

    test('IK-CLI-7: :list command has required options', () {
      final cmd = issuekitTool.commands.firstWhere((c) => c.name == 'list');
      final optionNames = cmd.options.map((o) => o.name).toSet();

      expect(optionNames, contains('quest'));
      expect(optionNames, contains('product'));
      expect(optionNames, contains('state'));
      expect(optionNames, contains('severity'));
      expect(optionNames, contains('tags'));
      expect(optionNames, contains('all'));
      expect(optionNames, contains('archived'));
      expect(optionNames, contains('sort'));
      expect(optionNames, contains('output'));
    });

    test('IK-CLI-8: :scan command has required options', () {
      final cmd = issuekitTool.commands.firstWhere((c) => c.name == 'scan');
      final optionNames = cmd.options.map((o) => o.name).toSet();

      // `--project` is the traversal's project filter (`-p`), not a :scan
      // option: the parser gives it to the filter wherever it stands.
      expect(optionNames, isNot(contains('project')));
      expect(optionNames, contains('state'));
      expect(optionNames, contains('missing-tests'));
      expect(optionNames, contains('output'));
    });

    test('IK-CLI-9: :sync command has required options', () {
      final cmd = issuekitTool.commands.firstWhere((c) => c.name == 'sync');
      final optionNames = cmd.options.map((o) => o.name).toSet();

      expect(optionNames, contains('auto'));
      // `--project` is the traversal's project filter (`-p`).
      expect(optionNames, isNot(contains('project')));
      expect(optionNames, contains('dry-run'));
    });
  });

  group('IK-CLI-G3: Executor Registration [2026-02-13]', () {
    late _MockIssueService mockService;

    setUp(() {
      mockService = _MockIssueService();
    });

    test('IK-CLI-10: All commands have executors', () {
      final executors = createIssuekitExecutors(service: mockService);
      final commandNames = issuekitTool.commands.map((c) => c.name).toSet();

      for (final name in commandNames) {
        expect(
          executors.containsKey(name),
          isTrue,
          reason: 'Executor for :$name should exist',
        );
      }
    });

    test('IK-CLI-11: Executor count matches command count', () {
      final executors = createIssuekitExecutors(service: mockService);
      expect(executors.length, issuekitTool.commands.length);
    });
  });

  group('IK-CLI-G4: Feature Gating [2026-01-01]', () {
    test('IK-CLI-NEG01: Tool definition does not register macro/define '
        'commands in static commands list', () {
      // :macro, :macros, :unmacro, :define, :defines, :undefine are built-in
      // commands handled exclusively by ToolRunner built-ins and gated behind
      // eligibility checks. They must NOT appear in the static tool definition
      // commands list for any tool that doesn't use pipeline/define features.
      final commandNames = issuekitTool.commands.map((c) => c.name).toSet();

      for (final gatedCmd in [
        'macro',
        'macros',
        'unmacro',
        'define',
        'defines',
        'undefine',
      ]) {
        expect(
          commandNames,
          isNot(contains(gatedCmd)),
          reason:
              ':$gatedCmd should not be in the static commands list — '
              'it is a ToolRunner built-in gated by eligibility',
        );
      }
    });
  });
}
