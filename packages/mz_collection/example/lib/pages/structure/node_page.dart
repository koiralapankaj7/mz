import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';

/// The Node<T> structure the controller builds, used on its own: items,
/// child nodes, moves, collapse, traversal, search and clone.
class NodePage extends StatefulWidget {
  const NodePage({super.key});

  @override
  State<NodePage> createState() => _NodePageState();
}

class _NodePageState extends State<NodePage> with FeatureState<NodePage> {
  late Node<String> _root;
  var _selected = 'fruit';
  var _next = 0;
  CollapseSnapshot? _collapse;

  static String _key(String item) => item;

  @override
  void initState() {
    super.initState();
    _reset();
  }

  void _reset() {
    _root = Node<String>(
      id: 'root',
      keyOf: _key,
      items: ['loose item'],
      children: [
        Node(
          id: 'fruit',
          keyOf: _key,
          items: ['banana', 'apple', 'cherry'],
          children: [
            Node(id: 'citrus', keyOf: _key, items: ['lime', 'orange']),
          ],
        ),
        Node(id: 'veg', keyOf: _key, items: ['kale', 'leek']),
        Node(id: 'grain', keyOf: _key, items: ['rice']),
      ],
    );
    watch(_root, () => 'root notified (version change)');
  }

  @override
  void dispose() {
    _root.dispose();
    super.dispose();
  }

  Node<String> get _node => _root.findNode(_selected) ?? _root;

  List<String> _lines() {
    final lines = <String>[];
    void visit(Node<String> node, int indent) {
      final pad = '  ' * indent;
      lines.add(
        '$pad${node.isCollapsed ? '▸' : '▾'} ${node.id} '
        '(${node.length} items, ${node.childCount} children, '
        'depth ${node.depth})',
      );
      if (node.isCollapsed && node.hasParent) return;
      for (final item in node) {
        lines.add('$pad    • $item');
      }
      for (final child in node.children) {
        visit(child, indent + 1);
      }
    }

    visit(_root, 0);
    return lines;
  }

  @override
  Widget build(BuildContext context) {
    // descendants() includes the root itself.
    final ids = [for (final node in _root.descendants()) node.id];
    final node = _node;
    return FeatureScaffold(
      title: 'Node tree',
      summary:
          'Node<T> is the structure behind CollectionController.root: an '
          'Iterable of items plus child nodes, with collapse state, '
          'traversal, search, moves and snapshots. Usable on its own.',
      tryThis:
          'Select fruit, sort its items, then move citrus under veg.\n'
          'Collapse to level 1, capture collapse state, expand all, restore.\n'
          'findNodeByKey("lime") finds the node holding the item.',
      log: log,
      controls: [
        LabeledDropdown<String>(
          label: 'node',
          value: ids.contains(_selected) ? _selected : 'root',
          values: ids,
          onChanged: (id) => setState(() => _selected = id),
        ),
        ControlGroup('Items', [
          ActionButton(
            'add item',
            () => run('${node.id}.add', () => node.add('new ${_next++}')),
          ),
          ActionButton('sort items', () => run('${node.id}.sort()', node.sort)),
          ActionButton(
            'remove first',
            () => run(
              '${node.id}.remove(first)',
              () => node.isEmpty ? null : node.remove(node.first),
            ),
          ),
          ActionButton(
            'upsert "apple"',
            () => run('${node.id}.upsert(apple)', () => node.upsert('apple')),
          ),
        ]),
        ControlGroup('Children', [
          ActionButton(
            'add child',
            () => run('${node.id}.addChild', () {
              node.addChild(Node(id: 'child${_next++}', keyOf: _key));
            }),
          ),
          ActionButton(
            'move citrus → veg',
            () => run('citrus.moveTo(veg)', () {
              final citrus = _root.findNode('citrus');
              final veg = _root.findNode('veg');
              if (citrus == null || veg == null) return 'missing node';
              return citrus.moveTo(veg);
            }),
          ),
          ActionButton(
            'reorderChild(0 → last)',
            () => run('root.reorderChild(0, last)', () {
              return _root.reorderChild(0, _root.childCount - 1);
            }),
          ),
          ActionButton(
            'sortChildren by id',
            () => run(
              'root.sortChildren(by id)',
              () => _root.sortChildren(compare: (a, b) => a.id.compareTo(b.id)),
            ),
          ),
          ActionButton('detach', () => run('${node.id}.detach()', node.detach)),
        ]),
        ControlGroup('Collapse', [
          ActionButton('toggle', () => run('${node.id}.toggle()', node.toggle)),
          ActionButton(
            'collapseToLevel(1)',
            () =>
                run('root.collapseToLevel(1)', () => _root.collapseToLevel(1)),
          ),
          ActionButton(
            'expandAll',
            () => run('root.expandAll()', _root.expandAll),
          ),
          ActionButton(
            'expandToThis',
            () => run('${node.id}.expandToThis()', node.expandToThis),
          ),
          ActionButton(
            'capture',
            () => run(
              'captureCollapseState()',
              () => _collapse = _root.captureCollapseState(),
            ),
          ),
          ActionButton(
            'restore',
            _collapse == null
                ? null
                : () => run(
                    'restoreCollapseState()',
                    () => _root.restoreCollapseState(_collapse!),
                  ),
          ),
        ]),
        ControlGroup('Queries', [
          ActionButton(
            'findNodeByKey(lime)',
            () => run('findNodeByKey(lime)', () => _root.findNodeByKey('lime')),
          ),
          ActionButton(
            'flattenedItems',
            () => run('root.flattenedItems', () => _root.flattenedItems),
          ),
          ActionButton(
            'pathFromRoot',
            () => run(
              '${node.id}.pathFromRoot',
              () => node.pathFromRoot.map((n) => n.id),
            ),
          ),
          ActionButton(
            'leaves',
            () => run('root.leaves', () => _root.leaves.map((n) => n.id)),
          ),
          ActionButton(
            'findAllItems(len 4)',
            () => run(
              'findAllItems(length == 4)',
              () => _root.findAllItems((item) => item.length == 4),
            ),
          ),
          ActionButton(
            'clone',
            () => run(
              'clone(deep, newId: copy)',
              () => _root.clone(newId: 'copy').flattenedLength,
            ),
          ),
          ActionButton(
            'reset tree',
            () => run('reset', () {
              unwatchAll();
              _root.dispose();
              _reset();
            }),
          ),
        ]),
      ],
      status: StatusLine({
        'flattenedLength': _root.flattenedLength,
        'height': _root.height,
        'selected': '${node.id} depth ${node.depth}',
      }),
      body: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          for (final line in _lines())
            Text(line, style: const TextStyle(fontFamily: 'monospace')),
        ],
      ),
    );
  }
}
