/// The project families `testkit :test` runs beside the project's tests:
/// `conformance:` (each language's runner over the shared corpus),
/// `golden:` (each writer's log, compared byte for byte) and `examples:`
/// (each program's output against its expected output); and the parity
/// gate (`testkit :parity`), which proves a corpus file is read by every
/// runner the parity table names.
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:glob/list_local_fs.dart';
import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show
        ConfigProblem,
        ConformanceConfig,
        ExampleCheck,
        ExampleEntry,
        ExamplesConfig,
        FamilyCommand,
        GoldenConfig,
        conformanceKey,
        examplesKey,
        goldenKey;
import 'package:tom_build_base/tom_build_base.dart' show TomBuildConfig;
import 'package:yaml/yaml.dart';

import '../model/test_run.dart';
import '../model/test_run_results.dart';
import '../runner/project_test_runner.dart' show FamilyRunner;
import 'family_support.dart';

/// The names of the project families, in the order a run takes them.
const projectFamilyNames = ['conformance', 'golden', 'examples'];

/// The project families of the project in [projectPath] and the problems
/// of their sections.
({
  ConformanceConfig? conformance,
  GoldenConfig? golden,
  ExamplesConfig? examples,
  List<ConfigProblem> problems,
})
readProjectFamilies(String projectPath) {
  final file = File(p.join(projectPath, TomBuildConfig.projectFilename));
  final problems = <ConfigProblem>[];
  if (!file.existsSync()) {
    return (
      conformance: null,
      golden: null,
      examples: null,
      problems: problems,
    );
  }
  Object? doc;
  try {
    doc = loadYaml(file.readAsStringSync());
  } on YamlException catch (e) {
    problems.add(ConfigProblem(file.path, '', e.message));
  }
  final raw = doc is Map ? doc : const {};
  return (
    conformance: ConformanceConfig.read(
      raw[conformanceKey],
      file: file.path,
      problems: problems,
    ),
    golden: GoldenConfig.read(
      raw[goldenKey],
      file: file.path,
      problems: problems,
    ),
    examples: ExamplesConfig.read(
      raw[examplesKey],
      file: file.path,
      problems: problems,
    ),
    problems: problems,
  );
}

/// The family runners of the project in [projectPath]: those of [only]
/// (default every family it declares). An `error` says what is wrong (a
/// section that breaks its rules, a family it does not declare).
({List<FamilyRunner> runners, String? error}) projectFamilyRunners(
  String projectPath, {
  List<String>? only,
}) {
  final (:conformance, :golden, :examples, :problems) = readProjectFamilies(
    projectPath,
  );
  if (problems.isNotEmpty) {
    return (
      runners: const [],
      error: [
        'a test family of buildkit.yaml breaks its rules:',
        for (final x in problems) '  ${x.key}: ${x.message}',
      ].join('\n'),
    );
  }
  final declared = {
    'conformance': ?conformance == null
        ? null
        : FamilyRunner(
            'conformance',
            (dir, env, verbose) => runConformance(dir, conformance, env: env),
          ),
    'golden': ?golden == null
        ? null
        : FamilyRunner(
            'golden',
            (dir, env, verbose) => runGolden(dir, golden, env: env),
          ),
    'examples': ?examples == null
        ? null
        : FamilyRunner(
            'examples',
            (dir, env, verbose) => runExamples(dir, examples, env: env),
          ),
  };
  if (only == null) return (runners: declared.values.toList(), error: null);
  final missing = [
    for (final name in only)
      if (!declared.containsKey(name)) name,
  ];
  if (missing.isNotEmpty) {
    return (
      runners: const [],
      error:
          'the project declares no ${missing.join(', ')} family'
          '${declared.isEmpty ? '' : ' (it declares ${declared.keys.join(', ')})'}',
    );
  }
  return (runners: [for (final name in only) declared[name]!], error: null);
}

