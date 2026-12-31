import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  final cache = MemoizationCache<String, int>();
  tearDown(() {
    cache.clearAll();
    Memoizer.clearAll();
  });

  for (final (name, run, getValue, clear)
      in <
        (
          String,
          Future<int> Function(Future<int> Function(), {bool forceRefresh}),
          int? Function(),
          void Function(),
        )
      >[
        (
          'MemoizationCache',
          (computation, {forceRefresh = false}) =>
              cache.run('k', computation, forceRefresh: forceRefresh),
          () => cache.getValue('k'),
          () => cache.clear('k'),
        ),
        (
          'Memoizer',
          (computation, {forceRefresh = false}) =>
              Memoizer.run('k', computation, forceRefresh: forceRefresh),
          () => Memoizer.getValue('k'),
          () => Memoizer.clear('k'),
        ),
      ]) {
    for (final order in [
      [0],
      [0, 1, 2],
      [2, 1, 0],
      [1, 2, 0],
    ]) {
      test(
        '$name keeps the last value when refreshes fail as $order',
        () async {
          await run(() async => 1);
          final gates = [for (final _ in order) Completer<int>()];
          final refreshes = [
            for (final gate in gates)
              run(() => gate.future, forceRefresh: true),
          ];
          for (final index in order) {
            gates[index].completeError(StateError('offline'));
            await expectLater(refreshes[index], throwsStateError);
          }
          expect(getValue(), 1);
          expect(await run(() async => 2), 1);
        },
      );
    }

    for (final (order, succeedsFirst) in [
      ('before the one that replaced it fails', true),
      ('after the one that replaced it has failed', false),
    ]) {
      test('$name keeps the value of a refresh that succeeds $order', () async {
        await run(() async => 1);
        final replaced = Completer<int>();
        final last = Completer<int>();
        final results = [
          run(() => replaced.future, forceRefresh: true),
          run(() => last.future, forceRefresh: true),
        ];
        if (succeedsFirst) {
          replaced.complete(2);
          expect(await results.first, 2);
        }
        last.completeError(StateError('offline'));
        await expectLater(results.last, throwsStateError);
        if (!succeedsFirst) replaced.complete(2);
        expect(await results.first, 2);
        expect(getValue(), 2);
        expect(await run(() async => 3), 2);
      });
    }

    test(
      '$name keeps a value when an older refresh succeeds after it',
      () async {
        final older = Completer<int>();
        final result = run(() => older.future);
        await run(() async => 2, forceRefresh: true);
        older.complete(1);
        expect(await result, 1);
        expect(getValue(), 2);
        await expectLater(
          run(() async => throw StateError('offline'), forceRefresh: true),
          throwsStateError,
        );
        expect(getValue(), 2);
      },
    );

    test('$name does not restore a value that was cleared', () async {
      await run(() async => 1);
      final gate = Completer<int>();
      final refresh = run(() => gate.future, forceRefresh: true);
      clear();
      gate.completeError(StateError('offline'));
      await expectLater(refresh, throwsStateError);
      expect(getValue(), isNull);
    });

    test('$name restores the value of the refresh that succeeded', () async {
      await run(() async => 1);
      await run(() async => 2, forceRefresh: true);
      await expectLater(
        run(() async => throw StateError('offline'), forceRefresh: true),
        throwsStateError,
      );
      expect(getValue(), 2);
    });
  }
}
