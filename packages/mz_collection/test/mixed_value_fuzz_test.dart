// Seeded, randomized tests of sorting, grouping, filtering and search over
// values of mixed and odd types: null, ints and doubles (NaN, -0.0, the
// infinities, an int beyond 2^53), text that reads like a number or
// differs only in case, dates in UTC and local time, booleans, durations
// and lists. After every random edit the controller is checked against a
// fresh controller built from the same items (the incremental patches)
// and against a plain model of the documented rules (the rules).
//
// A failure names the seed and the steps so far; rerun one seed with
// `FUZZ_SEED=<n> dart test test/mixed_value_fuzz_test.dart`.

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _M = ({
  String id,
  Object? s,
  Object? g,
  Object? h,
  Object? f,
  String? t,
});

/// The values items take: every kind of value a JSON column or a careless
/// model gives a sort, a group or a filter.
final List<Object?> _pool = [
  null,
  0,
  1,
  -1,
  2,
  10,
  // 2^53 + 1: no double holds it (parsed: a literal would not compile
  // exactly to JavaScript).
  int.parse('9007199254740993'),
  0.0,
  -0.0,
  1.0,
  1.5,
  double.nan,
  double.infinity,
  double.negativeInfinity,
  '',
  '1',
  '10',
  '9',
  'a',
  'A',
  'b',
  'root',
  'a/b',
  'é',
  DateTime.utc(2024),
  DateTime(2024),
  DateTime.utc(2024, 1, 1, 1),
  true,
  false,
  const Duration(seconds: 1),
  const [1, 'a'],
  const [10],
  const [9],
];

/// Search queries: text, digits, case and nothing.
const _queries = ['', 'a', 'A', '1', 'roo', '/', 'nan', 'zzz'];

final class _Setup {
  _Setup(int seed) {
    final r = math.Random(seed * 31 + 7);
    sorted = r.nextInt(4) != 0;
    descending = r.nextBool();
    nullsLast = r.nextBool();
    caseSensitive = r.nextInt(3) == 0;
    groupLevels = r.nextInt(3);
    groupSorted = r.nextBool();
    groupDescending = r.nextBool();
    filtered = r.nextBool();
    searched = r.nextBool();
    size = const [0, 3, 12, 40][r.nextInt(4)];
  }

  late final bool sorted;
  late bool descending;
  late final bool nullsLast;
  late final bool caseSensitive;
  late final int groupLevels;
  late final bool groupSorted;
  late final bool groupDescending;
  late final bool filtered;
  late final bool searched;
  late final int size;

  @override
  String toString() =>
      'sorted $sorted desc $descending nullsLast $nullsLast '
      'case $caseSensitive groups $groupLevels groupSorted $groupSorted '
      'groupDesc $groupDescending filtered $filtered searched $searched '
      'size $size';
}

/// The query state the fuzz changes: filter values and the search text.
final class _Query {
  Set<Object?> filterValues = {};
  String search = '';
}

final class _Managers {
  _Managers(_Setup s, _Query q) {
    sort = SortManager<_M>(
      options: [
        if (s.sorted)
          ValueSortOption<_M, Object?>(
            id: 's',
            sortIdentifier: (m) => m.s,
            nullsLast: s.nullsLast,
            caseSensitive: s.caseSensitive,
            sortOrder: s.descending
                ? SortOrder.descending
                : SortOrder.ascending,
          ),
      ],
    );
    group = GroupManager<_M>(
      options: [
        if (s.groupLevels >= 1)
          GroupOption<_M, Object?>(
            id: 'g',
            valueBuilder: (m) => m.g,
            sortOption: s.groupSorted
                ? ValueSortOption<Object?, Object?>(
                    id: 'gs',
                    sortIdentifier: (v) => v,
                    sortOrder: s.groupDescending
                        ? SortOrder.descending
                        : SortOrder.ascending,
                  )
                : null,
          ),
        if (s.groupLevels >= 2)
          GroupOption<_M, Object?>(
            id: 'h',
            valueBuilder: (m) => m.h,
            order: 1,
          ),
      ],
    );
    filter = FilterManager<_M>(
      filters: [
        Filter<_M, Object?>(
          id: 'f',
          test: (m, v) => m.f == v,
          values: s.filtered ? q.filterValues : null,
        ),
        if (s.searched)
          SearchFilter<_M>(
            valuesRetriever: (m) => [m.t, if (m.s != null) '${m.s}'],
            query: q.search,
          ),
      ],
    );
  }

  late final SortManager<_M> sort;
  late final GroupManager<_M> group;
  late final FilterManager<_M> filter;

  void dispose() {
    sort.dispose();
    group.dispose();
    filter.dispose();
  }
}

/// The rows a projection shows: 'H:<section id>' for a header, else the
/// item's id.
/// The keys of a group id, escaped as they are in it.
String _keysOf(String groupId) => [
  for (final part in groupId.split('/')) part.substring(part.indexOf(':') + 1),
].join('/');

