/// Issuekit v2 command executors.
///
/// These executors implement the issuekit commands using the v2 ToolRunner
/// framework. The commands on the trackers are wired to [IssueService]; the
/// traversal commands read each project's test sources and baselines through
/// [TestScanner], and those that sum up over the projects (`:verify`,
/// `:show`, `:sync`, `:aggregate`) report in `afterTraversal`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_github_api/tom_github_api.dart' show GitHubIssue;

import '../services/issue_service.dart';
import '../services/project_ids.dart';
import '../services/test_scanner.dart';
import '../util/output_formatter.dart' show OutputFormatter;

// =============================================================================
// Helper Functions
// =============================================================================

/// Parse an issue number from the first positional argument.
///
/// Returns null if the arg is missing or not a valid integer.
int? _parseIssueNumber(CliArgs args) {
  if (args.positionalArgs.isEmpty) return null;
  return int.tryParse(args.positionalArgs.first);
}

/// Where [m] is: its file relative to the project, and its line.
String _where(CommandContext context, TestIdMatch m) =>
    '${p.relative(m.filePath, from: context.path)}:${m.line}';

/// [args]' options for [command], with `project` taken from the project
/// patterns when it is not among them: tom_build_base's parser reads
/// `--project` (`-p`) as the traversal's project filter wherever it stands,
/// so a command that visits no projects finds its `--project <name>` there.
Map<String, dynamic> _optionsWithProject(CliArgs args, String command) {
  final opts = args.optionsFor(command);
  if (opts['project'] != null) return opts;
  final patterns = [
    ...args.projectPatterns,
    ...?args.commandArgs[command]?.projectPatterns,
  ];
  return patterns.isEmpty ? opts : {...opts, 'project': patterns.last};
}

/// [opts] with its `project` resolved to a project id by [projects] (a
/// project's id, name or folder name all name it); unchanged without a
/// `project` or a resolver. Throws [ProjectIdException] for a value that
/// names no single project with a `project_id`.
Future<Map<String, dynamic>> _resolveProject(
  Map<String, dynamic> opts,
  ProjectIdResolver? projects,
) async {
  final value = opts['project'] as String?;
  if (value == null || projects == null) return opts;
  return {...opts, 'project': await projects.resolve(value)};
}

/// [records] in [format]: JSON as they are, the table formats one row per
/// record with [columns] (a list `;`-joined, null empty).
String _renderRecords(
  List<Map<String, Object?>> records,
  List<String> columns,
  OutputFormat format,
) {
  if (format == OutputFormat.json) {
    return '${OutputFormatter.formatJson(records)}\n';
  }
  final rows = [
    for (final r in records)
      [
        for (final c in columns)
          switch (r[c]) {
            final List<Object?> list => list.join(';'),
            null => '',
            final Object v => '$v',
          },
      ],
  ];
  return switch (format) {
    OutputFormat.csv => OutputFormatter.formatCsv(rows, headers: columns),
    OutputFormat.md => OutputFormatter.formatMarkdownTable(
      rows,
      headers: columns,
    ),
    _ => _trimLines(OutputFormatter.formatTable(rows, headers: columns)),
  };
}

/// The `--output` value [output] as a spec: null when none was given; a value
/// that is no format refuses the command (`error`).
({OutputSpec? spec, String? error}) _outputSpec(String? output) {
  if (output == null || output.trim().isEmpty) return (spec: null, error: null);
  final spec = OutputSpec.tryParse(output.trim());
  return spec == null
      ? (
          spec: null,
          error:
              'Unknown --output format "$output": csv, json, md or plain, '
              'optionally followed by :<file>',
        )
      : (spec: spec, error: null);
}

/// [text], the output of a command run with `--output` [spec] holding
/// [count] [what]: printed when the spec names no file, else written to it
/// (under `-n` only named).
ToolResult _emitOutput(
  OutputSpec spec,
  String text, {
  required int count,
  required String what,
  required bool dryRun,
}) {
  final file = spec.filePath;
  if (file == null) {
    print(text.trimRight());
    return ToolResult(success: true, processedCount: count);
  }
  final verb = dryRun ? 'Would write' : 'Wrote';
  if (!dryRun) File(file).writeAsStringSync(text);
  return ToolResult(
    success: true,
    processedCount: count,
    itemResults: [
      ItemResult.success(
        path: file,
        name: file,
        message: '$verb $count $what as ${spec.format.name} to $file',
      ),
    ],
  );
}

/// Split a comma-separated option value into a list of trimmed strings.
List<String> _splitTags(String? value) {
  if (value == null || value.isEmpty) return [];
  return value
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
}

/// Parse an import file (JSON format) into a list of entry maps.
///
/// Expected format: JSON array of objects with 'title', 'body', 'labels'
/// fields, or a `:snapshot` file (an object whose `issues` holds them).
/// Falls back to treating each non-empty line as a title if JSON parsing fails.
List<Map<String, dynamic>> _parseImportFile(String content) {
  try {
    final decoded = jsonDecode(content);
    final entries = decoded is Map ? decoded['issues'] : decoded;
    if (entries is List) {
      return entries.cast<Map<String, dynamic>>();
    }
    return [];
  } on FormatException {
    // Fall back to line-based parsing (each line = a title)
    return content
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .map((l) => <String, dynamic>{'title': l})
        .toList();
  }
}

// =============================================================================
// Issue Management Executors
// =============================================================================

/// Executor for :new command.
///
/// Creates a new issue in tom_issues via IssueService.
/// Title is the first positional arg. Options: --severity, --context,
/// --expected, --symptom, --tags, --project, --reporter.
class NewIssueExecutor extends CommandExecutor {
  final IssueService service;

  /// Resolves `--project` to a project id; null takes the value as given.
  final ProjectIdResolver? projects;

  NewIssueExecutor(this.service, {this.projects});

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':new is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    // Title is the first positional argument
    if (args.positionalArgs.isEmpty) {
      return const ToolResult.failure('Missing required argument: title');
    }
    final title = args.positionalArgs.first;
    final Map<String, dynamic> opts;
    try {
      opts = await _resolveProject(_optionsWithProject(args, 'new'), projects);
    } on ProjectIdException catch (e) {
      return ToolResult.failure(e.message);
    }

    if (args.dryRun) {
      final severity = opts['severity'] as String? ?? 'normal';
      final project = opts['project'] as String? ?? '(none)';
      return ToolResult(
        success: true,
        processedCount: 0,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: ':new',
            message:
                '[DRY RUN] Would create issue: "$title" '
                '(severity: $severity, project: $project)',
          ),
        ],
      );
    }

    try {
      final result = await service.createIssue(
        title: title,
        severity: opts['severity'] as String? ?? 'normal',
        context: opts['context'] as String?,
        expected: opts['expected'] as String?,
        symptom: opts['symptom'] as String?,
        tags: _splitTags(opts['tags'] as String?),
        project: opts['project'] as String?,
        reporter: opts['reporter'] as String?,
      );

      final issue = result.issue;
      final msg = StringBuffer(
        'Created issue #${issue.number}: ${issue.title}',
      );
      if (result.testEntry != null) {
        msg.write('\nTest entry created: #${result.testEntry!.number}');
      }

      return ToolResult(
        success: true,
        processedCount: 1,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#${issue.number}',
            message: msg.toString(),
          ),
        ],
      );
    } on IssueServiceException catch (e) {
      return ToolResult.failure(e.message);
    } on Exception catch (e) {
      return ToolResult.failure('Failed to create issue: $e');
    }
  }
}

/// Executor for :edit command.
///
/// Updates an existing issue's fields via IssueService.
/// Issue number is the first positional arg. Options: --title, --severity,
/// --context, --expected, --symptom, --tags, --project, --module, --assignee.
/// --project and --module also move the issue's test entry in tom_tests.
class EditIssueExecutor extends CommandExecutor {
  final IssueService service;

  /// Resolves `--project` to a project id; null takes the value as given.
  final ProjectIdResolver? projects;

  EditIssueExecutor(this.service, {this.projects});

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':edit is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null) {
      return const ToolResult.failure(
        'Missing required argument: issue number',
      );
    }
    final Map<String, dynamic> opts;
    try {
      opts = await _resolveProject(_optionsWithProject(args, 'edit'), projects);
    } on ProjectIdException catch (e) {
      return ToolResult.failure(e.message);
    }

    if (args.dryRun) {
      final fields = <String>[];
      if (opts['title'] != null) fields.add('title');
      if (opts['severity'] != null) fields.add('severity');
      if (opts['context'] != null) fields.add('context');
      if (opts['tags'] != null) fields.add('tags');
      if (opts['project'] != null) fields.add('project');
      if (opts['module'] != null) fields.add('module');
      if (opts['assignee'] != null) fields.add('assignee');
      return ToolResult(
        success: true,
        processedCount: 0,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#$issueNumber',
            message:
                '[DRY RUN] Would update issue #$issueNumber '
                'fields: ${fields.isEmpty ? '(none)' : fields.join(', ')}',
          ),
        ],
      );
    }

    try {
      // Project and module live on the issue's test entry in tom_tests too
      // (where :analyze / :assign put them): move it first, so an issue
      // without one fails before anything has changed.
      final project = opts['project'] as String?;
      final module = opts['module'] as String?;
      final testEntry = project == null && module == null
          ? null
          : await service.updateTestEntry(
              issueNumber: issueNumber,
              project: project,
              module: module,
            );
      final updated = await service.updateIssue(
        issueNumber: issueNumber,
        title: opts['title'] as String?,
        severity: opts['severity'] as String?,
        context: opts['context'] as String?,
        expected: opts['expected'] as String?,
        symptom: opts['symptom'] as String?,
        tags: opts.containsKey('tags')
            ? _splitTags(opts['tags'] as String?)
            : null,
        project: opts['project'] as String?,
        assignee: opts['assignee'] as String?,
      );

      return ToolResult(
        success: true,
        processedCount: 1,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#${updated.number}',
            message:
                'Updated issue #${updated.number}: ${updated.title}'
                '${testEntry == null ? '' : '\nUpdated test entry #${testEntry.number}: ${testEntry.title}'}',
          ),
        ],
      );
    } on IssueServiceException catch (e) {
      return ToolResult.failure(e.message);
    } on Exception catch (e) {
      return ToolResult.failure('Failed to update issue: $e');
    }
  }
}

