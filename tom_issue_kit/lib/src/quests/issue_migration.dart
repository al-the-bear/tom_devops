/// The migration of the old layout's issues into the quests (build_tom
/// `issues_in_quests.md` § 8): the issues of the issue repository that have
/// a test entry in the tests repository become issue items of the quest that
/// owns their projects, and their tests' ids in code take the new ids.
///
/// It runs once per workspace: `issuekit :migrate-issues`, started by the
/// first command that works on issues while `issuekit: issue_tracking:` of
/// `buildkit_master.yaml` has no `migrated:` entry, and by the extension's
/// `_ai` format migration step `issues-into-quests`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_github_api/tom_github_api.dart';

import '../services/test_scanner.dart';
import 'issue_ids.dart';
import 'issue_intake.dart';
import 'quest_issue_service.dart';
import 'report_desk.dart'
    show acceptedId, tomIssueBodyLine, tomIssueLabelPrefix;

/// The state labels of the old issue repository, mapped 1:1 to the flow's
/// statuses (a closed GitHub issue is `closed`).
const _stateLabels = {
  'new',
  'analyzed',
  'assigned',
  'testing',
  'verifying',
  'resolved',
  'blocked',
};

/// The title of an old test entry: `[<PROJECT_ID>-<issue number>] ...`.
final _entryTitle = RegExp(r'^\[([A-Z][A-Z0-9]*)-(\d+)\]');

/// One old test entry: the project and module an issue concerns.
class OldTestEntry {
  const OldTestEntry(this.entry, this.project, this.module);

  /// The entry in the tests repository.
  final GitHubIssue entry;

  /// Its project id (the title's prefix).
  final String project;

  /// Its module (`module:` label), or null.
  final String? module;
}

/// An issue migrated: its old number, its new id and quest.
typedef MigratedIssue = ({
  int number,
  String title,
  String id,
  String quest,
  String? product,
  String status,
  bool archived,
});

/// An issue left as it was, and why.
typedef LeftIssue = ({int number, String title, String reason});

/// A test id rewritten in code.
typedef RewrittenTestId = ({String file, int line, String from, String to});

/// What a migration did (or, under a dry run, would do).
class MigrationReport {
  MigrationReport({
    required this.issuesRepo,
    required this.testsRepo,
    required this.at,
    required this.dryRun,
  });

  final String issuesRepo;
  final String testsRepo;
  final DateTime at;
  final bool dryRun;
  final migrated = <MigratedIssue>[];
  final left = <LeftIssue>[];
  final rewritten = <RewrittenTestId>[];

  /// The issues already migrated before this run (their `tom-issue:` label).
  final alreadyMigrated = <int>[];

  bool get isEmpty => migrated.isEmpty && left.isEmpty;

  /// The report as Markdown (`_ai/workspaces/<workspace>.issues_migration.<yyyymmdd>.md`).
  String markdown() {
    final b = StringBuffer()
      ..writeln('# Issues migration ${_day(at)}${dryRun ? ' (dry run)' : ''}')
      ..writeln()
      ..writeln(
        'The issues of `$issuesRepo` with a test entry in `$testsRepo` moved '
        'into the quests (build_tom `issues_in_quests.md` § 8).',
      )
      ..writeln();
    if (isEmpty && alreadyMigrated.isEmpty) {
      b.writeln('Nothing to migrate: `$issuesRepo` holds no issues.');
      return b.toString();
    }
    b
      ..writeln('## Migrated (${migrated.length})')
      ..writeln();
    if (migrated.isEmpty) {
      b.writeln('None.');
    } else {
      b
        ..writeln('| Old | New id | Quest | Status | Title |')
        ..writeln('| --- | --- | --- | --- | --- |');
      for (final m in migrated) {
        b.writeln(
          '| #${m.number} | `${m.id}` | ${m.quest}'
          '${m.product == null ? '' : ' (${m.product})'} | ${m.status}'
          '${m.archived ? ' (archived)' : ''} | ${_cell(m.title)} |',
        );
      }
    }
    b
      ..writeln()
      ..writeln('## Left (${left.length})')
      ..writeln();
    if (left.isEmpty) {
      b.writeln('None.');
    } else {
      b
        ..writeln('| Old | Title | Why |')
        ..writeln('| --- | --- | --- |');
      for (final l in left) {
        b.writeln('| #${l.number} | ${_cell(l.title)} | ${_cell(l.reason)} |');
      }
    }
    b
      ..writeln()
      ..writeln('## Test ids rewritten (${rewritten.length})')
      ..writeln();
    if (rewritten.isEmpty) {
      b.writeln('None.');
    } else {
      b
        ..writeln('| File | Line | Old | New |')
        ..writeln('| --- | --- | --- | --- |');
      for (final r in rewritten) {
        b.writeln('| `${r.file}` | ${r.line} | `${r.from}` | `${r.to}` |');
      }
    }
    if (alreadyMigrated.isNotEmpty) {
      b
        ..writeln()
        ..writeln(
          'Migrated before: ${alreadyMigrated.map((n) => '#$n').join(', ')}.',
        );
    }
    return b.toString();
  }

