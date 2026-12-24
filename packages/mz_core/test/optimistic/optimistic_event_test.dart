import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_growth/growth.dart';

/// A field of a row, which is its scope.
typedef _Cell = (String row, String field);

const _title = ('a', 'title');
const _hours = ('a', 'hours');
const _other = ('b', 'title');

class _Save extends OptimisticEvent<void, _Cell, String> {
  _Save(
    this.page,
    this.values, {
    this.conflictPolicy,
    this.priority = 0,
    this.timeout,
    this.keepsFailure = false,
    this.readsRow,
    this.breaks = false,
    this.concurrencyKey,
    this.savesAgain,
    super.token,
  });

  final _Page page;
  @override
  final Object? concurrencyKey;
  @override
  final Map<_Cell, String> values;
  @override
  final KeyConflictPolicy? conflictPolicy;
  @override
  final int priority;
  @override
  final Duration? timeout;
  @override
  final bool keepsFailure;
  final String Function(_Cell cell)? readsRow;

  /// What it saves instead of the values that failed.
  final Map<_Cell, String> Function(Map<_Cell, String> failed)? savesAgain;

  /// Whether its values cannot be put on screen.
  bool breaks;

  /// What it was told.
  final told = <String>[];

  /// The values it had to show because it was refused or canceled.
  final wentBackTo = <Map<_Cell, String>>[];

  @override
  OptimisticLedger<_Cell, String> get ledger => page.ledger;

  @override
  String read(_Cell key) => page.screen[key]!;

  @override
  void show(Map<_Cell, String> values) {
    if (breaks && values[_title] == this.values[_title]) {
      throw const FormatException('Not a title');
    }
    if (page.isStuck && values.values.first != this.values.values.first) {
      throw StateError('Stuck');
    }
    page.screen.addAll(values);
  }

  Map<_Cell, String>? get refusedValues => refusedWrite?.values;

  @override
  void showRefused(Map<_Cell, String> values) {
    wentBackTo.add(values);
    super.showRefused(values);
  }

  @override
  Future<Object?> commit(
    EventManager<void> manager,
    OptimisticWrite<_Cell, String> write,
  ) {
    final call = Completer<Object?>();
    page.calls.add((values: write.values, reply: call));
    return call.future;
  }

  @override
  Map<_Cell, String> valuesForRetry(Map<_Cell, String> failed) =>
      savesAgain?.call(failed) ?? super.valuesForRetry(failed);

  @override
  Map<Object?, String Function(_Cell key)> returned(Object? result) =>
      readsRow == null ? const {} : {values.keys.first.$1: readsRow!};

  @override
  void onConfirmed(EventManager<void> manager, Object? result) =>
      told.add('stored');

  @override
  void onFailed(EventManager<void> manager, BaseError error) =>
      told.add('failed');
}

/// A save of an operation, which can be tried again after it was canceled.
class _Operation extends _Save {
  _Operation(super.page, super.values, String key)
    : super(concurrencyKey: key, keepsFailure: true);

  @override
  _Operation cloneForRetry() =>
      _Operation(page, values, concurrencyKey! as String);
}

/// A save that cannot say what its values are.
class _Unreadable extends _Save {
  _Unreadable(_Page page, {super.conflictPolicy, super.concurrencyKey})
    : super(page, const {});

  @override
  Map<_Cell, String> get values => throw const FormatException('No values');
}

/// A batch that runs again by itself, a second after it failed.
class _RetriedBatch extends BatchEvent<void, _Save> {
  _RetriedBatch(super.events);

  @override
  RetryPolicy get retryPolicy => const RetryPolicy(
    maxAttempts: 2,
    backoff: RetryBackoff.constant(Duration(seconds: 1)),
  );
}

/// What is on screen, and the calls that went out.
class _Page {
  _Page(
    this.clock, {
    ExecutionMode mode = const Concurrent(),
    Object? Function(_Cell cell) scopeOf = _rowOf,
  }) : manager = EventManager<void>(mode: mode, turnScheduler: _timerTurn),
       ledger = OptimisticLedger<_Cell, String>(scopeOf: scopeOf);

  static Object? _rowOf(_Cell cell) => cell.$1;

  final FakeAsync clock;
  final EventManager<void> manager;
  final OptimisticLedger<_Cell, String> ledger;
  final Map<_Cell, String> screen = {_title: 't0', _hours: 'h0', _other: 'o0'};
  final calls = <({Map<_Cell, String> values, Completer<Object?> reply})>[];
  final errors = <BaseError>[];

  /// Whether other values than those of a save itself cannot be shown for it.
  bool isStuck = false;

  void add(BaseEvent<void> event) {
    unawaited(
      Future<Object?>.value(
        manager.addEventToQueue(event, onError: errors.add),
      ),
    );
    clock.elapse(Duration.zero);
  }

  void store(int call) {
    calls[call].reply.complete();
    clock.elapse(Duration.zero);
  }

  void refuse(int call) {
    calls[call].reply.completeError(StateError('Refused'));
    clock.elapse(Duration.zero);
  }

  void retry() {
    unawaited(Future<Object?>.value(errors.removeLast().onRetry!()));
    clock.elapse(Duration.zero);
  }

  List<Map<_Cell, String>> get sent => [for (final call in calls) call.values];
}

void _test(String name, void Function(_Page page) body, {ExecutionMode? mode}) {
  test(name, () {
    fakeAsync((clock) {
      final page = _Page(clock, mode: mode ?? const Concurrent());
      body(page);
      page.manager.dispose();
      clock.elapse(const Duration(minutes: 1));
    });
  });
}

