// Declared sections (ADR-005 gap G6): groups the caller declares, which
// stay while they hold no items; and the in-place patches of grouped
// collections checked against rebuilds.

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/structure/group_id.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String id, String team, String size, int amount});

_R _r(String id, String team, {String size = 's', int amount = 0}) =>
    (id: id, team: team, size: size, amount: amount);

GroupOption<_R, String> _byTeam({SortOption<String, dynamic>? sort}) =>
    GroupOption<_R, String>(
      id: 'team',
      valueBuilder: (r) => r.team,
      sortOption: sort,
    );

GroupOption<_R, String> _bySize() =>
    GroupOption<_R, String>(id: 'size', order: 1, valueBuilder: (r) => r.size);

/// The structure as nested lists: `id[items](children)`.
String _shape(Node<_R> node) {
  final items = [for (final r in node) r.id].join(',');
  final children = [for (final child in node.children) _shape(child)];
  final id = node.hasParent ? groupKeysOf(node.id).join('/') : 'root';
  return '$id[$items]${children.isEmpty ? '' : '(${children.join(' ')})'}';
}

({CollectionController<_R> controller, GroupManager<_R> group}) _setUp(
  List<GroupOption<_R, dynamic>> options, {
  SortManager<_R>? sort,
  FilterManager<_R>? filter,
}) {
  final group = GroupManager<_R>(options: options);
  final controller = CollectionController<_R>(
    keyOf: (r) => r.id,
    group: group,
    sort: sort,
    filter: filter,
  );
  addTearDown(() {
    controller.dispose();
    group.close();
  });
  return (controller: controller, group: group);
}

