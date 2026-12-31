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
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// Requests and responses.
final requestsPage = GalleryPage(
  id: 'requests-responses',
  area: Areas.requests,
  title: 'Requests & responses',
  summary:
      'PaginationRequest is an interface: BasicPaginationRequest covers edge, '
      'token, limit and opaque extra; implement it to carry typed criteria. '
      'A PageLoader turns a request into a PageResponse.',
  tryThis: const [
    'Load with BasicPaginationRequest, then switch to the typed '
        'TicketQuery and filter by priority (the paginator resets).',
    'Inspect the last PageResponse: hasMore, isEmpty, totalCount and '
        'childHints.',
    'Turn on "Return empty pages": the response is PageResponse.empty().',
    'Change the limit to see the requested page size echoed by the server.',
  ],
  keywords: const [
    'PaginationRequest',
    'BasicPaginationRequest',
    'PageResponse',
    'PageResponse.empty',
    'PageLoader',
    'extra',
    'limit',
    'totalCount',
    'childHints',
    'hasChildHints',
  ],
  builder: (_) => const RequestsDemo(),
);

/// A typed request: the paginator only reads the interface members.
class TicketQuery implements PaginationRequest {
  /// Creates the query.
  const TicketQuery({
    required this.priority,
    this.token = PageToken.empty,
    this.limit = 5,
  });

  /// Criteria the server filters by.
  final TicketPriority? priority;

  @override
  final PageToken token;

  @override
  final int limit;

  @override
  PaginationEdge get edge => PaginationEdge.trailing;

  @override
  Map<String, dynamic>? get extra => {'priority': priority?.name};

  /// The follow-up query with [next].
  TicketQuery next(PageToken next) =>
      TicketQuery(priority: priority, token: next, limit: limit);
}

/// Requests demo.
class RequestsDemo extends StatefulWidget {
  /// Creates the demo.
  const RequestsDemo({super.key});

  @override
  State<RequestsDemo> createState() => _RequestsDemoState();
}

class _RequestsDemoState extends State<RequestsDemo> {
  final _log = EventLog();
  final _server = FakeTicketServer(ServerSettings(totalItems: 40));
  final _store = PageStore<Ticket>();
  late final _paginator =
      GalleryManualPaginator<Ticket>(store: _store, log: _log)
        // Only applied responses: a dropped one never reaches the panel.
        ..onApplied = (_, response) {
          if (mounted) setState(() => _last = response);
        };
  var _typed = false;
  TicketPriority? _priority;
  var _limit = 5;
  PageResponse<Ticket>? _last;

  /// The loader: a [PageLoader] that understands both request types.
  Future<PageResponse<Ticket>> _loader(PaginationRequest request) =>
      _server.load(
        request,
        where: switch (request) {
          TicketQuery(:final priority?) => (t) => t.priority == priority,
          _ => null,
        },
      );

  late final PageLoader<Ticket> _pageLoader = _loader;

  late final _fetcher = PageFetcher<Ticket>(
    paginator: _paginator,
    // Any function with this shape is a PageLoader<Ticket>.
    load: _pageLoader,
    log: _log,
  );

  void _load() {
    final token =
        _paginator.nextTokens[PaginationEdge.trailing] ?? PageToken.empty;
    if (token.isEnd) {
      _log.warn('End reached');
      return;
    }
    final request = _typed
        ? TicketQuery(priority: _priority, token: token, limit: _limit)
        : BasicPaginationRequest(
            token: token,
            limit: _limit,
            extra: const {'source': 'gallery'},
          );
    final type = request is TicketQuery
        ? 'TicketQuery'
        : 'BasicPaginationRequest';
    _log.info('$type: edge ${request.edge.id}, extra ${request.extra}');
    unawaited(_fetcher.fetch(request));
  }

  void _restart() {
    _paginator.reset();
    _last = null;
    _load();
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
    final last = _last;
    const defaults = BasicPaginationRequest();
    return DemoLayout(
      log: _log,
      demo: TicketList(store: _store, paginator: _paginator, onLoadMore: _load),
      controls: [
        ControlSection(
          title: 'Request',
          children: [
            LabeledSwitch(
              label: 'Use typed TicketQuery',
              value: _typed,
              onChanged: (v) {
                setState(() => _typed = v);
                _restart();
              },
            ),
            if (_typed)
              Wrap(
                spacing: 6,
                children: [
                  for (final p in [null, ...TicketPriority.values])
                    ChoiceChip(
                      label: Text(p?.name ?? 'any'),
                      selected: _priority == p,
                      onSelected: (_) {
                        setState(() => _priority = p);
                        _restart();
                      },
                    ),
                ],
              ),
            LabeledSlider(
              label: 'limit',
              value: _limit.toDouble(),
              min: 1,
              max: 15,
              divisions: 14,
              onChanged: (v) => setState(() => _limit = v.round()),
            ),
            ActionWrap(
              children: [
                FilledButton(onPressed: _load, child: const Text('Load')),
                OutlinedButton(
                  onPressed: _restart,
                  child: const Text('Reset & load'),
                ),
              ],
            ),
            StateTable(
              rows: {
                'BasicPaginationRequest() defaults':
                    '${defaults.edge.id}, ${defaults.token}, '
                    'limit ${defaults.limit}, extra ${defaults.extra}',
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Last PageResponse',
          children: [
            StateTable(
              rows: {
                'toString()': last,
                'items': last?.items.length,
                'nextToken': last?.nextToken,
                'totalCount': last?.totalCount,
                'hasMore': last?.hasMore,
                'isEmpty': last?.isEmpty,
                'hasChildHints': last?.hasChildHints,
                'childHints (id: hasChildren)': last?.childHints?.entries
                    .take(4)
                    .map((e) => '${e.key}:${e.value}')
                    .join(' '),
                'PageResponse.empty()': const PageResponse<Ticket>.empty(),
              },
            ),
          ],
        ),
        ServerPanel(server: _server),
      ],
    );
  }
}
