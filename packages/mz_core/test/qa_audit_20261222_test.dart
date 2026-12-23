import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/logging_io.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

// API-4 check: declaring local Listenable and ValueListenable types MUST NOT
// collide with package:mz_core/mz_core.dart (which exports MzListenable and
// MzValueListenable instead of bare Listenable/ValueListenable).
abstract interface class Listenable {}

abstract interface class ValueListenable<T> extends Listenable {}

class _FnEvent extends BaseEvent<int> {
  _FnEvent(
    this._fn, {
    super.debugKey,
    this.eventTimeout,
    this.eventPriority = 0,
    this.eventRetry,
    this.releaseOnTimeout = false,
    this.releaseOnCancel = false,
  });

  final FutureOr<Object?> Function(EventManager<int> manager) _fn;
  final Duration? eventTimeout;
  final int eventPriority;
  final RetryPolicy? eventRetry;
  final bool releaseOnTimeout;
  final bool releaseOnCancel;

  @override
  Duration? get timeout => eventTimeout;

  @override
  int get priority => eventPriority;

  @override
  RetryPolicy? get retryPolicy => eventRetry;

  @override
  bool get releaseSlotOnTimeout => releaseOnTimeout;

  @override
  bool get releaseSlotOnCancel => releaseOnCancel;

  @override
  FutureOr<Object?> buildAction(EventManager<int> manager) => _fn(manager);
}

class _RenameEvent extends OptimisticEvent<int> {
  _RenameEvent(
    this.items,
    this.next,
    this.save, {
    super.token,
    this.eventTimeout,
  });

  final Map<String, String?> items;
  final String next;
  final Future<void> Function() save;
  final Duration? eventTimeout;

  @override
  Object get concurrencyKey => 'id';

  @override
  Duration? get timeout => eventTimeout;

  @override
  Object? applyOptimistic(EventManager<int> manager) {
    final prev = items['id'];
    items['id'] = next;
    return prev;
  }

  @override
  Future<void> commit(EventManager<int> manager) => save();

  @override
  void rollback(EventManager<int> manager, Object? snapshot, BaseError error) {
    items['id'] = snapshot as String?;
  }
}

class _SetTitleEvent extends UndoableEvent<int> {
  _SetTitleEvent(
    this.doc,
    this.next, {
    this.eventRetry,
    this.failFirst = 0,
  });

  final Map<String, String> doc;
  final String next;
  final RetryPolicy? eventRetry;
  int failFirst;
  String? prev;

  @override
  RetryPolicy? get retryPolicy => eventRetry;

  @override
  void captureState(EventManager<int> manager) => prev = doc['t'];

  @override
  FutureOr<Object?> buildAction(EventManager<int> manager) {
    doc['t'] = next;
    if (failFirst-- > 0) throw StateError('flaky');
    return null;
  }

  @override
  FutureOr<void> undo(EventManager<int> manager) {
    doc['t'] = prev!;
  }
}

class _AsyncToggleEvent extends UndoableEvent<int> {
  _AsyncToggleEvent(this.log, this.id);

  final List<String> log;
  final String id;

  @override
  void captureState(EventManager<int> manager) {}

  @override
  FutureOr<Object?> buildAction(EventManager<int> manager) async {
    await Future<void>.delayed(Duration.zero);
    log.add('do$id');
    return null;
  }

  @override
  FutureOr<void> undo(EventManager<int> manager) async {
    await Future<void>.delayed(Duration.zero);
    log.add('undo$id');
  }
}

enum _SampleEnum { alpha }

