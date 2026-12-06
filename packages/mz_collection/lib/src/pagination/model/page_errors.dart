part of '../../../pagination.dart';

/// Error from a flat (edge-based) pagination attempt.
///
/// Routed to [Paginator.onError] and keyed by the failed request's
/// [PaginationRequest.edge].
class PageError extends Error {
  /// Creates a flat-pagination error tied to the [request] that
  /// failed. [asyncError] carries the underlying exception and stack;
  /// [onRetry], when supplied, is invoked from the default error UI's
  /// retry action.
  PageError({
    required this.asyncError,
    required this.request,
    this.onRetry,
    this.debugKey,
  });

  /// The underlying asynchronous error.
  final AsyncError asyncError;

  /// The request that failed.
  final PaginationRequest request;

  /// Optional callback to retry the failed pagination attempt.
  final PageRetryCallback? onRetry;

  /// Optional key for debugging purposes.
  final String? debugKey;

  /// The underlying error object.
  Object get error => asyncError.error;

  @override
  StackTrace get stackTrace => asyncError.stackTrace;

  /// Returns a copy with the supplied fields replaced. Useful when a
  /// caller wants to wrap the error (e.g. attach a different retry
  /// callback) without rebuilding the underlying [AsyncError].
  PageError copyWith({
    PaginationRequest? request,
    AsyncError? asyncError,
    PageRetryCallback? onRetry,
    String? debugKey,
  }) {
    return PageError(
      asyncError: asyncError ?? this.asyncError,
      request: request ?? this.request,
      onRetry: onRetry ?? this.onRetry,
      debugKey: debugKey ?? this.debugKey,
    );
  }

  @override
  String toString() => '${asyncError.error}';
}

/// Error from a trigger-scoped pagination attempt.
///
/// Distinct from [PageError] so error routing can dispatch trigger
/// failures to `paginator.triggers.fail(triggerId, ...)` while keeping
/// flat-pagination errors flowing through `paginator.onError(...)` — the
/// two state machines stay separate.
///
/// "Trigger" here refers to the pagination trigger ID keyspace: any
/// opaque identifier the consumer maps onto. The paginator does not
/// interpret the id (it could be a group key, tree node id, page
/// number, etc.).
class TriggerPageError extends Error {
  /// Creates a trigger-scoped pagination error.
  TriggerPageError({
    required this.triggerId,
    required this.asyncError,
    this.onRetry,
    this.debugKey,
  });

  /// The id of the trigger whose paginate attempt failed.
  final String triggerId;

  /// The underlying asynchronous error.
  final AsyncError asyncError;

  /// Optional callback to retry the failed pagination attempt.
  final PageRetryCallback? onRetry;

  /// Optional key for debugging purposes.
  final String? debugKey;

  /// The underlying error object.
  Object get error => asyncError.error;

  @override
  StackTrace get stackTrace => asyncError.stackTrace;

  @override
  String toString() => '${asyncError.error}';
}
