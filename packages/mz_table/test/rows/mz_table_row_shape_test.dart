import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_table_row_shape.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

import '../support/table_harness.dart';

/// The key of row [i], which names it in the open row's notifier.
Key _at(int i) => ValueKey('k$i');

// MzTableRowShape, the fixed shape of every row: one widget and one box
// with any input on or off, the recognizers of the callbacks that are set
// (made by the box, as Slider's render object makes its own), primary
// taps, the press and its drag on one recognizer, the padding as the
// box's own property, and the swipe (a fling opens it at once, the shared
// open notifier closes it when another key opens, and a row that leaves
// the tree lets go of the open key).

Widget _shape({
  MzRowPointerCallback<TapDragUpDetails>? onTap,
  MzRowPointerCallback<TapUpDetails>? onSecondaryTap,
  MzRowPointerCallback<MzRowLongPress>? onLongPress,
  MzRowPointerCallback<PointerHoverEvent>? onHover,
  MzRowPointerCallback<PointerExitEvent>? onExit,
  MzRowPointerCallback<TapDragDownDetails>? onPress,
  MzRowPointerCallback<TapDragUpdateDetails>? onPressDrag,
  EdgeInsetsGeometry? padding,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: MzTableRowShape(
      onTap: onTap,
      onSecondaryTap: onSecondaryTap,
      onLongPress: onLongPress,
      onHover: onHover,
      onExit: onExit,
      onPress: onPress,
      onPressDrag: onPressDrag,
      padding: padding,
      child: const SizedBox(width: 200, height: 40, child: _Kept()),
    ),
  ),
);

RenderMzRowShape _box(WidgetTester tester) =>
    tester.renderObject(find.byType(MzTableRowShape));

/// The recognizers the box made for a pointer down on it.
Future<Set<Type>> _recognizers(WidgetTester tester) async {
  final gesture = await tester.startGesture(const Offset(10, 10));
  await gesture.up();
  await tester.pump(kDoubleTapTimeout);
  // The kind of each (the long press is the row's own subclass, which
  // tells its pointer's kind).
  return {
    for (final r in _box(tester).debugRecognizers)
      if (r is LongPressGestureRecognizer)
        LongPressGestureRecognizer
      else
        r.runtimeType,
  };
}

int _mounts = 0;

