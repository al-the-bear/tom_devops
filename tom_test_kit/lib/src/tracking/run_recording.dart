/// testkit's test runs in the build tools' one result format (tom_build_base
/// `doc/run_records.md`): every test of every project a `:test` or
/// `:baseline` ran is an item of kind `test`, and the process's run record
/// (written by `ToolRunner.runToCompletion`, kept in `testlog/results/` of
/// each project and of the workspace folder) holds them.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../model/test_entry.dart';
import '../model/test_run.dart';
import '../model/test_run_results.dart';
import '../version.versioner.dart';

/// The tests of this process's runs, project after project.
class TestRunRecording {
  TestRunRecording._();

  static final List<ResultItem> _items = [];
  static DateTime? _start;
  static String? _command;

  /// The items recorded so far.
  static List<ResultItem> get items => List.unmodifiable(_items);

  /// Forgets what was recorded (tests).
  static void reset() {
    _items.clear();
    _start = null;
    _command = null;
  }

  /// Adds the tests of [results] (the run of [command] in [projectPath]) and
  /// hands the record of everything so far to the run recorder.
  static void add(
    String projectPath,
    TestRunResults results, {
    required String command,
  }) {
    _start ??= results.run.timestamp;
    _command ??= command;
    final (:root, :scopePath) = _scope(projectPath);
    for (final entry in results.entries) {
      final result = results.run.results[entry.fullDescription];
      if (result == null || result == TestResult.absent) continue;
      _items.add(itemOf(entry, result, scopePath));
    }
    _contribute(root);
  }

  /// Adds a test profile that did not run in [projectPath] (no Docker, a
  /// missing token, a false `when:`): an item `profile:<name>`, skipped as
  /// cannot-run with [reason], counted apart from pass and fail.
  static void addProfileSkip(
    String projectPath,
    String profile,
    String reason, {
    required String command,
  }) {
    _start ??= DateTime.now();
    _command ??= command;
    final (:root, :scopePath) = _scope(projectPath);
    _items.add(
      ResultItem(
        kind: ResultItemKind.test,
        id: 'profile:$profile',
        scope: ResultScope(ResultScopeKind.project, scopePath),
        status: ResultStatus.skip,
        subStatus: ResultSubStatus.cannotRun,
        reason: reason,
      ),
    );
    _contribute(root);
  }

  static ({String root, String scopePath}) _scope(String projectPath) {
    final project = p.normalize(p.absolute(projectPath));
    final root = findWorkspaceRootOrNull(project) ?? project;
    final scopePath = p.equals(root, project)
        ? '.'
        : p.split(p.relative(project, from: root)).join('/');
    return (root: root, scopePath: scopePath);
  }

  /// Hands the record of everything recorded so far to the run recorder.
  static void _contribute(String root) {
    final failed = _items.any(
      (i) =>
          i.status == ResultStatus.fail &&
          i.subStatus != ResultSubStatus.expectedFailure,
    );
    final host = reposHostId(findReposRoot(root) ?? root);
    RunRecorder.contribute(
      RunRecord(
        id: newRunId(_start!, host),
        tool: 'testkit',
        command: _command!,
        toolVersion: TestKitVersionInfo.versionShort,
        dartSdk: Platform.version.split(' ').first,
        host: host,
        os: Platform.operatingSystem,
        start: _start!,
        end: DateTime.now(),
        root: root,
        exitCode: failed ? 1 : 0,
        items: List.of(_items),
      ),
    );
  }

  /// One test as an item: its id (or its description), its project, its
  /// result; a failure the test expects is an expected failure.
  static ResultItem itemOf(TestEntry entry, TestResult result, String scope) =>
      ResultItem(
        kind: ResultItemKind.test,
        id: entry.id ?? entry.fullDescription,
        scope: ResultScope(ResultScopeKind.project, scope),
        status: switch (result) {
          TestResult.ok => ResultStatus.pass,
          TestResult.fail => ResultStatus.fail,
          TestResult.skip || TestResult.absent => ResultStatus.skip,
        },
        subStatus: result == TestResult.fail && entry.expectation == 'FAIL'
            ? ResultSubStatus.expectedFailure
            : null,
        test: TestDetails(
          file: entry.suite ?? '',
          name: entry.description,
          groups: entry.groups == null || entry.groups!.isEmpty
              ? const []
              : entry.groups!.split(' > '),
          result: result.label,
          expectation: entry.expectation,
        ),
      );
}
