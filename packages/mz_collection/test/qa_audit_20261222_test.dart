import 'dart:async';
import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:mz_collection/export.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

@immutable
class _Row {
  const _Row(this.id, {this.g = '', this.h, this.n = 0, this.p});
  final String id;
  final String g;
  final String? h;
  final num n;
  final String? p;

  @override
  bool operator ==(Object other) =>
      other is _Row &&
      other.id == id &&
      other.g == g &&
      other.h == h &&
      other.n == n &&
      other.p == p;

  @override
  int get hashCode => Object.hash(id, g, h, n, p);

  @override
  String toString() => id;
}

GroupOption<_Row, String> _byG({int order = 0}) =>
    GroupOption<_Row, String>(id: 'g', order: order, valueBuilder: (x) => x.g);

CollectionController<_Row> _grouped() => CollectionController<_Row>(
  keyOf: (x) => x.id,
  group: GroupManager(options: [_byG()]),
);

List<String> _ids(CollectionController<_Row> c) => [
  for (final x in c.items) x.id,
];

List<String> _shown(CollectionController<_Row> c) {
  final p = CollectionProjection<_Row>(controller: c);
  final out = [
    for (var i = 0; i < p.totalSlots; i++)
      if (!p.isHeader(i)) p.getItem(i)!.id,
  ];
  p.dispose();
  return out;
}

CollectionSnapshot _roundTripSnapshot(CollectionSnapshot s) =>
    CollectionSnapshot.fromJson(
      jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
    );

