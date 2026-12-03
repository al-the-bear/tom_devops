/// issuekit in every language testkit runs: a fixture project per language
/// (Dart, Flutter, Go, Rust, Python, Java, Kotlin, Scala, JavaScript,
/// TypeScript, C, C++), each visited by the real traversal of `:scan`,
/// `:verify` and `:promote`.
///
/// Every project holds four tests: `<P>-7-LNK-1` (issue 7, passes in the
/// baseline), `<P>-8-LNK-3` (issue 8, fails), `<P>-REG-2` (regular, promoted
/// to issue 7) and `<P>-REG-20` (the near miss `:promote` must not touch).
/// Each writes them the way its frameworks do: the ID at the start of a
/// free-text name, or a `test-id:` marker comment above a declaration whose
/// name the runner reports. Its testkit baseline in `testlog/` lists them as
/// that language's runner reports them.
///
/// Test IDs: `IK-LANG-<language>-1..3`.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_issue_kit/src/v2/issuekit_executors.dart';
import 'package:tom_issue_kit/src/v2/issuekit_tool.dart';

import '../helpers/fixtures.dart';

/// One language's fixture project.
class _Fixture {
  const _Fixture({
    required this.language,
    required this.projectId,
    required this.projectFiles,
    required this.testFile,
    required this.source,
    required this.baseline,
  });

  /// The language, also the project's folder name.
  final String language;

  /// The project's `project_id`: the prefix of its test IDs.
  final String projectId;

  /// The files that give the folder its nature, by relative path.
  final Map<String, String> projectFiles;

  /// The test source's relative path.
  final String testFile;

  /// The test source; `P` stands for [projectId].
  final String source;

  /// The baseline's rows (ID, Groups, Description, result) as the
  /// language's runner reports the tests; `P` stands for [projectId].
  final List<List<String>> baseline;
}

const _pubspecDart = 'name: zfixture_dart\nenvironment:\n  sdk: ^3.0.0\n';
const _pubspecFlutter =
    'name: zfixture_flutter\nenvironment:\n  sdk: ^3.0.0\n'
    'dependencies:\n  flutter:\n    sdk: flutter\n';

