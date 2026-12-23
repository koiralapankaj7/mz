// Seeded, model-checked random walks over the event engine.
//
// Each seed drives two managers that share tokens through random queue,
// pause, cancel, retry, progress, timeout, overflow, clear and dispose
// operations in fake time, and checks the documented lifecycle invariants.
// Walks also run batches of leaf events and undoable events whose managers
// may share one UndoRedoManager, with random undo, redo and clears.
import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

enum _Kind { sync, syncThrow, controlled, delayed }

mixin _Observed on BaseEvent<void> {
  late final _Walk sim;
  late final int id;
  late final int prio;
  late final Duration? limit;
  late final RetryPolicy? policy;

  bool open = false;
  bool retried = false;
  bool lastTerminal = false;
  bool listenActive = false;

  @override
  int get priority => prio;

  @override
  Duration? get timeout => limit;

  @override
  RetryPolicy? get retryPolicy => policy;

  void armReadd() => lastTerminal = false;

  void observe() => stateController.addListener(_observe);

  void _observe(EventState? state) {
    final where = 'event $id ${state?.name}';
    switch (state) {
      case null:
        break;
      case EventQueue():
        if (!open) retried = false;
        open = true;
        lastTerminal = false;
      case EventPause():
        sim.check(that: !lastTerminal, '$where after a terminal state');
      case EventStart() || EventProgress() || EventRetry():
        sim.check(that: open, '$where outside an admission');
        if (state is EventRetry) retried = true;
      case EventComplete() || EventError() || EventCancel():
        sim.check(that: !lastTerminal, '$where after a terminal state');
        if (state is EventCancel) sim.giveUp(this);
        if (state is EventComplete) {
          sim.completes++;
          if (this is _UndoProbe) {
            sim.recorded.add(id);
            sim.historyEpoch++;
          }
        }
        if (state is EventError) sim.errors++;
        open = false;
        lastTerminal = true;
    }
  }
}

class _Probe extends BaseEvent<void> with _Observed {
  _Probe(
    _Walk sim,
    int id, {
    required this.kind,
    required int prio,
    required Duration? limit,
    required RetryPolicy? policy,
    required this.delay,
    required this.fails,
    super.token,
  }) {
    this.sim = sim;
    this.id = id;
    this.prio = prio;
    this.limit = limit;
    this.policy = policy;
    observe();
  }

  final _Kind kind;
  final Duration delay;
  final bool fails;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) =>
      sim.build(this, manager);
}

/// Undoable probe; its undo and redo outcomes are chosen per call.
class _UndoProbe extends UndoableEvent<void> with _Observed {
  _UndoProbe(
    _Walk sim,
    int id, {
    required this.kind,
    required int prio,
    required RetryPolicy? policy,
    required this.delay,
    required this.fails,
    super.token,
  }) {
    this.sim = sim;
    this.id = id;
    this.prio = prio;
    limit = null;
    this.policy = policy;
    observe();
  }

  final _Kind kind;
  final Duration delay;
  final bool fails;
  int captures = 0;

  @override
  void captureState(EventManager<void> manager) => captures++;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) =>
      sim.build(this, manager);

  @override
  FutureOr<void> undo(EventManager<void> manager) => sim.reverse(this, manager);

  @override
  FutureOr<void> redo(EventManager<void> manager) => sim.reverse(this, manager);
}

/// A batch child; failing leaves are known before the batch runs.
class _Leaf extends BaseEvent<void> {
  _Leaf(this.sim, this.id, {required this.kind, required this.delay});

  final _Walk sim;
  final int id;
  final _Kind kind;
  final Duration delay;

  bool get fails => kind == _Kind.syncThrow || kind == _Kind.controlled;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    sim.leafBuilds++;
    return switch (kind) {
      _Kind.sync => id,
      _Kind.syncThrow => throw StateError('leaf $id'),
      _Kind.delayed => Future<Object?>.delayed(delay, () => id),
      // Controlled leaves fail late, after a delay.
      _Kind.controlled => Future<Object?>.delayed(
        delay,
        () => throw StateError('late leaf $id'),
      ),
    };
  }
}