/// Executor for :analyze command.
///
/// Records analysis findings for an issue. If --project is provided, also
/// assigns the issue and creates a stub test entry.
/// Issue number is the first positional arg. Options: --root-cause, --project,
/// --module, --note.
class AnalyzeExecutor extends CommandExecutor {
  final IssueService service;

  /// Resolves `--project` to a project id; null takes the value as given.
  final ProjectIdResolver? projects;

  AnalyzeExecutor(this.service, {this.projects});

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':analyze is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null) {
      return const ToolResult.failure(
        'Missing required argument: issue number',
      );
    }
    final Map<String, dynamic> opts;
    try {
      opts = await _resolveProject(
        _optionsWithProject(args, 'analyze'),
        projects,
      );
    } on ProjectIdException catch (e) {
      return ToolResult.failure(e.message);
    }

    if (args.dryRun) {
      final project = opts['project'] as String?;
      return ToolResult(
        success: true,
        processedCount: 0,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#$issueNumber',
            message:
                '[DRY RUN] Would analyze issue #$issueNumber'
                '${project != null ? ' and assign to $project' : ''}',
          ),
        ],
      );
    }

    try {
      final result = await service.analyzeIssue(
        issueNumber: issueNumber,
        rootCause: opts['root-cause'] as String?,
        project: opts['project'] as String?,
        module: opts['module'] as String?,
        note: opts['note'] as String?,
      );

      final issue = result.issue;
      final state = result.testEntry != null ? 'ASSIGNED' : 'ANALYZED';
      final msg = StringBuffer(
        'Analyzed issue #${issue.number}: ${issue.title} → $state',
      );
      if (result.testEntry != null) {
        msg.write('\nTest entry created: #${result.testEntry!.number}');
      }

      return ToolResult(
        success: true,
        processedCount: 1,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#${issue.number}',
            message: msg.toString(),
          ),
        ],
      );
    } on IssueServiceException catch (e) {
      return ToolResult.failure(e.message);
    } on Exception catch (e) {
      return ToolResult.failure('Failed to analyze issue: $e');
    }
  }
}

/// Executor for :assign command.
///
/// Assigns an issue to a project and creates a stub test entry.
/// Issue number is the first positional arg. Options: --project (required),
/// --module, --assignee.
class AssignExecutor extends CommandExecutor {
  final IssueService service;

  /// Resolves `--project` to a project id; null takes the value as given.
  final ProjectIdResolver? projects;

  AssignExecutor(this.service, {this.projects});

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':assign is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null) {
      return const ToolResult.failure(
        'Missing required argument: issue number',
      );
    }
    final Map<String, dynamic> opts;
    try {
      opts = await _resolveProject(
        _optionsWithProject(args, 'assign'),
        projects,
      );
    } on ProjectIdException catch (e) {
      return ToolResult.failure(e.message);
    }
    final project = opts['project'] as String?;
    if (project == null) {
      return const ToolResult.failure('Missing required option: --project');
    }

    if (args.dryRun) {
      return ToolResult(
        success: true,
        processedCount: 0,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#$issueNumber',
            message:
                '[DRY RUN] Would assign issue #$issueNumber '
                'to project $project',
          ),
        ],
      );
    }

    try {
      final result = await service.assignIssue(
        issueNumber: issueNumber,
        project: project,
        module: opts['module'] as String?,
        assignee: opts['assignee'] as String?,
      );

      return ToolResult(
        success: true,
        processedCount: 1,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#${result.issue.number}',
            message:
                'Assigned issue #${result.issue.number} to project $project\n'
                'Test entry created: #${result.testEntry.number}',
          ),
        ],
      );
    } on IssueServiceException catch (e) {
      return ToolResult.failure(e.message);
    } on Exception catch (e) {
      return ToolResult.failure('Failed to assign issue: $e');
    }
  }
}

/// Executor for :testing command.
///
/// Scans the project's test directory for full test IDs matching an issue.
/// Per spec, only **full** test IDs (with project-specific part) are accepted
/// — stubs like `D4-42` are reported separately. The issue number is the
/// first positional arg.
class TestingExecutor extends CommandExecutor {
  final TestScanner scanner;
  final IssueService service;

  TestingExecutor(this.scanner, this.service);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'Missing required argument: issue number',
      );
    }

    final matches = scanner.scanForIssue(context.path, issueNumber);
    if (matches.isEmpty) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: 'No tests for issue #$issueNumber',
      );
    }

    // Per spec: only full test IDs count (not stubs)
    final fullTests = matches.where((m) => !m.isStub).toList();
    final stubs = matches.where((m) => m.isStub).toList();

    if (fullTests.isEmpty) {
      final stubIds = stubs.map((m) => m.testId).join(', ');
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error:
            'Only stub(s) found for #$issueNumber: $stubIds '
            '— create a full test with project-specific ID',
      );
    }

    final ids = fullTests.map((m) => m.testId).join(', ');
    final stubNote = stubs.isNotEmpty
        ? ' (${stubs.length} stub(s) also present)'
        : '';

    // Per spec: update issue labels to TESTING and test entry to has-tests
    if (!args.dryRun) {
      try {
        await service.updateIssue(issueNumber: issueNumber, state: 'testing');
      } on Exception {
        // API call may fail — scan result is still valid
      }
    }

    return ItemResult.success(
      path: context.path,
      name: context.name,
      message:
          'Found ${fullTests.length} full test(s) for #$issueNumber: '
          '$ids$stubNote',
    );
  }
}

/// Executor for :verify command.
///
/// Checks whether all reproduction tests for an issue now pass by reading
/// testkit baselines. Reports per-project test status.
class VerifyExecutor extends CommandExecutor {
  final TestScanner scanner;
  final IssueService service;

  VerifyExecutor(this.scanner, this.service);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'Missing required argument: issue number',
      );
    }

    final matches = scanner.scanForIssue(context.path, issueNumber);
    if (matches.isEmpty) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: 'No tests for issue #$issueNumber',
      );
    }

    // Read baseline and check status
    final baselineContent = scanner.readLatestBaseline(context.path);
    if (baselineContent == null) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'No testkit baseline found — run testkit :test first',
      );
    }

    final statuses = scanner.parseBaseline(baselineContent);
    final results = <String>[];
    var allPass = true;

    for (final match in matches) {
      final status = baselineStatus(match, statuses);
      if (status == null) {
        results.add('${match.testId}: NOT RUN');
        allPass = false;
      } else if (status.startsWith('OK')) {
        results.add('${match.testId}: OK');
      } else {
        results.add('${match.testId}: $status');
        allPass = false;
      }
    }

    final report =
        '${allPass ? 'ALL PASS' : 'SOME FAIL'} — ${results.join(', ')}';
    return ItemResult(
      path: context.path,
      name: context.name,
      success: allPass,
      message: report,
      // The run prints a failure's error, not its message.
      error: allPass ? null : report,
    );
  }

  /// Moves the issue to VERIFYING once every project has been checked: only
  /// when no project failed and at least one had passing tests, so a project
  /// whose tests pass does not verify an issue whose tests fail elsewhere.
  @override
  Future<ItemResult?> afterTraversal(
    List<ItemResult> results,
    CliArgs args,
  ) async {
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null || results.any((r) => !r.success)) return null;
    final passed = results.where(
      (r) => r.message?.startsWith('ALL PASS') ?? false,
    );
    if (passed.isEmpty) return null;
    final tests = passed
        .map((r) => r.message!.split(', ').length)
        .fold<int>(0, (a, b) => a + b);
    final where =
        'all $tests linked test(s) pass in ${passed.length} '
        'project(s)';
    if (args.dryRun) {
      return ItemResult.success(
        path: 'tom_issues',
        name: '#$issueNumber',
        message: 'Would move issue #$issueNumber to VERIFYING: $where',
      );
    }
    try {
      await service.updateIssue(issueNumber: issueNumber, state: 'verifying');
    } on Exception catch (e) {
      // The verification stands; only the label could not be written.
      return ItemResult.success(
        path: 'tom_issues',
        name: '#$issueNumber',
        message: '$where; the verifying label could not be set: $e',
      );
    }
    return ItemResult.success(
      path: 'tom_issues',
      name: '#$issueNumber',
      message: 'Issue #$issueNumber → VERIFYING: $where',
    );
  }
}

/// Executor for :resolve command.
///
/// Confirms that a fix addresses the original issue (human verification).
/// Issue number is the first positional arg. Options: --fix, --note.
class ResolveExecutor extends CommandExecutor {
  final IssueService service;

  ResolveExecutor(this.service);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':resolve is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null) {
      return const ToolResult.failure(
        'Missing required argument: issue number',
      );
    }
    final opts = args.optionsFor('resolve');

    if (args.dryRun) {
      return ToolResult(
        success: true,
        processedCount: 0,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#$issueNumber',
            message: '[DRY RUN] Would resolve issue #$issueNumber',
          ),
        ],
      );
    }

    try {
      final resolved = await service.resolveIssue(
        issueNumber: issueNumber,
        fix: opts['fix'] as String?,
        note: opts['note'] as String?,
      );

      return ToolResult(
        success: true,
        processedCount: 1,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#${resolved.number}',
            message:
                'Resolved issue #${resolved.number}: ${resolved.title} → RESOLVED',
          ),
        ],
      );
    } on IssueServiceException catch (e) {
      return ToolResult.failure(e.message);
    } on Exception catch (e) {
      return ToolResult.failure('Failed to resolve issue: $e');
    }
  }
}