final _fixtures = <_Fixture>[
  _Fixture(
    language: 'dart',
    projectId: 'ZDART',
    projectFiles: {'pubspec.yaml': _pubspecDart},
    testFile: 'test/calc_test.dart',
    source: '''
import 'package:test/test.dart';

void main() {
  group('calc', () {
    test('P-7-LNK-1: parses an empty input [2026-12-03]', () {});
    test('P-8-LNK-3: rejects garbage', () {});
  });
  test('P-REG-2: regular', () {});
  test('P-REG-20: near miss', () {});
}
''',
    baseline: [
      ['P-7-LNK-1', 'calc', 'parses an empty input [2026-12-03]', 'OK/OK'],
      ['P-8-LNK-3', 'calc', 'rejects garbage', 'X/OK'],
      ['P-REG-2', '', 'regular', 'OK/OK'],
      ['P-REG-20', '', 'near miss', 'OK/OK'],
    ],
  ),
  _Fixture(
    language: 'flutter',
    projectId: 'ZFLUT',
    projectFiles: {'pubspec.yaml': _pubspecFlutter},
    testFile: 'test/widget_test.dart',
    source: '''
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('P-7-LNK-1: shows the title', (tester) async {});
  testWidgets('P-8-LNK-3: shows the error', (tester) async {});
  testWidgets("P-REG-2: regular", (tester) async {});
  testWidgets('P-REG-20: near miss', (tester) async {});
}
''',
    baseline: [
      ['P-7-LNK-1', '', 'shows the title', 'OK/OK'],
      ['P-8-LNK-3', '', 'shows the error', 'X/OK'],
      ['P-REG-2', '', 'regular', 'OK/OK'],
      ['P-REG-20', '', 'near miss', 'OK/OK'],
    ],
  ),
  _Fixture(
    language: 'go',
    projectId: 'ZGO',
    projectFiles: {'go.mod': 'module example.com/calc\n\ngo 1.22\n'},
    testFile: 'calc_test.go',
    source: '''
package calc

import "testing"

// test-id: P-7-LNK-1
func TestParse(t *testing.T) {
	t.Run("empty", func(t *testing.T) {})
}

// test-id: P-8-LNK-3
func TestReject(t *testing.T) {
	t.Run("garbage", func(t *testing.T) {})
}

// test-id: P-REG-2
func TestRegular(t *testing.T) {}

// test-id: P-REG-20
func TestNearMiss(t *testing.T) {}
''',
    // go test -json: the parent passes, a subtest fails.
    baseline: [
      ['', 'example.com/calc', 'TestParse', 'OK/OK'],
      ['', 'example.com/calc', 'TestParse/empty', 'OK/OK'],
      ['', 'example.com/calc', 'TestReject', 'OK/OK'],
      ['', 'example.com/calc', 'TestReject/garbage', 'X/OK'],
      ['', 'example.com/calc', 'TestRegular', 'OK/OK'],
      ['', 'example.com/calc', 'TestNearMiss', 'OK/OK'],
    ],
  ),
  _Fixture(
    language: 'rust',
    projectId: 'ZRUST',
    projectFiles: {
      'Cargo.toml': '[package]\nname = "calc"\nversion = "0.1.0"\n',
      'src/lib.rs': 'pub fn parse() {}\n',
    },
    testFile: 'src/calc.rs',
    source: '''
pub fn add(a: i32, b: i32) -> i32 { a + b }

#[cfg(test)]
mod tests {
    // test-id: P-7-LNK-1
    #[test]
    fn parses_empty() {}

    // test-id: P-8-LNK-3
    #[test]
    #[should_panic]
    fn rejects_garbage() {}

    // test-id: P-REG-2
    #[test]
    fn regular() {}

    // test-id: P-REG-20
    #[test]
    fn near_miss() {}
}
''',
    baseline: [
      ['', 'calc', 'calc::tests::parses_empty', 'OK/OK'],
      ['', 'calc', 'calc::tests::rejects_garbage', 'X/OK'],
      ['', 'calc', 'calc::tests::regular', 'OK/OK'],
      ['', 'calc', 'calc::tests::near_miss', 'OK/OK'],
    ],
  ),
  _Fixture(
    language: 'python',
    projectId: 'ZPY',
    projectFiles: {
      'pyproject.toml': '[project]\nname = "calc"\nversion = "0.1.0"\n',
    },
    testFile: 'tests/test_calc.py',
    source: '''
import pytest


# test-id: P-7-LNK-1
@pytest.mark.parametrize("text", ["", " "])
def test_parses_empty(text):
    pass


class TestReject:
    # test-id: P-8-LNK-3
    def test_rejects_garbage(self):
        pass


# test-id: P-REG-2
def test_regular():
    pass


# test-id: P-REG-20
def test_near_miss():
    pass
''',
    // pytest: one row per parameter.
    baseline: [
      ['', 'tests.test_calc', 'test_parses_empty[]', 'OK/OK'],
      ['', 'tests.test_calc', 'test_parses_empty[ ]', 'OK/OK'],
      ['', 'tests.test_calc.TestReject', 'test_rejects_garbage', 'X/OK'],
      ['', 'tests.test_calc', 'test_regular', 'OK/OK'],
      ['', 'tests.test_calc', 'test_near_miss', 'OK/OK'],
    ],
  ),
  _Fixture(
    language: 'java',
    projectId: 'ZJAVA',
    projectFiles: {
      'pom.xml':
          '<project><artifactId>calc</artifactId>'
          '<version>0.1.0</version></project>\n',
    },
    testFile: 'src/test/java/calc/CalcTest.java',
    source: '''
package calc;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

class CalcTest {
    // test-id: P-7-LNK-1
    @Test
    void parsesEmpty() {}

    @DisplayName("P-8-LNK-3: rejects garbage")
    @Test
    void rejectsGarbage() {}

    // test-id: P-REG-2
    @Test
    public void regular() {}

    // test-id: P-REG-20
    @Test
    void nearMiss() {}
}
''',
    // The JUnit console launcher reports method names with `()`.
    baseline: [
      ['', 'calc.CalcTest', 'parsesEmpty()', 'OK/OK'],
      ['', 'calc.CalcTest', 'rejectsGarbage()', 'X/OK'],
      ['', 'calc.CalcTest', 'regular()', 'OK/OK'],
      ['', 'calc.CalcTest', 'nearMiss()', 'OK/OK'],
    ],
  ),
  _Fixture(
    language: 'kotlin',
    projectId: 'ZKOTL',
    projectFiles: {'build.gradle.kts': 'plugins { kotlin("jvm") }\n'},
    testFile: 'src/test/kotlin/calc/CalcTest.kt',
    source: '''
package calc

import org.junit.jupiter.api.Test

class CalcTest {
    @Test
    fun `P-7-LNK-1: parses an empty input`() {}

    // test-id: P-8-LNK-3
    @Test
    fun rejectsGarbage() {}

    @Test
    fun `P-REG-2: regular`() {}

    @Test
    fun `P-REG-20: near miss`() {}
}
''',
    // Gradle reports a backtick name as written.
    baseline: [
      ['P-7-LNK-1', 'calc.CalcTest', 'parses an empty input()', 'OK/OK'],
      ['', 'calc.CalcTest', 'rejectsGarbage()', 'X/OK'],
      ['P-REG-2', 'calc.CalcTest', 'regular()', 'OK/OK'],
      ['P-REG-20', 'calc.CalcTest', 'near miss()', 'OK/OK'],
    ],
  ),
  _Fixture(
    language: 'scala',
    projectId: 'ZSCALA',
    projectFiles: {'build.sbt': 'name := "calc"\nversion := "0.1.0"\n'},
    testFile: 'src/test/scala/calc/CalcSpec.scala',
    source: '''
package calc

import org.scalatest.funsuite.AnyFunSuite

class CalcSpec extends AnyFunSuite {
  test("P-7-LNK-1: parses an empty input") {}

  "P-8-LNK-3: rejects garbage" in {}

  test("P-REG-2: regular") {}

  test("P-REG-20: near miss") {}
}
''',
    baseline: [
      ['P-7-LNK-1', 'calc.CalcSpec', 'parses an empty input', 'OK/OK'],
      ['P-8-LNK-3', 'calc.CalcSpec', 'rejects garbage', 'X/OK'],
      ['P-REG-2', 'calc.CalcSpec', 'regular', 'OK/OK'],
      ['P-REG-20', 'calc.CalcSpec', 'near miss', 'OK/OK'],
    ],
  ),
  _Fixture(
    language: 'javascript',
    projectId: 'ZJS',
    projectFiles: {'package.json': '{"name": "calc", "version": "0.1.0"}\n'},
    testFile: 'test/calc.test.js',
    source: '''
const { describe, it, test } = require('node:test');

describe('calc', () => {
  it('P-7-LNK-1: parses an empty input', () => {});
  it.skip("P-8-LNK-3: rejects garbage", () => {});
});

test(`P-REG-2: regular`, () => {});
test('P-REG-20: near miss', () => {});
''',
    baseline: [
      ['P-7-LNK-1', 'calc', 'parses an empty input', 'OK/OK'],
      ['P-8-LNK-3', 'calc', 'rejects garbage', '-/OK'],
      ['P-REG-2', '', 'regular', 'OK/OK'],
      ['P-REG-20', '', 'near miss', 'OK/OK'],
    ],
  ),
  _Fixture(
    language: 'typescript',
    projectId: 'ZTS',
    projectFiles: {
      'package.json':
          '{"name": "calc", "version": "0.1.0", '
          '"scripts": {"test": "vitest"}}\n',
      'tsconfig.json': '{}\n',
    },
    testFile: 'src/calc.spec.ts',
    source: '''
import { describe, expect, it, test } from 'vitest';

describe('calc', () => {
  it('P-7-LNK-1: parses an empty input', () => {
    expect(1).toBe(1);
  });
  test.each([1, 2])('P-8-LNK-3: rejects garbage %i', () => {});
});

test('P-REG-2: regular', () => {});
test('P-REG-20: near miss', () => {});
''',
    baseline: [
      ['P-7-LNK-1', 'calc', 'parses an empty input', 'OK/OK'],
      ['P-8-LNK-3', 'calc', 'rejects garbage 1', 'X/OK'],
      ['P-REG-2', '', 'regular', 'OK/OK'],
      ['P-REG-20', '', 'near miss', 'OK/OK'],
    ],
  ),
  _Fixture(
    language: 'c',
    projectId: 'ZC',
    projectFiles: {
      'Makefile': 'test:\n\tcc -o t test/test_calc.c\n',
      'calc.c': 'int add(int a, int b) { return a + b; }\n',
    },
    testFile: 'test/test_calc.c',
    source: '''
#include "unity.h"

// test-id: P-7-LNK-1
void test_parses_empty(void) {}

// test-id: P-8-LNK-3
START_TEST(rejects_garbage)
{
}
END_TEST

// test-id: P-REG-2
static void test_regular(void) {}

// test-id: P-REG-20
void test_near_miss(void) {}
''',
    baseline: [
      ['', 'test/test_calc.c', 'test_parses_empty', 'OK/OK'],
      ['', 'calc/core', 'rejects_garbage', 'X/OK'],
      ['', 'test/test_calc.c', 'test_regular', 'OK/OK'],
      ['', 'test/test_calc.c', 'test_near_miss', 'OK/OK'],
    ],
  ),
  _Fixture(
    language: 'cpp',
    projectId: 'ZCPP',
    projectFiles: {
      'CMakeLists.txt': 'project(calc CXX)\n',
      'calc.cpp': 'int add(int a, int b) { return a + b; }\n',
    },
    testFile: 'tests/calc_test.cpp',
    source: '''
#include <gtest/gtest.h>

// test-id: P-7-LNK-1
TEST(Calc, ParsesEmpty) {}

TEST_CASE("P-8-LNK-3: rejects garbage") {}

// test-id: P-REG-2
TEST_F(CalcFixture, Regular) {}

// test-id: P-REG-20
TEST(Calc, NearMiss) {}
''',
    // Google Test via JUnit XML: the name, the suite as its classname. A test
    // of the same name in another suite fails; it is not P-7-LNK-1.
    baseline: [
      ['', 'Calc', 'ParsesEmpty', 'OK/OK'],
      ['', 'Other', 'ParsesEmpty', 'X/OK'],
      ['P-8-LNK-3', '', 'rejects garbage', 'X/OK'],
      ['', 'CalcFixture', 'Regular', 'OK/OK'],
      ['', 'Calc', 'NearMiss', 'OK/OK'],
    ],
  ),
];

