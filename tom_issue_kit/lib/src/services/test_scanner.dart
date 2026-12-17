/// Test scanner for discovering issue-linked tests in workspace projects.
///
/// Scans a project's test sources for test IDs (build_tom
/// `issues_in_quests.md` § 6.1):
/// - Issue-linked: `<issue id>[-<module part>]` (`TC-alfkqd-PAR-7`; the
///   issue id alone, `TC-alfkqd`, is the stub of a test still to be written).
///   A test ID is issue-linked when its second segment is a date code with an
///   optional clash letter; whether its first segment is a quest key is
///   checked where the issue is resolved (`:validate`).
/// - Regular: `<PROJECT_ID>-<project-specific part>` (`D4SRC-PAR-15`). The
///   old issue form `<PROJECT_ID>-<number>-<part>` is a regular ID too.
///
/// A test carries its ID in one of two places, in every language testkit
/// runs (see [testLanguages]):
/// - **In its name**, where the framework takes free text: the name starts
///   with `<ID>: ` (`test('TC-alfkqd-PAR-7: parses', ...)`), the form testkit
///   reads the ID from.
/// - **In a marker comment** on the line above the test's declaration, where
///   the name is an identifier (`// test-id: TC-alfkqd-PAR-7` above
///   `func TestParse(t *testing.T)`; `#` in Python). The declaration's name is
///   kept as [TestIdMatch.identifier]; a testkit baseline lists such a test
///   under that name.
///
/// The patterns read the letters of the date code (`äñößü`, `ÄÖÜ`, `Œœ`).
///
/// Used by the traversal executors (:scan, :promote, :validate, :sync,
/// :aggregate) and the issue commands that read an issue's tests
/// (:testing, :verify, :rename-issue).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart' show isSkippedFolderName;

import '../quests/issue_ids.dart' show issueDayAlphabet, issueTimeAlphabet;

/// A discovered test ID in a source file.
class TestIdMatch {
  /// The full test ID (e.g., 'TC-alfkqd-PAR-7', 'D4SRC-PAR-15').
  final String testId;

  /// The ID's first segment: the quest key of an issue-linked ID (`TC`),
  /// the project ID of a regular one (`D4SRC`).
  final String prefix;

  /// The issue ID of an issue-linked test (`TC-alfkqd`), else null.
  final String? issueId;

  /// What follows the issue ID (an issue-linked test's module part, `PAR-7`;
  /// empty for a stub) or the first segment (a regular test's
  /// project-specific part, `PAR-15`).
  final String part;

  /// Absolute path to the test file.
  final String filePath;

  /// Line number (1-based) where the test ID was found (the marker comment's
  /// line for a marked test).
  final int line;

  /// The full source line the ID was found on, trimmed.
  final String description;

  /// The name the test runner reports for the test when the ID is not in
  /// it: the declaration below a marker comment or annotation (`TestParse`,
  /// `test_parse`, `parseEmpty`; Google Test's `Suite.Name`). Null when the
  /// ID is in the reported name itself.
  final String? identifier;

  /// The test's description: its name after `<ID>: ` without the creation
  /// date and expectation testkit strips too, or for a marked test the
  /// declaration's name ([identifier]); empty when neither is known.
  final String name;

  /// The language of the test file ([TestLanguage.name]).
  final String language;

  /// Every line (1-based) that spells the ID: the marker comment and the
  /// declaration below it when that names the ID too. Defaults to [line].
  final List<int> lines;

  TestIdMatch({
    required this.testId,
    required this.prefix,
    this.issueId,
    required this.part,
    required this.filePath,
    required this.line,
    required this.description,
    this.identifier,
    this.name = '',
    this.language = 'dart',
    List<int>? lines,
  }) : lines = lines ?? [line];

  /// Whether this is an issue-linked test (its ID starts with an issue ID).
  bool get isIssueLinked => issueId != null;

  /// Whether this is a stub: the issue ID alone, the test not written yet.
  bool get isStub => isIssueLinked && part.isEmpty;

  /// The line-comment prefix of the test's language (`//`, `#` in Python).
  String get commentPrefix => testLanguageNamed(language).commentPrefix;

  @override
  String toString() => 'TestIdMatch($testId at $filePath:$line)';
}

/// A testkit baseline's runs and each row's result per run
/// ([TestScanner.parseBaselineHistory]).
class BaselineHistory {
  const BaselineHistory(this.runs, this.results);

  /// The runs, oldest first, as `MMDD_HHMM`.
  final List<String> runs;

