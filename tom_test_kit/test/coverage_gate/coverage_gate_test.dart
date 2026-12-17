/// The coverage gate: the settings of `testkit: coverage:`, the per-file
/// figures of an lcov report, the generated files left out, the threshold and
/// the files that pull the figure down, and `:coverage` judging a report and
/// recording its run.
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_test_kit/tom_test_kit.dart';

/// An lcov record of [path] with [hits] per line (0 = not run).
String _record(String path, List<int> hits) => [
  'SF:$path',
  for (var i = 0; i < hits.length; i++) 'DA:${i + 1},${hits[i]}',
  'end_of_record',
].join('\n');

void main() {
  group('settings', () {
    test('TK-CGT-1: defaults: 80 % and the generated files', () {
      final s = CoverageSettings.from(null);
      expect(s.threshold, 80);
      expect(s.excludes, defaultCoverageExcludes);
      for (final generated in [
        'lib/src/a.g.dart',
        'lib/src/b.reflection.dart',
        'lib/src/pkg.reflection_segment.dart',
        'lib/c.b.dart',
        'lib/src/version.versioner.dart',
      ]) {
        expect(s.isExcluded(generated), isTrue, reason: generated);
      }
      expect(s.isExcluded('lib/src/a.dart'), isFalse);
    });

    test(
      'TK-CGT-2: the package\'s threshold and patterns; the command line wins on '
      'the threshold and adds patterns',
      () {
        final section = {
          'threshold': 90,
          'exclude': ['lib/src/legacy/**'],
        };
        final s = CoverageSettings.from(section);
        expect(s.threshold, 90);
        expect(s.isExcluded('lib/src/legacy/old.dart'), isTrue);
        expect(
          s.isExcluded('lib/src/a.g.dart'),
          isTrue,
          reason: 'defaults kept',
        );
        final cli = CoverageSettings.from(
          section,
          threshold: 70,
          extraExcludes: ['lib/gen/**'],
        );
        expect(cli.threshold, 70);
        expect(cli.isExcluded('lib/gen/x.dart'), isTrue);
        final only = CoverageSettings.from({
          'defaultExcludes': false,
          'exclude': ['lib/x.dart'],
        });
        expect(only.isExcluded('lib/a.g.dart'), isFalse);
        expect(only.isExcluded('lib/x.dart'), isTrue);
      },
    );

    test('TK-CGT-3: a value of the wrong shape is refused, naming the key', () {
      for (final bad in <Object?>[
        'x',
        {'threshold': 'high'},
        {'exclude': 'lib/**'},
        {'defaultExcludes': 'no'},
        {'threshold': 120},
      ]) {
        expect(
          () => CoverageSettings.from(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
    });
  });

  group('the lcov report', () {
    test(
      'TK-CGT-4: per file, from LH/LF or DA records; absolute paths made relative '
      'to the package; a file named twice summed',
      () {
        final lcov = [
          _record('/pkg/lib/a.dart', [1, 0, 3, 0]),
          'SF:lib/b.dart\nDA:1,1\nLH:7\nLF:10\nend_of_record',
          _record('/pkg/lib/a.dart', [1]),
          _record('/elsewhere/c.dart', [1]),
        ].join('\n');
        final files = parseLcovFiles(lcov, packageRoot: '/pkg');
        expect(
          [for (final f in files) f.path],
          ['/elsewhere/c.dart', 'lib/a.dart', 'lib/b.dart'],
        );
        final a = files.firstWhere((f) => f.path == 'lib/a.dart');
        expect((a.lines.covered, a.lines.coverable, a.uncovered), (3, 5, 2));
        final b = files.firstWhere((f) => f.path == 'lib/b.dart');
        expect((b.lines.covered, b.lines.coverable), (7, 10));
      },
    );
  });

  group('the report', () {
    List<FileCoverage> files() => parseLcovFiles(
      [
        _record('lib/full.dart', List.filled(10, 1)),
        _record('lib/half.dart', [
          ...List.filled(10, 1),
          ...List.filled(10, 0),
        ]),
        _record('lib/low.dart', [1, 0, 0, 0]),
        _record('lib/gen.g.dart', List.filled(50, 0)),
        _record('lib/src/x.reflection.dart', List.filled(50, 0)),
        _record('test/helper.dart', List.filled(5, 0)),
        _record('lib/empty.dart', const []),
      ].join('\n'),
      packageRoot: '/pkg',
    );

    test(
      'TK-CGT-5: only lib/ files with code count; generated files are listed apart',
      () {
        final r = CoverageReport.of(files(), CoverageSettings.from(null));
        expect(
          [for (final f in r.files) f.path],
          ['lib/full.dart', 'lib/half.dart', 'lib/low.dart'],
        );
        expect(r.excluded, ['lib/gen.g.dart', 'lib/src/x.reflection.dart']);
        expect((r.total.covered, r.total.coverable), (21, 34));
      },
    );

    test(
      'TK-CGT-6: below the threshold: fails and names the files below it, the most '
      'uncovered lines first',
      () {
        final r = CoverageReport.of(files(), CoverageSettings.from(null));
        expect(r.total.percent, closeTo(61.8, 0.1));
        expect(r.passed, isFalse);
        expect(
          [for (final f in r.below) f.path],
          ['lib/half.dart', 'lib/low.dart'],
        );
        final lower = CoverageReport.of(
          files(),
          CoverageSettings.from(null, threshold: 60),
        );
        expect(lower.passed, isTrue);
      },
    );

    test(
      'TK-CGT-7: the table: lowest first, then the package line; the record',
      () {
        final r = CoverageReport.of(files(), CoverageSettings.from(null));
        final lines = r.table().split('\n');
        expect(lines.first, startsWith('lib/low.dart'));
        expect(lines.first, contains('25.0%'));
        expect(lines.last, startsWith('package'));
        expect(lines.last, contains('61.8%'));
        expect(lines.last, contains('21/34'));
        final record = r.toRecord(DateTime.utc(2026, 12, 17, 18));
        expect(record['at'], '2026-12-17T18:00:00.000Z');
        expect(record['percent'], 61.76);
        expect(record['passed'], false);
        expect(record['threshold'], 80);
        expect((record['files']! as List).length, 3);
      },
    );

    test('TK-CGT-8: a package with no line to cover passes', () {
      expect(
        CoverageReport.of(const [], CoverageSettings.from(null)).passed,
        isTrue,
      );
    });
  });

  group(':coverage --no-run', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('tkcov'));
    tearDown(() => dir.deleteSync(recursive: true));

    void lcov(String text) {
      Directory('${dir.path}/coverage').createSync();
      File('${dir.path}/coverage/lcov.info').writeAsStringSync(text);
    }

    test(
      'TK-CGT-9: judges the last report with the package\'s settings, records the '
      'figure and the time',
      () async {
        File('${dir.path}/buildkit.yaml').writeAsStringSync(
          'testkit:\n  coverage:\n    threshold: 50\n'
          '    exclude: [lib/legacy/**]\n',
        );
        lcov(
          [
            _record('${dir.path}/lib/a.dart', [1, 1, 0]),
            _record('${dir.path}/lib/legacy/old.dart', [0, 0, 0, 0]),
            _record('${dir.path}/lib/a.g.dart', [0, 0]),
          ].join('\n'),
        );
        final outcome = await CoverageCommand.run(
          projectPath: dir.path,
          noRun: true,
          quiet: true,
          now: DateTime.utc(2026, 12, 17),
        );
        expect(outcome.passed, isTrue, reason: outcome.message);
        expect(
          outcome.message,
          'line coverage 66.7% (2/3 lines, threshold 50%)',
        );
        final record =
            jsonDecode(
                  File(CoverageCommand.recordPath(dir.path)).readAsStringSync(),
                )
                as Map;
        expect(record['at'], '2026-12-17T00:00:00.000Z');
        expect(record['percent'], 66.67);
        expect(record['excluded'], ['lib/a.g.dart', 'lib/legacy/old.dart']);
      },
    );

    test(
      'TK-CGT-10: below the threshold fails; the command line\'s threshold wins',
      () async {
        lcov(_record('lib/a.dart', [1, 0, 0, 0]));
        final failed = await CoverageCommand.run(
          projectPath: dir.path,
          noRun: true,
          quiet: true,
        );
        expect(failed.passed, isFalse);
        expect(
          failed.message,
          'line coverage 25.0% (1/4 lines, threshold 80%): below the threshold',
        );
        expect(failed.report!.below.single.path, 'lib/a.dart');
        final passed = await CoverageCommand.run(
          projectPath: dir.path,
          noRun: true,
          quiet: true,
          threshold: 20,
        );
        expect(passed.passed, isTrue);
      },
    );

    test(
      'TK-CGT-11: no report, and settings of the wrong shape, are failures',
      () async {
        final none = await CoverageCommand.run(
          projectPath: dir.path,
          noRun: true,
          quiet: true,
        );
        expect(none.passed, isFalse);
        expect(none.message, contains('no coverage report at coverage'));
        File(
          '${dir.path}/buildkit.yaml',
        ).writeAsStringSync('testkit:\n  coverage:\n    threshold: lots\n');
        lcov(_record('lib/a.dart', [1]));
        final bad = await CoverageCommand.run(
          projectPath: dir.path,
          noRun: true,
          quiet: true,
        );
        expect(bad.passed, isFalse);
        expect(bad.message, contains('threshold'));
      },
    );
  });

  group(':coverage, running the tests', () {
    late Directory project;
    setUp(() => project = Directory.systemTemp.createTempSync('tk_cgt_run_'));
    tearDown(() => project.deleteSync(recursive: true));

    /// A package whose test calls one of two functions, with a generated file
    /// nothing tests.
    Future<void> createPackage({required bool flutter}) async {
      File('${project.path}/pubspec.yaml').writeAsStringSync(
        flutter
            ? 'name: cgt_probe\nenvironment:\n  sdk: ^3.0.0\n'
                  'dependencies:\n  flutter:\n    sdk: flutter\n'
                  'dev_dependencies:\n  flutter_test:\n    sdk: flutter\n'
            : 'name: cgt_probe\nenvironment:\n  sdk: ^3.0.0\n'
                  'dev_dependencies:\n  test: ^1.27.0\n',
      );
      File('${project.path}/lib/cgt_probe.dart')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          "export 'src/gen.g.dart';\n\n"
          'int add(int a, int b) {\n  return a + b;\n}\n\n'
          'int sub(int a, int b) {\n  final d = a - b;\n  return d;\n}\n',
        );
      File('${project.path}/lib/src/gen.g.dart')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          'int generated(int a) {\n  final b = a * 2;\n  return b + 1;\n}\n',
        );
      final testImport = flutter
          ? 'package:flutter_test/flutter_test.dart'
          : 'package:test/test.dart';
      File('${project.path}/test/cgt_probe_test.dart')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          "import '$testImport';\n"
          "import 'package:cgt_probe/cgt_probe.dart';\n"
          'void main() {\n'
          "  test('C-1: add', () => expect(add(1, 2), 3));\n"
          '}\n',
        );
      final tool = flutter ? 'flutter' : 'dart';
      var got = await Process.run(tool, [
        'pub',
        'get',
        '--offline',
      ], workingDirectory: project.path);
      if (got.exitCode != 0) {
        got = await Process.run(tool, [
          'pub',
          'get',
        ], workingDirectory: project.path);
      }
      if (got.exitCode != 0) throw StateError('pub get: ${got.stderr}');
    }

    Future<void> measure() async {
      final failed = await CoverageCommand.run(
        projectPath: project.path,
        quiet: true,
      );
      expect(failed.passed, isFalse, reason: failed.message);
      expect(failed.message, contains('below the threshold'));
      final report = failed.report!;
      expect([for (final f in report.files) f.path], ['lib/cgt_probe.dart']);
      expect(report.excluded, ['lib/src/gen.g.dart']);
      expect(report.below.single.path, 'lib/cgt_probe.dart');
      expect(report.total.covered, greaterThan(0));
      expect(report.total.covered, lessThan(report.total.coverable));
      expect(File(CoverageCommand.lcovPath(project.path)).existsSync(), isTrue);
      final record =
          jsonDecode(
                File(
                  CoverageCommand.recordPath(project.path),
                ).readAsStringSync(),
              )
              as Map;
      expect(record['testsPassed'], isTrue);
      expect(record['passed'], isFalse);

      final passed = await CoverageCommand.run(
        projectPath: project.path,
        threshold: 10,
        quiet: true,
      );
      expect(passed.passed, isTrue, reason: passed.message);
    }

    test(
      'TK-CGT-12: dart test: measured per file, the generated file left out, '
      'below 80 % failing and naming the file',
      () async {
        await createPackage(flutter: false);
        await measure();
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test('TK-CGT-13: the same with flutter test', () async {
      await createPackage(flutter: true);
      await measure();
    }, timeout: const Timeout(Duration(minutes: 6)));
  });
}