  /// One line per part, for the console.
  String summary() => [
    if (isEmpty && alreadyMigrated.isEmpty)
      'Issues migration: nothing to migrate ($issuesRepo holds no issues)'
    else
      'Issues migration${dryRun ? ' (dry run)' : ''}: '
          '${migrated.length} migrated, ${left.length} left, '
          '${rewritten.length} test id(s) rewritten',
    for (final m in migrated)
      '  #${m.number} → ${m.id} (quest ${m.quest}, ${m.status}'
          '${m.archived ? ', archived' : ''})',
    for (final l in left) '  #${l.number} left: ${l.reason}',
  ].join('\n');

  static String _cell(String text) => text.replaceAll('|', r'\|');
}

String _day(DateTime t) {
  final l = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)}';
}

/// Migrates the old layout's issues into the quests.
class IssueMigration {
  IssueMigration({
    required this.client,
    required this.issuesRepo,
    required this.testsRepo,
    required this.issues,
    required this.workspaceRoot,
    required this.projectFolders,
    TestScanner? scanner,
    DateTime Function()? clock,
  }) : scanner = scanner ?? TestScanner(),
       _clock = clock ?? DateTime.now;

  final GitHubApiClient client;

  /// The old issue repository, `<owner>/<repo>`.
  final String issuesRepo;

  /// The old tests repository, `<owner>/<repo>`.
  final String testsRepo;

  final QuestIssueService issues;

  /// The workspace whose `repos.yaml` and projects are read.
  final String workspaceRoot;

  /// Each project's folder by its `project_id`.
  final ProjectFolders projectFolders;

  final TestScanner scanner;
  final DateTime Function() _clock;

