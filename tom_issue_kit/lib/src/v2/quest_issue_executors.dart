part of 'issuekit_executors.dart';

// =============================================================================
// Issues kept in the quests (build_tom issues_in_quests.md § 2–5, § 10)
// =============================================================================

/// Gives the commands the issues of the workspace a run works in.
typedef QuestIssuesFor = QuestIssueService Function(CliArgs args);

/// The issues of the workspace [args] runs in: the `_ai` folder at or above
/// its root (`-R`, else `TOM_WORKSPACE_ROOT`, the nearest
/// `buildkit_master.yaml`, the current directory).
QuestIssueService workspaceQuestIssues(CliArgs args, {ReportMirror? mirror}) {
  final root = _workspaceRoot(args);
  final ai = QuestRecords.findAiRoot(root);
  if (ai == null) {
    throw QuestIssueException('No _ai/quests folder at or above $root');
  }
  return QuestIssueService(aiRoot: ai, mirror: mirror);
}

String _workspaceRoot(CliArgs args) =>
    args.root ??
    IssueKitConfig.workspaceRootFor(
      Directory.current.path,
      Platform.environment,
    );

/// Gives the commands on GitHub reports their desk; null when no GitHub
/// token is configured.
typedef ReportDeskFor =
    Future<ReportDesk> Function(CliArgs args, QuestIssueService issues);

/// Gives the incoming repositories of the workspace's quests.
typedef IntakeFor =
    Future<IssueIntake> Function(CliArgs args, QuestIssueService issues);

/// The incoming repositories of [issues]' quests: `repos.yaml` at or above
/// the workspace root, and the projects' folders as `buildkit :projects`
/// lists them (only when a product lists projects).
Future<IssueIntake> workspaceIntake(CliArgs args, QuestIssueService issues) =>
    IssueIntake.load(
      issues.records,
      workspaceRoot: _workspaceRoot(args),
      projectFolders: () => workspaceProjectFolders(args),
    );

/// Gives each project's absolute folder by its `project_id`.
typedef ProjectFoldersFor = Future<Map<String, String>> Function(CliArgs args);

/// The folders of the projects of the workspace [args] runs in, as
/// `buildkit :projects` lists them.
Future<Map<String, String>> workspaceProjectFolders(CliArgs args) async => {
  for (final x in await ProjectIdResolver.listWorkspace(_workspaceRoot(args)))
    if (x.idFromBuildkit) x.id: x.absolutePath,
};

/// The tests of issue [issue] in the projects of its test entries, read from
/// their sources, with each test's status in its project's latest testkit
/// baseline (null: not in it), and the entries' projects that have no
/// folder in [folders].
({List<(TestIdMatch, String?)> tests, List<String> missing}) _issueTests(
  QuestIssue issue,
  Map<String, String> folders,
  TestScanner scanner,
) {
  final tests = <(TestIdMatch, String?)>[];
  final missing = <String>[];
  for (final entry in issue.issue.tests) {
    final project = '${entry['project']}';
    final folder = folders[project];
    if (folder == null) {
      missing.add(project);
      continue;
    }
    final baseline = scanner.readLatestBaseline(folder);
    final statuses = baseline == null
        ? const <String, String>{}
        : scanner.parseBaseline(baseline);
    for (final t in scanner.scanForIssue(folder, issue.id)) {
      tests.add((t, baselineStatus(t, statuses)));
    }
  }
  return (tests: tests, missing: missing);
}

/// The base of the commands on quest issues: run once, without traversal.
abstract class _QuestIssueExecutor extends CommandExecutor {
  _QuestIssueExecutor(this.issuesFor, this.command);

  final QuestIssuesFor issuesFor;
  final String command;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':$command is a non-traversal command',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    try {
      return await run(issuesFor(args), args, args.optionsFor(command));
    } on QuestIssueException catch (e) {
      return ToolResult.failure(e.message);
    } on QuestRecordException catch (e) {
      return ToolResult.failure(e.message);
    } on FlowFacetException catch (e) {
      return ToolResult.failure('The issue flow facet: ${e.message}');
    } on ProjectIdException catch (e) {
      return ToolResult.failure(e.message);
    } on GitHubException catch (e) {
      return ToolResult.failure('GitHub: $e');
    }
  }

  Future<ToolResult> run(
    QuestIssueService issues,
    CliArgs args,
    Map<String, dynamic> opts,
  );

  /// The positional argument [index], or a refusal naming [what].
  String positional(CliArgs args, int index, String what) {
    if (args.positionalArgs.length <= index) {
      throw QuestIssueException('Missing required argument: $what');
    }
    return args.positionalArgs[index];
  }

  /// `--by`: who makes the move, `user` by default.
  FlowActor actor(Map<String, dynamic> opts) {
    final value = (opts['by'] as String?) ?? 'user';
    return FlowActor.tryParse(value) ??
        (throw QuestIssueException(
          'Unknown --by "$value": user, agent or tool',
        ));
  }

  ToolResult done(QuestIssue issue, String message) => ToolResult(
    success: true,
    processedCount: 1,
    itemResults: [
      ItemResult.success(
        path: issue.file.path,
        name: issue.id,
        message: issue.mirrorNote == null
            ? message
            : '$message\n${issue.id}: ${issue.mirrorNote}',
      ),
    ],
  );

  ToolResult preview(String message) => ToolResult(
    success: true,
    processedCount: 0,
    itemResults: [
      ItemResult.success(path: command, name: ':$command', message: message),
    ],
  );
}

/// `issuekit :new <title> --quest <q> [--product <p>]`: an issue created in
/// the quest, its flow at `new`.
class NewIssueExecutor extends _QuestIssueExecutor {
  NewIssueExecutor(QuestIssuesFor issuesFor) : super(issuesFor, 'new');

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final title = positional(args, 0, 'title');
    final quest = opts['quest'] as String?;
    if (quest == null) {
      throw QuestIssueException(
        'Name the quest the issue belongs to (--quest)',
      );
    }
    final product = opts['product'] as String?;
    if (args.dryRun) {
      return preview(
        '[DRY RUN] Would create issue "$title" in quest $quest'
        '${product == null ? '' : ', product $product'}',
      );
    }
    final reporter =
        opts['reporter'] as String? ?? Platform.environment['USER'];
    final issue = await issues.create(
      quest: quest,
      product: product,
      title: title,
      description: opts['symptom'] as String?,
      severity: opts['severity'] as String?,
      context: opts['context'] as String?,
      expected: opts['expected'] as String?,
      tags: _splitTags(opts['tags'] as String?),
      labels: _splitTags(opts['labels'] as String?),
      reporter: reporter,
      author: reporter,
      by: actor(opts),
    );
    return done(issue, 'Created issue ${issue.id}: ${issue.item.headline}');
  }
}

