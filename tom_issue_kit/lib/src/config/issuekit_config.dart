/// Configuration loading for issuekit.
///
/// Reads configuration from the `issuekit:` section of `buildkit_master.yaml`
/// (workspace level) and the project's `buildkit.yaml` (project level).
library;

import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:tom_build_base/tom_build_base.dart'
    show findWorkspaceRootOrNull, kBuildkitMasterYaml;
import 'package:tom_build_base/tom_build_base_v2.dart' show projectIdError;
import 'package:yaml/yaml.dart';

/// Issue tracking configuration (`issuekit: issue_tracking:` in
/// `buildkit_master.yaml`).
class IssueTrackingConfig {
  /// Constructor.
  const IssueTrackingConfig({
    required this.issuesRepo,
    required this.testsRepo,
    this.defaultSeverity = 'normal',
    this.defaultReporter,
    this.migrated,
  });

  /// The GitHub repository for issues (e.g., 'al-the-bear/tom_issues').
  final String issuesRepo;

  /// The GitHub repository for test entries (e.g., 'al-the-bear/tom_tests').
  final String testsRepo;

  /// Default severity for new issues.
  final String defaultSeverity;

  /// Default reporter name.
  final String? defaultReporter;

  /// When the issues of these repositories were migrated into the quests
  /// (`migrated:`, build_tom `issues_in_quests.md` § 8); null until then.
  final String? migrated;

  /// Parse from a map (from YAML).
  static IssueTrackingConfig? tryParse(Map<String, dynamic>? map) {
    if (map == null) return null;

    final issuesRepo = map['issues_repo'] as String?;
    final testsRepo = map['tests_repo'] as String?;

    if (issuesRepo == null || testsRepo == null) {
      return null;
    }

    return IssueTrackingConfig(
      issuesRepo: issuesRepo,
      testsRepo: testsRepo,
      defaultSeverity: (map['default_severity'] as String?) ?? 'normal',
      defaultReporter: map['default_reporter'] as String?,
      migrated: map['migrated']?.toString(),
    );
  }

  /// Get the owner component of a repo string (e.g., 'al-the-bear' from
  /// 'al-the-bear/tom_issues').
  static String? getOwner(String repoString) {
    final parts = repoString.split('/');
    if (parts.length != 2) return null;
    return parts[0];
  }

  /// Get the repo name component of a repo string (e.g., 'tom_issues' from
  /// 'al-the-bear/tom_issues').
  static String? getRepoName(String repoString) {
    final parts = repoString.split('/');
    if (parts.length != 2) return null;
    return parts[1];
  }

  /// Get owner from issues repo.
  String? get issuesOwner => getOwner(issuesRepo);

  /// Get repo name from issues repo.
  String? get issuesRepoName => getRepoName(issuesRepo);

  /// Get owner from tests repo.
  String? get testsOwner => getOwner(testsRepo);

  /// Get repo name from tests repo.
  String? get testsRepoName => getRepoName(testsRepo);
}

/// Project configuration: the identity at the top of the project's
/// `buildkit.yaml`.
class ProjectConfig {
  /// Constructor.
  const ProjectConfig({required this.projectId, this.projectName});

  /// The project ID (2 to 8 upper-case letters and digits, starting with a
  /// letter, e.g. 'D4', 'BK', 'IK', 'BLDBAS').
  final String projectId;

  /// The full project name.
  final String? projectName;

  /// Parse from a map (from YAML).
  static ProjectConfig? tryParse(Map<String, dynamic>? map) {
    if (map == null) return null;

    final projectId = map['project_id'] as String?;
    if (projectId == null) return null;

    return ProjectConfig(
      projectId: projectId,
      projectName: map['name'] as String?,
    );
  }

  /// Whether the project ID follows the shared rule of `tom_build_base`
  /// ([projectIdError]): 2 to 8 upper-case letters and digits, starting with
  /// a letter.
  bool get isValidProjectId => projectIdError(projectId) == null;
}

