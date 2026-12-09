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
import 'package:yaml/yaml.dart';
import 'package:tom_github_api/tom_github_api.dart'
    show GitHubException, GitHubIssue;

import '../config/issuekit_config.dart'
    show IssueKitConfig, writeMigratedMarker;
import '../quests/issue_flow.dart';
import '../quests/issue_intake.dart';
import '../quests/issue_migration.dart';
import '../quests/issue_ids.dart' show parseIssueId;
import '../quests/quest_issue_service.dart';
import '../quests/quest_records.dart';
import '../quests/report_desk.dart';
import '../services/issue_service.dart';
import '../services/project_ids.dart';
import '../services/test_scanner.dart';
import '../util/output_formatter.dart' show OutputFormatter;

part 'quest_issue_executors.dart';

// =============================================================================
// Helper Functions
// =============================================================================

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

// =============================================================================
// Discovery and Querying Executors
// =============================================================================

/// Executor for :scan command (build_tom `issues_in_quests.md` § 6.3).
///
/// Scans each project's test sources for issue-linked test IDs, optionally
/// those of one issue (the first positional argument) or of the issues in one
/// flow status (`--state`). After the traversal:
/// - `--update` writes each issue's test entries: per scanned project with a
///   `project_id`, its entry's `ids` and `scanned`; a project whose tests name
///   an issue without an entry for it gets one;
/// - `--missing-tests` lists the test entries of the scanned projects
///   without a full test (a stub or nothing);
/// - `--output` writes the tests of every project as one table.
class ScanExecutor extends CommandExecutor {
  final TestScanner scanner;

  /// The workspace's issues.
  final QuestIssuesFor issues;

  /// The time `scanned` records.
  final DateTime Function() now;

  /// Per scanned project id, its issue-linked tests.
  final _byProject = <String, List<TestIdMatch>>{};

  /// The scanned folders without a `project_id`.
  final _withoutId = <String>[];

  /// The tests the projects reported, for `--output`.
  final _rows = <Map<String, Object?>>[];

  ScanExecutor(this.scanner, this.issues, {DateTime Function()? now})
    : now = now ?? DateTime.now;

  QuestIssueService? _service;
  final _statusOf = <String, String?>{};

