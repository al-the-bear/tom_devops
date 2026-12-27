import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base.dart' show consoleLiteral;

import '../model/expected_to_fail.dart';
import '../model/test_entry.dart';
import '../model/test_run.dart';
import '../model/tracking_file.dart';
import '../model/test_run_results.dart';
import '../profiles/profile_run.dart';
import '../runner/project_test_runner.dart';
import 'run_recording.dart';
import '../util/file_helpers.dart';
import 'baseline_command.dart';

/// Implements the `:test` subcommand.
///
/// Runs the test suite with the project's runner ([ProjectTestRunner]) and
/// appends a new result column to the most recent tracking file.
class TestCommand {
  /// Runs the test command for a single project.
  ///
  /// [projectPath] is the project directory.
  /// [trackingFilePath] overrides which tracking file to update.
  /// [testArgs] are additional arguments passed to the test runner.
  /// [runner] runs the tests (default `dart test` / `flutter test`).
  /// [verbose] enables diagnostic output.
  /// [createBaseline] if true, creates a baseline when no tracking file exists.
  /// [failedOnly] if true, only re-run failed tests (X/OK, X/X).
  /// [mismatchedOnly] if true, only re-run tests that don't match expectation
  ///   (X/OK, OK/X). `dart test` and a runner template with a `filter:`
  ///   select tests by name ([ProjectTestRunner.selectArgs]); another runner
  ///   runs every test, and all of them are recorded.
  /// [noUpdate] if true, runs tests and prints summary without updating
  ///   baseline.
  /// [pubCachePath] overrides where the pub-cache pre-flight looks; tests
  ///   pass their own so they never depend on the host's cache.
  /// [coverage] measures the run's line coverage: the lcov report goes to
  ///   `coverage/lcov.info` in the project, and the covered / coverable line
  ///   count into the run's column header (shown by `:status` and
  ///   `:history`).
  /// [profile] runs the tests as that test profile (services, environment,
  ///   tags, time zones, PATH); `null` runs them plainly.
  ///
  /// Returns true when every test passed, false otherwise: a failing test
  /// (the run is recorded, and the command fails as `dart test` does), a run
  /// in which no test ran (nothing is recorded) or a test file that failed to
  /// load (the tests that ran are recorded, and the run still fails). The
  /// `testkit` process exits 1 on false.
  static Future<bool> run({
    required String projectPath,
    String? trackingFilePath,
    List<String> testArgs = const [],
    bool verbose = false,
    bool createBaseline = false,
    String? comment,
    bool failedOnly = false,
    bool mismatchedOnly = false,
    bool noUpdate = false,
    String? pubCachePath,
    ProjectTestRunner runner = const DartRunner(),
    bool coverage = false,
    ProfileRun? profile,
  }) async {
    // Find the tracking file
    final filePath = trackingFilePath ?? findLatestTrackingFile(projectPath);

    if (filePath == null) {
      if (createBaseline) {
        if (verbose) {
          print('  No tracking file found — creating baseline.');
        }
        return BaselineCommand.run(
          projectPath: projectPath,
          testArgs: testArgs,
          verbose: verbose,
          comment: comment,
          pubCachePath: pubCachePath,
          runner: runner,
          coverage: coverage,
          profile: profile,
        );
      }
      // A run that records nothing needs no tracking file, unless it selects
      // its tests from one (--failed, --mismatched).
      if (!noUpdate || failedOnly || mismatchedOnly) {
        stderr.writeln(
          '[$projectPath] No tracking file found. '
          'Run :baseline first, or use --baseline to create one.',
        );
        return false;
      }
    }

    // Load existing tracking file
    final tracking = filePath == null ? null : TrackingFile.load(filePath);
    if (filePath != null && tracking == null) {
      stderr.writeln('[$projectPath] Failed to parse tracking file: $filePath');
      return false;
    }

    if (verbose) {
      print(
        filePath == null
            ? '  No tracking file: the run is compared with no expectations.'
            : '  Using tracking file: ${p.relative(filePath, from: projectPath)}',
      );
    }

    // Build effective test args, potentially filtering by --failed/--mismatched
    var effectiveTestArgs = [...testArgs];

    if ((failedOnly || mismatchedOnly) && !runner.selectsTestsByName) {
      print(
        '  ${failedOnly ? '--failed' : '--mismatched'}: ${runner.label} '
        'cannot select single tests; every test runs.',
      );
    } else if (failedOnly || mismatchedOnly) {
      final filterNames = _getFilteredTestNames(
        tracking!,
        failedOnly: failedOnly,
        mismatchedOnly: mismatchedOnly,
      ).map(runner.selectionName).toList();

      if (filterNames.isEmpty) {
        print('  No tests match the filter criteria.');
        return true;
      }

      if (verbose) {
        print('  Filtering to ${filterNames.length} test(s)');
      }

      // The runner's own way of selecting tests by name: `--name` patterns
      // for dart test, a template's filter: arguments for the others.
      effectiveTestArgs.addAll(runner.selectArgs(filterNames));
    }

    final coveragePath = coverage ? coverageReportPath(projectPath) : null;
    final results = profile == null
        ? await runner.run(
            projectPath: projectPath,
            testArgs: effectiveTestArgs,
            verbose: verbose,
            pubCachePath: pubCachePath,
            coveragePath: coveragePath,
          )
        : await profile.run(
            runner,
            testArgs: effectiveTestArgs,
            pubCachePath: pubCachePath,
            coveragePath: coveragePath,
          );

    if (results == null) {
      stderr.writeln('[$projectPath] Failed to run ${runner.label}.');
      return false;
    }

    // Keep the raw output for inspection
    await saveLastTestRunOutput(
      projectPath,
      results.rawOutput,
      fileName: results.rawOutputName,
    );
    // The run's tests in the one result format (testlog/results/).
    TestRunRecording.add(projectPath, results, command: ':test');

    // A run in which no test ran records nothing: a column of absent results
    // would read as every test having vanished rather than as a run that
    // never happened.
    final problem = results.runProblem;
    if (results.totalTests == 0) {
      stderr.writeln('[$projectPath] No run recorded. $problem');
      return false;
    }

    // Add comment to the run if specified
    if (comment != null) {
      results.run.comment = comment;
    }

    // In no-update mode, print summary with expectation comparison
    if (noUpdate) {
      final summary = _computeSummary(tracking: tracking, results: results);
      print(
        '  Ok ${summary.okCount}${summary.unexpectedOk > 0 ? ' (${summary.unexpectedOk} unexpected)' : ''} '
        'Failed ${summary.failedCount}${summary.expectedFail > 0 ? ' (${summary.expectedFail} expected)' : ''} '
        'Skipped ${summary.skippedCount}',
      );
      reportCoverage(projectPath, results.run);
      final expected = ExpectedToFailOutcome.of(results);
      if (expected.describe() case final line?) print('  $line');
      return reportVerdict(
        projectPath,
        problem,
        results.failedTests,
        expected: expected,
      );
    }

    // Add new run
    tracking!.addRun(results.run, results.entries);

    // Write updated tracking file
    await tracking.write(filePath!);

    // Print summary
    final relativePath = p.relative(filePath, from: projectPath);
    print('  Updated: ${consoleLiteral(relativePath)}');
    print(
      '  Tests: ${results.totalTests} '
      '(${results.passedTests} passed, '
      '${results.failedTests} failed'
      '${results.skippedTests > 0 ? ', ${results.skippedTests} skipped' : ''})',
    );
    final expected = ExpectedToFailOutcome.of(results);
    if (expected.describe() case final line?) print('  $line');
    reportCoverage(projectPath, results.run);

    return reportVerdict(
      projectPath,
      problem,
      results.failedTests,
      expected: expected,
    );
  }

