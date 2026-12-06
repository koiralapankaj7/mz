// Compiles and executes every README Quick Start & Recipe snippet on VM + Web.

import 'dart:async';

import 'package:mz_collection/export.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

typedef _Task = ({String id, String title, String team, int priority});
typedef _Folder = ({String id, String? parentId, String name});
typedef _Order = ({String id, String customer, int total});
typedef _Todo = ({String id, String title, bool done});

void main() {
  group('README snippets', () {
    test('Quick Start: grouped & sorted projection', () {
      final controller = CollectionController<_Task>(
        keyOf: (t) => t.id,
        sort: SortManager<_Task>(
          options: [
            ValueSortOption<_Task, int>(
              id: 'priority',
              sortIdentifier: (t) => t.priority,
              sortOrder: SortOrder.ascending,
            ),
          ],
        ),
        group: GroupManager<_Task>(
          options: [
            GroupOption<_Task, String>(id: 'team', valueBuilder: (t) => t.team),
          ],
        ),
      );
      final projection = CollectionProjection<_Task>(controller: controller);

      controller.addAll([
        (id: 't1', title: 'Ship v1', team: 'Core', priority: 2),
        (id: 't2', title: 'Fix leak', team: 'Core', priority: 1),
        (id: 't3', title: 'Write docs', team: 'DX', priority: 1),
      ]);

      expect(projection.totalSlots, 5);
      expect(projection.isHeader(0), isTrue);
      expect(projection.getItem(1)!.id, 't2');

      projection.dispose();
      controller.dispose();
    });

    test('Recipe: item tree & tri-state selection', () {
      final controller =
          CollectionController<_Folder>(
            keyOf: (f) => f.id,
            parentKeyOf: (f) => f.parentId,
            initiallyExpanded: true,
          )..addAll([
            (id: 'root-a', parentId: null, name: 'Workspace'),
            (id: 'child-1', parentId: 'root-a', name: 'Design'),
            (id: 'child-2', parentId: 'root-a', name: 'Specs'),
          ]);

      final projection = CollectionProjection<_Folder>(controller: controller);
      expect(projection.totalSlots, 3);

      controller.setExpanded('root-a', expanded: false);
      expect(projection.totalSlots, 1);

      controller.selectTree('root-a');
      expect(controller.treeSelectionStateOf('root-a'), SelectionState.all);

      projection.dispose();
      controller.dispose();
    });

    test('Recipe: CellSearch & HighlightRules', () {
      final controller = CollectionController<_Order>(keyOf: (o) => o.id)
        ..addAll([
          (id: '1', customer: 'Acme Corp', total: 120),
          (id: '2', customer: 'Beta LLC', total: 950),
        ]);

      final search = CellSearch<_Order>.collection(
        controller,
        textOf: (o, field) => field == 'customer' ? o.customer : '${o.total}',
      )..search('acme', fields: const ['customer']);
      expect(search.matches, hasLength(1));

      final highlights = HighlightRules<_Order, String>.collection(
        controller,
        valueOf: (o, field) => o.total,
        rules: const [
          HighlightRule<String>(
            field: 'total',
            condition: HighlightCondition.aboveAverage(),
            style: 'high-value',
          ),
        ],
      );
      expect(
        highlights.rulesAt(controller['2']!, 'total').single.style,
        'high-value',
      );

      highlights.dispose();
      search.dispose();
      controller.dispose();
    });

    test('Recipe: ExportGrid CSV & XLSX', () {
      const grid = ExportGrid(
        header: ['Order', 'Amount'],
        rows: [
          [ExportCell('SO-100'), ExportCell('250', 250)],
          [ExportCell('=SUM(A1:A2)'), ExportCell('99', 99)],
        ],
        columnWidths: [120, 80],
      );

      expect(grid.toCsv(), contains("'=SUM(A1:A2)"));
      expect(grid.toXlsx(), isNotEmpty);
    });

    test('Recipe: reactive streams & local DB', () async {
      final driftWatch = StreamController<List<_Todo>>();
      final repoActions = StreamController<CollectionStreamEvent<_Todo>>();
      final controller = CollectionController<_Todo>(keyOf: (t) => t.id);

      controller.bindStream(
        driftWatch.stream,
        id: 'todos',
        diff: true,
        coalesce: const Duration(milliseconds: 8),
      );
      controller.bindEvents(
        repoActions.stream,
        coalesce: const Duration(milliseconds: 8),
      );
      expect(controller.activeStreamCount, 2);

      driftWatch.add([(id: '0', title: 'Watch DB', done: true)]);
      repoActions.add(
        const CollectionStreamUpsert([(id: '1', title: 'Ship', done: false)]),
      );
      await Future<void>.delayed(const Duration(milliseconds: 25));

      expect(controller.length, 2);
      expect(controller['0']?.title, 'Watch DB');
      expect(controller['1']?.title, 'Ship');

      controller.dispose();
      expect(controller.activeStreamCount, 0);
      expect(driftWatch.hasListener, isFalse);
      expect(repoActions.hasListener, isFalse);

      await driftWatch.close();
      await repoActions.close();
    });

    test('Recipe: standalone Paginator', () {
      final store = PageStore<String>();
      final paginator = Paginator<String>.manual(store: store);
      const request = BasicPaginationRequest(
        edge: PaginationEdge.trailing,
        token: PageToken.empty,
        limit: 20,
      );
      final gen = paginator.onStart(request);
      paginator.onComplete(
        request,
        const PageResponse(items: ['a', 'b'], nextToken: EndToken()),
        generation: gen,
      );
      expect(store.items, hasLength(2));
      paginator.dispose();
      store.dispose();
    });
  });
}