void main() {
  group('declareSection', () {
    test('keeps empty sections after the others, in declaration order', () {
      final (:controller, group: _) = _setUp([_byTeam()]);
      expect(controller.declareSection(['done']), isTrue);
      expect(controller.declareSection(['todo']), isTrue);
      expect(controller.declareSection(['done']), isFalse);
      expect(_shape(controller.root), 'root[](done[] todo[])');
      controller.addAll([_r('1', 'b'), _r('2', 'todo')]);
      expect(_shape(controller.root), 'root[](b[1] todo[2] done[])');
      controller.remove('2');
      expect(_shape(controller.root), 'root[](b[1] done[] todo[])');
      controller.remove('1');
      expect(_shape(controller.root), 'root[](done[] todo[])');
      expect(controller.declaredSections, [
        ['done'],
        ['todo'],
      ]);
      expect(controller.undeclareSection(['done']), isTrue);
      expect(controller.undeclareSection(['done']), isFalse);
      expect(_shape(controller.root), 'root[](todo[])');
      controller.clearDeclaredSections();
      expect(_shape(controller.root), 'root[]');
    });

    test('nested declarations create their parents', () {
      final (:controller, group: _) = _setUp([_byTeam(), _bySize()]);
      controller
        ..add(_r('1', 'a'))
        ..declareSection(['a', 'xl'])
        ..declareSection(['b', 'm']);
      expect(_shape(controller.root), 'root[](a[](a/s[1] a/xl[]) b[](b/m[]))');
      controller.upsert(_r('1', 'b', size: 'm'));
      expect(_shape(controller.root), 'root[](b[](b/m[1]) a[](a/xl[]))');
    });

    test('with a group sort, empty sections take their sorted place', () {
      final sort = SortOption<String, Never>.withComparator(
        id: 'desc',
        comparator: (a, b) => b.compareTo(a),
      );
      final (:controller, group: _) = _setUp([_byTeam(sort: sort)]);
      controller
        ..declareSection(['z'])
        ..declareSection(['c'])
        ..declareSection(['bb'])
        ..addAll([_r('1', 'a'), _r('2', 'c'), _r('3', 'b')]);
      expect(_shape(controller.root), 'root[](z[] c[2] bb[] b[3] a[1])');
      controller.remove('2');
      expect(_shape(controller.root), 'root[](z[] c[] bb[] b[3] a[1])');
      controller.upsert(_r('3', 'z'));
      expect(_shape(controller.root), 'root[](z[3] c[] bb[] a[1])');
    });

    test('a user order of sections keeps the empty ones in their place', () {
      // A board's phases, in the order the user gave them.
      final order = ['design', 'build', 'review', 'closed'];
      final sort = SortOption<String, Never>.withComparator(
        id: 'order',
        comparator: (a, b) => order.indexOf(a).compareTo(order.indexOf(b)),
      );
      final group = GroupManager<_R>(options: [_byTeam(sort: sort)]);
      final controller = CollectionController<_R>(
        keyOf: (r) => r.id,
        group: group,
      );
      addTearDown(() {
        controller.dispose();
        group.close();
      });
      final projection = CollectionProjection<_R>(controller: controller);
      addTearDown(projection.dispose);
      for (final phase in order) {
        controller.declareSection([phase]);
      }
      controller.addAll([_r('1', 'design'), _r('2', 'review')]);
      expect(
        _shape(controller.root),
        'root[](design[1] build[] review[2] closed[])',
      );
      // The user moves "closed" first: the sort runs again.
      order
        ..remove('closed')
        ..insert(0, 'closed');
      group.setAll([_byTeam(sort: sort)]);
      expect(
        _shape(controller.root),
        'root[](closed[] design[1] build[] review[2])',
      );
      // An item dropped into the empty "build" phase.
      controller.upsert(_r('1', 'build'));
      expect(
        _shape(controller.root),
        'root[](closed[] design[] build[1] review[2])',
      );
      _expectProjectionMatches(projection, 'after the drop');
      expect(projection.totalSlots, 6);
      // An empty section's group value is its declared one.
      expect(projection.headerAt(1)!.value, 'design');
      expect(projection.headerAt(0)!.totalCount, 0);
    });

    test('an empty declared section keeps its typed value', () {
      final group = GroupManager<_R>(
        options: [
          GroupOption<_R, int>(id: 'amount', valueBuilder: (r) => r.amount),
        ],
      );
      final controller = CollectionController<_R>(
        keyOf: (r) => r.id,
        group: group,
      );
      final projection = CollectionProjection<_R>(controller: controller);
      addTearDown(() {
        projection.dispose();
        controller.dispose();
        group.close();
      });
      controller
        ..add(_r('1', 'a', amount: 1))
        ..declareSection([2]);
      expect(projection.headerAt(0)!.value, 1);
      expect(projection.headerAt(2)!.value, 2, reason: 'not the label "2"');
    });

    test('kept while the collection is cleared', () {
      final (:controller, group: _) = _setUp([_byTeam()]);
      controller
        ..declareSection(['x'])
        ..addAll([_r('1', 'x'), _r('2', 'y')])
        ..clear();
      expect(_shape(controller.root), 'root[](x[])');
    });
  });

  test('upsertAll after a prepend keeps source order', () {
    final (:controller, group: _) = _setUp(const []);
    controller
      ..addAll([for (var i = 0; i < 8; i++) _r('$i', 'a')])
      ..prependAll([_r('p', 'a')])
      // A new team: the batch cannot be patched in place.
      ..upsertAll([_r('3', 'b'), _r('n', 'a')]);
    expect(
      [for (final r in controller.sourceItems) r.id],
      [
        'p',
        '0',
        '1',
        '2',
        '3',
        '4',
        '5',
        '6',
        '7',
        'n',
      ],
    );
  });

  // Patches must leave the structure a rebuild would build.
  for (final sorted in [false, true]) {
    test('patches match rebuilds (fuzz, sorted items: $sorted)', () {
      for (final seed in fuzzSeeds(40)) {
        _fuzz(seed, sorted: sorted);
      }
    });
  }

  // Sorted sections are created and moved in place, also when sections tie
  // under the group sort (removals, prepends and moves change which of them
  // appears first) and many sections.
  test('sorted sections patched in place match rebuilds (fuzz)', () {
    fuzzSeeds(_sortedFuzzSeeds).forEach(_sortedFuzz);
  });
}

/// Seeds for the sorted-sections fuzz (`FUZZ_SEEDS=n` in the environment
/// for more, see `_fuzz/fuzz_seeds.dart`).
final int _sortedFuzzSeeds = int.parse(
  const String.fromEnvironment('SORTED_FUZZ_SEEDS', defaultValue: '120'),
);

