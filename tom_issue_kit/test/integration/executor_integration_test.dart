// issuekit: fixture-ids — the test ids in this file's sources are data.
/// Integration tests for issuekit executors using TestProject infrastructure.
///
/// These tests use real filesystem operations with temporary test projects
/// to verify end-to-end behavior of traversal executors.
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart'
    hide ListExecutor, SyncExecutor;
import 'package:tom_issue_kit/src/quests/quest_issue_service.dart';
import 'package:tom_issue_kit/src/services/test_scanner.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';

import '../helpers/quest_fixture.dart';
import '../helpers/test_filesystem.dart';

// =============================================================================
// Test Helpers
// =============================================================================

/// Create a [CommandContext] for a TestProject.
CommandContext contextFor(TestProject project) {
  return CommandContext(
    fsFolder: FsFolder(path: project.path),
    natures: [],
    executionRoot: project.path,
  );
}

/// Create a [CommandContext] for a TestWorkspace project.
CommandContext contextForWorkspace(TestWorkspace workspace, TestProject project) {
  return CommandContext(
    fsFolder: FsFolder(path: project.path),
    natures: [],
    executionRoot: workspace.path,
  );
}

void main() {
  // ===========================================================================
  // IK-INT-SCN: ScanExecutor Integration Tests
  // ===========================================================================

  group('IK-INT-SCN: ScanExecutor Integration [2026-02-14]', () {
    late TestProject project;
    late TestScanner scanner;
    late ScanExecutor executor;

    setUp(() {
      project = TestProject.create(name: 'test_app', projectId: 'TA');
      scanner = TestScanner();
      executor = ScanExecutor(scanner, _noIssues);
    });

    tearDown(() => project.dispose());

    test('IK-INT-SCN-1: scans real test files for issue-linked tests', () async {
      // Create test files with issue-linked test IDs
      project.addTestFile('parser_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('TA-alfkAq-PAR-1: parses simple expressions', () {
    expect(true, isTrue);
  });

  test('TA-alfkAq-PAR-2: handles nested brackets', () {
    expect(true, isTrue);
  });

  test('TA-alfkBn-LEX-1: tokenizes keywords', () {
    expect(true, isTrue);
  });
}
''');

      project.addTestFile('util_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('TA-alfkAq-UTL-1: formats output correctly', () {
    expect(true, isTrue);
  });
}
''');

      final context = contextFor(project);
      final result = await executor.execute(context, const CliArgs());

      expect(result.success, isTrue);
      // Should find 4 issue-linked tests
      expect(result.message, contains('TA-alfkAq-PAR-1'));
      expect(result.message, contains('TA-alfkAq-PAR-2'));
      expect(result.message, contains('TA-alfkBn-LEX-1'));
      expect(result.message, contains('TA-alfkAq-UTL-1'));
    });

    test('IK-INT-SCN-2: filters by issue id', () async {
      project.addTestFile('mixed_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('TA-alfkAq-FTR-1: issue 42 test', () {});
  test('TA-alfkAr-FTR-1: issue 43 test', () {});
  test('TA-alfkAq-FTR-2: another issue 42 test', () {});
}
''');

      final context = contextFor(project);
      final result = await executor.execute(
        context,
        const CliArgs(positionalArgs: ['TA-alfkAq']),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('TA-alfkAq-FTR-1'));
      expect(result.message, contains('TA-alfkAq-FTR-2'));
      expect(result.message, isNot(contains('TA-alfkAr')));
    });

    test('IK-INT-SCN-3: handles tests across multiple files', () async {
      project.addTestFile('first_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('TA-alfkAy-AA-1: test in first file', () {});
}
''');
      project.addTestFile('second_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('TA-alfkAz-BB-1: test in second file', () {});
}
''');

      final context = contextFor(project);
      final result = await executor.execute(context, const CliArgs());

      expect(result.success, isTrue);
      expect(result.message, contains('TA-alfkAy-AA-1'));
      expect(result.message, contains('TA-alfkAz-BB-1'));
    });

    test('IK-INT-SCN-4: returns empty for project with no issue-linked tests', () async {
      project.addTestFile('plain_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('plain test without issue link', () {});
  test('another plain test', () {});
}
''');

      final context = contextFor(project);
      final result = await executor.execute(context, const CliArgs());

      expect(result.success, isTrue);
      // No issue-linked tests to report
      expect(result.message, contains('No issue-linked tests'));
    });
  });

  // ===========================================================================
  // IK-INT-VAL: ValidateExecutor Integration Tests
  // ===========================================================================

  group('IK-INT-VAL: ValidateExecutor Integration [2026-02-14]', () {
    late TestProject project;
    late TestScanner scanner;
    late ValidateExecutor executor;

    setUp(() {
      project = TestProject.create(name: 'validate_app', projectId: 'VA');
      scanner = TestScanner();
      executor = ValidateExecutor(scanner, _noIssues);
    });

    tearDown(() => project.dispose());

    test('IK-INT-VAL-1: validates project with no issues', () async {
      project.addTestFile('clean_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('VA-alfkAB-AA-1: unique test 1', () {});
  test('VA-alfkAC-BB-1: unique test 2', () {});
}
''');

      final context = contextFor(project);
      final result = await executor.execute(context, const CliArgs());

      expect(result.success, isTrue);
      expect(result.message, contains('validated'));
    });

    test('IK-INT-VAL-2: detects duplicate test IDs', () async {
      project.addTestFile('dup_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('VA-alfkAB-FTR-1: first occurrence', () {});
  test('VA-alfkAB-FTR-1: duplicate occurrence', () {});
}
''');

      final context = contextFor(project);
      final result = await executor.execute(context, const CliArgs());

      expect(result.success, isFalse);
      expect(result.message, contains('Duplicate'));
      expect(result.message, contains('Duplicate VA-alfkAB-FTR-1'));
    });

    test('IK-INT-VAL-3: detects regular/promoted conflicts', () async {
      project.addTestFile('conflict_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('VA-FTR-1: regular test', () {});
  test('VA-alfkAK-FTR-1: promoted version', () {});
}
''');

      final context = contextFor(project);
      final result = await executor.execute(context, const CliArgs());

      expect(result.success, isFalse);
      expect(result.message, contains('Conflict'));
      expect(result.message, contains('VA-FTR-1'));
      expect(result.message, contains('VA-alfkAK-FTR-1'));
    });

    test('IK-INT-VAL-6: with a project_id only the project\'s own regular '
        'ids conflict with a promoted test [2026-12-09]', () async {
      project.writeFile('buildkit.yaml', 'project_id: VA\n');
      project.addTestFile('conflict_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('VA-FTR-1: regular test', () {});
  test('XX-FTR-2: another project\'s id', () {});
  test('ALP-alfkAK-FTR-1: promoted version', () {});
  test('ALP-alfkAK-FTR-2: another issue test', () {});
}
''');

      final result = await executor.execute(contextFor(project), const CliArgs());

      expect(result.success, isFalse);
      expect(
        result.message,
        contains('Conflict: regular VA-FTR-1 AND promoted ALP-alfkAK-FTR-1'),
      );
      expect(result.message, isNot(contains('XX-FTR-2')));
    });

    test('IK-INT-VAL-7: a name that is an ID but for a lower-case letter '
        'after a number is warned about, with its parseable form '
        '[2026-12-12]', () async {
      project.addTestFile('near_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('VA-FTR-1: an id', () {});
  test('GEN-055a: a variant letter', () {});
}
''');

      final result = await executor.execute(contextFor(project), const CliArgs());

      expect(result.success, isTrue, reason: 'a warning, not an error');
      expect(result.message, contains('warning'));
      expect(result.message, contains('GEN-055a'));
      expect(result.message, contains('GEN-055-A'));
    });

    test('IK-INT-VAL-8: a project whose only test names are near IDs is '
        'warned about, not passed as having no tests [2026-12-12]', () async {
      project.addTestFile('near_only_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('I-BUG-14a: a variant letter', () {});
}
''');

      final result = await executor.execute(contextFor(project), const CliArgs());

      expect(result.message, contains('I-BUG-14a'));
      expect(result.message, contains('I-BUG-14-A'));
    });

    test('IK-INT-VAL-9: --fix renames a near id to the id it means, also '
        'a name on the line after its call [2026-12-12]', () async {
      final file = File(project.addTestFile('near_fix_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('GEN-055a: a variant letter', () {});
  test(
    'GEN-055b: a long name the formatter put on its own line',
    () {},
  );
}
'''));

      final result = await executor.execute(
        contextFor(project),
        const CliArgs(extraOptions: {'fix': true}),
      );

      final source = file.readAsStringSync();
      expect(source, contains("test('GEN-055-A: a variant letter'"));
      expect(source, contains("'GEN-055-B: a long name"));
      expect(source, isNot(contains('GEN-055a')));
      expect(result.message, contains('Renamed GEN-055a to GEN-055-A'));
      expect(result.message, isNot(contains('Not a test ID')));
    });

    test('IK-INT-VAL-10: --fix --dry-run reports the rename and writes '
        'nothing [2026-12-12]', () async {
      final file = File(project.addTestFile('near_dry_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('GEN-055a: a variant letter', () {});
}
'''));
      final before = file.readAsStringSync();

      final result = await executor.execute(
        contextFor(project),
        const CliArgs(dryRun: true, extraOptions: {'fix': true}),
      );

      expect(file.readAsStringSync(), before);
      expect(result.message, contains('Would rename GEN-055a to GEN-055-A'));
    });

    test('IK-INT-VAL-11: --fix leaves a near id whose id the project has '
        'already, with its warning [2026-12-12]', () async {
      final file = File(project.addTestFile('near_taken_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('GEN-055-A: the id', () {});
  test('GEN-055a: the near id', () {});
}
'''));

      final result = await executor.execute(
        contextFor(project),
        const CliArgs(extraOptions: {'fix': true}),
      );

      expect(file.readAsStringSync(), contains("test('GEN-055a: the near id'"));
      expect(result.message, contains('Not a test ID: GEN-055a'));
      expect(result.message, contains('GEN-055-A exists'));
    });

    test('IK-INT-VAL-12: lower-case letters inside a segment are warned '
        'about with the id they mean, and --fix renames each shape '
        '[2026-12-17]', () async {
      const source = r'''
import 'package:test/test.dart';

void main() {
  test('WONEQR52-S1a: a', () {});
  test('WONEQR51-7b-script: b', () {});
  test('WONEQR56-1-Ua: c', () {});
  test('WONEQR58-2a1: d', () {});
  test('WONETESTA10-W5a: e', () {});
}
''';
      final file = File(project.addTestFile('near_shapes_test.dart', source));
      const renames = {
        'WONEQR52-S1a': 'WONEQR52-S1-A',
        'WONEQR51-7b-script': 'WONEQR51-7-B-SCRIPT',
        'WONEQR56-1-Ua': 'WONEQR56-1-U-A',
        'WONEQR58-2a1': 'WONEQR58-2-A1',
        'WONETESTA10-W5a': 'WONETESTA10-W5-A',
      };

      final warned = await executor.execute(
        contextFor(project),
        const CliArgs(),
      );
      for (final MapEntry(key: name, value: meant) in renames.entries) {
        expect(warned.message, contains('Not a test ID: $name'));
        expect(warned.message, contains('write $meant'));
      }
      expect(file.readAsStringSync(), source);

      final fixed = await executor.execute(
        contextFor(project),
        const CliArgs(extraOptions: {'fix': true}),
      );
      final after = file.readAsStringSync();
      for (final MapEntry(key: name, value: meant) in renames.entries) {
        expect(after, contains("test('$meant: "));
        expect(fixed.message, contains('Renamed $name to $meant'));
      }
      expect(fixed.message, isNot(contains('Not a test ID')));
    });

    test('IK-INT-VAL-13: a near id without one upper-case form is warned '
        'about and left by --fix [2026-12-17]', () async {
      final file = File(project.addTestFile('near_ambiguous_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('GEN-14ab: two letters', () {});
}
'''));

      final result = await executor.execute(
        contextFor(project),
        const CliArgs(extraOptions: {'fix': true}),
      );

      expect(file.readAsStringSync(), contains("test('GEN-14ab: two letters'"));
      expect(result.message, contains('Not a test ID: GEN-14ab'));
      expect(result.message, contains('no unambiguous upper-case form'));
    });

    test('IK-INT-VAL-4: --fix removes regular ID when promoted exists', () async {
      project.addTestFile('fixable_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('VA-FTR-1: regular test to be removed', () {});
  test('VA-alfkAK-FTR-1: promoted version to keep', () {});
  test('VA-alfkAC-OTH-1: unrelated test', () {});
}
''');

      final context = contextFor(project);
      final result = await executor.execute(
        context,
        const CliArgs(extraOptions: {'fix': true}),
      );

      expect(result.success, isTrue);
      // Message format: "N fix(es):\nRemoved ID from file:line"
      expect(result.message, contains('fix'));

      // Verify the file was modified
      final content = project.readFile('test/fixable_test.dart');
      expect(content, contains('VA-alfkAK-FTR-1')); // Promoted version kept
      expect(content, contains('VA-alfkAC-OTH-1')); // Unrelated test kept
      // Regular version should be commented out
      expect(content, contains('// REMOVED'));
    });

    test('IK-INT-VAL-5: --fix --dry-run does not modify files', () async {
      final originalContent = r'''
import 'package:test/test.dart';

void main() {
  test('VA-FTR-1: regular test', () {});
  test('VA-alfkAK-FTR-1: promoted version', () {});
}
''';
      project.addTestFile('dryrun_test.dart', originalContent);

      final context = contextFor(project);
      final result = await executor.execute(
        context,
        const CliArgs(dryRun: true, extraOptions: {'fix': true}),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('Would remove'));

      // File should be unchanged
      final content = project.readFile('test/dryrun_test.dart');
      expect(content, equals(originalContent));
    });
  });

  // ===========================================================================
  // IK-INT-PRM: PromoteExecutor Integration Tests
  // ===========================================================================

  group('IK-INT-PRM: PromoteExecutor Integration [2026-02-14]', () {
    late TestProject project;
    late TestScanner scanner;
    late PromoteExecutor executor;
    late QuestFixture fx;
    late String issueId;

    setUp(() async {
      project = TestProject.create(name: 'promote_app', projectId: 'PR');
      scanner = TestScanner();
      fx = QuestFixture();
      issueId = (await fx.service().create(quest: 'alpha', title: 'Bug')).id;
      executor = PromoteExecutor(scanner, (_) => fx.service());
    });

    tearDown(() {
      project.dispose();
      fx.dispose();
    });

    test('IK-INT-PRM-1: promotes regular test ID to issue-linked', () async {
      project.addTestFile('promote_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('PR-FTR-1: regular test', () {});
  test('PR-alfkCD-OTH-1: already promoted', () {});
}
''');

      final context = contextFor(project);
      final result = await executor.execute(
        context,
        CliArgs(
          positionalArgs: const ['PR-FTR-1'],
          extraOptions: {'issue': issueId},
        ),
      );

      expect(result.success, isTrue);
      expect(result.message, contains('Promoted'));
      expect(result.message, contains('$issueId-FTR-1'));

      // Verify file was modified
      final content = project.readFile('test/promote_test.dart');
      expect(content, contains('$issueId-FTR-1'));
      expect(content, isNot(contains("'PR-FTR-1:"))); // Old ID should be gone
      expect(content, contains('PR-alfkCD-OTH-1')); // Other tests unchanged
    });

    test('IK-INT-PRM-2: --dry-run shows preview without modifying', () async {
      final originalContent = r'''
import 'package:test/test.dart';

void main() {
  test('PR-FTR-1: regular test', () {});
}
''';
      project.addTestFile('dryrun_promote_test.dart', originalContent);

      final context = contextFor(project);
      final result = await executor.execute(
        context,
        CliArgs(
          positionalArgs: const ['PR-FTR-1'],
          dryRun: true,
          extraOptions: {'issue': issueId},
        ),
      );

      expect(result.success, isTrue);
      // Message format: "Would rename ID → NewID in file:line"
      expect(result.message, contains('Would rename'));

      // File should be unchanged
      final content = project.readFile('test/dryrun_promote_test.dart');
      expect(content, equals(originalContent));
    });

    test('IK-INT-PRM-3: reports not found when test ID absent', () async {
      project.addTestFile('no_match_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('PR-OTH-1: different test', () {});
}
''');

      final context = contextFor(project);
      final result = await executor.execute(
        context,
        CliArgs(
          positionalArgs: const ['PR-FTR-999'],
          extraOptions: {'issue': issueId},
        ),
      );

      // PromoteExecutor returns success with "not found" message (not an error)
      expect(result.success, isTrue);
      expect(result.message, contains('not found'));
    });
  });

  // ===========================================================================
  // IK-INT-WS: Workspace Traversal Integration Tests
  // ===========================================================================

  group('IK-INT-WS: Multi-Project Workspace [2026-02-14]', () {
    late TestWorkspace workspace;
    late TestScanner scanner;
    late ScanExecutor scanExecutor;
    late ValidateExecutor validateExecutor;

    setUp(() {
      workspace = TestWorkspace.create('multiproj_workspace');
      scanner = TestScanner();
      scanExecutor = ScanExecutor(scanner, _noIssues);
      validateExecutor = ValidateExecutor(scanner, _noIssues);
    });

    tearDown(() => workspace.dispose());

    test('IK-INT-WS-1: scans multiple projects in workspace', () async {
      // Create multiple projects
      final projA = workspace.addProject(name: 'app_core', projectId: 'AC');
      projA.addTestFile('core_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('AC-alfkAB-COR-1: core functionality', () {});
}
''');

      final projB = workspace.addProject(name: 'app_ui', projectId: 'AU');
      projB.addTestFile('ui_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('AU-alfkAC-UI-1: ui rendering', () {});
}
''');

      // Scan project A
      var context = contextForWorkspace(workspace, projA);
      var result = await scanExecutor.execute(context, const CliArgs());
      expect(result.message, contains('AC-alfkAB-COR-1'));
      expect(result.message, isNot(contains('AU-alfk')));

      // Scan project B
      context = contextForWorkspace(workspace, projB);
      result = await scanExecutor.execute(context, const CliArgs());
      expect(result.message, contains('AU-alfkAC-UI-1'));
      expect(result.message, isNot(contains('AC-alfk')));
    });

    test('IK-INT-WS-2: validates each project independently', () async {
      // Project with duplicates
      final projBad = workspace.addProject(name: 'bad_proj', projectId: 'BP');
      projBad.addTestFile('dup_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('BP-alfkAB-A-1: first', () {});
  test('BP-alfkAB-A-1: duplicate!', () {});
}
''');

      // Project without issues
      final projGood = workspace.addProject(name: 'good_proj', projectId: 'GP');
      projGood.addTestFile('clean_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('GP-alfkAB-A-1: unique', () {});
  test('GP-alfkAB-A-2: also unique', () {});
}
''');

      // Validate bad project - should fail
      var context = contextForWorkspace(workspace, projBad);
      var result = await validateExecutor.execute(context, const CliArgs());
      expect(result.success, isFalse);
      expect(result.message, contains('Duplicate'));

      // Validate good project - should pass
      context = contextForWorkspace(workspace, projGood);
      result = await validateExecutor.execute(context, const CliArgs());
      expect(result.success, isTrue);
      expect(result.message, contains('validated'));
    });

    test('IK-INT-WS-3: handles nested project directories', () async {
      // Create project in nested directory
      final nested = workspace.addProject(
        name: 'nested_app',
        projectId: 'NA',
        subdir: 'packages/nested_app',
      );
      nested.addTestFile('nested_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('NA-alfkAF-NES-1: nested project test', () {});
}
''');

      final context = contextForWorkspace(workspace, nested);
      final result = await scanExecutor.execute(context, const CliArgs());

      expect(result.success, isTrue);
      expect(result.message, contains('NA-alfkAF-NES-1'));
    });
  });

  // ===========================================================================
  // IK-INT-E2E: End-to-End Workflow Tests
  // ===========================================================================

  group('IK-INT-E2E: End-to-End Workflows [2026-02-14]', () {
    late TestProject project;
    late TestScanner scanner;

    late QuestFixture fx;
    late String issueId;

    setUp(() async {
      project = TestProject.create(name: 'e2e_app', projectId: 'E2E');
      scanner = TestScanner();
      fx = QuestFixture();
      issueId = (await fx.service().create(quest: 'alpha', title: 'Bug')).id;
    });

    tearDown(() {
      project.dispose();
      fx.dispose();
    });

    test('IK-INT-E2E-1: scan → validate → promote workflow', () async {
      // Step 1: Create initial test with regular ID (not issue-linked)
      project.addTestFile('workflow_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('E2E-FTR-1: feature test to be promoted', () {});
  test('E2E-FTR-2: another feature test', () {});
}
''');

      final context = contextFor(project);

      // Step 2: Scan - regular tests are NOT shown (no issue link)
      final scanExecutor = ScanExecutor(scanner, _noIssues);
      var result = await scanExecutor.execute(context, const CliArgs());
      expect(result.success, isTrue);
      expect(result.message, contains('No issue-linked tests'));

      // Step 3: Validate - should pass (no duplicates or conflicts)
      final validateExecutor = ValidateExecutor(scanner, _noIssues);
      result = await validateExecutor.execute(context, const CliArgs());
      expect(result.success, isTrue);
      expect(result.message, contains('validated'));

      // Step 4: Promote first test to a test of the issue
      final promoteExecutor = PromoteExecutor(scanner, (_) => fx.service());
      result = await promoteExecutor.execute(
        context,
        CliArgs(
          positionalArgs: const ['E2E-FTR-1'],
          extraOptions: {'issue': issueId},
        ),
      );
      expect(result.success, isTrue);
      expect(result.message, contains('Promoted'));

      // Step 5: Scan again - now shows the promoted test
      result = await scanExecutor.execute(context, const CliArgs());
      expect(result.message, contains('$issueId-FTR-1'));

      // Step 6: Validate again - should still pass
      result = await validateExecutor.execute(context, const CliArgs());
      expect(result.success, isTrue);
    });

    test('IK-INT-E2E-2: detect conflict → fix workflow', () async {
      // Create conflicting tests (regular and promoted with same project-specific)
      project.addTestFile('conflict_workflow_test.dart', r'''
import 'package:test/test.dart';

void main() {
  test('E2E-CNF-1: regular version', () {});
  test('E2E-alfkAy-CNF-1: promoted version', () {});
  test('E2E-OTH-1: unrelated test', () {});
}
''');

      final context = contextFor(project);
      final validateExecutor = ValidateExecutor(scanner, _noIssues);

      // Step 1: Validate - should find conflict
      var result = await validateExecutor.execute(context, const CliArgs());
      expect(result.success, isFalse);
      expect(result.message, contains('Conflict'));

      // Step 2: Dry-run fix
      result = await validateExecutor.execute(
        context,
        const CliArgs(dryRun: true, extraOptions: {'fix': true}),
      );
      expect(result.success, isTrue);
      expect(result.message, contains('Would remove'));

      // Verify file not changed
      var content = project.readFile('test/conflict_workflow_test.dart');
      expect(content, contains("test('E2E-CNF-1:"));

      // Step 3: Apply fix
      result = await validateExecutor.execute(
        context,
        const CliArgs(extraOptions: {'fix': true}),
      );
      expect(result.success, isTrue);
      // Message format: "N fix(es):\nRemoved ID from file:line"
      expect(result.message, contains('fix'));

      // Verify promoted version is kept, regular is commented out
      content = project.readFile('test/conflict_workflow_test.dart');
      expect(content, contains('E2E-alfkAy-CNF-1')); // Promoted kept
      expect(content, contains('E2E-OTH-1')); // Unrelated kept
      expect(content, contains('// REMOVED')); // Regular commented out

      // Note: Re-validation would still find the commented test since the scanner
      // doesn't skip comment lines. This is a known limitation tracked as a
      // separate enhancement - the scanner should ignore `// REMOVED` lines.
    });
  });
}

/// The issues of a run, never read by the per-project checks these tests
/// call.
QuestIssueService _noIssues(CliArgs args) =>
    throw StateError('the quest issues are not read here');
