import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  test('positive bounds are enforced at runtime', () {
    expect(() => UndoHistoryStore<int>(maxEntries: 0), throwsArgumentError);
    expect(() => UndoHistoryStore<int>(maxEntries: -1), throwsArgumentError);
    expect(() => UndoHistoryStore<int>(maxBatchSize: 0), throwsArgumentError);
    expect(
      () => UndoHistoryStore<int>(turnBudget: Duration.zero),
      throwsArgumentError,
    );
  });

  test(
    'bounded history transfers in order and snapshots are independent',
    () async {
      final history = UndoHistoryStore<int>(maxEntries: 2)
        ..record(1)
        ..record(2)
        ..record(3);
      final snapshot = history.undoEntries..clear();
      expect(snapshot, isEmpty);
      expect(history.undoEntries, [2, 3]);
      final actions = <int>[];
      expect(await history.undo(actions.add, count: 3), 2);
      expect(actions, [3, 2]);
      expect(history.redoEntries, [3, 2]);
      expect(await history.redo(actions.add, count: 3), 2);
      expect(actions, [3, 2, 2, 3]);
      expect(history.undoEntries, [2, 3]);
    },
  );

  test('failed undo and redo retain the original entry', () async {
    final history = UndoHistoryStore<int>()..record(1);
    final failure = StateError('action');
    await expectLater(
      history.undo((_) => throw failure),
      throwsA(same(failure)),
    );
    expect(history.undoEntries, [1]);
    expect(history.redoEntries, isEmpty);
    expect(history.isBusy, isFalse);
    await history.undo((_) {});
    await expectLater(
      history.redo((_) => throw failure),
      throwsA(same(failure)),
    );
    expect(history.redoEntries, [1]);
    expect(history.undoEntries, isEmpty);
  });

  test(
    'partial batch failures notify successful transfers and preserve error',
    () async {
      var notifications = 0;
      final failure = StateError('action');
      final history = UndoHistoryStore<int>(onChanged: () => notifications++)
        ..record(1)
        ..record(2);
      notifications = 0;
      await expectLater(
        history.undo((entry) {
          if (entry == 1) throw failure;
        }, count: 2),
        throwsA(same(failure)),
      );
      expect(history.undoEntries, [1]);
      expect(history.redoEntries, [2]);
      expect(notifications, 1);
    },
  );

  test('observer failure cannot replace an earlier action failure', () async {
    var failObserver = false;
    final actionFailure = StateError('action');
    final history =
        UndoHistoryStore<int>(
            onChanged: () {
              if (failObserver) throw StateError('observer');
            },
          )
          ..record(1)
          ..record(2);
    failObserver = true;
    await expectLater(
      history.undo((entry) {
        if (entry == 1) throw actionFailure;
      }, count: 2),
      throwsA(same(actionFailure)),
    );
    expect(history.undoEntries, [1]);
    expect(history.redoEntries, [2]);
    expect(history.isBusy, isFalse);
  });

  test(
    'overlapping operations and recording fail without history loss',
    () async {
      final history = UndoHistoryStore<int>()..record(1);
      final release = Completer<void>();
      final pending = history.undo((_) => release.future);
      expect(history.isBusy, isTrue);
      await expectLater(history.undo((_) {}), throwsStateError);
      await expectLater(history.redo((_) {}), throwsStateError);
      expect(() => history.record(2), throwsStateError);
      expect(history.undoEntries, [1]);
      release.complete();
      expect(await pending, 1);
      expect(history.redoEntries, [1]);
    },
  );

  for (final operation in ['clear', 'clearRedo', 'dispose']) {
    test('$operation invalidates a pending undo transfer', () async {
      var notifications = 0;
      final history = UndoHistoryStore<int>(onChanged: () => notifications++)
        ..record(1)
        ..record(2);
      final release = Completer<void>();
      var actions = 0;
      final pending = history.undo((_) {
        actions++;
        return release.future;
      }, count: 2);
      switch (operation) {
        case 'clear':
          history.clear();
        case 'clearRedo':
          history.clearRedo();
        case 'dispose':
          history.dispose();
      }
      final notificationsBeforeRelease = notifications;
      release.complete();
      expect(await pending, 1);
      expect(actions, 1);
      expect(history.redoEntries, isEmpty);
      expect(
        notifications,
        notificationsBeforeRelease + (operation == 'clearRedo' ? 1 : 0),
      );
      expect(history.undoEntries, operation == 'clearRedo' ? [1] : isEmpty);
    });
  }

  test('clear invalidates a pending redo transfer', () async {
    final history = UndoHistoryStore<int>()..record(1);
    await history.undo((_) {});
    final release = Completer<void>();
    final pending = history.redo((_) => release.future);
    history.clear();
    release.complete();
    expect(await pending, 1);
    expect(history.undoEntries, isEmpty);
    expect(history.redoEntries, isEmpty);
  });

  test('clearRedo keeps a redo that completes after it in undo', () async {
    final history = UndoHistoryStore<int>()
      ..record(1)
      ..record(2);
    await history.undo((_) {}, count: 2);
    final release = Completer<void>();
    final pending = history.redo((_) => release.future, count: 2);
    history.clearRedo();
    release.complete();
    expect(await pending, 1);
    expect(history.undoEntries, [1]);
    expect(history.redoEntries, isEmpty);
  });

  test('merging is atomic on errors and new records invalidate redo', () async {
    final history = UndoHistoryStore<int>()
      ..record(1)
      ..record(2);
    await history.undo((_) {});
    expect(
      () => history.record(3, merge: (_, _) => throw StateError('merge')),
      throwsStateError,
    );
    expect(history.undoEntries, [1]);
    expect(history.redoEntries, [2]);
    history.record(3, merge: (previous, next) => previous + next);
    expect(history.undoEntries, [4]);
    expect(history.redoEntries, isEmpty);
  });

  test(
    'reentrant recording is rejected and merge clear cannot resurrect entries',
    () {
      final history = UndoHistoryStore<int>()..record(1);
      expect(
        () => history.record(
          2,
          merge: (_, _) {
            history.record(3);
            return null;
          },
        ),
        throwsStateError,
      );
      expect(history.undoEntries, [1]);
      expect(
        () => history.record(
          2,
          merge: (_, _) {
            history.clear();
            return 3;
          },
        ),
        throwsStateError,
      );
      expect(history.undoEntries, isEmpty);
    },
  );

  test('zero count does no work; negative counts fail', () async {
    final history = UndoHistoryStore<int>()..record(1);
    expect(await history.undo((_) => fail('must not run'), count: 0), 0);
    await expectLater(history.undo((_) {}, count: -1), throwsArgumentError);
    expect(history.undoEntries, [1]);
  });

  test('dispose is idempotent and rejects later operations', () async {
    final history = UndoHistoryStore<int>()
      ..record(1)
      ..dispose()
      ..dispose();
    expect(history.undoEntries, isEmpty);
    expect(() => history.record(2), throwsStateError);
    await expectLater(history.undo((_) {}), throwsStateError);
    await expectLater(history.redo((_) {}), throwsStateError);
    history
      ..clear()
      ..clearRedo();
  });

  test('bulk operations yield beyond microtasks between batches', () async {
    final history = UndoHistoryStore<int>(
      maxBatchSize: 2,
      turnBudget: const Duration(days: 1),
    );
    [1, 2, 3, 4, 5].forEach(history.record);
    var actions = 0;
    int? actionsAtTurn;
    Timer.run(() => actionsAtTurn = actions);
    expect(await history.undo((_) => actions++, count: 5), 5);
    expect(actionsAtTurn, 2);
  });

  test('disposal during a fairness yield cancels the pending turn', () async {
    final history = UndoHistoryStore<int>(
      maxBatchSize: 2,
      turnBudget: const Duration(days: 1),
    );
    [1, 2, 3, 4, 5].forEach(history.record);
    var actions = 0;
    Timer.run(history.dispose);
    expect(await history.undo((_) => actions++, count: 5), 2);
    expect(actions, 2);
    expect(history.undoEntries, isEmpty);
    expect(history.redoEntries, isEmpty);
    expect(history.isBusy, isFalse);
  });
}
