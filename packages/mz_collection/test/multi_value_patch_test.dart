// Updates under a multi-value grouping (GroupOption.multi) patch the
// structure in place: an item is replaced in the sections it stays in,
// leaves the ones its new values drop and joins the ones they add, and the
// structure (and a projection over it) is the one a rebuild makes, at the
// cost of a single-value update.

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String id, String team, List<String> tags, int n});
typedef _Controller = CollectionController<_R>;

int _valueReads = 0;

GroupOption<_R, String> _team({
  bool sorted = false,
  int order = 0,
}) => GroupOption<_R, String>(
  id: 'team',
  order: order,
  valueBuilder: (r) => r.team,
  sortOption: sorted
      ? ValueSortOption<String, String>(id: 'v', sortIdentifier: (v) => v)
      : null,
);

GroupOption<_R, String> _tags({bool sorted = false}) =>
    GroupOption<_R, String>.multi(
      id: 'tags',
      valuesBuilder: (r) {
        _valueReads++;
        return r.tags;
      },
      sortOption: sorted
          ? ValueSortOption<String, String>(id: 'v', sortIdentifier: (v) => v)
          : null,
    );

/// The structure as nested lists: `id[items](children)`, expansion left
/// out.
String _shape(Node<_R> node) {
  final items = [for (final r in node) r.id].join(',');
  final children = [for (final child in node.children) _shape(child)];
  final id = node.hasParent ? node.id : 'root';
  return '$id[$items]${children.isEmpty ? '' : '(${children.join(' ')})'}';
}

final class _Fx {
  _Fx(
    List<GroupOption<_R, dynamic>> Function() options, {
    bool sorted = false,
    bool filtered = false,
  }) : _options = options,
       _sorted = sorted,
       _filtered = filtered;

  final List<GroupOption<_R, dynamic>> Function() _options;
  final bool _sorted;
  final bool _filtered;
  final _disposers = <void Function()>[];

  CollectionController<_R> make(List<_R> items) {
    final group = GroupManager<_R>(options: _options());
    final sort = _sorted
        ? SortManager<_R>(
            options: [
              ValueSortOption<_R, int>(id: 'n', sortIdentifier: (r) => r.n),
            ],
          )
        : null;
    final filter = _filtered
        ? FilterManager<_R>(
            filters: [Filter<_R, int>(id: 'min', test: (r, v) => r.n >= v)],
          )
        : null;
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      group: group,
      sort: sort,
      filter: filter,
    )..addAll(items);
    filter?['min']!.add(3);
    _disposers.add(() {
      controller.dispose();
      group.dispose();
      sort?.dispose();
      filter?.dispose();
    });
    return controller;
  }

  void dispose() {
    for (final dispose in _disposers) {
      dispose();
    }
  }
}

List<_R> _records(int count) => [
  for (var i = 0; i < count; i++)
    (
      id: 'r$i',
      team: 't${i % 2}',
      tags: [if (i.isEven) 'x', if (i % 3 == 0) 'y', if (i % 5 == 0) 'z'],
      n: i,
    ),
];

