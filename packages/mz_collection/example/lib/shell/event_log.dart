import 'package:flutter/material.dart';

/// What a log line reports; drives its colour.
enum LogKind { action, change, request, result, error }

/// One line of an [EventLog].
@immutable
class LogEntry {
  const LogEntry(this.time, this.kind, this.message);

  final DateTime time;
  final LogKind kind;
  final String message;
}

/// A bounded, newest-first log of what a page did and what the library
/// reported back (notifications, change lists, requests, errors).
class EventLog extends ChangeNotifier {
  EventLog({this.capacity = 300});

  final int capacity;
  final List<LogEntry> _entries = [];

  List<LogEntry> get entries => List.unmodifiable(_entries);

  /// The newest message, or an empty string.
  String get latest => _entries.isEmpty ? '' : _entries.first.message;

  bool _disposed = false;

  /// Adds a line; ignored once the log is disposed (late async results).
  void add(String message, [LogKind kind = LogKind.action]) {
    if (_disposed) return;
    _entries.insert(0, LogEntry(DateTime.now(), kind, message));
    if (_entries.length > capacity) _entries.removeLast();
    notifyListeners();
  }

  void action(String message) => add(message);

  void change(String message) => add(message, LogKind.change);

  void request(String message) => add(message, LogKind.request);

  void result(String message) => add(message, LogKind.result);

  void error(Object error) => add('$error', LogKind.error);

  void clear() {
    if (_disposed) return;
    _entries.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Shows an [EventLog] newest first.
class EventLogView extends StatelessWidget {
  const EventLogView({required this.log, super.key});

  final EventLog log;

  Color _color(ColorScheme scheme, LogKind kind) => switch (kind) {
    LogKind.action => scheme.primary,
    LogKind.change => scheme.tertiary,
    LogKind.request => scheme.secondary,
    LogKind.result => scheme.onSurfaceVariant,
    LogKind.error => scheme.error,
  };

  String _label(LogKind kind) => switch (kind) {
    LogKind.action => 'ACT',
    LogKind.change => 'CHG',
    LogKind.request => 'NET',
    LogKind.result => 'OUT',
    LogKind.error => 'ERR',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mono = theme.textTheme.bodySmall?.copyWith(
      fontFamily: 'monospace',
      fontFamilyFallback: const ['Courier', 'monospace'],
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
            child: Row(
              children: [
                Text('Event log', style: theme.textTheme.titleSmall),
                const Spacer(),
                IconButton(
                  tooltip: 'Clear log',
                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                  onPressed: log.clear,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListenableBuilder(
              listenable: log,
              builder: (context, _) {
                final entries = log.entries;
                if (entries.isEmpty) {
                  return Center(
                    child: Text(
                      'Nothing yet',
                      style: theme.textTheme.bodySmall,
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    final time = entry.time.toIso8601String().substring(11, 23);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text.rich(
                        TextSpan(
                          style: mono,
                          children: [
                            TextSpan(
                              text: '$time ',
                              style: TextStyle(color: theme.disabledColor),
                            ),
                            TextSpan(
                              text: '${_label(entry.kind)} ',
                              style: TextStyle(
                                color: _color(theme.colorScheme, entry.kind),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            TextSpan(text: entry.message),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
