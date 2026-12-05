import 'dart:async';

import 'package:mz_core/src/events/event_ownership.dart';
import 'package:test/test.dart';

void main() {
  for (final fails in [false, true]) {
    test('idle settlement preserves logical result; fails=$fails', () async {
      final children = EventActionLifetime();
      final settlement = EventBatchSettlement();
      final action = Completer<Object?>();
      final problem = StateError('logical failure');
      settlement.capture(action.future, children);
      final physical = settlement.completionFor(action.future);
      final checked = fails
          ? expectLater(action.future, throwsA(same(problem)))
          : expectLater(action.future, completion('result'));
      if (fails) {
        action.completeError(problem);
      } else {
        action.complete('result');
      }
      await checked;
      await physical;
      expect(children.activeCount, 0);
      expect(settlement.completion, same(physical));
    });

    test('capture includes later child admission; fails=$fails', () async {
      final children = EventActionLifetime();
      final settlement = EventBatchSettlement();
      final action = Completer<Object?>();
      final child = Completer<Object?>();
      final problem = StateError('logical failure');
      settlement.capture(action.future, children);
      var physicallySettled = false;
      final physical = settlement
          .completionFor(action.future)
          .then((_) => physicallySettled = true);
      final childObservation = children.track(child.future);
      final checked = fails
          ? expectLater(action.future, throwsA(same(problem)))
          : expectLater(action.future, completion('result'));
      if (fails) {
        action.completeError(problem);
      } else {
        action.complete('result');
      }
      await checked;
      await Future<void>.delayed(Duration.zero);
      expect(physicallySettled, isFalse);
      expect(children.activeCount, 1);
      child.completeError(StateError('physical child failure'));
      await childObservation;
      await physical;
      expect(physicallySettled, isTrue);
      expect(children.activeCount, 0);
    });

    test('already settled children leave no idle wait; fails=$fails', () async {
      final children = EventActionLifetime();
      final child = Completer<Object?>();
      final observation = children.track(child.future);
      child.completeError(StateError('child failure'));
      await observation;
      final settlement = EventBatchSettlement();
      final action = Completer<Object?>();
      settlement.capture(action.future, children);
      final problem = StateError('logical failure');
      final checked = fails
          ? expectLater(action.future, throwsA(same(problem)))
          : expectLater(action.future, completion('result'));
      if (fails) {
        action.completeError(problem);
      } else {
        action.complete('result');
      }
      await checked;
      await settlement.completionFor(action.future);
      expect(children.activeCount, 0);
    });
  }
}
