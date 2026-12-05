import 'package:mz_core/mz_core.dart';

class _Event extends BaseEvent<void> {
  _Event(this.label);
  final String label;

  @override
  String buildAction(EventManager<void> manager) => label;
}

Future<void> main() async {
  final manager = EventManager<void>(
    maxQueueSize: 1,
    overflowPolicy: OverflowPolicy.dropOldest,
  )..pauseEvents();
  final oldest = _Event('oldest');
  var nestedRejected = false;
  final oldResult = manager.enqueue(oldest);
  oldest.listen(
    onCancel: (_) {
      nestedRejected = manager.enqueue(_Event('nested')) == null;
    },
  );
  final accepted = manager.enqueue(_Event('incoming'));
  if (!nestedRejected || manager.queueLength != 1 || await oldResult != null) {
    throw StateError('Reentrant admission exceeded pending capacity');
  }
  manager.resumeEvents();
  if (await accepted != 'incoming') {
    throw StateError('Accepted work did not complete');
  }
  manager.dispose();
  // The standalone CLI reports verified package behavior.
  // ignore: avoid_print
  print(
    'Backpressure: one pending slot preserved during reentrant cancellation',
  );
}
