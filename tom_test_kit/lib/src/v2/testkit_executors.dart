/// Testkit v2 command executors.
///
/// These executors wrap the existing command implementations
/// to work with the v2 ToolRunner framework.
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

import '../coverage_gate/coverage_command.dart';
import '../tracking/basediff_command.dart';
import '../tracking/baseline_command.dart';
import '../tracking/crossref_command.dart';
import '../tracking/diff_command.dart';
import '../tracking/expected_fail_command.dart';
import '../tracking/flaky_command.dart';
import '../tracking/fuzz_command.dart';
import '../tracking/history_command.dart';
import '../mutation/mutations_command.dart';
import '../runner/project_test_runner.dart';
import '../tracking/lastdiff_command.dart';
import '../tracking/report_command.dart';
import '../tracking/reset_command.dart';
import '../tracking/runs_command.dart';
import '../tracking/status_command.dart';
import '../tracking/test_command.dart';
import '../tracking/trim_command.dart';

// =============================================================================
// Helper Functions
// =============================================================================

/// The options that apply to [command], written in EITHER position.
///
/// An option written after the command name lands in `commandArgs`, not
/// `extraOptions`. Reading only the latter dropped every option in the form
/// the help text and CLAUDE.md document — `testkit :baseline
/// --test-args="--name x"` ran the whole suite. `CliArgs.optionsFor`
/// (tom_build_base 2.13.0) merges both, per-command winning.
Map<String, dynamic> _optionsFor(
  CliArgs args,
  String command, {
  List<String> aliases = const [],
}) => args.optionsFor(command, aliases: aliases);

/// Parse test-args from the resolved options.
List<String> _parseTestArgs(Map<String, dynamic> opts) {
  final testArgsStr = opts['test-args'] as String?;
  if (testArgsStr == null) return const [];
  return testArgsStr.split(' ');
}

/// Get output spec from the resolved options.
OutputSpec? _parseOutputSpec(Map<String, dynamic> opts) {
  final outputStr = opts['output'] as String?;
  if (outputStr == null) return null;
  return OutputSpec.tryParse(outputStr);
}

/// Get boolean flag from the resolved options.
bool _getFlag(Map<String, dynamic> opts, String name) {
  return opts[name] == true;
}

/// Get string option from the resolved options.
String? _getString(Map<String, dynamic> opts, String name) {
  return opts[name] as String?;
}

// =============================================================================
// Baseline Executor
// =============================================================================

/// Executor for :baseline command.
class BaselineExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'baseline');
    if (args.dryRun) {
      final outputPath =
          _getString(cmdOpts, 'file') ?? 'testlog/baseline_<timestamp>.csv';
      final runner = ProjectTestRunner.resolve(context.path, context.natures);
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message:
            '[DRY RUN] Would run ${runner.label} and create baseline at '
            '$outputPath'
            '${_getFlag(cmdOpts, 'coverage') ? ' (--coverage)' : ''}',
      );
    }

    final success = await BaselineCommand.run(
      projectPath: context.path,
      outputPath: _getString(cmdOpts, 'file'),
      testArgs: _parseTestArgs(cmdOpts),
      verbose: args.verbose,
      comment: _getString(cmdOpts, 'comment'),
      runner: ProjectTestRunner.resolve(context.path, context.natures),
      coverage: _getFlag(cmdOpts, 'coverage'),
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'Baseline run failed',
          );
  }
}

// =============================================================================
// Test Executor
// =============================================================================

