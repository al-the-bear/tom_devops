/// The GitHub side of the issues kept in the quests (build_tom
/// `issues_in_quests.md` § 7): the reports in the quests' incoming
/// repositories, taken in or rejected, and the mirror that keeps a report
/// level with its issue item.
library;

import 'package:tom_github_api/tom_github_api.dart';

import 'issue_flow.dart';
import 'issue_intake.dart';
import 'quest_issue_service.dart';

/// The label that marks an accepted report: `tom-issue:<id>`.
const String tomIssueLabelPrefix = 'tom-issue:';

/// The label of a rejected report.
const String tomRejectedLabel = 'tom-rejected';

/// The label that forwards a report to a quest: `tom-quest:<quest>`. The
/// report leaves its repository's quest's incoming reports and appears in
/// the named quest's, wherever its repository is.
const String tomQuestLabelPrefix = 'tom-quest:';

/// The mirror's status label: `tom-status:<status>`.
const String tomStatusLabelPrefix = 'tom-status:';

/// The line an accepted report's body gets.
String tomIssueBodyLine(String id, String quest) =>
    'Tom issue: $id (quest $quest)';

/// What [ReportDesk.initLabels] did in one repository.
typedef LabelSetup = ({
  String repo,
  List<String> created,
  List<String> updated,
  List<String> kept,
});

/// The colours of the `tom-status:` labels, by flow status; a status not
/// named here is grey.
const _statusColors = {
  'new': 'ededed',
  'analyzed': 'c5def5',
  'assigned': 'bfd4f2',
  'testing': 'fbca04',
  'verifying': 'd4c5f9',
  'resolved': '0e8a16',
  'blocked': 'e99695',
  'closed': '5319e7',
  'duplicate': 'cfd3d7',
  'wontfix': 'ffffff',
};

/// The labels the intake and the mirror write in an incoming repository:
/// [tomRejectedLabel], and `tom-status:<status>` for every status of the
/// issue flow [flow]; each with its colour and description. (`tom-issue:<id>`
/// names one issue and is created when a report is accepted.)
Map<String, ({String color, String description})> intakeLabels(
  FlowFacet flow,
) => {
  tomRejectedLabel: (
    color: 'b60205',
    description: 'A report rejected: not taken into a quest',
  ),
  for (final s in flow.statuses)
    '$tomStatusLabelPrefix${s.id}': (
      color: _statusColors[s.id] ?? 'cccccc',
      description: 'Tom issue status: ${s.label}',
    ),
};

/// The label names of [report].
Set<String> _labels(GitHubIssue report) => {
  for (final l in report.labels) l.name,
};

/// The quest [report] was forwarded to (its `tom-quest:` label), or null.
String? forwardedTo(GitHubIssue report) {
  for (final l in _labels(report)) {
    if (l.startsWith(tomQuestLabelPrefix)) {
      return l.substring(tomQuestLabelPrefix.length);
    }
  }
  return null;
}

/// The id [report] was accepted as (its `tom-issue:` label), or null.
String? acceptedId(GitHubIssue report) {
  for (final l in _labels(report)) {
    if (l.startsWith(tomIssueLabelPrefix)) {
      return l.substring(tomIssueLabelPrefix.length);
    }
  }
  return null;
}

