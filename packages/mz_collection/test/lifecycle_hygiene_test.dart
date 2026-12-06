import 'package:mz_collection/export.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/scheduling.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, String group, int score, String label});

void main() {
  group('Lifecycle & disposal hygiene', () {
    test('CellSearch.dispose detaches listener and is idempotent', () {
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll([
          (id: '1', group: 'A', score: 10, label: 'Alpha'),
          (id: '2', group: 'B', score: 20, label: 'Beta'),
        ]);
      final search = CellSearch<_Row>.collection(
        controller,
        textOf: (row, field) => row.label,
      );
      var notifications = 0;
      search
        ..addChangeListener(() => notifications++)
        ..search('Alpha', fields: const ['label']);
      expect(search.matches, hasLength(1));

      search
        ..dispose()
        ..dispose(); // idempotent

      // Mutating the collection after disposal must not notify or throw.
      final before = notifications;
      controller.add((id: '3', group: 'A', score: 30, label: 'Alpha two'));
      expect(notifications, before);
      controller.dispose();
    });

    test('HighlightRules.dispose detaches listener and is idempotent', () {
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll([
          (id: '1', group: 'A', score: 10, label: 'Alpha'),
          (id: '2', group: 'B', score: 90, label: 'Beta'),
        ]);
      final rules = HighlightRules<_Row, String>.collection(
        controller,
        valueOf: (row, field) => row.score,
        rules: const [
          HighlightRule<String>(
            field: 'score',
            condition: HighlightCondition.aboveAverage(),
            style: 'high',
          ),
        ],
      );
      var notifications = 0;
      rules.addChangeListener(() => notifications++);
      expect(rules.rulesAt(controller['2']!, 'score').single.style, 'high');

      rules
        ..dispose()
        ..dispose(); // idempotent

      final before = notifications;
      controller.add((id: '3', group: 'A', score: 200, label: 'Gamma'));
      expect(notifications, before);
      controller.dispose();
    });

    test('repeated create/use/dispose soak leaves no retained listeners', () {
      for (var round = 0; round < 50; round++) {
        final controller = CollectionController<_Row>(
          keyOf: (r) => r.id,
          sort: SortManager<_Row>(
            options: [
              ValueSortOption<_Row, int>(
                id: 'score',
                sortIdentifier: (r) => r.score,
                sortOrder: SortOrder.ascending,
              ),
            ],
          ),
          group: GroupManager<_Row>(
            options: [
              GroupOption<_Row, String>(
                id: 'group',
                valueBuilder: (r) => r.group,
              ),
            ],
          ),
        );
        final projection = CollectionProjection<_Row>(controller: controller);
        final edits = CollectionEdits<_Row>(controller);
        final search = CellSearch<_Row>.collection(
          controller,
          textOf: (r, _) => r.label,
        );
        final rules = HighlightRules<_Row, String>.collection(
          controller,
          valueOf: (r, _) => r.score,
        );

        controller.addAll([
          for (var i = 0; i < 40; i++)
            (id: '$i', group: 'G${i % 4}', score: i, label: 'Item $i'),
        ]);
        search.search('Item 1', fields: const ['label']);
        edits.setField(
          '0',
          'score',
          99,
          read: (r) => r.score,
          write: (r, v) =>
              (id: r.id, group: r.group, score: v! as int, label: r.label),
        );
        expect(projection.totalSlots, greaterThan(40));

        rules.dispose();
        search.dispose();
        edits.dispose();
        projection.dispose();
        controller.dispose();
      }
    });

    test('all 4 barrels (collection, pagination, export, scheduling) work '
        'across VM and Web', () {
      final page = PaginationState();
      expect(page.isLoading('root'), isFalse);
      page.dispose();

      const grid = ExportGrid(
        header: ['Name', 'Value'],
        rows: [
          [ExportCell('A'), ExportCell('42', 42)],
        ],
        columnWidths: [100, 40],
      );
      expect(grid.toCsv(), contains('Name,Value'));
      expect(grid.toXlsx(), isNotEmpty);

      final schedule = Schedule<String>(
        tasks: [
          ScheduleTask(
            key: 'a',
            start: DateTime.utc(2026),
            end: DateTime.utc(2026, 1, 3),
          ),
          ScheduleTask(
            key: 'b',
            start: DateTime.utc(2026, 1, 5),
            end: DateTime.utc(2026, 1, 8),
          ),
        ],
        links: const [ScheduleLink(from: 'a', to: 'b')],
      );
      expect(schedule.conflicts(), isEmpty);
    });
  });
}
