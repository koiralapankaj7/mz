import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/data/fake_server.dart';
import 'package:mz_collection_example/pagination/data/ticket.dart';
import 'package:mz_collection_example/pagination/pages/areas.dart';
import 'package:mz_collection_example/pagination/pages/common/server_panel.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/dart_listenable_builder.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// Trigger-scoped lazy loading.
final lazyTreePage = GalleryPage(
  id: 'trigger-lazy-tree',
  area: Areas.triggers,
  title: 'Lazy folders (triggers & hints)',
  summary:
      'Trigger-scoped pagination with paginator.triggers: hints decide which '
      'folders show an expand arrow, each folder id loads its own pages with '
      'PaginationEdge.none, and failures become TriggerPageError values.',
  tryThis: const [
    'Expand Inbox and Projects; load more pages inside each folder.',
    'Expand "Empty" – its hint is false, so canLoad is false (no arrow).',
    'Fail the next request, expand a folder, then retry from the error row.',
    'Collapse resets the folder id (keeping its hint); "Clear hints" '
        'removes every arrow that has not been loaded.',
  ],
  keywords: const [
    'Paginator.triggers',
    'TriggerPageError',
    'setHint',
    'setHints',
    'getHint',
    'hasHint',
    'clearHint',
    'hintedIds',
    'PaginationEdge.none',
    'extra',
    'startLoading',
    'complete',
    'fail',
  ],
  builder: (_) => const LazyTreeDemo(),
);

/// Lazy tree demo.
class LazyTreeDemo extends StatefulWidget {
  /// Creates the demo.
  const LazyTreeDemo({super.key});

  @override
  State<LazyTreeDemo> createState() => _LazyTreeDemoState();
}

class _LazyTreeDemoState extends State<LazyTreeDemo> {
  static const _folders = ['Inbox', 'Projects', 'Archive', 'Empty'];
  final _log = EventLog();
  final _server = FakeTicketServer(ServerSettings());
  final _paginator = Paginator<Ticket>.manual();
  final _children = <String, List<Ticket>>{};
  final _errors = <String, TriggerPageError>{};
  final _expanded = <String>{};

  /// Bumped when a folder collapses, so its in-flight page is dropped.
  final _epochs = <String, int>{};

  PaginationState get _triggers => _paginator.triggers;

  @override
  void initState() {
    super.initState();
    _triggers.setHints({
      for (final folder in _folders) folder: folder != 'Empty',
    });
    _log.info('setHints: every folder but "Empty" may have children');
  }

  Future<void> _loadPage(String folder) async {
    if (!_triggers.startLoading(folder)) {
      _log.warn('startLoading($folder) → false (loading or exhausted)');
      return;
    }
    _errors.remove(folder);
    final request = BasicPaginationRequest(
      edge: PaginationEdge.none,
      token: _triggers.getToken(folder),
      limit: 4,
      extra: {'folder': folder},
    );
    _log.info('startLoading($folder), token ${request.token}');
    final epoch = _epochs[folder] ?? 0;
    bool retired() {
      if (epoch == (_epochs[folder] ?? 0)) return false;
      _log.warn('$folder collapsed while loading: result dropped');
      return true;
    }

    try {
      final response = await _server.load(request);
      if (!mounted || retired()) return;
      _children.putIfAbsent(folder, () => []).addAll(response.items);
      _triggers.complete(folder, nextToken: response.nextToken);
      _log.success(
        'complete($folder, ${response.nextToken}): '
        '${response.items.length} children',
      );
    } on Object catch (error, stack) {
      if (!mounted || retired()) return;
      final failure = TriggerPageError(
        triggerId: folder,
        asyncError: AsyncError(error, stack),
        onRetry: () => _loadPage(folder),
        debugKey: 'folder-$folder',
      );
      _errors[folder] = failure;
      _triggers.fail(folder, failure);
      _log.error('fail($folder): TriggerPageError(${failure.error})');
    }
  }

