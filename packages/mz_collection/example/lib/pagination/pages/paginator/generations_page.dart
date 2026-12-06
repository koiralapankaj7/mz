import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/data/fake_server.dart';
import 'package:mz_collection_example/pagination/data/paginator_probe.dart';
import 'package:mz_collection_example/pagination/data/ticket.dart';
import 'package:mz_collection_example/pagination/pages/areas.dart';
import 'package:mz_collection_example/pagination/pages/common/paginator_state_panel.dart';
import 'package:mz_collection_example/pagination/pages/common/ticket_list.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// Stale-result fencing with generations.
final generationsPage = GalleryPage(
  id: 'generations',
  area: Areas.paginator,
  title: 'Generations, cancel & stale results',
  summary:
      'onStart returns a generation; completions and errors that carry an '
      'out-of-date generation are dropped. cancel(key:), cancel() and reset() '
      'retire in-flight generations; transport futures still finish.',
  tryThis: const [
    'Start a slow request, then a fast one: the slow result arrives last '
        'and is dropped as stale.',
    'Start a slow request and press cancel(key: trailing) before it lands.',
    'Start slow requests on both edges and press cancel() (all keys).',
    'Complete without a generation: the result is always applied.',
  ],
  keywords: const [
    'onStart',
    'generation',
    'isStale',
    'bumpGeneration',
    'cancel',
    'reset',
    'onComplete',
    'stale',
  ],
  builder: (_) => const GenerationsDemo(),
);

/// A request launched by the demo and its fate.
class _Flight {
  _Flight(this.number, this.request, this.generation, this.latency);

  final int number;
  final PaginationRequest request;
  final int? generation;
  final Duration latency;
  String outcome = 'in flight';
}

/// Generations demo.
class GenerationsDemo extends StatefulWidget {
  /// Creates the demo.
  const GenerationsDemo({super.key});

  @override
  State<GenerationsDemo> createState() => _GenerationsDemoState();
}

class _GenerationsDemoState extends State<GenerationsDemo> {
  final _log = EventLog();
  final _server = FakeTicketServer(ServerSettings(totalItems: 200));
  final _store = PageStore<Ticket>();
  late final _paginator =
      GalleryManualPaginator<Ticket>(store: _store, log: _log)
        // Applied even when empty; a stale response never gets here.
        ..onApplied = (request, response) {
          _applied.add(request);
          _loaded.update(
            request.edge,
            (count) => count + response.items.length,
            ifAbsent: () => response.items.length,
          );
        };
  final _applied = Set<PaginationRequest>.identity();

  /// Items applied per edge: each edge continues from its own offset (older
  /// tickets are prepended, so the store's item count mixes both edges).
  final _loaded = <PaginationEdge, int>{};
  final _flights = <_Flight>[];

  Future<void> _launch(
    PaginationEdge edge,
    Duration latency, {
    bool withGeneration = true,
  }) async {
    final request = BasicPaginationRequest(
      edge: edge,
      token: OffsetToken(_loaded[edge] ?? 0),
      limit: 3,
    );
    final generation = _paginator.onStart(request);
    final flight = _Flight(
      _flights.length + 1,
      request,
      withGeneration ? generation : null,
      latency,
    );
    setState(() => _flights.insert(0, flight));
    _log.info(
      '#${flight.number} onStart(${edge.id}) → generation $generation '
      '(${latency.inMilliseconds} ms)',
    );
    try {
      final response = await _server.load(request, latency: latency);
      _paginator.onComplete(request, response, generation: flight.generation);
      flight.outcome = _applied.remove(request) ? 'applied' : 'dropped';
    } on Object catch (error, stack) {
      _paginator.onError(
        PageError(request: request, asyncError: AsyncError(error, stack)),
        generation: flight.generation,
      );
      flight.outcome = 'failed';
    }
    _log.add(
      '#${flight.number} finished: ${flight.outcome}',
      flight.outcome == 'applied' ? LogKind.success : LogKind.warning,
    );
    if (mounted) setState(() {});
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
    const slow = Duration(seconds: 3);
    const fast = Duration(milliseconds: 400);
    return DemoLayout(
      log: _log,
      demo: Column(
        crossAxisAlignment: .stretch,
        children: [
          Expanded(
            child: TicketList(store: _store, paginator: _paginator),
          ),
          const Divider(height: 1),
          SizedBox(
            height: 160,
            child: _flights.isEmpty
                ? const Center(child: Text('No requests launched yet'))
                : ListView(
                    children: [
                      for (final f in _flights)
                        ListTile(
                          dense: true,
                          title: Text(
                            '#${f.number} ${f.request.edge.id} · generation '
                            '${f.generation ?? 'none'} · '
                            '${f.latency.inMilliseconds} ms',
                          ),
                          trailing: Text(f.outcome),
                        ),
                    ],
                  ),
          ),
        ],
      ),
      controls: [
        ControlSection(
          title: 'Launch',
          children: [
            ActionWrap(
              children: [
                FilledButton(
                  onPressed: () => _launch(PaginationEdge.trailing, slow),
                  child: const Text('Slow trailing (3 s)'),
                ),
                FilledButton(
                  onPressed: () => _launch(PaginationEdge.trailing, fast),
                  child: const Text('Fast trailing'),
                ),
                OutlinedButton(
                  onPressed: () => _launch(PaginationEdge.leading, slow),
                  child: const Text('Slow leading (3 s)'),
                ),
                OutlinedButton(
                  onPressed: () => _launch(
                    PaginationEdge.trailing,
                    fast,
                    withGeneration: false,
                  ),
                  child: const Text('Complete without generation'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'Retire',
          children: [
            ActionWrap(
              children: [
                OutlinedButton(
                  onPressed: () {
                    _paginator.cancel(key: PaginationEdge.trailing);
                    _log.warn('cancel(key: trailing)');
                  },
                  child: const Text('cancel(key: trailing)'),
                ),
                OutlinedButton(
                  onPressed: () {
                    _paginator.cancel();
                    _log.warn('cancel() – every key');
                  },
                  child: const Text('cancel()'),
                ),
                OutlinedButton(
                  onPressed: () {
                    _paginator.reset();
                    _loaded.clear();
                    _log.warn('reset() – store cleared, all retired');
                  },
                  child: const Text('reset()'),
                ),
              ],
            ),
            const Text(
              'Retiring never cancels the transport: the server request '
              'still finishes (see "in flight"), its result is just ignored. '
              'Note isLoading is one flag for every edge.',
            ),
          ],
        ),
        PaginatorStatePanel(paginator: _paginator, store: _store),
      ],
    );
  }
}
