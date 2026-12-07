import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// The latest callbacks a page received, newest first.
class EventLog extends ChangeNotifier {
  EventLog({this.capacity = 50});

  /// Entries kept.
  final int capacity;

  final List<String> _entries = [];
  int _count = 0;
  bool _disposed = false;
  bool _notifyScheduled = false;

  /// Entries, newest first.
  List<String> get entries => List.unmodifiable(_entries);

  /// Records [message].
  void add(String message) {
    _count++;
    _entries.insert(0, '#$_count  $message');
    if (_entries.length > capacity) _entries.removeLast();
    _notify();
  }

  /// Forgets every entry.
  void clear() {
    _entries.clear();
    _notify();
  }

  void _notify() {
    if (_disposed) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_notifyScheduled) return;
      _notifyScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _notifyScheduled = false;
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// A fixed-height strip listing an [EventLog].
class EventLogView extends StatelessWidget {
  const EventLogView({required this.log, this.height = 120, super.key});

  final EventLog log;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: height,
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: ListenableBuilder(
        listenable: log,
        builder: (context, _) => log.entries.isEmpty
            ? const Center(
                child: Text('Interact with the table; events show here.'),
              )
            : ListView(
                key: const ValueKey('event-log'),
                padding: const EdgeInsets.all(8),
                children: [
                  for (final entry in log.entries)
                    Text(
                      entry,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
