import 'dart:async';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/structure/group_id.dart';
import 'package:test/test.dart';

typedef _R = ({String id, int a, int amount});

typedef _Setup = ({
  CollectionController<_R> controller,
  FilterManager<_R> filter,
  SortManager<_R> sort,
  GroupManager<_R> group,
});

List<String> _shape(CollectionController<_R> controller) {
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
  final random = math.Random(5);
  final rows = [
    for (var i = 0; i < 3000; i++)
      (id: '$i', a: random.nextInt(5), amount: random.nextInt(500)),
  ];

  _Setup make({int? sliceThreshold, Future<void> Function()? yieldSlice}) {
    final filter = FilterManager<_R>(
      filters: [Filter<_R, int>(id: 'min', test: (r, v) => r.amount >= v)],
    );
    final sort = SortManager<_R>(
      options: [
        ValueSortOption<_R, int>(id: 'amount', sortIdentifier: (r) => r.amount),
      ],
    );
    final group = GroupManager<_R>();
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      filter: filter,
      sort: sort,
      group: group,
      sliceThreshold: sliceThreshold,
      sliceBudget: Duration.zero,
      yieldSlice: yieldSlice,
    )..addAll(rows);
    addTearDown(() {
      controller.dispose();
      filter.close();
      sort.close();
      group.close();
    });
    return (controller: controller, filter: filter, sort: sort, group: group);
  }

  Future<void> settle() async {
    for (var i = 0; i < 200; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('sliced rebuilds yield and end in the synchronous structure', () async {
    var yields = 0;
    final sliced = make(
      sliceThreshold: 0,
      yieldSlice: () {
        yields++;
        return Future<void>.delayed(Duration.zero);
      },
    );
    final sync = make();
    for (final step in <void Function(_Setup s)>[
      (s) => s.filter['min']!.add(250),
      (s) => s.sort.setSortOrder(SortOrder.descending),
      (s) =>
          s.group.add(GroupOption<_R, int>(id: 'a', valueBuilder: (r) => r.a)),
      (s) => s.filter['min']!.clear(),
      (s) => s.group.add(
        GroupOption<_R, int>(
          id: 'b',
          order: 1,
          valueBuilder: (r) => r.amount.isEven ? null : r.amount % 3,
        ),
      ),
      (s) => s.filter['min']!.add(100),
      (s) => s.sort.setSortOrder(SortOrder.ascending),
    ]) {
      step(sliced);
      step(sync);
      await settle();
      expect(_shape(sliced.controller), _shape(sync.controller));
    }
    expect(yields, greaterThan(5));
  });

  test(
    'a newer change supersedes, and data changes restart, a rebuild',
    () async {
      final sliced = make(sliceThreshold: 0);
      final sync = make();
      var notified = 0;
      sliced.controller.addChangeListener(() => notified++);
      sliced.filter['min']!.add(100);
      sliced.filter['min']!
        ..clear()
        ..add(300);
      // A data change while the rebuild runs.
      sliced.controller.add((id: 'x', a: 0, amount: 499));
      sync.filter['min']!.add(300);
      sync.controller.add((id: 'x', a: 0, amount: 499));
      await settle();
      expect(_shape(sliced.controller), _shape(sync.controller));
      expect(notified, lessThan(6));
    },
  );

  test('sliced tree rebuilds match synchronous ones', () async {
    final nodes = [
      for (var i = 0; i < 2000; i++)
        (id: 'n$i', a: i % 7, amount: i % 10 == 0 ? -1 : i - i % 10),
    ];
    // amount holds the parent index (-1 for roots).
    String? parentOf(_R r) => r.amount < 0 ? null : 'n${r.amount}';
    CollectionController<_R> tree(
      int? threshold,
      FilterManager<_R> filter,
      SortManager<_R> sort,
    ) => CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: parentOf,
      initiallyExpanded: true,
      filter: filter,
      sort: sort,
      sliceThreshold: threshold,
      sliceBudget: Duration.zero,
    )..addAll(nodes);
    final filters = [
      for (var i = 0; i < 2; i++)
        FilterManager<_R>(
          filters: [Filter<_R, int>(id: 'a', test: (r, v) => r.a == v)],
        ),
    ];
    final sorts = [
      for (var i = 0; i < 2; i++)
        SortManager<_R>(
          options: [
            ValueSortOption<_R, int>(id: 'a', sortIdentifier: (r) => r.a),
          ],
        ),
    ];
    final sliced = tree(0, filters[0], sorts[0]);
    final sync = tree(null, filters[1], sorts[1]);
    addTearDown(() {
      sliced.dispose();
      sync.dispose();
      for (final f in filters) {
        f.close();
      }
      for (final s in sorts) {
        s.close();
      }
    });
    List<String> rows(CollectionController<_R> c) {
      final p = CollectionProjection<_R>(controller: c);
      final out = [
        for (var i = 0; i < p.totalSlots; i++)
          '${p.getItem(i)!.id}@${p.treeAt(i)!.depth}',
      ];
      p.dispose();
      return out;
    }

    for (var i = 0; i < 2; i++) {
      filters[i]['a']!.add(3);
    }
    await settle();
    expect(rows(sliced), rows(sync));
    for (var i = 0; i < 2; i++) {
      sorts[i].setSortOrder(SortOrder.descending);
    }
    await settle();
    expect(rows(sliced), rows(sync));
  });

  group('live updates during a sliced rebuild', () {
    // An owner that flushes the queued updates at the start of each frame
    // it was asked to, and a live feed that queues an update every
    // [every] frames; one frame is one slice of the rebuild.
    Future<({int slices, bool settled, List<String> shape, List<String> want})>
    run(int count, {required int every}) async {
      final source = [
        for (var i = 0; i < count; i++)
          (id: '$i', a: i % 5, amount: (i * 7919) % 500),
      ];
      ({CollectionController<_R> c, FilterManager<_R> f, SortManager<_R> s})
      build({required bool sliced, Future<void> Function()? frame}) {
        final f = FilterManager<_R>(
          filters: [Filter<_R, int>(id: 'min', test: (r, v) => r.amount >= v)],
        );
        final s = SortManager<_R>(
          options: [
            ValueSortOption<_R, int>(
              id: 'amount',
              sortIdentifier: (r) => r.amount,
            ),
          ],
        );
        final g = GroupManager<_R>(
          options: [GroupOption<_R, int>(id: 'a', valueBuilder: (r) => r.a)],
        );
        final c = CollectionController<_R>(
          keyOf: (r) => r.id,
          filter: f,
          sort: s,
          group: g,
          sliceThreshold: sliced ? 0 : null,
          sliceBudget: Duration.zero,
          yieldSlice: frame,
        )..addAll(source);
        addTearDown(() {
          c.dispose();
          f.close();
          s.close();
          g.close();
        });
        return (c: c, f: f, s: s);
      }

      var frames = 0;
      var asked = false;
      var next = 0;
      final sent = <_R>[];
      late CollectionController<_R> controller;
      Future<void> frame() {
        frames++;
        if (asked) {
          asked = false;
          controller.flushUpdates();
        }
        if (every > 0 && frames % every == 0) {
          final i = (next++ * 104729) % count;
          final update = (id: '$i', a: i % 5, amount: (frames * 31) % 500);
          sent.add(update);
          controller.queueUpdate(update);
        }
        return Future<void>.delayed(Duration.zero);
      }

      final live = build(sliced: true, frame: frame);
      controller = live.c..addFlushRequestListener(() => asked = true);
      live.f['min']!.add(250);
      while (live.c.isRebuilding && frames < 5000) {
        await Future<void>.delayed(Duration.zero);
      }
      final slices = frames;
      final settled = !live.c.isRebuilding;
      // The next frame applies what waited.
      if (asked) live.c.flushUpdates();
      final reference = build(sliced: false);
      reference.f['min']!.add(250);
      for (final update in sent) {
        reference.c.update(update.id, (_) => update);
      }
      return (
        slices: slices,
        settled: settled,
        shape: _shape(live.c),
        want: _shape(reference.c),
      );
    }

    test('a feed faster than the rebuild does not restart it', () async {
      final quiet = await run(20000, every: 0);
      final live = await run(20000, every: 3);
      expect(live.settled, isTrue, reason: 'slices ${live.slices}');
      expect(live.slices, quiet.slices);
      expect(live.shape, live.want);
    });

    test('a feed every frame, small collection', () async {
      final live = await run(3000, every: 1);
      expect(live.settled, isTrue, reason: 'slices ${live.slices}');
      expect(live.shape, live.want);
    });

    test('slices to settle at 10k and 100k (counter)', () async {
      final counts = <String>[];
      for (final count in [10000, 100000]) {
        final quiet = await run(count, every: 0);
        final live = await run(count, every: 3);
        counts.add('$count: ${quiet.slices} quiet, ${live.slices} live');
        expect(live.settled, isTrue, reason: counts.join('; '));
        expect(live.slices, quiet.slices, reason: counts.join('; '));
      }
      // The counter, for the change notes.
      // ignore: avoid_print
      print('slices to settle: ${counts.join('; ')}');
    });

    test('settle asks again for the flush that waited', () async {
      final filter = FilterManager<_R>(
        filters: [Filter<_R, int>(id: 'min', test: (r, v) => r.amount >= v)],
      );
      final c = CollectionController<_R>(
        keyOf: (r) => r.id,
        filter: filter,
        sliceThreshold: 0,
        sliceBudget: Duration.zero,
      )..addAll(rows);
      addTearDown(() {
        c.dispose();
        filter.close();
      });
      var asked = 0;
      c.addFlushRequestListener(() => asked++);
      filter['min']!.add(250);
      expect(c.isRebuilding, isTrue);
      c.queueUpdate((id: '1', a: 0, amount: 499));
      expect(asked, 1);
      expect(c.flushUpdates(), 0);
      expect(c.queuedUpdateCount, 1);
      c.settle();
      expect(asked, 2);
      expect(c.flushUpdates(), 1);
      expect(c.items.first.amount, greaterThanOrEqualTo(250));
      expect(c.items.any((r) => r.id == '1'), isTrue);
    });

    test('a sliced tree rebuild with a live feed settles', () async {
      final nodes = [
        for (var i = 0; i < 5000; i++)
          (id: 'n$i', a: i % 7, amount: i % 10 == 0 ? -1 : i - i % 10),
      ];
      final filter = FilterManager<_R>(
        filters: [Filter<_R, int>(id: 'a', test: (r, v) => r.a == v)],
      );
      var asked = false;
      var frames = 0;
      late CollectionController<_R> c;
      c = CollectionController<_R>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.amount < 0 ? null : 'n${r.amount}',
        initiallyExpanded: true,
        filter: filter,
        sliceThreshold: 0,
        sliceBudget: Duration.zero,
        yieldSlice: () {
          frames++;
          if (asked) {
            asked = false;
            c.flushUpdates();
          }
          final n = nodes[(frames * 13) % nodes.length];
          c.queueUpdate((id: n.id, a: n.a, amount: n.amount));
          return Future<void>.delayed(Duration.zero);
        },
      )..addAll(nodes);
      addTearDown(() {
        c.dispose();
        filter.close();
      });
      c.addFlushRequestListener(() => asked = true);
      filter['a']!.add(3);
      while (c.isRebuilding && frames < 2000) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(c.isRebuilding, isFalse, reason: 'frames $frames');
      expect(asked, isTrue);
      expect(c.flushUpdates(), greaterThan(0));
    });
  });

  // While a sliced rebuild runs ([CollectionController.isRebuilding]) the
  // managers hold the new query and the structure the old one: the
  // projection describes the structure it shows, never the managers.
  group('the projection while a sliced rebuild runs', () {
    ({CollectionController<_R> c, GroupManager<_R> g}) grouped(
      GroupOption<_R, dynamic> option,
    ) {
      final g = GroupManager<_R>(options: [option]);
      final c = CollectionController<_R>(
        keyOf: (r) => r.id,
        group: g,
        sliceThreshold: 0,
        sliceBudget: Duration.zero,
        // The slices wait for the test.
        yieldSlice: () => Completer<void>().future,
      )..addAll(rows.take(40));
      c.settle();
      addTearDown(() {
        c.dispose();
        g.close();
      });
      return (c: c, g: g);
    }

    test('an ungrouping shows the grouped rows until it ends', () {
      final s = grouped(
        GroupOption<_R, int>(id: 'a', valueBuilder: (r) => r.a),
      );
      final projection = CollectionProjection<_R>(controller: s.c);
      addTearDown(projection.dispose);
      expect(projection.isGrouped, isTrue);
      final headers = projection.totalSlots - 40;
      expect(headers, 5);
      s.g.clear();
      expect(s.c.isRebuilding, isTrue);
      // The structure is still grouped: so are the rows.
      expect(projection.isGrouped, isTrue);
      expect(projection.totalSlots, 40 + headers);
      // A visible item is found where it shows.
      final at = projection.totalSlots - 1;
      final item = projection.getItem(at)!;
      expect(projection.indexOfKey(item.id), at);
      expect(s.c.sectionIdOf(item.id), 'a:${item.a}');
      s.c.settle();
      expect(projection.isGrouped, isFalse);
      expect(projection.totalSlots, 40);
      expect(projection.indexOfKey(item.id), isNonNegative);
    });

    test('an item shown in several sections keeps unique slot ids until '
        'the multi-value grouping goes', () {
      final s = grouped(
        GroupOption<_R, String>.multi(
          id: 'tags',
          valuesBuilder: (r) => ['a${r.a}', 'all'],
        ),
      );
      final projection = CollectionProjection<_R>(controller: s.c);
      addTearDown(projection.dispose);
      expect(projection.totalSlots, 80 + 6);
      expect(s.c.hasMultiValueSections, isTrue);
      s.g.clear();
      expect(s.c.isRebuilding, isTrue);
      expect(s.c.hasMultiValueSections, isTrue);
      final ids = projection.slotIds();
      expect(ids.toSet(), hasLength(ids.length));
      s.c.settle();
      expect(projection.slotIds(), hasLength(40));
      expect(s.c.hasMultiValueSections, isFalse);
    });
  });
}