List<String> _slots(CollectionProjection<_M> p) => [
  for (var i = 0; i < p.totalSlots; i++)
    if (p.isHeader(i))
      'H:${_keysOf(p.headerAt(i)!.groupId)}'
    else
      p.getItem(i)!.id,
];

/// The rows the documented rules give for [source] (nothing collapsed).
List<String> _model(List<_M> source, _Setup s, _Query q) {
  bool keeps(_M m) {
    if (s.filtered &&
        q.filterValues.isNotEmpty &&
        !q.filterValues.any((v) => m.f == v)) {
      return false;
    }
    if (s.searched && q.search.isNotEmpty) {
      final query = q.search.toLowerCase();
      final texts = [m.t, if (m.s != null) '${m.s}'].whereType<String>();
      if (!texts.any((t) => t.toLowerCase().contains(query))) return false;
    }
    return true;
  }

  final kept = [
    for (final m in source)
      if (keeps(m)) m,
  ];
  final position = {for (var i = 0; i < kept.length; i++) kept[i].id: i};
  final display = [...kept];
  if (s.sorted) {
    int compare(_M a, _M b) {
      final c = compareSortValues(
        a.s,
        b.s,
        nullsLast: s.nullsLast,
        caseSensitive: s.caseSensitive,
      );
      final directed = s.descending ? -c : c;
      return directed != 0 ? directed : position[a.id]! - position[b.id]!;
    }

    display.sort(compare);
  }
  final rank = {for (var i = 0; i < display.length; i++) display[i].id: i};

  final out = <String>[];
  void level(List<_M> items, int depth, String? parentId) {
    if (depth >= s.groupLevels) {
      out.addAll(items.map((m) => m.id));
      return;
    }
    Object? valueOf(_M m) => depth == 0 ? m.g : m.h;
    final buckets = <String, List<_M>>{};
    final direct = <_M>[];
    for (final m in items) {
      final value = valueOf(m);
      if (value == null) {
        direct.add(m);
      } else {
        final text = value == 0
            ? '0'
            : value is double && '$value'.endsWith('.0')
            ? '$value'.substring(0, '$value'.length - 2)
            : '$value';
        (buckets[text] ??= []).add(m);
      }
    }
    var keys = buckets.keys.toList();
    if (depth == 0 && s.groupSorted) {
      // By the group value of each group's first item in display order;
      // ties by that first item's place.
      int compare(String a, String b) {
        final fa = buckets[a]!.first;
        final fb = buckets[b]!.first;
        final c = compareSortValues(valueOf(fa), valueOf(fb));
        final directed = s.groupDescending ? -c : c;
        return directed != 0 ? directed : rank[fa.id]! - rank[fb.id]!;
      }

      keys.sort(compare);
    } else {
      // First appearance in source order.
      int first(String key) =>
          buckets[key]!.map((m) => position[m.id]!).reduce(math.min);
      keys = keys..sort((a, b) => first(a) - first(b));
    }
    for (final key in keys) {
      final escaped = key.replaceAll('%', '%25').replaceAll('/', '%2F');
      final id = parentId == null ? escaped : '$parentId/$escaped';
      out.add('H:$id');
      level(buckets[key]!, depth + 1, id);
    }
    out.addAll(direct.map((m) => m.id));
  }

  level(display, 0, null);
  return out;
}