  /// Row key ([TestScanner.parseBaseline]) -> the result per run (`OK`, `X`,
  /// `-`, or empty).
  final Map<String, List<String>> results;

  /// The results per run of the test [match]: one row's, or for several
  /// rows (subtests, parameters) `X` where any failed, `OK` where all
  /// passed, else the first row's; null when the baseline has no row of it.
  List<String>? resultsOf(TestIdMatch match) {
    final keys = baselineRowKeys(match, results.keys);
    if (keys.isEmpty) return null;
    return [
      for (var r = 0; r < runs.length; r++)
        () {
          final cells = [for (final k in keys) results[k]![r]];
          if (cells.contains('X')) return 'X';
          if (cells.every((c) => c == 'OK')) return 'OK';
          return cells.first;
        }(),
    ];
  }
}

/// The date code of an issue ID with its optional clash letter (build_tom
/// `issues_in_quests.md` § 4.1): year, month, day, hour, minute, second.
const String testIdDateCodePattern =
    '[a-z][a-l][a-z$issueDayAlphabet][a-x][$issueTimeAlphabet]{2}[a-z]?';

/// An issue ID: a quest key and a date code (`TC-alfkqd`, `TC-alfkqda`).
const String testIdIssuePattern = '[A-Z][A-Z0-9]{1,5}-$testIdDateCodePattern';

/// A module part of an issue-linked test ID, or the project-specific part of
/// a regular one: segments of upper-case letters and digits joined by `-`,
/// starting with an upper-case letter or a digit (`PAR-7`, `PAR-15B`, `7`).
const String testIdPartPattern = '[A-Z0-9][A-Z0-9]*(?:-[A-Z0-9]+)*';

/// A regular test ID: upper-case segments joined by `-`, each optionally
/// followed by a number (`D4SRC-PAR-15`, `IK-EXE-SYN-3`, the old `D4-42-PAR-7`).
const String _regularPattern =
    r'[A-Z][A-Z0-9]*(?:-\d+)?(?:-[A-Z][A-Z0-9]*(?:-\d+)?)*';

/// A test ID, issue-linked or regular.
const String _idPattern =
    '(?:$testIdIssuePattern(?:-$testIdPartPattern)?|$_regularPattern)';

final RegExp _linkedId = RegExp(
  '^($testIdIssuePattern)(?:-($testIdPartPattern))?\$',
);
final RegExp _regularId = RegExp('^$_regularPattern\$');

/// The parts of a test ID.
typedef TestIdParts = ({String prefix, String? issueId, String part});

/// [id]'s parts (§ 6.1): an issue-linked ID's issue ID and module part, a
/// regular ID's first segment and the rest; null when [id] is no test ID.
TestIdParts? parseTestId(String id) {
  final linked = _linkedId.firstMatch(id);
  if (linked != null) {
    final issueId = linked.group(1)!;
    return (
      prefix: issueId.substring(0, issueId.indexOf('-')),
      issueId: issueId,
      part: linked.group(2) ?? '',
    );
  }
  final dash = id.indexOf('-');
  if (dash < 0 || !_regularId.hasMatch(id)) return null;
  return (
    prefix: id.substring(0, dash),
    issueId: null,
    part: id.substring(dash + 1),
  );
}

/// The shape of a test ID written with lower-case letters: an upper-case
/// first segment, then segments of letters and digits (`GEN-055a`,
/// `WONEQR52-S1a`, `WONEQR51-7b-script`, `TC-alfkqd-PAR-7a`). Such a name is
/// no test ID, so `:validate` warns about it ([isNearTestId], [nearTestId]).
const String _nearRegularPattern = r'[A-Z][A-Z0-9]*(?:-[A-Za-z0-9]+)+';

final RegExp _nearRegularId = RegExp('^$_nearRegularPattern\$');

/// An issue ID with the rest of a name after it: the date code is lower case
/// by design, only the rest is checked.
final RegExp _linkedNear = RegExp('^($testIdIssuePattern)-(.+)\$');

final RegExp _lowerCase = RegExp('[a-z]');
final RegExp _lowerCaseRun = RegExp('[a-z]+');
final RegExp _variantLetter = RegExp('(?<=[A-Z0-9])([a-z])');
final RegExp _word = RegExp(r'^[A-Z]?[a-z][a-z0-9]*$');

/// Whether [text] is a test ID but for lower-case letters in its segments
/// (outside an issue ID's date code): no test ID, so `:validate` warns.
bool isNearTestId(String text) {
  if (parseTestId(text) != null || !_nearRegularId.hasMatch(text)) {
    return false;
  }
  final part = _linkedNear.firstMatch(text)?.group(2) ?? text;
  return _lowerCase.hasMatch(part);
}