class _Batch extends BatchEvent<void, _Leaf> with _Observed {
  _Batch(
    _Walk sim,
    int id,
    List<_Leaf> leaves, {
    required int prio,
    required RetryPolicy? policy,
    required super.eagerError,
    required super.concurrent,
  }) : super(leaves) {
    this.sim = sim;
    this.id = id;
    this.prio = prio;
    limit = null;
    this.policy = policy;
    observe();
  }

  List<_Leaf> get leaves => events.toList();

  @override
  FutureOr<List<Object?>> buildAction(EventManager<void> manager) {
    sim.checkStart(this, manager);
    final action = super.buildAction(manager);
    if (action is Future<List<Object?>>) {
      return sim.track(this, manager, action);
    }
    return action;
  }
}

class _HistoryOp {
  final calls = <int>[];
  int epoch = 0;
}

class _Admission {
  int done = 0;
  int failed = 0;
  bool settled = true;
}

class _Walk {
  _Walk(this.seed) : random = Random(seed);

  final int seed;
  final Random random;
  final failures = <String>[];
  final managers = <EventManager<void>>[];
  final disposed = <EventManager<void>>{};

  /// The running actions of each manager, except those of canceled events.
  final inflight = <EventManager<void>, Map<Object, _Observed>>{};
  final events = <_Observed>[];
  final histories = <UndoRedoManager<void>>[];
  final busyOps = <UndoRedoManager<void>, _HistoryOp>{};
  final recorded = <int>{};
  int leafBuilds = 0;

  /// Bumped by every change to any history the walk did not predict.
  int historyEpoch = 0;
  final tokens = <EventToken>[];
  final admissions = <_Admission>[];
  final pending = <(Completer<Object?>, int)>[];
  int completes = 0;
  int errors = 0;
  int doneCallbacks = 0;
  int errorCallbacks = 0;
  int builds = 0;
  int nextId = 0;
  late FakeAsync clock;

  void check(String message, {required bool that}) {
    if (!that && failures.length < 5) failures.add(message);
  }

  int? limitOf(EventManager<void> manager) => switch (manager.mode) {
    Sequential() => 1,
    Concurrent(:final maxConcurrency) => maxConcurrency,
    Keyed(:final maxConcurrency) => maxConcurrency,
    RateLimited() => null,
  };

  void checkStart(_Observed event, EventManager<void> manager) {
    builds++;
    check(
      that: !disposed.contains(manager),
      'event ${event.id} built after dispose',
    );
    check(that: !event.isPaused, 'paused event ${event.id} started');
    check(that: !event.isCancelled, 'cancelled event ${event.id} started');
    check(
      that: event.retried || !manager.isPaused,
      'event ${event.id} started on a paused manager',
    );
    final running = (inflight[manager]?.length ?? 0) + 1;
    if (limitOf(manager) case final limit?) {
      check(that: running <= limit, '$running actions exceed ${manager.mode}');
    }
  }

  FutureOr<Object?> build(_Observed event, EventManager<void> manager) {
    checkStart(event, manager);
    final (kind, delay, fails) = switch (event) {
      _Probe(:final kind, :final delay, :final fails) => (kind, delay, fails),
      _UndoProbe(:final kind, :final delay, :final fails) => (
        kind,
        delay,
        fails,
      ),
      _ => throw StateError('unexpected ${event.runtimeType}'),
    };
    if (event case _UndoProbe(:final captures)) {
      check(that: captures > 0, 'undoable ${event.id} built before capture');
    }
    switch (kind) {
      case _Kind.sync:
        return event.id;
      case _Kind.syncThrow:
        throw StateError('sync ${event.id}');
      case _Kind.controlled:
        final completer = Completer<Object?>();
        pending.add((completer, event.id));
        return track(event, manager, completer.future);
      case _Kind.delayed:
        return track(
          event,
          manager,
          Future<Object?>.delayed(delay, () {
            if (fails) throw StateError('late ${event.id}');
            return event.id;
          }),
        );
    }
  }

  void giveUp(_Observed event) {
    for (final running in inflight.values) {
      running.removeWhere((_, other) => identical(other, event));
    }
  }

