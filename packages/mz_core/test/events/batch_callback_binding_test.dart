import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Work extends BaseEvent<void> {
  _Work(this.problem);
  final StateError problem;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) =>
      throw StateError('action');

  @override
  BaseError buildError(
    Object error,
    StackTrace? stackTrace,
    EventManager<void> manager,
  ) => Error.throwWithStackTrace(
    problem,
    StackTrace.fromString('child-builder-stack'),
  );
}

void main() {
  for (final concurrent in [false, true]) {
    for (final eager in [false, true]) {
      test(
        'child builder failure reaches manager unchanged: $concurrent/$eager',
        () async {
          final logger = EventLogger<void>()..isEnabled = false;
          final manager = EventManager<void>(logger: logger);
          final problem = StateError('child builder');
          var callbacks = 0;
          final batch = BatchEvent<void, _Work>(
            [_Work(problem)],
            concurrent: concurrent,
            eagerError: eager,
          );
          await manager.addEventToQueue(batch, onError: (_) => callbacks++);
          final failure = (batch.state! as EventError).error;
          expect(failure.asyncError.error, same(problem));
          expect(
            failure.asyncError.stackTrace.toString(),
            contains('child-builder-stack'),
          );
          expect(callbacks, 1);
          await manager.disposeAsync();
          expect(manager.physicalActionCount, 0);
          logger.dispose();
        },
      );
    }
  }
}
