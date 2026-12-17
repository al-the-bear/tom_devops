/// `testkit :coverage`: a Dart or Flutter package's line coverage, per file
/// and for the package, held to its threshold.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base.dart' show TomBuildConfig;

import '../parser/dart_test_parser.dart';
import '../util/test_runner.dart';
import 'coverage_gate.dart';

/// What one `:coverage` run came to.
class CoverageOutcome {
  /// Whether the package reached its threshold (and its tests passed).
  final bool passed;

  /// One line for the summary.
  final String message;

  /// The report, or null when none could be made.
  final CoverageReport? report;

  /// An outcome.
  const CoverageOutcome(this.passed, this.message, [this.report]);
}

/// Runs the tests of a package with coverage, or reads its last lcov report,
/// and judges it.
class CoverageCommand {
  /// Where the lcov report is written and read: `coverage/lcov.info`.
  static String lcovPath(String projectPath) =>
      p.join(projectPath, 'coverage', 'lcov.info');

  /// Where the last run is recorded: `testlog/coverage.json`.
  static String recordPath(String projectPath) =>
      p.join(projectPath, 'testlog', 'coverage.json');

  /// Measures the package at [projectPath]:
  ///
  /// - runs `dart test` / `flutter test` with coverage into
  ///   [lcovPath] (unless [noRun]: the report there is read);
  /// - leaves out the generated files (the package's `testkit: coverage:`
  ///   settings with [threshold] and [excludes] from the command line);
  /// - prints the per-file table and the package's figure, and the files
  ///   below the threshold, the most uncovered lines first;
  /// - records the figure and the time in [recordPath].
  ///
  /// Fails when the package is below its threshold, its tests failed, or
  /// nothing could be measured.
  static Future<CoverageOutcome> run({
    required String projectPath,
    double? threshold,
    List<String> excludes = const [],
    bool noRun = false,
    List<String> testArgs = const [],
    bool quiet = false,
    DateTime? now,
  }) async {
    final CoverageSettings settings;
    try {
      settings = CoverageSettings.from(
        _section(projectPath),
        threshold: threshold,
        extraExcludes: excludes,
      );
    } on FormatException catch (e) {
      return CoverageOutcome(false, e.message);
    }
    final lcov = File(lcovPath(projectPath));
    var testsPassed = true;
    if (!noRun) {
      if (lcov.existsSync()) lcov.deleteSync();
      final runner = TestRunner.forPackage(projectPath);
      if (runner.executable == 'dart') {
        final unsupported = DartTestParser.coverageUnsupportedReason(
          projectPath,
        );
        if (unsupported != null) return CoverageOutcome(false, unsupported);
      }
      final args = [
        'test',
        if (runner.executable == 'flutter') '--coverage',
        '--coverage-path=${lcov.path}',
        '--reporter',
        'failures-only',
        ...testArgs,
      ];
      print('Running ${runner.label} with coverage ...');
      final process = await Process.start(
        runner.executable,
        args,
        workingDirectory: projectPath,
        runInShell: runner.runInShell,
        mode: ProcessStartMode.inheritStdio,
      );
      testsPassed = await process.exitCode == 0;
    }
    if (!lcov.existsSync()) {
      return CoverageOutcome(
        false,
        noRun
            ? 'no coverage report at ${p.relative(lcov.path, from: projectPath)}'
                  '; run :coverage without --no-run'
            : 'the test run wrote no coverage report (package:test 1.27.0 '
                  'or later writes one with --coverage-path)',
      );
    }
    // The report names files by absolute, resolved paths (dart test) or
    // relative to the package (flutter test): relative to its resolved root.
    final absolute = Directory(projectPath).absolute.path;
    final report = CoverageReport.of(
      parseLcovFiles(
        lcov.readAsStringSync(),
        packageRoot: Directory(absolute).resolveSymbolicLinksSync(),
        otherRoots: [p.normalize(absolute)],
      ),
      settings,
    );
    if (!quiet) {
      print(report.table());
      if (report.excluded.isNotEmpty) {
        // The file names, not the globs: the console renders `**` as bold.
        print(
          'Left out as generated or excluded (${report.excluded.length}): '
          '${report.excluded.join(', ')}',
        );
      }
    }
    final total = report.total;
    final at = now ?? DateTime.now();
    final record = File(recordPath(projectPath));
    record.parent.createSync(recursive: true);
    record.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert({...report.toRecord(at), 'testsPassed': testsPassed})}\n',
    );
    final figure =
        '${total.percent.toStringAsFixed(1)}% '
        '(${total.covered}/${total.coverable} lines, threshold '
        '${settings.threshold.toStringAsFixed(0)}%)';
    if (!report.passed) {
      final below = report.below;
      print('Below the threshold, most uncovered lines first:');
      for (final f in below.take(20)) {
        print(
          '  ${f.path}  ${f.lines.percent.toStringAsFixed(1)}% '
          '(${f.uncovered} uncovered)',
        );
      }
      if (below.length > 20) print('  ... and ${below.length - 20} more');
      return CoverageOutcome(
        false,
        'line coverage $figure: below the threshold',
        report,
      );
    }
    if (!testsPassed) {
      return CoverageOutcome(
        false,
        'line coverage $figure, but the tests failed',
        report,
      );
    }
    return CoverageOutcome(true, 'line coverage $figure', report);
  }

  static Object? _section(String projectPath) {
    final section = TomBuildConfig.readToolSection(
      dir: projectPath,
      toolKey: 'testkit',
    );
    return section is Map ? section['coverage'] : null;
  }
}