class _Kept extends StatefulWidget {
  const _Kept();

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> {
  @override
  void initState() {
    super.initState();
    _mounts++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

void main() {
  setUp(() => _mounts = 0);

  testWidgets('a row with no input has the same shape and no recognizer', (
    tester,
  ) async {
    await tester.pumpWidget(_shape());
    expect(await _recognizers(tester), isEmpty);
    expect(
      find.descendant(
        of: find.byType(MzTableRowShape),
        matching: find.byType(MouseRegion),
      ),
      findsNothing,
    );
    // No hover region either: the box is a mouse annotation only while it
    // hears the mouse come or leave.
    expect(_box(tester).validForMouseTracker, isFalse);
    await tester.pumpWidget(_shape(onExit: (_, _) {}));
    expect(_box(tester).validForMouseTracker, isTrue);
  });

  testWidgets('each callback brings its recognizer', (tester) async {
    await tester.pumpWidget(
      _shape(
        onTap: (_, _) {},
        onSecondaryTap: (_, _) {},
        onLongPress: (_, _) {},
      ),
    );
    expect(await _recognizers(tester), {
      TapAndPanGestureRecognizer,
      TapGestureRecognizer,
      LongPressGestureRecognizer,
    });
  });

  testWidgets('turning input on and off keeps the row State', (tester) async {
    await tester.pumpWidget(_shape());
    await tester.pumpWidget(_shape(onTap: (_, _) {}));
    await tester.pumpWidget(
      _shape(
        onTap: (_, _) {},
        onHover: (_, _) {},
        onLongPress: (_, _) {},
        onPress: (_, _) {},
        padding: const EdgeInsets.all(4),
      ),
    );
    await tester.pumpWidget(_shape());
    expect(_mounts, 1);
  });

  testWidgets('the primary tap takes the primary button only, counted', (
    tester,
  ) async {
    final taps = <int>[];
    final secondary = <Offset>[];
    await tester.pumpWidget(
      _shape(
        onTap: (_, d) => taps.add(d.consecutiveTapCount),
        onSecondaryTap: (_, d) => secondary.add(d.localPosition),
      ),
    );
    await tester.tapAt(const Offset(10, 10), buttons: kSecondaryButton);
    await tester.pump(kDoubleTapTimeout);
    expect(taps, isEmpty);
    expect(secondary, [const Offset(10, 10)]);
    await tester.tapAt(const Offset(10, 10));
    expect(taps, [1], reason: 'a single tap acts at once');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(10, 10));
    expect(taps, [1, 2]);
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('callbacks get the row context', (tester) async {
    BuildContext? row;
    await tester.pumpWidget(_shape(onTap: (context, _) => row = context));
    await tester.tapAt(const Offset(10, 10));
    expect(row?.widget, isA<MzTableRowShape>());
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('a press acts at once when nothing else takes the pointer; '
      'its drag follows the pointer', (tester) async {
    final presses = <Offset>[];
    final drags = <Offset>[];
    await tester.pumpWidget(
      _shape(
        onPress: (_, d) => presses.add(d.localPosition),
        onPressDrag: (_, d) => drags.add(d.globalPosition),
      ),
    );
    final mouse = await tester.startGesture(
      const Offset(10, 10),
      kind: PointerDeviceKind.mouse,
    );
    expect(presses, [const Offset(10, 10)]);
    await mouse.moveTo(const Offset(150, 30));
    expect(drags.last, const Offset(150, 30));
    await mouse.up();
    await tester.pump(kDoubleTapTimeout);
    expect(presses, hasLength(1));
  });

  testWidgets('the padding is the box’s own: the row sits inside it', (
    tester,
  ) async {
    await tester.pumpWidget(
      _shape(padding: const EdgeInsets.fromLTRB(10, 4, 6, 2)),
    );
    expect(tester.getSize(find.byType(MzTableRowShape)), const Size(216, 46));
    expect(tester.getTopLeft(find.byType(_Kept)), const Offset(10, 4));
    expect(find.byType(Padding), findsNothing);
  });

  group('the swipe', () {
    final pressed = <int>[];
    setUp(pressed.clear);

    final swiping = MzRowSwiping(
      end: [MzSwipeAction(label: 'Delete', onPressed: pressed.add)],
    );

    Widget rows(ValueNotifier<Key?> open, {int count = 2}) => MaterialApp(
      home: Column(
        children: [
          for (var i = 0; i < count; i++)
            SizedBox(
              height: 40,
              child: MzTableRowShape(
                swiping: swiping,
                index: i,
                key: _at(i),
                open: open,
                swipes: () => true,
                child: SizedBox.expand(key: ValueKey(i), child: Text('row $i')),
              ),
            ),
        ],
      ),
    );

    double left(WidgetTester tester, int i) =>
        tester.getTopLeft(find.byKey(ValueKey(i))).dx;

    testWidgets('a fling opens the row at once', (tester) async {
      final open = ValueNotifier<Key?>(null);
      addTearDown(open.dispose);
      await tester.pumpWidget(rows(open));
      await tester.fling(find.text('row 0'), const Offset(-60, 0), 1000);
      await tester.pumpAndSettle();
      expect(left(tester, 0), -80);
      expect(open.value, _at(0));
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(pressed, [0]);
      expect(open.value, isNull);
    });

    testWidgets('another key opening closes the row', (tester) async {
      final open = ValueNotifier<Key?>(null);
      addTearDown(open.dispose);
      await tester.pumpWidget(rows(open));
      await tester.fling(find.text('row 0'), const Offset(-60, 0), 1000);
      await tester.pumpAndSettle();
      open.value = _at(1);
      await tester.pumpAndSettle();
      expect(left(tester, 0), 0);
    });

    testWidgets('an open row that leaves lets go of its key', (tester) async {
      final open = ValueNotifier<Key?>(null);
      addTearDown(open.dispose);
      await tester.pumpWidget(rows(open));
      await tester.fling(find.text('row 1'), const Offset(-60, 0), 1000);
      await tester.pumpAndSettle();
      expect(open.value, _at(1));
      await tester.pumpWidget(rows(open, count: 1));
      expect(open.value, isNull);
    });
  });

  // Ported from the legacy hover sync (mz_cell_row_hover_sync_test): the
  // cell under a still mouse is an annotation of its own, so the mouse
  // tracker's check after the scroll's frame enters the new cell.
  testWidgets('the hovered cell follows a sideways scroll under a still '
      'mouse', (tester) async {
    final hovers = <Object?>[];
    final horizontal = ScrollController();
    addTearDown(horizontal.dispose);
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 3,
        horizontalDetails: ScrollableDetails.horizontal(controller: horizontal),
        gestures: MzTableGestures(
          onCellHover: (cell) => hovers.add(cell?.column),
        ),
        columns: [
          for (var i = 0; i < 10; i++)
            MzColumn(
              id: 'c$i',
              width: const MzColumnWidth.fixed(200),
              text: (r) => 'c$i$r',
            ),
        ],
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(590, 390));
    await tester.pump();
    final at = renderRow(tester, dataRow(0)).localToGlobal(const Offset(50, 5));
    await mouse.moveTo(at);
    await tester.pump();
    expect(hovers.whereType<Object>(), ['c0']);
    // c1 (200..400) is now at -100..100, under the mouse.
    horizontal.jumpTo(300);
    await tester.pump();
    await tester.pump();
    expect(hovers.whereType<Object>(), ['c0', 'c1']);
  });

  testWidgets(
    'row shape directional padding RTL flip, negative/NaN actionWidth, '
    'reduced-motion swipe disable/unmount, hover onto detail clears row hover, '
    'and intrinsics (#79, #82, #83, #84)',
    (tester) async {
      var dir = TextDirection.ltr;
      var swipingOn = true;
      var actionW = 80.0;
      MzTableVicinity? lastHover;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(disableAnimations: true),
                  child: Directionality(
                    textDirection: dir,
                    child: MzTableTheme(
                      data: MzTableThemeData(
                        swipeActionTheme: MzSwipeActionThemeData(
                          actionWidth: actionW,
                        ),
                      ),
                      child: SizedBox(
                        width: 400,
                        height: 300,
                        child: MzTable.builder(
                          rowCount: 3,
                          rowKey: (i) => i,
                          style: MzTableStyle(
                            row: (_) => const MzRowStyle(
                              padding: EdgeInsetsDirectional.only(start: 8),
                            ),
                          ),
                          gestures: MzTableGestures(
                            onCellHover: (v) => lastHover = v,
                            onRowDoubleTap: (_) => .forwarded,
                          ),
                          rowDetails: MzRowDetails(
                            expanded: const {0},
                            builder: (_, _) => const SizedBox(
                              height: 40,
                              child: Text('DetailPanel'),
                            ),
                          ),
                          rowSwiping: swipingOn
                              ? MzRowSwiping(
                                  end: [
                                    MzSwipeAction(
                                      label: 'Del',
                                      onPressed: (_) {},
                                    ),
                                  ],
                                )
                              : null,
                          columns: [
                            MzColumn(
                              id: 'a',
                              width: const MzColumnWidth.fixed(160),
                              text: (i) => 'r$i',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Intrinsics on RenderMzRowShape.
      final shapeRo = tester.renderObject<RenderBox>(
        find.byType(MzTableRowShape).first,
      );
      expect(shapeRo.getMinIntrinsicWidth(40), greaterThanOrEqualTo(0));
      expect(shapeRo.getMaxIntrinsicWidth(40), greaterThanOrEqualTo(0));
      expect(shapeRo.getMinIntrinsicHeight(400), greaterThanOrEqualTo(0));
      expect(shapeRo.getMaxIntrinsicHeight(400), greaterThanOrEqualTo(0));
      expect(
        shapeRo.getDryLayout(const BoxConstraints(maxWidth: 400)).height,
        greaterThan(0),
      );

      // Hover row 0, then move onto DetailPanel -> row hover clears (#84).
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await tester.pump();
      await mouse.moveTo(tester.getTopLeft(dataRow(0)) + const Offset(20, 15));
      await tester.pump();
      expect(lastHover?.row, 0);
      await mouse.moveTo(tester.getCenter(find.text('DetailPanel')));
      await tester.pump();
      expect(lastHover, isNull);

      // Double-tap row 1 exercises _doubleTap recognizer.
      final r1 = tester.getCenter(dataRow(1));
      await tester.tapAt(r1);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(r1);
      await tester.pumpAndSettle();

      // Touch swipe row 1 open, then flip LTR -> RTL mid-swipe (#83).
      final touch = await tester.startGesture(tester.getCenter(dataRow(1)));
      await touch.moveBy(const Offset(-60, 0));
      await touch.up();
      await tester.pumpAndSettle();

      rebuild(() => dir = TextDirection.rtl);
      await tester.pumpAndSettle();
      // Set NaN/negative actionWidth (#83).
      rebuild(() => actionW = double.nan);
      await tester.pumpAndSettle();
      rebuild(() => actionW = -20);
      await tester.pumpAndSettle();
      // Disable rowSwiping while reduced-motion is on (#79).
      rebuild(() => swipingOn = false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'RenderMzRowShape dryLayout, longPressDevices, and RTL flip while swiped',
    (tester) async {
      var dir = TextDirection.ltr;
      var devices = const <PointerDeviceKind>{PointerDeviceKind.touch};
      final open = ValueNotifier<Key?>(null);
      addTearDown(open.dispose);
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return Directionality(
                  textDirection: dir,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 320,
                      child: MzTableRowShape(
                        index: 0,
                        key: _at(0),
                        open: open,
                        swipes: () => true,
                        swiping: MzRowSwiping(
                          start: [
                            MzSwipeAction(label: 'Pin', onPressed: (_) {}),
                          ],
                          end: [MzSwipeAction(label: 'Del', onPressed: (_) {})],
                        ),
                        longPressDevices: devices,
                        onLongPress: (_, _) {},
                        detail: const SizedBox(height: 40),
                        child: const SizedBox(height: 44),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final box = tester.renderObject<RenderBox>(find.byType(MzTableRowShape));
      expect(box.getDryLayout(const BoxConstraints(maxWidth: 320)).height, 84);
      // Swipe right to reveal leading action, then flip dir & devices.
      await tester.drag(find.byType(MzTableRowShape), const Offset(80, 0));
      await tester.pumpAndSettle();
      rebuild(() {
        dir = TextDirection.rtl;
        devices = const <PointerDeviceKind>{PointerDeviceKind.mouse};
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('enabling swiping on update initializes motion cleanly', (
    tester,
  ) async {
    var swipingOn = true;
    final open = ValueNotifier<Key?>(null);
    addTearDown(open.dispose);
    late StateSetter rebuild;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTableRowShape(
                index: 0,
                key: _at(0),
                open: open,
                swipes: () => true,
                swiping: swipingOn
                    ? MzRowSwiping(
                        end: [MzSwipeAction(label: 'Del', onPressed: (_) {})],
                      )
                    : null,
                child: const SizedBox(width: 300, height: 44),
              );
            },
          ),
        ),
      ),
    );
    // Drag open so _swipe._x != 0, disable swiping while open, then re-enable
    // while _swipe is still animating back -> hits _MzRowSwipe.didUpdate.
    final drag = await tester.startGesture(const Offset(200, 22));
    await drag.moveBy(const Offset(-60, 0));
    await tester.pump();
    await drag.up();
    await tester.pump();
    rebuild(() => swipingOn = false);
    await tester.pump(const Duration(milliseconds: 10));
    rebuild(() => swipingOn = true);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'GlobalKey reparented out of MzTableRowShape exercises forgetChild',
    (tester) async {
      final sharedKey = GlobalKey();
      var inDetail = false;
      var stolenOut = false;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                final keyed = SizedBox(key: sharedKey, height: 30);
                return Column(
                  children: [
                    if (stolenOut) keyed,
                    MzTableRowShape(
                      index: 0,
                      key: _at(0),
                      detail: inDetail && !stolenOut ? keyed : null,
                      child: !inDetail && !stolenOut
                          ? keyed
                          : const SizedBox(height: 30),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      rebuild(() => inDetail = true);
      await tester.pump();
      // Steal GlobalKey out of MzTableRowShape -> exercises forgetChild.
      rebuild(() => stolenOut = true);
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'shrinking rowCount to 0 or removing dragged row mid-fill-handle-drag '
    'clears fill-drag state without firing onFill',
    (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final fills = <MzCellFill>[];
      var ids = [0, 1, 2, 3];
      var showTable = true;
      late StateSetter rebuild;

      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            if (!showTable) return const SizedBox.shrink();
            return MzTable.builder(
              rowCount: ids.length,
              rowKey: (i) => ids[i],
              indexOfRowKey: (k) {
                final idx = ids.indexOf(k as int);
                return idx < 0 ? null : idx;
              },
              controller: controller,
              itemExtent: 36,
              navigation: const MzTableNavigation.cells(),
              selection: const MzTableSelection.cells(),
              editing: MzTableEditing(onFill: fills.add, onEdit: (_) {}),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(100),
                  text: (r) => 'a${ids[r]}',
                ),
              ],
            );
          },
        ),
      );

      MzCellRange? fillPreviewValue() => MzTableScope.eventOf(
        tester.element(find.byType(MzTableRowShape).first),
      ).cursorMarks?.fillPreview?.value;

      // 1. Start fill drag on row 0 across rows 0..2, then shrink rowCount
      // to 0.
      var row0 = tester.allRenderObjects
          .whereType<RenderMzTableRow>()
          .firstWhere((r) => r.role == MzTableRowRole.data && r.index == 0);
      await tester.tapAt(row0.localToGlobal(const Offset(40, 18)));
      await tester.pump();
      const corner = Offset(98, 34);
      final globalCorner = row0.localToGlobal(corner);
      final drag1 = await tester.startGesture(globalCorner);
      await tester.pump();
      await drag1.moveTo(globalCorner + const Offset(0, 72));
      await tester.pump();
      expect(controller.client!.hasActiveDrag, isTrue);
      expect(fillPreviewValue(), isNotNull);

      // Capture the fillPreview listenable before all rows unmount.
      final preview = MzTableScope.eventOf(
        tester.element(find.byType(MzTableRowShape).first),
      ).cursorMarks!.fillPreview!;

      rebuild(() => ids = []);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(controller.client!.hasActiveDrag, isFalse);
      expect(preview.value, isNull);
      await drag1.up();
      await tester.pump();
      expect(fills, isEmpty);

      // 2. Restore rows, drag fill handle on row 0, then remove only row 0
      // (keyed) while other rows remain mounted.
      rebuild(() => ids = [0, 1, 2, 3]);
      await tester.pump();
      row0 = tester.allRenderObjects.whereType<RenderMzTableRow>().firstWhere(
        (r) => r.role == MzTableRowRole.data && r.index == 0,
      );
      await tester.tapAt(row0.localToGlobal(const Offset(40, 18)));
      await tester.pump();
      final drag2 = await tester.startGesture(row0.localToGlobal(corner));
      await tester.pump();
      await drag2.moveTo(row0.localToGlobal(corner) + const Offset(0, 72));
      await tester.pump();
      expect(controller.client!.hasActiveDrag, isTrue);
      expect(fillPreviewValue(), isNotNull);

      rebuild(() => ids = [1, 2, 3]);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(controller.client!.hasActiveDrag, isFalse);
      expect(fillPreviewValue(), isNull);
      await drag2.up();
      await tester.pump();
      expect(fills, isEmpty);

      // 3. Unmounting the whole table mid-fill-drag throws nothing.
      row0 = tester.allRenderObjects.whereType<RenderMzTableRow>().firstWhere(
        (r) => r.role == MzTableRowRole.data && r.index == 0,
      );
      await tester.tapAt(row0.localToGlobal(const Offset(40, 18)));
      await tester.pump();
      final drag3 = await tester.startGesture(row0.localToGlobal(corner));
      await tester.pump();
      await drag3.moveTo(row0.localToGlobal(corner) + const Offset(0, 36));
      await tester.pump();
      rebuild(() => showTable = false);
      await tester.pump();
      expect(tester.takeException(), isNull);
      await drag3.up();
      await tester.pump();
      expect(fills, isEmpty);
    },
  );

  testWidgets(
    'RenderMzRowShape visits row, swipe strip, and detail slots directly '
    'across attach, detach, and redepthChildren',
    (tester) async {
      final tableKey = GlobalKey();
      var wrapped = false;
      late StateSetter rebuild;
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            final table = SizedBox(
              key: tableKey,
              width: 320,
              height: 240,
              child: MzTable.builder(
                rowCount: 2,
                rowKey: (i) => i,
                itemExtent: 40,
                rowDetails: MzRowDetails(
                  expanded: const {0},
                  builder: (_, row) => SizedBox(
                    height: 30,
                    child: Text('Detail $row'),
                  ),
                ),
                rowSwiping: MzRowSwiping(
                  end: [MzSwipeAction(label: 'Del', onPressed: (_) {})],
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(80),
                    text: (i) => 'very long overflowing cell text value $i',
                  ),
                ],
              ),
            );
            return wrapped
                ? ColoredBox(color: const Color(0x00000000), child: table)
                : table;
          },
        ),
      );

      final row0 = renderRow(tester, dataRow(0));
      final shape0 = tester.allRenderObjects
          .whereType<RenderMzRowShape>()
          .firstWhere((s) => identical(s.row, row0));
      final children = <RenderObject>[];
      shape0.visitChildren(children.add);
      expect(children.length, greaterThanOrEqualTo(2));
      shape0.redepthChildren();

      // Also verify single-lookup RenderMzTableRow.isCutAt & cellRiseAtX.
      expect(row0.isCutAt('a'), isTrue);
      expect(row0.isCutAt('missing'), isFalse);
      expect(row0.cellRiseAtX(20), 0);

      // Reparent via GlobalKey exercises direct-loop detach + attach.
      rebuild(() => wrapped = true);
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
