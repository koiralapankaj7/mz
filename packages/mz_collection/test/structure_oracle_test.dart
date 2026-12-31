import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/structure/group_id.dart';
import 'package:test/test.dart';

typedef _R = ({String id, int a, int amount, bool keep});

/// The structure as specified: filter in source order, groups in order of
/// first appearance, items within a group stably sorted by amount.
List<String> _expected(
  List<_R> source, {
  required bool grouped,
  bool descending = false,
}) {
  final kept = [
    for (final r in source)
      if (r.keep) r,
  ];
  List<_R> sorted(List<_R> items) {
    final order = List<int>.generate(items.length, (i) => i)
      ..sort((x, y) {
        final c = descending
            ? items[y].amount.compareTo(items[x].amount)
            : items[x].amount.compareTo(items[y].amount);
        return c != 0 ? c : x.compareTo(y);
      });
    return [for (final i in order) items[i]];
  }

  if (!grouped) return [for (final r in sorted(kept)) r.id];
  final groups = <int, List<_R>>{};
  for (final r in kept) {
    (groups[r.a] ??= []).add(r);
  }
  return [
    for (final MapEntry(:key, :value) in groups.entries) ...[
      'H$key',
      for (final r in sorted(value)) r.id,
    ],
  ];
}

List<String> _actual(CollectionController<_R> controller) {
  final projection = CollectionProjection<_R>(controller: controller);
  final rows = [
    for (var i = 0; i < projection.totalSlots; i++)
      if (projection.isHeader(i))
        'H${groupKeysOf(projection.headerAt(i)!.groupId).join('/')}'
      else
        projection.getItem(i)!.id,
  ];
  projection.dispose();
  return rows;
}

void main() {
  for (final grouped in [false, true]) {
    for (final size in [50, 3000]) {
      test(
        'rebuilds follow the specified order (grouped: $grouped, $size)',
        () async {
          final random = math.Random(size + (grouped ? 1 : 0));
          final source = [
            for (var i = 0; i < size; i++)
              (
                id: '$i',
                a: random.nextInt(6),
                amount: random.nextInt(40),
                keep: random.nextInt(3) > 0,
              ),
          ];
          final group = GroupManager<_R>(
            options: [
              if (grouped)
                GroupOption<_R, int>(id: 'a', valueBuilder: (r) => r.a),
            ],
          );
          final sort = SortManager<_R>(
            options: [
              ValueSortOption<_R, int>(
                id: 'amount',
                sortIdentifier: (r) => r.amount,
              ),
            ],
          );
          final filter = FilterManager<_R>(
            filters: [
              Filter<_R, bool>(id: 'keep', test: (r, v) => r.keep == v),
            ],
          );
          final controller = CollectionController<_R>(
            keyOf: (r) => r.id,
            group: group,
            sort: sort,
            filter: filter,
          )..addAll(source);
          addTearDown(() {
            controller.dispose();
            group.close();
            sort.close();
            filter.close();
          });
          filter['keep']!.add(true);
          expect(_actual(controller), _expected(source, grouped: grouped));
          // Clearing the filter reuses the sorted copy.
          filter['keep']!.clear();
          expect(
            _actual(controller),
            _expected([
              for (final r in source)
                (id: r.id, a: r.a, amount: r.amount, keep: true),
            ], grouped: grouped),
          );
          // Toggling the direction reuses the order (ties keep source order).
          sort.setSortOrder(SortOrder.descending);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
          expect(
            _actual(controller),
            _expected(
              [
                for (final r in source)
                  (id: r.id, a: r.a, amount: r.amount, keep: true),
              ],
              grouped: grouped,
              descending: true,
            ),
          );
        },
      );
    }
  }

  test('nested and multi-value groups keep first-appearance order', () {
    final random = math.Random(11);
    final source = [
      for (var i = 0; i < 2000; i++)
        (
          id: '$i',
          a: random.nextInt(4),
          amount: random.nextInt(50),
          keep: random.nextInt(4) > 0,
        ),
    ];
    // Outer: two tags per item (multi-value); inner: amount band.
    List<String> tags(_R r) => ['t${r.a}', 't${(r.a + r.amount) % 5}'];
    String band(_R r) => 'b${r.amount ~/ 10}';
    final group = GroupManager<_R>(
      options: [
        GroupOption<_R, String>.multi(id: 'tag', valuesBuilder: tags),
        GroupOption<_R, String>(id: 'band', order: 1, valueBuilder: band),
      ],
    );
    final sort = SortManager<_R>(
      options: [
        ValueSortOption<_R, int>(id: 'amount', sortIdentifier: (r) => r.amount),
      ],
    );
    final filter = FilterManager<_R>(
      filters: [Filter<_R, bool>(id: 'keep', test: (r, v) => r.keep == v)],
    );
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      group: group,
      sort: sort,
      filter: filter,
    )..addAll(source);
    addTearDown(() {
      controller.dispose();
      group.close();
      sort.close();
      filter.close();
    });
    filter['keep']!.add(true);
    // Expected order of sections: first appearance among kept source items.
    final outer = <String, List<String>>{};
    for (final r in source.where((r) => r.keep)) {
      for (final tag in {...tags(r)}) {
        final inner = outer[tag] ??= [];
        if (!inner.contains(band(r))) inner.add(band(r));
      }
    }
    final actual = <String, List<String>>{
      for (final node in controller.root.children)
        groupKeyOf(node.id): [
          for (final child in node.children) groupKeyOf(child.id),
        ],
    };
    expect(actual.keys.toList(), outer.keys.toList());
    expect(actual, outer);
  });
}
