import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, String group, String title, int score});

void main() {
  group('CollectionProjection 120 FPS & UI ergonomics', () {
    test(
      'selection changes do not trigger spurious projection notifications',
      () {
        final controller =
            CollectionController<_Row>(
              keyOf: (r) => r.id,
            )..addAll([
              (id: '1', group: 'A', title: 'Alpha', score: 10),
              (id: '2', group: 'A', title: 'Beta', score: 20),
            ]);
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(() {
          projection.dispose();
          controller.dispose();
        });

        var projectionEvents = 0;
        projection.addListener(() => projectionEvents++);

        controller.selection.select('1');
        controller.selection.select('2');
        controller.selection.select('1', state: Tristate.no);
        controller.selection.clear();

        expect(projectionEvents, 0);
      },
    );

    test(
      'post-dispose addListener throws StateError on controller/projection',
      () {
        final controller = CollectionController<_Row>(keyOf: (r) => r.id);
        final projection = CollectionProjection<_Row>(controller: controller);

        projection.dispose();
        expect(() => projection.addListener(() {}), throwsStateError);
        expect(() => projection.addChangeListener(() {}), throwsStateError);

        controller.dispose();
        expect(() => controller.addListener(() {}), throwsStateError);
        expect(() => controller.addChangeListener(() {}), throwsStateError);
      },
    );

    test(
      'expandToKey and revealKey expand collapsed group and return slot',
      () {
        final groups = GroupManager<_Row>(
          options: [
            GroupOption<_Row, String>(
              id: 'group',
              valueBuilder: (r) => r.group,
            ),
          ],
        );
        final controller =
            CollectionController<_Row>(
              keyOf: (r) => r.id,
              group: groups,
            )..addAll([
              (id: '1', group: 'A', title: 'Alpha', score: 10),
              (id: '2', group: 'B', title: 'Beta', score: 20),
              (id: '3', group: 'B', title: 'Gamma', score: 30),
            ]);
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(() {
          projection.dispose();
          controller.dispose();
          groups.close();
        });

        projection.collapseAll();
        expect(projection.indexOfKey('3'), -1);

        final slot = projection.revealKey('3');
        expect(slot, greaterThanOrEqualTo(0));
        expect(projection.getItem(slot)?.id, '3');
        expect(projection.slotKindAt(slot), ProjectionSlotKind.item);

        expect(projection.revealKey('missing'), -1);
      },
    );

    test(
      'sectionEndIndexAt and slotKindAt match grouped section boundaries',
      () {
        final groups = GroupManager<_Row>(
          options: [
            GroupOption<_Row, String>(
              id: 'group',
              valueBuilder: (r) => r.group,
            ),
          ],
        );
        final controller =
            CollectionController<_Row>(
              keyOf: (r) => r.id,
              group: groups,
            )..addAll([
              (id: '1', group: 'A', title: 'Alpha', score: 10),
              (id: '2', group: 'A', title: 'Beta', score: 20),
              (id: '3', group: 'B', title: 'Gamma', score: 30),
            ]);
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(() {
          projection.dispose();
          controller.dispose();
          groups.close();
        });

        // Layout: [Header A(0), Item 1(1), Item 2(2), Header B(3), Item 3(4)]
        expect(projection.totalSlots, 5);
        expect(projection.slotKindAt(0), ProjectionSlotKind.header);
        expect(projection.slotKindAt(1), ProjectionSlotKind.item);
        expect(projection.slotKindAt(3), ProjectionSlotKind.header);
        expect(projection.slotKindAt(4), ProjectionSlotKind.item);

        expect(projection.sectionHeaderIndexAt(0), -1);
        expect(projection.sectionEndIndexAt(0), -1);
        expect(projection.sectionHeaderIndexAt(1), 0);
        expect(projection.sectionEndIndexAt(1), 3);
        expect(projection.sectionEndIndexAt(2), 3);

        expect(projection.sectionHeaderIndexAt(3), -1);
        expect(projection.sectionEndIndexAt(3), -1);
        expect(projection.sectionHeaderIndexAt(4), 3);
        expect(projection.sectionEndIndexAt(4), 5);
        expect(projection.sectionEndIndexAt(-1), -1);
        expect(projection.sectionEndIndexAt(5), -1);
      },
    );

    test('grouped sort direction flip reverses sections in O(n)', () {
      final groups = GroupManager<_Row>(
        options: [
          GroupOption<_Row, String>(id: 'group', valueBuilder: (r) => r.group),
        ],
      );
      final scoreSort = ValueSortOption<_Row, int>(
        id: 'score',
        sortIdentifier: (r) => r.score,
      );
      final sort = SortManager<_Row>(options: [scoreSort]);
      final controller =
          CollectionController<_Row>(
            keyOf: (r) => r.id,
            group: groups,
            sort: sort,
          )..addAll([
            (id: '1', group: 'A', title: 'A1', score: 10),
            (id: '2', group: 'A', title: 'A2', score: 30),
            (id: '3', group: 'A', title: 'A3', score: 20),
          ]);
      addTearDown(() {
        controller.dispose();
        groups.close();
        sort.close();
      });

      sort.setCurrent(scoreSort);
      sort.setSortOrder(SortOrder.ascending);
      final asc = controller.root.children.first.flattenedItems
          .map((r) => r.id)
          .toList();
      expect(asc, ['1', '3', '2']);

      sort.toggleOrder();
      final desc = controller.root.children.first.flattenedItems
          .map((r) => r.id)
          .toList();
      expect(desc, ['2', '3', '1']);
    });
  });

  group('Level 1 & Level 2 consolidation fixes', () {
    test(
      'FilterManager.clear notifies once across multiple active filters',
      () {
        final f1 = Filter<_Row, String>(id: 'g', test: (r, v) => r.group == v)
          ..add('A');
        final f2 = Filter<_Row, int>(id: 's', test: (r, v) => r.score == v)
          ..add(10);
        final manager = FilterManager<_Row>(filters: [f1, f2]);
        addTearDown(manager.close);

        var notifications = 0;
        manager.addListener(() => notifications++);
        manager.clear();
        expect(notifications, 1);
        expect(manager.isNotEmpty, isFalse);
      },
    );

    test(
      'SelectionManager.dispose clears inverted scopes and toString is safe',
      () {
        final selection = SelectionManager()
          ..selectAllExcept(except: const ['a'], scope: 's1');
        expect(selection.toString(), contains('SelectionManager'));
        selection.dispose();
        expect(selection.isInverted(scope: 's1'), isFalse);
        expect(selection.isEmpty, isTrue);

        final selection2 = SelectionManager()..selectAll(['x', 'y']);
        addTearDown(selection2.close);
        selection2.removeKey('x');
        expect(selection2.isSelected('x'), isFalse);
        expect(selection2.isSelected('y'), isTrue);
      },
    );

    test('LinkManager.dispose does not fire spurious notifications', () {
      final links = LinkManager()
        ..add(
          const NodeLink(id: 'l1', sourceId: 'a', targetId: 'b', type: 'rel'),
        );
      var notifications = 0;
      links.addListener(() => notifications++);
      links.dispose();
      expect(notifications, 0);
    });

    test(
      'HighlightRules.rulesToJson, activeFields, hasRowRules, and refresh',
      () {
        const rules = [
          HighlightRule<String>(
            field: 'score',
            condition: HighlightCondition.value(
              ValueFilter.compare(ValueOperator.greaterThan, 50),
            ),
            style: 'high',
          ),
          HighlightRule<String>(
            field: 'group',
            condition: HighlightCondition.value(ValueFilter.blank()),
            style: 'rowA',
            wholeRow: true,
          ),
        ];
        final json = HighlightRules.rulesToJson<String>(
          rules,
          styleToJson: (s) => s,
        );
        expect(json, hasLength(2));

        final engine = HighlightRules<_Row, String>(
          rows: () => const [],
          valueOf: (r, f) => f == 'score' ? r.score : r.group,
          rules: rules,
        );
        addTearDown(engine.dispose);

        expect(engine.activeFields, {'score', 'group'});
        expect(engine.hasRowRules, isTrue);

        var refreshed = 0;
        engine.addListener(() => refreshed++);
        engine.refresh();
        expect(refreshed, 1);
      },
    );

    test('CollectionEdits.dirtyFieldsOf reports dirty fields per row', () {
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..add((id: '1', group: 'A', title: 'Old', score: 1));
      final edits = CollectionEdits<_Row>(controller);
      addTearDown(() {
        edits.dispose();
        controller.dispose();
      });

      expect(edits.dirtyFieldsOf('1'), isEmpty);
      edits.setField(
        '1',
        'title',
        'New',
        read: (r) => r.title,
        write: (r, v) =>
            (id: r.id, group: r.group, title: v! as String, score: r.score),
      );
      expect(edits.dirtyFieldsOf('1'), {'title'});
      edits.accept();
      expect(edits.dirtyFieldsOf('1'), isEmpty);
    });

    test(
      'AggregationManager.addAll([]) is a no-op and computeOne is safe',
      () {
        final agg = AggregationManager<_Row>(
          aggregations: [
            Aggregation.sum<_Row>(id: 'sum', valueGetter: (r) => r.score),
          ],
        );
        addTearDown(agg.close);

        var notifications = 0;
        agg.addListener(() => notifications++);
        agg.addAll(const []);
        expect(notifications, 0);

        final items = [(id: '1', group: 'A', title: 'A', score: 10)];
        expect(agg.computeOne<num>('sum', items), 10);
        expect(agg.computeOne<String>('sum', items), isNull);
      },
    );
  });
}
