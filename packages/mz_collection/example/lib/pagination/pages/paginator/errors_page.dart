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

/// Error routing and retry.
final errorsPage = GalleryPage(
  id: 'errors-retry',
  area: Areas.paginator,
  title: 'Errors & retry',
  summary:
      'Failures become PageError values (request, AsyncError, retry callback) '
      'stored per edge. Retry calls the PageRetryCallback; invalidate clears '
      'the error without touching items; caller-handled failures use '
      'invalidateGeneration.',
  tryThis: const [
    'Load (the first request fails), inspect the PageError, press Retry.',
    'Use "copyWith retry" to wrap the retry callback with logging.',
    'Press invalidate(request): the error is cleared and listeners are '
        'notified, so the panel updates at once.',
    'Turn on manual error handling: failures are handled by the page, not '
        'stored; invalidateGeneration clears only the load of the failed '
        'request.',
    'Compare error(key: trailing) with error() (null key: the latest '
        'error of any edge).',
  ],
  keywords: const [
    'PageError',
    'PageError.copyWith',
    'PageRetryCallback',
    'onError',
    'error',
    'hasError',
    'invalidate',
    'invalidateGeneration',
    'isEnabled',
    'AsyncError',
    'debugKey',
  ],
  builder: (_) => const ErrorsDemo(),
);

/// Errors demo.
class ErrorsDemo extends StatefulWidget {
  /// Creates the demo.
  const ErrorsDemo({super.key});

  @override
  State<ErrorsDemo> createState() => _ErrorsDemoState();
}

class _ErrorsDemoState extends State<ErrorsDemo> {
  final _log = EventLog();
  final _server = FakeTicketServer(ServerSettings(totalItems: 30))
    ..settings.failNext = true;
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
  var _rebuilds = 0;
  var _handleErrorsManually = false;

  PaginationRequest get _next =>
      _paginator.nextRequest(PaginationEdge.trailing, limit: 6) ??
      const BasicPaginationRequest(token: EndToken());

  Future<void> _load() async {
    final request = _paginator.nextRequest(PaginationEdge.trailing, limit: 6);
    if (request == null) {
      _log.warn('Trailing edge ended (EndToken): nothing to load');
      return;
    }
    if (!_handleErrorsManually) return _fetcher.fetch(request);
    // Caller-handled failure path: the caller catches failures itself and
    // never calls onError; the paginator only sees start/complete.
    final generation = _paginator.onStart(request);
    try {
      final response = await _server.load(request);
      _paginator.onComplete(request, response, generation: generation);
    } on Object catch (error) {
      _log.error('manual error: handled by the page → $error');
      // invalidate() would clear the edge's loading flag whichever request
      // set it; invalidateGeneration clears it only while this request is
      // still the latest.
      if (generation != null &&
          _paginator.invalidateGeneration(request, generation)) {
        _log.info('invalidateGeneration(request, $generation): cleared');
      } else {
        _log.warn('failed request was superseded: loading flag kept');
      }
      if (mounted) setState(() {});
    }
  }

  void _wrapRetry() {
    final error = _paginator.error(key: PaginationEdge.trailing);
    if (error == null) {
      _log.warn('No trailing error to wrap');
      return;
    }
    var attempt = 0;
    final wrapped = error.copyWith(
      debugKey: 'wrapped',
      onRetry: () async {
        attempt++;
        _log.info('wrapped retry attempt $attempt (debugKey wrapped)');
        await error.onRetry?.call();
      },
    );
    // Re-route the copy; same request, same AsyncError, new callback.
    _paginator.onError(wrapped);
    _log.info(
      'copyWith: same request ${identical(wrapped.request, error.request)}, '
      'same asyncError ${identical(wrapped.asyncError, error.asyncError)}',
    );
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
      demo: TicketList(store: _store, paginator: _paginator, onLoadMore: _load),
      controls: [
        ControlSection(
          title: 'Actions',
          children: [
            ActionWrap(
              children: [
                FilledButton(onPressed: _load, child: const Text('Load')),
                OutlinedButton(
                  onPressed: () => _server.settings.failNext = true,
                  child: const Text('Fail next'),
                ),
                OutlinedButton(
                  onPressed: () => _paginator
                      .error(key: PaginationEdge.trailing)
                      ?.onRetry
                      ?.call(),
                  child: const Text('Retry (onRetry)'),
                ),
                OutlinedButton(
                  onPressed: _wrapRetry,
                  child: const Text('copyWith retry'),
                ),
                OutlinedButton(
                  onPressed: () {
                    _paginator.invalidate(_next);
                    _log.info('invalidate(request): error cleared');
                  },
                  child: const Text('invalidate(request)'),
                ),
                OutlinedButton(
                  onPressed: () => setState(() => _rebuilds++),
                  child: const Text('Rebuild'),
                ),
              ],
            ),
            LabeledSwitch(
              label: 'Caller handles failures (skip onError)',
              value: _handleErrorsManually,
              onChanged: (v) => setState(() => _handleErrorsManually = v),
            ),
          ],
        ),
        ServerPanel(server: _server),
        DartListenableBuilder(
          key: ValueKey(_rebuilds),
          sources: [_paginator],
          builder: (context) {
            final error = _paginator.error(key: PaginationEdge.trailing);
            return ControlSection(
              title: 'Recorded error',
              children: [
                StateTable(
                  rows: {
                    'hasError(key: trailing)': _paginator.hasError(
                      key: PaginationEdge.trailing,
                    ),
                    'hasError() null key': _paginator.hasError(),
                    'isEnabled(next)': _paginator.isEnabled(_next),
                    'error.error': error?.error,
                    'error.request': error == null
                        ? null
                        : describeRequest(error.request),
                    'error.debugKey': error?.debugKey,
                    'error.onRetry set': error?.onRetry != null,
                    'error.stackTrace': error == null
                        ? null
                        : '${error.stackTrace}'.split('\n').first,
                  },
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}
