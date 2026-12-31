import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/data/fake_server.dart';
import 'package:mz_collection_example/pagination/data/page_fetcher.dart';
import 'package:mz_collection_example/pagination/data/paginator_probe.dart';
import 'package:mz_collection_example/pagination/data/ticket.dart';
import 'package:mz_collection_example/pagination/pages/areas.dart';
import 'package:mz_collection_example/pagination/pages/common/server_panel.dart';
import 'package:mz_collection_example/pagination/pages/common/ticket_list.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/dart_listenable_builder.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// Page tokens.
final tokensPage = GalleryPage(
  id: 'tokens',
  area: Areas.requests,
  title: 'Page tokens',
  summary:
      'EmptyToken starts, OffsetToken and CursorToken continue, EndToken (or '
      'null) ends; extend PageToken for your own scheme. Inspect any token '
      'and load the feed in offset or cursor mode.',
  tryThis: const [
    'Pick each token kind in the inspector and compare isEmpty / isEnd / '
        'hasMore.',
    'Set an OffsetToken total and try hasMoreItems(count).',
    'Turn on "Answer with cursor tokens", reset and load: tokens become '
        'opaque base64 cursors.',
    'Inspect the custom GridToken (a PageToken subclass).',
  ],
  keywords: const [
    'PageToken',
    'EmptyToken',
    'OffsetToken',
    'CursorToken',
    'EndToken',
    'PageToken.offset',
    'PageToken.cursor',
    'PageToken.empty',
    'PageToken.end',
    'hasMoreItems',
    'isEnd',
    'custom token',
  ],
  builder: (_) => const TokensDemo(),
);

/// A caller-defined token: a cell in a grid.
@immutable
class GridToken extends PageToken {
  /// Creates the token.
  const GridToken(this.row, this.column);

  /// Row.
  final int row;

  /// Column.
  final int column;

  @override
  bool operator ==(Object other) =>
      other is GridToken && other.row == row && other.column == column;

  @override
  int get hashCode => Object.hash(row, column);

  @override
  String toString() => 'GridToken($row, $column)';
}

enum _Kind { empty, offset, cursor, end, grid }

/// The class name of [token], spelled out because release builds minify
/// `runtimeType`.
String tokenTypeName(PageToken token) => switch (token) {
  EmptyToken() => 'EmptyToken',
  OffsetToken() => 'OffsetToken',
  CursorToken() => 'CursorToken',
  EndToken() => 'EndToken',
  GridToken() => 'GridToken',
  _ => 'PageToken',
};

/// Tokens demo.
class TokensDemo extends StatefulWidget {
  /// Creates the demo.
  const TokensDemo({super.key});

  @override
  State<TokensDemo> createState() => _TokensDemoState();
}

class _TokensDemoState extends State<TokensDemo> {
  final _log = EventLog();
  final _server = FakeTicketServer(ServerSettings(totalItems: 25));
  final _store = PageStore<Ticket>();
  late final _paginator = GalleryManualPaginator<Ticket>(
    store: _store,
    log: _log,
  );
  late final _fetcher = PageFetcher<Ticket>(
    paginator: _paginator,
    load: _server.load,
    log: _log,
  );
  _Kind _kind = _Kind.offset;
  var _offset = 20.0;
  var _total = 50.0;
  var _count = 10.0;

  PageToken get _token => switch (_kind) {
    _Kind.empty => PageToken.empty,
    _Kind.offset => PageToken.offset(_offset.round(), total: _total.round()),
    _Kind.cursor => const PageToken.cursor('eyJpZCI6MTIzfQ=='),
    _Kind.end => PageToken.end,
    _Kind.grid => const GridToken(2, 3),
  };

  void _load() {
    final request = _paginator.nextRequest(PaginationEdge.trailing, limit: 5);
    if (request == null) {
      _log.warn('EndToken reached – nothing to request');
      return;
    }
    _log.info(
      'next token is ${tokenTypeName(request.token)}: ${request.token}',
    );
    unawaited(_fetcher.fetch(request));
  }

  @override
  void dispose() {
    _paginator.dispose();
    _store.dispose();
    _server
      ..dispose()
      ..settings.dispose();
    _log.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final token = _token;
    return DemoLayout(
      log: _log,
      demo: TicketList(store: _store, paginator: _paginator, onLoadMore: _load),
      controls: [
        ControlSection(
          title: 'Token inspector',
          children: [
            Wrap(
              spacing: 6,
              children: [
                for (final kind in _Kind.values)
                  ChoiceChip(
                    label: Text(kind.name),
                    selected: _kind == kind,
                    onSelected: (_) => setState(() => _kind = kind),
                  ),
              ],
            ),
            if (_kind == _Kind.offset) ...[
              LabeledSlider(
                label: 'offset',
                value: _offset,
                min: 0,
                max: 100,
                onChanged: (v) => setState(() => _offset = v),
              ),
              LabeledSlider(
                label: 'total',
                value: _total,
                min: 0,
                max: 100,
                onChanged: (v) => setState(() => _total = v),
              ),
              LabeledSlider(
                label: 'hasMoreItems(currentCount)',
                value: _count,
                min: 0,
                max: 100,
                onChanged: (v) => setState(() => _count = v),
              ),
            ],
            StateTable(
              rows: {
                'toString()': token,
                'type': tokenTypeName(token),
                'isEmpty': token.isEmpty,
                'isEnd': token.isEnd,
                'hasMore': token.hasMore,
                if (token is OffsetToken) ...{
                  'offset / total': '${token.offset} / ${token.total}',
                  'hasMoreItems(${_count.round()})': token.hasMoreItems(
                    _count.round(),
                  ),
                },
                if (token is CursorToken) 'cursor': token.cursor,
                'equals a fresh copy': token == _token,
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Feed',
          children: [
            ActionWrap(
              children: [
                FilledButton(onPressed: _load, child: const Text('Load')),
                OutlinedButton(
                  onPressed: () {
                    _paginator.reset();
                    _log.info('reset(): next request starts at EmptyToken');
                  },
                  child: const Text('reset()'),
                ),
              ],
            ),
            DartListenableBuilder(
              sources: [_paginator],
              builder: (context) => StateTable(
                rows: {
                  'next token': _paginator.nextTokens[PaginationEdge.trailing],
                  if (_paginator.nextTokens[PaginationEdge.trailing]
                      case final CursorToken cursor)
                    'decoded cursor':
                        'offset ${FakeTicketServer.offsetOfCursor(cursor)}',
                },
              ),
            ),
          ],
        ),
        ServerPanel(server: _server, showCursors: true),
      ],
    );
  }
}