/// Executor for :close command.
///
/// Closes a resolved issue via IssueService.
/// Issue number is the first positional arg.
class CloseExecutor extends CommandExecutor {
  final IssueService service;

  CloseExecutor(this.service);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':close is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null) {
      return const ToolResult.failure(
        'Missing required argument: issue number',
      );
    }

    if (args.dryRun) {
      return ToolResult(
        success: true,
        processedCount: 0,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#$issueNumber',
            message: '[DRY RUN] Would close issue #$issueNumber',
          ),
        ],
      );
    }

    try {
      final closed = await service.closeIssue(issueNumber);
      return ToolResult(
        success: true,
        processedCount: 1,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#${closed.number}',
            message: 'Closed issue #${closed.number}: ${closed.title}',
          ),
        ],
      );
    } on IssueServiceException catch (e) {
      return ToolResult.failure(e.message);
    } on Exception catch (e) {
      return ToolResult.failure('Failed to close issue: $e');
    }
  }
}

/// Executor for :reopen command.
///
/// Reopens a closed or resolved issue via IssueService.
/// Issue number is the first positional arg. Options: --note.
class ReopenExecutor extends CommandExecutor {
  final IssueService service;

  ReopenExecutor(this.service);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':reopen is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null) {
      return const ToolResult.failure(
        'Missing required argument: issue number',
      );
    }

    if (args.dryRun) {
      return ToolResult(
        success: true,
        processedCount: 0,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#$issueNumber',
            message: '[DRY RUN] Would reopen issue #$issueNumber',
          ),
        ],
      );
    }

    try {
      final reopened = await service.reopenIssue(
        issueNumber,
        note: args.optionsFor('reopen')['note'] as String?,
      );
      return ToolResult(
        success: true,
        processedCount: 1,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#${reopened.number}',
            message: 'Reopened issue #${reopened.number}: ${reopened.title}',
          ),
        ],
      );
    } on IssueServiceException catch (e) {
      return ToolResult.failure(e.message);
    } on Exception catch (e) {
      return ToolResult.failure('Failed to reopen issue: $e');
    }
  }
}

// =============================================================================
// Discovery and Querying Executors
// =============================================================================

/// Executor for :list command.
///
/// Lists issues with optional filters via IssueService.
/// Options: --state, --severity, --project, --tags, --reporter,
/// --all, --sort, --repo.
class ListExecutor extends CommandExecutor {
  final IssueService service;

  /// Resolves `--project` to a project id; null takes the value as given.
  final ProjectIdResolver? projects;

  ListExecutor(this.service, {this.projects});

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':list is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final Map<String, dynamic> opts;
    try {
      opts = await _resolveProject(_optionsWithProject(args, 'list'), projects);
    } on ProjectIdException catch (e) {
      return ToolResult.failure(e.message);
    }

    final (:spec, :error) = _outputSpec(opts['output'] as String?);
    if (error != null) return ToolResult.failure(error);
    final repo = opts['repo'] as String? ?? 'issues';
    if (repo != 'issues' && repo != 'tests') {
      return ToolResult.failure(
        'Unknown --repo "$repo": issues (default) or tests',
      );
    }

    try {
      final issues = await service.listIssues(
        repo: repo,
        state: opts['state'] as String?,
        severity: opts['severity'] as String?,
        project: opts['project'] as String?,
        tags: opts.containsKey('tags')
            ? _splitTags(opts['tags'] as String?)
            : null,
        reporter: opts['reporter'] as String?,
        includeAll: opts['all'] == true,
        sort: opts['sort'] as String?,
      );

      String? labelOf(GitHubIssue issue, String prefix) => issue.labels
          .map((l) => l.name)
          .where((n) => n.startsWith(prefix))
          .firstOrNull
          ?.substring(prefix.length);
      if (spec != null) {
        return _emitOutput(
          spec,
          _renderRecords(
            [
              for (final issue in issues)
                {
                  'number': issue.number,
                  'severity': labelOf(issue, 'severity:'),
                  'project': labelOf(issue, 'project:'),
                  'state':
                      issue.labels
                          .map((l) => l.name)
                          .where(_stateLabels.contains)
                          .firstOrNull ??
                      issue.state,
                  'title': issue.title,
                  'labels': [for (final l in issue.labels) l.name],
                },
            ],
            const ['number', 'severity', 'project', 'state', 'title', 'labels'],
            spec.format,
          ),
          count: issues.length,
          what: 'issue(s)',
          dryRun: args.dryRun,
        );
      }

      final items = issues.map((issue) {
        final stateLabel =
            issue.labels
                .map((l) => l.name)
                .where(
                  (n) => const [
                    'new',
                    'analyzed',
                    'assigned',
                    'testing',
                    'verifying',
                    'resolved',
                  ].contains(n),
                )
                .firstOrNull ??
            '';
        final severityLabel =
            issue.labels
                .map((l) => l.name)
                .where((n) => n.startsWith('severity:'))
                .firstOrNull ??
            '';
        final projectLabel =
            issue.labels
                .map((l) => l.name)
                .where((n) => n.startsWith('project:'))
                .firstOrNull ??
            '';

        return ItemResult.success(
          path: 'tom_issues',
          name: '#${issue.number}',
          message:
              '#${issue.number}  '
              '[${severityLabel.replaceFirst('severity:', '').toUpperCase()}]  '
              '${projectLabel.replaceFirst('project:', '')}  '
              '${stateLabel.toUpperCase()}  '
              '${issue.title}',
        );
      }).toList();

      return ToolResult(
        success: true,
        processedCount: issues.length,
        itemResults: items,
      );
    } on IssueServiceException catch (e) {
      return ToolResult.failure(e.message);
    } on Exception catch (e) {
      return ToolResult.failure('Failed to list issues: $e');
    }
  }
}

/// Executor for :show command.
///
/// Shows full details of a single issue via IssueService.
/// Issue number is the first positional arg.
class ShowExecutor extends CommandExecutor {
  final IssueService service;
  final TestScanner scanner;

  ShowExecutor(this.service, this.scanner);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    // Per spec: when called with traversal, scan workspace for linked tests
    // and include test file locations and baseline status.
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'Missing required argument: issue number',
      );
    }

    final matches = scanner.scanForIssue(context.path, issueNumber);
    if (matches.isEmpty) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: 'No tests for issue #$issueNumber in this project',
      );
    }

    // Read baseline for status info
    final baselineContent = scanner.readLatestBaseline(context.path);
    final statuses = baselineContent != null
        ? scanner.parseBaseline(baselineContent)
        : <String, String>{};

    final lines = matches
        .map((m) {
          final file = m.filePath.replaceFirst('${context.path}/', '');
          final status = baselineStatus(m, statuses) ?? 'NOT RUN';
          return '${m.testId.padRight(16)} ${status.padRight(8)} $file:${m.line}';
        })
        .join('\n');

    return ItemResult.success(
      path: context.path,
      name: context.name,
      message: 'Issue #$issueNumber tests in project:\n$lines',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null) {
      return const ToolResult.failure(
        'Missing required argument: issue number',
      );
    }

    try {
      final issue = await service.getIssue(issueNumber);
      return ToolResult(
        success: true,
        processedCount: 1,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#${issue.number}',
            message: _detail(issue),
          ),
        ],
      );
    } on IssueServiceException catch (e) {
      return ToolResult.failure(e.message);
    } on Exception catch (e) {
      return ToolResult.failure('Failed to show issue: $e');
    }
  }

  /// After the projects' linked tests, the issue itself: the runner calls
  /// [executeWithoutTraversal] only in nested mode, so a workspace run shows
  /// the issue here.
  @override
  Future<ItemResult?> afterTraversal(
    List<ItemResult> results,
    CliArgs args,
  ) async {
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null) return null;
    try {
      final issue = await service.getIssue(issueNumber);
      return ItemResult.success(
        path: 'tom_issues',
        name: '#${issue.number}',
        message: _detail(issue),
      );
    } on Exception catch (e) {
      return ItemResult.failure(
        path: 'tom_issues',
        name: '#$issueNumber',
        error: 'Failed to show issue #$issueNumber: $e',
      );
    }
  }

  /// The issue as `:show` prints it: title, state, labels, assignee, dates
  /// and body.
  static String _detail(GitHubIssue issue) {
    final labels = issue.labels.map((l) => l.name).join(', ');
    final assignee = issue.assignee?.login ?? 'unassigned';
    return (StringBuffer()
          ..writeln('Issue #${issue.number}: ${issue.title}')
          ..writeln('State: ${issue.state}')
          ..writeln('Labels: $labels')
          ..writeln('Assignee: $assignee')
          ..writeln('Created: ${issue.createdAt}')
          ..writeln('Updated: ${issue.updatedAt}')
          ..writeln()
          ..writeln(issue.body ?? '(no description)'))
        .toString()
        .trimRight();
  }
}

/// Executor for :search command.
///
/// Full-text search across issues via IssueService.
/// Query text is the first positional arg. Options: --repo.
class SearchExecutor extends CommandExecutor {
  final IssueService service;