/// `issuekit :edit <id>`: the issue's fields.
class EditIssueExecutor extends _QuestIssueExecutor {
  EditIssueExecutor(QuestIssuesFor issuesFor) : super(issuesFor, 'edit');

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final id = positional(args, 0, 'issue id');
    final tags = opts['tags'] as String?;
    final labels = opts['labels'] as String?;
    if ([
      'title',
      'severity',
      'context',
      'expected',
      'symptom',
      'tags',
      'labels',
    ].every((k) => opts[k] == null)) {
      throw QuestIssueException(
        'Nothing to edit: give --title, --severity, --context, --expected, '
        '--symptom, --tags or --labels',
      );
    }
    if (args.dryRun) {
      issues.get(id);
      return preview('[DRY RUN] Would edit issue $id');
    }
    final issue = await issues.edit(
      id,
      title: opts['title'] as String?,
      description: opts['symptom'] as String?,
      severity: opts['severity'] as String?,
      context: opts['context'] as String?,
      expected: opts['expected'] as String?,
      tags: tags == null ? null : _splitTags(tags),
      labels: labels == null ? null : _splitTags(labels),
    );
    return done(issue, 'Updated issue ${issue.id}: ${issue.item.headline}');
  }
}

/// A command that moves an issue's flow to one status.
class TransitionExecutor extends _QuestIssueExecutor {
  TransitionExecutor(super.issuesFor, super.command, this.to);

  /// The status it moves to.
  final String to;

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final id = positional(args, 0, 'issue id');
    final by = actor(opts);
    final note = opts['note'] as String?;
    if (args.dryRun) {
      final issue = issues.get(id);
      final refusal = issues.facets.issue.refusal(issue.status, to, by);
      if (refusal != null) throw QuestIssueException('$id: $refusal');
      return preview('[DRY RUN] Would move $id: ${issue.status} → $to');
    }
    final from = issues.get(id).status;
    final issue = await issues.transition(
      id,
      to,
      by: by,
      note: note,
      // `:resolve` declares `--fix`, `:duplicate` `--of`; the other moves
      // take neither (a tool refuses an option its command does not declare).
      resolution: opts['fix'] as String?,
      duplicateOf: opts['of'] as String?,
    );
    return done(issue, '${issue.id}: $from → $to');
  }
}

/// `:testing` and `:verify` (build_tom `issues_in_quests.md` § 6.3): a flow
/// move made once the issue's tests allow it, read from the sources of its
/// test entries' projects and their latest testkit baselines. `:testing`
/// needs a full test of the issue, `:verify` a full test and every one
/// passing. The move is the tool's (`by: tool`) where the flow lets the tool
/// make it, else the user's; `--by` names another.
class TestedTransitionExecutor extends _QuestIssueExecutor {
  TestedTransitionExecutor(
    super.issuesFor,
    super.command,
    this.to, {
    required this.scanner,
    required this.projectFolders,
  });

  /// The status it moves to: `testing` or `verifying`.
  final String to;
  final TestScanner scanner;
  final ProjectFoldersFor projectFolders;

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final id = positional(args, 0, 'issue id');
    final issue = issues.get(id);
    // Why: the move rests on the tool's check, so it is the tool's where the
    // flow lets the tool make it (assigned → testing); from `blocked` only a
    // person may move on, and the user who ran the command makes it.
    final facet = issues.facets.issue;
    final by = opts['by'] != null
        ? actor(opts)
        : facet.refusal(issue.status, to, FlowActor.tool) == null
        ? FlowActor.tool
        : FlowActor.user;
    final refusal = issues.facets.issue.refusal(issue.status, to, by);
    if (refusal != null) throw QuestIssueException('$id: $refusal');
    if (issue.issue.tests.isEmpty) {
      throw QuestIssueException(
        '$id has no test entries: assign it to a project first (:assign)',
      );
    }
    final (:tests, :missing) = _issueTests(
      issue,
      await projectFolders(args),
      scanner,
    );
    final full = [
      for (final (t, status) in tests)
        if (!t.isStub) (t, status),
    ];
    final where = missing.isEmpty
        ? ''
        : ' (no project with the id ${missing.join(', ')})';
    if (full.isEmpty) {
      throw QuestIssueException(
        '$id has no full test in ${issue.issue.tests.map((t) => t['project']).join(', ')}$where: '
        'write its test as $id-<module part>',
      );
    }
    final ids = full.map((x) => x.$1.testId).join(', ');
    var reason = 'Full test $ids found';
    if (to == 'verifying') {
      final notPassing = [
        for (final (t, status) in full)
          if (!(status?.startsWith('OK') ?? false))
            '${t.testId} ${status == null ? 'not run' : 'fails'}',
      ];
      if (notPassing.isNotEmpty) {
        throw QuestIssueException(
          '$id: not every test passes in the latest baselines: '
          '${notPassing.join(', ')}',
        );
      }
      reason = 'All ${full.length} test(s) pass: $ids';
    }
    if (args.dryRun) {
      return preview(
        '[DRY RUN] Would move $id: ${issue.status} → $to ($reason)',
      );
    }
    final note = opts['note'] as String?;
    final moved = await issues.transition(id, to, by: by, note: note ?? reason);
    return done(moved, '${moved.id}: ${issue.status} → $to ($reason)');
  }
}

/// `issuekit :status <id> <status>`: any allowed move by name.
class StatusExecutor extends _QuestIssueExecutor {
  StatusExecutor(QuestIssuesFor issuesFor) : super(issuesFor, 'status');

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final id = positional(args, 0, 'issue id');
    final to = positional(args, 1, 'status');
    final by = actor(opts);
    final from = issues.get(id).status;
    if (args.dryRun) {
      final refusal = issues.facets.issue.refusal(from, to, by);
      if (refusal != null) throw QuestIssueException('$id: $refusal');
      return preview('[DRY RUN] Would move $id: $from → $to');
    }
    final issue = await issues.transition(
      id,
      to,
      by: by,
      note: opts['note'] as String?,
      duplicateOf: opts['of'] as String?,
    );
    return done(issue, '${issue.id}: $from → $to');
  }
}

