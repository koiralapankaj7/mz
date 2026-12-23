import 'dart:async';

import 'package:mz_collection/export.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection/scheduling.dart';
import 'package:test/test.dart';

class _Box {
  _Box(this.id, this.value);
  final String id;
  final int value;
}

void main() {
  group('QA Pass 1 P0 regressions', () {
    test('P0-1: Node.remove matches by key for non-identical copies', () {
      final node = Node<_Box>(id: 'root', keyOf: (b) => b.id);
      addTearDown(node.close);
      node.add(_Box('1', 10));
      // Different instance, same key.
      expect(node.remove(_Box('1', 10))?.id, '1');
      expect(node.length, 0);
      expect(node.containsKey('1'), isFalse);
    });

    test(
      'P0-2: bindStream & bindEvents with cancelOnError clean up & stop timers',
      () async {
        final s = StreamController<List<String>>();
        final controller = CollectionController<String>(keyOf: (x) => x);
        addTearDown(() async {
          controller.dispose();
          await s.close();
        });

        final errors = <Object>[];
        controller.bindStream(
          s.stream,
          id: 'k',
          coalesce: const Duration(milliseconds: 30),
          cancelOnError: true,
          onError: (e, _) => errors.add(e),
        );
        s
          ..add(['stale'])
          ..addError(StateError('boom'));
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(errors, hasLength(1));
        expect(controller.activeStreamCount, 0);
        expect(controller.isEmpty, isTrue);
        expect(controller.unbindStream('k'), isFalse);
      },
    );

    test(
      'P0-3: _removalKeepsGroupOrder handles negative ranks from prependAll',
      () {
        final groups = GroupManager<({String id, String g})>(
          options: [
            GroupOption<({String id, String g}), String>(
              id: 'g',
              valueBuilder: (x) => x.g,
            ),
          ],
        );
        final controller = CollectionController<({String id, String g})>(
          keyOf: (x) => x.id,
          group: groups,
        );
        addTearDown(() {
          controller.dispose();
          groups.close();
        });

        controller
          ..addAll([(id: '1', g: 'B')])
          ..prependAll([
            (id: '2', g: 'A'),
            (id: '3', g: 'B'),
          ]);
        // Negative ranks: '2'(A) < '3'(B) < '1'(B). Order: [A, B].
        expect(controller.root.children.map((n) => n.id).toList(), [
          'g:A',
          'g:B',
        ]);

        // Remove '2' (only item in A) and add back or remove '3' -> B first.
        controller
          ..prependAll([(id: '4', g: 'C')])
          ..removeAll(['4', '2']);
        expect(controller.root.children.map((n) => n.id).toList(), ['g:B']);
      },
    );

    test('P0-4: _patchSorted preserves null items for nullable T', () {
      final sort = SortManager<String?>(
        options: [
          ValueSortOption<String?, String>(
            id: 'v',
            sortIdentifier: (s) => s,
          ),
        ],
      );
      final controller = CollectionController<String?>(
        keyOf: (s) => s ?? 'null-key',
        sort: sort,
      );
      addTearDown(() {
        controller.dispose();
        sort.close();
      });

      controller
        ..addAll(['b', 'a'])
        ..add(null);
      expect(controller.length, 3);
      sort.toggleOrder();
      expect(controller.items.toList(), ['b', 'a', null]);

      controller.remove('null-key');
      sort.setSortOrder(SortOrder.ascending);
      expect(controller.items.toList(), ['a', 'b']);
    });

    test('P0-5: CellSearch.collection does not crash after dispose()', () {
      final controller = CollectionController<String>(keyOf: (s) => s)
        ..addAll(['alpha', 'beta']);
      final search = CellSearch<String>.collection(
        controller,
        textOf: (s, _) => s,
      )..search('a', fields: const ['v']);
      addTearDown(controller.dispose);

      search.dispose();
      controller.add('gamma');
      expect(search.count, 0);
      expect(search.matches, isEmpty);
      expect(search.isMatch('alpha', 'v'), isFalse);
    });

    test(
      'P0-6: SortManager.reverseOrder honors CustomSortOption(caseSensitive)',
      () {
        final opt = CustomSortOption<String>(
          id: 's',
          caseSensitive: true,
          values: [SortValue<String>(id: 'v', value: (s) => s)],
        );
        final manager = SortManager<String>(options: [opt]);
        addTearDown(manager.close);

        final asc = manager.sort(['a', 'A']);
        expect(asc, ['A', 'a']);
        manager.setSortOrder(SortOrder.descending);
        expect(manager.reverseOrder(asc), ['a', 'A']);
      },
    );
  });

  group('QA Pass 1 P1 regressions', () {
    test('P1: SortManager.remove detaches option listener', () {
      var notifications = 0;
      final opt = ValueSortOption<int, int>(
        id: 'n',
        sortIdentifier: (x) => x,
      );
      final manager = SortManager<int>(options: [opt]);
      addTearDown(manager.close);
      manager.addChangeListener(() => notifications++);
      manager.remove('n');
      expect(notifications, 1);
      opt.toggle();
      expect(notifications, 1);
    });

    test('P1: Filter.add on singleSelect is a no-op for same value', () {
      var calls = 0;
      final f = Filter<String, String>(
        id: 'q',
        test: (item, v) => item == v,
        singleSelect: true,
        values: const ['a'],
        onChanged: (_) => calls++,
      );
      addTearDown(f.close);
      expect(f.add('a'), isFalse);
      expect(calls, 0);
    });

    test('P1: FilterSnapshot._parseValue parses 1.0 as double on VM & JS', () {
      final snap = FilterSnapshot.fromQueryString('filter.price=1.0');
      expect(snap['price'], [1.0]);
      expect(snap['price']!.single, isA<num>());
    });

    test('P1: Schedule.cycles excludes downstream non-cycle tasks', () {
      final d = DateTime.utc(2025, 1, 1);
      final s = Schedule<String>(
        tasks: [
          ScheduleTask(key: 'a', start: d, end: d),
          ScheduleTask(key: 'b', start: d, end: d),
          ScheduleTask(key: 'c', start: d, end: d),
        ],
        links: const [
          ScheduleLink(from: 'a', to: 'b'),
          ScheduleLink(from: 'b', to: 'a'),
          ScheduleLink(from: 'b', to: 'c'),
        ],
      );
      expect(s.cycles(), [
        {'a', 'b'},
      ]);
    });

    test(
      'P1: ExportGrid.toXlsx clamps small widths and ignores non-finite',
      () {
        const grid = ExportGrid(
          header: ['A', 'B', 'C'],
          rows: [
            [ExportCell('1', 1), ExportCell('2', 2), ExportCell('3', 3)],
          ],
          columnWidths: [2.0, double.nan, double.infinity],
        );
        final bytes = grid.toXlsx();
        expect(bytes, isNotEmpty);
      },
    );

    test('P1: HighlightRules.collection returns empty after dispose()', () {
      final controller = CollectionController<({String id, double v})>(
        keyOf: (x) => x.id,
      )..addAll([(id: '1', v: 10), (id: '2', v: double.infinity)]);
      final rules = HighlightRules<({String id, double v}), String>.collection(
        controller,
        valueOf: (x, _) => x.v,
        rules: const [
          HighlightRule<String>(
            field: 'v',
            condition: HighlightCondition.aboveAverage(),
            style: 'hi',
          ),
        ],
      );
      addTearDown(controller.dispose);

      // Removing infinity must not poison average stats to NaN.
      controller.remove('2');
      expect(rules.barFraction(controller['1']!, 'v'), isNot(isNaN));

      rules.dispose();
      controller.add((id: '3', v: 20));
      expect(rules.rulesAt(controller['3']!, 'v'), isEmpty);
      expect(rules.barFraction(controller['3']!, 'v'), isNull);
    });

    test('P1: CollectionProjection.totalAggregates safe after dispose()', () {
      final agg = AggregationManager<int>(
        aggregations: [Aggregation.sum<int>(id: 's', valueGetter: (x) => x)],
      );
      final controller = CollectionController<int>(keyOf: (x) => '$x')
        ..addAll([1, 2, 3]);
      final projection = CollectionProjection<int>(
        controller: controller,
        aggregations: agg,
      );
      addTearDown(() {
        controller.dispose();
        agg.close();
      });

      expect(projection.totalAggregates?['s'], 6);
      projection.dispose();
      expect(projection.totalAggregates, isNull);
    });

    test(
      'P1: re-entrant listener does not clobber outer controller.changes',
      () {
        final controller = CollectionController<String>(keyOf: (s) => s);
        addTearDown(controller.dispose);

        var reentered = false;
        List<CollectionChange>? secondSaw;
        controller
          ..addListener(() {
            if (!reentered) {
              reentered = true;
              controller.add('b');
            }
          })
          ..addListener(() {
            secondSaw ??= List.of(controller.changes);
          });

        controller.add('a');
        expect(secondSaw, isNotEmpty);
      },
    );

    test(
      'P1: CollectionEdits empty transaction does not spuriously notify',
      () {
        final controller = CollectionController<String>(keyOf: (s) => s)
          ..add('a');
        final edits = CollectionEdits<String>(controller);
        addTearDown(() {
          edits.dispose();
          controller.dispose();
        });

        var notifications = 0;
        edits.addListener(() => notifications++);
        edits.transaction(() {});
        expect(notifications, 0);
      },
    );

    test(
      'P1: _TrackedStreamSubscription.onDone preserves internal cleanup',
      () async {
        final s = StreamController<List<String>>();
        final controller = CollectionController<String>(keyOf: (x) => x);
        addTearDown(controller.dispose);

        var customDone = false;
        final sub = controller.bindStream(
          s.stream,
          id: 'db',
          coalesce: const Duration(milliseconds: 50),
        )..onDone(() => customDone = true);

        s.add(['hello']);
        await s.close();

        expect(customDone, isTrue);
        expect(controller.activeStreamCount, 0);
        expect(controller['hello'], 'hello');
        await sub.cancel();
      },
    );
  });

  group('QA Pass 2 P1 regressions', () {
    test(
      'Pass2 P1-1: asFuture() flushes coalesced data & cleans up tracking',
      () async {
        final controller = CollectionController<int>(keyOf: (i) => '$i');
        addTearDown(controller.dispose);
        final sc = StreamController<Iterable<int>>();
        final sub = controller.bindStream(
          sc.stream,
          id: 'q',
          coalesce: const Duration(milliseconds: 50),
        );
        final done = sub.asFuture<String>('ok');
        sc.add([1, 2]);
        await sc.close();
        expect(await done, 'ok');
        expect(controller.activeStreamCount, 0);
        expect(controller.length, 2);
        await sub.cancel();

        // Error path via asFuture cancels timer and cleans up.
        final sc2 = StreamController<Iterable<int>>();
        addTearDown(sc2.close);
        final sub2 = controller.bindStream(
          sc2.stream,
          id: 'q2',
          coalesce: const Duration(milliseconds: 30),
        );
        final failed = sub2.asFuture<void>();
        sc2
          ..add([99])
          ..addError(StateError('fail'));
        await expectLater(failed, throwsStateError);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(controller.activeStreamCount, 0);
        expect(controller['99'], isNull);
        await sub2.cancel();
      },
    );

    test(
      'Pass2 P1-2: sync stream onListen close does not throw LateInit',
      () async {
        final controller = CollectionController<int>(keyOf: (i) => '$i');
        addTearDown(controller.dispose);
        final sc = StreamController<Iterable<int>>(sync: true);
        sc.onListen = () {
          sc.add([1, 2]);
          unawaited(sc.close());
        };
        controller.bindStream(sc.stream, id: 'sync');
        await Future<void>.delayed(Duration.zero);
        expect(controller.length, 2);
        expect(controller.activeStreamCount, 0);
      },
    );

    test(
      'Pass2 P1-3: CustomSortOption.current change + flip sorts by new field',
      () {
        final byName = SortValue<({String id, String name, int score})>(
          id: 'name',
          value: (x) => x.name,
        );
        final byScore = SortValue<({String id, String name, int score})>(
          id: 'score',
          value: (x) => x.score,
        );
        final custom = CustomSortOption<({String id, String name, int score})>(
          id: 'field',
          values: [byName, byScore],
          sortOrder: SortOrder.ascending,
        );
        final sort = SortManager<({String id, String name, int score})>(
          options: [custom],
        );
        final controller =
            CollectionController<({String id, String name, int score})>(
              keyOf: (x) => x.id,
              sort: sort,
            )..addAll([
              (id: '1', name: 'A', score: 20),
              (id: '2', name: 'B', score: 10),
              (id: '3', name: 'C', score: 30),
            ]);
        addTearDown(() {
          controller.dispose();
          sort.close();
        });

        controller.configure(() {
          custom
            ..setCurrentIndex(1)
            ..sortOrder = SortOrder.descending;
        });
        expect(controller.items.map((x) => x.id).toList(), ['3', '1', '2']);
      },
    );

    test(
      'Pass2 P1-4: GroupManager.setAll detaches overwritten duplicate IDs',
      () {
        final a1 = GroupOption<int, int>(id: 'a', valueBuilder: (x) => x);
        final a2 = GroupOption<int, int>(
          id: 'a',
          valueBuilder: (x) => x,
          order: 1,
        );
        final manager = GroupManager<int>();
        addTearDown(manager.close);
        var calls = 0;
        manager.addChangeListener(() => calls++);

        manager.setAll([a1, a2]);
        calls = 0;
        a1.order = 99;
        expect(calls, 0);

        final b = GroupOption<int, int>(id: 'b', valueBuilder: (x) => x);
        manager
          ..setAll([b, b])
          ..remove('b');
        calls = 0;
        b.order = 5;
        expect(calls, 0);
      },
    );
  });

  group('QA Pass 3 P1 regressions', () {
    test('Pass3 P1-1: clearing sort while ungrouped clears _sortedBy', () {
      final price = ValueSortOption<({String id, String g, int p}), int>(
        id: 'price',
        sortIdentifier: (x) => x.p,
      );
      final sort = SortManager<({String id, String g, int p})>(
        options: [price],
      );
      final group = GroupManager<({String id, String g, int p})>();
      final controller =
          CollectionController<({String id, String g, int p})>(
            keyOf: (x) => x.id,
            sort: sort,
            group: group,
          )..addAll([
            (id: '1', g: 'g', p: 20),
            (id: '2', g: 'g', p: 10),
            (id: '3', g: 'g', p: 30),
          ]);
      addTearDown(() {
        controller.dispose();
        sort.close();
        group.close();
      });

      sort.clearSorts();
      group.add(
        GroupOption<({String id, String g, int p}), String>(
          id: 'g',
          valueBuilder: (x) => x.g,
        ),
      );
      price.sortOrder = SortOrder.descending;
      sort.setCurrent(price);
      expect(
        controller.root.children.first.flattenedItems.map((x) => x.p).toList(),
        [30, 20, 10],
      );
    });

    test('Pass3 P1-2: restoreState preserves SelectionSnapshot.inverted', () {
      final controller = CollectionController<String>(keyOf: (x) => x)
        ..addAll(['a', 'b', 'c']);
      addTearDown(controller.dispose);

      controller.restoreState(
        CollectionSnapshot(
          selection: SelectionSnapshot.allExcept(const ['a', 'deleted']),
        ),
      );
      expect(controller.selection.isInverted(), isTrue);
      expect(controller.selection.isSelected('a'), isFalse);
      expect(controller.selection.isSelected('b'), isTrue);
      expect(controller.selection.isSelected('c'), isTrue);
    });

    test('Pass3 P1-3: _patchTreeInsert rejects self-cycle immediately', () {
      final controller = CollectionController<({String id, String? parentId})>(
        keyOf: (x) => x.id,
        parentKeyOf: (x) => x.parentId,
      );
      addTearDown(controller.dispose);

      expect(
        () => controller.add((id: 'a', parentId: 'a')),
        throwsArgumentError,
      );
      expect(controller.isEmpty, isTrue);
    });

    test('Pass3 P1-4: Node.replaceWith throws on ancestor cycle', () {
      final root = Node<int>(id: 'root', keyOf: (i) => '$i');
      final child = Node<int>(id: 'c', keyOf: (i) => '$i');
      addTearDown(() {
        child.close();
        root.close();
      });
      root.addChild(child);
      expect(() => child.replaceWith(root), throwsArgumentError);
    });

    test(
      'Pass3 P1-5: Filter singleSelect setAll/addAll/replaceAll keep null',
      () {
        final f = Filter<String?, String?>(
          id: 'assignee',
          test: (item, v) => item == v,
          singleSelect: true,
        );
        addTearDown(f.close);

        f.setAll([null]);
        expect(f.values, {null});
        expect(f.apply('alice'), isFalse);
        expect(f.apply(null), isTrue);

        f.clear();
        expect(f.addAll([null]), isTrue);
        expect(f.values, {null});
        expect(f.addAll([null]), isFalse);

        f.clear();
        expect(f.replaceAll([null]), isTrue);
        expect(f.values, {null});
        expect(f.replaceAll([null]), isFalse);
      },
    );

    test('Pass3 P1-6: SortManager mutators throw StateError after close()', () {
      final sort = SortManager<int>(
        options: [ValueSortOption<int, int>(id: 'n', sortIdentifier: (x) => x)],
      )..close();
      expect(() => sort.setCurrent(null), throwsStateError);
      expect(() => sort.setCurrentById('n'), throwsStateError);
      expect(() => sort.setSortOrder(SortOrder.descending), throwsStateError);
      expect(sort.toggleOrder, throwsStateError);
    });
  });

  group('QA Pass 4 P1 regressions', () {
    test('Pass4 P1-1: HighlightRules._apply handles nullable T cleanly', () {
      final c = CollectionController<int?>(
        keyOf: (v) => v == null ? 'null' : '$v',
      )..addAll([null, 10, 20]);
      final h = HighlightRules<int?, String>.collection(
        c,
        valueOf: (v, _) => v ?? 0,
        rules: const [
          HighlightRule<String>(
            field: 'v',
            condition: HighlightCondition.aboveAverage(),
            style: 'hi',
          ),
        ],
      );
      addTearDown(() {
        h.dispose();
        c.dispose();
      });

      expect(h.rulesAt(20, 'v').map((r) => r.style), ['hi']);
      c.add(30); // avg = (0 + 10 + 20 + 30) / 4 = 15 -> 20 is still > 15
      expect(h.rulesAt(20, 'v').map((r) => r.style), ['hi']);
    });

    test('Pass4 P1-2: CellSearch preserves live null items of nullable T', () {
      final c = CollectionController<String?>(
        keyOf: (s) => s ?? '__null__',
      )..addAll([null, 'a']);
      final search = CellSearch<String?>.collection(
        c,
        textOf: (s, _) => s ?? '(blank)',
      )..search('blank', fields: const ['f']);
      addTearDown(() {
        search.dispose();
        c.dispose();
      });

      c.replaceAll([null]);
      expect(search.matches.length, 1);
      expect(search.count, 1);
      expect(search.isMatch('__null__', 'f'), isTrue);
    });

    test('Pass4 P1-3: fillSeries clamps fractional digits > 20', () {
      final out = fillSeries([
        '1.000000000000000000001',
        '1.000000000000000000002',
      ], 1);
      expect(out, hasLength(1));
    });

    test('Pass4 P1-4: FilterManager.dispose clears _customExpression', () {
      final f = Filter<int, int>(id: 'n', test: (i, v) => i == v)..add(1);
      final fm = FilterManager<int>(filters: [f])..setExpression(~f.ref);
      fm.close();
      expect(fm.hasActiveLocalFilters, isFalse);
      expect(fm.apply(1), isTrue);
    });

    test(
      'Pass4 P1-5: CollectionEdits._writeField does not corrupt on throw',
      () {
        final controller = CollectionController<({String id, String name})>(
          keyOf: (x) => x.id,
        )..add((id: 'a', name: 'Alice'));
        final edits = CollectionEdits<({String id, String name})>(controller);
        addTearDown(() {
          edits.dispose();
          controller.dispose();
        });

        expect(
          () => edits.setField(
            'a',
            'name',
            'Bob',
            read: (x) => x.name,
            write: (x, v) => throw StateError('boom'),
          ),
          throwsStateError,
        );
        expect(edits.isDirty, isFalse);
        expect(edits.dirtyFieldsOf('a'), isEmpty);
      },
    );

    test(
      'Pass4 P1-6: CollectionProjection grouped tree handles empty-string id',
      () {
        final group = GroupManager<({String id, String? parentId, String g})>(
          options: [
            GroupOption<({String id, String? parentId, String g}), String>(
              id: 'g',
              valueBuilder: (x) => x.g,
            ),
          ],
        );
        final controller =
            CollectionController<({String id, String? parentId, String g})>(
              keyOf: (x) => x.id,
              parentKeyOf: (x) => x.parentId,
              group: group,
              treeInGroups: true,
            )..addAll([
              (id: '', parentId: null, g: 'g'),
              (id: 'b', parentId: null, g: 'g'),
            ]);
        final projection =
            CollectionProjection<({String id, String? parentId, String g})>(
              controller: controller,
            );
        addTearDown(() {
          projection.dispose();
          controller.dispose();
          group.close();
        });

        // Slot 0: Header 'g', Slot 1: '' (root), Slot 2: 'b' (root, depth 0).
        expect(projection.treeAt(1)?.isBranch, isFalse);
        expect(projection.treeAt(2)?.depth, 0);
      },
    );
  });

  group('QA Pass 5 P1 regressions', () {
    test(
      'Pass5 P1-1: configure() reconciles managers even if edits() throws',
      () {
        final filter = FilterManager<({String id, String status})>(
          filters: [
            Filter<({String id, String status}), String>(
              id: 'status',
              test: (t, v) => t.status == v,
            ),
          ],
        );
        final controller = CollectionController<({String id, String status})>(
          keyOf: (t) => t.id,
          filter: filter,
        )..addAll([(id: '1', status: 'open'), (id: '2', status: 'closed')]);
        addTearDown(() {
          controller.dispose();
          filter.close();
        });

        expect(
          () => controller.configure(() {
            filter['status']!.add('open');
            throw StateError('abort');
          }),
          throwsStateError,
        );
        expect(controller.items.map((t) => t.id).toList(), ['1']);
      },
    );

    test('Pass5 P1-2: Node deep iterative clone preserves child order', () {
      var current = Node<int>(id: 'n0', keyOf: (i) => '$i');
      final root = current;
      for (var i = 1; i <= 105; i++) {
        final next = Node<int>(id: 'n$i', keyOf: (v) => '$v');
        current.addChild(next, notify: false);
        current = next;
      }
      current
        ..addChild(Node<int>(id: 'a', keyOf: (v) => '$v'), notify: false)
        ..addChild(Node<int>(id: 'b', keyOf: (v) => '$v'), notify: false)
        ..addChild(Node<int>(id: 'c', keyOf: (v) => '$v'), notify: false);

      final cloned = root.clone();
      addTearDown(() {
        cloned.close();
        root.close();
      });
      final deep = cloned.findNode('n105')!;
      expect(deep.children.map((n) => n.id).toList(), ['a', 'b', 'c']);
    });

    test(
      'Pass5 P1-3/4: Node removeChildAtIndex & moveTo enforce active state',
      () {
        final dead = Node<int>(id: 'dead', keyOf: (i) => '$i')..close();
        final child = Node<int>(id: 'child', keyOf: (i) => '$i');
        addTearDown(child.close);

        expect(() => dead.removeChildAtIndex(0), throwsStateError);
        expect(() => child.moveTo(dead), throwsStateError);
      },
    );

    test(
      'Pass5 P1-5: re-entrant load() from pagination listener loads page 2',
      () async {
        var pageCalls = 0;
        late final CollectionController<int> controller;
        controller = CollectionController<int>(
          keyOf: (i) => '$i',
          dataLoader: (req) async {
            pageCalls++;
            if (pageCalls == 1) {
              return const PageResponse(
                items: [1, 2],
                nextToken: PageToken.offset(2),
              );
            }
            return const PageResponse(items: [3, 4], nextToken: PageToken.end);
          },
        );
        addTearDown(controller.dispose);

        Future<void>? secondLoad;
        controller.pagination.addListener(() {
          if (pageCalls == 1 &&
              !controller.pagination.isLoading(PaginationEdge.trailing.id) &&
              controller.pagination.canLoad(PaginationEdge.trailing.id)) {
            secondLoad = controller.load();
          }
        });

        await controller.load();
        await secondLoad;
        expect(pageCalls, 2);
        expect(controller.length, 4);
      },
    );
  });

  group('QA Pass 6 P1 regressions', () {
    test(
      'Pass6 P1-1: items/length stay consistent during sliced group.clear()',
      () async {
        final gate = Completer<void>();
        final group = GroupManager<({String id, String g})>(
          options: [
            GroupOption<({String id, String g}), String>(
              id: 'g',
              valueBuilder: (x) => x.g,
            ),
          ],
        );
        final controller =
            CollectionController<({String id, String g})>(
              keyOf: (x) => x.id,
              group: group,
              sliceThreshold: 2,
              sliceBudget: Duration.zero,
              yieldSlice: () => gate.future,
            )..addAll([
              (id: '1', g: 'a'),
              (id: '2', g: 'b'),
              (id: '3', g: 'a'),
            ]);
        final projection = CollectionProjection<({String id, String g})>(
          controller: controller,
        );
        addTearDown(() {
          projection.dispose();
          controller.dispose();
          group.close();
        });

        group.clear();
        expect(controller.isRebuilding, isTrue);
        expect(controller.length, 3);
        expect(controller.isEmpty, isFalse);
        expect(controller.items.length, 3);
        expect(projection.uniqueItemCount, 3);

        gate.complete();
        await controller.whenSettled();
        expect(controller.length, 3);
      },
    );

    test('Pass6 P1-2: Node._invalidateHeight does not overflow deep trees', () {
      final root = Node<int>(id: 'n0', keyOf: (i) => '$i');
      var current = root;
      for (var i = 1; i <= 5000; i++) {
        final child = Node<int>(id: 'n$i', keyOf: (v) => '$v');
        current.addChild(child, notify: false);
        current = child;
      }
      final cloned = root.clone();
      addTearDown(() {
        cloned.close();
        root.close();
      });
      expect(cloned.findNode('n5000'), isNotNull);
    });

    test('Pass6 P1-3: fillSeries handles Infinity and overflowed numbers', () {
      expect(fillSeries(['0', 'Infinity'], 1), ['0']);
      expect(fillSeries(['Infinity', 'Infinity'], 1), ['Infinity']);
      expect(fillSeries(['-1e308', '1e308'], 1), hasLength(1));
    });

    test(
      'Pass6 P1-4: re-entrant refresh() inside startLoading preserves handOver',
      () async {
        final page = Completer<PageResponse<String>>();
        late final CollectionController<String> c;
        c = CollectionController<String>(
          keyOf: (s) => s,
          dataLoader: (req) => page.future,
        );
        addTearDown(c.dispose);

        var refreshed = false;
        c.pagination.addListener(() {
          if (!refreshed &&
              c.pagination.isLoading(PaginationEdge.trailing.id)) {
            refreshed = true;
            unawaited(c.refresh());
          }
        });

        var firstDone = false;
        final first = c.load().then((_) => firstDone = true);
        await Future<void>.delayed(Duration.zero);
        expect(firstDone, isFalse);

        page.complete(
          const PageResponse(items: ['ok'], nextToken: PageToken.end),
        );
        await first;
        expect(firstDone, isTrue);
        expect(c['ok'], 'ok');
      },
    );
  });

  group('QA Pass 7 P1 regressions', () {
    test(
      'Pass7 P1-1: Node.insertChildAt replaces existing child id cleanly',
      () {
        final parent = Node<String>(id: 'root', keyOf: (s) => s);
        final a1 = Node<String>(id: 'a', keyOf: (s) => s, items: const ['old']);
        final b = Node<String>(id: 'b', keyOf: (s) => s);
        parent.addChildren([a1, b]);

        final a2 = Node<String>(id: 'a', keyOf: (s) => s, items: const ['new']);
        parent.insertChildAt(0, a2);
        addTearDown(() {
          a1.close();
          parent.close();
        });

        expect(identical(parent.child('a'), a2), isTrue);
        expect(a1.parent, isNull);
        expect(identical(a2.parent, parent), isTrue);
        expect(parent.children.map((n) => n.id).toList(), ['a', 'b']);
      },
    );

    test(
      'Pass7 P1-2: CellSearch handles remove + re-scan of null item in T?',
      () {
        final controller = CollectionController<String?>(
          keyOf: (s) => s ?? 'null-key',
        )..add(null);
        final search = CellSearch<String?>.collection(
          controller,
          textOf: (s, _) => s ?? 'empty',
        )..search('empty', fields: const ['v']);
        addTearDown(() {
          search.dispose();
          controller.dispose();
        });

        controller
          ..remove('null-key')
          ..replaceAll([null]);
        expect(search.count, 1);
        expect(search.matches.length, 1);
      },
    );

    test(
      'Pass7 P1-3: CellSearch.count stays synced under multi-value groups',
      () {
        final group =
            GroupManager<({String id, String name, List<String> tags})>(
              options: [
                GroupOption<
                  ({String id, String name, List<String> tags}),
                  String
                >.multi(
                  id: 'tags',
                  valuesBuilder: (i) => i.tags,
                ),
              ],
            );
        final controller =
            CollectionController<({String id, String name, List<String> tags})>(
              keyOf: (i) => i.id,
              group: group,
            )..add((id: '1', name: 'Alpha', tags: const ['a', 'b']));
        final search =
            CellSearch<
                ({String id, String name, List<String> tags})
              >.collection(
                controller,
                textOf: (i, _) => i.name,
              )
              ..search('alpha', fields: const ['name']);
        addTearDown(() {
          search.dispose();
          controller.dispose();
          group.close();
        });

        expect(search.count, 2);
        expect(search.matches.length, 2);

        controller.update(
          '1',
          (_) => (id: '1', name: 'Beta', tags: const ['a', 'b']),
        );
        expect(search.count, 0);
        expect(search.matches, isEmpty);
      },
    );
  });

  group('QA Pass 8 P1 regressions', () {
    test(
      'Pass8 P1-1: Node.addChild detaches displaced child on duplicate id',
      () {
        final root = Node<int>(id: 'root', keyOf: (i) => '$i');
        final a1 = Node<int>(id: 'a', keyOf: (i) => '$i');
        final a2 = Node<int>(id: 'a', keyOf: (i) => '$i');
        addTearDown(() {
          a1.close();
          root.close();
        });

        root
          ..addChild(a1)
          ..addChild(a2);
        expect(a1.parent, isNull);
        a1.detach();
        expect(identical(root.child('a'), a2), isTrue);
      },
    );

    test(
      'Pass8 P1-2: synchronous replaceAll supersedes sliced rebuild',
      () async {
        final gate = Completer<void>();
        final even = Filter<int, bool>(
          id: 'even',
          test: (i, v) => i.isEven == v,
        );
        final fm = FilterManager<int>(filters: [even]);
        final c = CollectionController<int>(
          keyOf: (i) => '$i',
          filter: fm,
          sliceThreshold: 5,
          sliceBudget: Duration.zero,
          yieldSlice: () => gate.future,
        )..addAll([1, 2, 3, 4, 5]);
        addTearDown(() {
          c.dispose();
          fm.close();
        });

        even.add(true);
        expect(c.isRebuilding, isTrue);

        final settled = c.whenSettled();
        c.replaceAll([2]);
        expect(c.isRebuilding, isFalse);

        final extra = <List<CollectionChange>>[];
        c.addChangeListener(() => extra.add(c.changes));
        gate.complete();
        await settled;
        expect(extra, isEmpty);
      },
    );

    test(
      'Pass8 P1-3: FilterManager OR ignores remote-only filters locally',
      () {
        final status = Filter<String, String>(
          id: 'status',
          test: (item, value) => item == value,
          values: const ['open'],
        );
        final remoteSearch = SearchFilter<String>.remote(id: 'q', query: 'foo');
        final manager = FilterManager<String>(
          filters: [status, remoteSearch],
          mode: CompositionMode.or,
        );
        addTearDown(manager.close);

        expect(manager.filter(['open', 'closed']).toList(), ['open']);
      },
    );

    test(
      'Pass8 P1-4: SortManager.restoreState deduplicates duplicate sort IDs',
      () {
        final nameSort = ValueSortOption<String, String>(
          id: 'name',
          sortIdentifier: (s) => s,
        );
        var callbacks = 0;
        final manager = SortManager<String>(
          options: [nameSort],
          onSortChanged: (_) => callbacks++,
        );

        manager.restoreState(
          SortSnapshot.fromQueryString('sort=name:asc,name:desc'),
        );
        expect(manager.activeSortCount, 1);
        manager.dispose();
        callbacks = 0;
        nameSort.sortOrder = SortOrder.ascending;
        expect(callbacks, 0);
      },
    );
  });

  group('QA Pass 9 P1 regressions', () {
    test(
      'Pass9 P1-1: _onGroupChanged invalidates cache on isTree <-> groupedTree',
      () {
        final filter =
            FilterManager<
              ({String id, String? parentId, String g, bool match})
            >(
              filters: [
                Filter<
                  ({String id, String? parentId, String g, bool match}),
                  bool
                >(
                  id: 'match',
                  test: (item, v) => item.match == v,
                  values: const [true],
                ),
              ],
            );
        final group =
            GroupManager<
              ({String id, String? parentId, String g, bool match})
            >();
        final controller =
            CollectionController<
                ({String id, String? parentId, String g, bool match})
              >(
                keyOf: (x) => x.id,
                parentKeyOf: (x) => x.parentId,
                filter: filter,
                group: group,
                treeInGroups: true,
              )
              ..addAll([
                (id: 'p', parentId: null, g: 'g', match: false),
                (id: 'c', parentId: 'p', g: 'g', match: true),
              ]);
        addTearDown(() {
          controller.dispose();
          filter.close();
          group.close();
        });

        // In item tree mode: ancestor 'p' is kept because child 'c' matches.
        expect(controller.items.map((x) => x.id).toList(), ['p', 'c']);

        // Switch to groupedTree: non-matching 'p' must NOT leak into group.
        group.add(
          GroupOption<
            ({String id, String? parentId, String g, bool match}),
            String
          >(id: 'g', valueBuilder: (x) => x.g),
        );
        expect(controller.items.map((x) => x.id).toList(), ['c']);

        // Switch back to item tree: ancestor 'p' must be restored.
        group.clear();
        expect(controller.items.map((x) => x.id).toList(), ['p', 'c']);
      },
    );
  });

  group('QA Pass 10 P1 regressions', () {
    test(
      'Pass10 P1-1: reads & projection stay consistent during sliced tree flip',
      () async {
        final gate = Completer<void>();
        final group = GroupManager<({String id, String? parentId, String g})>();
        final controller =
            CollectionController<({String id, String? parentId, String g})>(
              keyOf: (i) => i.id,
              parentKeyOf: (i) => i.parentId,
              treeInGroups: true,
              initiallyExpanded: true,
              group: group,
              sliceThreshold: 2,
              sliceBudget: Duration.zero,
              yieldSlice: () => gate.future,
            )..addAll([
              (id: 'p', parentId: null, g: 'A'),
              (id: 'c', parentId: 'p', g: 'A'),
            ]);
        final projection =
            CollectionProjection<({String id, String? parentId, String g})>(
              controller: controller,
            );
        addTearDown(() {
          projection.dispose();
          controller.dispose();
          group.close();
        });

        expect(projection.totalSlots, 2);
        group.add(
          GroupOption<({String id, String? parentId, String g}), String>(
            id: 'g',
            valueBuilder: (i) => i.g,
          ),
        );
        expect(controller.isRebuilding, isTrue);
        expect(controller.sectionIdOf('c'), 'p');
        expect(projection.indexOfKey('c'), 1);
        expect(projection.treeAt(0)?.isBranch, isTrue);

        gate.complete();
        await controller.whenSettled();
        expect(projection.totalSlots, 3); // Header A, p, c
      },
    );
  });

  group('QA Pass 11 P1 regressions', () {
    test(
      'Pass11 P1-1: setAllExpanded preserves branch state across sliced clear',
      () async {
        final gate = Completer<void>();
        final group = GroupManager<({String id, String? parent, String g})>(
          options: [
            GroupOption<({String id, String? parent, String g}), String>(
              id: 'g',
              valueBuilder: (i) => i.g,
            ),
          ],
        );
        final filter = FilterManager<({String id, String? parent, String g})>(
          filters: [
            Filter<({String id, String? parent, String g}), bool>(
              id: 'all',
              test: (_, v) => v,
              values: const [true],
            ),
          ],
        );
        final controller =
            CollectionController<({String id, String? parent, String g})>(
              keyOf: (i) => i.id,
              parentKeyOf: (i) => i.parent,
              treeInGroups: true,
              group: group,
              filter: filter,
              sliceThreshold: 2,
              sliceBudget: Duration.zero,
              yieldSlice: () => gate.future,
            )..addAll([
              (id: 'p', parent: null, g: 'a'),
              (id: 'c', parent: 'p', g: 'a'),
              for (var i = 0; i < 1030; i++) (id: 'x$i', parent: null, g: 'a'),
            ]);
        final projection =
            CollectionProjection<({String id, String? parent, String g})>(
              controller: controller,
            );
        addTearDown(() {
          projection.dispose();
          controller.dispose();
          group.close();
          filter.close();
        });

        group.clear();
        expect(controller.isRebuilding, isTrue);
        controller.setAllExpanded(expanded: true);
        expect(controller.isExpanded('p'), isTrue);
        expect(projection.totalSlots, 1033); // Header a, p, c, x0..x1029

        gate.complete();
        await controller.whenSettled();
        expect(controller.isExpanded('p'), isTrue);
        expect(projection.totalSlots, 1032); // p, c, x0..x1029
      },
    );

    test(
      'Pass11 P1-2: CollectionEdits accept() during in-flight undo keeps state',
      () async {
        final controller = CollectionController<({String id, String name})>(
          keyOf: (i) => i.id,
        )..add((id: 'a', name: 'v0'));
        final edits = CollectionEdits<({String id, String name})>(controller);
        addTearDown(() {
          edits.dispose();
          controller.dispose();
        });

        edits.setField(
          'a',
          'name',
          'v1',
          read: (i) => i.name,
          write: (i, v) => (id: i.id, name: v! as String),
        );
        final inFlightUndo = edits.undo();
        edits
          ..setField(
            'a',
            'name',
            'v2',
            read: (i) => i.name,
            write: (i, v) => (id: i.id, name: v! as String),
          )
          ..accept();
        await inFlightUndo;

        await edits.revert();
        expect(controller['a']!.name, 'v2');
      },
    );
  });

  group('QA Pass 12 P0 and P1 regressions', () {
    test(
      'Pass12 P0-1: re-entrant undo() from controller listener queues cleanly',
      () async {
        final controller = CollectionController<String>(keyOf: (s) => s);
        final edits = CollectionEdits<String>(controller);
        addTearDown(() {
          edits.dispose();
          controller.dispose();
        });

        edits.add('a');
        edits.add('b');
        var reentered = false;
        Future<void>? nested;
        controller.addChangeListener(() {
          if (!reentered) {
            reentered = true;
            nested = edits.undo();
          }
        });

        await edits.undo();
        await nested;

        expect(controller.sourceItems, isEmpty);
        expect(edits.undoCount, 0);
        expect(edits.redoCount, 2);
      },
    );

    test(
      'Pass12 P1-1: revert() preserves dirty tracking for concurrent edits',
      () async {
        final controller = CollectionController<String>(keyOf: (s) => s);
        final edits = CollectionEdits<String>(controller);
        addTearDown(() {
          edits.dispose();
          controller.dispose();
        });

        edits.add('a');
        final reverting = edits.revert();
        edits.add('b');
        await reverting;

        expect(controller.containsKey('a'), isFalse);
        expect(controller.containsKey('b'), isTrue);
        expect(edits.canUndo, isTrue);
        expect(edits.isDirty, isTrue);
        expect(edits.isDirtyAt('b'), isTrue);
        expect(edits.dirtyKeys, {'b'});

        await edits.undo();
        expect(controller.containsKey('b'), isFalse);
        expect(edits.isDirty, isFalse);
        expect(edits.removedKeys, isEmpty);
      },
    );

    test(
      'Pass12 P1-2: restoreState applies collapse and causes across sliced '
      'rebuild',
      () async {
        final gate = Completer<void>();
        final group = GroupManager<({String id, String g})>(
          options: [
            GroupOption<({String id, String g}), String>(
              id: 'g',
              valueBuilder: (e) => e.g,
            ),
          ],
        );
        final groupedSnapshot = group.captureState();
        group.restoreState(const GroupSnapshot.empty());
        final controller = CollectionController<({String id, String g})>(
          keyOf: (e) => e.id,
          group: group,
          sliceThreshold: 1,
          sliceBudget: Duration.zero,
          yieldSlice: () => gate.future,
        )..addAll([(id: '1', g: 'open'), (id: '2', g: 'done')]);
        final seenCauses = <CollectionRebuildCause>[];
        controller.addChangeListener(() {
          for (final change in controller.changes) {
            if (change is CollectionRebuilt) seenCauses.add(change.cause);
          }
        });
        addTearDown(() {
          controller.dispose();
          group.close();
        });

        controller.restoreState(
          CollectionSnapshot(
            group: groupedSnapshot,
            collapse: CollapseSnapshot.fromIds(const {'open'}),
          ),
        );
        expect(controller.isRebuilding, isTrue);
        expect(seenCauses, isEmpty);

        gate.complete();
        await controller.whenSettled();
        expect(controller.isExpanded('g:open'), isFalse);
        expect(controller.isExpanded('g:done'), isTrue);
        expect(seenCauses, contains(CollectionRebuildCause.restored));
        expect(seenCauses, isNot(contains(CollectionRebuildCause.other)));
      },
    );

    test(
      'Pass12 P1-3: Node ancestor, moveTo, and LCA use identity not id',
      () {
        final root = Node<int>(id: 'root', keyOf: (i) => '$i');
        final group = Node<int>(id: 'group', keyOf: (i) => '$i');
        final nested = Node<int>(id: 'root', keyOf: (i) => '$i');
        final otherTree = Node<int>(id: 'root', keyOf: (i) => '$i');
        addTearDown(() {
          root.dispose();
          otherTree.dispose();
        });

        root.addChild(group);
        group.addChild(nested);
        expect(root.isAncestorOf(nested), isTrue);
        expect(nested.isAncestorOf(root), isFalse);
        expect(root.commonAncestorWith(otherTree), isNull);
        expect(nested.moveTo(otherTree), isTrue);
        expect(nested.parent, same(otherTree));
      },
    );

    test(
      'Pass12 P1-4: indexOfSlotId resolves multi-value items in empty section',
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
              (id: 'k1', tags: const ['']),
              (id: 'k2', tags: const ['k1']),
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

        for (var i = 0; i < projection.totalSlots; i++) {
          expect(projection.indexOfSlotId(projection.slotIdAt(i)), i);
        }
      },
    );

    test(
      'Pass12 P1-5: ValueFilterParser.formatValue does not clamp > 2^53',
      () {
        final filter = ValueFilterParser.number('>1e20');
        final text = ValueFilterParser.describe(filter);
        expect(text, isNot(contains('9223372036854775807')));
        final reparsed = ValueFilterParser.number(text)!;
        expect(reparsed.matches(1e21), isTrue);
        expect(reparsed.matches(1e19), isFalse);
      },
    );

    test(
      'Pass12 P1-6: compareToOperand rejects double.nan in compare and range',
      () {
        expect(
          const ValueFilter.compare(
            ValueOperator.greaterThan,
            100,
          ).matches(double.nan),
          isFalse,
        );
        expect(
          const ValueFilter.range(min: 100).matches(double.nan),
          isFalse,
        );
        expect(
          const ValueFilter.range(max: double.nan).matches(50),
          isFalse,
        );
      },
    );

    test(
      'Pass12 P1-7: HighlightRules recovers sum after overflow & wide bars',
      () {
        final c = CollectionController<({String id, double v})>(
          keyOf: (e) => e.id,
        )..addAll([(id: 'a', v: 1e308), (id: 'b', v: 1e308)]);
        final h = HighlightRules<({String id, double v}), String>.collection(
          c,
          valueOf: (e, _) => e.v,
          rules: const [
            HighlightRule(
              field: 'v',
              condition: HighlightCondition.aboveAverage(),
              style: 'hi',
            ),
          ],
        );
        final c2 = CollectionController<({String id, double v})>(
          keyOf: (e) => e.id,
        )..addAll([(id: 'a', v: -1e308), (id: 'b', v: 1e308)]);
        final h2 = HighlightRules<({String id, double v}), String>.collection(
          c2,
          valueOf: (e, _) => e.v,
        );
        addTearDown(() {
          h.dispose();
          c.dispose();
          h2.dispose();
          c2.dispose();
        });

        expect(h.rulesAt(c['a']!, 'v'), isEmpty);
        c.removeAll(['a', 'b']);
        c.addAll([(id: 'c', v: 10), (id: 'd', v: 20)]);
        expect(h.rulesAt(c['d']!, 'v').map((r) => r.style), ['hi']);

        expect(h2.barFraction(c2['b']!, 'v'), 1.0);
        expect(h2.barFraction(c2['a']!, 'v'), 0.0);
      },
    );

    test(
      'Pass12 P1-8: FuzzySearchFilter rejects non-finite minSimilarity',
      () {
        expect(
          () => FuzzySearchFilter<String>(
            valuesRetriever: (s) => [s],
            minSimilarity: double.nan,
            query: 'hello',
          ),
          throwsArgumentError,
        );
        expect(
          () => FuzzySearchFilter<String>(
            valuesRetriever: (s) => [s],
            minSimilarity: double.infinity,
            query: 'hello',
          ),
          throwsArgumentError,
        );
      },
    );
  });

  group('QA Pass 13 P1 regressions', () {
    test(
      'Pass13 P1-1: sliced restoreState with collapse updates _builtAsTree',
      () async {
        final gate = Completer<void>();
        final group = GroupManager<({String id, String? parent, String g})>(
          options: [
            GroupOption<({String id, String? parent, String g}), String>(
              id: 'g',
              valueBuilder: (e) => e.g,
            ),
          ],
        );
        final groupedSnapshot = group.captureState();
        group.restoreState(const GroupSnapshot.empty());
        final controller =
            CollectionController<({String id, String? parent, String g})>(
              keyOf: (e) => e.id,
              parentKeyOf: (e) => e.parent,
              treeInGroups: true,
              group: group,
              sliceThreshold: 2,
              sliceBudget: Duration.zero,
              yieldSlice: () => gate.future,
            )..addAll([
              (id: 'a', parent: null, g: 'g1'),
              (id: 'b', parent: 'a', g: 'g1'),
            ]);
        final projection =
            CollectionProjection<({String id, String? parent, String g})>(
              controller: controller,
            );
        addTearDown(() {
          projection.dispose();
          controller.dispose();
          group.close();
        });

        expect(controller.isTree, isTrue);
        controller.restoreState(
          CollectionSnapshot(
            group: groupedSnapshot,
            collapse: const CollapseSnapshot.empty(),
          ),
        );
        expect(controller.isRebuilding, isTrue);
        gate.complete();
        await controller.whenSettled();

        expect(controller.isGroupedTree, isTrue);
        // Header g1 + a (expanded or collapsed depending on initiallyExpanded).
        expect(projection.slotKindAt(0), ProjectionSlotKind.header);
      },
    );

    test(
      'Pass13 P1-2: setAllExpanded does not collapse _root itself',
      () {
        final group = GroupManager<({String id, String g})>(
          options: [
            GroupOption<({String id, String g}), String>(
              id: 'g',
              valueBuilder: (e) => e.g,
            ),
          ],
        );
        final controller = CollectionController<({String id, String g})>(
          keyOf: (e) => e.id,
          group: group,
        )..add((id: '1', g: 'root'));
        addTearDown(() {
          controller.dispose();
          group.close();
        });

        controller.setAllExpanded(expanded: false);
        expect(controller.root.isCollapsed, isFalse);

        controller.setExpanded('g:root', expanded: true);
        final snapshot = controller.captureState();
        expect(snapshot.collapse?.collapsedIds, isEmpty);

        controller.restoreState(snapshot);
        expect(controller.isExpanded('g:root'), isTrue);
      },
    );

    test(
      'Pass13 P1-3: indexOfSlotId handles multi-value section ids with NUL',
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
              (id: 'k1', tags: const ['\u0000a', 'b\u0000c', '\u0001d', '']),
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

        for (var i = 0; i < projection.totalSlots; i++) {
          expect(projection.indexOfSlotId(projection.slotIdAt(i)), i);
        }
      },
    );

    test(
      'Pass13 P1-4: FieldFilter._restore preserves live ValueFilter snapshots',
      () {
        final amount = FieldFilter<({String id, int amount})>(
          id: 'amount',
          valueOf: (row) => row.amount,
        )..add(const ValueFilter.compare(ValueOperator.greaterThan, 100));
        final manager = FilterManager<({String id, int amount})>(
          filters: [amount],
        );
        addTearDown(manager.close);

        final snapshot = manager.captureState();
        amount.clear();
        expect(amount.values, isEmpty);

        manager.restoreState(snapshot);
        expect(amount.values, {
          const ValueFilter.compare(ValueOperator.greaterThan, 100),
        });
      },
    );

    test(
      'Pass13 P1-5: fillSeries wraps cyclic months and weekdays cleanly',
      () {
        expect(
          fillSeries(['December', 'January', 'February'], 2),
          ['March', 'April'],
        );
        expect(
          fillSeries(['Saturday', 'Sunday', 'Monday'], 2),
          ['Tuesday', 'Wednesday'],
        );
        expect(
          fillSeries(['Monday', 'Sunday', 'Saturday'], 2),
          ['Friday', 'Thursday'],
        );
      },
    );
  });

  group('QA Pass 14 P0 and P1 regressions', () {
    test(
      'Pass14 P0-1: _aggregationsChanged inside controller.batch does not '
      'double-apply',
      () {
        final controller = CollectionController<int>(keyOf: (i) => '$i')
          ..addAll(List.generate(10, (i) => i));
        final aggregations = AggregationManager<int>();
        final projection = CollectionProjection<int>(
          controller: controller,
          aggregations: aggregations,
        );
        addTearDown(() {
          projection.dispose();
          aggregations.close();
          controller.dispose();
        });

        controller.batch(() {
          controller.add(10);
          aggregations.add(
            Aggregation<int, int>(
              id: 'count',
              aggregate: (items) => items.length,
            ),
          );
        });

        expect(projection.totalSlots, 11);
        expect(projection.getItem(10), 10);
      },
    );

    test(
      'Pass14 P0-2: constructing CollectionProjection during batch does not '
      'double-apply',
      () {
        final controller = CollectionController<int>(keyOf: (i) => '$i')
          ..addAll(List.generate(10, (i) => i));
        late CollectionProjection<int> projection;
        addTearDown(() {
          projection.dispose();
          controller.dispose();
        });

        controller.batch(() {
          controller.add(10);
          projection = CollectionProjection<int>(controller: controller);
          expect(projection.totalSlots, 11);
        });

        expect(projection.totalSlots, 11);
        expect(projection.getItem(10), 10);
      },
    );

    test(
      'Pass14 P1-1: Node.copyWith clones children without stealing parents',
      () {
        final child = Node<int>(id: 'c', keyOf: (i) => '$i');
        final original = Node<int>(
          id: 'a',
          keyOf: (i) => '$i',
          children: [child],
        );
        final copy = original.copyWith(id: 'b');
        addTearDown(() {
          original.dispose();
          copy.dispose();
        });

        expect(child.parent, same(original));
        expect(copy.child('c'), isNot(same(child)));
        expect(copy.child('c')!.parent, same(copy));
        child.detach();
        expect(original.child('c'), isNull);
        expect(copy.child('c'), isNotNull);
      },
    );

    test(
      'Pass14 P1-2: SelectionManager.selectAll toggle with duplicate keys '
      'collapses net changes',
      () {
        final selection = SelectionManager();
        addTearDown(selection.close);

        final before = selection.version;
        selection.selectAll(['a', 'a'], state: Tristate.toggle);
        expect(selection.isSelected('a'), isFalse);
        expect(selection.version, before);

        selection.selectAll(['a', 'a', 'a'], state: Tristate.toggle);
        expect(selection.isSelected('a'), isTrue);
        expect(selection.lastChange?.selected, ['a']);
        expect(selection.lastChange?.deselected, isEmpty);
      },
    );

    test(
      'Pass14 P1-3: SortManager.add(silent: true) suppresses notification on '
      'already-active option',
      () {
        final nameSort = SortOption<String, String>(
          id: 'name',
          sortIdentifier: (s) => s,
          sortOrder: SortOrder.ascending,
        );
        final manager = SortManager<String>(options: [nameSort]);
        addTearDown(manager.close);

        var notified = 0;
        manager.addChangeListener(() => notified++);
        manager.add(nameSort, order: SortOrder.descending, silent: true);
        expect(notified, 0);
        expect(nameSort.sortOrder, SortOrder.descending);
      },
    );
  });

  group('QA Pass 15 P1 regressions', () {
    test(
      'Pass15 P1-1: GroupOption.groupKeysFor skips null values in multi-value '
      'grouping',
      () {
        final opt = GroupOption<({String? a, String? b}), String?>.multi(
          id: 'tags',
          valuesBuilder: (item) => [item.a, item.b],
        );
        expect(opt.groupKeysFor((a: 'work', b: null)), ['work']);
        expect(opt.groupKeysFor((a: null, b: null)), isEmpty);
      },
    );

    test(
      'Pass15 P1-2: TransformSource.combined sort applies locally on change',
      () {
        final sort = SortManager<int>(
          options: [
            SortOption<int, int>(
              id: 'n',
              sortIdentifier: (x) => x,
              sortOrder: SortOrder.none,
              source: TransformSource.combined,
            ),
          ],
        );
        final controller = CollectionController<int>(
          keyOf: (x) => '$x',
          sort: sort,
        )..addAll([3, 1, 2]);
        addTearDown(() {
          controller.dispose();
          sort.close();
        });

        expect(controller.items.toList(), [3, 1, 2]);
        var notified = 0;
        controller.addChangeListener(() => notified++);
        sort.setCurrentById('n');
        sort.setSortOrder(SortOrder.ascending);
        expect(controller.items.toList(), [1, 2, 3]);
        expect(notified, greaterThanOrEqualTo(1));

        final beforeDesc = notified;
        sort.setSortOrder(SortOrder.descending);
        expect(controller.items.toList(), [3, 2, 1]);
        expect(notified, beforeDesc + 1);
      },
    );

    test(
      'Pass15 P1-3: in-place mutation in update() removes filtered-out item',
      () {
        final filter = FilterManager<_MutableItem>(
          filters: [
            Filter<_MutableItem, bool>(
              id: 'active',
              test: (i, v) => i.active == v,
            )..add(true),
          ],
        );
        final sort = SortManager<_MutableItem>(
          options: [
            SortOption<_MutableItem, int>(
              id: 'score',
              sortIdentifier: (i) => i.score,
              sortOrder: SortOrder.ascending,
            ),
          ],
        );
        final controller =
            CollectionController<_MutableItem>(
              keyOf: (i) => i.id,
              filter: filter,
              sort: sort,
            )..addAll([
              _MutableItem('1', 10, true),
              _MutableItem('2', 20, true),
              _MutableItem('3', 30, true),
            ]);
        addTearDown(() {
          controller.dispose();
          filter.close();
          sort.close();
        });

        controller.update('1', (item) {
          item
            ..score = 100
            ..active = false;
          return item;
        });
        expect(controller.length, 2);
        expect(controller.items.map((i) => i.id), ['2', '3']);
      },
    );
  });

  group('QA Pass 16 P1 regressions', () {
    test(
      'Pass16 P1-1: in-place mutation invalidates cached aggregates and '
      'highlight stats',
      () {
        final controller = CollectionController<_MutableItem>(
          keyOf: (i) => i.id,
        )..add(_MutableItem('1', 5, true));
        final aggregations = AggregationManager<_MutableItem>(
          aggregations: [
            Aggregation.sum<_MutableItem>(
              id: 'score',
              valueGetter: (i) => i.score,
            ),
          ],
        );
        final projection = CollectionProjection<_MutableItem>(
          controller: controller,
          aggregations: aggregations,
        );
        final highlights = HighlightRules<_MutableItem, String>.collection(
          controller,
          valueOf: (i, _) => i.score,
          rules: const [
            HighlightRule(
              field: 'score',
              condition: HighlightCondition.aboveAverage(),
              style: 'hi',
            ),
          ],
        );
        addTearDown(() {
          highlights.dispose();
          projection.dispose();
          aggregations.close();
          controller.dispose();
        });

        expect(projection.totalAggregates!['score'], 5);
        controller.add(_MutableItem('2', 10, true));
        expect(projection.totalAggregates!['score'], 15);
        expect(highlights.rulesAt(controller['1']!, 'score'), isEmpty);

        controller.update('1', (item) {
          item.score = 20;
          return item;
        });
        expect(projection.totalAggregates!['score'], 30);
        expect(
          highlights.rulesAt(controller['1']!, 'score').map((r) => r.style),
          ['hi'],
        );
      },
    );

    test(
      'Pass16 P1-2: fillSeries avoids 64-bit saturation and non-finite '
      'grouping',
      () {
        final big = fillSeries(['1e25', '2e25'], 1);
        expect(big.single, isNot('9223372036854775807'));
        expect(num.parse(big.single), closeTo(3e25, 1e20));

        final overflow = fillSeries(['1,000', '1e308'], 1);
        expect(overflow.single, isNot(contains('In,fin,ity')));
      },
    );

    test(
      'Pass16 P1-3: fillSeries formats zero-padded negative suffixes cleanly',
      () {
        expect(
          fillSeries(['Item 002', 'Item 001'], 3),
          ['Item 000', 'Item -001', 'Item -002'],
        );
      },
    );

    test(
      'Pass16 P1-4: ValueFilter.fromJson rejects malformed minDate/maxDate',
      () {
        expect(
          ValueFilter.fromJson({
            'minDate': 'not-a-date',
            'maxDate': '2025-01-10',
          }),
          isNull,
        );
        expect(
          ValueFilter.fromJson({
            'minDate': '2025-01-10',
            'maxDate': 'bad',
          }),
          isNull,
        );
      },
    );

    test(
      'Pass16 P1-5: InfinitePaginator.onComplete keeps hasPrev synced on '
      're-entrant cancel',
      () {
        final store = PageStore<int>();
        final paginator = InfinitePaginator<int>(store: store);
        addTearDown(() {
          paginator.dispose();
          store.dispose();
        });

        const req = BasicPaginationRequest(edge: PaginationEdge.leading);
        final g1 = paginator.onStart(req);
        paginator.onComplete(
          req,
          const PageResponse(items: [1], nextToken: OffsetToken(1)),
          generation: g1,
        );
        expect(paginator.hasPrev, isTrue);

        store.addListener(() => paginator.cancel(key: PaginationEdge.leading));
        final g2 = paginator.onStart(req);
        paginator.onComplete(
          req,
          const PageResponse(items: [2], nextToken: EndToken()),
          generation: g2,
        );
        expect(paginator.hasMoreFor(PaginationEdge.leading), isTrue);
        expect(paginator.hasPrev, isTrue);
      },
    );
  });

  group('QA Pass 17 P1 regressions', () {
    test(
      'Pass17 P1-1: ComparatorSortOption ignores secondary when '
      'secondarySortOrder is none',
      () {
        final opt = ComparatorSortOption<({int p, String n})>(
          id: 'p',
          comparator: (a, b) => a.p.compareTo(b.p),
          secondaryComparator: (a, b) => a.n.compareTo(b.n),
          secondarySortOrder: SortOrder.none,
        );
        expect(opt.compare((p: 1, n: 'a'), (p: 1, n: 'b')), 0);
      },
    );

    test(
      'Pass17 P1-2: InfinitePaginator.hasPrev stays synced during listeners '
      'and re-entrant reset',
      () {
        final p1 = InfinitePaginator<int>();
        bool? seenHasPrev;
        p1.addListener(() => seenHasPrev = p1.hasPrev);
        const req = BasicPaginationRequest(edge: PaginationEdge.leading);
        p1.onComplete(req, const PageResponse<int>.empty());
        expect(seenHasPrev, isFalse);
        expect(p1.hasPrev, isFalse);

        final store = PageStore<int>();
        final p2 = InfinitePaginator<int>(store: store);
        addTearDown(() {
          p1.dispose();
          p2.dispose();
          store.dispose();
        });
        store.addListener(p2.reset);
        final gen = p2.onStart(req);
        p2.onComplete(req, const PageResponse<int>.empty(), generation: gen);
        expect(p2.hasPrev, isTrue);
      },
    );

    test(
      'Pass17 P1-3: GroupOption.multi with sortOption sorts sections by own '
      'group value',
      () {
        final group = GroupManager<({String id, List<String> tags})>(
          options: [
            GroupOption<({String id, List<String> tags}), String>.multi(
              id: 'tags',
              valuesBuilder: (item) => item.tags,
              sortOption: ValueSortOption<String, String>(
                id: 'tag',
                sortIdentifier: (v) => v,
                sortOrder: SortOrder.ascending,
              ),
            ),
          ],
        );
        final controller =
            CollectionController<({String id, List<String> tags})>(
              keyOf: (item) => item.id,
              group: group,
            )..addAll([
              (id: '1', tags: const ['zebra', 'apple']),
              (id: '2', tags: const ['banana']),
            ]);
        addTearDown(() {
          controller.dispose();
          group.close();
        });

        expect(
          controller.root.children.map((n) => n.id).toList(),
          ['tags:apple', 'tags:banana', 'tags:zebra'],
        );
      },
    );

    test(
      'Pass17 P1-4: batch in-place mutation followed by replacement updates '
      'cached aggregates',
      () {
        final controller = CollectionController<_MutableItem>(
          keyOf: (i) => i.id,
        )..add(_MutableItem('a', 10, true));
        final aggregations = AggregationManager<_MutableItem>(
          aggregations: [
            Aggregation.sum<_MutableItem>(
              id: 'sum',
              valueGetter: (i) => i.score,
            ),
          ],
        );
        final projection = CollectionProjection<_MutableItem>(
          controller: controller,
          aggregations: aggregations,
        );
        addTearDown(() {
          projection.dispose();
          aggregations.close();
          controller.dispose();
        });

        expect(projection.totalAggregates!['sum'], 10);
        controller.batch(() {
          controller
            ..update('a', (b) => b..score = 20)
            ..update('a', (_) => _MutableItem('a', 30, true));
        });
        expect(projection.totalAggregates!['sum'], 30);
      },
    );
  });

  group('QA Pass 18 P1 regressions', () {
    test(
      'Pass18 P1-1: fillSeries keeps full month names after April, May',
      () {
        expect(fillSeries(['April', 'May'], 2), ['June', 'July']);
        expect(fillSeries(['Apr', 'May'], 2), ['Jun', 'Jul']);
      },
    );

    test(
      'Pass18 P1-2: ExportGrid.toXlsx clamps huge finite columnWidths',
      () {
        final bytes = const ExportGrid(
          rows: [],
          columnWidths: [double.maxFinite, 1e20],
        ).toXlsx();
        expect(bytes, isNotEmpty);
      },
    );

    test(
      'Pass18 P1-3: _applyChildPage rolls back _loadedParents on cycle error',
      () async {
        final controller =
            CollectionController<({String id, String? parent})>(
              keyOf: (i) => i.id,
              parentKeyOf: (i) => i.parent,
              dataLoader: (request) async {
                if (request.extra?['nodeId'] == 'b') {
                  return const PageResponse(
                    items: [(id: 'a', parent: null)],
                    nextToken: EndToken(),
                  );
                }
                return const PageResponse.empty();
              },
            )..addAll([
              (id: 'a', parent: null),
              (id: 'b', parent: 'a'),
            ]);
        addTearDown(controller.dispose);

        controller.pagination.setHint('b', hasMore: true);
        await expectLater(controller.loadChildren('b'), throwsArgumentError);
        expect(controller.parentKeyOf((id: 'a', parent: null)), isNull);
        expect(controller.add((id: 'c', parent: null)), isTrue);
      },
    );

    test(
      'Pass18 P1-4: sliced restoreState collapse is not overridden by '
      '_hiddenSections',
      () async {
        final group = GroupManager<({String id, String status})>(
          options: [
            GroupOption<({String id, String status}), String>(
              id: 'status',
              valueBuilder: (i) => i.status,
            ),
          ],
        );
        final filter = FilterManager<({String id, String status})>(
          filters: [
            Filter<({String id, String status}), String>(
              id: 'status',
              test: (i, v) => i.status == v,
            ),
          ],
        );
        final controller =
            CollectionController<({String id, String status})>(
              keyOf: (i) => i.id,
              group: group,
              filter: filter,
              sliceThreshold: 2,
              sliceBudget: Duration.zero,
            )..addAll([
              (id: '1', status: 'open'),
              (id: '2', status: 'closed'),
            ]);
        addTearDown(() {
          controller.dispose();
          group.close();
          filter.close();
        });

        controller.setExpanded('status:closed', expanded: false);
        filter['status']!.add('open');
        await controller.whenSettled();

        controller.restoreState(
          const CollectionSnapshot(
            filter: FilterSnapshot.empty(),
            collapse: CollapseSnapshot.empty(),
          ),
        );
        await controller.whenSettled();
        expect(controller.isExpanded('status:closed'), isTrue);
      },
    );
  });

  group('QA Pass 19 P1 regressions', () {
    test(
      'Pass19 P1-1: Filter constructor and copyWith enforce singleSelect',
      () {
        final single = Filter<String, String>(
          id: 'status',
          test: (item, v) => item == v,
          singleSelect: true,
          values: const ['open', 'closed'],
        );
        final multi = Filter<String, String>(
          id: 'status',
          test: (item, v) => item == v,
          values: const ['open', 'closed'],
        );
        final copied = multi.copyWith(singleSelect: true);
        addTearDown(() {
          single.close();
          multi.close();
          copied.close();
        });

        expect(single.count, 1);
        expect(single.values, {'closed'});
        expect(copied.count, 1);
        expect(copied.values, {'closed'});
      },
    );

    test(
      'Pass19 P1-2: CollectionEdits keeps dirty state when removed key is '
      're-added with different item',
      () async {
        final controller = CollectionController<({String id, String name})>(
          keyOf: (item) => item.id,
        )..add((id: '1', name: 'Original'));
        final edits = CollectionEdits<({String id, String name})>(controller);
        addTearDown(() {
          edits.dispose();
          controller.dispose();
        });

        edits.remove('1');
        expect(edits.isDirty, isTrue);
        expect(edits.removedKeys, {'1'});

        edits.add((id: '1', name: 'Replaced'));
        expect(edits.isDirty, isTrue);
        expect(edits.isDirtyAt('1'), isTrue);
        expect(edits.dirtyKeys, {'1'});
        expect(edits.removedKeys, isEmpty);

        await edits.undo();
        expect(edits.isDirty, isTrue);
        expect(edits.removedKeys, {'1'});

        await edits.undo();
        expect(edits.isDirty, isFalse);
        expect(edits.dirtyKeys, isEmpty);
        expect(edits.removedKeys, isEmpty);
      },
    );
  });

  group('QA Pass 20 P1 regressions', () {
    test(
      'Pass20 P1-1: CellSearch.collection re-reads text on in-place sorted '
      'move',
      () {
        final a = _MutableItem('a', 1, true);
        final b = _MutableItem('b', 2, true);
        final sort = SortManager<_MutableItem>(
          options: [
            SortOption<_MutableItem, int>(
              id: 'score',
              sortIdentifier: (r) => r.score,
              sortOrder: SortOrder.ascending,
            ),
          ],
        );
        final controller = CollectionController<_MutableItem>(
          keyOf: (r) => r.id,
          sort: sort,
        )..addAll([a, b]);
        final search = CellSearch<_MutableItem>.collection(
          controller,
          textOf: (r, _) => '${r.id}:${r.score}',
        )..search('a:3', fields: const ['label']);
        addTearDown(() {
          search.dispose();
          controller.dispose();
          sort.close();
        });

        expect(search.count, 0);
        controller.update('a', (r) => r..score = 3);
        expect(search.count, 1);
      },
    );

    test(
      'Pass20 P1-2: loadChildren with PageApplication.replace on page 2 '
      'preserves nextToken',
      () async {
        final controller = CollectionController<({String id, String? parent})>(
          keyOf: (i) => i.id,
          parentKeyOf: (i) => i.parent,
          dataLoader: (request) async {
            if (request.extra?['nodeId'] == 'n1') {
              if (request.token.isEmpty) {
                return const PageResponse(
                  items: [(id: 'c1', parent: 'n1')],
                  nextToken: OffsetToken(1),
                );
              }
              return const PageResponse(
                items: [
                  (id: 'c1b', parent: 'n1'),
                  (id: 'c2b', parent: 'n1'),
                ],
                nextToken: EndToken(),
                application: PageApplication.replace,
              );
            }
            return const PageResponse.empty();
          },
        )..add((id: 'n1', parent: null));
        addTearDown(controller.dispose);

        controller.pagination.setHint('n1', hasMore: true);
        await controller.loadChildren('n1');
        expect(controller.pagination.getToken('n1'), const OffsetToken(1));

        await controller.loadChildren('n1');
        expect(controller.pagination.isExhausted('n1'), isTrue);
        expect(controller.pagination.getToken('n1'), const EndToken());
        expect(controller.containsKey('c1'), isFalse);
        expect(controller.containsKey('c1b'), isTrue);
        expect(controller.containsKey('c2b'), isTrue);
      },
    );

    test(
      'Pass20 P1-3: CollectionEdits handles listener disposing edits during '
      'mutation cleanly',
      () {
        final controller = CollectionController<String>(keyOf: (s) => s);
        final edits = CollectionEdits<String>(controller);
        addTearDown(controller.dispose);

        controller.addChangeListener(edits.dispose);
        expect(() => edits.add('a'), returnsNormally);
        expect(edits.isDisposed, isTrue);
        expect(edits.isDirty, isFalse);
        expect(edits.dirtyKeys, isEmpty);
      },
    );
  });

  group('QA Pass 21 P1 regressions', () {
    test(
      'Pass21 P1-1: Paginator.dispose clears hasMore, isEnabled, and hasPrev',
      () {
        final paginator = Paginator<int>.manual();
        final infinite = InfinitePaginator<int>();
        const request = BasicPaginationRequest();
        final gen = paginator.onStart(request);
        paginator.onComplete(
          request,
          const PageResponse(items: [1], nextToken: OffsetToken(1)),
          generation: gen,
        );
        paginator.onStart(request);
        expect(paginator.isEnabled(request), isFalse);

        paginator.dispose();
        infinite.dispose();
        expect(paginator.hasMore, isFalse);
        expect(paginator.hasMoreFor(PaginationEdge.trailing), isFalse);
        expect(paginator.isEnabled(request), isFalse);
        expect(infinite.hasPrev, isFalse);
      },
    );

    test(
      'Pass21 P1-2: CollectionProjection.isGrouped and hasMultiValueSections '
      'return false after controller.dispose()',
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
            )..add((id: '1', tags: const ['a', 'b']));
        final projection =
            CollectionProjection<({String id, List<String> tags})>(
              controller: controller,
            );
        addTearDown(() {
          projection.dispose();
          group.close();
        });

        expect(projection.isGrouped, isTrue);
        expect(projection.hasMultiValueSections, isTrue);

        controller.dispose();
        expect(projection.isGrouped, isFalse);
        expect(projection.hasMultiValueSections, isFalse);
      },
    );
  });
}

class _MutableItem {
  _MutableItem(this.id, this.score, this.active);

  final String id;
  int score;
  bool active;
}