/// Executor for :test command.
class TestExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'test');
    if (args.dryRun) {
      final opts = <String>[];
      if (_getFlag(cmdOpts, 'baseline')) opts.add('--baseline');
      if (_getFlag(cmdOpts, 'failed')) opts.add('--failed');
      if (_getFlag(cmdOpts, 'mismatched')) opts.add('--mismatched');
      if (_getFlag(cmdOpts, 'no-update')) opts.add('--no-update');
      if (_getFlag(cmdOpts, 'coverage')) opts.add('--coverage');
      final testArgs = _parseTestArgs(cmdOpts);
      if (testArgs.isNotEmpty) opts.add('--test-args="${testArgs.join(' ')}"');
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message:
            '[DRY RUN] Would run '
            '${ProjectTestRunner.resolve(context.path, context.natures).label}'
            ' and update tracking'
            '${opts.isNotEmpty ? ' (${opts.join(', ')})' : ''}',
      );
    }

    final success = await TestCommand.run(
      projectPath: context.path,
      trackingFilePath: _getString(cmdOpts, 'file'),
      testArgs: _parseTestArgs(cmdOpts),
      verbose: args.verbose,
      createBaseline: _getFlag(cmdOpts, 'baseline'),
      comment: _getString(cmdOpts, 'comment'),
      failedOnly: _getFlag(cmdOpts, 'failed'),
      mismatchedOnly: _getFlag(cmdOpts, 'mismatched'),
      noUpdate: _getFlag(cmdOpts, 'no-update'),
      runner: ProjectTestRunner.resolve(context.path, context.natures),
      coverage: _getFlag(cmdOpts, 'coverage'),
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'Test run failed',
          );
  }
}

// =============================================================================
// Analysis Executors
// =============================================================================

/// Executor for :runs command.
class RunsExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'runs');
    final success = await RunsCommand.run(
      projectPath: context.path,
      baselineFile: _getString(cmdOpts, 'baseline-file'),
      output: _parseOutputSpec(cmdOpts),
      verbose: args.verbose,
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'Runs command failed',
          );
  }
}

/// Executor for :status command.
class StatusExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'status');
    final success = await StatusCommand.run(
      projectPath: context.path,
      baselineFile: _getString(cmdOpts, 'baseline-file'),
      verbose: args.verbose,
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'Status command failed',
          );
  }
}

/// Executor for :report: one row per visited project, read from its
/// `testlog/` (nothing runs), and the table once the traversal is done.
class ReportExecutor extends CommandExecutor {
  /// Where the table goes; stdout unless a test captures it.
  final StringSink? output;

  ReportExecutor({this.output});

  final _rows = <ProjectReport>[];

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final row = ProjectReport.read(context.path, project: context.relativePath);
    _rows.add(row);
    return ItemResult.success(
      path: context.path,
      name: context.name,
      message: row.state.label,
    );
  }

  @override
  Future<ItemResult?> afterTraversal(
    List<ItemResult> results,
    CliArgs args,
  ) async {
    // Sorted by path: the traversal visits in build order, which scatters a
    // folder's projects through the table.
    final report = WorkspaceReport(
      List.of(_rows)..sort((a, b) => a.project.compareTo(b.project)),
    );
    _rows.clear();
    final error = await ReportCommand.emit(
      report,
      output: _getString(_optionsFor(args, 'report'), 'output'),
      sink: output,
    );
    return error == null
        ? null
        : ItemResult.failure(path: '', name: 'report', error: error);
  }
}

/// Executor for :basediff command.
class BaseDiffExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'basediff');
    final success = await BaseDiffCommand.run(
      projectPath: context.path,
      baselineFile: _getString(cmdOpts, 'baseline-file'),
      output: _parseOutputSpec(cmdOpts),
      full: _getFlag(cmdOpts, 'full'),
      reportPath: _getString(cmdOpts, 'report'),
      verbose: args.verbose,
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'Basediff command failed',
          );
  }
}

/// Executor for :lastdiff command.
class LastDiffExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'lastdiff');
    final success = await LastDiffCommand.run(
      projectPath: context.path,
      baselineFile: _getString(cmdOpts, 'baseline-file'),
      output: _parseOutputSpec(cmdOpts),
      full: _getFlag(cmdOpts, 'full'),
      reportPath: _getString(cmdOpts, 'report'),
      verbose: args.verbose,
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'Lastdiff command failed',
          );
  }
}

/// Executor for :diff command.
///
/// Note: This command requires positional args for timestamps.
class DiffExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'diff');
    final success = await DiffCommand.run(
      projectPath: context.path,
      timestamps: args.positionalArgs,
      baselineFile: _getString(cmdOpts, 'baseline-file'),
      output: _parseOutputSpec(cmdOpts),
      full: _getFlag(cmdOpts, 'full'),
      reportPath: _getString(cmdOpts, 'report'),
      verbose: args.verbose,
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'Diff command failed',
          );
  }
}

