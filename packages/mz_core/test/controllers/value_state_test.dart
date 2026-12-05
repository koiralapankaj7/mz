import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  test('state preserves direct nullable values and previous-null presence', () {
    final state = ValueState<Object?>(null);
    final value = Object();
    expect(state.hasPreviousValue, isFalse);
    expect(state.update(value), isTrue);
    expect(state.value, same(value));
    expect(state.previousValue, isNull);
    expect(state.hasPreviousValue, isTrue);
    expect(state.update(value), isFalse);
  });

  test(
    'explicit invalidation preserves state and allows subsequent writes',
    () {
      final state = ValueState(1)
        ..update(2)
        ..invalidatePendingUpdates();
      expect(state.value, 2);
      expect(state.previousValue, 1);
      expect(state.update(3), isTrue);
      expect(state.previousValue, 2);
    },
  );

  test('separate state owners retain independent values and history', () {
    final first = ValueState(1)..update(2);
    final second = ValueState(1);
    expect(first.value, 2);
    expect(second.value, 1);
    expect(second.hasPreviousValue, isFalse);
  });

  test('invalidation alone does not fabricate previous-value history', () {
    final state = ValueState(1)..invalidatePendingUpdates();
    expect(state.hasPreviousValue, isFalse);
    expect(state.previousValue, isNull);
    expect(state.update(1), isFalse);
  });
}