void _sortedFuzz(int seed) {
  final random = math.Random(seed);
  final teams = [for (var i = 0; i < 12; i++) 't$i'];
  // Ties unless the seed is a multiple of four: teams compare by their last
  // digit only (pairs), by it modulo 3 (runs of four) or not at all.
  int compareTeams(String a, String b) {
    final x = a.codeUnitAt(a.length - 1);
    final y = b.codeUnitAt(b.length - 1);
    return switch (seed % 4) {
      1 => x.compareTo(y),
      2 => 0,
      3 => (x % 3).compareTo(y % 3),
      _ => a.compareTo(b),
    };
  }

  // Sizes tie too for every fifth seed: 's' and 'm' compare equal.
  int compareSizes(String a, String b) => seed % 5 == 0
      ? (a == 'l' ? 1 : 0).compareTo(b == 'l' ? 1 : 0)
      : b.compareTo(a);
  List<GroupOption<_R, dynamic>> options() => [
    _byTeam(
      sort: SortOption<String, Never>.withComparator(
        id: 'team',
        comparator: compareTeams,
      ),
    ),
    if (seed % 3 == 0)
      GroupOption<_R, String>(
        id: 'size',
        order: 1,
        valueBuilder: (r) => r.size,
        sortOption: SortOption<String, Never>.withComparator(
          id: 'size',
          comparator: compareSizes,
        ),
      ),
  ];
  // A local item sort for some seeds: sections list items by amount, and
  // tied sections follow their first items in that order.
  SortManager<_R>? sortManager() => seed % 7 < 3
      ? SortManager<_R>(
          options: [
            ValueSortOption<_R, int>(
              id: 'amount',
              sortIdentifier: (r) => r.amount,
            ),
          ],
        )
      : null;
  // A local filter for some seeds: odd amounts are hidden.
  FilterManager<_R>? filterManager() {
    if (seed % 11 >= 4) return null;
    final filter = FilterManager<_R>(
      filters: [Filter<_R, int>(id: 'even', test: (r, _) => r.amount.isEven)],
    );
    filter['even']!.add(0);
    return filter;
  }

  final group = GroupManager<_R>(options: options());
  final sort = sortManager();
  final filter = filterManager();
  final controller = CollectionController<_R>(
    keyOf: (r) => r.id,
    group: group,
    sort: sort,
    filter: filter,
  );
  // Follows the controller's changes (section moves included) in place.
  final projection = CollectionProjection<_R>(controller: controller);
  var next = 0;
  _R fresh() => _r(
    '${next++}',
    teams[random.nextInt(teams.length)],
    size: ['s', 'm', 'l'][random.nextInt(3)],
    amount: random.nextInt(9),
  );
  String? anyKey() => controller.sourceItems.isEmpty
      ? null
      : controller
            .sourceItems[random.nextInt(controller.sourceItems.length)]
            .id;
  for (var step = 0; step < 80; step++) {
    if (seed.isOdd && step % 10 == 5) {
      // Collapsed sections move without their rows; hidden ones with none.
      final sections = controller.root.descendants().toList();
      if (sections.isNotEmpty) {
        final section = sections[random.nextInt(sections.length)];
        controller.setExpanded(section.id, expanded: section.isCollapsed);
      }
    }
    final op = random.nextInt(11);
    switch (op) {
      case 0:
      case 1:
        controller.add(fresh());
      case 2:
        controller.addAll([for (var i = 0; i < 2; i++) fresh()]);
      case 3:
        if (anyKey() case final key?) controller.remove(key);
      case 4:
        if (anyKey() case final key?) {
          controller.upsert(
            _r(
              key,
              teams[random.nextInt(teams.length)],
              size: controller[key]!.size,
              amount: random.nextInt(9),
            ),
          );
        }
      case 5:
        if (anyKey() case final key?) {
          // Another team, same amount: the item moves between sections.
          final item = controller[key]!;
          controller.upsert(
            _r(
              key,
              teams[random.nextInt(teams.length)],
              size: item.size,
              amount: item.amount,
            ),
          );
        }
      case 6:
        controller.prependAll([fresh()]);
      case 7:
        controller.prependAll([for (var i = 0; i < 2; i++) fresh()]);
      case 8:
        controller.removeAll([
          for (var i = 0; i < 2; i++) ?anyKey(),
        ]);
      case 9:
        if (anyKey() case final key?) {
          final item = controller[key]!;
          // Same section, new amount: re-sorted within it.
          controller.upsert(
            _r(key, item.team, size: item.size, amount: random.nextInt(9)),
          );
        }
      case 10:
        // The other direction: sections re-sorted in place.
        sort?.current?.toggle(triState: false);
    }
    final oracleGroup = GroupManager<_R>(options: options());
    final oracleSort = sortManager();
    if (sort?.current case final current?) {
      oracleSort!.current!.sortOrder = current.sortOrder;
    }
    final oracleFilter = filterManager();
    final oracle = CollectionController<_R>(
      keyOf: (r) => r.id,
      group: oracleGroup,
      sort: oracleSort,
      filter: oracleFilter,
    );
    oracle.addAll(controller.sourceItems);
    expect(
      _shape(controller.root),
      _shape(oracle.root),
      reason: 'seed $seed, step $step, op $op',
    );
    _expectProjectionMatches(projection, 'seed $seed, step $step, op $op');
    oracle.dispose();
    oracleGroup.close();
    oracleSort?.close();
    oracleFilter?.close();
  }
  projection.dispose();
  controller.dispose();
  group.close();
  sort?.close();
  filter?.close();
}

