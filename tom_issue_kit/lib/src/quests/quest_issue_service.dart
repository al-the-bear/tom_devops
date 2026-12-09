/// Issues kept in the quests (build_tom `issues_in_quests.md` § 2–5): the
/// issue items in a quest's issue files, created, moved by the issue flow,
/// archived, moved between products, renamed, linked and checked.
///
/// Every write goes through `tom_todo_model`'s file store, which reads the
/// file again before it splices the item in, and an issue file is written
/// whole by renaming a temporary file over it. Creating an issue and renaming
/// one hold the quest's issue lock ([IssueLock]) while they read the ids and
/// write.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_todo_model/tom_todo_model.dart';

import 'issue_files.dart';
import 'issue_flow.dart';
import 'issue_ids.dart';
import 'quest_records.dart';

/// An operation on issues that cannot be done; [message] says why.
class QuestIssueException implements Exception {
  QuestIssueException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The `processes` entries of [item].
List<TomTodoProcess> processesOf(TomItem item) =>
    item.workflow?.processes ?? const [];

/// [testId] with its issue id [oldId] replaced by [newId]: `<old>` and
/// `<old>-<part>` become `<new>` and `<new>-<part>`; any other id is kept.
String renamedTestId(String testId, String oldId, String newId) {
  if (testId == oldId) return newId;
  if (testId.startsWith('$oldId-')) {
    return '$newId${testId.substring(oldId.length)}';
  }
  return testId;
}

/// Keeps the GitHub report of an issue (`issue.report`) level with the
/// issue item (build_tom `issues_in_quests.md` § 7.3).
abstract interface class ReportMirror {
  /// Brings [issue]'s report level; answers the `issue.mirror` record to
  /// write, or null when report and record were in step. [note] is the move's
  /// note, quoted in a closing or reopening comment.
  Future<Map<String, Object?>?> mirror(QuestIssue issue, {String? note});

  /// Moves the report's `tom-issue:` label and body line from [oldId] to
  /// [issue]'s id.
  Future<void> relabel(String oldId, QuestIssue issue);
}

/// One issue item and the file it is in.
class QuestIssue {
  QuestIssue(this.item, this.file, {this.mirrorNote});

  final TomItem item;
  final IssueFile file;

  String get id => item.id;
  String get quest => file.quest;
  String? get product => file.product;
  bool get archived => file.archived;

  /// Its `issue` process entry, or null when it has none.
  TomTodoProcess? get flow {
    for (final e in processesOf(item)) {
      if (e.process == issueProcessId && e.owner == null) return e;
    }
    return null;
  }

  /// Its issue-flow status (`new` when the entry has none).
  String get status => flow?.status ?? 'new';

  TomItemIssue get issue => item.issue ?? TomItemIssue();

  /// Why its report was not brought level by the last write, or null.
  final String? mirrorNote;
}

/// How an id resolves (§ 4.6).
class IssueResolution {
  const IssueResolution._({this.issue, this.retiredQuest, this.error});

  /// The issue, live or archived.
  final QuestIssue? issue;

  /// The retired quest the id's key belongs to.
  final String? retiredQuest;

  /// Why the id does not resolve.
  final String? error;

  bool get resolves => issue != null || retiredQuest != null;
}

/// One finding of [QuestIssueService.validate].
class IssueFinding {
  const IssueFinding(this.kind, this.subject, this.message);

  /// `file`, `item`, `type`, `key`, `product`, `flow`, `status`,
  /// `duplicate-id`, `duplicate-key`, `key-is-project`, `missing-key`.
  final String kind;

  /// The file, id or key it is about.
  final String subject;
  final String message;

  @override
  String toString() => '$kind $subject: $message';
}

/// Issues kept in the quests of one `_ai` folder.
class QuestIssueService {
  QuestIssueService({
    required this.aiRoot,
    DateTime Function()? clock,
    QuestRecords? records,
    FlowFacets? facets,
    this.mirror,
  }) : _clock = clock ?? DateTime.now,
       _records = records,
       facets = facets ?? FlowFacets(aiRoot);

  /// The `_ai` folder.
  final String aiRoot;

  final DateTime Function() _clock;
  QuestRecords? _records;

  /// The flow facets of `_ai/processes/`.
  final FlowFacets facets;

