// Property test: a CollectionSnapshot round-trips under every combination
// of filter, search, sort, grouping, selection, collapse and pagination
// state, restored in place, into a fresh controller, into a controller in
// another state, and through JSON and query strings.

import 'dart:convert';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({
  String id,
  String? parent,
  String tag,
  int n,
  double price,
  bool flag,
  String name,
});

const _tags = ['red', 'green', 'blue', 'a b&c=d'];
const _names = ['Ada', 'Bob', 'Çelik', 'Zoë', 'émile', 'ünal', '李'];

List<_R> _rows(math.Random random, {required bool tree}) {
  final rows = <_R>[];
  for (var i = 0; i < 40; i++) {
    final parent = tree && i >= 5 ? rows[random.nextInt(i ~/ 2 + 1)].id : null;
    rows.add((
      id: 'k$i',
      parent: parent,
      tag: _tags[random.nextInt(_tags.length)],
      n: random.nextInt(5),
      price: random.nextInt(4) / 2,
      flag: random.nextBool(),
      name: _names[random.nextInt(_names.length)],
    ));
  }
  return rows;
}

/// One controller with every manager; `sliced` rebuilds in slices.
class _Setup {
  _Setup(List<_R> rows, {required bool tree, required bool sliced}) {
    tag = Filter<_R, String>(id: 'tag', test: (r, v) => r.tag == v);
    n = Filter<_R, int>(id: 'n', test: (r, v) => r.n == v);
    price = Filter<_R, double>(id: 'price', test: (r, v) => r.price == v);
    flag = Filter<_R, bool>(
      id: 'flag',
      test: (r, v) => r.flag == v,
      singleSelect: true,
    );
    search = SearchFilter<_R>(valuesRetriever: (r) => [r.name]);
    sortN = ValueSortOption<_R, int>(id: 'sn', sortIdentifier: (r) => r.n);
    sortName = ValueSortOption<_R, String>(
      id: 'sname',
      sortIdentifier: (r) => r.name,
    );
    sortPrice = ValueSortOption<_R, double>(
      id: 'sprice',
      sortIdentifier: (r) => r.price,
    );
    groupTag = GroupOption<_R, String>(id: 'gtag', valueBuilder: (r) => r.tag);
    groupFlag = GroupOption<_R, bool>(
      id: 'gflag',
      valueBuilder: (r) => r.flag,
      order: 1,
    );
    filter = FilterManager<_R>(filters: [tag, n, price, flag, search]);
    sort = SortManager<_R>(options: [sortN, sortName, sortPrice]);
    group = GroupManager<_R>(options: [groupTag, groupFlag]);
    controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: tree ? (r) => r.parent : null,
      filter: filter,
      sort: sort,
      group: tree ? null : group,
      sliceThreshold: sliced ? 10 : null,
      sliceBudget: Duration.zero,
    )..addAll(rows);
    controller.settle();
  }

  late final Filter<_R, String> tag;
  late final Filter<_R, int> n;
  late final Filter<_R, double> price;
  late final Filter<_R, bool> flag;
  late final SearchFilter<_R> search;
  late final ValueSortOption<_R, int> sortN;
  late final ValueSortOption<_R, String> sortName;
  late final ValueSortOption<_R, double> sortPrice;
  late final GroupOption<_R, String> groupTag;
  late final GroupOption<_R, bool> groupFlag;
  late final FilterManager<_R> filter;
  late final SortManager<_R> sort;
  late final GroupManager<_R> group;
  late final CollectionController<_R> controller;

  void dispose() {
    controller.dispose();
    filter.close();
    sort.close();
    group.close();
  }

  /// Puts every manager in a random state.
  void scramble(math.Random random) {
    for (final f in [tag, n, price, flag]) {
      f.clear();
    }
    for (final v in _tags) {
      if (random.nextInt(4) == 0) tag.add(v);
    }
    for (var v = 0; v < 5; v++) {
      if (random.nextInt(5) == 0) n.add(v);
    }
    if (random.nextInt(4) == 0) price.add(random.nextInt(4) / 2);
    if (random.nextInt(4) == 0) flag.add(random.nextBool());
    search.query = ['', '', 'a', 'Zo', 'ü', '李'][random.nextInt(6)];

    sort.clearSorts();
    final options = [sortN, sortName, sortPrice]..shuffle(random);
    for (final option in options.take(random.nextInt(4))) {
      sort.add(option);
      option.sortOrder =
          SortOrder.values[random.nextInt(SortOrder.values.length)];
    }

    groupTag.enabled = random.nextBool();
    groupFlag.enabled = random.nextBool();
    if (random.nextBool()) {
      groupTag.order = 1;
      groupFlag.order = 0;
    } else {
      groupTag.order = 0;
      groupFlag.order = 1;
    }
    controller.settle();

    controller.selection.clear();
    for (final row in controller.sourceItems) {
      if (random.nextInt(5) == 0) controller.selection.select(row.id);
    }
    for (final node in controller.root.descendants().toList()) {
      if (node.id == 'root') continue;
      if (random.nextInt(3) == 0) {
        controller.setExpanded(node.id, expanded: !node.isCollapsed);
      }
    }
    controller.pagination.restoreState(
      PaginationSnapshot.fromOffsets({
        if (random.nextBool()) 'trailing': random.nextInt(5) * 20,
      }),
    );
  }

  /// Everything a snapshot should carry, read from the live objects.
  Map<String, Object?> observe() => {
    'filters': {
      for (final f in [tag, n, price, flag, search])
        f.id: f.values.map((v) => '$v:${v.runtimeType}').toSet(),
    },
    'sorts': [
      for (final s in sort.activeSorts) '${s.id}:${s.sortOrder.name}',
    ],
    // A tree ignores grouping; a query string keeps only the group order.
    if (controller.group != null)
      'groups': [for (final g in group.options) g.id],
    'selection': controller.selection.captureState().keys,
    'collapsed': {
      for (final node in controller.root.descendants())
        if (node.isCollapsed) node.id,
    },
    'pagination': controller.pagination.captureState().offsets,
    'rows': _rowsOf(controller),
  };
}