  /// The flow status of the issue [id], or null when it does not resolve.
  String? _status(CliArgs args, String id) => _statusOf.putIfAbsent(id, () {
    final r = (_service ??= issues(args)).resolve(id);
    return r.issue?.status;
  });

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final issueId = args.positionalArgs.isEmpty
        ? null
        : args.positionalArgs.first;
    final opts = args.optionsFor('scan');
    final state = opts['state'] as String?;
    final (:spec, :error) = _outputSpec(opts['output'] as String?);
    if (error != null) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: error,
      );
    }

    final linked = scanner
        .scanProject(context.path)
        .where((m) => m.isIssueLinked)
        .toList();
    final projectId = _projectIdIn(context.path);
    if (projectId == null) {
      if (linked.isNotEmpty) _withoutId.add(context.name);
    } else {
      _byProject[projectId] = linked;
    }

    var matches = linked;
    if (issueId != null) {
      matches = matches.where((m) => m.issueId == issueId).toList();
    }
    if (state != null) {
      try {
        matches = matches
            .where((m) => _status(args, m.issueId!) == state)
            .toList();
      } on QuestIssueException catch (e) {
        return ItemResult.failure(
          path: context.path,
          name: context.name,
          error: e.message,
        );
      }
    }

    if (spec != null) {
      for (final m in matches) {
        _rows.add({
          'project': projectId ?? context.name,
          'testId': m.testId,
          'issue': m.issueId,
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
        message: issueId != null
            ? 'No tests for issue $issueId'
            : state != null
            ? 'No tests of issues in state $state'
            : 'No issue-linked tests found',
      );
    }

    final lines = matches
        .map((m) {
          final file = m.filePath.replaceFirst('${context.path}/', '');
          return '${m.testId.padRight(20)} $file:${m.line}'
              '${m.isStub ? ' (stub)' : ''}';
        })
        .join('\n');

    return ItemResult.success(
      path: context.path,
      name: context.name,
      message: 'Found ${matches.length} test(s):\n$lines',
    );
  }

  @override
  Future<ItemResult?> afterTraversal(
    List<ItemResult> results,
    CliArgs args,
  ) async {
    final opts = args.optionsFor('scan');
    final byProject = Map.of(_byProject);
    final withoutId = List.of(_withoutId);
    final rows = List.of(_rows);
    _byProject.clear();
    _withoutId.clear();
    _rows.clear();
    final parts = <String>[];
    var success = true;
    try {
      if (opts['update'] == true) {
        parts.add(await _update(args, byProject, withoutId));
      }
      if (opts['missing-tests'] == true) {
        parts.add(_missing(args, byProject));
      }
    } on QuestIssueException catch (e) {
      parts.add(e.message);
      success = false;
    }
    final (:spec, error: _) = _outputSpec(opts['output'] as String?);
    if (spec != null) parts.add(_written(spec, rows, args.dryRun));
    if (parts.isEmpty) return null;
    final text = parts.join('\n\n');
    return success
        ? ItemResult.success(path: 'scan', name: 'scan', message: text)
        : ItemResult(
            path: 'scan',
            name: 'scan',
            success: false,
            message: text,
            error: text,
          );
  }

  /// `--update`: the entries of every issue a scanned project's tests name
  /// or that has an entry for a scanned project.
  Future<String> _update(
    CliArgs args,
    Map<String, List<TestIdMatch>> byProject,
    List<String> withoutId,
  ) async {
    final service = _service ??= issues(args);
    final idsOf = <String, Map<String, List<String>>>{};
    for (final MapEntry(key: project, value: tests) in byProject.entries) {
      for (final t in tests) {
        ((idsOf[t.issueId!] ??= {})[project] ??= []).add(t.testId);
      }
    }
    for (final issue in service.issues(includeArchived: true)) {
      for (final t in issue.issue.tests) {
        final project = t['project'];
        if (project is String && byProject.containsKey(project)) {
          (idsOf[issue.id] ??= {})[project] ??= [];
        }
      }
    }
    final at = now();
    final written = <String>[];
    final unresolved = <String>[];
    for (final id in idsOf.keys.toList()..sort()) {
      final r = service.resolve(id);
      if (r.issue == null) {
        unresolved.add(
          r.retiredQuest != null
              ? '$id (retired quest ${r.retiredQuest})'
              : '$id (${r.error})',
        );
        continue;
      }
      final projects = idsOf[id]!;
      final summary = [
        for (final MapEntry(key: project, value: ids) in projects.entries)
          '$project: ${ids.isEmpty ? '-' : (ids.toSet().toList()..sort()).join(', ')}',
      ].join('; ');
      if (!args.dryRun) {
        await service.recordScan(id, {
          for (final MapEntry(key: project, value: ids) in projects.entries)
            project: ids.toSet().toList(),
        }, at);
      }
      written.add('  $id — $summary');
    }
    final b = StringBuffer(
      '${args.dryRun ? 'Would update' : 'Updated'} the test entries of '
      '${written.length} issue(s)',
    );
    if (written.isNotEmpty) b.write(':\n${written.join('\n')}');
    if (unresolved.isNotEmpty) {
      b.write('\nNot written (no such issue): ${unresolved.join(', ')}');
    }
    if (withoutId.isNotEmpty) {
      b.write(
        '\nNot recorded (no project_id in buildkit.yaml): '
        '${withoutId.join(', ')}',
      );
    }
    return b.toString();
  }

  /// `--missing-tests`: the live issues' entries for scanned projects
  /// without a full test.
  String _missing(CliArgs args, Map<String, List<TestIdMatch>> byProject) {
    final service = _service ??= issues(args);
    final rows = <String>[];
    for (final issue in service.issues()) {
      for (final t in issue.issue.tests) {
        final project = t['project'];
        if (project is! String || !byProject.containsKey(project)) continue;
        final tests = byProject[project]!.where((m) => m.issueId == issue.id);
        if (tests.any((m) => !m.isStub)) continue;
        rows.add(
          '  ${issue.id} $project: '
          '${tests.isEmpty ? 'no test' : 'stub only'} (${issue.status})',
        );
      }
    }
    rows.sort();
    return rows.isEmpty
        ? 'Missing tests: none'
        : 'Missing tests (${rows.length}):\n${rows.join('\n')}';
  }

  /// `--output`: the tests of every project as one table, as text or
  /// written to the file the spec names.
  static String _written(
    OutputSpec spec,
    List<Map<String, Object?>> rows,
    bool dryRun,
  ) {
    final text = _renderRecords(rows, const [
      'project',
      'testId',
      'issue',
      'file',
      'line',
    ], spec.format);
    final file = spec.filePath;
    if (file == null) return text.trimRight();
    if (!dryRun) File(file).writeAsStringSync(text);
    return '${dryRun ? 'Would write' : 'Wrote'} ${rows.length} test(s) '
        'as ${spec.format.name} to $file';
  }
}