/// `issuekit :analyze <id> [--root-cause <text>] [--project <p>]`: moves to
/// `analyzed`; with a project also adds its test entry and moves on to
/// `assigned`.
class AnalyzeExecutor extends _QuestIssueExecutor {
  AnalyzeExecutor(QuestIssuesFor issuesFor, {this.projects})
    : super(issuesFor, 'analyze');

  final ProjectIdResolver? projects;

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final id = positional(args, 0, 'issue id');
    final o = await _resolveProject(
      _optionsWithProject(args, command),
      projects,
    );
    final by = actor(o);
    final project = o['project'] as String?;
    if (args.dryRun) {
      return preview(
        '[DRY RUN] Would analyze $id'
        '${project == null ? '' : ' and assign it to $project'}',
      );
    }
    var issue = await issues.transition(
      id,
      'analyzed',
      by: by,
      note: o['note'] as String?,
      rootCause: o['root-cause'] as String?,
    );
    if (project != null) {
      issue = await issues.assign(
        id,
        project: project,
        module: o['module'] as String?,
        by: by,
      );
    }
    return done(
      issue,
      '${issue.id}: analyzed'
      '${project == null ? '' : ', assigned to $project'}',
    );
  }
}

/// `issuekit :assign <id> --project <p> [--module <m>]`, with
/// `--spec-sections s1,s2`: a test entry for the project (the specification sections its
/// tests are derived from added to it); a `new` or `analyzed` issue moves to
/// `assigned`.
class AssignExecutor extends _QuestIssueExecutor {
  AssignExecutor(QuestIssuesFor issuesFor, {this.projects})
    : super(issuesFor, 'assign');

  final ProjectIdResolver? projects;

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final id = positional(args, 0, 'issue id');
    final o = await _resolveProject(
      _optionsWithProject(args, command),
      projects,
    );
    final project = o['project'] as String?;
    if (project == null) {
      throw QuestIssueException('Missing required option: --project');
    }
    if (args.dryRun) {
      issues.get(id);
      return preview('[DRY RUN] Would assign $id to $project');
    }
    final issue = await issues.assign(
      id,
      project: project,
      module: o['module'] as String?,
      specSections: _splitTags(o['spec-sections'] as String?),
      by: actor(o),
      note: o['note'] as String?,
    );
    return done(
      issue,
      'Assigned ${issue.id} to $project '
      '(${issue.status}; test entries: '
      '${issue.issue.tests.map((t) => t['project']).join(', ')})',
    );
  }
}

/// The issues a listing command reads: `--quest` (else every quest),
/// `--archived` adds the archive.
List<QuestIssue> _issuesFor(QuestIssueService issues, Map<String, dynamic> o) =>
    issues.issues(
      quest: o['quest'] as String?,
      includeArchived: o['archived'] == true,
    );

/// One issue as a record of the listing commands.
Map<String, Object?> _record(QuestIssue i) => {
  'id': i.id,
  'status': i.status,
  'severity': i.issue.effectiveSeverity.name,
  'quest': i.quest,
  'product': i.product,
  'title': i.item.headline,
  'archived': i.archived,
  'tags': i.item.tags,
  'labels': i.issue.labels,
};

const _listColumns = ['id', 'status', 'severity', 'quest', 'product', 'title'];

/// `issuekit :list`: the quests' issues, filtered and sorted.
class ListExecutor extends _QuestIssueExecutor {
  ListExecutor(QuestIssuesFor issuesFor) : super(issuesFor, 'list');

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final output = _outputSpec(opts['output'] as String?);
    if (output.error != null) return ToolResult.failure(output.error!);
    final state = opts['state'] as String?;
    final severity = opts['severity'] as String?;
    final product = opts['product'] as String?;
    final tags = _splitTags(opts['tags'] as String?);
    final all = opts['all'] == true;
    final facet = issues.facets.issue;
    final list = [
      for (final i in _issuesFor(issues, opts))
        if ((state == null || i.status == state) &&
            (state != null || all || !facet.isEnd(i.status)) &&
            (severity == null || i.issue.effectiveSeverity.name == severity) &&
            (product == null || i.product == product) &&
            tags.every(i.item.tags.contains))
          i,
    ]..sort(_sorter(opts['sort'] as String?));
    final records = [for (final i in list) _record(i)];
    if (output.spec != null) {
      return _emitOutput(
        output.spec!,
        _renderRecords(records, [
          ..._listColumns,
          'archived',
        ], output.spec!.format),
        count: records.length,
        what: 'issue(s)',
        dryRun: args.dryRun,
      );
    }
    if (records.isEmpty) return const ToolResult(success: true);
    return preview(
      _renderRecords(records, _listColumns, OutputFormat.plain).trimRight(),
    );
  }

  static int Function(QuestIssue, QuestIssue) _sorter(String? sort) =>
      switch (sort) {
        'severity' => (a, b) => a.issue.effectiveSeverity.index.compareTo(
          b.issue.effectiveSeverity.index,
        ),
        'status' => (a, b) => a.status.compareTo(b.status),
        'title' => (a, b) => a.item.headline.compareTo(b.item.headline),
        _ => (a, b) => a.id.compareTo(b.id),
      };
}

/// `issuekit :search <text>`: the issues whose title, text, notes or
/// context contain the text (any case).
class SearchExecutor extends _QuestIssueExecutor {
  SearchExecutor(QuestIssuesFor issuesFor) : super(issuesFor, 'search');

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final query = positional(args, 0, 'search text').toLowerCase();
    final output = _outputSpec(opts['output'] as String?);
    if (output.error != null) return ToolResult.failure(output.error!);
    bool hit(QuestIssue i) => [
      i.id,
      i.item.headline,
      i.item.description,
      i.item.notes,
      i.issue.context,
      i.issue.expected,
      i.issue.rootCause,
      i.issue.resolution,
    ].any((t) => t != null && t.toLowerCase().contains(query));
    final records = [
      for (final i in _issuesFor(issues, opts))
        if (hit(i)) _record(i),
    ]..sort((a, b) => '${a['id']}'.compareTo('${b['id']}'));
    if (output.spec != null) {
      return _emitOutput(
        output.spec!,
        _renderRecords(records, [
          ..._listColumns,
          'archived',
        ], output.spec!.format),
        count: records.length,
        what: 'issue(s)',
        dryRun: args.dryRun,
      );
    }
    if (records.isEmpty) return const ToolResult(success: true);
    return preview(
      _renderRecords(records, _listColumns, OutputFormat.plain).trimRight(),
    );
  }
}

