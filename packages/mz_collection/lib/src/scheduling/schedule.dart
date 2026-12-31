part of '../../scheduling.dart';

/// Which endpoints of two tasks a [ScheduleLink] constrains.
enum DependencyType {
  /// The dependent task starts after the predecessor finishes.
  finishToStart,

  /// The dependent task starts after the predecessor starts.
  startToStart,

  /// The dependent task finishes after the predecessor finishes.
  finishToFinish,

  /// The dependent task finishes after the predecessor starts.
  startToFinish,
}

/// A task in a [Schedule] with optional inclusive dates and an optional
/// [parent].
@immutable
class ScheduleTask<K> {
  /// Creates a [ScheduleTask].
  ///
  /// Both [start] and [end] must be provided together or both omitted. Tasks
  /// without dates participate only as parents for [Schedule.rollUp].
  const ScheduleTask({required this.key, this.start, this.end, this.parent})
    : assert((start == null) == (end == null), 'give both dates or neither');

  /// The unique key identifying this task.
  final K key;

  /// The inclusive first day of the task, or `null` if undated.
  final DateTime? start;

  /// The inclusive last day of the task, or `null` if undated.
  final DateTime? end;

  /// The key of the parent task, or `null` for a root task.
  final K? parent;

  /// Whether this task has both [start] and [end] dates.
  bool get isDated => start != null;
}

/// A dependency constraint from [from] to [to] in a [Schedule].
@immutable
class ScheduleLink<K> {
  /// Creates a [ScheduleLink] constraining [to] relative to [from].
  ///
  /// [type] defaults to [DependencyType.finishToStart]. [lag] specifies the
  /// number of days required between the tied endpoints (a negative value
  /// allows overlap) and defaults to `0`.
  const ScheduleLink({
    required this.from,
    required this.to,
    this.type = DependencyType.finishToStart,
    this.lag = 0,
  });

  /// The key of the predecessor task.
  final K from;

  /// The key of the dependent task.
  final K to;

  /// Which endpoints of [from] and [to] are constrained.
  final DependencyType type;

  /// The number of lag days between the tied endpoints (negative for lead).
  final int lag;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScheduleLink<K> &&
          other.from == from &&
          other.to == to &&
          other.type == type &&
          other.lag == lag;

  @override
  int get hashCode => Object.hash(from, to, type, lag);

  @override
  String toString() => 'ScheduleLink($from -> $to, ${type.name}, lag $lag)';
}

/// A start-and-end date pair computed for a [ScheduleTask].
typedef ScheduleDates = ({DateTime start, DateTime end});

/// A dependency graph of [ScheduleTask]s for conflict detection, auto-leveling,
/// critical-path analysis, and parent date roll-up.
///
/// Links referencing unknown or undated tasks are ignored. Links forming a
/// cycle (see [cycles]) are excluded when ordering tasks.
///
/// ```dart
/// final schedule = Schedule<String>(
///   tasks: [
///     ScheduleTask(
///       key: 'design',
///       start: DateTime.utc(2026, 1, 1),
///       end: DateTime.utc(2026, 1, 5),
///     ),
///     ScheduleTask(
///       key: 'build',
///       start: DateTime.utc(2026, 1, 3),
///       end: DateTime.utc(2026, 1, 8),
///     ),
///   ],
///   links: const [ScheduleLink(from: 'design', to: 'build')],
/// );
/// final moved = schedule.resolve();
/// ```
///
/// See also:
///
/// * [ScheduleTask], which describes an individual task's dates and parent.
/// * [ScheduleLink], which defines a dependency between two tasks.
/// * [DependencyType], which specifies how two task endpoints are linked.
class Schedule<K> {
  /// Creates a [Schedule] from [tasks] and optional [links].
  Schedule({
    required Iterable<ScheduleTask<K>> tasks,
    Iterable<ScheduleLink<K>> links = const [],
  }) : _tasks = {for (final t in tasks) t.key: t},
       links = List.unmodifiable(links);

  final Map<K, ScheduleTask<K>> _tasks;

