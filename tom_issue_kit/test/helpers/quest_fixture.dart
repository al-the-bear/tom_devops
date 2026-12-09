/// A temporary workspace with an `_ai` folder for the commands on issues
/// kept in the quests: the quests `alpha` (key `ALP`, product `parser`) and
/// `beta` (key `BET`), and the retired quest `gone` (key `GON`).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_issue_kit/src/quests/quest_issue_service.dart';

class QuestFixture {
  QuestFixture() : root = Directory.systemTemp.createTempSync('ik_quests_') {
    write('buildkit_master.yaml', '');
    write('_ai/quests/alpha/quest.yaml', '''
type: folder
key: ALP
products:
  - id: parser
    name: The parser
''');
    write('_ai/quests/beta/quest.yaml', 'type: folder\nkey: BET\n');
    write(
      '_ai/quest_repos/gone.quest.yaml',
      'type: folder\nkey: GON\nretired: 2026-11-30\n',
    );
  }

  /// The workspace root.
  final Directory root;

  /// The fixed time new issues are created at; advance it between creations
  /// to get distinct ids.
  DateTime now = DateTime.utc(2026, 12, 9, 14, 37, 20);

  String get ai => p.join(root.path, '_ai');

  /// A service on the fixture that reads [now].
  QuestIssueService service() =>
      QuestIssueService(aiRoot: ai, clock: () => now);

  void write(String rel, String text) => File(p.join(root.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  String read(String rel) => File(p.join(root.path, rel)).readAsStringSync();

  void dispose() => root.deleteSync(recursive: true);
}
