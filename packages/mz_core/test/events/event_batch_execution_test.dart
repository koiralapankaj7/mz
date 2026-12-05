import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Failure implements Exception {
  _Failure(this.pending);
  final List<EventBatchFailure<Object, Object>> pending;
}

EventBatchExecution<Object, Object> _attempt(
  Iterable<Object> events,
  FutureOr<Object?> Function(Object) action, {
  bool concurrent = false,
  bool eagerError = true,
}) => EventBatchExecution(
  events: events,
  action: action,
  physicalCompletion: (_, future) => future,
  failure: (_, error, _) => error,
  batchFailure: _Failure.new,
  concurrent: concurrent,
  eagerError: eagerError,
);

void main() {
  test(
    'plain inputs retain identity and synchronous actions have no hops',
    () async {
      final first = Object();
      final second = Object();
      final seen = <Object>[];
      final attempt = _attempt([first, second], (item) {
        seen.add(item);
        return item;
      });
      final result = attempt.run();
      expect(seen, [same(first), same(second)]);
      expect(await result, [same(first), same(second)]);
      expect(attempt.run, throwsStateError);
      expect(seen.length, 2);
      await attempt.completionFor(result);
    },
  );

  for (final concurrent in [false, true]) {
    test('empty batch succeeds; concurrent=$concurrent', () async {
      final attempt = _attempt(
        [],
        (_) => fail('No input'),
        concurrent: concurrent,
      );
      final result = attempt.run();
      expect(await result, isEmpty);
      await attempt.completionFor(result);
    });

    test(
      'collected errors retain failed inputs; concurrent=$concurrent',
      () async {
        final problem = StateError('failure');
        final attempt = _attempt(
          [1, 2, 3],
          (item) {
            if (item == 2) return 'success';
            throw problem;
          },
          concurrent: concurrent,
          eagerError: false,
        );
        final result = attempt.run();
        await expectLater(
          result,
          throwsA(
            isA<_Failure>()
                .having(
                  (failure) => failure.pending.map((item) => item.event),
                  'original failed inputs',
                  [1, 3],
                )
                .having(
                  (failure) => failure.pending.map((item) => item.error),
                  'original errors',
                  everyElement(same(problem)),
                ),
          ),
        );
        await attempt.completionFor(result);
      },
    );
  }

  test('sequential eager failure includes untouched remainder', () async {
    final seen = <Object>[];
    final problem = StateError('failure');
    final attempt = _attempt([1, 2, 3], (item) {
      seen.add(item);
      if (item == 2) throw problem;
      return item;
    });
    final result = attempt.run();
    await expectLater(
      result,
      throwsA(
        isA<_Failure>().having(
          (failure) => failure.pending.map((item) => item.event),
          'retry inputs',
          [2, 3],
        ),
      ),
    );
    expect(seen, [1, 2]);
    await attempt.completionFor(result);
  });

  test('concurrent eager failure retains active sibling settlement', () async {
    final sibling = Completer<Object?>();
    final attempt = _attempt([1, 2], (item) {
      if (item == 1) throw StateError('failure');
      return sibling.future;
    }, concurrent: true);
    final result = attempt.run();
    var settled = false;
    final physical = attempt.completionFor(result).then((_) => settled = true);
    await expectLater(result, throwsA(isA<_Failure>()));
    expect(settled, isFalse);
    sibling.completeError(StateError('late sibling'));
    await physical;
    expect(settled, isTrue);
  });

  test(
    'collected failures survive mixed synchronous and async continuation',
    () async {
      final pending = Completer<Object?>();
      final seen = <Object>[];
      final attempt = _attempt([1, 2, 3, 4], (item) {
        seen.add(item);
        if (item == 1) throw StateError('sync');
        if (item == 3) return pending.future;
        return item;
      }, eagerError: false);
      final result = attempt.run();
      expect(seen, [1, 2, 3]);
      final checked = expectLater(
        result,
        throwsA(
          isA<_Failure>().having(
            (failure) => failure.pending.map((item) => item.event),
            'both failed inputs',
            [1, 3],
          ),
        ),
      );
      pending.completeError(StateError('async'));
      await checked;
      expect(seen, [1, 2, 3, 4]);
      await attempt.completionFor(result);
    },
  );

  test('sequential asynchronous continuation preserves input order', () async {
    final first = Completer<Object?>();
    final seen = <Object>[];
    final attempt = _attempt([1, 2, 3], (item) {
      seen.add(item);
      return item == 1 ? first.future : item;
    });
    final result = attempt.run();
    expect(seen, [1]);
    first.complete(1);
    expect(await result, [1, 2, 3]);
    expect(seen, [1, 2, 3]);
    await attempt.completionFor(result);
  });
}