/// Keeps a report level with its issue item through the GitHub API.
class GitHubReportMirror implements ReportMirror {
  GitHubReportMirror(this.client, this.facets, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final GitHubApiClient client;
  final FlowFacets facets;
  final DateTime Function() _clock;

  /// Sets the report's `tom-status:<status>` (replacing the previous one),
  /// closes it with the closing comment when the flow is at an end or the
  /// issue is archived, reopens it with a comment otherwise. Labels it did
  /// not write stay. Answers the `issue.mirror` record to write, or null
  /// when the report and the record were in step already.
  @override
  Future<Map<String, Object?>?> mirror(QuestIssue issue, {String? note}) async {
    final ref = _ref(issue);
    if (ref == null) return null;
    final report = await client.getIssue(
      repoSlug: ref.repo,
      number: ref.number,
    );
    final status = issue.status;
    final label = '$tomStatusLabelPrefix$status';
    final labels = _labels(report);
    var changed = false;
    for (final l in labels) {
      if (l.startsWith(tomStatusLabelPrefix) && l != label) {
        await client.removeLabelFromIssue(
          repoSlug: ref.repo,
          issueNumber: ref.number,
          label: l,
        );
        changed = true;
      }
    }
    if (!labels.contains(label)) {
      await client.addLabelsToIssue(
        repoSlug: ref.repo,
        issueNumber: ref.number,
        labels: [label],
      );
      changed = true;
    }
    final wantOpen = !issue.archived && !facets.issue.isEnd(status);
    final isOpen = report.state == 'open';
    if (wantOpen && !isOpen) {
      await client.addComment(
        repoSlug: ref.repo,
        issueNumber: ref.number,
        body: _reopenComment(issue, note),
      );
      await client.reopenIssue(repoSlug: ref.repo, number: ref.number);
      changed = true;
    } else if (!wantOpen && isOpen) {
      await client.addComment(
        repoSlug: ref.repo,
        issueNumber: ref.number,
        body: _closingComment(issue, note),
      );
      await client.closeIssue(repoSlug: ref.repo, number: ref.number);
      changed = true;
    }
    if (!changed && issue.issue.mirror?['status'] == status) return null;
    return {'status': status, 'at': flowMoment(_clock())};
  }

  /// Moves the report's `tom-issue:` label and body line from [oldId] to the
  /// issue's id.
  @override
  Future<void> relabel(String oldId, QuestIssue issue) async {
    final ref = _ref(issue);
    if (ref == null) return;
    final report = await client.getIssue(
      repoSlug: ref.repo,
      number: ref.number,
    );
    final old = '$tomIssueLabelPrefix$oldId';
    if (_labels(report).contains(old)) {
      await client.removeLabelFromIssue(
        repoSlug: ref.repo,
        issueNumber: ref.number,
        label: old,
      );
    }
    await client.addLabelsToIssue(
      repoSlug: ref.repo,
      issueNumber: ref.number,
      labels: ['$tomIssueLabelPrefix${issue.id}'],
    );
    final body = report.body ?? '';
    final oldLine = tomIssueBodyLine(oldId, issue.quest);
    if (body.contains(oldLine)) {
      await client.updateIssue(
        repoSlug: ref.repo,
        number: ref.number,
        body: body.replaceAll(oldLine, tomIssueBodyLine(issue.id, issue.quest)),
      );
    }
  }

  static ReportRef? _ref(QuestIssue issue) {
    final report = issue.issue.report;
    final repo = report?['repo'];
    final number = report?['number'];
    if (repo is! String || number is! int) return null;
    return (repo: repo, number: number);
  }

  String _closingComment(QuestIssue issue, String? note) {
    final x = issue.issue;
    final why = switch (issue.status) {
      'duplicate' => 'as a duplicate of `${x.duplicateOf}`',
      'wontfix' => 'as not to be fixed',
      _ when issue.archived && !facets.issue.isEnd(issue.status) =>
        'as archived',
      _ => 'as fixed',
    };
    return [
      'Closed $why (Tom issue `${issue.id}`, quest ${issue.quest}).',
      if (issue.status == 'closed' && x.resolution != null)
        'Resolution: ${x.resolution}',
      if (note != null && note.trim().isNotEmpty) note.trim(),
    ].join('\n\n');
  }

  String _reopenComment(QuestIssue issue, String? note) => [
    'Reopened (Tom issue `${issue.id}`, quest ${issue.quest}).',
    if (note != null && note.trim().isNotEmpty) note.trim(),
  ].join('\n\n');
}

/// One open report not yet taken in.
typedef IncomingReport = ({String repo, GitHubIssue report});

/// The reports in the quests' incoming repositories: listed, accepted into
/// the owning quest, rejected.
class ReportDesk {
  ReportDesk({
    required this.client,
    required this.issues,
    required this.intake,
  });