  /// Undo and redo callback: records the call, then succeeds or fails.
  FutureOr<void> reverse(_UndoProbe event, EventManager<void> manager) {
    final history = manager.undoManager;
    final op = history == null ? null : busyOps[history];
    check(that: op != null, 'undo callback ${event.id} outside an operation');
    op?.calls.add(event.id);
    check(
      that: history?.isBusy ?? false,
      'undo callback ${event.id} on an idle history',
    );
    switch (random.nextInt(6)) {
      case 0:
        throw StateError('undo ${event.id}');
      case 1:
        return Future<void>.delayed(Duration(milliseconds: random.nextInt(40)));
      case 2:
        return Future<void>.delayed(
          Duration(milliseconds: random.nextInt(40)),
          () => throw StateError('late undo ${event.id}'),
        );
      default:
        return null;
    }
  }

  Future<R> track<R>(
    _Observed event,
    EventManager<void> manager,
    Future<R> action,
  ) {
    final running = inflight[manager] ??= {};
    final run = Object();
    running[run] = event;
    void release() => running.remove(run);
    unawaited(
      action.then<void>(
        (_) => release(),
        onError: (Object _, StackTrace _) => release(),
      ),
    );
    return action;
  }

  EventManager<void> createManager() {
    final mode = switch (random.nextInt(3)) {
      0 => const ExecutionMode.sequential(),
      1 => const ExecutionMode.concurrent(),
      _ => const ExecutionMode.concurrent(maxConcurrency: 2),
    };
    final bounded = random.nextBool();
    final policy =
        OverflowPolicy.values[random.nextInt(OverflowPolicy.values.length)];
    final logger = EventLogger<void>()..isEnabled = random.nextBool();
    final manager = EventManager<void>(
      logger: logger,
      maxBatchSize: 1 + random.nextInt(3),
      maxQueueSize: bounded ? 2 + random.nextInt(3) : null,
      overflowPolicy: policy,
      mode: mode,
      turnScheduler: (callback) => Timer(Duration.zero, callback).cancel,
      batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
      undoManager: switch (random.nextInt(3)) {
        0 => null,
        1 when histories.isNotEmpty =>
          histories[random.nextInt(histories.length)],
        _ => newHistory(),
      },
    );
    managers.add(manager);
    return manager;
  }

  UndoRedoManager<void> newHistory() {
    final history = UndoRedoManager<void>(
      maxHistorySize: 1 + random.nextInt(4),
    );
    histories.add(history);
    return history;
  }

  EventManager<void> get liveManager {
    final live = managers.where((m) => !disposed.contains(m)).toList();
    if (live.isEmpty) return createManager();
    return live[random.nextInt(live.length)];
  }

  _Observed createEvent() {
    final retry = random.nextInt(3) == 0;
    final timed = random.nextInt(3) == 0;
    final shape = random.nextInt(6);
    final policy = retry
        ? RetryPolicy(
            maxAttempts: 1 + random.nextInt(2),
            backoff: RetryBackoff.constant(
              Duration(milliseconds: random.nextInt(60)),
            ),
          )
        : null;
    final token = random.nextInt(3) == 0 ? null : tokens[random.nextInt(3)];
    if (shape == 0) {
      final event = _Batch(
        this,
        nextId++,
        [
          for (var i = random.nextInt(4); i > 0; i--)
            _Leaf(
              this,
              nextId++,
              kind: _Kind.values[random.nextInt(_Kind.values.length)],
              delay: Duration(milliseconds: random.nextInt(80)),
            ),
        ],
        prio: random.nextInt(3),
        policy: policy,
        eagerError: random.nextBool(),
        concurrent: random.nextBool(),
      );
      events.add(event);
      return event;
    }
    if (shape == 1) {
      final event = _UndoProbe(
        this,
        nextId++,
        kind: _Kind.values[random.nextInt(_Kind.values.length)],
        prio: random.nextInt(3),
        policy: policy,
        delay: Duration(milliseconds: random.nextInt(120)),
        fails: random.nextInt(3) == 0,
        token: token,
      );
      events.add(event);
      return event;
    }
    final event = _Probe(
      this,
      nextId++,
      kind: _Kind.values[random.nextInt(_Kind.values.length)],
      prio: random.nextInt(3),
      limit: timed ? Duration(milliseconds: 20 + random.nextInt(80)) : null,
      policy: policy,
      delay: Duration(milliseconds: random.nextInt(120)),
      fails: random.nextInt(3) == 0,
      token: token,
    );
    events.add(event);
    return event;
  }