  void _toggle(String folder) {
    if (_expanded.remove(folder)) {
      _epochs[folder] = (_epochs[folder] ?? 0) + 1;
      _triggers.reset(folder);
      _children.remove(folder);
      _errors.remove(folder);
      _log.info('collapse → reset($folder) (hint kept)');
    } else {
      _expanded.add(folder);
      if (_triggers.canLoad(folder)) {
        unawaited(_loadPage(folder));
      } else {
        _log.warn('canLoad($folder) false: hint ${_triggers.getHint(folder)}');
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    _paginator.dispose();
    _server
      ..dispose()
      ..settings.dispose();
    _log.dispose();
    super.dispose();
  }

  Widget _folder(String folder) {
    final theme = Theme.of(context);
    final expanded = _expanded.contains(folder);
    final canExpand =
        _triggers.hasHint(folder) || _triggers.isRegistered(folder);
    final error = _errors[folder];
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        ListTile(
          leading: Icon(
            canExpand
                ? (expanded ? Icons.expand_more : Icons.chevron_right)
                : Icons.remove,
          ),
          title: Text(folder),
          subtitle: Text(
            'hint ${_triggers.getHint(folder)} · '
            '${_triggers.getState(folder)?.status.name ?? 'unregistered'}',
          ),
          onTap: () => _toggle(folder),
        ),
        if (expanded) ...[
          for (final t in _children[folder] ?? const <Ticket>[])
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 56),
              child: Text(t.title, style: theme.textTheme.bodySmall),
            ),
          Padding(
            // Keyed: children are inserted above it as pages arrive.
            key: ValueKey('folder-action-$folder'),
            padding: const EdgeInsetsDirectional.only(start: 48, bottom: 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FocusKeeper(
                child: switch ((
                  _triggers.isLoading(folder),
                  error,
                  _triggers.canLoad(folder),
                )) {
                  (true, _, _) => SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      semanticsLabel: 'Loading $folder',
                    ),
                  ),
                  (_, final TriggerPageError e?, _) => TextButton.icon(
                    icon: const Icon(Icons.refresh),
                    label: Text('Retry ${e.triggerId}: ${e.error}'),
                    onPressed: () => e.onRetry?.call(),
                  ),
                  (_, _, true) => TextButton(
                    onPressed: () => _loadPage(folder),
                    child: const Text('Load more'),
                  ),
                  _ => Text(
                    _triggers.isExhausted(folder)
                        ? 'All loaded'
                        : 'No children',
                    style: theme.textTheme.bodySmall,
                  ),
                },
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return DemoLayout(
      log: _log,
      demo: DartListenableBuilder(
        sources: [_triggers],
        builder: (context) => ListView(
          children: [for (final folder in _folders) _folder(folder)],
        ),
      ),
      controls: [
        ControlSection(
          title: 'Hints',
          children: [
            ActionWrap(
              children: [
                OutlinedButton(
                  onPressed: () {
                    _triggers.setHint('Empty', hasMore: true);
                    _log.info('setHint(Empty, hasMore: true)');
                  },
                  child: const Text('Hint "Empty" has children'),
                ),
                OutlinedButton(
                  onPressed: () {
                    for (final id in _triggers.hintedIds.toList()) {
                      _triggers.clearHint(id);
                    }
                    _log.info('clearHint for every hinted id');
                  },
                  child: const Text('Clear hints'),
                ),
              ],
            ),
          ],
        ),
        ServerPanel(server: _server),
        DartListenableBuilder(
          sources: [_triggers],
          builder: (context) => ControlSection(
            title: 'Trigger state',
            children: [
              StateTable(
                rows: {
                  'hintedIds': _triggers.hintedIds.join(', '),
                  'ids': _triggers.ids.join(', '),
                  'loadableIds': _triggers.loadableIds.join(', '),
                  'isAnyLoading': _triggers.isAnyLoading,
                  'isAllExhausted': _triggers.isAllExhausted,
                  for (final f in _folders) 'hasHint($f)': _triggers.hasHint(f),
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
