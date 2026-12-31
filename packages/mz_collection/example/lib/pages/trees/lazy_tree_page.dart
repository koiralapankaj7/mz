import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/file_entry.dart';
import 'package:mz_collection_example/data/folder_server.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/file_row.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

/// Lazily loaded tree: child hints, `loadChildren` per node, per-node
/// paging through load-more rows, errors and retries.
class LazyTreePage extends StatefulWidget {
  const LazyTreePage({super.key});

  @override
  State<LazyTreePage> createState() => _LazyTreePageState();
}

class _LazyTreePageState extends State<LazyTreePage>
    with FeatureState<LazyTreePage> {
  final _server = FolderServer(latency: const Duration(milliseconds: 500));
  late final _controller = CollectionController<FileEntry>(
    keyOf: (f) => f.id,
    parentKeyOf: (f) => f.parentId,
    defaultPageSize: 8,
    dataLoader: _server.fetch,
  );
  late final _projection = CollectionProjection<FileEntry>(
    controller: _controller,
    loadMore: true,
  );

  @override
  void initState() {
    super.initState();
    _server
      ..onEvent = log.request
      ..addListener(_serverChanged);
    watch(_projection);
    watch(
      _controller,
      () => 'controller: ${describeCollectionChanges(_controller.changes)}',
    );
    launch('load() roots', _controller.load);
  }

  void _serverChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _server
      ..onEvent = null
      ..removeListener(_serverChanged)
      ..dispose();
    _projection.close();
    _controller.dispose();
    super.dispose();
  }

  /// Expands [key] and loads its first page when nothing is loaded yet.
  void _toggle(String key) {
    final index = _projection.indexOfKey(key);
    final row = index < 0 ? null : _projection.treeAt(index);
    if (row == null || !row.isBranch) return;
    if (row.isExpanded) {
      run('collapse($key)', () => _projection.collapse(key));
      return;
    }
    run('expand($key)', () => _projection.expand(key));
    if (_controller.childKeysOf(key).isEmpty) {
      launch('loadChildren($key)', () => _controller.loadChildren(key));
    }
  }

  String _pagesOf(FileEntry entry) {
    final paging = _controller.pagination;
    final pages = PaginationEdge.node(entry.id).id;
    if (paging.hasError(pages)) return 'error';
    if (!entry.isFolder) return '${entry.size} B';
    final loaded = paging.isExhausted(pages) ? ' · all loaded' : '';
    return 'hint ${paging.hasHint(pages)}$loaded';
  }

  Widget _leading(FileEntry entry, int index) {
    final row = _projection.treeAt(index);
    final paging = _controller.pagination;
    final Widget icon;
    if (paging.isLoading(PaginationEdge.node(entry.id).id)) {
      icon = const SizedBox.square(
        dimension: 14,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    } else if (row?.isBranch ?? false) {
      icon = IconButton(
        padding: EdgeInsets.zero,
        iconSize: 20,
        tooltip: row!.isExpanded ? 'Collapse' : 'Expand',
        icon: Icon(row.isExpanded ? Icons.expand_more : Icons.chevron_right),
        onPressed: () => _toggle(entry.id),
      );
    } else {
      icon = const Icon(Icons.remove, size: 10);
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(start: (row?.depth ?? 0) * 18.0),
      child: SizedBox(width: 28, child: Center(child: icon)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final paging = _controller.pagination;
    return FeatureScaffold(
      title: 'Lazy tree and per-node paging',
      summary:
          'Root folders come from load(); every folder arrives with a child '
          'hint, so it is expandable before its children load. Expanding '
          'calls loadChildren(key); a load-more row (projection loadMore: '
          'true) pages the rest of that folder.',
      tryThis:
          'Expand Volume A: spinner, then 8 children and a load-more row.\n'
          'Fail next, then load more: the row shows the error and Retry.\n'
          'Turn on "omit parent ids": loaded children are still placed under '
          'the folder they were loaded for.',
      log: log,
      controls: [
        ControlGroup('Server', [
          LabeledDropdown<int>(
            label: 'latency ms',
            value: _server.latency.inMilliseconds,
            values: const [0, 200, 500, 1500],
            onChanged: (ms) =>
                setState(() => _server.latency = Duration(milliseconds: ms)),
          ),
          ToggleChip(
            'fail next',
            value: _server.failNext,
            onChanged: (v) => setState(() => _server.failNext = v),
          ),
          ToggleChip(
            'fail always',
            value: _server.failAlways,
            onChanged: (v) => setState(() => _server.failAlways = v),
          ),
          ToggleChip(
            'omit parent ids',
            value: _server.omitParentIds,
            onChanged: (v) => setState(() => _server.omitParentIds = v),
          ),
        ]),
        ControlGroup('Loading', [
          ActionButton(
            'refresh roots',
            () => launch('refresh()', _controller.refresh),
          ),
          ActionButton(
            'load more roots',
            () => launch('load()', _controller.load),
          ),
          ActionButton(
            'refreshChildren(root-0)',
            () => launch(
              'refreshChildren(root-0)',
              () => _controller.refreshChildren('root-0'),
            ),
          ),
          ActionButton(
            'mayHaveChildren(root-1)',
            () => run(
              'mayHaveChildren(root-1)',
              () => _controller.mayHaveChildren('root-1'),
            ),
          ),
          ActionButton(
            'collapseAll',
            () => run('collapseAll()', _projection.collapseAll),
          ),
        ]),
      ],
      status: StatusLine({
        'requests': _server.requests,
        'in flight': _server.inFlight,
        'items': _controller.sourceItems.length,
        'rows': _projection.totalSlots,
        'roots exhausted': paging.isExhausted(PaginationEdge.trailing.id),
        'anyLoading': paging.isAnyLoading,
      }),
      body: ProjectionList<FileEntry>(
        projection: _projection,
        emptyText: 'Loading roots…',
        onLoadMore: (section) => launch(
          'loadChildren($section) (next page)',
          () => _controller.loadChildren(section),
        ),
        itemBuilder: (context, entry, index) => FileRow(
          entry: entry,
          leading: [_leading(entry, index)],
          trailing: Text(_pagesOf(entry)),
          onTap: () => _toggle(entry.id),
        ),
      ),
    );
  }
}
