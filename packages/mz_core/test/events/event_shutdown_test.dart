import 'dart:async';

import 'package:mz_core/src/events/event_ownership.dart';
import 'package:test/test.dart';

void main() {
  group('EventShutdown', () {
    test('drain factory failure settles shared completion once', () async {
      final shutdown = EventShutdown();
      final failure = StateError('drains');
      var cleanups = 0;
      var factories = 0;
      void dispose() => shutdown.start(() => cleanups++, () {
        factories++;
        throw failure;
      });
      expect(dispose, throwsA(same(failure)));
      final completion = shutdown.wait(dispose);
      expect(shutdown.wait(dispose), same(completion));
      await expectLater(completion, throwsA(same(failure)));
      expect(cleanups, 1);
      expect(factories, 1);
    });

    test('cleanup failure precedes drain factory failure', () async {
      final shutdown = EventShutdown();
      final cleanupFailure = StateError('cleanup');
      final drainFailure = StateError('drains');
      var factoryCalled = false;
      void dispose() => shutdown.start(() => throw cleanupFailure, () {
        factoryCalled = true;
        throw drainFailure;
      });
      expect(dispose, throwsA(same(cleanupFailure)));
      await expectLater(shutdown.wait(dispose), throwsA(same(cleanupFailure)));
      expect(factoryCalled, isTrue);
    });

    test('cleanup failure still waits for every physical drain', () async {
      final shutdown = EventShutdown();
      final failure = StateError('cleanup');
      final first = Completer<void>();
      final second = Completer<void>();
      void dispose() => shutdown.start(
        () => throw failure,
        () => [first.future, second.future],
      );
      var settled = false;
      final checked = expectLater(
        shutdown.wait(dispose).whenComplete(() => settled = true),
        throwsA(same(failure)),
      );
      first.completeError(StateError('drain'));
      await Future<void>.delayed(Duration.zero);
      expect(settled, isFalse);
      second.complete();
      await checked;
      expect(settled, isTrue);
    });

    test(
      'successful shutdown shares completion and awaits all drains',
      () async {
        final shutdown = EventShutdown();
        final drain = Completer<void>();
        var cleanups = 0;
        void dispose() =>
            shutdown.start(() => cleanups++, () => [drain.future]);
        final completion = shutdown.wait(dispose);
        expect(shutdown.wait(dispose), same(completion));
        var settled = false;
        final checked = completion.then((_) => settled = true);
        await Future<void>.delayed(Duration.zero);
        expect(settled, isFalse);
        drain.complete();
        await checked;
        expect(cleanups, 1);
        expect(settled, isTrue);
      },
    );
  });
}
