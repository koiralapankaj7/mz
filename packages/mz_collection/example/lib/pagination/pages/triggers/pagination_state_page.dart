import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/pages/areas.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// PaginationState console.
final paginationStatePage = GalleryPage(
  id: 'pagination-state',
  area: Areas.triggers,
  title: 'PaginationState console',
  summary:
      'Opaque string ids, each with an EdgeState (token, LoadingStatus, '
      'error, retryCount). Drive every transition by hand and watch the '
      'per-id table and the aggregate queries.',
  tryThis: const [
    'Select an id and press startLoading, then complete (more) or '
        'complete (end).',
    'Press fail twice: retryCount grows; startLoading clears the error.',
    'startLoading on an unknown id auto-registers it; on a loading or '
        'exhausted id it returns false.',
    'Use addEdge/addEdges for PaginationEdge ids, then resetAll / close().',
  ],
  keywords: const [
    'PaginationState',
    'EdgeState',
    'LoadingStatus',
    'register',
    'registerAll',
    'unregister',
    'startLoading',
    'complete',
    'fail',
    'reset',
    'resetAll',
    'canLoad',
    'isAnyLoading',
    'isAllExhausted',
    'loadableIds',
    'getToken',
    'getState',
    'getError',
    'addEdge',
    'addEdges',
    'removeEdge',
    'hasEdge',
    'addChangeListener',
    'removeChangeListener',
    'notifyChanged',
    'close',
    'copyWith',
  ],
  builder: (_) => const PaginationStateDemo(),
);

/// Console demo.
class PaginationStateDemo extends StatefulWidget {
  /// Creates the demo.
  const PaginationStateDemo({super.key});

  @override
  State<PaginationStateDemo> createState() => _PaginationStateDemoState();
}

class _PaginationStateDemoState extends State<PaginationStateDemo> {
  final _log = EventLog();
  late PaginationState _state;
  final _idField = TextEditingController(text: 'folder_1');
  var _changes = 0;
  var _listening = true;

  @override
  void initState() {
    super.initState();
    _create();
  }

  void _create() {
    _state = PaginationState(ids: ['trailing', 'folder_1'])
      ..addChangeListener(_onChange);
    _listening = true;
    _log.info("PaginationState(ids: ['trailing', 'folder_1'])");
  }

  void _onChange() {
    _changes++;
    if (mounted) setState(() {});
  }

  String get _id => _idField.text.trim();

  /// The page after [id]'s current token: ten items further along.
  PageToken _nextPage(String id) {
    final offset = switch (_state.getToken(id)) {
      OffsetToken(:final offset) => offset,
      _ => 0,
    };
    return PageToken.offset(offset + 10);
  }

  void _run(String label, Object? Function() action) {
    final result = action();
    _log.add(
      result == null ? label : '$label → $result',
      result == false ? LogKind.warning : LogKind.info,
    );
    setState(() {});
  }

  @override
  void dispose() {
    _state.close();
    _idField.dispose();
    _log.dispose();
    super.dispose();
  }

