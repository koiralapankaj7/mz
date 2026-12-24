// Which groups and branches are open is what the user, the app and restored
// states decided, however the data and the changes came: after every random
// step the collection shows the rows that a model of the rules expects.
//
// The model never asks the library: it has its own list of rows and its own
// record. It says which rows are shown, not their order, which expansion has
// no part in; a restore must not change the order either.
//
// A failure names the seed and the steps so far; rerun one seed with
// `FUZZ_SEED=<n> dart test test/expansion_fuzz_test.dart`.

import 'dart:convert';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String id, String? g, String? h, String? parent, int n});

enum _Shape {
  flat,
  nested,
  multi,
  tree,
  groupedTree,
  multiTree;

  bool get isMulti => this == multi || this == multiTree;
  bool get isGroupedTree => this == groupedTree || this == multiTree;
}

enum _Loading { paged, single, snapshots }

// Item and group keys that are also written like group ids, or like the old
// ids of nested groups.
const List<String> _itemKeys = [
  ...['0', '1', 'g:1', 'a/b', 'h:1', '5', 'g:1/h:1', 'g:a%2Fb', 'b', '%', '10'],
  ...['g:g:1', 'h:a', 'epic:1'],
];
const _groupKeys = ['1', 'a', 'b', 'a/b', 'g:1', '%', 'a/b/1'];

/// A group: the option and key of every level, outermost first.
typedef _Path = List<(String, String)>;

String _idOf(_Path path) => [
  for (final (option, key) in path)
    '$option:${key.replaceAll('%', '%25').replaceAll('/', '%2F')}',
].join('/');

String _oldIdOf(_Path path) => [for (final (_, key) in path) key].join('/');

/// What was decided: for everything down to a level, and one by one.
final class _Record {
  int? base;
  Map<String, bool> groups = {};
  Map<String, bool> branches = {};

  /// Decisions by ids without a version, and the grouping they are for: the
  /// first there is, with the levels added to it since.
  Map<String, bool> old = {};
  List<String>? oldGrouping;

  /// [oldGrouping] before the batch in progress.
  List<String>? settledGrouping;

  /// The branches decided under the filter; null for all of them.
  Set<String>? decided = {};

  _Record copy() => _Record()
    ..base = base
    ..groups = {...groups}
    ..branches = {...branches}
    ..old = {...old}
    ..oldGrouping = oldGrouping
    ..settledGrouping = settledGrouping
    ..decided = decided == null ? null : {...decided!};
}

const int _all = 1 << 30;

final class _Model {
  _Model(
    this.shape, {
    required this.groupsStartOpen,
    required this.branchesStartOpenTo,
  });

  final _Shape shape;
  final bool groupsStartOpen;
  final int branchesStartOpenTo;

  List<_R> loaded = [];
  Map<String, bool> enabled = {};
  int? min;
  _Record record = _Record();

  bool get hasTree => shape == _Shape.tree || shape.isGroupedTree;

  List<String> get grouping => [
    for (final MapEntry(:key, :value) in enabled.entries)
      if (value) key,
  ];

  bool get showsTree => hasTree && grouping.isEmpty;

  /// A batch is one change of the grouping, [settled] when it ends.
  void regrouped({required bool settled}) {
    if (record.old.isEmpty) return;
    final first = record.settledGrouping;
    record.oldGrouping =
        grouping.isNotEmpty &&
            (first == null ||
                '${grouping.join('/')}/'.startsWith('${first.join('/')}/'))
        ? grouping
        : first;
    if (settled) record.settledGrouping = record.oldGrouping;
  }

  void filterBy(int? value) {
    min = value;
    record.decided = {};
  }

  void setAll(int level) {
    record = _Record()
      ..base = level
      ..decided = min == null ? {} : null;
  }

  void setGroup(_Path path, bool open) => record.groups[_idOf(path)] = open;

  void setBranch(String key, bool open) {
    record.branches[key] = open;
    if (min != null) record.decided?.add(key);
  }