  /// Mirrors every flow move to the issue's GitHub report; null when no
  /// GitHub access is configured (the report then waits for `:mirror`).
  final ReportMirror? mirror;

  /// The quest records, read on first use.
  QuestRecords get records => _records ??= QuestRecords.load(aiRoot);

  FlowFacet get _flow => facets.issue;

  // ─── reading ────────────────────────────────────────────────────────────

  /// The issues of [quest] (every present quest when null), live ones and,
  /// with [includeArchived], archived ones.
  List<QuestIssue> issues({String? quest, bool includeArchived = false}) {
    final quests = quest == null
        ? records.quests.values.toList()
        : [records.quest(quest)];
    final out = <QuestIssue>[];
    for (final q in quests) {
      for (final f in issueFilesIn(q.folder!)) {
        if (f.archived && !includeArchived) continue;
        out.addAll(_read(f));
      }
    }
    return out;
  }

  List<QuestIssue> _read(IssueFile f) {
    final file = _parse(f);
    return [
      for (final e in file.entries)
        if (e.item != null && e.item!.hasStoredType(TomItemType.issue))
          QuestIssue(e.item!, f),
    ];
  }

  TomTodoFile _parse(IssueFile f) =>
      TomTodoFile.parse(File(f.path).readAsStringSync());

  /// How [id] resolves: its key names a quest, and the item is in that
  /// quest's issue files, live first, then archived.
  IssueResolution resolve(String id) {
    final parts = parseIssueId(id);
    if (parts == null) {
      return IssueResolution._(error: '"$id" is no issue id');
    }
    final q = records.byKey(parts.key);
    if (q == null) {
      return IssueResolution._(error: 'no quest has the key ${parts.key}');
    }
    if (q.isRetired) return IssueResolution._(retiredQuest: q.id);
    final files = issueFilesIn(q.folder!)
      ..sort((a, b) => (a.archived ? 1 : 0).compareTo(b.archived ? 1 : 0));
    for (final f in files) {
      for (final i in _read(f)) {
        if (i.id == id) return IssueResolution._(issue: i);
      }
    }
    return IssueResolution._(error: 'no issue $id in quest ${q.id}');
  }

  /// The issue [id]; throws [QuestIssueException] when it does not resolve to
  /// an issue.
  QuestIssue get(String id) {
    final r = resolve(id);
    if (r.issue != null) return r.issue!;
    throw QuestIssueException(
      r.retiredQuest != null
          ? 'Issue $id belongs to the retired quest ${r.retiredQuest}'
          : 'Issue $id not found: ${r.error}',
    );
  }

  // ─── creating ───────────────────────────────────────────────────────────

  /// Creates an issue in [quest] (in [product]'s file, else the quest's own),
  /// its flow at `new`.
  Future<QuestIssue> create({
    required String quest,
    String? product,
    required String title,
    String? description,
    String? severity,
    String? context,
    String? expected,
    List<String> tags = const [],
    List<String> labels = const [],
    String? reporter,
    String? reporterLogin,
    Map<String, Object?>? report,
    String? author,
    FlowActor by = FlowActor.user,
  }) async {
    final q = records.quest(quest);
    _checkProduct(q, product);
    if (title.trim().isEmpty) {
      throw QuestIssueException('An issue needs a title');
    }
    final now = _clock();
    return IssueLock(q.folder!).run(() async {
      final taken = [
        for (final f in issueFilesIn(q.folder!))
          for (final e in _parse(f).entries) e.id,
      ];
      final id = allocateIssueId(q.key!, now, taken);
      final entry = TomTodoProcess(
        process: issueProcessId,
        status: _flow.start,
        history: [
          TomTodoProcessMove(
            status: _flow.start,
            at: flowMoment(now),
            by: by.name,
          ),
        ],
      );
      final item = TomItem.fromMap({
        'id': id,
        'item_types': [TomTodoItemTypes.issue],
        'title': title.trim(),
        'description': ?description,
        'status': coreStatusFor([entry], facets.of)!.wire,
        if (tags.isNotEmpty) 'tags': tags,
        'product': ?product,
        'processes': [entry.toMap()],
        'issue': {
          'severity': ?severity,
          if (reporterLogin != null)
            'reporter': {'login': reporterLogin}
          else if (reporter != null || author != null)
            'reporter': {'name': reporter ?? author},
          'report': ?report,
          if (labels.isNotEmpty) 'labels': labels,
          'context': ?context,
          'expected': ?expected,
        },
        'created': _date(now),
        'updated': _date(now),
        'author': ?author,
      });
      final file = _fileFor(q.id, product, archived: false);
      await _store(file).write(item);
      return QuestIssue(item, file);
    });
  }

