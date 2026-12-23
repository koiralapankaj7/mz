// Which groups and branches are open does not depend on how the data and
// the changes came: after every random step the collection shows what a new
// one shows that got all the data at once and then the same choices.
//
// A failure names the seed and the steps so far; rerun one seed with
// `FUZZ_SEED=<n> dart test test/expansion_fuzz_test.dart`.

import 'dart:convert';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String id, String g, String h, String? parent, int n});

enum _Shape { flat, nested, multi, tree, groupedTree }

enum _Loading { paged, single, snapshots }

/// What the user did that decides what is open: a choice, or a filter that
/// opens the branches of its matches.
typedef _Choice = void Function(_Collection c);

/// A collection of one shape with its managers.
final class _Collection {
  _Collection(this.shape, int seed, {DataLoader<_R>? loader}) {
    final r = math.Random(seed * 31 + 7);
    final sorted = r.nextBool();
    ValueSortOption<String, String>? order(String id) => sorted
        ? ValueSortOption<String, String>(id: id, sortIdentifier: (v) => v)
        : null;
    final startCollapsed = r.nextInt(3) == 0;
    group = GroupManager<_R>(
      options: [
        if (shape == _Shape.multi)
          GroupOption<_R, String>.multi(
            id: 'g',
            valuesBuilder: (x) => {x.g, x.h},
            collapsed: startCollapsed,
            sortOption: order('gs'),
          )
        else if (shape != _Shape.tree)
          GroupOption<_R, String>(
            id: 'g',
            valueBuilder: (x) => x.g,
            collapsed: startCollapsed,
            sortOption: order('gs'),
          ),
        if (shape != _Shape.tree)
          GroupOption<_R, String>(
            id: 'h',
            order: 1,
            valueBuilder: (x) => x.h,
            sortOption: order('hs'),
          )..enabled = shape == _Shape.nested,
      ],
    );
    controller = CollectionController<_R>(
      keyOf: (x) => x.id,
      parentKeyOf: shape == _Shape.tree || shape == _Shape.groupedTree
          ? (x) => x.parent
          : null,
      treeInGroups: shape == _Shape.groupedTree,
      initiallyExpanded: r.nextBool(),
      group: group,
      sort: sort,
      filter: filter,
      dataLoader: loader,
    );
  }

  final _Shape shape;
  late final optionIds = [
    if (shape != _Shape.tree) ...['g', 'h'],
  ];
  late final GroupManager<_R> group;
  final sort = SortManager<_R>(
    options: [ValueSortOption<_R, int>(id: 'n', sortIdentifier: (x) => x.n)],
    currentOptionIndex: -1,
  );
  final filter = FilterManager<_R>(
    filters: [Filter<_R, int>(id: 'min', test: (x, v) => x.n >= v)],
  );
  late final CollectionController<_R> controller;

  void sortBy(SortOrder? order) {
    sort.clearSorts();
    if (order == null) return;
    sort['n']!.sortOrder = order;
    sort.setCurrent(sort['n']);
  }

  void filterBy(int? min) {
    filter['min']!.clear();
    if (min != null) filter['min']!.add(min);
  }

  /// The ids of the groups and tree items there are.
  Set<String> get ids => {
    for (final node in controller.root.descendants())
      if (node.hasParent) node.id,
    if (controller.isGroupedTree)
      for (final item in controller.items) item.id,
  };

  /// The headers and rows shown, and every group and branch with whether it
  /// is open.
  List<String> show([CollectionProjection<_R>? kept]) {
    final p = kept ?? CollectionProjection<_R>(controller: controller);
    final out = [
      for (var i = 0; i < p.totalSlots; i++)
        if (p.isHeader(i)) '[${p.headerIdAt(i)}]' else p.getItem(i)!.id,
      '--',
      ...[
        for (final id in ids) '$id ${controller.isExpanded(id)}',
      ]..sort(),
    ];
    if (kept == null) p.dispose();
    return out;
  }

  void dispose() {
    controller.dispose();
    group.close();
    sort.close();
    filter.close();
  }
}

