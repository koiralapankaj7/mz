import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/data/fake_server.dart';
import 'package:mz_collection_example/pagination/data/page_fetcher.dart';
import 'package:mz_collection_example/pagination/data/ticket.dart';
import 'package:mz_collection_example/pagination/pages/areas.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// Reset, dispose and ownership.
final lifecyclePage = GalleryPage(
  id: 'reset-dispose',
  area: Areas.paginator,
  title: 'Reset, dispose & ownership',
  summary:
      'A paginator disposes only the store and trigger state it created. '
      'Injected (caller-owned) ones survive; reset clears owned trigger '
      'state but keeps injected contexts unless triggerIds selects them.',
  tryThis: const [
    'Create with an owned store, load, dispose: currentOffset drops to 0 '
        'and onStart returns null.',
    'Create with injected store + triggers, load, dispose: the injected '
        'store still has its items and the triggers are still registered.',
    'Press reset() vs reset(triggerIds: [group-a]) with injected triggers.',
    'Press reset(isDirty: false): state resets without a notification.',
  ],
  keywords: const [
    'reset',
    'triggerIds',
    'dispose',
    'isDisposed',
    'Paginator',
    'store',
    'triggers',
    'ownership',
    'isDirty',
  ],
  builder: (_) => const LifecycleDemo(),
);

/// Lifecycle demo.
class LifecycleDemo extends StatefulWidget {
  /// Creates the demo.
  const LifecycleDemo({super.key});

  @override
  State<LifecycleDemo> createState() => _LifecycleDemoState();
}

class _LifecycleDemoState extends State<LifecycleDemo> {
  final _log = EventLog();
  final _server = FakeTicketServer(ServerSettings(latencyMs: 200));
  final _sharedStore = PageStore<Ticket>();
  final _sharedTriggers = PaginationState(ids: ['group-a', 'group-b']);
  var _injectStore = false;
  var _injectTriggers = false;
  Paginator<Ticket>? _paginator;
  var _notifications = 0;

  void _create() {
    _paginator?.dispose();
    final paginator = Paginator<Ticket>.manual(
      store: _injectStore ? _sharedStore : null,
      triggers: _injectTriggers ? _sharedTriggers : null,
    )..addListener(_onNotify);
    paginator.triggers
      ..startLoading('group-a')
      ..complete('group-a', nextToken: const OffsetToken(5));
    setState(() => _paginator = paginator);
    _log.info(
      'Created: store ${_injectStore ? 'injected' : 'owned'}, triggers '
      '${_injectTriggers ? 'injected' : 'owned'}',
    );
  }

  /// Each id with its status and next token, so resets are visible.
  String _describe(PaginationState triggers) {
    if (triggers.isDisposed) return 'disposed';
    return [
      for (final id in triggers.ids)
        '$id: ${triggers.getState(id)!.status.name} ${triggers.getToken(id)}',
    ].join(', ');
  }

  void _onNotify() => setState(() => _notifications++);

  Future<void> _load() async {
    final paginator = _paginator;
    if (paginator == null) return;
    await PageFetcher<Ticket>(
      paginator: paginator,
      load: _server.load,
      log: _log,
    ).fetch(
      BasicPaginationRequest(
        token: OffsetToken(paginator.currentOffset),
        limit: 5,
      ),
    );
    if (mounted) setState(() {});
  }

  void _dispose() {
    _paginator?.dispose();
    _log.warn(
      'dispose(): shared store keeps ${_sharedStore.itemCount} items '
      '(disposed: ${_sharedStore.isDisposed}); shared triggers registered: '
      '${_sharedTriggers.ids.toList()}',
    );
    setState(() {});
  }

  @override
  void dispose() {
    _paginator?.dispose();
    _sharedStore.dispose();
    _sharedTriggers.dispose();
    _server
      ..dispose()
      ..settings.dispose();
    _log.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = _paginator;
    return DemoLayout(
      log: _log,
      demo: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Paginator', style: Theme.of(context).textTheme.titleMedium),
          StateTable(
            rows: {
              'created': p != null,
              'isDisposed': p?.isDisposed,
              'currentOffset': p?.currentOffset,
              'hasMore': p?.hasMore,
              'isLoading': p?.isLoading,
              'triggers': p == null ? null : _describe(p.triggers),
              'notifications': _notifications,
            },
          ),
          const Divider(),
          Text(
            'Caller-owned objects',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          StateTable(
            rows: {
              'shared store items': _sharedStore.itemCount,
              'shared store disposed': _sharedStore.isDisposed,
              'shared triggers': _describe(_sharedTriggers),
              'shared triggers disposed': _sharedTriggers.isDisposed,
            },
          ),
        ],
      ),
      controls: [
        ControlSection(
          title: 'Create',
          children: [
            LabeledSwitch(
              label: 'Inject store (caller-owned)',
              value: _injectStore,
              onChanged: (v) => setState(() => _injectStore = v),
            ),
            LabeledSwitch(
              label: 'Inject triggers (caller-owned)',
              value: _injectTriggers,
              onChanged: (v) => setState(() => _injectTriggers = v),
            ),
            ActionWrap(
              children: [
                FilledButton(
                  onPressed: _create,
                  child: const Text('Create paginator'),
                ),
                OutlinedButton(
                  onPressed: p == null ? null : _load,
                  child: const Text('Load 5'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'Reset',
          children: [
            ActionWrap(
              children: [
                OutlinedButton(
                  onPressed: p == null
                      ? null
                      : () {
                          p.reset();
                          _log.info('reset()');
                          setState(() {});
                        },
                  child: const Text('reset()'),
                ),
                OutlinedButton(
                  onPressed: p == null
                      ? null
                      : () {
                          p.reset(triggerIds: ['group-a']);
                          _log.info('reset(triggerIds: [group-a])');
                          setState(() {});
                        },
                  child: const Text('reset(triggerIds: [group-a])'),
                ),
                OutlinedButton(
                  onPressed: p == null
                      ? null
                      : () {
                          final before = _notifications;
                          p.reset(isDirty: false, debugKey: 'quiet');
                          _log.info(
                            'reset(isDirty: false): '
                            '${_notifications - before} notifications',
                          );
                          setState(() {});
                        },
                  child: const Text('reset(isDirty: false)'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'Dispose',
          children: [
            ActionWrap(
              children: [
                OutlinedButton(
                  onPressed: p == null || p.isDisposed ? null : _dispose,
                  child: const Text('dispose()'),
                ),
                OutlinedButton(
                  onPressed: p == null || !p.isDisposed
                      ? null
                      : () => _log.info(
                          'onStart after dispose → '
                          '${p.onStart(const BasicPaginationRequest())}',
                        ),
                  child: const Text('onStart() probe'),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
