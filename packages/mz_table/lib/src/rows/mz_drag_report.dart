import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// The end a table owes its app for a drag whose start it reported: one,
/// whatever ends the drag.
///
/// A drag the user ends, or an event handler cancels, reports with [send]. A
/// drag can also go because its row, its column, the feature or the table is
/// no longer there. That happens only as a frame builds, when no callback may
/// run, so the end of the frame reports it.
@internal
final class MzDragReport<E> {
  /// Creates an [MzDragReport] for the drag that starts now.
  ///
  /// `callback` returns the app's callback, or `null` once the app took it
  /// away; `gone` returns the end of the drag, or `null` while it runs.
  MzDragReport({required this._callback, required this._gone}) {
    _watch();
  }

  final ValueChanged<E>? Function() _callback;
  final E? Function() _gone;

  // The callback of the last frame that had one: it hears that the app took
  // the feature away.
  ValueChanged<E>? _last;
  bool _sent = false;

  void _watch() {
    _last = _callback() ?? _last;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_sent) return;
      final end = _gone();
      end == null ? _watch() : send(end);
    }, debugLabel: 'MzDragReport');
  }

  /// Reports [end], unless an end was reported.
  void send(E end) {
    if (_sent) return;
    _sent = true;
    (_callback() ?? _last)?.call(end);
  }
}
