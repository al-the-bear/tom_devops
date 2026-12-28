/// Testkit v2 command executors.
///
/// These executors wrap the existing command implementations
/// to work with the v2 ToolRunner framework.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base.dart' show TomBuildConfig;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../coverage_gate/coverage_command.dart';
import '../families/project_families.dart' show parityGate, readProjectFamilies;
import '../tracking/basediff_command.dart';
import '../tracking/baseline_command.dart';
import '../tracking/crossref_command.dart';
import '../tracking/diff_command.dart';
import '../tracking/expected_fail_command.dart';
import '../tracking/flaky_command.dart';
import '../tracking/fuzz_command.dart';
import '../tracking/history_command.dart';
import '../mutation/mutations_command.dart';
import '../profiles/profile_run.dart';
import '../runner/lock_repair_step.dart';
import '../runner/project_test_runner.dart';
import '../tracking/run_recording.dart';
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

/// The values of the repeatable, comma-separated option [name] (`--drive`,
/// `--runner`).
List<String> _listOption(Map<String, dynamic> opts, String name) => [
  for (final v in switch (opts[name]) {
    final List<Object?> l => l,
    final String s => [s],
    _ => const <Object?>[],
  })
    for (final part in '$v'.split(','))
      if (part.trim().isNotEmpty) part.trim(),
];

/// The families `--family` names (repeatable, comma-separated); null when
/// it names none (every family the project declares runs).
List<String>? _families(Map<String, dynamic> opts) {
  final names = [
    for (final v in switch (opts['family']) {
      final List<Object?> l => l,
      final String s => [s],
      _ => const <Object?>[],
    })
      for (final part in '$v'.split(','))
        if (part.trim().isNotEmpty) part.trim(),
  ];
  return names.isEmpty ? null : names;
}

/// The profiles `--profile` names (repeatable), in order.
List<String> _profileNames(Map<String, dynamic> opts) =>
    switch (opts['profile']) {
      final List<Object?> l => [for (final x in l) '$x'],
      final String s => [s],
      _ => const [],
    };

/// Runs [run] once per profile `--profile` names in the project of
/// [context], or once without a profile when none is named. A profile the
/// project does not declare runs nothing (it is said, with the profiles it
/// has); one that cannot run here (no Docker, a missing token, a false
/// `when:`) is a named skip, recorded as cannot-run and counted apart from
/// pass and fail; a `test-profiles:` section that breaks its rules fails.
Future<ItemResult> _withProfiles(
  CommandContext context,
  CliArgs args,
  Map<String, dynamic> opts,
  String command,
  Future<bool> Function(ProfileRun? profile) run, {
  required String failure,
}) async {
  final names = _profileNames(opts);
  if (names.isEmpty) {
    return await run(null)
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: failure,
          );
  }
  final (:profiles, :problems) = readTestProfiles(context.path);
  if (problems.isNotEmpty) {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: [
        'test-profiles: of buildkit.yaml breaks its rules:',
        for (final problem in problems) '  ${problem.key}: ${problem.message}',
      ].join('\n'),
    );
  }
  final messages = <String>[];
  var ok = true;
  for (final name in names) {
    final profile = profiles[name];
    if (profile == null) {
      messages.add(
        'no test profile $name'
        '${profiles.isEmpty ? '' : ' (its profiles: ${profiles.keys.join(', ')})'}',
      );
      continue;
    }
    final profileRun = ProfileRun(
      profile: profile,
      projectPath: context.path,
      projectKey: _projectKey(context.path),
      keepServices: _getFlag(opts, 'services-keep'),
      verbose: args.verbose,
      drive: _listOption(opts, 'drive'),
      runId: switch (opts['run-id']) {
        final String id when id.isNotEmpty => id,
        _ => null,
      },
    );
    final ProfileSkip? skip;
    try {
      skip = await profileRun.skip();
    } on Exception catch (e) {
      messages.add('profile $name: $e');
      ok = false;
      continue;
    }
    if (skip != null) {
      print('  Skipped: $skip');
      TestRunRecording.addProfileSkip(
        context.path,
        name,
        skip.reason,
        command: command,
      );
      messages.add('$skip');
      continue;
    }
    print('  Profile: $name');
    if (!await run(profileRun)) {
      ok = false;
      messages.add('profile $name: $failure');
    }
  }
  final message = messages.isEmpty ? null : messages.join('; ');
  return ok
      ? ItemResult.success(
          path: context.path,
          name: context.name,
          message: message,
        )
      : ItemResult.failure(
          path: context.path,
          name: context.name,
          error: message ?? failure,
        );
}

/// The project's key in service names: its `project_id`, else its folder
/// name, lower case.
String _projectKey(String projectPath) {
  final file = File(p.join(projectPath, TomBuildConfig.projectFilename));
  final id = file.existsSync()
      ? RegExp(
          r'^project_id:\s*(\S+)',
          multiLine: true,
        ).firstMatch(file.readAsStringSync())?.group(1)
      : null;
  return (id ?? p.basename(p.normalize(p.absolute(projectPath)))).toLowerCase();
}

/// The column comment of a profile run: `--comment`, else `profile <name>`.
String? _profileComment(String? comment, ProfileRun? profile) =>
    comment ?? (profile == null ? null : 'profile ${profile.profile.name}');

// =============================================================================
// Baseline Executor
// =============================================================================

/// Executor for :baseline command.
class BaselineExecutor extends CommandExecutor {
  /// [lockRepair]: the repair before the run (tests hand one with stubs).
  BaselineExecutor({LockRepairStep? lockRepair})
    : _lockRepair = lockRepair ?? LockRepairStep();

