/// Tom Issue Kit — Issue tracking CLI for the Tom Framework.
///
/// This library provides issue tracking functionality that bridges
/// GitHub Issues (tom_issues, tom_tests) with Dart tests in the codebase.
///
/// ## Key Components
///
/// - [IssueKitConfig] — Configuration loading from buildkit_master.yaml
/// - [IssueTrackingConfig] — Issue tracking repository configuration
/// - [ProjectConfig] — Project-level configuration from buildkit.yaml
/// - [GitHubAuthConfig] — GitHub authentication resolution
/// - [TestWorkflowService] — High-level issue operations
///
/// ## CLI Usage
///
/// The issuekit CLI is the primary interface:
///
/// ```bash
/// issuekit :list --state new           # List new issues
/// issuekit :new "Bug description"      # File a new issue
/// issuekit :scan 42                    # Find tests for issue #42
/// ```
///
/// See the command reference documentation for full CLI usage.
library;

// Configuration
export 'src/config/issuekit_config.dart';

// Services
export 'src/services/test_workflow_service.dart';

// Issues kept in the quests (issue items, ids, the issue flow)
export 'src/quests/issue_files.dart';
export 'src/quests/issue_flow.dart';
export 'src/quests/issue_ids.dart';
export 'src/quests/issue_intake.dart';
export 'src/quests/issue_migration.dart';
export 'src/quests/quest_issue_service.dart';
export 'src/quests/quest_records.dart';
export 'src/quests/report_desk.dart';

// Utilities
export 'src/util/output_formatter.dart';

// Version info
export 'src/version.versioner.dart';

// V2 CLI framework
export 'src/v2/issuekit_executors.dart';
export 'src/v2/issuekit_tool.dart';
