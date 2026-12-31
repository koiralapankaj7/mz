import 'dart:math';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

typedef _Write = OptimisticWrite<String, int>;

class _Page {
  final told = <(String, _Write, OptimisticWriteStatus)>[];
  late final OptimisticLedger<String, int> ledger = OptimisticLedger(
    onSettled: (key, write, by) {
      final isHeld = ledger[key]!.confirmed == write.values[key];
      expect(
        by == null,
        write.status == OptimisticWriteStatus.confirmed || isHeld,
      );
      if (by != null) expect(by.sequence, greaterThan(write.sequence));
      told.add((key, write, write.status));
    },
  );

  _Write write(int value, {String key = 'title', bool keepsFailure = false}) =>
      ledger.begin(
        {key: value},
        before: {key: ledger[key]?.shown ?? 0},
        keepsFailure: keepsFailure,
      );
}

void main() {
  group('A ledger tells of a value that', () {
    test('was refused under a newer one', () {
      final page = _Page();
      final (first, second) = (page.write(1), page.write(2));
      page.ledger.fail(first, 'no');
      expect(page.told, [('title', first, OptimisticWriteStatus.failed)]);
      page.ledger.fail(second, 'no');
      expect(page.told, hasLength(1), reason: 'nothing lies on the second');
    });

    test('was given up for a newer one', () {
      final page = _Page();
      final first = page.write(1);
      page
        ..write(2)
        ..ledger.abandon(first);
      expect(page.told, [('title', first, OptimisticWriteStatus.abandoned)]);
    });

    test('was given up for a newer one, and again when it was stored after '
        'all', () {
      final page = _Page();
      final first = page.write(1);
      page
        ..write(2)
        ..ledger.abandon(first, isOpen: true)
        ..ledger.succeed(first);
      expect(page.told, [
        ('title', first, OptimisticWriteStatus.abandoned),
        ('title', first, OptimisticWriteStatus.confirmed),
      ]);
    });

    for (final isNewerStored in [false, true]) {
      test('was given up for a newer one, and again when it was refused '
          '${isNewerStored ? 'after' : 'before'} that one was stored', () {
        final page = _Page();
        final first = page.write(1);
        final second = page.write(2);
        page.ledger.abandon(first, isOpen: true);
        if (isNewerStored) page.ledger.succeed(second);
        page.told.clear();
        page.ledger.fail(first, 'late', isOpen: true);
        expect(page.told, isEmpty, reason: 'the server can still answer');
        expect(page.ledger.fail(first, 'no'), {'title': 2});
        expect(page.told, [('title', first, OptimisticWriteStatus.abandoned)]);
        expect(first.error, 'no');
        page.ledger.fail(first, 'no');
        expect(page.told, hasLength(1));
      });
    }

    for (final keepsFailure in [false, true]) {
      for (final isStored in [false, true]) {
        test('timed out under a newer one that was stored, and again when it '
            'was ${isStored ? 'stored' : 'refused'}, '
            'keepsFailure: $keepsFailure', () {
          final page = _Page();
          final first = page.write(1, keepsFailure: keepsFailure);
          page.ledger
            ..succeed(page.write(2))
            ..fail(first, 'timeout', isOpen: true);
          expect(page.told.last, (
            'title',
            first,
            OptimisticWriteStatus.failed,
          ));
          expect(first.isOpen, isTrue);
          page.told.clear();
          isStored ? page.ledger.succeed(first) : page.ledger.fail(first, 'no');
          expect(page.told, [('title', first, first.status)]);
          expect(first.isOpen, isFalse);
          expect(page.ledger.isEmpty, isTrue);
        });
      }

      test('was refused after a newer one was stored, '
          'keepsFailure: $keepsFailure', () {
        final page = _Page();
        final first = page.write(1, keepsFailure: keepsFailure);
        page
          ..ledger.succeed(page.write(2))
          ..told.clear()
          ..ledger.fail(first, 'no');
        expect(page.told, [('title', first, OptimisticWriteStatus.failed)]);
      });
    }

    test('was refused and never marked, as the server holds an equal one', () {
      for (final timesOut in [false, true]) {
        final page = _Page();
        final first = page.write(1, keepsFailure: true);
        final second = page.write(0, keepsFailure: true);
        page.ledger.abandon(first, isOpen: true);
        page.told.clear();
        if (timesOut) page.ledger.fail(second, 'timeout', isOpen: true);
        page.ledger.fail(second, 'no');
        expect(page.told, isEmpty, reason: 'the first can still be stored');
        page.ledger.fail(first, 'no');
        expect(page.told, [
          ('title', first, OptimisticWriteStatus.abandoned),
          ('title', second, OptimisticWriteStatus.failed),
        ]);
        expect(page.ledger.isEmpty, isTrue);
      }
    });

    test('was stored, for each key it was written for', () {
      final page = _Page();
      final write = page.ledger.begin(
        {'title': 1, 'hours': 1},
        before: {'title': 0, 'hours': 0},
      );
      page.ledger.succeed(write);
      expect(page.told, [
        ('title', write, OptimisticWriteStatus.confirmed),
        ('hours', write, OptimisticWriteStatus.confirmed),
      ]);
    });

    test('was marked until a newer one was stored', () {
      final page = _Page();
      final first = page.write(1, keepsFailure: true);
      page.ledger.fail(first, 'no');
      final second = page.write(2, keepsFailure: true);
      expect(page.told, isEmpty, reason: 'it comes back with the second');
      page.ledger.succeed(second);
      expect(page.told, [
        ('title', first, OptimisticWriteStatus.failed),
        ('title', second, OptimisticWriteStatus.confirmed),
      ]);
    });

    test('was marked until a newer one was refused', () {
      final page = _Page();
      final first = page.write(1, keepsFailure: true);
      page.ledger.fail(first, 'no');
      final second = page.write(2, keepsFailure: true);
      page.ledger.fail(second, 'no');
      expect(page.told, [('title', first, OptimisticWriteStatus.failed)]);
    });

    test('was marked and is dismissed under a newer one', () {
      final page = _Page();
      final first = page.write(1, keepsFailure: true);
      page.ledger.fail(first, 'no');
      page
        ..write(2, keepsFailure: true)
        ..ledger.revert('title', only: first);
      expect(page.told, [('title', first, OptimisticWriteStatus.failed)]);
    });

    test('has a newer one, and not of the others written with it', () {
      final page = _Page();
      final first = page.ledger.begin(
        {'title': 1, 'hours': 1},
        before: {'title': 0, 'hours': 0},
      );
      page
        ..write(2)
        ..ledger.fail(first, 'no');
      expect(page.told, [('title', first, OptimisticWriteStatus.failed)]);
    });
  });

  test('A ledger does not tell of the last value that was refused', () {
    final page = _Page();
    final last = page.write(3, keepsFailure: true);
    page.ledger
      ..fail(last, 'no')
      ..revert('title');
    expect(page.told, isEmpty);
    expect(page.ledger.isEmpty, isTrue);
  });

  test('A ledger does not tell of the last value that was given up', () {
    final page = _Page();
    final last = page.write(3);
    page.ledger
      ..abandon(last, isOpen: true)
      ..fail(last, 'no');
    expect(page.told, isEmpty);
    expect(page.ledger.isEmpty, isTrue);
  });

  test('What is told last of a value under a stored one is what the server '
      'did, whatever is given up and whenever the replies come', () {
    for (final seed in fuzzSeeds(1000)) {
      final random = Random(seed);
      final isStoredAsTold = <_Write, bool?>{};
      final ledger = OptimisticLedger<String, int>(
        onSettled: (key, write, by) => isStoredAsTold[write] =
            write.status == OptimisticWriteStatus.confirmed
            ? true
            : write.isOpen
            ? null
            : false,
      );
      final writes = <_Write>[];
      final waiting = <_Write>[];
      final stored = <_Write>{};
      // Those that were refused with nothing on them, which is not told.
      final known = <_Write>{};
      for (var i = 0; i < 12 || waiting.isNotEmpty; i++) {
        if (i < 12 && random.nextBool()) {
          final write = ledger.begin(
            {'title': i + 1},
            before: {'title': 0},
            keepsFailure: random.nextBool(),
          );
          writes.add(write);
          waiting.add(write);
        }
        if (waiting.isEmpty) continue;
        final write = waiting[random.nextInt(waiting.length)];
        switch (random.nextInt(4)) {
          case 0:
            ledger.abandon(write, isOpen: true);
          case 1 when write.error == null:
            ledger.fail(write, 'timeout', isOpen: true);
          case 2:
            stored.add(write);
            waiting.remove(write);
            ledger.succeed(write);
          case 3:
            final isUncovered = writes
                .skipWhile((other) => other != write)
                .skip(1)
                .every((it) => it.status == OptimisticWriteStatus.abandoned);
            if (isUncovered) known.add(write);
            waiting.remove(write);
            ledger.fail(write, 'no');
        }
      }
      final lastStored = writes.lastIndexWhere(stored.contains);
      for (final write in writes.take(max(lastStored, 0))) {
        if (known.contains(write)) continue;
        expect(
          isStoredAsTold[write],
          stored.contains(write),
          reason: 'seed $seed: $write of $writes',
        );
      }
    }
  });

  test('Each value is told of once, or it is the last one or marked', () {
    for (final seed in fuzzSeeds(1000)) {
      final random = Random(seed);
      final page = _Page();
      final outcomes = <_Write, OptimisticWriteStatus>{};
      final waiting = <_Write>[];
      final last = <_Write>{};
      for (var i = 0; i < 12 || waiting.isNotEmpty; i++) {
        if (i < 12 && random.nextBool()) {
          // Never the value of another one: a refused value that the server
          // holds is no failure.
          waiting.add(page.write(i + 1, keepsFailure: random.nextBool()));
        } else if (waiting.isNotEmpty) {
          final write = waiting.removeAt(0);
          if (random.nextBool()) {
            page.ledger.succeed(write);
          } else {
            if (waiting.isEmpty) last.add(write);
            page.ledger.fail(write, 'no');
          }
          outcomes[write] = write.status;
        }
      }
      final told = {for (final (_, write, status) in page.told) write: status};
      expect(told, hasLength(page.told.length), reason: 'seed $seed');
      final failure = page.ledger['title']?.failure;
      for (final MapEntry(key: write, value: status) in outcomes.entries) {
        if (last.contains(write)) continue;
        expect(
          told[write],
          identical(write, failure) ? isNull : status,
          reason: 'seed $seed: ${write.values}',
        );
      }
    }
  });
}
