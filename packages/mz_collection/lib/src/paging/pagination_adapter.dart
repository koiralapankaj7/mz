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

/// Adapts a paginator to a caller-owned collection.
///
/// Generation, completion, and error hooks own request validity. This boundary
/// supplies the loader and collection mutation without accumulating a second
/// copy of the collection in the paginator's store.
class CollectionPaginationAdapter<T> {
  /// Creates an adapter for one edge or opaque group/node identifier.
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
  }) : _loader = loader,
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

  /// Caller-defined edge or group/node identifier.
  final String id;

  /// Shared pagination status; this adapter never disposes it.
  final PaginationState state;
  DataLoader<T>? _loader;
  PageRequest Function(PageToken token)? _requestBuilder;
  _Apply<T>? _apply;
  late final _CollectionPaginator<T> _paginator;
  _Operation<T>? _pending;
  bool _disposed = false;

  void _applyResponse(engine.PageResponse<T> response) {
    final operation = _pending!;
    _apply!(
      response,
      operation.mode,
      initial: operation.request.token.isEmpty,
    );
  }

  bool _current(_Operation<T> operation) =>
      !_disposed &&
      identical(_pending, operation) &&
      _paginator.current(operation.request, operation.generation);

  /// Loads one page; concurrent calls share the current request.
  Future<void> load({bool replace = false, Map<String, dynamic>? extra}) {
    if (_disposed) return Future.value();
    if (_pending case final operation?) return operation.completion.future;
    if (state.isRegistered(id) && !state.canLoad(id)) return Future.value();
    final request = _requestBuilder!(state.getToken(id)).copyWith(extra: extra);
    final operation = _Operation<T>(
      request,
      replace
          ? PageApplication.replace
          : id == PaginationEdge.leading.id || id == PaginationEdge.top.id
          ? PageApplication.prepend
          : PageApplication.append,
    );
    _pending = operation;
    operation.generation = _paginator.onStart(request)!;
    try {
      state.startLoading(id);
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
      final response = await Future.sync(() => _loader!(operation.request));
      if (!_current(operation)) return;
      _paginator.onComplete(
        operation.request,
        response,
        generation: operation.generation,
      );
      // Applying data may synchronously reset/dispose the collection.
      if (_current(operation)) {
        _pending = null;
        owned = true;
        state.complete(id, nextToken: response.nextToken);
      }
    } catch (error, stack) {
      if (!_current(operation)) {
        if (owned) rethrow;
        return;
      }
      _pending = null;
      owned = true;
      _paginator.onError(
        engine.PageError(
          asyncError: AsyncError(error, stack),
          request: operation.request,
        ),
        generation: operation.generation,
      );
      state.fail(id, error);
      if (!operation.completion.isCompleted) {
        operation.completion.completeError(error, stack);
      }
    } finally {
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
    if (operation != null && !operation.completion.isCompleted) {
      operation.completion.complete();
    }
  }

  /// Retires this adapter's request without changing unrelated shared state.
  void reset() {
    if (_disposed) return;
    _retire();
    _paginator.reset();
  }

  /// Retires this adapter's request like [reset], but leaves its callers
  /// waiting: returns the completer of the future [load] gave them (null
  /// when no request was in flight), for the caller to complete when the
  /// load that replaces the request settles, as a refresh does.
  @internal
  Completer<void>? handOver() {
    if (_disposed) return null;
    final operation = _pending;
    _pending = null;
    _paginator.reset();
    final completion = operation?.completion;
    return completion == null || completion.isCompleted ? null : completion;
  }

  /// Retires requests and releases callbacks; late failures are consumed.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _retire();
    _paginator.dispose();
    _loader = null;
    _requestBuilder = null;
    _apply = null;
  }
}

class _Operation<T> {
  _Operation(this.request, this.mode);

  final PageRequest request;
  final PageApplication mode;
  final completion = Completer<void>();
  late final int generation;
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