  /// Writes a migrated issue (build_tom `issues_in_quests.md` § 8) into
  /// [quest] ([product]'s file, else the quest's own; the `-archived` sibling
  /// when [archived]): its id allocated from [createdAt], its flow started at
  /// `new` then, and moved to [status] now by the tool; [tests] and
  /// [migratedFrom] written as given.
  Future<QuestIssue> importMigrated({
    required String quest,
    String? product,
    required String title,
    String? description,
    String? severity,
    List<String> labels = const [],
    String? reporterLogin,
    required DateTime createdAt,
    required String status,
    bool archived = false,
    List<Map<String, Object?>> tests = const [],
    required Map<String, Object?> migratedFrom,
  }) async {
    final q = records.quest(quest);
    _checkProduct(q, product);
    if (!_flow.hasStatus(status)) {
      throw QuestIssueException('"$status" is no issue status');
    }
    final now = _clock();
    return IssueLock(q.folder!).run(() async {
      final taken = [
        for (final f in issueFilesIn(q.folder!))
          for (final e in _parse(f).entries) e.id,
      ];
      final id = allocateIssueId(q.key!, createdAt, taken);
      final entry = TomTodoProcess(
        process: issueProcessId,
        status: status,
        history: [
          TomTodoProcessMove(
            status: _flow.start,
            at: flowMoment(createdAt),
            by: FlowActor.tool.name,
          ),
          if (status != _flow.start)
            TomTodoProcessMove(
              status: status,
              at: flowMoment(now),
              by: FlowActor.tool.name,
            ),
        ],
      );
      final core = coreStatusFor([entry], facets.of)!;
      final item = TomItem.fromMap({
        'id': id,
        'item_types': [TomTodoItemTypes.issue],
        'title': title.trim(),
        'description': ?description,
        'status': core.wire,
        if (core == TomTodoStatus.completed) 'completed_date': _date(now),
        'product': ?product,
        'processes': [entry.toMap()],
        'issue': {
          'severity': ?severity,
          if (reporterLogin != null) 'reporter': {'login': reporterLogin},
          if (labels.isNotEmpty) 'labels': labels,
          if (tests.isNotEmpty) 'tests': tests,
          'migrated_from': migratedFrom,
        },
        'created': _date(createdAt),
        'updated': _date(now),
        'author': 'issuekit',
        if (archived) 'archived': _date(now),
      });
      final file = _fileFor(q.id, product, archived: archived);
      await _store(file).write(item);
      return QuestIssue(item, file);
    });
  }

  /// Every id of [quest]'s issue files, live and archived.
  List<String> idsOf(String quest) => [
    for (final f in issueFilesIn(records.quest(quest).folder!))
      for (final e in _parse(f).entries) e.id,
  ];

  /// The issue migrated from [ref]: an old test entry id (`D4-42`) of its
  /// `issue.migrated_from.ids`, or `<repo>#<number>` of the old issue (the
  /// repository by its `<owner>/<repo>` or its name alone); null when none.
  QuestIssue? migratedFrom(String ref) {
    final hash = ref.lastIndexOf('#');
    final repo = hash > 0 ? ref.substring(0, hash) : null;
    final number = hash > 0 ? int.tryParse(ref.substring(hash + 1)) : null;
    for (final i in issues(includeArchived: true)) {
      final from = i.issue.migratedFrom;
      if (from == null) continue;
      if (repo != null && number != null) {
        final r = '${from['repo']}';
        if (from['number'] == number &&
            (r == repo || r.split('/').last == repo)) {
          return i;
        }
      } else if ((from['ids'] as List? ?? const []).contains(ref)) {
        return i;
      }
    }
    return null;
  }

  // ─── the flow ───────────────────────────────────────────────────────────

