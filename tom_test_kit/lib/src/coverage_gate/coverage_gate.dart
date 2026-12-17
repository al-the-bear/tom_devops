/// The coverage gate of a Dart or Flutter package: its line coverage per file
/// from an lcov report, generated files left out, the package's figure held
/// to a threshold, and the files that pull it down named.
library;

import 'dart:convert';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../model/line_coverage.dart';

/// The generated files a coverage figure leaves out by default: build_runner
/// output, the reflection seeds and segments, builders' output and the
/// version stamps.
const List<String> defaultCoverageExcludes = [
  '**/*.g.dart',
  '**/*.reflection.dart',
  '**/*.reflection_segment.dart',
  '**/*.b.dart',
  '**/*.versioner.dart',
];

/// The threshold a package is held to unless its settings name another.
const double defaultCoverageThreshold = 80;

/// How a package's coverage is measured and judged: `testkit: coverage:` in
/// its `buildkit.yaml`.
///
/// ```yaml
/// testkit:
///   coverage:
///     threshold: 85          # percent, default 80
///     exclude:               # added to the defaults
///       - lib/src/legacy/**
///     defaultExcludes: true  # false: only `exclude:` applies
/// ```
class CoverageSettings {
  /// The percentage the package must reach.
  final double threshold;

  /// The globs, relative to the package, of files left out.
  final List<String> excludes;

  /// Settings of [threshold] and [excludes].
  const CoverageSettings({
    this.threshold = defaultCoverageThreshold,
    this.excludes = defaultCoverageExcludes,
  });

  /// The settings of a `coverage:` map ([section], null for none), with
  /// [threshold] and [extraExcludes] from the command line winning. Throws
  /// [FormatException] naming the key for a value of the wrong shape.
  factory CoverageSettings.from(
    Object? section, {
    double? threshold,
    List<String> extraExcludes = const [],
  }) {
    if (section != null && section is! Map) {
      throw const FormatException(
        'testkit: coverage: in buildkit.yaml must be a map',
      );
    }
    final map = (section as Map?) ?? const {};
    final configured = map['threshold'];
    if (configured != null && configured is! num) {
      throw const FormatException(
        'testkit: coverage: threshold: must be a number (percent)',
      );
    }
    final exclude = map['exclude'] ?? const [];
    if (exclude is! List || exclude.any((e) => e is! String)) {
      throw const FormatException(
        'testkit: coverage: exclude: must be a list of globs',
      );
    }
    final defaults = map['defaultExcludes'] ?? true;
    if (defaults is! bool) {
      throw const FormatException(
        'testkit: coverage: defaultExcludes: must be true or false',
      );
    }
    final value =
        threshold ??
        (configured as num?)?.toDouble() ??
        defaultCoverageThreshold;
    if (value < 0 || value > 100) {
      throw FormatException('the coverage threshold $value is not 0..100');
    }
    return CoverageSettings(
      threshold: value,
      excludes: [
        if (defaults) ...defaultCoverageExcludes,
        ...exclude.cast<String>(),
        ...extraExcludes,
      ],
    );
  }

  /// Whether [path] (relative to the package, `/`-separated) is left out.
  bool isExcluded(String path) =>
      excludes.any((g) => Glob(g, context: p.posix).matches(path));
}

/// The line coverage of one file.
class FileCoverage {
  /// The file, relative to the package, `/`-separated.
  final String path;

  /// Its lines hit and found.
  final LineCoverage lines;

  /// A file's coverage.
  const FileCoverage(this.path, this.lines);

  /// Lines that hold code and never ran.
  int get uncovered => lines.coverable - lines.covered;
}

/// Every file record of an lcov report: `SF:` names the file (absolute or
/// relative), `LH` / `LF` count its lines, else its `DA:` records do. Paths
/// under [packageRoot] (or one of [otherRoots], the same folder by another
/// path, e.g. through a symlink) are made relative to it; a file outside
/// them is kept as written. A file named twice is summed.
List<FileCoverage> parseLcovFiles(
  String lcov, {
  required String packageRoot,
  List<String> otherRoots = const [],
}) {
  final roots = [packageRoot, ...otherRoots];
  final byPath = <String, (int, int)>{};
  String? file;
  int? lh, lf;
  var daHit = 0, daFound = 0;
  for (final raw in const LineSplitter().convert(lcov)) {
    final line = raw.trim();
    if (line.startsWith('SF:')) {
      file = _relative(line.substring(3), roots);
      lh = lf = null;
      daHit = daFound = 0;
    } else if (line.startsWith('DA:')) {
      final parts = line.substring(3).split(',');
      if (parts.length >= 2) {
        daFound++;
        if ((int.tryParse(parts[1]) ?? 0) > 0) daHit++;
      }
    } else if (line.startsWith('LH:')) {
      lh = int.tryParse(line.substring(3));
    } else if (line.startsWith('LF:')) {
      lf = int.tryParse(line.substring(3));
    } else if (line == 'end_of_record' && file != null) {
      final before = byPath[file] ?? (0, 0);
      byPath[file] = (before.$1 + (lh ?? daHit), before.$2 + (lf ?? daFound));
      file = null;
    }
  }
  return [
    for (final e in byPath.entries)
      FileCoverage(
        e.key,
        LineCoverage(covered: e.value.$1, coverable: e.value.$2),
      ),
  ]..sort((a, b) => a.path.compareTo(b.path));
}

