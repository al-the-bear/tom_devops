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
  test('D4-42-PAR-7: Array parser crashes on empty arrays [2026-02-10] (FAIL)', () {
    // test body
  });

  test('D4-42-PAR-8: Array parser null element [2026-02-10] (FAIL)', () {
    // test body
  });
}
''');

      final results = scanner.scanProject(tempDir.path);

      expect(results, hasLength(2));
      expect(results[0].testId, 'D4-42-PAR-7');
      expect(results[0].projectId, 'D4');
      expect(results[0].issueNumber, 42);
      expect(results[0].projectSpecific, 'PAR-7');
      expect(results[0].isIssueLinked, isTrue);
      expect(results[0].line, 4);
      expect(results[1].testId, 'D4-42-PAR-8');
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
      expect(results[0].projectId, 'D4');
      expect(results[0].issueNumber, isNull);
      expect(results[0].projectSpecific, 'PAR-15');
      expect(results[0].isIssueLinked, isFalse);
    });

    test('IK-SCN-3: returns empty when no test directory exists', () {
      final results = scanner.scanProject(tempDir.path);
      expect(results, isEmpty);
    });

    test('IK-SCN-4: scans recursively through test subdirectories', () {
      createTestFile('test/a/one_test.dart', '''
void main() {
  test('D4-1-A-1: test a', () {});
}
''');
      createTestFile('test/b/c/two_test.dart', '''
void main() {
  test('D4-2-B-1: test b', () {});
}
''');

      final results = scanner.scanProject(tempDir.path);

      expect(results, hasLength(2));
      final ids = results.map((r) => r.testId).toSet();
      expect(ids, containsAll(['D4-1-A-1', 'D4-2-B-1']));
    });

    test('IK-SCN-5: ignores non-test dart files', () {
      createTestFile('test/helpers.dart', '''
void main() {
  test('D4-99-HLP-1: should be ignored', () {});
}
''');
      createTestFile('lib/src/widget.dart', '''
void main() {
  test('D4-99-WDG-1: also ignored', () {});
}
''');

      final results = scanner.scanProject(tempDir.path);
      expect(results, isEmpty);
    });

    test('IK-SCN-6: detects group-level test IDs', () {
      createTestFile('test/parser_test.dart', '''
void main() {
  group('D4-42-PAR: Array parser tests', () {
    test('D4-42-PAR-7: empty arrays', () {});
  });
}
''');

      final results = scanner.scanProject(tempDir.path);

      // Should find both the group ID and test ID
      expect(results, hasLength(2));
      final ids = results.map((r) => r.testId).toSet();
      expect(ids, contains('D4-42-PAR-7'));
    });

    test('IK-SCN-7: walks the test sources of every language, not into '
        'dependencies, build output, hidden folders or nested projects '
        '[2026-12-03]', () {
      createTestFile(
        'calc_test.go',
        '// test-id: D4-1-GO-1\nfunc TestA() {}\n',
      );
      createTestFile(
        'tests/test_a.py',
        '# test-id: D4-1-PY-1\ndef test_a():\n',
      );
      createTestFile('src/a.spec.ts', "it('D4-1-TS-1: a', () => {});\n");
      createTestFile('src/a.d.ts', "it('D4-1-DTS-1: a', () => {});\n");
      for (final skipped in [
        'node_modules/x/a.test.js',
        'build/a_test.go',
        'target/a.rs',
        '.hidden/a.test.js',
        'nested/a.test.js',
      ]) {
        createTestFile(skipped, "test('D4-1-NO-1: no', () => {});\n");
      }
      createTestFile('nested/package.json', '{}');

      final results = scanner.scanProject(tempDir.path);

      expect(
        {for (final r in results) r.testId: r.language},
        {'D4-1-GO-1': 'go', 'D4-1-PY-1': 'python', 'D4-1-TS-1': 'typescript'},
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
      createTestFile('build/x_test.dart', "test('D4-1-OUT-1: out', () {});\n");
      createTestFile(
        'testlog/x_test.dart',
        "test('D4-1-OUT-2: out', () {});\n",
      );
      createTestFile(
        'test/build/edge_cases_test.dart',
        "test('D4-1-BLD-1: build', () {});\n",
      );
      createTestFile(
        'test/out/a_test.dart',
        "test('D4-1-OUT-3: out', () {});\n",
      );
      createTestFile(
        'test/node_modules/a_test.dart',
        "test('D4-1-NM-1: no', () {});\n",
      );

      expect(scanner.scanProject(tempDir.path).map((m) => m.testId).toSet(), {
        'D4-1-BLD-1',
        'D4-1-OUT-3',
      });
    });

    test('IK-SCN-9: a stub `<PROJECT_ID>-<issue>` is read as the issue\'s '
        'test still to be written [2026-12-03]', () {
      createTestFile('test/a_test.dart', '''
void main() {
  test('D4-42: array parser crashes on empty arrays', () {});
  test('D4-PAR-15: nested arrays', () {});
}
''');
      createTestFile('stub_test.go', '// test-id: CR-103\nfunc TestX() {}\n');

      final byId = {
        for (final m in scanner.scanProject(tempDir.path)) m.testId: m,
      };
      expect(byId['D4-42']!.issueNumber, 42);
      expect(byId['D4-42']!.isStub, isTrue);
      expect(byId['CR-103']!.issueNumber, 103);
      expect(byId['CR-103']!.isStub, isTrue);
      expect(byId['D4-PAR-15']!.isIssueLinked, isFalse);
      expect(byId['D4-PAR-15']!.isStub, isFalse);
    });
  });

  // ===========================================================================
  // IK-SCN-ISS: TestScanner.scanForIssue
  // ===========================================================================

  group('IK-SCN-ISS: scanForIssue [2026-02-13]', () {
    test('IK-SCN-ISS-1: returns only tests matching the issue number', () {
      createTestFile('test/parser_test.dart', '''
void main() {
  test('D4-42-PAR-7: linked to 42', () {});
  test('D4-56-PAR-8: linked to 56', () {});
  test('D4-PAR-15: no issue link', () {});
}
''');

      final results = scanner.scanForIssue(tempDir.path, 42);

      expect(results, hasLength(1));
      expect(results[0].testId, 'D4-42-PAR-7');
      expect(results[0].issueNumber, 42);
    });

    test('IK-SCN-ISS-2: returns empty when no tests match issue', () {
      createTestFile('test/parser_test.dart', '''
void main() {
  test('D4-PAR-15: no issue link', () {});
}
''');

      final results = scanner.scanForIssue(tempDir.path, 99);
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
          'D4-42-PAR-7,"parser","Array crash",OK/X\n'
          'D4-42-PAR-8,"parser","Null element",X/X\n';

      final parsed = scanner.parseBaseline(csv);

      expect(parsed['D4-42-PAR-7'], 'OK/X');
      expect(parsed['D4-42-PAR-8'], 'X/X');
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
          'D4-1-X,"after the table",x,X/OK\n';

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
      testId: 'D4-7-PAR-1',
      projectId: 'D4',
      issueNumber: 7,
      projectSpecific: 'PAR-1',
      filePath: 'x',
      line: 1,
      description: '// test-id: D4-7-PAR-1',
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
          'D4-7-PAR-1': 'X/OK',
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
}
