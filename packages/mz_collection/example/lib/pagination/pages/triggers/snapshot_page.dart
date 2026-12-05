import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/pages/areas.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// Snapshot serialization.
final snapshotPage = GalleryPage(
  id: 'pagination-snapshots',
  area: Areas.triggers,
  title: 'Snapshots (JSON & URL)',
  summary:
      'captureState() turns offset tokens into a PaginationSnapshot that '
      'round-trips through JSON or a page.<id>=<offset> query string; '
      'restoreState() resets missing ids and registers new ones.',
  tryThis: const [
    'Advance trailing / folder offsets, then capture: JSON and query update.',
    'Edit the query string (e.g. page.trailing=90&page.new=5) and restore.',
    'Put a cursor on "chat": cursor tokens are not captured.',
    'Restore an empty snapshot: every id resets to EmptyToken.',
  ],
  keywords: const [
    'PaginationSnapshot',
    'captureState',
    'restoreState',
    'toJson',
    'fromJson',
    'toQueryString',
    'fromQueryString',
    'fromOffsets',
    'PaginationSnapshot.empty',
    'edgeIds',
  ],
  builder: (_) => const SnapshotDemo(),
);

/// Snapshot demo.
class SnapshotDemo extends StatefulWidget {
  /// Creates the demo.
  const SnapshotDemo({super.key});

  @override
  State<SnapshotDemo> createState() => _SnapshotDemoState();
}

class _SnapshotDemoState extends State<SnapshotDemo> {
  final _log = EventLog();
  final _state = PaginationState(ids: ['trailing', 'folder_1', 'chat']);
  final _query = TextEditingController();
  var _snapshot = const PaginationSnapshot.empty();

  @override
  void initState() {
    super.initState();
    _state.addChangeListener(_changed);
    _capture();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _advance(String id, int by) {
    final current = switch (_state.getToken(id)) {
      OffsetToken(:final offset) => offset,
      _ => 0,
    };
    _state
      ..startLoading(id)
      ..complete(id, nextToken: OffsetToken(current + by));
    _log.info('$id → OffsetToken(${current + by})');
  }

  void _capture() {
    _snapshot = _state.captureState();
    _query.text = _snapshot.toQueryString();
    _log.success('captureState() → $_snapshot');
    setState(() {});
  }

  void _restore(PaginationSnapshot snapshot) {
    _state.restoreState(snapshot);
    _log.info('restoreState($snapshot)');
  }

  @override
  void dispose() {
    _state.close();
    _query.dispose();
    _log.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final json = const JsonEncoder.withIndent('  ').convert(_snapshot.toJson());
    final fromJson = PaginationSnapshot.fromJson(
      jsonDecode(json) as Map<String, dynamic>,
    );
    return DemoLayout(
      log: _log,
      demo: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Live state', style: Theme.of(context).textTheme.titleMedium),
          StateTable(
            rows: {for (final id in _state.ids) id: _state.getToken(id)},
          ),
          const Divider(),
          Text('Snapshot', style: Theme.of(context).textTheme.titleMedium),
          SelectableText(json, style: const TextStyle(fontFamily: 'monospace')),
          const SizedBox(height: 8),
          StateTable(
            rows: {
              'toQueryString()': _snapshot.toQueryString(),
              'edgeIds': _snapshot.edgeIds.join(', '),
              'length / isEmpty / isNotEmpty':
                  '${_snapshot.length} / ${_snapshot.isEmpty} / '
                  '${_snapshot.isNotEmpty}',
              "snapshot['trailing']": _snapshot['trailing'],
              'fromJson(toJson()) == snapshot': fromJson == _snapshot,
              'fromOffsets(offsets) == snapshot':
                  PaginationSnapshot.fromOffsets(_snapshot.offsets) ==
                  _snapshot,
            },
          ),
        ],
      ),
      controls: [
        ControlSection(
          title: 'Move offsets',
          children: [
            ActionWrap(
              children: [
                OutlinedButton(
                  onPressed: () => _advance('trailing', 20),
                  child: const Text('trailing +20'),
                ),
                OutlinedButton(
                  onPressed: () => _advance('folder_1', 5),
                  child: const Text('folder_1 +5'),
                ),
                OutlinedButton(
                  onPressed: () {
                    _state
                      ..startLoading('chat')
                      ..complete('chat', nextToken: const CursorToken('c-91'));
                    _log.info('chat → CursorToken(c-91) (not serializable)');
                  },
                  child: const Text('chat cursor'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'Capture & restore',
          children: [
            FilledButton(
              onPressed: _capture,
              child: const Text('captureState()'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _query,
              decoration: const InputDecoration(
                labelText: 'query string',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            ActionWrap(
              children: [
                FilledButton.tonal(
                  onPressed: () =>
                      _restore(PaginationSnapshot.fromQueryString(_query.text)),
                  child: const Text('restore from query'),
                ),
                OutlinedButton(
                  onPressed: () => _restore(
                    PaginationSnapshot.fromJson(
                      jsonDecode(json) as Map<String, dynamic>,
                    ),
                  ),
                  child: const Text('restore from JSON'),
                ),
                OutlinedButton(
                  onPressed: () => _restore(const PaginationSnapshot.empty()),
                  child: const Text('restore empty'),
                ),
                OutlinedButton(
                  onPressed: () {
                    final closed = PaginationState()
                      ..close()
                      ..restoreState(
                        PaginationSnapshot.fromOffsets(const {'late': 1}),
                      );
                    _log.info(
                      'restoreState after close(): ids ${closed.ids.toList()} '
                      '(closed state rejects the write)',
                    );
                  },
                  child: const Text('restore after close()'),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