  /// The unmodifiable list of task dependencies.
  final List<ScheduleLink<K>> links;

  /// Returns the task with [key], or `null` if no such task exists.
  ScheduleTask<K>? operator [](K key) => _tasks[key];

  static int _day(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;

  static DateTime _date(int day) => DateTime.utc(1970, 1, 1 + day);

  // The links between two dated tasks.
  late final List<ScheduleLink<K>> _dated = [
    for (final link in links)
      if (link.from != link.to &&
          (_tasks[link.from]?.isDated ?? false) &&
          (_tasks[link.to]?.isDated ?? false))
        link,
  ];

  // Whether link holds for the tasks' dates (starts and ends by key override
  // them).
  bool _holds(ScheduleLink<K> link, Map<K, int> starts, Map<K, int> ends) {
    final a = (starts[link.from]!, ends[link.from]!);
    final b = (starts[link.to]!, ends[link.to]!);
    return switch (link.type) {
      DependencyType.finishToStart => b.$1 >= a.$2 + 1 + link.lag,
      DependencyType.startToStart => b.$1 >= a.$1 + link.lag,
      DependencyType.finishToFinish => b.$2 >= a.$2 + link.lag,
      DependencyType.startToFinish => b.$2 >= a.$1 + link.lag,
    };
  }

  ({Map<K, int> starts, Map<K, int> ends}) _days() {
    final starts = <K, int>{};
    final ends = <K, int>{};
    for (final task in _tasks.values) {
      if (!task.isDated) continue;
      final start = _day(task.start!);
      starts[task.key] = start;
      ends[task.key] = _day(task.end!) < start ? start : _day(task.end!);
    }
    return (starts: starts, ends: ends);
  }

  /// Returns the set of dated links broken by the current task dates.
  Set<ScheduleLink<K>> conflicts() {
    final (:starts, :ends) = _days();
    return {
      for (final link in _dated)
        if (!_holds(link, starts, ends)) link,
    };
  }

  // Dated tasks in dependency order (each after the tasks it waits for);
  // tasks in a cycle come last, in no particular order.
  List<K> _order() {
    final waiting = <K, int>{};
    final next = <K, List<ScheduleLink<K>>>{};
    for (final task in _tasks.values) {
      if (task.isDated) waiting[task.key] = 0;
    }
    for (final link in _dated) {
      waiting[link.to] = waiting[link.to]! + 1;
      (next[link.from] ??= []).add(link);
    }
    final ready = [
      for (final e in waiting.entries)
        if (e.value == 0) e.key,
    ];
    final order = <K>[];
    while (ready.isNotEmpty) {
      final key = ready.removeLast();
      order.add(key);
      for (final link in next[key] ?? const <Never>[]) {
        final left = waiting[link.to] = waiting[link.to]! - 1;
        if (left == 0) ready.add(link.to);
      }
    }
    return order;
  }

  /// Returns groups of task keys whose dependencies form a cycle.
  ///
  /// Each set in the returned list is a strongly connected component of dated
  /// tasks that no finite dates can satisfy.
  List<Set<K>> cycles() {
    final selfLoops = <K>{
      for (final link in links)
        if (link.from == link.to && (_tasks[link.from]?.isDated ?? false))
          link.from,
    };
    final ordered = _order().toSet();
    final left = [
      for (final link in _dated)
        if (!ordered.contains(link.from) && !ordered.contains(link.to)) link,
    ];
    if (left.isEmpty && selfLoops.isEmpty) return const [];
    final outgoing = <K, Set<K>>{};
    for (final link in left) {
      (outgoing[link.from] ??= {}).add(link.to);
      outgoing.putIfAbsent(link.to, () => {});
    }
    for (final loopKey in selfLoops) {
      outgoing.putIfAbsent(loopKey, () => {});
    }
    var nextIndex = 0;
    final indexOf = <K, int>{};
    final lowLink = <K, int>{};
    final stack = <K>[];
    final onStack = <K>{};
    final groups = <Set<K>>[];

    for (final start in outgoing.keys) {
      if (indexOf.containsKey(start)) continue;
      final callStack = <(K, Iterator<K>)>[];
      void enter(K v) {
        final vIndex = nextIndex++;
        indexOf[v] = vIndex;
        lowLink[v] = vIndex;
        stack.add(v);
        onStack.add(v);
        callStack.add((v, outgoing[v]!.iterator));
      }

      enter(start);
      while (callStack.isNotEmpty) {
        final (v, iter) = callStack.last;
        if (iter.moveNext()) {
          final w = iter.current;
          final wIndex = indexOf[w];
          if (wIndex == null) {
            enter(w);
          } else if (onStack.contains(w)) {
            if (wIndex < lowLink[v]!) lowLink[v] = wIndex;
          }
        } else {
          callStack.removeLast();
          if (lowLink[v] == indexOf[v]) {
            final component = <K>{};
            while (true) {
              final w = stack.removeLast();
              onStack.remove(w);
              component.add(w);
              if (w == v) break;
            }
            if (component.length > 1 || selfLoops.contains(v)) {
              groups.add(component);
            }
          }
          if (callStack.isNotEmpty) {
            final parent = callStack.last.$1;
            final vLow = lowLink[v]!;
            if (vLow < lowLink[parent]!) lowLink[parent] = vLow;
          }
        }
      }
    }
    return groups;
  }

  /// Computes updated dates that satisfy every non-cyclic dependency.
  ///
  /// Tasks shift later (never earlier) while preserving their duration; only
  /// moved tasks are included in the returned map. Tasks in [pinned] are not
  /// moved, leaving any links broken by their fixed dates unresolved.
  Map<K, ScheduleDates> resolve({Set<K> pinned = const {}}) {
    final (:starts, :ends) = _days();
    final into = <K, List<ScheduleLink<K>>>{};
    for (final link in _dated) {
      (into[link.to] ??= []).add(link);
    }
    final moved = <K>{};
    for (final key in _order()) {
      if (pinned.contains(key)) continue;
      final length = ends[key]! - starts[key]!;
      var start = starts[key]!;
      for (final link in into[key] ?? const <Never>[]) {
        final a = (starts[link.from]!, ends[link.from]!);
        final earliest = switch (link.type) {
          DependencyType.finishToStart => a.$2 + 1 + link.lag,
          DependencyType.startToStart => a.$1 + link.lag,
          DependencyType.finishToFinish => a.$2 + link.lag - length,
          DependencyType.startToFinish => a.$1 + link.lag - length,
        };
        if (earliest > start) start = earliest;
      }
      if (start != starts[key]) {
        starts[key] = start;
        ends[key] = start + length;
        moved.add(key);
      }
    }
    return {
      for (final key in moved)
        key: (start: _date(starts[key]!), end: _date(ends[key]!)),
    };
  }

  /// Returns the tasks and links that determine the end date of the plan.
  ///
  /// Any delay to a critical task or link pushes back the overall end date.
  /// See [slack] for the number of days each dated task can slip before
  /// delaying the plan.
  ({Set<K> tasks, Set<ScheduleLink<K>> links}) criticalPath() {
    final latest = _latestEnds();
    final (:starts, :ends) = _days();
    final tasks = {
      for (final e in latest.entries)
        if (e.value - ends[e.key]! <= 0) e.key,
    };
    final critical = <ScheduleLink<K>>{};
    for (final link in _dated) {
      if (!tasks.contains(link.from) || !tasks.contains(link.to)) continue;
      // Tight: the link alone sets the first task's latest end.
      if (_latestEndBy(link, latest, starts, ends) == latest[link.from]) {
        critical.add(link);
      }
    }
    return (tasks: tasks, links: critical);
  }

  /// Returns the number of days each dated task can slip without delaying the
  /// plan's end date.
  Map<K, int> slack() {
    final latest = _latestEnds();
    final ends = _days().ends;
    return {for (final e in latest.entries) e.key: e.value - ends[e.key]!};
  }

  int _latestEndBy(
    ScheduleLink<K> link,
    Map<K, int> latest,
    Map<K, int> starts,
    Map<K, int> ends,
  ) {
    final length = ends[link.from]! - starts[link.from]!;
    final latestEnd = latest[link.to]!;
    final latestStart = latestEnd - (ends[link.to]! - starts[link.to]!);
    return switch (link.type) {
      DependencyType.finishToStart => latestStart - 1 - link.lag,
      DependencyType.startToStart => latestStart - link.lag + length,
      DependencyType.finishToFinish => latestEnd - link.lag,
      DependencyType.startToFinish => latestEnd - link.lag + length,
    };
  }

  // The latest each dated task may end without moving the plan's end.
  Map<K, int> _latestEnds() {
    final (:starts, :ends) = _days();
    if (ends.isEmpty) return {};
    final planEnd = ends.values.reduce((a, b) => a > b ? a : b);
    final out = <K, List<ScheduleLink<K>>>{};
    for (final link in _dated) {
      (out[link.from] ??= []).add(link);
    }
    final latest = <K, int>{};
    final order = _order();
    for (final key in order.reversed) {
      var end = planEnd;
      for (final link in out[key] ?? const <Never>[]) {
        if (!latest.containsKey(link.to)) continue;
        final by = _latestEndBy(link, latest, starts, ends);
        if (by < end) end = by;
      }
      latest[key] = end;
    }
    return latest;
  }

  /// Computes rolled-up date spans for parent tasks from their descendants.
  ///
  /// Each parent spans from the earliest descendant start to the latest
  /// descendant end recursively. A parent that already has its own dates is
  /// included only when [overrideDated] is `true`.
  Map<K, ScheduleDates> rollUp({bool overrideDated = false}) {
    final children = <K, List<K>>{};
    for (final task in _tasks.values) {
      final parent = task.parent;
      if (parent != null && parent != task.key) {
        (children[parent] ??= []).add(task.key);
      }
    }
    final spans = <K, (int, int)?>{};
    final visiting = <K>{};
    (int, int)? span(K root) {
      if (spans.containsKey(root)) return spans[root];
      final callStack = <(K, int, List<K>?, (int, int)?)>[];
      void push(K key) {
        visiting.add(key);
        final task = _tasks[key];
        final kids = children[key];
        final useKids =
            kids != null && (task == null || !task.isDated || overrideDated);
        callStack.add((key, 0, useKids ? kids : null, null));
      }

      push(root);
      while (callStack.isNotEmpty) {
        final frame = callStack.last;
        final key = frame.$1;
        final idx = frame.$2;
        final kids = frame.$3;
        var result = frame.$4;
        if (kids != null && idx < kids.length) {
          final kid = kids[idx];
          callStack[callStack.length - 1] = (key, idx + 1, kids, result);
          if (spans.containsKey(kid)) {
            final s = spans[kid];
            if (s != null) {
              result = result == null
                  ? s
                  : (
                      s.$1 < result.$1 ? s.$1 : result.$1,
                      s.$2 > result.$2 ? s.$2 : result.$2,
                    );
              callStack[callStack.length - 1] = (key, idx + 1, kids, result);
            }
          } else if (!visiting.contains(kid)) {
            push(kid);
          }
          continue;
        }
        callStack.removeLast();
        final task = _tasks[key];
        if (result == null && task != null && task.isDated) {
          result = (_day(task.start!), _day(task.end!));
        }
        visiting.remove(key);
        spans[key] = result;
        if (result != null && callStack.isNotEmpty) {
          final parent = callStack.last;
          final pRes = parent.$4;
          final merged = pRes == null
              ? result
              : (
                  result.$1 < pRes.$1 ? result.$1 : pRes.$1,
                  result.$2 > pRes.$2 ? result.$2 : pRes.$2,
                );
          callStack[callStack.length - 1] = (
            parent.$1,
            parent.$2,
            parent.$3,
            merged,
          );
        }
      }
      return spans[root];
    }

    return {
      for (final key in children.keys)
        if ((_tasks[key]?.isDated != true || overrideDated) &&
            span(key) != null)
          key: (start: _date(span(key)!.$1), end: _date(span(key)!.$2)),
    };
  }
}
