// Random saves of a few operations that are refused, stored and dismissed.
import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

const _operations = ['a', 'b', 'c'];

class _Save extends OptimisticEvent<void, String, int> {
  _Save(
    this.page,
    this.values,
    this.concurrencyKey, {
    this.keepsFailure = true,
  });

  final _Page page;
  @override
  final Map<String, int> values;
  @override
  final String concurrencyKey;
  @override
  final bool keepsFailure;
  final reply = Completer<void>();

  @override
  OptimisticLedger<String, int> get ledger => page.ledger;

  @override
  int read(String key) => page.screen[key]!;

  @override
  void show(Map<String, int> values) => page.screen.addAll(values);

  @override
  Future<void> commit(
    EventManager<void> manager,
    OptimisticWrite<String, int> write,
  ) => reply.future;
}

class _Page {
  final manager = EventManager<void>(
    mode: const Keyed(),
    turnScheduler: (run) => Timer(Duration.zero, run).cancel,
  );
  final ledger = OptimisticLedger<String, int>();
  final screen = {'title': 0, 'hours': 0};
}

void main() {
  test('dismissing an operation leaves what others were refused', () {
    for (final seed in fuzzSeeds(200)) {
      fakeAsync((clock) {
        final random = Random(seed);
        final page = _Page();
        final _Page(:manager, :ledger, :screen) = page;
        final steps = <String>[];
        for (var step = 1; step <= 20; step++) {
          final key = _operations[random.nextInt(_operations.length)];
          if (random.nextInt(3) > 0) {
            final save = _Save(
              page,
              {
                for (final cell in screen.keys)
                  if (random.nextInt(3) > 0) cell: step,
              },
              key,
              keepsFailure: random.nextBool(),
            );
            final isRefused = random.nextInt(4) > 0;
            steps.add('$key ${save.values} ${save.keepsFailure} $isRefused');
            if (save.values.isEmpty) continue;
            unawaited(
              Future<Object?>.value(
                manager.addEventToQueue(save, onError: (_) {}),
              ),
            );
            clock.elapse(Duration.zero);
            isRefused
                ? save.reply.completeError(StateError('Refused'))
                : save.reply.complete();
          } else {
            steps.add('dismiss $key');
            final others = {
              for (final record in ledger.records)
                if (record.failure case final failure?
                    when (failure.tag! as _Save).concurrencyKey != key)
                  record.key: failure,
            };
            manager.operations.dismissKey(key);
            for (final MapEntry(key: cell, value: failure) in others.entries) {
              final reason = '$cell, seed $seed, $steps';
              expect(ledger[cell]?.failure, same(failure), reason: reason);
              expect(screen[cell], ledger[cell]!.shown, reason: reason);
            }
          }
          clock.elapse(Duration.zero);
        }
        manager.dispose();
      });
    }
  });
}