/// Runs [command] of a family item in [projectPath]: the programs it needs,
/// its build commands, then the command (with [values] filled in); a skip
/// or failure as a [FamilyItem] of [name], or null with the outcome.
Future<(FamilyItem?, CommandOutcome?)> _runItem(
  String projectPath,
  String name,
  FamilyCommand command,
  Map<String, String> env,
  Map<String, String> values,
  String log, {
  Duration? timeout,
}) async {
  final missing = missingPrograms(command.needs);
  if (missing.isNotEmpty) {
    return (
      FamilyItem(
        name,
        TestResult.skip,
        reason: '${missing.join(', ')} not on the PATH',
      ),
      null,
    );
  }
  final dir = p.normalize(p.join(projectPath, command.dir));
  if (!Directory(dir).existsSync()) {
    return (
      FamilyItem(
        name,
        TestResult.fail,
        reason: '${command.dir} does not exist',
      ),
      null,
    );
  }
  final itemEnv = {...env, ...command.env};
  final transcript = StringBuffer();
  for (final step in command.build) {
    final built = await runFamilyCommand(
      fillFamilyPlaceholders(step, values),
      dir,
      env: itemEnv,
    );
    transcript.write('\$ $step\n${built.stdout}${built.stderr}');
    if (!built.ok) {
      writeFamilyLog(projectPath, log, '$transcript');
      return (
        FamilyItem(name, TestResult.fail, reason: built.describe('`$step`')),
        null,
      );
    }
  }
  final shown = fillFamilyPlaceholders(command.command, values);
  final outcome = await runFamilyCommand(
    shown,
    dir,
    env: itemEnv,
    timeout: timeout,
  );
  transcript.write('\$ $shown\n${outcome.stdout}${outcome.stderr}');
  writeFamilyLog(projectPath, log, '$transcript');
  return (null, outcome);
}

/// Prints a family item's result as it comes.
void _report(String family, FamilyItem item) {
  final mark = switch (item.result) {
    TestResult.ok => 'PASS',
    TestResult.fail => 'FAIL',
    _ => 'SKIP',
  };
  print(
    '  [$family] $mark ${item.name}${item.reason == null ? '' : ' — ${item.reason}'}',
  );
}

// ------------------------------------------------------------ conformance

/// Each runner of [config] over the corpus: `conformance > <language>`,
/// passed when the runner exits 0.
Future<TestRunResults> runConformance(
  String projectPath,
  ConformanceConfig config, {
  Map<String, String> env = const {},
}) async {
  final corpus = p.normalize(p.absolute(p.join(projectPath, config.corpus)));
  final items = <FamilyItem>[];
  if (!Directory(corpus).existsSync()) {
    for (final name in config.runners.keys) {
      items.add(
        FamilyItem(
          name,
          TestResult.fail,
          reason: 'the corpus ${config.corpus} does not exist',
        ),
      );
    }
    return familyResults('conformance', items);
  }
  for (final e in config.runners.entries) {
    final (skip, outcome) = await _runItem(projectPath, e.key, e.value, env, {
      'corpus': corpus,
    }, 'conformance_${e.key}.log');
    final item =
        skip ??
        (outcome!.ok
            ? FamilyItem(e.key, TestResult.ok)
            : FamilyItem(
                e.key,
                TestResult.fail,
                reason: outcome.describe('the runner'),
              ));
    _report('conformance', item);
    items.add(item);
  }
  return familyResults('conformance', items);
}

/// The parity gate: [file] of the corpus has the one match of [from]
/// replaced by [to], and every runner the parity table names for it (or
/// [runners], when given: a case of a file that more runners read than the
/// table names for it) must fail; the corpus is restored whatever happens. The runners that stayed
/// green (they do not read the file), those skipped (their program is
/// missing: nothing proven), those that went red, or an error.
Future<
  ({List<String> green, List<String> red, List<String> skipped, String? error})
