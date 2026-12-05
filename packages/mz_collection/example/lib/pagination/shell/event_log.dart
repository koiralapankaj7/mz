import 'package:flutter/material.dart';

/// Severity of a gallery log line; it only drives the line colour.
enum LogKind {
  /// Neutral information.
  info,

  /// A successful completion.
  success,

  /// Something was ignored, dropped or rejected on purpose.
  warning,

  /// A failure.
  error,
}

/// One line of the live log shown beside every demo.
@immutable
class LogLine {
  /// Creates a log line.
  const LogLine(this.time, this.message, this.kind);

  /// When the line was added.
  final DateTime time;

  /// Human-readable text.
  final String message;

  /// Severity used for colouring.
  final LogKind kind;
}

/// Bounded, listenable list of log lines (newest last).
class EventLog extends ChangeNotifier {
  /// Creates a log that keeps at most [capacity] lines.
  EventLog({this.capacity = 200});

  /// Maximum retained lines; older lines are dropped first.
  final int capacity;

  final _lines = <LogLine>[];
  bool _disposed = false;

  /// Retained lines, oldest first.
  List<LogLine> get lines => List.unmodifiable(_lines);

  /// Adds a line; ignored after disposal so late callbacks stay harmless.
  void add(String message, [LogKind kind = LogKind.info]) {
    if (_disposed) return;
    _lines.add(LogLine(DateTime.now(), message, kind));
    if (_lines.length > capacity) _lines.removeAt(0);
    notifyListeners();
  }

  /// Adds an informational line.
  void info(String message) => add(message);

  /// Adds a success line.
  void success(String message) => add(message, LogKind.success);

  /// Adds a warning line.
  void warn(String message) => add(message, LogKind.warning);

  /// Adds an error line.
  void error(String message) => add(message, LogKind.error);

  /// Removes every line.
  void clear() {
    _lines.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Renders an [EventLog], newest line first, with a clear action.
class EventLogView extends StatelessWidget {
  /// Creates the log view.
  const EventLogView({required this.log, this.title = 'Live log', super.key});

  /// The log to render.
  final EventLog log;

  /// Header text.
  final String title;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Clear log',
                  icon: const Icon(Icons.delete_sweep_outlined),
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
                final lines = log.lines.reversed.toList();
                if (lines.isEmpty) {
                  return const Center(child: Text('Nothing logged yet'));
                }
                return ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: lines.length,
                  itemBuilder: (context, index) =>
                      _LogLineTile(line: lines[index], scheme: scheme),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _LogLineTile extends StatelessWidget {
  const _LogLineTile({required this.line, required this.scheme});

  final LogLine line;
  final ColorScheme scheme;

  Color get _color => switch (line.kind) {
    LogKind.info => scheme.onSurface,
    LogKind.success => Colors.green.shade600,
    LogKind.warning => Colors.orange.shade700,
    LogKind.error => scheme.error,
  };

  @override
  Widget build(BuildContext context) {
    final t = line.time;
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
        '${t.millisecond.toString().padLeft(3, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$stamp  ',
              style: TextStyle(color: scheme.outline),
            ),
            TextSpan(
              text: line.message,
              style: TextStyle(color: _color),
            ),
          ],
        ),
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
      ),
    );
  }
}
