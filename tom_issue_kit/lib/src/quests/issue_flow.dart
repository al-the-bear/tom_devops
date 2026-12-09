/// Flow facets (`_ai/processes/<id>/<id>.flow.yaml`, schema `flow-facet/1.0`)
/// and the issue flow: reading a facet, checking a transition, moving a
/// `processes` entry and deriving the core status — the same rules as the
/// extension's process engine (`src/utils/processFlowFacet.ts`).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_todo_model/tom_todo_model.dart';
import 'package:yaml/yaml.dart';

/// Who makes a transition.
enum FlowActor {
  agent,
  user,
  tool;

  /// The actor named [value], or null.
  static FlowActor? tryParse(String value) {
    for (final a in values) {
      if (a.name == value) return a;
    }
    return null;
  }

  String get phrase => switch (this) {
    agent => 'an agent',
    user => 'the user',
    tool => 'a tool',
  };
}

/// One status of a facet.
class FlowStatus {
  const FlowStatus(this.id, this.label, {this.end = false});
  final String id;
  final String label;
  final bool end;
}

/// One transition of a facet.
class FlowTransition {
  const FlowTransition(this.from, this.to, this.by, {this.reopen = false});
  final String from;
  final String to;
  final Set<FlowActor> by;

  /// A reopen: it leaves an end status.
  final bool reopen;
}

/// A facet that breaks the flow-facet rules.
class FlowFacetException implements Exception {
  FlowFacetException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A flow facet.
class FlowFacet {
  FlowFacet({
    required this.id,
    required this.statuses,
    required this.start,
    required this.transitions,
    required this.endMapping,
    this.historyLimit = TomTodoProcess.defaultHistoryLimit,
  });

  final String id;
  final List<FlowStatus> statuses;
  final String start;
  final List<FlowTransition> transitions;

  /// Each end status to the core status it sets.
  final Map<String, TomTodoStatus> endMapping;
  final int historyLimit;

  /// Reads and checks [text]: `start` and every transition name declared
  /// statuses, every end status has a mapping, and only a transition marked
  /// `reopen` leaves an end status.
  static FlowFacet parse(String text) {
    final Object? raw;
    try {
      raw = loadYaml(text);
    } on YamlException catch (e) {
      throw FlowFacetException('The flow facet is no YAML: ${e.message}');
    }
    if (raw is! Map) throw FlowFacetException('A flow facet is a mapping');
    String str(Object? v, String what) => v is String && v.isNotEmpty
        ? v
        : throw FlowFacetException('The flow facet needs $what');
    final statuses = [
      for (final s in (raw['statuses'] as List? ?? const []))
        if (s is Map)
          FlowStatus(
            str(s['id'], 'an id per status'),
            str(s['label'], 'a label per status'),
            end: s['end'] == true,
          ),
    ];
    final ids = {for (final s in statuses) s.id};
    final ends = {
      for (final s in statuses)
        if (s.end) s.id,
    };
    final facet = FlowFacet(
      id: str(raw['id'], 'its id'),
      statuses: statuses,
      start: str(raw['start'], 'a start status'),
      transitions: [
        for (final t in (raw['transitions'] as List? ?? const []))
          FlowTransition(
            str(t['from'], 'a "from" per transition'),
            str(t['to'], 'a "to" per transition'),
            {
              for (final b in (t['by'] as List? ?? const []))
                FlowActor.tryParse('$b') ??
                    (throw FlowFacetException('Unknown actor "$b"')),
            },
            reopen: t['reopen'] == true,
          ),
      ],
      endMapping: {
        for (final e in ((raw['endMapping'] as Map?) ?? const {}).entries)
          '${e.key}': TomTodoStatus.fromWire('${e.value}'),
      },
      historyLimit:
          (raw['historyLimit'] as int?) ?? TomTodoProcess.defaultHistoryLimit,
    );
    if (!ids.contains(facet.start)) {
      throw FlowFacetException('The start "${facet.start}" is no status');
    }
    for (final t in facet.transitions) {
      for (final s in [t.from, t.to]) {
        if (!ids.contains(s)) {
          throw FlowFacetException(
            'The transition ${t.from} → ${t.to} names '
            'the unknown status "$s"',
          );
        }
      }
      if (ends.contains(t.from) && !t.reopen) {
        throw FlowFacetException(
          'The transition ${t.from} → ${t.to} leaves '
          'an end status and is not marked "reopen: true"',
        );
      }
    }
    for (final e in ends) {
      if (!facet.endMapping.containsKey(e)) {
        throw FlowFacetException('The end status "$e" has no endMapping');
      }
    }
    return facet;
  }