>
parityGate(
  String projectPath,
  ConformanceConfig config, {
  required String file,
  required String from,
  required String to,
  List<String>? runners,
  Map<String, String> env = const {},
}) async {
  final unknown = [
    for (final name in runners ?? const <String>[])
      if (!config.runners.containsKey(name)) name,
  ];
  if (unknown.isNotEmpty) {
    return (
      green: <String>[],
      red: <String>[],
      skipped: <String>[],
      error:
          '${unknown.join(', ')} is no runner of the conformance section '
          '(${config.runners.keys.join(', ')})',
    );
  }
  final corpus = p.normalize(p.absolute(p.join(projectPath, config.corpus)));
  final target = File(p.join(corpus, file));
  if (!target.existsSync()) {
    return (
      green: <String>[],
      red: <String>[],
      skipped: <String>[],
      error: '$file is no file of the corpus',
    );
  }
  final original = target.readAsStringSync();
  final RegExp pattern;
  try {
    pattern = RegExp(from, multiLine: true);
  } on FormatException catch (e) {
    return (
      green: <String>[],
      red: <String>[],
      skipped: <String>[],
      error: '--from: ${e.message}',
    );
  }
  final matches = pattern.allMatches(original).length;
  if (matches != 1) {
    return (
      green: <String>[],
      red: <String>[],
      skipped: <String>[],
      error:
          '--from matches $matches time(s) in $file; it must match exactly '
          'once',
    );
  }
  final names = runners ?? config.runnersFor(file);
  final green = <String>[];
  final red = <String>[];
  final skipped = <String>[];
  target.writeAsStringSync(original.replaceFirst(pattern, to));
  try {
    for (final name in names) {
      final (skip, outcome) = await _runItem(
        projectPath,
        name,
        config.runners[name]!,
        env,
        {'corpus': corpus},
        'parity_$name.log',
      );
      if (skip != null) {
        print('  [parity] SKIP $name — ${skip.reason}');
        skipped.add(name);
        continue;
      }
      if (outcome!.ok) {
        green.add(name);
        print('  [parity] GREEN $name — it does not read $file');
      } else {
        red.add(name);
        print('  [parity] red $name');
      }
    }
  } finally {
    target.writeAsStringSync(original);
  }
  return (green: green, red: red, skipped: skipped, error: null);
}

// ----------------------------------------------------------------- golden

/// Each writer of [config]: `golden > <language>`, passed when it wrote its
/// log and the log equals the reference writer's (or, without one, its
/// committed version).
Future<TestRunResults> runGolden(
  String projectPath,
  GoldenConfig config, {
  Map<String, String> env = const {},
}) async {
  final written = <String, String>{};
  final items = <String, FamilyItem>{};
  for (final e in config.writers.entries) {
    final output = p.normalize(p.absolute(p.join(projectPath, e.value.output)));
    final (skip, outcome) = await _runItem(
      projectPath,
      e.key,
      e.value.run,
      env,
      {'output': output},
      'golden_${e.key}.log',
    );
    if (skip != null) {
      items[e.key] = skip;
    } else if (!outcome!.ok) {
      items[e.key] = FamilyItem(
        e.key,
        TestResult.fail,
        reason: outcome.describe('the writer'),
      );
    } else if (!File(output).existsSync()) {
      items[e.key] = FamilyItem(
        e.key,
        TestResult.fail,
        reason: 'it wrote no ${e.value.output}',
      );
    } else {
      written[e.key] = output;
    }
  }
  final reference = config.reference;
  for (final e in written.entries) {
    final log = File(e.value).readAsStringSync();
    String? expected;
    String against;
    if (reference != null) {
      against = config.writers[reference]!.output;
      final ref = written[reference];
      if (ref == null && e.key != reference) {
        items[e.key] = FamilyItem(
          e.key,
          TestResult.skip,
          reason: 'the reference $reference wrote no log',
        );
        continue;
      }
      expected = ref == null ? log : File(ref).readAsStringSync();
    } else {
      against = 'the committed ${config.writers[e.key]!.output}';
      expected = await _committed(e.value);
      if (expected == null) {
        items[e.key] = FamilyItem(
          e.key,
          TestResult.fail,
          reason: '${config.writers[e.key]!.output} is not committed',
        );
        continue;
      }
    }
    final difference = compareWithPlaceholders(expected, log, const {});
    items[e.key] = difference == null && expected.length == log.length
        ? FamilyItem(e.key, TestResult.ok)
        : FamilyItem(
            e.key,
            TestResult.fail,
            reason:
                'differs from $against: ${difference ?? 'the line ends differ'}',
          );
  }
  final ordered = [for (final name in config.writers.keys) items[name]!];
  for (final i in ordered) {
    _report('golden', i);
  }
  return familyResults('golden', ordered);
}