/// `issuekit :show <id>`: everything the issue item holds.
class ShowExecutor extends _QuestIssueExecutor {
  ShowExecutor(QuestIssuesFor issuesFor) : super(issuesFor, 'show');

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final ref = positional(args, 0, 'issue id');
    // An old reference (`D4-42`, `tom_issues#42`) names a migrated issue.
    final migrated = parseIssueId(ref) == null
        ? issues.migratedFrom(ref)
        : null;
    final id = migrated?.id ?? ref;
    final r = issues.resolve(id);
    if (r.retiredQuest != null) {
      return preview('$id belongs to the retired quest ${r.retiredQuest}');
    }
    final i = issues.get(id);
    final x = i.issue;
    final b = StringBuffer()
      ..writeln('${i.id}: ${i.item.headline}')
      ..writeln(
        '  Quest: ${i.quest}${i.product == null ? '' : ', product ${i.product}'}'
        '${i.archived ? ' (archived ${_day(i.item.workflow?.archived)})' : ''}',
      )
      ..writeln('  Status: ${i.status} (${i.item.status.wire})')
      ..writeln('  Severity: ${x.effectiveSeverity.name}');
    void line(String label, Object? value) {
      if (value == null || (value is Iterable && value.isEmpty)) return;
      b.writeln('  $label: ${value is Iterable ? value.join(', ') : value}');
    }

    final reporter = x.reporter;
    line('Reporter', reporter?['login'] ?? reporter?['name']);
    final report = x.report;
    if (report != null) {
      line(
        'Report',
        '${report['repo']}#${report['number']} ${report['url'] ?? ''}'.trim(),
      );
    }
    line('Created', i.item.created == null ? null : _day(i.item.created!));
    line('Updated', i.item.updated == null ? null : _day(i.item.updated!));
    line('Tags', i.item.tags);
    line('Labels', x.labels);
    line('Context', x.context);
    line('Expected', x.expected);
    line('Root cause', x.rootCause);
    line('Resolution', x.resolution);
    line('Duplicate of', x.duplicateOf);
    line('Candidate', x.candidate);
    line('Change items', x.changeItems);
    if (x.migratedFrom != null) {
      final ids = (x.migratedFrom!['ids'] as List?)?.join(', ');
      line(
        'Migrated from',
        '${x.migratedFrom!['repo']}#${x.migratedFrom!['number']}'
            '${ids == null || ids.isEmpty ? '' : ' (test entries $ids)'}',
      );
    }
    if (x.tests.isNotEmpty) {
      b.writeln('  Test entries:');
      for (final t in x.tests) {
        final ids = (t['ids'] as List?)?.join(', ');
        final sections = (t['spec_sections'] as List?)?.join(', ');
        b.writeln(
          '    ${t['project']}${t['module'] == null ? '' : ' (${t['module']})'}'
          '${ids == null || ids.isEmpty ? ' — no test yet' : ': $ids'}'
          '${t['scanned'] == null ? '' : ' (scanned ${t['scanned']})'}',
        );
        if (sections != null && sections.isNotEmpty) {
          b.writeln('      Specification sections: $sections');
        }
      }
    }
    final flow = i.flow;
    if (flow != null && flow.history.isNotEmpty) {
      b.writeln('  History:');
      for (final h in flow.history) {
        b.writeln(
          '    ${h.at}  ${h.status}${h.by == null ? '' : ' (${h.by})'}',
        );
      }
    }
    if ((i.item.description ?? '').isNotEmpty) {
      b
        ..writeln()
        ..writeln(i.item.description!.trimRight());
    }
    if ((i.item.notes ?? '').isNotEmpty) {
      b
        ..writeln()
        ..writeln('Notes:')
        ..writeln(i.item.notes!.trimRight());
    }
    return done(i, b.toString().trimRight());
  }
}

/// `issuekit :summary`: counts by status, severity, quest and product.
class SummaryExecutor extends _QuestIssueExecutor {
  SummaryExecutor(QuestIssuesFor issuesFor) : super(issuesFor, 'summary');

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final output = _outputSpec(opts['output'] as String?);
    if (output.error != null) return ToolResult.failure(output.error!);
    final list = _issuesFor(issues, opts);
    Map<String, int> count(String? Function(QuestIssue) key) {
      final out = <String, int>{};
      for (final i in list) {
        final k = key(i);
        if (k != null) out[k] = (out[k] ?? 0) + 1;
      }
      return out;
    }

    final groups = {
      'status': count((i) => i.status),
      'severity': count((i) => i.issue.effectiveSeverity.name),
      'quest': count((i) => i.quest),
      'product': count(
        (i) => i.product == null ? null : '${i.quest}/${i.product}',
      ),
    };
    final assignedWithoutTest = list
        .where(
          (i) =>
              i.status == 'assigned' &&
              i.issue.tests.every((t) => (t['ids'] as List? ?? []).isEmpty),
        )
        .length;
    final b = StringBuffer()
      ..writeln('Issue Tracking Summary')
      ..writeln('=' * 22)
      ..writeln()
      ..writeln('Total: ${list.length} issues')
      ..writeln();
    for (final g in groups.entries) {
      if (g.value.isEmpty) continue;
      b.writeln('By ${g.key[0].toUpperCase()}${g.key.substring(1)}:');
      final keys = g.value.keys.toList()..sort();
      for (final k in keys) {
        b.writeln('  ${k.padRight(20)} ${g.value[k]}');
      }
      b.writeln();
    }
    b.writeln('Missing tests: $assignedWithoutTest');
    if (output.spec != null) {
      final text = output.spec!.format == OutputFormat.plain
          ? '${b.toString().trimRight()}\n'
          : output.spec!.format == OutputFormat.json
          ? '${OutputFormatter.formatJson({'total': list.length, for (final g in groups.entries) 'by${g.key[0].toUpperCase()}${g.key.substring(1)}': g.value, 'missingTests': assignedWithoutTest})}\n'
          : _renderRecords(
              [
                {'group': 'total', 'name': 'issues', 'count': list.length},
                for (final g in groups.entries)
                  for (final e in g.value.entries)
                    {'group': g.key, 'name': e.key, 'count': e.value},
                {
                  'group': 'attention',
                  'name': 'missing-tests',
                  'count': assignedWithoutTest,
                },
              ],
              const ['group', 'name', 'count'],
              output.spec!.format,
            );
      return _emitOutput(
        output.spec!,
        text,
        count: list.length,
        what: 'issue(s)',
        dryRun: args.dryRun,
      );
    }
    return preview(b.toString().trimRight());
  }
}

