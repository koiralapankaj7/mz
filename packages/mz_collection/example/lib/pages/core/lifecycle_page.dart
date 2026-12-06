import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';

/// A stock row, keyed by its name.
typedef _Stock = ({String name, int qty});

/// A minimal ChangeListenable of the page's own.
class _Counter with ChangeListenable {
  int value = 0;

  void increment() {
    value++;
    notifyChanged();
  }
}

/// Ownership rules (dispose vs close) and the core primitives
/// (ChangeListenable, Tristate, TransformSource).
class LifecyclePage extends StatefulWidget {
  const LifecyclePage({super.key});

  @override
  State<LifecyclePage> createState() => _LifecyclePageState();
}

class _LifecyclePageState extends State<LifecyclePage>
    with FeatureState<LifecyclePage> {
  final _stock = CollectionController<_Stock>(keyOf: (item) => item.name)
    ..addAll([(name: 'bolts', qty: 10), (name: 'nuts', qty: 4)]);
  final _counter = _Counter();
  var _qty = 1;

  @override
  void initState() {
    super.initState();
    watch(_stock, () => 'stock: ${describeCollectionChanges(_stock.changes)}');
    watch(_counter, () => 'counter → ${_counter.value}');
  }

  @override
  void dispose() {
    _stock.dispose();
    _counter.close();
    super.dispose();
  }

  void _disposedController() => run('dispose() then use', () {
    final controller = CollectionController<int>(keyOf: (i) => '$i')
      ..addAll([1, 2, 3]);
    final projection = CollectionProjection<int>(controller: controller);
    controller.dispose();
    final reads =
        'isDisposed ${controller.isDisposed}, length ${controller.length}, '
        'projection.totalSlots ${projection.totalSlots}';
    projection.close();
    try {
      controller.add(4);
      return '$reads; add() did not throw';
    } on Object catch (error) {
      return '$reads; add() → $error';
    }
  });

  void _managerDispose() => run('manager.dispose() is reusable', () {
    final sort = SortManager<int>()
      ..add(ValueSortOption<int, int>(id: 'v', sortIdentifier: (i) => i))
      ..dispose()
      ..addChangeListener(() {});
    final reusable =
        'after dispose(): listeners can be added again '
        '(hasListeners ${sort.hasListeners})';
    sort.close();
    try {
      sort.addChangeListener(() {});
      return '$reusable; after close(): no error?';
    } on Object catch (error) {
      return '$reusable; after close(): $error';
    }
  });

  @override
  Widget build(BuildContext context) {
    return FeatureScaffold(
      title: 'Identity, ownership and core types',
      summary:
          'Items are keyed by keyOf (here the name, so an item with the same '
          'name is an update). Controllers, projections and edits are '
          'terminal on dispose(); managers use close() for terminal cleanup '
          'and dispose() only detaches.',
      tryThis:
          'upsert "bolts" with a new qty: same key, the row updates.\n'
          'Use a disposed controller: reads are empty, writes throw.\n'
          'Increment the custom ChangeListenable counter.',
      log: log,
      controls: [
        ControlGroup('Identity', [
          ActionButton(
            'upsert bolts',
            () => run(
              'upsert((name: bolts, qty: ${++_qty * 10}))',
              () => _stock.upsert((name: 'bolts', qty: _qty * 10)),
            ),
          ),
          ActionButton(
            'add screws',
            () => run(
              'add((name: screws, qty: 1))',
              () => _stock.add((name: 'screws', qty: 1)),
            ),
          ),
        ]),
        ControlGroup('Ownership', [
          ActionButton('disposed controller', _disposedController),
          ActionButton('manager dispose vs close', _managerDispose),
        ]),
        ControlGroup('Core', [
          ActionButton(
            'counter.increment',
            () => run('counter.increment()', _counter.increment),
          ),
          ActionButton(
            'Tristate.resolve',
            () => run(
              'yes/no/toggle.resolve(true), null.toTristate',
              () => [
                Tristate.yes.resolve(true),
                Tristate.no.resolve(true),
                Tristate.toggle.resolve(true),
                null.toTristate,
              ],
            ),
          ),
          ActionButton(
            'TransformSource',
            () => run('TransformSource.values', () => TransformSource.values),
          ),
        ]),
      ],
      status: StatusLine({
        'stock rows': _stock.length,
        'counter': _counter.value,
      }),
      body: ListView(
        children: [
          for (final item in _stock.sourceItems)
            ListTile(
              dense: true,
              leading: Text(_stock.keyOf(item)),
              title: Text(item.name),
              trailing: Text('qty ${item.qty}'),
            ),
        ],
      ),
    );
  }
}
