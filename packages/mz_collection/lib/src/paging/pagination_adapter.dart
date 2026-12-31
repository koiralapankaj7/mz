// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

import 'dart:async';

import 'package:meta/meta.dart';

import '../../pagination.dart' as engine;

import '../controller/collection_controller.dart';
import 'pagination.dart';

typedef _Apply<T> =
    void Function(
      PageResponse<T> response,
      PageApplication mode, {
      required bool initial,
    });

/// Adapts a paginator to a caller-owned collection without duplicating items.
///
/// Generation, completion, and error hooks govern request validity. This
/// boundary supplies the loader and collection mutation directly so the
/// paginator does not accumulate a second copy of the items.
///
/// See also:
///
/// * [PaginationState], which tracks shared edge and node loading state.
/// * [PageRequest], which carries the pagination token and metadata to the
///   loader.
/// * [PageResponse], which carries loaded items and the next token.
class CollectionPaginationAdapter<T> {
  /// Creates a [CollectionPaginationAdapter] for a single edge or node [id].
  ///
  /// Throws an [ArgumentError] if [pageSize] is not positive.
  CollectionPaginationAdapter({
    required this.id,
    required this.state,
    required int pageSize,
    required DataLoader<T> loader,
    required PageRequest Function(PageToken token) requestBuilder,
    required void Function(
      PageResponse<T> response,
      PageApplication mode, {
      required bool initial,
    })
    apply,
    void Function(void Function() store)? Function()? startLoad,
  }) : _loader = loader,
       _startLoad = startLoad,
       _requestBuilder = requestBuilder,
       _apply = apply {
    if (pageSize <= 0) {
      throw ArgumentError.value(pageSize, 'pageSize', 'Must be positive');
    }
    _paginator = _CollectionPaginator<T>(
      id: id,
      triggers: state,
      apply: _applyResponse,
    );
  }

  /// The caller-defined edge or group/node identifier.
  final String id;

  /// The shared pagination state updated by this adapter.
  ///
  /// This adapter never disposes [state].
  final PaginationState state;
  DataLoader<T>? _loader;
  PageRequest Function(PageToken token)? _requestBuilder;
  _Apply<T>? _apply;

  // Called when a request is sent. Its result is called once with what applies
  // the response, or with what does nothing ([CollectionOverlay.startLoad]).
  void Function(void Function() store)? Function()? _startLoad;
  late final _CollectionPaginator<T> _paginator;
  _Operation<T>? _pending;
  bool _disposed = false;

  void _applyResponse(engine.PageResponse<T> response) {
    final operation = _pending!;
    operation.end(
      () => _apply!(
        response,
        operation.mode,
        initial: operation.request.token.isEmpty,
      ),
    );
  }

  /// Whether this adapter has been permanently disposed.
  bool get isDisposed => _disposed;

  bool _current(_Operation<T> operation) =>
      !_disposed &&
      identical(_pending, operation) &&
      _paginator.current(operation.request, operation.generation);

  /// Loads one page for [id].
  ///
  /// Concurrent calls share the in-flight request. When [replace] is `true`,
  /// the response is applied with [PageApplication.replace]; otherwise leading
  /// and top edges use [PageApplication.prepend] and all other identifiers use
  /// [PageApplication.append].
  Future<void> load({bool replace = false, Map<String, dynamic>? extra}) =>
      _load(replace: replace, extra: extra);

  /// Loads one page for [id], invoking [onCancel] instead of the default
  /// single-entry rollback if the loader throws [engine.PageLoadCancelled].
  @internal
  Future<void> loadWithCancel({
    bool replace = false,
    Map<String, dynamic>? extra,
    void Function()? onCancel,
  }) => _load(replace: replace, extra: extra, onCancel: onCancel);

  Future<void> _load({
    required bool replace,
    Map<String, dynamic>? extra,
    void Function()? onCancel,
  }) {
    if (_disposed || state.isDisposed) return Future.value();
    if (_pending case final operation?) return operation.completion.future;
    if (state.isRegistered(id) && !state.canLoad(id)) return Future.value();
    final priorState = state.getState(id);
    final request = _requestBuilder!(state.getToken(id)).copyWith(extra: extra);
    final operation = _Operation<T>(
      request,
      replace
          ? PageApplication.replace
          : id == PaginationEdge.leading.id || id == PaginationEdge.top.id
          ? PageApplication.prepend
          : PageApplication.append,
      priorState: priorState,
      onCancel: onCancel,
    );
    _pending = operation;
    operation.generation = _paginator.onStart(request)!;
    try {
      if (!state.startLoading(id)) {
        if (identical(_pending, operation)) {
          _pending = null;
          _paginator.reset();
        }
        return Future.value();
      }
    } catch (_) {
      if (identical(_pending, operation)) {
        _pending = null;
        _paginator.reset();
      }
      rethrow;
    }
    if (_current(operation)) {
      unawaited(_run(operation));
    }
    return operation.completion.future;
  }