  void submit(_Observed event, EventManager<void> manager) {
    if (!event.listenActive && random.nextBool()) {
      event.listenActive = true;
      var settled = 0;
      void settle() {
        settled++;
        check(that: settled == 1, 'listen settled $settled times');
        event.listenActive = false;
      }

      event.listen(
        onDone: (_) {
          settle();
          reenter();
        },
        onError: (_) => settle(),
        onCancel: (_) {
          settle();
          reenter();
        },
      );
    }
    final admission = _Admission();
    admissions.add(admission);
    event.armReadd();
    final FutureOr<Object?> result;
    try {
      result = manager.addEventToQueue(
        event,
        onDone: (done, data) {
          doneCallbacks++;
          admission.done++;
          check(that: identical(done, event), 'onDone for another event');
          if (event case final _Batch batch) {
            final leaves = batch.leaves;
            check(
              that: '$data' == '${[for (final leaf in leaves) leaf.id]}',
              'batch ${event.id} done with $data',
            );
            check(
              that: !leaves.any((leaf) => leaf.fails),
              'batch ${event.id} completed with a failing leaf',
            );
          } else {
            check(that: data == event.id, 'onDone data $data for ${event.id}');
          }
          reenter();
        },
        onError: (error) {
          errorCallbacks++;
          admission.failed++;
          if (error is BatchError<void, _Leaf>) {
            checkBatchError(event, error);
          }
          reenter();
        },
      );
      // The error overflow policy reports a full queue by throwing.
      // ignore: avoid_catching_errors
    } on QueueOverflowError {
      check(
        that: manager.overflowPolicy == OverflowPolicy.error,
        'overflow error',
      );
      return;
    }
    if (result is Future<Object?>) {
      admission.settled = false;
      unawaited(
        result.then<void>(
          (_) => admission.settled = true,
          onError: (Object _, StackTrace _) => admission.settled = true,
        ),
      );
    }
  }

  int depth = 0;
  bool finishing = false;
  bool inside = false;

  void reenter() {
    if (finishing || depth > 2 || random.nextInt(4) != 0) return;
    depth++;
    try {
      step(nested: true);
    } finally {
      depth--;
    }
  }

  void step({bool nested = false}) {
    final roll = random.nextInt(100);
    if (roll < 22) {
      submit(createEvent(), liveManager);
    } else if (roll < 30 && events.isNotEmpty) {
      submit(events[random.nextInt(events.length)], liveManager);
    } else if (roll < 42 && events.isNotEmpty) {
      final event = events[random.nextInt(events.length)];
      final op = random.nextInt(4);
      switch (op) {
        case 0:
          event.pause();
        case 1:
          event.resume();
        case 2:
          event.cancel(retriable: random.nextBool());
        default:
          event.reportProgress(random.nextDouble());
      }
    } else if (roll < 50) {
      final index = random.nextInt(tokens.length);
      final token = tokens[index];
      final op = random.nextInt(5);
      switch (op) {
        case 0 || 1:
          token.pause();
        case 2 || 3:
          token.resume();
        default:
          token.cancel(retriable: random.nextBool());
          tokens[index] = EventToken();
      }
    } else if (roll < 58) {
      final manager = liveManager;
      final op = random.nextInt(3);
      switch (op) {
        case 0:
          manager.pauseEvents();
        case 1:
          manager.resumeEvents();
        default:
          manager.clearEvents();
      }
    } else if (roll < 72 && pending.isNotEmpty) {
      final (completer, id) = pending.removeAt(random.nextInt(pending.length));
      if (random.nextInt(3) == 0) {
        completer.completeError(StateError('controlled'));
      } else {
        completer.complete(id);
      }
    } else if (roll < 73 && histories.isNotEmpty) {
      historyStep();
    } else if (roll < 74) {
      final manager = liveManager;
      disposed.add(manager);
      manager.dispose();
      createManager();
    } else if (!nested) {
      clock.elapse(Duration(milliseconds: random.nextInt(60)));
    }
    for (final history in histories) {
      if (history.isDisposed) continue;
      final undo = history.undoHistory;
      final redo = history.redoHistory;
      check(
        that: undo.length + redo.length <= history.maxHistorySize,
        'history holds ${undo.length}+${redo.length}',
      );
      for (final entry in [...undo, ...redo]) {
        final event = entry.event;
        check(
          that: event is _UndoProbe && recorded.contains(event.id),
          'history holds an event that never completed',
        );
      }
    }
    for (final manager in managers) {
      if (manager.maxQueueSize case final limit?) {
        check(that: manager.queueLength <= limit, 'queue exceeds $limit');
      }
      if (!nested && disposed.contains(manager)) {
        check(that: manager.queueLength == 0, 'disposed manager kept a queue');
      }
    }
  }