  static bool _reaches(int limit, int depth) => depth <= limit;

  bool isGroupOpen(_Path path) {
    if (record.groups[_idOf(path)] case final choice?) return choice;
    if (record.oldGrouping case final options?) {
      final own = [for (final (option, _) in path) option];
      final named =
          record.old[_idOf(path)] ??
          (own.length <= options.length &&
                  own.join(',') == options.take(own.length).join(',')
              ? record.old[_oldIdOf(path)]
              : null);
      if (named != null) return named;
    }
    if (record.base case final base?) return _reaches(base, path.length);
    return path.last.$1 != 'g' || groupsStartOpen;
  }

  bool isBranchOpen(
    String key, {
    required int groups,
    required int level,
    bool filtered = true,
  }) {
    if (showsTree &&
        filtered &&
        min != null &&
        !(record.decided?.contains(key) ?? true)) {
      return true;
    }
    if (record.branches[key] case final choice?) return choice;
    if (record.base case final base?) return _reaches(base, groups + level);
    return _reaches(branchesStartOpenTo, level);
  }

  /// The groups that hold [item] by itself.
  List<_Path> groupsOf(_R item, [List<String>? options]) {
    var paths = <_Path>[[]];
    final done = <_Path>[];
    for (final option in options ?? grouping) {
      final keys = option == 'h'
          ? {?item.h}
          : {?item.g, if (shape.isMulti) ?item.h};
      if (keys.isEmpty) return [...done, ...paths];
      paths = [
        for (final path in paths)
          for (final key in keys) [...path, (option, key)],
      ];
    }
    return paths;
  }

  /// Whether [id] means an item where it could be a group's id too.
  bool namesItem(String id) {
    if (!hasTree) return false;
    if (shape == _Shape.tree) return true;
    final parts = id.split('/');
    if (!parts.every((p) => p.startsWith('g:') || p.startsWith('h:'))) {
      return true;
    }
    if (!loaded.any((item) => item.id == id)) return false;
    if (grouping.isEmpty) return true;
    final options = [for (final part in parts) part[0]];
    return !loaded.any(
      (item) => groupsOf(item, options).any((path) => _idOf(path) == id),
    );
  }

  /// The ids of the headers and rows shown, sorted, and whether each group
  /// and branch there is is open: by id, a branch with its group. With all of
  /// them when not [filtered].
  ({List<String> rows, Map<(String?, String), bool> open}) show({
    bool filtered = true,
  }) {
    final rows = <String>[];
    final open = <(String?, String), bool>{};
    final byId = {for (final item in loaded) item.id: item};
    var kept = [
      for (final item in loaded)
        if (!filtered || min == null || item.n >= min!) item,
    ];
    if (showsTree) {
      final ids = <String>{};
      for (final item in kept) {
        for (_R? up = item; up != null && ids.add(up.id);) {
          up = byId[up.parent];
        }
      }
      kept = [
        for (final item in loaded)
          if (ids.contains(item.id)) item,
      ];
    }
    final sections = <String, (_Path, Map<String, _R>)>{};
    for (final item in kept) {
      for (final path in groupsOf(item)) {
        for (var i = 1; i <= path.length; i++) {
          final outer = path.sublist(0, i);
          sections.putIfAbsent(_idOf(outer), () => (outer, {}));
        }
        sections.putIfAbsent(_idOf(path), () => (path, {})).$2[item.id] = item;
      }
    }
    for (final MapEntry(key: id, value: (path, items)) in sections.entries) {
      bool openTo(int levels) => [
        for (var i = 1; i <= levels; i++) isGroupOpen(path.sublist(0, i)),
      ].every((open) => open);
      if (path.isNotEmpty) {
        open[(null, id)] = isGroupOpen(path);
        if (openTo(path.length - 1)) rows.add('[$id]');
      }
      List<String> above(_R item) => [
        if (hasTree)
          for (var up = items[item.parent]; up != null; up = items[up.parent])
            up.id,
      ];
      for (final item in items.values) {
        final parents = above(item);
        var shown = openTo(path.length);
        for (final (i, parent) in parents.indexed) {
          final isOpen = isBranchOpen(
            parent,
            groups: path.length,
            level: parents.length - i,
            filtered: filtered,
          );
          open[(id, parent)] = isOpen;
          shown &= isOpen;
        }
        if (shown) rows.add(item.id);
      }
    }
    return (rows: rows..sort(), open: open);
  }
}

