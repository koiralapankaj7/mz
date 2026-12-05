import 'dart:async';

import 'package:mz_core/mz_core.dart';

class _Job extends BaseEvent<void> {
  _Job(this.label, this.action, {this.priority = 0});

  final String label;
  final void Function() action;

  @override
  final int priority;

  @override
  void buildAction(EventManager<void> manager) => action();
}

/// Demonstrates priority ordering and batched dispatch via [EventManager].
Future<void> main() async {
  final order = <String>[];
  final completed = Completer<void>();
  final manager = EventManager<void>(maxBatchSize: 2)..pauseEvents();
  try {
    manager
      ..enqueue(
        _Job('low', () {
          order.add('low');
          completed.complete();
        }),
      )
      ..enqueue(_Job('high first', () => order.add('high first'), priority: 2))
      ..enqueue(_Job('medium', () => order.add('medium'), priority: 1))
      ..enqueue(
        _Job('high second', () => order.add('high second'), priority: 2),
      )
      ..resumeEvents();
    await completed.future;
    if (order.join(',') != 'high first,high second,medium,low' ||
        manager.activeEventCount != 0 ||
        manager.queueLength != 0) {
      throw StateError('Queue scheduling contract failed');
    }
  } finally {
    manager.dispose();
  }
  // Standalone example output reports its verified ordering.
  // ignore: avoid_print
  print('Queue scheduling: ${order.join(', ')}');
}