String _csvCell(String cell) =>
    cell.contains(RegExp('[,"]')) ? '"${cell.replaceAll('"', '""')}"' : cell;

void main() {
  setUpAll(() => registerFallbackValue(<String>[]));

  late Directory ws;
  late MockIssueService service;

  setUp(() {
    ws = Directory(
      Directory.systemTemp
          .createTempSync('ik_lang_')
          .resolveSymbolicLinksSync(),
    );
    File(p.join(ws.path, 'buildkit_master.yaml')).writeAsStringSync('');
    for (final f in _fixtures) {
      void write(String rel, String text) =>
          File(p.join(ws.path, f.language, rel))
            ..parent.createSync(recursive: true)
            ..writeAsStringSync(text);
      for (final MapEntry(:key, :value) in f.projectFiles.entries) {
        write(key, value);
      }
      write('buildkit.yaml', 'project_id: ${f.projectId}\n');
      write(f.testFile, f.source.replaceAll('P-', '${f.projectId}-'));
      write(
        'testlog/baseline_1203_1000.csv',
        [
          'ID,Groups,Description,Baseline [12-03 10:00]',
          for (final row in f.baseline)
            row
                .map((c) => c.replaceAll('P-', '${f.projectId}-'))
                .map(_csvCell)
                .join(','),
          '',
        ].join('\n'),
      );
    }
    service = MockIssueService();
    when(
      () => service.updateIssue(
        issueNumber: any(named: 'issueNumber'),
        state: any(named: 'state'),
      ),
    ).thenAnswer((_) async => createTestIssue());
  });
  tearDown(() => ws.deleteSync(recursive: true));

  /// Runs issuekit on the project of [f] through the real traversal; the
  /// project's item result.
  Future<ItemResult> run(_Fixture f, List<String> args) async {
    final project = p.join(ws.path, f.language);
    final result = await runZoned(
      () => ToolRunner(
        tool: issuekitTool,
        executors: createIssuekitExecutors(service: service),
      ).run([...args, '-R', ws.path, '-s', project]),
      zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}),
    );
    final items = result.itemResults.where((i) => i.path == project);
    expect(
      items,
      hasLength(1),
      reason:
          'the ${f.language} project is visited once: '
          '${result.itemResults.map((i) => '${i.path} ${i.message}')} '
          '${result.errorMessage}',
    );
    return items.single;
  }

  for (final f in _fixtures) {
    final id = f.language.toUpperCase();
    String ids(String text) => text.replaceAll('P-', '${f.projectId}-');

    group('IK-LANG-$id: ${f.language} [2026-12-03]', () {
      test('IK-LANG-$id-1: :scan finds the issue-linked tests', () async {
        final item = await run(f, [':scan']);
        expect(item.success, isTrue, reason: item.message);
        expect(item.message, contains('Found 2 test(s)'));
        expect(item.message, contains(ids('P-7-LNK-1')));
        expect(item.message, contains(ids('P-8-LNK-3')));
        expect(item.message, contains(f.testFile));
        expect(item.message, isNot(contains(ids('P-REG-2'))));
      });

      test('IK-LANG-$id-2: :verify matches the baseline rows of its runner '
          '(testlog/)', () async {
        final pass = await run(f, [':verify', '7']);
        expect(pass.success, isTrue, reason: pass.message);
        expect(pass.message, contains('ALL PASS'));
        expect(pass.message, contains(ids('P-7-LNK-1: OK')));

        final fail = await run(f, [':verify', '8']);
        expect(fail.success, isFalse, reason: fail.message);
        expect(fail.message, contains('SOME FAIL'));
        expect(fail.message, isNot(contains('NOT RUN')));
      });

      test('IK-LANG-$id-3: :promote rewrites the ID in the source, not the '
          'longer ID it is a prefix of', () async {
        final item = await run(f, [':promote', ids('P-REG-2'), '--issue', '7']);
        expect(item.success, isTrue, reason: item.message);
        expect(item.message, contains('Promoted'));
        final source = File(
          p.join(ws.path, f.language, f.testFile),
        ).readAsStringSync();
        expect(source, contains(ids('P-7-REG-2')));
        expect(source, contains(ids('P-REG-20')));
        expect(source, isNot(contains(RegExp('${ids('P-REG-2')}(?!0)'))));

        final scan = await run(f, [':scan', '7']);
        expect(scan.message, contains(ids('P-7-REG-2')));
      });
    });
  }
}
