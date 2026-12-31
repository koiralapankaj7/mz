import 'dart:async';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, int a, int b});

List<_Row> _rows(int count, [int from = 0]) => [
  for (var i = from; i < from + count; i++)
    (id: '$i', a: i % 5, b: (i ~/ 5) % 3),
];

CollectionController<_Row> _controller({
  bool grouped = true,
  bool sorted = false,
  int count = 60,
}) {
  final controller = CollectionController<_Row>(
    keyOf: (r) => r.id,
    group: grouped
        ? GroupManager<_Row>(
            options: [
              GroupOption<_Row, int>(id: 'a', valueBuilder: (r) => r.a),
              GroupOption<_Row, int>(
                id: 'b',
                valueBuilder: (r) => r.b,
                order: 1,
              ),
            ],
          )
        : null,
    sort: sorted
        ? SortManager<_Row>(
            options: [
              ValueSortOption<_Row, int>(id: 'b', sortIdentifier: (r) => r.b),
            ],
          )
        : null,
  )..addAll(_rows(count));
  addTearDown(controller.dispose);
  return controller;
}

/// Every position of [actual] matches a projection built from scratch.
void _expectMatchesRebuild(CollectionProjection<_Row> actual) {
  final fresh = CollectionProjection<_Row>(controller: actual.controller);
  addTearDown(fresh.dispose);
  expect(actual.totalSlots, fresh.totalSlots);
  for (var i = 0; i < fresh.totalSlots; i++) {
    expect(actual.isHeader(i), fresh.isHeader(i), reason: 'header at $i');
    expect(
      identical(actual.getItem(i), fresh.getItem(i)),
      isTrue,
      reason: 'item at $i',
    );
    expect(actual.headerAt(i)?.groupId, fresh.headerAt(i)?.groupId);
  }
}

/// Records each notification's [CollectionController.changes].
List<List<CollectionChange>> _record(CollectionController<_Row> controller) {
  final seen = <List<CollectionChange>>[];
  controller.addChangeListener(() => seen.add([...controller.changes]));
  return seen;
}

