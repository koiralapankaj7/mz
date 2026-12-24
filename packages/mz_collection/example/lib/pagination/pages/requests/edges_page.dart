import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/data/fake_server.dart';
import 'package:mz_collection_example/pagination/data/page_fetcher.dart';
import 'package:mz_collection_example/pagination/data/ticket.dart';
import 'package:mz_collection_example/pagination/pages/areas.dart';
import 'package:mz_collection_example/pagination/pages/common/server_panel.dart';
import 'package:mz_collection_example/pagination/pages/common/ticket_list.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/dart_listenable_builder.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// Built-in and custom pagination edges.
final edgesPage = GalleryPage(
  id: 'edges',
  area: Areas.requests,
  title: 'Pagination edges',
  summary:
      'An edge is just an id: leading/trailing (top/bottom, left/right are '
      'separate ids) plus none for scoped loads. Custom edges get their own '
      'error and generation buckets because keyFor defaults to the edge.',
  tryThis: const [
    'Load "blocked by" and "blocks": two custom edges fill two columns.',
    'Fail one edge: only that edge shows an error; retry it.',
    'Compare the built-in edges: top and leading are different ids.',
  ],
  keywords: const [
    'PaginationEdge',
    'PaginationEdge.leading',
    'PaginationEdge.trailing',
    'PaginationEdge.top',
    'PaginationEdge.bottom',
    'PaginationEdge.left',
    'PaginationEdge.right',
    'PaginationEdge.none',
    'custom edge',
  ],
  builder: (_) => const EdgesDemo(),
);

/// Custom edge: tickets this one is blocked by.
const blockedByEdge = PaginationEdge('blocked-by');

/// Custom edge: tickets this one blocks.
const blocksEdge = PaginationEdge('blocks');

/// Routes each custom edge into its own caller-owned list.
class DependencyPaginator extends ManualPaginator<Ticket> {
  /// Items per edge.
  final columns = <PaginationEdge, List<Ticket>>{
    blockedByEdge: [],
    blocksEdge: [],
  };

  /// Next token per edge.
  final tokens = <PaginationEdge, PageToken>{};

  @override
  void applyResponse(
    PaginationRequest request,
    PageResponse<Ticket> response, {
    bool isDirty = true,
  }) {
    columns[request.edge]!.addAll(response.items);
    tokens[request.edge] = response.nextToken ?? PageToken.end;
  }

  @override
  void reset({
    bool isDirty = true,
    String? debugKey,
    Iterable<String>? triggerIds,
    Iterable<PaginationEdge> reopen = const [],
  }) {
    for (final list in columns.values) {
      list.clear();
    }
    tokens.clear();
    super.reset(
      isDirty: isDirty,
      debugKey: debugKey,
      triggerIds: triggerIds,
      reopen: reopen,
    );
  }
}

/// Edges demo.
class EdgesDemo extends StatefulWidget {
  /// Creates the demo.
  const EdgesDemo({super.key});

  @override
  State<EdgesDemo> createState() => _EdgesDemoState();
}

class _EdgesDemoState extends State<EdgesDemo> {
  final _log = EventLog();
  final _server = FakeTicketServer(ServerSettings(totalItems: 12));
  final _paginator = DependencyPaginator();
  late final _fetcher = PageFetcher<Ticket>(
    paginator: _paginator,
    load: _server.load,
    log: _log,
  );

  @override
  void initState() {
    super.initState();
    // Rebuild the control panel too (errors per edge).
    _paginator.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _load(PaginationEdge edge) {
    final token = _paginator.tokens[edge] ?? PageToken.empty;
    if (token.isEnd) {
      _log.warn('${edge.id} exhausted');
      return;
    }
    unawaited(
      _fetcher.fetch(
        BasicPaginationRequest(edge: edge, token: token, limit: 4),
      ),
    );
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

  Widget _column(String title, PaginationEdge edge) {
    final error = _paginator.error(key: edge);
    final ended = _paginator.tokens[edge]?.isEnd ?? false;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            '$title  (edge "${edge.id}")',
            style: theme.textTheme.titleSmall,
          ),
        ),
        Expanded(
          child: ListView(
            children: [
              for (final t in _paginator.columns[edge]!) TicketTile(ticket: t),
            ],
          ),
        ),
        // One single-line button for every state: on the web, a focused
        // button that is swapped for another or grows a line is moved in the
        // semantics DOM, which drops keyboard focus.
        FocusKeeper(
          child: TextButton.icon(
            icon: Icon(switch ((error, ended)) {
              (_?, _) => Icons.refresh,
              (_, true) => Icons.done,
              _ => Icons.expand_more,
            }, color: error != null ? theme.colorScheme.error : null),
            label: Text(
              switch ((error, ended)) {
                (final error?, _) => 'Retry: ${error.error}',
                (_, true) => 'End',
                _ => 'Load more',
              },
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onPressed: switch ((error, ended)) {
              (final error?, _) => () => error.onRetry?.call(),
              (_, true) => null,
              _ => () => _load(edge),
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    const builtIns = [
      PaginationEdge.leading,
      PaginationEdge.trailing,
      PaginationEdge.top,
      PaginationEdge.bottom,
      PaginationEdge.left,
      PaginationEdge.right,
      PaginationEdge.none,
    ];
    return DemoLayout(
      log: _log,
      demo: DartListenableBuilder(
        sources: [_paginator],
        builder: (context) => Column(
          children: [
            LoadingBar(loading: _paginator.isLoading, label: 'Loading'),
            Expanded(
              child: Row(
                crossAxisAlignment: .stretch,
                children: [
                  Expanded(child: _column('Blocked by', blockedByEdge)),
                  const VerticalDivider(width: 1),
                  Expanded(child: _column('Blocks', blocksEdge)),
                ],
              ),
            ),
          ],
        ),
      ),
      controls: [
        ControlSection(
          title: 'Custom edges',
          children: [
            ActionWrap(
              children: [
                FilledButton(
                  onPressed: () => _load(blockedByEdge),
                  child: const Text('Load blocked-by'),
                ),
                FilledButton(
                  onPressed: () => _load(blocksEdge),
                  child: const Text('Load blocks'),
                ),
                OutlinedButton(
                  onPressed: _paginator.reset,
                  child: const Text('reset()'),
                ),
              ],
            ),
            StateTable(
              rows: {
                'PaginationEdge(blocksEdge.id) == blocksEdge':
                    PaginationEdge(blocksEdge.id) == blocksEdge,
                'hasError(blocked-by)': _paginator.hasError(key: blockedByEdge),
                'hasError(blocks)': _paginator.hasError(key: blocksEdge),
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Built-in edges',
          children: [
            StateTable(
              rows: {
                for (final edge in builtIns) '$edge': 'id "${edge.id}"',
                'top == leading': PaginationEdge.top == PaginationEdge.leading,
              },
            ),
          ],
        ),
        ServerPanel(server: _server),
      ],
    );
  }
}
