import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/data/ticket.dart';
import 'package:mz_collection_example/pagination/pages/areas.dart';
import 'package:mz_collection_example/pagination/pages/common/ticket_list.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// PageStore on its own.
final pageStorePage = GalleryPage(
  id: 'page-store',
  area: Areas.storage,
  title: 'PageStore',
  summary:
      'The listenable store of direct items: addResponse appends or '
      'prepends, isDirty: false suppresses the notification, items is a live '
      'read-only view, and a disposed store reads as empty and ignores writes.',
  tryThis: const [
    'Append and prepend pages; the list and the notification count update.',
    'Append with isDirty: false – nothing redraws until notifyListeners().',
    'Take a snapshot (toList) and a live view, then append: only the live '
        'view grows.',
    'Dispose the store, then append: the write is ignored.',
  ],
  keywords: const [
    'PageStore',
    'addResponse',
    'prepend',
    'isDirty',
    'clear',
    'items',
    'itemCount',
    'isEmpty',
    'isNotEmpty',
    'dispose',
  ],
  builder: (_) => const PageStoreDemo(),
);

/// PageStore demo.
class PageStoreDemo extends StatefulWidget {
  /// Creates the demo.
  const PageStoreDemo({super.key});

  @override
  State<PageStoreDemo> createState() => _PageStoreDemoState();
}

class _PageStoreDemoState extends State<PageStoreDemo> {
  final _log = EventLog();
  late PageStore<Ticket> _store;
  var _notifications = 0;
  var _next = 0;
  var _older = 0;
  Iterable<Ticket>? _liveView;
  List<Ticket>? _snapshot;

  @override
  void initState() {
    super.initState();
    _createStore();
  }

  void _createStore() {
    _store = PageStore<Ticket>()..addListener(_onChange);
    _notifications = 0;
    _next = 0;
    _older = 0;
    _liveView = null;
    _snapshot = null;
  }

  void _onChange() {
    _notifications++;
    _log.success(
      'store notified (#$_notifications), ${_store.itemCount} items',
    );
    if (mounted) setState(() {});
  }

  PageResponse<Ticket> _page({required bool older}) {
    final items = older
        ? [for (var i = _older + 3; i > _older; i--) Ticket.generate(-i)]
        : [for (var i = _next; i < _next + 3; i++) Ticket.generate(i)];
    if (older) {
      _older += 3;
    } else {
      _next += 3;
    }
    return PageResponse(items: items, nextToken: OffsetToken(_next));
  }

  void _add({bool prepend = false, bool isDirty = true}) {
    _store.addResponse(
      _page(older: prepend),
      prepend: prepend,
      isDirty: isDirty,
      key: 'reserved', // reserved for future per-key storage; no effect
    );
    _log.info(
      'addResponse(prepend: $prepend, isDirty: $isDirty) → '
      '${_store.itemCount} items',
    );
  }

  @override
  void dispose() {
    _store.dispose();
    _log.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = _store.items.toList();
    return DemoLayout(
      log: _log,
      demo: ListView(
        children: [
          for (final ticket in items) TicketTile(ticket: ticket),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('Store is empty')),
            ),
        ],
      ),
      controls: [
        ControlSection(
          title: 'Writes',
          children: [
            ActionWrap(
              children: [
                FilledButton(onPressed: _add, child: const Text('Append page')),
                FilledButton.tonal(
                  onPressed: () => _add(prepend: true),
                  child: const Text('Prepend page'),
                ),
                OutlinedButton(
                  onPressed: () => _add(isDirty: false),
                  child: const Text('Append quietly'),
                ),
                OutlinedButton(
                  onPressed: () {
                    _store.notifyListeners();
                    _log.info('notifyListeners()');
                  },
                  child: const Text('notifyListeners()'),
                ),
                OutlinedButton(
                  onPressed: () => _store.clear(),
                  child: const Text('clear()'),
                ),
                OutlinedButton(
                  onPressed: () {
                    _store.clear(isDirty: false);
                    _log.info('clear(isDirty: false)');
                    setState(() {});
                  },
                  child: const Text('clear(isDirty: false)'),
                ),
                OutlinedButton(
                  onPressed: () =>
                      _store.addResponse(const PageResponse<Ticket>.empty()),
                  child: const Text('Add PageResponse.empty()'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'Views',
          children: [
            ActionWrap(
              children: [
                OutlinedButton(
                  onPressed: () => setState(() {
                    _liveView = _store.items;
                    _snapshot = _store.items.toList();
                    _log.info('Captured live view + toList snapshot');
                  }),
                  child: const Text('Capture views'),
                ),
              ],
            ),
            StateTable(
              rows: {
                'live view length': _liveView?.length,
                'snapshot length': _snapshot?.length,
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Lifecycle',
          children: [
            ActionWrap(
              children: [
                OutlinedButton(
                  onPressed: _store.isDisposed
                      ? null
                      : () {
                          _store.dispose();
                          _log.warn('dispose(): items released');
                          setState(() {});
                        },
                  child: const Text('dispose()'),
                ),
                OutlinedButton(
                  onPressed: () => setState(() {
                    _store.dispose();
                    _createStore();
                    _log.info('New PageStore');
                  }),
                  child: const Text('New store'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'State',
          children: [
            StateTable(
              rows: {
                'itemCount': _store.itemCount,
                'isEmpty': _store.isEmpty,
                'isNotEmpty': _store.isNotEmpty,
                'isDisposed': _store.isDisposed,
                'hasListeners': _store.hasListeners,
                'notifications': _notifications,
                'first / last id': items.isEmpty
                    ? '-'
                    : '${items.first.id} / ${items.last.id}',
              },
            ),
          ],
        ),
      ],
    );
  }
}
