/// Issue ids: `<quest key>-<date code>[<clash letter>]` (build_tom
/// `issues_in_quests.md` § 4).
///
/// The date code is six characters read from a UTC time: year, month, day and
/// hour as the todo prefix reads them, then the minute and the second, one
/// character each. Every position's alphabet is in Unicode code-point order,
/// so the ids of one quest sort by time.
library;

import 'package:tom_todo_model/tom_todo_model.dart' show tomIsIssueId;

/// The year the first letter `a` stands for.
const int issueYearBase = 2026;

const String _lower = 'abcdefghijklmnopqrstuvwxyz';
const String _upper = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';

/// The day alphabet: `a`–`z` for 1–26, then `ß ä ñ ö ü` for 27–31.
const String issueDayAlphabet =
    '$_lower'
    'ßäñöü';

/// The minute and second alphabet: 60 characters, 0–59.
const String issueTimeAlphabet =
    '$_upper$_lower'
    'ÄÖÜäöüŒœ';

/// The clash letters appended when an id is taken.
const String issueClashLetters = _lower;

/// The date code of [time] (taken in UTC).
String issueDateCode(DateTime time) {
  final t = time.toUtc();
  final year = t.year - issueYearBase;
  if (year < 0 || year >= _lower.length) {
    throw RangeError(
      'An issue id encodes the years $issueYearBase to '
      '${issueYearBase + _lower.length - 1}: ${t.year}',
    );
  }
  return '${_lower[year]}${_lower[t.month - 1]}${issueDayAlphabet[t.day - 1]}'
      '${_lower[t.hour]}${issueTimeAlphabet[t.minute]}'
      '${issueTimeAlphabet[t.second]}';
}

/// The UTC time [code] (a date code, six characters) stands for, or null
/// when it is none.
DateTime? issueDateCodeTime(String code) {
  if (code.length != 6) return null;
  final year = _lower.indexOf(code[0]);
  final month = _lower.indexOf(code[1]);
  final day = issueDayAlphabet.indexOf(code[2]);
  final hour = _lower.indexOf(code[3]);
  final minute = issueTimeAlphabet.indexOf(code[4]);
  final second = issueTimeAlphabet.indexOf(code[5]);
  if (year < 0 || month < 0 || month > 11 || day < 0 || hour < 0) return null;
  if (hour > 23 || minute < 0 || second < 0) return null;
  return DateTime.utc(
    issueYearBase + year,
    month + 1,
    day + 1,
    hour,
    minute,
    second,
  );
}

/// The parts of an issue id.
class IssueIdParts {
  const IssueIdParts(this.key, this.code, this.clash);

  /// The quest key (`TC`).
  final String key;

  /// The six-character date code.
  final String code;

  /// The clash letter, or empty.
  final String clash;

  /// When the issue was created, as its code says (UTC).
  DateTime? get time => issueDateCodeTime(code);
}

/// [id]'s parts, or null when it is no issue id.
IssueIdParts? parseIssueId(String id) {
  if (!tomIsIssueId(id)) return null;
  final dash = id.indexOf('-');
  final rest = id.substring(dash + 1);
  return IssueIdParts(
    id.substring(0, dash),
    rest.substring(0, 6),
    rest.substring(6),
  );
}

/// The id of a new issue of the quest keyed [key] created at [time]: the key
/// and the date code, with the first clash letter that makes it free.
///
/// An id counts as taken when it equals one of [taken] **ignoring case**:
/// GitHub labels are unique without regard to case, and `TC-alfkQd` and
/// `TC-alfkqd` would share the label `tom-issue:<id>`. Throws [StateError]
/// when every clash letter is taken.
String allocateIssueId(String key, DateTime time, Iterable<String> taken) {
  final folded = {for (final t in taken) t.toLowerCase()};
  final base = '$key-${issueDateCode(time)}';
  if (!folded.contains(base.toLowerCase())) return base;
  for (final letter in issueClashLetters.split('')) {
    final id = '$base$letter';
    if (!folded.contains(id.toLowerCase())) return id;
  }
  throw StateError('Every clash letter of $base is taken');
}
