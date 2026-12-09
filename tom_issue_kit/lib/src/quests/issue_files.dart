/// The issue files of a quest: `issues.<quest>.todo.yaml` (the quest's own
/// issues) and `issues.<product>.<quest>.todo.yaml` (a product's), each with
/// its `-archived` sibling (build_tom `issues_in_quests.md` § 5); their text
/// on disk, and the lock that keeps two issuekit runs from allocating one id.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_todo_model/tom_todo_model.dart';

/// The name of the issue file of [quest] (for [product], else the quest's
/// own), the live one or its archived sibling.
String issueFileName(String quest, {String? product, bool archived = false}) =>
    'issues${archived ? '-archived' : ''}.'
    '${product == null ? '' : '$product.'}$quest.todo.yaml';

/// The text a new issue file starts with.
String newIssueFileText(String quest, {String? product}) =>
    '# yaml-language-server: \$schema=../../schemas/yaml/todo.schema.json\n'
    '# The issues of quest $quest'
    '${product == null ? '' : ', product $product'}, kept by issuekit '
    '(build_tom issues_in_quests.md).\n'
    'quest: $quest\n'
    '\n'
    'todos:\n';

/// One issue file found in a quest folder.
class IssueFile {
  const IssueFile(this.path, this.quest, this.product, this.archived);

  final String path;
  final String quest;

  /// The product, or null for the quest's own issues.
  final String? product;
  final bool archived;
}

/// The issue files in [questFolder] (live and archived), in name order.
List<IssueFile> issueFilesIn(String questFolder) {
  final dir = Directory(questFolder);
  if (!dir.existsSync()) return const [];
  final out = <IssueFile>[];
  for (final f in dir.listSync().whereType<File>()) {
    final name = TomTodoFileName.parse(p.basename(f.path));
    if (name == null ||
        name.family != TomTodoFileFamily.issues ||
        name.quest == null ||
        name.sibling == TomTodoFileSibling.deleted) {
      continue;
    }
    out.add(
      IssueFile(
        f.path,
        name.quest!,
        name.product,
        name.sibling == TomTodoFileSibling.archived,
      ),
    );
  }
  out.sort((a, b) => a.path.compareTo(b.path));
  return out;
}

/// A todo file's text on disk. Reading a missing file answers [seed]; a write
/// goes to a temporary file that is renamed over the file, so no reader sees
/// half a file.
class DiskTodoFileText implements TomTodoFileText {
  DiskTodoFileText(this.path, {this.seed = ''});

  final String path;

  /// The text of the file before it exists.
  final String seed;

  @override
  Future<String> read() async {
    final f = File(path);
    return f.existsSync() ? f.readAsStringSync() : seed;
  }

  @override
  Future<void> write(String text) async {
    final f = File(path);
    f.parent.createSync(recursive: true);
    final tmp = File('$path.tmp-$pid-${DateTime.now().microsecondsSinceEpoch}');
    tmp.writeAsStringSync(text, flush: true);
    tmp.renameSync(path);
  }
}

/// The lock a quest's issue writes take: `<quest folder>/.issues.lock`,
/// created exclusively, holding the pid, host and time. A lock older than
/// [staleAfter] is a crashed writer's and is taken over; a fresh one is
/// waited for up to [maxWait].
class IssueLock {
  IssueLock(
    this.questFolder, {
    this.staleAfter = const Duration(seconds: 5),
    this.maxWait = const Duration(seconds: 11),
  });

  final String questFolder;
  final Duration staleAfter;
  final Duration maxWait;

  String get path => p.join(questFolder, '.issues.lock');

  /// Runs [body] holding the lock.
  Future<T> run<T>(Future<T> Function() body) async {
    final file = File(path);
    final token = '$pid-${DateTime.now().microsecondsSinceEpoch}';
    final deadline = DateTime.now().add(maxWait);
    while (true) {
      try {
        file.createSync(exclusive: true);
        file.writeAsStringSync(
          jsonEncode({
            'pid': pid,
            'host': Platform.localHostname,
            'at': DateTime.now().toUtc().toIso8601String(),
            'token': token,
          }),
        );
        break;
      } on FileSystemException {
        if (_isStale(file)) {
          try {
            file.deleteSync();
          } on FileSystemException {
            // Another writer took it over first.
          }
          continue;
        }
        if (DateTime.now().isAfter(deadline)) {
          throw StateError(
            'The issue lock $path is held by another writer; try again',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    try {
      return await body();
    } finally {
      try {
        if (file.readAsStringSync().contains(token)) file.deleteSync();
      } on FileSystemException {
        // Gone already.
      }
    }
  }

  bool _isStale(File file) {
    try {
      return DateTime.now().difference(file.lastModifiedSync()) > staleAfter;
    } on FileSystemException {
      return false;
    }
  }
}