  /// Where a `--coverage` run writes its lcov report in [projectPath].
  static String coverageReportPath(String projectPath) {
    final path = p.join(projectPath, 'coverage', 'lcov.info');
    Directory(p.dirname(path)).createSync(recursive: true);
    return path;
  }

  /// Prints the line coverage of [run] when it was measured, and a hint when
  /// git would track the lcov report (it belongs in `.gitignore`).
  static void reportCoverage(String projectPath, TestRun run) {
    final coverage = run.coverage;
    if (coverage == null) return;
    print('  Line coverage: ${coverage.describe()}');
    final check = Process.runSync('git', [
      'check-ignore',
      '-q',
      p.join('coverage', 'lcov.info'),
    ], workingDirectory: projectPath);
    // 1: inside a repository and not ignored (128: no repository).
    if (check.exitCode == 1) {
      print(
        '  Note: coverage/lcov.info is not ignored by git; add `coverage/` '
        'to .gitignore.',
      );
    }
  }

  /// The verdict of a run whose results have been kept: it fails when a test
  /// failed, or when the run is incomplete — a test file that did not load is
  /// missing from it. Each reason is named on stderr.
  ///
  /// With [expected], the tests a change is expected to make fail
  /// (`(FAIL <change-id>)`, `expected_to_fail.dart`) count the other way
  /// round: failing as expected is green, passing is red — the change has
  /// landed and the test must be inverted, or its marker is wrong.
  static bool reportVerdict(
    String projectPath,
    String? problem,
    int failedTests, {
    ExpectedToFailOutcome expected = const ExpectedToFailOutcome(),
  }) {
    if (problem != null) stderr.writeln('[$projectPath] $problem');
    final failed = failedTests - expected.failingAsExpected.length;
    if (failed > 0) {
      stderr.writeln(
        '[$projectPath] $failed test${failed == 1 ? '' : 's'} failed.',
      );
    }
    final passing = expected.passingUnexpectedly;
    if (passing.isNotEmpty) {
      stderr.writeln(
        '[$projectPath] ${passing.length} test${passing.length == 1 ? '' : 's'} '
        'passed although a change expects ${passing.length == 1 ? 'it' : 'them'} '
        'to fail — the change has landed (invert and archive '
        '${passing.length == 1 ? 'it' : 'them'}) or the marker is wrong:',
      );
      for (final e in passing) {
        stderr.writeln('  ${e.fullDescription}');
      }
    }
    return problem == null && expected.verdictFailures(failedTests) == 0;
  }

