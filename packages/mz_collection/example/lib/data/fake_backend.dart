import 'package:flutter/foundation.dart';
import 'package:mz_collection/mz_collection.dart';

/// The error a [FakeBackend] throws when a failure is simulated.
class FakeServerException implements Exception {
  const FakeServerException(this.message);

  final String message;

  @override
  String toString() => 'FakeServerException: $message';
}

/// Latency and failure knobs shared by the fake servers.
///
/// Every request waits [latency], then fails when [failAlways] is on or
/// once when [failNext] is set. [inFlight] counts requests still waiting,
/// so a page can show that concurrent `load` calls share one request.
class FakeBackend extends ChangeNotifier {
  FakeBackend({this.latency = const Duration(milliseconds: 600)});

  Duration latency;
  bool failAlways = false;
  bool failNext = false;
  int requests = 0;
  int inFlight = 0;

  /// Called with a line for every request and every outcome.
  void Function(String line)? onEvent;

  /// Waits [latency] and simulates failures for the request [what].
  @protected
  Future<void> roundTrip(String what) async {
    requests++;
    inFlight++;
    _notify();
    onEvent?.call('→ #$requests $what');
    try {
      await Future<void>.delayed(latency);
      if (failAlways || failNext) {
        failNext = false;
        throw FakeServerException('simulated 503 for request #$requests');
      }
    } finally {
      inFlight--;
      _notify();
    }
  }

  bool _disposed = false;

  /// Requests can finish after their page is gone: stay quiet then.
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    onEvent = null;
    super.dispose();
  }

  /// Reads an offset from an offset or cursor token; null when empty.
  static int? offsetOf(PageToken token) => switch (token) {
    OffsetToken(:final offset) => offset,
    CursorToken(:final cursor) => int.tryParse(cursor.substring(4)),
    _ => null,
  };

  /// A continuation token for [offset] in the requested style.
  static PageToken tokenFor(int offset, {required bool cursor}) =>
      cursor ? PageToken.cursor('row:$offset') : PageToken.offset(offset);
}
