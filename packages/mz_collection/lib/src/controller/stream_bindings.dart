/// The streams that feed a collection.
library;

import 'dart:async';

import 'package:meta/meta.dart';

/// The streams bound to one collection, by the id they were bound with, and
/// what each holds back until its window closes.
@internal
final class StreamBindings {
  final _bindings = <_Binding<Object?>>{};
  final _named = <Object, _Binding<Object?>>{};
  bool _isClosed = false;

  /// How many streams are bound.
  int get length => _bindings.length;

  /// Calls [apply] with what [stream] brings: with each event as it comes, or,
  /// with a [coalesce] window, with those of the window as it closes ([latest]
  /// for only the last of them).
  ///
  /// Ends the binding with the same [id] first.
  StreamSubscription<E> bind<E>(
    Stream<E> stream, {
    required void Function(List<E> events) apply,
    required Object? id,
    required Duration? coalesce,
    required void Function(Object error, StackTrace stackTrace)? onError,
    required void Function()? onDone,
    required bool? cancelOnError,
    bool latest = false,
  }) {
    if (id != null) cancel(id);
    final binding = _Binding<E>(
      this,
      id: id,
      apply: apply,
      window: coalesce != null && coalesce > Duration.zero ? coalesce : null,
      latest: latest,
      cancelOnError: cancelOnError ?? false,
      onError: onError,
      onDone: onDone,
    );
    _bindings.add(binding);
    if (id != null) _named[id] = binding;
    return binding.._listenTo(stream, cancelOnError: cancelOnError);
  }

  /// Ends the binding with [id] and returns whether there was one.
  bool cancel(Object id) {
    final binding = _named.remove(id);
    if (binding == null) return false;
    unawaited(binding.cancel());
    return true;
  }

  /// Ends all bindings.
  void cancelAll() {
    final bindings = [..._bindings];
    _named.clear();
    _bindings.clear();
    for (final binding in bindings) {
      unawaited(binding.cancel());
    }
  }

  /// Ends all bindings for good: none of them calls anybody from now on.
  void close() {
    _isClosed = true;
    cancelAll();
  }

  void _remove(_Binding<Object?> binding) {
    _bindings.remove(binding);
    if (identical(_named[binding.id], binding)) _named.remove(binding.id);
  }
}

final class _Binding<E> implements StreamSubscription<E> {
  _Binding(
    this._owner, {
    required this.id,
    required this.apply,
    required this.window,
    required this.latest,
    required bool cancelOnError,
    required Function? onError,
    required void Function()? onDone,
  }) : _cancelOnError = cancelOnError,
       _onError = onError,
       _onDone = onDone;

  final StreamBindings _owner;
  final Object? id;
  final void Function(List<E> events) apply;
  final Duration? window;
  final bool latest;
  final bool _cancelOnError;
  Function? _onError;
  void Function()? _onDone;
  StreamSubscription<E>? _inner;
  bool _isCancelled = false;

  // The events of the window that is open, and what closes it.
  final _held = <E>[];
  Timer? _timer;

  void _listenTo(Stream<E> stream, {required bool? cancelOnError}) {
    try {
      final inner = _inner = stream.listen(
        _handleEvent,
        onError: _onError != null || _cancelOnError ? _handleError : null,
        onDone: _handleDone,
        cancelOnError: cancelOnError,
      );
      if (_isCancelled) unawaited(inner.cancel());
    } catch (_) {
      _end();
      rethrow;
    }
  }

  void _handleEvent(E event) {
    if (_owner._isClosed) return;
    final window = this.window;
    if (window == null) return apply([event]);
    if (latest) _held.clear();
    _held.add(event);
    _timer ??= Timer(window, _flush);
  }

  void _handleError(Object error, StackTrace stackTrace) {
    if (_cancelOnError) _end();
    if (_owner._isClosed) return;
    if (_onError case final callback?) {
      _invokeErrorCallback(callback, error, stackTrace);
    } else {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }

  void _handleDone() {
    _isCancelled = true;
    _owner._remove(this);
    _flush();
    if (!_owner._isClosed) _onDone?.call();
  }

  void _flush() {
    final events = _takeHeld();
    if (events.isNotEmpty) apply(events);
  }

  List<E> _takeHeld() {
    _timer?.cancel();
    _timer = null;
    final events = [..._held];
    _held.clear();
    return events;
  }

  // Leaves the owner and drops what is held.
  void _end() {
    _isCancelled = true;
    _takeHeld();
    _owner._remove(this);
  }

  @override
  Future<void> cancel() {
    if (!_isCancelled) _end();
    return _inner?.cancel() ?? Future<void>.value();
  }

  @override
  void onData(void Function(E data)? handleData) => _inner?.onData(handleData);

  @override
  void onError(Function? handleError) {
    if (handleError != null &&
        handleError is! void Function(Object, StackTrace) &&
        handleError is! void Function(Object)) {
      throw ArgumentError.value(
        handleError,
        'handleError',
        'Error handler must accept one Object or one Object and a StackTrace',
      );
    }
    _onError = handleError;
    _inner?.onError(
      handleError != null || _cancelOnError ? _handleError : null,
    );
  }

  @override
  void onDone(void Function()? handleDone) {
    _onDone = handleDone;
  }

  @override
  void pause([Future<void>? resumeSignal]) => _inner?.pause(resumeSignal);

  @override
  void resume() => _inner?.resume();

  @override
  bool get isPaused => _inner?.isPaused ?? false;

  @override
  Future<R> asFuture<R>([R? futureValue]) {
    final completer = Completer<R>();
    onDone(() {
      if (!completer.isCompleted) {
        completer.complete(futureValue as R);
      }
    });
    onError((Object error, StackTrace stackTrace) {
      if (!completer.isCompleted) {
        unawaited(
          cancel().whenComplete(() {
            if (!completer.isCompleted) {
              completer.completeError(error, stackTrace);
            }
          }),
        );
      }
    });
    return completer.future;
  }
}

void _invokeErrorCallback(
  Function callback,
  Object error,
  StackTrace stackTrace,
) {
  if (callback is void Function(Object, StackTrace)) {
    callback(error, stackTrace);
  } else if (callback is void Function(Object)) {
    callback(error);
  } else {
    throw ArgumentError.value(
      callback,
      'handleError',
      'Error handler must accept one Object or one Object and a StackTrace',
    );
  }
}