/// The `project_id` of the project in [folder] (its `buildkit.yaml`), or
/// null.
String? _projectIdIn(String folder) {
  final file = File(p.join(folder, 'buildkit.yaml'));
  if (!file.existsSync()) return null;
  try {
    final doc = loadYaml(file.readAsStringSync());
    return doc is Map ? doc['project_id']?.toString() : null;
  } on YamlException {
    return null;
  }
}

// =============================================================================
// Test Management Executors
// =============================================================================

/// Executor for :promote command (build_tom `issues_in_quests.md` § 6.1).
///
/// Promotes a regular test (`D4SRC-PAR-15`, the first positional argument)
/// to a test of the issue `--issue` (`TC-alfkqd-PAR-15`): its module part is
/// `--as`, else the regular ID's project-specific part. The module part is
/// unique within the issue, across its projects: a part the issue already
/// has (in the project's sources, or in another project's test entry) is
/// refused. The new ID is added to the issue's entry for the project.
class PromoteExecutor extends CommandExecutor {
  final TestScanner scanner;

  /// The workspace's issues.
  final QuestIssuesFor issues;

  PromoteExecutor(this.scanner, this.issues);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    ItemResult fail(String error) => ItemResult.failure(
      path: context.path,
      name: context.name,
      error: error,
    );
    if (args.positionalArgs.isEmpty) {
      return fail('Missing required argument: test-id');
    }
    final testId = args.positionalArgs.first;
    final opts = args.optionsFor('promote');
    final issueId = opts['issue']?.toString();
    if (issueId == null || issueId.isEmpty) {
      return fail('Missing required option: --issue');
    }