Future<void> _run(int seed) async {
  final r = math.Random(seed);
  final shape = _Shape.values[seed % _Shape.values.length];
  final loading =
      _Loading.values[seed ~/ _Shape.values.length % _Loading.values.length];

  final steps = <String>[];

  // Groups share their names with items and with groups of the other option.
  _R row(String id) => (
    id: id,
    g: '${r.nextInt(4)}',
    h: '${r.nextInt(3)}',
    parent: id != '0' && r.nextInt(3) > 0
        ? '${r.nextInt(int.parse(id))}'
        : null,
    n: r.nextInt(6),
  );
  final coming = [for (var i = 0; i < 14; i++) row('$i')]..shuffle(r);
  final loaded = <_R>[];
  List<_R> take() {
    final page = coming.take(1 + r.nextInt(4)).toList();
    coming.removeRange(0, page.length);
    loaded.addAll(page);
    return page;
  }

  final c = _Collection(
    shape,
    seed,
    loader: loading != _Loading.paged
        ? null
        : (_) async => PageResponse(
            items: take(),
            nextToken: coming.isEmpty
                ? const EndToken()
                : PageToken.offset(loaded.length),
          ),
  );
  final controller = c.controller;
  final kept = CollectionProjection<_R>(controller: controller);

  var choices = <_Choice>[];
  int? min;
  SortOrder? order;
  final seen = <String>{};
  ({
    CollectionSnapshot state,
    List<_Choice> choices,
    int? min,
    SortOrder? order,
    Map<String, bool> enabled,
  })?
  saved;

  Map<String, bool> enabled() => {
    for (final id in c.optionIds) id: c.group[id]!.enabled,
  };

  void setFilter(int? value) {
    if (value == min) return;
    steps.add('filter $value');
    min = value;
    c.filterBy(value);
    choices.add((x) => x.filterBy(value));
  }

  void choose() {
    switch (r.nextInt(8)) {
      case 0:
        final expanded = r.nextBool();
        steps.add('all $expanded');
        controller.setAllExpanded(expanded: expanded);
        choices.add((x) => x.controller.setAllExpanded(expanded: expanded));
      case 1:
        final level = r.nextInt(4);
        steps.add('level $level');
        controller.collapseToLevel(level);
        choices.add((x) => x.controller.collapseToLevel(level));
      default:
        if (seen.isEmpty) return;
        final id = seen.elementAt(r.nextInt(seen.length));
        final expanded = !controller.isExpanded(id);
        steps.add('$id $expanded');
        controller.setExpanded(id, expanded: expanded);
        choices.add((x) => x.controller.setExpanded(id, expanded: expanded));
    }
  }

  void query() {
    switch (r.nextInt(3)) {
      case 0:
        order = [
          null,
          SortOrder.ascending,
          SortOrder.descending,
        ][r.nextInt(3)];
        steps.add('sort $order');
        c.sortBy(order);
      case 1:
        setFilter(r.nextInt(3) == 0 ? null : r.nextInt(6));
      default:
        if (c.optionIds.isEmpty) return;
        final option = c.group[c.optionIds[r.nextInt(2)]]!;
        steps.add('regroup ${option.id}');
        option.enabled = !option.enabled;
    }
  }

  void edit() {
    if (loaded.isEmpty) return;
    final at = r.nextInt(loaded.length);
    final old = loaded[at];
    if (r.nextInt(3) == 0) {
      steps.add('remove ${old.id}');
      loaded.removeAt(at);
      coming.add(old);
      controller.remove(old.id);
    } else {
      final next = row(old.id);
      steps.add('update $next');
      loaded[at] = next;
      controller.update(old.id, (_) => next);
    }
  }

  Future<void> load() async {
    if (coming.isEmpty) return;
    steps.add('load');
    switch (loading) {
      case _Loading.paged:
        await controller.load();
      case _Loading.single:
        take().forEach(controller.add);
      case _Loading.snapshots:
        take();
        controller.replaceAll([...loaded]);
    }
  }

  void restore() {
    final from = saved;
    if (from == null || r.nextBool()) {
      steps.add('capture');
      final state = controller.captureState();
      saved = (
        state: CollectionSnapshot(
          filter: state.filter,
          sort: state.sort,
          group: state.group,
          collapse: r.nextBool()
              ? CollapseSnapshot.fromJson(
                  jsonDecode(jsonEncode(state.collapse!.toJson()))
                      as Map<String, dynamic>,
                )
              : CollapseSnapshot.fromQueryString(
                  state.collapse!.toQueryString(),
                ),
        ),
        choices: [...choices],
        min: min,
        order: order,
        enabled: enabled(),
      );
    } else {
      steps.add('restore');
      controller.restoreState(from.state);
      min = from.min;
      order = from.order;
      // The filter opens the branches of its matches again; what the user
      // chose under it is part of the state.
      choices = [
        (x) => x.filterBy(null),
        for (final choice in from.choices)
          (x) {
            choice(x);
            x.filterBy(null);
          },
        (x) => x.filterBy(from.min),
      ];
    }
  }

  List<String> expected() {
    final all = _Collection(shape, seed)..controller.addAll(loaded);
    for (final MapEntry(:key, :value) in enabled().entries) {
      all.group[key]!.enabled = value;
    }
    all.sortBy(order);
    for (final choice in choices) {
      choice(all);
    }
    final shown = all.show();
    all.dispose();
    return shown;
  }

  for (var step = 0; step < 30; step++) {
    switch (r.nextInt(12)) {
      case < 3:
        await load();
      case < 6:
        choose();
      case < 8:
        query();
      case 8:
        edit();
      case 9:
        restore();
      default:
        steps.add('batch(');
        controller.batch(() {
          for (var i = 0; i < 3; i++) {
            [choose, query, edit][r.nextInt(3)]();
          }
        });
        steps.add(')');
    }
    seen.addAll(c.ids);
    final reason =
        'seed $seed, ${shape.name}, ${loading.name}, after\n'
        '${steps.join('\n')}';
    expect(c.show(kept), expected(), reason: reason);
  }
  kept.dispose();
  c.dispose();
}

void main() {
  test('what is open does not depend on the order of loading, queries and '
      'edits', () async {
    for (final seed in fuzzSeeds(300)) {
      await _run(seed);
    }
  });
}
