// What a write knows about its refused values, against its keys one by one.
import 'dart:math';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

/// A field of a row, which is its scope.
typedef _Cell = (int row, int field);

void main() {
  test('a write knows whether a value of it is refused, and marked', () {
    for (final seed in fuzzSeeds(300)) {
      final random = Random(seed);
      final ledger = OptimisticLedger<_Cell, int>(scopeOf: (cell) => cell.$1);
      final writes = <OptimisticWrite<_Cell, int>>[];
      final steps = <String>[];
      _Cell cell() => (random.nextInt(3), random.nextInt(2));

      for (var step = 1; step <= 40; step++) {
        final write = writes.isEmpty
            ? null
            : writes[random.nextInt(writes.length)];
        switch (random.nextInt(10)) {
          case < 4:
            final cells = {for (var i = random.nextInt(4); i >= 0; i--) cell()};
            writes.add(
              ledger.begin(
                {for (final cell in cells) cell: random.nextInt(3)},
                before: {for (final cell in cells) cell: 0},
                keepsFailure: random.nextBool(),
              ),
            );
          case < 6 when write != null:
            ledger.fail(write, 'refused', isOpen: random.nextInt(3) == 0);
          case 6 when write != null:
            random.nextBool()
                ? ledger.succeed(write)
                : ledger.abandon(write, isOpen: random.nextBool());
          case 7:
            ledger.revert(cell(), only: random.nextBool() ? write : null);
          case 8:
            ledger.rebase(cell(), random.nextInt(3));
          case 9 when random.nextBool():
            ledger.removeScope(random.nextInt(3));
          case 9:
            final by = random.nextInt(3);
            ledger.rename((cell) => ((cell.$1 + by) % 3, cell.$2));
        }
        steps.add('$writes');
        for (final write in writes) {
          final refused = [
            for (final cell in write.values.keys)
              if (ledger[cell] case final record?
                  when record.failedWrites.contains(write))
                record,
          ];
          final reason = '$write, seed $seed, step $step: ${steps.last}';
          expect(write.isRefused, refused.isNotEmpty, reason: reason);
          expect(
            write.isMarked,
            refused.any(
              (record) => switch (record.failure) {
                final failure? => failure.sequence <= write.sequence,
                null => false,
              },
            ),
            reason: reason,
          );
        }
      }
    }
  });
}
