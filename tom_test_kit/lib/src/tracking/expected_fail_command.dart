import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base.dart' show consoleLiteral;

import '../model/expected_to_fail.dart';
import '../model/test_run.dart';
import '../parser/dart_test_parser.dart';

/// One marked test as its source writes it.
class MarkedTest {
  /// The test file, relative to the package (`/` separators).
  final String file;

  /// Its 1-based line.
  final int line;

  /// The description string, as written.
  final String description;

  /// The changes it names.
  final List<String> changeIds;

  const MarkedTest({
    required this.file,
    required this.line,
    required this.description,
    required this.changeIds,
  });
}

/// What the test sources of a package hold of the expected-to-fail
/// convention (`expected_to_fail.dart`).
class ExpectedFailScan {
  /// The marked tests outside [archivedTestsFolder].
  final List<MarkedTest> marked;

  /// Marked tests inside [archivedTestsFolder] — an archived test is
  /// inverted and carries no marker, so each is a finding.
  final List<MarkedTest> markedInArchive;

  /// The archived tests per change id: the `*_test.dart` files of
  /// `test/archived/<change-id>/`, relative to the package.
  final Map<String, List<String>> archived;

  /// Whether `dart_test.yaml` declares [expectedFailTag].
  final bool tagDeclared;

  /// Test files with a marked test that never name [expectedFailTag].
  final List<String> filesWithoutTag;

  const ExpectedFailScan({
    required this.marked,
    required this.markedInArchive,
    required this.archived,
    required this.tagDeclared,
    required this.filesWithoutTag,
  });
}

/// Implements the `:expected-fail` subcommand: lists a package's tests a
/// change is expected to make fail, and checks a change's archive once its
/// tests are inverted.
class ExpectedFailCommand {
  /// The description of a `test(` or `testWidgets(` call ending in
  /// `(FAIL <change-id>[, …])`: group 2 the description, group 3 the ids.
  /// Only a call's first argument counts, so a string that merely ends that
  /// way (a fixture, a message) is not taken for a marked test.
  static final _markedTest = RegExp(
    r'''\b(?:test|testWidgets)\(\s*(['"])((?:(?!\1)[^\n])*\(FAIL\s+([^()\s,]+(?:\s*,\s*[^()\s,]+)*)\))\1''',
  );

  /// Reads the test sources of [projectPath].
  static ExpectedFailScan scan(String projectPath) {
    final marked = <MarkedTest>[];
    final inArchive = <MarkedTest>[];
    final withoutTag = <String>{};
    final testDir = Directory(p.join(projectPath, 'test'));
    final files = testDir.existsSync()
        ? [
            for (final e in testDir.listSync(recursive: true))
              if (e is File && e.path.endsWith('.dart')) e.path,
          ]
        : <String>[];
    files.sort();
    final archiveRoot = p.join(projectPath, archivedTestsFolder);
    for (final path in files) {
      final rel = p.posix.joinAll(p.split(p.relative(path, from: projectPath)));
      final text = File(path).readAsStringSync();
      var found = false;
      for (final m in _markedTest.allMatches(text)) {
        final t = MarkedTest(
          file: rel,
          // The description's line: `test(` may stand on the line before.
          line:
              '\n'
                  .allMatches(
                    text.substring(
                      0,
                      m.start + m.group(0)!.indexOf(m.group(2)!),
                    ),
                  )
                  .length +
              1,
          description: m.group(2)!,
          changeIds: readExpectationSuffix(m.group(2)!)!.changeIds,
        );
        found = true;
        (p.isWithin(archiveRoot, path) ? inArchive : marked).add(t);
      }
      if (found &&
          !p.isWithin(archiveRoot, path) &&
          !text.contains(expectedFailTag)) {
        withoutTag.add(rel);
      }
    }

    final archived = <String, List<String>>{};
    final root = Directory(archiveRoot);
    if (root.existsSync()) {
      for (final dir in root.listSync().whereType<Directory>()) {
        archived[p.basename(dir.path)] = [
          for (final f in dir.listSync(recursive: true))
            if (f is File && f.path.endsWith('_test.dart'))
              p.posix.joinAll(p.split(p.relative(f.path, from: projectPath))),
        ]..sort();
      }
    }

    final config = File(p.join(projectPath, 'dart_test.yaml'));
    final tagDeclared =
        config.existsSync() &&
        RegExp(
          '^\\s+$expectedFailTag\\s*:',
          multiLine: true,
        ).hasMatch(config.readAsStringSync());

    return ExpectedFailScan(
      marked: marked,
      markedInArchive: inArchive,
      archived: archived,
      tagDeclared: tagDeclared,
      filesWithoutTag: withoutTag.toList()..sort(),
    );
  }

