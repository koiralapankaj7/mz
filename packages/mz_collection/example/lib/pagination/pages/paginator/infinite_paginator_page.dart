import 'dart:async';
import 'package:flutter/gestures.dart';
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
import 'package:mz_collection_example/pagination/shell/dart_listenable_builder.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// Scroll-driven pagination at both edges.
final infinitePaginatorPage = GalleryPage(
  id: 'infinite-paginator',
  area: Areas.paginator,
  title: 'Infinite paginator (both edges)',
  summary:
      'Paginator.infinite() / InfinitePaginator driven by scroll position: '
      'near the bottom it loads newer tickets (trailing, appended), near the '
      'top older ones (leading, prepended). hasPrev tracks the leading edge.',
  tryThis: const [
    'Scroll down to load newer pages, scroll up to load older ones.',
    'Watch "direction" switch between leading and trailing.',
    'Exhaust the top first, then enable "Gate trailing with isEnabled()": '
        'hasMoreFor tracks each edge, so the bottom keeps loading.',
    'Turn on failures and scroll: errors are kept per edge.',
  ],
  keywords: const [
    'InfinitePaginator',
    'Paginator.infinite',
    'hasPrev',
    'hasMoreFor',
    'direction',
    'PaginationEdge.leading',
    'PaginationEdge.trailing',
    'prepend',
  ],
  builder: (_) => const InfinitePaginatorDemo(),
);

/// Infinite paginator demo.
class InfinitePaginatorDemo extends StatefulWidget {
  /// Creates the demo.
  const InfinitePaginatorDemo({super.key});

  @override
  State<InfinitePaginatorDemo> createState() => _InfinitePaginatorDemoState();
}

class _InfinitePaginatorDemoState extends State<InfinitePaginatorDemo> {
  /// Row height: 56 at the default text size, growing with larger text.
  double get _extent => MediaQuery.textScalerOf(context).scale(56);
  double get _threshold => 3 * _extent;
  final _log = EventLog();
  final _server = FakeTicketServer(ServerSettings(totalItems: 60));
  final _store = PageStore<Ticket>();
  late final _paginator = GalleryInfinitePaginator<Ticket>(
    store: _store,
    log: _log,
  )..onApplied = _countOlder;
  late final _fetcher = PageFetcher<Ticket>(
    paginator: _paginator,
    load: _server.load,
    log: _log,
  );
  final _scroll = ScrollController();
  var _libraryGate = false;
  var _limit = 10;

  /// How many of the store's first items came from leading (older) pages.
  ///
  /// They sit in a sliver above the scroll view's center that grows
  /// upwards, so prepending never moves the rows on screen and never
  /// interrupts a drag or fling.
  var _olderCount = 0;
  final _centerKey = UniqueKey();

  void _countOlder(PaginationRequest request, PageResponse<Ticket> response) {
    if (request.edge == PaginationEdge.leading) {
      _olderCount += response.items.length;
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load(PaginationEdge.trailing));
  }