/// GitHub authentication configuration.
class GitHubAuthConfig {
  /// Constructor.
  const GitHubAuthConfig({
    this.token,
    this.tokenFile,
    this.envVariable = 'GITHUB_TOKEN',
  });

  /// Direct token value (not recommended for storage in config files).
  final String? token;

  /// Path to a file containing the token.
  final String? tokenFile;

  /// Environment variable name to check for token (default: GITHUB_TOKEN).
  final String envVariable;

  /// [file] with a leading `~` replaced by the home folder (`HOME`, on
  /// Windows `USERPROFILE`) of [environment]; unchanged without one.
  static String? expandHome(String? file, [Map<String, String>? environment]) {
    if (file == null || !(file == '~' || file.startsWith('~/'))) return file;
    final env = environment ?? Platform.environment;
    final home = env['HOME'] ?? env['USERPROFILE'];
    if (home == null || home.isEmpty) return file;
    return file == '~' ? home : path.join(home, file.substring(2));
  }

  /// Parse from a map (from YAML).
  static GitHubAuthConfig? tryParse(Map<String, dynamic>? map) {
    if (map == null) return GitHubAuthConfig();

    return GitHubAuthConfig(
      token: map['token'] as String?,
      tokenFile: expandHome(map['token_file'] as String?),
      envVariable: (map['env_variable'] as String?) ?? 'GITHUB_TOKEN',
    );
  }

  /// Resolve the actual token value.
  ///
  /// Resolution order:
  /// 1. Direct token value (if set)
  /// 2. Environment variable (GITHUB_TOKEN by default)
  /// 3. Token file contents (if file exists)
  ///
  /// Returns null if no token can be resolved.
  String? resolveToken() {
    // 1. Direct token
    if (token != null && token!.isNotEmpty) {
      return token;
    }

    // 2. Environment variable
    final envToken = Platform.environment[envVariable];
    if (envToken != null && envToken.isNotEmpty) {
      return envToken;
    }

    // 3. Token file
    if (tokenFile != null) {
      final file = File(tokenFile!);
      if (file.existsSync()) {
        final contents = file.readAsStringSync().trim();
        if (contents.isNotEmpty) {
          return contents;
        }
      }
    }

    return null;
  }
}

/// Complete issuekit configuration.
class IssueKitConfig {
  /// Constructor.
  const IssueKitConfig({
    this.issueTracking,
    this.auth,
    this.testsClone,
    this.projectConfigs = const {},
  });

  /// Issue tracking configuration (`issuekit: issue_tracking:`).
  final IssueTrackingConfig? issueTracking;

  /// GitHub authentication configuration.
  final GitHubAuthConfig? auth;

  /// The local clone of the tests repository (`issuekit: tests_clone:`),
  /// as written: absolute, or relative to the workspace root. `:aggregate`
  /// writes the consolidated baseline and the regression report into it.
  final String? testsClone;

  /// [testsClone] as an absolute path, resolved against [workspaceRoot].
  String? testsCloneIn(String workspaceRoot) {
    final clone = testsClone;
    if (clone == null || clone.isEmpty) return null;
    return path.normalize(path.join(workspaceRoot, clone));
  }

  /// Project configurations by project path.
  final Map<String, ProjectConfig> projectConfigs;

  /// Check if the configuration is valid for issuekit operations.
  bool get isValid => issueTracking != null;

  /// Get the resolved GitHub token.
  String? get token => auth?.resolveToken();

  /// The workspace issuekit works in, seen from [startDirectory]:
  /// `TOM_WORKSPACE_ROOT` from [environment] when set, else the nearest
  /// directory holding `buildkit_master.yaml`, else [startDirectory].
  static String workspaceRootFor(
    String startDirectory,
    Map<String, String> environment,
  ) {
    final explicit = environment['TOM_WORKSPACE_ROOT'];
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return findWorkspaceRootOrNull(startDirectory) ?? startDirectory;
  }