/// Executor for :history command.
///
/// Note: This command requires positional args for search term.
class HistoryExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'history');
    if (args.positionalArgs.isEmpty) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':history requires a search term',
      );
    }

    final success = await HistoryCommand.run(
      projectPath: context.path,
      searchTerm: args.positionalArgs.join(' '),
      baselineFile: _getString(cmdOpts, 'baseline-file'),
      output: _parseOutputSpec(cmdOpts),
      verbose: args.verbose,
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'History command failed',
          );
  }
}

/// Executor for :flaky command.
class FlakyExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'flaky');
    final success = await FlakyCommand.run(
      projectPath: context.path,
      baselineFile: _getString(cmdOpts, 'baseline-file'),
      output: _parseOutputSpec(cmdOpts),
      verbose: args.verbose,
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'Flaky command failed',
          );
  }
}

/// Executor for :crossreference command.
class CrossReferenceExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(
      args,
      'crossreference',
      aliases: const ['crossref', 'xref'],
    );
    final success = await CrossReferenceCommand.run(
      projectPath: context.path,
      baselineFile: _getString(cmdOpts, 'baseline-file'),
      output: _parseOutputSpec(cmdOpts),
      verbose: args.verbose,
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'Crossreference command failed',
          );
  }
}

/// Executor for :expected-fail command.
class ExpectedFailExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(
      args,
      'expected-fail',
      aliases: const ['xfail'],
    );
    final success = await ExpectedFailCommand.run(
      projectPath: context.path,
      change: _getString(cmdOpts, 'change'),
      archivedChange: _getString(cmdOpts, 'archived'),
      verbose: args.verbose,
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'Expected-fail check failed (see above)',
          );
  }
}

// =============================================================================
// Maintenance Executors
// =============================================================================

/// Executor for :trim command.
///
/// Note: This command requires positional arg for count.
class TrimExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'trim');
    if (args.positionalArgs.isEmpty) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':trim requires a count',
      );
    }

    final keepCount = int.tryParse(args.positionalArgs.first);
    if (keepCount == null || keepCount < 1) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':trim requires a positive integer',
      );
    }

    if (args.dryRun) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message:
            '[DRY RUN] Would trim baselines, keeping $keepCount most recent',
      );
    }

    final success = await TrimCommand.run(
      projectPath: context.path,
      keepCount: keepCount,
      baselineFile: _getString(cmdOpts, 'baseline-file'),
      force: args.flagFor('trim', 'force'),
      verbose: args.verbose,
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'Trim command failed',
          );
  }
}

/// Executor for :reset command.
class ResetExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    if (args.dryRun) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: '[DRY RUN] Would reset all tracking data',
      );
    }

    final success = await ResetCommand.run(
      projectPath: context.path,
      force: args.flagFor('reset', 'force'),
      verbose: args.verbose,
    );

    return success
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'Reset command failed',
          );
  }
}

// =============================================================================
// Fuzz Executor
// =============================================================================

/// Executor for :fuzz command.
class FuzzExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final opts = _optionsFor(args, 'fuzz');
    int? number(String name) {
      final text = _getString(opts, name);
      return text == null ? null : int.parse(text);
    }

    // A multi option given once arrives as its single string.
    List<String> list(String name) {
      final value = opts[name];
      final values = value is List ? value : [?value];
      return [
        for (final v in values) ...v.toString().split(',').map((s) => s.trim()),
      ];
    }

    final campaignArgs = FuzzCommand.campaignArgs(
      iterations: number('iterations'),
      durationSeconds: number('duration'),
      seed: number('seed'),
      timeoutMs: number('timeout-ms'),
      memoryMb: number('memory-mb'),
    );
    if (args.dryRun) {
      final files = FuzzCommand.campaigns(context.path);
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: files.isEmpty
            ? '[DRY RUN] No fuzz campaign (fuzz/*_fuzz.dart)'
            : '[DRY RUN] Would run ${files.join(', ')} '
                  '${campaignArgs.join(' ')}',
      );
    }

    final (outcome, _) = await FuzzCommand.run(
      projectPath: context.path,
      campaignArgs: campaignArgs,
      campaignFilter: list('campaign'),
      targets: list('target'),
      coverage: !_getFlag(opts, 'no-coverage'),
      reportPath: _getString(opts, 'report'),
      verbose: args.verbose,
    );
    return switch (outcome) {
      FuzzCampaignOutcome.clean => ItemResult.success(
        path: context.path,
        name: context.name,
      ),
      FuzzCampaignOutcome.noCampaign => ItemResult.skipped(
        path: context.path,
        name: context.name,
        message: 'no fuzz campaign (fuzz/*_fuzz.dart)',
      ),
      FuzzCampaignOutcome.failed => ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'a fuzz target failed (see the report above)',
      ),
    };
  }
}

