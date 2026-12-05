import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Edit extends UndoableEvent<void> {
  _Edit({required this.onUndo, this.onAction, this.onRedo});
  final FutureOr<void> Function() onUndo;
  final void Function()? onAction;
  final FutureOr<void> Function()? onRedo;

  @override
  void captureState(EventManager<void> manager) {}

  @override
  void buildAction(EventManager<void> manager) => onAction?.call();

  @override
  FutureOr<void> undo(EventManager<void> manager) => onUndo();

  @override
  FutureOr<void> redo(EventManager<void> manager) => onRedo?.call();
}

class _Manager extends EventManager<void> {
  _Manager({required super.logger, super.undoManager});
  Future<Object?> run(BaseEvent<void> event) =>
      Future<Object?>.sync(() => addEventToQueue(event));
}

class _AsyncEdit extends UndoableEvent<void> {
  _AsyncEdit(this.action);
  final Future<void> action;

  @override
  void captureState(EventManager<void> manager) {}

  @override
  Future<void> buildAction(EventManager<void> manager) => action;

  @override
  void undo(EventManager<void> manager) {}
}

void main() {
  late UndoRedoManager<void> history;
  late _Manager manager;
  late EventLogger<void> logger;
  setUp(() {
    history = UndoRedoManager<void>(maxHistorySize: 2);
    logger = EventLogger<void>()..isEnabled = false;
    manager = _Manager(logger: logger, undoManager: history);
  });
  tearDown(() {
    manager.dispose();
    history.dispose();
    logger.dispose();
  });

  test(
    'completed queue actions use bounded shared history and restore state',
    () async {
      var value = 0;
      for (final next in [1, 2, 3]) {
        final before = value;
        await manager.run(
          _Edit(
            onAction: () => value = next,
            onUndo: () => value = before,
            onRedo: () => value = next,
          ),
        );
      }
      expect(history.undoCount, 2);
      expect(await history.undo(manager, count: 3), 2);
      expect(value, 1);
      expect(await history.redo(manager, count: 3), 2);
      expect(value, 3);
    },
  );

  test('failed callbacks retain their original event identity', () async {
    final failure = StateError('undo');
    var fail = true;
    final event = _Edit(
      onUndo: () {
        if (fail) throw failure;
      },
      onRedo: () => throw failure,
    );
    history.record(event);
    await expectLater(history.undo(manager), throwsA(same(failure)));
    expect(history.undoHistory.single.event, same(event));
    fail = false;
    await history.undo(manager);
    await expectLater(history.redo(manager), throwsA(same(failure)));
    expect(history.redoHistory.single.event, same(event));
  });

  test('overlapping operations preserve history', () async {
    final release = Completer<void>();
    history.record(_Edit(onUndo: () => release.future));
    final pending = history.undo(manager);
    expect(history.isBusy, isTrue);
    await expectLater(history.redo(manager), throwsStateError);
    await expectLater(history.undo(manager), throwsStateError);
    expect(() => history.record(_Edit(onUndo: () {})), throwsStateError);
    release.complete();
    expect(await pending, 1);
    expect(history.redoCount, 1);
    expect(history.isBusy, isFalse);
  });

  test(
    'dispose clears retained events and suppresses late notifications',
    () async {
      final release = Completer<void>();
      history.record(_Edit(onUndo: () => release.future));
      var notifications = 0;
      history.addListener(() => notifications++);
      final pending = history.undo(manager);
      history
        ..dispose()
        ..dispose();
      release.complete();
      expect(await pending, 1);
      expect(history.undoCount, 0);
      expect(history.redoCount, 0);
      expect(notifications, 0);
    },
  );

  test('partial batch failure notifies completed transfers', () async {
    final failure = StateError('first');
    history
      ..record(_Edit(onUndo: () => throw failure))
      ..record(_Edit(onUndo: () {}));
    var notifications = 0;
    history.addListener(() => notifications++);
    await expectLater(history.undo(manager, count: 2), throwsA(same(failure)));
    expect(history.undoCount, 1);
    expect(history.redoCount, 1);
    expect(notifications, 1);
  });

  test('runtime bounds and counts are validated', () async {
    expect(() => UndoRedoManager<void>(maxHistorySize: 0), throwsArgumentError);
    await expectLater(history.undo(manager, count: -1), throwsArgumentError);
    expect(await history.undo(manager, count: 0), 0);
  });

  test('an undo in flight prevents queued edits from executing', () async {
    final release = Completer<void>();
    history.record(_Edit(onUndo: () => release.future));
    final pending = history.undo(manager);
    var edits = 0;
    await manager.run(_Edit(onUndo: () {}, onAction: () => edits++));
    expect(edits, 0);
    release.complete();
    expect(await pending, 1);
    expect(history.redoCount, 1);
  });

  test('active queue actions prevent undo callbacks from starting', () async {
    var undos = 0;
    history.record(_Edit(onUndo: () => undos++));
    final release = Completer<void>();
    final event = _AsyncEdit(release.future);
    final pending = manager.run(event);
    await expectLater(history.undo(manager), throwsStateError);
    await expectLater(history.redo(manager), throwsStateError);
    expect(undos, 0);
    release.complete();
    await pending;
    expect(history.undoCount, 2);
  });
}
