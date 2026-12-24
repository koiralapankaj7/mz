import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/data/fake_server.dart';
import 'package:mz_collection_example/pagination/data/page_fetcher.dart';
import 'package:mz_collection_example/pagination/data/ticket.dart';
import 'package:mz_collection_example/pagination/pages/areas.dart';
import 'package:mz_collection_example/pagination/pages/common/paginator_state_panel.dart';
import 'package:mz_collection_example/pagination/pages/common/server_panel.dart';
import 'package:mz_collection_example/pagination/pages/common/ticket_list.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/dart_listenable_builder.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// Manual ("Load more") pagination.
final manualPaginatorPage = GalleryPage(
  id: 'manual-paginator',
  area: Areas.paginator,
  title: 'Manual paginator',
  summary:
      'Paginator.manual() / ManualPaginator: pages load only when you ask. '
      "The next offset is the paginator's currentOffset (accumulated store "
      'count) and isEnabled(request) gates the button.',
  tryThis: const [
    'Press "Load more" until the button disappears (hasMore false).',
    'Watch isEnabled: it is false while loading, after an error and at '
        'the end. "Force request" ignores the gate.',
    'Note hasMore is false before the first response and again after '
        'reset.',
    'Compare the factory (Paginator.manual) with the constructor.',
  ],
  keywords: const [
    'ManualPaginator',
    'Paginator.manual',
    'isEnabled',
    'hasMore',
    'isLoading',
    'currentOffset',
    'OffsetToken',
  ],
  builder: (_) => const ManualPaginatorDemo(),
);

/// Manual paginator demo.
class ManualPaginatorDemo extends StatefulWidget {
  /// Creates the demo.
  const ManualPaginatorDemo({super.key});

  @override
  State<ManualPaginatorDemo> createState() => _ManualPaginatorDemoState();
}

class _ManualPaginatorDemoState extends State<ManualPaginatorDemo> {
  final _log = EventLog();
  final _server = FakeTicketServer(ServerSettings(totalItems: 23));
  final _store = PageStore<Ticket>();
  late Paginator<Ticket> _paginator;
  late PageFetcher<Ticket> _fetcher;
  var _useFactory = true;
  var _limit = 5;

  @override
  void initState() {
    super.initState();
    _create();
  }

  void _create() {
    _paginator = _useFactory
        ? Paginator<Ticket>.manual(store: _store)
        : ManualPaginator<Ticket>(store: _store);
    _fetcher = PageFetcher(
      paginator: _paginator,
      load: _server.load,
      log: _log,
    );
    _log.info(
      _useFactory
          ? 'Paginator<Ticket>.manual(store: store) → '
                '${paginatorTypeName(_paginator)}'
          : 'ManualPaginator<Ticket>(store: store)',
    );
  }

  /// The next request continues at the accumulated item count.
  PaginationRequest get _request => BasicPaginationRequest(
    token: OffsetToken(_paginator.currentOffset),
    limit: _limit,
  );

  void _loadMore({bool force = false}) {
    final request = _request;
    final enabled = _paginator.isEnabled(request);
    _log.info('isEnabled(${describeRequest(request)}) → $enabled');
    if (!enabled && !force && _paginator.currentOffset > 0) {
      _log.warn('Gate closed: not requesting');
      return;
    }
    unawaited(_fetcher.fetch(request));
  }

  void _recreate({required bool factory}) {
    _paginator.dispose();
    _store.clear();
    setState(() {
      _useFactory = factory;
      _create();
    });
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
    return DemoLayout(
      log: _log,
      demo: TicketList(
        key: ObjectKey(_paginator),
        store: _store,
        paginator: _paginator,
        onLoadMore: _loadMore,
      ),
      controls: [
        ControlSection(
          title: 'Actions',
          children: [
            ActionWrap(
              children: [
                FilledButton(
                  onPressed: _loadMore,
                  child: const Text('Load more'),
                ),
                OutlinedButton(
                  onPressed: () => _loadMore(force: true),
                  child: const Text('Force request'),
                ),
                OutlinedButton(
                  onPressed: () {
                    _paginator.reset();
                    _log.info('reset() → hasMore ${_paginator.hasMore}');
                  },
                  child: const Text('reset()'),
                ),
              ],
            ),
            LabeledSlider(
              label: 'limit',
              value: _limit.toDouble(),
              min: 1,
              max: 20,
              divisions: 19,
              onChanged: (v) => setState(() => _limit = v.round()),
            ),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Paginator.manual')),
                ButtonSegment(value: false, label: Text('ManualPaginator')),
              ],
              selected: {_useFactory},
              onSelectionChanged: (value) => _recreate(factory: value.single),
            ),
          ],
        ),
        DartListenableBuilder(
          sources: [_paginator, _store],
          builder: (context) => ControlSection(
            title: 'Next request',
            children: [
              StateTable(
                rows: {
                  'request': describeRequest(_request),
                  'isEnabled(request)': _paginator.isEnabled(_request),
                },
              ),
            ],
          ),
        ),
        ServerPanel(server: _server),
        PaginatorStatePanel(
          key: ObjectKey(_paginator),
          paginator: _paginator,
          store: _store,
        ),
      ],
    );
  }
}