/// The test ID a near ID ([isNearTestId]) means, when there is exactly one
/// upper-case form; null when [text] is no near ID or its form is ambiguous.
///
/// Per segment: a lower-case letter after a digit or an upper-case letter is
/// a variant letter and starts a segment of its own (`055a` → `055-A`,
/// `S1a` → `S1-A`, `Ua` → `U-A`, `2a1` → `2-A1`); a word is written in upper
/// case (`script` → `SCRIPT`). Anything else (`14ab`, `fooBar`) has no
/// unambiguous form.
String? nearTestId(String text) {
  if (!isNearTestId(text)) return null;
  final linked = _linkedNear.firstMatch(text);
  final head = linked == null ? '' : '${linked.group(1)}-';
  final segments = <String>[];
  for (final segment in (linked?.group(2) ?? text).split('-')) {
    final upper = _upperSegment(segment);
    if (upper == null) return null;
    segments.add(upper);
  }
  final meant = '$head${segments.join('-')}';
  return parseTestId(meant) == null ? null : meant;
}

String? _upperSegment(String segment) {
  if (!_lowerCase.hasMatch(segment)) return segment;
  final runs = _lowerCaseRun.allMatches(segment);
  if (runs.every((m) => m.end - m.start == 1 && m.start > 0)) {
    return segment.replaceAllMapped(
      _variantLetter,
      (m) => '-${m[1]!.toUpperCase()}',
    );
  }
  if (_word.hasMatch(segment)) return segment.toUpperCase();
  return null;
}

/// Whether [part] is a module part a test of an issue may carry.
bool isTestIdPart(String part) =>
    RegExp('^$testIdPartPattern\$').hasMatch(part);

/// One language testkit runs tests in: which files hold its tests and how a
/// test is written there.
class TestLanguage {
  /// The language's name (`dart`, `go`, `cpp`, ...).
  final String name;

  /// Whether [fileName] is a source file of this language that may hold
  /// tests.
  final bool Function(String fileName) isTestFile;

  /// The line-comment prefix the marker comment is written with.
  final String commentPrefix;

  /// Patterns of a test name that starts with the ID; group 1 is the ID.
  late final List<RegExp> namePatterns = _names(_idPattern);

  /// [namePatterns] for a near ID ([nearTestId]); group 1 is the name's
  /// text before the colon.
  late final List<RegExp> nearNamePatterns = _names(_nearRegularPattern);

  /// The name patterns, for a given ID pattern.
  final List<RegExp> Function(String id) _names;

  /// Patterns of a test declaration; its groups, joined with `.`, are the
  /// name the runner reports.
  final List<RegExp> declarationPatterns;

  /// Lines that may stand between a marker comment and its declaration
  /// (annotations, attributes, decorators, comments).
  final RegExp skippableLine;

  TestLanguage({
    required this.name,
    required this.isTestFile,
    required this.commentPrefix,
    List<RegExp> Function(String id)? names,
    this.declarationPatterns = const [],
    RegExp? skippableLine,
  }) : _names = names ?? ((_) => const []),
       skippableLine =
           skippableLine ?? RegExp(r'^\s*(?:@|//|/\*|\*|#\[)|^\s*$');

  late final RegExp _marker = RegExp(
    '^\\s*${RegExp.escape(commentPrefix)}\\s*test-id:\\s*($_idPattern)\\s*\$',
  );

  /// The ID a marker comment on [line] names, or null.
  String? markerId(String line) => _marker.firstMatch(line)?.group(1);

  /// The ID a test name on [line] starts with, or null.
  String? nameId(String line) {
    for (final pattern in namePatterns) {
      final m = pattern.firstMatch(line);
      if (m != null) return m.group(1);
    }
    return null;
  }

  /// The near ID a test name on [line] starts with ([nearTestId]), or null.
  String? nearNameId(String line) {
    for (final pattern in nearNamePatterns) {
      final m = pattern.firstMatch(line);
      if (m != null && isNearTestId(m.group(1)!)) return m.group(1);
    }
    return null;
  }

  /// The name a declaration on [line] gives its test, or null.
  String? declaredName(String line) {
    for (final pattern in declarationPatterns) {
      final m = pattern.firstMatch(line);
      if (m == null) continue;
      final parts = [for (var g = 1; g <= m.groupCount; g++) ?m.group(g)];
      if (parts.isNotEmpty) return parts.join('.');
    }
    return null;
  }
}

