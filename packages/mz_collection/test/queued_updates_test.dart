// CollectionController.queueUpdate / queueUpdates / flushUpdates: updates
// that arrive faster than they can be shown (live prices, sensor feeds)
// merge by key and apply together as one change.

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
// The shift counter is internal to the package.
import 'package:mz_collection/src/utils/list_utils.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

/// A quote: `seq` is the feed's sequence number, newer is greater.
typedef _Quote = ({String id, int price, int seq});

_Quote _quote(int i, {int? price, int seq = 0}) =>
    (id: 'q$i', price: price ?? i, seq: seq);

CollectionController<_Quote> _controller({
  int count = 20,
  bool sorted = false,
  bool grouped = false,
  bool revisions = false,
}) {
  final sort = sorted
      ? SortManager<_Quote>(
          options: [
            ValueSortOption<_Quote, int>(
              id: 'price',
              sortIdentifier: (q) => q.price,
            ),
          ],
        )
      : null;
  final group = grouped
      ? GroupManager<_Quote>(
          options: [
            GroupOption<_Quote, bool>(
              id: 'even',
              valueBuilder: (q) => q.price.isEven,
            ),
          ],
        )
      : null;
  final controller = CollectionController<_Quote>(
    keyOf: (q) => q.id,
    sort: sort,
    group: group,
    revisionOf: revisions ? (q) => q.seq : null,
  )..addAll([for (var i = 0; i < count; i++) _quote(i)]);
  addTearDown(() {
    controller.dispose();
    sort?.close();
    group?.close();
  });
  return controller;
}

/// Records each notification's [CollectionController.changes].
List<List<CollectionChange>> _record(CollectionController<_Quote> c) {
  final seen = <List<CollectionChange>>[];
  c.addChangeListener(() => seen.add([...c.changes]));
  return seen;
}