    final allTests = scanner.scanProject(context.path);
    final m = allTests.where((t) => t.testId == testId).firstOrNull;
    if (m == null) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: 'Test $testId not found in project',
      );
    }
    if (m.isIssueLinked) {
      return fail('$testId is already a test of issue ${m.issueId}');
    }
    final part = opts['as']?.toString() ?? m.part;
    if (!isTestIdPart(part)) {
      return fail(
        '"$part" is no module part: upper-case letters and digits in '
        'segments joined by -, starting with a letter or a digit',
      );
    }

    final QuestIssue issue;
    final QuestIssueService service;
    try {
      service = issues(args);
      issue = service.get(issueId);
    } on QuestIssueException catch (e) {
      return fail(e.message);
    }
    final newId = '${issue.id}-$part';
    final projectId = _projectIdIn(context.path);
    final holder = _holderOf(newId, issue, allTests, projectId, context.name);
    if (holder != null) {
      return fail(
        '${issue.id} already has the module part $part (in $holder): give '
        'another with --as',
      );
    }

    if (args.dryRun) {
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
    if (projectId != null) {
      await service.addTestId(issue.id, projectId, newId);
    }

    return ItemResult.success(
      path: context.path,
      name: context.name,
      message:
          'Promoted $testId → $newId in ${_where(context, m)}'
          '${projectId == null ? ' (no project_id: not recorded in the issue)' : ''}',
    );
  }

  /// Where the issue already has [newId]: this project's sources, or another
  /// project's test entry; null when nowhere.
  static String? _holderOf(
    String newId,
    QuestIssue issue,
    List<TestIdMatch> here,
    String? projectId,
    String projectName,
  ) {
    if (here.any((t) => t.testId == newId)) return projectId ?? projectName;
    for (final t in issue.issue.tests) {
      if (t['project'] == projectId) continue;
      final ids = (t['ids'] as List?)?.cast<String>() ?? const [];
      if (ids.contains(newId)) return '${t['project']}';
    }
    return null;
  }
}

/// Executor for :validate command.
///
/// Per project it checks the test IDs: no ID twice, no regular test beside
/// the test it was promoted to (`D4SRC-PAR-15` and `TC-alfkqd-PAR-15`). After
/// the traversal it checks the issues (build_tom `issues_in_quests.md` § 10):
/// the issue files, ids, quest keys and incoming repositories, and that every
/// issue-linked test ID resolves (an archived issue's and a retired quest's
/// do) and its module part is the issue's in one project only.
///
/// With --fix option, automatically removes regular IDs when a promoted version
/// exists (e.g., removes D4SRC-PAR-15 when TC-alfkqd-PAR-15 exists).
class ValidateExecutor extends CommandExecutor {
  final TestScanner scanner;

  /// The workspace's issues, checked once after the traversal.
  final QuestIssuesFor issues;

  /// The `project_id`s of the projects the traversal visited, for the check
  /// that no quest key is a project id.
  final _projectIds = <String>{};

  /// The issue-linked tests of the visited projects, with their project.
  final _linked = <(String, TestIdMatch)>[];

  /// The quests' incoming repositories, checked for double claims.
  final IntakeFor intake;

  /// Lists the unowned repositories with open reports; null without a
  /// GitHub token (the listing is then left out).
  final ReportDeskFor? reports;

  ValidateExecutor(
    this.scanner,
    this.issues, {
    this.intake = workspaceIntake,
    this.reports,
  });

  /// The issue files, ids and keys of the workspace's quests (build_tom
  /// `issues_in_quests.md` § 10): one result, failing on any finding.
  @override
  Future<ItemResult?> afterTraversal(
    List<ItemResult> results,
    CliArgs args,
  ) async {
    final List<IssueFinding> findings;
    final notes = <String>[];
    try {
      final service = issues(args);
      findings = service.validate(projectIds: _projectIds)
        ..addAll(_testFindings(service));
      final intakeRepos = await intake(args, service);
      for (final MapEntry(key: repo, value: quests)
          in intakeRepos.claims.entries) {
        if (quests.length > 1) {
          findings.add(
            IssueFinding(
              'intake-claimed-twice',
              repo,
              'an incoming repository of ${quests.join(' and ')}: a '
                  'repository is taken in by one quest at most',
            ),
          );
        }
      }
      final r = reports;
      if (r == null) {
        notes.add(
          'Unowned repositories with open reports: not listed (no GitHub '
          'token)',
        );
      } else {
        final desk = await r(args, service);
        final unowned = await desk.unowned();
        for (final MapEntry(key: repo, value: n) in unowned.entries) {
          notes.add('Unowned: $repo has $n open report(s) no quest takes in');
        }
        if (desk.unreadable.isNotEmpty) {
          notes.add('Not readable (skipped): ${desk.unreadable.join(', ')}');
        }
      }
    } on QuestIssueException catch (e) {
      return ItemResult.failure(path: '_ai', name: 'issues', error: e.message);
    } on FlowFacetException catch (e) {
      return ItemResult.failure(
        path: '_ai',
        name: 'issues',
        error: 'The issue flow facet: ${e.message}',
      );
    } on GitHubException catch (e) {
      return ItemResult.failure(
        path: '_ai',
        name: 'issues',
        error: 'GitHub: $e',
      );
    }
    final extra = notes.isEmpty ? '' : '\n${notes.join('\n')}';
    if (findings.isEmpty) {
      return ItemResult.success(
        path: '_ai',
        name: 'issues',
        message:
            'Issues: the issue files, ids, quest keys, incoming '
            'repositories and test ids are in order$extra',
      );
    }
    final text =
        'Issues: ${findings.length} finding(s):\n${findings.join('\n')}'
        '$extra';
    return ItemResult(
      path: '_ai',
      name: 'issues',
      success: false,
      message: text,
      error: text,
    );
  }