List<String> _rowsOf(CollectionController<_R> controller) {
  final projection = CollectionProjection<_R>(controller: controller);
  try {
    return [
      for (var i = 0; i < projection.totalSlots; i++)
        if (projection.isHeader(i))
          'H:${projection.headerAt(i)!.groupId}@${projection.depthAt(i)}'
        else
          '${projection.getItem(i)!.id}@${projection.depthAt(i)}',
    ];
  } finally {
    projection.dispose();
  }
}

void _expectState(
  Map<String, Object?> actual,
  Map<String, Object?> expected,
  String how,
) {
  for (final key in expected.keys) {
    expect(actual[key], expected[key], reason: '$key $how');
  }
}

void main() {
  for (final (tree, sliced) in [
    (false, false),
    (false, true),
    (true, false),
    (true, true),
  ]) {
    final mode = '${tree ? 'tree' : 'grouped list'}${sliced ? ', sliced' : ''}';
    for (final seed in fuzzSeeds(60)) {
      test('snapshot round trip, $mode, seed $seed', () {
        final random = math.Random(seed);
        final rows = _rows(random, tree: tree);
        final a = _Setup(rows, tree: tree, sliced: sliced);
        final b = _Setup(rows, tree: tree, sliced: sliced);
        addTearDown(a.dispose);
        addTearDown(b.dispose);
        a.scramble(random);
        final state = a.observe();
        final snapshot = a.controller.captureState();

        // In place.
        a.controller
          ..restoreState(snapshot)
          ..settle();
        _expectState(a.observe(), state, 'restored in place');
        expect(a.controller.captureState(), snapshot);

        // Into another controller in another state, directly and through
        // JSON and a query string.
        final restored = {
          'direct': snapshot,
          'json': CollectionSnapshot.fromJson(
            jsonDecode(jsonEncode(snapshot.toJson())) as Map<String, dynamic>,
          ),
          'query string': CollectionSnapshot.fromQueryString(
            snapshot.toQueryString(),
          ),
        };
        for (final MapEntry(key: how, value: copy) in restored.entries) {
          b.scramble(random);
          b.controller
            ..restoreState(copy)
            ..settle();
          _expectState(b.observe(), state, 'restored $how');
          expect(b.controller.captureState(), snapshot, reason: how);
        }
      });
    }
  }
}