  SearchExecutor(this.service);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':search is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    if (args.positionalArgs.isEmpty) {
      return const ToolResult.failure('Missing required argument: query');
    }
    final query = args.positionalArgs.first;
    final opts = args.optionsFor('search');
    final repo = opts['repo'] as String? ?? 'issues';
    final (:spec, :error) = _outputSpec(opts['output'] as String?);
    if (error != null) return ToolResult.failure(error);

    try {
      final result = await service.searchIssues(query: query, repo: repo);
      if (spec != null) {
        return _emitOutput(
          spec,
          _renderRecords(
            [
              for (final issue in result.items)
                {
                  'number': issue.number,
                  'title': issue.title,
                  'state': issue.state,
                  'labels': [for (final l in issue.labels) l.name],
                  'url': issue.htmlUrl,
                },
            ],
            const ['number', 'title', 'state', 'labels', 'url'],
            spec.format,
          ),
          count: result.items.length,
          what: 'issue(s)',
          dryRun: args.dryRun,
        );
      }

      final items = result.items.map((issue) {
        return ItemResult.success(
          path: 'tom_issues',
          name: '#${issue.number}',
          message: '#${issue.number}: ${issue.title}',
        );
      }).toList();

      return ToolResult(
        success: true,
        processedCount: result.totalCount,
        itemResults: items,
      );
    } on IssueServiceException catch (e) {
      return ToolResult.failure(e.message);
    } on Exception catch (e) {
      return ToolResult.failure('Failed to search issues: $e');
    }
  }
}

/// Executor for :scan command.
///
/// Scans each project's test sources for issue-linked test IDs. Optionally
/// filters to one issue number, to the issues in one state (`--state`: the
/// issues in that state are listed once, from the issue tracker), or to the
/// stubs (`--missing-tests`). With `--output` the tests of every project are
/// written after the traversal as one table in that format.
class ScanExecutor extends CommandExecutor {
  final TestScanner scanner;

  /// The issue tracker `--state` reads; null: `--state` is refused.
  final IssueService? service;

  /// The issue numbers in the `--state` state, listed once per run.
  Future<Set<int>>? _inState;

  /// The tests the projects reported, for `--output`.
  final _rows = <Map<String, Object?>>[];

  ScanExecutor(this.scanner, {this.service});

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final issueNumber = _parseIssueNumber(args);
    final opts = args.optionsFor('scan');
    final missingTests = opts['missing-tests'] == true;
    final state = opts['state'] as String?;
    final (:spec, :error) = _outputSpec(opts['output'] as String?);
    if (error != null) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: error,
      );
    }

    List<TestIdMatch> matches;
    if (issueNumber != null) {
      matches = scanner.scanForIssue(context.path, issueNumber);
    } else {
      matches = scanner
          .scanProject(context.path)
          .where((m) => m.isIssueLinked)
          .toList();
    }

    if (missingTests) {
      // Only report issue-linked stubs (no full test ID found)
      matches = matches.where((m) => m.isStub).toList();
    }

    if (state != null) {
      final tracker = service;
      if (tracker == null) {
        return ItemResult.failure(
          path: context.path,
          name: context.name,
          error: '--state needs the issue tracker',
        );
      }
      final Set<int> numbers;
      try {
        numbers = await (_inState ??= tracker
            .listIssues(state: state, includeAll: true)
            .then((issues) => {for (final i in issues) i.number}));
      } on Exception catch (e) {
        return ItemResult.failure(
          path: context.path,
          name: context.name,
          error: 'Failed to list the issues in state $state: $e',
        );
      }
      matches = matches.where((m) => numbers.contains(m.issueNumber)).toList();
    }

    if (spec != null) {
      for (final m in matches) {
        _rows.add({
          'project': context.name,
          'testId': m.testId,
          'issue': m.issueNumber,
          'file': p.relative(m.filePath, from: context.path),
          'line': m.line,
        });
      }
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: '${matches.length} test(s)',
      );
    }

    if (matches.isEmpty) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: issueNumber != null
            ? 'No tests for issue #$issueNumber'
            : state != null
            ? 'No tests of issues in state $state'
            : 'No issue-linked tests found',
      );
    }

    final lines = matches
        .map((m) {
          final file = m.filePath.replaceFirst('${context.path}/', '');
          return '${m.testId.padRight(16)} $file:${m.line}';
        })
        .join('\n');

    return ItemResult.success(
      path: context.path,
      name: context.name,
      message: 'Found ${matches.length} test(s):\n$lines',
    );
  }

  /// With `--output`: the tests of every project as one table, printed or
  /// written to the file the spec names.
  @override
  Future<ItemResult?> afterTraversal(
    List<ItemResult> results,
    CliArgs args,
  ) async {
    final (:spec, error: _) = _outputSpec(
      args.optionsFor('scan')['output'] as String?,
    );
    if (spec == null) return null;
    final rows = List.of(_rows);
    _rows.clear();
    final text = _renderRecords(rows, const [
      'project',
      'testId',
      'issue',
      'file',
      'line',
    ], spec.format);
    final file = spec.filePath;
    if (file == null) {
      return ItemResult.success(
        path: 'scan',
        name: 'scan',
        message: text.trimRight(),
      );
    }
    if (!args.dryRun) File(file).writeAsStringSync(text);
    return ItemResult.success(
      path: file,
      name: 'scan',
      message:
          '${args.dryRun ? 'Would write' : 'Wrote'} ${rows.length} test(s) '
          'as ${spec.format.name} to $file',
    );
  }
}

/// Executor for :summary command.
///
/// Displays a dashboard overview of all issues aggregated by state,
/// severity, and project.
class SummaryExecutor extends CommandExecutor {
  final IssueService service;

  SummaryExecutor(this.service);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':summary is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final (:spec, :error) = _outputSpec(
      args.optionsFor('summary')['output'] as String?,
    );
    if (error != null) return ToolResult.failure(error);
    try {
      final summary = await service.getSummary();
      if (spec != null && spec.format != OutputFormat.plain) {
        return _emitOutput(
          spec,
          spec.format == OutputFormat.json
              ? '${OutputFormatter.formatJson({'total': summary.totalCount, 'byState': summary.byState, 'bySeverity': summary.bySeverity, 'byProject': summary.byProject, 'missingTests': summary.missingTests, 'awaitingVerify': summary.awaitingVerify})}\n'
              : _renderRecords(
                  [
                    {
                      'group': 'total',
                      'name': 'issues',
                      'count': summary.totalCount,
                    },
                    for (final (group, counts) in [
                      ('state', summary.byState),
                      ('severity', summary.bySeverity),
                      ('project', summary.byProject),
                    ])
                      for (final MapEntry(:key, :value) in counts.entries)
                        {'group': group, 'name': key, 'count': value},
                    {
                      'group': 'attention',
                      'name': 'missing tests',
                      'count': summary.missingTests,
                    },
                    {
                      'group': 'attention',
                      'name': 'awaiting verify',
                      'count': summary.awaitingVerify,
                    },
                  ],
                  const ['group', 'name', 'count'],
                  spec.format,
                ),
          count: summary.totalCount,
          what: 'issue(s)',
          dryRun: args.dryRun,
        );
      }

      final msg = StringBuffer('Issue Tracking Summary\n')
        ..writeln('=' * 22)
        ..writeln()
        ..writeln('Total: ${summary.totalCount} issues')
        ..writeln();

      if (summary.byState.isNotEmpty) {
        msg.writeln('By State:');
        for (final entry in summary.byState.entries) {
          msg.writeln(
            '  ${entry.key.toUpperCase().padRight(14)} ${entry.value}',
          );
        }
        msg.writeln();
      }

      if (summary.bySeverity.isNotEmpty) {
        msg.writeln('By Severity:');
        for (final entry in summary.bySeverity.entries) {
          msg.writeln(
            '  ${entry.key.toUpperCase().padRight(14)} ${entry.value}',
          );
        }
        msg.writeln();
      }

      if (summary.byProject.isNotEmpty) {
        msg.writeln('By Project:');
        for (final entry in summary.byProject.entries) {
          msg.writeln('  ${entry.key.padRight(14)} ${entry.value}');
        }
        msg.writeln();
      }

      if (summary.missingTests > 0 || summary.awaitingVerify > 0) {
        msg.writeln('Attention:');
        if (summary.missingTests > 0) {
          msg.writeln('  Missing tests:       ${summary.missingTests}');
        }
        if (summary.awaitingVerify > 0) {
          msg.writeln('  Awaiting verify:     ${summary.awaitingVerify}');
        }
      }

      if (spec != null) {
        return _emitOutput(
          spec,
          '$msg',
          count: summary.totalCount,
          what: 'issue(s)',
          dryRun: args.dryRun,
        );
      }
      return ToolResult(
        success: true,
        processedCount: summary.totalCount,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: 'summary',
            message: msg.toString(),
          ),
        ],
      );
    } on Exception catch (e) {
      return ToolResult.failure('Failed to get summary: $e');
    }
  }
}

// =============================================================================
// Test Management Executors
// =============================================================================

/// [content] with the test ID [from] replaced by [to] on [lines] (1-based),
/// where it stands as a whole ID: `D4-PAR-1` is not part of `D4-PAR-15`.
String rewriteTestId(String content, List<int> lines, String from, String to) {
  final whole = RegExp(
    '(?<![A-Za-z0-9_-])${RegExp.escape(from)}(?![A-Za-z0-9_-])',
  );
  final split = content.split('\n');
  for (final line in lines) {
    if (line < 1 || line > split.length) continue;
    split[line - 1] = split[line - 1].replaceAll(whole, to);
  }
  return split.join('\n');
}

/// Executor for :promote command.
///
/// Promotes a regular test to an issue-linked test by inserting the issue
/// number into the test ID. The first positional arg is the current test ID,
/// --issue is the issue number.
class PromoteExecutor extends CommandExecutor {
  final TestScanner scanner;