  /// Migrates every issue of [issuesRepo] that has a test entry and is not
  /// migrated yet; with [only] just that issue, into [quest] when given (an
  /// issue whose quest is not unique). Under [dryRun] nothing is written.
  Future<MigrationReport> run({
    bool dryRun = false,
    int? only,
    String? quest,
  }) async {
    final report = MigrationReport(
      issuesRepo: issuesRepo,
      testsRepo: testsRepo,
      at: _clock(),
      dryRun: dryRun,
    );
    final old = await client.listAllIssues(repoSlug: issuesRepo, state: 'all');
    final entries = <int, List<OldTestEntry>>{};
    for (final e in await client.listAllIssues(
      repoSlug: testsRepo,
      state: 'all',
    )) {
      final m = _entryTitle.firstMatch(e.title);
      if (m == null) continue;
      String? module;
      for (final l in e.labels) {
        if (l.name.startsWith('module:')) module = l.name.substring(7);
      }
      (entries[int.parse(m.group(2)!)] ??= []).add(
        OldTestEntry(e, m.group(1)!, module),
      );
    }
    if (only != null && !old.any((i) => i.number == only)) {
      throw QuestIssueException('$issuesRepo has no issue #$only');
    }
    final folders = entries.isEmpty
        ? const <String, String>{}
        : await projectFolders();
    final repos = ReposMap.load(workspaceRoot);
    // Ids allocated in this run (a dry run writes none, so it remembers them).
    final allocated = <String>[];

    for (final issue in old..sort((a, b) => a.number.compareTo(b.number))) {
      if (only != null && issue.number != only) continue;
      if (acceptedId(issue) != null) {
        report.alreadyMigrated.add(issue.number);
        continue;
      }
      final its = entries[issue.number] ?? const [];
      if (its.isEmpty) {
        report.left.add((
          number: issue.number,
          title: issue.title,
          reason:
              'no test entry: stays an open report in $issuesRepo, an '
              'incoming repository no quest takes in until one adds it',
        ));
        continue;
      }
      final owners = quest != null ? {quest} : _owners(its, folders, repos);
      if (owners.length != 1) {
        report.left.add((
          number: issue.number,
          title: issue.title,
          reason: owners.isEmpty
              ? 'no quest owns ${_projects(its)} (a product listing the '
                    'project or the repository holding it): place it with '
                    '`:migrate-issues --issue ${issue.number} --quest <quest>`'
              : 'quest not unique (${(owners.toList()..sort()).join(', ')}): '
                    'place it with `:migrate-issues --issue ${issue.number} '
                    '--quest <quest>`',
        ));
        continue;
      }
      final owner = owners.single;
      final record = issues.records.quest(owner);
      final productsHit = {
        for (final MapEntry(key: product, value: ids)
            in record.productProjects.entries)
          if (its.any((e) => ids.contains(e.project))) product,
      };
      final product = productsHit.length == 1 ? productsHit.single : null;
      final status = _status(issue);
      final archived = issue.state == 'closed';
      final labels = [
        for (final l in issue.labels.map((l) => l.name))
          if (!_stateLabels.contains(l) &&
              !l.startsWith('severity:') &&
              !l.startsWith('project:') &&
              !l.startsWith('module:') &&
              !l.startsWith('tom-') &&
              l != 'stub')
            l,
      ];
      String? severity;
      for (final l in issue.labels.map((l) => l.name)) {
        if (l.startsWith('severity:')) severity = l.substring(9);
      }
      final oldIds = [for (final e in its) '${e.project}-${issue.number}'];
      final String id;
      if (dryRun) {
        id = allocateIssueId(record.key!, issue.createdAt, [
          ...issues.idsOf(owner),
          ...allocated,
        ]);
      } else {
        id = (await issues.importMigrated(
          quest: owner,
          product: product,
          title: issue.title,
          description: issue.body,
          severity: severity,
          labels: labels,
          reporterLogin: issue.user.login,
          createdAt: issue.createdAt,
          status: status,
          archived: archived,
          tests: [
            for (final e in its) {'project': e.project, 'module': ?e.module},
          ],
          migratedFrom: {
            'repo': issuesRepo,
            'number': issue.number,
            'ids': oldIds,
          },
        )).id;
      }
      allocated.add(id);
      report.migrated.add((
        number: issue.number,
        title: issue.title,
        id: id,
        quest: owner,
        product: product,
        status: status,
        archived: archived,
      ));
      final idsByProject = _rewrite(
        issue.number,
        id,
        its,
        folders,
        report,
        dryRun: dryRun,
      );
      if (dryRun) continue;
      if (idsByProject.isNotEmpty) {
        await issues.recordScan(id, idsByProject, _clock());
      }
      await _markOld(issue, id, owner);
      for (final e in its) {
        await client.addComment(
          repoSlug: testsRepo,
          issueNumber: e.entry.number,
          body:
              'Migrated: the test entry of ${e.project} is part of the issue '
              '`$id` (quest $owner) now.',
        );
        if (e.entry.state != 'closed') {
          await client.closeIssue(repoSlug: testsRepo, number: e.entry.number);
        }
      }
    }
    return report;
  }