  /// Moves issue [id]'s flow to [to] by [by], with an optional [note] (a
  /// line in its `notes`). A reopen of an archived issue moves it back to its
  /// live file. [resolution], [rootCause] and [duplicateOf] are written with
  /// the move; `duplicate` requires [duplicateOf].
  Future<QuestIssue> transition(
    String id,
    String to, {
    FlowActor by = FlowActor.user,
    String? note,
    String? resolution,
    String? rootCause,
    String? duplicateOf,
  }) async {
    final issue = get(id);
    final from = issue.status;
    final refusal = _flow.refusal(from, to, by);
    if (refusal != null) throw QuestIssueException('$id: $refusal');
    if (to == 'duplicate') {
      if (duplicateOf == null) {
        throw QuestIssueException('$id: a duplicate names its original (--of)');
      }
      if (duplicateOf == id) {
        throw QuestIssueException('$id cannot duplicate itself');
      }
      get(duplicateOf);
    }
    final reopen = _flow.transition(from, to)!.reopen;
    final now = _clock();
    final at = flowMoment(now);
    final map = issue.item.toMap();
    final entry = (issue.flow ?? TomTodoProcess(process: issueProcessId)).copy()
      ..status = to;
    entry.addMove(
      TomTodoProcessMove(status: to, at: at, by: by.name),
      limit: _flow.historyLimit,
    );
    final processes = [
      for (final e in processesOf(issue.item))
        if (!(e.process == issueProcessId && e.owner == null)) e,
      entry,
    ];
    map['processes'] = [for (final e in processes) e.toMap()];
    final core = coreStatusFor(processes, facets.of, justMoved: entry)!;
    map['status'] = core.wire;
    if (core == TomTodoStatus.completed) {
      map['completed_date'] = _date(now);
    } else {
      map.remove('completed_date');
    }
    final text = note?.trim();
    if (text != null && text.isNotEmpty) {
      map['notes'] = _appendLine(
        map['notes'] as String?,
        '[$at] $issueProcessId: $from → $to (${by.name}): $text',
      );
    }
    final extra = Map<String, Object?>.of(
      (map['issue'] as Map?)?.cast<String, Object?>() ?? {},
    );
    if (resolution != null) extra['resolution'] = resolution;
    if (rootCause != null) extra['root_cause'] = rootCause;
    if (to == 'duplicate') {
      extra['duplicate_of'] = duplicateOf;
    } else if (reopen) {
      extra.remove('duplicate_of');
    }
    map['issue'] = extra;
    map['updated'] = _date(now);
    if (reopen && issue.archived) {
      map.remove('archived');
      final live = _fileFor(issue.quest, issue.product, archived: false);
      return _mirrored(
        await _relocate(issue, TomItem.fromMap(map), live),
        note: note,
      );
    }
    final item = TomItem.fromMap(map);
    await _store(issue.file).write(item);
    return _mirrored(QuestIssue(item, issue.file), note: note);
  }

  // ─── the mirror ─────────────────────────────────────────────────────────

  /// [issue] after its report was brought level and `issue.mirror` written;
  /// unchanged without a report. Without a [mirror], or when the mirror
  /// fails, the issue comes back with a [QuestIssue.mirrorNote].
  Future<QuestIssue> _mirrored(QuestIssue issue, {String? note}) async {
    if (issue.issue.report == null) return issue;
    final m = mirror;
    if (m == null) {
      return QuestIssue(
        issue.item,
        issue.file,
        mirrorNote:
            'its report is not mirrored (no GitHub token): run '
            'issuekit :mirror',
      );
    }
    final Map<String, Object?>? record;
    try {
      record = await m.mirror(issue, note: note);
    } on Exception catch (e) {
      return QuestIssue(
        issue.item,
        issue.file,
        mirrorNote: 'its report is not mirrored ($e): run issuekit :mirror',
      );
    }
    if (record == null) return issue;
    final map = issue.item.toMap();
    final extra = Map<String, Object?>.of(
      (map['issue'] as Map?)?.cast<String, Object?>() ?? {},
    )..['mirror'] = record;
    map['issue'] = extra;
    final item = TomItem.fromMap(map);
    await _store(issue.file).write(item);
    return QuestIssue(item, issue.file);
  }

  /// Brings issue [id]'s report level.
  Future<QuestIssue> mirrorOne(String id) => _mirrored(get(id));

