/// The lock repair `:test` and `:baseline` run before the tests
/// (lock_currency_proposal § 4.3): library locks are gitignored and freeze
/// per machine, so a `tom_*` release reaches a host only when someone
/// upgrades there. This step heals the tested project's repository the first
/// time a suite runs there after a release, with tom_aibuild_base's targeted
/// repair (`pub upgrade --unlock-transitive <the stale tom_* packages>`).
/// Tracked application locks are never moved (that needs a commit): a stale
/// one is reported with its repair command. Offline the step is skipped and
/// says so.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart' show CliArgs;

/// Whether `--no-lock-repair` was given to `:test` or `:baseline`.
bool lockRepairOff(CliArgs args) => [
  'test',
  'baseline',
].any((c) => args.optionsFor(c)['no-lock-repair'] == true);

/// Runs a pub command; on Windows through the shell (`dart` and `flutter`
/// are `.bat` files there).
Future<(int, String)> runLockRepairPub(List<String> command, String cwd) async {
  try {
    final r = await Process.run(
      command.first,
      command.sublist(1),
      workingDirectory: cwd,
      runInShell: Platform.isWindows,
    );
    return (r.exitCode, '${r.stderr}\n${r.stdout}');
  } on ProcessException catch (e) {
    return (127, e.message);
  }
}

/// The repair before a run: once per repository per run (one instance per
/// run).
class LockRepairStep {
  LockRepairStep({this.index, LockRepairRunner? runner, this.out})
    : _runner = runner ?? runLockRepairPub;

  /// Where the published versions come from; default pub.dev with the day
  /// cache.
  final PubDevIndex? index;
  final LockRepairRunner _runner;

  /// Where the lines go; default stdout.
  final StringSink? out;

  final Set<String> _done = {};

  void _say(String line) => out == null ? print(line) : out!.writeln(line);

  /// Repairs the library locks of the repository holding [projectPath];
  /// nothing outside a repository or for a repository done already.
  Future<void> run(String projectPath, {required bool dryRun}) async {
    final repo = repositoryOf(projectPath);
    if (repo == null || !_done.add(repo)) return;
    final label = _label(repo);
    final packages = repositoryLocks(repo);
    if (packages.isEmpty) return;
    final index = this.index ?? HttpPubDevIndex();
    final report = await repairLocks(
      packages: packages,
      index: index,
      runner: _runner,
      dryRun: dryRun,
      followers: packages,
    );
    if (report.notMeasured != null) {
      _say('locks: skipped in $label, not measured (${report.notMeasured})');
      return;
    }
    final tracked = <String>[];
    for (final dir in report.skippedTracked) {
      final List<LockResolution> found;
      try {
        found = await assessLock(
          lockText: File(p.join(dir, 'pubspec.lock')).readAsStringSync(),
          pubspecText: _read(p.join(dir, 'pubspec.yaml')),
          index: index,
        );
      } on PubDevUnavailable {
        break;
      }
      final stale = [
        for (final r in found)
          if (r.verdict == LockVerdict.stale) '$r',
      ];
      if (stale.isEmpty) continue;
      final rel = _rel(dir, repo);
      tracked.add(rel);
      _say(
        'locks: tracked ${rel == '.' ? '' : '$rel/'}pubspec.lock is stale '
        '(${stale.join(', ')}), not moved: buildkit :locks --upgrade --path '
        '$rel, then commit it',
      );
    }
    for (final r in report.results) {
      if (r.outcome == LockRepairOutcome.failed) {
        _say(
          'locks: ${_rel(r.directory, repo)}: `${r.command.join(' ')}` '
          'failed: ${r.detail}',
        );
      }
    }
    final details = [
      for (final r in report.results)
        if (r.moved.isNotEmpty)
          '${_rel(r.directory, repo)}: ${r.moved.join(', ')}'
        else if (r.outcome == LockRepairOutcome.wouldMove)
          '${_rel(r.directory, repo)}: ${r.reason}',
    ];
    final counts = StringBuffer(
      dryRun
          ? 'locks: ${report.movedCount} to move, ${report.heldCount} held'
          : 'locks: ${report.movedCount} moved, ${report.heldCount} held',
    );
    if (report.failedCount > 0) counts.write(', ${report.failedCount} failed');
    if (tracked.isNotEmpty) counts.write(', ${tracked.length} tracked stale');
    counts.write(' in $label');
    if (dryRun) counts.write(', dry run');
    if (details.isNotEmpty) {
      final shown = details.take(5).join('; ');
      final more = details.length > 5 ? '; +${details.length - 5} more' : '';
      counts.write(' ($shown$more)');
    }
    _say('$counts');
  }

  static String? _read(String path) {
    try {
      return File(path).readAsStringSync();
    } on FileSystemException {
      return null;
    }
  }

  static String _rel(String dir, String repo) {
    final r = p.split(p.relative(dir, from: repo)).join('/');
    return r.isEmpty ? '.' : r;
  }

  /// The repository's path below the Tom root (the folder holding
  /// `.tom/tom_root.yaml`), else its folder name.
  static String _label(String repo) {
    var dir = p.dirname(repo);
    while (true) {
      if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) {
        return p.split(p.relative(repo, from: dir)).join('/');
      }
      final up = p.dirname(dir);
      if (up == dir) return p.basename(repo);
      dir = up;
    }
  }
}

/// The repository holding [path]: the nearest folder at or above it with a
/// `.git` (a folder, or a file for a worktree or submodule); null outside one.
String? repositoryOf(String path) {
  var dir = p.normalize(p.absolute(path));
  while (true) {
    if (FileSystemEntity.typeSync(p.join(dir, '.git')) !=
        FileSystemEntityType.notFound) {
      return dir;
    }
    final up = p.dirname(dir);
    if (up == dir) return null;
    dir = up;
  }
}

/// The packages with a lock in [repo] itself: the lock walk below it, less
/// those inside a nested clone (they are that repository's).
List<String> repositoryLocks(String repo) => [
  for (final dir in walkLocks(repo).packages)
    if (repositoryOf(dir) == p.normalize(p.absolute(repo))) dir,
];