/// `issuekit :archive [<id>...] [--quest <q>]`: ended issues to the archive.
class ArchiveExecutor extends _QuestIssueExecutor {
  ArchiveExecutor(QuestIssuesFor issuesFor) : super(issuesFor, 'archive');

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final ids = args.positionalArgs.isEmpty ? null : args.positionalArgs;
    final quest = opts['quest'] as String?;
    if (args.dryRun) {
      final facet = issues.facets.issue;
      final would = [
        for (final i
            in ids == null ? issues.issues(quest: quest) : ids.map(issues.get))
          if (!i.archived && facet.isEnd(i.status)) i.id,
      ];
      return preview(
        '[DRY RUN] Would archive ${would.length} issue(s)'
        '${would.isEmpty ? '' : ': ${would.join(', ')}'}',
      );
    }
    final moved = await issues.archive(quest: quest, ids: ids);
    return preview(
      moved.isEmpty
          ? 'No ended issue to archive'
          : 'Archived ${moved.length} issue(s): '
                '${moved.map((i) => i.id).join(', ')}',
    );
  }
}

/// `issuekit :move-issue <id> --product <p> | --own`.
class MoveIssueExecutor extends _QuestIssueExecutor {
  MoveIssueExecutor(QuestIssuesFor issuesFor) : super(issuesFor, 'move-issue');

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final id = positional(args, 0, 'issue id');
    final product = opts['product'] as String?;
    final own = opts['own'] == true;
    if ((product == null) == !own) {
      throw QuestIssueException(
        'Give --product <product> or --own (the quest\'s own issues)',
      );
    }
    if (args.dryRun) {
      issues.get(id);
      return preview(
        '[DRY RUN] Would move $id to ${product ?? 'the quest\'s own issues'}',
      );
    }
    final issue = await issues.moveIssue(id, product: product);
    return done(issue, 'Moved ${issue.id} to ${p.basename(issue.file.path)}');
  }
}

/// `issuekit :rename-issue <old id> <new id>`.
class RenameIssueExecutor extends _QuestIssueExecutor {
  RenameIssueExecutor(
    QuestIssuesFor issuesFor, {
    required this.scanner,
    required this.projectFolders,
  }) : super(issuesFor, 'rename-issue');

  final TestScanner scanner;
  final ProjectFoldersFor projectFolders;

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final oldId = positional(args, 0, 'issue id');
    final newId = positional(args, 1, 'new issue id');
    final before = issues.get(oldId);
    final (:tests, :missing) = before.issue.tests.isEmpty
        ? (tests: const <(TestIdMatch, String?)>[], missing: const <String>[])
        : _issueTests(before, await projectFolders(args), scanner);
    String where(TestIdMatch t) => '${t.filePath}:${t.line}';
    if (args.dryRun) {
      return preview(
        [
          '[DRY RUN] Would rename $oldId to $newId',
          for (final (t, _) in tests)
            '  ${t.testId} → ${renamedTestId(t.testId, oldId, newId)} '
                'in ${where(t)}',
        ].join('\n'),
      );
    }
    final issue = await issues.renameIssue(oldId, newId);
    // The tests' ids in code follow (§ 4.2), file by file.
    final byFile = <String, List<TestIdMatch>>{};
    for (final (t, _) in tests) {
      (byFile[t.filePath] ??= []).add(t);
    }
    for (final MapEntry(key: path, value: inFile) in byFile.entries) {
      final file = File(path);
      var text = file.readAsStringSync();
      for (final t in inFile) {
        text = rewriteTestId(
          text,
          t.lines,
          t.testId,
          renamedTestId(t.testId, oldId, newId),
        );
      }
      file.writeAsStringSync(text);
    }
    return done(
      issue,
      [
        'Renamed $oldId to ${issue.id}',
        if (tests.isNotEmpty)
          'Rewrote ${tests.length} test id(s) in ${byFile.length} file(s)',
        if (missing.isNotEmpty)
          'Not rewritten (no project with the id ${missing.join(', ')})',
      ].join('\n'),
    );
  }
}

/// `issuekit :link <id> --candidate <quest>/<todo> | --change-item <item>`.
class LinkExecutor extends _QuestIssueExecutor {
  LinkExecutor(QuestIssuesFor issuesFor) : super(issuesFor, 'link');

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final id = positional(args, 0, 'issue id');
    final candidate = opts['candidate'] as String?;
    final changeItem = opts['change-item'] as String?;
    if (args.dryRun) {
      issues.get(id);
      return preview(
        '[DRY RUN] Would link $id to '
        '${[?candidate, ?changeItem].join(' and ')}',
      );
    }
    final issue = await issues.link(
      id,
      candidate: candidate,
      changeItem: changeItem,
    );
    return done(
      issue,
      'Linked ${issue.id}: candidate ${issue.issue.candidate ?? '-'}, '
      'change items ${issue.issue.changeItems.isEmpty ? '-' : issue.issue.changeItems.join(', ')}',
    );
  }
}

String _day(DateTime? t) => t == null
    ? ''
    : '${t.year}-${t.month.toString().padLeft(2, '0')}-'
          '${t.day.toString().padLeft(2, '0')}';

// ─── GitHub reports (build_tom issues_in_quests.md § 7) ─────────────────────

/// The base of the commands on GitHub reports: they need a GitHub token.
abstract class _ReportExecutor extends _QuestIssueExecutor {
  _ReportExecutor(super.issuesFor, super.command, this.reports);

  /// The desk; null without a GitHub token.
  final ReportDeskFor? reports;

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final r = reports;
    if (r == null) {
      throw QuestIssueException(
        ':$command reaches GitHub: set GITHUB_TOKEN or configure '
        'issuekit: github_auth in buildkit_master.yaml',
      );
    }
    return runDesk(await r(args, issues), issues, args, opts);
  }

  Future<ToolResult> runDesk(
    ReportDesk desk,
    QuestIssueService issues,
    CliArgs args,
    Map<String, dynamic> opts,
  );
}

/// `issuekit :incoming [--quest <q>]`: the open reports not yet taken in.
class IncomingExecutor extends _ReportExecutor {
  IncomingExecutor(QuestIssuesFor issuesFor, ReportDeskFor? reports)
    : super(issuesFor, 'incoming', reports);

