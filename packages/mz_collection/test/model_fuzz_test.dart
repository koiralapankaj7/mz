// Seeded, randomized model tests of the controller's structure and
// expansion: random edits, diffs, sorts, filters and toggles on a grouped
// list and on an item tree, checked after every step against a fresh
// controller built from the same items (the structure) and a plain model
// (which sections and branches are collapsed).
//
// A failure names the seed and the steps so far; rerun one seed with
// `FUZZ_SEED=<n> dart test test/model_fuzz_test.dart`.

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

// ---------------------------------------------------------------------------
// Grouped lists
// ---------------------------------------------------------------------------

typedef _R = ({String id, int? a, int b, int? v, int w, bool keep});

/// One random setup of the grouped list.
final class _Setup {
  _Setup(int seed) {
    final r = math.Random(seed * 7919 + 1);
    groupLevels = r.nextInt(3);
    groupSorted = r.nextBool();
    sortLevels = r.nextInt(3);
    nullsLast = r.nextBool();
    descending = r.nextBool();
    filtered = r.nextBool();
    size = const [5, 20, 60][r.nextInt(3)];
    startCollapsed = r.nextInt(4) == 0;
  }

  late final int groupLevels;
  late final bool groupSorted;
  late final int sortLevels;
  late final bool nullsLast;
  late final bool descending;
  late final bool filtered;
  late final int size;

  /// `GroupOption.collapsed` of the first level.
  late final bool startCollapsed;

  @override
  String toString() =>
      'groups $groupLevels sorted $groupSorted sorts $sortLevels '
      'nullsLast $nullsLast desc $descending filtered $filtered '
      'size $size collapsed $startCollapsed';
}

final class _Managers {
  _Managers(_Setup s, {required bool filterOn, required bool descending}) {
    group = GroupManager<_R>(
      options: [
        if (s.groupLevels >= 1)
          GroupOption<_R, int?>(
            id: 'a',
            valueBuilder: (r) => r.a,
            collapsed: s.startCollapsed,
            sortOption: s.groupSorted
                ? ValueSortOption<int?, int>(
                    id: 'ga',
                    sortIdentifier: (v) => v,
                    sortOrder: SortOrder.descending,
                  )
                : null,
          ),
        if (s.groupLevels >= 2)
          GroupOption<_R, int>(id: 'b', valueBuilder: (r) => r.b, order: 1),
      ],
    );
    sort = SortManager<_R>(
      options: [
        if (s.sortLevels >= 1)
          ValueSortOption<_R, int>(
            id: 'v',
            sortIdentifier: (r) => r.v,
            nullsLast: s.nullsLast,
          ),
        if (s.sortLevels >= 2)
          ValueSortOption<_R, int>(id: 'w', sortIdentifier: (r) => r.w),
      ],
    );
    if (s.sortLevels >= 1) {
      sort.setCurrent(sort['v']);
      sort['v']!.sortOrder = descending
          ? SortOrder.descending
          : SortOrder.ascending;
    }
    if (s.sortLevels >= 2) sort.add(sort['w']!);
    filter = FilterManager<_R>(
      filters: [
        Filter<_R, bool>(
          id: 'keep',
          test: (r, v) => r.keep == v,
          values: filterOn ? [true] : null,
        ),
      ],
    );
  }

  late final GroupManager<_R> group;
  late final SortManager<_R> sort;
  late final FilterManager<_R> filter;
}

List<String> _structure(Node<_R> node) {
  final out = <String>[];
  void walk(Node<_R> n, String indent) {
    for (final child in n.children) {
      out.add('$indent[${child.id}]');
      walk(child, '$indent ');
    }
    for (var i = 0; i < n.length; i++) {
      out.add('$indent${n.at(i).id}');
    }
  }

  walk(node, '');
  return out;
}

/// The slots a projection shows for [root]: each section's header, then,
/// when expanded, its subsections and its items.
List<String> _expectedSlots(Node<_R> root) {
  final out = <String>[];
  void content(Node<_R> node) {
    for (final child in node.children) {
      out.add('H:${child.id}');
      if (!child.isCollapsed) content(child);
    }
    for (var i = 0; i < node.length; i++) {
      out.add(node.at(i).id);
    }
  }

  content(root);
  return out;
}