  Widget _table() {
    final theme = Theme.of(context);
    final ids = _state.ids.toList();
    if (ids.isEmpty) return const Center(child: Text('No registered ids'));
    return ListView(
      children: [
        for (final id in ids)
          Builder(
            builder: (context) {
              final s = _state.getState(id)!;
              final color = switch (s.status) {
                LoadingStatus.idle => theme.colorScheme.primary,
                LoadingStatus.loading => theme.colorScheme.tertiary,
                LoadingStatus.error => theme.colorScheme.error,
                LoadingStatus.exhausted => theme.colorScheme.outline,
              };
              return ListTile(
                dense: true,
                selected: id == _id,
                onTap: () => setState(() => _idField.text = id),
                leading: Icon(Icons.circle, size: 14, color: color),
                title: Text('$id · ${s.status.name}'),
                subtitle: Text(
                  'token ${s.token} · retryCount ${s.retryCount}'
                  '${s.error == null ? '' : ' · error ${s.error}'}\n'
                  'canLoad ${s.canLoad} · isLoading ${s.isLoading} · '
                  'hasError ${s.hasError} · isExhausted ${s.isExhausted}',
                ),
                isThreeLine: true,
              );
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = _id;
    return DemoLayout(
      log: _log,
      demo: _table(),
      controls: [
        ControlSection(
          title: 'Target id',
          children: [
            TextField(
              controller: _idField,
              decoration: const InputDecoration(
                labelText: 'id',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
        ControlSection(
          title: 'Transitions',
          children: [
            ActionWrap(
              children: [
                OutlinedButton(
                  onPressed: () => _run('register($id)', () {
                    _state.register(id);
                    return null;
                  }),
                  child: const Text('register'),
                ),
                OutlinedButton(
                  onPressed: () => _run('register($id, initialToken)', () {
                    _state.register(id, initialToken: const OffsetToken(10));
                    return null;
                  }),
                  child: const Text('register @10'),
                ),
                FilledButton(
                  onPressed: () =>
                      _run('startLoading($id)', () => _state.startLoading(id)),
                  child: const Text('startLoading'),
                ),
                FilledButton.tonal(
                  onPressed: () => _run('complete($id, more)', () {
                    _state.complete(id, nextToken: _nextPage(id));
                    return null;
                  }),
                  child: const Text('complete (more)'),
                ),
                FilledButton.tonal(
                  onPressed: () => _run('complete($id, end)', () {
                    _state.complete(id);
                    return null;
                  }),
                  child: const Text('complete (end)'),
                ),
                OutlinedButton(
                  onPressed: () => _run('fail($id)', () {
                    _state.fail(id, StateError('timeout'));
                    return null;
                  }),
                  child: const Text('fail'),
                ),
                OutlinedButton(
                  onPressed: () => _run('reset($id)', () {
                    _state.reset(id);
                    return null;
                  }),
                  child: const Text('reset'),
                ),
                OutlinedButton(
                  onPressed: () => _run('unregister($id)', () {
                    _state.unregister(id);
                    return null;
                  }),
                  child: const Text('unregister'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'Bulk & edges',
          children: [
            ActionWrap(
              children: [
                OutlinedButton(
                  onPressed: () => _run('registerAll([a, b, c])', () {
                    _state.registerAll(['a', 'b', 'c']);
                    return null;
                  }),
                  child: const Text('registerAll'),
                ),
                OutlinedButton(
                  onPressed: () => _run('addEdges([leading, trailing])', () {
                    _state.addEdges([
                      PaginationEdge.leading,
                      PaginationEdge.trailing,
                    ]);
                    return null;
                  }),
                  child: const Text('addEdges'),
                ),
                OutlinedButton(
                  onPressed: () => _run('addEdge(top, @5)', () {
                    _state.addEdge(
                      PaginationEdge.top,
                      initialToken: const OffsetToken(5),
                    );
                    return null;
                  }),
                  child: const Text('addEdge(top)'),
                ),
                OutlinedButton(
                  onPressed: () => _run('removeEdge(top)', () {
                    _state.removeEdge(PaginationEdge.top);
                    return null;
                  }),
                  child: const Text('removeEdge(top)'),
                ),
                OutlinedButton(
                  onPressed: () => _run('resetAll()', () {
                    _state.resetAll();
                    return null;
                  }),
                  child: const Text('resetAll'),
                ),
                OutlinedButton(
                  onPressed: () => _run('notifyChanged()', () {
                    _state.notifyChanged();
                    return null;
                  }),
                  child: const Text('notifyChanged'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'Listener & lifecycle',
          children: [
            LabeledSwitch(
              label: 'addChangeListener',
              value: _listening,
              onChanged: (v) {
                v
                    ? _state.addChangeListener(_onChange)
                    : _state.removeChangeListener(_onChange);
                _log.info(v ? 'addChangeListener' : 'removeChangeListener');
                setState(() => _listening = v);
              },
            ),
            ActionWrap(
              children: [
                OutlinedButton(
                  onPressed: () => _run('close()', () {
                    _state.close();
                    return 'isDisposed ${_state.isDisposed}';
                  }),
                  child: const Text('close()'),
                ),
                OutlinedButton(
                  onPressed: () => setState(() {
                    _state.close();
                    _create();
                  }),
                  child: const Text('New state'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'Queries',
          children: [
            StateTable(
              rows: {
                'change notifications': _changes,
                'count': _state.count,
                'isRegistered($id)': _state.isRegistered(id),
                'hasEdge(top)': _state.hasEdge(PaginationEdge.top),
                'canLoad($id)': _state.canLoad(id),
                'isLoading($id)': _state.isLoading(id),
                'hasError($id)': _state.hasError(id),
                'getError($id)': _state.getError(id),
                'isExhausted($id)': _state.isExhausted(id),
                'getToken($id)': _state.getToken(id),
                'isAnyLoading': _state.isAnyLoading,
                'isAllExhausted': _state.isAllExhausted,
                'loadableIds': _state.loadableIds.join(', '),
                'toString()': _state,
                'EdgeState().copyWith(status: loading)': const EdgeState()
                    .copyWith(status: LoadingStatus.loading),
              },
            ),
          ],
        ),
      ],
    );
  }
}
