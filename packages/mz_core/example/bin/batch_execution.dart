// CLI output demonstrates execution ordering.
// ignore_for_file: avoid_print

import 'dart:async';

import 'package:mz_core/mz_core.dart';

/// Executes caller inputs directly without event classes or Flutter.
Future<void> main() async {
  final first = Completer<Object?>();
  final seen = <int>[];
  final attempt = EventBatchExecution<int, String>(
    events: [1, 2, 3],
    action: (item) {
      seen.add(item);
      return item == 1 ? first.future : 'Item $item';
    },
    physicalCompletion: (_, action) => action,
    failure: (_, error, _) => '$error',
    batchFailure: (pending) => StateError('Failed inputs: $pending'),
  );
  final result = attempt.run();
  if (seen.length != 1) throw StateError('Sequential work overlapped');
  print('First input started; remaining inputs wait.');
  first.complete('Item 1');
  final values = await result;
  await attempt.completionFor(result);
  if (seen.join(',') != '1,2,3' || values.join(',') != 'Item 1,Item 2,Item 3') {
    throw StateError('Result or action order changed');
  }
  print('Direct inputs: $seen; ordered results: $values');
}
