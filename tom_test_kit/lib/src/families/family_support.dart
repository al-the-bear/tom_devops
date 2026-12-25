/// What the test families share: a family's items as one tracked run
/// (tests named `<family> > <item>`), shell commands run with an idle
/// watchdog and a wall-clock limit, the programs an item needs, and the
/// `{placeholder}` words of family commands.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../model/test_entry.dart';
import '../model/test_run.dart';
import '../model/test_run_results.dart';
import '../parser/test_description_parser.dart';
import '../runner/project_test_runner.dart' show lastTestRunTextName;
import '../util/file_helpers.dart' show trackingDirName;

/// The folder of a project's family logs, in `testlog/`.
const familyLogDirName = 'families';

/// One item of a family run: its name, result, and why it failed or was
/// skipped.
class FamilyItem {
  const FamilyItem(this.name, this.result, {this.reason});

  final String name;
  final TestResult result;
  final String? reason;

  @override
  String toString() =>
      '$name: ${result.name}${reason == null ? '' : ' ($reason)'}';
}

/// [items] as the run of [family]: each item a test `<family> > <name>`;
/// [output] is kept as the run's raw output.
TestRunResults familyResults(
  String family,
  List<FamilyItem> items, {
  List<String> output = const [],
}) {
  final run = TestRun(timestamp: DateTime.now());
  final entries = <TestEntry>[];
  for (final item in items) {
    final entry = TestDescriptionParser.parse('$family > ${item.name}');
    entries.add(entry);
    run.setResult(entry.fullDescription, item.result);
  }
  int count(TestResult r) => items.where((i) => i.result == r).length;
  final failed = count(TestResult.fail);
  return TestRunResults(
    entries: entries,
    run: run,
    totalTests: items.length,
    passedTests: count(TestResult.ok),
    failedTests: failed,
    skippedTests: count(TestResult.skip),
    rawOutput: [...output, for (final i in items) '$family > $i'],
    rawOutputName: lastTestRunTextName,
    exitCode: failed == 0 ? 0 : 1,
    diagnostic: items.isEmpty ? 'the family $family has no item' : null,
  );
}

/// How a command run ended.
class CommandOutcome {
  const CommandOutcome(this.exitCode, this.stdout, this.stderr, {this.killed});

  final int exitCode;
  final String stdout;
  final String stderr;

  /// `idle` or `timeout` when the watchdog stopped it; null otherwise.
  final String? killed;

  bool get ok => exitCode == 0 && killed == null;

  /// Why it failed, for a report: the kill, else the exit code and the
  /// last lines it printed.
  String describe(String what) {
    if (killed == 'idle') return '$what printed nothing for too long (idle)';
    if (killed == 'timeout') return '$what ran out of time';
    if (exitCode == 127) return '$what: the program is not on the PATH';
    final tail = const LineSplitter()
        .convert('$stdout\n$stderr')
        .where((l) => l.trim().isNotEmpty)
        .toList();
    final last = tail.skip(tail.length > 6 ? tail.length - 6 : 0).join('\n');
    return '$what exited with $exitCode${last.isEmpty ? '' : ':\n$last'}';
  }
}

/// Runs the shell [command] in [dir] with [env] added. [idle]: killed when
/// it prints nothing for that long; [timeout]: killed after that long in
/// all. [onLine] sees each output line as it comes.
Future<CommandOutcome> runFamilyCommand(
  String command,
  String dir, {
  Map<String, String> env = const {},
  Duration? idle,
  Duration? timeout,
  void Function(String line)? onLine,
}) async {
  final Process process;
  try {
    process = await Process.start(
      Platform.isWindows ? 'cmd' : 'sh',
      Platform.isWindows ? ['/c', command] : ['-c', command],
      workingDirectory: dir,
      environment: env.isEmpty ? null : env,
    );
  } on ProcessException catch (e) {
    return CommandOutcome(127, '', e.message);
  }
  final out = StringBuffer();
  final err = StringBuffer();
  String? killed;
  Timer? idleTimer;
  void kill(String why) {
    killed ??= why;
    _killTree(process.pid);
    process.kill(ProcessSignal.sigkill);
  }

  void touch() {
    if (idle == null) return;
    idleTimer?.cancel();
    idleTimer = Timer(idle, () => kill('idle'));
  }

  touch();
  final wall = timeout == null ? null : Timer(timeout, () => kill('timeout'));
  Future<void> pump(Stream<List<int>> s, StringBuffer into) =>
      s.transform(utf8.decoder).transform(const LineSplitter()).forEach((line) {
        touch();
        into.writeln(line);
        onLine?.call(line);
      });
  await Future.wait([pump(process.stdout, out), pump(process.stderr, err)]);
  final code = await process.exitCode;
  idleTimer?.cancel();
  wall?.cancel();
  return CommandOutcome(code, '$out', '$err', killed: killed);
}

/// Kills the children of [pid] (a shell's program), so a watchdog's kill
/// reaches what the shell started.
void _killTree(int pid) {
  if (Platform.isWindows) {
    Process.runSync('taskkill', ['/T', '/F', '/PID', '$pid']);
    return;
  }
  Process.runSync('pkill', ['-KILL', '-P', '$pid']);
}

/// The programs of [needs] that are not on the PATH.
List<String> missingPrograms(List<String> needs) => [
  for (final program in needs)
    if (Process.runSync(Platform.isWindows ? 'where' : 'which', [
          program,
        ]).exitCode !=
        0)
      program,
];

/// [template] with each `{name}` of [values] filled.
String fillFamilyPlaceholders(String template, Map<String, String> values) =>
    template.replaceAllMapped(RegExp(r'\{([a-z][a-z-]*)\}'), (m) {
      return values[m[1]] ?? m[0]!;
    });

/// Writes [text] to the family log [name] of the project at [projectPath];
/// its path.
String writeFamilyLog(String projectPath, String name, String text) {
  final file = File(
    p.join(projectPath, trackingDirName, familyLogDirName, name),
  )..parent.createSync(recursive: true);
  file.writeAsStringSync(text);
  return file.path;
}

/// [actual] equals [expected] line for line, where a `{{name}}` in a line of
/// [expected] stands for the regular expression [placeholders] gives it;
/// the first differing line, or null when they agree. A trailing newline is
/// not a difference.
String? compareWithPlaceholders(
  String expected,
  String actual,
  Map<String, String> placeholders,
) {
  List<String> lines(String s) {
    final l = const LineSplitter().convert(s);
    while (l.isNotEmpty && l.last.isEmpty) {
      l.removeLast();
    }
    return l;
  }

  final want = lines(expected);
  final got = lines(actual);
  final names = placeholders.keys.map(RegExp.escape).join('|');
  final marker = names.isEmpty ? null : RegExp('\\{\\{($names)\\}\\}');
  for (var i = 0; i < want.length || i < got.length; i++) {
    final w = i < want.length ? want[i] : null;
    final g = i < got.length ? got[i] : null;
    if (w == g) continue;
    if (w != null && g != null && marker != null && marker.hasMatch(w)) {
      final pattern = StringBuffer('^');
      var at = 0;
      for (final m in marker.allMatches(w)) {
        pattern
          ..write(RegExp.escape(w.substring(at, m.start)))
          ..write('(?:${placeholders[m[1]]})');
        at = m.end;
      }
      pattern
        ..write(RegExp.escape(w.substring(at)))
        ..write(r'$');
      if (RegExp('$pattern').hasMatch(g)) continue;
    }
    return 'line ${i + 1}: expected ${w == null ? '(nothing)' : '"$w"'}, '
        'got ${g == null ? '(nothing)' : '"$g"'}';
  }
  return null;
}
