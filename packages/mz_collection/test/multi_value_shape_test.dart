// The structure states whether it groups by a multi-value option
// (`hasMultiValueSections`) from the grouping it was built with, whatever
// sections it holds: a first section without sub-sections, a seeded
// (declared) empty first section, a structure with no multi-value section
// at all yet.

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, String team, List<String> tags});

final _team = GroupOption<_R, String>(id: 'team', valueBuilder: (r) => r.team);
final _tags = GroupOption<_R, String>.multi(
  id: 'tags',
  valuesBuilder: (r) => r.tags,
);

List<_R> _records() => [
  for (var i = 0; i < 3; i++) (id: 'a$i', team: 'a', tags: const <String>[]),
  for (var i = 0; i < 3; i++) (id: 'b$i', team: 'b', tags: const ['x', 'y']),
];

CollectionController<_R> _controller(List<GroupOption<_R, dynamic>> options) {
  final controller = CollectionController<_R>(
    keyOf: (r) => r.id,
    group: GroupManager<_R>(options: options),
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  test('a first section without multi-value sub-sections', () {
    final controller = _controller([_team, _tags])..replaceAll(_records());
    expect(controller.hasMultiValueSections, isTrue);
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(projection.dispose);
    final ids = projection.slotIds();
    expect(ids.toSet(), hasLength(ids.length), reason: '$ids');
  });

  test('a seeded empty first section', () {
    final controller = _controller([_team, _tags])
      ..declareSection(['0'])
      ..replaceAll(_records());
    expect(controller.hasMultiValueSections, isTrue);
  });

  test('no item has a value at the multi-value level', () {
    final controller = _controller([_team, _tags])
      ..replaceAll([
        for (var i = 0; i < 3; i++)
          (id: 'a$i', team: 'a', tags: const <String>[]),
      ]);
    expect(controller.hasMultiValueSections, isTrue);
  });

  test('an item without a value is found where it shows', () {
    final controller = _controller([_tags])
      ..replaceAll(_records().sublist(0, 3));
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(projection.dispose);
    expect(projection.isGrouped, isFalse);
    for (var i = 0; i < 3; i++) {
      expect(projection.indexOfKey('a$i'), i);
      expect(projection.indexOfSlotId(projection.slotIdAt(i)), i);
    }
  });

  test('single-value grouping, no grouping and an empty collection', () {
    expect(
      (_controller([_team])..replaceAll(_records())).hasMultiValueSections,
      isFalse,
    );
    expect(
      (_controller(const [])..replaceAll(_records())).hasMultiValueSections,
      isFalse,
    );
    expect(_controller([_tags]).hasMultiValueSections, isTrue);
  });

  test(
    "structureGrouping is the structure's while a sliced rebuild runs",
    () async {
      final group = GroupManager<_R>(options: [_team, _tags]);
      final controller = CollectionController<_R>(
        keyOf: (r) => r.id,
        group: group,
        sliceThreshold: 2,
        sliceBudget: Duration.zero,
      )..replaceAll(_records());
      addTearDown(controller.dispose);
      await controller.whenSettled();
      expect(controller.structureGrouping.map((o) => o.id), ['team', 'tags']);
      group.clear();
      expect(controller.isRebuilding, isTrue);
      expect(controller.structureGrouping.map((o) => o.id), ['team', 'tags']);
      expect(controller.hasMultiValueSections, isTrue);
      await controller.whenSettled();
      expect(controller.structureGrouping, isEmpty);
      expect(controller.hasMultiValueSections, isFalse);
    },
  );

  for (final (name, options) in [
    ('no groups', <GroupOption<_R, dynamic>>[]),
    ('groups', [_team]),
    ('several values', [_team, _tags]),
  ]) {
    test('the slot ids of an item under another key, $name', () {
      for (final (before, after) in [
        ('b0', 'new'),
        ('b0', '\u0000new'),
        ('b\u00000', 'new'),
        ('\u0001b', 'b\u00000'),
      ]) {
        final controller = _controller(options)
          ..replaceAll([
            (id: 'a', team: '', tags: const []),
            (id: before, team: 'b', tags: const ['x', '', '\u0001y']),
            (id: 'b', team: 'b', tags: const ['x']),
          ]);
        final projection = CollectionProjection<_R>(controller: controller);
        addTearDown(projection.dispose);
        final ids = [
          for (final id in projection.slotIds())
            projection.rekeyedSlotId(id, before, after),
        ];
        controller.rekey(before, (
          id: after,
          team: 'b',
          tags: const ['x', '', '\u0001y'],
        ));
        expect(projection.slotIds(), ids);
        for (final (i, id) in ids.indexed) {
          expect(projection.indexOfSlotId(id), i);
        }
      }
    });
  }
}