/// A test name passed as the first string argument of one of [calls]
/// (`test('ID: ...'`, `it.only("ID: ..."`, `test.each([...])('ID: ...'`).
RegExp _callName(
  List<String> calls,
  String id, {
  String quotes = '\'"`',
}) => RegExp(
  '\\b(?:${calls.join('|')})(?:\\.\\w+(?:\\s*\\([^()]*\\))?)*'
  '\\s*\\(\\s*[$quotes]($id)\\s*:',
);

bool Function(String) _ext(List<String> extensions) =>
    (name) => extensions.any(name.endsWith);

/// The C declarations a marker names: a function, or Check's `START_TEST`.
final _cDeclarations = [
  RegExp(r'^\s*START_TEST\s*\(\s*(\w+)\s*\)'),
  RegExp(r'^\s*(?:static\s+)?(?:void|int)\s+(\w+)\s*\('),
];

/// The languages testkit runs tests in, by name.
final Map<String, TestLanguage> testLanguages = {
  for (final language in [
    TestLanguage(
      name: 'dart',
      isTestFile: _ext(['_test.dart']),
      commentPrefix: '//',
      names: (id) => [
        _callName(['test', 'group', 'testWidgets'], id, quotes: '\'"'),
      ],
    ),
    TestLanguage(
      name: 'go',
      isTestFile: _ext(['_test.go']),
      commentPrefix: '//',
      declarationPatterns: [RegExp(r'^\s*func\s+(\w+)\s*\(')],
    ),
    TestLanguage(
      name: 'rust',
      isTestFile: _ext(['.rs']),
      commentPrefix: '//',
      declarationPatterns: [
        RegExp(
          r'^\s*(?:pub(?:\([^)]*\))?\s+)?(?:async\s+)?(?:unsafe\s+)?'
          r'fn\s+(\w+)',
        ),
      ],
    ),
    TestLanguage(
      name: 'python',
      isTestFile: _ext(['.py']),
      commentPrefix: '#',
      declarationPatterns: [RegExp(r'^\s*(?:async\s+)?def\s+(\w+)\s*\(')],
      skippableLine: RegExp(r'^\s*(?:@|#)|^\s*$'),
    ),
    TestLanguage(
      name: 'java',
      isTestFile: _ext(['.java']),
      commentPrefix: '//',
      names: (id) => [RegExp('@DisplayName\\s*\\(\\s*"($id)\\s*:')],
      declarationPatterns: [RegExp(r'\bvoid\s+(\w+)\s*\(')],
    ),
    TestLanguage(
      name: 'kotlin',
      isTestFile: _ext(['.kt']),
      commentPrefix: '//',
      names: (id) => [
        RegExp('\\bfun\\s+`($id)\\s*:'),
        RegExp('@DisplayName\\s*\\(\\s*"($id)\\s*:'),
        _callName([
          'test',
          'context',
          'describe',
          'it',
          'should',
          'xtest',
          'xit',
        ], id, quotes: '"'),
        RegExp('^\\s*"($id)\\s*:[^"]*"\\s*(?:\\{|\\.config\\b)'),
      ],
      declarationPatterns: [RegExp(r'\bfun\s+(\w+)\s*\(')],
    ),
    TestLanguage(
      name: 'scala',
      isTestFile: _ext(['.scala']),
      commentPrefix: '//',
      names: (id) => [
        _callName([
          'test',
          'describe',
          'it',
          'ignore',
          'property',
        ], id, quotes: '"'),
        RegExp(
          '^\\s*"($id)\\s*:[^"]*"\\s+'
          '(?:in|should|must|can|ignore|taggedAs)\\b',
        ),
      ],
      declarationPatterns: [RegExp(r'\bdef\s+(\w+)')],
    ),
    TestLanguage(
      name: 'javascript',
      isTestFile: _ext(['.js', '.mjs', '.cjs', '.jsx']),
      commentPrefix: '//',
      names: (id) => [
        _callName(['test', 'it', 'describe', 'suite', 'context', 'specify'], id),
      ],
    ),
    TestLanguage(
      name: 'typescript',
      isTestFile: (name) =>
          !name.endsWith('.d.ts') &&
          ['.ts', '.tsx', '.mts', '.cts'].any(name.endsWith),
      commentPrefix: '//',
      names: (id) => [
        _callName(['test', 'it', 'describe', 'suite', 'context', 'specify'], id),
      ],
    ),
    TestLanguage(
      name: 'c',
      isTestFile: _ext(['.c']),
      commentPrefix: '//',
      declarationPatterns: _cDeclarations,
    ),
    TestLanguage(
      name: 'cpp',
      isTestFile: _ext(['.cc', '.cpp', '.cxx', '.c++']),
      commentPrefix: '//',
      names: (id) => [
        RegExp(
          '\\b(?:TEST_CASE|SCENARIO|SECTION|SUBCASE)\\s*\\(\\s*'
          '"($id)\\s*:',
        ),
        RegExp(
          '\\bTEST_CASE_METHOD\\s*\\(\\s*\\w+\\s*,\\s*"($id)\\s*:',
        ),
      ],
      declarationPatterns: [
        RegExp(
          r'^\s*(?:TEST|TEST_F|TEST_P|TYPED_TEST|TYPED_TEST_P)\s*\(\s*'
          r'(\w+)\s*,\s*(\w+)\s*\)',
        ),
        RegExp(r'^\s*BOOST_(?:AUTO_)?(?:FIXTURE_)?TEST_CASE\s*\(\s*(\w+)'),
        ..._cDeclarations,
      ],
    ),
  ])
    language.name: language,
};