  /// The findings on the visited projects' issue-linked tests: an id that
  /// does not resolve, a module part the issue has in two projects.
  List<IssueFinding> _testFindings(QuestIssueService service) {
    final linked = List.of(_linked);
    _linked.clear();
    final out = <IssueFinding>[];
    final resolution = <String, IssueResolution>{};
    final projectsOf = <String, Set<String>>{};
    for (final (project, t) in linked) {
      final r = resolution.putIfAbsent(
        t.issueId!,
        () => service.resolve(t.issueId!),
      );
      if (!r.resolves) {
        out.add(
          IssueFinding(
            'test-id',
            t.testId,
            'in $project names no issue: ${r.error}',
          ),
        );
      }
      if (!t.isStub) (projectsOf[t.testId] ??= {}).add(project);
    }
    for (final MapEntry(key: id, value: projects) in projectsOf.entries) {
      if (projects.length < 2) continue;
      out.add(
        IssueFinding(
          'test-id',
          id,
          'in ${(projects.toList()..sort()).join(' and ')}: a module part is '
              'unique within its issue',
        ),
      );
    }
    return out;
  }

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final projectId = _projectIdIn(context.path);
    if (projectId != null) _projectIds.add(projectId);
    final allTests = scanner.scanProject(context.path);
    for (final t in allTests) {
      if (t.isIssueLinked) _linked.add((projectId ?? context.name, t));
    }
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

    // A regular test of this project beside the test it was promoted to: the
    // regular ID's project-specific part is the issue-linked ID's module part.
    final conflictPairs = <(TestIdMatch, TestIdMatch)>[];
    for (final regular in allTests.where(
      (t) => !t.isIssueLinked && (projectId == null || t.prefix == projectId),
    )) {
      for (final linked in allTests.where((t) => t.isIssueLinked)) {
        if (!linked.isStub && regular.part == linked.part) {
          conflictPairs.add((regular, linked));
        }
      }
    }

    // Check 1: an ID twice in the project.
    final byId = <String, List<TestIdMatch>>{};
    for (final test in allTests) {
      byId.putIfAbsent(test.testId, () => []).add(test);
    }
    for (final entry in byId.entries) {
      if (entry.value.length > 1) {
        final locations = entry.value
            .map((m) => _where(context, m))
            .join(' AND ');
        errors.add('Duplicate ${entry.key}: $locations');
      }
    }

