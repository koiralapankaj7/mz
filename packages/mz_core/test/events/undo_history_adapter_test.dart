import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Edit extends UndoableEvent<void> {
  _Edit({
    required this.onUndo,
    this.onAction,
    this.onRedo,
    this.key,
    this.rank = 0,
  });
  final Object? key;
  final int rank;
  final FutureOr<void> Function() onUndo;
  final void Function()? onAction;
  final FutureOr<void> Function()? onRedo;

  @override
  Object? get concurrencyKey => key;

  @override
  int get priority => rank;

  @override
  void captureState(EventManager<void> manager) {}

  @override
  void buildAction(EventManager<void> manager) => onAction?.call();

  @override
  FutureOr<void> undo(EventManager<void> manager) => onUndo();

  @override
  FutureOr<void> redo(EventManager<void> manager) => onRedo?.call();
}

class _Plain extends BaseEvent<void> {
  _Plain(this.action, {this.key});
  final FutureOr<void> Function() action;
  final Object? key;

  @override
  Object? get concurrencyKey => key;

  @override
  FutureOr<void> buildAction(EventManager<void> manager) => action();
}

class _Manager extends EventManager<void> {
  _Manager({required super.logger, super.undoManager, super.mode});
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

/// Writes its title and then fails, the first time.
class _FlakyEdit extends UndoableEvent<void> {
  _FlakyEdit(this.page, this.title);

  final Map<String, String> page;
  final String title;
  bool _hasFailed = false;
  late String _before;

  @override
  void captureState(EventManager<void> manager) => _before = page['title']!;

  @override
  Future<void> buildAction(EventManager<void> manager) async {
    page['title'] = title;
    if (_hasFailed) return;
    _hasFailed = true;
    throw StateError('Offline');
  }

  @override
  void undo(EventManager<void> manager) => page['title'] = _before;
}

class _RetriedBatch extends BatchEvent<void, _FlakyEdit> {
  _RetriedBatch(super.events);

  @override
  RetryPolicy get retryPolicy => const RetryPolicy(
    maxAttempts: 2,
    backoff: RetryBackoff.constant(Duration.zero),
  );
}

class _RetriedEdit extends UndoableEvent<void> {
  int attempts = 0;

  /// The attempts made as the state was captured.
  final captured = <int>[];

  @override
  RetryPolicy get retryPolicy => const RetryPolicy(
    maxAttempts: 2,
    backoff: RetryBackoff.constant(Duration.zero),
  );

  @override
  void captureState(EventManager<void> manager) => captured.add(attempts);

  @override
  Future<void> buildAction(EventManager<void> manager) async {
    attempts++;
    if (attempts < 3) throw StateError('Attempt $attempts');
  }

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

  group('an edit that failed half-way goes back to before it', () {
    late Map<String, String> page;
    late List<BaseError> errors;
    setUp(() {
      page = {'title': 'old'};
      errors = [];
    });

    Future<void> undoGivesOld() async {
      expect(page, {'title': 'new'});
      expect(history.undoCount, 1);
      await history.undo(manager);
      expect(page, {'title': 'old'});
    }

    test('after a retry by hand', () async {
      await manager.enqueue(_FlakyEdit(page, 'new'), onError: errors.add);
      expect(page, {'title': 'new'});
      errors.single.onRetry!();
      await pumpEventQueue();
      await undoGivesOld();
    });

    test('after its batch was retried by hand', () async {
      await manager.enqueue(
        BatchEvent<void, _FlakyEdit>([_FlakyEdit(page, 'new')]),
        onError: errors.add,
      );
      errors.single.onRetry!();
      await pumpEventQueue();
      await undoGivesOld();
    });

    test('after its batch retried itself', () async {
      await manager.enqueue(_RetriedBatch([_FlakyEdit(page, 'new')]));
      await undoGivesOld();
    });

    test('and one added again takes the state it finds', () async {
      final edit = _FlakyEdit(page, 'new');
      await manager.enqueue(edit, onError: errors.add);
      errors.single.onRetry!();
      await pumpEventQueue();
      history.clear();
      page['title'] = 'other';
      await manager.enqueue(edit);
      await history.undo(manager);
      expect(page, {'title': 'other'});
    });
  });

  for (final hasHistory in [false, true]) {
    test('a retried edit keeps the state from before its first attempt, '
        '${hasHistory ? 'with' : 'without'} a history', () async {
      final manager = _Manager(
        logger: null,
        undoManager: hasHistory ? history : null,
      );
      addTearDown(manager.dispose);
      final edit = _RetriedEdit();
      await manager.run(edit);
      expect(edit.attempts, 3);
      expect(edit.captured, [0]);
    });
  }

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

  test('undo and redo run one after the other', () async {
    final release = Completer<void>();
    final log = <String>[];
    history
      ..record(_Edit(onUndo: () => log.add('undo 1')))
      ..record(
        _Edit(
          onUndo: () => release.future.then((_) => log.add('undo 2')),
          onRedo: () => log.add('redo 2'),
        ),
      );
    final moves = [
      history.undo(manager),
      history.redo(manager),
      history.undo(manager, count: 2),
    ];
    expect(history.isBusy, isTrue);
    expect(() => history.record(_Edit(onUndo: () {})), throwsStateError);
    release.complete();
    expect(await Future.wait(moves), [1, 1, 2]);
    expect(log, ['undo 2', 'redo 2', 'undo 2', 'undo 1']);
    expect(history.redoCount, 2);
    expect(history.isBusy, isFalse);
  });