void main() {
  group('CollectionController.batch', () {
    test('several mutations notify once and rebuild the projection once', () {
      final controller = _controller();
      final projection = CollectionProjection<_Row>(controller: controller);
      addTearDown(projection.dispose);
      var projected = 0;
      projection.addChangeListener(() => projected++);
      final seen = _record(controller);
      final serial = controller.changeSerial;

      controller.batch(() {
        controller
          // A new group: the batch reports a rebuild.
          ..add((id: 'x', a: 9, b: 2))
          ..remove('3')
          ..update('7', (r) => (id: r.id, a: 4, b: 0))
          ..addAll(_rows(5, 100));
        // Reads inside the batch see every edit.
        expect(controller.sourceItems.length, 65);
        expect(controller.sectionIdOf('7'), startsWith('a:4/'));
        expect(controller.isBatching, isTrue);
        expect(controller.hasPendingChanges, isTrue);
        expect(seen, isEmpty);
      });

      // One rebuild per kind of change the batch merged.
      expect(seen, hasLength(1));
      expect(
        [for (final change in seen.single) (change as CollectionRebuilt).cause],
        [
          CollectionRebuildCause.added,
          CollectionRebuildCause.removed,
          CollectionRebuildCause.updated,
        ],
      );
      expect(projected, 1);
      expect(projection.changes, [const ProjectionReset()]);
      expect(controller.changeSerial, serial + 1);
      expect(controller.isBatching, isFalse);
      expect(controller.hasPendingChanges, isFalse);
      _expectMatchesRebuild(projection);
    });

    test('one mutation reports its own changes', () {
      final controller = _controller();
      final unbatched = _controller();
      final seen = _record(controller);
      final expected = _record(unbatched);
      controller.batch(() => controller.add((id: 'x', a: 1, b: 2)));
      unbatched.add((id: 'x', a: 1, b: 2));
      expect(seen, hasLength(1));
      expect(seen.single, isNot(contains(isA<CollectionRebuilt>())));
      expect(
        [for (final c in seen.single) c.runtimeType],
        [for (final c in expected.single) c.runtimeType],
      );
    });

    test('in-place updates stay incremental, each position once', () {
      final controller = _controller();
      final projection = CollectionProjection<_Row>(controller: controller);
      addTearDown(projection.dispose);
      final seen = _record(controller);
      controller.batch(() {
        for (final key in ['1', '2', '1', '6']) {
          // Same group values: the items keep their places.
          controller.update(key, (r) => (id: r.id, a: r.a, b: r.b));
        }
      });
      expect(seen, hasLength(1));
      expect(seen.single, everyElement(isA<CollectionItemUpdated>()));
      expect(seen.single, hasLength(3));
      expect(projection.changes, everyElement(isA<ProjectionUpdate>()));
      expect(projection.changes, hasLength(3));
      _expectMatchesRebuild(projection);
    });

    test('nested batches notify once, after the outermost', () {
      final controller = _controller();
      final seen = _record(controller);
      controller.batch(() {
        controller.batch(() => controller.remove('1'));
        expect(seen, isEmpty);
        expect(controller.isBatching, isTrue);
        controller.batch(() => controller.remove('2'));
        expect(seen, isEmpty);
      });
      // Each removal in order: the first item of its group and subgroup
      // goes, and both move after the ones that now appear before them.
      expect(seen, hasLength(1));
      expect(
        [for (final change in seen.single) change.runtimeType],
        [
          for (var i = 0; i < 2; i++) ...[
            CollectionItemRemoved,
            CollectionSectionMoved,
            CollectionSectionMoved,
          ],
        ],
      );
    });

    test('returns what the callback returns', () {
      final controller = _controller();
      final added = controller.batch(() => controller.addAll(_rows(3, 200)));
      expect(added, 3);
    });

    test('an error still notifies the changes made before it', () {
      final controller = _controller();
      final projection = CollectionProjection<_Row>(controller: controller);
      addTearDown(projection.dispose);
      final seen = _record(controller);
      expect(
        () => controller.batch<void>(() {
          controller
            ..remove('1')
            ..remove('2');
          throw StateError('boom');
        }),
        throwsStateError,
      );
      expect(seen, hasLength(1));
      expect(seen.single, isNot(contains(isA<CollectionRebuilt>())));
      expect(controller.isBatching, isFalse);
      expect(controller.hasPendingChanges, isFalse);
      _expectMatchesRebuild(projection);

      // An error in a nested batch propagates through the outer one, which
      // notifies once.
      seen.clear();
      expect(
        () => controller.batch(() {
          controller
            ..remove('3')
            ..batch<void>(() {
              controller.remove('4');
              throw ArgumentError('inner');
            });
        }),
        throwsArgumentError,
      );
      expect(seen, hasLength(1));
      expect(controller.sourceItems.map((r) => r.id), isNot(contains('4')));
      _expectMatchesRebuild(projection);

      // Later notifications are unaffected.
      seen.clear();
      controller.remove('5');
      expect(seen, hasLength(1));
      _expectMatchesRebuild(projection);
    });

    test('nothing changed: no notification', () {
      final controller = _controller();
      final seen = _record(controller);
      controller.batch(() {
        controller
          ..remove('missing')
          ..add((id: '1', a: 1, b: 1)); // Duplicate key: ignored.
      });
      expect(seen, isEmpty);
    });

    group('a change of the remote query', () {
      ({
        CollectionController<_Row> controller,
        SortManager<_Row> sort,
        FilterManager<_Row> filter,
        List<PageRequest> requests,
      })
      remote() {
        final requests = <PageRequest>[];
        final sort = SortManager<_Row>(
          options: [
            ValueSortOption<_Row, int>(
              id: 'a',
              sortIdentifier: (r) => r.a,
              source: TransformSource.remote,
            ),
          ],
        );
        final filter = FilterManager<_Row>(
          filters: [
            Filter<_Row, int>(
              id: 'b',
              test: (r, b) => r.b == b,
              source: TransformSource.remote,
              values: const [1],
            ),
          ],
        );
        final controller = CollectionController<_Row>(
          keyOf: (r) => r.id,
          sort: sort,
          filter: filter,
          dataLoader: (request) async {
            requests.add(request);
            return PageResponse(items: _rows(5), nextToken: PageToken.end);
          },
        );
        addTearDown(() {
          controller.dispose();
          sort.dispose();
          filter.dispose();
        });
        return (
          controller: controller,
          sort: sort,
          filter: filter,
          requests: requests,
        );
      }

      test('that the batch undoes asks the server nothing', () async {
        final (:controller, :sort, :filter, :requests) = remote();
        await controller.load();
        final option = sort.allOptions.single;
        sort.add(option, order: SortOrder.ascending);
        await pumpEventQueue();
        requests.clear();
        final refreshes = <Future<void>>[];
        controller.addRemoteRefreshListener(refreshes.add);

        // The same remote sort and filter values again (CVEvent.setSorts
        // and setFilters do this).
        final filterB = filter['b']!;
        controller.batch(() {
          sort
            ..clearSorts()
            ..add(option, order: SortOrder.ascending);
          filter
            ..clearAll()
            ..add(filterB);
          filterB.add(1);
        });
        await pumpEventQueue();
        expect(requests, isEmpty);
        expect(refreshes, isEmpty);
      });

      test('reloads once, after the batch, with the final query', () async {
        final (:controller, :sort, :filter, :requests) = remote();
        await controller.load();
        requests.clear();
        final refreshes = <Future<void>>[];
        controller.addRemoteRefreshListener(refreshes.add);

        controller.batch(() {
          sort.add(sort.allOptions.single, order: SortOrder.descending);
          filter['b']!.add(2);
          expect(requests, isEmpty, reason: 'not while the batch runs');
        });
        expect(refreshes, hasLength(1));
        await pumpEventQueue();
        expect(requests, hasLength(1));
        expect(
          requests.single.sort?.single,
          isA<SortCriteria>().having(
            (s) => s.order,
            'order',
            SortOrder.descending,
          ),
        );
        expect(requests.single.filters?.single.values, {1, 2});
      });
    });

    test('selection changes are held and notified once', () {
      final controller = _controller();
      final seen = _record(controller);
      controller.batch(() {
        controller.selection
          ..select('1', state: Tristate.yes)
          ..select('2', state: Tristate.yes);
        expect(seen, isEmpty);
      });
      expect(seen, [<CollectionChange>[]]);
      expect(controller.selection.isSelected('2'), isTrue);
    });

    test('disposing inside a batch notifies nothing', () {
      final controller = _controller();
      final seen = _record(controller);
      controller.batch(() {
        controller
          ..remove('1')
          ..dispose();
      });
      expect(seen, isEmpty);
      expect(() => controller.batch(() {}), throwsStateError);
    });

    test('CollectionEdits transactions, undo and redo notify once', () async {
      final controller = _controller();
      final edits = CollectionEdits<_Row>(controller);
      addTearDown(edits.dispose);
      final seen = _record(controller);
      void setB(String key, int b) => edits.setField(
        key,
        'b',
        b,
        read: (r) => r.b,
        write: (r, v) => (id: r.id, a: r.a, b: v! as int),
      );
      edits.transaction(() {
        setB('1', 2);
        setB('2', 0);
        edits.remove('3');
      });
      expect(seen, hasLength(1));
      seen.clear();
      await edits.undo();
      expect(seen, hasLength(1));
      expect(controller['3'], isNotNull);
      expect(controller['1']!.b, 0);
      seen.clear();
      await edits.redo();
      expect(seen, hasLength(1));
      expect(controller['3'], isNull);
      // Undo puts a removed row back where it was (sourceIndexOf).
      await edits.undo();
      expect(controller.sourceIndexOf('3'), 3);
    });

    for (final (name, grouped, sorted) in [
      ('flat', false, false),
      ('flat sorted', false, true),
      ('grouped', true, false),
      ('grouped sorted', true, true),
    ]) {
      test('random batches keep the projection exact: $name', () {
        final controller = _controller(grouped: grouped, sorted: sorted);
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(projection.dispose);
        var notifications = 0;
        controller.addChangeListener(() => notifications++);
        final random = math.Random(name.length);
        var next = 1000;
        for (var round = 0; round < 30; round++) {
          final before = notifications;
          final edits = 1 + random.nextInt(6);
          controller.batch(() {
            for (var e = 0; e < edits; e++) {
              final keys = controller.sourceItems.map((r) => r.id).toList();
              switch (random.nextInt(4)) {
                case 0:
                  final id = next++;
                  controller.add((id: '$id', a: id % 5, b: id % 3));
                case 1 when keys.isNotEmpty:
                  controller.remove(keys[random.nextInt(keys.length)]);
                case 2 when keys.isNotEmpty:
                  controller.update(
                    keys[random.nextInt(keys.length)],
                    (r) => (id: r.id, a: random.nextInt(5), b: r.b),
                  );
                default:
                  controller.selection.select(
                    '${random.nextInt(60)}',
                    state: Tristate.toggle,
                  );
              }
            }
          });
          expect(notifications - before, lessThanOrEqualTo(1));
          _expectMatchesRebuild(projection);
        }
      });
    }

    group('items that move', () {
      // A batch whose edits move items (a sort key or a group value
      // changes, a remove or an add) reports each edit's changes in order,
      // as one edit's changes are: readers patch instead of starting over.
      for (final (name, grouped, sorted) in [
        ('flat sorted', false, true),
        ('grouped', true, false),
        ('grouped sorted', true, true),
      ]) {
        test('are reported in order, not as a rebuild: $name', () {
          final controller = _controller(
            grouped: grouped,
            sorted: sorted,
            count: 400,
          );
          var reads = 0;
          final aggregations = AggregationManager<_Row>(
            aggregations: [
              Aggregation.count<_Row>(id: 'count'),
              Aggregation.sum<_Row>(
                id: 'sum',
                valueGetter: (r) {
                  reads++;
                  return int.parse(r.id);
                },
              ),
            ],
          );
          final projection = CollectionProjection<_Row>(
            controller: controller,
            aggregations: aggregations,
          );
          addTearDown(() {
            projection.dispose();
            aggregations.dispose();
          });
          List<Object?> totals() => [
            for (var i = 0; i < projection.totalSlots; i++)
              if (projection.isHeader(i)) projection.aggregatesAt(i)!.toMap(),
            projection.totalAggregates!.toMap(),
          ];
          List<Object?> oracle() {
            final fresh = AggregationManager<_Row>(
              aggregations: [
                Aggregation.count<_Row>(id: 'count'),
                Aggregation.sum<_Row>(
                  id: 'sum',
                  valueGetter: (r) => int.parse(r.id),
                ),
              ],
            );
            addTearDown(fresh.dispose);
            return [
              for (var i = 0; i < projection.totalSlots; i++)
                if (projection.headerAt(i) case final info?)
                  fresh.aggregate(info.node.flattenedItems.toList()).toMap(),
              fresh.aggregate(controller.sourceItems).toMap(),
            ];
          }

          totals();
          final seen = _record(controller);
          final random = math.Random(name.length);
          var next = 1000;
          for (var round = 0; round < 20; round++) {
            // Keys of the items the queued updates move: the first items
            // of unsorted groups stay put (those moves rebuild).
            final keys = controller.sourceItems
                .skip(40)
                .map((r) => r.id)
                .toList();
            for (var e = 0; e < 6; e++) {
              final key = keys[random.nextInt(keys.length)];
              final row = controller[key]!;
              controller.queueUpdate((id: key, a: row.a, b: (row.b + 1) % 3));
            }
            reads = 0;
            controller.batch(() {
              controller
                ..flushUpdates()
                ..remove(keys[random.nextInt(keys.length)])
                ..add((id: '${next++}', a: random.nextInt(5), b: 1));
            });
            expect(seen.last, isNot(contains(isA<CollectionRebuilt>())));
            expect(
              projection.changes,
              isNot(contains(isA<ProjectionReset>())),
            );
            _expectMatchesRebuild(projection);
            expect(totals(), oracle());
            // Each moved item is read once per section above it and in the
            // totals: no pass over a section.
            expect(reads, lessThan(60));
          }
        });
      }
    });

    test(
      'afterBatch calls once the outermost batch has told its listeners',
      () {
        final controller = _controller();
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(projection.dispose);
        final calls = <String>[];
        controller.addListener(() => calls.add('listener'));
        void call(String name) => controller.afterBatch(() {
          calls.add(name);
          _expectMatchesRebuild(projection);
        });

        call('now');
        expect(calls, ['now']);
        controller.batch(() {
          controller.batch(() {
            controller.removeAll(['1', '2', '3']);
            call('first');
          });
          controller.remove('4');
          call('second');
          expect(calls, ['now']);
        });
        expect(calls, ['now', 'listener', 'first', 'second']);

        expect(
          () => controller.batch(() {
            call('third');
            throw StateError('Edits');
          }),
          throwsStateError,
        );
        expect(calls.last, 'third');
        controller.batch(() {});
        expect(calls, ['now', 'listener', 'first', 'second', 'third']);
      },
    );

    for (final edits in <String, void Function(CollectionController<_Row>)>{
      'a batch': (controller) => controller.batch(() {
        controller.removeAll(['1', '2', '3']);
      }),
      'a change': (controller) => controller.remove('1'),
    }.entries) {
      test('afterBatch waits for all listeners of ${edits.key}', () {
        final controller = _controller();
        final calls = <String>[];
        controller.addListener(() {
          calls.add('first');
          controller
            ..afterBatch(() => calls.add('after'))
            ..batch(() {});
        });
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(projection.dispose);
        controller
          ..addListener(() => calls.add('last'))
          ..afterBatch(() => _expectMatchesRebuild(projection));
        edits.value(controller);
        expect(calls, ['first', 'last', 'after']);
      });
    }

    test('an error of afterBatch is handled like one of a listener', () {
      final controller = _controller();
      final calls = <String>[];
      final errors = <Object>[];
      runZonedGuarded(
        () => expect(
          () => controller.batch(() {
            controller
              ..afterBatch(() => throw StateError('Callback'))
              ..afterBatch(() => calls.add('next'));
            throw const FormatException('Edits');
          }),
          throwsFormatException,
        ),
        (error, _) => errors.add(error),
      );
      expect(calls, ['next']);
      expect(errors, [isStateError]);
    });
  });
}