void main() {
  group('a save', () {
    _test('that timed out counts when its reply arrives late', (page) {
      final save = _Save(
        page,
        {_title: 't1'},
        timeout: const Duration(seconds: 1),
      );
      page.add(save);
      page.clock.elapse(const Duration(seconds: 2));
      expect(page.screen[_title], 't0');
      expect(page.ledger[_title]!.failure, isNotNull);
      expect(save.told, ['failed']);
      page.store(0);
      expect(page.screen[_title], 't1');
      expect(page.ledger.isEmpty, isTrue);
      expect(save.told, ['failed', 'stored']);
    });

    for (final isReplaced in [false, true]) {
      _test('that timed out tells again what is shown when it is refused, '
          'with a newer one: $isReplaced', (page) {
        final save = _Save(
          page,
          {_title: 't1'},
          timeout: const Duration(seconds: 1),
        );
        page.add(save);
        page.clock.elapse(const Duration(seconds: 2));
        expect(save.wentBackTo, [
          {_title: 't0'},
        ]);
        if (isReplaced) page.add(_Save(page, {_title: 't2'}));
        page.refuse(0);
        expect(save.wentBackTo, hasLength(2));
        expect(page.screen[_title], isReplaced ? 't2' : 't0');
      });
    }

    _test('that was stored can be added again', (page) {
      final save = _Save(page, {_title: 't1'});
      page
        ..add(save)
        ..store(0)
        ..add(save)
        ..store(1);
      expect(page.sent, [
        {_title: 't1'},
        {_title: 't1'},
      ]);
    });

    _test('that was canceled on its way counts when it is stored', (page) {
      final save = _Save(page, {_title: 't1'});
      page.add(save);
      save.cancel();
      expect(page.screen[_title], 't0');
      page.store(0);
      expect(page.screen[_title], 't1');
      expect(save.told, ['failed', 'stored']);
    });

    _test('that failed can stay on screen, marked', (page) {
      page
        ..add(_Save(page, {_title: 't1'}, keepsFailure: true))
        ..refuse(0);
      expect(page.screen[_title], 't1');
      expect(page.ledger[_title]!.confirmed, 't0');
      page
        ..retry()
        ..store(1);
      expect(page.sent.last, {_title: 't1'});
      expect(page.ledger.isEmpty, isTrue);
    });

    _test('that failed goes back when its operation is dismissed', (page) {
      final save = _Save(
        page,
        {_title: 't1', _hours: 'h1'},
        keepsFailure: true,
        concurrencyKey: 'a',
      );
      page
        ..add(save)
        ..refuse(0)
        ..add(_Save(page, {_hours: 'h2'}));

      expect(page.screen, containsPair(_title, 't1'));
      expect(page.manager.operations.dismissKey('a'), isTrue);

      expect(page.screen, containsPair(_title, 't0'));
      expect(page.screen, containsPair(_hours, 'h2'));
      expect(save.wentBackTo.last, {_title: 't0'});
      expect(page.ledger[_title], isNull);
      expect(page.manager.operations.dismissKey('a'), isFalse);
    }, mode: const Keyed());

    _test('is stored though the state that came back cannot be read', (page) {
      final errors = <Object>[];
      final save = _Save(
        page,
        {_title: 't1'},
        readsRow: (_) => throw const FormatException('Not a row'),
      );
      runZonedGuarded(
        () => page
          ..add(save)
          ..store(0),
        (error, _) => errors.add(error),
      );
      expect(errors.single, isFormatException);
      expect(page.screen[_title], 't1');
      expect(page.ledger.isEmpty, isTrue);
      expect(save.told, ['stored']);
      expect(save.state, isA<EventComplete>());
    });

    for (final keepsFailure in [false, true]) {
      _test('fails and is not sent when it cannot be shown, '
          'keepsFailure: $keepsFailure', (page) {
        final save = _Save(
          page,
          {_hours: 'h1', _title: 't1'},
          keepsFailure: keepsFailure,
          breaks: true,
        );
        page.add(save);
        expect(page.sent, isEmpty);
        expect(page.screen, {_title: 't0', _hours: 'h0', _other: 'o0'});
        expect(page.ledger[_title]!.failure!.tag, save);
        expect(save.told, ['failed']);
        expect(save.state, isA<EventError>());
        expect(page.errors.single.error, isFormatException);

        // Later saves of the row do not wait for it, and what they have
        // written stays when it is tried again.
        page
          ..add(_Save(page, {_title: 't2'}))
          ..store(0);
        expect(page.screen[_title], 't2');
        save.breaks = false;
        page
          ..retry()
          ..store(1);
        expect(page.sent.last, {_hours: 'h1'});
        expect(page.screen, {_title: 't2', _hours: 'h1', _other: 'o0'});
        expect(page.ledger.isEmpty, isTrue);
      });
    }

    _test('that cannot be shown leaves no trace when it is canceled', (page) {
      page.manager.pauseEvents();
      final save = _Save(page, {_title: 't1'}, breaks: true);
      page.add(save);
      expect(page.ledger[_title]!.failure!.tag, save);
      expect(page.ledger[_title]!.isPending, isFalse);
      save.cancel();
      expect(page.ledger.isEmpty, isTrue);
      expect(page.screen[_title], 't0');
    });

    _test('that cannot be shown in a batch that runs again leaves alone what '
        'was saved meanwhile', (page) {
      final save = _Save(page, {_hours: 'h1', _title: 't1'}, breaks: true);
      page.add(_RetriedBatch([save]));
      save.breaks = false;
      page
        ..add(_Save(page, {_title: 't2'}))
        ..clock.elapse(const Duration(seconds: 1));
      expect(page.sent, [
        {_title: 't2'},
      ]);
      page.store(0);
      expect(page.sent.last, {_hours: 'h1'});
      page.store(1);
      expect(page.screen, {_title: 't2', _hours: 'h1', _other: 'o0'});
      expect(page.ledger.isEmpty, isTrue);
    });

    _test('shows what else the server changed in its row', (page) {
      page
        ..add(
          _Save(
            page,
            {_title: 't1'},
            readsRow: (cell) => cell == _title ? 'T1' : 'from the server',
          ),
        )
        ..add(_Save(page, {_hours: 'h1'}))
        ..store(0);
      // The later edit of the row stays on screen until its own reply.
      expect(page.screen, {_title: 'T1', _hours: 'h1', _other: 'o0'});
      page.refuse(1);
      expect(page.screen[_hours], 'from the server');
    });

    _test('without values ends at once and sends nothing', (page) {
      final save = _Save(page, {});
      page.add(save);

      expect(save.state, isA<EventCancel>());
      expect(page.sent, isEmpty);
      expect(save.told, isEmpty);
      expect(page.ledger.isEmpty, isTrue);
    });

    _test('knows what it shows because it was refused', (page) {
      final saves = [
        for (final title in ['t1', 't2', 't3'])
          _Save(
            page,
            {_title: title},
            conflictPolicy: title == 't2'
                ? KeyConflictPolicy.supersede
                : KeyConflictPolicy.queue,
          ),
      ]..forEach(page.add);
      page.refuse(1);
      saves.last.cancel();
      page.clock.flushMicrotasks();

      expect(
        [for (final save in saves) save.wentBackTo],
        [
          isEmpty,
          [
            {_title: 't3'},
          ],
          [
            {_title: 't0'},
          ],
        ],
      );
      expect(page.screen[_title], 't0');
    });

    _test('knows what was refused as long as a value of it is there', (page) {
      final both = {_title: 't1', _hours: 'h1'};
      final save = _Save(page, both, keepsFailure: true);
      page.add(save);
      expect(save.refusedValues, isNull);
      page.refuse(0);
      expect(save.refusedValues, both);
      page.ledger.revert(_title);
      expect(save.refusedValues, both);

      page.add(_Save(page, {_hours: 'h2'}));
      expect(save.refusedValues, both);
      page.store(1);
      expect(save.refusedValues, isNull);
    });

    _test('says nothing any more once its manager is disposed', (page) {
      final save = _Save(page, {_title: 't1'});
      page.add(save);
      page.manager.dispose();
      page.screen.clear();
      page.store(0);
      expect(page.screen, isEmpty);
      expect(save.told, isEmpty);
    });

    _test('does not run outside of a manager', (page) {
      expect(
        () => _Save(page, {_title: 't1'}).buildAction(page.manager),
        throwsStateError,
      );
    });

    _test('shares its ledger only with those of its manager', (page) {
      page.add(_Save(page, {_title: 't1'}));
      final other = EventManager<void>(turnScheduler: _timerTurn);
      expect(
        () => other.addEventToQueue(_Save(page, {_title: 't2'})),
        throwsA(isA<AssertionError>()),
      );
      other.dispose();
    });
  });

  group('the saves of a row', () {
    for (final mode in <ExecutionMode>[
      const Sequential(),
      const Concurrent(),
      const Keyed(),
    ]) {
      _test('go one after the other, whatever their priority: $mode', (page) {
        page
          ..add(_Save(page, {_title: 't1'}))
          ..add(_Save(page, {_title: 't2'}))
          ..add(_Save(page, {_hours: 'h1'}, priority: 5));
        expect(page.sent, [
          {_title: 't1'},
        ]);
        page
          ..store(0)
          ..refuse(1)
          ..store(2);
        expect(page.sent, [
          {_title: 't1'},
          {_title: 't2'},
          {_hours: 'h1'},
        ]);
        expect(page.screen, {_title: 't1', _hours: 'h1', _other: 'o0'});
      }, mode: mode);
    }

    _test('do not hold up those of another', (page) {
      page
        ..add(_Save(page, {_title: 't1'}))
        ..add(_Save(page, {_title: 't2'}))
        ..add(_Save(page, {_other: 'o1'}));
      expect(page.sent, [
        {_title: 't1'},
        {_other: 'o1'},
      ]);
    }, mode: const Concurrent(maxConcurrency: 2));
  });

  test('ten thousand saves with a turn each cost no more in one go', () {
    void save(int rows) {
      fakeAsync((clock) {
        final page = _Page(clock, mode: const Keyed());
        for (var row = 0; row < rows; row++) {
          for (var field = 0; field < 10; field++) {
            final cell = ('$row', '$field');
            page.screen[cell] = '';
            unawaited(
              Future<Object?>.value(
                page.manager.enqueue(_Save(page, {cell: 'new'})),
              ),
            );
          }
        }
        expect(page.calls, hasLength(rows));
        for (var i = 0; i < page.calls.length; i++) {
          page.calls[i].reply.complete();
          if (i % rows == rows - 1) clock.elapse(Duration.zero);
        }
        expect(page.calls, hasLength(rows * 10));
        expect(page.ledger.isEmpty, isTrue);
        page.manager.dispose();
      });
    }

    expectLinear(
      inOnePiece: () => save(1000),
      inSmallPieces: () {
        for (var i = 0; i < 200; i++) {
          save(5);
        }
      },
    );
  });

  group('trying a save again', () {
    _test('leaves a newer value alone', (page) {
      page
        ..add(_Save(page, {_title: 't1', _hours: 'h1'}))
        ..refuse(0)
        ..add(_Save(page, {_title: 't2'}))
        ..store(1)
        ..retry();
      expect(page.sent.last, {_hours: 'h1'});
      page.store(2);
      expect(page.screen, {_title: 't2', _hours: 'h1', _other: 'o0'});
    });

    _test('sends nothing when newer values took the place of all', (page) {
      final save = _Save(page, {_title: 't1'});
      page
        ..add(save)
        ..refuse(0)
        ..add(_Save(page, {_title: 't2'}))
        ..store(1)
        ..retry();
      expect(page.calls, hasLength(2));
      expect(page.screen[_title], 't2');
      expect(save.state, isA<EventCancel>());
      expect(save.canRetry, isFalse);
    });

    _test('leaves a newer save on its way that it does not replace', (page) {
      final title = _Save(page, {_title: 't2'});
      page
        ..add(
          _Save(
            page,
            {_title: 't1', _hours: 'h1'},
            conflictPolicy: KeyConflictPolicy.supersede,
          ),
        )
        ..refuse(0)
        ..add(title)
        ..retry();
      expect(title.state, isA<EventStart>());
      page
        ..store(1)
        ..store(2);
      expect(page.sent.last, {_hours: 'h1'});
      expect(page.screen, {_title: 't2', _hours: 'h1', _other: 'o0'});
    });

    _test('saves what the event says', (page) {
      page
        ..add(
          _Save(
            page,
            {_title: 't1', _hours: 'h1'},
            savesAgain: (failed) => {...failed, _hours: 'h2'},
          ),
        )
        ..refuse(0)
        ..retry();
      expect(page.sent.last, {_title: 't1', _hours: 'h2'});
      expect(page.screen, containsPair(_hours, 'h2'));
    });
  });

  group('a save that cannot go back lets the next one start', () {
    for (final mode in [const Sequential(), const Keyed(maxConcurrency: 1)]) {
      for (final (how, end) in <(String, void Function(_Page, _Save))>[
        ('timed out', (page, save) {}),
        ('was canceled', (page, save) => save.cancel()),
        ('has a canceled token', (page, save) => save.token!.cancel()),
        (
          'has a canceled key',
          (page, save) => page.manager.operations.cancelKey('stuck'),
        ),
      ]) {
        test('when it $how: $mode', () {
          final errors = <Object>[];
          runZonedGuarded(() {
            fakeAsync((clock) {
              final page = _Page(clock, mode: mode)..isStuck = true;
              final save = _Save(
                page,
                {_title: 't1'},
                concurrencyKey: 'stuck',
                timeout: const Duration(seconds: 1),
                token: EventToken(),
              );
              page
                ..add(save)
                ..add(_Save(page, {_other: 'o1'}));
              expect(page.calls, hasLength(1));
              Timer.run(() => end(page, save));
              clock.elapse(save.timeout!);
              expect(page.calls, hasLength(2));
            });
          }, (error, _) => errors.add(error));
          expect(errors, [isStateError]);
        });
      }
    }

    test('that takes its place', () {
      final errors = <Object>[];
      runZonedGuarded(() {
        fakeAsync((clock) {
          final page = _Page(clock);
          page
            ..add(_Save(page, {_title: 't1'}))
            ..isStuck = true
            ..add(
              _Save(
                page,
                {_title: 't2'},
                conflictPolicy: KeyConflictPolicy.supersede,
              ),
            );
          expect(page.sent.last, {_title: 't2'});
        });
      }, (error, _) => errors.add(error));
      expect(errors, [isStateError]);
    });
  });

  group('an operation', () {
    _test('that timed out has failed while its value shows', (page) {
      final operations = page.manager.operations;
      page
        ..add(
          _Save(
            page,
            {_title: 't1'},
            keepsFailure: true,
            concurrencyKey: 'a',
            timeout: const Duration(seconds: 1),
          ),
        )
        ..clock.elapse(const Duration(seconds: 1));
      expect(page.screen, containsPair(_title, 't1'));
      expect(operations.statusOf('a').error, isNotNull);
      expect(operations.dismissKey('a'), isTrue);
      expect(page.screen, containsPair(_title, 't0'));
    }, mode: const Keyed());

    _test('has failed also when another one of its key goes on', (page) {
      page
        ..add(_Operation(page, {_title: 't1'}, 'a'))
        ..add(_Operation(page, {_other: 'o1'}, 'a'))
        ..refuse(0)
        ..store(1);
      expect(page.ledger[_title]!.failure, isNotNull);
      expect(page.manager.operations.hasErrorFor('a'), isTrue);
    });

    _test('has failed again when the same event is canceled the next time', (
      page,
    ) {
      final operations = page.manager.operations;
      final save = _Save(
        page,
        {_title: 't1'},
        keepsFailure: true,
        concurrencyKey: 'a',
      );
      page
        ..add(save)
        ..refuse(0)
        ..add(save);
      expect(page.calls, hasLength(2));
      operations.cancelKey('a');
      page.clock.elapse(Duration.zero);
      expect(operations.dismissKey('a'), isTrue);
      expect(page.screen, containsPair(_title, 't0'));
    }, mode: const Keyed());

    _test('shows the last of its failures that is marked', (page) {
      final operations = page.manager.operations;
      final first = _Operation(page, {_title: 't1'}, 'a');
      final second = _Operation(page, {_other: 'o1'}, 'a');
      final newer = _Save(page, {_other: 'o2'});
      page
        ..add(first)
        ..refuse(0)
        ..add(second)
        ..refuse(1)
        ..add(newer);
      expect(operations.statusOf('a').event, same(first));
      newer.cancel();
      page.clock.elapse(Duration.zero);
      expect(operations.statusOf('a').event, same(second));
    }, mode: const Keyed());

    _test('tells its listeners when a dismissed value cannot go back', (page) {
      final operations = page.manager.operations;
      page
        ..add(_Operation(page, {_title: 't1'}, 'a'))
        ..refuse(0)
        ..isStuck = true;
      var notified = 0;
      operations.addKeyListener('a', () => notified++);
      expect(() => operations.dismissKey('a'), throwsStateError);
      expect(operations.hasErrorFor('a'), isFalse);
      expect(notified, 1);
    }, mode: const Keyed());

    _test('that is tried again and again keeps its last failure only', (page) {
      final operations = page.manager.operations;
      page
        ..add(_Save(page, {_title: 't1'}, concurrencyKey: 'a'))
        ..refuse(0);
      for (var i = 1; i < 20; i++) {
        unawaited(operations.retryAllFailed());
        page.clock.elapse(Duration.zero);
        page.refuse(i);
      }
      expect(page.ledger[_title]!.failedWrites, hasLength(1));
      expect(operations.dismissKey('a'), isTrue);
      expect(page.ledger.isEmpty, isTrue);
    }, mode: const Keyed());

    _test('is failed again when its retry is canceled', (page) {
      final operations = page.manager.operations;
      page
        ..add(_Operation(page, {_title: 't1'}, 'a'))
        ..refuse(0);
      for (var i = 0; i < 3; i++) {
        unawaited(Future<Object?>.value(operations.retryKey('a')));
        page.clock.elapse(Duration.zero);
        expect(operations.isKeyBusy('a'), isTrue);
        operations.cancelKey('a');
        expect(operations.failedOperations.single.key, 'a');
        expect(page.screen, containsPair(_title, 't1'));
      }
      expect(operations.dismissKey('a'), isTrue);
      expect(page.screen, containsPair(_title, 't0'));
      expect(operations.hasFailed, isFalse);
    }, mode: const Keyed());

    _test('is failed while its refused value shows', (page) {
      final operations = page.manager.operations;
      final newer = _Operation(page, {_title: 't2', _hours: 'h2'}, 'b');
      page
        ..add(_Operation(page, {_title: 't1'}, 'a'))
        ..refuse(0)
        ..add(newer);
      expect(operations.statusOf('a').status, OperationStatus.idle);
      newer.cancel();
      page.clock.elapse(Duration.zero);
      expect(operations.hasErrorFor('a'), isTrue);
      expect(page.screen, containsPair(_title, 't1'));
    }, mode: const Keyed());

    _test(
      'is not failed while only the refused value of an earlier one shows',
      (
        page,
      ) {
        final operations = page.manager.operations;
        page
          ..add(_Operation(page, {_title: 't1'}, 'a'))
          ..refuse(0)
          ..add(_Save(page, {_title: 't2', _hours: 'h2'}, concurrencyKey: 'b'))
          ..refuse(1);
        expect(operations.hasErrorFor('b'), isTrue);
        page
          ..add(_Save(page, {_title: 't3'}))
          ..refuse(2);
        expect(page.screen, {_title: 't1', _hours: 'h0', _other: 'o0'});
        expect(operations.hasErrorFor('b'), isTrue);
        page.add(_Save(page, {_hours: 'h4'}));
        expect(operations.hasErrorFor('b'), isFalse);
        page.add(_Save(page, {_title: 't4'}));
        expect(operations.hasFailed, isFalse);
      },
      mode: const Keyed(),
    );

    _test('leaves the refused value of an earlier one when a later one took '
        'the place of its own', (page) {
      final operations = page.manager.operations;
      page
        ..add(_Operation(page, {_title: 't1'}, 'a'))
        ..refuse(0)
        ..add(_Save(page, {_title: 't2', _hours: 'h2'}, concurrencyKey: 'b'))
        ..refuse(1)
        ..add(_Save(page, {_title: 't3'}))
        ..refuse(2);
      expect(operations.dismissKey('b'), isTrue);
      expect(page.screen, containsPair(_title, 't1'));
      expect(operations.failedOperations.single.key, 'a');
    }, mode: const Keyed());

    _test('leaves the refused value of an earlier one that shows', (page) {
      final operations = page.manager.operations;
      page
        ..add(_Operation(page, {_title: 't1'}, 'a'))
        ..refuse(0)
        ..add(_Save(page, {_title: 't2'}, concurrencyKey: 'b'))
        ..refuse(1);
      expect(page.screen, containsPair(_title, 't1'));
      expect(operations.dismissKey('b'), isTrue);
      expect(page.screen, containsPair(_title, 't1'));
      expect(operations.failedOperations.single.key, 'a');
    }, mode: const Keyed());

    _test('gives way to the value on its way when it is dismissed', (page) {
      page.add(
        BatchEvent<void, _Save>([
          _Save(page, {_hours: 'h1'}),
          _Save(page, {_title: 't1'}, breaks: true),
          _Operation(page, {_hours: 'h0', _other: 'o2'}, 'a'),
        ], concurrent: true),
      );
      expect(page.screen, {_title: 't0', _hours: 'h0', _other: 'o2'});
      expect(page.manager.operations.dismissKey('a'), isTrue);
      expect(page.screen, {_title: 't0', _hours: 'h1', _other: 'o0'});
    }, mode: const Keyed());

    _test('is not failed when a newer value shows as it is refused', (page) {
      final operations = page.manager.operations;
      final newer = _Save(page, {_title: 't2'});
      page
        ..add(_Operation(page, {_title: 't1'}, 'a'))
        ..add(newer)
        ..refuse(0);
      expect(operations.hasFailed, isFalse);
      newer.cancel();
      page.clock.elapse(Duration.zero);
      expect(page.screen, containsPair(_title, 't1'));
      expect(operations.hasErrorFor('a'), isTrue);
    });

    _test('is not failed any more when its canceled retry was stored', (page) {
      final operations = page.manager.operations;
      page
        ..add(_Operation(page, {_title: 't1'}, 'a'))
        ..refuse(0);
      unawaited(Future<Object?>.value(operations.retryKey('a')));
      page.clock.elapse(Duration.zero);
      operations.cancelKey('a');
      expect(operations.hasErrorFor('a'), isTrue);
      var notified = 0;
      operations.addKeyListener('a', () => notified++);
      page.store(1);
      expect(page.screen, containsPair(_title, 't1'));
      expect(operations.hasFailed, isFalse);
      expect(notified, 1);
    }, mode: const Keyed());

    _test('is not failed any more when the server has what it asked for', (
      page,
    ) {
      page
        ..add(_Operation(page, {_title: 't1'}, 'a'))
        ..refuse(0)
        ..add(
          _Save(page, {
            _hours: 'h1',
          }, readsRow: (cell) => cell == _title ? 't1' : 'h1'),
        );
      expect(page.manager.operations.hasErrorFor('a'), isTrue);
      page.store(1);
      expect(page.ledger.isEmpty, isTrue);
      expect(page.manager.operations.hasFailed, isFalse);
    });

    _test('goes with the later one whose value took the place of its own', (
      page,
    ) {
      final operations = page.manager.operations;
      page
        ..add(_Operation(page, {_title: 't1'}, 'a'))
        ..refuse(0)
        ..add(_Operation(page, {_title: 't2'}, 'b'))
        ..refuse(1);
      expect(operations.failedOperations.single.key, 'b');
      expect(operations.dismissKey('b'), isTrue);
      expect(page.screen, containsPair(_title, 't0'));
      expect(operations.hasFailed, isFalse);
    }, mode: const Keyed());

    _test('that failed before it wrote anything has failed whatever changes', (
      page,
    ) {
      final operations = page.manager.operations;
      final unreadable = _Unreadable(page, concurrencyKey: 'a');
      page
        ..add(_Operation(page, {_title: 't1'}, 'a'))
        ..refuse(0)
        ..add(unreadable)
        ..add(_Save(page, {_title: 't2'}));
      expect(operations.statusOf('a').event, same(unreadable));
    }, mode: const Keyed());

    _test('takes back the values of all its failed saves', (page) {
      page
        ..add(_Operation(page, {_title: 't1'}, 'a'))
        ..refuse(0)
        ..add(_Save(page, {_hours: 'h1', _title: 't2'}, concurrencyKey: 'a'))
        ..refuse(1);
      expect(page.screen, containsPair(_title, 't1'));
      expect(page.manager.operations.dismissKey('a'), isTrue);
      expect(page.screen, containsPair(_title, 't0'));
      expect(page.ledger.isEmpty, isTrue);
    }, mode: const Keyed());

    _test('is not sent when it is canceled as it starts', (page) {
      final operations = page.manager.operations;
      operations.addKeyListener('a', () {
        if (operations.statusOf('a').status == OperationStatus.running) {
          operations.cancelKey('a');
        }
      });
      page.add(_Operation(page, {_title: 't1'}, 'a'));
      expect(page.calls, isEmpty);
      expect(page.screen, containsPair(_title, 't0'));
      expect(operations.statusOf('a').status, OperationStatus.idle);
    }, mode: const Keyed());

    _test(
      'that is tried again is not told to have failed before it is queued',
      (
        page,
      ) {
        final operations = page.manager.operations;
        page
          ..add(_Operation(page, {_title: 't1', _hours: 'h1'}, 'a'))
          ..refuse(0)
          ..add(_Operation(page, {_title: 't2'}, 'a'))
          ..refuse(1);
        final heard = <OperationStatus>[];
        operations.addKeyListener(
          'a',
          () => heard.add(operations.statusOf('a').status),
        );
        unawaited(Future<Object?>.value(operations.retryKey('a')));
        page.clock.elapse(Duration.zero);
        expect(heard, [OperationStatus.queued, OperationStatus.running]);
      },
      mode: const Keyed(),
    );

    test('of many values looks at one of them when that one changes', () {
      int looksFor(int rows) {
        var looks = 0;
        fakeAsync((clock) {
          final page = _Page(
            clock,
            mode: const Keyed(),
            scopeOf: (cell) {
              looks++;
              return cell.$1;
            },
          );
          final cells = [for (var i = 0; i < rows; i++) ('$i', 'title')];
          page.screen.addAll({for (final cell in cells) cell: 'old'});
          final operations = page.manager.operations;
          page
            ..add(
              _Operation(page, {for (final cell in cells) cell: 'new'}, 'a'),
            )
            ..refuse(0);
          looks = 0;
          for (final cell in cells) {
            expect(operations.hasErrorFor('a'), isTrue);
            operations.changeLedger(page.ledger, [cell], () {
              page.screen[cell] = page.ledger.rebase(cell, 'new');
            });
          }
          expect(operations.hasFailed, isFalse);
          page.manager.dispose();
        });
        return looks;
      }

      expect(looksFor(400), 4 * looksFor(100));
    });

    _test('leaves the refused value of a later one', (page) {
      page
        ..add(_Operation(page, {_title: 't1', _hours: 'h1'}, 'a'))
        ..refuse(0)
        ..add(_Operation(page, {_title: 't2'}, 'b'))
        ..refuse(1);
      expect(page.manager.operations.dismissKey('a'), isTrue);
      expect(page.screen, {_title: 't2', _hours: 'h0', _other: 'o0'});
      expect(page.manager.operations.hasErrorFor('b'), isTrue);
    }, mode: const Keyed());
  });

  group('KeyConflictPolicy', () {
    _test('supersede replaces a save only as a whole', (page) {
      final both = _Save(page, {_title: 't1', _hours: 'h1'});
      final title = _Save(page, {_title: 't2'});
      page
        ..add(_Save(page, {_other: 'o1'}))
        ..add(both)
        ..add(title)
        ..add(
          _Save(
            page,
            {_title: 't3'},
            conflictPolicy: KeyConflictPolicy.supersede,
          ),
        );
      expect(title.state, isA<EventCancel>());
      expect(both.state, isA<EventStart>());
      page
        ..store(1)
        ..store(2);
      expect(page.sent.skip(1), [
        {_title: 't1', _hours: 'h1'},
        {_title: 't3'},
      ]);
      expect(title.told, isEmpty);
      expect(page.screen, {_title: 't3', _hours: 'h1', _other: 'o1'});
    });

    _test('drop leaves the value to the save under way', (page) {
      page
        ..add(_Save(page, {_title: 't1'}))
        ..add(
          _Save(
            page,
            {_title: 't2', _other: 'o2'},
            conflictPolicy: KeyConflictPolicy.drop,
          ),
        )
        ..store(0);
      expect(page.calls, hasLength(1));
      expect(page.screen, {_title: 't1', _hours: 'h0', _other: 'o0'});
    });

    _test('drop looks at what a retry still has to save', (page) {
      page
        ..add(
          _Save(
            page,
            {_title: 't1', _hours: 'h1'},
            conflictPolicy: KeyConflictPolicy.drop,
            keepsFailure: true,
          ),
        )
        ..refuse(0)
        ..add(_Save(page, {_title: 't2'}))
        ..retry()
        ..store(1);
      expect(page.sent.last, {_hours: 'h1'});
    });

    for (final policy in KeyConflictPolicy.values) {
      _test('${policy.name} reports values that cannot be read', (page) {
        page.add(_Unreadable(page, conflictPolicy: policy));
        expect(page.errors.single.error, isFormatException);
        expect(page.calls, isEmpty);
      });
    }
  });

  group('in a batch', () {
    BatchEvent<void, _Save> batch(
      _Page page,
      List<Map<_Cell, String>> values, {
      bool concurrent = true,
    }) => BatchEvent<void, _Save>(
      [for (final values in values) _Save(page, values)],
      concurrent: concurrent,
      eagerError: false,
    );

    _test('come before a save that is added by who hears of the first', (
      page,
    ) {
      final operations = page.manager.operations;
      _Save? added;
      operations.addKeyListener('a', () {
        if (added == null) page.add(added = _Save(page, {_title: 't3'}));
      });
      page.add(
        BatchEvent<void, _Save>([
          _Operation(page, {_title: 't1'}, 'a'),
          _Save(page, {_title: 't2'}),
        ]),
      );
      for (var i = 0; i < 3; i++) {
        page.store(i);
      }
      expect(page.sent.map((values) => values[_title]), ['t1', 't2', 't3']);
      expect(page.screen, containsPair(_title, 't3'));
    });

    _test('that runs all at once, the saves of a row take turns', (page) {
      page.add(
        batch(page, [
          {_title: 't1'},
          {_other: 'o1'},
          {_title: 't2'},
        ]),
      );
      expect(page.sent, [
        {_title: 't1'},
        {_other: 'o1'},
      ]);
      page.store(0);
      expect(page.sent.last, {_title: 't2'});
      page
        ..refuse(2)
        ..store(1);
      expect(page.screen, {_title: 't1', _hours: 'h0', _other: 'o1'});
      expect(page.errors, hasLength(1));
    });

    _test('all values show at once, and only what failed is tried again', (
      page,
    ) {
      page.add(
        batch(page, [
          {_title: 't1'},
          {_other: 'o1'},
        ], concurrent: false),
      );
      expect(page.screen, {_title: 't1', _hours: 'h0', _other: 'o1'});
      page
        ..refuse(0)
        ..store(1);
      expect(page.screen, {_title: 't0', _hours: 'h0', _other: 'o1'});
      page
        ..retry()
        ..store(2);
      expect(page.sent.last, {_title: 't1'});
      expect(page.screen, {_title: 't1', _hours: 'h0', _other: 'o1'});
    });

    _test('a save that comes later waits for those of its row only', (page) {
      page
        ..add(
          batch(page, [
            {_title: 't1'},
            {_other: 'o1'},
          ]),
        )
        ..add(_Save(page, {_title: 't2'}));
      expect(page.calls, hasLength(2));
      page.store(0);
      expect(page.sent.last, {_title: 't2'});
      expect(page.calls[1].reply.isCompleted, isFalse);
    });

    for (final mode in [const Concurrent(), const Keyed()]) {
      _test('that runs again, a save waits for the one on its way: $mode', (
        page,
      ) {
        page
          ..add(
            _RetriedBatch([
              _Save(page, {_title: 't1'}),
            ]),
          )
          ..refuse(0)
          ..add(_Save(page, {_hours: 'h2'}))
          ..clock.elapse(const Duration(seconds: 1));
        expect(page.sent, [
          {_title: 't1'},
          {_hours: 'h2'},
        ]);
        page.store(1);
        expect(page.sent.last, {_title: 't1'});
        page
          ..add(_Save(page, {_hours: 'h3'}))
          ..store(2);
        expect(page.sent.last, {_hours: 'h3'});
        expect(page.calls, hasLength(4));
      }, mode: mode);
    }

    _test('that fails at the first error, no waiting save starts any more', (
      page,
    ) {
      final saves = [
        _Save(page, {_title: 't1'}),
        _Save(page, {_hours: 'h1'}),
        _Save(page, {_other: 'o1'}),
      ];
      page
        ..add(BatchEvent<void, _Save>(saves, concurrent: true))
        ..refuse(0);
      expect(page.sent, [
        {_title: 't1'},
        {_other: 'o1'},
      ]);
      expect(saves[1].state, isA<EventCancel>());
      final error = page.errors.single as BatchError<void, _Save>;
      expect(error.events, saves.take(2));
      page
        ..store(1)
        ..retry()
        ..store(2)
        ..store(3);
      expect(page.screen, {_title: 't1', _hours: 'h1', _other: 'o1'});
    });

    for (final concurrent in [true, false]) {
      _test('that is tried again, a canceled save stays canceled: '
          '${concurrent ? 'all at once' : 'one by one'}', (page) {
        final canceled = _Save(page, {_hours: 'h1'});
        page
          ..add(
            BatchEvent<void, _Save>([
              _Save(page, {_title: 't1'}),
              canceled,
              _Save(page, {_hours: 'h2'}),
            ], concurrent: concurrent),
          )
          ..clock.elapse(Duration.zero);
        canceled.cancel();
        page.refuse(0);
        final error = page.errors.single as BatchError<void, _Save>;
        expect(error.events.map((event) => event.values), [
          {_title: 't1'},
          {_hours: 'h2'},
        ]);
        page
          ..retry()
          ..store(1)
          ..store(2);
        expect(page.sent.skip(1), [
          {_title: 't1'},
          {_hours: 'h2'},
        ]);
      });
    }

    _test('that is tried again, a save that was canceled as the batch failed '
        'stays canceled', (page) {
      final failed = _Save(page, {_title: 't1'}, breaks: true);
      final canceled = _Save(page, {_hours: 'h1'});
      unawaited(
        Future<Object?>.value(
          page.manager.addEventToQueue(
            BatchEvent<void, _Save>([
              failed,
              canceled,
            ]),
            onError: page.errors.add,
          ),
        ),
      );
      canceled.cancel();
      page
        ..clock.elapse(Duration.zero)
        ..add(_Save(page, {_hours: 'h2'}))
        ..store(0);
      failed.breaks = false;
      page
        ..retry()
        ..store(1);
      expect(page.sent, [
        {_hours: 'h2'},
        {_title: 't1'},
      ]);
      expect(page.screen, {_title: 't1', _hours: 'h2', _other: 'o0'});
    });

    _test('that fails names a save once, and none that had nothing to save', (
      page,
    ) {
      final unreadable = _Unreadable(page);
      page.add(
        BatchEvent<void, _Save>([
          _Save(page, {}),
          unreadable,
        ], concurrent: true),
      );
      final error = page.errors.single as BatchError<void, _Save>;
      expect(error.pendingEvents.single.event, same(unreadable));
      expect(error.pendingEvents.single.error, isNotNull);
    });

    _test('that has a waiting save twice, it is sent once', (page) {
      final save = _Save(page, {_hours: 'h1'});
      page
        ..add(
          BatchEvent<void, _Save>([
            _Save(page, {_title: 't1'}),
            save,
            save,
          ], concurrent: true),
        )
        ..store(0)
        ..store(1);
      expect(page.calls, hasLength(2));
      expect(page.errors, isEmpty);
    });

    _test('that runs again, it goes before a save that has not started', (
      page,
    ) {
      page
        ..add(
          _RetriedBatch([
            _Save(page, {_title: 't1'}),
          ]),
        )
        ..add(_Save(page, {_other: 'o1'}))
        ..refuse(0)
        ..add(_Save(page, {_hours: 'h2'}))
        ..clock.elapse(const Duration(seconds: 1));
      expect(page.sent.skip(2), [
        {_title: 't1'},
      ]);
      page.store(1);
      expect(page.calls, hasLength(3));
      page.store(2);
      expect(page.sent.last, {_hours: 'h2'});
    }, mode: const Concurrent(maxConcurrency: 2));

    _test('that fails, what it never sent has failed as well', (page) {
      page
        ..add(
          BatchEvent<void, _Save>([
            _Save(page, {_title: 't1'}),
            _Save(page, {_hours: 'h1', _other: 'o1'}),
          ]),
        )
        ..refuse(0);
      expect(page.screen, {_title: 't0', _hours: 'h0', _other: 'o0'});
      expect(page.ledger[_hours]!.failure, isNotNull);
      page
        ..add(_Save(page, {_hours: 'h2'}))
        ..store(1)
        ..retry()
        ..store(2)
        ..store(3);
      expect(page.sent.skip(2), [
        {_title: 't1'},
        {_other: 'o1'},
      ]);
      expect(page.screen, {_title: 't1', _hours: 'h2', _other: 'o1'});
    });

    _test('that was stored since is not sent again when the batch that failed '
        'with it is', (page) {
      final save = _Save(page, {_title: 't1'});
      page
        ..add(BatchEvent<void, _Save>([save]))
        ..refuse(0);
      final batchError = page.errors.single;
      page
        ..add(save)
        ..store(1)
        ..add(_Save(page, {_title: 't2'}))
        ..store(2);
      unawaited(Future<void>.value(batchError.onRetry?.call()));
      page.clock.flushMicrotasks();
      expect(page.sent, hasLength(3));
      expect(save.state, isA<EventCancel>());
      expect(page.screen[_title], 't2');
    });

    _test('that is tried again, what was stored after all is not sent again', (
      page,
    ) {
      page
        ..add(
          BatchEvent<void, _Save>([
            _Save(page, {_title: 't1'}, timeout: const Duration(seconds: 1)),
          ]),
        )
        ..clock.elapse(const Duration(seconds: 2))
        ..store(0)
        ..add(_Save(page, {_title: 't2'}))
        ..store(1)
        ..retry();
      expect(page.calls, hasLength(2));
      expect(page.screen, containsPair(_title, 't2'));
    });

    _test('that is tried again, a value from after it stays', (page) {
      page
        ..add(
          batch(page, [
            {_title: 't1'},
            {_other: 'o1'},
          ]),
        )
        ..refuse(0)
        ..refuse(1)
        ..add(_Save(page, {_title: 't2'}))
        ..store(2)
        ..retry();
      expect(page.sent.skip(3), [
        {_other: 'o1'},
      ]);
      page.store(3);
      expect(page.screen, {_title: 't2', _hours: 'h0', _other: 'o1'});
    });
  });
}

/// A turn on the fake clock: in a browser the default one is no timer.
void Function() _timerTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;