  test('a failed undo lets the next one run', () async {
    final release = Completer<void>();
    history.record(_Edit(onUndo: () => release.future));
    final failing = history.undo(manager);
    final next = history.undo(manager, count: 0);
    release.completeError(StateError('undo'));
    await expectLater(failing, throwsStateError);
    expect(await next, 0);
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

  test('an edit that is added during an undo runs after it', () async {
    final log = <String>[];
    final release = Completer<void>();
    history.record(
      _Edit(onUndo: () => release.future.then((_) => log.add('undo'))),
    );
    final undo = history.undo(manager);
    final edit = manager.run(
      _Edit(onUndo: () {}, onAction: () => log.add('edit')),
    );
    release.complete();
    await Future.wait([undo, edit]);
    expect(log, ['undo', 'edit']);
    expect(history.undoCount, 1);
    expect(history.redoCount, 0);
  });

  test('an undo that is asked for during an edit undoes that edit', () async {
    var undos = 0;
    history.record(_Edit(onUndo: () => undos++));
    final release = Completer<void>();
    final edit = manager.run(_AsyncEdit(release.future));
    final undo = history.undo(manager);
    release.complete();
    await edit;
    expect(await undo, 1);
    expect(undos, 0);
    expect(history.undoCount, 1);
  });

  test('an edit that is canceled holds back no undo', () async {
    var undos = 0;
    history.record(_Edit(onUndo: () => undos++));
    final edit = _AsyncEdit(Completer<void>().future);
    unawaited(manager.run(edit));
    final undo = history.undo(manager);
    edit.cancel();
    expect(await undo, 1);
    expect(undos, 1);
  });

  test('an undo waits for no other events', () async {
    var undos = 0;
    history.record(_Edit(onUndo: () => undos++));
    unawaited(manager.run(_Plain(() => Completer<void>().future)));
    expect(await history.undo(manager), 1);
    expect(undos, 1);
  });

  test('a batch with an undoable event waits for an undo', () async {
    final log = <String>[];
    final release = Completer<void>();
    history.record(
      _Edit(onUndo: () => release.future.then((_) => log.add('undo'))),
    );
    final undo = history.undo(manager);
    final batch = manager.run(
      BatchEvent<void, BaseEvent<void>>([
        _Plain(() => log.add('plain')),
        _Edit(onUndo: () {}, onAction: () => log.add('edit')),
      ]),
    );
    release.complete();
    await Future.wait([undo, batch]);
    expect(log, ['undo', 'plain', 'edit']);
  });

  group('what is added after an edit that waits for an undo', () {
    late List<String> log;
    late Completer<void> release;

    /// Adds, with an undo running: an edit, then an event with no undo.
    Future<void> add(
      ExecutionMode mode, {
      Object? editKey,
      Object? eventKey,
    }) async {
      log = [];
      release = Completer<void>();
      final manager = _Manager(
        logger: logger,
        undoManager: history,
        mode: mode,
      );
      addTearDown(manager.dispose);
      history.record(_Edit(onUndo: () => release.future));
      final undo = history.undo(manager);
      final edit = manager.run(
        _Edit(onUndo: () {}, onAction: () => log.add('edit'), key: editKey),
      );
      final event = manager.run(_Plain(() => log.add('event'), key: eventKey));
      await Future<void>.delayed(Duration.zero);
      log.add('undone');
      release.complete();
      await Future.wait([undo, edit, event]);
    }

    test('waits too in a sequential queue', () async {
      await add(const Sequential());
      expect(log, ['undone', 'edit', 'event']);
    });

    test('waits too for the same key', () async {
      await add(const Keyed(), editKey: 1, eventKey: 1);
      expect(log, ['undone', 'edit', 'event']);
    });

    test('waits too without a key', () async {
      await add(const Keyed());
      expect(log, ['undone', 'edit', 'event']);
    });

    test('goes on for another key', () async {
      await add(const Keyed(), editKey: 1, eventKey: 2);
      expect(log, ['event', 'undone', 'edit']);
    });

    test('goes on in a concurrent queue', () async {
      await add(const Concurrent());
      expect(log, ['event', 'undone', 'edit']);
    });
  });

  for (final mode in const <ExecutionMode>[Sequential(), Keyed()]) {
    test('a canceled edit holds back nothing: $mode', () async {
      final manager = _Manager(
        logger: logger,
        undoManager: history,
        mode: mode,
      );
      addTearDown(manager.dispose);
      final log = <String>[];
      history.record(_Edit(onUndo: () => Completer<void>().future));
      unawaited(history.undo(manager));
      final edit = _Edit(onUndo: () {}, onAction: () => log.add('edit'));
      unawaited(manager.run(edit));
      final event = manager.run(_Plain(() => log.add('event')));
      await Future<void>.delayed(Duration.zero);
      expect(log, isEmpty);
      edit.cancel();
      await event;
      expect(log, ['event']);
    });
  }

  test('an earlier edit of a lower priority goes before an undo', () async {
    final log = <String>[];
    manager.pauseEvents();
    final low = manager.run(
      _Edit(onUndo: () => log.add('undo'), onAction: () => log.add('low')),
    );
    final undo = history.undo(manager);
    final high = manager.run(
      _Edit(onUndo: () {}, onAction: () => log.add('high'), rank: 1),
    );
    manager.resumeEvents();
    await Future.wait([low, undo, high]);
    expect(log, ['low', 'undo', 'high']);
  });

  test('an edit that waits starts while other events still run', () async {
    final manager = _Manager(
      logger: logger,
      undoManager: history,
      mode: const Keyed(),
    );
    addTearDown(manager.dispose);
    final release = Completer<void>();
    history.record(_Edit(onUndo: () => release.future));
    unawaited(manager.run(_Plain(() => Completer<void>().future, key: 1)));
    final undo = history.undo(manager);
    final edit = manager.run(_Edit(onUndo: () {}, key: 2));
    release.complete();
    await Future.wait([undo, edit]);
    expect(history.undoCount, 1);
  });
}
