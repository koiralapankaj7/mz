import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/data/fake_server.dart';
import 'package:mz_collection_example/pagination/data/ticket.dart';
import 'package:mz_collection_example/pagination/pages/areas.dart';
import 'package:mz_collection_example/pagination/pages/common/server_panel.dart';
import 'package:mz_collection_example/pagination/pages/common/ticket_list.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/dart_listenable_builder.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// Custom application, keying and offsets.
final applicationPage = GalleryPage(
  id: 'offsets-application',
  area: Areas.paginator,
  title: 'applyResponse, keyFor & offsets',
  summary:
      'A Paginator subclass that overrides the protected applyResponse (show '
      'one numbered page instead of accumulating) and keyFor (one generation '
      'lane for every edge). Compare the offset getters with real progress '
      'and try quiet completion (isDirty: false).',
  tryThis: const [
    'Use first / previous / next / last: only one page is visible at a time.',
    'Compare currentOffset with isFirstOffset / isLastOffset: the store '
        'count stays 0, the offset flags follow the loaded page.',
    'Press "Next (quiet)": the page is applied with isDirty: false and '
        'the UI only updates after notifyListeners().',
    'Click next twice quickly: keyFor puts both in one lane, the first '
        'answer is dropped.',
  ],
  keywords: const [
    'applyResponse',
    'keyFor',
    'currentOffset',
    'maxOffset',
    'isFirstOffset',
    'isLastOffset',
    'isDirty',
    'notifyListeners',
    'totalCount',
  ],
  builder: (_) => const ApplicationDemo(),
);

/// Shows exactly one page: the subclass owns its storage.
class NumberedPagePaginator extends ManualPaginator<Ticket> {
  /// Creates the paginator.
  NumberedPagePaginator({required this.log});

  /// Live log.
  final EventLog log;

  /// Tickets of the visible page.
  List<Ticket> visible = const [];

  /// Zero-based visible page.
  int page = 0;

  /// Total items reported by the server.
  int? total;

  /// Responses applied so far; a stale one never reaches [applyResponse].
  int appliedCount = 0;

  @override
  Object? keyFor(PaginationRequest request) => 'numbered-pages';

  /// The generation/error key every request maps to.
  Object? get laneKey => keyFor(const BasicPaginationRequest());

  @override
  void applyResponse(
    PaginationRequest request,
    PageResponse<Ticket> response, {
    bool isDirty = true,
  }) {
    // Replace instead of accumulating; do not call super (it would also
    // append to the default store).
    appliedCount++;
    visible = response.items;
    page = request.extra!['page']! as int;
    total = response.totalCount;
    log.success(
      'applyResponse: page ${page + 1} replaced (${visible.length} items), '
      'isDirty $isDirty',
    );
  }
}

/// Application demo.
class ApplicationDemo extends StatefulWidget {
  /// Creates the demo.
  const ApplicationDemo({super.key});

  @override
  State<ApplicationDemo> createState() => _ApplicationDemoState();
}

class _ApplicationDemoState extends State<ApplicationDemo> {
  static const _pageSize = 8;
  final _log = EventLog();
  final _server = FakeTicketServer(ServerSettings(totalItems: 43));
  late final _paginator = NumberedPagePaginator(log: _log);

  int get _lastPage =>
      ((_paginator.total ?? _server.settings.totalItems) - 1) ~/ _pageSize;

  bool get _isFirstPage => _paginator.page <= 0;

  bool get _isLastPage => _paginator.page >= _lastPage;

  @override
  void initState() {
    super.initState();
    unawaited(_go(0));
  }

