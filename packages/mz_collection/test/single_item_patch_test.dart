import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/structure/group_id.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String id, int a, int b, int amount});

/// Visible structure: headers by group id, items by key, with depth.
List<String> _shape(CollectionController<_R> controller) {
  final projection = CollectionProjection<_R>(controller: controller);
  final rows = [
    for (var i = 0; i < projection.totalSlots; i++)
      if (projection.isHeader(i))
        'H${groupKeysOf(projection.headerAt(i)!.groupId).join('/')}'
            '@${projection.depthAt(i)}'
      else
        '${projection.getItem(i)!.id}@${projection.depthAt(i)}',
  ];
  projection.dispose();
  return rows;
}

void main() {
  for (final (name, grouped, sortGroups, sorted, filtered) in [
    ('flat', false, false, false, false),
    ('flat sorted', false, false, true, false),
    ('grouped', true, false, false, false),
    ('grouped sorted', true, false, true, false),
    ('grouped, sorted groups', true, true, true, false),
    ('grouped, sorted, filtered', true, false, true, true),
  ]) {
    for (final seed in fuzzSeeds(8)) {
      test('random patches match a rebuild: $name, seed $seed', () {
        final random = math.Random(seed * 31 + name.length);
        _R row(int id) => (
          id: '$id',
          a: random.nextInt(4),
          b: random.nextInt(3),
          amount: random.nextInt(20),
        );
        final group = GroupManager<_R>(
          options: [
            if (grouped) ...[
              GroupOption<_R, int>(
                id: 'a',
                valueBuilder: (r) => r.a,
                sortOption: sortGroups
                    ? ValueSortOption<int, int>(
                        id: 'ga',
                        sortIdentifier: (v) => v,
                      )
                    : null,
              ),
              GroupOption<_R, int>(
                id: 'b',
                order: 1,
                valueBuilder: (r) => r.b == 0 ? null : r.b,
              ),
            ],
          ],
        );
        final sort = SortManager<_R>(
          options: [
            if (sorted)
              ValueSortOption<_R, int>(
                id: 'amount',
                sortIdentifier: (r) => r.amount,
              ),
          ],
        );
        final filter = FilterManager<_R>(
          filters: [
            Filter<_R, int>(id: 'even', test: (r, _) => r.amount.isEven),
          ],
        );
        if (filtered) filter['even']!.add(0);
        CollectionController<_R> make() => CollectionController<_R>(
          keyOf: (r) => r.id,
          group: group,
          sort: sort,
          filter: filter,
        );
        final patched = make()..addAll([for (var i = 0; i < 40; i++) row(i)]);
        final rebuilt = make();
        // A projection following the patches in place, and a mirror of its
        // slot ids maintained only from the reported edits.
        final live = CollectionProjection<_R>(controller: patched);
        List<String> ids() => [
          for (var i = 0; i < live.totalSlots; i++) live.slotIdAt(i),
        ];
        var mirror = ids();
        var resets = 0;
        var bulkSteps = 0;
        live.addChangeListener(() {
          final changes = live.changes;
          // Where slot [at], inserted by changes[n], is once the later
          // changes apply (the projection shows them all), or null when a
          // later change removes it.
          int? finalPosition(int n, int at) {
            var position = at;
            for (final later in changes.skip(n + 1)) {
              switch (later) {
                case ProjectionInsert(:final index, :final count):
                  if (index <= position) position += count;
                case ProjectionRemove(:final index, :final count):
                  if (index + count <= position) {
                    position -= count;
                  } else if (index <= position) {
                    return null;
                  }
                case ProjectionReset() || ProjectionUpdate():
                  break;
              }
            }
            return position;
          }

          for (final (n, change) in changes.indexed) {
            switch (change) {
              case ProjectionReset():
                resets++;
                mirror = ids();
              case ProjectionInsert(:final index, :final count):
                mirror.insertAll(index, [
                  for (var i = index; i < index + count; i++)
                    switch (finalPosition(n, i)) {
                      final at? => live.slotIdAt(at),
                      null => '(removed later)',
                    },
                ]);
              case ProjectionRemove(:final index, :final count):
                mirror.removeRange(index, index + count);
              case ProjectionUpdate(:final index, :final count):
                for (var i = index; i < index + count; i++) {
                  expect(mirror[i], live.slotIdAt(i));
                }
            }
          }
        });
        addTearDown(() {
          live.dispose();
          patched.dispose();
          rebuilt.dispose();
          group.close();
          sort.close();
          filter.close();
        });
        var next = 40;
        for (var step = 0; step < 300; step++) {
          final keys = [for (final item in patched.sourceItems) item.id];
          switch (random.nextInt(9)) {
            case 8:
              bulkSteps++;
              patched.prependAll([
                for (var i = random.nextInt(4); i >= 0; i--) row(next++),
              ]);
            case 7 when keys.isNotEmpty:
              bulkSteps++;
              final drop = {
                for (var i = random.nextInt(3); i >= 0; i--)
                  keys[random.nextInt(keys.length)],
              };
              final keep = [
                for (final key in keys)
                  if (!drop.contains(key)) key,
              ];
              patched.applyDiff(
                removals: drop,
                upserts: [
                  if (keep.isNotEmpty)
                    switch (patched[keep[random.nextInt(keep.length)]]!) {
                      final r => (
                        id: r.id,
                        a: r.a,
                        b: r.b,
                        amount: random.nextInt(20),
                      ),
                    },
                  if (random.nextBool()) row(next++),
                ],
              );
            case 6 when keys.isNotEmpty:
              bulkSteps++;
              final batch = <_R>[
                for (var i = random.nextInt(4); i >= 0; i--)
                  // Mostly a new amount in the same groups (patched in
                  // place); sometimes new groups too (a rebuild).
                  switch (patched[keys[random.nextInt(keys.length)]]!) {
                    final r when random.nextInt(4) > 0 => (
                      id: r.id,
                      a: r.a,
                      b: r.b,
                      amount: random.nextInt(20),
                    ),
                    final r => (
                      id: r.id,
                      a: random.nextInt(4),
                      b: random.nextInt(3),
                      amount: r.amount,
                    ),
                  },
                if (random.nextBool()) row(next++),
              ];
              patched.upsertAll(batch);
            case 4:
              bulkSteps++;
              final page = [
                for (var i = random.nextInt(6); i >= 0; i--) row(next++),
              ];
              // Occasionally repeat an existing key (it is skipped).
              if (keys.isNotEmpty && random.nextBool()) {
                page.add((id: keys.first, a: 0, b: 0, amount: 0));
              }
              patched.addAll(page);
            case 5 when keys.isNotEmpty:
              bulkSteps++;
              final drop = {
                for (var i = random.nextInt(5); i >= 0; i--)
                  keys[random.nextInt(keys.length)],
              };
              if (random.nextBool()) {
                patched.removeAll(drop);
              } else {
                patched.removeWhere((r) => drop.contains(r.id));
              }
            case 0:
              patched.add(row(next++));
            case 1 when keys.isNotEmpty:
              patched.remove(keys[random.nextInt(keys.length)]);
            case 2 when keys.isNotEmpty:
              final key = keys[random.nextInt(keys.length)];
              final fresh = row(0);
              patched.update(
                key,
                (r) => (id: r.id, a: fresh.a, b: fresh.b, amount: fresh.amount),
              );
            case _ when keys.isNotEmpty:
              final key = keys[random.nextInt(keys.length)];
              final fresh = row(0);
              patched.upsert((
                id: key,
                a: fresh.a,
                b: fresh.b,
                amount: fresh.amount,
              ));
          }
          rebuilt.replaceAll(patched.sourceItems.toList());
          expect(_shape(patched), _shape(rebuilt), reason: '$name step $step');
          expect(mirror, ids(), reason: '$name step $step (edits)');
          expect(patched.length, rebuilt.length);
        }
        // Most patches reach the projection as edits, not resets.
        // (Bulk edits report a reset by design.)
        final singles = 300 - bulkSteps;
        expect(
          resets - bulkSteps,
          lessThan(singles * 3 ~/ 4),
          reason: '$name resets',
        );
      });
    }
  }

  test('patches notify once and keep selection of survivors', () {
    final controller = CollectionController<_R>(keyOf: (r) => r.id)
      ..addAll([for (var i = 0; i < 5; i++) (id: '$i', a: 0, b: 0, amount: i)]);
    addTearDown(controller.dispose);
    controller.selection.select('1');
    controller.selection.select('2');
    var notified = 0;
    controller.addChangeListener(() => notified++);
    controller.remove('1');
    controller.add((id: '9', a: 0, b: 0, amount: 9));
    expect(notified, 2);
    expect(controller.selection.isSelected('1'), isFalse);
    expect(controller.selection.isSelected('2'), isTrue);
    expect([for (final r in controller.items) r.id], ['0', '2', '3', '4', '9']);
  });

  test('applyDiff keeps a collapsed group its removals empty and its '
      'upserts fill', () {
    for (final sortGroups in [false, true]) {
      for (final moved in [false, true]) {
        final group = GroupManager<_R>(
          options: [
            GroupOption<_R, int>(
              id: 'a',
              valueBuilder: (r) => r.a,
              sortOption: sortGroups
                  ? ValueSortOption<int, int>(
                      id: 'ga',
                      sortIdentifier: (v) => v,
                    )
                  : null,
            ),
          ],
        );
        final controller =
            CollectionController<_R>(
              keyOf: (r) => r.id,
              group: group,
            )..addAll([
              for (var i = 0; i < 8; i++) (id: '$i', a: i % 2, b: 0, amount: i),
              (id: '9', a: 2, b: 0, amount: 9),
            ]);
        addTearDown(() {
          controller.dispose();
          group.close();
        });
        final root = controller.root;
        controller.setExpanded('a:2', expanded: false);
        // Group 2's only item leaves; another (moved or new) takes its place.
        controller.applyDiff(
          removals: ['9'],
          upserts: [
            if (moved)
              (id: '0', a: 2, b: 0, amount: 0)
            else
              (id: '10', a: 2, b: 0, amount: 10),
          ],
        );
        final reason = 'sortGroups: $sortGroups, moved: $moved';
        if (!moved) {
          expect(
            identical(controller.root, root),
            isTrue,
            reason: 'patched, $reason',
          );
        }
        expect(
          controller.root.findNode('a:2')!.isCollapsed,
          isTrue,
          reason: reason,
        );
        expect(
          controller.root.findNode('a:0')!.isCollapsed,
          isFalse,
          reason: reason,
        );
      }
    }
  });

  test('pages append and leave in place, keeping expansion', () {
    final group = GroupManager<_R>(
      options: [GroupOption<_R, int>(id: 'a', valueBuilder: (r) => r.a)],
    );
    final sort = SortManager<_R>(
      options: [
        ValueSortOption<_R, int>(id: 'amount', sortIdentifier: (r) => r.amount),
      ],
    );
    final controller =
        CollectionController<_R>(
          keyOf: (r) => r.id,
          group: group,
          sort: sort,
        )..addAll([
          for (var i = 0; i < 100; i++)
            (id: '$i', a: i % 3, b: 0, amount: i % 7),
        ]);
    addTearDown(() {
      controller.dispose();
      group.close();
      sort.close();
    });
    final root = controller.root;
    controller.root.children.first.collapse(notify: false);
    controller.addAll([
      for (var i = 100; i < 110; i++) (id: '$i', a: i % 4, b: 0, amount: 3),
    ]);
    expect(identical(controller.root, root), isTrue, reason: 'patched');
    expect(controller.root.children.first.isCollapsed, isTrue);
    expect(controller.root.children.last.id, 'a:3', reason: 'new group last');
    controller.removeWhere((r) => r.id.startsWith('10') && r.id.length == 3);
    expect(identical(controller.root, root), isTrue, reason: 'patched');
    expect(
      [for (final n in controller.root.children) n.id],
      ['a:0', 'a:1', 'a:2'],
    );
    expect(controller.length, 100);
    // Updates that keep their groups re-sort in place.
    controller.upsertAll([
      for (var i = 0; i < 6; i++) (id: '$i', a: i % 3, b: 0, amount: 6 - i),
    ]);
    expect(identical(controller.root, root), isTrue, reason: 'patched');
    expect(controller['5']!.amount, 1);
  });
}
