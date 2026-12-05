import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _ChildError extends BaseError {
  _ChildError(Object error, StackTrace stackTrace)
    : super(asyncError: AsyncError(error, stackTrace));
}

class _Work extends BaseEvent<void> {
  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) =>
      throw StateError('Child failure');

  @override
  BaseError buildError(
    Object error,
    StackTrace? stackTrace,
    EventManager<void> manager,
  ) => _ChildError(error, stackTrace ?? StackTrace.current);
}

void main() {
  for (final concurrent in [false, true]) {
    test('child error builder is used; concurrent=$concurrent', () async {
      final logger = EventLogger<void>()..isEnabled = false;
      final manager = EventManager<void>(logger: logger);
      final batch = BatchEvent<void, _Work>([_Work()], concurrent: concurrent);
      await manager.addEventToQueue(batch);
      final state = batch.state! as EventError;
      final failure = state.error as BatchError<void, _Work>;
      expect(failure.errors.single, isA<_ChildError>());
      await manager.disposeAsync();
      logger.dispose();
    });

    test('retry preserves execution flags; concurrent=$concurrent', () async {
      final logger = EventLogger<void>()..isEnabled = false;
      final manager = EventManager<void>(logger: logger);
      final first = _Work();
      final second = _Work();
      final batch = BatchEvent<void, _Work>(
        [first, second],
        eagerError: false,
        concurrent: concurrent,
      );
      await manager.addEventToQueue(batch);
      final failure =
          (batch.state! as EventError).error as BatchError<void, _Work>;
      manager.pauseEvents();
      unawaited(Future<Object?>.value(failure.onRetry!()));
      final retry = manager.pendingEvents.single as BatchEvent<void, _Work>;
      expect(retry.eagerError, isFalse);
      expect(retry.concurrent, concurrent);
      expect(retry.events, [same(first), same(second)]);
      await manager.disposeAsync();
      logger.dispose();
    });
  }
}
