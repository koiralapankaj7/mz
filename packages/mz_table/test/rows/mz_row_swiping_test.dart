import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_table_row_shape.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  group('mz row swiping', () {
    final pressed = <String>[];
    setUp(pressed.clear);

    MzRowSwiping swipe({bool Function(int index)? canSwipe}) => MzRowSwiping(
      canSwipe: canSwipe,
      start: [
        MzSwipeAction(
          label: 'Pin',
          icon: Icons.push_pin,
          onPressed: (i) => pressed.add('pin $i'),
        ),
      ],
      end: [
        MzSwipeAction(label: 'Edit', onPressed: (i) => pressed.add('edit $i')),
        MzSwipeAction(
          label: 'Delete',
          destructive: true,
          onPressed: (i) => pressed.add('delete $i'),
        ),
      ],
    );

    Future<void> pump(
      WidgetTester tester, {
      double columnWidth = 100,
      MzRowSwiping? rowSwiping,
      TextDirection direction = TextDirection.ltr,
      int? disabled,
      double width = 300,
      bool swiping = true,
      MzSwipeActionsBuilder? strip,
    }) => pumpApp(
      tester,
      direction: direction,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          height: 400,
          child: MzTableTheme(
            data: const MzTableThemeData(
              swipeActionTheme: MzSwipeActionThemeData(
                destructiveColor: _destructive,
              ),
            ),
            child: MzTableSlots(
              swipeActionsBuilder: strip,
              child: MzTable.builder(
                rowCount: 5,
                rowKey: (i) => i,
                indexOfRowKey: (key) => key as int,
                itemExtent: 40,
                columns: [
                  for (final id in ['a', 'b'])
                    MzColumn(
                      id: id,
                      width: MzColumnWidth.fixed(columnWidth),
                      text: (i) => '$id$i',
                    ),
                ],
                style: disabled == null
                    ? null
                    : MzTableStyle(
                        row: (i) => i == disabled
                            ? const MzRowStyle(enabled: false)
                            : null,
                      ),
                rowSwiping: swiping ? rowSwiping ?? swipe() : null,
              ),
            ),
          ),
        ),
      ),
    );

    RenderMzTableRow row(WidgetTester tester, int i) => rowsOf(
      tester,
      role: MzTableRowRole.data,
    ).firstWhere((r) => r.index == i);

    // The row's own node carries the actions (a table's children are rows).
    Finder rowWidget(int i) => find.byWidgetPredicate(
      (w) =>
          w is RawMzTableRow && w.role == MzTableRowRole.data && w.index == i,
    );

    double rowLeft(WidgetTester tester, int i) =>
        row(tester, i).localToGlobal(Offset.zero).dx;

    Offset rowAt(WidgetTester tester, int i, double dx) =>
        row(tester, i).localToGlobal(Offset.zero) + Offset(dx, 20);

    // The rows sit in the table's vertical scroll view, so a swipe shares
    // its gesture arena and starts after the touch slop: the drags go 20 px
    // further to make up for it.
    Future<void> drag(
      WidgetTester tester,
      int i,
      double dx, {
      PointerDeviceKind kind = PointerDeviceKind.touch,
    }) async {
      // A slow drag in steps, so it ends without fling velocity.
      final gesture = await tester.startGesture(
        Offset(150, rowAt(tester, i, 0).dy),
        kind: kind,
      );
      for (var step = 0; step < 10; step++) {
        await gesture.moveBy(Offset(dx / 10, 0));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await gesture.up();
      await tester.pumpAndSettle();
    }

    testWidgets('dragging toward the start reveals the end actions', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Edit'), findsNothing);
      await drag(tester, 1, -120);
      // Two 80 px actions: the row rests 160 px to the left.
      expect(rowLeft(tester, 1), -160);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      final delete = tester.widget<ColoredBox>(
        find
            .ancestor(
              of: find.text('Delete'),
              matching: find.byType(ColoredBox),
            )
            .first,
      );
      expect(delete.color, _destructive);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(pressed, ['delete 1']);
      expect(rowLeft(tester, 1), 0);
      expect(find.text('Delete'), findsNothing);
    });

    testWidgets('dragging toward the end reveals the start actions', (
      tester,
    ) async {
      await pump(tester);
      await drag(tester, 2, 80);
      expect(rowLeft(tester, 2), 80);
      expect(find.text('Pin'), findsOneWidget);
      expect(find.byIcon(Icons.push_pin), findsOneWidget);
      // A tap on the open row closes it without running an action.
      await tester.tapAt(rowAt(tester, 2, 150));
      await tester.pumpAndSettle();
      expect(rowLeft(tester, 2), 0);
      expect(pressed, isEmpty);
    });

    testWidgets('a short slow drag springs back', (tester) async {
      await pump(tester);
      await drag(tester, 1, -30);
      expect(rowLeft(tester, 1), 0);
    });

    testWidgets('opening a row closes the open one', (tester) async {
      await pump(tester);
      await drag(tester, 1, -120);
      expect(rowLeft(tester, 1), -160);
      await drag(tester, 3, 80);
      expect(rowLeft(tester, 3), 80);
      expect(rowLeft(tester, 1), 0);
    });

    testWidgets('mouse drags never swipe', (tester) async {
      await pump(tester);
      await drag(tester, 1, -120, kind: PointerDeviceKind.mouse);
      expect(rowLeft(tester, 1), 0);
      expect(find.text('Edit'), findsNothing);
    });

    testWidgets('mouse drags swipe when supportedDevices includes mouse', (
      tester,
    ) async {
      await pump(
        tester,
        rowSwiping: MzRowSwiping(
          start: [MzSwipeAction(label: 'Pin', onPressed: (_) {})],
          end: [MzSwipeAction(label: 'Edit', onPressed: (_) {})],
          supportedDevices: const {
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
          },
        ),
      );
      await drag(tester, 1, -120, kind: PointerDeviceKind.mouse);
      expect(rowLeft(tester, 1), -80);
      expect(find.text('Edit'), findsOneWidget);
    });

    testWidgets('rows do not swipe while the table scrolls horizontally', (
      tester,
    ) async {
      await pump(tester, columnWidth: 200);
      await drag(tester, 1, -120);
      expect(find.text('Edit'), findsNothing);
      expect(rowLeft(tester, 1), 0);
    });

    testWidgets('whether rows swipe follows the table width', (tester) async {
      // 400 px of columns in 300: no swipe; then in 500 they fit.
      await pump(tester, columnWidth: 200);
      await pump(tester, columnWidth: 200, width: 500);
      await tester.pumpAndSettle();
      await drag(tester, 1, -120);
      expect(find.text('Edit'), findsOneWidget);
      // A tap on the open row's shown part closes it.
      await tester.tapAt(Offset(50, rowAt(tester, 1, 0).dy));
      await tester.pumpAndSettle();
      expect(rowLeft(tester, 1), 0);
      // Narrow again: the drag scrolls the table, no row swipes.
      await pump(tester, columnWidth: 200);
      await tester.pumpAndSettle();
      await drag(tester, 2, -120);
      expect(find.text('Edit'), findsNothing);
      expect(rowLeft(tester, 2), lessThanOrEqualTo(0));
      expect(find.byType(MzTableRowShape), findsWidgets);
    });

    testWidgets('canSwipe leaves rows without actions', (tester) async {
      await pump(tester, rowSwiping: swipe(canSwipe: (i) => i.isEven));
      await drag(tester, 1, -120);
      expect(find.text('Edit'), findsNothing);
      await drag(tester, 2, -120);
      expect(find.text('Edit'), findsOneWidget);
    });

    testWidgets('right-to-left rows mirror the drag', (tester) async {
      await pump(tester, direction: TextDirection.rtl);
      await drag(tester, 1, -80);
      expect(find.text('Pin'), findsOneWidget);
      expect(rowLeft(tester, 1), -80);
    });

    testWidgets('actions are semantics actions of their rows', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester);
      final node = tester.getSemantics(rowWidget(4));
      final ids = node.getSemanticsData().customSemanticsActionIds!;
      final labels = [
        for (final id in ids) CustomSemanticsAction.getAction(id)!.label,
      ];
      expect(labels, ['Pin', 'Edit', 'Delete']);
      node.owner!.performAction(node.id, SemanticsAction.customAction, ids[1]);
      expect(pressed, ['edit 4']);
      handle.dispose();
    });

    testWidgets('actions sharing a label stay separate semantics actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        rowSwiping: MzRowSwiping(
          start: [
            MzSwipeAction(
              label: 'Move',
              onPressed: (i) => pressed.add('up $i'),
            ),
          ],
          end: [
            MzSwipeAction(
              label: 'Move',
              onPressed: (i) => pressed.add('down $i'),
            ),
            MzSwipeAction(
              label: 'Move',
              onPressed: (i) => pressed.add('away $i'),
            ),
          ],
        ),
      );
      final node = tester.getSemantics(rowWidget(2));
      final ids = node.getSemanticsData().customSemanticsActionIds!;
      final labels = [
        for (final id in ids) CustomSemanticsAction.getAction(id)!.label,
      ];
      expect(labels, ['Move', 'Move (2)', 'Move (3)']);
      for (final id in ids) {
        node.owner!.performAction(node.id, SemanticsAction.customAction, id);
      }
      expect(pressed, ['up 2', 'down 2', 'away 2']);
      handle.dispose();
    });

    testWidgets('a disabled row does not swipe', (tester) async {
      await pump(tester, disabled: 1);
      await drag(tester, 1, -120);
      expect(find.text('Edit'), findsNothing);
      await drag(tester, 2, -120);
      expect(find.text('Edit'), findsOneWidget);
    });

    testWidgets('open swipe strip closes when vertically scrolling', (
      tester,
    ) async {
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              rowCount: 30,
              rowKey: (i) => i,
              indexOfRowKey: (key) => key as int,
              itemExtent: 40,
              columns: [
                for (final id in ['a', 'b'])
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => '$id$i',
                  ),
              ],
              rowSwiping: swipe(),
            ),
          ),
        ),
      );
      await drag(tester, 1, -120);
      expect(rowLeft(tester, 1), -160);
      expect(find.text('Edit'), findsOneWidget);

      // Vertically scroll the table: the open swipe strip animates closed.
      final scrollable = tester
          .stateList<ScrollableState>(find.byType(Scrollable))
          .firstWhere(
            (s) => axisDirectionToAxis(s.axisDirection) == Axis.vertical,
          );
      scrollable.position.jumpTo(40);
      await tester.pumpAndSettle();
      expect(rowLeft(tester, 1), 0);
      expect(find.text('Edit'), findsNothing);
    });

    testWidgets(
      'flipping Directionality (LTR <-> RTL) while swipe strip is open closes '
      'it instead of showing opposite side actions',
      (tester) async {
        var dir = TextDirection.ltr;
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
                        width: 300,
                        height: 400,
                        child: MzTable.builder(
                          rowCount: 5,
                          rowKey: (i) => i,
                          indexOfRowKey: (key) => key as int,
                          itemExtent: 40,
                          columns: [
                            for (final id in ['a', 'b'])
                              MzColumn(
                                id: id,
                                width: const MzColumnWidth.fixed(100),
                                text: (i) => '$id$i',
                              ),
                          ],
                          rowSwiping: swipe(),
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
        // Swipe open end actions (Edit / Delete) in LTR.
        await drag(tester, 1, -120);
        expect(rowLeft(tester, 1), -160);
        expect(find.text('Edit'), findsOneWidget);
        expect(find.text('Pin'), findsNothing);

        // Flip to RTL: strip must close cleanly, not mutate into start (Pin).
        rebuild(() => dir = TextDirection.rtl);
        await tester.pumpAndSettle();
        expect(rowLeft(tester, 1), 0);
        expect(find.text('Pin'), findsNothing);
        expect(find.text('Edit'), findsNothing);
        expect(find.text('Delete'), findsNothing);
      },
    );

    test('actions lists every action for a context menu (M6)', () {
      expect(
        [for (final a in swipe().actions) a.label],
        ['Pin', 'Edit', 'Delete'],
      );
    });

    test('the swipe theme merges and interpolates', () {
      const a = MzSwipeActionThemeData(color: Color(0xFF000000));
      const b = MzSwipeActionThemeData(actionWidth: 100);
      expect(
        a.merge(b),
        const MzSwipeActionThemeData(
          color: Color(0xFF000000),
          actionWidth: 100,
        ),
      );
      expect(MzSwipeActionThemeData.lerp(a, b, 0), a);
      expect(MzSwipeActionThemeData.lerp(a, b, 1), b);
    });

    testWidgets('turning swiping on or off keeps the rows (the fixed row '
        'shape)', (tester) async {
      await pump(tester, swiping: false);
      final before = rowsOf(tester, role: MzTableRowRole.data).toSet();
      expect(before, isNotEmpty);
      await pump(tester);
      await drag(tester, 1, -120);
      expect(find.text('Edit'), findsOneWidget);
      // Off while a row is open: it is at rest at once, and no row mounted
      // again.
      await pump(tester, swiping: false);
      expect(find.text('Edit'), findsNothing);
      expect(rowLeft(tester, 1), 0);
      await pump(tester);
      await pump(tester, swiping: false);
      expect(rowsOf(tester, role: MzTableRowRole.data).toSet(), before);
      await drag(tester, 1, -120);
      expect(find.text('Edit'), findsNothing, reason: 'no swipe while off');
    });

    testWidgets('cost: a swipe builds only its own row', (tester) async {
      await pump(tester);
      final gesture = await tester.startGesture(
        Offset(150, rowAt(tester, 1, 0).dy),
      );
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      final p = await measureFrame(
        tester,
        () => gesture.moveBy(const Offset(-20, 0)),
        rows: tableRows,
      );
      // The row moves by a transform: no table row builds or lays out.
      expect(p.rowBuilds, 0);
      expect(p.rowLayouts, 0);
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('the slots in scope build the action strip', (tester) async {
      MzSwipeActionsDetails? shown;
      await pump(
        tester,
        strip: (context, details) {
          shown = details;
          return Row(
            children: [
              for (final (i, action) in details.actions.indexed)
                Expanded(
                  child: GestureDetector(
                    onTap: () => details.perform(i),
                    child: Text('own ${action.label}'),
                  ),
                ),
            ],
          );
        },
      );
      await drag(tester, 1, -120);
      expect(shown!.side, MzSwipeSide.end);
      expect(shown!.actionWidth, 80);
      expect(shown!.theme?.destructiveColor, _destructive);
      expect(find.text('Edit'), findsNothing);
      // Two 80 px actions: the strip is 160 wide, the row rests there.
      expect(rowLeft(tester, 1), -160);
      await tester.tap(find.text('own Delete'));
      await tester.pumpAndSettle();
      expect(pressed, ['delete 1']);
      expect(rowLeft(tester, 1), 0);
    });
  });

  group('cost', () {
    var strips = 0;
    var cells = 0;
    setUp(() => strips = cells = 0);

    Future<void> pump(WidgetTester tester) => pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          height: 400,
          child: MzTable.builder(
            rowCount: 5,
            rowKey: (i) => i,
            indexOfRowKey: (key) => key as int,
            itemExtent: 40,
            columns: [
              for (final id in ['a', 'b'])
                MzColumn(
                  id: id,
                  width: const MzColumnWidth.fixed(100),
                  cellBuilder: (_, cell) {
                    cells++;
                    return Text('$id${cell.row}');
                  },
                ),
            ],
            rowSwiping: MzRowSwiping(
              end: [
                MzSwipeAction(label: 'Edit', onPressed: (_) {}),
                MzSwipeAction(label: 'Delete', onPressed: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );

    Offset rowTopLeft(WidgetTester tester, int i) => rowsOf(
      tester,
      role: MzTableRowRole.data,
    ).firstWhere((r) => r.index == i).localToGlobal(Offset.zero);

    /// Counts the strip's builds (its 'Edit' label's) while [run] runs.
    Future<T> countingStrips<T>(Future<T> Function() run) async {
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget case Text(data: 'Edit')) strips++;
        previous?.call(element, builtOnce);
      };
      try {
        return await run();
      } finally {
        debugOnRebuildDirtyWidget = previous;
      }
    }

    testWidgets('a sliding row builds its strip once, not per frame', (
      tester,
    ) async {
      await pump(tester);
      strips = cells = 0;
      // A touch drag.
      var frames = await countingStrips(() async {
        final gesture = await tester.startGesture(
          rowTopLeft(tester, 1) + const Offset(150, 20),
        );
        var frames = 0;
        for (var step = 0; step < 12; step++) {
          await gesture.moveBy(const Offset(-10, 0));
          await tester.pump(const Duration(milliseconds: 16));
          frames++;
        }
        await gesture.up();
        return frames + await tester.pumpAndSettle();
      });
      expect(rowTopLeft(tester, 1).dx, -160);
      // ignore: avoid_print, the numbers are the result
      print('open: $frames frames, $strips strip builds, $cells cell builds');
      expect(strips, 1, reason: 'built when the strip first shows');
      expect(frames, lessThanOrEqualTo(15), reason: 'the drag and the settle');
      expect(cells, 0);

      // Closing slides back without building the strip.
      strips = 0;
      frames = await countingStrips(() async {
        await tester.tapAt(rowTopLeft(tester, 1) + const Offset(250, 20));
        return tester.pumpAndSettle();
      });
      expect(rowTopLeft(tester, 1).dx, 0);
      // ignore: avoid_print, the numbers are the result
      print('close: $frames frames, $strips strip builds, $cells cell builds');
      expect(frames, lessThanOrEqualTo(3), reason: 'the slide back');
      expect(strips, 0);
      expect(cells, 0);
      expect(find.text('Edit'), findsNothing);
    });

    test(
      'MzSwipeAction, MzRowSwiping, MzSwipeActionThemeData value semantics',
      () {
        void act(int _) {}
        final a1 = MzSwipeAction(
          label: 'Edit',
          onPressed: act,
          icon: Icons.edit,
          destructive: true,
          color: const Color(0xFF111111),
          foregroundColor: const Color(0xFFFFFFFF),
        );
        final a2 = MzSwipeAction(
          label: 'Edit',
          onPressed: act,
          icon: Icons.edit,
          destructive: true,
          color: const Color(0xFF111111),
          foregroundColor: const Color(0xFFFFFFFF),
        );
        expect(a1, a2);
        expect(a1.hashCode, a2.hashCode);

        bool can(int _) => true;
        final s1 = MzRowSwiping(start: [a1], end: [a2], canSwipe: can);
        final s2 = MzRowSwiping(start: [a1], end: [a2], canSwipe: can);
        expect(s1, s2);
        expect(s1.hashCode, s2.hashCode);
        expect(s1.toDiagnosticsNode().toStringDeep(), contains('canSwipe'));

        const t1 = MzSwipeActionThemeData(
          color: Color(0xFF112233),
          foregroundColor: Color(0xFFFFFFFF),
          destructiveColor: Color(0xFFFF0000),
          actionWidth: 80,
          textStyle: TextStyle(fontSize: 12),
        );
        final t2 = t1.copyWith(actionWidth: 100);
        expect(t2.actionWidth, 100);
        expect(t1.merge(t2), t2);
        expect(t1.hashCode, isNot(t2.hashCode));
        expect(MzSwipeActionThemeData.lerp(t1, null, 0.2), t1);
        expect(MzSwipeActionThemeData.lerp(null, t2, 0.8), t2);
        expect(MzSwipeActionThemeData.lerp(t1, t2, 0.5)?.actionWidth, 90);
        final diag = t1.toDiagnosticsNode().toStringDeep();
        expect(diag, contains('destructiveColor'));
        expect(diag, contains('actionWidth'));
      },
    );

    testWidgets('destructive and primary swipe actions meet WCAG AA (>= 4.5:1) '
        'contrast across Cupertino Dark/Light and Material Dark/Light', (
      tester,
    ) async {
      double contrastRatio(Color a, Color b) {
        final l1 = a.computeLuminance();
        final l2 = b.computeLuminance();
        return l1 > l2 ? (l1 + 0.05) / (l2 + 0.05) : (l2 + 0.05) / (l1 + 0.05);
      }

      Widget buildTable() => Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          height: 240,
          child: MzTable.builder(
            rowCount: 4,
            rowKey: (i) => i,
            itemExtent: 40,
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(100),
                text: (i) => 'a$i',
              ),
              MzColumn(
                id: 'b',
                width: const MzColumnWidth.fixed(100),
                text: (i) => 'b$i',
              ),
            ],
            rowSwiping: MzRowSwiping(
              end: [
                MzSwipeAction(label: 'Edit', onPressed: (_) {}),
                MzSwipeAction(
                  label: 'Delete',
                  destructive: true,
                  onPressed: (_) {},
                ),
              ],
            ),
          ),
        ),
      );

      final hosts = <(String, Widget)>[
        (
          'Cupertino Dark',
          CupertinoApp(
            theme: const CupertinoThemeData(brightness: Brightness.dark),
            home: buildTable(),
          ),
        ),
        (
          'Cupertino Light',
          CupertinoApp(
            theme: const CupertinoThemeData(brightness: Brightness.light),
            home: buildTable(),
          ),
        ),
        (
          'Material Light',
          MaterialApp(
            theme: ThemeData.light(),
            home: Material(child: buildTable()),
          ),
        ),
        (
          'Material Dark',
          MaterialApp(
            theme: ThemeData.dark(),
            home: Material(child: buildTable()),
          ),
        ),
      ];

      for (final (name, host) in hosts) {
        await tester.pumpWidget(host);
        await tester.pumpAndSettle();
        final row1 = rowsOf(
          tester,
          role: MzTableRowRole.data,
        ).firstWhere((r) => r.index == 1);
        final gesture = await tester.startGesture(
          row1.localToGlobal(const Offset(150, 20)),
        );
        for (var step = 0; step < 10; step++) {
          await gesture.moveBy(const Offset(-12, 0));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await gesture.up();
        await tester.pumpAndSettle();
        for (final label in const ['Edit', 'Delete']) {
          final text = tester.widget<Text>(find.text(label));
          final box = tester.widget<ColoredBox>(
            find
                .ancestor(
                  of: find.text(label),
                  matching: find.byType(ColoredBox),
                )
                .first,
          );
          final fg = text.style!.color!;
          final bg = box.color;
          expect(
            contrastRatio(fg, bg),
            greaterThanOrEqualTo(4.5),
            reason: '$name "$label" swipe action contrast ($fg on $bg)',
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });
  });
}

// MzRowSwiping: a touch drag slides a row aside to reveal its actions
// (Dismissible-shaped), one row open at a time, only while the columns
// fit, never with the mouse; the actions are semantics actions of their
// row. Ported from the legacy mz_row_swiping_test (the theme slot is not
// in the new table: no MzTableSlots): the assertions kept, the setup the
// index API.

const _destructive = Color(0xFFB00020);