/// The language named [name] (Dart for an unknown name).
TestLanguage testLanguageNamed(String name) =>
    testLanguages[name] ?? testLanguages['dart']!;

/// The language whose test files [fileName] belongs to, or null.
TestLanguage? testLanguageOf(String fileName) {
  for (final language in testLanguages.values) {
    if (language.isTestFile(fileName)) return language;
  }
  return null;
}

/// Folders the scanner enters at no depth: installed dependencies and
/// bytecode caches.
const _skippedFolders = {'node_modules', '__pycache__'};

/// Folders the scanner does not enter directly under the project root: build
/// output, vendored dependencies, virtual environments and testkit's own
/// output. Deeper down the names are ordinary folders (`test/build/`).
const _skippedRootFolders = {
  'build',
  'target',
  'dist',
  'out',
  'coverage',
  'vendor',
  'venv',
  'testlog',
};

/// A folder holding one of these is a project of its own, scanned when the
/// traversal visits it.
const _projectFiles = [
  'pubspec.yaml',
  'package.json',
  'go.mod',
  'Cargo.toml',
  'pyproject.toml',
  'setup.py',
  'pom.xml',
  'build.gradle',
  'build.gradle.kts',
  'build.sbt',
  'buildkit.yaml',
];

/// The comment that marks a source file whose test IDs are data, not tests
/// (the fixtures of issuekit's own tests): the scanner skips the file.
const String fixtureIdsMarker = 'issuekit: fixture-ids';

/// How many lines a marker comment or annotation may stand above the
/// declaration it names.
const _declarationLookahead = 8;

/// Scans project test sources for test ID patterns.
///
/// This class encapsulates filesystem operations for scanning, making it
/// easy to mock for testing.
/// A test name that is a test ID but for lower-case letters in its segments
/// ([isNearTestId]), where it stands.
class NearTestId {
  /// The name's text before the colon (`GEN-055a`).
  final String name;

  /// The test ID it means (`GEN-055-A`, [nearTestId]); null when no
  /// upper-case form is unambiguous (`GEN-14ab`).
  final String? parseable;

  /// The file it is in.
  final String filePath;

  /// Its line, 1-based.
  final int line;

  const NearTestId({
    required this.name,
    required this.parseable,
    required this.filePath,
    required this.line,
  });
}

class TestScanner {
  /// Scan a project directory for all test IDs.
  ///
  /// Walks [projectPath] (not into hidden folders, dependency and build
  /// folders, or nested projects) and reads every test source of a language
  /// in [testLanguages].
  ///
  /// Returns a list of [TestIdMatch] for all discovered tests.
  List<TestIdMatch> scanProject(String projectPath) => [
    for (final (file, language) in _testFiles(projectPath))
      ..._scanFile(file, language),
  ];

  /// The test names in [projectPath] that are IDs but for lower-case letters
  /// in their segments ([isNearTestId]): no test ID to the scanner, so
  /// `:validate` warns about them.
  List<NearTestId> nearIdsIn(String projectPath) {
    final found = <NearTestId>[];
    for (final (file, language) in _testFiles(projectPath)) {
      final lines = _testSourceLines(file);
      if (lines == null) continue;
      for (var i = 0; i < lines.length; i++) {
        var name = language.nearNameId(lines[i]);
        // A call whose name stands on the next line, as in [_scanFile].
        if (name == null &&
            lines[i].trimRight().endsWith('(') &&
            i + 1 < lines.length) {
          name = language.nearNameId(
            lines[i].trimRight() + lines[i + 1].trimLeft(),
          );
        }
        if (name == null) continue;
        found.add(
          NearTestId(
            name: name,
            parseable: nearTestId(name),
            filePath: file.path,
            line: i + 1,
          ),
        );
      }
    }
    return found;
  }