  PromoteExecutor(this.scanner);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    if (args.positionalArgs.isEmpty) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'Missing required argument: test-id',
      );
    }
    final testId = args.positionalArgs.first;
    // The command line gives the option as text.
    final issueOption = args.optionsFor('promote')['issue'];
    final issueNumber = issueOption is int
        ? issueOption
        : int.tryParse('${issueOption ?? ''}');
    if (issueNumber == null) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'Missing required option: --issue',
      );
    }
    final dryRun = args.dryRun;

    // Search for the test ID in this project
    final allTests = scanner.scanProject(context.path);
    final match = allTests.where((m) => m.testId == testId).toList();

    if (match.isEmpty) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: 'Test $testId not found in project',
      );
    }

    // Build new ID: insert issue number after project ID
    // D4-PAR-15 → D4-42-PAR-15
    final m = match.first;
    final newId = '${m.projectId}-$issueNumber-${m.projectSpecific}';

    if (dryRun) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: 'Would rename $testId → $newId in ${_where(context, m)}',
      );
    }

    // Apply the rename on the lines that spell the ID (the test's name, or
    // its marker comment and the declaration below it), in any language.
    final file = File(m.filePath);
    file.writeAsStringSync(
      rewriteTestId(file.readAsStringSync(), m.lines, testId, newId),
    );

    return ItemResult.success(
      path: context.path,
      name: context.name,
      message: 'Promoted $testId → $newId in ${_where(context, m)}',
    );
  }
}

/// Executor for :validate command.
///
/// Checks test ID uniqueness within a project: no duplicate project-specific
/// IDs, no regular+promoted conflicts, and that all issue numbers in test IDs
/// reference existing issues in tom_issues.
///
/// With --fix option, automatically removes regular IDs when a promoted version
/// exists (e.g., removes D4-PAR-15 when D4-42-PAR-15 exists).
class ValidateExecutor extends CommandExecutor {
  final TestScanner scanner;
  final IssueService service;

  ValidateExecutor(this.scanner, this.service);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final allTests = scanner.scanProject(context.path);
    if (allTests.isEmpty) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: 'No tests found',
      );
    }

    final fix = args.optionsFor('validate')['fix'] == true;
    final dryRun = args.dryRun;
    final errors = <String>[];
    final warnings = <String>[];
    final fixed = <String>[];

    // Identify regular + promoted conflicts first (for Check 2)
    // These should not be reported as duplicates in Check 1 when --fix is used
    final regularIds = allTests.where((t) => !t.isIssueLinked).toList();
    final issueLinkedIds = allTests.where((t) => t.isIssueLinked).toSet();
    final conflictPairs = <String, (TestIdMatch, TestIdMatch)>{};

    for (final regular in regularIds) {
      for (final linked in issueLinkedIds) {
        if (regular.projectId == linked.projectId &&
            regular.projectSpecific == linked.projectSpecific) {
          final key = '${regular.projectId}-${regular.projectSpecific}';
          conflictPairs[key] = (regular, linked);
        }
      }
    }

    // Check 1: Duplicate project-specific IDs within a project
    // Skip pairs that are regular+promoted conflicts (handled in Check 2)
    final byProjectSpecific = <String, List<TestIdMatch>>{};
    for (final test in allTests) {
      final key = '${test.projectId}-${test.projectSpecific}';
      byProjectSpecific.putIfAbsent(key, () => []).add(test);
    }
    for (final entry in byProjectSpecific.entries) {
      if (entry.value.length > 1) {
        // Skip if this is a regular+promoted conflict pair (handled in Check 2)
        if (conflictPairs.containsKey(entry.key) && entry.value.length == 2) {
          continue;
        }
        final locations = entry.value
            .map((m) => _where(context, m))
            .join(' AND ');
        errors.add('Duplicate ${entry.key}: $locations');
      }
    }

    // Check 2: Regular + promoted conflict
    // If D4-PAR-15 and D4-42-PAR-15 both exist, that's a conflict
    // With --fix, remove the regular ID from source
    for (final pair in conflictPairs.values) {
      final (regular, linked) = pair;
      if (fix) {
        // Auto-fix: remove regular ID, keep promoted
        if (dryRun) {
          fixed.add(
            'Would remove ${regular.testId} (promoted ${linked.testId} '
            'exists) from ${_where(context, regular)}',
          );
        } else {
          final result = _removeTestId(regular);
          if (result != null) {
            fixed.add(
              'Removed ${regular.testId} from ${_where(context, regular)}',
            );
          } else {
            errors.add(
              'Failed to fix: ${regular.testId} at ${_where(context, regular)}',
            );
          }
        }
      } else {
        errors.add(
          'Conflict: regular ${regular.testId} AND promoted ${linked.testId}',
        );
      }
    }

    // Check 3: Invalid issue references
    // Collect unique issue numbers and verify they exist
    final issueNumbers = <int>{};
    for (final test in allTests) {
      if (test.issueNumber != null) {
        issueNumbers.add(test.issueNumber!);
      }
    }
    for (final num in issueNumbers) {
      try {
        await service.getIssue(num);
      } on Exception {
        warnings.add('Issue #$num not found in tom_issues');
      }
    }

    if (errors.isEmpty && warnings.isEmpty && fixed.isEmpty) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: '${allTests.length} tests validated — no issues',
      );
    }

    final parts = <String>[];
    if (fixed.isNotEmpty) {
      parts.add('${fixed.length} fix(es):\n${fixed.join('\n')}');
    }
    if (errors.isNotEmpty) {
      parts.add('${errors.length} error(s):\n${errors.join('\n')}');
    }
    if (warnings.isNotEmpty) {
      parts.add('${warnings.length} warning(s):\n${warnings.join('\n')}');
    }

    return ItemResult(
      path: context.path,
      name: context.name,
      success: errors.isEmpty,
      message: parts.join('\n'),
      // The run prints a failure's error, not its message.
      error: errors.isNotEmpty ? parts.join('\n') : null,
    );
  }

  /// Removes a test ID from its source file by commenting out the test.
  /// Returns the new content if successful, null on failure.
  String? _removeTestId(TestIdMatch match) {
    try {
      final file = File(match.filePath);
      if (!file.existsSync()) return null;

      final lines = file.readAsLinesSync();
      if (match.line < 1 || match.line > lines.length) return null;

      // Comment out the line containing the test ID
      final lineIndex = match.line - 1;
      final line = lines[lineIndex];

      // Check if this line contains the test definition
      if (!line.contains(match.testId)) return null;

      // Comment out the line with a note about why, in the test's language.
      lines[lineIndex] =
          '${match.commentPrefix} REMOVED by :validate --fix '
          '(promoted version exists): $line';

      final newContent = lines.join('\n');
      file.writeAsStringSync(newContent);
      return newContent;
    } catch (_) {
      return null;
    }
  }
}

/// Executor for :link command.
///
/// Explicitly links a test to an issue via a comment.
/// Issue number is the first positional arg. Options: --test-id (required),
/// --test-file, --note.
class LinkExecutor extends CommandExecutor {
  final IssueService service;

  LinkExecutor(this.service);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':link is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final issueNumber = _parseIssueNumber(args);
    if (issueNumber == null) {
      return const ToolResult.failure(
        'Missing required argument: issue number',
      );
    }
    final opts = args.optionsFor('link');
    final testId = opts['test-id'] as String?;
    if (testId == null) {
      return const ToolResult.failure('Missing required option: --test-id');
    }

    if (args.dryRun) {
      return ToolResult(
        success: true,
        processedCount: 0,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#$issueNumber',
            message:
                '[DRY RUN] Would link test $testId '
                'to issue #$issueNumber',
          ),
        ],
      );
    }

    try {
      await service.linkTest(
        issueNumber: issueNumber,
        testId: testId,
        testFile: opts['test-file'] as String?,
        note: opts['note'] as String?,
      );

      return ToolResult(
        success: true,
        processedCount: 1,
        itemResults: [
          ItemResult.success(
            path: 'tom_issues',
            name: '#$issueNumber',
            message: 'Linked test $testId to issue #$issueNumber',
          ),
        ],
      );
    } on Exception catch (e) {
      return ToolResult.failure('Failed to link test: $e');
    }
  }
}

// =============================================================================
// Workflow Integration Executors
// =============================================================================

/// Executor for :sync command.
///
/// Per project it reads the issue-linked tests and their latest baseline
/// status; after the traversal it reads each issue's state and writes the
/// Sync Report: the issues whose state the tests call for changing.
/// - an issue RESOLVED or CLOSED whose test now fails: a regression,
///   reopened (back to NEW);
/// - an issue NEW, ANALYZED or ASSIGNED with a full test: TESTING;
/// - an issue in TESTING whose tests all pass: VERIFYING.
/// With `--auto` (and without `-n`) the changes are applied.
class SyncExecutor extends CommandExecutor {
  final TestScanner scanner;
  final IssueService service;

  /// The linked tests the projects reported, by issue number.
  final _tests = <int, List<_LinkedTest>>{};