    // Check 2: Regular + promoted conflict
    // If D4SRC-PAR-15 and TC-alfkqd-PAR-15 both exist, that's a conflict
    // With --fix, remove the regular ID from source
    for (final pair in conflictPairs) {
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

// =============================================================================
// Workflow Integration Executors
// =============================================================================

/// Executor for :sync command (build_tom `issues_in_quests.md` § 6.3).
///
/// Per project it reads the issue-linked tests and their latest baseline
/// status; after the traversal it reads each issue item (an archived one
/// included) and writes the Sync Report: the issues whose flow the tests call
/// for moving, each move one the flow allows the tool:
/// - `resolved` or `closed` with a failing test: a regression, back to `new`
///   (an archived issue moves back to its live file);
/// - `assigned` with a full test: `testing`;
/// - `testing` whose tests all pass: `verifying`;
/// - `verifying` with a failing test: back to `testing`.
/// With `--auto` (and without `-n`) the moves are made, by `tool`.
class SyncExecutor extends CommandExecutor {
  final TestScanner scanner;

  /// The workspace's issues.
  final QuestIssuesFor issues;

  /// The linked tests the projects reported, by issue id.
  final _tests = <String, List<_LinkedTest>>{};

  SyncExecutor(this.scanner, this.issues);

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
          .putIfAbsent(t.issueId!, () => [])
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
    final byIssue = Map.of(_tests);
    _tests.clear();
    final apply = args.optionsFor('sync')['auto'] == true && !args.dryRun;
    final rows = <List<String>>[];
    final notChecked = <String>[];
    final failed = <String>[];
    var applied = 0;
    final QuestIssueService service;
    try {
      service = issues(args);
    } on QuestIssueException catch (e) {
      return ItemResult.failure(path: '_ai', name: 'sync', error: e.message);
    }

    for (final id in byIssue.keys.toList()..sort()) {
      final tests = byIssue[id]!;
      final r = service.resolve(id);
      final issue = r.issue;
      if (issue == null) {
        notChecked.add(
          r.retiredQuest != null
              ? '$id: retired quest ${r.retiredQuest}'
              : '$id: ${r.error}',
        );
        continue;
      }
      final current = issue.status;
      final failingIds = [
        for (final t in tests)
          if (t.status != null && !t.status!.startsWith('OK')) t.testId,
      ];
      final allPass = tests.every((t) => t.status?.startsWith('OK') ?? false);
      final failText =
          '${failingIds.join(', ')} '
          '${failingIds.length == 1 ? 'fails' : 'fail'}';

      final (String, String)? change = switch (current) {
        'resolved' ||
        'closed' when failingIds.isNotEmpty => ('new', 'Regression: $failText'),
        'assigned' => (
          'testing',
          'Full test ${tests.map((t) => t.testId).join(', ')} found',
        ),
        'testing' when allPass => (
          'verifying',
          'All ${tests.length} test(s) pass',
        ),
        'verifying' when failingIds.isNotEmpty => ('testing', failText),
        _ => null,
      };
      if (change == null) continue;
      final (target, reason) = change;
      rows.add([
        id,
        '$current${issue.archived ? ' (archived)' : ''}',
        '→ $target',
        reason,
      ]);
      if (!apply) continue;
      try {
        await service.transition(
          id,
          target,
          by: FlowActor.tool,
          note: '$reason (:sync)',
        );
        applied++;
      } on QuestIssueException catch (e) {
        failed.add(e.message);
      }
    }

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
      report.writeln('Not checked (no such issue): ${notChecked.join('; ')}');
    }
    final text = report.toString().trimRight();
    return failed.isEmpty
        ? ItemResult.success(path: '_ai', name: 'sync', message: text)
        : ItemResult(
            path: '_ai',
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
          projectId: _projectIdIn(context.path) ?? context.name,
          testId: t.testId,
          description: t.name,
          issue: t.issueId!,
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
      r.issue,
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
  /// `Regression: <test id> (<issue id>) OK → X`, `Fix: ... X → OK` and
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
      final who = '${r.testId} (${r.issue})';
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
  final String issue;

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
  QuestIssuesFor? issues,
  ReportDeskFor? reports,
  IntakeFor? intake,
  ProjectFoldersFor? projectFolders,
  MigrationFor? migration,
}) {
  final testScanner = scanner ?? TestScanner();
  final questIssues = issues ?? workspaceQuestIssues;
  final gate = MigrationGate(questIssues, migration);
  return {
    for (final MapEntry(:key, :value) in _executors(
      service,
      testScanner,
      testsClone,
      projects,
      questIssues,
      reports,
      intake ?? workspaceIntake,
      projectFolders ?? workspaceProjectFolders,
      migration,
    ).entries)
      key: ResultPrintingExecutor(
        value,
        before: issueCommands.contains(key) ? gate.ensure : null,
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
  ResultPrintingExecutor(this.inner, {this.whenEmpty, this.before});

  /// The command's executor.
  final CommandExecutor inner;

  /// Run once before the command's first project or its run without
  /// traversal: the migration of the old issues ([MigrationGate]).
  final Future<void> Function(CliArgs args)? before;

  /// Printed when the command succeeds without a result (an empty `:list`),
  /// so the run does not end in silence.
  final String? whenEmpty;

  @override
  bool get handlesListMode => inner.handlesListMode;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    await before?.call(args);
    return inner.execute(context, args);
  }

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
    await before?.call(args);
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
  QuestIssuesFor issues,
  ReportDeskFor? reports,
  IntakeFor intake,
  ProjectFoldersFor projectFolders,
  MigrationFor? migration,
) {
  return {
    // Issues kept in the quests (QuestIssueService)
    'new': NewIssueExecutor(issues),
    'edit': EditIssueExecutor(issues),
    'analyze': AnalyzeExecutor(issues, projects: projects),
    'assign': AssignExecutor(issues, projects: projects),
    'testing': TestedTransitionExecutor(
      issues,
      'testing',
      'testing',
      scanner: testScanner,
      projectFolders: projectFolders,
    ),
    'verify': TestedTransitionExecutor(
      issues,
      'verify',
      'verifying',
      scanner: testScanner,
      projectFolders: projectFolders,
    ),
    'resolve': TransitionExecutor(issues, 'resolve', 'resolved'),
    'close': TransitionExecutor(issues, 'close', 'closed'),
    'reopen': TransitionExecutor(issues, 'reopen', 'new'),
    'block': TransitionExecutor(issues, 'block', 'blocked'),
    'duplicate': TransitionExecutor(issues, 'duplicate', 'duplicate'),
    'wontfix': TransitionExecutor(issues, 'wontfix', 'wontfix'),
    'status': StatusExecutor(issues),
    'archive': ArchiveExecutor(issues),
    'move-issue': MoveIssueExecutor(issues),
    'rename-issue': RenameIssueExecutor(
      issues,
      scanner: testScanner,
      projectFolders: projectFolders,
    ),
    'link': LinkExecutor(issues),
    'migrate-issues': MigrateIssuesExecutor(issues, migration),
    'incoming': IncomingExecutor(issues, reports),
    'accept': AcceptExecutor(issues, reports),
    'reject': RejectExecutor(issues, reports),
    'mirror': MirrorExecutor(issues, reports),
    // Discovery and Querying
    'list': ListExecutor(issues),
    'show': ShowExecutor(issues),
    'search': SearchExecutor(issues),
    'scan': ScanExecutor(testScanner, issues),
    'summary': SummaryExecutor(issues),
    // Test Management
    'promote': PromoteExecutor(testScanner, issues),
    'validate': ValidateExecutor(
      testScanner,
      issues,
      intake: intake,
      reports: reports,
    ),
    // Workflow Integration
    'sync': SyncExecutor(testScanner, issues),
    'aggregate': AggregateExecutor(testScanner, testsClone: testsClone),
    'export': ExportExecutor(service, projects: projects),
    'import': ImportExecutor(service),
    'init': InitExecutor(service),
    'snapshot': SnapshotExecutor(service, testsClone: testsClone),
    'run-tests': RunTestsExecutor(service),
  };
}
