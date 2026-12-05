import 'dart:async';

/// Schedules a callback on a future Dart VM event-loop turn.
void Function() scheduleEventTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;
