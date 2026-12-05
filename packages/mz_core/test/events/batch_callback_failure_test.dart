import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  for (final concurrent in [false, true]) {
    for (final eager in [false, true]) {
      test(
        'translator failure preserves cause and stack: $concurrent/$eager',
        () async {
          final problem = StateError('translator');
          final stack = StackTrace.fromString('original-translator-stack');
          var aggregated = false;
          final attempt = EventBatchExecution<int, Object>(
            events: [1, 2],
            concurrent: concurrent,
            eagerError: eager,
            action: (_) => throw StateError('action'),
            physicalCompletion: (_, action) => action,
            failure: (_, _, _) => Error.throwWithStackTrace(problem, stack),
            batchFailure: (_) {
              aggregated = true;
              return StateError('aggregate');
            },
          );
          final result = attempt.run();
          try {
            await result;
            fail('Expected translator failure');
          } on Object catch (error, caughtStack) {
            expect(error, same(problem));
            expect(
              caughtStack.toString(),
              contains('original-translator-stack'),
            );
          }
          expect(aggregated, isFalse);
          await attempt.completionFor(result);
        },
      );

      test(
        'aggregate factory failure preserves cause: $concurrent/$eager',
        () async {
          final problem = StateError('aggregate');
          final stack = StackTrace.fromString('original-aggregate-stack');
          final attempt = EventBatchExecution<int, Object>(
            events: [1],
            concurrent: concurrent,
            eagerError: eager,
            action: (_) => throw StateError('action'),
            physicalCompletion: (_, action) => action,
            failure: (_, error, _) => error,
            batchFailure: (_) => Error.throwWithStackTrace(problem, stack),
          );
          final result = attempt.run();
          try {
            await result;
            fail('Expected aggregate factory failure');
          } on Object catch (error, caughtStack) {
            expect(error, same(problem));
            expect(
              caughtStack.toString(),
              contains('original-aggregate-stack'),
            );
          }
          await attempt.completionFor(result);
        },
      );
    }
  }

  test(
    'eager translator failure keeps unfinished sibling settlement',
    () async {
      final sibling = Completer<Object?>();
      final problem = StateError('translator');
      final attempt = EventBatchExecution<int, Object>(
        events: [1, 2],
        concurrent: true,
        action: (item) =>
            item == 1 ? throw StateError('action') : sibling.future,
        physicalCompletion: (_, action) => action,
        failure: (_, _, _) => throw problem,
        batchFailure: (_) => StateError('aggregate'),
      );
      final result = attempt.run();
      var settled = false;
      final completion = attempt
          .completionFor(result)
          .then((_) => settled = true);
      await expectLater(result, throwsA(same(problem)));
      expect(settled, isFalse);
      sibling.completeError(StateError('late'));
      await completion;
      expect(settled, isTrue);
    },
  );

  test(
    'late translator failure cannot replace an eager aggregate result',
    () async {
      final sibling = Completer<Object?>();
      final aggregate = StateError('aggregate');
      var aggregations = 0;
      final attempt = EventBatchExecution<int, Object>(
        events: [1, 2],
        concurrent: true,
        action: (item) =>
            item == 1 ? throw StateError('first') : sibling.future,
        physicalCompletion: (_, action) => action,
        failure: (item, error, _) =>
            item == 1 ? error : throw StateError('late translator'),
        batchFailure: (_) {
          aggregations++;
          return aggregate;
        },
      );
      final result = attempt.run();
      await expectLater(result, throwsA(same(aggregate)));
      sibling.completeError(StateError('late child'));
      await attempt.completionFor(result);
      await Future<void>.delayed(Duration.zero);
      expect(aggregations, 1);
    },
  );

  test(
    'collected translator failure takes precedence over known failures',
    () async {
      final problem = StateError('translator');
      final attempt = EventBatchExecution<int, Object>(
        events: [1, 2],
        concurrent: true,
        eagerError: false,
        action: (_) => throw StateError('action'),
        physicalCompletion: (_, action) => action,
        failure: (item, error, _) => item == 1 ? error : throw problem,
        batchFailure: (_) => StateError('aggregate'),
      );
      final result = attempt.run();
      await expectLater(result, throwsA(same(problem)));
      await attempt.completionFor(result);
    },
  );
}