  /// Brings every report of [quest]'s issues (every quest's when null),
  /// archived ones included, level; answers the issues whose report or
  /// record changed, and those that could not be mirrored.
  Future<({List<QuestIssue> changed, List<QuestIssue> failed})> mirrorAll({
    String? quest,
  }) async {
    final changed = <QuestIssue>[];
    final failed = <QuestIssue>[];
    for (final issue in issues(quest: quest, includeArchived: true)) {
      if (issue.issue.report == null) continue;
      final after = await _mirrored(issue);
      if (after.mirrorNote != null) {
        failed.add(after);
      } else if (!identical(after, issue)) {
        changed.add(after);
      }
    }
    return (changed: changed, failed: failed);
  }

  /// Adds a test entry for [project] (or sets its [module], adds
  /// [specSections]) and moves a `new` or `analyzed` issue to `assigned`.
  Future<QuestIssue> assign(
    String id, {
    required String project,
    String? module,
    List<String> specSections = const [],
    FlowActor by = FlowActor.user,
    String? note,
  }) async {
    var issue = get(id);
    if (issue.status == 'new' || issue.status == 'analyzed') {
      issue = await transition(id, 'assigned', by: by, note: note);
    }
    return _writeTests(issue, (tests) {
      final entry = _entryFor(tests, project);
      if (module != null) entry['module'] = module;
      if (specSections.isNotEmpty) {
        entry['spec_sections'] = {
          ...?(entry['spec_sections'] as List?)?.cast<String>(),
          ...specSections,
        }.toList();
      }
    });
  }

  /// Records a scan of issue [id]'s tests: for each project of [idsByProject]
  /// its entry's `ids` (sorted) and `scanned` [at]; a project without an
  /// entry gets one (§ 6.3).
  Future<QuestIssue> recordScan(
    String id,
    Map<String, List<String>> idsByProject,
    DateTime at,
  ) => _writeTests(get(id), (tests) {
    for (final MapEntry(key: project, value: ids) in idsByProject.entries) {
      _entryFor(tests, project)
        ..['ids'] = ([...ids]..sort())
        ..['scanned'] = flowMoment(at);
    }
  });

  /// Adds [testId] to the `ids` of issue [id]'s entry for [project] (the
  /// entry created when missing), as `:promote` makes it.
  Future<QuestIssue> addTestId(String id, String project, String testId) =>
      _writeTests(get(id), (tests) {
        final entry = _entryFor(tests, project);
        entry['ids'] = {
          ...?(entry['ids'] as List?)?.cast<String>(),
          testId,
        }.toList()..sort();
      });

  /// The entry of [project] in [tests], added when missing.
  static Map<String, Object?> _entryFor(
    List<Map<String, Object?>> tests,
    String project,
  ) {
    final existing = tests.where((t) => t['project'] == project).firstOrNull;
    if (existing != null) return existing;
    final entry = <String, Object?>{'project': project};
    tests.add(entry);
    return entry;
  }

  /// [issue] with its test entries changed by [change], written.
  Future<QuestIssue> _writeTests(
    QuestIssue issue,
    void Function(List<Map<String, Object?>> tests) change,
  ) async {
    final map = issue.item.toMap();
    final extra = Map<String, Object?>.of(
      (map['issue'] as Map?)?.cast<String, Object?>() ?? {},
    );
    final tests = [
      for (final t in (extra['tests'] as List? ?? const []))
        Map<String, Object?>.of((t as Map).cast<String, Object?>()),
    ];
    change(tests);
    extra['tests'] = tests;
    map['issue'] = extra;
    map['updated'] = _date(_clock());
    final item = TomItem.fromMap(map);
    await _store(issue.file).write(item);
    return QuestIssue(item, issue.file);
  }

  // ─── editing and linking ────────────────────────────────────────────────

  /// Sets the fields given; a blank [title] is refused.
  Future<QuestIssue> edit(
    String id, {
    String? title,
    String? description,
    String? severity,
    String? context,
    String? expected,
    List<String>? tags,
    List<String>? labels,
  }) async {
    final issue = get(id);
    final map = issue.item.toMap();
    if (title != null) {
      if (title.trim().isEmpty) throw QuestIssueException('$id: empty title');
      map['title'] = title.trim();
    }
    if (description != null) map['description'] = description;
    if (tags != null) map['tags'] = tags;
    final extra = Map<String, Object?>.of(
      (map['issue'] as Map?)?.cast<String, Object?>() ?? {},
    );
    if (severity != null) extra['severity'] = severity;
    if (context != null) extra['context'] = context;
    if (expected != null) extra['expected'] = expected;
    if (labels != null) extra['labels'] = labels;
    map['issue'] = extra;
    map['updated'] = _date(_clock());
    final item = TomItem.fromMap(map);
    await _store(issue.file).write(item);
    return QuestIssue(item, issue.file);
  }

