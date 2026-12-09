/// The incoming repositories of the quests (build_tom `issues_in_quests.md`
/// § 7.1): the GitHub repositories whose reports each quest takes in.
///
/// By default a quest takes in the repositories (the `origin` of their
/// `repos.yaml` entries) that hold the projects of its products; its record's
/// `issue_intake: {add, exclude}` adds and removes repositories. A repository
/// is an incoming repository of at most one quest.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart'
    show ReposManifest, ReposManifestException;

import 'quest_records.dart';

/// Gives a project's absolute folder by its `project_id`, for every project
/// of the workspace; called only when a quest's product lists projects.
typedef ProjectFolders = Future<Map<String, String>> Function();

/// The `<owner>/<repo>` of a GitHub [url] (`git@github.com:o/r.git`,
/// `https://github.com/o/r[.git]`), or null for another host.
String? githubSlug(String url) {
  final m = RegExp(
    r'^(?:git@github\.com:|https://github\.com/)([^/\s]+)/([^/\s]+?)(?:\.git)?/?$',
  ).firstMatch(url.trim());
  return m == null ? null : '${m.group(1)}/${m.group(2)}';
}

/// A report reference `<owner>/<repo>#<number>`.
typedef ReportRef = ({String repo, int number});

/// Parses `<owner>/<repo>#<number>`, or null.
ReportRef? parseReportRef(String ref) {
  final m = RegExp(r'^([^/\s#]+/[^/\s#]+)#(\d+)$').firstMatch(ref.trim());
  return m == null ? null : (repo: m.group(1)!, number: int.parse(m.group(2)!));
}

/// The incoming repositories of every quest.
class IssueIntake {
  IssueIntake._(this.byQuest, this.productsByQuestRepo, this.known);

  /// Each quest's incoming repositories, `<owner>/<repo>`.
  final Map<String, Set<String>> byQuest;

  /// Per quest and repository, the products whose projects it holds.
  final Map<String, Map<String, Set<String>>> productsByQuestRepo;

  /// Every GitHub repository of `repos.yaml`.
  final Set<String> known;

  /// Every repository with the quests that take it in.
  Map<String, List<String>> get claims {
    final out = <String, List<String>>{};
    for (final MapEntry(key: quest, value: repos) in byQuest.entries) {
      for (final r in repos) {
        (out[r] ??= []).add(quest);
      }
    }
    for (final q in out.values) {
      q.sort();
    }
    return out;
  }

  /// The quest that takes in [repo], or null when none or several do.
  String? ownerOf(String repo) {
    final quests = claims[repo];
    return quests != null && quests.length == 1 ? quests.single : null;
  }

  /// The products of [quest] whose projects [repo] holds.
  Set<String> productsIn(String quest, String repo) =>
      productsByQuestRepo[quest]?[repo] ?? const {};

  /// The incoming repositories of the quests of [records], reading
  /// `repos.yaml` at or above [workspaceRoot] and, when a product lists
  /// projects, their folders from [projectFolders].
  static Future<IssueIntake> load(
    QuestRecords records, {
    required String workspaceRoot,
    ProjectFolders? projectFolders,
  }) async {
    final manifest = _manifest(workspaceRoot);
    final known = <String>{};
    final repoFolders = <String, String>{};
    if (manifest != null) {
      for (final e in manifest.entries) {
        final slug = githubSlug(e.url);
        if (slug == null) continue;
        known.add(slug);
        repoFolders[p.normalize(p.join(manifest.root, e.path))] = slug;
      }
    }
    final needProjects = records.quests.values.any(
      (q) => q.productProjects.values.any((ids) => ids.isNotEmpty),
    );
    final folders = needProjects && projectFolders != null
        ? await projectFolders()
        : const <String, String>{};

    /// The repository of the deepest `repos.yaml` entry holding [folder].
    String? repoOf(String folder) {
      String? bestDir;
      for (final dir in repoFolders.keys) {
        if ((p.equals(folder, dir) || p.isWithin(dir, folder)) &&
            (bestDir == null || dir.length > bestDir.length)) {
          bestDir = dir;
        }
      }
      return bestDir == null ? null : repoFolders[bestDir];
    }

    final byQuest = <String, Set<String>>{};
    final products = <String, Map<String, Set<String>>>{};
    for (final q in records.quests.values) {
      final repos = <String>{};
      for (final MapEntry(key: product, value: ids)
          in q.productProjects.entries) {
        for (final id in ids) {
          final folder = folders[id];
          final repo = folder == null ? null : repoOf(p.normalize(folder));
          if (repo == null) continue;
          repos.add(repo);
          ((products[q.id] ??= {})[repo] ??= {}).add(product);
        }
      }
      repos
        ..addAll(q.intakeAdd)
        ..removeAll(q.intakeExclude);
      if (repos.isNotEmpty) byQuest[q.id] = repos;
    }
    return IssueIntake._(byQuest, products, known);
  }

  static ({String root, List<({String path, String url})> entries})? _manifest(
    String workspaceRoot,
  ) {
    var dir = p.normalize(p.absolute(workspaceRoot));
    while (true) {
      final file = File(p.join(dir, 'repos.yaml'));
      if (file.existsSync()) {
        try {
          final m = ReposManifest.parse(file.readAsStringSync());
          return (
            root: dir,
            entries: [
              (path: '.', url: m.rootUrl),
              for (final e in m.entries) (path: e.path, url: e.url),
            ],
          );
        } on ReposManifestException {
          return null;
        }
      }
      final parent = p.dirname(dir);
      if (parent == dir) return null;
      dir = parent;
    }
  }
}