  final GitHubApiClient client;
  final QuestIssueService issues;
  final IssueIntake intake;

  /// The repositories the last listing could not read (not found, or not
  /// readable with the token), skipped.
  final List<String> unreadable = [];

  /// The open reports of [repo], or null (and [repo] in [unreadable]) when it
  /// cannot be read.
  Future<List<GitHubIssue>?> _open(String repo) async {
    try {
      return await client.listAllIssues(repoSlug: repo, state: 'open');
    } on GitHubNotFoundException {
      unreadable.add(repo);
      return null;
    } on GitHubAuthException {
      unreadable.add(repo);
      return null;
    }
  }

  /// The open reports of [quest]'s incoming repositories (every quest's when
  /// null) that are neither accepted nor rejected, and those forwarded to it
  /// (`tom-quest:<quest>`) from any repository of `repos.yaml`. A report
  /// forwarded to another quest leaves its repository's quest.
  Future<List<IncomingReport>> incoming({String? quest}) async {
    final repos = quest == null
        ? {for (final r in intake.byQuest.values) ...r}
        : (intake.byQuest[quest] ?? const <String>{});
    final out = <IncomingReport>[];
    bool open(GitHubIssue report) =>
        !_labels(report).contains(tomRejectedLabel) &&
        acceptedId(report) == null;
    for (final repo in repos.toList()..sort()) {
      for (final report in await _open(repo) ?? const <GitHubIssue>[]) {
        if (!open(report)) continue;
        final to = forwardedTo(report);
        if (quest != null && to != null && to != quest) continue;
        out.add((repo: repo, report: report));
      }
    }
    // Forwarded here from repositories the quest does not take in: one
    // listing per repository, filtered by the label on GitHub's side.
    for (final repo in (intake.known.difference(repos)).toList()..sort()) {
      final forwarded = quest == null
          ? (await _open(repo) ?? const <GitHubIssue>[]).where(
              (r) => forwardedTo(r) != null,
            )
          : await _labelled(repo, '$tomQuestLabelPrefix$quest');
      for (final report in forwarded) {
        if (open(report)) out.add((repo: repo, report: report));
      }
    }
    return out;
  }

  /// The open reports of [repo] carrying [label]; none when it cannot be read.
  Future<List<GitHubIssue>> _labelled(String repo, String label) async {
    try {
      return await client.listAllIssues(
        repoSlug: repo,
        state: 'open',
        labels: [label],
      );
    } on GitHubNotFoundException {
      return const [];
    } on GitHubAuthException {
      return const [];
    }
  }

  /// Forwards report [ref] to [quest] (it arrived in the wrong quest): the
  /// label `tom-quest:<quest>` (replacing an earlier one) and a comment naming
  /// the quest, with [analysis] (Markdown) when given. The report leaves its
  /// repository's quest's incoming reports and appears in [quest]'s; Accept
  /// there takes it into [quest]. An accepted, rejected or closed report is
  /// refused; one forwarded to [quest] already answers `already`.
  Future<({String quest, bool already})> forward(
    String ref, {
    required String quest,
    String? analysis,
  }) async {
    final r =
        parseReportRef(ref) ??
        (throw QuestIssueException(
          '"$ref" is no report: give <owner>/<repo>#<number>',
        ));
    issues.records.quest(quest);
    final report = await client.getIssue(repoSlug: r.repo, number: r.number);
    final accepted = acceptedId(report);
    if (accepted != null) {
      throw QuestIssueException(
        '$ref was accepted as $accepted already: move the issue item instead '
        '(:move-issue)',
      );
    }
    if (_labels(report).contains(tomRejectedLabel)) {
      throw QuestIssueException('$ref was rejected ($tomRejectedLabel)');
    }
    if (report.state == 'closed') {
      throw QuestIssueException('$ref is closed: reopen it to forward it');
    }
    final before = forwardedTo(report);
    if (before == quest) return (quest: quest, already: true);
    for (final l in _labels(report)) {
      if (l.startsWith(tomQuestLabelPrefix)) {
        await client.removeLabelFromIssue(
          repoSlug: r.repo,
          issueNumber: r.number,
          label: l,
        );
      }
    }
    await client.addLabelsToIssue(
      repoSlug: r.repo,
      issueNumber: r.number,
      labels: ['$tomQuestLabelPrefix$quest'],
    );
    final text = analysis?.trim() ?? '';
    await client.addComment(
      repoSlug: r.repo,
      issueNumber: r.number,
      body: [
        'Forwarded to quest $quest for its evaluation'
            '${before == null ? '' : ' (before: quest $before)'}.',
        if (text.isNotEmpty)
          '<details><summary>The analysis</summary>\n\n$text\n\n</details>',
      ].join('\n\n'),
    );
    return (quest: quest, already: false);
  }