  @override
  Future<ToolResult> runDesk(desk, issues, args, opts) async {
    final quest = opts['quest'] as String?;
    if (quest != null) issues.records.quest(quest);
    final output = _outputSpec(opts['output'] as String?);
    if (output.error != null) return ToolResult.failure(output.error!);
    final reports = await desk.incoming(quest: quest);
    final skipped = desk.unreadable.isEmpty
        ? ''
        : '\nNot readable (skipped): ${desk.unreadable.join(', ')}';
    final records = [
      for (final x in reports)
        {
          'report': '${x.repo}#${x.report.number}',
          'quest': forwardedTo(x.report) ?? desk.intake.ownerOf(x.repo) ?? '-',
          'author': x.report.user.login,
          'title': x.report.title,
        },
    ];
    const columns = ['report', 'quest', 'author', 'title'];
    if (output.spec != null) {
      return _emitOutput(
        output.spec!,
        _renderRecords(records, columns, output.spec!.format),
        count: records.length,
        what: 'report(s)',
        dryRun: args.dryRun,
      );
    }
    if (records.isEmpty) {
      return preview('No incoming reports$skipped');
    }
    return preview(
      '${_renderRecords(records, columns, OutputFormat.plain).trimRight()}'
      '$skipped',
    );
  }
}

/// `issuekit :accept <owner>/<repo>#<n> [--quest] [--product] [--severity]`.
class AcceptExecutor extends _ReportExecutor {
  AcceptExecutor(QuestIssuesFor issuesFor, ReportDeskFor? reports)
    : super(issuesFor, 'accept', reports);

  @override
  Future<ToolResult> runDesk(desk, issues, args, opts) async {
    final ref = positional(args, 0, 'report (<owner>/<repo>#<number>)');
    if (args.dryRun) {
      return preview('[DRY RUN] Would accept $ref');
    }
    final r = await desk.accept(
      ref,
      quest: opts['quest'] as String?,
      product: opts['product'] as String?,
      severity: opts['severity'] as String?,
      by: actor(opts),
    );
    return done(
      r.issue,
      r.already
          ? '$ref was accepted as ${r.issue.id} already'
          : 'Accepted $ref as ${r.issue.id} (quest ${r.issue.quest}'
                '${r.issue.product == null ? '' : ', product ${r.issue.product}'})',
    );
  }
}

/// `issuekit :reject <owner>/<repo>#<n> --reason <text>`.
class RejectExecutor extends _ReportExecutor {
  RejectExecutor(QuestIssuesFor issuesFor, ReportDeskFor? reports)
    : super(issuesFor, 'reject', reports);

  @override
  Future<ToolResult> runDesk(desk, issues, args, opts) async {
    final ref = positional(args, 0, 'report (<owner>/<repo>#<number>)');
    final reason = opts['reason'] as String?;
    if (reason == null) {
      throw QuestIssueException('Missing required option: --reason');
    }
    if (args.dryRun) return preview('[DRY RUN] Would reject $ref');
    await desk.reject(ref, reason: reason);
    return preview('Rejected $ref');
  }
}

/// `issuekit :forward <owner>/<repo>#<n> --quest <q> [--analysis <file>]`:
/// the report forwarded to another quest (it arrived in the wrong one).
class ForwardExecutor extends _ReportExecutor {
  ForwardExecutor(QuestIssuesFor issuesFor, ReportDeskFor? reports)
    : super(issuesFor, 'forward', reports);

  @override
  Future<ToolResult> runDesk(desk, issues, args, opts) async {
    final ref = positional(args, 0, 'report (<owner>/<repo>#<number>)');
    final quest = opts['quest'] as String?;
    if (quest == null) {
      throw QuestIssueException('Name the quest it goes to (--quest)');
    }
    final analysisPath = opts['analysis'] as String?;
    String? analysis;
    if (analysisPath != null) {
      final file = File(analysisPath);
      if (!file.existsSync()) {
        throw QuestIssueException('No analysis file $analysisPath');
      }
      analysis = file.readAsStringSync();
    }
    if (args.dryRun) {
      issues.records.quest(quest);
      return preview('[DRY RUN] Would forward $ref to quest $quest');
    }
    final r = await desk.forward(ref, quest: quest, analysis: analysis);
    return preview(
      r.already
          ? '$ref was forwarded to quest ${r.quest} already'
          : 'Forwarded $ref to quest ${r.quest}',
    );
  }
}

/// `issuekit :mirror [--quest <q>]`: every report level with its item.
class MirrorExecutor extends _ReportExecutor {
  MirrorExecutor(QuestIssuesFor issuesFor, ReportDeskFor? reports)
    : super(issuesFor, 'mirror', reports);

  @override
  Future<ToolResult> runDesk(desk, issues, args, opts) async {
    final quest = opts['quest'] as String?;
    if (args.dryRun) {
      final n = issues
          .issues(quest: quest, includeArchived: true)
          .where((i) => i.issue.report != null)
          .length;
      return preview('[DRY RUN] Would bring $n report(s) level');
    }
    final r = await desk.issues.mirrorAll(quest: quest);
    final lines = [
      r.changed.isEmpty
          ? 'Every report is in step'
          : 'Mirrored ${r.changed.length} report(s): '
                '${r.changed.map((i) => i.id).join(', ')}',
      for (final f in r.failed) '${f.id}: ${f.mirrorNote}',
    ];
    final result = preview(lines.join('\n'));
    return r.failed.isEmpty ? result : ToolResult.failure(lines.join('\n'));
  }
}

// =============================================================================
// The migration of the old layout's issues (issues_in_quests.md § 8)
// =============================================================================

/// Gives the migration of the workspace [args] runs in; null when it cannot
/// reach GitHub (no token).
typedef MigrationFor =
    IssueMigration Function(CliArgs args, QuestIssueService issues);

/// The commands that work on issues: the first of them in a workspace whose
/// `issue_tracking:` has no `migrated:` runs the migration before its own
/// work.
const issueCommands = {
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
  'incoming',
  'accept',
  'reject',
  'mirror',
  'scan',
  'promote',
  'validate',
  'sync',
  'aggregate',
};

/// The `buildkit_master.yaml` of the workspace [args] runs in, when its
/// `issue_tracking:` names the old repositories and has no `migrated:`.
Future<File?> _unmigrated(CliArgs args) async {
  final root = _workspaceRoot(args);
  final master = File(p.join(root, 'buildkit_master.yaml'));
  if (!master.existsSync()) return null;
  final tracking = (await IssueKitConfig.load(root)).issueTracking;
  if (tracking == null || tracking.migrated != null) return null;
  return master;
}