  bool isEnd(String status) => statuses.any((s) => s.id == status && s.end);

  bool hasStatus(String status) => statuses.any((s) => s.id == status);

  /// Why [by] may not move [from] → [to], or null when it may.
  String? refusal(String from, String to, FlowActor by) {
    if (!hasStatus(to)) {
      return '"$to" is no status of the flow $id '
          '(${statuses.map((s) => s.id).join(', ')})';
    }
    final move = transition(from, to);
    if (move == null) {
      final allowed = [
        for (final t in transitions)
          if (t.from == from && t.by.contains(by)) t.to,
      ];
      return 'the flow $id has no transition from "$from" to "$to"'
          '${allowed.isEmpty ? '' : ' (from "$from": ${allowed.join(', ')})'}';
    }
    if (!move.by.contains(by)) {
      return 'the transition "$from" → "$to" of the flow $id is made by '
          '${move.by.map((a) => a.name).join(' or ')}, not by ${by.phrase}';
    }
    return null;
  }

  FlowTransition? transition(String from, String to) {
    for (final t in transitions) {
      if (t.from == from && t.to == to) return t;
    }
    return null;
  }
}

/// The issue flow as tom_issue_kit bundles it: the text of
/// `_ai/processes/issue/issue.flow.yaml`, used when a workspace has no such
/// file. A test keeps the two equal.
const String bundledIssueFlowYaml = r'''
# yaml-language-server: $schema=../../schemas/yaml/flow-facet.schema.json
# The issue flow: the lifecycle of an issue item kept in a quest
# (_ai/quests/build_tom/issues_in_quests.md § 3.1). A state-only process:
# issuekit starts it when it creates the item and moves it by these
# transitions. tom_issue_kit bundles the same text (issue_flow.dart) and a
# test keeps the two equal.
id: issue
statuses:
  - {id: new, label: New}
  - {id: analyzed, label: Analyzed}
  - {id: assigned, label: Assigned}
  - {id: testing, label: Testing}
  - {id: verifying, label: Verifying}
  - {id: resolved, label: Resolved}
  - {id: blocked, label: Blocked}
  - {id: closed, label: Closed, end: true}
  - {id: duplicate, label: Duplicate, end: true}
  - {id: wontfix, label: Won't fix, end: true}
start: new
transitions:
  - {from: new, to: analyzed, by: [agent, user]}
  - {from: new, to: assigned, by: [agent, user]}
  - {from: new, to: duplicate, by: [agent, user]}
  - {from: new, to: wontfix, by: [agent, user]}
  - {from: analyzed, to: assigned, by: [agent, user]}
  - {from: analyzed, to: duplicate, by: [agent, user]}
  - {from: analyzed, to: wontfix, by: [agent, user]}
  - {from: assigned, to: testing, by: [tool, agent, user]}
  - {from: assigned, to: blocked, by: [agent, user]}
  - {from: testing, to: blocked, by: [agent, user]}
  - {from: blocked, to: assigned, by: [agent, user]}
  - {from: blocked, to: testing, by: [agent, user]}
  - {from: testing, to: verifying, by: [tool, agent, user]}
  - {from: verifying, to: testing, by: [tool, agent, user]}
  - {from: verifying, to: resolved, by: [user]}
  - {from: resolved, to: closed, by: [user, tool]}
  - {from: resolved, to: new, by: [tool]}
  - {from: closed, to: new, by: [tool, user], reopen: true}
  - {from: duplicate, to: new, by: [user], reopen: true}
  - {from: wontfix, to: new, by: [user], reopen: true}
endMapping:
  closed: completed
  duplicate: cancelled
  wontfix: cancelled
historyLimit: 1000
''';

/// The process id of the issue flow.
const String issueProcessId = 'issue';

/// The flow facets of a workspace's `_ai/processes/`, read once each.
class FlowFacets {
  FlowFacets(this.aiRoot);

