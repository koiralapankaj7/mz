// Seeded, model-checked random walks over the event engine.
//
// Each seed drives two managers that share tokens through random queue,
// pause, cancel, retry, progress, timeout, overflow, clear and dispose
// operations in fake time, and checks the documented lifecycle invariants.
// Walks also run batches of leaf events and undoable events whose managers
// may share one UndoRedoManager, with random undo, redo and clears. Undos,
// redos and undoable events have to take their turns in the order they were
// asked for, and a model of both stacks says what each of them has to undo.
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

  /// The manager it was last given to while it was not admitted.
  late EventManager<void> manager;

  bool open = false;
  bool entering = false;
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
        if (!open) {
          retried = false;
          if (this case final _UndoProbe edit) {
            sim.stacksOf(manager)?.accept(edit);
          }
        }
        open = true;
        entering = false;
        lastTerminal = false;
      case EventPause():
        sim.check(that: !lastTerminal, '$where after a terminal state');
      case EventStart() || EventProgress() || EventRetry():
        sim.check(that: open, '$where outside an admission');
        if (state is EventRetry) retried = true;
      case EventComplete() || EventError() || EventCancel():
        sim.check(that: !lastTerminal, '$where after a terminal state');
        if (state is EventCancel) sim.giveUp(this);
        if (state is EventComplete) sim.completes++;
        if (state is EventError) sim.errors++;
        if (this case final _UndoProbe edit when open) {
          sim.stacksOf(manager)?.end(edit, isRecorded: state is EventComplete);
        }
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

  /// The moves asked for before it that were not over when it was accepted.
  List<_Move> movesBefore = const [];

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

/// One call of undo or redo.
class _Move {
  _Move(this.manager, {required this.isRedo, required this.count});

  final EventManager<void> manager;
  final bool isRedo;
  final int count;

  /// The undoable events accepted before it that have not ended.
  final before = <_UndoProbe>{};
  final calls = <int>[];
  late int clears;
  late int redoClears;
  bool isRunning = false;
  bool fails = false;
  bool isCounted = true;
  bool isOver = false;

  /// How many entries were left for it when it was over.
  late int sourceLeft;
}

/// What an [UndoRedoManager] has to hold, and whose turn it is.
class _Stacks {
  _Stacks(this.sim, this.history);

  final _Walk sim;
  final UndoRedoManager<void> history;
  final undo = <int>[];
  final redo = <int>[];
  final open = <_UndoProbe>{};

  /// In the order they were asked for, until they are over.
  final moves = <_Move>[];
  int clears = 0;
  int redoClears = 0;

  void accept(_UndoProbe edit) {
    open.add(edit);
    edit.movesBefore = moves.toList();
  }

  void start(_UndoProbe edit) => edit.movesBefore.forEach(endMove);

  void end(_UndoProbe edit, {required bool isRecorded}) {
    open.remove(edit);
    for (final move in moves) {
      move.before.remove(edit);
    }
    if (!isRecorded) return;
    undo.add(edit.id);
    if (undo.length > history.maxHistorySize) undo.removeAt(0);
    redo.clear();
  }

  void ask(_Move move) {
    move.before.addAll(open);
    moves.add(move);
  }

  void call(_Move move, int id, {required bool fails}) {
    moves
        .takeWhile((other) => !identical(other, move))
        .toList()
        .forEach(endMove);
    count(move);
    sim
      ..check(that: !move.isOver, 'a move that was over called $id')
      ..check(that: move.before.isEmpty, 'a move did not wait for an edit')
      ..check(
        that: (move.isRedo ? redo : undo).lastOrNull == id,
        '${move.isRedo ? 'redo' : 'undo'} of $id with $undo and $redo',
      );
    move
      ..calls.add(id)
      ..clears = clears
      ..redoClears = redoClears
      ..fails = fails
      ..isCounted = false;
  }

  /// Moves the entry of the last call of [move], unless that failed.
  void count(_Move move) {
    if (move.isCounted) return;
    move.isCounted = true;
    if (move.fails || move.clears != clears) return;
    final keepsRedo = move.redoClears == redoClears;
    final id = move.calls.last;
    if (move.isRedo) {
      if (keepsRedo) redo.removeLast();
      undo.add(id);
    } else {
      undo.removeLast();
      if (keepsRedo) redo.add(id);
    }
  }

  void endMove(_Move move) {
    sim.check(that: !move.isRunning, 'a move was overtaken');
    count(move);
    if (move.isOver) return;
    move
      ..isOver = true
      ..sourceLeft = (move.isRedo ? redo : undo).length;
    moves.remove(move);
  }