  /// Runs the command for [projectPath].
  ///
  /// Without [archivedChange] it lists the marked tests per change (only
  /// [change]'s when given) and the archived changes; it fails on a finding:
  /// a marked test inside the archive, a marked test whose file does not tag
  /// it, a marked package whose `dart_test.yaml` does not declare the tag.
  ///
  /// With [archivedChange] it checks that change's inversion: no test is
  /// marked with it any more, `test/archived/<change-id>/` holds its
  /// inverted tests, and they pass.
  static Future<bool> run({
    required String projectPath,
    String? change,
    String? archivedChange,
    bool verbose = false,
  }) async {
    final s = scan(projectPath);
    var ok = true;

    void finding(String text) {
      stderr.writeln('[$projectPath] $text');
      ok = false;
    }

    if (archivedChange != null) {
      final left = [
        for (final t in s.marked)
          if (t.changeIds.contains(archivedChange)) t,
      ];
      for (final t in left) {
        finding(
          '${t.file}:${t.line} is still marked expected to fail by '
          '$archivedChange: invert it and move it to '
          '$archivedTestsFolder/$archivedChange/.',
        );
      }
      final files = s.archived[archivedChange] ?? const [];
      if (files.isEmpty) {
        finding(
          '$archivedTestsFolder/$archivedChange/ holds no *_test.dart: the '
          'inverted tests of $archivedChange are not archived.',
        );
        return false;
      }
      for (final t in s.markedInArchive) {
        finding(
          '${t.file}:${t.line} is archived but still marked: an archived test '
          'is inverted and carries no marker.',
        );
      }
      final results = await DartTestParser.runAndParse(
        projectPath: projectPath,
        additionalArgs: ['$archivedTestsFolder/$archivedChange'],
        verbose: verbose,
      );
      if (results == null) {
        finding('the archived tests of $archivedChange could not run.');
        return false;
      }
      final failed = [
        for (final e in results.entries)
          if (results.run.getResult(e.fullDescription) != TestResult.ok)
            e.fullDescription,
      ];
      print(
        '  ARCHIVED $archivedChange: ${files.length} file(s), '
        '${results.totalTests} test(s), ${results.passedTests} passing',
      );
      for (final name in failed) {
        finding(
          'archived test of $archivedChange does not pass: $name — the '
          'removed behaviour is back, or the inversion is wrong.',
        );
      }
      if (results.runProblem case final problem?) finding(problem);
      return ok;
    }

    final byChange = <String, List<MarkedTest>>{};
    for (final t in s.marked) {
      for (final id in t.changeIds) {
        (byChange[id] ??= []).add(t);
      }
    }
    final ids = byChange.keys.toList()..sort();
    for (final id in ids) {
      if (change != null && id != change) continue;
      final tests = byChange[id]!;
      print('  CHANGE $id: ${tests.length} expected to fail');
      for (final t in tests) {
        print('    ${consoleLiteral('${t.file}:${t.line}')}  ${t.description}');
      }
    }
    final archivedIds = s.archived.keys.toList()..sort();
    for (final id in archivedIds) {
      if (change != null && id != change) continue;
      print(
        '  ARCHIVED $id: $archivedTestsFolder/$id/ '
        '(${s.archived[id]!.length} file(s))',
      );
    }
    if (ids.isEmpty && archivedIds.isEmpty) {
      print('  No test is expected to fail by a change, none archived.');
    }

    for (final t in s.markedInArchive) {
      finding(
        '${t.file}:${t.line} is archived but still marked: an archived test '
        'is inverted and carries no marker.',
      );
    }
    for (final f in s.filesWithoutTag) {
      finding(
        '$f marks a test expected to fail but never tags it '
        "'$expectedFailTag' (tags: '$expectedFailTag').",
      );
    }
    if (s.marked.isNotEmpty && !s.tagDeclared) {
      finding(
        "dart_test.yaml does not declare the tag '$expectedFailTag' "
        "(a key '$expectedFailTag:' under 'tags:').",
      );
    }
    return ok;
  }
}