  /// Takes report [ref] (`<owner>/<repo>#<n>`) in: the issue item in the
  /// owning quest ([quest], else the quest it was forwarded to, else the
  /// quest that takes the repository in) and
  /// product ([product], else the one whose projects the repository holds),
  /// then the report labelled `tom-issue:<id>`, the body line appended and
  /// *Accepted as* commented. A report that carries `tom-issue:<id>` answers
  /// that id and changes nothing (`already`).
  Future<({QuestIssue issue, bool already})> accept(
    String ref, {
    String? quest,
    String? product,
    String? severity,
    FlowActor by = FlowActor.user,
  }) async {
    final r =
        parseReportRef(ref) ??
        (throw QuestIssueException(
          '"$ref" is no report: give <owner>/<repo>#<number>',
        ));
    final report = await client.getIssue(repoSlug: r.repo, number: r.number);
    final accepted = acceptedId(report);
    if (accepted != null) {
      return (issue: issues.get(accepted), already: true);
    }
    if (_labels(report).contains(tomRejectedLabel)) {
      throw QuestIssueException(
        '$ref was rejected ($tomRejectedLabel): remove the label to accept it',
      );
    }
    var issue = _itemOf(r);
    if (issue == null) {
      final owner = quest ?? forwardedTo(report) ?? intake.ownerOf(r.repo);
      if (owner == null) {
        final claims = intake.claims[r.repo];
        throw QuestIssueException(
          claims == null
              ? 'No quest takes in ${r.repo}: give --quest, or add it to a '
                    'quest\'s issue_intake'
              : '${r.repo} is claimed by ${claims.join(' and ')}: give --quest',
        );
      }
      final products = intake.productsIn(owner, r.repo);
      final chosen =
          product ??
          switch (products.length) {
            0 => null,
            1 => products.single,
            _ => throw QuestIssueException(
              '${r.repo} holds projects of the products '
              '${(products.toList()..sort()).join(', ')} of quest $owner: '
              'give --product',
            ),
          };
      final login = report.user.login;
      issue = await issues.create(
        quest: owner,
        product: chosen,
        title: report.title,
        description: _quote(report),
        severity: severity,
        reporterLogin: login,
        report: {'repo': r.repo, 'number': r.number, 'url': report.htmlUrl},
        author: 'issuekit',
        by: by,
      );
    }
    await client.addLabelsToIssue(
      repoSlug: r.repo,
      issueNumber: r.number,
      labels: ['$tomIssueLabelPrefix${issue.id}'],
    );
    final line = tomIssueBodyLine(issue.id, issue.quest);
    final body = report.body ?? '';
    if (!body.contains(line)) {
      await client.updateIssue(
        repoSlug: r.repo,
        number: r.number,
        body: body.trim().isEmpty ? line : '${body.trimRight()}\n\n$line',
      );
    }
    await client.addComment(
      repoSlug: r.repo,
      issueNumber: r.number,
      body: 'Accepted as `${issue.id}` (quest ${issue.quest}).',
    );
    return (issue: await issues.mirrorOne(issue.id), already: false);
  }

