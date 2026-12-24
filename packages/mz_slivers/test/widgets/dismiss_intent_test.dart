import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

class _Dismiss extends Action<MzDismissIntent> {
  _Dismiss({required this.isOpen, required this.takesKey});

  final bool isOpen;
  final bool takesKey;

  @override
  bool isEnabled(MzDismissIntent intent) => isOpen;

  @override
  bool consumesKey(MzDismissIntent intent) => takesKey;

  @override
  void invoke(MzDismissIntent intent) {}
}

void main() {
  testWidgets('takesKey tells whether something is open and closes by a key', (
    tester,
  ) async {
    Future<bool?> takesKey([_Dismiss? action]) async {
      final list = GlobalKey();
      await tester.pumpWidget(
        Actions(
          actions: {MzDismissIntent: ?action},
          child: SizedBox(key: list),
        ),
      );
      return MzDismissIntent.takesKey(list.currentContext!);
    }

    expect(await takesKey(), isNull);
    expect(await takesKey(_Dismiss(isOpen: false, takesKey: true)), isNull);
    expect(await takesKey(_Dismiss(isOpen: true, takesKey: true)), isTrue);
    expect(await takesKey(_Dismiss(isOpen: true, takesKey: false)), isFalse);
  });
}