String _relative(String path, List<String> roots) {
  final normalized = path.replaceAll('\\', '/');
  if (p.posix.isAbsolute(normalized) ||
      RegExp(r'^[A-Za-z]:/').hasMatch(normalized)) {
    for (final packageRoot in roots) {
      final root = p.posix.normalize(packageRoot.replaceAll('\\', '/'));
      if (p.posix.isWithin(root, normalized)) {
        return p.posix.relative(normalized, from: root);
      }
    }
    return normalized;
  }
  return p.posix.normalize(normalized);
}

/// A package's coverage judged against its settings.
class CoverageReport {
  /// The files counted: under `lib/`, not excluded, with code.
  final List<FileCoverage> files;

  /// The files left out by [CoverageSettings.excludes].
  final List<String> excluded;

  /// The settings judged against.
  final CoverageSettings settings;

  CoverageReport._(this.files, this.excluded, this.settings);

  /// The report of [all] (an lcov's files): only the package's `lib/` files
  /// count; those [settings] exclude are listed apart.
  factory CoverageReport.of(List<FileCoverage> all, CoverageSettings settings) {
    final counted = <FileCoverage>[];
    final excluded = <String>[];
    for (final f in all) {
      if (!f.path.startsWith('lib/')) continue;
      if (settings.isExcluded(f.path)) {
        excluded.add(f.path);
      } else if (f.lines.coverable > 0) {
        counted.add(f);
      }
    }
    return CoverageReport._(counted, excluded, settings);
  }

  /// The package's line coverage over [files].
  LineCoverage get total => LineCoverage(
    covered: files.fold(0, (s, f) => s + f.lines.covered),
    coverable: files.fold(0, (s, f) => s + f.lines.coverable),
  );

  /// Whether the package reaches the threshold (a package with no line to
  /// cover passes).
  bool get passed =>
      total.coverable == 0 || total.percent >= settings.threshold;

  /// The files below the threshold, the most uncovered lines first: what
  /// pulls the figure down.
  List<FileCoverage> get below =>
      [
        for (final f in files)
          if (f.lines.percent < settings.threshold) f,
      ]..sort((a, b) {
        final byLines = b.uncovered.compareTo(a.uncovered);
        return byLines != 0 ? byLines : a.path.compareTo(b.path);
      });

  /// The per-file table, lowest coverage first, and the package's line.
  String table() {
    final rows = [...files]
      ..sort((a, b) {
        final byPercent = a.lines.percent.compareTo(b.lines.percent);
        return byPercent != 0 ? byPercent : a.path.compareTo(b.path);
      });
    final width = rows.fold<int>(
      'package'.length,
      (w, f) => f.path.length > w ? f.path.length : w,
    );
    final out = StringBuffer();
    String row(String name, LineCoverage c) =>
        '${name.padRight(width)}  '
        '${c.percent.toStringAsFixed(1).padLeft(5)}%  '
        '${'${c.covered}/${c.coverable}'.padLeft(11)}';
    for (final f in rows) {
      out.writeln(row(f.path, f.lines));
    }
    out.writeln('-' * (width + 21));
    out.write(row('package', total));
    return out.toString();
  }

  /// The record of this run kept in `testlog/coverage.json`.
  Map<String, Object?> toRecord(DateTime at) => {
    'at': at.toUtc().toIso8601String(),
    'percent': double.parse(total.percent.toStringAsFixed(2)),
    'covered': total.covered,
    'coverable': total.coverable,
    'threshold': settings.threshold,
    'passed': passed,
    'excludes': settings.excludes,
    'files': [
      for (final f in files)
        {
          'path': f.path,
          'covered': f.lines.covered,
          'coverable': f.lines.coverable,
        },
    ],
    'excluded': excluded,
  };
}