/// Writes [report] to `_ai/workspaces/<workspace>.issues_migration.<yyyymmdd>.md`
/// of [issues]'s `_ai` (`<workspace>` the name of the workspace root's
/// folder, as `_ai/workspaces/<workspace>.yaml` is named); a later run of the
/// same day is appended. Answers the path.
String _writeMigrationReport(
  QuestIssueService issues,
  MigrationReport report,
  String workspaceRoot,
) {
  final t = report.at.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final file = File(
    p.join(
      issues.aiRoot,
      'workspaces',
      '${p.basename(p.normalize(p.absolute(workspaceRoot)))}'
          '.issues_migration.${t.year}${two(t.month)}${two(t.day)}.md',
    ),
  )..parent.createSync(recursive: true);
  final text = report.markdown();
  file.writeAsStringSync(
    file.existsSync()
        ? '${file.readAsStringSync().trimRight()}\n\n---\n\n$text'
        : text,
  );
  return file.path;
}

String _today() {
  final t = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)}';
}

/// Runs the migration once per process before the first command that works
/// on issues (build_tom `issues_in_quests.md` § 8): when the workspace's
/// `issue_tracking:` has no `migrated:` it migrates, writes the report and
/// `migrated: <date>`, and prints what it did. Without GitHub access it
/// says the migration is pending; a failure is printed and leaves the
/// marker unwritten, the command goes on either way. Under `-n` it prints
/// what a run would do.
class MigrationGate {
  MigrationGate(this.issuesFor, this.migration);

  final QuestIssuesFor issuesFor;
  final MigrationFor? migration;
  Future<void>? _done;

  Future<void> ensure(CliArgs args) => _done ??= _run(args);

  Future<void> _run(CliArgs args) async {
    final master = await _unmigrated(args);
    if (master == null) return;
    final make = migration;
    if (make == null) {
      print(
        'The issues of the old issue repository are not migrated into the '
        'quests yet: that needs a GitHub token (issuekit :migrate-issues).',
      );
      return;
    }
    try {
      final issues = issuesFor(args);
      final report = await make(args, issues).run(dryRun: args.dryRun);
      if (args.dryRun) {
        print(consoleLiteral(report.summary()));
        return;
      }
      final path = _writeMigrationReport(issues, report, _workspaceRoot(args));
      writeMigratedMarker(master, _today());
      print(
        '${consoleLiteral(report.summary())}\nReport: ${consoleLiteral(path)}',
      );
    } on Exception catch (e) {
      print(
        'The issues migration did not run ($e): run issuekit :migrate-issues',
      );
    }
  }
}

/// `issuekit :migrate-issues [-n] [--issue <n> --quest <q>]`: the issues of
/// the old issue repository with a test entry move into their quests, their
/// tests' ids in code with them; the report goes to
/// `_ai/workspaces/<workspace>.issues_migration.<yyyymmdd>.md`, and a full run writes
/// `migrated: <date>` under `issue_tracking:`.
class MigrateIssuesExecutor extends _QuestIssueExecutor {
  MigrateIssuesExecutor(QuestIssuesFor issuesFor, this.migration)
    : super(issuesFor, 'migrate-issues');

  final MigrationFor? migration;

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final make =
        migration ??
        (throw QuestIssueException(
          ':migrate-issues reaches GitHub: it needs a GitHub token',
        ));
    final root = _workspaceRoot(args);
    final master = File(p.join(root, 'buildkit_master.yaml'));
    if ((await IssueKitConfig.load(root)).issueTracking == null) {
      throw QuestIssueException(
        'No issuekit: issue_tracking: in buildkit_master.yaml: there are no '
        'old repositories to migrate',
      );
    }
    final issueOption = opts['issue'];
    final only = issueOption == null ? null : int.tryParse('$issueOption');
    if (issueOption != null && only == null) {
      throw QuestIssueException('--issue takes the old issue\'s number');
    }
    final quest = opts['quest'] as String?;
    if (quest != null && only == null) {
      throw QuestIssueException('--quest places one issue: give --issue');
    }
    final dryRun = args.flagFor('migrate-issues', 'dry-run');
    final report = await make(
      args,
      issues,
    ).run(dryRun: dryRun, only: only, quest: quest);
    if (dryRun) return preview('[DRY RUN] ${report.summary()}');
    final path = _writeMigrationReport(issues, report, _workspaceRoot(args));
    if (only == null) writeMigratedMarker(master, _today());
    return ToolResult(
      success: true,
      processedCount: report.migrated.length,
      itemResults: [
        ItemResult.success(
          path: path,
          name: ':migrate-issues',
          message: '${report.summary()}\nReport: $path',
        ),
      ],
    );
  }
}

// =============================================================================
// Export, snapshot and the incoming repositories' labels
// =============================================================================

/// The columns of `:export` in the table formats.
const _exportColumns = [
  'id',
  'status',
  'severity',
  'quest',
  'product',
  'title',
  'archived',
  'tags',
  'labels',
  'reporter',
  'report',
  'tests',
  'created',
  'updated',
];

/// [i] as `:export` writes it: the test entries a list of
/// `{project, module, ids}` for JSON ([structured]), else one
/// `<project>(<module>): <ids>` per entry.
Map<String, Object?> _exportRecord(QuestIssue i, {required bool structured}) {
  final x = i.issue;
  final report = x.report;
  return {
    'id': i.id,
    'status': i.status,
    'severity': x.effectiveSeverity.name,
    'quest': i.quest,
    'product': i.product,
    'title': i.item.headline,
    'archived': i.archived,
    'tags': i.item.tags,
    'labels': x.labels,
    'reporter': x.reporter?['login'] ?? x.reporter?['name'],
    'report': report == null
        ? null
        : report['url'] ?? '${report['repo']}#${report['number']}',
    'tests': structured
        ? [
            for (final t in x.tests)
              {
                'project': t['project'],
                'module': ?t['module'],
                'ids': t['ids'] ?? const [],
              },
          ]
        : [
            for (final t in x.tests)
              '${t['project']}${t['module'] == null ? '' : '(${t['module']})'}: '
                  '${((t['ids'] as List?) ?? const []).join(',')}',
          ],
    'created': i.item.created == null ? null : _day(i.item.created!),
    'updated': i.item.updated == null ? null : _day(i.item.updated!),
  };
}

/// `issuekit :export --output <format>[:<file>]`: the quests' issue items as
/// CSV, JSON, Markdown or plain text, one record per issue (its id, flow
/// status, severity, quest, product, title, archive state, tags, labels,
/// reporter, report, test entries and dates); filtered like `:list`
/// (`--quest`, `--product`, `--state`, `--severity`, `--tags`, `--all`,
/// `--archived`) and by a test entry's project (`--project`).
class ExportExecutor extends _QuestIssueExecutor {
  ExportExecutor(QuestIssuesFor issuesFor, {this.projects})
    : super(issuesFor, 'export');