  /// Records the candidate todo ([candidate], `<quest>/<id>`) and adds the
  /// change item ([changeItem], `<product>@<version>#<item id>`).
  Future<QuestIssue> link(
    String id, {
    String? candidate,
    String? changeItem,
  }) async {
    if (candidate == null && changeItem == null) {
      throw QuestIssueException('$id: link a --candidate or a --change-item');
    }
    final issue = get(id);
    final map = issue.item.toMap();
    final extra = Map<String, Object?>.of(
      (map['issue'] as Map?)?.cast<String, Object?>() ?? {},
    );
    if (candidate != null) extra['candidate'] = candidate;
    if (changeItem != null) {
      final items = [
        for (final c in (extra['change_items'] as List? ?? const [])) '$c',
      ];
      if (!items.contains(changeItem)) items.add(changeItem);
      extra['change_items'] = items;
    }
    map['issue'] = extra;
    map['updated'] = _date(_clock());
    final item = TomItem.fromMap(map);
    await _store(issue.file).write(item);
    return QuestIssue(item, issue.file);
  }

  // ─── archive, move, rename ──────────────────────────────────────────────

  /// Moves the ended issues (`closed`, `duplicate`, `wontfix`) of [quest]
  /// (every quest when null), or only [ids], to their archived siblings.
  Future<List<QuestIssue>> archive({String? quest, List<String>? ids}) async {
    final candidates = ids == null
        ? issues(quest: quest)
        : [for (final id in ids) get(id)];
    final moved = <QuestIssue>[];
    for (final issue in candidates) {
      if (issue.archived) continue;
      if (!_flow.isEnd(issue.status)) {
        if (ids != null) {
          throw QuestIssueException(
            '${issue.id} is ${issue.status}: only a closed, duplicate or '
            'wontfix issue is archived',
          );
        }
        continue;
      }
      final map = issue.item.toMap()..['archived'] = _date(_clock());
      final target = _fileFor(issue.quest, issue.product, archived: true);
      moved.add(await _relocate(issue, TomItem.fromMap(map), target));
    }
    return moved;
  }

  /// Moves issue [id] to [product]'s file of its quest (the quest's own
  /// file when [product] is null), keeping its id and its archive state.
  Future<QuestIssue> moveIssue(String id, {String? product}) async {
    final issue = get(id);
    final q = records.quest(issue.quest);
    _checkProduct(q, product);
    if (issue.product == product) {
      throw QuestIssueException(
        '$id is in the file of ${product ?? 'the quest\'s own issues'} '
        'already',
      );
    }
    final map = issue.item.toMap();
    if (product == null) {
      map.remove('product');
    } else {
      map['product'] = product;
    }
    map['updated'] = _date(_clock());
    final target = _fileFor(issue.quest, product, archived: issue.archived);
    return _relocate(issue, TomItem.fromMap(map), target);
  }

