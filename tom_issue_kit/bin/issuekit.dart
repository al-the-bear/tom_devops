/// Tom Issue Kit CLI — issue tracking tool using v2 framework.
///
/// This is the entry point that uses tom_build_base v2 for CLI handling.
/// Run `issuekit --help` for usage information.
library;

import 'dart:io';

import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_github_api/tom_github_api.dart';
import 'package:tom_issue_kit/src/config/issuekit_config.dart';
import 'package:tom_issue_kit/src/quests/issue_migration.dart';
import 'package:tom_issue_kit/src/quests/quest_issue_service.dart';
import 'package:tom_issue_kit/src/quests/report_desk.dart';
import 'package:tom_issue_kit/src/services/test_workflow_service.dart';
import 'package:tom_issue_kit/src/services/project_ids.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';

void main(List<String> args) async {
  // Normalize non-standard -help / -version flags to --help / --version via the
  // shared tom_build_base helper (identical to what ToolRunner.run applies).
  // Bare `help` and `version` positionals are left as-is; ToolRunner's
  // dispatchers handle them (e.g. `issuekit help`, `issuekit version`).
  final normalizedArgs = ToolRunner.normalizeArgs(args);

  // Run inside the shared console_markdown zone (tom_build_base) so
  // help/version/output render consistently with buildkit and testkit.
  await runWithConsoleMarkdown(() => _runCli(normalizedArgs));
}

/// The commands that touch no GitHub tracker: the issues kept in the quests
/// (their files under `_ai/quests/`), `:scan` and `:promote` read and
/// rewrite test sources, `:validate` checks test ids and the quests' issue
/// files, `:sync` and `:aggregate` read baselines (`:sync` moves the issue
/// items, `:aggregate` writes a CSV), `:export` and `:snapshot` write the
/// issue items out.
const _workspaceOnlyCommands = {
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
  'link',
  'list',
  'show',
  'search',
  'summary',
  'scan',
  'promote',
  'validate',
  'sync',
  'aggregate',
  'export',
  'snapshot',
};

/// Run the issuekit CLI flow through the v2 [ToolRunner].
Future<void> _runCli(List<String> normalizedArgs) async {
  final preParser = CliArgParser(toolDefinition: issuekitTool);
  final preArgs = preParser.parse(normalizedArgs);

  // Early exit for help/version/completion and bare 'help'/'version'
  // positionals — these are global, service-free modes intercepted by
  // ToolRunner, so they must run before loading GitHub config to avoid a
  // spurious token-not-configured error (e.g. `issuekit --completion bash`).
  final isBareHelp =
      normalizedArgs.isNotEmpty && normalizedArgs.first.trim() == 'help';
  final isBareVersion =
      normalizedArgs.isNotEmpty && normalizedArgs.first.trim() == 'version';
  if (preArgs.help ||
      preArgs.version ||
      preArgs.completion != null ||
      isBareHelp ||
      isBareVersion) {
    final preRunner = ToolRunner(
      tool: issuekitTool,
      executors: const <String, CommandExecutor>{},
    );
    final preResult = await preRunner.run(normalizedArgs);
    if (!preResult.success) {
      exitCode = 1;
    }
    return;
  }

  // The workspace: TOM_WORKSPACE_ROOT, else the nearest buildkit_master.yaml,
  // else the current directory.
  final workspaceRoot = IssueKitConfig.workspaceRootFor(
    Directory.current.path,
    Platform.environment,
  );
  final config = await IssueKitConfig.load(workspaceRoot);

  // Commands that only read and write the workspace (the test sources and
  // baselines; `:run-tests` without --github runs testkit locally) need
  // neither a GitHub token nor the issue tracking configuration.
  final localRunTests =
      preArgs.commands.isNotEmpty &&
      preArgs.commands.every(
        (c) =>
            _workspaceOnlyCommands.contains(c) ||
            (c == 'run-tests' &&
                preArgs.optionsFor('run-tests')['github'] != true),
      );

  // Resolve GitHub token
  final token = config.token ?? (localRunTests ? '' : null);
  if (token == null) {
    stderr.writeln('Error: No GitHub token configured.');
    stderr.writeln(
      'Set GITHUB_TOKEN environment variable or configure '
      'issuekit: github_auth: token_file in buildkit_master.yaml',
    );
    exitCode = 1;
    return;
  }

  // Only the tests repository's workflow (`:run-tests --github`) needs the
  // repositories of `issue_tracking:`; `:migrate-issues` checks it itself.
  final needsTracking = preArgs.commands.any(
    (c) =>
        c == 'run-tests' && preArgs.optionsFor('run-tests')['github'] == true,
  );
  if (!config.isValid && needsTracking) {
    stderr.writeln(
      'Error: issuekit: issue_tracking: not configured in buildkit_master.yaml',
    );
    exitCode = 1;
    return;
  }

  // The GitHub client; the tests repository's workflow (`:run-tests
  // --github`).
  final client = GitHubApiClient(token: token);
  final service = TestWorkflowService(
    client: client,
    testsRepo: config.issueTracking?.testsRepo ?? '',
  );

  try {
    // Create runner with all executors and run to completion. The shared
    // run → summary → exit-code tail lives in ToolRunner.runToCompletion
    // (tom_build_base) so process-exit semantics stay identical across
    // buildkit/testkit/issuekit; it writes the summary to the runner's
    // markdown-aware output sink (we already run inside runWithConsoleMarkdown).
    // With a token the issue items' GitHub reports are mirrored on every
    // flow move and the commands on reports have their desk; without one the
    // commands on issue items still run and name :mirror for the reports.
    final hasToken = token.isNotEmpty;
    final tracking = config.issueTracking;
    QuestIssueService issuesFor(CliArgs args) {
      final plain = workspaceQuestIssues(args);
      return hasToken
          ? workspaceQuestIssues(
              args,
              mirror: GitHubReportMirror(client, plain.facets),
            )
          : plain;
    }

    final runner = ToolRunner(
      tool: issuekitTool,
      executors: createIssuekitExecutors(
        service: service,
        testsClone: config.testsCloneIn(workspaceRoot),
        projects: ProjectIdResolver(workspaceRoot),
        issues: issuesFor,
        reports: hasToken
            ? (args, issues) async => ReportDesk(
                client: client,
                issues: issues,
                intake: await workspaceIntake(args, issues),
              )
            : null,
        // The old layout's issues move into the quests once
        // (issues_in_quests.md § 8): :migrate-issues, or the first command
        // that works on issues.
        migration: hasToken && tracking != null
            ? (args, issues) => IssueMigration(
                client: client,
                issuesRepo: tracking.issuesRepo,
                testsRepo: tracking.testsRepo,
                issues: issues,
                workspaceRoot: args.root ?? workspaceRoot,
                projectFolders: () => workspaceProjectFolders(args),
              )
            : null,
      ),
    );
    await runner.runToCompletion(normalizedArgs);
  } finally {
    service.close();
  }
}