void main() {
  group('queueUpdate', () {
    test('changes nothing until the flush', () {
      final c = _controller();
      final seen = _record(c);
      c.queueUpdate(_quote(3, price: 99));
      expect(c['q3']!.price, 3);
      expect(c.queuedUpdateCount, 1);
      expect(seen, isEmpty);
    });

    test('ten updates to one item apply once, the last one winning', () {
      final c = _controller();
      final projection = CollectionProjection<_Quote>(controller: c);
      addTearDown(projection.dispose);
      var projected = 0;
      projection.addChangeListener(() => projected++);
      final seen = _record(c);
      for (var price = 100; price < 110; price++) {
        c.queueUpdate(_quote(3, price: price));
      }
      expect(c.queuedUpdateCount, 1);
      expect(c.flushUpdates(), 1);
      expect(c['q3']!.price, 109);
      expect(seen, hasLength(1));
      expect(seen.single, [isA<CollectionItemUpdated>()]);
      expect(projected, 1);
      expect(c.queuedUpdateCount, 0);
    });

    test('updates to several items apply as one change', () {
      final c = _controller(sorted: true, grouped: true);
      final seen = _record(c);
      c.queueUpdates([
        for (var i = 0; i < 6; i++) _quote(i, price: 40 - i),
        _quote(2, price: 7),
      ]);
      expect(c.queuedUpdateCount, 6);
      expect(c.flushUpdates(), 6);
      expect(seen, hasLength(1));
      expect(c['q2']!.price, 7);
      final fresh = _controller(sorted: true, grouped: true);
      for (var i = 0; i < 6; i++) {
        fresh.update('q$i', (_) => c['q$i']!);
      }
      expect(
        [for (final q in c.items) q.id],
        [for (final q in fresh.items) q.id],
        reason: 'the same order as the updates made one by one',
      );
    });

    test('an update of an item that is not stored is skipped', () {
      final c = _controller(count: 3);
      final seen = _record(c);
      c.queueUpdate(_quote(7, price: 1));
      expect(c.flushUpdates(), 0);
      expect(c.containsKey('q7'), isFalse);
      expect(seen, isEmpty);
    });

    test('an update queued before the item is added applies to it', () {
      final c = _controller(count: 3);
      c
        ..queueUpdate(_quote(7, price: 70))
        ..add(_quote(7));
      expect(c.flushUpdates(), 1);
      expect(c['q7']!.price, 70);
    });

    test('the stored item itself is not applied again', () {
      final c = _controller(count: 3);
      final seen = _record(c);
      c.queueUpdate(c['q1']!);
      expect(c.flushUpdates(), 0);
      expect(seen, isEmpty);
    });

    test('update stays synchronous', () {
      final c = _controller()..queueUpdate(_quote(3, price: 50));
      c.update('q3', (q) => _quote(3, price: 60));
      expect(c['q3']!.price, 60, reason: 'read right after the call');
      expect(c.queuedUpdateCount, 1, reason: 'the queue is left alone');
    });
  });

  group('revisionOf', () {
    test('keeps the newest queued revision, whatever the order', () {
      final c = _controller(revisions: true)
        ..queueUpdate(_quote(3, price: 30, seq: 2))
        ..queueUpdate(_quote(3, price: 10, seq: 1))
        ..queueUpdate(_quote(3, price: 20, seq: 2));
      expect(c.queuedUpdateCount, 1);
      expect(c.flushUpdates(), 1);
      expect(c['q3']!.price, 20, reason: 'ties go to the last one');
    });

    test('drops an update older than the stored item', () {
      final c = _controller(revisions: true);
      final seen = _record(c);
      c
        ..queueUpdate(_quote(3, price: 30, seq: 2))
        ..update('q3', (_) => _quote(3, price: 50, seq: 5));
      seen.clear();
      expect(c.flushUpdates(), 0);
      expect(c['q3']!.price, 50);
      expect(seen, isEmpty);
    });

    test('without it the last update wins', () {
      final c = _controller()
        ..queueUpdate(_quote(3, price: 30, seq: 2))
        ..queueUpdate(_quote(3, price: 10, seq: 1));
      c.flushUpdates();
      expect(c['q3']!.price, 10);
    });
  });

  group('flushUpdates', () {
    test('with nothing queued does nothing and calls no listener', () {
      final c = _controller();
      final seen = _record(c);
      expect(c.flushUpdates(), 0);
      c
        ..queueUpdate(_quote(1, price: 9))
        ..flushUpdates();
      seen.clear();
      expect(c.flushUpdates(), 0);
      expect(seen, isEmpty);
    });

    test('updates queued while it notifies wait for the next flush', () {
      final c = _controller();
      var requests = 0;
      c.addFlushRequestListener(() => requests++);
      var once = true;
      c.addChangeListener(() {
        if (!once) return;
        once = false;
        c.queueUpdate(_quote(5, price: 55));
      });
      c.queueUpdate(_quote(4, price: 44));
      expect(requests, 1);
      expect(c.flushUpdates(), 1);
      expect(c['q5']!.price, 5);
      expect(c.queuedUpdateCount, 1);
      expect(requests, 2, reason: 'the new update asks for a flush');
      expect(c.flushUpdates(), 1);
      expect(c['q5']!.price, 55);
    });

    test('an update that throws stops the flush and is reported', () {
      final c = CollectionController<_Quote>(
        keyOf: (q) => q.id,
        parentKeyOf: (q) => q.price < 0 ? 'q${-q.price}' : null,
      )..addAll([_quote(1), _quote(2, price: -1)]);
      addTearDown(c.dispose);
      // q1 under q2 while q2 is under q1: a parent cycle.
      c.queueUpdate(_quote(1, price: -2));
      expect(c.flushUpdates, throwsArgumentError);
      expect(c.queuedUpdateCount, 0);
      expect(c['q1']!.price, 1);
    });
  });

  group('flush requests', () {
    test('ask once per flush, when the queue fills', () {
      final c = _controller();
      var requests = 0;
      void listener() => requests++;
      c
        ..addFlushRequestListener(listener)
        ..queueUpdate(_quote(1, price: 9))
        ..queueUpdate(_quote(2, price: 9))
        ..queueUpdates([_quote(3, price: 9)]);
      expect(requests, 1);
      c.flushUpdates();
      c.queueUpdates([_quote(1, price: 8), _quote(2, price: 8)]);
      expect(requests, 2);
      c
        ..flushUpdates()
        ..removeFlushRequestListener(listener)
        ..queueUpdate(_quote(1, price: 7));
      expect(requests, 2);
    });

    test('a queueUpdates that throws midway still asks for the flush of '
        'what it queued', () {
      final c = _controller();
      var requests = 0;
      c.addFlushRequestListener(() => requests++);
      // A feed parsing its messages lazily: the third one is malformed.
      Iterable<_Quote> feed() sync* {
        yield _quote(1, price: 9);
        yield _quote(2, price: 9);
        throw const FormatException('bad message');
      }

      expect(() => c.queueUpdates(feed()), throwsFormatException);
      expect(c.queuedUpdateCount, 2);
      expect(requests, 1);
      // The owner's flush shows them, and later updates ask again.
      expect(c.flushUpdates(), 2);
      c.queueUpdate(_quote(3, price: 9));
      expect(requests, 2);
    });

    test('a flush while queueUpdates goes on leaves the later ones queued, '
        'and they are asked for', () {
      final c = _controller();
      var requests = 0;
      c.addFlushRequestListener(() => requests++);
      Iterable<_Quote> feed() sync* {
        yield _quote(1, price: 9);
        yield _quote(2, price: 9);
        c.flushUpdates();
        yield _quote(3, price: 9);
      }

      c.queueUpdates(feed());
      expect([c['q1']!.price, c['q2']!.price, c['q3']!.price], [9, 9, 3]);
      expect(c.queuedUpdateCount, 1);
      expect(requests, 1);
      expect(c.flushUpdates(), 1);
      expect(c['q3']!.price, 9);
    });

    test('an empty queueUpdates asks for nothing', () {
      final c = _controller();
      var requests = 0;
      c
        ..addFlushRequestListener(() => requests++)
        ..queueUpdates(const []);
      expect(requests, 0);
      expect(c.queuedUpdateCount, 0);
    });
  });

  group('dispose', () {
    test('drops the queue and the listeners', () {
      final c = CollectionController<_Quote>(keyOf: (q) => q.id)
        ..add(_quote(1));
      var requests = 0;
      void listener() => requests++;
      c
        ..addFlushRequestListener(listener)
        ..queueUpdate(_quote(1, price: 9))
        ..dispose();
      expect(requests, 1);
      expect(c.queuedUpdateCount, 0);
      expect(() => c.queueUpdate(_quote(1)), throwsStateError);
      expect(c.flushUpdates, throwsStateError);
      expect(() => c.addFlushRequestListener(listener), throwsStateError);
      c.removeFlushRequestListener(listener);
    });
  });

  group('a sorted list', () {
    test('a flush of many moves the others about once, not once each', () {
      const count = 5000;
      final c = _controller(count: count, sorted: true);
      final seen = _record(c);
      c.queueUpdates([
        for (var i = 0; i < 100; i++)
          _quote(i * 37, price: (i * 7919) % count, seq: 1),
      ]);
      debugShiftedElements = 0;
      expect(c.flushUpdates(), 100);
      // One hundred that each go a third of the list shift over 300,000.
      expect(debugShiftedElements, lessThan(6 * count));
      expect(
        seen.single,
        isNot(contains(isA<CollectionRebuilt>())),
        reason: 'a view builds the replaced rows only',
      );
    });

    test('one update of a few items reports itself', () {
      final c = _controller(count: 3, sorted: true);
      final seen = _record(c);
      c
        ..queueUpdate(_quote(0, price: 9))
        ..flushUpdates();
      expect(seen.single, [
        isA<CollectionItemRemoved>().having((e) => e.index, 'index', 0),
        isA<CollectionItemInserted>().having((e) => e.index, 'index', 2),
      ]);
    });

    test('a price that cannot be read applies none, and is reported', () {
      final sort = SortManager<_Quote>(
        options: [
          ValueSortOption<_Quote, int>(
            id: 'price',
            sortIdentifier: (q) =>
                q.price < 0 ? throw StateError('no price') : q.price,
          ),
        ],
      );
      final c = CollectionController<_Quote>(keyOf: (q) => q.id, sort: sort)
        ..addAll([_quote(1), _quote(2), _quote(3)]);
      addTearDown(() {
        c.dispose();
        sort.close();
      });
      c.queueUpdates([_quote(1, price: 9), _quote(2, price: -1)]);
      expect(c.flushUpdates, throwsStateError);
      expect(c.queuedUpdateCount, 0);
      expect([for (final q in c.items) q.price], [1, 2, 3]);
    });

    test('random flushes: the changes lead from the old rows to the new', () {
      for (final seed in fuzzSeeds(300)) {
        final random = math.Random(seed);
        final count = 1 + random.nextInt(80);
        final prices = 1 + random.nextInt(100);
        final c = _controller(count: count, sorted: true);
        final rows = [...c.items];
        final seen = _record(c);
        for (var round = 0; round < 6; round++) {
          final before = [...rows];
          c.queueUpdates([
            for (var i = random.nextInt(count + 1); i > 0; i--)
              _quote(
                random.nextInt(count),
                price: random.nextInt(prices),
                seq: round + 1,
              ),
          ]);
          seen.clear();
          c.flushUpdates();
          final reason = 'seed $seed, round $round';
          final ranks = {for (final (i, q) in c.sourceItems.indexed) q.id: i};
          expect(
            c.items,
            [...c.sourceItems]..sort(
              (a, b) => a.price == b.price
                  ? ranks[a.id]! - ranks[b.id]!
                  : a.price - b.price,
            ),
            reason: reason,
          );
          for (final change in seen.expand((changes) => changes)) {
            switch (change) {
              case CollectionItemRemoved(:final index, :final key):
                expect(rows.removeAt(index).id, key, reason: reason);
              case CollectionItemInserted(:final index, :final entry):
                rows.insert(index, entry!.$1! as _Quote);
              case CollectionItemUpdated(:final index, :final replacement):
                expect(rows[index], replacement!.$1, reason: reason);
                rows[index] = replacement.$2! as _Quote;
              default:
                rows
                  ..clear()
                  ..addAll(c.items);
            }
          }
          expect(rows, c.items, reason: '$reason, from $before');
        }
      }
    });
  });

  group('multi-value grouping', () {
    test(
      'a flush rebuilds at most once, not once per update, and shows them all',
      () {
        var reads = 0;
        final group = GroupManager<_Quote>(
          options: [
            GroupOption<_Quote, String>.multi(
              id: 'tags',
              valuesBuilder: (q) {
                reads++;
                return ['a${q.price % 3}', 'b${q.price % 5}'];
              },
            ),
          ],
        );
        final c = CollectionController<_Quote>(keyOf: (q) => q.id, group: group)
          ..addAll([for (var i = 0; i < 400; i++) _quote(i)]);
        addTearDown(() {
          c.dispose();
          group.dispose();
        });
        var notified = 0;
        c.addChangeListener(() => notified++);
        reads = 0;
        c.queueUpdates([for (var i = 0; i < 20; i++) _quote(i * 7, price: 1)]);
        expect(c.flushUpdates(), 20);
        // q0 leaves the sections it is the first of: that update and the
        // ones after it go in one rebuild (each item's values read about
        // once per level); a rebuild per update read them 20 times over.
        expect(reads, lessThan(3 * 400));
        expect(notified, 1);
        for (var i = 0; i < 20; i++) {
          expect(c['q${i * 7}']!.price, 1);
        }
        // q7 now shows in a1 and b1 only.
        expect(c.root.findNode('tags:a1')!.keys, contains('q7'));
        expect(c.root.findNode('tags:a0')!.keys, isNot(contains('q7')));
      },
    );
  });
}
