import 'dart:async';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

void main() {
  group('SlicedWork', () {
    /// Work over [count] items that asks for the clock after every item.
    ({SlicedWork work, List<int> done, List<String> log}) counting(
      int count, {
      Duration budget = Duration.zero,
    }) {
      final done = <int>[];
      final log = <String>[];
      var next = 0;
      final work = SlicedWork(
        (expired) {
          log.add('step');
          while (next < count) {
            done.add(next++);
            if (expired()) return next >= count;
          }
          return true;
        },
        budget: budget,
        onDone: () => log.add('done'),
        yieldSlice: () async => log.add('yield'),
      );
      return (work: work, done: done, log: log);
    }

    test('run steps until done, yielding between slices', () async {
      final (:work, :done, :log) = counting(
        3,
        budget: const Duration(
          microseconds: -1,
        ),
      );
      var completed = false;
      unawaited(work.done.then((_) => completed = true));
      await work.run();
      expect(done, [0, 1, 2]);
      expect(log, ['step', 'yield', 'step', 'yield', 'step', 'done']);
      expect(work.isDone, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(completed, isTrue);
    });

    test('a step within the budget does everything in one slice', () async {
      final (:work, :done, :log) = counting(
        1000,
        budget: const Duration(hours: 1),
      );
      await work.run();
      expect(done, hasLength(1000));
      expect(log, ['step', 'done']);
    });

    test('finish does the rest at once and never expires', () {
      final (:work, :done, :log) = counting(5);
      work.finish();
      expect(done, [0, 1, 2, 3, 4]);
      expect(log, ['step', 'done']);
      expect(work.isDone, isTrue);
      work.finish();
      expect(log, ['step', 'done']);
    });

    test('finish during a yield ends run without a second onDone', () async {
      final yielded = Completer<void>();
      final release = Completer<void>();
      var next = 0;
      var doneCalls = 0;
      final work = SlicedWork(
        (expired) {
          while (next < 10) {
            next++;
            if (expired()) return false;
          }
          return true;
        },
        budget: const Duration(microseconds: -1),
        onDone: () => doneCalls++,
        yieldSlice: () {
          if (!yielded.isCompleted) yielded.complete();
          return release.future;
        },
      );
      final running = work.run();
      await yielded.future;
      expect(next, 1);
      work.finish();
      expect(next, 10);
      expect(doneCalls, 1);
      release.complete();
      await running;
      expect(next, 10);
      expect(doneCalls, 1);
    });

    test('a step that throws fails run and leaves the work open', () async {
      final work = SlicedWork((_) => throw StateError('boom'));
      await expectLater(work.run(), throwsStateError);
      expect(work.isDone, isFalse);
    });

    test('yields to the next event loop turn by default', () async {
      var steps = 0;
      final work = SlicedWork(
        (expired) => ++steps == 2,
        budget: const Duration(microseconds: -1),
      );
      final running = work.run();
      expect(steps, 1);
      await running;
      expect(steps, 2);
    });
  });
}