  void checkBatchError(_Observed event, BatchError<void, _Leaf> error) {
    if (event is! _Batch) {
      check(that: false, 'batch error from ${event.id}');
      return;
    }
    final leaves = event.leaves;
    final failing = leaves.where((leaf) => leaf.fails).toSet();
    final pending = error.pendingEvents.toList();
    check(that: failing.isNotEmpty, 'batch ${event.id} failed without cause');
    check(that: pending.isNotEmpty, 'batch ${event.id} has no pending events');
    for (final item in pending) {
      check(
        that: item.error == null || failing.contains(item.event),
        'batch ${event.id} blames passing leaf ${item.event.id}',
      );
    }
    if (!event.eagerError) {
      check(
        that:
            pending.every((item) => item.error != null) &&
            pending.map((item) => item.event).toSet().containsAll(failing) &&
            pending.length == failing.length,
        'lazy batch ${event.id} pending ${pending.length} of '
        '${failing.length} failures',
      );
    } else if (!event.concurrent) {
      final first = leaves.indexWhere((leaf) => leaf.fails);
      check(
        that:
            pending.length == leaves.length - first &&
            identical(pending.first.event, leaves[first]) &&
            pending.first.error != null &&
            pending.skip(1).every((item) => item.error == null),
        'eager batch ${event.id} pending does not start at its first failure',
      );
    }
  }

  List<int> idsOf(UndoRedoManager<void> history, {required bool redo}) => [
    for (final entry in redo ? history.redoHistory : history.undoHistory)
      (entry.event as _UndoProbe).id,
  ];

