import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/data/fake_server.dart';
import 'package:mz_collection_example/pagination/data/page_fetcher.dart';
import 'package:mz_collection_example/pagination/data/paginator_probe.dart';
import 'package:mz_collection_example/pagination/data/ticket.dart';
import 'package:mz_collection_example/pagination/pages/areas.dart';
import 'package:mz_collection_example/pagination/pages/common/paginator_state_panel.dart';
import 'package:mz_collection_example/pagination/pages/common/server_panel.dart';
import 'package:mz_collection_example/pagination/pages/common/ticket_list.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// End-to-end walkthrough page.
final ticketFeedPage = GalleryPage(
  id: 'ticket-feed',
  area: Areas.start,
  title: 'Ticket feed (end to end)',
  summary:
      'A manual paginator, a caller-owned PageStore and the fake server wired '
      'with the canonical onStart → load → onComplete / onError lifecycle.',
  tryThis: const [
    'Load pages until "End of data"; watch generations in the log.',
    'Switch on "Fail the next request", load, then press Retry.',
    'Raise latency to 3 s and press Reset while a page is loading.',
    'Turn on "Return empty pages" and Reset to see the empty state.',
  ],
  keywords: const [
    'Paginator.manual',
    'onStart',
    'onComplete',
    'onError',
    'PageError',
    'PageRetryCallback',
    'reset',
  ],
  builder: (_) => const TicketFeedDemo(),
);

/// The end-to-end demo.
class TicketFeedDemo extends StatefulWidget {
  /// Creates the demo.
  const TicketFeedDemo({super.key});

  @override
  State<TicketFeedDemo> createState() => _TicketFeedDemoState();
}

class _TicketFeedDemoState extends State<TicketFeedDemo> {
  final _log = EventLog();
  final _server = FakeTicketServer(ServerSettings());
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
  var _pageSize = 10;

  @override
  void initState() {
    super.initState();
    _loadMore();
  }

  void _loadMore() {
    final request = _paginator.nextRequest(
      PaginationEdge.trailing,
      limit: _pageSize,
    );
    if (request == null) {
      if (_store.isEmpty) {
        // An empty answer ended the feed; loading the first page restarts it.
        _reset();
        return;
      }
      _log.warn('Trailing edge already ended (EndToken)');
      return;
    }
    unawaited(_fetcher.fetch(request));
  }

  void _reset() {
    _log.info('reset(): store cleared, generations retired');
    _paginator.reset();
    _loadMore();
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
                OutlinedButton(onPressed: _reset, child: const Text('Reset')),
              ],
            ),
            LabeledSlider(
              label: 'Page size (limit)',
              value: _pageSize.toDouble(),
              min: 1,
              max: 30,
              divisions: 29,
              onChanged: (v) => setState(() => _pageSize = v.round()),
            ),
          ],
        ),
        ServerPanel(server: _server),
        PaginatorStatePanel(paginator: _paginator, store: _store),
      ],
    );
  }
}
