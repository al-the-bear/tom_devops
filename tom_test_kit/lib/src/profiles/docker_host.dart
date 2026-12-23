/// The Docker of this host for test profiles: the `docker` command found on
/// the PATH or where Docker Desktop and Homebrew install it (a program
/// started from a desktop launcher inherits a PATH without
/// `/usr/local/bin`), and whether its daemon answers.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// Where `docker` is looked for when it is not on the PATH.
List<String> dockerUsualPlaces({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final home = env['HOME'] ?? env['USERPROFILE'] ?? '';
  return [
    '/usr/local/bin/docker',
    '/opt/homebrew/bin/docker',
    if (home.isNotEmpty) p.join(home, '.docker', 'bin', 'docker'),
    '/Applications/Docker.app/Contents/Resources/bin/docker',
    r'C:\Program Files\Docker\Docker\resources\bin\docker.exe',
  ];
}

/// The `docker` command of this host and its daemon's state.
class DockerHost {
  DockerHost._(this.command, this.unavailable);

  /// The `docker` executable; null when none was found.
  final String? command;

  /// Why profiles with services cannot run here (no CLI, the daemon does
  /// not answer); null when they can.
  final String? unavailable;

  static DockerHost? _probed;

  /// This host's Docker, probed once per process.
  static Future<DockerHost> probe() async => _probed ??= await find();

  /// Finds `docker` on [environment]'s PATH, else in [places], and asks its
  /// daemon for its version.
  static Future<DockerHost> find({
    Map<String, String>? environment,
    List<String>? places,
  }) async {
    final env = environment ?? Platform.environment;
    final command =
        _onPath(env) ??
        _firstExisting(places ?? dockerUsualPlaces(environment: env));
    if (command == null) {
      return DockerHost._(
        null,
        'docker CLI not found (not on PATH; tried '
        '${(places ?? dockerUsualPlaces(environment: env)).join(', ')})',
      );
    }
    try {
      final info = await Process.run(command, [
        'info',
        '--format',
        '{{.ServerVersion}}',
      ]);
      if (info.exitCode != 0) {
        final error = '${info.stderr}'
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .take(2)
            .join(' ');
        return DockerHost._(
          command,
          'the docker daemon does not answer (docker info: $error)',
        );
      }
    } on ProcessException catch (e) {
      return DockerHost._(command, 'docker cannot start: ${e.message}');
    }
    return DockerHost._(command, null);
  }

  static String? _onPath(Map<String, String> env) {
    final path = env['PATH'] ?? '';
    final names = Platform.isWindows ? ['docker.exe'] : ['docker'];
    for (final dir in path.split(Platform.isWindows ? ';' : ':')) {
      if (dir.isEmpty) continue;
      for (final name in names) {
        final candidate = p.join(dir, name);
        if (File(candidate).existsSync()) return candidate;
      }
    }
    return null;
  }

  static String? _firstExisting(List<String> places) {
    for (final place in places) {
      if (File(place).existsSync()) return place;
    }
    return null;
  }
}