void _fuzz(int seed, {required int steps}) {
  final s = _Setup(seed);
  final q = _Query();
  final r = math.Random(seed);
  Object? value() => _pool[r.nextInt(_pool.length)];
  // A small id space: adds collide with existing keys.
  String id() => 'k${r.nextInt(math.max(4, s.size * 2))}';
  _M item([String? key]) => (
    id: key ?? id(),
    s: value(),
    g: value(),
    h: r.nextBool() ? null : value(),
    f: value(),
    t: r.nextBool() ? null : '${value()}',
  );
  if (s.filtered) {
    q.filterValues = {for (var i = r.nextInt(3); i >= 0; i--) value()};
  }
  if (s.searched) q.search = _queries[r.nextInt(_queries.length)];

  final m = _Managers(s, q);
  final controller = CollectionController<_M>(
    keyOf: (x) => x.id,
    sort: m.sort,
    group: m.group,
    filter: m.filter,
  );
  // The model's source order: the controller's, edit by edit.
  final source = <_M>[];
  void addAll(List<_M> items) {
    controller.addAll(items);
    final seen = {for (final x in source) x.id};
    for (final x in items) {
      if (seen.add(x.id)) source.add(x);
    }
  }

  addAll([for (var i = 0; i < s.size; i++) item()]);
  final projection = CollectionProjection<_M>(controller: controller);
  final log = <String>[];
  String why() => 'seed $seed, $s\n${log.join('\n')}';

  void check() {
    expect(
      [for (final x in controller.sourceItems) x.id],
      [for (final x in source) x.id],
      reason: 'source order\n${why()}',
    );
    final fresh = _Managers(s, q);
    final oracle = CollectionController<_M>(
      keyOf: (x) => x.id,
      sort: fresh.sort,
      group: fresh.group,
      filter: fresh.filter,
    )..addAll(source);
    final oracleProjection = CollectionProjection<_M>(controller: oracle);
    final expected = _model(source, s, q);
    expect(_slots(oracleProjection), expected, reason: 'rules\n${why()}');
    // Collapsed sections hide their rows: compare with everything open.
    for (final node in controller.root.descendants().skip(1).toList()) {
      if (node.isCollapsed) controller.setExpanded(node.id, expanded: true);
    }
    expect(_slots(projection), expected, reason: 'patches\n${why()}');
    oracleProjection.dispose();
    oracle.dispose();
    fresh.dispose();
  }

  check();
  for (var step = 0; step < steps; step++) {
    String pick() =>
        source.isEmpty ? id() : source[r.nextInt(source.length)].id;
    switch (r.nextInt(12)) {
      case 0:
        final x = item();
        log.add('add $x');
        if (controller.add(x)) source.add(x);
      case 1:
        final items = [for (var i = r.nextInt(4); i >= 0; i--) item()];
        log.add('addAll $items');
        addAll(items);
      case 2:
        final k = pick();
        log.add('remove $k');
        controller.remove(k);
        source.removeWhere((x) => x.id == k);
      case 3:
        final x = item(pick());
        log.add('update $x');
        controller.update(x.id, (_) => x);
        final at = source.indexWhere((y) => y.id == x.id);
        if (at >= 0) source[at] = x;
      case 4:
        final items = [
          for (var i = r.nextInt(4); i >= 0; i--)
            item(r.nextBool() ? pick() : null),
        ];
        log.add('upsertAll $items');
        controller.upsertAll(items);
        // The last of a key wins; a new key is added at the end.
        for (final x in items) {
          final at = source.indexWhere((y) => y.id == x.id);
          if (at >= 0) {
            source[at] = x;
          } else {
            source.add(x);
          }
        }
      case 5:
        final ks = {for (var i = r.nextInt(3); i >= 0; i--) pick()};
        log.add('removeAll $ks');
        controller.removeAll(ks);
        source.removeWhere((x) => ks.contains(x.id));
      case 6:
        if (!s.sorted) continue;
        s.descending = !s.descending;
        log.add('descending ${s.descending}');
        m.sort['s']!.sortOrder = s.descending
            ? SortOrder.descending
            : SortOrder.ascending;
      case 7:
        if (!s.filtered) continue;
        final v = value();
        final filter = m.filter['f']! as Filter<_M, Object?>;
        log.add('toggle filter value $v');
        filter.toggle(v);
        q.filterValues = filter.values.toSet();
      case 8:
        if (!s.searched) continue;
        q.search = _queries[r.nextInt(_queries.length)];
        log.add('search "${q.search}"');
        (m.filter['search']! as SearchFilter<_M>).query = q.search;
      case 9:
        final items = [for (var i = r.nextInt(5); i >= 0; i--) item()];
        log.add('replaceAll $items');
        controller.replaceAll(items);
        // The last of a key wins, at the place of its first.
        final next = <String, _M>{};
        for (final x in items) {
          next[x.id] = x;
        }
        source
          ..clear()
          ..addAll(next.values);
      case 10:
        if (source.isEmpty) continue;
        final from = r.nextInt(source.length);
        final to = r.nextInt(source.length);
        log.add('move $from $to');
        controller.move(from, to);
        source.insert(to, source.removeAt(from));
      default:
        final nodes = controller.root.descendants().skip(1).toList();
        if (nodes.isEmpty) continue;
        final node = nodes[r.nextInt(nodes.length)];
        // A key with a `/` can spell a nested section's id: an id that
        // names two sections finds one of them (see GroupOption.keyBuilder).
        if (nodes.where((n) => n.id == node.id).length > 1) continue;
        log.add('collapse ${node.id}');
        controller.setExpanded(node.id, expanded: false);
        expect(
          node.isCollapsed,
          isTrue,
          reason: 'the section ${node.id} collapses\n${why()}',
        );
        expect(
          controller.root.isCollapsed,
          isFalse,
          reason: 'the root stays open\n${why()}',
        );
    }
    try {
      check();
    } on TestFailure {
      rethrow;
    } on Object catch (error, stack) {
      fail('$error\n$stack\n${why()}');
    }
  }
  projection.dispose();
  controller.dispose();
  m.dispose();
}

void main() {
  test('compareSortValues orders the value pool in one total order', () {
    int cmp(Object? a, Object? b) => compareSortValues(a, b).sign;
    for (final a in _pool) {
      expect(cmp(a, a), 0, reason: '$a with itself');
      for (final b in _pool) {
        expect(cmp(a, b), -cmp(b, a), reason: '$a and $b');
        for (final c in _pool) {
          if (cmp(a, b) <= 0 && cmp(b, c) <= 0) {
            expect(cmp(a, c), lessThanOrEqualTo(0), reason: '$a, $b, $c');
          }
        }
      }
    }
  });

  test('mixed values through sort, group, filter and search', () {
    for (final seed in fuzzSeeds(300)) {
      _fuzz(seed, steps: 40);
    }
  });
}
