/// Issues kept in the quests (build_tom `issues_in_quests.md` § 2–5): the id
/// alphabets and allocation, the issue flow, the issue files and archive,
/// moving, renaming and the checks, on a fixture `_ai` with two quests, a
/// product and a retired quest.
///
/// Test IDs: IK-QI-1..17.
@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_issue_kit/src/quests/issue_files.dart';
import 'package:tom_issue_kit/src/quests/issue_flow.dart';
import 'package:tom_issue_kit/src/quests/issue_ids.dart';
import 'package:tom_issue_kit/src/quests/quest_issue_service.dart';
import 'package:tom_issue_kit/src/quests/quest_records.dart';
import 'package:tom_todo_model/tom_todo_model.dart';

void main() {
  late Directory ws;
  late String ai;
  late DateTime now;
  late QuestIssueService service;

  void write(String rel, String text) => File(p.join(ai, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  String read(String rel) => File(p.join(ai, rel)).readAsStringSync();

  setUp(() {
    ws = Directory.systemTemp.createTempSync('ik_qi_');
    ai = p.join(ws.path, '_ai');
    write('quests/alpha/quest.yaml', '''
type: folder
key: ALP
products:
  - id: parser
    name: The parser
''');
    write('quests/beta/quest.yaml', 'type: folder\nkey: BET\n');
    write(
      'quest_repos/gone.quest.yaml',
      'type: folder\nkey: GON\nretired: 2026-11-30\n',
    );
    now = DateTime.utc(2026, 12, 9, 14, 37, 20);
    service = QuestIssueService(aiRoot: ai, clock: () => now);
  });
  tearDown(() => ws.deleteSync(recursive: true));

  group('ids', () {
    test('IK-QI-1: each position of the date code and its alphabet '
        '[2026-12-09]', () {
      expect(issueDateCode(DateTime.utc(2026, 1, 1)), 'aaaaAA');
      expect(issueDateCode(DateTime.utc(2027, 12, 26, 23, 59, 59)), 'blzxœœ');
      expect(issueDateCode(DateTime.utc(2026, 12, 6, 10, 42, 29)), 'alfkqd');
      for (final (day, letter) in [
        (27, 'ß'),
        (28, 'ä'),
        (29, 'ñ'),
        (30, 'ö'),
        (31, 'ü'),
      ]) {
        expect(issueDateCode(DateTime.utc(2026, 1, day))[2], letter);
      }
      for (final (v, c) in [
        (0, 'A'),
        (25, 'Z'),
        (26, 'a'),
        (52, 'Ä'),
        (58, 'Œ'),
      ]) {
        expect(issueDateCode(DateTime.utc(2026, 1, 1, 0, v, 0))[4], c);
        expect(issueDateCode(DateTime.utc(2026, 1, 1, 0, 0, v))[5], c);
      }
      expect(issueTimeAlphabet.length, 60);
      expect(
        issueTimeAlphabet.split(''),
        [...issueTimeAlphabet.split('')]..sort(),
      );
      expect(
        issueDayAlphabet.split(''),
        [...issueDayAlphabet.split('')]..sort(),
      );
      final t = DateTime.utc(2026, 12, 31, 23, 59, 58);
      expect(issueDateCodeTime(issueDateCode(t)), t);
      expect(() => issueDateCode(DateTime.utc(2052)), throwsRangeError);
    });

    test('IK-QI-2: allocation appends a clash letter, also on a clash that '
        'differs only in case [2026-12-09]', () {
      final t = DateTime.utc(
        2026,
        12,
        9,
        14,
        42,
        3,
      ); // hour o, minute q, second D
      expect(allocateIssueId('ALP', t, const []), 'ALP-alioqD');
      expect(allocateIssueId('ALP', t, ['ALP-alioqD']), 'ALP-alioqDa');
      expect(
        allocateIssueId('ALP', t, ['ALP-alioqd', 'ALP-alioqDa']),
        'ALP-alioqDb',
      );
      final parts = parseIssueId('ALP-alioqDb')!;
      expect((parts.key, parts.code, parts.clash), ('ALP', 'alioqD', 'b'));
      expect(parseIssueId('alp-alixqd'), isNull);
    });
  });

  group('issues', () {
    test('IK-QI-3: :new writes the issue item in the product\'s file or the '
        'quest\'s own, its flow at new [2026-12-09]', () async {
      final own = await service.create(
        quest: 'alpha',
        title: 'Crash on start',
        severity: 'high',
        context: 'seen in the shell',
        author: 'alexis',
      );
      expect(own.id, 'ALP-aliolU');
      expect(own.file.path, endsWith('quests/alpha/issues.alpha.todo.yaml'));
      final text = read('quests/alpha/issues.alpha.todo.yaml');
      expect(text, startsWith('# yaml-language-server'));
      expect(text, contains('quest: alpha'));
      expect(text, contains('item_types:\n      - issue\n'));
      expect(own.item.status, TomTodoStatus.inProgress);
      expect(own.status, 'new');
      expect(own.flow!.history.single.by, 'user');
      expect(own.issue.severity, 'high');
      expect(own.issue.reporter, {'name': 'alexis'});

      final prod = await service.create(
        quest: 'alpha',
        product: 'parser',
        title: 'Parser hangs',
      );
      expect(prod.id, 'ALP-aliolUa', reason: 'the same second: a clash');
      expect(
        prod.file.path,
        endsWith('quests/alpha/issues.parser.alpha.todo.yaml'),
      );
      expect(prod.item.workflow!.product, 'parser');
      expect(
        service.issues(quest: 'alpha').map((i) => i.id),
        ['ALP-aliolU', 'ALP-aliolUa'].reversed.toList()..sort(),
      );

      await expectLater(
        service.create(quest: 'alpha', product: 'lexer', title: 'x'),
        throwsA(isA<QuestIssueException>()),
      );
      await expectLater(
        service.create(quest: 'gone', title: 'x'),
        throwsA(isA<QuestRecordException>()),
      );
    });

    test('IK-QI-4: every transition of the flow, to closed and completed '
        '[2026-12-09]', () async {
      final i = await service.create(quest: 'beta', title: 'Leak');
      for (final (to, by) in [
        ('analyzed', FlowActor.agent),
        ('assigned', FlowActor.user),
        ('blocked', FlowActor.agent),
        ('testing', FlowActor.user),
        ('blocked', FlowActor.user),
        ('assigned', FlowActor.agent),
        ('testing', FlowActor.tool),
        ('verifying', FlowActor.tool),
        ('testing', FlowActor.tool),
        ('verifying', FlowActor.agent),
        ('resolved', FlowActor.user),
        ('new', FlowActor.tool),
        ('assigned', FlowActor.user),
        ('testing', FlowActor.user),
        ('verifying', FlowActor.user),
        ('resolved', FlowActor.user),
        ('closed', FlowActor.tool),
      ]) {
        final moved = await service.transition(i.id, to, by: by);
        expect(moved.status, to);
      }
      final closed = service.get(i.id);
      expect(closed.item.status, TomTodoStatus.completed);
      expect(closed.item.completedDate, isNotNull);
      expect(closed.flow!.history.length, 18);
      expect(closed.flow!.history.last.by, 'tool');
    });

    test('IK-QI-5: a transition the flow does not have, or by the wrong '
        'actor, is refused and changes nothing [2026-12-09]', () async {
      final i = await service.create(quest: 'beta', title: 'Leak');
      final before = read('quests/beta/issues.beta.todo.yaml');
      await expectLater(
        service.transition(i.id, 'closed'),
        throwsA(
          isA<QuestIssueException>().having(
            (e) => e.message,
            'message',
            contains('no transition from "new" to "closed"'),
          ),
        ),
      );
      await service.transition(i.id, 'assigned');
      await service.transition(i.id, 'testing');
      await service.transition(i.id, 'verifying');
      await expectLater(
        service.transition(i.id, 'resolved', by: FlowActor.agent),
        throwsA(
          isA<QuestIssueException>().having(
            (e) => e.message,
            'message',
            contains('made by user, not by an agent'),
          ),
        ),
      );
      await expectLater(
        service.transition(i.id, 'sleeping'),
        throwsA(isA<QuestIssueException>()),
      );
      expect(before, isNot(read('quests/beta/issues.beta.todo.yaml')));
      expect(service.get(i.id).status, 'verifying');
    });

    test('IK-QI-6: duplicate names its original, wontfix cancels, a note '
        'goes into notes [2026-12-09]', () async {
      final a = await service.create(quest: 'beta', title: 'A');
      now = now.add(const Duration(seconds: 5));
      final b = await service.create(quest: 'beta', title: 'B');
      await expectLater(
        service.transition(b.id, 'duplicate'),
        throwsA(isA<QuestIssueException>()),
      );
      final dup = await service.transition(
        b.id,
        'duplicate',
        duplicateOf: a.id,
        note: 'same crash',
      );
      expect(dup.issue.duplicateOf, a.id);
      expect(dup.item.status, TomTodoStatus.cancelled);
      expect(
        dup.item.notes,
        contains('issue: new → duplicate (user): same crash'),
      );
      final wf = await service.transition(a.id, 'wontfix');
      expect(wf.item.status, TomTodoStatus.cancelled);
      final back = await service.transition(b.id, 'new');
      expect(back.issue.duplicateOf, isNull);
      expect(back.item.status, TomTodoStatus.inProgress);
    });

    test('IK-QI-7: :archive moves ended issues to the -archived file, and the '
        'id still resolves there [2026-12-09]', () async {
      final open = await service.create(quest: 'alpha', title: 'Open');
      now = now.add(const Duration(seconds: 1));
      final done = await service.create(
        quest: 'alpha',
        product: 'parser',
        title: 'Done',
      );
      await service.transition(done.id, 'wontfix');
      final moved = await service.archive(quest: 'alpha');
      expect(moved.map((i) => i.id), [done.id]);
      expect(
        moved.single.file.path,
        endsWith('issues-archived.parser.alpha.todo.yaml'),
      );
      expect(moved.single.item.workflow!.archived, isNotNull);
      expect(
        read('quests/alpha/issues.parser.alpha.todo.yaml'),
        isNot(contains(done.id)),
      );
      final r = service.resolve(done.id);
      expect(r.issue!.archived, isTrue);
      expect(service.issues(quest: 'alpha').map((i) => i.id), [open.id]);
      expect(service.issues(quest: 'alpha', includeArchived: true).length, 2);
      await expectLater(
        service.archive(ids: [open.id]),
        throwsA(isA<QuestIssueException>()),
      );
    });

    test('IK-QI-8: reopening an archived issue moves it back to the live file '
        '[2026-12-09]', () async {
      final i = await service.create(quest: 'beta', title: 'Regression');
      for (final s in [
        'assigned',
        'testing',
        'verifying',
        'resolved',
        'closed',
      ]) {
        await service.transition(i.id, s);
      }
      await service.archive(quest: 'beta');
      expect(service.get(i.id).archived, isTrue);
      await expectLater(
        service.transition(i.id, 'new', by: FlowActor.agent),
        throwsA(isA<QuestIssueException>()),
      );
      final reopened = await service.transition(
        i.id,
        'new',
        by: FlowActor.tool,
        note: 'BET test fails again',
      );
      expect(reopened.archived, isFalse);
      expect(reopened.item.workflow?.archived, isNull);
      expect(reopened.item.status, TomTodoStatus.inProgress);
      expect(reopened.item.completedDate, isNull);
      expect(reopened.flow!.history.map((h) => h.status), [
        'new',
        'assigned',
        'testing',
        'verifying',
        'resolved',
        'closed',
        'new',
      ]);
      expect(
        read('quests/beta/issues-archived.beta.todo.yaml'),
        isNot(contains(i.id)),
      );
      expect(read('quests/beta/issues.beta.todo.yaml'), contains(i.id));
    });

    test('IK-QI-9: an id resolves by its key: a retired quest\'s id resolves '
        'to its quest, an unknown key does not [2026-12-09]', () {
      final retired = service.resolve('GON-alixqd');
      expect(retired.resolves, isTrue);
      expect(retired.retiredQuest, 'gone');
      final unknown = service.resolve('ZZ-alixqd');
      expect(unknown.resolves, isFalse);
      expect(unknown.error, contains('no quest has the key ZZ'));
      expect(service.resolve('ALP-alixqd').resolves, isFalse);
      expect(service.resolve('D4-42').error, contains('no issue id'));
      expect(
        () => service.get('GON-alixqd'),
        throwsA(isA<QuestIssueException>()),
      );
    });

    test('IK-QI-10: :move-issue moves an issue between a product\'s file and '
        'the quest\'s own, keeping its id [2026-12-09]', () async {
      final i = await service.create(quest: 'alpha', title: 'Move me');
      final moved = await service.moveIssue(i.id, product: 'parser');
      expect(moved.id, i.id);
      expect(moved.item.workflow!.product, 'parser');
      expect(
        read('quests/alpha/issues.alpha.todo.yaml'),
        isNot(contains(i.id)),
      );
      final back = await service.moveIssue(i.id);
      expect(back.item.workflow?.product, isNull);
      expect(back.file.path, endsWith('issues.alpha.todo.yaml'));
      await expectLater(
        service.moveIssue(i.id, product: 'nope'),
        throwsA(isA<QuestIssueException>()),
      );
    });

    test(
      'IK-QI-11: :rename-issue keeps the old id in notes, follows '
      'duplicate_of and refuses a taken or foreign id [2026-12-09]',
      () async {
        final a = await service.create(quest: 'beta', title: 'A');
        now = now.add(const Duration(seconds: 1));
        final b = await service.create(quest: 'beta', title: 'B');
        await service.transition(b.id, 'duplicate', duplicateOf: a.id);
        await expectLater(
          service.renameIssue(
            a.id,
            b.id.toLowerCase().replaceFirst('bet', 'BET'),
          ),
          throwsA(isA<QuestIssueException>()),
        );
        await expectLater(
          service.renameIssue(a.id, 'ALP-alixqd'),
          throwsA(isA<QuestIssueException>()),
        );
        final renamed = await service.renameIssue(a.id, '${a.id}z');
        expect(renamed.item.notes, contains('renamed from ${a.id}'));
        expect(service.resolve(a.id).resolves, isFalse);
        expect(service.get(b.id).issue.duplicateOf, '${a.id}z');
      },
    );

    test(
      'IK-QI-12: :assign adds a test entry per project and moves new to '
      'assigned; :link records candidate and change items [2026-12-09]',
      () async {
        final i = await service.create(quest: 'alpha', title: 'Assign');
        final a = await service.assign(
          i.id,
          project: 'D4SRC',
          module: 'parser',
        );
        expect(a.status, 'assigned');
        final b = await service.assign(i.id, project: 'BK');
        expect(b.status, 'assigned');
        final c = await service.assign(i.id, project: 'D4SRC', module: 'lexer');
        expect(c.issue.tests, [
          {'project': 'D4SRC', 'module': 'lexer'},
          {'project': 'BK'},
        ]);
        final l = await service.link(
          i.id,
          candidate: 'alpha/04_cand_alix-assign',
          changeItem: 'parser@1.2.0#CHI-ITEM-4',
        );
        await service.link(i.id, changeItem: 'parser@1.2.0#CHI-ITEM-4');
        expect(l.issue.candidate, 'alpha/04_cand_alix-assign');
        expect(service.get(i.id).issue.changeItems, [
          'parser@1.2.0#CHI-ITEM-4',
        ]);
        await expectLater(
          service.link(i.id),
          throwsA(isA<QuestIssueException>()),
        );
      },
    );

    test('IK-QI-13: :edit sets the fields given [2026-12-09]', () async {
      final i = await service.create(quest: 'alpha', title: 'Old');
      final e = await service.edit(
        i.id,
        title: 'New',
        severity: 'critical',
        labels: ['regression'],
        tags: ['parser'],
      );
      expect(e.item.headline, 'New');
      expect(e.issue.severity, 'critical');
      expect(e.issue.labels, ['regression']);
      expect(e.item.tags, ['parser']);
      await expectLater(
        service.edit(i.id, title: ' '),
        throwsA(isA<QuestIssueException>()),
      );
    });
  });

  group(':validate', () {
    test('IK-QI-14: a clean workspace has no findings [2026-12-09]', () async {
      await service.create(quest: 'alpha', title: 'A');
      await service.create(quest: 'beta', title: 'B');
      expect(service.validate(projectIds: ['D4SRC', 'BK']), isEmpty);
    });

    test('IK-QI-15: ids clashing ignoring case, an issue in a todo file, a '
        'foreign key, a missing flow [2026-12-09]', () async {
      final a = await service.create(quest: 'alpha', title: 'A');
      final text = read('quests/alpha/issues.alpha.todo.yaml');
      final upper = a.id.replaceFirst('lU', 'LU');
      write(
        'quests/alpha/issues-archived.alpha.todo.yaml',
        text.replaceAll(a.id, upper),
      );
      write(
        'quests/alpha/todos.alpha.todo.yaml',
        'quest: alpha\ntodos:\n  - id: ALP-alfkqd\n    item_types: [issue]\n'
            '    title: misplaced\n    status: in-progress\n',
      );
      write(
        'quests/beta/issues.beta.todo.yaml',
        'quest: beta\ntodos:\n  - id: ALP-alfkqe\n    item_types: [issue]\n'
            '    title: wrong key, no flow\n    status: not-started\n',
      );
      final findings = QuestIssueService(aiRoot: ai).validate();
      final kinds = {for (final f in findings) '${f.kind} ${f.subject}'};
      expect(
        findings.where(
          (f) =>
              f.kind == 'duplicate-id' &&
              f.subject.toLowerCase() == upper.toLowerCase(),
        ),
        hasLength(1),
      );
      expect(
        kinds,
        contains('type quests/alpha/todos.alpha.todo.yaml ALP-alfkqd'),
      );
      expect(kinds, contains('key ALP-alfkqe'));
      expect(kinds, contains('flow ALP-alfkqe'));
    });

    test('IK-QI-16: a key held twice or equal to a project id; a quest '
        'without a key [2026-12-09]', () {
      write('quests/gamma/quest.yaml', 'type: folder\nkey: BET\n');
      write('quests/delta/quest.yaml', 'type: folder\n');
      final f = QuestIssueService(
        aiRoot: ai,
      ).validate(projectIds: ['ALP', 'GON']);
      final kinds = {for (final x in f) '${x.kind} ${x.subject}'};
      expect(
        kinds,
        containsAll([
          'duplicate-key BET',
          'key-is-project ALP',
          'key-is-project GON',
          'missing-key delta',
        ]),
      );
    });
  });

  test('IK-QI-17: the bundled issue flow is the workspace\'s '
      '_ai/processes/issue/issue.flow.yaml, and both read as a valid facet '
      '[2026-12-09]', () {
    final bundled = FlowFacet.parse(bundledIssueFlowYaml);
    expect(bundled.isEnd('closed'), isTrue);
    expect(bundled.transition('closed', 'new')!.reopen, isTrue);
    expect(bundled.historyLimit, 1000);
    expect(
      issueFileName('q', product: 'p', archived: true),
      'issues-archived.p.q.todo.yaml',
    );
    final aiRoot = QuestRecords.findAiRoot(Directory.current.path);
    final file = aiRoot == null
        ? null
        : File(p.join(aiRoot, 'processes', 'issue', 'issue.flow.yaml'));
    if (file == null || !file.existsSync()) {
      markTestSkipped('no workspace _ai/processes/issue/issue.flow.yaml');
      return;
    }
    expect(file.readAsStringSync(), bundledIssueFlowYaml);
    expect(
      () => FlowFacet.parse(
        bundledIssueFlowYaml.replaceFirst(
          '{from: wontfix, to: new, by: [user], reopen: true}',
          '{from: wontfix, to: new, by: [user]}',
        ),
      ),
      throwsA(isA<FlowFacetException>()),
    );
  });
}