Future<void> _run(int seed) async {
  final r = math.Random(seed);
  T pick<T>(List<T> of) => of[r.nextInt(of.length)];
  final shape = _Shape.values[seed % _Shape.values.length];
  final loading =
      _Loading.values[seed ~/ _Shape.values.length % _Loading.values.length];
  final optionIds = [
    if (shape != _Shape.tree) ...['g', 'h'],
  ];

  final model = _Model(
    shape,
    groupsStartOpen: r.nextInt(3) > 0,
    // An item of several groups is open in one alone when it starts so.
    branchesStartOpenTo: pick(
      shape == _Shape.multiTree ? [1, 1, 2] : [0, 0, 1, 2, _all, _all],
    ),
  )..enabled = {for (final id in optionIds) id: id == 'g'};
  if (shape == _Shape.nested) model.enabled['h'] = true;

  // Few enough that items share more than one group with their parents.
  final groupKeys = shape == _Shape.multiTree
      ? _groupKeys.sublist(1, 3)
      : _groupKeys;
  _R row(int i) {
    final g = r.nextInt(6) == 0 ? null : pick(groupKeys);
    final h = r.nextInt(4) == 0 ? null : pick(groupKeys.take(4).toList());
    return (
      id: _itemKeys[i],
      g: g,
      // In a tree in several groups, half of the items are in both.
      h: shape != _Shape.multiTree
          ? h
          : r.nextBool()
          ? null
          : groupKeys.firstWhere((key) => key != g),
      parent: i > 0 && r.nextInt(3) > 0 ? _itemKeys[r.nextInt(i)] : null,
      n: r.nextInt(6),
    );
  }

  final coming = [for (var i = 0; i < _itemKeys.length; i++) row(i)]
    ..shuffle(r);
  List<_R> take() {
    final page = coming.take(1 + r.nextInt(4)).toList();
    coming.removeRange(0, page.length);
    model.loaded.addAll(page);
    return page;
  }

  final sorted = r.nextBool();
  ValueSortOption<String, String>? order(String id) => sorted
      ? ValueSortOption<String, String>(id: id, sortIdentifier: (v) => v)
      : null;
  final group = GroupManager<_R>(
    options: [
      if (shape.isMulti)
        GroupOption<_R, String>.multi(
          id: 'g',
          valuesBuilder: (x) => {?x.g, ?x.h},
          collapsed: !model.groupsStartOpen,
          sortOption: order('gs'),
        )
      else if (shape != _Shape.tree)
        GroupOption<_R, String>(
          id: 'g',
          valueBuilder: (x) => x.g,
          collapsed: !model.groupsStartOpen,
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
  final sort = SortManager<_R>(
    options: [ValueSortOption<_R, int>(id: 'n', sortIdentifier: (x) => x.n)],
    currentOptionIndex: -1,
  );
  final filter = FilterManager<_R>(
    filters: [Filter<_R, int>(id: 'min', test: (x, v) => x.n >= v)],
  );
  final startOpen = model.branchesStartOpenTo;
  final sliced = r.nextBool();
  final controller = CollectionController<_R>(
    keyOf: (x) => x.id,
    parentKeyOf: model.hasTree ? (x) => x.parent : null,
    treeInGroups: shape.isGroupedTree,
    initiallyExpanded: startOpen == _all,
    initialExpandDepth: startOpen == _all ? null : startOpen,
    group: group,
    sort: sort,
    filter: filter,
    sliceThreshold: sliced ? 1 : null,
    sliceBudget: Duration.zero,
    dataLoader: loading != _Loading.paged
        ? null
        : (_) async => PageResponse(
            items: take(),
            nextToken: coming.isEmpty
                ? const EndToken()
                : PageToken.offset(model.loaded.length),
          ),
  );
  final kept = CollectionProjection<_R>(controller: controller);

  final steps = <String>[];
  String reason() =>
      'seed $seed, ${shape.name}, ${loading.name}, sliced: $sliced, groups '
      'start open: ${model.groupsStartOpen}, branches: $startOpen, rows\n'
      '${model.loaded.join('\n')}\nafter\n${steps.join('\n')}';

  List<String> inOrder(CollectionProjection<_R> p) => [
    for (var i = 0; i < p.totalSlots; i++)
      if (p.isHeader(i)) '[${p.headerIdAt(i)}]' else p.getItem(i)!.id,
  ];

  void setFilter(int? value) {
    if (value == model.min) return;
    steps.add('filter $value');
    model.filterBy(value);
    filter['min']!.clear();
    if (value != null) filter['min']!.add(value);
  }

  var heard = 0;
  controller.addChangeListener(() => heard++);
  var batching = false;

  void setAll(int level) {
    steps.add('level $level');
    final before = model.show().open;
    model.setAll(level);
    heard = 0;
    if (level == _all || level == 0 && r.nextBool()) {
      controller.setAllExpanded(expanded: level == _all);
    } else {
      controller.collapseToLevel(level);
    }
    if (batching || controller.isRebuilding) return;
    final after = model.show().open;
    final changed = before.keys.any((node) => before[node] != after[node]);
    expect(heard, changed ? 1 : 0, reason: 'listeners, ${reason()}');
  }

  // Groups of loaded rows and of ones to come, of any grouping.
  _Path? someGroup() {
    if (optionIds.isEmpty) return null;
    final options = pick([
      ['g'],
      ['h'],
      ['g', 'h'],
    ]);
    final path = pick(
      model.groupsOf(pick([...model.loaded, ...coming]), options),
    );
    return path.isEmpty ? null : path;
  }

  void choose() {
    final open = r.nextBool();
    switch (r.nextInt(10)) {
      case 0:
        setAll(open ? _all : 0);
      case 1:
        setAll(r.nextInt(5));
      case < 5 when model.hasTree:
        // Rather an item that is open in one group and closed in another.
        final states = <String, Set<bool>>{};
        model.show().open.forEach((node, open) {
          if (node.$1 != null) (states[node.$2] ??= {}).add(open);
        });
        final mixed = [
          for (final MapEntry(:key, :value) in states.entries)
            if (value.length > 1) key,
        ];
        final key = pick(mixed.isEmpty ? _itemKeys : mixed);
        steps.add('branch $key $open');
        model.setBranch(key, open);
        controller.setBranchExpanded(key, expanded: open);
      case < 6 when !controller.isRebuilding && !batching:
        final (:rows, open: nodes) = model.show();
        if (rows.isEmpty) return;
        final shown = pick(rows);
        final isHeader = shown.startsWith('[');
        final id = isHeader ? shown.substring(1, shown.length - 1) : shown;
        final item = model.namesItem(id);
        if (isHeader == item) return; // The id is that of the other one.
        final node = nodes.entries.where(
          (e) => (e.key.$1 == null) == isHeader && e.key.$2 == id,
        );
        if (item) {
          // One in several groups can be open in one of them alone.
          final row = model.loaded.singleWhere((row) => row.id == id);
          if (model.groupsOf(row).length > 1) return;
        }
        if (node.isEmpty) return;
        steps.add('toggle $shown');
        if (item) {
          model.setBranch(id, !node.first.value);
        } else {
          model.record.groups[id] = !node.first.value;
        }
        kept.toggleCollapse(id);
      default:
        final path = someGroup();
        if (path == null) return;
        final id = _idOf(path);
        final item = model.namesItem(id);
        steps.add('${item ? 'item' : 'group'} $id $open');
        item ? model.setBranch(id, open) : model.setGroup(path, open);
        controller.setExpanded(id, expanded: open);
    }
  }

  void query() {
    switch (r.nextInt(3)) {
      case 0:
        final order = pick([null, SortOrder.ascending, SortOrder.descending]);
        steps.add('sort $order');
        sort.clearSorts();
        if (order == null) return;
        sort['n']!.sortOrder = order;
        sort.setCurrent(sort['n']);
      case 1:
        setFilter(r.nextInt(3) == 0 ? null : r.nextInt(6));
      default:
        if (optionIds.isEmpty) return;
        final id = pick(optionIds);
        final enabled = !model.enabled[id]!;
        steps.add('regroup $id $enabled');
        model
          ..enabled[id] = enabled
          ..regrouped(settled: !batching);
        group[id]!.enabled = enabled;
    }
  }

  void edit() {
    if (model.loaded.isEmpty) return;
    final at = r.nextInt(model.loaded.length);
    final old = model.loaded[at];
    if (r.nextInt(3) == 0) {
      steps.add('remove ${old.id}');
      model.loaded.removeAt(at);
      coming.add(old);
      controller.remove(old.id);
    } else {
      final next = row(_itemKeys.indexOf(old.id));
      steps.add('update $next');
      model.loaded[at] = next;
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
        controller.replaceAll([...model.loaded]);
    }
  }

  ({
    CollectionSnapshot state,
    _Record record,
    int? min,
    Map<String, bool> enabled,
  })?
  saved;

  // As the app would store it.
  CollapseSnapshot stored(CollapseSnapshot state) => r.nextBool()
      ? CollapseSnapshot.fromJson(
          jsonDecode(jsonEncode(state.toJson())) as Map<String, dynamic>,
        )
      : CollapseSnapshot.fromQueryString(state.toQueryString());

  void restoreRecord(_Record record) {
    model.record = record.copy();
    model.record.settledGrouping = model.record.oldGrouping;
    if (model.min == null) model.record.decided = {};
    model.regrouped(settled: true);
  }

  Future<void> captureAndRestore() async {
    await controller.whenSettled();
    steps.add('capture and restore');
    final before = inOrder(kept);
    final state = controller.captureState();
    controller.restoreState(
      CollectionSnapshot(
        filter: state.filter,
        sort: state.sort,
        group: state.group,
        collapse: r.nextBool() ? state.collapse : stored(state.collapse!),
      ),
    );
    await controller.whenSettled();
    expect(inOrder(kept), before, reason: 'restored at once, ${reason()}');
  }

  // A state 0.1 saved: the ids of the closed nodes, in a tree that starts
  // closed those of the open ones too.
  void restoreOld() {
    final enabled = {
      for (final id in optionIds) id: r.nextBool() && shape != _Shape.multi,
    };
    if (shape.isMulti) enabled['g'] = true;
    final withGrouping = optionIds.isNotEmpty && r.nextBool();
    if (withGrouping) model.enabled = enabled;
    final collapsed = <String>{};
    for (var i = r.nextInt(4); i > 0; i--) {
      final path = r.nextBool() ? someGroup() : null;
      collapsed.add(path == null ? pick(_itemKeys) : _oldIdOf(path));
    }
    final expanded = !model.hasTree || r.nextBool()
        ? null
        : {
            for (var i = r.nextInt(3); i > 0; i--) pick(_itemKeys),
          }.difference(collapsed);
    steps.add(
      'restore old, grouping ${withGrouping ? model.grouping : null}, '
      'collapsed $collapsed, expanded $expanded',
    );
    final decisions = {
      for (final id in collapsed) id: false,
      for (final id in expanded ?? <String>{}) id: true,
    };
    restoreRecord(
      _Record()
        ..base = expanded == null ? _all : null
        ..branches = model.hasTree ? {...decisions} : {}
        ..old = shape == _Shape.tree ? {} : decisions,
    );
    controller.restoreState(
      CollectionSnapshot.fromJson(
        jsonDecode(
              jsonEncode({
                if (withGrouping) 'group': {'activeIds': model.grouping},
                'collapse': {
                  'collapsedIds': [...collapsed],
                  if (expanded != null) 'expandedIds': [...expanded],
                },
              }),
            )
            as Map<String, dynamic>,
      ),
    );
  }

  void restoreSaved() {
    final from = saved;
    if (from == null || r.nextBool()) {
      steps.add('capture');
      final state = controller.captureState();
      saved = (
        state: CollectionSnapshot(
          filter: state.filter,
          sort: state.sort,
          group: state.group,
          collapse: stored(state.collapse!),
        ),
        record: model.record.copy(),
        min: model.min,
        enabled: {...model.enabled},
      );
    } else if (r.nextInt(3) == 0) {
      steps.add('restore the expansion alone');
      restoreRecord(from.record);
      controller.restoreState(
        CollectionSnapshot(collapse: from.state.collapse),
      );
    } else {
      steps.add('restore');
      model
        ..min = from.min
        ..enabled = {...from.enabled};
      restoreRecord(from.record);
      controller.restoreState(from.state);
    }
  }

  void check() {
    final (:rows, :open) = model.show();
    expect(inOrder(kept)..sort(), rows, reason: reason());
    final sections = {
      for (final node in controller.root.descendants())
        if (node.hasParent) node.id: node,
    };
    expect(
      {
        for (final (section, id) in open.keys)
          (section, id): section == null
              ? sections[id]!.isExpanded
              : controller.isBranchExpanded(id, section: sections[section]),
      },
      open,
      reason: reason(),
    );
    for (final (section, id) in open.keys) {
      if (section == null && !model.namesItem(id)) {
        expect(controller.isExpanded(id), open[(section, id)], reason: id);
      }
    }
    // What the filter hides is as it will be without the filter.
    final items = {for (final item in model.loaded) item.id: item};
    model.show(filtered: false).open.forEach((at, isOpen) {
      final (section, id) = at;
      if (open.containsKey(at)) return;
      if (section == null) {
        if (model.namesItem(id)) return;
        expect(controller.isExpanded(id), isOpen, reason: '$id, ${reason()}');
      } else if (model.showsTree || items[id]!.n < model.min!) {
        if (model.groupsOf(items[id]!).length > 1) return;
        final shown = controller.isBranchExpanded(id);
        expect(shown, isOpen, reason: '$id in $section, ${reason()}');
      }
    });
  }

  // An item has a level of its own in each group once its parent and a child
  // are there.
  if (shape == _Shape.multiTree) {
    for (var page = 0; page < 5; page++) {
      await load();
    }
  }
  for (var step = 0; step < 30; step++) {
    switch (r.nextInt(14)) {
      case < 3:
        await load();
      case < 6:
        choose();
      case < 8:
        query();
      case 8:
        edit();
      case 9:
        restoreSaved();
      case 10:
        await captureAndRestore();
      case 11 when r.nextBool():
        restoreOld();
      default:
        steps.add('batch(');
        batching = true;
        controller.batch(() {
          for (var i = 0; i < 3; i++) {
            [choose, query, edit, restoreSaved, restoreOld][r.nextInt(5)]();
          }
        });
        batching = false;
        model.regrouped(settled: true);
        steps.add(')');
    }
    if (r.nextBool()) {
      await controller.whenSettled();
    }
    if (!controller.isRebuilding) check();
  }
  await controller.whenSettled();
  check();
  kept.dispose();
  controller.dispose();
  group.close();
  sort.close();
  filter.close();
}

void main() {
  test('what is open does not depend on the order of loading, queries and '
      'edits', () async {
    for (final seed in fuzzSeeds(300)) {
      await _run(seed);
    }
  });
}