List<String> _slots(CollectionProjection<_R> p) => [
  for (var i = 0; i < p.totalSlots; i++)
    if (p.isHeader(i)) 'H:${p.headerIdAt(i)}' else p.getItem(i)!.id,
];

Map<String, bool> _collapsed(Node<_R> root) => {
  for (final n in root.descendants())
    if (n.hasParent) n.id: n.isCollapsed,
};

void _groupedFuzz(int seed) {
  final s = _Setup(seed);
  final r = math.Random(seed);
  var next = 0;
  _R row() => (
    id: '${next++}',
    a: r.nextInt(5) == 0 ? null : r.nextInt(4),
    b: r.nextInt(2),
    v: r.nextInt(5) == 0 ? null : r.nextInt(6),
    w: r.nextInt(3),
    keep: r.nextInt(3) > 0,
  );
  _R changed(_R old) {
    final n = row();
    return switch (r.nextInt(5)) {
      0 => (id: old.id, a: n.a, b: old.b, v: old.v, w: old.w, keep: old.keep),
      1 => (
        id: old.id,
        a: old.a,
        b: 1 - old.b,
        v: old.v,
        w: old.w,
        keep: old.keep,
      ),
      2 => (id: old.id, a: old.a, b: old.b, v: n.v, w: old.w, keep: old.keep),
      3 => (
        id: old.id,
        a: old.a,
        b: old.b,
        v: old.v,
        w: old.w,
        keep: !old.keep,
      ),
      _ => (id: old.id, a: n.a, b: n.b, v: n.v, w: n.w, keep: n.keep),
    };
  }

  var filterOn = s.filtered;
  var descending = s.descending;
  final m = _Managers(s, filterOn: filterOn, descending: descending);
  final controller = CollectionController<_R>(
    keyOf: (x) => x.id,
    group: m.group,
    sort: m.sort,
    filter: m.filter,
  )..addAll([for (var i = 0; i < s.size; i++) row()]);
  final projection = CollectionProjection<_R>(controller: controller);
  final log = <String>[];
  String why() => 'seed $seed, $s\n${log.join('\n')}';

  void check() {
    final fresh = _Managers(s, filterOn: filterOn, descending: descending);
    final oracle = CollectionController<_R>(
      keyOf: (x) => x.id,
      group: fresh.group,
      sort: fresh.sort,
      filter: fresh.filter,
    )..addAll(controller.sourceItems);
    expect(_structure(controller.root), _structure(oracle.root), reason: why());
    expect(_slots(projection), _expectedSlots(controller.root), reason: why());
    oracle.dispose();
  }

  check();
  // Sections that went while the filter was on, and whether each was
  // collapsed: one that comes back takes that state.
  final hidden = <String, bool>{};
  // Whether a batch ran under the filter since it was last off: sections
  // its edits made and dropped are remembered (as [hidden] would hold
  // them) but not seen here, so new sections are not checked meanwhile.
  var hiddenUnknown = false;
  for (var step = 0; step < 60; step++) {
    final before = _collapsed(controller.root);
    String? toggled;
    final keys = [for (final x in controller.sourceItems) x.id];
    if (keys.isEmpty) {
      controller.add(row());
      log.add('add');
      continue;
    }
    String pick() => keys[r.nextInt(keys.length)];
    bool? allExpanded;
    var batched = false;
    switch (r.nextInt(17)) {
      case 0:
        final x = row();
        log.add('add $x');
        controller.add(x);
      case 1:
        final k = pick();
        log.add('remove $k');
        controller.remove(k);
      case 2:
        final x = changed(controller[pick()]!);
        log.add('update $x');
        controller.update(x.id, (_) => x);
      case 3:
        final items = [
          for (var i = r.nextInt(4); i >= 0; i--)
            if (r.nextBool()) row() else changed(controller[pick()]!),
        ];
        log.add('upsertAll $items');
        controller.upsertAll(items);
      case 4:
        final upserts = [
          for (var i = r.nextInt(4); i >= 0; i--)
            if (r.nextBool()) row() else changed(controller[pick()]!),
        ];
        final removals = {
          for (var i = r.nextInt(3); i > 0; i--) pick(),
        }.where((k) => !upserts.any((u) => u.id == k)).toList();
        log.add('applyDiff $upserts -$removals');
        controller.applyDiff(upserts: upserts, removals: removals);
      case 5:
        final from = r.nextInt(keys.length);
        final to = r.nextInt(keys.length);
        log.add('move $from $to');
        controller.move(from, to);
      case 6:
        final nodes = controller.root.descendants().toList();
        if (nodes.isEmpty) break;
        final node = nodes[r.nextInt(nodes.length)];
        toggled = node.id;
        log.add('setExpanded ${node.id} ${node.isCollapsed}');
        controller.setExpanded(node.id, expanded: node.isCollapsed);
      case 7:
        final x = row();
        final at = r.nextInt(keys.length + 1);
        log.add('insert $at $x');
        controller.insert(at, x);
      case 8:
        if (s.sortLevels == 0) break;
        descending = !descending;
        log.add('descending $descending');
        m.sort['v']!.sortOrder = descending
            ? SortOrder.descending
            : SortOrder.ascending;
      case 9:
        filterOn = !filterOn;
        log.add('filter $filterOn');
        if (filterOn) {
          m.filter['keep']!.add(true);
        } else {
          m.filter['keep']!.clear();
        }
      case 10:
        final ks = {for (var i = r.nextInt(4); i >= 0; i--) pick()};
        log.add('removeAll $ks');
        controller.removeAll(ks);
      case 11:
        final items = [...controller.sourceItems]..shuffle(r);
        final kept =
            items.take(math.max(0, items.length - r.nextInt(3))).toList()
              ..add(row());
        log.add('replaceAll ${kept.length}');
        controller.replaceAll(kept);
      case 12:
        final items = [row(), if (r.nextBool()) row()];
        log.add('prependAll $items');
        controller.prependAll(items);
      case 13:
        if (projection.totalSlots == 0) break;
        final header = projection.headerIdAt(
          r.nextInt(projection.totalSlots),
        );
        if (header == null) break;
        toggled = header;
        log.add('toggleCollapse $header');
        projection.toggleCollapse(header);
      case 14:
        // Queued updates, a removal and an addition: one notification.
        final xs = [
          for (var i = r.nextInt(5); i >= 0; i--) changed(controller[pick()]!),
        ];
        final gone = pick();
        final added = row();
        log.add('batch $xs -$gone +$added');
        // Its edits may drop a section and make it again (new, expanded):
        // the structure is checked, not the expansion.
        batched = true;
        controller.batch(() {
          controller
            ..queueUpdates(xs)
            ..flushUpdates()
            ..remove(gone)
            ..add(added);
        });
      case 15:
        allExpanded = r.nextBool();
        log.add('setAllExpanded $allExpanded');
        controller.setAllExpanded(expanded: allExpanded);
        // Sections the filter hides take the state too.
        hidden.updateAll((_, _) => !allExpanded!);
      default:
        final ks = keys.where((_) => r.nextInt(8) == 0).toSet();
        log.add('removeWhere $ks');
        controller.removeWhere((x) => ks.contains(x.id));
    }
    // A section that stays keeps its expansion, one the filter period
    // dropped comes back as it was, and a new top-level section starts as
    // its GroupOption says.
    final after = _collapsed(controller.root);
    for (final MapEntry(:key, :value) in after.entries) {
      if (batched) break;
      final was = before[key];
      final remembered = was == null ? hidden.remove(key) : null;
      if (was == null && hiddenUnknown) continue;
      if (allExpanded != null) {
        expect(value, !allExpanded, reason: 'all $key\n${why()}');
      } else if (key == toggled) {
        expect(value, !was!, reason: 'toggled $key\n${why()}');
      } else if (was != null) {
        expect(value, was, reason: 'collapse of $key kept\n${why()}');
      } else if (remembered != null) {
        expect(value, remembered, reason: 'hidden $key back\n${why()}');
      } else {
        final topLevel = !key.contains('/');
        expect(
          value,
          topLevel && s.startCollapsed,
          reason: 'new section $key\n${why()}',
        );
      }
    }
    if (filterOn) {
      if (batched) hiddenUnknown = true;
      for (final MapEntry(:key, :value) in before.entries) {
        if (!after.containsKey(key)) hidden[key] = value;
      }
    } else {
      hidden.clear();
      hiddenUnknown = false;
    }
    check();
  }
  projection.dispose();
  controller.dispose();
}

