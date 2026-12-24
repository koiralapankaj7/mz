// Which items closed sections and branches hide.

import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, int cat, int kind, String? parent});

enum _Shape { flat, grouped, tags, tree, groupedTree }

class _Case {
  _Case(this.shape, this.random) {
    final tree = shape == _Shape.tree || shape == _Shape.groupedTree;
    controller = CollectionController<_Row>(
      keyOf: (row) => row.id,
      parentKeyOf: tree ? (row) => row.parent : null,
      treeInGroups: shape == _Shape.groupedTree,
      filter: FilterManager(filters: [notCat]),
      group: switch (shape) {
        _Shape.flat || _Shape.tree => null,
        _Shape.tags => GroupManager(
          options: [
            GroupOption<_Row, int>.multi(
              id: 'tags',
              valuesBuilder: (row) => {row.cat, row.kind},
            ),
          ],
        ),
        _ => GroupManager(
          options: [
            GroupOption<_Row, int>(id: 'cat', valueBuilder: (row) => row.cat),
            if (shape == _Shape.grouped)
              GroupOption<_Row, int>(
                id: 'kind',
                valueBuilder: (row) => row.kind,
              ),
          ],
        ),
      },
    );
    for (var i = 0; i < 12; i++) {
      add();
    }
    projection = CollectionProjection<_Row>(controller: controller);
  }

  final _Shape shape;
  final Random random;
  final notCat = Filter<_Row, int>(id: 'cat', test: (row, v) => row.cat != v);
  late final CollectionController<_Row> controller;
  late final CollectionProjection<_Row> projection;
  int _next = 0;

  String _any() =>
      controller.sourceItems[random.nextInt(controller.sourceItems.length)].id;

  void add() => controller.add((
    id: 'r${_next++}',
    cat: random.nextInt(3),
    kind: random.nextInt(2),
    parent: _next > 1 && random.nextInt(4) > 0 ? _any() : null,
  ));

  List<String> ids(Iterable<_Row> rows) =>
      [for (final row in rows) row.id]..sort();

  List<String> hidden(int from, int to) =>
      ids(projection.hiddenItems(from, to));

  void step() {
    switch (random.nextInt(8)) {
      case 0 || 1:
        add();
      case 2 when controller.sourceItems.length > 4:
        controller.remove(_any());
      case 3:
        controller.update(
          _any(),
          (row) => (
            id: row.id,
            cat: random.nextInt(3),
            kind: row.kind,
            parent: row.parent,
          ),
        );
      case 4:
        notCat.isEmpty ? notCat.add(random.nextInt(3)) : notCat.clear();
      default:
        if (projection.isEmpty) return;
        final slot = random.nextInt(projection.totalSlots);
        if (projection.headerAt(slot) case final section?) {
          projection.toggleCollapse(section.groupId);
        } else if (projection.treeAt(slot)?.isBranch ?? false) {
          projection.toggleCollapse(projection.getItem(slot)!.id);
        }
    }
  }

  void check() {
    final slots = projection.totalSlots;
    final all = hidden(0, slots);
    expect(
      [
        ...all,
        for (var i = 0; i < slots; i++)
          if (projection.getItem(i) case final row?) row.id,
      ]..sort(),
      ids(controller.items),
    );
    expect(
      [
        for (var i = 0; i < slots; i++) ...hidden(i, i + 1),
      ]..sort(),
      all,
    );
    final cut = random.nextInt(slots + 1);
    expect([...hidden(0, cut), ...hidden(cut, slots)]..sort(), all);
  }

  void dispose() {
    projection.dispose();
    controller.dispose();
  }
}

void main() {
  for (final shape in _Shape.values) {
    test('${shape.name}: with the rows shown they are the items', () {
      var some = 0;
      for (final seed in fuzzSeeds(20)) {
        final it = _Case(shape, Random(seed))..check();
        for (var i = 0; i < 40; i++) {
          final before = it.hidden(0, it.projection.totalSlots);
          final version = it.projection.version;
          it
            ..step()
            ..check();
          final after = it.hidden(0, it.projection.totalSlots);
          if (after.isNotEmpty) some++;
          if ('$after' != '$before') {
            expect(it.projection.version, isNot(version), reason: 'seed $seed');
          }
        }
        it.dispose();
      }
      expect(some, shape == _Shape.flat ? 0 : isPositive);
    });
  }

  test('a range outside the positions is refused', () {
    final it = _Case(_Shape.flat, Random(1));
    expect(() => it.hidden(0, 99), throwsRangeError);
    expect(it.hidden(0, 0), isEmpty);
    it.dispose();
  });
}
