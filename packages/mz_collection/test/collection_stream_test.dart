import 'dart:async';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _Task = ({String id, String group, String title, int version});

void main() {
  group('CollectionController.bindStream (Drift / snapshot streams)', () {
    test(
      'diffs incrementally by key, preserves expansion, and skips no-ops',
      () async {
        final dbWatch = StreamController<List<_Task>>();
        final groups = GroupManager<_Task>(
          options: [
            GroupOption<_Task, String>(
              id: 'group',
              valueBuilder: (t) => t.group,
            ),
          ],
        );
        final controller = CollectionController<_Task>(
          keyOf: (t) => t.id,
          group: groups,
        );
        addTearDown(() async {
          controller.dispose();
          groups.close();
          await dbWatch.close();
        });

        var notifications = 0;
        controller.addListener(() => notifications++);

        controller.bindStream(dbWatch.stream);
        expect(controller.activeStreamCount, 1);

        // Initial emission from local DB.
        dbWatch.add([
          (id: '1', group: 'A', title: 'One', version: 1),
          (id: '2', group: 'B', title: 'Two', version: 1),
        ]);
        await Future<void>.delayed(Duration.zero);
        expect(controller.length, 2);
        expect(notifications, 1);

        // Collapse group A, then re-emit identical snapshot -> 0 notifications.
        controller.setExpanded('group:A', expanded: false);
        final beforeNoop = notifications;
        dbWatch.add([
          (id: '1', group: 'A', title: 'One', version: 1),
          (id: '2', group: 'B', title: 'Two', version: 1),
        ]);
        await Future<void>.delayed(Duration.zero);
        expect(notifications, beforeNoop);

        // Update 1 row and add 1 row -> incremental patch, keeps A collapsed.
        dbWatch.add([
          (id: '1', group: 'A', title: 'One', version: 1),
          (id: '2', group: 'B', title: 'Two Updated', version: 2),
          (id: '3', group: 'B', title: 'Three', version: 1),
        ]);
        await Future<void>.delayed(Duration.zero);
        expect(controller.length, 3);
        expect(controller['2']?.title, 'Two Updated');
        expect(controller.root.findNode('group:A')?.isCollapsed, isTrue);

        // Remove 1 row.
        dbWatch.add([
          (id: '1', group: 'A', title: 'One', version: 1),
          (id: '3', group: 'B', title: 'Three', version: 1),
        ]);
        await Future<void>.delayed(Duration.zero);
        expect(controller.length, 2);
        expect(controller['2'], isNull);
      },
    );

    test('supports custom equals and diff: false exact ordering', () async {
      final stream = StreamController<List<_Task>>();
      final controller = CollectionController<_Task>(keyOf: (t) => t.id);
      addTearDown(() async {
        controller.dispose();
        await stream.close();
      });

      var notifications = 0;
      controller.addListener(() => notifications++);

      final sub = controller.bindStream(
        stream.stream,
        equals: (a, b) => a.version == b.version,
      );
      stream.add([(id: '1', group: 'A', title: 'V1', version: 1)]);
      await Future<void>.delayed(Duration.zero);
      expect(notifications, 1);

      // Same version -> treated as equal by custom comparator.
      stream.add([(id: '1', group: 'A', title: 'Changed', version: 1)]);
      await Future<void>.delayed(Duration.zero);
      expect(notifications, 1);

      // Version bumped -> updates.
      stream.add([(id: '1', group: 'A', title: 'V2', version: 2)]);
      await Future<void>.delayed(Duration.zero);
      expect(notifications, 2);
      expect(controller['1']?.title, 'V2');

      await sub.cancel();
      expect(controller.activeStreamCount, 0);

      // diff: false replaces in exact emitted order.
      final ordered = StreamController<List<_Task>>();
      addTearDown(ordered.close);
      controller.bindStream(ordered.stream, diff: false);
      ordered.add([
        (id: '2', group: 'A', title: 'Second', version: 1),
        (id: '1', group: 'A', title: 'First', version: 1),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(controller.items.map((t) => t.id).toList(), ['2', '1']);
    });

    test(
      'coalesce collapses rapid snapshot bursts to the latest emission',
      () async {
        final stream = StreamController<List<_Task>>();
        final controller = CollectionController<_Task>(keyOf: (t) => t.id);
        addTearDown(() async {
          controller.dispose();
          await stream.close();
        });

        var notifications = 0;
        controller.addListener(() => notifications++);

        controller.bindStream(
          stream.stream,
          coalesce: const Duration(milliseconds: 20),
        );

        for (var i = 1; i <= 5; i++) {
          stream.add([(id: '1', group: 'A', title: 'T$i', version: i)]);
        }
        await Future<void>.delayed(const Duration(milliseconds: 45));

        expect(notifications, 1);
        expect(controller['1']?.title, 'T5');
      },
    );
  });

  group('CollectionController.bindEvents (repository / action streams)', () {
    test('applies Replace, Upsert, Remove, Diff, and Clear events', () async {
      final events = StreamController<CollectionStreamEvent<_Task>>();
      final controller = CollectionController<_Task>(keyOf: (t) => t.id);
      addTearDown(() async {
        controller.dispose();
        await events.close();
      });

      controller.bindEvents(events.stream);

      events.add(
        const CollectionStreamReplace([
          (id: '1', group: 'A', title: 'One', version: 1),
          (id: '2', group: 'A', title: 'Two', version: 1),
        ]),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.length, 2);

      events.add(
        const CollectionStreamUpsert([
          (id: '2', group: 'A', title: 'Two*', version: 2),
          (id: '3', group: 'B', title: 'Three', version: 1),
        ]),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.length, 3);
      expect(controller['2']?.title, 'Two*');

      events.add(const CollectionStreamRemove(['1']));
      await Future<void>.delayed(Duration.zero);
      expect(controller.length, 2);
      expect(controller['1'], isNull);

      events.add(
        const CollectionStreamDiff(
          upsert: [(id: '4', group: 'B', title: 'Four', version: 1)],
          remove: ['2'],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.items.map((t) => t.id).toSet(), {'3', '4'});

      events.add(const CollectionStreamClear());
      await Future<void>.delayed(Duration.zero);
      expect(controller.isEmpty, isTrue);
    });

    test(
      'coalesce batches bursts into a single notification and flushes onDone',
      () async {
        final events = StreamController<CollectionStreamEvent<_Task>>();
        final controller = CollectionController<_Task>(keyOf: (t) => t.id);
        addTearDown(controller.dispose);

        var notifications = 0;
        var doneCalled = false;
        controller.addListener(() => notifications++);

        controller.bindEvents(
          events.stream,
          coalesce: const Duration(milliseconds: 50),
          onDone: () => doneCalled = true,
        );

        events
          ..add(
            const CollectionStreamUpsert([
              (id: '1', group: 'A', title: 'One', version: 1),
            ]),
          )
          ..add(
            const CollectionStreamUpsert([
              (id: '2', group: 'A', title: 'Two', version: 1),
            ]),
          )
          ..add(
            const CollectionStreamUpsert([
              (id: '3', group: 'A', title: 'Three', version: 1),
            ]),
          );

        // Closing stream flushes buffered events immediately in one batch.
        await events.close();
        expect(doneCalled, isTrue);
        expect(controller.activeStreamCount, 0);
        expect(notifications, 1);
        expect(controller.length, 3);
      },
    );

    test(
      'forwards errors and auto-cancels all bindings on dispose()',
      () async {
        var cancelledCount = 0;
        final s1 = StreamController<List<_Task>>(
          onCancel: () => cancelledCount++,
        );
        final s2 = StreamController<CollectionStreamEvent<_Task>>(
          onCancel: () => cancelledCount++,
        );
        final controller = CollectionController<_Task>(keyOf: (t) => t.id);

        final errors = <Object>[];
        controller
          ..bindStream(
            s1.stream,
            coalesce: const Duration(milliseconds: 200),
            onError: (e, _) => errors.add(e),
          )
          ..bindEvents(
            s2.stream,
            coalesce: const Duration(milliseconds: 200),
            onError: (e, _) => errors.add(e),
          );
        expect(controller.activeStreamCount, 2);

        s1.addError(StateError('db error'));
        s2.addError(ArgumentError('bad event'));
        // Queue pending coalesced events that must be discarded on dispose().
        s1.add([(id: '1', group: 'A', title: 'Pending', version: 1)]);
        s2.add(
          const CollectionStreamUpsert([
            (id: '2', group: 'A', title: 'Pending2', version: 1),
          ]),
        );
        await Future<void>.delayed(Duration.zero);
        expect(errors, hasLength(2));

        controller.dispose();
        await Future<void>.delayed(Duration.zero);
        expect(controller.activeStreamCount, 0);
        expect(cancelledCount, 2);

        // Post-dispose binding throws StateError.
        expect(() => controller.bindStream(s1.stream), throwsStateError);
        expect(() => controller.bindEvents(s2.stream), throwsStateError);
      },
    );

    test(
      're-binding with the same id replaces previous stream (no stale data)',
      () async {
        var oldCancelled = false;
        final oldQuery = StreamController<List<_Task>>(
          onCancel: () => oldCancelled = true,
        );
        final newQuery = StreamController<List<_Task>>();
        final controller = CollectionController<_Task>(keyOf: (t) => t.id);
        addTearDown(() async {
          controller.dispose();
          await oldQuery.close();
          await newQuery.close();
        });

        controller.bindStream(
          oldQuery.stream,
          id: 'tasks',
          coalesce: const Duration(milliseconds: 50),
        );
        oldQuery.add([(id: 'stale', group: 'A', title: 'Stale', version: 1)]);
        expect(controller.activeStreamCount, 1);

        // Re-bind under the same id: cancels oldQuery & its pending timer.
        controller.bindStream(newQuery.stream, id: 'tasks');
        expect(oldCancelled, isTrue);
        expect(controller.activeStreamCount, 1);

        newQuery.add([(id: 'fresh', group: 'A', title: 'Fresh', version: 1)]);
        await Future<void>.delayed(const Duration(milliseconds: 70));

        expect(controller.length, 1);
        expect(controller['fresh']?.title, 'Fresh');
        expect(controller['stale'], isNull);

        expect(controller.unbindStream('tasks'), isTrue);
        expect(controller.unbindStream('tasks'), isFalse);
        expect(controller.activeStreamCount, 0);

        // unbindStreams() cancels all without disposing controller.
        final e1 = StreamController<CollectionStreamEvent<_Task>>();
        addTearDown(e1.close);
        controller.bindEvents(e1.stream, id: 'repo');
        expect(controller.activeStreamCount, 1);
        controller.unbindStreams();
        expect(controller.activeStreamCount, 0);
        expect(controller.isDisposed, isFalse);
      },
    );
  });
}