  final String aiRoot;
  final _cache = <String, FlowFacet?>{};

  /// The facet of process [id]: its file, the bundled issue flow for `issue`
  /// when the file is missing, else null.
  FlowFacet? of(String id) => _cache.putIfAbsent(id, () {
    final file = File(p.join(aiRoot, 'processes', id, '$id.flow.yaml'));
    if (file.existsSync()) return FlowFacet.parse(file.readAsStringSync());
    if (id == issueProcessId) return FlowFacet.parse(bundledIssueFlowYaml);
    return null;
  });

  FlowFacet get issue => of(issueProcessId)!;
}

/// A moment as the process engine writes it: local time with seconds and the
/// zone offset, `2026-12-09T14:02:33+01:00`.
String flowMoment(DateTime time) {
  final t = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final offset = t.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final minutes = offset.inMinutes.abs();
  return '${t.year}-${two(t.month)}-${two(t.day)}T${two(t.hour)}:'
      '${two(t.minute)}:${two(t.second)}$sign${two(minutes ~/ 60)}:'
      '${two(minutes % 60)}';
}

/// Whether a process with prompts has ended: its stored position's bottom
/// level is `completed: true`.
bool _promptProcessEnded(TomTodoProcess entry) {
  final position = entry.position;
  if (position is! Map) return false;
  final levels = position['levels'];
  final bottom = levels is List && levels.isNotEmpty ? levels.first : position;
  return bottom is Map && bottom['completed'] == true;
}

DateTime? _lastMoveAt(TomTodoProcess entry) =>
    entry.history.isEmpty ? null : DateTime.tryParse(entry.history.last.at);

/// The core status of an item by its [processes]: `in-progress` while any is
/// not at an end; when all are, the mapping of the last one to end
/// ([justMoved] when given, else the newest last move). Null for no entries,
/// or when a state-only process has no facet.
TomTodoStatus? coreStatusFor(
  List<TomTodoProcess> processes,
  FlowFacet? Function(String process) facetOf, {
  TomTodoProcess? justMoved,
}) {
  if (processes.isEmpty) return null;
  final ended = <({TomTodoStatus core, DateTime? at, bool moved, int index})>[];
  for (var i = 0; i < processes.length; i++) {
    final e = processes[i];
    if (e.position != null && e.status == null) {
      if (!_promptProcessEnded(e)) return TomTodoStatus.inProgress;
      ended.add((
        core: TomTodoStatus.completed,
        at: _lastMoveAt(e),
        moved: false,
        index: i,
      ));
      continue;
    }
    final facet = facetOf(e.process);
    if (facet == null) {
      return e.status == null ? TomTodoStatus.inProgress : null;
    }
    final status = e.status ?? facet.start;
    if (!facet.isEnd(status)) return TomTodoStatus.inProgress;
    final moved =
        justMoved != null &&
        justMoved.process == e.process &&
        justMoved.owner == e.owner;
    ended.add((
      core: facet.endMapping[status]!,
      at: _lastMoveAt(e),
      moved: moved,
      index: i,
    ));
  }
  int rank(({TomTodoStatus core, DateTime? at, bool moved, int index}) x) =>
      x.moved ? 1 : 0;
  ended.sort((a, b) {
    final byMoved = rank(a).compareTo(rank(b));
    if (byMoved != 0) return byMoved;
    final aa = a.at, bb = b.at;
    if (aa == null && bb != null) return -1;
    if (aa != null && bb == null) return 1;
    if (aa != null && bb != null && aa != bb) return aa.compareTo(bb);
    return a.index.compareTo(b.index);
  });
  return ended.last.core;
}
