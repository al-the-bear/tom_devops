/// Test profiles (`test-profiles:` of buildkit.yaml,
/// `testkit :test --profile <name>`): the profile's environment, time
/// zones, PATH, tokens, `when:` callback, `all-skipped:`, a host without
/// Docker as a named skip,
/// and — where this host has Docker — services from an image and a Compose
/// file, waited for and removed; process services (in the background,
/// waited for by http, port and output, stopped after; run to completion
/// before the next), `write:` files and `tests-in:`.
///
/// Test IDs: TK-TPF-1..15.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show
        ComposeService,
        ImageService,
        ProcessService,
        ServiceReadiness,
        TestProfile;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_test_kit/src/v2/testkit_executors.dart';
import 'package:tom_test_kit/src/v2/testkit_tool.dart';
import 'package:tom_test_kit/tom_test_kit.dart';

/// testkit's line protocol: `tk <name> <result>`.
const _tk =
    r'''tk() { printf '{"test":"%s","result":"%s"}\n' "$1" "$2" >> "$TESTKIT_REPORT"; }''';

CliArgs _parse(List<String> argv) =>
    CliArgParser(toolDefinition: testkitTool).parse(argv);

void main() {
  late Directory project;

  setUp(() {
    project = Directory(
      Directory.systemTemp.createTempSync('tk_tpf_').resolveSymbolicLinksSync(),
    );
    TestRunRecording.reset();
    RunRecorder.takeContributed();
  });
  tearDown(() => project.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(project.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  CommandContext context() {
    final folder = FsFolder(path: project.path);
    return CommandContext(
      fsFolder: folder,
      natures: [
        CFolder(
          folder,
          buildSystem: NativeBuildSystem.make,
          projectFile: 'Makefile',
        ),
      ],
      executionRoot: project.path,
    );
  }

  Future<ItemResult> test_(List<String> argv) =>
      TestExecutor().execute(context(), _parse([':test', ...argv]));

  String tracking() {
    final file = Directory(p.join(project.path, 'testlog'))
        .listSync()
        .whereType<File>()
        .singleWhere((f) => p.basename(f.path).startsWith('baseline_'));
    return file.readAsStringSync();
  }

  test('TK-TPF-1: a profile\'s env reaches the tests; zones: runs them once '
      'per time zone, each test recorded per zone; the column says the '
      'profile [2026-12-22]', () async {
    write('run_tests.sh', '''
$_tk
if [ "\$GREETING" = hi ]; then tk greeting ok; else tk greeting fail; fi
tk "clock" ok
''');
    write('buildkit.yaml', '''
test: sh run_tests.sh
test-profiles:
  matrix:
    env: {GREETING: hi}
    zones: [UTC, Asia/Tokyo]
''');
    final result = await test_(['--profile', 'matrix', '--baseline']);
    expect(result.success, isTrue, reason: result.error);
    final csv = tracking();
    expect(csv, contains('profile matrix'));
    for (final zone in ['UTC', 'Asia/Tokyo']) {
      expect(csv, contains('$zone > greeting'));
      expect(csv, contains('$zone > clock'));
    }
    expect(csv, isNot(contains(',fail')));
  });

  test('TK-TPF-2: TZ is set per zone [2026-12-22]', () async {
    write('run_tests.sh', '''
$_tk
case "\$TZ" in UTC|Asia/Tokyo) tk "tz-\$TZ" ok ;; *) tk "tz-none" fail ;; esac
''');
    write('buildkit.yaml', '''
test: sh run_tests.sh
test-profiles:
  zones: {zones: [UTC, Asia/Tokyo]}
''');
    final result = await test_(['--profile', 'zones', '--baseline']);
    expect(result.success, isTrue, reason: result.error);
    final csv = tracking();
    expect(csv, contains('UTC > tz-UTC'));
    expect(csv, contains('Asia/Tokyo > tz-Asia/Tokyo'));
  });

  test('TK-TPF-3: path: exclude makes executables unreachable, prepend '
      'puts folders first [2026-12-22]', () async {
    write('bin/mytool', '#!/bin/sh\necho mine\n');
    Process.runSync('chmod', ['+x', p.join(project.path, 'bin/mytool')]);
    write('run_tests.sh', '''
$_tk
if command -v git >/dev/null 2>&1; then tk no-git fail; else tk no-git ok; fi
if [ "\$(mytool)" = mine ]; then tk mytool ok; else tk mytool fail; fi
if command -v ls >/dev/null 2>&1; then tk ls ok; else tk ls fail; fi
''');
    write('buildkit.yaml', '''
test: sh run_tests.sh
test-profiles:
  nogit: {path: {prepend: [bin], exclude: ["git*"]}}
''');
    final result = await test_(['--profile', 'nogit', '--baseline']);
    expect(result.success, isTrue, reason: result.error);
    final csv = tracking();
    for (final name in ['no-git', 'mytool', 'ls']) {
      expect(csv, contains('$name,'));
    }
    expect(csv, isNot(contains('/X')));
  });

  test('TK-TPF-4: a missing token and a false when: skip the profile by '
      'name, recorded as cannot-run, counted apart from pass and fail; '
      'nothing runs [2026-12-22]', () async {
    write('run_tests.sh', '$_tk\ntk ran ok\n');
    write('buildkit.yaml', '''
test: sh run_tests.sh
test-profiles:
  live: {needs-token: [TK_TPF_NO_SUCH_TOKEN]}
  never: {when: "env['TK_TPF_NO_SUCH_VARIABLE'] != null"}
  always: {when: "exists('run_tests.sh') && succeeds('true')"}
''');
    final live = await test_(['--profile', 'live']);
    expect(live.success, isTrue);
    expect(
      live.message,
      contains(
        'profile live skipped: needs the token '
        'TK_TPF_NO_SUCH_TOKEN (not set)',
      ),
    );
    final never = await test_(['--profile', 'never']);
    expect(never.success, isTrue);
    expect(never.message, contains('profile never skipped: when:'));
    expect(Directory(p.join(project.path, 'testlog')).existsSync(), isFalse);
    final record = RunRecorder.takeContributed()!;
    expect(record.items.map((i) => (i.id, i.status, i.subStatus)), [
      ('profile:live', ResultStatus.skip, ResultSubStatus.cannotRun),
      ('profile:never', ResultStatus.skip, ResultSubStatus.cannotRun),
    ]);
    expect(record.exitCode, 0);
    final always = await test_(['--profile', 'always', '--baseline']);
    expect(always.success, isTrue, reason: always.error);
    expect(tracking(), contains('ran,'));
  });

  test('TK-TPF-5: a host without Docker skips a profile with services, '
      'naming why [2026-12-22]', () async {
    final noDocker = await DockerHost.find(
      environment: const {'PATH': ''},
      places: const [],
    );
    expect(noDocker.command, isNull);
    expect(noDocker.unavailable, startsWith('docker CLI not found'));
    final run = ProfileRun(
      profile: const TestProfile(
        name: 'svc',
        services: [ImageService(image: 'nats:2.10-alpine')],
      ),
      projectPath: project.path,
      projectKey: 'p',
      docker: () async => noDocker,
    );
    final skip = await run.skip();
    expect('$skip', startsWith('profile svc skipped: docker CLI not found'));
    final noServices = ProfileRun(
      profile: const TestProfile(name: 'plain'),
      projectPath: project.path,
      projectKey: 'p',
      docker: () async => noDocker,
    );
    expect(await noServices.skip(), isNull);
  });

  test('TK-TPF-6: all-skipped: fail turns a run in which every test skipped '
      'into a failure; without it the run passes [2026-12-22]', () async {
    write('run_tests.sh', '$_tk\ntk a skip\ntk b skip\n');
    write('buildkit.yaml', '''
test: sh run_tests.sh
test-profiles:
  strict: {all-skipped: fail}
  lenient: {}
''');
    final lenient = await test_(['--profile', 'lenient', '--baseline']);
    expect(lenient.success, isTrue, reason: lenient.error);
    final strict = await test_(['--profile', 'strict']);
    expect(strict.success, isFalse);
    expect(tracking(), contains(allSkippedTest));
  });

  test('TK-TPF-7: an unknown profile runs nothing and names the project\'s '
      'profiles; a section that breaks its rules fails; the dry run names '
      'the profile [2026-12-22]', () async {
    write('run_tests.sh', '$_tk\ntk a ok\n');
    write('buildkit.yaml', '''
test: sh run_tests.sh
test-profiles:
  one: {}
  two: {}
''');
    final unknown = await test_(['--profile', 'three']);
    expect(unknown.success, isTrue);
    expect(unknown.message, 'no test profile three (its profiles: one, two)');
    final dry = await test_(['--profile', 'one', '--dry-run']);
    expect(dry.message, contains('--profile one'));
    write('buildkit.yaml', '''
test: sh run_tests.sh
test-profiles:
  bad: {colour: red}
''');
    final bad = await test_(['--profile', 'bad']);
    expect(bad.success, isFalse);
    expect(bad.error, contains('test-profiles.bad: unknown key `colour`'));
  });

  test('TK-TPF-8: http readiness is a 2xx answer; another status and no '
      'server are not ready [2026-12-22]', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      r.response.statusCode = r.uri.path == '/ok' ? 200 : 503;
      r.response.close();
    });
    try {
      expect(await httpAnswers('http://127.0.0.1:${server.port}/ok'), isTrue);
      expect(await httpAnswers('http://127.0.0.1:${server.port}/no'), isFalse);
    } finally {
      await server.close(force: true);
    }
    expect(await httpAnswers('http://127.0.0.1:1/'), isFalse);
  });

  final docker = DockerHost.find();
  test('TK-TPF-9: services from an image and from a Compose file start, '
      'become ready, and are removed; a container an earlier run left is '
      'removed by the next run [2026-12-22]', () async {
    final host = await docker;
    final services = ProfileServices(
      docker: host.command!,
      projectPath: project.path,
      projectKey: 'tktpf',
      profile: 'svc',
    );
    final left = ProfileServices(
      docker: host.command!,
      projectPath: project.path,
      projectKey: 'tktpf',
      profile: 'svc',
      runId: 'crashed',
    );
    write('compose.yaml', '''
services:
  web:
    image: nats:2.10-alpine
    command: ["-m", "8222"]
    ports: ["127.0.0.1:18299:8222"]
''');
    const image = ImageService(
      image: 'nats:2.10-alpine',
      args: ['-m', '8222'],
      ports: {'8222': 18298},
      ready: ServiceReadiness(
        http: 'http://127.0.0.1:18298/healthz',
        timeout: Duration(seconds: 60),
      ),
    );
    const compose = ComposeService(
      file: 'compose.yaml',
      ready: ServiceReadiness(
        eval: "succeeds('curl', ['-sf', 'http://127.0.0.1:18299/healthz'])",
        timeout: Duration(seconds: 60),
      ),
    );
    Future<List<String>> named() async =>
        '${(await Process.run(host.command!, ['ps', '-a', '--filter', 'label=$profileLabel=tktpf.svc', '--format', '{{.Names}}'])).stdout}'
            .split('\n')
            .where((l) => l.isNotEmpty)
            .toList();
    try {
      // A run that crashed: its container stays.
      await left.start([image], environment: const {});
      expect(await named(), hasLength(1));
      await services.removeLeftovers([image, compose]);
      expect(await named(), isEmpty);
      await services.start([image, compose], environment: const {});
      expect(await httpAnswers('http://127.0.0.1:18298/healthz'), isTrue);
      expect(await httpAnswers('http://127.0.0.1:18299/healthz'), isTrue);
      expect(services.started, hasLength(2));
      expect(services.removeCommands().first, startsWith('docker rm -fv'));
    } finally {
      await services.stop();
      await left.stop();
    }
    expect(await named(), isEmpty);
    expect(await httpAnswers('http://127.0.0.1:18299/healthz'), isFalse);
  }, skip: _dockerSkip());

  test('TK-TPF-10: files: gives dart test / flutter test the listed files '
      '(globs expanded, sorted) and concurrency: its --concurrency; a glob '
      'matching no file fails the run [2026-12-27]', () async {
    write('test/a_test.dart', '');
    write('test/b_x_test.dart', '');
    write('test/b_y_test.dart', '');
    write('test/other_test.dart', '');
    final capture = _CapturingRunner();
    final results = await ProfileRun(
      profile: const TestProfile(
        name: 'guards',
        files: ['test/b_*_test.dart', 'test/a_test.dart'],
        concurrency: 1,
        tags: ['g'],
      ),
      projectPath: project.path,
      projectKey: 'p',
    ).run(capture, testArgs: const ['--x']);
    expect(results, isNotNull);
    expect(capture.args, [
      '--x',
      '--tags',
      'g',
      '--concurrency=1',
      'test/a_test.dart',
      'test/b_x_test.dart',
      'test/b_y_test.dart',
    ]);
    final missing = await ProfileRun(
      profile: const TestProfile(
        name: 'guards',
        files: ['test/a_test.dart', 'test/gone_test.dart'],
      ),
      projectPath: project.path,
      projectKey: 'p',
    ).run(_CapturingRunner());
    expect(missing, isNull);
  });

  /// A free port on 127.0.0.1 (bound, then let go).
  Future<int> freePort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  /// A Dart HTTP server on `$PORT` answering 200, printing `listening` once
  /// bound.
  const server = '''
import 'dart:io';

Future<void> main() async {
  final port = int.parse(Platform.environment['PORT']!);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  print('listening on \$port');
  await for (final request in server) {
    request.response
      ..write('served')
      ..close();
  }
}
''';

  test('TK-TPF-11: a process service runs in the background, waited for by '
      'http, port and its output; a process with background: false runs to '
      'completion after it, before the tests; both are gone after the run '
      '[2027-01-02]', () async {
    final port = await freePort();
    write('srv/server.dart', server);
    write('run_tests.sh', '''
$_tk
if [ "\$(cat migrated.txt)" = served ]; then tk migrated ok; else tk migrated fail; fi
if curl -sf http://127.0.0.1:$port/ >/dev/null; then tk up ok; else tk up fail; fi
''');
    write('buildkit.yaml', '''
test: sh run_tests.sh
test-profiles:
  app:
    env: {PORT: "$port"}
    services:
      - process: dart server.dart
        name: server
        cwd: srv
        ready: {http: "http://127.0.0.1:$port/", port: $port, log: "^listening on", timeout: 60s}
      - process: [sh, -c, "curl -sf http://127.0.0.1:$port/ > migrated.txt"]
        background: false
    all-skipped: fail
''');
    final result = await test_(['--profile', 'app', '--baseline']);
    expect(result.success, isTrue, reason: result.error);
    final csv = tracking();
    expect(csv, contains('migrated,'));
    expect(csv, isNot(contains('/X')));
    expect(await portAccepts(port), isFalse);
  });

  test('TK-TPF-12: a process that exits before it is ready, or a run to '
      'completion that exits non-zero, fails with its last output; the '
      'services after it do not start [2027-01-02]', () async {
    final services = ProfileServices(
      docker: null,
      projectPath: project.path,
      projectKey: 'p',
      profile: 'x',
    );
    await expectLater(
      services.start(const [
        ProcessService(
          command: ['sh', '-c', 'echo migrating; exit 3'],
          name: 'migrate',
          background: false,
        ),
        ProcessService(command: ['sh', '-c', 'touch started.txt']),
      ], environment: const {}),
      throwsA(
        isA<ServiceException>()
            .having((e) => '$e', 'text', contains('migrate: exited with 3'))
            .having((e) => '$e', 'logs', contains('migrating')),
      ),
    );
    expect(File(p.join(project.path, 'started.txt')).existsSync(), isFalse);

    await expectLater(
      services.start(const [
        ProcessService(
          command: ['sh', '-c', 'echo broken; exit 1'],
          name: 'server',
          ready: ServiceReadiness(log: 'never'),
        ),
      ], environment: const {}),
      throwsA(
        isA<ServiceException>().having(
          (e) => '$e',
          'text',
          allOf(contains('exited with 1 before it was ready'), contains('broken')),
        ),
      ),
    );
    await services.stop();
  });

  test('TK-TPF-13: write: files exist for the run and are removed after it; '
      'an existing file fails the run and is left as it was; processes alone '
      'need no Docker [2027-01-02]', () async {
    write('run_tests.sh', '''
$_tk
if [ "\$(cat .env)" = "APP_ENV=dev" ]; then tk env ok; else tk env fail; fi
''');
    write('buildkit.yaml', '''
test: sh run_tests.sh
test-profiles:
  envfile:
    write: {.env: "APP_ENV=dev"}
''');
    final result = await test_(['--profile', 'envfile', '--baseline']);
    expect(result.success, isTrue, reason: result.error);
    expect(tracking(), contains('env,'));
    expect(tracking(), isNot(contains('/X')));
    expect(File(p.join(project.path, '.env')).existsSync(), isFalse);

    write('.env', 'mine');
    final refused = await test_(['--profile', 'envfile']);
    expect(refused.success, isFalse);
    expect(File(p.join(project.path, '.env')).readAsStringSync(), 'mine');

    final noDocker = await DockerHost.find(
      environment: const {'PATH': ''},
      places: const [],
    );
    final processes = ProfileRun(
      profile: const TestProfile(
        name: 'proc',
        services: [ProcessService(command: ['true'])],
      ),
      projectPath: project.path,
      projectKey: 'p',
      docker: () async => noDocker,
    );
    expect(await processes.skip(), isNull);
  });

  test('TK-TPF-14: tests-in: runs the tests of another folder, files: '
      'expanded there; a missing folder fails the run [2027-01-02]', () async {
    final other = Directory(p.join(project.path, 'other'))..createSync();
    File(p.join(other.path, 'test/c_test.dart'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('');
    final capture = _CapturingRunner();
    final results = await ProfileRun(
      profile: const TestProfile(
        name: 'cross',
        testsIn: 'other',
        files: ['test/*_test.dart'],
      ),
      projectPath: project.path,
      projectKey: 'p',
    ).run(capture);
    expect(results, isNotNull);
    expect(capture.projectPath, other.path);
    expect(capture.args, ['test/c_test.dart']);
    final missing = await ProfileRun(
      profile: const TestProfile(name: 'cross', testsIn: 'nowhere'),
      projectPath: project.path,
      projectKey: 'p',
    ).run(_CapturingRunner());
    expect(missing, isNull);
  });

  test('TK-TPF-15: all-skipped: fail fails each test file whose every test '
      'skipped while others ran; a whole run skipped is one failure '
      '[2027-01-02]', () {
    TestRunResults results(Map<String, (String, TestResult)> tests) {
      final run = TestRun(timestamp: DateTime(2027));
      final entries = <TestEntry>[];
      for (final t in tests.entries) {
        entries.add(TestDescriptionParser.parse(t.key, suite: t.value.$1));
        run.setResult(t.key, t.value.$2);
      }
      int count(TestResult r) =>
          tests.values.where((v) => v.$2 == r).length;
      return TestRunResults(
        entries: entries,
        run: run,
        totalTests: tests.length,
        passedTests: count(TestResult.ok),
        failedTests: count(TestResult.fail),
        skippedTests: count(TestResult.skip),
      );
    }

    final mixed = failWhenAllSkipped(
      results({
        'live a': ('test/live_test.dart', TestResult.skip),
        'live b': ('test/live_test.dart', TestResult.skip),
        'unit': ('test/unit_test.dart', TestResult.ok),
        'half skip': ('test/half_test.dart', TestResult.skip),
        'half ok': ('test/half_test.dart', TestResult.ok),
      }),
    );
    expect(mixed.failedTests, 1);
    expect(
      mixed.run.results[allSkippedInSuite('test/live_test.dart')],
      TestResult.fail,
    );
    final all = failWhenAllSkipped(
      results({
        'a': ('test/a_test.dart', TestResult.skip),
        'b': ('test/b_test.dart', TestResult.skip),
      }),
    );
    expect(all.failedTests, 1);
    expect(all.run.results[allSkippedTest], TestResult.fail);
    final fine = results({'a': ('test/a_test.dart', TestResult.ok)});
    expect(failWhenAllSkipped(fine).failedTests, 0);
  });
}

/// The named skip of TK-TPF-9 on a host without Docker.
String? _dockerSkip() {
  final places = [
    ...?Platform.environment['PATH']
        ?.split(':')
        .map((d) => p.join(d, 'docker')),
    ...dockerUsualPlaces(),
  ];
  final docker = places.firstWhere(
    (x) => File(x).existsSync(),
    orElse: () => '',
  );
  if (docker.isEmpty) return 'no docker CLI on this host';
  final info = Process.runSync(docker, [
    'info',
    '--format',
    '{{.ServerVersion}}',
  ]);
  return info.exitCode == 0 ? null : 'the docker daemon does not answer';
}

/// A `dart test` runner that records the arguments it is given and reports
/// no test.
class _CapturingRunner extends DartRunner {
  _CapturingRunner();

  List<String>? args;
  String? projectPath;

  @override
  Future<TestRunResults?> run({
    required String projectPath,
    List<String> testArgs = const [],
    bool verbose = false,
    String? pubCachePath,
    String? coveragePath,
    Map<String, String> environment = const {},
  }) async {
    args = testArgs;
    this.projectPath = projectPath;
    return TestRunResults(
      entries: const [],
      run: TestRun(timestamp: DateTime(2026, 12, 27)),
      totalTests: 0,
      passedTests: 0,
      failedTests: 0,
      skippedTests: 0,
    );
  }
}