  SyncExecutor(this.scanner, this.service);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final tests = scanner
        .scanProject(context.path)
        .where((m) => m.isIssueLinked && !m.isStub)
        .toList();
    if (tests.isEmpty) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: 'No issue-linked tests found',
      );
    }

    final baselineContent = scanner.readLatestBaseline(context.path);
    final statuses = baselineContent == null
        ? const <String, String>{}
        : scanner.parseBaseline(baselineContent);
    var passing = 0, failing = 0, notRun = 0;
    for (final t in tests) {
      final status = baselineStatus(t, statuses);
      if (status == null) {
        notRun++;
      } else if (status.startsWith('OK')) {
        passing++;
      } else {
        failing++;
      }
      _tests
          .putIfAbsent(t.issueNumber!, () => [])
          .add(_LinkedTest(t.testId, status));
    }

    final counts = [
      if (passing > 0) '$passing passing',
      if (failing > 0) '$failing failing',
      if (notRun > 0) '$notRun not run',
    ];
    return ItemResult.success(
      path: context.path,
      name: context.name,
      message:
          '${tests.length} issue-linked test(s): ${counts.join(', ')}'
          '${baselineContent == null ? ' (no testkit baseline)' : ''}',
    );
  }

  @override
  Future<ItemResult?> afterTraversal(
    List<ItemResult> results,
    CliArgs args,
  ) async {
    if (_tests.isEmpty) return null;
    final apply = args.optionsFor('sync')['auto'] == true && !args.dryRun;
    final rows = <List<String>>[];
    final notChecked = <String>[];
    final failed = <String>[];
    var applied = 0;

    for (final number in _tests.keys.toList()..sort()) {
      final tests = _tests[number]!;
      final GitHubIssue issue;
      try {
        issue = await service.getIssue(number);
      } on Exception catch (e) {
        notChecked.add('#$number: $e');
        continue;
      }
      final current = issue.state == 'closed'
          ? 'closed'
          : issue.labels
                .map((l) => l.name)
                .firstWhere(_stateLabels.contains, orElse: () => 'new');
      final failingIds = [
        for (final t in tests)
          if (t.status != null && !t.status!.startsWith('OK')) t.testId,
      ];
      final allPass = tests.every((t) => t.status?.startsWith('OK') ?? false);

      final (String, String)? change = switch (current) {
        'resolved' || 'closed' when failingIds.isNotEmpty => (
          'new',
          'Regression: ${failingIds.join(', ')} '
              '${failingIds.length == 1 ? 'fails' : 'fail'}',
        ),
        'new' || 'analyzed' || 'assigned' => (
          'testing',
          'Full test ${tests.map((t) => t.testId).join(', ')} found',
        ),
        'testing' when allPass => (
          'verifying',
          'All ${tests.length} test(s) pass',
        ),
        _ => null,
      };
      if (change == null) continue;
      final (target, reason) = change;
      rows.add([
        '#$number',
        current.toUpperCase(),
        '→ ${target.toUpperCase()}',
        reason,
      ]);
      if (!apply) continue;
      try {
        if (target == 'new') {
          await service.reopenIssue(number, note: '$reason (:sync)');
        } else {
          await service.updateIssue(issueNumber: number, state: target);
        }
        applied++;
      } on Exception catch (e) {
        failed.add('#$number: $e');
      }
    }
    _tests.clear();

    final report = StringBuffer('Sync Report\n===========\n\n');
    if (rows.isEmpty) {
      report.writeln('No changes suggested.');
    } else {
      report
        ..write(
          _trimLines(
            OutputFormatter.formatTable(
              rows,
              headers: const ['Issue', 'Current', 'Suggested', 'Reason'],
            ),
          ),
        )
        ..writeln()
        ..writeln(
          apply
              ? 'Applied $applied change(s).'
              : args.optionsFor('sync')['auto'] == true
              ? 'Dry run: nothing applied.'
              : 'Run with --auto to apply changes.',
        );
    }
    if (notChecked.isNotEmpty) {
      report.writeln('Not checked (issue not read): ${notChecked.join('; ')}');
    }
    final text = report.toString().trimRight();
    return failed.isEmpty
        ? ItemResult.success(path: 'tom_issues', name: 'sync', message: text)
        : ItemResult(
            path: 'tom_issues',
            name: 'sync',
            success: false,
            message: text,
            error: 'Not applied: ${failed.join('; ')}',
          );
  }
}

/// [text] without the spaces the table formatter pads each line's last
/// column with.
String _trimLines(String text) =>
    text.split('\n').map((l) => l.trimRight()).join('\n');

/// The state labels of an issue, in lifecycle order.
const _stateLabels = [
  'new',
  'analyzed',
  'assigned',
  'testing',
  'verifying',
  'resolved',
];

/// A linked test as `:sync` saw it in its project: its ID and its latest
/// baseline status (null: not in the baseline).
class _LinkedTest {
  const _LinkedTest(this.testId, this.status);

  final String testId;
  final String? status;
}

/// Executor for :aggregate command.
///
/// Per project it reads the issue-linked tests and their results in every
/// run of the latest testkit baseline; after the traversal it merges them
/// into the consolidated baseline (Project, Test ID, Description, Issue, one
/// column per run, `MMDD_HHMM`), prints it (`--output`), and lists the
/// changes between each test's last two results: regressions (`OK → X`),
/// fixes (`X → OK`) and new failures (`-- → X`). With a tests clone
/// configured (`issuekit: tests_clone:`) it writes the consolidated baseline
/// to `<clone>/baselines/consolidated_<MMDD_HHMM>.csv` and the changes to
/// `<clone>/reports/regression_report.md`; nothing is committed.
class AggregateExecutor extends CommandExecutor {
  final TestScanner scanner;

  /// The local clone of the tests repository, or null.
  final String? testsClone;

  /// The time the written files are named by.
  final DateTime Function() now;

  final _rows = <_AggregateRow>[];

  AggregateExecutor(this.scanner, {this.testsClone, DateTime Function()? now})
    : now = now ?? DateTime.now;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final tests = scanner
        .scanProject(context.path)
        .where((m) => m.isIssueLinked && !m.isStub)
        .toList();
    if (tests.isEmpty) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: 'No issue-linked tests to aggregate',
      );
    }
    final baselineContent = scanner.readLatestBaseline(context.path);
    final history = baselineContent == null
        ? const BaselineHistory([], {})
        : scanner.parseBaselineHistory(baselineContent);
    for (final t in tests) {
      final results = history.resultsOf(t);
      _rows.add(
        _AggregateRow(
          projectId: t.projectId,
          testId: t.testId,
          description: t.name,
          issue: t.issueNumber!,
          results: {
            if (results != null)
              for (var r = 0; r < history.runs.length; r++)
                if (results[r].isNotEmpty) history.runs[r]: results[r],
          },
        ),
      );
    }
    return ItemResult.success(
      path: context.path,
      name: context.name,
      message:
          '${tests.length} issue-linked test(s)'
          '${baselineContent == null ? ' (no testkit baseline)' : ''}',
    );
  }

  @override
  Future<ItemResult?> afterTraversal(
    List<ItemResult> results,
    CliArgs args,
  ) async {
    if (_rows.isEmpty) return null;
    final rows = List.of(_rows);
    _rows.clear();
    final output = args.optionsFor('aggregate')['output'] as String?;
    final spec = OutputSpec.tryParse((output ?? 'plain').trim());
    if (spec == null) {
      return ItemResult.failure(
        path: 'aggregate',
        name: 'aggregate',
        error:
            'Unknown --output format "$output": csv, json, md or plain, '
            'optionally followed by :<file>',
      );
    }

    final runs = {for (final r in rows) ...r.results.keys}.toList()..sort();
    final headers = ['Project', 'Test ID', 'Description', 'Issue', ...runs];
    List<String> cells(_AggregateRow r) => [
      r.projectId,
      r.testId,
      r.description,
      '#${r.issue}',
      for (final run in runs) r.results[run] ?? '',
    ];
    final table = [for (final r in rows) cells(r)];
    final changes = _changes(rows, runs);

    final text = switch (spec.format) {
      OutputFormat.json =>
        '${OutputFormatter.formatJson([
          for (final r in rows) {'project': r.projectId, 'testId': r.testId, 'description': r.description, 'issue': r.issue, 'results': r.results},
        ])}\n',
      OutputFormat.csv => OutputFormatter.formatCsv(table, headers: headers),
      OutputFormat.md => OutputFormatter.formatMarkdownTable(
        table,
        headers: headers,
      ),
      _ => _trimLines(OutputFormatter.formatTable(table, headers: headers)),
    };

    final out = StringBuffer();
    final file = spec.filePath;
    if (file == null) {
      out.write(text);
    } else if (args.dryRun) {
      out.writeln('Would write ${spec.format.name} to $file');
    } else {
      File(file).writeAsStringSync(text);
      out.writeln('Wrote ${spec.format.name} to $file');
    }
    out.writeln(
      changes.isEmpty
          ? '\nNo changes between the last two runs.'
          : '\n${changes.join('\n')}',
    );

    final clone = testsClone;
    if (clone == null) {
      out.write(
        'No tests clone configured (issuekit: tests_clone: in '
        'buildkit_master.yaml): nothing written to the tests repository.',
      );
    } else {
      final t = now();
      String two(int v) => v.toString().padLeft(2, '0');
      final stamp =
          '${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}';
      final csvPath = p.join(clone, 'baselines', 'consolidated_$stamp.csv');
      final reportPath = p.join(clone, 'reports', 'regression_report.md');
      if (args.dryRun) {
        out.write('Would write $csvPath and $reportPath');
      } else {
        File(csvPath)
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(
            OutputFormatter.formatCsv(table, headers: headers),
          );
        File(reportPath)
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(
            '# Regression report $stamp\n\n'
            '${changes.isEmpty ? 'No changes between the last two runs.' : changes.map((c) => '- $c').join('\n')}\n',
          );
        out.write('Wrote $csvPath and $reportPath');
      }
    }
    return ItemResult.success(
      path: clone ?? 'aggregate',
      name: 'aggregate',
      message: out.toString().trimRight(),
    );
  }

  /// Each test's change between its last two results, as
  /// `Regression: <id> (#n) OK → X`, `Fix: ... X → OK` and
  /// `New failure: ... -- → X`.
  static List<String> _changes(List<_AggregateRow> rows, List<String> runs) {
    final out = <String>[];
    for (final r in rows) {
      final seen = [
        for (final run in runs)
          if (r.results[run] case final v? when v == 'OK' || v == 'X') v,
      ];
      if (seen.isEmpty) continue;
      final last = seen.last;
      final previous = seen.length > 1 ? seen[seen.length - 2] : null;
      final who = '${r.testId} (#${r.issue})';
      if (previous == 'OK' && last == 'X') {
        out.add('Regression: $who OK → X');
      } else if (previous == 'X' && last == 'OK') {
        out.add('Fix: $who X → OK');
      } else if (previous == null && last == 'X') {
        out.add('New failure: $who -- → X');
      }
    }
    return out;
  }
}

