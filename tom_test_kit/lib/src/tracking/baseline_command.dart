import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base.dart' show consoleLiteral;

import '../model/expected_to_fail.dart';
import '../model/test_run.dart';
import '../model/tracking_file.dart';
import '../profiles/profile_run.dart';
import '../runner/project_test_runner.dart';
import 'run_recording.dart';
import '../util/file_helpers.dart';
import 'test_command.dart';

/// Implements the `:baseline` subcommand.
///
/// Runs the test suite with the project's runner ([ProjectTestRunner]:
/// `dart test` / `flutter test`, the project's test script, or its language's
/// runner) and creates a new baseline tracking file.
class BaselineCommand {
  /// Runs the baseline command for a single project.
  ///
  /// [projectPath] is the project directory.
  /// [outputPath] overrides the default output location.
  /// [testArgs] are additional arguments passed to the test runner.
  /// [runner] runs the tests (default `dart test` / `flutter test`).
  /// [verbose] enables diagnostic output.
  /// [pubCachePath] overrides where the pub-cache pre-flight looks; tests
  /// pass their own so they never depend on the host's cache.
  /// [coverage] measures the run's line coverage (see [TestCommand.run]).
  /// [profile] runs the tests as that test profile (services, environment,
  /// tags, time zones, PATH).
  ///
  /// Returns true when the baseline was written and every test passed. A run
  /// with a failing test writes its baseline and returns false (the `testkit`
  /// process exits 1, as `dart test` does); a run in which no test ran or a
  /// test file failed to load writes nothing and returns false.
  static Future<bool> run({
    required String projectPath,
    String? outputPath,
    List<String> testArgs = const [],
    bool verbose = false,
    String? comment,
    String? pubCachePath,
    ProjectTestRunner runner = const DartRunner(),
    bool coverage = false,
    ProfileRun? profile,
  }) async {
    final coveragePath = coverage
        ? TestCommand.coverageReportPath(projectPath)
        : null;
    final results = profile == null
        ? await runner.run(
            projectPath: projectPath,
            testArgs: testArgs,
            verbose: verbose,
            pubCachePath: pubCachePath,
            coveragePath: coveragePath,
          )
        : await profile.run(
            runner,
            testArgs: testArgs,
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
    TestRunRecording.add(projectPath, results, command: ':baseline');

    // A baseline is the reference every later run is compared with. One that
    // is empty, or missing a file that did not load, would pass that loss on
    // to each of them as "not in baseline" — so none is written.
    final problem = results.runProblem;
    if (problem != null) {
      stderr.writeln('[$projectPath] Baseline not written. $problem');
      return false;
    }

    // Create baseline run (copy results into a run marked as baseline)
    final baselineRun = TestRun(
      timestamp: results.run.timestamp,
      isBaseline: true,
      comment: comment,
      coverage: results.run.coverage,
      results: Map.of(results.run.results),
    );

    // Create tracking file
    final tracking = TrackingFile.fromBaseline(results.entries, baselineRun);

    // Determine output path
    final resolvedOutput = outputPath ?? defaultBaselinePath(projectPath);

    // Write the file
    await tracking.write(resolvedOutput);

    // Print summary
    final relativePath = p.relative(resolvedOutput, from: projectPath);
    print('  Created: ${consoleLiteral(relativePath)}');
    print(
      '  Tests: ${results.totalTests} '
      '(${results.passedTests} passed, '
      '${results.failedTests} failed'
      '${results.skippedTests > 0 ? ', ${results.skippedTests} skipped' : ''})',
    );
    final expected = ExpectedToFailOutcome.of(results);
    if (expected.describe() case final line?) print('  $line');
    TestCommand.reportCoverage(projectPath, baselineRun);

    return TestCommand.reportVerdict(
      projectPath,
      null,
      results.failedTests,
      expected: expected,
    );
  }
}
