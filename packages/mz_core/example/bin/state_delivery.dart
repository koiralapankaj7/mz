import 'package:mz_core/mz_core.dart';

/// Demonstrates nested state delivery and deferred listener removal on
/// [EventController].
void main() {
  final controller = EventController(debugKey: 'demo');
  final calls = <String>[];
  void later(EventState? state) => calls.add('later ${state?.name}');
  controller
    ..addListener((state) {
      calls.add('first ${state?.name}');
      if (state is EventQueue) {
        controller
          ..removeListener(later)
          ..value = EventState.start();
      }
    })
    ..addListener(later)
    ..value = EventState.queue();
  const expected = [
    'first ${EventQueue.key}',
    'first ${EventStart.key}',
    'later ${EventStart.key}',
    'later ${EventQueue.key}',
  ];
  if (calls.join(',') != expected.join(',')) {
    throw StateError('Nested delivery contract failed: $calls');
  }
  // The standalone CLI reports verified package behavior.
  // ignore: avoid_print
  print('State delivery: ${calls.join(', ')}');
}