  void historyStep() {
    final history = histories[random.nextInt(histories.length)];
    final owners = managers.where((m) => identical(m.undoManager, history));
    if (owners.isEmpty) return;
    final manager = owners.elementAt(random.nextInt(owners.length));
    switch (random.nextInt(8)) {
      case 0:
        historyEpoch++;
        history.clear();
        return;
      case 1:
        historyEpoch++;
        history.clearRedo();
        return;
      default:
        break;
    }
    final redo = random.nextBool();
    final count = random.nextInt(3);
    final usable =
        !manager.isDisposed &&
        manager.activeEventCount == 0 &&
        manager.physicalActionCount == 0 &&
        !history.isBusy &&
        !history.isDisposed;
    final source = idsOf(history, redo: redo);
    final target = idsOf(history, redo: !redo);
    final op = _HistoryOp();
    final previous = busyOps[history];
    if (usable) busyOps[history] = op;
    final Future<int> result;
    try {
      result = redo
          ? history.redo(manager, count: count)
          : history.undo(manager, count: count);
    } on Object catch (error) {
      check(that: false, 'undo threw synchronously: $error');
      return;
    }
    if (!usable) {
      check(that: identical(busyOps[history], previous), 'op replaced');
    }
    op.epoch = ++historyEpoch;
    unawaited(
      result.then<void>(
        (moved) {
          if (identical(busyOps[history], op)) busyOps.remove(history);
          final dirty = op.epoch != historyEpoch;
          check(that: usable, 'undo on a busy manager succeeded');
          final expected = min(count, source.length);
          check(
            that: dirty || moved == expected,
            'undo moved $moved, expected $expected',
          );
          check(that: moved == op.calls.length, 'moved $moved of ${op.calls}');
          final reversed = source.reversed.take(op.calls.length).toList();
          check(
            that: '${op.calls}' == '$reversed',
            'undo order ${op.calls} != $reversed',
          );
          if (dirty || history.isDisposed) return;
          final left = source.sublist(0, source.length - moved);
          final right = [...target, ...reversed];
          final now = idsOf(history, redo: redo);
          final other = idsOf(history, redo: !redo);
          check(
            that: '$now' == '$left' && '$other' == '$right',
            'history after undo $now/$other, expected $left/$right',
          );
        },
        onError: (Object error, StackTrace _) {
          if (identical(busyOps[history], op)) busyOps.remove(history);
          final dirty = op.epoch != historyEpoch;
          check(
            that: error is StateError,
            'undo failed with ${error.runtimeType}',
          );
          if (!usable || dirty || history.isDisposed) return;
          final now = idsOf(history, redo: redo);
          final kept = source.sublist(0, source.length - op.calls.length + 1);
          check(that: '$now' == '$kept', 'failed undo left $now, not $kept');
        },
      ),
    );
  }

  void finish() {
    finishing = true;
    for (final manager in managers) {
      if (disposed.add(manager)) manager.dispose();
    }
    while (pending.isNotEmpty) {
      final (completer, id) = pending.removeLast();
      completer.complete(id);
    }
    clock
      ..elapse(const Duration(seconds: 5))
      ..flushMicrotasks();
    for (final manager in managers) {
      check(
        that: manager.activeEventCount == 0,
        'active ${manager.activeEventCount}',
      );
      check(that: manager.physicalActionCount == 0, 'physical actions remain');
      check(that: manager.ownedAdmissionCount == 0, 'owned admissions remain');
      check(that: manager.ownedTokenCount == 0, 'owned tokens remain');
      check(that: manager.queueLength == 0, 'queued events remain');
      manager.logger?.dispose();
    }
    for (final history in histories) {
      check(that: !history.isBusy, 'history still busy');
      check(that: !busyOps.containsKey(history), 'history op never settled');
      history.dispose();
    }
    for (final event in events) {
      check(
        that: !event.open,
        'event ${event.id} never settled (${event.state})',
      );
      final expected = 1 + (event.listenActive ? 1 : 0);
      check(
        that: event.stateController.listenerCount == expected,
        'event ${event.id} keeps ${event.stateController.listenerCount} '
        'listeners',
      );
    }
    for (final admission in admissions) {
      check(
        that: admission.done + admission.failed <= 1,
        'callbacks fired twice',
      );
      check(that: admission.settled, 'admission result never settled');
    }
    check(
      that: doneCallbacks == completes,
      '$doneCallbacks onDone, $completes done',
    );
    check(
      that: errorCallbacks == errors,
      '$errorCallbacks onError, $errors errors',
    );
  }
}

List<String> _walk(int seed, int steps) {
  final walk = _Walk(seed);
  final uncaught = <Object>[];
  runZonedGuarded(
    () => fakeAsync((clock) {
      walk
        ..clock = clock
        ..tokens.addAll([EventToken(), EventToken(), EventToken()])
        ..createManager()
        ..createManager();
      for (var i = 0; i < steps; i++) {
        walk.step();
      }
      walk.finish();
    }),
    (error, stack) => uncaught.add('$error'),
    zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}),
  );
  return [...walk.failures, for (final e in uncaught.take(3)) 'uncaught $e'];
}

void main() {
  test('random lifecycle walks keep every event invariant', () {
    final failed = <String>[];
    for (final seed in fuzzSeeds(400)) {
      final failures = _walk(seed, 150);
      if (failures.isNotEmpty) failed.add('seed $seed: ${failures.first}');
    }
    expect(failed, isEmpty);
  });
}