/// Every position of [actual] matches a projection built from scratch.
void _expectProjectionMatches(CollectionProjection<_R> actual, String reason) {
  final fresh = CollectionProjection<_R>(controller: actual.controller);
  expect(actual.totalSlots, fresh.totalSlots, reason: reason);
  for (var i = 0; i < fresh.totalSlots; i++) {
    final at = '$reason, position $i';
    expect(actual.isHeader(i), fresh.isHeader(i), reason: at);
    expect(identical(actual.getItem(i), fresh.getItem(i)), isTrue, reason: at);
    expect(actual.depthAt(i), fresh.depthAt(i), reason: at);
    expect(actual.headerAt(i)?.groupId, fresh.headerAt(i)?.groupId, reason: at);
  }
  fresh.dispose();
}

void _fuzz(int seed, {required bool sorted}) {
  final random = math.Random(seed);
  const teams = ['a', 'b', 'c', 'd'];
  const sizes = ['s', 'm'];
  List<GroupOption<_R, dynamic>> options() => [
    _byTeam(
      sort: seed.isEven
          ? null
          : SortOption<String, Never>.withComparator(
              id: 'team',
              comparator: (a, b) => a.compareTo(b),
            ),
    ),
    if (seed % 3 == 0) _bySize(),
  ];
  SortManager<_R>? sortManager() => sorted
      ? SortManager<_R>(
          options: [
            ValueSortOption<_R, int>(
              id: 'amount',
              sortIdentifier: (r) => r.amount,
            ),
          ],
        )
      : null;
  final group = GroupManager<_R>(options: options());
  final sort = sortManager();
  final controller = CollectionController<_R>(
    keyOf: (r) => r.id,
    group: group,
    sort: sort,
  );
  var next = 0;
  _R fresh() => _r(
    '${next++}',
    teams[random.nextInt(teams.length)],
    size: sizes[random.nextInt(sizes.length)],
    amount: random.nextInt(5),
  );
  List<String> path() => [
    teams[random.nextInt(teams.length)],
    if (random.nextBool()) sizes[random.nextInt(sizes.length)],
  ];
  String? anyKey() => controller.sourceItems.isEmpty
      ? null
      : controller
            .sourceItems[random.nextInt(controller.sourceItems.length)]
            .id;
  for (var step = 0; step < 60; step++) {
    final op = random.nextInt(11);
    switch (op) {
      case 0:
        controller.add(fresh());
      case 1:
        controller.addAll([for (var i = 0; i < 3; i++) fresh()]);
      case 2:
        controller.prependAll([fresh()]);
      case 3:
        if (anyKey() case final key?) controller.remove(key);
      case 4:
        if (anyKey() case final key?) {
          final old = controller[key]!;
          controller.upsert(
            _r(
              key,
              teams[random.nextInt(teams.length)],
              size: old.size,
              amount: random.nextInt(5),
            ),
          );
        }
      case 5:
      case 6:
        if (anyKey() case final key?) {
          // Another team, same amount: the item moves between sections.
          final old = controller[key]!;
          controller.upsert(
            _r(
              key,
              teams[random.nextInt(teams.length)],
              size: sizes[random.nextInt(sizes.length)],
              amount: old.amount,
            ),
          );
        }
      case 7:
        controller.declareSection(path());
      case 8:
        final declared = controller.declaredSections;
        if (declared.isNotEmpty) {
          controller.undeclareSection(
            declared[random.nextInt(declared.length)],
          );
        }
      case 9:
        final keys = [
          for (var i = 0; i < 2; i++) ?anyKey(),
        ];
        controller.removeAll(keys);
      case 10:
        final keys = [
          for (var i = 0; i < 4; i++) ?anyKey(),
        ];
        controller.upsertAll([
          for (final key in keys)
            _r(
              key,
              teams[random.nextInt(teams.length)],
              size: controller[key]!.size,
              amount: random.nextInt(5),
            ),
          fresh(),
        ]);
    }
    // The oracle: the same state built from scratch.
    final oracleGroup = GroupManager<_R>(options: options());
    final oracleSort = sortManager();
    final oracle = CollectionController<_R>(
      keyOf: (r) => r.id,
      group: oracleGroup,
      sort: oracleSort,
    );
    controller.declaredSections.forEach(oracle.declareSection);
    oracle.addAll(controller.sourceItems);
    expect(
      _shape(controller.root),
      _shape(oracle.root),
      reason: 'seed $seed, step $step, op $op',
    );
    oracle.dispose();
    oracleGroup.close();
    oracleSort?.close();
  }
  controller.dispose();
  group.close();
  sort?.close();
}
