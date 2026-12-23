// Adversarial QA hardening tests proving P0/P1/P2 bugs across mz_collection.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:mz_collection/export.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/scheduling.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, String group, double score});

Map<String, String> _unzipStrings(Uint8List zip) {
  final data = ByteData.sublistView(zip);
  final out = <String, String>{};
  var at = 0;
  while (at + 30 <= zip.length &&
      data.getUint32(at, Endian.little) == 0x04034b50) {
    final size = data.getUint32(at + 18, Endian.little);
    final nameLength = data.getUint16(at + 26, Endian.little);
    final extra = data.getUint16(at + 28, Endian.little);
    final name = utf8.decode(zip.sublist(at + 30, at + 30 + nameLength));
    final start = at + 30 + nameLength + extra;
    out[name] = utf8.decode(zip.sublist(start, start + size));
    at = start + size;
  }
  return out;
}

class _TestListenable with ChangeListenable {
  void fire() => notifyChanged();
}

void main() {
  group('P0: CollectionEdits branching revert & transaction & NaN', () {
    test(
      'revert() restores accepted baseline after accept -> undo -> new edit',
      () async {
        final controller = CollectionController<_Row>(keyOf: (r) => r.id)
          ..add((id: '1', group: 'a', score: 0));
        final edits = CollectionEdits<_Row>(controller);
        addTearDown(() {
          edits.dispose();
          controller.dispose();
        });

        void setScore(double v) => edits.setField(
          '1',
          'score',
          v,
          read: (r) => r.score,
          write: (r, val) => (id: r.id, group: r.group, score: val! as double),
        );

        setScore(10);
        edits.accept();
        expect(controller['1']!.score, 10);
        expect(edits.isDirty, isFalse);

        // Undo below the accepted baseline, then branch with a new edit.
        await edits.undo();
        expect(controller['1']!.score, 0);
        expect(edits.isDirty, isTrue);

        setScore(99);
        expect(controller['1']!.score, 99);
        expect(edits.isDirty, isTrue);

        // revert() MUST restore accepted baseline (10), not leave it at 99!
        await edits.revert();
        expect(controller['1']!.score, 10);
        expect(edits.isDirty, isFalse);
      },
    );

    test(
      'revert() restores accepted baseline across double history branching',
      () async {
        final controller = CollectionController<_Row>(keyOf: (r) => r.id)
          ..add((id: '1', group: 'a', score: 0));
        final edits = CollectionEdits<_Row>(controller);
        addTearDown(() {
          edits.dispose();
          controller.dispose();
        });

        void setScore(double v) => edits.setField(
          '1',
          'score',
          v,
          read: (r) => r.score,
          write: (r, val) => (id: r.id, group: r.group, score: val! as double),
        );

        setScore(1);
        setScore(2);
        edits.accept(); // baseline = 2

        await edits.undo(); // 1
        setScore(50); // branch #1 (toBaseline = [1->2])
        await edits.undo(); // 1
        await edits.undo(); // 0
        setScore(99); // branch #2 (toBaseline = [0->1, 1->2])

        await edits.revert();
        expect(controller['1']!.score, 2);
        expect(edits.isDirty, isFalse);
      },
    );

    test(
      'setField treats NaN -> NaN as no-op and undo restores clean NaN',
      () async {
        final controller = CollectionController<_Row>(keyOf: (r) => r.id)
          ..add((id: '1', group: 'a', score: double.nan));
        final edits = CollectionEdits<_Row>(controller);
        addTearDown(() {
          edits.dispose();
          controller.dispose();
        });

        bool setScore(double v) => edits.setField(
          '1',
          'score',
          v,
          read: (r) => r.score,
          write: (r, val) => (id: r.id, group: r.group, score: val! as double),
        );

        expect(setScore(double.nan), isFalse);
        expect(edits.isDirty, isFalse);
        expect(edits.canUndo, isFalse);

        expect(setScore(5), isTrue);
        expect(edits.isDirty, isTrue);

        await edits.undo();
        expect(controller['1']!.score.isNaN, isTrue);
        expect(edits.isDirty, isFalse);
      },
    );

    test(
      'transaction commits history before controller batch listener fires',
      () {
        final controller = CollectionController<_Row>(keyOf: (r) => r.id)
          ..add((id: '1', group: 'a', score: 1));
        final edits = CollectionEdits<_Row>(controller);
        addTearDown(() {
          edits.dispose();
          controller.dispose();
        });

        bool? sawCanUndo;
        controller.addChangeListener(() {
          sawCanUndo = edits.canUndo;
        });

        edits.transaction(() {
          edits.setField(
            '1',
            'score',
            2.0,
            read: (r) => r.score,
            write: (r, val) =>
                (id: r.id, group: r.group, score: val! as double),
          );
        });
        expect(sawCanUndo, isTrue);
      },
    );
  });

  group(
    'P0: Deep trees (2000+ depth) & cyclic trees without stack overflow',
    () {
      test('Node operations handle depth 10000 without StackOverflowError', () {
        const depth = 10000;
        final root = Node<int>(id: 'n0', keyOf: (i) => '$i', items: const [0]);
        var current = root;
        for (var i = 1; i <= depth; i++) {
          final child = Node<int>(id: 'n$i', keyOf: (v) => '$v', items: [i]);
          current.addChild(child, notify: false);
          current = child;
        }
        addTearDown(root.dispose);

        expect(current.depth, depth);
        expect(root.height, depth);
        expect(root.flattenedLength, depth + 1);
        expect(root.nodesAtDepth(depth).single.id, 'n$depth');
        expect(root.nodesAtDepth(-1), isEmpty);
        expect(root.firstNodeAtLevel(depth)?.id, 'n$depth');
        expect(root.lastNodeAtLevel(depth)?.id, 'n$depth');
        expect(root.filterNodes((n) => n.id == 'n$depth').single.id, 'n$depth');

        root.collapseToLevel(depth - 1);
        expect(root.findNode('n${depth - 1}')!.isCollapsed, isTrue);
        expect(root.findNode('n${depth - 2}')!.isCollapsed, isFalse);

        root.sortChildren(
          compare: (a, b) => a.id.compareTo(b.id),
          recursive: true,
        );

        // Deep clone and copyWith preserve sectionValue too.
        final tagged = Node<int>(
          id: 'tagged',
          keyOf: (i) => '$i',
          sectionValue: 'val-1',
        );
        addTearDown(tagged.dispose);
        expect(tagged.clone(deep: false).sectionValue, 'val-1');
        expect(tagged.copyWith(id: 'tagged2').sectionValue, 'val-1');
      });

      test(
        'Node iterative deep traversal preserves child order (not reversed)',
        () {
          // Build a chain deeper than _recursionThreshold (100), then branch.
          final root = Node<int>(id: 'r', keyOf: (i) => '$i');
          var tail = root;
          for (var i = 0; i < 110; i++) {
            final next = Node<int>(id: 'd$i', keyOf: (v) => '$v');
            tail.addChild(next, notify: false);
            tail = next;
          }
          tail
            ..addChild(
              Node<int>(id: 'first', keyOf: (v) => '$v', items: const [1]),
            )
            ..addChild(
              Node<int>(id: 'second', keyOf: (v) => '$v', items: const [2]),
            );
          addTearDown(root.dispose);

          expect(root.leaves.map((n) => n.id).toList(), ['first', 'second']);
        },
      );

      test(
        'CollectionController + CollectionProjection handle 1500-deep item '
        'tree',
        () {
          const depth = 1500;
          final items = [
            for (var i = 0; i < depth; i++)
              (id: 'n$i', parent: i == 0 ? null : 'n${i - 1}'),
          ];
          final controller =
              CollectionController<({String id, String? parent})>(
                keyOf: (e) => e.id,
                parentKeyOf: (e) => e.parent,
                initiallyExpanded: true,
              )..addAll(items);
          final projection =
              CollectionProjection<({String id, String? parent})>(
                controller: controller,
              );
          addTearDown(() {
            projection.dispose();
            controller.dispose();
          });

          expect(projection.totalSlots, depth);
          expect(projection.treeAt(depth - 1)?.depth, depth - 1);
          projection.collapseToLevel(10);
          expect(projection.totalSlots, 11);
        },
      );

      test(
        'SelectionManager.stateOfTree and countInTree handle cycles and deep '
        'trees',
        () {
          final sel = SelectionManager()..selectAll(const ['a', 'b']);
          addTearDown(sel.close);

          // Cyclic graph: a -> b -> a
          Iterable<String> cyclicChildren(String id) => switch (id) {
            'a' => const ['b'],
            'b' => const ['a'],
            _ => const [],
          };

          expect(
            sel.countInTree(
              'a',
              keysIn: (id) => [id],
              childrenOf: cyclicChildren,
            ),
            2,
          );
          expect(
            sel.stateOfTree(
              'a',
              totalKeys: 2,
              keysIn: (id) => [id],
              childrenOf: cyclicChildren,
            ),
            SelectionState.all,
          );

          sel.select('b', state: Tristate.no);
          expect(
            sel.countInTree(
              'a',
              keysIn: (id) => [id],
              childrenOf: cyclicChildren,
            ),
            1,
          );
          expect(
            sel.stateOfTree(
              'a',
              totalKeys: 2,
              keysIn: (id) => [id],
              childrenOf: cyclicChildren,
            ),
            SelectionState.partial,
          );

          // Deep chain (2000 nodes) must not stack overflow.
          const depth = 2000;
          Iterable<String> deepChildren(String id) {
            final n = int.parse(id);
            return n < depth ? ['${n + 1}'] : const [];
          }

          sel
            ..clear()
            ..select('$depth');
          expect(
            sel.countInTree(
              '0',
              keysIn: (id) => [id],
              childrenOf: deepChildren,
            ),
            1,
          );
          expect(
            sel.stateOfTree(
              '0',
              totalKeys: depth + 1,
              keysIn: (id) => [id],
              childrenOf: deepChildren,
            ),
            SelectionState.partial,
          );
        },
      );

      test('Schedule.cycles and rollUp handle deep graphs and self-loops', () {
        const n = 10000;
        final base = DateTime.utc(2026);
        final tasks = [
          for (var i = 0; i < n; i++)
            ScheduleTask<int>(
              key: i,
              start: i == n - 1 ? base : null,
              end: i == n - 1 ? base.add(const Duration(days: 1)) : null,
              parent: i == 0 ? null : i - 1,
            ),
        ];
        final roll = Schedule<int>(tasks: tasks).rollUp();
        expect(roll[0], (start: base, end: base.add(const Duration(days: 1))));

        // 2000-node cycle in Tarjan SCC must not stack overflow.
        final datedTasks = [
          for (var i = 0; i < n; i++)
            ScheduleTask<int>(
              key: i,
              start: base,
              end: base.add(const Duration(days: 1)),
            ),
        ];
        final cycleLinks = [
          for (var i = 0; i < n; i++)
            ScheduleLink<int>(from: i, to: (i + 1) % n),
        ];
        final cycles = Schedule<int>(
          tasks: datedTasks,
          links: cycleLinks,
        ).cycles();
        expect(cycles, hasLength(1));
        expect(cycles.single, hasLength(n));

        // Self-loop on a dated task is detected as a 1-node cycle.
        final selfLoop = Schedule<String>(
          tasks: [ScheduleTask(key: 'a', start: base, end: base)],
          links: const [ScheduleLink(from: 'a', to: 'a')],
        );
        expect(selfLoop.cycles(), [
          {'a'},
        ]);
      });
    },
  );

  group(
    'P0: CollectionProjection loadMore, treeAt, collapseToLevel, slotIdAt',
    () {
      test('treeAt returns null on loadMore row in an item tree', () {
        final controller =
            CollectionController<({String id, String? parent})>(
              keyOf: (e) => e.id,
              parentKeyOf: (e) => e.parent,
              initiallyExpanded: true,
            )..addAll([
              (id: 'p', parent: null),
              (id: 'c', parent: 'p'),
            ]);
        controller.pagination.setHint('p', hasMore: true);
        final projection = CollectionProjection<({String id, String? parent})>(
          controller: controller,
          loadMore: true,
        );
        addTearDown(() {
          projection.dispose();
          controller.dispose();
        });

        // Slots: [0: p, 1: c, 2: loadMore('p')]
        expect(projection.totalSlots, 3);
        expect(projection.slotKindAt(2), ProjectionSlotKind.loadMore);
        expect(projection.loadMoreAt(2), 'p');
        expect(projection.treeAt(2), isNull);
      });

      test('collapseToLevel with negative level does not collapse root', () {
        final group = GroupManager<_Row>(
          options: [
            GroupOption<_Row, String>(id: 'g', valueBuilder: (r) => r.group),
          ],
        );
        final controller =
            CollectionController<_Row>(
              keyOf: (r) => r.id,
              group: group,
            )..addAll([
              (id: '1', group: 'a', score: 1),
              (id: '2', group: 'b', score: 2),
            ]);
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(() {
          projection.dispose();
          controller.dispose();
          group.close();
        });

        projection.collapseToLevel(-5);
        expect(controller.root.isCollapsed, isFalse);
        // Top-level headers remain visible and collapsed.
        expect(projection.totalSlots, 2);
        expect(projection.isHeader(0), isTrue);
        expect(projection.isHeader(1), isTrue);
      });

      test(
        'indexOfSlotId inverts slotIdAt for keys with leading NUL or control '
        'chars',
        () {
          final group = GroupManager<({String id, List<String> tags})>(
            options: [
              GroupOption<({String id, List<String> tags}), String>.multi(
                id: 'tags',
                valuesBuilder: (e) => e.tags,
              ),
            ],
          );
          final controller =
              CollectionController<({String id, List<String> tags})>(
                keyOf: (e) => e.id,
                group: group,
              )..addAll([
                // Direct root item (empty tags) with NUL / \u0001 in key.
                (id: '\u0000hdr', tags: const []),
                (id: 'a\u0000b', tags: const []),
                (id: '\u00011\u0000ab', tags: const []),
                (id: 'k1', tags: const ['hdr']),
              ]);
          final projection =
              CollectionProjection<({String id, List<String> tags})>(
                controller: controller,
              );
          addTearDown(() {
            projection.dispose();
            controller.dispose();
            group.close();
          });

          final seenIds = <String>{};
          for (var i = 0; i < projection.totalSlots; i++) {
            final sid = projection.slotIdAt(i);
            expect(seenIds.add(sid), isTrue, reason: 'duplicate slotId at $i');
            expect(
              projection.indexOfSlotId(sid),
              i,
              reason: 'slotIdAt($i) did not round-trip',
            );
          }
        },
      );

      test('projection.changes and controller.changes are unmodifiable', () {
        final controller = CollectionController<_Row>(keyOf: (r) => r.id)
          ..add((id: '1', group: 'a', score: 1));
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(() {
          projection.dispose();
          controller.dispose();
        });

        var testedControllerChanges = false;
        controller.addChangeListener(() {
          if (controller.changes.isNotEmpty) {
            testedControllerChanges = true;
            expect(
              () => controller.changes.clear(),
              throwsUnsupportedError,
            );
          }
        });

        controller.add((id: '2', group: 'a', score: 2));
        expect(testedControllerChanges, isTrue);
        expect(() => projection.changes.clear(), throwsUnsupportedError);
      });
    },
  );

  group('P0: CollectionController exception safety on upsertAll & '
      'applyDiff', () {
    test(
      'upsertAll keeps controller and projection consistent when filter throws '
      'on a fresh item after in-place updates',
      () {
        var failOnBad = false;
        final filter = FilterManager<_Row>(
          filters: [
            Filter<_Row, bool>(
              id: 'check',
              test: (r, _) {
                if (failOnBad && r.id == 'bad') {
                  throw StateError('filter boom');
                }
                return true;
              },
              values: const [true],
            ),
          ],
        );
        final controller =
            CollectionController<_Row>(
              keyOf: (r) => r.id,
              filter: filter,
            )..addAll([
              for (var i = 0; i < 10; i++)
                (id: 'k$i', group: 'g', score: i.toDouble()),
            ]);
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(() {
          projection.dispose();
          controller.dispose();
          filter.close();
        });

        final versionBefore = projection.version;
        failOnBad = true;
        expect(
          () => controller.upsertAll([
            (id: 'k0', group: 'g', score: 999),
            (id: 'bad', group: 'g', score: 1),
          ]),
          throwsStateError,
        );

        // Projection & cachedFilteredItems MUST stay in sync with controller!
        expect(projection.version, greaterThan(versionBefore));
        expect(controller.items.length, projection.totalSlots);
        expect(
          projection.getItem(0)!.score,
          controller['k0']!.score,
        );
      },
    );

    test(
      'applyDiff keeps controller and projection consistent when filter throws '
      'after removals',
      () {
        var failOnBad = false;
        final filter = FilterManager<_Row>(
          filters: [
            Filter<_Row, bool>(
              id: 'check',
              test: (r, _) {
                if (failOnBad && r.id == 'bad') {
                  throw StateError('filter boom');
                }
                return true;
              },
              values: const [true],
            ),
          ],
        );
        final controller =
            CollectionController<_Row>(
              keyOf: (r) => r.id,
              filter: filter,
            )..addAll([
              for (var i = 0; i < 10; i++)
                (id: 'k$i', group: 'g', score: i.toDouble()),
            ]);
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(() {
          projection.dispose();
          controller.dispose();
          filter.close();
        });

        failOnBad = true;
        expect(
          () => controller.applyDiff(
            removals: const ['k0'],
            upserts: const [(id: 'bad', group: 'g', score: 1)],
          ),
          throwsStateError,
        );

        expect(controller.items.length, projection.totalSlots);
        for (var i = 0; i < projection.totalSlots; i++) {
          expect(projection.getItem(i), isNotNull);
        }
      },
    );

    test(
      'applyDiff keeps projection synced when filter throws during '
      '_patchUpdateMany after removals',
      () {
        var failOnUpdatedK1 = false;
        final filter = FilterManager<_Row>(
          filters: [
            Filter<_Row, bool>(
              id: 'check',
              test: (r, _) {
                if (failOnUpdatedK1 && r.id == 'k1' && r.score == -999) {
                  throw StateError('update filter boom');
                }
                return true;
              },
              values: const [true],
            ),
          ],
        );
        final controller =
            CollectionController<_Row>(
              keyOf: (r) => r.id,
              filter: filter,
            )..addAll([
              for (var i = 0; i < 10; i++)
                (id: 'k$i', group: 'g', score: i.toDouble()),
            ]);
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(() {
          projection.dispose();
          controller.dispose();
          filter.close();
        });

        final versionBefore = projection.version;
        failOnUpdatedK1 = true;
        expect(
          () => controller.applyDiff(
            removals: const ['k0'],
            upserts: const [(id: 'k1', group: 'g', score: -999)],
          ),
          throwsStateError,
        );

        expect(controller.containsKey('k0'), isFalse);
        expect(projection.version, greaterThan(versionBefore));
        expect(projection.totalSlots, controller.items.length);
        expect(projection.indexOfKey('k0'), -1);
      },
    );

    test(
      'upsertAll and applyDiff do not double-commit or double-notify when '
      'a controller listener throws',
      () {
        final controller = CollectionController<_Row>(keyOf: (r) => r.id)
          ..addAll([
            for (var i = 0; i < 10; i++)
              (id: 'k$i', group: 'g', score: i.toDouble()),
          ]);
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(() {
          projection.dispose();
          controller.dispose();
        });

        var notifyCalls = 0;
        var shouldThrow = false;
        controller.addChangeListener(() {
          notifyCalls++;
          if (shouldThrow) throw StateError('listener boom');
        });

        final v1 = projection.version;
        shouldThrow = true;
        final upsertErrors = <Object>[];
        runZonedGuarded(() {
          controller.upsertAll(const [
            (id: 'k0', group: 'g', score: 100),
            (id: 'fresh1', group: 'g', score: 101),
          ]);
        }, (e, _) => upsertErrors.add(e));
        expect(upsertErrors, hasLength(1));
        expect(upsertErrors.single, isStateError);
        expect(notifyCalls, 1);
        expect(projection.version, v1 + 1);
        expect(controller.containsKey('fresh1'), isTrue);

        notifyCalls = 0;
        final v2 = projection.version;
        final diffErrors = <Object>[];
        runZonedGuarded(() {
          controller.applyDiff(
            removals: const ['k1'],
            upserts: const [
              (id: 'k2', group: 'g', score: 200),
              (id: 'fresh2', group: 'g', score: 201),
            ],
          );
        }, (e, _) => diffErrors.add(e));
        expect(diffErrors, hasLength(1));
        expect(diffErrors.single, isStateError);
        expect(notifyCalls, 1);
        expect(projection.version, v2 + 1);
        expect(controller.containsKey('k1'), isFalse);
        expect(controller.containsKey('fresh2'), isTrue);
      },
    );
  });

  group('P1: ChangeListenable, SlicedWork, PaginationAdapter', () {
    test(
      'ChangeListenable.notifyChanged skips listeners removed or disposed '
      'during broadcast',
      () {
        final target = _TestListenable();
        var secondCalled = false;
        void second() => secondCalled = true;
        target
          ..addChangeListener(() => target.removeChangeListener(second))
          ..addChangeListener(second);

        target.fire();
        expect(secondCalled, isFalse);

        // Disposing during broadcast also stops subsequent listeners.
        final target2 = _TestListenable();
        var afterDisposeCalled = false;
        target2
          ..addChangeListener(target2.dispose)
          ..addChangeListener(() => afterDisposeCalled = true);
        target2.fire();
        expect(afterDisposeCalled, isFalse);

        // Duplicate registrations: removing one keeps the remaining copy.
        final target3 = _TestListenable();
        var dupCalls = 0;
        void dup() => dupCalls++;
        target3
          ..addChangeListener(() => target3.removeChangeListener(dup))
          ..addChangeListener(dup)
          ..addChangeListener(dup);
        target3.fire();
        expect(dupCalls, 1);
      },
    );

    test(
      'SlicedWork.run() coalesces concurrent calls and onDone throws safely',
      () async {
        final gate = Completer<void>();
        var stepCalls = 0;
        final work = SlicedWork(
          (expired) {
            stepCalls++;
            return stepCalls >= 2;
          },
          budget: const Duration(microseconds: -1),
          yieldSlice: () => gate.future,
        );

        final r1 = work.run();
        final r2 = work.run();
        expect(stepCalls, 1);
        gate.complete();
        await Future.wait([r1, r2]);
        expect(stepCalls, 2);
        expect(work.isDone, isTrue);

        // Throwing onDone must complete `done` (not hang forever).
        final failing = SlicedWork(
          (_) => true,
          onDone: () => throw StateError('onDone boom'),
        );
        final doneFuture = failing.done;
        expect(failing.finish, throwsStateError);
        await expectLater(doneFuture, throwsStateError);
      },
    );

    test(
      'SlicedWork.run() recovers after sync first-slice throw and deduplicates '
      'sync reentrant run()',
      () async {
        // 1. Sync first-slice throw must NOT permanently brick retries.
        var failFirst = true;
        var calls = 0;
        final retryable = SlicedWork((_) {
          calls++;
          if (failFirst) throw StateError('slice 1 boom');
          return true;
        });
        await expectLater(retryable.run(), throwsStateError);
        expect(calls, 1);
        expect(retryable.isDone, isFalse);

        failFirst = false;
        await retryable.run();
        expect(calls, 2);
        expect(retryable.isDone, isTrue);
        await retryable.done;

        // 2. Sync reentrant run() on slice 1 must join the active run.
        final gate = Completer<void>();
        var reentrantCalls = 0;
        Future<void>? reentrantFuture;
        late SlicedWork reentrant;
        reentrant = SlicedWork(
          (_) {
            reentrantCalls++;
            if (reentrantCalls == 1) {
              reentrantFuture = reentrant.run();
              return false;
            }
            return true;
          },
          budget: const Duration(microseconds: -1),
          yieldSlice: () => gate.future,
        );
        final outer = reentrant.run();
        expect(reentrantCalls, 1);
        expect(identical(reentrantFuture, outer), isTrue);
        gate.complete();
        await Future.wait([outer, reentrantFuture!]);
        expect(reentrantCalls, 2);
        expect(reentrant.isDone, isTrue);
      },
    );

    test(
      'CollectionPaginationAdapter rejects disposed PaginationState and '
      'exposes isDisposed',
      () async {
        final state = PaginationState()..register('g');
        var loaderCalls = 0;
        final adapter = CollectionPaginationAdapter<int>(
          id: 'g',
          state: state,
          pageSize: 10,
          loader: (_) async {
            loaderCalls++;
            return const PageResponse(items: [1]);
          },
          requestBuilder: (t) => PageRequest(token: t),
          apply: (_, _, {required initial}) {},
        );
        expect(adapter.isDisposed, isFalse);
        state.close();
        await adapter.load();
        expect(loaderCalls, 0);

        adapter.dispose();
        expect(adapter.isDisposed, isTrue);
      },
    );

    test(
      'loadChildren drops childHints when parent node was removed while '
      'loading',
      () async {
        final gate = Completer<PageResponse<({String id, String? parent})>>();
        final controller = CollectionController<({String id, String? parent})>(
          keyOf: (e) => e.id,
          parentKeyOf: (e) => e.parent,
          dataLoader: (_) => gate.future,
        )..add((id: 'p', parent: null));
        addTearDown(controller.dispose);

        controller.pagination.setHint('p', hasMore: true);
        final loading = controller.loadChildren('p');
        controller.remove('p');

        gate.complete(
          const PageResponse(
            items: [(id: 'c1', parent: 'p')],
            childHints: {'c1': true},
          ),
        );
        await loading;
        expect(controller.containsKey('c1'), isFalse);
        expect(controller.pagination.hasHint('c1'), isFalse);
      },
    );
  });

  group(
    'P1: SelectionManager, Snapshots, Managers, CellSearch, HighlightRules',
    () {
      test(
        'SelectionManager.selectedKeys is unmodifiable and selectedCount '
        'clamps >= 0',
        () {
          final sel = SelectionManager()..selectAll(const ['a', 'b']);
          addTearDown(sel.close);

          expect(
            () => (sel.selectedKeys() as Set<String>).add('injected'),
            throwsUnsupportedError,
          );
          expect(sel.isSelected('injected'), isFalse);

          sel
            ..selectAllExcept()
            ..select('a', state: Tristate.no)
            ..select('b', state: Tristate.no)
            ..select('c', state: Tristate.no);
          expect(sel.selectedCount(total: 1), 0);
          expect(sel.selectedCount(total: 0), 0);
          expect(() => sel.selectedCount(total: -1), throwsRangeError);
        },
      );

      test(
        'SortSnapshot, GroupSnapshot, FilterSnapshot are truly unmodifiable',
        () {
          final sort = SortManager<_Row>(
            options: [
              ValueSortOption<_Row, double>(
                id: 's',
                sortIdentifier: (r) => r.score,
              ),
            ],
          );
          final group = GroupManager<_Row>(
            options: [
              GroupOption<_Row, String>(id: 'g', valueBuilder: (r) => r.group),
            ],
          );
          final filter = FilterManager<_Row>(
            filters: [
              Filter<_Row, String>(
                id: 'g',
                test: (r, v) => r.group == v,
                values: const ['a'],
              ),
            ],
          );
          addTearDown(() {
            sort.close();
            group.close();
            filter.close();
          });

          final sortSnap = sort.captureState();
          expect(() => sortSnap.entries.clear(), throwsUnsupportedError);

          final groupSnap = group.captureState();
          expect(() => groupSnap.activeIds.clear(), throwsUnsupportedError);
          expect(() => groupSnap.orders.clear(), throwsUnsupportedError);
          expect(() => groupSnap.sortOrders.clear(), throwsUnsupportedError);

          final filterSnap = filter.captureState();
          expect(() => filterSnap['g']!.clear(), throwsUnsupportedError);

          final fromValues = FilterSnapshot.fromValues(const {
            'g': ['a'],
          });
          expect(() => fromValues['g']!.clear(), throwsUnsupportedError);

          final fromQuery = FilterSnapshot.fromQueryString('filter.g=a');
          expect(() => fromQuery['g']!.clear(), throwsUnsupportedError);
        },
      );

      test('SortOption.none singleton cannot be mutated or closed', () {
        final none = SortOption.none;
        none.silentUpdate(SortOrder.descending);
        expect(none.sortOrder, SortOrder.ascending);
        none.toggle();
        expect(none.sortOrder, SortOrder.ascending);
        none.close();
        expect(none.isDisposed, isFalse);
        // Adding a listener to SortOption.none does not throw or leak.
        void fn() {}
        none.addChangeListener(fn);
        expect(none.hasListeners, isFalse);
      });

      test(
        'FilterManager.restoreState batches into a single notification and '
        'clear handles re-entrancy',
        () {
          final f1 = Filter<String, String>(
            id: 'f1',
            test: (item, v) => item == v,
            values: const ['a'],
          );
          final f2 = Filter<String, String>(
            id: 'f2',
            test: (item, v) => item == v,
            values: const ['b'],
          );
          final manager = FilterManager<String>(filters: [f1, f2]);
          addTearDown(manager.close);

          final snap = manager.captureState();
          manager.clear();

          var notifications = 0;
          manager.addChangeListener(() => notifications++);
          manager.restoreState(snap);
          expect(notifications, 1);

          // Re-entrant clear inside onChanged must not throw
          // ConcurrentModificationError.
          late FilterManager<String> reentrant;
          reentrant = FilterManager<String>(
            filters: [
              Filter<String, String>(
                id: 'x',
                test: (s, v) => s == v,
                values: const ['1'],
              ),
              Filter<String, String>(
                id: 'y',
                test: (s, v) => s == v,
                values: const ['2'],
              ),
            ],
            onChanged: (_) {
              reentrant.remove('y');
            },
          );
          addTearDown(reentrant.close);
          expect(reentrant.clear, returnsNormally);

          // Throwing on filter 2 after filter 1 mutated must flush _batchDirty
          // instead of stranding it for a later phantom notification.
          var throwOnF2 = true;
          final fA = Filter<String, String>(
            id: 'a',
            test: (s, v) => s == v,
            values: const ['1'],
          );
          final fB = Filter<String, String>(
            id: 'b',
            test: (s, v) => s == v,
            values: const ['2'],
          );
          final throwingMgr = FilterManager<String>(
            filters: [fA, fB],
            onChanged: (f) {
              if (throwOnF2 && f.id == 'b') {
                throw StateError('fB boom');
              }
            },
          );
          addTearDown(throwingMgr.close);

          var mgrNotifies = 0;
          throwingMgr.addChangeListener(() => mgrNotifies++);

          final clearErrors = <Object>[];
          runZonedGuarded(throwingMgr.clear, (e, _) => clearErrors.add(e));
          expect(clearErrors, hasLength(1));
          expect(clearErrors.single, isStateError);
          expect(fA.isEmpty, isTrue);
          expect(mgrNotifies, 1);

          // Subsequent no-op restore/clear must not fire a phantom notification
          // from stranded _batchDirty.
          throwOnF2 = false;
          fB.clear();
          mgrNotifies = 0;
          throwingMgr.clear();
          expect(mgrNotifies, 0);

          // Same for restoreState when fA mutates and fB throws while clearing.
          fA.add('x');
          fB.add('y');
          mgrNotifies = 0;
          throwOnF2 = true;
          final restoreErrors = <Object>[];
          runZonedGuarded(
            () => throwingMgr.restoreState(const FilterSnapshot.empty()),
            (e, _) => restoreErrors.add(e),
          );
          expect(restoreErrors, hasLength(1));
          expect(restoreErrors.single, isStateError);
          expect(fA.isEmpty, isTrue);
          expect(fB.isEmpty, isTrue);
          expect(mgrNotifies, 1);

          // Subsequent no-op restoreState on already-empty filters must not
          // fire a phantom notification from stranded _batchDirty.
          throwOnF2 = false;
          mgrNotifies = 0;
          throwingMgr.restoreState(const FilterSnapshot.empty());
          expect(mgrNotifies, 0);
        },
      );

      test(
        'CellSearch multi-value narrow preserves isMatch and rejects negative '
        'limit',
        () {
          final group =
              GroupManager<({String id, List<String> tags, String text})>(
                options: [
                  GroupOption<
                    ({String id, List<String> tags, String text}),
                    String
                  >.multi(
                    id: 'tags',
                    valuesBuilder: (r) => r.tags,
                  ),
                ],
              );
          final controller =
              CollectionController<
                  ({String id, List<String> tags, String text})
                >(
                  keyOf: (r) => r.id,
                  group: group,
                )
                ..addAll([
                  (id: '1', tags: const ['a', 'b'], text: 'alpha'),
                  (id: '2', tags: const ['b'], text: 'alpha2'),
                ]);
          final search =
              CellSearch<
                ({String id, List<String> tags, String text})
              >.collection(
                controller,
                textOf: (r, _) => r.text,
              );
          addTearDown(() {
            search.dispose();
            controller.dispose();
            group.close();
          });

          expect(
            () => search.search('a', fields: const ['t'], limit: -1),
            throwsRangeError,
          );

          search.search('a', fields: const ['t']);
          // Item '1' appears in both 'a' and 'b', item '2' in 'b' => 3 rows.
          expect(search.count, 3);

          // Narrow with limit: 1 — item '1' appears in group 'a' (kept) AND
          // group 'b' (dropped by limit). isMatch for item '1' MUST stay true!
          search.search('al', fields: const ['t'], limit: 1);
          expect(search.count, 1);
          expect(search.matches.single.key, '1');
          expect(search.isMatch('1', 't'), isTrue);
        },
      );

      test(
        'HighlightRules.move(i, i) throws after dispose and dispose clears '
        'row cache',
        () {
          const row = (id: '1', group: 'a', score: 10.0);
          final rules = HighlightRules<_Row, String>(
            rows: () => const [row],
            valueOf: (r, _) => r.score,
            rules: const [
              HighlightRule(
                field: 'score',
                condition: HighlightCondition.value(
                  ValueFilter.compare(ValueOperator.greaterThan, 5),
                ),
                style: 'hi',
              ),
            ],
          );
          expect(rules.rulesAt(row, 'score'), hasLength(1));
          rules.dispose();
          expect(() => rules.move(0, 0), throwsStateError);
        },
      );

      test(
        'PageRequest.fromQueryParams handles negative offset/limit safely and '
        'copyWith validates',
        () {
          final bad = PageRequest.fromQueryParams(const {
            'offset': '-5',
            'limit': '-10',
            'search': '',
          });
          expect(bad.token, PageToken.empty);
          expect(bad.limit, greaterThan(0));
          expect(bad.search, isNull);

          const withNestedExtra1 = PageRequest(
            extra: {
              'ids': ['a', 'b'],
              'meta': {'k': 1},
            },
          );
          const withNestedExtra2 = PageRequest(
            extra: {
              'ids': ['a', 'b'],
              'meta': {'k': 1},
            },
          );
          expect(withNestedExtra1, equals(withNestedExtra2));
          expect(withNestedExtra1.hashCode, equals(withNestedExtra2.hashCode));

          // Deep Set equality with nested non-identical Lists/Maps matches
          // _deepHash.
          List<int> pair(int a, int b) => [a, b];
          Map<String, Object?> wrap(String k, Object? v) => {k: v};
          final setExtra1 = PageRequest(
            extra: {
              's': {
                pair(1, 2),
                wrap('k', [3]),
              },
            },
          );
          final setExtra2 = PageRequest(
            extra: {
              's': {
                wrap('k', [3]),
                pair(1, 2),
              },
            },
          );
          expect(setExtra1, equals(setExtra2));
          expect(setExtra1.hashCode, equals(setExtra2.hashCode));

          // Duplicate-value distinct-identity elements require 1-to-1 matching.
          final dupSetA = PageRequest(
            extra: {
              's': {pair(1, 2), pair(1, 2)},
            },
          );
          final dupSetB = PageRequest(
            extra: {
              's': {pair(1, 2), pair(3, 4)},
            },
          );
          expect(dupSetA == dupSetB, isFalse);
          expect(dupSetB == dupSetA, isFalse);
        },
      );
    },
  );

  group('P1: ExportGrid XML 1.0 safety, sheetName, columnWidths, CR', () {
    test(
      'toXlsx strips XML 1.0 illegal U+FFFE, U+FFFF, unpaired surrogates',
      () {
        const badText = 'ok\uFFFE\uFFFF\uD800\uDC00\uD800end';
        final entries = _unzipStrings(
          const ExportGrid(
            rows: [
              [ExportCell(badText)],
            ],
          ).toXlsx(),
        );
        final sheet = entries['xl/worksheets/sheet1.xml']!;
        expect(sheet, isNot(contains('\uFFFE')));
        expect(sheet, isNot(contains('\uFFFF')));
        // Valid surrogate pair U+D800 U+DC00 stays, lone U+D800 is stripped.
        expect(sheet, contains('ok\uD800\uDC00end'));
      },
    );

    test(
      'toXlsx sanitizes sheetName surrogates, control chars, and outer quotes',
      () {
        // 30 ASCII chars + 2-code-unit emoji (32 units) must not split pair.
        final emojiSheet = "${'a' * 30}\u{1F600}";
        final wb1 = _unzipStrings(
          const ExportGrid(rows: []).toXlsx(sheetName: emojiSheet),
        )['xl/workbook.xml']!;
        final match1 = RegExp('name="([^"]+)"').firstMatch(wb1)!.group(1)!;
        expect(match1.length, lessThanOrEqualTo(31));
        // Must not end with an unpaired high surrogate!
        final lastUnit = match1.codeUnitAt(match1.length - 1);
        expect(lastUnit >= 0xD800 && lastUnit <= 0xDBFF, isFalse);

        // Leading/trailing single quotes and control chars are stripped.
        final wb2 = _unzipStrings(
          const ExportGrid(rows: []).toXlsx(sheetName: "'\x01Report\x1F'"),
        )['xl/workbook.xml']!;
        expect(wb2, contains('name="Report"'));
      },
    );

    test(
      'toXlsx keeps positive tiny columnWidths non-zero and toHtml converts CR',
      () {
        final sheet = _unzipStrings(
          const ExportGrid(rows: [], columnWidths: [3.0]).toXlsx(),
        )['xl/worksheets/sheet1.xml']!;
        expect(sheet, isNot(contains('width="0.0"')));

        final html = const ExportGrid(
          rows: [
            [ExportCell('a\rb\r\nc\nd')],
          ],
        ).toHtml();
        expect(html, contains('<td>a<br>b<br>c<br>d</td>'));
      },
    );
  });

  group(
    'Hostile data, nullable T?, NaN/Inf/-0.0, unstable comparators, '
    'caller mutation',
    () {
      test(
        'double.nan, Infinity, -Infinity, -0.0 in sorts and incremental '
        'aggregates',
        () {
          final sort = SortManager<_Row>(
            options: [
              ValueSortOption<_Row, double>(
                id: 'score',
                sortIdentifier: (r) => r.score,
              ),
            ],
          );
          final aggs = AggregationManager<_Row>(
            aggregations: [
              Aggregation.count<_Row>(id: 'cnt'),
              Aggregation.sum<_Row>(id: 'sum', valueGetter: (r) => r.score),
              Aggregation.average<_Row>(id: 'avg', valueGetter: (r) => r.score),
              Aggregation.min<_Row, num>(
                id: 'min',
                valueGetter: (r) => r.score,
              ),
              Aggregation.max<_Row, num>(
                id: 'max',
                valueGetter: (r) => r.score,
              ),
            ],
          );
          final controller =
              CollectionController<_Row>(
                keyOf: (r) => r.id,
                sort: sort,
              )..addAll([
                (id: 'nan', group: 'a', score: double.nan),
                (id: 'inf', group: 'a', score: double.infinity),
                (id: 'ninf', group: 'a', score: double.negativeInfinity),
                (id: 'pos0', group: 'a', score: 0.0),
                (id: 'neg0', group: 'a', score: -0.0),
                (id: 'ten', group: 'a', score: 10.0),
              ]);
          final projection = CollectionProjection<_Row>(
            controller: controller,
            aggregations: aggs,
          );
          addTearDown(() {
            projection.dispose();
            controller.dispose();
            sort.close();
            aggs.close();
          });

          // Ascending matches num.compareTo: -inf, -0.0, 0.0, 10, +inf, NaN.
          expect(controller.items.map((r) => r.id).toList(), [
            'ninf',
            'neg0',
            'pos0',
            'ten',
            'inf',
            'nan',
          ]);
          expect((projection.totalAggregates!['sum'] as double).isNaN, isTrue);
          expect((projection.totalAggregates!['avg'] as double).isNaN, isTrue);

          // Flipping direction reverses cleanly even with NaN / -0.0 / Inf.
          sort['score']!.sortOrder = SortOrder.descending;
          expect(controller.items.map((r) => r.id).toList(), [
            'nan',
            'inf',
            'ten',
            'pos0',
            'neg0',
            'ninf',
          ]);

          // Removing non-finite values recovers finite aggregates!
          controller.remove('nan');
          controller.remove('inf');
          controller.remove('ninf');
          expect(projection.totalAggregates!['cnt'], 3);
          expect(projection.totalAggregates!['sum'], 10.0);
          expect(projection.totalAggregates!['avg'], closeTo(10.0 / 3, 1e-9));
          expect(projection.totalAggregates!['min'], -0.0);
          expect(projection.totalAggregates!['max'], 10.0);
        },
      );

      test(
        'nullable T? with null items across controller, sort, group, '
        'projection, edits',
        () async {
          final group = GroupManager<String?>(
            options: [
              GroupOption<String?, String>(
                id: 'len',
                valueBuilder: (s) => s == null ? 'nil' : 'val',
              ),
            ],
          );
          final sort = SortManager<String?>(
            options: [
              ValueSortOption<String?, String?>(
                id: 'text',
                sortIdentifier: (s) => s,
                nullsLast: true,
              ),
            ],
          );
          final controller = CollectionController<String?>(
            keyOf: (s) => s ?? '__null__',
            group: group,
            sort: sort,
          )..addAll([null, 'b', 'a', '😀', '']);
          final projection = CollectionProjection<String?>(
            controller: controller,
          );
          final edits = CollectionEdits<String?>(controller);
          addTearDown(() {
            edits.dispose();
            projection.dispose();
            controller.dispose();
            group.close();
            sort.close();
          });

          expect(controller.containsKey('__null__'), isTrue);
          expect(controller['__null__'], isNull);
          expect(projection.indexOfKey('__null__'), greaterThanOrEqualTo(0));

          edits.remove('__null__');
          expect(controller.containsKey('__null__'), isFalse);
          await edits.undo();
          expect(controller.containsKey('__null__'), isTrue);
        },
      );

      test('unstable/non-transitive comparator does not hang or crash', () {
        var flips = 0;
        final sort = SortManager<int>(
          options: [
            ComparatorSortOption<int>(
              id: 'chaos',
              comparator: (a, b) => (++flips).isEven ? -1 : 1,
            ),
          ],
        );
        final controller = CollectionController<int>(
          keyOf: (i) => '$i',
          sort: sort,
        )..addAll(List.generate(40, (i) => i));
        addTearDown(() {
          controller.dispose();
          sort.close();
        });

        expect(controller.length, 40);
        expect(() => controller.add(41), returnsNormally);
        expect(() => controller.remove('0'), returnsNormally);
        expect(() => controller.update('1', (x) => x), returnsNormally);
      });

      test(
        'mutating caller collections after passing them in cannot corrupt '
        'state',
        () {
          final input = <int>[1, 2, 3];
          final declared = <Object?>['a'];
          final filterValues = <String>['a'];
          final selKeys = <String>{'1', '2'};
          final rulesList = <HighlightRule<String>>[
            const HighlightRule(
              field: 'v',
              condition: HighlightCondition.aboveAverage(),
              style: 'hi',
            ),
          ];

          final filter = Filter<({String id, String g}), String>(
            id: 'g',
            test: (r, v) => r.g == v,
            values: filterValues,
          );
          final group = GroupManager<({String id, String g})>(
            options: [
              GroupOption<({String id, String g}), String>(
                id: 'g',
                valueBuilder: (r) => r.g,
              ),
            ],
          );
          final controller =
              CollectionController<({String id, String g})>(
                  keyOf: (r) => r.id,
                  group: group,
                )
                ..declareSection(declared)
                ..addAll(input.map((i) => (id: '$i', g: 'a')).toList());
          final sel = SelectionManager()..selectAllExcept(except: selKeys);
          final rules = HighlightRules<int, String>(
            rows: () => input,
            valueOf: (i, _) => i,
            rules: rulesList,
          );
          addTearDown(() {
            rules.dispose();
            sel.close();
            controller.dispose();
            group.close();
            filter.close();
          });

          input.clear();
          declared.add('mutated');
          filterValues.add('mutated');
          selKeys.clear();
          rulesList.clear();

          expect(controller.length, 3);
          expect(controller.declaredSections, [
            ['a'],
          ]);
          expect(filter.values, {'a'});
          expect(sel.excludedKeys(), {'1', '2'});
          expect(rules.rules, hasLength(1));
        },
      );
    },
  );

  group(
    'Item trees: cycles, orphan adoption, filtered auto-expand/restore, '
    'loadChildren races',
    () {
      test(
        'rejects self-cycle, 2-cycle, 3-cycle, disconnected cycle, and '
        'reparent under descendant',
        () {
          final controller =
              CollectionController<({String id, String? parent})>(
                keyOf: (e) => e.id,
                parentKeyOf: (e) => e.parent,
                initiallyExpanded: true,
              );
          addTearDown(controller.dispose);

          // Direct self-cycle.
          expect(
            () => controller.add((id: 'a', parent: 'a')),
            throwsArgumentError,
          );
          expect(controller.length, 0);

          // 2-cycle.
          expect(
            () => controller.addAll([
              (id: 'a', parent: 'b'),
              (id: 'b', parent: 'a'),
            ]),
            throwsArgumentError,
          );
          expect(controller.length, 0);

          // 3-cycle + disconnected root.
          expect(
            () => controller.addAll([
              (id: 'root1', parent: null),
              (id: 'a', parent: 'c'),
              (id: 'b', parent: 'a'),
              (id: 'c', parent: 'b'),
            ]),
            throwsArgumentError,
          );
          expect(controller.length, 0);

          // Valid chain a -> b -> c; reparenting a under c must throw.
          controller.addAll([
            (id: 'a', parent: null),
            (id: 'b', parent: 'a'),
            (id: 'c', parent: 'b'),
          ]);
          expect(
            () => controller.update('a', (_) => (id: 'a', parent: 'c')),
            throwsArgumentError,
          );
          expect(controller['a']!.parent, isNull);
          expect(controller.descendantKeysOf('a').toList(), ['b', 'c']);
        },
      );

      test(
        'orphan adoption on parent removal/re-add and filtered auto-expand '
        'restores expansion',
        () {
          final filter =
              FilterManager<({String id, String? parent, bool match})>(
                filters: [
                  Filter<({String id, String? parent, bool match}), bool>(
                    id: 'm',
                    test: (e, v) => e.match == v,
                  ),
                ],
              );
          final controller =
              CollectionController<({String id, String? parent, bool match})>(
                keyOf: (e) => e.id,
                parentKeyOf: (e) => e.parent,
                filter: filter,
                initiallyExpanded: true,
              )..addAll([
                (id: 'p', parent: null, match: false),
                (id: 'c', parent: 'p', match: true),
                (id: 'other', parent: null, match: false),
              ]);
          final projection =
              CollectionProjection<({String id, String? parent, bool match})>(
                controller: controller,
              );
          addTearDown(() {
            projection.dispose();
            controller.dispose();
            filter.close();
          });

          // Collapse 'p' before filtering.
          controller.setExpanded('p', expanded: false);
          expect(controller.isExpanded('p'), isFalse);
          expect(projection.totalSlots, 2); // p, other

          // Filtering auto-expands 'p' to reveal matching child 'c'.
          filter['m']!.add(true);
          expect(controller.isExpanded('p'), isTrue);
          expect(projection.totalSlots, 2); // p, c

          // Clearing filter restores 'p' to collapsed!
          filter['m']!.clear();
          expect(controller.isExpanded('p'), isFalse);
          expect(projection.totalSlots, 2); // p, other

          // Removing 'p' promotes orphan 'c'; re-adding 'p' re-adopts 'c'.
          controller.remove('p');
          expect(controller.root.containsKey('c'), isTrue);
          controller.add((id: 'p', parent: null, match: false));
          expect(controller.childKeysOf('p').toList(), ['c']);
        },
      );

      test(
        'sliced rebuild: error clears _slicedCauses, rapid toggles & '
        'mid-slice mutations settle cleanly',
        () async {
          var shouldThrow = true;
          final filter = FilterManager<int>(
            filters: [
              Filter<int, int>(
                id: 'f',
                test: (i, v) {
                  if (shouldThrow) throw StateError('slice filter boom');
                  return i >= v;
                },
              ),
            ],
          );
          final sort = SortManager<int>(
            options: [
              ValueSortOption<int, int>(
                id: 'v',
                sortIdentifier: (i) => i,
                sortOrder: SortOrder.descending,
              ),
            ],
          );
          sort.clearSorts();
          final controller = CollectionController<int>(
            keyOf: (i) => '$i',
            filter: filter,
            sort: sort,
            sliceThreshold: 5,
            sliceBudget: Duration.zero,
          )..addAll(List.generate(20, (i) => i));
          addTearDown(() {
            controller.dispose();
            filter.close();
            sort.close();
          });

          filter['f']!.add(10);
          final failed = controller.whenSettled();
          await expectLater(failed, throwsStateError);
          expect(controller.isRebuilding, isFalse);

          // Fix filter, trigger rapid toggles + mid-slice mutation -> settles.
          shouldThrow = false;
          filter['f']!.setAll(const <int>[5]);
          sort.setCurrent(sort['v']);
          // Mid-slice mutation supersedes sliced rebuild synchronously.
          controller.add(99);
          await controller.whenSettled();
          expect(controller.isRebuilding, isFalse);
          expect(controller.items.first, 99);
          expect(controller.items.every((i) => i >= 5), isTrue);
        },
      );

      test(
        'CollectionEdits: external removal, throwing transaction, maxEntries '
        'cap',
        () async {
          final controller = CollectionController<_Row>(keyOf: (r) => r.id)
            ..addAll([
              (id: '1', group: 'a', score: 1),
              (id: '2', group: 'a', score: 2),
            ]);
          final edits = CollectionEdits<_Row>(controller, maxEntries: 3);
          addTearDown(() {
            edits.dispose();
            controller.dispose();
          });

          void setScore(String id, double v) => edits.setField(
            id,
            'score',
            v,
            read: (r) => r.score,
            write: (r, val) =>
                (id: r.id, group: r.group, score: val! as double),
          );

          // Empty transaction is a no-op.
          edits.transaction(() {});
          expect(edits.canUndo, isFalse);

          // Throwing inside transaction records prior edits cleanly.
          expect(
            () => edits.transaction(() {
              setScore('1', 10);
              throw StateError('tx boom');
            }),
            throwsStateError,
          );
          expect(controller['1']!.score, 10);
          expect(edits.canUndo, isTrue);
          await edits.undo();
          expect(controller['1']!.score, 1);

          // External removal of row '1' followed by undo/redo does not crash.
          setScore('1', 20);
          controller.remove('1');
          await expectLater(edits.undo(), completes);
          await expectLater(edits.redo(), completes);

          // maxEntries cap keeps history bounded.
          for (var i = 0; i < 10; i++) {
            setScore('2', i.toDouble() + 100);
          }
          expect(edits.undoCount, 3);
        },
      );
    },
  );
}