/// The committed (HEAD) content of [file]; null when it is not committed.
Future<String?> _committed(String file) async {
  final dir = p.dirname(file);
  final name = await Process.run('git', [
    'ls-files',
    '--full-name',
    '--',
    p.basename(file),
  ], workingDirectory: dir);
  final path = '${name.stdout}'.trim();
  if (name.exitCode != 0 || path.isEmpty) return null;
  final shown = await Process.run(
    'git',
    ['show', 'HEAD:$path'],
    workingDirectory: dir,
    stdoutEncoding: const SystemEncoding(),
  );
  return shown.exitCode == 0 ? '${shown.stdout}' : null;
}

// --------------------------------------------------------------- examples

/// Each example of [config]: `example > <name>`, passed when it exits with
/// its expected code and — with `check: output` — prints its expected
/// output (placeholders matched). An example with `files:` is one item per
/// matched file (`example > <name> > <file>`, `{file}` in its command),
/// with `zones:` one per time zone (`... > TZ=<zone>`, `TZ` set); its
/// `timeout:` stops an item that runs longer (a failure).
Future<TestRunResults> runExamples(
  String projectPath,
  ExamplesConfig config, {
  Map<String, String> env = const {},
}) async {
  final items = <FamilyItem>[];
  void add(FamilyItem item) {
    _report('example', item);
    items.add(item);
  }

  for (final e in config.run.entries) {
    final example = e.value;
    final expect = example.expect;
    if (example.check == ExampleCheck.output &&
        !File(p.join(projectPath, expect!)).existsSync()) {
      add(FamilyItem(e.key, TestResult.fail, reason: '$expect does not exist'));
      continue;
    }
    final files = _exampleFiles(projectPath, example.files);
    if (files.isEmpty) {
      add(
        FamilyItem(
          e.key,
          TestResult.fail,
          reason: 'no file matches ${example.files.join(', ')}',
        ),
      );
      continue;
    }
    final zones = example.zones.isEmpty ? <String?>[null] : example.zones;
    for (final file in files) {
      for (final zone in zones) {
        final name = [e.key, ?file, if (zone != null) 'TZ=$zone'].join(' > ');
        add(
          await _runExample(
            projectPath,
            name,
            example,
            config.placeholders,
            env: {...env, 'TZ': ?zone},
            file: file,
          ),
        );
      }
    }
  }
  return familyResults('example', items);
}

/// The files of an example's `files:` globs, relative to the project and
/// sorted; `[null]` without globs (the example runs once); empty when the
/// globs match nothing.
List<String?> _exampleFiles(String projectPath, List<String> globs) {
  if (globs.isEmpty) return const [null];
  final files = <String>{
    for (final pattern in globs)
      for (final f in Glob(
        pattern,
        context: p.posix,
      ).listSync(root: projectPath, followLinks: false))
        if (f is File)
          p.posix.joinAll(p.split(p.relative(f.path, from: projectPath))),
  };
  return files.toList()..sort();
}

/// One run of [example] (for [file], in the zone [env] sets), as the item
/// [name].
Future<FamilyItem> _runExample(
  String projectPath,
  String name,
  ExampleEntry example,
  Map<String, String> placeholders, {
  required Map<String, String> env,
  String? file,
}) async {
  final (skip, outcome) = await _runItem(
    projectPath,
    name,
    example.run,
    env,
    {'file': ?file},
    'example_${name.replaceAll(RegExp(r'[^A-Za-z0-9_.-]+'), '_')}.log',
    timeout: example.timeout,
  );
  if (skip != null) return skip;
  if (outcome!.killed != null || outcome.exitCode != example.exit) {
    return FamilyItem(
      name,
      TestResult.fail,
      reason: outcome.killed == 'timeout'
          ? 'ran longer than ${example.timeout!.inSeconds}s'
          : outcome.killed != null || outcome.exitCode == 127
          ? outcome.describe('the example')
          : 'exited with ${outcome.exitCode}, expected ${example.exit}',
    );
  }
  if (example.check == ExampleCheck.exit) return FamilyItem(name, TestResult.ok);
  final difference = compareWithPlaceholders(
    File(p.join(projectPath, example.expect!)).readAsStringSync(),
    outcome.stdout,
    placeholders,
  );
  return difference == null
      ? FamilyItem(name, TestResult.ok)
      : FamilyItem(
          name,
          TestResult.fail,
          reason: 'output differs from ${example.expect}: $difference',
        );
}