  /// Load configuration from a workspace root.
  ///
  /// Reads the `issuekit:` section of `buildkit_master.yaml`:
  ///
  /// ```yaml
  /// issuekit:
  ///   issue_tracking:
  ///     issues_repo: owner/issues
  ///     tests_repo: owner/tests
  ///   github_auth:
  ///     token_file: ~/.tom/github_token
  ///   tests_clone: ../tom_tests
  /// ```
  static Future<IssueKitConfig> load(String workspaceRoot) async {
    final master = File(path.join(workspaceRoot, kBuildkitMasterYaml));

    IssueTrackingConfig? issueTracking;
    GitHubAuthConfig? auth;
    String? testsClone;

    if (master.existsSync()) {
      final yaml = loadYaml(await master.readAsString());
      final section = yaml is YamlMap ? yaml['issuekit'] : null;
      if (section is YamlMap) {
        issueTracking = IssueTrackingConfig.tryParse(
          _plainMap(section['issue_tracking']),
        );
        auth = GitHubAuthConfig.tryParse(_plainMap(section['github_auth']));
        final clone = section['tests_clone'];
        if (clone != null) testsClone = '$clone';
      }
    }

    // If no auth config, use defaults
    auth ??= const GitHubAuthConfig();

    return IssueKitConfig(
      issueTracking: issueTracking,
      auth: auth,
      testsClone: testsClone,
    );
  }

  /// A YAML map as a plain `Map<String, dynamic>`, or null.
  static Map<String, dynamic>? _plainMap(Object? value) => value is YamlMap
      ? {for (final e in value.entries) '${e.key}': e.value}
      : null;

  /// Load project configuration from a project directory.
  ///
  /// Reads `project_id` and `name` from the project's `buildkit.yaml`.
  static Future<ProjectConfig?> loadProject(String projectPath) async {
    final projectYaml = File(path.join(projectPath, 'buildkit.yaml'));
    if (!projectYaml.existsSync()) return null;

    final yaml = loadYaml(await projectYaml.readAsString());
    if (yaml is! YamlMap) return null;
    return ProjectConfig.tryParse({
      if (yaml['project_id'] != null) 'project_id': '${yaml['project_id']}',
      if (yaml['name'] != null) 'name': '${yaml['name']}',
    });
  }
}

/// Writes `migrated: <date>` under `issuekit: issue_tracking:` of
/// [buildkitMaster] (replacing an earlier `migrated:`), editing the text so
/// every comment and the layout stay. Throws [StateError] when the file has
/// no `issue_tracking:` under `issuekit:`.
void writeMigratedMarker(File buildkitMaster, String date) {
  final lines = buildkitMaster.readAsLinesSync();
  int indentOf(String l) => l.length - l.trimLeft().length;
  bool isContent(String l) =>
      l.trim().isNotEmpty && !l.trimLeft().startsWith('#');
  var inIssuekit = false;
  var at = -1;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (!isContent(l)) continue;
    if (indentOf(l) == 0) {
      inIssuekit = RegExp(r'^issuekit:\s*(#.*)?$').hasMatch(l);
      continue;
    }
    if (inIssuekit && RegExp(r'^\s+issue_tracking:\s*(#.*)?$').hasMatch(l)) {
      at = i;
      break;
    }
  }
  if (at < 0) {
    throw StateError(
      '${buildkitMaster.path} has no issue_tracking: under issuekit:',
    );
  }
  final base = indentOf(lines[at]);
  var childIndent = base + 2;
  var last = at;
  for (var i = at + 1; i < lines.length; i++) {
    final l = lines[i];
    if (!isContent(l)) continue;
    if (indentOf(l) <= base) break;
    if (last == at) childIndent = indentOf(l);
    final m = RegExp(r'^\s+migrated:').firstMatch(l);
    if (m != null && indentOf(l) == childIndent) {
      lines[i] = '${' ' * childIndent}migrated: $date';
      buildkitMaster.writeAsStringSync('${lines.join('\n')}\n');
      return;
    }
    last = i;
  }
  lines.insert(last + 1, '${' ' * childIndent}migrated: $date');
  buildkitMaster.writeAsStringSync('${lines.join('\n')}\n');
}