  /// The quests that own the projects of [entries]: those whose product
  /// lists a project; for a project no product lists, those whose
  /// `repositories` hold the project's repository.
  Set<String> _owners(
    List<OldTestEntry> entries,
    Map<String, String> folders,
    ReposMap? repos,
  ) {
    final records = issues.records.quests.values;
    final out = <String>{};
    for (final e in entries) {
      final byProduct = {
        for (final q in records)
          if (q.productProjects.values.any((ids) => ids.contains(e.project)))
            q.id,
      };
      if (byProduct.isNotEmpty) {
        out.addAll(byProduct);
        continue;
      }
      final folder = folders[e.project];
      final repo = folder == null ? null : repos?.entryOf(folder)?.path;
      if (repo == null) continue;
      out.addAll({
        for (final q in records)
          if (q.repositories.contains(repo)) q.id,
      });
    }
    return out;
  }

  static String _projects(List<OldTestEntry> entries) =>
      entries.map((e) => e.project).toSet().join(', ');

  /// The flow status of old [issue]: `closed` when it is closed, else its
  /// state label (`new` without one).
  static String _status(GitHubIssue issue) {
    if (issue.state == 'closed') return 'closed';
    for (final l in issue.labels.map((l) => l.name)) {
      if (_stateLabels.contains(l)) return l;
    }
    return 'new';
  }

  /// Rewrites the old test ids of issue [number] in the projects of
  /// [entries] (`<P>-<n>` → [id], `<P>-<n>-<part>` → `<id>-<part>`, a part
  /// two projects share `<id>-<P>-<part>` in all but the first); answers the
  /// new full and stub ids per project.
  Map<String, List<String>> _rewrite(
    int number,
    String id,
    List<OldTestEntry> entries,
    Map<String, String> folders,
    MigrationReport report, {
    required bool dryRun,
  }) {
    final projects = entries.map((e) => e.project).toSet().toList()..sort();
    final found = <String, List<TestIdMatch>>{};
    final partProjects = <String, List<String>>{};
    for (final project in projects) {
      final folder = folders[project];
      if (folder == null) continue;
      final mine = [
        for (final m in scanner.scanProject(folder))
          if (!m.isIssueLinked &&
              m.prefix == project &&
              (m.part == '$number' || m.part.startsWith('$number-')))
            m,
      ];
      found[project] = mine;
      for (final m in mine) {
        if (m.part == '$number') continue;
        final rest = m.part.substring('$number-'.length);
        final holders = partProjects[rest] ??= [];
        if (!holders.contains(project)) holders.add(project);
      }
    }
    final out = <String, List<String>>{};
    for (final MapEntry(key: project, value: mine) in found.entries) {
      final byFile = <String, List<(TestIdMatch, String)>>{};
      for (final m in mine) {
        final String to;
        if (m.part == '$number') {
          to = id;
        } else {
          final rest = m.part.substring('$number-'.length);
          to = partProjects[rest]!.first == project
              ? '$id-$rest'
              : '$id-$project-$rest';
        }
        (byFile[m.filePath] ??= []).add((m, to));
        (out[project] ??= []).add(to);
        report.rewritten.add((
          file: p.relative(m.filePath, from: workspaceRoot),
          line: m.line,
          from: m.testId,
          to: to,
        ));
      }
      if (dryRun) continue;
      for (final MapEntry(key: path, value: changes) in byFile.entries) {
        final file = File(path);
        var text = file.readAsStringSync();
        for (final (m, to) in changes) {
          text = rewriteTestId(text, m.lines, m.testId, to);
        }
        file.writeAsStringSync(text);
      }
    }
    return out;
  }

  /// Labels the old issue `tom-issue:<id>`, appends the body line and
  /// comments, as an accepted report is marked.
  Future<void> _markOld(GitHubIssue issue, String id, String quest) async {
    await client.addLabelsToIssue(
      repoSlug: issuesRepo,
      issueNumber: issue.number,
      labels: ['$tomIssueLabelPrefix$id'],
    );
    final line = tomIssueBodyLine(id, quest);
    final body = issue.body ?? '';
    if (!body.contains(line)) {
      await client.updateIssue(
        repoSlug: issuesRepo,
        number: issue.number,
        body: body.trim().isEmpty ? line : '${body.trimRight()}\n\n$line',
      );
    }
    await client.addComment(
      repoSlug: issuesRepo,
      issueNumber: issue.number,
      body: 'Migrated into the quests as `$id` (quest $quest).',
    );
  }
}
