import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/file_entry.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/file_row.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

/// Item trees from `parentKeyOf`: expand / collapse, filtering that keeps
/// ancestors, per-level sorting, tree edits and cascading tri-state
/// selection.
class ItemTreePage extends StatefulWidget {
  const ItemTreePage({super.key});

  @override
  State<ItemTreePage> createState() => _ItemTreePageState();
}

class _ItemTreePageState extends State<ItemTreePage>
    with FeatureState<ItemTreePage> {
  final _search = SearchFilter<FileEntry>(valuesRetriever: (f) => [f.name]);
  late final _filter = FilterManager<FileEntry>(filters: [_search]);
  final _byName = ComparableSortOption<FileEntry>(
    id: 'folders_first_then_name',
    comparables: (f) => [if (f.isFolder) 0 else 1, f.name],
  );
  late final _sort = SortManager<FileEntry>(options: [_byName]);
  late CollectionController<FileEntry> _controller;
  late CollectionProjection<FileEntry> _projection;
  var _initiallyExpanded = false;
  var _selectedKey = 'f0';
  var _next = 1000;

  @override
  void initState() {
    super.initState();
    _build(SampleData.files());
  }

  void _build(List<FileEntry> entries) {
    _controller = CollectionController<FileEntry>(
      keyOf: (f) => f.id,
      parentKeyOf: (f) => f.parentId,
      initiallyExpanded: _initiallyExpanded,
      filter: _filter,
      sort: _sort,
    )..addAll(entries);
    _projection = CollectionProjection<FileEntry>(controller: _controller);
    watch(_projection, () => describeProjectionChanges(_projection.changes));
    watch(
      _controller,
      () => 'controller: ${describeCollectionChanges(_controller.changes)}',
    );
  }

  void _rebuildWithExpansion(bool expanded) =>
      run('new controller(initiallyExpanded: $expanded)', () {
        final entries = _controller.sourceItems.toList();
        unwatchAll();
        _projection.close();
        _controller.dispose();
        _initiallyExpanded = expanded;
        _build(entries);
      });

  @override
  void dispose() {
    _projection.close();
    _controller.dispose();
    _filter.close();
    _sort.close();
    super.dispose();
  }

  FileEntry? get _selected => _controller[_selectedKey];

  String? get _folderForNew {
    final selected = _selected;
    if (selected == null) return null;
    return selected.isFolder ? selected.id : selected.parentId;
  }

  Widget _checkbox(FileEntry entry) {
    final state = _controller.treeSelectionStateOf(entry.id);
    return Checkbox(
      tristate: true,
      semanticLabel: 'Select ${entry.name} and its contents',
      value: switch (state) {
        SelectionState.all => true,
        SelectionState.none => false,
        SelectionState.partial => null,
      },
      onChanged: (_) => run(
        'selectTree(${entry.id}, toggle)',
        () => _controller.selectTree(entry.id, state: Tristate.toggle),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedRow = _projection.indexOfKey(_selectedKey);
    final row = selectedRow < 0 ? null : _projection.treeAt(selectedRow);
    return FeatureScaffold(
      title: 'Item trees',
      summary:
          'parentKeyOf turns the collection into a tree: every item is a '
          'row and items with children are expandable branches (by item '
          'key). Filters keep and expand ancestors of matches; the sort '
          'orders siblings per level. Checkboxes cascade with selectTree.',
      tryThis:
          'Search "src_1": matching files plus their folders, expanded.\n'
          'Select a folder, "add child", then "move to root".\n'
          'Tick a folder: all descendants; untick one file: partial.\n'
          'Remove a folder that has children (rebuild path).',
      log: log,
      controls: [
        ControlGroup('Structure', [
          ToggleChip(
            'initiallyExpanded',
            value: _initiallyExpanded,
            onChanged: _rebuildWithExpansion,
          ),
          ControlField(
            label: 'search names',
            width: 160,
            onChanged: (q) => _search.query = q,
          ),
          ActionButton(
            'toggle sort order',
            () => run('sort.toggleOrder()', () {
              _sort.toggleOrder(triState: false);
            }),
          ),
          ActionButton(
            'expandAll',
            () => run('expandAll()', _projection.expandAll),
          ),
          ActionButton(
            'collapseAll',
            () => run('collapseAll()', _projection.collapseAll),
          ),
        ]),
        ControlGroup('Selected $_selectedKey', [
          ActionButton(
            'toggleCollapse',
            () => run(
              'toggleCollapse($_selectedKey)',
              () => _projection.toggleCollapse(_selectedKey),
            ),
          ),
          ActionButton(
            'add child',
            () => run('add(file under ${_folderForNew ?? 'root'})', () {
              final id = 'new${_next++}';
              _controller.add(
                FileEntry(
                  id: id,
                  parentId: _folderForNew,
                  name: 'added_$id.txt',
                  isFolder: false,
                  size: 1,
                ),
              );
              return id;
            }),
          ),
          ActionButton(
            'add root folder',
            () => run('add(root folder)', () {
              _controller.add(
                FileEntry(
                  id: 'new${_next++}',
                  parentId: null,
                  name: 'New folder ${_next - 1}',
                  isFolder: true,
                ),
              );
            }),
          ),
          ActionButton(
            'rename',
            () => run(
              'update($_selectedKey, name)',
              () => _controller.update(
                _selectedKey,
                (f) => f.copyWith(name: '${f.name}*'),
              ),
            ),
          ),
          ActionButton(
            'move to root',
            () => run(
              'update($_selectedKey, parent: null)',
              () => _controller.update(_selectedKey, (f) => f.movedTo(null)),
            ),
          ),
          ActionButton(
            'move under f1',
            () => run(
              'update($_selectedKey, parent: f1)',
              () => _controller.update(_selectedKey, (f) => f.movedTo('f1')),
            ),
          ),
          ActionButton(
            'remove',
            () => run(
              'remove($_selectedKey)',
              () => _controller.remove(_selectedKey),
            ),
          ),
          ActionButton(
            'childKeysOf',
            () => run(
              'childKeysOf($_selectedKey)',
              () => _controller.childKeysOf(_selectedKey),
            ),
          ),
          ActionButton(
            'descendantKeysOf',
            () => run(
              'descendantKeysOf($_selectedKey)',
              () => _controller.descendantKeysOf(_selectedKey),
            ),
          ),
          ActionButton(
            'parentKeyOf',
            () => run(
              'parentKeyOf($_selectedKey)',
              () => switch (_selected) {
                null => null,
                final selected => '${_controller.parentKeyOf(selected)}',
              },
            ),
          ),
        ]),
        ControlGroup('Selection', [
          ActionButton(
            'clear selection',
            () => run('selection.clear()', _controller.selection.clear),
          ),
          ActionButton(
            'stateOfTree(f0)',
            () => run(
              'selection.stateOfTree(f0, keysIn, childrenOf)',
              () => _controller.selection.stateOfTree(
                'f0',
                totalKeys: 1 + _controller.descendantKeysOf('f0').length,
                keysIn: (key) => [key],
                childrenOf: _controller.childKeysOf,
              ),
            ),
          ),
        ]),
      ],
      status: StatusLine({
        'isTree': _controller.isTree,
        'rows': _projection.totalSlots,
        'items': _controller.sourceItems.length,
        'selected row': row == null
            ? 'hidden'
            : 'depth ${row.depth}, branch ${row.isBranch}, '
                  'expanded ${row.isExpanded}',
        'checked': _controller.selection.count,
      }),
      body: ProjectionList<FileEntry>(
        projection: _projection,
        itemBuilder: (context, entry, index) => FileRow(
          entry: entry,
          selected: entry.id == _selectedKey,
          leading: [
            TreeRowLeading(
              projection: _projection,
              index: index,
              itemKey: entry.id,
            ),
            _checkbox(entry),
          ],
          onTap: () => setState(() => _selectedKey = entry.id),
        ),
      ),
    );
  }
}