  /// The test sources of [projectPath] with their language: not in hidden
  /// folders, dependency and build folders, or nested projects.
  Iterable<(File, TestLanguage)> _testFiles(String projectPath) sync* {
    final root = Directory(projectPath);
    if (!root.existsSync()) return;
    yield* _testFilesIn(root, isProjectRoot: true);
  }

  Iterable<(File, TestLanguage)> _testFilesIn(
    Directory folder, {
    required bool isProjectRoot,
  }) sync* {
    if (!isProjectRoot &&
        _projectFiles.any((f) => File(p.join(folder.path, f)).existsSync())) {
      return;
    }
    final entries = folder.listSync(followLinks: false)
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final entry in entries) {
      final name = p.basename(entry.path);
      if (entry is Directory) {
        if (isSkippedFolderName(name) ||
            _skippedFolders.contains(name) ||
            (isProjectRoot && _skippedRootFolders.contains(name))) {
          continue;
        }
        yield* _testFilesIn(entry, isProjectRoot: false);
      } else if (entry is File) {
        final language = testLanguageOf(name);
        if (language != null) yield (entry, language);
      }
    }
  }

  /// [file]'s lines, or null when it cannot be read or holds test IDs as
  /// data (an issuekit fixture says so with [fixtureIdsMarker]).
  List<String>? _testSourceLines(File file) {
    final String content;
    try {
      content = file.readAsStringSync();
    } on FileSystemException {
      return null;
    }
    if (content.contains(fixtureIdsMarker)) return null;
    return content.split('\n');
  }

  /// Scan a project for tests linked to the issue [issueId].
  List<TestIdMatch> scanForIssue(String projectPath, String issueId) {
    return scanProject(projectPath).where((m) => m.issueId == issueId).toList();
  }

  /// Scan a single test file for test IDs.
  List<TestIdMatch> _scanFile(File file, TestLanguage language) {
    final String content;
    try {
      content = file.readAsStringSync();
    } on FileSystemException {
      return const [];
    }
    // A file whose sources hold test IDs as data (an issuekit fixture) says
    // so; its IDs are no tests.
    if (content.contains(fixtureIdsMarker)) return const [];
    // Most source files name no test ID at all.
    if (!content.contains('test-id:') &&
        !content.contains(RegExp('$_idPattern\\s*:'))) {
      return const [];
    }

    final results = <TestIdMatch>[];
    final lines = content.split('\n');
    // The declaration line a marker already took, with its ID.
    final taken = <int>{};

    for (var i = 0; i < lines.length; i++) {
      if (taken.contains(i)) continue;
      var line = lines[i];
      final markerId = language.markerId(line);
      var nameId = markerId == null ? language.nameId(line) : null;
      // A call whose name stands on the next line (`test(` and then
      // `'ID: ...'`, as the formatter wraps a long name): the ID is on that
      // line.
      if (markerId == null &&
          nameId == null &&
          line.trimRight().endsWith('(') &&
          i + 1 < lines.length) {
        final joined = line.trimRight() + lines[i + 1].trimLeft();
        nameId = language.nameId(joined);
        if (nameId != null) {
          i++;
          line = joined;
        }
      }
      final rawId = markerId ?? nameId;
      if (rawId == null) continue;
      final parts = parseTestId(rawId);
      if (parts == null) continue;

      // A marker, or a name in an annotation (`@DisplayName`), names the
      // declaration below it.
      final idLines = [i + 1];
      String? identifier;
      if (markerId != null || line.trimLeft().startsWith('@')) {
        final declaration = _declarationBelow(lines, i, language);
        if (declaration != null) {
          identifier = language.declaredName(lines[declaration]);
          if (language.nameId(lines[declaration]) == rawId) {
            taken.add(declaration);
            idLines.add(declaration + 1);
          }
        }
      }

      results.add(
        TestIdMatch(
          testId: rawId,
          prefix: parts.prefix,
          issueId: parts.issueId,
          part: parts.part,
          filePath: file.path,
          line: i + 1,
          description: line.trim(),
          identifier: identifier,
          name: markerId != null
              ? (identifier ?? '')
              : _nameAfterId(line, rawId),
          language: language.name,
          lines: idLines,
        ),
      );
    }

    return results;
  }

  /// The index of the declaration line below line [from], skipping
  /// annotations and comments; null when none follows closely.
  int? _declarationBelow(List<String> lines, int from, TestLanguage language) {
    for (
      var j = from + 1;
      j < lines.length && j <= from + _declarationLookahead;
      j++
    ) {
      if (language.declaredName(lines[j]) != null ||
          language.nameId(lines[j]) != null) {
        return j;
      }
      if (!language.skippableLine.hasMatch(lines[j])) return null;
    }
    return null;
  }

  /// Read the latest testkit baseline from a project.
  ///
  /// Looks for `baseline_*.csv` in `testlog/` (where testkit writes them),
  /// else in `doc/` (where older testkit versions wrote them), and returns
  /// the contents of the most recent one (by name, last wins).
  ///
  /// Returns null if no baseline exists.
  String? readLatestBaseline(String projectPath) {
    for (final folder in ['testlog', 'doc']) {
      final dir = Directory(p.join(projectPath, folder));
      if (!dir.existsSync()) continue;
      final baselines =
          dir
              .listSync()
              .whereType<File>()
              .where(
                (f) =>
                    p.basename(f.path).startsWith('baseline_') &&
                    f.path.endsWith('.csv'),
              )
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      if (baselines.isNotEmpty) return baselines.last.readAsStringSync();
    }
    return null;
  }

  /// Parse a testkit baseline CSV into a map of row key → status.
  ///
  /// The baseline CSV has columns: ID, Groups, Description, then result
  /// columns; the table ends at the first empty line. A row with an ID is
  /// keyed by the ID; a row without one (a test whose runner reports an
  /// identifier) by [rowKey] of its groups and description. The status is
  /// the last result column.
  Map<String, String> parseBaseline(String csvContent) {
    final lines = csvContent.split('\n');
    if (lines.length < 2) return {};

    final results = <String, String>{};
    final headerParts = _parseCsvLine(lines[0]);
    if (headerParts.length < 4) return {};

    for (var i = 1; i < lines.length; i++) {
      if (lines[i].trim().isEmpty) break;
      final parts = _parseCsvLine(lines[i]);
      if (parts.length < 4) continue;
      final id = parts[0].trim();
      final status = parts.last.trim();
      results[id.isNotEmpty ? id : rowKey(parts[1], parts[2])] = status;
    }

    return results;
  }

  /// Parse a testkit baseline CSV into its runs and each row's result per
  /// run, keyed like [parseBaseline]. A run is named by its column's
  /// timestamp as `MMDD_HHMM` (`[02-11 08:00]` -> `0211_0800`; a second run of
  /// the same minute gets `_2`); a result is the part of the cell before `/`
  /// (`OK`, `X`, `-`), empty where the cell is.
  BaselineHistory parseBaselineHistory(String csvContent) {
    final lines = csvContent.split('\n');
    final header = _parseCsvLine(lines.first);
    if (header.length < 4) return const BaselineHistory([], {});
    final runs = <String>[];
    for (final cell in header.skip(3)) {
      final m = RegExp(r'\[(\d\d)-(\d\d) (\d\d):(\d\d)\]').firstMatch(cell);
      var label = m == null ? cell.trim() : '${m[1]}${m[2]}_${m[3]}${m[4]}';
      var n = 2;
      final base = label;
      while (runs.contains(label)) {
        label = '${base}_${n++}';
      }
      runs.add(label);
    }
    final results = <String, List<String>>{};
    for (var i = 1; i < lines.length; i++) {
      if (lines[i].trim().isEmpty) break;
      final parts = _parseCsvLine(lines[i]);
      if (parts.length < 4) continue;
      final id = parts[0].trim();
      results[id.isNotEmpty ? id : rowKey(parts[1], parts[2])] = [
        for (var r = 0; r < runs.length; r++)
          3 + r < parts.length ? parts[3 + r].split('/').first.trim() : '',
      ];
    }
    return BaselineHistory(runs, results);
  }

  /// The key [parseBaseline] gives a row without an ID.
  static String rowKey(String groups, String description) =>
      '\u0001$groups\u0001$description';

  /// CSV line parser that handles quoted fields and doubled quotes.
  List<String> _parseCsvLine(String line) {
    final parts = <String>[];
    var current = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (c == ',' && !inQuotes) {
        parts.add(current.toString());
        current = StringBuffer();
      } else {
        current.write(c);
      }
    }
    parts.add(current.toString().replaceAll('\r', ''));
    return parts;
  }
}