  /// Renames issue [oldId] to [newId] (an issue id of the same quest key,
  /// free ignoring case), keeping the old id in its `notes` and following
  /// every `duplicate_of` that names it.
  Future<QuestIssue> renameIssue(String oldId, String newId) async {
    final issue = get(oldId);
    final oldParts = parseIssueId(oldId)!;
    final newParts = parseIssueId(newId);
    if (newParts == null) {
      throw QuestIssueException('"$newId" is no issue id');
    }
    if (newParts.key != oldParts.key) {
      throw QuestIssueException(
        '$newId must keep the key ${oldParts.key} of quest ${issue.quest}',
      );
    }
    final q = records.quest(issue.quest);
    return IssueLock(q.folder!).run(() async {
      for (final f in issueFilesIn(q.folder!)) {
        for (final e in _parse(f).entries) {
          if (e.id.toLowerCase() == newId.toLowerCase()) {
            throw QuestIssueException('$newId is taken (${e.id})');
          }
        }
      }
      final now = _clock();
      final map = issue.item.toMap()
        ..['id'] = newId
        ..['updated'] = _date(now);
      map['notes'] = _appendLine(
        map['notes'] as String?,
        '[${flowMoment(now)}] renamed from $oldId',
      );
      final extra = (map['issue'] as Map?)?.cast<String, Object?>();
      final tests = extra?['tests'] as List?;
      if (tests != null) {
        extra!['tests'] = [
          for (final t in tests)
            {
              ...(t as Map).cast<String, Object?>(),
              if (t['ids'] is List)
                'ids': [
                  for (final x in (t['ids'] as List).cast<String>())
                    renamedTestId(x, oldId, newId),
                ],
            },
        ];
      }
      final store = _store(issue.file);
      await store.write(TomItem.fromMap(map));
      await store.delete(oldId);
      for (final other in issues(includeArchived: true)) {
        if (other.issue.duplicateOf != oldId) continue;
        final m = other.item.toMap();
        (m['issue'] as Map)['duplicate_of'] = newId;
        await _store(other.file).write(TomItem.fromMap(m));
      }
      final renamed = get(newId);
      if (renamed.issue.report == null) return renamed;
      final m = mirror;
      if (m == null) {
        return QuestIssue(
          renamed.item,
          renamed.file,
          mirrorNote: 'its report still carries $oldId (no GitHub token)',
        );
      }
      try {
        await m.relabel(oldId, renamed);
      } on Exception catch (e) {
        return QuestIssue(
          renamed.item,
          renamed.file,
          mirrorNote: 'its report still carries $oldId ($e)',
        );
      }
      return renamed;
    });
  }

  // ─── checking ───────────────────────────────────────────────────────────

  /// Every finding over the workspace's issue files: files that do not
  /// read, items that are no issues or that break the model, ids whose key
  /// is not their quest's, a product other than their file's, a flow entry
  /// missing or at an unknown status, a core status the flow does not give,
  /// ids that clash ignoring case, keys missing, held by two quests or equal
  /// to one of [projectIds].
  List<IssueFinding> validate({Iterable<String> projectIds = const []}) {
    final findings = <IssueFinding>[];
    final seen = <String, String>{};
    for (final q in records.quests.values) {
      if (q.key == null) {
        findings.add(
          IssueFinding('missing-key', q.id, 'quest.yaml has no key'),
        );
      }
      final dir = Directory(q.folder!);
      for (final f in dir.listSync().whereType<File>()) {
        final name = TomTodoFileName.parse(p.basename(f.path));
        if (name == null) continue;
        final isIssueFile = name.family == TomTodoFileFamily.issues;
        final rel = p.relative(f.path, from: aiRoot);
        final text = f.readAsStringSync();
        // Why: a quest's other todo files reach many megabytes (an archive);
        // only one that names the item type `issue` can hold an issue item.
        if (!isIssueFile && !_namesIssueType(text)) continue;
        final TomTodoFile file;
        try {
          file = TomTodoFile.parse(text);
        } on TomTodoFileFormatException catch (e) {
          if (isIssueFile) findings.add(IssueFinding('file', rel, '$e'));
          continue;
        }
        for (final e in file.entries) {
          final item = e.item;
          if (item == null) {
            if (isIssueFile) {
              findings.add(IssueFinding('item', '$rel ${e.id}', e.error!));
            }
            continue;
          }
          final isIssue = item.hasStoredType(TomItemType.issue);
          if (isIssue != isIssueFile) {
            findings.add(
              IssueFinding(
                'type',
                '$rel ${item.id}',
                isIssue
                    ? 'an issue item outside an issue file'
                    : 'an item that is no issue in an issue file',
              ),
            );
            continue;
          }
          if (!isIssue) continue;
          findings.addAll(
            _checkIssue(QuestIssue(item, _issueFile(f, name)), q, rel),
          );
          final folded = item.id.toLowerCase();
          final other = seen[folded];
          if (other != null) {
            findings.add(
              IssueFinding(
                'duplicate-id',
                item.id,
                'clashes (ignoring case) with $other',
              ),
            );
          } else {
            seen[folded] = '${item.id} in $rel';
          }
        }
      }
    }
    final projects = projectIds.toSet();
    for (final MapEntry(key: key, value: holders) in records.keys.entries) {
      if (holders.length > 1) {
        findings.add(
          IssueFinding('duplicate-key', key, 'held by ${holders.join(', ')}'),
        );
      }
      if (projects.contains(key)) {
        findings.add(
          IssueFinding(
            'key-is-project',
            key,
            'the key of ${holders.join(', ')} is also a project id',
          ),
        );
      }
    }
    return findings;
  }