  /// Returns the tests that should be re-run based on filter criteria.
  ///
  /// [failedOnly] selects tests with X/OK or X/X results (failed tests).
  /// [mismatchedOnly] selects tests with X/OK or OK/X results (mismatched).
  static List<TestEntry> _getFilteredTestNames(
    TrackingFile tracking, {
    required bool failedOnly,
    required bool mismatchedOnly,
  }) {
    if (tracking.runs.isEmpty) return [];

    final latestRun = tracking.runs.last;
    final names = <TestEntry>[];

    for (final entry in tracking.entries.entries) {
      final fullDescription = entry.key;
      final testEntry = entry.value;
      final result = latestRun.getResult(fullDescription);
      final expectation = testEntry.expectation;

      // Convert expectation to match result labels for comparison
      final isFailed = result == TestResult.fail;
      final expectsOk = expectation == 'OK';
      final expectsFail = expectation == 'FAIL';
      final isOk = result == TestResult.ok;

      // X/OK or X/X: failed tests
      final isFailedTest = isFailed;
      // X/OK or OK/X: mismatched tests
      final isMismatchedTest = (isFailed && expectsOk) || (isOk && expectsFail);

      if ((failedOnly && isFailedTest) ||
          (mismatchedOnly && isMismatchedTest)) {
        names.add(testEntry);
      }
    }

    return names;
  }

  /// Computes summary statistics comparing results against expectations.
  static _NoUpdateSummary _computeSummary({
    required TrackingFile? tracking,
    required TestRunResults results,
  }) {
    var okCount = 0;
    var failedCount = 0;
    var skippedCount = 0;
    var unexpectedOk = 0;
    var expectedFail = 0;

    for (final entry in results.entries) {
      final result = results.run.results[entry.fullDescription];

      // Get expectation from tracking file or new entry
      final trackingEntry = tracking?.entries[entry.fullDescription];
      final expectation = trackingEntry?.expectation ?? entry.expectation;
      final expectsFail = expectation == 'FAIL';

      switch (result) {
        case TestResult.ok:
          okCount++;
          if (expectsFail) unexpectedOk++;
        case TestResult.fail:
          failedCount++;
          if (expectsFail) expectedFail++;
        case TestResult.skip:
        case TestResult.absent:
        case null:
          skippedCount++;
      }
    }

    return _NoUpdateSummary(
      okCount: okCount,
      failedCount: failedCount,
      skippedCount: skippedCount,
      unexpectedOk: unexpectedOk,
      expectedFail: expectedFail,
    );
  }
}

/// Summary statistics for no-update mode.
class _NoUpdateSummary {
  final int okCount;
  final int failedCount;
  final int skippedCount;
  final int unexpectedOk;
  final int expectedFail;

  _NoUpdateSummary({
    required this.okCount,
    required this.failedCount,
    required this.skippedCount,
    required this.unexpectedOk,
    required this.expectedFail,
  });
}
