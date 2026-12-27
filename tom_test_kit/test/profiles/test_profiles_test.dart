/// Test profiles (`test-profiles:` of buildkit.yaml,
/// `testkit :test --profile <name>`): the profile's environment, time
/// zones, PATH, tokens, `when:` callback, `all-skipped:`, a host without
/// Docker as a named skip,
/// and — where this host has Docker — services from an image and a Compose
/// file, waited for and removed.
///
/// Test IDs: TK-TPF-1..10.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show ComposeService, ImageService, ServiceReadiness, TestProfile;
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
