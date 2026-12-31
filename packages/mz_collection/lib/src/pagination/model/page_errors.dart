part of '../pagination.dart';

const Object _unset = Object();

/// An error from a flat (edge-based) pagination attempt.
///
/// Routed to [Paginator.onError] and keyed by the failed request's
/// [PaginationRequest.edge].
///
/// See also:
///
/// * [TriggerPageError], which represents a trigger-scoped pagination error.
/// * [Paginator.onError], which records a [PageError] on a paginator.
class PageError extends Error {
  /// Creates a [PageError] tied to the failed [request].
  ///
  /// [asyncError] carries the underlying exception and stack trace. When
  /// [onRetry] is supplied, retry actions call it to re-run the failed load.
  PageError({
    required this.asyncError,
    required this.request,
    this.onRetry,
    this.debugKey,
  });

  /// The underlying asynchronous error and stack trace.
  final AsyncError asyncError;

  /// The pagination request that failed.
  final PaginationRequest request;

  /// Optional callback to retry the failed pagination attempt.
  final PageRetryCallback? onRetry;

  /// Optional label identifying this error in diagnostics.
  final String? debugKey;

  /// The underlying error object from [asyncError].
  Object get error => asyncError.error;

  @override
  StackTrace get stackTrace => asyncError.stackTrace;

  /// Returns a copy of this error with the supplied fields replaced.
  ///
  /// Allows attaching, replacing, or clearing (by passing `null`) [onRetry] or
  /// [debugKey] without rebuilding [asyncError].
  PageError copyWith({
    PaginationRequest? request,
    AsyncError? asyncError,
    Object? onRetry = _unset,
    Object? debugKey = _unset,
  }) {
    return PageError(
      asyncError: asyncError ?? this.asyncError,
      request: request ?? this.request,
      onRetry: identical(onRetry, _unset)
          ? this.onRetry
          : onRetry as PageRetryCallback?,
      debugKey: identical(debugKey, _unset)
          ? this.debugKey
          : debugKey as String?,
    );
  }

  @override
  String toString() => '${asyncError.error}';
}

/// An error from a trigger-scoped pagination attempt.
///
/// Distinct from [PageError] so error routing can dispatch trigger failures to
/// [PaginationState.fail] while flat-pagination errors flow through
/// [Paginator.onError], keeping the two state machines separate.
///
/// "Trigger" refers to the opaque pagination trigger identifier keyspace
/// managed by [PaginationState] (such as a group key, tree node ID, or page
/// identifier).
///
/// See also:
///
/// * [PageError], which represents a flat edge-based pagination error.
/// * [PaginationState.fail], which records a trigger failure.
class TriggerPageError extends Error {
  /// Creates a [TriggerPageError] for the failed [triggerId].
  TriggerPageError({
    required this.triggerId,
    required this.asyncError,
    this.onRetry,
    this.debugKey,
  });

  /// The identifier of the trigger whose pagination attempt failed.
  final String triggerId;

  /// The underlying asynchronous error and stack trace.
  final AsyncError asyncError;

  /// Optional callback to retry the failed pagination attempt.
  final PageRetryCallback? onRetry;

  /// Optional label identifying this error in diagnostics.
  final String? debugKey;

  /// The underlying error object from [asyncError].
  Object get error => asyncError.error;

  @override
  StackTrace get stackTrace => asyncError.stackTrace;

  @override
  String toString() => '${asyncError.error}';
}

/// Thrown by a `DataLoader` to signal that a page load or refresh was
/// intentionally cancelled rather than failing with an error.
///
/// Unlike an ordinary exception, [PageLoadCancelled] leaves the collection
/// and [PaginationState] in their pre-request state rather than entering
/// [LoadingStatus.error] or marking previously loaded pages stale.
@immutable
final class PageLoadCancelled implements Exception {
  /// Creates a [PageLoadCancelled] exception with an optional [reason].
  const PageLoadCancelled([this.reason]);

  /// Optional human-readable cancellation reason for diagnostics.
  final String? reason;

  @override
  String toString() =>
      reason == null ? 'PageLoadCancelled' : 'PageLoadCancelled: $reason';
}
