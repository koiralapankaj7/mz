import 'dart:async';

/// Schedules [callback] on a future Dart VM event-loop turn and returns an
/// idempotent cancellation callback.
void Function() scheduleEventTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;
