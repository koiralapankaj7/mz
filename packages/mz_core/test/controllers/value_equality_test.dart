import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

final class _Model {
  _Model(this.id);
  final int id;
  void Function()? onCompare;

  @override
  // Equality identity is immutable; the hook injects reentrant caller behavior.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) {
    final callback = onCompare;
    onCompare = null;
    callback?.call();
    return other is _Model && id == other.id;
  }

  @override
  // Equality identity is immutable; the hook injects reentrant caller behavior.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => id;
}

void main() {
  for (final equal in [false, true]) {
    test('equality disposal freezes value, equal=$equal', () {
      final initial = _Model(1);
      final controller = ValueController(initial);
      initial.onCompare = controller.dispose;
      expect(controller.update(_Model(equal ? 1 : 2)), isFalse);
      expect(controller.value, same(initial));
      expect(controller.hasPreviousValue, isFalse);
      expect(controller.isDisposed, isTrue);
    });

    test('nested update wins over outer equality, equal=$equal', () {
      final initial = _Model(1);
      final nested = _Model(3);
      final controller = ValueController(initial);
      addTearDown(controller.dispose);
      final delivered = <Object?>[];
      controller.addPayloadListener((_, value) => delivered.add(value));
      initial.onCompare = () => controller.update(nested);
      expect(controller.update(_Model(equal ? 1 : 2)), isFalse);
      expect(controller.value, same(nested));
      expect(controller.previousValue, same(initial));
      expect(delivered.length, 1);
      expect(delivered.single, same(nested));
    });
  }

  test('nested silent update and restore invalidate outer admission', () {
    final initial = _Model(1);
    final intermediate = _Model(2);
    final controller = ValueController(initial);
    addTearDown(controller.dispose);
    initial.onCompare = () {
      controller
        ..update(intermediate, notify: false)
        ..update(initial, notify: false);
    };
    expect(controller.update(_Model(3)), isFalse);
    expect(controller.value, same(initial));
    expect(controller.previousValue, same(intermediate));
    expect(controller.hasPreviousValue, isTrue);
  });

  test('throwing equality preserves cause and unapplied outer state', () {
    final initial = _Model(1);
    final controller = ValueController(initial);
    addTearDown(controller.dispose);
    final error = StateError('equality');
    initial.onCompare = () => throw error;
    expect(() => controller.update(_Model(2)), throwsA(same(error)));
    expect(controller.value, same(initial));
    expect(controller.hasPreviousValue, isFalse);
    expect(controller.update(_Model(2)), isTrue);
  });

  test(
    'throwing equality cannot roll back an already committed nested update',
    () {
      final initial = _Model(1);
      final nested = _Model(2);
      final controller = ValueController(initial);
      addTearDown(controller.dispose);
      final error = StateError('after nested update');
      initial.onCompare = () {
        controller.update(nested, notify: false);
        throw error;
      };
      expect(() => controller.update(_Model(3)), throwsA(same(error)));
      expect(controller.value, same(nested));
      expect(controller.previousValue, same(initial));
    },
  );
}