  Future<void> _run(_Operation<T> operation) async {
    var owned = false;
    try {
      operation.onEnd = _startLoad?.call();
      if (!_current(operation)) return;
      final future = _loader!(operation.request);
      final response = await future;
      if (!_current(operation)) return;
      _paginator.onComplete(
        operation.request,
        response,
        generation: operation.generation,
      );
      // Applying data may synchronously reset/dispose the adapter or
      // collection. `onComplete` retired `operation.generation`, so ownership
      // is tracked by `_pending` identity and disposal state.
      if (!_disposed && identical(_pending, operation)) {
        _pending = null;
        owned = true;
        if (!state.isDisposed) {
          state.complete(id, nextToken: response.nextToken);
        }
      }
    } catch (error, stack) {
      if (owned) {
        if (!operation.completion.isCompleted) {
          operation.completion.completeError(error, stack);
        }
        return;
      }
      if (!_current(operation)) return;
      _pending = null;
      owned = true;
      if (error is engine.PageLoadCancelled) {
        _paginator.reset();
        try {
          if (!state.isDisposed) {
            if (operation.onCancel case final cancel?) {
              cancel();
            } else {
              state.restoreEntry(id, operation.priorState);
            }
          }
        } finally {
          if (!operation.completion.isCompleted) {
            operation.completion.completeError(error, stack);
          }
        }
        return;
      }
      _paginator.onError(
        engine.PageError(
          asyncError: AsyncError(error, stack),
          request: operation.request,
        ),
        generation: operation.generation,
      );
      try {
        if (!state.isDisposed) state.fail(id, error);
      } finally {
        if (!operation.completion.isCompleted) {
          operation.completion.completeError(error, stack);
        }
      }
    } finally {
      operation.end(() {});
      // A retired request was completed when it was retired, or handed
      // over ([handOver]) to whoever completes it.
      if (identical(_pending, operation)) {
        _pending = null;
        owned = true;
      }
      if (owned && !operation.completion.isCompleted) {
        operation.completion.complete();
      }
    }
  }

  void _retire() {
    final operation = _pending;
    _pending = null;
    operation?.end(() {});
    if (operation != null && !operation.completion.isCompleted) {
      operation.completion.complete();
    }
  }

  /// Retires this adapter's in-flight request without changing unrelated
  /// shared state.
  void reset() {
    if (_disposed) return;
    _retire();
    _paginator.reset();
  }

  /// Retires this adapter's in-flight request while leaving callers awaiting
  /// its completion.
  ///
  /// Returns the [Completer] backing the future returned by [load], or `null`
  /// when no request is in flight, so a replacement operation (such as a
  /// refresh) can complete it when the replacement settles.
  @internal
  Completer<void>? handOver() {
    if (_disposed) return null;
    final operation = _pending;
    _pending = null;
    operation?.end(() {});
    _paginator.reset();
    final completion = operation?.completion;
    return completion == null || completion.isCompleted ? null : completion;
  }

  /// Permanently disposes this adapter, retiring any in-flight request,
  /// disposing its internal paginator, and releasing callbacks.
  ///
  /// Borrowed [state] is never disposed by this adapter. Idempotent when
  /// called more than once; after disposal [load] returns an immediately
  /// completed future and late failures from retired requests are ignored.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _retire();
    _paginator.dispose();
    _loader = null;
    _startLoad = null;
    _requestBuilder = null;
    _apply = null;
  }
}

class _Operation<T> {
  _Operation(this.request, this.mode, {this.priorState, this.onCancel});

  final PageRequest request;
  final PageApplication mode;
  final EdgeState? priorState;
  final void Function()? onCancel;
  final completion = Completer<void>();
  late final int generation;
  void Function(void Function() store)? onEnd;

  // Runs [store], which stores what the request brought, through [onEnd] the
  // first time.
  void end(void Function() store) {
    final onEnd = this.onEnd;
    this.onEnd = null;
    onEnd == null ? store() : onEnd(store);
  }
}

class _CollectionPaginator<T> extends engine.ManualPaginator<T> {
  _CollectionPaginator({
    required this.id,
    required super.triggers,
    required this.apply,
  });

  final String id;
  final void Function(engine.PageResponse<T>) apply;

  bool current(engine.PaginationRequest request, int generation) =>
      !isDisposed && !isStale(keyFor(request), generation);

  @override
  Object keyFor(engine.PaginationRequest request) => id;

  @override
  void applyResponse(
    engine.PaginationRequest request,
    engine.PageResponse<T> response, {
    bool isDirty = true,
  }) => apply(response);
}
