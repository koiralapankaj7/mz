import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/file_tree.dart';
import 'package:mz_sliver_example/data/keyed_rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

const double _treeRowExtent = 40;

/// A file tree: expanding and collapsing are data changes (rows keyed by
/// node, a new data version), dragging a file
/// onto a folder reparents it (`onReorder`, `allowDropInto`), and `revealIndex`
/// jumps to any row.
class TreePage extends StatefulWidget {
  /// Creates the page.
  const TreePage({super.key});

  @override
  State<TreePage> createState() => _TreePageState();
}

class _TreePageState extends State<TreePage> {
  final _list = GlobalKey<MzSliverState>();
  final _log = ValueNotifier<List<String>>([]);
  List<FileNode> _roots = [];
  final List<FileNode> _visible = [];
  late MzSliverChildDelegate _data;
  int _version = 0;
  int _files = -1;
  bool _dropInto = true;
  bool _siblingOrder = false;
  double _alignment = 0.5;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final files = (GalleryScope.of(context).sampleCount ~/ 50).clamp(2, 2000);
    if (files != _files) {
      _files = files;
      _roots = FileTree.generate(files: files);
      _roots.first.expanded = true;
      _reflatten();
    }
  }

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  /// Flattens the visible nodes again; used when the tree's shape changes
  /// (reparenting).
  void _reflatten() {
    _visible
      ..clear()
      ..addAll(FileTree.visibleUnder(_roots));
    _publish();
  }

  /// Rows are keyed by node id: the key lookup tells the list where each
  /// mounted row went.
  MzSliverChildDelegate _source() {
    final visible = [..._visible];
    return keyedRows(
      itemCount: visible.length,
      keyAt: (i) => visible[i].id,
      itemExtent: _treeRowExtent,
      revisionBuilder: (i) => (visible[i].expanded, visible[i].depth),
      itemBuilder: (context, i) => TreeRow(node: visible[i], onToggle: _toggle),
      dataVersion: ++_version,
    );
  }

  void _publish() => _data = _source();

  /// Rows with unchanged revisions are reused across edits, so the tapped
  /// node's index is looked up rather than captured.
  void _toggle(FileNode node) {
    final i = _visible.indexOf(node);
    if (i < 0 || !node.folder) return;
    setState(() {
      if (node.expanded) {
        final count = FileTree.visibleUnder(node.children).length;
        node.expanded = false;
        _visible.removeRange(i + 1, i + 1 + count);
      } else {
        node.expanded = true;
        final shown = FileTree.visibleUnder(node.children);
        _visible.insertAll(i + 1, shown);
      }
      _publish();
    });
  }

  void _setAll({required bool expanded}) => setState(() {
    void visit(FileNode node) {
      if (!node.folder) return;
      node.expanded = expanded;
      node.children.forEach(visit);
    }

    _roots.forEach(visit);
    _reflatten();
  });

  /// A drop into a folder, or between siblings ([_canDrop]).
  bool _canDropTo(MzReorderDrop drop) {
    if (!drop.isInto) {
      return [
        drop.beforeIndex,
        drop.afterIndex,
      ].any((i) => i != null && _canDrop(drop.fromIndex, i));
    }
    final node = _visible[drop.fromIndex];
    final folder = _visible[drop.intoIndex!];
    return folder.folder &&
        !identical(folder, node.parent) &&
        !identical(folder, node) &&
        !node.isAncestorOf(folder);
  }

  void _dropIntoFolder(int from, int target) {
    final node = _visible[from];
    final folder = _visible[target];
    setState(() {
      node.parent?.children.remove(node);
      folder
        ..add(node)
        ..expanded = true;
      logEvent(_log, '${node.label} → ${folder.label}');
      _reflatten();
    });
  }

  /// Sibling reorder: only among files of the same folder.
  bool _canDrop(int from, int to) =>
      _siblingOrder &&
      to < _visible.length &&
      identical(_visible[from].parent, _visible[to].parent);

  /// Drops into a folder, or between rows as `_reorder` does.
  void _onDrop(MzReorderDrop drop) {
    if (drop.intoIndex case final target?) {
      _dropIntoFolder(drop.fromIndex, target);
    } else {
      _reorder(drop.fromIndex, drop.toIndex);
    }
  }

  /// [to] is the moved row's final index. The parent is expanded (its row
  /// was visible), so every sibling is visible and the new visible order
  /// gives the new sibling order.
  void _reorder(int from, int to) => setState(() {
    final order = [..._visible];
    final node = order.removeAt(from);
    order.insert(to, node);
    final parent = node.parent!;
    parent.children
      ..clear()
      ..addAll(order.where((n) => identical(n.parent, parent)));
    logEvent(_log, 'reorder ${node.label} to row $to');
    _reflatten();
  });

  void _revealLast() => _list.currentState?.revealIndex(
    _visible.length - 1,
    duration: const Duration(milliseconds: 300),
    alignment: _alignment,
  );

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Tree',
    description:
        'One item per visible node, indented by depth. Expand and collapse '
        'change the rows (keyed by node, a new dataVersion); revisionBuilder '
        'keeps unchanged rows. '
        'Drag a file by its handle onto a folder to move it there '
        '(onReorder reports drop.intoIndex); its own descendants are rejected '
        'in canDropTo.',
    tryThis: const [
      'tap Folder 0.1',
      'drag a file onto Folder 1',
      'jump to the last row',
      'allow sibling order and drag within a folder',
    ],
    apis: const [
      'onReorder',
      'allowDropInto',
      'canDropTo',
      'MzDropEdge.onto',
      'dataVersion',
      'revealIndex',
      'revisionBuilder',
    ],
    controls: [
      ControlSection(
        title: 'Tree',
        children: [
          ButtonsControl(
            children: [
              TextButton.icon(
                onPressed: _revealLast,
                icon: const Icon(Icons.vertical_align_bottom),
                label: const Text('Jump to last row'),
              ),
              OutlinedButton(
                onPressed: () => _setAll(expanded: true),
                child: const Text('Expand all'),
              ),
              OutlinedButton(
                onPressed: () => _setAll(expanded: false),
                child: const Text('Collapse all'),
              ),
            ],
          ),
          SliderControl(
            label: 'Reveal alignment',
            value: _alignment,
            min: 0,
            max: 1,
            divisions: 4,
            format: (v) => v.toStringAsFixed(2),
            onChanged: (v) => setState(() => _alignment = v),
          ),
          ReadoutControl(label: 'Visible rows', value: '${_visible.length}'),
        ],
      ),
      ControlSection(
        title: 'Drag',
        children: [
          SwitchControl(
            label: 'Drop into folders',
            value: _dropInto,
            onChanged: (v) => setState(() => _dropInto = v),
          ),
          SwitchControl(
            label: 'Sibling order',
            help: 'Reorder files within their folder',
            value: _siblingOrder,
            onChanged: (v) => setState(() => _siblingOrder = v),
          ),
          EventLogControl(log: _log, lines: 4),
        ],
      ),
    ],
    child: CustomScrollView(
      slivers: [
        MzSliver(
          key: _list,
          delegate: _data,
          reorder: MzReorderConfig(
            canDrag: (i) => !_visible[i].folder,
            canDropTo: _canDropTo,
            allowDropInto: _dropInto,
            onReorder: _onDrop,
          ),
        ),
      ],
    ),
  );
}

/// A tree row: indent, expander or drag handle, icon and label.
class TreeRow extends StatelessWidget {
  /// Creates a row for [node].
  const TreeRow({super.key, required this.node, required this.onToggle});

  /// The node shown.
  final FileNode node;

  /// Called when a folder row is tapped.
  final ValueChanged<FileNode> onToggle;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      children: [
        SizedBox(width: 16.0 + 24 * node.depth),
        if (node.folder)
          Icon(node.expanded ? Icons.expand_more : Icons.chevron_right)
        else
          const MzDragHandle(child: Icon(Icons.drag_indicator, size: 18)),
        const SizedBox(width: 8),
        Icon(
          node.folder ? Icons.folder_outlined : Icons.description_outlined,
          size: 18,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            node.label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
    return node.folder ? InkWell(onTap: () => onToggle(node), child: row) : row;
  }
}
