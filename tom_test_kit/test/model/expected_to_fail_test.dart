import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_test_kit/tom_test_kit.dart';

/// Test IDs: TK-XF-1 through TK-XF-12 — the expected-to-fail convention.
void main() {
  group('readExpectationSuffix', () {
    test('TK-XF-1: (FAIL <change-id>) names the change', () {
      final s = readExpectationSuffix('answer is 1 (FAIL chg1_abc)')!;
      expect(s.expectation, 'FAIL');
      expect(s.changeIds, ['chg1_abc']);
      expect(
        'answer is 1 (FAIL chg1_abc)'.substring(0, s.start).trim(),
        'answer is 1',
      );
    });

    test('TK-XF-2: several change ids, comma-separated', () {
      final s = readExpectationSuffix('x (FAIL CHI-ITEM-3, CHI-ITEM-5)')!;
      expect(s.changeIds, ['CHI-ITEM-3', 'CHI-ITEM-5']);
    });

    test('TK-XF-3: (FAIL) and (PASS) keep their meaning', () {
      expect(readExpectationSuffix('x (FAIL)')!.changeIds, isEmpty);
      expect(readExpectationSuffix('x (FAIL)')!.expectation, 'FAIL');
      expect(readExpectationSuffix('x (PASS)')!.expectation, 'OK');
    });

    test('TK-XF-4: other parentheses are no expectation', () {
      expect(readExpectationSuffix('x (PASS chg1)'), isNull);
      expect(readExpectationSuffix('x (see chg1)'), isNull);
    });
  });

  group('TestEntry', () {
    test('TK-XF-5: the parser keeps the change ids', () {
      final e = TestDescriptionParser.parse('T-1: answer is 1 (FAIL chg1)');
      expect(e.id, 'T-1');
      expect(e.description, 'answer is 1');
      expect(e.expectation, 'FAIL');
      expect(e.changeIds, ['chg1']);
      expect(e.expectedToFailByChange, isTrue);
      expect(e.descriptionLabel, 'answer is 1 (FAIL chg1)');
    });

    test('TK-XF-6: a plain (FAIL) is no change expectation', () {
      final e = TestDescriptionParser.parse('known bug (FAIL)');
      expect(e.expectedToFailByChange, isFalse);
      expect(e.descriptionLabel, 'known bug (FAIL)');
    });

    test('TK-XF-7: a tracking row reads back to the reported name', () {
      final e = parseEntryFromColumns(
        id: '',
        groups: '',
        description: 'answer is 1 (FAIL chg1, chg2)',
      );
      expect(e.fullDescription, 'answer is 1 (FAIL chg1, chg2)');
      expect(e.changeIds, ['chg1', 'chg2']);
    });
  });

  group('ExpectedToFailOutcome', () {
    TestRunResults results(Map<String, TestResult> byName) {
      final run = TestRun(timestamp: DateTime(2026, 12, 16));
      byName.forEach(run.setResult);
      final failed = byName.values.where((r) => r == TestResult.fail).length;
      return TestRunResults(
        entries: [for (final n in byName.keys) TestDescriptionParser.parse(n)],
        run: run,
        totalTests: byName.length,
        passedTests: byName.length - failed,
        failedTests: failed,
        skippedTests: 0,
      );
    }

    test('TK-XF-8: failing as the change expects is green', () {
      final r = results({'a (FAIL chg1)': TestResult.fail, 'b': TestResult.ok});
      final o = ExpectedToFailOutcome.of(r);
      expect(o.failingAsExpected, hasLength(1));
      expect(o.verdictFailures(r.failedTests), 0);
    });

    test('TK-XF-9: passing although the change expects a failure is red', () {
      final r = results({'a (FAIL chg1)': TestResult.ok});
      final o = ExpectedToFailOutcome.of(r);
      expect(o.passingUnexpectedly, hasLength(1));
      expect(o.verdictFailures(r.failedTests), 1);
    });

    test('TK-XF-10: other failures still count, a plain (FAIL) too', () {
      final r = results({
        'a (FAIL chg1)': TestResult.fail,
        'known bug (FAIL)': TestResult.fail,
        'c': TestResult.fail,
      });
      expect(ExpectedToFailOutcome.of(r).verdictFailures(r.failedTests), 2);
    });
  });

  group('ExpectedFailCommand.scan', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('tk_xfail_'));
    tearDown(() => dir.deleteSync(recursive: true));

    // The fixtures' calls are built from this, so this file's own source
    // holds no marked test for `testkit :expected-fail` to find.
    const t = 'test';

    void write(String rel, String text) {
      File(p.join(dir.path, rel))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
    }

    test('TK-XF-11: marked tests, the archive and the tag', () {
      write('dart_test.yaml', 'tags:\n  expected-fail:\n');
      write(
        'test/a_test.dart',
        "$t('answer is 1 (FAIL chg1)', () {}, tags: 'expected-fail');\n"
            "$t('plain', () {});\n"
            "print('not a test (FAIL chg9)');\n"
            "$t(\n  'on the next line (FAIL chg2)', () {}, tags: 'expected-fail');\n",
      );
      write('test/archived/chg0/old_test.dart', "$t('x no longer', () {});");
      final s = ExpectedFailCommand.scan(dir.path);
      expect([
        for (final m in s.marked) m.file,
      ], everyElement('test/a_test.dart'));
      expect([for (final m in s.marked) m.line], [1, 5]);
      expect(
        [for (final m in s.marked) m.changeIds],
        [
          ['chg1'],
          ['chg2'],
        ],
      );
      expect(s.archived, {
        'chg0': ['test/archived/chg0/old_test.dart'],
      });
      expect(s.tagDeclared, isTrue);
      expect(s.filesWithoutTag, isEmpty);
      expect(s.markedInArchive, isEmpty);
    });

    test(
      'TK-XF-12: findings — untagged, undeclared, marked in the archive',
      () {
        write('test/a_test.dart', '$t("b (FAIL chg1)", () {});\n');
        write(
          'test/archived/chg1/b_test.dart',
          "$t('b (FAIL chg1)', () {});\n",
        );
        final s = ExpectedFailCommand.scan(dir.path);
        expect(s.filesWithoutTag, ['test/a_test.dart']);
        expect(s.tagDeclared, isFalse);
        expect(s.markedInArchive.single.file, 'test/archived/chg1/b_test.dart');
      },
    );
  });
}