void main() {
  group('CLH-1: OptimisticEvent retry after rollback', () {
    test(
      'operations.retryKey re-applies optimistic change after rollback',
      () async {
        final items = <String, String?>{'id': 'old'};
        var attempts = 0;
        final manager = EventManager<int>(mode: const Keyed());
        addTearDown(manager.disposeAsync);
        BaseError? err;
        await manager.enqueue(
          _RenameEvent(items, 'new', () async {
            if (attempts++ == 0) throw StateError('offline');
          }),
          onError: (e) => err = e,
        );
        expect(items['id'], 'old');
        expect(err, isNotNull);

        await manager.operations.retryKey('id');
        expect(attempts, 2);
        expect(manager.operations.hasErrorFor('id'), isFalse);
        expect(items['id'], 'new');
      },
    );

    test(
      'BaseError.onRetry re-applies optimistic change after rollback',
      () async {
        final items = <String, String?>{'id': 'old'};
        var attempts = 0;
        BaseError? err;
        final manager = EventManager<int>();
        addTearDown(manager.disposeAsync);
        await manager.enqueue(
          _RenameEvent(items, 'new', () async {
            if (attempts++ == 0) throw StateError('offline');
          }),
          onError: (e) => err = e,
        );
        expect(items['id'], 'old');
        expect(err?.onRetry, isNotNull);

        await err!.onRetry!();
        expect(attempts, 2);
        expect(items['id'], 'new');
      },
    );
  });

  group('CLH-2: OptimisticEvent rollback on cancel and timeout', () {
    test(
      'cancelling an applied optimistic event rolls back local state',
      () async {
        final items = <String, String?>{'id': 'old'};
        final manager = EventManager<int>(mode: const Keyed());
        addTearDown(manager.dispose);
        final completer = Completer<void>();
        final event = _RenameEvent(items, 'new', () => completer.future);
        unawaited(Future<Object?>.value(manager.enqueue(event)));
        await Future<void>.delayed(Duration.zero);
        expect(items['id'], 'new');

        event.cancel(reason: 'user');
        await Future<void>.delayed(Duration.zero);
        expect(items['id'], 'old');
        expect(event.isOptimisticApplied, isFalse);
        completer.complete();
      },
    );

    test('cancelling via EventToken rolls back optimistic state', () async {
      final items = <String, String?>{'id': 'old'};
      final manager = EventManager<int>(mode: const Keyed());
      addTearDown(manager.dispose);
      final token = EventToken();
      final completer = Completer<void>();
      final event = _RenameEvent(
        items,
        'new',
        () => completer.future,
        token: token,
      );
      unawaited(Future<Object?>.value(manager.enqueue(event)));
      await Future<void>.delayed(Duration.zero);
      expect(items['id'], 'new');

      token.cancel(reason: 'navigated away');
      await Future<void>.delayed(Duration.zero);
      expect(items['id'], 'old');
      completer.complete();
    });

    test('timed-out optimistic save rolls back local state', () {
      fakeAsync((clock) {
        final items = <String, String?>{'id': 'old'};
        final manager = EventManager<int>(mode: const Keyed());
        final event = _RenameEvent(
          items,
          'new',
          () => Completer<void>().future,
          eventTimeout: const Duration(seconds: 5),
        );
        unawaited(Future<Object?>.value(manager.enqueue(event)));
        expect(items['id'], 'new');
        clock.elapse(const Duration(seconds: 6));
        expect(items['id'], 'old');
        expect(event.isOptimisticApplied, isFalse);
        manager.dispose();
      });
    });
  });

  group(
    'CLH-3 / CV-4: Keyed supersede + OptimisticEvent baseline snapshot',
    () {
      test(
        'two overlapping failed edits roll back to confirmed baseline v0',
        () async {
          final items = <String, String?>{'id': 'v0'};
          final c1 = Completer<void>();
          final c2 = Completer<void>();
          final manager = EventManager<int>(
            mode: const Keyed(defaultConflict: KeyConflictPolicy.supersede),
          );
          addTearDown(manager.disposeAsync);

          final f1 = Future<Object?>.value(
            manager.enqueue(
              _RenameEvent(items, 'v1', () => c1.future),
              onError: (_) {},
            ),
          );
          await Future<void>.delayed(Duration.zero);
          final f2 = Future<Object?>.value(
            manager.enqueue(
              _RenameEvent(items, 'v2', () => c2.future),
              onError: (_) {},
            ),
          );
          await Future<void>.delayed(Duration.zero);
          expect(items['id'], 'v2');

          c1.completeError(StateError('x'));
          await f1;
          expect(items['id'], 'v2');

          c2.completeError(StateError('y'));
          await f2;
          expect(items['id'], 'v0');
        },
      );

      test(
        'three chained supersedes preserve null baseline snapshot',
        () async {
          final items = <String, String?>{'id': null};
          final c1 = Completer<void>();
          final c2 = Completer<void>();
          final c3 = Completer<void>();
          final manager = EventManager<int>(
            mode: const Keyed(defaultConflict: KeyConflictPolicy.supersede),
          );
          addTearDown(manager.disposeAsync);

          final f1 = Future<Object?>.value(
            manager.enqueue(_RenameEvent(items, 'v1', () => c1.future)),
          );
          final f2 = Future<Object?>.value(
            manager.enqueue(_RenameEvent(items, 'v2', () => c2.future)),
          );
          final f3 = Future<Object?>.value(
            manager.enqueue(
              _RenameEvent(items, 'v3', () => c3.future),
              onError: (_) {},
            ),
          );
          expect(items['id'], 'v3');
          c1.completeError(StateError('e1'));
          c2.completeError(StateError('e2'));
          c3.completeError(StateError('e3'));
          await Future.wait([f1, f2, f3]);
          expect(items['id'], isNull);
        },
      );
    },
  );

  group('CLH-4: UndoableEvent captureState runs only on attempt 1', () {
    test('undo after an automatic retry restores the original value', () async {
      final doc = {'t': 'original'};
      final undo = UndoRedoManager<int>();
      final manager = EventManager<int>(undoManager: undo);
      addTearDown(() async {
        await manager.disposeAsync();
        undo.dispose();
      });

      await manager.enqueue(
        _SetTitleEvent(
          doc,
          'new',
          failFirst: 1,
          eventRetry: const RetryPolicy(
            maxAttempts: 3,
            backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
          ),
        ),
      );
      expect(doc['t'], 'new');
      expect(undo.undoCount, 1);
      await undo.undo(manager);
      expect(doc['t'], 'original');
    });
  });

  group('CLH-5: JsonOutput resilient metadata & EventLogger + JsonOutput', () {
    test(
      'EventLogger + JsonOutput logs failed event without dropping',
      () async {
        final out = <String>[];
        await runZoned(
          () async {
            final logger = EventLogger<int>(output: const JsonOutput());
            final manager = EventManager<int>(logger: logger);
            await manager.enqueue(
              _FnEvent(
                (_) async => throw StateError('payment declined'),
                debugKey: 'pay',
              ),
              onError: (_) {},
            );
            await Future<void>.delayed(const Duration(milliseconds: 20));
            manager.dispose();
            logger.dispose();
          },
          zoneSpecification: ZoneSpecification(
            print: (_, _, _, s) => out.add(s),
          ),
        );
        final joined = out.join('\n');
        expect(joined, contains('payment declined'));
        expect(joined, isNot(contains('[MZLogger] Error')));
        expect(() => out.map(jsonDecode).toList(), returnsNormally);
      },
    );

    test('EventLogger + JsonOutput logs custom non-JSON result', () async {
      final out = <String>[];
      await runZoned(
        () async {
          final logger = EventLogger<int>(output: const JsonOutput());
          final manager = EventManager<int>(logger: logger);
          await manager.enqueue(
            _FnEvent((_) async => DateTime.utc(2026), debugKey: 'load'),
          );
          await Future<void>.delayed(const Duration(milliseconds: 20));
          manager.dispose();
          logger.dispose();
        },
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, s) => out.add(s),
        ),
      );
      final joined = out.join('\n');
      expect(joined, isNot(contains('[MZLogger] Error')));
      expect(joined, contains('2026-01-01'));
    });

    for (final (label, value) in <(String, Object)>[
      ('DateTime', DateTime.utc(2026)),
      ('Uri', Uri.parse('https://example.com/a')),
      ('Duration', const Duration(seconds: 1)),
      ('Enum', _SampleEnum.alpha),
      ('NaN', double.nan),
      ('Infinity', double.infinity),
      ('Object', Object()),
    ]) {
      test('JsonOutput writes valid JSON for $label metadata', () {
        for (final pretty in [false, true]) {
          final lines = <String>[];
          final errs = <Object>[];
          final logger = MZLogger(
            output: JsonOutput(prettyPrint: pretty, writer: lines.add),
            onError: (e, _) => errs.add(e),
          );
          addTearDown(logger.dispose);
          logger.error('charge failed', metadata: {'v': value});
          expect(errs, isEmpty, reason: 'pretty=$pretty');
          expect(lines, hasLength(1), reason: 'pretty=$pretty');
          expect(() => jsonDecode(lines.single), returnsNormally);
        }
      });
    }
  });

  group('API-4: MzListenable aliases & no nonexistent mz_core_flutter', () {
    test('Controller implements MzListenable and ValueController '
        'MzValueListenable', () {
      final vc = ValueController<int>(42);
      addTearDown(vc.dispose);
      final MzListenable l = vc;
      final MzValueListenable<int> vl = vc;
      expect(l, same(vc));
      expect(vl.value, 42);
      // Local Listenable / ValueListenable declarations at top of file prove
      // mz_core.dart does not export colliding bare names.
      expect(Listenable, isNot(equals(MzListenable)));
    });

    test('docs do not reference nonexistent mz_core_flutter', () {
      for (final path in ['README.md', 'example/README.md', 'SOURCE.md']) {
        final content = File(path).readAsStringSync();
        expect(
          content,
          isNot(contains('mz_core_flutter')),
          reason: '$path must not point users to nonexistent mz_core_flutter',
        );
      }
    });
  });

  group('CLH-6: LogFormatter.formatEntry includes name, id, metadata', () {
    test('ConsoleOutput preserves name, id, and metadata', () {
      final out = <String>[];
      runZoned(
        () {
          MZLogger()
            ..logEntry(
              LogEntry(
                id: 'evt-99',
                name: 'Billing',
                level: LogLevel.error,
                timestamp: DateTime.utc(2026),
                message: 'charge failed',
                metadata: const {'orderId': 4711},
              ),
            )
            ..dispose();
        },
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, s) => out.add(s),
        ),
      );
      final text = out.join('\n');
      expect(text, contains('Billing'));
      expect(text, contains('evt-99'));
      expect(text, contains('charge failed'));
      expect(text, contains('4711'));
    });

    test('RotatingFileOutput README example writes metadata port', () async {
      final dir = Directory.systemTemp.createTempSync('clh6_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final output = RotatingFileOutput('${dir.path}/app.log');
      final logger = MZLogger(output: output)
        ..info('Server started', name: 'Http', metadata: {'port': 8080});
      await output.flush();
      await output.dispose();
      logger.dispose();
      final content = File('${dir.path}/app.log').readAsStringSync();
      expect(content, contains('Http'));
      expect(content, contains('8080'));
    });
  });

  group('CLH-7: Unobserved event failure is reported', () {
    test(
      'failure with no observer reaches BaseError.onError, not the zone',
      () async {
        final uncaught = <Object>[];
        final reported = <BaseError>[];
        BaseError.onError = (_, error) => reported.add(error);
        addTearDown(() => BaseError.onError = BaseError.presentError);
        await runZonedGuarded(
          () async {
            final manager = EventManager<int>();
            await manager.enqueue(
              _FnEvent((_) async => throw StateError('lost')),
            );
            await Future<void>.delayed(const Duration(milliseconds: 5));
            manager.dispose();
          },
          (e, _) => uncaught.add(e),
        );
        expect(uncaught, isEmpty);
        expect(reported.single.toString(), contains('lost'));
      },
    );

    test('failure with onError does NOT trigger uncaught zone error', () async {
      final uncaught = <Object>[];
      BaseError? observed;
      await runZonedGuarded(
        () async {
          final manager = EventManager<int>();
          await manager.enqueue(
            _FnEvent((_) async => throw StateError('handled')),
            onError: (e) => observed = e,
          );
          await Future<void>.delayed(const Duration(milliseconds: 5));
          manager.dispose();
        },
        (e, _) => uncaught.add(e),
      );
      expect(observed, isNotNull);
      expect(uncaught, isEmpty);
    });
  });

  group('CLH-8: Async undo concurrency with queueOperations', () {
    test('edit enqueued during async undo runs instead of failing', () async {
      final log = <String>[];
      final undo = UndoRedoManager<int>(queueOperations: true);
      final manager = EventManager<int>(undoManager: undo);
      addTearDown(() async {
        await manager.disposeAsync();
        undo.dispose();
      });

      await manager.enqueue(_AsyncToggleEvent(log, 'A'));
      final undoFuture = undo.undo(manager);
      BaseError? err;
      await manager.enqueue(
        _AsyncToggleEvent(log, 'B'),
        onError: (e) => err = e,
      );
      expect(await undoFuture, 1);
      expect(err, isNull);
      expect(log, containsAllInOrder(['doA', 'undoA', 'doB']));
    });

    test('two rapid undo() calls undo two actions sequentially', () async {
      final log = <String>[];
      final undo = UndoRedoManager<int>(queueOperations: true);
      final manager = EventManager<int>(undoManager: undo);
      addTearDown(() async {
        await manager.disposeAsync();
        undo.dispose();
      });

      for (final id in ['A', 'B', 'C']) {
        await manager.enqueue(_AsyncToggleEvent(log, id));
      }
      log.clear();
      final results = await Future.wait([
        undo.undo(manager),
        undo.undo(manager),
      ]);
      expect(results, [1, 1]);
      expect(log, ['undoC', 'undoB']);
    });
  });

  group('CLH-9: Linear scaling for plain listeners and priority enqueue', () {
    test('plain listener registration scales linearly (not O(n^2))', () {
      int bestMicros(int n) {
        final fns = [for (var i = 0; i < n; i++) () {}];
        var best = 1 << 60;
        for (var r = 0; r < 5; r++) {
          final c = Controller();
          final sw = Stopwatch()..start();
          fns.forEach(c.addListener);
          final elapsed = sw.elapsedMicroseconds;
          if (elapsed < best) best = elapsed;
          c.dispose();
        }
        return best;
      }

      final t1k = bestMicros(1000);
      final t4k = bestMicros(4000);
      expect(
        t4k / max(t1k, 1),
        lessThan(8),
        reason: '1k=${t1k}us 4k=${t4k}us ratio=${t4k / max(t1k, 1)}',
      );
    });

    test('mixed-priority enqueue scales linearly (not O(n^2))', () {
      int bestMicros(int n) {
        var best = 1 << 60;
        for (var r = 0; r < 3; r++) {
          final m = EventManager<int>()..pauseEvents();
          final sw = Stopwatch()..start();
          for (var i = 0; i < n; i++) {
            unawaited(
              Future<Object?>.value(
                m.enqueue(_FnEvent((_) => null, eventPriority: i % 7)),
              ),
            );
          }
          final elapsed = sw.elapsedMicroseconds;
          if (elapsed < best) best = elapsed;
          m.dispose();
        }
        return best;
      }

      final t1k = bestMicros(1000);
      final t4k = bestMicros(4000);
      expect(
        t4k / max(t1k, 1),
        lessThan(8),
        reason: '1k=${t1k}us 4k=${t4k}us ratio=${t4k / max(t1k, 1)}',
      );
    });
  });

  group('CLH-10: Opt-in slot release on timeout and cancel', () {
    test('releaseSlotOnTimeout unblocks sequential queue on hung action', () {
      fakeAsync((clock) {
        final manager = EventManager<int>();
        final hung = _FnEvent(
          (_) => Completer<void>().future,
          eventTimeout: const Duration(seconds: 1),
          releaseOnTimeout: true,
        );
        var ran = false;
        unawaited(Future<Object?>.value(manager.enqueue(hung)));
        unawaited(
          Future<Object?>.value(manager.enqueue(_FnEvent((_) => ran = true))),
        );
        clock.elapse(const Duration(seconds: 5));
        expect(hung.state, isA<EventCancel>());
        expect(ran, isTrue);
        manager.dispose();
      });
    });

    test(
      'releaseSlotOnCancel unblocks sequential queue on cancelled hung action',
      () {
        fakeAsync((clock) {
          final manager = EventManager<int>();
          final hung = _FnEvent(
            (_) => Completer<void>().future,
            releaseOnCancel: true,
          );
          var ran = false;
          unawaited(Future<Object?>.value(manager.enqueue(hung)));
          unawaited(
            Future<Object?>.value(manager.enqueue(_FnEvent((_) => ran = true))),
          );
          clock.elapse(const Duration(seconds: 1));
          hung.cancel();
          clock.elapse(const Duration(seconds: 1));
          expect(ran, isTrue);
          manager.dispose();
        });
      },
    );

    test(
      'manager-level releaseSlotOnTimeout/Cancel unblocks default events',
      () {
        fakeAsync((clock) {
          final manager = EventManager<int>(
            releaseSlotOnTimeout: true,
            releaseSlotOnCancel: true,
          );
          final hung = _FnEvent(
            (_) => Completer<void>().future,
            eventTimeout: const Duration(seconds: 1),
          );
          var ran = false;
          unawaited(Future<Object?>.value(manager.enqueue(hung)));
          unawaited(
            Future<Object?>.value(manager.enqueue(_FnEvent((_) => ran = true))),
          );
          clock.elapse(const Duration(seconds: 5));
          expect(ran, isTrue);
          manager.dispose();
        });
      },
    );
  });

  group(
    'CLH-11: BatchEvent honors child retry, timeout, undo, listeners, token',
    () {
      test('batch honours child retry policy', () async {
        final manager = EventManager<int>();
        addTearDown(manager.disposeAsync);
        var attempts = 0;
        BaseError? err;
        await manager.enqueue(
          BatchEvent<int, _FnEvent>([
            _FnEvent(
              (_) {
                if (attempts++ == 0) throw StateError('transient');
                return 1;
              },
              eventRetry: const RetryPolicy(
                maxAttempts: 3,
                backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
              ),
            ),
          ]),
          onError: (e) => err = e,
        );
        expect(attempts, 2);
        expect(err, isNull);
      });

      test('batch honours child timeout', () {
        fakeAsync((clock) {
          final manager = EventManager<int>();
          final batch = BatchEvent<int, _FnEvent>([
            _FnEvent(
              (_) => Completer<void>().future,
              eventTimeout: const Duration(seconds: 1),
            ),
          ]);
          BaseError? err;
          unawaited(
            Future<Object?>.value(
              manager.enqueue(batch, onError: (e) => err = e),
            ),
          );
          clock.elapse(const Duration(seconds: 5));
          expect(batch.state, anyOf(isA<EventCancel>(), isA<EventError>()));
          expect(err, isNotNull);
          manager.dispose();
        });
      });

      test('batch of undoable events can be undone', () async {
        final doc = {'t': 'original'};
        final undo = UndoRedoManager<int>();
        final manager = EventManager<int>(undoManager: undo);
        addTearDown(() async {
          await manager.disposeAsync();
          undo.dispose();
        });

        await manager.enqueue(
          BatchEvent<int, _SetTitleEvent>([
            _SetTitleEvent(doc, 'a'),
            _SetTitleEvent(doc, 'b'),
          ]),
        );
        await Future<void>.delayed(Duration.zero);
        expect(doc['t'], 'b');
        expect(undo.canUndo, isTrue);
        await undo.undo(manager, count: 2);
        expect(doc['t'], 'original');
      });

      test('batch child listeners fire', () async {
        final manager = EventManager<int>();
        addTearDown(manager.disposeAsync);
        final child = _FnEvent((_) async => 3);
        Object? got;
        child.listen(onDone: (d) => got = d);
        await manager.enqueue(BatchEvent<int, _FnEvent>([child]));
        await Future<void>.delayed(Duration.zero);
        expect(got, 3);
      });

      test('BatchError.onRetry preserves token and debugKey', () async {
        final token = EventToken();
        var attempts = 0;
        BaseError? err;
        final manager = EventManager<int>();
        addTearDown(manager.disposeAsync);
        await manager.enqueue(
          BatchEvent<int, _FnEvent>(
            [
              _FnEvent((_) async {
                attempts++;
                if (attempts == 1) throw StateError('fail once');
                return 'ok';
              }),
            ],
            token: token,
            debugKey: 'batch-key',
          ),
          onError: (e) => err = e,
        );
        expect(attempts, 1);
        token.cancel();
        await err!.onRetry!();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(attempts, 1);
      });
    },
  );

  group('CLH-12: Re-entrant non-awaited enqueue works on Sequential', () {
    test('non-awaited re-entrant enqueue runs after parent finishes', () async {
      final manager = EventManager<int>();
      addTearDown(manager.disposeAsync);
      final log = <String>[];
      FutureOr<Object?>? childFuture;
      await manager.enqueue(
        _FnEvent((m) {
          log.add('parent');
          childFuture = m.enqueue(_FnEvent((_) => log.add('child')));
          return 'ok';
        }),
      );
      await childFuture;
      expect(log, ['parent', 'child']);
    });
  });

  group('CLH-13: RateLimited enforces true sliding window', () {
    test('never starts more than limit events in any sliding window', () {
      fakeAsync((clock) {
        final starts = <Duration>[];
        final manager = EventManager<int>(
          mode: const RateLimited(limit: 5, window: Duration(seconds: 1)),
          elapsedTime: () => clock.elapsed,
          batchStopwatch: Stopwatch(),
          turnScheduler: (cb) => Timer(Duration.zero, cb).cancel,
        );
        clock.elapse(const Duration(milliseconds: 100));
        unawaited(
          Future<Object?>.value(
            manager.enqueue(
              _FnEvent((_) {
                starts.add(clock.elapsed);
                return null;
              }),
            ),
          ),
        );
        clock.elapse(const Duration(milliseconds: 850));
        for (var i = 0; i < 20; i++) {
          unawaited(
            Future<Object?>.value(
              manager.enqueue(
                _FnEvent((_) {
                  starts.add(clock.elapsed);
                  return null;
                }),
              ),
            ),
          );
        }
        clock.elapse(const Duration(seconds: 10));
        expect(starts, hasLength(21));
        var worst = 0;
        for (final t in starts) {
          final count = starts
              .where((x) => x >= t && x < t + const Duration(seconds: 1))
              .length;
          if (count > worst) worst = count;
        }
        expect(worst, lessThanOrEqualTo(5), reason: 'starts=$starts');
        manager.dispose();
      });
    });
  });

  group(
    'CLH-14: MZLogger guards filter, observer, and group buffer limits',
    () {
      test(
        'throwing filter and observer route to onError without throwing',
        () {
          final errors = <Object>[];
          final l1 = MZLogger(
            output: JsonOutput(writer: (_) {}),
            filter: (_, _) => throw StateError('filter boom'),
            onError: (e, _) => errors.add(e),
          );
          addTearDown(l1.dispose);
          expect(() => l1.info('x'), returnsNormally);
          expect(errors, hasLength(1));

          final l2 = MZLogger(
            output: JsonOutput(writer: (_) {}),
            observer: (_, _) => throw StateError('observer boom'),
            onError: (e, _) => errors.add(e),
          );
          addTearDown(l2.dispose);
          expect(() => l2.info('y'), returnsNormally);
          expect(errors, hasLength(2));
        },
      );

      test(
        'exceeding group buffer limits routes to onError without throwing',
        () {
          final errors = <Object>[];
          final logger = MZLogger(
            output: JsonOutput(writer: (_) {}),
            maxEntriesPerGroup: 2,
            onError: (e, _) => errors.add(e),
          );
          addTearDown(logger.dispose);
          logger.startGroup(
            const LogGroup(id: 'g', title: 'g', description: ''),
          );
          expect(() {
            for (var i = 0; i < 5; i++) {
              logger.info('m$i', groupId: 'g');
            }
          }, returnsNormally);
          expect(errors, hasLength(3));
          expect(errors.every((e) => e is StateError), isTrue);
        },
      );
    },
  );

  group('CLH-15: QueuedLogOutput flush timer & transient recovery', () {
    test('recovers automatically after a transient failure', () async {
      var fail = true;
      final delivered = <LogEntry>[];
      final output = QueuedLogOutput(
        batchSize: 2,
        capacity: 8,
        writeBatch: (batch) async {
          if (fail) {
            fail = false;
            throw const SocketException('blip');
          }
          delivered.addAll(batch);
        },
        onError: (_, _) {},
      );
      final logger = MZLogger(output: output);
      addTearDown(logger.dispose);
      for (var i = 0; i < 40; i++) {
        logger.info('m$i');
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(delivered.length, greaterThan(20));
      await output.close();
    });

    test('delivers small batches via flushInterval without explicit flush', () {
      fakeAsync((clock) {
        final delivered = <LogEntry>[];
        final output = QueuedLogOutput(
          writeBatch: delivered.addAll,
          flushInterval: const Duration(seconds: 2),
        );
        final logger = MZLogger(output: output)..fatal('one');
        clock.elapse(const Duration(seconds: 3));
        expect(delivered, hasLength(1));
        unawaited(output.close());
        logger.dispose();
        clock.flushMicrotasks();
      });
    });
  });

  group('CLH-16: RotatingFileOutput parent dir & fatal/periodic flush', () {
    test('fatal entry reaches disk promptly without explicit flush', () async {
      final dir = Directory.systemTemp.createTempSync('clh16_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final output = RotatingFileOutput(
        '${dir.path}/app.log',
        flushInterval: const Duration(hours: 1),
      );
      final logger = MZLogger(output: output)..fatal('about to crash');
      final file = File('${dir.path}/app.log');
      bool isWritten() =>
          file.existsSync() &&
          file.readAsStringSync().contains('about to crash');
      final waited = Stopwatch()..start();
      while (!isWritten() && waited.elapsed < const Duration(seconds: 10)) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(isWritten(), isTrue);
      await output.dispose();
      logger.dispose();
    });

    test('creates missing parent directories recursively', () async {
      final dir = Directory.systemTemp.createTempSync('clh16_dir_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final output = RotatingFileOutput('${dir.path}/nested/logs/app.log');
      final logger = MZLogger(output: output)..info('hello');
      await output.flush();
      await output.dispose();
      logger.dispose();
      expect(
        File('${dir.path}/nested/logs/app.log').readAsStringSync(),
        contains('hello'),
      );
    });
  });

  group('CLH-17: Expired log groups emit late entries ungrouped', () {
    test('late entry for a timed-out group is not silently dropped', () {
      fakeAsync((clock) {
        final lines = <String>[];
        final logger = MZLogger(
          output: JsonOutput(prettyPrint: false, writer: lines.add),
        );
        unawaited(
          logger.group('sync', 'Sync', () async {
            await Future<void>.delayed(const Duration(minutes: 6));
            logger.fatal('sync corrupted db', groupId: 'sync');
          }),
        );
        clock.elapse(const Duration(minutes: 10));
        expect(lines.join('\n'), contains('sync corrupted db'));
        logger.dispose();
      });
    });
  });

  group('CLH-18: LogSanitizer = form, false positives, fixed-length mask', () {
    test(
      'masks password= and token= in text without leaking secret length',
      () {
        const sanitizer = LogSanitizer();
        final out1 = sanitizer.sanitizeText(
          'login password=hunter2 token=abc ok',
        );
        final out2 = sanitizer.sanitizeText(
          'login password=superlongsecretvalue ok',
        );
        expect(out1, isNot(contains('hunter2')));
        expect(out1, isNot(contains('abc')));
        expect(out2, isNot(contains('superlongsecretvalue')));
        // Fixed-length mask does not reveal secret length.
        expect(
          sanitizer.sanitizeJson({'password': 'a'})['password'],
          equals(
            sanitizer.sanitizeJson({
              'password': 'abcdefghijklmnop',
            })['password'],
          ),
        );
      },
    );

    test(
      'does not mask harmless fields like keyboardHeight, monkey, tokenCount',
      () {
        final lines = <String>[];
        final logger = MZLogger(
          output: JsonOutput(
            prettyPrint: false,
            writer: lines.add,
            sanitizer: const LogSanitizer(),
          ),
        );
        addTearDown(logger.dispose);
        logger.info(
          'Pressed key: Enter',
          metadata: const {
            'keyboardHeight': 200,
            'monkey': 'banana',
            'primaryKey': 'row-1',
            'tokenCount': 5,
            'apiKey': 'sk-live-secret',
            'access_token': 'tok-secret',
          },
        );
        final text = lines.single;
        expect(text, contains('200'));
        expect(text, contains('banana'));
        expect(text, contains('row-1'));
        expect(text, contains('5'));
        expect(text, contains('Enter'));
        expect(text, isNot(contains('sk-live-secret')));
        expect(text, isNot(contains('tok-secret')));
      },
    );
  });

  group('CLH-19: Throwing onChanged does not fail completed undo/redo', () {
    test('undo returns completed count even when onChanged throws', () async {
      final doc = <int>[1, 2];
      final uncaught = <Object>[];
      int? done;
      await runZonedGuarded(
        () async {
          final store = UndoHistoryStore<int>(
            maxEntries: 10,
            onChanged: () => throw StateError('listener boom'),
          );
          try {
            store.record(1);
          } on Object catch (_) {}
          try {
            store.record(2);
          } on Object catch (_) {}
          done = await store.undo(doc.remove);
        },
        (e, _) => uncaught.add(e),
      );
      expect(done, 1);
      expect(doc, [1]);
      expect(uncaught, isNotEmpty);
    });
  });

  group('CLH-20: Failed forceRefresh restores last good cached value', () {
    test(
      'failed forceRefresh retains previous value when cacheErrors is false',
      () async {
        final cache = MemoizationCache<String, int>(maxEntries: 10);
        addTearDown(cache.dispose);
        expect(await cache.run('k', () async => 1), 1);
        await expectLater(
          cache.run(
            'k',
            () async => throw StateError('offline'),
            forceRefresh: true,
          ),
          throwsStateError,
        );
        var ran = 0;
        final value = await cache.run('k', () async {
          ran++;
          return 2;
        });
        expect(value, 1);
        expect(ran, 0);
      },
    );
  });

  group('CLH-21: JsonOutput defaults produce valid JSON', () {
    test('const JsonOutput() emits valid JSON without ANSI escapes', () async {
      final out = <String>[];
      runZoned(
        () {
          MZLogger(output: const JsonOutput())
            ..info('hello', name: 'x')
            ..dispose();
        },
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, s) => out.add(s),
        ),
      );
      expect(out, isNotEmpty);
      expect(() => out.map(jsonDecode).toList(), returnsNormally);
    });
  });

  group('CLH-22: Re-enqueuing same UndoableEvent instance preserves undo', () {
    test(
      'same UndoableEvent enqueued twice still restores original state',
      () async {
        final doc = {'t': 'original'};
        final undo = UndoRedoManager<int>();
        final manager = EventManager<int>(undoManager: undo);
        addTearDown(() async {
          await manager.disposeAsync();
          undo.dispose();
        });

        final event = _SetTitleEvent(doc, 'new');
        await manager.enqueue(event);
        await manager.enqueue(event);
        await undo.undo(manager, count: 2);
        expect(doc['t'], 'original');
      },
    );
  });
}
