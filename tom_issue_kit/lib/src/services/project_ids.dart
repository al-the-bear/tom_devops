/// Resolves what a user writes after `--project` to a project's id.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

/// Thrown when a `--project` value names no project of the workspace, names
/// several, or names one without a `project_id`.
class ProjectIdException implements Exception {
  const ProjectIdException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Turns a `--project` value into the `project_id` of the project it names.
///
/// The project ID is the stable anchor of the issue flow (labels
/// `project:<id>`, test entries `[<id>-<issue>]`, test ids `<id>-...`), while
/// a person often thinks of a project by its folder (`tom_d4rt`). So a value
/// may be the project's id, its listed name or its folder name; it becomes
/// the id of the one project it names. The workspace's projects are listed
/// once, on first use, as `buildkit :projects` lists them.
class ProjectIdResolver {
  ProjectIdResolver(
    this.workspaceRoot, {
    Future<List<ListedProject>> Function(String root)? listing,
  }) : _listing = listing ?? listWorkspace;

  /// The workspace whose projects are looked up.
  final String workspaceRoot;

  final Future<List<ListedProject>> Function(String root) _listing;
  Future<List<ListedProject>>? _projects;

  /// The projects of the workspace at [root]. The folder scanner tells stderr which folders
  /// a skip marker excludes; that is no output of the command that asked for
  /// a project, so stderr is discarded while the listing runs.
  static Future<List<ListedProject>> listWorkspace(String root) =>
      IOOverrides.runZoned(
        () => listProjects(
          ProjectTraversalInfo(
            scan: root,
            executionRoot: root,
            recursive: true,
            buildOrder: false,
          ),
        ),
        stderr: () => _discard,
      );

  /// The `project_id` of the project [value] names; throws
  /// [ProjectIdException] when it names none, several, or one without a
  /// `project_id` in its `buildkit.yaml`.
  Future<String> resolve(String value) async {
    final projects = await (_projects ??= _listing(workspaceRoot));
    final byId = projects.where((x) => x.idFromBuildkit && x.id == value);
    if (byId.length == 1) return value;
    final named = {
      for (final x in projects)
        if (x.name == value || p.basename(x.path) == value) x.path: x,
    }.values.toList();
    if (named.isEmpty && byId.isEmpty) {
      throw ProjectIdException(
        '`$value` is no project of this workspace: give its project_id, '
        'name or folder name (`buildkit :projects --all` lists them)',
      );
    }
    final candidates = [...byId, ...named];
    if (candidates.length > 1) {
      throw ProjectIdException(
        '`$value` names ${candidates.length} projects '
        '(${candidates.map((x) => x.path).join(', ')}): give its project_id',
      );
    }
    final project = candidates.single;
    if (!project.idFromBuildkit) {
      throw ProjectIdException(
        '`$value` (${project.path}) has no project_id in its buildkit.yaml',
      );
    }
    return project.id;
  }
}

/// A stderr that writes nothing.
final Stdout _discard = _DiscardingStdout();

class _DiscardingStdout implements Stdout {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