// =============================================================================
// Coverage Executor
// =============================================================================

/// Executor for :coverage command.
class CoverageExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final opts = _optionsFor(args, 'coverage');
    final thresholdText = _getString(opts, 'threshold');
    final double? threshold;
    try {
      threshold = thresholdText == null ? null : double.parse(thresholdText);
    } on FormatException {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'the threshold $thresholdText is no number',
      );
    }
    final exclude = opts['exclude'];
    final excludes = [
      for (final e in exclude is List ? exclude : [?exclude])
        ...'$e'.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty),
    ];
    if (args.dryRun) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message:
            '[DRY RUN] Would '
            '${_getFlag(opts, 'no-run') ? 'read coverage/lcov.info' : 'run the tests with coverage'}'
            ' and judge it against '
            '${threshold == null ? 'the package\'s threshold' : '$threshold%'}',
      );
    }
    final outcome = await CoverageCommand.run(
      projectPath: context.path,
      threshold: threshold,
      excludes: excludes,
      noRun: _getFlag(opts, 'no-run'),
      testArgs: _parseTestArgs(opts),
    );
    return outcome.passed
        ? ItemResult.success(
            path: context.path,
            name: context.name,
            message: outcome.message,
          )
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: outcome.message,
          );
  }
}

// =============================================================================
// Mutations Executor
// =============================================================================

/// Executor for :mutations command.
class MutationsExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final opts = _optionsFor(args, 'mutations', aliases: const ['mutate']);
    final module = opts['module'];
    final modules = [
      ...args.positionalArgs,
      for (final m in module is List ? module : [?module])
        ...'$m'.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty),
    ];
    final timeoutText = _getString(opts, 'timeout');
    final minText = _getString(opts, 'min-killed');

    final outcome = await MutationsCommand.run(
      projectPath: context.path,
      modules: modules,
      listOnly: _getFlag(opts, 'list'),
      cataloguePath: _getString(opts, 'catalogue'),
      requirementsPath: _getString(opts, 'requirements'),
      reportBase: _getString(opts, 'report'),
      timeout: timeoutText == null
          ? null
          : Duration(seconds: int.parse(timeoutText)),
      minKilled: minText == null ? null : double.parse(minText),
      dryRun: args.dryRun,
    );
    return outcome.passed
        ? ItemResult.success(
            path: context.path,
            name: context.name,
            message: outcome.message,
          )
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: outcome.message,
            exitCode: outcome.exitCode,
          );
  }
}

// =============================================================================
// Executor Factory
// =============================================================================

/// Create all testkit executors.
Map<String, CommandExecutor> createTestkitExecutors() {
  return {
    // Run commands
    'baseline': BaselineExecutor(),
    'test': TestExecutor(),
    // Analysis commands
    'runs': RunsExecutor(),
    'status': StatusExecutor(),
    'basediff': BaseDiffExecutor(),
    'lastdiff': LastDiffExecutor(),
    'diff': DiffExecutor(),
    'history': HistoryExecutor(),
    'flaky': FlakyExecutor(),
    'report': ReportExecutor(),
    'crossreference': CrossReferenceExecutor(),
    'crossref': CrossReferenceExecutor(),
    'xref': CrossReferenceExecutor(),
    'expected-fail': ExpectedFailExecutor(),
    'xfail': ExpectedFailExecutor(),
    // Maintenance commands
    'coverage': CoverageExecutor(),
    'fuzz': FuzzExecutor(),
    'mutations': MutationsExecutor(),
    'mutate': MutationsExecutor(),
    'trim': TrimExecutor(),
    'reset': ResetExecutor(),
  };
}
