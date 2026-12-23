import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

void main() {
  group('Gestures, expand/collapse, keyboard nav, RTL, and reparent', () {
    testWidgets('drag pans and Ctrl+wheel zooms around cursor focal point', (
      tester,
    ) async {
      final controller = MzHierarchyController(panOffset: const Offset(50, 50));
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 800,
            height: 600,
            child: MzHierarchyView<(String, String?)>(
              items: const <(String, String?)>[
                ('root', null),
                ('a', 'root'),
                ('b', 'root'),
              ],
              controller: controller,
              keyOf: (e) => e.$1,
              parentKeyOf: (e) => e.$2,
              nodeBuilder: (ctx, e, info) => Text(e.$1),
            ),
          ),
        ),
      );

      final beforePan = controller.panOffset;
      await tester.dragFrom(const Offset(400, 300), const Offset(80, -40));
      await tester.pump();
      expect(controller.panOffset.dx, closeTo(beforePan.dx + 80, 1.0));
      expect(controller.panOffset.dy, closeTo(beforePan.dy - 40, 1.0));

      // Regular wheel scroll pans.
      final panBeforeScroll = controller.panOffset;
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(300, 200)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 40)));
      await tester.pump();
      expect(controller.panOffset.dy, closeTo(panBeforeScroll.dy - 40, 1.0));

      // Ctrl + wheel zooms around cursor (300, 200) preserving world point!
      const cursor = Offset(300, 200);
      final worldBefore = controller.viewportToWorld(cursor);
      final scaleBefore = controller.zoomScale;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      expect(controller.zoomScale, greaterThan(scaleBefore));
      final worldAfter = controller.viewportToWorld(cursor);
      expect(worldAfter.dx, closeTo(worldBefore.dx, 0.5));
      expect(worldAfter.dy, closeTo(worldBefore.dy, 0.5));
    });

    testWidgets('uncontrolled expand/collapse respects initialExpandDepth', (
      tester,
    ) async {
      final toggled = <(String, bool)>[];
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 800,
            height: 600,
            child: MzHierarchyView<(String, String?)>(
              items: const <(String, String?)>[
                ('root', null),
                ('child', 'root'),
                ('grandchild', 'child'),
              ],
              initialExpandDepth: 1,
              onToggleExpand: (k, exp) => toggled.add((k, exp)),
              keyOf: (e) => e.$1,
              parentKeyOf: (e) => e.$2,
              nodeBuilder: (ctx, e, info) => Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(e.$1),
                  if (info.hasChildren)
                    MzHierarchyExpandToggle(
                      info: info,
                      child: Text('toggle-${e.$1}'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('root'), findsOneWidget);
      expect(find.text('child'), findsOneWidget);
      expect(find.text('grandchild'), findsNothing);

      // Expand 'child' -> 'grandchild' appears.
      await tester.tap(find.text('toggle-child'));
      await tester.pump();
      expect(find.text('grandchild'), findsOneWidget);
      expect(toggled, <(String, bool)>[('child', true)]);

      // Collapse 'root' -> both 'child' and 'grandchild' disappear.
      await tester.tap(find.text('toggle-root'));
      await tester.pump();
      expect(find.text('child'), findsNothing);
      expect(find.text('grandchild'), findsNothing);
      expect(toggled.last, ('root', false));
    });

    testWidgets('keyboard navigation traverses tree and zooms', (tester) async {
      final controller = MzHierarchyController();
      final focusNode = FocusNode();
      addTearDown(() {
        controller.dispose();
        focusNode.dispose();
      });

      final focusLog = <String?>[];
      final tapLog = <String>[];
      final toggleLog = <(String, bool)>[];

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 800,
            height: 600,
            child: MzHierarchyView<(String, String?)>(
              items: const <(String, String?)>[
                ('root', null),
                ('a', 'root'),
                ('b', 'root'),
                ('a1', 'a'),
              ],
              controller: controller,
              focusNode: focusNode,
              keyOf: (e) => e.$1,
              parentKeyOf: (e) => e.$2,
              onFocusChanged: focusLog.add,
              onNodeTap: (item, info) => tapLog.add(item.$1),
              onToggleExpand: (k, exp) => toggleLog.add((k, exp)),
              nodeBuilder: (ctx, e, info) => Text(e.$1),
            ),
          ),
        ),
      );

      focusNode.requestFocus();
      await tester.pump();

      // First arrow focuses root.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(focusLog.last, 'root');

      // ArrowDown moves to first child ('a').
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(focusLog.last, 'a');

      // ArrowRight moves to next sibling ('b').
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(focusLog.last, 'b');

      // ArrowLeft returns to 'a'.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(focusLog.last, 'a');

      // Enter activates 'a'.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(tapLog, <String>['a']);

      // Space toggles expand on 'a'.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(toggleLog, <(String, bool)>[('a', false)]);
      expect(find.text('a1'), findsNothing);

      // ArrowUp returns to 'root'.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(focusLog.last, 'root');

      // +, -, 0 zoom shortcuts.
      final baseScale = controller.zoomScale;
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pumpAndSettle();
      expect(controller.zoomScale, greaterThan(baseScale));

      final zoomedIn = controller.zoomScale;
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.pumpAndSettle();
      expect(controller.zoomScale, lessThan(zoomedIn));

      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pumpAndSettle();
      expect(controller.zoomScale, greaterThan(0));
    });

    testWidgets('RTL reverses visual sibling layout and keyboard arrows', (
      tester,
    ) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      final focusLog = <String?>[];

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: SizedBox(
            width: 800,
            height: 600,
            child: MzHierarchyView<(String, String?)>(
              items: const <(String, String?)>[
                ('root', null),
                ('first', 'root'),
                ('second', 'root'),
              ],
              focusNode: focusNode,
              keyOf: (e) => e.$1,
              parentKeyOf: (e) => e.$2,
              onFocusChanged: focusLog.add,
              nodeBuilder: (ctx, e, info) => Text(e.$1),
            ),
          ),
        ),
      );

      final firstCenter = tester.getCenter(find.text('first'));
      final secondCenter = tester.getCenter(find.text('second'));
      // In RTL, 'first' is to the right of 'second'.
      expect(firstCenter.dx, greaterThan(secondCenter.dx));

      focusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // root
      await tester.sendKeyEvent(
        LogicalKeyboardKey.arrowDown,
      ); // visually leftmost = second
      await tester.sendKeyEvent(
        LogicalKeyboardKey.arrowRight,
      ); // visually right = first
      await tester.pump();
      expect(focusLog, <String?>['root', 'second', 'first']);
    });

    testWidgets('drag-to-reparent emits intent and blocks descendant cycles', (
      tester,
    ) async {
      final reparents = <(String, String?)>[];

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 800,
            height: 600,
            child: MzHierarchyView<(String, String?)>(
              items: const <(String, String?)>[
                ('root', null),
                ('a', 'root'),
                ('b', 'root'),
                ('a1', 'a'),
              ],
              keyOf: (e) => e.$1,
              parentKeyOf: (e) => e.$2,
              onReparent: (dragged, target) => reparents.add((dragged, target)),
              nodeBuilder: (ctx, e, info) => DecoratedBox(
                decoration: BoxDecoration(
                  color: info.isDropTarget
                      ? const Color(0xFFDBEAFE)
                      : const Color(0xFFFFFFFF),
                ),
                child: Center(child: Text(e.$1)),
              ),
            ),
          ),
        ),
      );

      // Drag 'a1' onto 'b' -> valid reparent ('a1', 'b').
      final a1Pos = tester.getCenter(find.text('a1'));
      final bPos = tester.getCenter(find.text('b'));
      final g1 = await tester.startGesture(a1Pos);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await g1.moveTo(bPos);
      await tester.pump();
      await g1.up();
      await tester.pump();
      expect(reparents, <(String, String?)>[('a1', 'b')]);

      // Drag 'a' onto its own descendant 'a1' with NO canReparent filter:
      // cycle guard must reject 'a1' AND must NOT mistake it for empty canvas!
      reparents.clear();
      final aPos = tester.getCenter(find.text('a'));
      final a1Pos2 = tester.getCenter(find.text('a1'));
      final g2 = await tester.startGesture(aPos);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await g2.moveTo(a1Pos2);
      await tester.pump();
      await g2.up();
      await tester.pump();
      expect(reparents, isEmpty);

      // Drag 'a1' onto empty canvas -> promotes 'a1' to root ('a1', null).
      final g3 = await tester.startGesture(a1Pos2);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await g3.moveTo(const Offset(10, 10));
      await tester.pump();
      await g3.up();
      await tester.pump();
      expect(reparents, <(String, String?)>[('a1', null)]);
    });

    testWidgets('touch pinch zooms around focal midpoint', (tester) async {
      final controller = MzHierarchyController(
        panOffset: const Offset(100, 100),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 800,
            height: 600,
            child: MzHierarchyView<(String, String?)>(
              items: const <(String, String?)>[('r', null), ('a', 'r')],
              controller: controller,
              keyOf: (e) => e.$1,
              parentKeyOf: (e) => e.$2,
              nodeBuilder: (ctx, e, info) => Text(e.$1),
            ),
          ),
        ),
      );

      final p1 = await tester.startGesture(const Offset(350, 300));
      final p2 = await tester.startGesture(const Offset(450, 300));
      await tester.pump();
      // Spread pointers apart around midpoint (400, 300) -> zoom in.
      await p1.moveTo(const Offset(300, 300));
      await p2.moveTo(const Offset(500, 300));
      await tester.pump();
      await p1.up();
      await p2.up();
      await tester.pump();

      expect(controller.zoomScale, greaterThan(1.2));
    });

    testWidgets('controlled expandedKeys delegates state changes to parent', (
      tester,
    ) async {
      final intents = <(String, bool)>[];
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 800,
            height: 600,
            child: MzHierarchyView<(String, String?)>(
              items: const <(String, String?)>[('r', null), ('c', 'r')],
              expandedKeys: const <String>{'r'},
              onToggleExpand: (k, exp) => intents.add((k, exp)),
              keyOf: (e) => e.$1,
              parentKeyOf: (e) => e.$2,
              nodeBuilder: (ctx, e, info) => Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(e.$1),
                  if (info.hasChildren)
                    MzHierarchyExpandToggle(
                      info: info,
                      child: const Text('toggle-r'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('toggle-r'));
      await tester.pump();
      expect(intents, <(String, bool)>[('r', false)]);
      // Controlled mode does not collapse until parent passes updated set.
      expect(find.text('c'), findsOneWidget);
    });

    testWidgets('leftRight keyboard navigation follows horizontal axis', (
      tester,
    ) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      final focusLog = <String?>[];

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 800,
            height: 600,
            child: MzHierarchyView<(String, String?)>(
              items: const <(String, String?)>[
                ('root', null),
                ('top', 'root'),
                ('bottom', 'root'),
              ],
              orientation: MzHierarchyOrientation.leftRight,
              focusNode: focusNode,
              keyOf: (e) => e.$1,
              parentKeyOf: (e) => e.$2,
              onFocusChanged: focusLog.add,
              nodeBuilder: (ctx, e, info) => Text(e.$1),
            ),
          ),
        ),
      );

      focusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // root
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // first child
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // next sibling
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // prev sibling
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft); // parent
      await tester.pump();

      expect(focusLog, <String?>['root', 'top', 'bottom', 'top', 'root']);
    });
  });
}
