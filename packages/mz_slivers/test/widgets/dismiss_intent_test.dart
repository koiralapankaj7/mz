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

  int calls = 0;

  @override
  void invoke(MzDismissIntent intent) => calls++;
}

class _Overlay extends DismissAction {
  bool isOpen = true;

  @override
  bool isEnabled(DismissIntent intent) => isOpen;

  @override
  void invoke(DismissIntent intent) => isOpen = false;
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

  testWidgets('the nearest thing around the focus that is open closes first', (
    tester,
  ) async {
    final list = GlobalKey();
    final field = FocusNode();
    addTearDown(field.dispose);
    final (inRow, aroundList) = (_Overlay(), _Overlay());
    final detail = _Dismiss(isOpen: true, takesKey: true);
    var forwarded = 0;
    await tester.pumpWidget(
      Actions(
        actions: {MzDismissIntent: detail},
        child: Actions(
          actions: {DismissIntent: aroundList},
          child: SizedBox(
            key: list,
            child: Actions(
              actions: {
                MzDismissIntent: _Dismiss(isOpen: false, takesKey: true),
              },
              child: Actions(
                actions: {DismissIntent: inRow},
                child: Actions(
                  actions: {
                    DismissIntent: CallbackAction<DismissIntent>(
                      onInvoke: (_) => forwarded++,
                    ),
                  },
                  child: Focus(focusNode: field, child: const SizedBox()),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final context = list.currentContext!;
    (bool?, bool) state() => (
      MzDismissIntent.takesKey(context),
      MzDismissIntent.isOpenInside(context),
    );

    // Without the focus inside, what is open there is not in the way.
    expect(state(), (null, false));
    field.requestFocus();
    await tester.pump();
    expect(state(), (true, true));
    expect(MzDismissIntent.dismiss(context), isTrue);
    expect((inRow.isOpen, aroundList.isOpen), (false, true));

    // The menu or dialog around the list waits for the selection of the list,
    // and hides the detail beside it.
    expect(state(), (null, false));
    expect(MzDismissIntent.dismiss(context), isFalse);
    expect((aroundList.isOpen, detail.calls), (true, 0));

    aroundList.isOpen = false;
    expect(state(), (true, false));
    expect(MzDismissIntent.dismiss(context), isTrue);
    expect((detail.calls, forwarded), (1, 0));
  });

  testWidgets('a dialog that only its buttons close covers what is behind it', (
    tester,
  ) async {
    final detail = _Dismiss(isOpen: true, takesKey: true);
    for (final barrierDismissible in [true, false]) {
      final page = GlobalKey();
      final list = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Actions(
            actions: {MzDismissIntent: detail},
            child: Navigator(
              key: ValueKey(barrierDismissible),
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (_, _, _) => SizedBox(key: page),
              ),
            ),
          ),
        ),
      );
      expect(MzDismissIntent.takesKey(page.currentContext!), isTrue);
      Navigator.of(page.currentContext!)
          .push(
            RawDialogRoute<void>(
              barrierDismissible: barrierDismissible,
              barrierLabel: 'close',
              pageBuilder: (_, _, _) => SizedBox(key: list),
            ),
          )
          .ignore();
      await tester.pumpAndSettle();
      final context = list.currentContext!;
      expect(MzDismissIntent.takesKey(context), isNull);
      expect(MzDismissIntent.dismiss(context), isFalse);
    }
    expect(detail.calls, 0);
  });

  testWidgets('an overlay in a dialog that is closed covers nothing', (
    tester,
  ) async {
    final detail = _Dismiss(isOpen: true, takesKey: true);
    final page = GlobalKey();
    final list = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (_, _, _) => SizedBox(key: page),
          ),
        ),
      ),
    );
    Navigator.of(page.currentContext!)
        .push(
          RawDialogRoute<void>(
            barrierDismissible: false,
            pageBuilder: (_, _, _) => Actions(
              actions: {MzDismissIntent: detail},
              child: Actions(
                actions: {DismissIntent: _Overlay()..isOpen = false},
                child: Focus(autofocus: true, child: SizedBox(key: list)),
              ),
            ),
          ),
        )
        .ignore();
    await tester.pumpAndSettle();
    expect(MzDismissIntent.takesKey(list.currentContext!), isTrue);
    expect(MzDismissIntent.dismiss(list.currentContext!), isTrue);
    expect(detail.calls, 1);
  });

  testWidgets('what leaves the key to the widgets around is not closed', (
    tester,
  ) async {
    final list = GlobalKey();
    final page = _Dismiss(isOpen: true, takesKey: false);
    await tester.pumpWidget(
      Actions(
        actions: {MzDismissIntent: page},
        child: SizedBox(key: list),
      ),
    );
    expect(MzDismissIntent.dismiss(list.currentContext!), isFalse);
    expect(page.calls, 0);
  });
}
