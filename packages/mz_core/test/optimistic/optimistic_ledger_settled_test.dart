import 'dart:math';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

typedef _Write = OptimisticWrite<String, int>;

class _Page {
  final told = <(String, _Write, OptimisticWriteStatus)>[];
  late final ledger = OptimisticLedger<String, int>(
    onSettled: (key, write, by) {
      expect(by == null, write.status == OptimisticWriteStatus.confirmed);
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
