// issuekit: fixture-ids — the test ids in this file's sources are data.
/// Unit tests for TestScanner.
///
/// Tests that the scanner correctly discovers test IDs in source files
/// and handles baselines, edge cases, and various patterns.
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_issue_kit/src/services/test_scanner.dart';

void main() {
  late TestScanner scanner;
  late Directory tempDir;

  setUp(() {
    scanner = TestScanner();
    tempDir = Directory.systemTemp.createTempSync('test_scanner_');
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  /// Helper to create a test file with content.
  File createTestFile(String relativePath, String content) {
    final file = File('${tempDir.path}/$relativePath');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
    return file;
  }

  // ===========================================================================
  // IK-SCN: TestScanner.scanProject
  // ===========================================================================

  group('IK-SCN: scanProject [2026-02-13]', () {
    test('IK-SCN-1: finds issue-linked test IDs in test files', () {
      createTestFile('test/parser/array_parser_test.dart', '''
import 'package:test/test.dart';

void main() {
  test('D4-alfkAq-PAR-7: Array parser crashes on empty arrays [2026-02-10] (FAIL)', () {
    // test body
  });

  test('D4-alfkAq-PAR-8: Array parser null element [2026-02-10] (FAIL)', () {
    // test body
  });
}
''');

      final results = scanner.scanProject(tempDir.path);

      expect(results, hasLength(2));
      expect(results[0].testId, 'D4-alfkAq-PAR-7');
      expect(results[0].prefix, 'D4');
      expect(results[0].issueId, 'D4-alfkAq');
      expect(results[0].part, 'PAR-7');
      expect(results[0].isIssueLinked, isTrue);
      expect(results[0].line, 4);
      expect(results[1].testId, 'D4-alfkAq-PAR-8');
    });

    test('IK-SCN-2: finds regular (non-issue-linked) test IDs', () {
      createTestFile('test/parser_test.dart', '''
import 'package:test/test.dart';

void main() {
  test('D4-PAR-15: Parser handles nested arrays', () {});
}
''');

      final results = scanner.scanProject(tempDir.path);

      expect(results, hasLength(1));
      expect(results[0].testId, 'D4-PAR-15');
      expect(results[0].prefix, 'D4');
      expect(results[0].issueId, isNull);
      expect(results[0].part, 'PAR-15');
      expect(results[0].isIssueLinked, isFalse);
    });

    test('IK-SCN-3: returns empty when no test directory exists', () {
      final results = scanner.scanProject(tempDir.path);
      expect(results, isEmpty);
    });

    test('IK-SCN-4: scans recursively through test subdirectories', () {
      createTestFile('test/a/one_test.dart', '''
void main() {
  test('D4-alfkAB-A-1: test a', () {});
}
''');
      createTestFile('test/b/c/two_test.dart', '''
void main() {
  test('D4-alfkAC-B-1: test b', () {});
}
''');

      final results = scanner.scanProject(tempDir.path);

      expect(results, hasLength(2));
      final ids = results.map((r) => r.testId).toSet();
      expect(ids, containsAll(['D4-alfkAB-A-1', 'D4-alfkAC-B-1']));
    });

    test('IK-SCN-5: ignores non-test dart files', () {
      createTestFile('test/helpers.dart', '''
void main() {
  test('D4-alfkBn-HLP-1: should be ignored', () {});
}
''');
      createTestFile('lib/src/widget.dart', '''
void main() {
  test('D4-alfkBn-WDG-1: also ignored', () {});
}
''');

      final results = scanner.scanProject(tempDir.path);
      expect(results, isEmpty);
    });

    test('IK-SCN-6: detects group-level test IDs', () {
      createTestFile('test/parser_test.dart', '''
void main() {
  group('D4-alfkAq-PAR: Array parser tests', () {
    test('D4-alfkAq-PAR-7: empty arrays', () {});
  });
}
''');

      final results = scanner.scanProject(tempDir.path);

      // Should find both the group ID and test ID
      expect(results, hasLength(2));
      final ids = results.map((r) => r.testId).toSet();
      expect(ids, contains('D4-alfkAq-PAR-7'));
    });

    test('IK-SCN-7: walks the test sources of every language, not into '
        'dependencies, build output, hidden folders or nested projects '
        '[2026-12-03]', () {
      createTestFile(
        'calc_test.go',
        '// test-id: D4-alfkAB-GO-1\nfunc TestA() {}\n',
      );
      createTestFile(
        'tests/test_a.py',
        '# test-id: D4-alfkAB-PY-1\ndef test_a():\n',
      );
      createTestFile('src/a.spec.ts', "it('D4-alfkAB-TS-1: a', () => {});\n");
      createTestFile('src/a.d.ts', "it('D4-alfkAB-DTS-1: a', () => {});\n");
      for (final skipped in [
        'node_modules/x/a.test.js',
        'build/a_test.go',
        'target/a.rs',
        '.hidden/a.test.js',
        'nested/a.test.js',
      ]) {
        createTestFile(skipped, "test('D4-alfkAB-NO-1: no', () => {});\n");
      }
      createTestFile('nested/package.json', '{}');

      final results = scanner.scanProject(tempDir.path);

      expect(
        {for (final r in results) r.testId: r.language},
        {'D4-alfkAB-GO-1': 'go', 'D4-alfkAB-PY-1': 'python', 'D4-alfkAB-TS-1': 'typescript'},
      );
      final go = results.firstWhere((r) => r.language == 'go');
      expect(go.identifier, 'TestA');
      expect(go.commentPrefix, '//');
      expect(
        results.firstWhere((r) => r.language == 'python').commentPrefix,
        '#',
      );
    });

    test('IK-SCN-8: build-output names are skipped directly under the '
        'project only; deeper they are ordinary test folders [2026-12-03]', () {
      createTestFile('build/x_test.dart', "test('D4-alfkAB-OUT-1: out', () {});\n");
      createTestFile(
        'testlog/x_test.dart',
        "test('D4-alfkAB-OUT-2: out', () {});\n",
      );
      createTestFile(
        'test/build/edge_cases_test.dart',
        "test('D4-alfkAB-BLD-1: build', () {});\n",
      );
      createTestFile(
        'test/out/a_test.dart',
        "test('D4-alfkAB-OUT-3: out', () {});\n",
      );
      createTestFile(
        'test/node_modules/a_test.dart',
        "test('D4-alfkAB-NM-1: no', () {});\n",
      );

      expect(scanner.scanProject(tempDir.path).map((m) => m.testId).toSet(), {
        'D4-alfkAB-BLD-1',
        'D4-alfkAB-OUT-3',
      });
    });

    test('IK-SCN-9: a stub, the issue id alone, is read as the issue\'s '
        'test still to be written [2026-12-03]', () {
      createTestFile('test/a_test.dart', '''
void main() {
  test('D4-alfkAq: array parser crashes on empty arrays', () {});
  test('D4-PAR-15: nested arrays', () {});
}
''');
      createTestFile('stub_test.go', '// test-id: CR-alfkBr\nfunc TestX() {}\n');

      final byId = {
        for (final m in scanner.scanProject(tempDir.path)) m.testId: m,
      };
      expect(byId['D4-alfkAq']!.issueId, 'D4-alfkAq');
      expect(byId['D4-alfkAq']!.isStub, isTrue);
      expect(byId['CR-alfkBr']!.issueId, 'CR-alfkBr');
      expect(byId['CR-alfkBr']!.isStub, isTrue);
      expect(byId['D4-PAR-15']!.isIssueLinked, isFalse);
      expect(byId['D4-PAR-15']!.isStub, isFalse);
    });

    test('IK-SCN-10: a name the formatter wrapped onto the line after the '
        'call is found, on the line that spells it [2026-12-10]', () {
      createTestFile('test/a_test.dart', '''
void main() {
  test(
    'D4-PAR-16: overlapping roots visit a project once [2026-11-14]',
    () {},
  );
  group(
    "D4-PAR-G1: nested",
    () {},
  );
  test('D4-PAR-17: one line', () {});
}
''');

      final byId = {
        for (final m in scanner.scanProject(tempDir.path)) m.testId: m,
      };
      expect(byId.keys.toSet(), {'D4-PAR-16', 'D4-PAR-G1', 'D4-PAR-17'});
      expect(byId['D4-PAR-16']!.line, 3);
      expect(byId['D4-PAR-16']!.lines, [3]);
      expect(byId['D4-PAR-16']!.name, contains('overlapping roots'));
      expect(byId['D4-PAR-G1']!.line, 7);
      expect(byId['D4-PAR-17']!.line, 10);
    });
  });

  // ===========================================================================
  // IK-SCN-GRM: the test-id grammar (build_tom issues_in_quests.md § 6.1)
  // ===========================================================================

  group('IK-SCN-GRM: the test-id grammar [2026-12-09]', () {
    test('IK-SCN-GRM-1: an issue-linked id is its issue id and module part',
        () {
      expect(parseTestId('TC-alfkqd-PAR-7'), (
        prefix: 'TC',
        issueId: 'TC-alfkqd',
        part: 'PAR-7',
      ));
      expect(parseTestId('TC-alfkqda-PAR-15B'), (
        prefix: 'TC',
        issueId: 'TC-alfkqda',
        part: 'PAR-15B',
      ));
      expect(parseTestId('TC-alfkqd'), (
        prefix: 'TC',
        issueId: 'TC-alfkqd',
        part: '',
      ));
    });

    test('IK-SCN-GRM-2: a regular id and the old issue form are regular', () {
      expect(parseTestId('D4SRC-PAR-15'), (
        prefix: 'D4SRC',
        issueId: null,
        part: 'PAR-15',
      ));
      expect(parseTestId('D4-42-PAR-7'), (
        prefix: 'D4',
        issueId: null,
        part: '42-PAR-7',
      ));
      expect(parseTestId('X-1'), (prefix: 'X', issueId: null, part: '1'));
    });

    test('IK-SCN-GRM-3: every letter of the date code is read', () {
      for (final id in [
        'TC-alßkqd',
        'TC-alökqd',
        'TC-alükqd',
        'TC-alñkqd',
        'TC-aläkqd',
        'TC-alfkÄÖ',
        'TC-alfkÜä',
        'TC-alfköü',
        'TC-alfkŒœ',
      ]) {
        expect(parseTestId('$id-PAR-1')?.issueId, id, reason: id);
      }
    });

    test('IK-SCN-GRM-4: the scanner reads the special letters in a name and '
        'a marker', () {
      createTestFile('test/a_test.dart', """
void main() {
  test('TC-alßkŒœ-PAR-1: day 27, minute and second 58 and 59', () {});
  test('TC-alükÄÖb: a stub with a clash letter', () {});
}
""");
      createTestFile('a_test.go', '// test-id: TC-alñkäö-GO-1\nfunc TestA() {}\n');
      final byId = {
        for (final m in scanner.scanProject(tempDir.path)) m.testId: m,
      };
      expect(byId.keys, unorderedEquals([
        'TC-alßkŒœ-PAR-1',
        'TC-alükÄÖb',
        'TC-alñkäö-GO-1',
      ]));
      expect(byId['TC-alßkŒœ-PAR-1']!.issueId, 'TC-alßkŒœ');
      expect(byId['TC-alßkŒœ-PAR-1']!.part, 'PAR-1');
      expect(byId['TC-alßkŒœ-PAR-1']!.name, 'day 27, minute and second 58 and 59');
      expect(byId['TC-alükÄÖb']!.isStub, isTrue);
      expect(byId['TC-alñkäö-GO-1']!.identifier, 'TestA');
    });

    test('IK-SCN-GRM-6: a file marked `issuekit: fixture-ids` holds test ids '
        'as data and is not scanned', () {
      createTestFile('test/fixture_test.dart', """
// issuekit: fixture-ids
void main() {
  test('TC-alfkqd-PAR-1: data', () {});
}
""");
      createTestFile('test/real_test.dart', """
void main() {
  test('TC-alfkqd-PAR-2: real', () {});
}
""");
      expect(
        scanner.scanProject(tempDir.path).map((m) => m.testId),
        ['TC-alfkqd-PAR-2'],
      );
    });

    test('IK-SCN-GRM-5: a date code out of its alphabets is no issue id', () {
      // Month `m` (13th), hour `y` (24th).
      expect(parseTestId('TC-amfkqd-PAR-1'), isNull);
      expect(parseTestId('TC-alfyqd-PAR-1'), isNull);
      expect(isTestIdPart('PAR-15B'), isTrue);
      expect(isTestIdPart('par-1'), isFalse);
    });
  });

  // ===========================================================================
  // IK-SCN-ISS: TestScanner.scanForIssue
  // ===========================================================================

  group('IK-SCN-ISS: scanForIssue [2026-02-13]', () {
    test('IK-SCN-ISS-1: returns only tests matching the issue number', () {
      createTestFile('test/parser_test.dart', '''
void main() {
  test('D4-alfkAq-PAR-7: linked to 42', () {});
  test('D4-alfkAö-PAR-8: linked to 56', () {});
  test('D4-PAR-15: no issue link', () {});
}
''');

      final results = scanner.scanForIssue(tempDir.path, 'D4-alfkAq');

      expect(results, hasLength(1));
      expect(results[0].testId, 'D4-alfkAq-PAR-7');
      expect(results[0].issueId, 'D4-alfkAq');
    });

    test('IK-SCN-ISS-2: returns empty when no tests match issue', () {
      createTestFile('test/parser_test.dart', '''
void main() {
  test('D4-PAR-15: no issue link', () {});
}
''');

      final results = scanner.scanForIssue(tempDir.path, 'D4-alfkBn');
      expect(results, isEmpty);
    });
  });

  // ===========================================================================
  // IK-SCN-BL: TestScanner.readLatestBaseline
  // ===========================================================================

  group('IK-SCN-BL: readLatestBaseline [2026-02-13]', () {
    test('IK-SCN-BL-1: reads the most recent baseline file', () {
      createTestFile('doc/baseline_0210_1400.csv', 'old baseline');
      createTestFile('doc/baseline_0211_0800.csv', 'new baseline');

      final content = scanner.readLatestBaseline(tempDir.path);

      expect(content, 'new baseline');
    });

    test('IK-SCN-BL-2: returns null when no baselines exist', () {
      final content = scanner.readLatestBaseline(tempDir.path);
      expect(content, isNull);
    });

    test('IK-SCN-BL-3: returns null when doc directory does not exist', () {
      // tempDir has no doc/ subdirectory
      final content = scanner.readLatestBaseline(tempDir.path);
      expect(content, isNull);
    });

    test('IK-SCN-BL-4: reads testlog/ (where testkit writes baselines) '
        'before doc/ [2026-12-03]', () {
      createTestFile('doc/baseline_1201_0800.csv', 'doc baseline');
      createTestFile('testlog/baseline_1101_0800.csv', 'older testlog');
      createTestFile('testlog/baseline_1102_0800.csv', 'testlog baseline');
      createTestFile('testlog/last_testrun.json', '{}');

      expect(scanner.readLatestBaseline(tempDir.path), 'testlog baseline');
      Directory('${tempDir.path}/testlog').deleteSync(recursive: true);
      expect(scanner.readLatestBaseline(tempDir.path), 'doc baseline');
    });
  });

  // ===========================================================================
  // IK-SCN-PB: TestScanner.parseBaseline
  // ===========================================================================

  group('IK-SCN-PB: parseBaseline [2026-02-13]', () {
    test('IK-SCN-PB-1: parses baseline CSV into ID-status map', () {
      const csv =
          'ID,Groups,Description,0211_0800\n'
          'D4-alfkAq-PAR-7,"parser","Array crash",OK/X\n'
          'D4-alfkAq-PAR-8,"parser","Null element",X/X\n';

      final parsed = scanner.parseBaseline(csv);

      expect(parsed['D4-alfkAq-PAR-7'], 'OK/X');
      expect(parsed['D4-alfkAq-PAR-8'], 'X/X');
    });

    test('IK-SCN-PB-2: handles quoted fields with commas', () {
      const csv =
          'ID,Groups,Description,0211_0800\n'
          'D4-PAR-15,"parser,core","Test, with commas",OK/OK\n';

      final parsed = scanner.parseBaseline(csv);

      expect(parsed['D4-PAR-15'], 'OK/OK');
    });

    test('IK-SCN-PB-3: returns empty for minimal input', () {
      final parsed = scanner.parseBaseline('');
      expect(parsed, isEmpty);
    });

    test('IK-SCN-PB-4: keys rows without an ID by groups and description, '
        'reads doubled quotes and stops at the end of the table '
        '[2026-12-03]', () {
      const csv =
          'ID,Groups,Description,Baseline [12-03 10:00]\n'
          ',example.com/calc,TestParse,OK/OK\n'
          ',calc.CalcTest,"say ""hi""()",X/OK\n'
          '\n'
          'Run,Comment\n'
          'D4-alfkAB-X,"after the table",x,X/OK\n';

      final parsed = scanner.parseBaseline(csv);

      expect(parsed, {
        TestScanner.rowKey('example.com/calc', 'TestParse'): 'OK/OK',
        TestScanner.rowKey('calc.CalcTest', 'say "hi"()'): 'X/OK',
      });
    });
  });

  // ===========================================================================
  // IK-SCN-ST: baselineStatus
  // ===========================================================================

  group('IK-SCN-ST: baselineStatus [2026-12-03]', () {
    TestIdMatch match(String? identifier) => TestIdMatch(
      testId: 'D4-alfkAH-PAR-1',
      prefix: 'D4',
      issueId: 'D4-alfkAH',
      part: 'PAR-1',
      filePath: 'x',
      line: 1,
      description: '// test-id: D4-alfkAH-PAR-1',
      identifier: identifier,
    );
    Map<String, String> rows(List<(String, String, String)> rows) => {
      for (final (groups, name, status) in rows)
        TestScanner.rowKey(groups, name): status,
    };

    test('IK-SCN-ST-1: the row with the ID wins; without an identifier no '
        'row by name is taken', () {
      expect(
        baselineStatus(match('TestParse'), {
          'D4-alfkAH-PAR-1': 'X/OK',
          ...rows([('', 'TestParse', 'OK/OK')]),
        }),
        'X/OK',
      );
      expect(
        baselineStatus(match(null), rows([('', 'TestParse', 'OK/OK')])),
        isNull,
      );
    });

    test('IK-SCN-ST-2: the runners\' spellings of a name', () {
      for (final (identifier, groups, name) in [
        ('TestParse', 'pkg', 'TestParse/empty'),
        ('parses', 'calc', 'calc::tests::parses'),
        ('test_parse', 'tests.test_calc', 'test_parse[1-2]'),
        ('parseEmpty', 'calc.CalcTest', 'parseEmpty()'),
        ('test_x', '', 'a.c > test_x'),
        ('test_x', '', 'test_x [2026-12-03 10:00] (FAIL)'),
        ('Calc.Parses', 'Calc', 'Parses'),
        ('Calc.Parses', '', 'Calc.Parses'),
      ]) {
        expect(
          baselineStatus(match(identifier), rows([(groups, name, 'OK/OK')])),
          'OK/OK',
          reason: '$identifier as $groups / $name',
        );
      }
      expect(
        baselineStatus(match('Calc.Parses'), rows([('Other', 'Parses', 'OK')])),
        isNull,
        reason: 'another suite',
      );
      expect(
        baselineStatus(match('parse'), rows([('', 'parses', 'OK/OK')])),
        isNull,
        reason: 'another name',
      );
    });

    test('IK-SCN-ST-3: several rows give the first that is not OK', () {
      expect(
        baselineStatus(
          match('TestParse'),
          rows([
            ('', 'TestParse', 'OK/OK'),
            ('', 'TestParse/a', 'OK/OK'),
            ('', 'TestParse/b', 'X/OK'),
          ]),
        ),
        'X/OK',
      );
    });
  });

  group('IK-SCN-NEAR: names that look like test IDs but are none', () {
    test('IK-SCN-NEAR-1: a lower-case letter after a number is a near ID, '
        'with its parseable form [2026-12-12]', () {
      expect(parseTestId('GEN-055a'), isNull);
      expect(nearTestId('GEN-055a'), 'GEN-055-A');
      expect(nearTestId('I-BUG-14a'), 'I-BUG-14-A');
      expect(nearTestId('OBS-5b'), 'OBS-5-B');
      expect(nearTestId('GEN-055'), isNull, reason: 'an ID is no near ID');
      expect(nearTestId('GEN-055-A'), isNull);
      expect(nearTestId('plain words'), isNull);
    });

    test('IK-SCN-NEAR-2: the scanner reports a near ID with its file and '
        'line, and does not take it as a test ID [2026-12-12]', () {
      final dir = Directory.systemTemp.createTempSync('ik_near_');
      try {
        File('${dir.path}/pubspec.yaml').writeAsStringSync('name: near\n');
        Directory('${dir.path}/test').createSync();
        File('${dir.path}/test/near_test.dart').writeAsStringSync(
          "void main() {\n"
          "  test('GEN-055a: a variant', () {});\n"
          "  test('GEN-056: an id', () {});\n"
          "}\n",
        );
        final scanner = TestScanner();
        expect(
          scanner.scanProject(dir.path).map((m) => m.testId),
          ['GEN-056'],
        );
        final near = scanner.nearIdsIn(dir.path);
        expect(near.map((n) => (n.name, n.parseable, n.line)), [
          ('GEN-055a', 'GEN-055-A', 2),
        ]);
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('IK-SCN-NEAR-3: lower-case letters anywhere in a segment are a near '
        'ID, with the one upper-case form they mean [2026-12-17]', () {
      expect(nearTestId('WONEQR52-S1a'), 'WONEQR52-S1-A');
      expect(nearTestId('WONEQR51-7b-script'), 'WONEQR51-7-B-SCRIPT');
      expect(nearTestId('WONEQR56-1-Ua'), 'WONEQR56-1-U-A');
      expect(nearTestId('WONEQR58-2a1'), 'WONEQR58-2-A1');
      expect(nearTestId('WONETESTA10-W5a'), 'WONETESTA10-W5-A');
      expect(nearTestId('MF-9c'), 'MF-9-C');
      for (final meant in [
        'WONEQR52-S1-A',
        'WONEQR51-7-B-SCRIPT',
        'WONEQR56-1-U-A',
        'WONEQR58-2-A1',
        'WONETESTA10-W5-A',
      ]) {
        expect(parseTestId(meant), isNotNull, reason: meant);
      }
    });

    test('IK-SCN-NEAR-4: a near ID without one upper-case form is still a '
        'near ID; an issue ID\'s date code is no lower-case fault; a name '
        'that does not start with an upper-case segment is no near ID '
        '[2026-12-17]', () {
      expect(isNearTestId('GEN-14ab'), isTrue);
      expect(nearTestId('GEN-14ab'), isNull, reason: 'ab: two letters');
      expect(isNearTestId('GEN-fooBar'), isTrue);
      expect(nearTestId('GEN-fooBar'), isNull);
      expect(isNearTestId('TC-alfkqd'), isFalse, reason: 'an issue ID');
      expect(isNearTestId('TC-alfkqd-PAR-7'), isFalse);
      expect(nearTestId('TC-alfkqd-PAR-7a'), 'TC-alfkqd-PAR-7-A');
      expect(isNearTestId('Round-trip'), isFalse);
      expect(isNearTestId('plain words'), isFalse);
      expect(isNearTestId('GEN-055'), isFalse);
    });

    test('IK-SCN-NEAR-5: the scanner reports every near shape, with no '
        'form for an ambiguous one [2026-12-17]', () {
      final dir = Directory.systemTemp.createTempSync('ik_near_');
      try {
        File('${dir.path}/pubspec.yaml').writeAsStringSync('name: near\n');
        Directory('${dir.path}/test').createSync();
        File('${dir.path}/test/near_test.dart').writeAsStringSync(
          "void main() {\n"
          "  test('WONEQR52-S1a: a', () {});\n"
          "  test('WONEQR51-7b-script: b', () {});\n"
          "  test('GEN-14ab: c', () {});\n"
          "  test('Round-trip: d', () {});\n"
          "}\n",
        );
        final near = TestScanner().nearIdsIn(dir.path);
        expect(near.map((n) => (n.name, n.parseable, n.line)), [
          ('WONEQR52-S1a', 'WONEQR52-S1-A', 2),
          ('WONEQR51-7b-script', 'WONEQR51-7-B-SCRIPT', 3),
          ('GEN-14ab', null, 4),
        ]);
      } finally {
        dir.deleteSync(recursive: true);
      }
    });
  });
}
