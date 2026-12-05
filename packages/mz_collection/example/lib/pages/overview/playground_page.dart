import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

/// Direct immutable record used by the playground (no class, no wrapper).
typedef Order = ({String id, String title, String category, int amount});

/// Everything together: the original offline playground over 100 to
/// 100,000 direct records with independently owned managers.
class PlaygroundPage extends StatefulWidget {
  const PlaygroundPage({super.key});

  @override
  State<PlaygroundPage> createState() => _PlaygroundPageState();
}

class _PlaygroundPageState extends State<PlaygroundPage>
    with FeatureState<PlaygroundPage> {
  late final SearchFilter<Order> _search;
  late final Filter<Order, String> _category;
  late final FilterManager<Order> _filter;
  late final ValueSortOption<Order, int> _amount;
  late final SortManager<Order> _sort;
  late final GroupOption<Order, String> _group;
  late final GroupManager<Order> _groups;
  late final CollectionController<Order> _controller;
  late final CollectionProjection<Order> _projection;
  final _aggregates = AggregationManager<Order>(
    aggregations: [
      Aggregation.count<Order>(id: 'count'),
      Aggregation.sum<Order>(id: 'amount', valueGetter: (item) => item.amount),
    ],
  );
  final _links = LinkManager();
  var _count = 1000;
  var _nextId = 1000;
  var _snapshot = '';

  Order _order(int index) => (
    id: 'order-$index',
    title: 'Order $index',
    category: ['A', 'B', 'C'][index % 3],
    amount: index % 100,
  );

  @override
  void initState() {
    super.initState();
    _search = SearchFilter<Order>(
      valuesRetriever: (item) => [item.id, item.title],
    );
    _category = Filter<Order, String>(
      id: 'category',
      test: (item, value) => item.category == value,
    );
    _filter = FilterManager<Order>(filters: [_search, _category]);
    _amount = ValueSortOption<Order, int>(
      id: 'amount',
      sortIdentifier: (item) => item.amount,
    );
    _sort = SortManager<Order>(options: [_amount]);
    _group = GroupOption<Order, String>(
      id: 'category',
      valueBuilder: (item) => item.category,
      enabled: false,
    );
    _groups = GroupManager<Order>(options: [_group]);
    _controller = CollectionController<Order>(
      keyOf: (item) => item.id,
      filter: _filter,
      sort: _sort,
      group: _groups,
      dataLoader: (request) async {
        log.request('load ${request.edge.id} ${request.token}');
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final offset = switch (request.token) {
          OffsetToken(:final offset) => offset,
          _ => 0,
        };
        // Consumes 20 server rows while returning five: the next token
        // comes from the server, not from the item count.
        return PageResponse<Order>(
          items: [
            for (var i = offset; i < offset + 5; i++) _order(1000000 + i),
          ],
          consumedCount: 20,
          nextToken: offset < 60
              ? PageToken.offset(offset + 20)
              : PageToken.end,
        );
      },
    );
    _controller.replaceAll(List.generate(_count, _order));
    _projection = CollectionProjection<Order>(
      controller: _controller,
      aggregations: _aggregates,
    );
    watch(_projection);
    watch(_controller, () => describeCollectionChanges(_controller.changes));
  }

  @override
  void dispose() {
    _projection.close();
    _controller.dispose();
    _filter.close();
    _sort.close();
    _groups.close();
    _aggregates.close();
    _links.close();
    super.dispose();
  }

  void _updateFirst() {
    if (_controller.sourceItems.isEmpty) return;
    final item = _controller.sourceItems.first;
    _controller.update(
      item.id,
      (_) => (
        id: item.id,
        title: item.title,
        category: item.category == 'A' ? 'B' : 'A',
        amount: item.amount + 1,
      ),
    );
  }

  void _linkFirstTwo() {
    if (_controller.sourceItems.length < 2) return;
    _links.add(
      NodeLink(
        id: 'demo',
        sourceId: _controller.sourceItems[0].id,
        targetId: _controller.sourceItems[1].id,
        type: 'related',
      ),
    );
    final firstId = _controller.sourceItems.first.id;
    log.result('linked: ${_links.getLinkedNodeIds(firstId)}');
  }

  @override
  Widget build(BuildContext context) {
    final aggregate = _aggregates.aggregate(_controller.items.toList());
    return FeatureScaffold(
      title: 'Playground',
      summary:
          'Every manager working together over direct records '
          '(a Dart record type, no wrapper). Each later page isolates one '
          'feature.',
      tryThis:
          'Switch to 100,000 records, then search, toggle the sort and group.\n'
          'Select rows, Save state, Remove selected, Restore state: the '
          'removed keys come back selected, because with a dataLoader '
          'restoreState keeps keys whose rows may load later.\n'
          'Load page: the fake server consumes 20 rows per page but sends 5.',
      log: log,
      controls: [
        LabeledDropdown<int>(
          label: 'Records',
          value: _count,
          values: const [100, 1000, 10000, 100000],
          onChanged: (count) => run('replaceAll($count records)', () {
            _count = count;
            _nextId = count;
            _controller.replaceAll(List.generate(count, _order));
          }),
        ),
        ControlField(
          label: 'Search orders',
          onChanged: (value) => _search.query = value,
        ),
        ToggleChip(
          'Category A',
          value: _category.contains('A'),
          onChanged: (_) =>
              run('category.toggle(A)', () => _category.toggle('A')),
        ),
        ToggleChip(
          'Groups',
          value: _group.enabled,
          onChanged: (value) =>
              run('group.enabled = $value', () => _group.enabled = value),
        ),
        ActionButton(
          'Toggle sort',
          () => run('amount.toggle()', _amount.toggle),
        ),
        ActionButton(
          'Add item',
          () => run('add', () => _controller.add(_order(_nextId++))),
        ),
        ActionButton(
          'Update category',
          () => run('update first', _updateFirst),
        ),
        ActionButton(
          'Remove selected',
          () => run(
            'removeAll(selected)',
            () =>
                _controller.removeAll(_controller.selection.allSelected).length,
          ),
        ),
        ActionButton('Load page', () => launch('load()', _controller.load)),
        ActionButton(
          'Refresh page',
          () => launch('refresh()', _controller.refresh),
        ),
        ActionButton(
          'Save state',
          () => run(
            'captureState().toJson()',
            () => _snapshot = jsonEncode(_controller.captureState().toJson()),
          ),
        ),
        ActionButton(
          'Restore state',
          _snapshot.isEmpty
              ? null
              : () => run(
                  'restoreState',
                  () => _controller.restoreState(
                    CollectionSnapshot.fromJson(
                      jsonDecode(_snapshot) as Map<String, dynamic>,
                    ),
                  ),
                ),
        ),
        ActionButton('Link first two', () => run('links.add', _linkFirstTwo)),
        ActionButton('Clear', () => run('clear()', _controller.clear)),
      ],
      status: StatusLine({
        'Source:': _controller.sourceItems.length,
        'projected:': _projection.totalSlots,
        'selected:': _controller.selection.count,
        'aggregate count': aggregate.get<int>('count'),
        'amount': aggregate.get<double>('amount'),
      }),
      body: ProjectionList<Order>(
        projection: _projection,
        itemBuilder: (context, order, index) => CheckboxListTile(
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          value: _controller.selection.isSelected(order.id),
          onChanged: (_) => _controller.selection.select(order.id),
          title: Text('${order.title} · ${order.category} · ${order.amount}'),
        ),
      ),
    );
  }
}
