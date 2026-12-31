import 'dart:async' show AsyncError;

import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

void main() {
  group('PageError', () {
    test('stores request and asyncError', () {
      const request = BasicPaginationRequest();
      final asyncError = AsyncError('boom', StackTrace.empty);
      final err = PageError(asyncError: asyncError, request: request);
      expect(err.request, request);
      expect(err.asyncError, asyncError);
      expect(err, isA<Error>());
      expect(err.error, 'boom');
      expect(err.stackTrace, StackTrace.empty);
      expect(err.toString(), 'boom');
    });

    test('copyWith overrides fields and preserves the rest', () {
      const original = BasicPaginationRequest();
      const replacement = BasicPaginationRequest(edge: PaginationEdge.leading);
      final err = PageError(
        asyncError: AsyncError('first', StackTrace.empty),
        request: original,
        debugKey: 'k1',
      );
      final copied = err.copyWith(request: replacement, debugKey: 'k2');
      expect(copied.request, replacement);
      expect(copied.debugKey, 'k2');
      // Untouched fields preserved.
      expect(copied.asyncError, err.asyncError);
    });

    test('onRetry is exposed and callable', () async {
      var retried = 0;
      Future<void> onRetry() async => retried++;
      final err = PageError(
        asyncError: AsyncError('x', StackTrace.empty),
        request: const BasicPaginationRequest(),
        onRetry: onRetry,
      );
      await err.onRetry!.call();
      expect(retried, 1);
    });
  });

  group('TriggerPageError', () {
    test('carries triggerId and asyncError', () {
      final asyncError = AsyncError('node-broke', StackTrace.empty);
      final err = TriggerPageError(
        triggerId: 'group-A',
        asyncError: asyncError,
      );
      expect(err.triggerId, 'group-A');
      expect(err.asyncError, asyncError);
      expect(err, isA<Error>());
      expect(err.error, 'node-broke');
      expect(err.stackTrace, StackTrace.empty);
      expect(err.toString(), 'node-broke');
    });

    test('onRetry is invokable', () async {
      var retried = 0;
      Future<void> onRetry() async => retried++;
      final err = TriggerPageError(
        triggerId: 'g',
        asyncError: AsyncError('e', StackTrace.empty),
        onRetry: onRetry,
      );
      await err.onRetry!.call();
      expect(retried, 1);
    });

    test('debugKey is preserved', () {
      final err = TriggerPageError(
        triggerId: 'g',
        asyncError: AsyncError('e', StackTrace.empty),
        debugKey: 'trigger-page-error',
      );
      expect(err.debugKey, 'trigger-page-error');
    });
  });

  group('PageLoadCancelled', () {
    test('defaults to null reason and implements Exception', () {
      const err = PageLoadCancelled();
      expect(err, isA<Exception>());
      expect(err.reason, isNull);
      expect(err.toString(), 'PageLoadCancelled');
    });

    test('preserves optional reason in reason and toString', () {
      const err = PageLoadCancelled('superseded by filter change');
      expect(err, isA<Exception>());
      expect(err.reason, 'superseded by filter change');
      expect(err.toString(), 'PageLoadCancelled: superseded by filter change');
    });
  });
}
