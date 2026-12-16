import '../util/format_helpers.dart';
import 'expected_to_fail.dart';

/// Represents a single test entry with parsed metadata from its description.
class TestEntry {
  /// The test ID (text before the first colon), or null if no ID found.
  final String? id;

  /// The full test description as reported by `dart test`.
  final String fullDescription;

  /// The human-readable description (without ID prefix, date, expectation).
  final String description;

  /// The creation date extracted from `[YYYY-MM-DD HH:MM]`, or null.
  final DateTime? creationDate;

  /// The expected result: `OK` (pass) or `FAIL`.
  final String expectation;

  /// The test group path (e.g., `padTwo` or `DartTestParser > parseJsonOutput`).
  final String? groups;

  /// The test suite (file path) this test belongs to.
  final String? suite;

  /// The changes that make this test fail, from `(FAIL <change-id>, …)`:
  /// the expected-to-fail convention (`expected_to_fail.dart`). Empty for a
  /// test without them.
  final List<String> changeIds;

  TestEntry({
    this.id,
    required this.fullDescription,
    required this.description,
    this.groups,
    this.creationDate,
    this.expectation = 'OK',
    this.suite,
    this.changeIds = const [],
  });

  /// Whether a change is expected to make this test fail: a failure is
  /// green, a pass is red.
  bool get expectedToFailByChange =>
      expectation == 'FAIL' && changeIds.isNotEmpty;

  /// Returns the display label for the tracking table.
  ///
  /// Format: `<ID>: <description> [<creation date>]` or just `<description>`.
  String get displayLabel {
    final buf = StringBuffer();
    if (id != null) buf.write('$id: ');
    buf.write(description);
    if (creationDate != null) {
      final d = creationDate!;
      buf.write(
        ' [${padTwo(d.year)}-${padTwo(d.month)}-${padTwo(d.day)} '
        '${padTwo(d.hour)}:${padTwo(d.minute)}]',
      );
    }
    return buf.toString();
  }

  /// Returns the description column content for tracking tables.
  ///
  /// Includes the description, optional creation date bracket, and
  /// `(FAIL)` marker when the expectation is FAIL.
  String get descriptionLabel {
    final buf = StringBuffer(description);
    if (creationDate != null) {
      final d = creationDate!;
      buf.write(
        ' [${padTwo(d.year)}-${padTwo(d.month)}-${padTwo(d.day)} '
        '${padTwo(d.hour)}:${padTwo(d.minute)}]',
      );
    }
    buf.write(expectationSuffixText(expectation, changeIds));
    return buf.toString();
  }

  /// Returns the sort key based on creation date.
  ///
  /// Tests without a creation date sort after dated tests.
  DateTime get sortDate => creationDate ?? DateTime(9999);

  @override
  String toString() => 'TestEntry($displayLabel, expect=$expectation)';
}
