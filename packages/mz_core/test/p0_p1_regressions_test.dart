import 'dart:async';

import 'package:meta/meta.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

@immutable
class _KeyedItem {
  const _KeyedItem(this.id, this.tag);

  final int id;
  final String tag;

  @override
  bool operator ==(Object other) => other is _KeyedItem && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => '_KeyedItem($id, $tag)';
}

class _CountingUndoEvent extends UndoableEvent<List<String>> {
  _CountingUndoEvent(this.label);

  final String label;
  int captures = 0;
  int runs = 0;

  @override
  void captureState(EventManager<List<String>> manager) {
    captures++;
  }

  @override
  FutureOr<void> buildAction(EventManager<List<String>> manager) {
    runs++;
  }

  @override
  FutureOr<void> undo(EventManager<List<String>> manager) {}
}

class _SyncEvent extends BaseEvent<void> {
  _SyncEvent(this._fn);

  final FutureOr<Object?> Function() _fn;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => _fn();
}

void main() {
  group('7a. UndoHistoryStore.anyUndo & UndoRedoManager._containsInUndo', () {
    test('anyUndo inspects stack without mutating it', () async {
      final store = UndoHistoryStore<String>(maxEntries: 3)
        ..record('a')
        ..record('b')
        ..record('c');
      addTearDown(store.dispose);

      expect(store.anyUndo((e) => e == 'b'), isTrue);
      expect(store.anyUndo((e) => e == 'missing'), isFalse);
      expect(store.undoEntries, ['a', 'b', 'c']);

      // Evicting 'a' removes it from anyUndo.
      store.record('d');
      expect(store.anyUndo((e) => e == 'a'), isFalse);
      expect(store.anyUndo((e) => e == 'd'), isTrue);

      // Undoing 'd' moves it to redo so anyUndo no longer matches it.
      await store.undo((_) {});
      expect(store.anyUndo((e) => e == 'd'), isFalse);
      expect(store.anyUndo((e) => e == 'c'), isTrue);
    });

    test('re-running recorded UndoableEvent skips captureState only while '
        'present in undo stack', () async {
      final undo = UndoRedoManager<List<String>>(maxHistorySize: 2);
      final manager = EventManager<List<String>>(undoManager: undo);
      addTearDown(() {
        manager.dispose();
        undo.dispose();
      });

      final event = _CountingUndoEvent('e1');
      await manager.addEventToQueue(event);
      expect(event.captures, 1);
      expect(event.runs, 1);

      // Re-run while still in undo stack -> captureState skipped.
      await manager.addEventToQueue(event);
      expect(event.captures, 1);
      expect(event.runs, 2);

      // After clear(), event is no longer in undo -> captureState runs again.
      undo.clear();
      await manager.addEventToQueue(event);
      expect(event.captures, 2);
      expect(event.runs, 3);

      // After eviction by maxHistorySize (2), captureState runs again.
      await manager.addEventToQueue(_CountingUndoEvent('e2'));
      await manager.addEventToQueue(_CountingUndoEvent('e3'));
      await manager.addEventToQueue(event);
      expect(event.captures, 3);
      expect(event.runs, 4);
    });

    test('fresh UndoableEvents execute cleanly at scale', () async {
      final undo = UndoRedoManager<List<String>>(maxHistorySize: 500);
      final manager = EventManager<List<String>>(undoManager: undo);
      addTearDown(() {
        manager.dispose();
        undo.dispose();
      });

      for (var i = 0; i < 600; i++) {
        final e = _CountingUndoEvent('e$i');
        await manager.addEventToQueue(e);
        expect(e.captures, 1);
      }
      expect(undo.undoCount, 500);
    });
  });

  group('7b. ListMZX.replaceAll O(N + M) HashMap semantics', () {
    test('replaces first occurrence only and updates appended duplicates', () {
      final list =
          [
            const _KeyedItem(1, 'first'),
            const _KeyedItem(2, 'two'),
            const _KeyedItem(1, 'second'),
          ]..replaceAll(const [
            _KeyedItem(1, 'replaced'),
            _KeyedItem(3, 'new1'),
            _KeyedItem(3, 'new2'),
          ]);

      expect(list.length, 4);
      expect(list[0].tag, 'replaced');
      expect(list[1].tag, 'two');
      expect(list[2].tag, 'second');
      expect(list[3].id, 3);
      expect(list[3].tag, 'new2');
    });

    test('deduplicates repeated additions into an initially empty list', () {
      final list = <_KeyedItem>[]
        ..replaceAll(const [
          _KeyedItem(1, 'a'),
          _KeyedItem(2, 'b'),
          _KeyedItem(1, 'c'),
        ]);
      expect(list.map((e) => (e.id, e.tag)).toList(), [(1, 'c'), (2, 'b')]);
    });

    test('handles nullable lists containing null and empty unmodifiable '
        'input', () {
      final nullable = <String?>[null, 'a', null]..replaceAll([null, 'b']);
      expect(nullable, [null, 'a', null, 'b']);

      final immutable = List<int>.unmodifiable([1, 2])..replaceAll(const []);
      expect(immutable, [1, 2]);
    });

    test('handles large replacement batches efficiently', () {
      const n = 5000;
      final list = [for (var i = 0; i < n; i++) _KeyedItem(i, 'old$i')];
      final updates = [
        for (var i = n - 1; i >= 0; i--) _KeyedItem(i, 'new$i'),
        for (var i = n; i < n + 1000; i++) _KeyedItem(i, 'add$i'),
      ];
      list.replaceAll(updates);
      expect(list.length, n + 1000);
      expect(list[0].tag, 'new0');
      expect(list[n - 1].tag, 'new${n - 1}');
      expect(list.last.tag, 'add${n + 999}');
    });
  });

  group('7c. EventManager.addEventStream synchronous fast path', () {
    test('processes synchronous stream events immediately without extra '
        'Future wrapper', () async {
      final manager = EventManager<void>();
      final controller = StreamController<_SyncEvent>(sync: true);
      final done = <Object?>[];
      addTearDown(() async {
        manager.dispose();
        await controller.close();
      });

      manager.addEventStream(
        controller.stream,
        onDone: (_, result) => done.add(result),
      );

      // Sync StreamController delivers synchronously to onData; sync event
      // executes synchronously inside addEventToQueue without microtask hop.
      controller.add(_SyncEvent(() => 'immediate'));
      expect(done, ['immediate']);

      // Async event still completes properly via unawaited(Future).
      final completer = Completer<String>();
      controller.add(_SyncEvent(() => completer.future));
      expect(done, ['immediate']);
      completer.complete('later');
      await Future<void>.delayed(Duration.zero);
      expect(done, ['immediate', 'later']);
    });

    test('preserves synchronous overflow error propagation', () async {
      final gate = Completer<void>();
      final manager = EventManager<void>(
        maxQueueSize: 1,
        overflowPolicy: OverflowPolicy.error,
      );
      final stream = StreamController<_SyncEvent>(sync: true);
      final zoneErrors = <Object>[];
      addTearDown(() async {
        if (!gate.isCompleted) gate.complete();
        manager.dispose();
        await stream.close();
      });

      unawaited(
        Future<Object?>.value(
          manager.addEventToQueue(_SyncEvent(() => gate.future)),
        ),
      );

      runZonedGuarded(() {
        manager.addEventStream(stream.stream);
        stream
          ..add(_SyncEvent(() => 'queued'))
          ..add(_SyncEvent(() => 'overflow'));
      }, (error, _) => zoneErrors.add(error));

      expect(zoneErrors, isNotEmpty);
      expect(zoneErrors.first, isA<QueueOverflowError>());
    });
  });
}
