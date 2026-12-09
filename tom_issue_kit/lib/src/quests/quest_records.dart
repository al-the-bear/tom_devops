/// The quests of a workspace as issuekit needs them: each quest's key and
/// products (`_ai/quests/<quest>/quest.yaml`), and the keys retired quests
/// reserve (`_ai/quest_repos/<quest>.quest.yaml` with `retired`), build_tom
/// `issues_in_quests.md` § 4.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// One quest's record.
class QuestRecord {
  const QuestRecord({
    required this.id,
    this.key,
    this.products = const [],
    this.productProjects = const {},
    this.intakeAdd = const [],
    this.intakeExclude = const [],
    this.repositories = const [],
    this.folder,
    this.retired,
  });

  /// The quest id (its folder name).
  final String id;

  /// Its issue key (`key:`), or null when the record has none.
  final String? key;

  /// The ids of its products.
  final List<String> products;

  /// Each product's buildkit project ids (`products[].projects`).
  final Map<String, List<String>> productProjects;

  /// `issue_intake.add`: repositories (`<owner>/<repo>`) whose reports it
  /// takes in besides its products' repositories.
  final List<String> intakeAdd;

  /// `issue_intake.exclude`: repositories it does not take in.
  final List<String> intakeExclude;

  /// The repositories it works on (`repositories:`), as `repos.yaml` names
  /// them (an entry's `path`, `.` for the root).
  final List<String> repositories;

  /// Its folder `_ai/quests/<quest>`; null for a retired quest.
  final String? folder;

  /// When it was retired (`retired:` of its descriptor), or null.
  final String? retired;

  bool get isRetired => retired != null;
}

/// A quest that is not there, or a product it does not have.
class QuestRecordException implements Exception {
  QuestRecordException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The quests of one `_ai` folder.
class QuestRecords {
  QuestRecords._(this.aiRoot, this.quests, this.retired);

  /// The `_ai` folder.
  final String aiRoot;

  /// The quests present, by id.
  final Map<String, QuestRecord> quests;

  /// The retired quests that reserve their key, by id.
  final Map<String, QuestRecord> retired;

  /// Reads every `_ai/quests/<quest>/quest.yaml` and the retired descriptors
  /// in `_ai/quest_repos/`.
  static QuestRecords load(String aiRoot) {
    final quests = <String, QuestRecord>{};
    final questsDir = Directory(p.join(aiRoot, 'quests'));
    if (questsDir.existsSync()) {
      for (final dir in questsDir.listSync().whereType<Directory>()) {
        final record = File(p.join(dir.path, 'quest.yaml'));
        if (!record.existsSync()) continue;
        final id = p.basename(dir.path);
        final doc = _read(record);
        final products = [
          for (final prod in (doc['products'] as List? ?? const []))
            if (prod is Map && prod['id'] != null) prod,
        ];
        final intake = doc['issue_intake'];
        List<String> slugs(String key) => [
          if (intake is Map)
            for (final r in (intake[key] as List? ?? const [])) '$r',
        ];
        quests[id] = QuestRecord(
          id: id,
          key: doc['key']?.toString(),
          products: [for (final prod in products) '${prod['id']}'],
          productProjects: {
            for (final prod in products)
              '${prod['id']}': [
                for (final x in (prod['projects'] as List? ?? const [])) '$x',
              ],
          },
          intakeAdd: slugs('add'),
          intakeExclude: slugs('exclude'),
          repositories: [
            for (final r in (doc['repositories'] as List? ?? const [])) '$r',
          ],
          folder: dir.path,
        );
      }
    }
    final retired = <String, QuestRecord>{};
    final descriptors = Directory(p.join(aiRoot, 'quest_repos'));
    if (descriptors.existsSync()) {
      for (final file in descriptors.listSync().whereType<File>()) {
        final name = p.basename(file.path);
        if (!name.endsWith('.quest.yaml')) continue;
        final id = name.substring(0, name.length - '.quest.yaml'.length);
        final doc = _read(file);
        if (doc['retired'] == null || quests.containsKey(id)) continue;
        retired[id] = QuestRecord(
          id: id,
          key: doc['key']?.toString(),
          retired: '${doc['retired']}',
        );
      }
    }
    return QuestRecords._(aiRoot, quests, retired);
  }

  static Map<dynamic, dynamic> _read(File file) {
    try {
      final doc = loadYaml(file.readAsStringSync());
      return doc is Map ? doc : const {};
    } on YamlException {
      return const {};
    }
  }

  /// The `_ai` folder of the workspace at [workspaceRoot]: `<root>/_ai`, or
  /// the nearest `_ai` with a `quests` folder above it; null when none.
  static String? findAiRoot(String workspaceRoot) {
    var dir = p.normalize(p.absolute(workspaceRoot));
    while (true) {
      final ai = p.join(dir, '_ai');
      if (Directory(p.join(ai, 'quests')).existsSync()) return ai;
      final parent = p.dirname(dir);
      if (parent == dir) return null;
      dir = parent;
    }
  }

  /// The quest whose key is [key], present or retired; null when none.
  QuestRecord? byKey(String key) {
    for (final q in quests.values) {
      if (q.key == key) return q;
    }
    for (final q in retired.values) {
      if (q.key == key) return q;
    }
    return null;
  }

  /// The present quest [id]; throws [QuestRecordException] when it is not
  /// there or has no key.
  QuestRecord quest(String id) {
    final q = quests[id];
    if (q == null) {
      throw QuestRecordException(
        retired.containsKey(id)
            ? 'Quest "$id" is retired'
            : 'No quest "$id" in $aiRoot/quests',
      );
    }
    if (q.key == null) {
      throw QuestRecordException(
        'Quest "$id" has no key in its quest.yaml (key: <2-6 letters>)',
      );
    }
    return q;
  }

  /// Every key with the quests holding it, present and retired.
  Map<String, List<String>> get keys {
    final out = <String, List<String>>{};
    for (final q in [...quests.values, ...retired.values]) {
      if (q.key != null) (out[q.key!] ??= []).add(q.id);
    }
    return out;
  }
}