  void compare() {
    List<int> ids(List<HistoryEntry<void>> entries) => [
      for (final entry in entries) (entry.event as _UndoProbe).id,
    ];
    final now = '${ids(history.undoHistory)} ${ids(history.redoHistory)}';
    sim.check(that: now == '$undo $redo', 'history $now, not $undo $redo');
  }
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
  final stacks = <UndoRedoManager<void>, _Stacks>{};
  int leafBuilds = 0;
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
    if (event case final _UndoProbe edit) {
      check(that: edit.captures > 0, 'edit ${event.id} built before capture');
      stacksOf(manager)?.start(edit);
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

  _Stacks? stacksOf(EventManager<void> manager) => stacks[manager.undoManager];

  /// Undo and redo callback: records the call, then succeeds or fails.
  FutureOr<void> reverse(_UndoProbe event, EventManager<void> manager) {
    final history = manager.undoManager!;
    check(that: history.isBusy, 'undo of ${event.id} on an idle history');
    final move = Zone.current[#move] as _Move;
    final outcome = random.nextInt(6);
    final fails = outcome == 0 || outcome == 2;
    stacks[history]!.call(move, event.id, fails: fails);
    if (outcome == 0) throw StateError('undo ${event.id}');
    if (outcome > 2) return null;
    move.isRunning = true;
    void end([Object? _, StackTrace? _]) => move.isRunning = false;
    final result = Future<void>.delayed(
      Duration(milliseconds: random.nextInt(40)),
      fails ? () => throw StateError('late undo ${event.id}') : null,
    );
    unawaited(result.then(end, onError: end));
    return result;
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
    stacks[history] = _Stacks(this, history);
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
    final takeOwner = !event.open && !event.entering;
    if (takeOwner) {
      event
        ..manager = manager
        ..entering = true;
    }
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
    } finally {
      if (takeOwner) event.entering = false;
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

  /// Whether callbacks do nothing more of their own.
  bool isQuiet = false;
  bool inside = false;

  void reenter() {
    if (isQuiet || depth > 2 || random.nextInt(4) != 0) return;
    depth++;
    try {
      step(nested: true);
    } finally {
      depth--;
    }
  }

  _Observed get anyEvent => events[random.nextInt(events.length)];

  void step({bool nested = false}) {
    final roll = random.nextInt(100);
    if (roll < 22) {
      submit(createEvent(), liveManager);
    } else if (roll < 30 && events.isNotEmpty) {
      submit(anyEvent, liveManager);
    } else if (roll < 42 && events.isNotEmpty) {
      final event = random.nextBool() ? events.last : anyEvent;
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
      clock
        ..elapse(Duration(milliseconds: random.nextInt(60)))
        ..flushMicrotasks();
      if (random.nextInt(8) == 0) drain();
      for (final stacks in stacks.values) {
        stacks.compare();
      }
    }
    for (final history in histories) {
      if (history.isDisposed) continue;
      final undo = history.undoHistory;
      final redo = history.redoHistory;
      check(
        that: undo.length + redo.length <= history.maxHistorySize,
        'history holds ${undo.length}+${redo.length}',
      );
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

  void historyStep() {
    final history = histories[random.nextInt(histories.length)];
    final owners = managers.where((m) => identical(m.undoManager, history));
    if (owners.isEmpty) return;
    final stacks = this.stacks[history]!;
    switch (random.nextInt(8)) {
      case 0:
        stacks
          ..clears += 1
          ..undo.clear()
          ..redo.clear();
        history.clear();
        return;
      case 1:
        stacks
          ..redoClears += 1
          ..redo.clear();
        history.clearRedo();
        return;
      default:
        break;
    }
    final move = _Move(
      owners.elementAt(random.nextInt(owners.length)),
      isRedo: random.nextBool(),
      count: random.nextInt(3),
    );
    stacks.ask(move);
    final clears = (stacks.clears, stacks.redoClears);
    final Future<int> result;
    try {
      result = runZoned(
        () => (move.isRedo ? history.redo : history.undo)(
          move.manager,
          count: move.count,
        ),
        zoneValues: {#move: move},
      );
    } on Object catch (error) {
      check(that: false, 'undo threw synchronously: $error');
      return;
    }
    unawaited(
      result.then<void>(
        (moved) {
          stacks.endMove(move);
          check(
            that: moved == move.calls.length && !move.fails,
            'moved $moved of ${move.calls}',
          );
          check(
            that:
                moved == move.count ||
                move.sourceLeft == 0 ||
                clears != (stacks.clears, stacks.redoClears),
            'moved $moved, not ${move.count}',
          );
        },
        onError: (Object error, StackTrace _) {
          stacks.endMove(move);
          check(
            that:
                error is StateError && (move.fails || move.manager.isDisposed),
            'undo failed with $error',
          );
        },
      ),
    );
  }

  /// Lets everything run to its end, after which nothing may be left waiting.
  void drain() {
    isQuiet = true;
    for (final token in tokens) {
      if (token.isPaused) token.resume();
    }
    for (final event in events) {
      if (event.isPaused) event.resume();
    }
    for (final manager in managers) {
      if (manager.isPaused) manager.resumeEvents();
    }
    for (var idle = 0; idle < 3; idle++) {
      while (pending.isNotEmpty) {
        final (completer, id) = pending.removeLast();
        completer.complete(id);
        idle = 0;
      }
      clock.elapse(const Duration(seconds: 5));
    }
    for (final manager in managers) {
      check(that: manager.queueLength == 0, 'a queue got stuck');
      check(that: manager.activeEventCount == 0, 'an event got stuck');
    }
    isQuiet = false;
  }

  void finish() {
    drain();
    isQuiet = true;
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
      stacks[history]!.compare();
      check(that: stacks[history]!.moves.isEmpty, 'an undo never settled');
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