/// One linked test in the consolidated baseline.
class _AggregateRow {
  const _AggregateRow({
    required this.projectId,
    required this.testId,
    required this.description,
    required this.issue,
    required this.results,
  });

  final String projectId;
  final String testId;
  final String description;
  final int issue;

  /// Run (`MMDD_HHMM`) -> result (`OK`, `X`, `-`).
  final Map<String, String> results;
}

/// Executor for :export command.
///
/// Exports issues from tom_issues or tom_tests to formatted output.
/// Options: --output (required), --state, --severity, --project, --tags,
/// --all, --repo.
class ExportExecutor extends CommandExecutor {
  final IssueService service;

  /// Resolves `--project` to a project id; null takes the value as given.
  final ProjectIdResolver? projects;

  ExportExecutor(this.service, {this.projects});

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':export is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final Map<String, dynamic> opts;
    try {
      opts = await _resolveProject(
        _optionsWithProject(args, 'export'),
        projects,
      );
    } on ProjectIdException catch (e) {
      return ToolResult.failure(e.message);
    }
    final output = opts['output'] as String?;
    if (output == null || output.trim().isEmpty) {
      return const ToolResult.failure(
        'Missing required option: --output=<format> or '
        '--output=<format>:<file> (csv, json, md, plain)',
      );
    }
    final spec = OutputSpec.tryParse(output.trim());
    if (spec == null) {
      return ToolResult.failure(
        'Unknown --output format "$output": csv, json, md or plain, '
        'optionally followed by :<file>',
      );
    }

    final List<GitHubIssue> issues;
    try {
      issues = await service.exportIssues(
        repo: opts['repo'] as String? ?? 'issues',
        state: opts['state'] as String?,
        severity: opts['severity'] as String?,
        project: opts['project'] as String?,
        tags: opts.containsKey('tags')
            ? _splitTags(opts['tags'] as String?)
            : null,
        includeAll: opts['all'] == true,
      );
    } on Exception catch (e) {
      return ToolResult.failure('Failed to export: $e');
    }

    final format = spec.format.name;
    final file = spec.filePath;
    final where = file ?? 'stdout';
    if (args.dryRun) {
      return _exported(
        '[DRY RUN] Would export ${issues.length} issue(s) as $format to $where',
        issues.length,
      );
    }

    final text = _formatExport(issues, spec.format);
    if (file == null) {
      // The export itself is the output: no message beside it.
      print(text.trimRight());
      return ToolResult(success: true, processedCount: issues.length);
    }
    File(file).writeAsStringSync(text);
    return _exported(
      'Exported ${issues.length} issue(s) as $format to $file',
      issues.length,
    );
  }

  ToolResult _exported(String message, int count) => ToolResult(
    success: true,
    processedCount: count,
    itemResults: [
      ItemResult.success(path: 'export', name: 'export', message: message),
    ],
  );

  static const _columns = [
    'number',
    'title',
    'state',
    'labels',
    'assignee',
    'created',
    'updated',
    'url',
  ];

  /// [issues] in [format]: one record per issue with [_columns]; labels are
  /// a list in JSON and `;`-joined in the table formats.
  static String _formatExport(List<GitHubIssue> issues, OutputFormat format) =>
      _renderRecords(
        [
          for (final i in issues)
            {
              'number': i.number,
              'title': i.title,
              'state': i.state,
              'labels': [for (final l in i.labels) l.name],
              'assignee': i.assignee?.login,
              'created': i.createdAt.toUtc().toIso8601String(),
              'updated': i.updatedAt.toUtc().toIso8601String(),
              'url': i.htmlUrl,
            },
        ],
        _columns,
        format,
      );
}

/// Executor for :import command.
///
/// Imports issues from a parsed data structure.
/// File path is the first positional arg. Options: --dry-run, --repo.
class ImportExecutor extends CommandExecutor {
  final IssueService service;

  ImportExecutor(this.service);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':import is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    if (args.positionalArgs.isEmpty) {
      return const ToolResult.failure('Missing required argument: file path');
    }
    final filePath = args.positionalArgs.first;
    final opts = args.optionsFor('import');
    final dryRun = args.dryRun || opts['dry-run'] == true;

    try {
      final repo = opts['repo'] as String? ?? 'issues';

      if (dryRun) {
        return ToolResult(
          success: true,
          processedCount: 0,
          itemResults: [
            ItemResult.success(
              path: 'import',
              name: filePath,
              message: 'Dry-run: would import from $filePath',
            ),
          ],
        );
      }

      // Read and parse the file
      final file = File(filePath);
      if (!file.existsSync()) {
        return ToolResult.failure('File not found: $filePath');
      }

      final content = file.readAsStringSync();
      final entries = _parseImportFile(content);

      final created = await service.importIssues(entries: entries, repo: repo);

      final items = created.map((issue) {
        return ItemResult.success(
          path: 'import',
          name: '#${issue.number}',
          message: 'Imported: #${issue.number} ${issue.title}',
        );
      }).toList();

      return ToolResult(
        success: true,
        processedCount: created.length,
        itemResults: items.isEmpty
            ? [
                ItemResult.success(
                  path: 'import',
                  name: filePath,
                  message: 'Imported ${created.length} entries from $filePath',
                ),
              ]
            : items,
      );
    } on IssueServiceException catch (e) {
      return ToolResult.failure(e.message);
    } on Exception catch (e) {
      return ToolResult.failure('Failed to import: $e');
    }
  }
}

/// Executor for :init command.
///
/// Initializes GitHub repositories with standard labels.
/// Options: --repo (issues|tests|both), --force.
class InitExecutor extends CommandExecutor {
  final IssueService service;

  InitExecutor(this.service);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':init is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final opts = args.optionsFor('init');
    final repo = opts['repo'] as String? ?? 'both';
    final force = opts['force'] == true;

    if (args.dryRun) {
      return ToolResult(
        success: true,
        processedCount: 0,
        itemResults: [
          ItemResult.success(
            path: 'init',
            name: 'labels',
            message:
                '[DRY RUN] Would initialize labels '
                'for repo: $repo${force ? ' (force)' : ''}',
          ),
        ],
      );
    }

    try {
      final result = await service.initLabels(repo: repo, force: force);

      return ToolResult(
        success: true,
        processedCount: result.totalCreated,
        itemResults: [
          ItemResult.success(
            path: 'init',
            name: 'labels',
            message:
                'Created ${result.issuesLabelsCreated} issue labels '
                'and ${result.testsLabelsCreated} test labels',
          ),
        ],
      );
    } on Exception catch (e) {
      return ToolResult.failure('Failed to initialize: $e');
    }
  }
}

/// Executor for :snapshot command.
///
/// Creates a snapshot of all issues and/or tests.
/// Options: --issues-only, --tests-only, --output.
class SnapshotExecutor extends CommandExecutor {
  final IssueService service;

  /// The local clone of the tests repository; the snapshots go to its
  /// `snapshots/` unless `--output` names a folder.
  final String? testsClone;

  /// The time the files are named and stamped with.
  final DateTime Function() now;

  SnapshotExecutor(this.service, {this.testsClone, DateTime Function()? now})
    : now = now ?? DateTime.now;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':snapshot is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final opts = args.optionsFor('snapshot');
    final issuesOnly = opts['issues-only'] == true;
    final testsOnly = opts['tests-only'] == true;
    final output = opts['output'] as String?;
    final folder = output != null && output.isNotEmpty
        ? output
        : testsClone == null
        ? null
        : p.join(testsClone!, 'snapshots');

    if (args.dryRun) {
      final scope = issuesOnly
          ? 'issues only'
          : testsOnly
          ? 'tests only'
          : 'issues and tests';
      return ToolResult(
        success: true,
        processedCount: 0,
        itemResults: [
          ItemResult.success(
            path: 'snapshot',
            name: 'snapshot',
            message:
                '[DRY RUN] Would create snapshot of $scope'
                '${folder == null ? ' (nothing to write it to)' : ' in $folder'}',
          ),
        ],
      );
    }

    try {
      final snapshot = await service.createSnapshot(
        issuesOnly: issuesOnly,
        testsOnly: testsOnly,
      );

      final issueCount = snapshot.issues?.length ?? 0;
      final testCount = snapshot.tests?.length ?? 0;
      final message = StringBuffer(
        'Snapshot created: $issueCount issues, $testCount tests',
      );

      if (folder == null) {
        message.write(
          '\nNo tests clone configured (issuekit: tests_clone: in '
          'buildkit_master.yaml) and no --output: nothing written.',
        );
      } else {
        final at = now().toUtc();
        final day =
            '${at.year}${at.month.toString().padLeft(2, '0')}'
            '${at.day.toString().padLeft(2, '0')}';
        for (final (kind, source, items) in [
          ('issues', service.issuesRepo, snapshot.issues),
          ('tests', service.testsRepo, snapshot.tests),
        ]) {
          if (items == null) continue;
          final file = File(p.join(folder, kind, 'snapshot_$day.json'))
            ..parent.createSync(recursive: true)
            ..writeAsStringSync(
              '${const JsonEncoder.withIndent('  ').convert({
                'exported_at': at.toIso8601String(),
                'source': source,
                'issues': [for (final i in items) _snapshotRecord(i)],
              })}\n',
            );
          message.write('\nWrote ${file.path}');
        }
      }

      return ToolResult(
        success: true,
        processedCount: issueCount + testCount,
        itemResults: [
          ItemResult.success(
            path: 'snapshot',
            name: 'snapshot',
            message: message.toString(),
          ),
        ],
      );
    } on Exception catch (e) {
      return ToolResult.failure('Failed to create snapshot: $e');
    }
  }

  /// An issue as a snapshot keeps it: what `:import` recreates it from
  /// (title, body, labels), with its number, state and dates.
  static Map<String, Object?> _snapshotRecord(GitHubIssue i) => {
    'number': i.number,
    'title': i.title,
    'state': i.state,
    'labels': [for (final l in i.labels) l.name],
    'body': i.body,
    'created_at': i.createdAt.toUtc().toIso8601String(),
    'updated_at': i.updatedAt.toUtc().toIso8601String(),
  };
}

