/// The expected-to-fail convention: a test whose assertion a change makes
/// false is marked, not deleted, until the change lands; then it is inverted
/// and archived.
///
/// * **Marked:** its description ends with `(FAIL <change-id>)` — several
///   change ids separated by commas — and it carries the tag
///   [expectedFailTag], so `dart test -t expected-fail` / `-x expected-fail`
///   select it with the plain runner. The marker is the existing `(FAIL)`
///   expectation with the change named; the tag is for the runner, because
///   `dart test --reporter json` reports no tags, so testkit reads the
///   description.
/// * **Reported:** a marked test that fails is green — the change has not
///   landed yet and the test says what it will end; one that passes is red —
///   the change has landed (invert it) or the marker is wrong.
/// * **Inverted and archived:** once the change is implemented, the test is
///   rewritten to assert that the old behaviour is gone ("x no longer works
///   this way"), loses its marker and moves to [archivedTestsFolder]
///   `/<change-id>/`, where it runs with the suite and keeps the removed
///   behaviour from coming back.
library;

import 'test_entry.dart';
import 'test_run_results.dart';
import 'test_run.dart';

/// The tag a marked test carries (declare it in `dart_test.yaml`).
const expectedFailTag = 'expected-fail';

/// The folder, relative to the package, the inverted tests are archived in,
/// one subfolder per change id.
const archivedTestsFolder = 'test/archived';

/// One change id: no white space, comma or parenthesis.
const _changeId = r'[^()\s,]+';

/// `(PASS)`, `(FAIL)` or `(FAIL <change-id>[, <change-id>…])` at the end of
/// a test description.
final expectationSuffixPattern = RegExp(
  '\\((?:(PASS)|FAIL(?:\\s+($_changeId(?:\\s*,\\s*$_changeId)*))?)\\)\\s*\$',
);

/// The expected result a description's suffix states.
typedef ExpectationSuffix = ({
  String expectation,
  List<String> changeIds,
  int start,
});

/// Reads the expectation suffix of [text], or null when it has none.
ExpectationSuffix? readExpectationSuffix(String text) {
  final m = expectationSuffixPattern.firstMatch(text);
  if (m == null) return null;
  final ids = m.group(2);
  return (
    expectation: m.group(1) == 'PASS' ? 'OK' : 'FAIL',
    changeIds: ids == null
        ? const <String>[]
        : [for (final id in ids.split(',')) id.trim()],
    start: m.start,
  );
}

/// The suffix a description is written with: ` (FAIL)`, ` (FAIL <ids>)` or
/// nothing for an `OK` expectation.
String expectationSuffixText(String expectation, List<String> changeIds) {
  if (expectation != 'FAIL') return '';
  return changeIds.isEmpty ? ' (FAIL)' : ' (FAIL ${changeIds.join(', ')})';
}

/// The marked tests of a run, split by what they did.
class ExpectedToFailOutcome {
  /// Marked tests that failed, as the change expects (green).
  final List<TestEntry> failingAsExpected;

  /// Marked tests that passed although a change expects them to fail (red).
  final List<TestEntry> passingUnexpectedly;

  const ExpectedToFailOutcome({
    this.failingAsExpected = const [],
    this.passingUnexpectedly = const [],
  });

  /// The marked tests of [results] and what each did.
  factory ExpectedToFailOutcome.of(TestRunResults results) {
    final failing = <TestEntry>[];
    final passing = <TestEntry>[];
    for (final entry in results.entries) {
      if (!entry.expectedToFailByChange) continue;
      switch (results.run.getResult(entry.fullDescription)) {
        case TestResult.fail:
          failing.add(entry);
        case TestResult.ok:
          passing.add(entry);
        case TestResult.skip:
        case TestResult.absent:
          break;
      }
    }
    return ExpectedToFailOutcome(
      failingAsExpected: failing,
      passingUnexpectedly: passing,
    );
  }

  /// Whether the run had a marked test that ran.
  bool get isEmpty => failingAsExpected.isEmpty && passingUnexpectedly.isEmpty;

  /// [failedTests] as the verdict counts them: a marked test that fails is
  /// not a failure, one that passes is.
  int verdictFailures(int failedTests) =>
      failedTests - failingAsExpected.length + passingUnexpectedly.length;

  /// The summary line, or null when no marked test ran.
  String? describe() {
    if (isEmpty) return null;
    return 'Expected to fail by a change: ${failingAsExpected.length} '
        'failing as expected, ${passingUnexpectedly.length} passing';
  }
}