/// The free-text name on [line] after `<id>:`, up to the quote that opened
/// it, without testkit's ` [<creation date>]` and ` (PASS|FAIL)`.
String _nameAfterId(String line, String id) {
  final at = line.indexOf(id);
  if (at < 0) return '';
  final quote = at > 0 ? line[at - 1] : '';
  var rest = line
      .substring(at + id.length)
      .replaceFirst(RegExp(r'^\s*:\s*'), '');
  if ('\'"`'.contains(quote) && quote.isNotEmpty) {
    final end = rest.indexOf(quote);
    if (end >= 0) rest = rest.substring(0, end);
  }
  return rest
      .replaceFirst(RegExp(r'\s*\((?:PASS|FAIL)\)\s*$'), '')
      .replaceFirst(RegExp(r'\s*\[\d{4}-\d{2}-\d{2}[^\]]*\]\s*$'), '')
      .trim();
}

/// The status a testkit baseline ([TestScanner.parseBaseline]) gives the
/// test [match], or null when it lists no row of it.
///
/// A row whose ID is the test's ID is its row. Otherwise, for a test whose
/// runner reports an identifier ([TestIdMatch.identifier]), its rows are
/// those without an ID whose name is that identifier, the way each runner
/// writes it: `TestParse` and its subtests `TestParse/...` (Go),
/// `tests::parse` (Rust), `test_parse[...]` (pytest parameters),
/// `parseEmpty()` (JUnit), `Name` in group `Suite` (Google Test's
/// `Suite.Name`). Several rows (subtests, parameters) give the first status
/// that is not OK, else OK.
String? baselineStatus(TestIdMatch match, Map<String, String> statuses) {
  final found = [
    for (final key in baselineRowKeys(match, statuses.keys)) statuses[key]!,
  ];
  if (found.isEmpty) return null;
  return found.firstWhere(
    (s) => !s.startsWith('OK'),
    orElse: () => found.first,
  );
}