  Future<void> _go(int page, {bool quiet = false}) async {
    final target = page.clamp(0, _lastPage < 0 ? 0 : _lastPage);
    final request = BasicPaginationRequest(
      token: OffsetToken(target * _pageSize),
      limit: _pageSize,
      extra: {'page': target},
    );
    final generation = _paginator.onStart(request);
    _log.info('onStart(page ${target + 1}) → generation $generation');
    try {
      final response = await _server.load(request);
      final applied = _paginator.appliedCount;
      _paginator.onComplete(
        request,
        response,
        generation: generation,
        isDirty: !quiet,
      );
      if (_paginator.appliedCount == applied) {
        _log.warn('page ${target + 1} dropped (stale generation)');
      } else if (quiet) {
        _log.warn('Applied quietly: listeners not notified yet');
      }
      if (mounted && _paginator.page > _lastPage) {
        _log.warn(
          'The server now has ${_lastPage + 1} pages: '
          'going to page ${_lastPage + 1}',
        );
        await _go(_lastPage);
      }
    } on Object catch (error, stack) {
      final failure = PageError(
        request: request,
        asyncError: AsyncError(error, stack),
        onRetry: () => _go(target),
      );
      _paginator.onError(failure, generation: generation);
      if (identical(_paginator.error(key: _paginator.laneKey), failure)) {
        _log.error('page ${target + 1} failed: $error');
      } else {
        _log.warn('page ${target + 1} dropped (stale generation): $error');
      }
    }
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

  @override
  Widget build(BuildContext context) {
    return DemoLayout(
      log: _log,
      demo: DartListenableBuilder(
        sources: [_paginator],
        builder: (context) => Column(
          crossAxisAlignment: .stretch,
          children: [
            LoadingBar(loading: _paginator.isLoading, label: 'Loading page'),
            Expanded(
              child: ListView(
                children: [
                  for (final ticket in _paginator.visible)
                    TicketTile(ticket: ticket),
                ],
              ),
            ),
            // Kept in the tree, so Retry's keyboard focus survives the
            // reload and returns to it when the page fails again.
            FocusKeeper(
              child: switch (_paginator.error(key: _paginator.laneKey)) {
                final error? => _PageErrorRow(error: error),
                null => const SizedBox.shrink(),
              },
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(8),
              // Keeps focus in the pager when a bound disables its button.
              child: FocusKeeper(
                child: Row(
                  mainAxisAlignment: .center,
                  children: [
                    IconButton(
                      tooltip: 'First page',
                      icon: const Icon(Icons.first_page),
                      onPressed: _isFirstPage ? null : () => _go(0),
                    ),
                    IconButton(
                      tooltip: 'Previous page',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: _isFirstPage
                          ? null
                          : () => _go(_paginator.page - 1),
                    ),
                    Flexible(
                      child: Text(
                        'Page ${_paginator.page + 1} of ${_lastPage + 1}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next page',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: _isLastPage
                          ? null
                          : () => _go(_paginator.page + 1),
                    ),
                    IconButton(
                      tooltip: 'Last page',
                      icon: const Icon(Icons.last_page),
                      onPressed: _isLastPage ? null : () => _go(_lastPage),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      controls: [
        DartListenableBuilder(
          sources: [_paginator],
          builder: (context) => ControlSection(
            title: 'Quiet completion',
            children: [
              FocusKeeper(
                child: ActionWrap(
                  children: [
                    OutlinedButton(
                      onPressed: _isLastPage
                          ? null
                          : () => _go(_paginator.page + 1, quiet: true),
                      child: const Text('Next (quiet)'),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        _paginator.notifyListeners();
                        _log.info('notifyListeners()');
                      },
                      child: const Text('notifyListeners()'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        ServerPanel(server: _server),
        DartListenableBuilder(
          sources: [_paginator],
          builder: (context) => ControlSection(
            title: 'Offsets: library getters vs real page',
            children: [
              StateTable(
                rows: {
                  'real page': '${_paginator.page + 1} / ${_lastPage + 1}',
                  'currentOffset': _paginator.currentOffset,
                  'maxOffset': _paginator.maxOffset,
                  'isFirstOffset': _paginator.isFirstOffset,
                  'isLastOffset': _paginator.isLastOffset,
                  'hasMore': _paginator.hasMore,
                  'keyFor(any request)': _paginator.laneKey,
                },
              ),
              const Text(
                'currentOffset counts the default store, which this '
                'subclass bypasses. isFirstOffset / isLastOffset follow the '
                'end of the loaded range (request OffsetToken + items), so '
                'they move with every page, including the last one.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The failed page's error with a retry button.
class _PageErrorRow extends StatelessWidget {
  const _PageErrorRow({required this.error});

  final PageError error;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return Padding(
      key: const ValueKey('page-error'),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${error.error}', style: TextStyle(color: color)),
          ),
          TextButton.icon(
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Retry'),
            onPressed: error.onRetry,
          ),
        ],
      ),
    );
  }
}