void main() {
  group('COL-1: bindStream snapshot order', () {
    test('preserves snapshot order on non-tail insertion', () async {
      final query = StreamController<List<_Row>>();
      final c = CollectionController<_Row>(keyOf: (x) => x.id)
        ..bindStream(query.stream);
      addTearDown(() async {
        await query.close();
        c.dispose();
      });

      query.add(const [_Row('b'), _Row('a')]);
      await pumpEventQueue();
      expect(_ids(c), ['b', 'a']);

      query.add(const [_Row('c'), _Row('b'), _Row('a')]);
      await pumpEventQueue();
      expect(_ids(c), ['c', 'b', 'a']);
    });

    test('follows a snapshot that only reorders', () async {
      final query = StreamController<List<_Row>>();
      final c = CollectionController<_Row>(keyOf: (x) => x.id)
        ..bindStream(query.stream);
      addTearDown(() async {
        await query.close();
        c.dispose();
      });

      query.add(const [_Row('b'), _Row('a')]);
      await pumpEventQueue();
      query.add(const [_Row('a'), _Row('b')]);
      await pumpEventQueue();
      expect(_ids(c), ['a', 'b']);
    });

    test(
      'identical snapshot remains a no-op with zero notifications',
      () async {
        final query = StreamController<List<_Row>>();
        final c = CollectionController<_Row>(keyOf: (x) => x.id)
          ..bindStream(query.stream);
        addTearDown(() async {
          await query.close();
          c.dispose();
        });

        query.add(const [_Row('a'), _Row('b')]);
        await pumpEventQueue();
        var notifications = 0;
        c.addChangeListener(() => notifications++);
        query.add(const [_Row('a'), _Row('b')]);
        await pumpEventQueue();
        expect(notifications, 0);
      },
    );
  });

  group('COL-2: CollectionEdits.revert past maxEntries', () {
    test('restores all edited fields beyond maxEntries', () async {
      final c = CollectionController<_Row>(keyOf: (x) => x.id)
        ..addAll([for (var i = 0; i < 150; i++) _Row('$i')]);
      final edits = CollectionEdits(c);
      addTearDown(() {
        edits.dispose();
        c.dispose();
      });

      for (var i = 0; i < 150; i++) {
        edits.setField(
          '$i',
          'n',
          7,
          read: (x) => x.n,
          write: (x, v) => _Row(x.id, n: v! as num),
        );
      }
      expect(edits.dirtyKeys.length, 150);

      await edits.revert();
      final edited = c.items.where((x) => x.n != 0).length;
      expect(
        (edited: edited, isDirty: edits.isDirty),
        (
          edited: 0,
          isDirty: false,
        ),
      );
    });

    test('restores added and removed rows beyond maxEntries', () async {
      final c = CollectionController<_Row>(keyOf: (x) => x.id)
        ..addAll([for (var i = 0; i < 20; i++) _Row('$i')]);
      final edits = CollectionEdits(c, maxEntries: 5);
      addTearDown(() {
        edits.dispose();
        c.dispose();
      });

      edits.remove('0');
      edits.add(const _Row('new0'));
      for (var i = 1; i <= 10; i++) {
        edits.setField(
          '$i',
          'n',
          99,
          read: (x) => x.n,
          write: (x, v) => _Row(x.id, n: v! as num),
        );
      }
      await edits.revert();
      expect(edits.isDirty, isFalse);
      expect(c.containsKey('0'), isTrue);
      expect(c.containsKey('new0'), isFalse);
      expect(c.items.where((x) => x.n != 0), isEmpty);
    });
  });

  group('COL-3 & COL-14: restoreState before data and grouped tree', () {
    test('collapsed group restored before items load stays collapsed', () {
      const rows = [_Row('a', g: 'x'), _Row('b', g: 'y')];
      final before = _grouped()
        ..addAll(rows)
        ..setExpanded('g:x', expanded: false);
      final after = _grouped()
        ..restoreState(_roundTripSnapshot(before.captureState()))
        ..addAll(rows);
      addTearDown(() {
        before.dispose();
        after.dispose();
      });

      expect(after.isExpanded('g:x'), isFalse);
      expect(after.isExpanded('g:y'), isTrue);
    });

    test('expanded branch restored before items load stays expanded', () {
      CollectionController<_Row> tree() => CollectionController<_Row>(
        keyOf: (x) => x.id,
        parentKeyOf: (x) => x.p,
      );
      const items = [
        _Row('a'),
        _Row('a1', p: 'a'),
        _Row('b'),
        _Row('b1', p: 'b'),
      ];
      final before = tree()
        ..addAll(items)
        ..setExpanded('a', expanded: true);
      final after = tree()
        ..restoreState(_roundTripSnapshot(before.captureState()))
        ..addAll(items);
      addTearDown(() {
        before.dispose();
        after.dispose();
      });

      expect(after.isExpanded('a'), isTrue);
      expect(after.isExpanded('b'), isFalse);
    });

    test('COL-14 captureState keeps open branches of a grouped tree', () {
      final c =
          CollectionController<_Row>(
              keyOf: (x) => x.id,
              parentKeyOf: (x) => x.p,
              treeInGroups: true,
              group: GroupManager(options: [_byG()]),
            )
            ..addAll(const [_Row('a', g: 'g'), _Row('b', g: 'g', p: 'a')])
            ..setExpanded('a', expanded: true);
      addTearDown(c.dispose);

      final snap = _roundTripSnapshot(c.captureState());
      c
        ..setExpanded('a', expanded: false)
        ..restoreState(snap);
      expect(c.isExpanded('a'), isTrue);
    });
  });

  group('COL-4 & PERF-1: incremental batch patching without O(N) scans', () {
    test('PERF-1 flat applyDiff without removals does not scan all items', () {
      var calls = 0;
      final c = CollectionController<_Row>(
        keyOf: (x) {
          calls++;
          return x.id;
        },
      )..addAll([for (var i = 0; i < 20000; i++) _Row('$i', n: i)]);
      addTearDown(c.dispose);

      calls = 0;
      c.applyDiff(upserts: const [_Row('5', n: 999)]);
      expect(calls, lessThan(500));
      expect(c['5']!.n, 999);
    });

    for (final shape in ['tree', 'multi-value groups', 'grouped tree']) {
      test(
        'COL-4 $shape: changing 2 of 20000 items does not re-read all items',
        () async {
          var calls = 0;
          String key(_Row x) {
            calls++;
            return x.id;
          }

          int cost(void Function() op) {
            calls = 0;
            op();
            return calls;
          }

          final c = switch (shape) {
            'tree' => CollectionController<_Row>(
              keyOf: key,
              parentKeyOf: (x) => x.p,
              sliceThreshold: 2000,
            ),
            'multi-value groups' => CollectionController<_Row>(
              keyOf: key,
              sliceThreshold: 2000,
              group: GroupManager(
                options: [
                  GroupOption<_Row, String>.multi(
                    id: 'g',
                    valuesBuilder: (x) => [x.g, 'all'],
                  ),
                ],
              ),
            ),
            _ => CollectionController<_Row>(
              keyOf: key,
              parentKeyOf: (x) => x.p,
              treeInGroups: true,
              sliceThreshold: 2000,
              group: GroupManager(options: [_byG()]),
            ),
          };
          addTearDown(c.dispose);

          c.addAll([
            for (var i = 0; i < 20000; i++)
              _Row(
                '$i',
                g: '${i % 50}',
                p: i % 10 == 0 ? null : '${i - i % 10}',
              ),
          ]);
          await c.whenSettled();

          _Row next(int i) => _Row('$i', g: '${i % 50}', n: 1, p: c['$i']!.p);
          final costs = {
            'applyDiff': cost(() => c.applyDiff(upserts: [next(51), next(52)])),
            'upsertAll': cost(() => c.upsertAll([next(53), next(54)])),
            'move': cost(() => c.move(5, 9)),
          };
          expect(
            costs.values.every((n) => n < 5000),
            isTrue,
            reason: 'keyOf calls $costs',
          );
          expect(c['51']!.n, 1);
          expect(c['53']!.n, 1);
        },
      );
    }
  });

  group('PERF-2: collapseAll / expandAll fast path', () {
    test('collapseAll on 100k grouped items keeps tallies and is fast', () {
      var keyReads = 0;
      final c =
          CollectionController<_Row>(
            keyOf: (x) {
              keyReads++;
              return x.id;
            },
            group: GroupManager(options: [_byG()]),
          )..addAll([
            for (var i = 0; i < 100000; i++) _Row('$i', g: 'g${i ~/ 50}', n: 1),
          ]);
      final p = CollectionProjection<_Row>(
        controller: c,
        aggregations: AggregationManager(
          aggregations: [
            Aggregation.sum<_Row>(id: 's', valueGetter: (x) => x.n),
          ],
        ),
      );
      addTearDown(() {
        p.dispose();
        c.dispose();
      });

      expect(p.totalAggregates!['s'], 100000);
      keyReads = 0;
      final sw = Stopwatch()..start();
      p.collapseAll();
      final elapsedMs = sw.elapsedMilliseconds;
      expect(p.totalSlots, 2000);
      expect(p.totalAggregates!['s'], 100000);
      // Tallies were preserved across expansion rebuild (no 100k item re-walk)
      // and collapsing 2000 groups stays well within a few milliseconds.
      expect(keyReads, lessThan(2000));
      expect(elapsedMs, lessThan(50));
      // Collapsed item slot lookup is O(1) without scanning section items.
      keyReads = 0;
      expect(p.indexOfKey('0'), -1);
      expect(keyReads, lessThan(10));
    });

    test('expandAll on 100k tree skips keyOf on leaf-only nodes', () {
      var keyReads = 0;
      final c =
          CollectionController<_Row>(
            keyOf: (x) {
              keyReads++;
              return x.id;
            },
            parentKeyOf: (x) => x.p,
          )..addAll([
            for (var i = 0; i < 100000; i++)
              _Row(
                '$i',
                p: i % 10 == 0
                    ? (i % 100 == 0 ? null : '${i - i % 100}')
                    : '${i - i % 10}',
              ),
          ]);
      final p = CollectionProjection<_Row>(controller: c);
      addTearDown(() {
        p.dispose();
        c.dispose();
      });

      keyReads = 0;
      p.expandAll();
      expect(p.totalSlots, 100000);
      // Leaf-only nodes (90,000 leaves in 10,000 branches) skip keyOf loop.
      expect(keyReads, lessThan(25000));
    });
  });

  group('API-8: FilterCriteria query param round-trip', () {
    test('round-trips commas, whitespace, percent, empty, and null', () {
      const original = FilterCriteria(
        id: 'name',
        values: {'Acme, Inc.', ' padded ', '100%', '', null, 'null'},
      );
      final params = original.toQueryParams();
      final parsed = FilterCriteria.fromQueryParams(params);
      expect(parsed, hasLength(1));
      expect(parsed.single.id, 'name');
      expect(parsed.single.values, original.values);
    });
  });

  group('COL-5: multi-value section collapse preserves tallies', () {
    test('collapsing a multi-value section does not re-read all items', () {
      var calls = 0;
      final c =
          CollectionController<_Row>(
            keyOf: (x) {
              calls++;
              return x.id;
            },
            group: GroupManager(
              options: [
                GroupOption<_Row, String>.multi(
                  id: 'g',
                  valuesBuilder: (x) => [x.g, 'all'],
                ),
              ],
            ),
          )..addAll([
            for (var i = 0; i < 20000; i++) _Row('$i', g: '${i % 50}', n: i),
          ]);
      final p = CollectionProjection<_Row>(
        controller: c,
        aggregations: AggregationManager(
          aggregations: [
            Aggregation.sum<_Row>(id: 's', valueGetter: (x) => x.n),
          ],
        ),
      );
      addTearDown(() {
        p.dispose();
        c.dispose();
      });

      p.totalAggregates;
      calls = 0;
      c.setExpanded('g:5', expanded: false);
      p.totalAggregates;
      expect(calls, lessThan(2000));
    });
  });

  group('COL-6: O(1) Node.findNode and tree lookups', () {
    double perCall(
      int n,
      void Function(CollectionController<_Row>, String) read,
    ) {
      final c =
          CollectionController<_Row>(
            keyOf: (x) => x.id,
            parentKeyOf: (x) => x.p,
            initiallyExpanded: true,
          )..addAll([
            for (var i = 0; i < n; i++)
              _Row('$i', p: i % 10 == 0 ? null : '${i - i % 10}'),
          ]);
      final key = '${n - 10}';
      read(c, key);
      var best = double.infinity;
      for (var r = 0; r < 15; r++) {
        final w = Stopwatch()..start();
        for (var i = 0; i < 50; i++) {
          read(c, key);
        }
        final t = w.elapsedMicroseconds / 50;
        if (t < best) best = t;
      }
      c.dispose();
      return best;
    }

    for (final (name, read)
        in <(String, void Function(CollectionController<_Row>, String))>[
          ('isExpanded', (c, k) => c.isExpanded(k)),
          ('mayHaveChildren', (c, k) => c.mayHaveChildren(k)),
          ('treeSelectionStateOf', (c, k) => c.treeSelectionStateOf(k)),
        ]) {
      test('$name does not scale linearly with tree size', () {
        final small = perCall(5000, read);
        final large = perCall(100000, read);
        expect(
          large,
          lessThan(small * 4 + 5),
          reason: '5k: $small us/call, 100k: $large us/call',
        );
      });
    }
  });

  group('COL-7: visibleItems, items, and CellSearch screen order', () {
    CollectionController<_Row> makeTree() =>
        CollectionController<_Row>(
          keyOf: (x) => x.id,
          parentKeyOf: (x) => x.p,
          initiallyExpanded: true,
        )..addAll(const [
          _Row('a'),
          _Row('a1', p: 'a'),
          _Row('b'),
          _Row('b1', p: 'b'),
        ]);

    test('visibleItems and items list a tree in pre-order', () {
      final c = makeTree();
      addTearDown(c.dispose);
      expect([for (final x in c.visibleItems) x.id], _shown(c));
      expect(_ids(c), _shown(c));
    });

    test('CellSearch.collection walks a tree top to bottom', () {
      final c = makeTree();
      final find = CellSearch<_Row>.collection(
        c,
        textOf: (x, _) => 'hit ${x.id}',
      )..search('hit', fields: ['t']);
      addTearDown(() {
        find.dispose();
        c.dispose();
      });
      expect([for (final m in find.matches) m.key], _shown(c));
    });

    test('visibleItems lists ungrouped items after child sections', () {
      final c = CollectionController<_Row>(
        keyOf: (x) => x.id,
        group: GroupManager(
          options: [
            GroupOption<_Row, String>(id: 'h', valueBuilder: (x) => x.h),
          ],
        ),
      )..addAll(const [_Row('1', h: 'p'), _Row('2'), _Row('3', h: 'q')]);
      addTearDown(c.dispose);
      expect([for (final x in c.visibleItems) x.id], _shown(c));
    });
  });

  group('COL-8: first/last totals after CollectionSectionMoved', () {
    test('updates first and last totals when section moves', () {
      final c = _grouped()
        ..addAll(const [
          _Row('a', g: 'x'),
          _Row('b', g: 'y'),
          _Row('c', g: 'y'),
        ]);
      final p = CollectionProjection<_Row>(
        controller: c,
        aggregations: AggregationManager(
          aggregations: [
            Aggregation.first<_Row, String>(
              id: 'first',
              valueGetter: (x) => x.id,
            ),
            Aggregation.last<_Row, String>(
              id: 'last',
              valueGetter: (x) => x.id,
            ),
          ],
        ),
      );
      addTearDown(() {
        p.dispose();
        c.dispose();
      });

      expect(
        (p.totalAggregates!['first'], p.totalAggregates!['last']),
        ('a', 'c'),
      );
      c.move(0, 2);
      expect(_shown(c), ['b', 'c', 'a']);
      expect(
        (p.totalAggregates!['first'], p.totalAggregates!['last']),
        ('b', 'a'),
      );
    });
  });

  group('COL-9: throwing sortIdentifier keeps storage intact', () {
    for (final (name, op)
        in <(String, void Function(CollectionController<_Row>, _Row))>[
          ('add', (c, x) => c.add(x)),
          ('insert', (c, x) => c.insert(0, x)),
          ('upsert', (c, x) => c.upsert(x)),
          ('addAll', (c, x) => c.addAll([x])),
          ('upsertAll', (c, x) => c.upsertAll([x])),
          ('applyDiff', (c, x) => c.applyDiff(upserts: [x])),
          ('prependAll', (c, x) => c.prependAll([x])),
        ]) {
      test('$name leaves collection unchanged on throwing sortIdentifier', () {
        final c = CollectionController<_Row>(
          keyOf: (x) => x.id,
          sort: SortManager(
            options: [
              ValueSortOption<_Row, num>(
                id: 'n',
                sortIdentifier: (x) =>
                    x.id == 'bad' ? throw StateError('bad key') : x.n,
              ),
            ],
          ),
        )..addAll([for (var i = 0; i < 20; i++) _Row('$i', n: i)]);
        addTearDown(c.dispose);

        expect(() => op(c, const _Row('bad')), throwsStateError);
        expect(
          (c.containsKey('bad'), c.sourceItems.length, c.length),
          (
            false,
            20,
            20,
          ),
        );
      });
    }
  });

  group('COL-10: listener isolation in ChangeListenable.notifyChanged', () {
    test('throwing listener does not silence subsequent listeners', () {
      final errors = <Object>[];
      var heard = 0;
      runZonedGuarded(() {
        final c = CollectionController<_Row>(keyOf: (x) => x.id);
        c
          ..addChangeListener(() => throw StateError('listener'))
          ..addChangeListener(() => heard++);
        c.add(const _Row('a'));
        c.dispose();
      }, (error, _) => errors.add(error));

      expect(heard, 1);
      expect(errors, hasLength(1));
      expect(errors.single, isStateError);
    });
  });

  group('COL-11 & COL-22: Filter bulk methods', () {
    test("COL-11 filter['g']!.setAll(['a']) succeeds without TypeError", () {
      final f = FilterManager<_Row>(
        filters: [Filter<_Row, String>(id: 'g', test: (x, v) => x.g == v)],
      );
      addTearDown(f.dispose);
      expect(() => f['g']!.setAll(['a']), returnsNormally);
      expect(f['g']!.values, {'a'});
      expect(() => f['g']!.addAll(['b']), returnsNormally);
      expect(f['g']!.values, {'a', 'b'});
      expect(() => f['g']!.removeAll(['a']), returnsNormally);
      expect(f['g']!.values, {'b'});
      expect(() => f['g']!.replaceAll(['c']), returnsNormally);
      expect(f['g']!.values, {'c'});
    });

    test('COL-22 setAll from live valuesView retains filtered values', () {
      final f = Filter<_Row, String>(
        id: 'g',
        test: (x, v) => x.g == v,
        values: const ['x', 'y', 'z'],
      );
      addTearDown(f.dispose);
      f.setAll(f.valuesView.where((v) => v != 'x'));
      expect(f.values, {'y', 'z'});
    });
  });

  group('COL-12 & COL-21: SortManager reactivation and list comparison', () {
    test('COL-12 setCurrentById restores ascending after none', () {
      final s = SortManager<_Row>(
        options: [
          ValueSortOption<_Row, num>(id: 'n', sortIdentifier: (x) => x.n),
          ValueSortOption<_Row, String>(id: 'g', sortIdentifier: (x) => x.g),
        ],
      );
      final c = CollectionController<_Row>(keyOf: (x) => x.id, sort: s)
        ..addAll(const [
          _Row('2', g: 'c', n: 2),
          _Row('3', g: 'a', n: 3),
          _Row('1', g: 'b', n: 1),
        ]);
      addTearDown(() {
        c.dispose();
        s.dispose();
      });

      s
        ..setCurrentById('n')
        ..setCurrentById('n'); // asc -> desc -> none
      s.setCurrentById('g');
      s.setCurrentById('n');
      expect(s.currentOrder, SortOrder.ascending);
      expect(_ids(c), ['1', '2', '3']);
    });

    test('COL-21 ComparableSortOption orders variable-length lists', () {
      final o = ComparableSortOption<_Row>(
        id: 'path',
        comparables: (x) => x.g.split('/'),
      );
      final c =
          CollectionController<_Row>(
            keyOf: (x) => x.id,
            sort: SortManager(options: [o]),
          )..addAll(const [
            _Row('1', g: 'a/c'),
            _Row('2', g: 'a'),
            _Row('3', g: 'a/b'),
          ]);
      addTearDown(c.dispose);
      expect(_ids(c), ['2', '3', '1']);
    });
  });

  group('COL-13 & COL-25: ID collisions', () {
    test('COL-13 group "N/A" does not collide with nested "N" -> "A"', () {
      final c = CollectionController<_Row>(
        keyOf: (x) => x.id,
        group: GroupManager(
          options: [
            _byG(),
            GroupOption<_Row, String>(
              id: 'h',
              order: 1,
              valueBuilder: (x) => x.h,
            ),
          ],
        ),
      )..addAll(const [_Row('1', g: 'N', h: 'A'), _Row('2', g: 'N/A')]);
      final p = CollectionProjection<_Row>(controller: c);
      addTearDown(() {
        p.dispose();
        c.dispose();
      });

      final headers = [
        for (var i = 0; i < p.totalSlots; i++)
          if (p.isHeader(i)) p.headerIdAt(i),
      ];
      expect(headers.toSet().length, headers.length, reason: 'ids: $headers');
      // Display labels remain unescaped.
      final labels = [
        for (var i = 0; i < p.totalSlots; i++)
          if (p.isHeader(i)) p.headerAt(i)!.label,
      ];
      expect(labels, ['N', 'A', 'N/A']);
    });

    test(
      'COL-25 loadChildren of item keyed "trailing" loads children',
      () async {
        final asked = <Object?>[];
        final c = CollectionController<_Row>(
          keyOf: (x) => x.id,
          parentKeyOf: (x) => x.p,
          dataLoader: (q) async {
            asked.add(q.extra?['nodeId']);
            return const PageResponse(
              items: [_Row('trailing')],
              nextToken: PageToken.offset(1),
              childHints: {'trailing': true},
            );
          },
        );
        addTearDown(c.dispose);

        await c.load();
        await c.loadChildren('trailing');
        expect(asked, [null, 'trailing']);
      },
    );
  });

  group('COL-15: flushUpdates keeps collapsed group collapsed on swap', () {
    test('collapsed group stays collapsed when items swap in one flush', () {
      const next = [_Row('b', g: 'x'), _Row('a', g: 'y')];
      final c = _grouped()
        ..addAll(const [_Row('a', g: 'x'), _Row('b', g: 'y')])
        ..setExpanded('g:y', expanded: false)
        ..queueUpdates(next)
        ..flushUpdates();
      addTearDown(c.dispose);
      expect(c.isExpanded('g:y'), isFalse);
    });
  });

  group('COL-16 & COL-24: floating-point precision', () {
    test('COL-16 aboveAverage and belowAverage skip identical values', () {
      for (final count in [3, 6, 10]) {
        for (final val in [0.1, 0.7, 1.1, 19.99]) {
          final rows = [for (var i = 0; i < count; i++) _Row('$i', n: val)];
          final h = HighlightRules<_Row, String>(
            rows: () => rows,
            valueOf: (x, _) => x.n,
            rules: const [
              HighlightRule(
                field: 'n',
                condition: HighlightCondition.aboveAverage(),
                style: 'up',
              ),
              HighlightRule(
                field: 'n',
                condition: HighlightCondition.belowAverage(),
                style: 'down',
              ),
            ],
          );
          expect(h.rulesAt(rows.first, 'n'), isEmpty);
        }
      }
    });

    test('COL-24 live sum and average recover after removing 1e17', () {
      final c = CollectionController<_Row>(keyOf: (x) => x.id)
        ..add(const _Row('big', n: 1e17));
      final p = CollectionProjection<_Row>(
        controller: c,
        aggregations: AggregationManager(
          aggregations: [
            Aggregation.sum<_Row>(id: 's', valueGetter: (x) => x.n),
            Aggregation.average<_Row>(id: 'a', valueGetter: (x) => x.n),
          ],
        ),
      );
      addTearDown(() {
        p.dispose();
        c.dispose();
      });

      p.totalAggregates;
      c.add(const _Row('one', n: 1));
      p.totalAggregates;
      c.remove('big');
      expect(p.totalAggregates!['s'], 1);
      expect(p.totalAggregates!['a'], 1);
    });
  });

  group('COL-17 & COL-26: ExportGrid fixes and toXlsxAsync', () {
    for (final text in ['\n=1+1', '\uFF1D1+1']) {
      test('COL-17 CSV escapes ${jsonEncode(text)}', () {
        final csv = ExportGrid(
          rows: [
            [ExportCell(text)],
          ],
        ).toCsv();
        expect(csv.replaceAll('"', ''), startsWith("'"));
      });
    }

    test('COL-17 CSV preserves trailing single-empty-cell row', () {
      final csv = const ExportGrid(
        rows: [
          [ExportCell('a')],
          [ExportCell.empty],
        ],
      ).toCsv();
      expect(
        csv,
        isNot(
          '${const ExportGrid(rows: [
            [ExportCell('a')],
          ]).toCsv()}\r\n',
        ),
      );
    });

    test('COL-17 XLSX writes no negative serial for pre-1900 dates', () {
      final xml = latin1.decode(
        ExportGrid(
          rows: [
            [ExportCell('1850-01-01', DateTime(1850))],
          ],
        ).toXlsx(),
      );
      expect(xml, isNot(contains('<v>-')));
      expect(xml, contains('1850-01-01'));
    });

    test('COL-26 toXlsxAsync matches toXlsx byte-for-byte', () async {
      final grid = ExportGrid(
        header: const ['Name', 'Amount'],
        rows: [
          for (var i = 0; i < 50; i++)
            [ExportCell('Row $i'), ExportCell('$i', i)],
        ],
      );
      final syncBytes = grid.toXlsx(sheetName: 'Report');
      final asyncBytes = await grid.toXlsxAsync(
        sheetName: 'Report',
      );
      expect(asyncBytes, syncBytes);
    });
  });

  group(
    'COL-18 & COL-27: CellSearch patterns and truncated incremental',
    () {
      test('COL-18 a pattern with nested repeats does not freeze', () {
        final c = CollectionController<_Row>(keyOf: (x) => x.id)
          ..add(const _Row('a'));
        final find = CellSearch<_Row>.collection(
          c,
          textOf: (_, _) => '${'a' * 24}!',
        );
        addTearDown(() {
          find.dispose();
          c.dispose();
        });

        final w = Stopwatch()..start();
        find.search(r'(a+)+$', fields: ['t'], regex: true);
        expect(w.elapsedMilliseconds, lessThan(200));
        expect((find.patternError, find.count), (null, 0));
      });

      test('COL-27 update with truncated matches does not rescan all rows', () {
        final c = CollectionController<_Row>(keyOf: (x) => x.id)
          ..addAll([for (var i = 0; i < 50000; i++) _Row('$i')]);
        var asked = 0;
        final find = CellSearch<_Row>.collection(
          c,
          textOf: (x, _) {
            asked++;
            return 'hit ${x.id}';
          },
        )..search('hit', fields: ['t']);
        addTearDown(() {
          find.dispose();
          c.dispose();
        });

        expect(find.matches.length, 10000);
        expect(find.truncated, isTrue);

        asked = 0;
        c.update('5', (x) => const _Row('5', n: 1));
        find.matches;
        expect(asked, lessThan(10));
        expect(find.matches.length, 10000);

        // Update outside truncated prefix does not rescan either.
        asked = 0;
        c.update('45000', (x) => const _Row('45000', n: 1));
        find.matches;
        expect(asked, lessThan(10));
        expect(find.matches.length, 10000);
      });
    },
  );

  group('COL-19: fillSeries leading-zero padding', () {
    test('preserves leading zeros on pure numeric codes', () {
      expect(fillSeries(['A007', 'A008'], 2), ['A009', 'A010']);
      expect(fillSeries(['007', '008'], 2), ['009', '010']);
      expect(fillSeries(['0', '1'], 2), ['2', '3']);
    });
  });

  group('COL-20: SelectionManager.selectAll with live selectedKeys()', () {
    test('deselecting selectedKeys() succeeds atomically and notifies', () {
      final s = SelectionManager()..selectAll(['a', 'b', 'c']);
      addTearDown(s.dispose);
      var told = 0;
      s.addChangeListener(() => told++);
      expect(
        () => s.selectAll(s.selectedKeys(), state: Tristate.no),
        returnsNormally,
      );
      expect(s.allSelectedIn(), isEmpty);
      expect(told, 1);
    });
  });

  group('COL-23: FilterSnapshot JSON round-trip for Enum and DateTime', () {
    test('Enum filter value survives JSON round-trip', () {
      FilterManager<_Row> make() => FilterManager<_Row>(
        filters: [
          Filter<_Row, SortOrder>(
            id: 'e',
            test: (_, _) => true,
            valueFromJson: (saved) =>
                {for (final order in SortOrder.values) '$order': order}[saved],
          ),
        ],
      );
      final c = CollectionController<_Row>(keyOf: (x) => x.id, filter: make());
      c.filter!.getFilter<SortOrder>('e')!.add(SortOrder.descending);
      final d = CollectionController<_Row>(keyOf: (x) => x.id, filter: make())
        ..restoreState(_roundTripSnapshot(c.captureState()));
      addTearDown(() {
        c.dispose();
        d.dispose();
      });
      expect(d.filter!['e']!.values, {SortOrder.descending});
    });

    test('DateTime filter value survives JSON round-trip', () {
      final dt = DateTime.utc(2026, 12, 22, 10, 30);
      FilterManager<_Row> make() => FilterManager<_Row>(
        filters: [
          Filter<_Row, DateTime>(id: 'd', test: (_, _) => true),
        ],
      );
      final c = CollectionController<_Row>(keyOf: (x) => x.id, filter: make());
      c.filter!.getFilter<DateTime>('d')!.add(dt);
      final d = CollectionController<_Row>(keyOf: (x) => x.id, filter: make())
        ..restoreState(_roundTripSnapshot(c.captureState()));
      addTearDown(() {
        c.dispose();
        d.dispose();
      });
      expect(d.filter!['d']!.values, {dt});
    });
  });
}