/// The keys ([TestScanner.parseBaseline]) of the baseline rows that belong
/// to the test [match], by the rules of [baselineStatus]; empty when none.
List<String> baselineRowKeys(TestIdMatch match, Iterable<String> keys) {
  if (keys.contains(match.testId)) return [match.testId];
  final identifier = match.identifier;
  if (identifier == null) return const [];
  return [
    for (final key in keys)
      if (key.startsWith('\u0001') && key.indexOf('\u0001', 1) > 0)
        if (_rowNames(
          identifier,
          groups: key.substring(1, key.indexOf('\u0001', 1)),
          description: key.substring(key.indexOf('\u0001', 1) + 1),
        ))
          key,
  ];
}

/// Whether a baseline row of [groups] and [description] is the test a runner
/// reports under [identifier].
bool _rowNames(
  String identifier, {
  required String groups,
  required String description,
}) {
  // testkit appends a creation date and `(FAIL)` to the description.
  var name = description
      .replaceFirst(RegExp(r'\s*\(FAIL\)$'), '')
      .replaceFirst(RegExp(r'\s*\[\d{4}-\d{2}-\d{2}[^\]]*\]$'), '');
  // A name reported twice is written `<group or suite> > <name>`.
  var qualifier = groups;
  final gt = name.lastIndexOf(' > ');
  if (gt >= 0) {
    qualifier = '$qualifier ${name.substring(0, gt)}';
    name = name.substring(gt + 3);
  }
  name = name.replaceFirst(RegExp(r'(?:\(.*\)|\[.*\])$'), '');
  final names = {
    name,
    name.split('::').last,
    name.split('/').first,
    name.split('.').last,
  };
  final dot = identifier.lastIndexOf('.');
  if (dot < 0) return names.contains(identifier);
  // A qualified identifier (Google Test's `Suite.Name`): the name in a group
  // naming the suite.
  final suite = identifier.substring(0, dot);
  final base = identifier.substring(dot + 1);
  return name == identifier ||
      (names.contains(base) &&
          qualifier.split(RegExp(r'[\s>./:]+')).contains(suite));
}

/// [content] with the test ID [from] replaced by [to] on [lines] (1-based),
/// where it stands as a whole ID: `D4-PAR-1` is not part of `D4-PAR-15`.
String rewriteTestId(String content, List<int> lines, String from, String to) {
  final whole = RegExp(
    '(?<![A-Za-z0-9_-])${RegExp.escape(from)}(?![A-Za-z0-9_-])',
  );
  final split = content.split('\n');
  for (final line in lines) {
    if (line < 1 || line > split.length) continue;
    split[line - 1] = split[line - 1].replaceAll(whole, to);
  }
  return split.join('\n');
}