  /// Rejects report [ref]: the reason commented, `tom-rejected` labelled, the
  /// report closed. An accepted report is refused.
  Future<void> reject(String ref, {required String reason}) async {
    final r =
        parseReportRef(ref) ??
        (throw QuestIssueException(
          '"$ref" is no report: give <owner>/<repo>#<number>',
        ));
    if (reason.trim().isEmpty) {
      throw QuestIssueException('A rejection names its reason (--reason)');
    }
    final report = await client.getIssue(repoSlug: r.repo, number: r.number);
    final accepted = acceptedId(report);
    if (accepted != null) {
      throw QuestIssueException(
        '$ref was accepted as $accepted: close the issue item instead',
      );
    }
    await client.addComment(
      repoSlug: r.repo,
      issueNumber: r.number,
      body: 'Rejected: ${reason.trim()}',
    );
    await client.addLabelsToIssue(
      repoSlug: r.repo,
      issueNumber: r.number,
      labels: [tomRejectedLabel],
    );
    await client.closeIssue(repoSlug: r.repo, number: r.number);
  }

  /// The repositories of `repos.yaml` that no quest takes in but that hold
  /// open reports, with their number.
  Future<Map<String, int>> unowned() async {
    final claims = intake.claims;
    final out = <String, int>{};
    for (final repo in intake.known.toList()..sort()) {
      if (claims.containsKey(repo)) continue;
      final open = await _open(repo);
      if (open != null && open.isNotEmpty) out[repo] = open.length;
    }
    return out;
  }

  /// Creates the labels the intake and the mirror write — [tomRejectedLabel]
  /// and one `tom-status:<status>` per status of the issue flow
  /// ([intakeLabels]) — in the incoming repositories of [quest] (every
  /// quest's when null). A label that is there is kept, with [force] its
  /// colour and description are set; under [dryRun] nothing is written. A
  /// repository that cannot be read is skipped and named in [unreadable].
  Future<List<LabelSetup>> initLabels({
    String? quest,
    bool force = false,
    bool dryRun = false,
  }) async {
    final repos = quest == null
        ? {for (final r in intake.byQuest.values) ...r}
        : (intake.byQuest[quest] ?? const <String>{});
    final wanted = intakeLabels(issues.facets.issue);
    final out = <LabelSetup>[];
    for (final repo in repos.toList()..sort()) {
      final Map<String, GitHubLabel> existing;
      try {
        existing = {
          for (final l in await client.listLabels(repoSlug: repo)) l.name: l,
        };
      } on GitHubNotFoundException {
        unreadable.add(repo);
        continue;
      } on GitHubAuthException {
        unreadable.add(repo);
        continue;
      }
      final created = <String>[];
      final updated = <String>[];
      final kept = <String>[];
      for (final MapEntry(key: name, value: look) in wanted.entries) {
        final there = existing[name];
        if (there == null) {
          if (!dryRun) {
            await client.createLabel(
              repoSlug: repo,
              name: name,
              color: look.color,
              description: look.description,
            );
          }
          created.add(name);
        } else if (force &&
            (there.color != look.color ||
                there.description != look.description)) {
          if (!dryRun) {
            await client.updateLabel(
              repoSlug: repo,
              name: name,
              color: look.color,
              description: look.description,
            );
          }
          updated.add(name);
        } else {
          kept.add(name);
        }
      }
      out.add((repo: repo, created: created, updated: updated, kept: kept));
    }
    return out;
  }

  QuestIssue? _itemOf(ReportRef r) {
    for (final i in issues.issues(includeArchived: true)) {
      final report = i.issue.report;
      if (report?['repo'] == r.repo && report?['number'] == r.number) return i;
    }
    return null;
  }

  static String _quote(GitHubIssue report) {
    final body = (report.body ?? '').trim();
    return [
      if (body.isNotEmpty)
        body.split('\n').map((l) => l.isEmpty ? '>' : '> $l').join('\n'),
      'Reported by @${report.user.login} in ${report.htmlUrl}',
    ].join('\n\n');
  }
}