  List<IssueFinding> _checkIssue(QuestIssue issue, QuestRecord q, String rel) {
    final out = <IssueFinding>[];
    final id = issue.id;
    final parts = parseIssueId(id);
    if (parts == null || parts.key != q.key) {
      out.add(
        IssueFinding(
          'key',
          id,
          'an issue of quest ${q.id} carries its key ${q.key ?? '(none)'}',
        ),
      );
    }
    if (issue.item.workflow?.product != issue.product) {
      out.add(
        IssueFinding(
          'product',
          id,
          'product ${issue.item.workflow?.product ?? '(none)'} in the file of '
              '${issue.product ?? 'the quest\'s own issues'} ($rel)',
        ),
      );
    }
    if (issue.product != null && !q.products.contains(issue.product)) {
      out.add(
        IssueFinding(
          'product',
          rel,
          'quest ${q.id} has no product ${issue.product}',
        ),
      );
    }
    final flow = issue.flow;
    if (flow == null) {
      out.add(IssueFinding('flow', id, 'no "issue" entry in processes'));
      return out;
    }
    if (!_flow.hasStatus(issue.status)) {
      out.add(
        IssueFinding('flow', id, 'status "${issue.status}" is no issue status'),
      );
      return out;
    }
    final core = coreStatusFor(processesOf(issue.item), facets.of);
    if (core != null && core != issue.item.status) {
      out.add(
        IssueFinding(
          'status',
          id,
          'core status ${issue.item.status.wire}, the flow gives ${core.wire}',
        ),
      );
    }
    return out;
  }

  // ─── helpers ────────────────────────────────────────────────────────────

  /// Whether [text] has an `item_types` naming `issue`, in flow form
  /// (`[todo, issue]`) or as a block list; one pass over the lines.
  static bool _namesIssueType(String text) {
    if (!text.contains('issue')) return false;
    var inTypes = false;
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (inTypes) {
        if (line.startsWith('- ')) {
          if (line.substring(2).trim() == 'issue') return true;
          continue;
        }
        inTypes = false;
      }
      final at = line.indexOf('item_types:');
      if (at == -1) continue;
      final rest = line.substring(at + 'item_types:'.length).trim();
      if (rest.isEmpty) {
        inTypes = true;
      } else if (RegExp(r'\bissue\b').hasMatch(rest)) {
        return true;
      }
    }
    return false;
  }

  void _checkProduct(QuestRecord q, String? product) {
    if (product == null || q.products.contains(product)) return;
    throw QuestIssueException(
      'Quest ${q.id} has no product "$product"'
      '${q.products.isEmpty ? ' (it has none)' : ' (${q.products.join(', ')})'}',
    );
  }

  IssueFile _issueFile(File f, TomTodoFileName name) => IssueFile(
    f.path,
    name.quest!,
    name.product,
    name.sibling == TomTodoFileSibling.archived,
  );

  IssueFile _fileFor(String quest, String? product, {required bool archived}) {
    final folder = records.quest(quest).folder!;
    return IssueFile(
      p.join(
        folder,
        issueFileName(quest, product: product, archived: archived),
      ),
      quest,
      product,
      archived,
    );
  }

  TomTodoFileStore _store(IssueFile f) => TomTodoFileStore(
    storeId: f.path,
    text: DiskTodoFileText(
      f.path,
      seed: newIssueFileText(f.quest, product: f.product),
    ),
  );

  /// Writes [item] into [target], then removes [issue] from its file (the
  /// target first, so a failure leaves the issue in at least one file).
  Future<QuestIssue> _relocate(
    QuestIssue issue,
    TomItem item,
    IssueFile target,
  ) async {
    await _store(target).write(item);
    await _store(issue.file).delete(issue.id);
    return QuestIssue(item, target);
  }

  static String _date(DateTime t) {
    final l = t.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)}';
  }

  static String _appendLine(String? notes, String line) =>
      notes == null || notes.trim().isEmpty
      ? line
      : '${notes.trimRight()}\n$line';
}