  final LockRepairStep _lockRepair;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'baseline');
    if (!lockRepairOff(args)) {
      await _lockRepair.run(context.path, dryRun: args.dryRun);
    }
    if (args.dryRun) {
      final outputPath =
          _getString(cmdOpts, 'file') ?? 'testlog/baseline_<timestamp>.csv';
      final runner = ProjectTestRunner.resolve(
        context.path,
        context.natures,
        families: _families(cmdOpts),
      );
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message:
            '[DRY RUN] Would run ${runner.label} and create baseline at '
            '$outputPath'
            '${_getFlag(cmdOpts, 'coverage') ? ' (--coverage)' : ''}',
      );
    }

    return _withProfiles(
      context,
      args,
      cmdOpts,
      ':baseline',
      (profile) => BaselineCommand.run(
        projectPath: context.path,
        outputPath: _getString(cmdOpts, 'file'),
        testArgs: _parseTestArgs(cmdOpts),
        verbose: args.verbose,
        comment: _profileComment(_getString(cmdOpts, 'comment'), profile),
        runner: ProjectTestRunner.resolve(
          context.path,
          context.natures,
          families: _families(cmdOpts),
        ),
        coverage: _getFlag(cmdOpts, 'coverage'),
        profile: profile,
      ),
      failure: 'Baseline run failed',
    );
  }
}

// =============================================================================
// Test Executor
// =============================================================================

/// Executor for :test command.
class TestExecutor extends CommandExecutor {
  /// [lockRepair]: the repair before the run (tests hand one with stubs).
  TestExecutor({LockRepairStep? lockRepair})
    : _lockRepair = lockRepair ?? LockRepairStep();

  final LockRepairStep _lockRepair;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'test');
    if (!lockRepairOff(args)) {
      await _lockRepair.run(context.path, dryRun: args.dryRun);
    }
    if (args.dryRun) {
      final opts = <String>[];
      if (_getFlag(cmdOpts, 'baseline')) opts.add('--baseline');
      if (_getFlag(cmdOpts, 'failed')) opts.add('--failed');
      if (_getFlag(cmdOpts, 'mismatched')) opts.add('--mismatched');
      if (_getFlag(cmdOpts, 'no-update')) opts.add('--no-update');
      if (_getFlag(cmdOpts, 'coverage')) opts.add('--coverage');
      for (final name in _profileNames(cmdOpts)) {
        opts.add('--profile $name');
      }
      final testArgs = _parseTestArgs(cmdOpts);
      if (testArgs.isNotEmpty) opts.add('--test-args="${testArgs.join(' ')}"');
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message:
            '[DRY RUN] Would run '
            '${ProjectTestRunner.resolve(context.path, context.natures, families: _families(cmdOpts)).label}'
            ' and update tracking'
            '${opts.isNotEmpty ? ' (${opts.join(', ')})' : ''}',
      );
    }

    return _withProfiles(
      context,
      args,
      cmdOpts,
      ':test',
      (profile) => TestCommand.run(
        projectPath: context.path,
        trackingFilePath: _getString(cmdOpts, 'file'),
        testArgs: _parseTestArgs(cmdOpts),
        verbose: args.verbose,
        createBaseline: _getFlag(cmdOpts, 'baseline'),
        comment: _profileComment(_getString(cmdOpts, 'comment'), profile),
        failedOnly: _getFlag(cmdOpts, 'failed'),
        mismatchedOnly: _getFlag(cmdOpts, 'mismatched'),
        noUpdate: _getFlag(cmdOpts, 'no-update'),
        runner: ProjectTestRunner.resolve(
          context.path,
          context.natures,
          families: _families(cmdOpts),
        ),
        coverage: _getFlag(cmdOpts, 'coverage'),
        profile: profile,
      ),
      failure: 'Test run failed',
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

/// Executor for :parity: the parity gate of the project's `conformance:`
/// corpus; a project without one is passed over.
class ParityExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final cmdOpts = _optionsFor(args, 'parity');
    final file = _getString(cmdOpts, 'file');
    final from = _getString(cmdOpts, 'from');
    final to = _getString(cmdOpts, 'to');
    ItemResult fail(String error) => ItemResult.failure(
      path: context.path,
      name: context.name,
      error: error,
    );
    if (file == null || from == null || to == null) {
      return fail(
        'usage: testkit :parity --file <corpus file> --from <regex> --to <text>',
      );
    }
    final (:conformance, :golden, :examples, :problems) = readProjectFamilies(
      context.path,
    );
    if (problems.isNotEmpty) {
      return fail(problems.map((x) => '${x.key}: ${x.message}').join('\n'));
    }
    if (conformance == null) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: 'no conformance: section',
      );
    }
    final runners = _listOption(cmdOpts, 'runner');
    final gate = await parityGate(
      context.path,
      conformance,
      file: file,
      from: from,
      to: to,
      runners: runners.isEmpty ? null : runners,
    );
    if (gate.error != null) return fail(gate.error!);
    final refused = [
      if (gate.green.isNotEmpty)
        '${gate.green.join(', ')} stayed green: they do not read $file',
      if (gate.skipped.isNotEmpty)
        '${gate.skipped.join(', ')} skipped (its program is missing): nothing '
            'proven for them',
    ];
    if (refused.isNotEmpty) return fail('parity: ${refused.join('; ')}');
    return ItemResult.success(
      path: context.path,
      name: context.name,
      message: 'parity: ${gate.red.join(', ')} read $file',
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
    'parity': ParityExecutor(),
    // Maintenance commands
    'coverage': CoverageExecutor(),
    'fuzz': FuzzExecutor(),
    'mutations': MutationsExecutor(),
    'mutate': MutationsExecutor(),
    'trim': TrimExecutor(),
    'reset': ResetExecutor(),
  };
}