  /// Scrolls back to the oldest loaded ticket once the list is laid out.
  void _showTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.minScrollExtent);
    });
  }

  bool _canLoad(PaginationEdge edge) {
    if (_paginator.isLoading) return false;
    if (_paginator.hasError(key: edge)) return false;
    if (edge == PaginationEdge.leading) return _paginator.hasPrev;
    if (_libraryGate) {
      final request = _paginator.nextRequest(edge, limit: _limit);
      return request != null && _paginator.isEnabled(request);
    }
    return _paginator.nextRequest(edge) != null;
  }

  /// Button entry point: one request at a time, like the scroll trigger.
  void _loadFromButton(PaginationEdge edge) {
    if (_paginator.isLoading) {
      _log.warn('Load ${edge.id} ignored: a page is already loading');
      return;
    }
    if (edge == PaginationEdge.leading && !_paginator.hasPrev) {
      _log.warn('Load leading ignored: hasPrev is false');
      return;
    }
    unawaited(_load(edge));
  }

  Future<void> _load(PaginationEdge edge) async {
    final request = _paginator.nextRequest(edge, limit: _limit);
    if (request == null) return;
    _paginator.direction = edge;
    await _afterFetch(edge, () => _fetcher.fetch(request));
  }

  /// Runs [fetch], then reports an ended leading edge and fills the viewport.
  Future<void> _afterFetch(
    PaginationEdge edge,
    Future<void> Function() fetch,
  ) async {
    await fetch();
    if (!mounted) return;
    // hasPrev only turns false when a leading page reports the end; a failed
    // leading page leaves it (and the edge) open.
    if (edge == PaginationEdge.leading && !_paginator.hasPrev) {
      _log.info(
        'leading edge ended; hasMoreFor(trailing) is still '
        '${_paginator.hasMoreFor(PaginationEdge.trailing)}',
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _fillViewport());
  }

  void _fillViewport() {
    if (!mounted || !_scroll.hasClients) return;
    if (_scroll.position.maxScrollExtent == 0 &&
        _canLoad(PaginationEdge.trailing)) {
      _log.info('Viewport not filled yet → loading the next trailing page');
      unawaited(_load(PaginationEdge.trailing));
    }
  }

  /// Loads the edge the user scrolls towards: newer tickets while moving
  /// down near the bottom, older ones while moving up near (or past) the top.
  bool _onScroll(ScrollNotification notification) {
    final delta = switch (notification) {
      ScrollUpdateNotification(:final scrollDelta?) => scrollDelta,
      OverscrollNotification(:final overscroll) => overscroll,
      _ => 0.0,
    };
    _loadToward(delta, notification.metrics);
    return false;
  }

  /// A mouse wheel turned at an end of the list scrolls nothing, so no
  /// scroll notification reports it; it still asks for that edge.
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_scroll.hasClients) return;
    _loadToward(event.scrollDelta.dy, _scroll.position);
  }

  void _loadToward(double delta, ScrollMetrics metrics) {
    if (delta > 0 &&
        metrics.extentAfter < _threshold &&
        _canLoad(PaginationEdge.trailing)) {
      unawaited(_load(PaginationEdge.trailing));
    } else if (delta < 0 &&
        metrics.extentBefore < _threshold &&
        _canLoad(PaginationEdge.leading)) {
      unawaited(_load(PaginationEdge.leading));
    }
  }

  void _retry(PaginationEdge edge) {
    final retry = _paginator.error(key: edge)?.onRetry;
    if (retry == null) {
      _log.info('No error recorded for ${edge.id}');
      return;
    }
    if (_paginator.isLoading) {
      // One request at a time, like the scroll trigger.
      _log.warn('Retry ${edge.id} ignored: a page is already loading');
      return;
    }
    _paginator.direction = edge;
    unawaited(_afterFetch(edge, () async => retry()));
  }

  @override
  void dispose() {
    _scroll.dispose();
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
      demo: DartListenableBuilder(
        sources: [_store, _paginator],
        builder: (context) {
          final items = _store.items.toList();
          final older = _olderCount.clamp(0, items.length);
          // The banners sit outside the scroll view: inside it, a banner
          // holding keyboard focus scrolled away (and was dropped with its
          // focus) as the page it loaded was inserted next to it.
          return Column(
            crossAxisAlignment: .stretch,
            children: [
              SizedBox(
                height: _extent,
                child: _EdgeBanner(
                  key: const ValueKey('banner-leading'),
                  edge: PaginationEdge.leading,
                  error: _paginator.error(key: PaginationEdge.leading),
                  onRetry: () => _retry(PaginationEdge.leading),
                  label: _paginator.hasPrev
                      ? 'Older tickets load when you reach the top'
                      : 'Beginning of history (hasPrev false)',
                  loading:
                      _paginator.isLoading &&
                      _paginator.direction == PaginationEdge.leading,
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: Listener(
                  onPointerSignal: _onPointerSignal,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScroll,
                    child: CustomScrollView(
                      controller: _scroll,
                      center: _centerKey,
                      slivers: [
                        // Older tickets, growing upwards from the center:
                        // index 0 is the newest of them.
                        SliverFixedExtentList(
                          itemExtent: _extent,
                          delegate: SliverChildBuilderDelegate(
                            (context, index) =>
                                TicketTile(ticket: items[older - 1 - index]),
                            childCount: older,
                          ),
                        ),
                        SliverFixedExtentList(
                          key: _centerKey,
                          itemExtent: _extent,
                          delegate: SliverChildBuilderDelegate(
                            (context, index) =>
                                TicketTile(ticket: items[older + index]),
                            childCount: items.length - older,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              SizedBox(
                height: _extent,
                child: _EdgeBanner(
                  key: const ValueKey('banner-trailing'),
                  edge: PaginationEdge.trailing,
                  error: _paginator.error(key: PaginationEdge.trailing),
                  onRetry: () => _retry(PaginationEdge.trailing),
                  label: _paginator.nextRequest(PaginationEdge.trailing) == null
                      ? 'Newest ticket reached'
                      : 'Newer tickets load near the bottom',
                  loading:
                      _paginator.isLoading &&
                      _paginator.direction == PaginationEdge.trailing,
                ),
              ),
            ],
          );
        },
      ),
      controls: [
        ControlSection(
          title: 'Edges',
          children: [
            ActionWrap(
              children: [
                OutlinedButton(
                  onPressed: () => _loadFromButton(PaginationEdge.leading),
                  child: const Text('Load older'),
                ),
                OutlinedButton(
                  onPressed: () => _loadFromButton(PaginationEdge.trailing),
                  child: const Text('Load newer'),
                ),
                OutlinedButton(
                  onPressed: () => _retry(PaginationEdge.leading),
                  child: const Text('Retry leading'),
                ),
                OutlinedButton(
                  onPressed: () => _retry(PaginationEdge.trailing),
                  child: const Text('Retry trailing'),
                ),
                OutlinedButton(
                  onPressed: () {
                    _olderCount = 0;
                    _paginator.reset();
                    _showTop();
                    _log.info('reset(): hasPrev and both edges restart');
                    unawaited(_load(PaginationEdge.trailing));
                  },
                  child: const Text('reset()'),
                ),
              ],
            ),
            LabeledSwitch(
              label: 'Gate trailing with isEnabled() (library)',
              value: _libraryGate,
              onChanged: (v) => setState(() => _libraryGate = v),
            ),
            LabeledSlider(
              label: 'limit',
              value: _limit.toDouble(),
              min: 2,
              max: 20,
              divisions: 18,
              onChanged: (v) => setState(() => _limit = v.round()),
            ),
          ],
        ),
        ServerPanel(server: _server),
        PaginatorStatePanel(paginator: _paginator, store: _store),
      ],
    );
  }
}

/// Bar above or below the list: a spinner, the edge's error with a retry
/// button, or what loads next.
class _EdgeBanner extends StatelessWidget {
  const _EdgeBanner({
    required this.edge,
    required this.label,
    required this.loading,
    required this.error,
    required this.onRetry,
    super.key,
  });

  final PaginationEdge edge;
  final String label;
  final bool loading;
  final PageError? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) =>
      FocusKeeper(child: _content(Theme.of(context)));

  Widget _content(ThemeData theme) {
    if (loading) {
      return Center(
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            semanticsLabel: edge == PaginationEdge.leading
                ? 'Loading older tickets'
                : 'Loading newer tickets',
          ),
        ),
      );
    }
    if (error case final error?) {
      return Padding(
        key: ValueKey('edge-error-${edge.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Icon(Icons.error_outline, size: 18, color: theme.colorScheme.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${error.error}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Retry'),
              onPressed: onRetry,
            ),
          ],
        ),
      );
    }
    return Center(child: Text(label, style: theme.textTheme.bodySmall));
  }
}
