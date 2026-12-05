import 'package:mz_core/mz_core.dart';

void main() {
  final first = Object();
  final second = Object();
  final state = ValueState(first)..update(second);
  if (!identical(state.value, second) ||
      !identical(state.previousValue, first)) {
    throw StateError('State did not retain caller references');
  }
  state.invalidatePendingUpdates();
  if (!identical(state.value, second)) throw StateError('Value was discarded');
  // Standalone example artifact output.
  // ignore: avoid_print
  print('Shared value state retains direct objects and independent history');
}
