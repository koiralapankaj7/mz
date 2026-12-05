import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  for (final fails in [false, true]) {
    test(
      'sequential identical Future retains completion; fails=$fails',
      () async {
        final child = Completer<Object?>();
        final problem = StateError('child');
        final seen = <int>[];
        var hooks = 0;
        final attempt = EventBatchExecution<int, Object>(
          events: [1, 2],
          action: (item) {
            seen.add(item);
            return item == 1 ? child.future : item;
          },
          physicalCompletion: (_, action) {
            hooks++;
            return action;
          },
          failure: (_, error, _) {
            expect(error, same(problem));
            return error;
          },
          batchFailure: (_) => problem,
        );
        final result = attempt.run();
        var settled = false;
        final physical = attempt
            .completionFor(result)
            .then((_) => settled = true);
        final checked = fails
            ? expectLater(result, throwsA(same(problem)))
            : expectLater(result, completion([1, 2]));
        await Future<void>.delayed(Duration.zero);
        expect(settled, isFalse);
        expect(seen, [1]);
        if (fails) {
          child.completeError(problem);
        } else {
          child.complete(1);
        }
        await checked;
        await physical;
        expect(seen, fails ? [1] : [1, 2]);
        expect(hooks, 1);
        expect(settled, isTrue);
      },
    );

    test(
      'distinct physical Future survives logical result; fails=$fails',
      () async {
        final logical = Completer<Object?>();
        final child = Completer<Object?>();
        final problem = StateError('logical');
        final attempt = EventBatchExecution<int, Object>(
          events: [1],
          action: (_) => logical.future,
          physicalCompletion: (_, _) => child.future,
          failure: (_, error, _) => error,
          batchFailure: (_) => problem,
        );
        final result = attempt.run();
        var settled = false;
        final physical = attempt
            .completionFor(result)
            .then((_) => settled = true);
        final checked = fails
            ? expectLater(result, throwsA(same(problem)))
            : expectLater(result, completion([1]));
        if (fails) {
          logical.completeError(problem);
        } else {
          logical.complete(1);
        }
        await checked;
        await Future<void>.delayed(Duration.zero);
        expect(settled, isFalse);
        child.completeError(StateError('late physical failure'));
        await physical;
        expect(settled, isTrue);
      },
    );
  }

  for (final concurrent in [false, true]) {
    test(
      'throwing hook retains original Future; concurrent=$concurrent',
      () async {
        final child = Completer<Object?>();
        final problem = StateError('hook');
        var translated = 0;
        final attempt = EventBatchExecution<int, Object>(
          events: [1],
          concurrent: concurrent,
          action: (_) => child.future,
          physicalCompletion: (_, _) => throw problem,
          failure: (_, error, _) {
            translated++;
            expect(error, same(problem));
            return error;
          },
          batchFailure: (_) => problem,
        );
        final result = attempt.run();
        var settled = false;
        final physical = attempt
            .completionFor(result)
            .then((_) => settled = true);
        await expectLater(result, throwsA(same(problem)));
        await Future<void>.delayed(Duration.zero);
        expect(settled, isFalse);
        child.completeError(StateError('late original failure'));
        await physical;
        expect(settled, isTrue);
        expect(translated, 1);
      },
    );
  }
}