  /// Resolves `--project` to a project id; null takes the value as given.
  final ProjectIdResolver? projects;

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final o = await _resolveProject(
      _optionsWithProject(args, command),
      projects,
    );
    final output = o['output'] as String?;
    if (output == null || output.trim().isEmpty) {
      throw QuestIssueException(
        'Missing required option: --output=<format> or '
        '--output=<format>:<file> (csv, json, md, plain)',
      );
    }
    final (:spec, :error) = _outputSpec(output);
    if (error != null) throw QuestIssueException(error);
    final state = o['state'] as String?;
    final severity = o['severity'] as String?;
    final product = o['product'] as String?;
    final project = o['project'] as String?;
    final tags = _splitTags(o['tags'] as String?);
    final all = o['all'] == true || o['archived'] == true;
    final facet = issues.facets.issue;
    final list = [
      for (final i in _issuesFor(issues, o))
        if ((state == null || i.status == state) &&
            (state != null || all || !facet.isEnd(i.status)) &&
            (severity == null || i.issue.effectiveSeverity.name == severity) &&
            (product == null || i.product == product) &&
            (project == null ||
                i.issue.tests.any((t) => t['project'] == project)) &&
            tags.every(i.item.tags.contains))
          i,
    ]..sort((a, b) => a.id.compareTo(b.id));
    final structured = spec!.format == OutputFormat.json;
    final records = [
      for (final i in list) _exportRecord(i, structured: structured),
    ];
    return _emitOutput(
      spec,
      _renderRecords(records, _exportColumns, spec.format),
      count: records.length,
      what: 'issue(s)',
      dryRun: args.dryRun,
    );
  }
}

/// `issuekit :snapshot [--output <folder>]`: every quest's issue items, live
/// and archived, as they are stored (each with its quest, product, file and
/// archive state), into one JSON file per run,
/// `<folder>/issues_<yyyymmdd>_<hhmm>.json`; the folder is `--output`, else
/// `snapshots/` of the tests clone (`issuekit: tests_clone:`).
class SnapshotExecutor extends _QuestIssueExecutor {
  SnapshotExecutor(
    QuestIssuesFor issuesFor, {
    this.testsClone,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now,
       super(issuesFor, 'snapshot');

  /// The local clone of the tests repository, or null.
  final String? testsClone;

  /// The time the file is named and stamped with.
  final DateTime Function() now;

  /// The format name a snapshot file carries.
  static const format = 'tom-issue-snapshot';

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final output = opts['output'] as String?;
    final folder = output != null && output.isNotEmpty
        ? output
        : testsClone == null
        ? null
        : p.join(testsClone!, 'snapshots');
    final list = issues.issues(includeArchived: true)
      ..sort((a, b) => a.id.compareTo(b.id));
    final at = now();
    String two(int v) => v.toString().padLeft(2, '0');
    final name =
        'issues_${at.year}${two(at.month)}${two(at.day)}_'
        '${two(at.hour)}${two(at.minute)}.json';
    if (folder == null) {
      return preview(
        'Snapshot of ${list.length} issue(s): no tests clone configured '
        '(issuekit: tests_clone: in buildkit_master.yaml) and no --output, '
        'nothing written.',
      );
    }
    final path = p.join(folder, name);
    if (args.dryRun) {
      return preview(
        '[DRY RUN] Would write a snapshot of ${list.length} issue(s) to $path',
      );
    }
    final records = issues.records;
    final doc = {
      'format': format,
      'format_version': 1,
      'exported_at': at.toUtc().toIso8601String(),
      'quests': [
        for (final q
            in records.quests.values.toList()
              ..sort((a, b) => a.id.compareTo(b.id)))
          {'id': q.id, 'key': q.key, 'products': q.products},
      ],
      'issues': [
        for (final i in list)
          {
            'quest': i.quest,
            'product': i.product,
            'archived': i.archived,
            'file': p.relative(i.file.path, from: issues.aiRoot),
            'item': i.item.toMap(),
          },
      ],
    };
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        '${JsonEncoder.withIndent('  ', (o) => o.toString()).convert(doc)}\n',
      );
    return ToolResult(
      success: true,
      processedCount: list.length,
      itemResults: [
        ItemResult.success(
          path: path,
          name: ':snapshot',
          message: 'Wrote a snapshot of ${list.length} issue(s) to $path',
        ),
      ],
    );
  }
}

/// `issuekit :init [--quest <q>] [--force]`: the labels the intake and the
/// mirror write (`tom-rejected`, `tom-status:<status>` per flow status) in
/// the quests' incoming repositories; `--force` sets the colour and
/// description of the labels that are there. Needs a GitHub token.
class InitExecutor extends _QuestIssueExecutor {
  InitExecutor(QuestIssuesFor issuesFor, this.reports)
    : super(issuesFor, 'init');

  final ReportDeskFor? reports;

  @override
  Future<ToolResult> run(issues, args, opts) async {
    final r =
        reports ??
        (throw QuestIssueException(
          ':init reaches GitHub: it needs a GitHub token',
        ));
    final desk = await r(args, issues);
    final quest = opts['quest'] as String?;
    if (quest != null) issues.records.quest(quest);
    final setups = await desk.initLabels(
      quest: quest,
      // `--force` is also a global option: tom_build_base's parser takes it
      // there wherever it stands.
      force: args.force || opts['force'] == true,
      dryRun: args.dryRun,
    );
    final verb = args.dryRun ? 'Would create' : 'Created';
    final lines = [
      if (setups.isEmpty)
        quest == null
            ? 'No quest has an incoming repository'
            : 'Quest $quest has no incoming repository',
      for (final s in setups)
        '${s.repo}: $verb ${s.created.length} label(s)'
            '${s.updated.isEmpty ? '' : ', ${args.dryRun ? 'would update' : 'updated'} ${s.updated.length}'}'
            ', ${s.kept.length} there already',
      if (desk.unreadable.isNotEmpty)
        'Not readable (skipped): ${desk.unreadable.join(', ')}',
    ];
    return ToolResult(
      success: true,
      processedCount: setups.length,
      itemResults: [
        ItemResult.success(
          path: 'init',
          name: ':init',
          message: lines.join('\n'),
        ),
      ],
    );
  }
}