void main() {
  test('an update that keeps its sections patches them, no rebuild', () {
    final fx = _Fx(() => [_tags()], sorted: true);
    addTearDown(fx.dispose);
    final c = fx.make(_records(200));
    final changes = <CollectionChange>[];
    c.addChangeListener(() => changes.addAll(c.changes));
    _valueReads = 0;
    // r6 is in x and y; a new n moves it within both.
    c.update('r6', (r) => (id: r.id, team: r.team, tags: r.tags, n: 150));
    expect(_valueReads, lessThan(10));
    expect(changes.whereType<CollectionRebuilt>(), isEmpty);
    expect(_shape(c.root), _shape(fx.make(c.sourceItems.toList()).root));
  });

  test('an update that changes its sections re-places it', () {
    final fx = _Fx(() => [_team(), _tags()]);
    addTearDown(fx.dispose);
    final c = fx.make(_records(30));
    _valueReads = 0;
    // r6 (x, y) goes to y and z.
    c.update('r6', (r) => (id: r.id, team: r.team, tags: ['y', 'z'], n: r.n));
    expect(_valueReads, lessThan(10));
    expect(_shape(c.root), _shape(fx.make(c.sourceItems.toList()).root));
    // To no tags: it stays at its team.
    c.update('r6', (r) => (id: r.id, team: r.team, tags: const [], n: r.n));
    expect(_shape(c.root), _shape(fx.make(c.sourceItems.toList()).root));
  });

  for (final (name, edit) in <(String, void Function(_Controller, _R))>[
    ('update', (c, r) => c.update(r.id, (_) => r)),
    ('upsert', (c, r) => c.upsert(r)),
    ('upsertAll', (c, r) => c.upsertAll([r])),
    (
      'applyDiff',
      (c, r) => c.applyDiff(removals: ['r9'], upserts: [r]),
    ),
  ]) {
    test('$name that turns the tags around and changes the team', () {
      final fx = _Fx(() => [_tags(), _team(order: 1)]);
      addTearDown(fx.dispose);
      final c = fx.make([
        (id: 'a', team: 'red', tags: ['x', 'y'], n: 0),
        for (var i = 0; i < 12; i++) (id: 'r$i', team: 't', tags: ['q'], n: 0),
      ]);
      edit(c, (id: 'a', team: 'blue', tags: ['y', 'x'], n: 0));
      expect(
        [for (final section in c.root.children) section.id],
        ['tags:y', 'tags:x', 'tags:q'],
      );
      expect(_shape(c.root), _shape(fx.make(c.sourceItems.toList()).root));
    });
  }

  for (final (name, to) in [('its neighbour', 2), ('all of them', 0)]) {
    test('an item that moves before $name in two shared sections', () {
      final fx = _Fx(() => [_tags()]);
      addTearDown(fx.dispose);
      final c = fx.make([
        (id: 'p', team: 't', tags: ['x', 'y'], n: 0),
        (id: 'q', team: 't', tags: ['z'], n: 0),
        (id: 'r', team: 't', tags: ['w', 'v'], n: 0),
        (id: 's', team: 't', tags: ['v', 'w', 'y', 'x'], n: 0),
      ])..move(3, to);
      expect(_shape(c.root), _shape(fx.make(c.sourceItems.toList()).root));
    });
  }

  test('no section is the one of an item, whatever came before', () {
    final fx = _Fx(() => [_tags()]);
    addTearDown(fx.dispose);
    final c = fx.make([(id: 'a', team: 't', tags: const [], n: 0)]);
    void expectNone() {
      for (final item in c.sourceItems) {
        expect(c.sectionOf(item.id), isNull, reason: '$item');
        expect(c.sectionIdOf(item.id), isNull, reason: '$item');
        expect(c.sectionIndexOf(item.id), -1, reason: '$item');
      }
    }

    expectNone();
    c.add((id: 'b', team: 't', tags: ['x'], n: 0));
    expectNone();
    c.update('a', (r) => (id: 'a', team: 't', tags: ['x', 'y'], n: 0));
    expectNone();
  });

  test('a projection over the patched structure is a fresh one', () {
    final fx = _Fx(() => [_team(), _tags()], sorted: true);
    addTearDown(fx.dispose);
    final c = fx.make(_records(40));
    final projection = CollectionProjection<_R>(controller: c);
    addTearDown(projection.dispose);
    projection.slotIds();
    c
      ..update('r6', (r) => (id: r.id, team: r.team, tags: ['z'], n: 1))
      ..update('r9', (r) => (id: r.id, team: 't0', tags: ['x', 'q'], n: 99));
    final fresh = CollectionProjection<_R>(
      controller: fx.make(c.sourceItems.toList()),
    );
    addTearDown(fresh.dispose);
    expect(projection.slotIds(), fresh.slotIds());
  });

  for (final (name, options, sorted, filtered) in [
    ('tags', () => [_tags()], false, false),
    ('tags, sorted items', () => [_tags()], true, false),
    ('team and tags, sorted items', () => [_team(), _tags()], true, true),
    ('sorted team and tags', () => [_team(sorted: true), _tags()], true, false),
    ('sorted tags, sorted items', () => [_tags(sorted: true)], true, false),
    ('team and tags, filtered', () => [_team(), _tags()], false, true),
    (
      'sorted team and sorted tags',
      () => [_team(sorted: true), _tags(sorted: true)],
      true,
      false,
    ),
  ]) {
    test('random updates match a rebuild ($name)', () {
      var patched = 0;
      for (final seed in fuzzSeeds(20)) {
        final random = math.Random(seed);
        final fx = _Fx(options, sorted: sorted, filtered: filtered);
        final c = fx.make(_records(24));
        final projection = CollectionProjection<_R>(controller: c);
        var rebuilt = false;
        c.addChangeListener(
          () => rebuilt |= c.changes.any((e) => e is CollectionRebuilt),
        );
        const pool = ['x', 'y', 'z', 'w'];
        for (var step = 0; step < 30; step++) {
          final id = 'r${random.nextInt(24)}';
          rebuilt = false;
          c.update(
            id,
            (r) => (
              id: r.id,
              team: random.nextBool() ? r.team : 't${random.nextInt(3)}',
              tags: [
                for (final tag in pool)
                  if (random.nextInt(3) == 0) tag,
              ],
              n: random.nextInt(30),
            ),
          );
          final fresh = fx.make(c.sourceItems.toList());
          final freshProjection = CollectionProjection<_R>(controller: fresh);
          expect(
            _shape(c.root),
            _shape(fresh.root),
            reason: 'seed $seed step $step',
          );
          expect(
            projection.slotIds(),
            freshProjection.slotIds(),
            reason: 'seed $seed step $step',
          );
          freshProjection.dispose();
          if (!rebuilt) patched++;
        }
        projection.dispose();
        fx.dispose();
      }
      // Only updates that open or empty a section rebuild.
      expect(patched, greaterThan(100));
    });
  }
}