/// Starts `testkit` with [args] in [workingDirectory] and returns its exit
/// code; its output goes to the terminal.
typedef TestkitRunner =
    Future<int> Function(List<String> args, String workingDirectory);

Future<int> _runTestkit(List<String> args, String workingDirectory) async {
  final process = await Process.start(
    'testkit',
    args,
    workingDirectory: workingDirectory,
    mode: ProcessStartMode.inheritStdio,
    runInShell: Platform.isWindows,
  );
  return process.exitCode;
}

/// Executor for :run-tests command.
///
/// By default runs the tests locally, as a person starts them:
/// `testkit :test` over the workspace (`testkit -R <workspace-root> :test`).
/// With
/// `--github` it dispatches the test workflow (`--workflow`, default
/// `nightly_tests.yml`, on `--ref`, default `main`) on the tests repository
/// via GitHub Actions, refused with a clear message when Actions is off
/// there; `--wait` waits for the run and reports its conclusion.
class RunTestsExecutor extends CommandExecutor {
  final IssueService service;
  final TestkitRunner _runTestkitWith;
  final String? _workspaceRoot;

  RunTestsExecutor(
    this.service, {
    TestkitRunner? runTestkit,
    String? workspaceRoot,
  }) : _runTestkitWith = runTestkit ?? _runTestkit,
       _workspaceRoot = workspaceRoot;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':run-tests is a non-traversal command',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final options = args.optionsFor('run-tests');
    final github = options['github'] == true;
    if (!github) {
      final githubOnly = [
        if (options['wait'] == true) '--wait',
        if (options['workflow'] != null) '--workflow',
        if (options['ref'] != null) '--ref',
      ];
      if (githubOnly.isNotEmpty) {
        return ToolResult.failure(
          '${githubOnly.join(', ')} apply to --github (the workflow run); '
          'without it :run-tests runs testkit :test locally',
        );
      }
      return _runLocally(args.dryRun);
    }
    return _dispatch(
      workflow: options['workflow'] as String? ?? 'nightly_tests.yml',
      ref: options['ref'] as String? ?? 'main',
      wait: options['wait'] == true,
      dryRun: args.dryRun,
    );
  }

  Future<ToolResult> _runLocally(bool dryRun) async {
    final root =
        _workspaceRoot ??
        findWorkspaceRootOrNull(Directory.current.path) ??
        Directory.current.path;
    final testkitArgs = ['-R', root, ':test'];
    final command = 'testkit ${testkitArgs.join(' ')}';
    if (dryRun) return _done('[DRY RUN] Would run $command', 0);
    print('Running $command');
    final int exitCode;
    try {
      exitCode = await _runTestkitWith(testkitArgs, root);
    } on ProcessException catch (e) {
      return ToolResult.failure(
        'testkit could not be started (${e.message}); it is looked up on '
        'PATH only, where the binaries layer\'s folder '
        '(\$TOM_BINARY_PATH/<platform>) normally is',
      );
    }
    if (exitCode != 0) {
      return ToolResult.failure('testkit :test failed (exit $exitCode)');
    }
    return _done('testkit :test passed', 1);
  }

  Future<ToolResult> _dispatch({
    required String workflow,
    required String ref,
    required bool wait,
    required bool dryRun,
  }) async {
    final target = '$workflow ($ref) on ${service.testsRepo}';
    if (dryRun) {
      return _done(
        '[DRY RUN] Would dispatch $target${wait ? ' and wait for it' : ''}',
        0,
      );
    }
    try {
      final run = await service.triggerTestWorkflow(
        workflow: workflow,
        ref: ref,
        wait: wait,
      );
      if (run == null) return _done('Test workflow $target dispatched', 1);
      final where = run.htmlUrl == null ? '' : ': ${run.htmlUrl}';
      if (run.conclusion != 'success') {
        return ToolResult.failure(
          'Test workflow $target finished with ${run.conclusion}$where',
        );
      }
      return _done(
        'Test workflow $target dispatched; run ${run.id} finished with '
        'success$where',
        1,
      );
    } on ActionsDisabledException catch (e) {
      return ToolResult.failure('$e');
    } on Exception catch (e) {
      return ToolResult.failure('Failed to trigger test workflow: $e');
    }
  }

  ToolResult _done(String message, int processed) => ToolResult(
    success: true,
    processedCount: processed,
    itemResults: [
      ItemResult.success(path: 'run-tests', name: 'tests', message: message),
    ],
  );
}

// =============================================================================
// Executor Factory
// =============================================================================

/// Create all issuekit command executors, each in a
/// [ResultPrintingExecutor].
///
/// Requires an [IssueService] for commands that interact with the GitHub API.
///
/// [testsClone] is the local clone of the tests repository `:aggregate`
/// writes the consolidated baseline into (`issuekit: tests_clone:`);
/// [projects] resolves the `--project` of `:new`, `:edit`, `:analyze`,
/// `:assign`, `:list` and `:export` to a project id.
Map<String, CommandExecutor> createIssuekitExecutors({
  required IssueService service,
  TestScanner? scanner,
  String? testsClone,
  ProjectIdResolver? projects,
}) {
  final testScanner = scanner ?? TestScanner();
  return {
    for (final MapEntry(:key, :value) in _executors(
      service,
      testScanner,
      testsClone,
      projects,
    ).entries)
      key: ResultPrintingExecutor(
        value,
        whenEmpty: const {
          'list': 'No issues match.',
          'search': 'No issues match.',
        }[key],
      ),
  };
}

/// An issuekit executor that prints what its command reports.
///
/// The commands that visit no projects (`:list`, `:show`, `:init`, ...)
/// report through the messages of the [ToolResult] they return, and the
/// shared run summary prints only skips, failures and a footer. This prints
/// the message of every successful, not skipped result, in order, and
/// [whenEmpty] when a successful command reports nothing, and `Error:` with
/// the message of a failure that has no items; the result itself is returned
/// unchanged.
class ResultPrintingExecutor extends CommandExecutor {
  ResultPrintingExecutor(this.inner, {this.whenEmpty});

  /// The command's executor.
  final CommandExecutor inner;

  /// Printed when the command succeeds without a result (an empty `:list`),
  /// so the run does not end in silence.
  final String? whenEmpty;

  @override
  bool get handlesListMode => inner.handlesListMode;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) =>
      inner.execute(context, args);

  /// The run summary lists failures only, so a successful closing result
  /// (`:verify`'s move to VERIFYING) is printed here.
  @override
  Future<ItemResult?> afterTraversal(
    List<ItemResult> results,
    CliArgs args,
  ) async {
    final result = await inner.afterTraversal(results, args);
    final message = result?.message;
    if (result != null &&
        result.success &&
        !result.skipped &&
        message != null &&
        message.isNotEmpty) {
      print(message);
    }
    return result;
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final result = await inner.executeWithoutTraversal(args);
    if (result.success && result.itemResults.isEmpty && whenEmpty != null) {
      print(whenEmpty);
    }
    // The run summary lists items only: a failure that has none would end
    // the run in silence with exit 1.
    final error = result.errorMessage;
    if (!result.success && result.itemResults.isEmpty && error != null) {
      print('Error: $error');
    }
    for (final item in result.itemResults) {
      final message = item.message;
      if (item.success &&
          !item.skipped &&
          message != null &&
          message.isNotEmpty) {
        print(message);
      }
    }
    return result;
  }
}

Map<String, CommandExecutor> _executors(
  IssueService service,
  TestScanner testScanner,
  String? testsClone,
  ProjectIdResolver? projects,
) {
  return {
    // Issue Management (wired to IssueService)
    'new': NewIssueExecutor(service, projects: projects),
    'edit': EditIssueExecutor(service, projects: projects),
    'analyze': AnalyzeExecutor(service, projects: projects),
    'assign': AssignExecutor(service, projects: projects),
    'testing': TestingExecutor(testScanner, service),
    'verify': VerifyExecutor(testScanner, service),
    'resolve': ResolveExecutor(service),
    'close': CloseExecutor(service),
    'reopen': ReopenExecutor(service),
    // Discovery and Querying (wired to IssueService)
    'list': ListExecutor(service, projects: projects),
    'show': ShowExecutor(service, testScanner),
    'search': SearchExecutor(service),
    'scan': ScanExecutor(testScanner, service: service),
    'summary': SummaryExecutor(service),
    // Test Management
    'promote': PromoteExecutor(testScanner),
    'validate': ValidateExecutor(testScanner, service),
    'link': LinkExecutor(service),
    // Workflow Integration
    'sync': SyncExecutor(testScanner, service),
    'aggregate': AggregateExecutor(testScanner, testsClone: testsClone),
    'export': ExportExecutor(service, projects: projects),
    'import': ImportExecutor(service),
    'init': InitExecutor(service),
    'snapshot': SnapshotExecutor(service, testsClone: testsClone),
    'run-tests': RunTestsExecutor(service),
  };
}