// ---------------------------------------------------------------------------
// Item trees
// ---------------------------------------------------------------------------

typedef _N = ({String id, String? parent, int value, bool keep});

String _tree(Node<_N> node) {
  final branches = node.children.toList()..sort((a, b) => a.id.compareTo(b.id));
  return '${node.id}[${[for (final item in node) item.id].join(',')}]'
      '{${branches.map(_tree).join(';')}}';
}

/// The rows a projection shows for [root]: each item, then, when its
/// branch is expanded, the branch's rows one level deeper.
List<String> _expectedRows(Node<_N> root) {
  final out = <String>[];
  void walk(Node<_N> node, int depth) {
    for (final item in node) {
      final branch = node.child(item.id);
      final open = branch != null && !branch.isCollapsed;
      out.add('${item.id}@$depth$open');
      if (open) walk(branch, depth + 1);
    }
  }

  walk(root, 0);
  return out;
}

List<String> _rows(CollectionProjection<_N> p) => [
  for (var i = 0; i < p.totalSlots; i++)
    '${p.getItem(i)?.id}@${p.treeAt(i)?.depth}${p.treeAt(i)?.isExpanded}',
];

void _treeFuzz(int seed) {
  final r = math.Random(seed);
  final sorted = r.nextBool();
  final initiallyExpanded = r.nextBool();
  var filterOn = r.nextInt(3) == 0;
  var order = SortOrder.ascending;
  ({SortManager<_N> sort, FilterManager<_N> filter}) managers() => (
    sort: SortManager<_N>(
      options: [
        if (sorted)
          ValueSortOption<_N, int>(
            id: 'v',
            sortIdentifier: (n) => n.value,
            sortOrder: order,
          ),
      ],
    ),
    filter: FilterManager<_N>(
      filters: [
        Filter<_N, bool>(
          id: 'keep',
          test: (n, v) => n.keep == v,
          values: filterOn ? [true] : null,
        ),
      ],
    ),
  );
  CollectionController<_N> make(
    ({SortManager<_N> sort, FilterManager<_N> filter}) m,
  ) => CollectionController<_N>(
    keyOf: (n) => n.id,
    parentKeyOf: (n) => n.parent,
    initiallyExpanded: initiallyExpanded,
    sort: m.sort,
    filter: m.filter,
  );

  final m = managers();
  final c = make(m);
  var next = 0;
  String? anyKey() {
    final keys = [for (final n in c.sourceItems) n.id];
    return keys.isEmpty ? null : keys[r.nextInt(keys.length)];
  }

  _N fresh() => (
    id: 'n${next++}',
    parent: r.nextInt(10) < 7 ? anyKey() : null,
    value: r.nextInt(5),
    keep: r.nextInt(3) > 0,
  );

  // A new parent, a new value or a flipped filter flag; never a cycle,
  // also with the changes [batch] makes before it in the same call.
  _N changed(_N old, [Map<String, _N> batch = const {}]) {
    switch (r.nextInt(3)) {
      case 0:
        var parent = anyKey();
        for (var p = parent; p != null; p = (batch[p] ?? c[p])?.parent) {
          if (p == old.id) {
            parent = null;
            break;
          }
        }
        return (id: old.id, parent: parent, value: old.value, keep: old.keep);
      case 1:
        return (
          id: old.id,
          parent: old.parent,
          value: r.nextInt(5),
          keep: old.keep,
        );
      default:
        return (
          id: old.id,
          parent: old.parent,
          value: old.value,
          keep: !old.keep,
        );
    }
  }

  // Up to four new or changed items for one call, each changed one read
  // as the call leaves it.
  List<_N> batch() {
    final pending = <String, _N>{};
    final out = <_N>[];
    for (var i = r.nextInt(3); i >= 0; i--) {
      if (r.nextBool()) {
        out.add(fresh());
      } else {
        final k = anyKey()!;
        final x = changed(pending[k] ?? c[k]!, pending);
        pending[k] = x;
        out.add(x);
      }
    }
    return out;
  }

  for (var i = 0; i < 25; i++) {
    c.add(fresh());
  }
  final p = CollectionProjection<_N>(controller: c);
  final log = <String>[];
  String why() =>
      'seed $seed, sorted $sorted, initiallyExpanded $initiallyExpanded\n'
      '${log.join('\n')}';

  // Unfiltered, the branches the user toggled away from
  // initiallyExpanded (or that setAllExpanded set, filtered or not);
  // filtered, the branches the user collapsed since
  // the filter last changed (a filtered tree expands its branches).
  final toggled = <String>{};
  final collapsedWhileFiltered = <String>{};

  void check() {
    final o = make(managers())..addAll(c.sourceItems);
    expect(_tree(c.root), _tree(o.root), reason: why());
    expect(_rows(p), _expectedRows(c.root), reason: why());
    for (final node in c.root.descendants()) {
      if (!node.hasParent) continue;
      final expanded = filterOn
          ? !collapsedWhileFiltered.contains(node.id)
          : initiallyExpanded != toggled.contains(node.id);
      expect(
        !node.isCollapsed,
        expanded,
        reason: 'expansion of ${node.id}, filter $filterOn\n${why()}',
      );
    }
    o.dispose();
  }

  check();
  for (var step = 0; step < 50; step++) {
    final k = anyKey();
    if (k == null) {
      c.add(fresh());
      continue;
    }
    switch (r.nextInt(10)) {
      case 0:
        final x = fresh();
        log.add('add $x');
        c.add(x);
      case 1:
        log.add('remove $k');
        c.remove(k);
      case 2:
        final x = changed(c[k]!);
        log.add('update $x');
        c.update(k, (_) => x);
      case 3:
        final nodes = c.root.descendants().toList();
        final node = nodes[r.nextInt(nodes.length)];
        log.add('setExpanded ${node.id} ${node.isCollapsed}');
        c.setExpanded(node.id, expanded: node.isCollapsed);
        final set = filterOn ? collapsedWhileFiltered : toggled;
        if (!set.remove(node.id)) set.add(node.id);
      case 4:
        filterOn = !filterOn;
        log.add('filter $filterOn');
        collapsedWhileFiltered.clear();
        if (filterOn) {
          m.filter['keep']!.add(true);
        } else {
          m.filter['keep']!.clear();
        }
      case 5:
        final upserts = batch();
        log.add('upsertAll $upserts');
        c.upsertAll(upserts);
      case 6:
        final upserts = batch();
        final removals = {
          for (var i = r.nextInt(2); i >= 0; i--) anyKey()!,
        }.where((x) => !upserts.any((u) => u.id == x)).toSet();
        log.add('applyDiff $upserts -$removals');
        c.applyDiff(upserts: upserts, removals: removals);
      case 7:
        if (!sorted) break;
        final option = m.sort['v']!;
        order = option.sortOrder == SortOrder.descending
            ? SortOrder.ascending
            : SortOrder.descending;
        option.sortOrder = order;
        log.add('sort $order');
      case 8:
        final x = fresh();
        log.add('insert0 $x');
        c.insert(0, x);
      default:
        final expanded = r.nextBool();
        log.add('setAllExpanded $expanded');
        c.setAllExpanded(expanded: expanded);
        final branches = [
          for (final n in c.root.descendants())
            if (n.hasParent) n.id,
        ];
        collapsedWhileFiltered.clear();
        if (filterOn && !expanded) collapsedWhileFiltered.addAll(branches);
        // Every branch takes the state, the ones a filter hides too: it
        // holds once the filter goes.
        toggled.clear();
        if (expanded != initiallyExpanded) {
          toggled.addAll(
            filterOn
                ? [
                    for (final n in c.sourceItems) ?n.parent,
                  ]
                : branches,
          );
        }
    }
    // A branch gone from the structure forgets its toggle.
    final branches = {for (final n in c.root.descendants()) n.id};
    if (!filterOn) toggled.retainAll(branches);
    collapsedWhileFiltered.retainAll(branches);
    check();
  }
  p.dispose();
  c.dispose();
}

void main() {
  for (final seed in fuzzSeeds(100)) {
    test('grouped list model, seed $seed', () => _groupedFuzz(seed));
  }
  for (final seed in fuzzSeeds(100)) {
    test('item tree model, seed $seed', () => _treeFuzz(seed));
  }
}
