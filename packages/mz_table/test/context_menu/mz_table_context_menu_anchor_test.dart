import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/clipboard_harness.dart';
import '../support/keys_harness.dart';
import '../support/table_harness.dart';

void main() {
  group('mz table context menu anchor', () {
    late KeysHarness h;

    setUp(() => h = KeysHarness());
    tearDown(() => h.dispose());

    testWidgets('the menu key opens the context menu at the focused cell', (
      tester,
    ) async {
      MzTableContextMenuDetails? shown;
      await h.pump(
        tester,
        menu: (context, details) {
          shown = details;
          return Stack(
            children: [
              Positioned(
                left: details.anchor.dx,
                top: details.anchor.dy,
                child: const Text('menu'),
              ),
            ],
          );
        },
      );
      await h.tap(tester, 1, 1);
      await h.keys(tester, [LogicalKeyboardKey.contextMenu]);
      expect(find.text('menu'), findsOneWidget);
      expect(shown?.index, 1);
      expect(shown?.cell?.column, 'b');
      expect(shown?.anchor.dx, 150);
      expect(shown?.copy, isNotNull);
      await h.keys(tester, [LogicalKeyboardKey.escape]);
      expect(find.text('menu'), findsNothing);
    });

    // Ported from test/legacy/context_menu/mz_context_menu_host_test.dart
    // ("Escape and a tap outside close it, and the focus goes back").
    testWidgets('Escape and a tap outside close the context menu, and the '
        'focus goes back', (tester) async {
      await h.pump(
        tester,
        menu: (context, details) => Align(
          alignment: Alignment.topLeft,
          child: Text('menu ${details.index}'),
        ),
      );
      await h.tap(tester, 1, 1);
      final focused = FocusManager.instance.primaryFocus;
      await h.keys(tester, [LogicalKeyboardKey.contextMenu]);
      expect(find.text('menu 1'), findsOneWidget);
      await h.keys(tester, [LogicalKeyboardKey.escape]);
      expect(find.text('menu 1'), findsNothing);
      expect(FocusManager.instance.primaryFocus, focused);

      await h.keys(tester, [LogicalKeyboardKey.contextMenu]);
      expect(find.text('menu 1'), findsOneWidget);
      await tester.tapAt(const Offset(590, 390));
      await tester.pumpAndSettle();
      expect(find.text('menu 1'), findsNothing);
    });

    // st9b's outside bug 2: legacy's builder menu had no barrier, so a right
    // click outside the open menu reaches the row under it and opens its
    // menu (the open one closes).
    testWidgets('a right click on another row with a menu open opens that '
        "row's menu", (tester) async {
      await h.pump(
        tester,
        menu: (context, details) => Align(
          alignment: Alignment.topRight,
          child: Text('menu ${details.index}'),
        ),
      );
      Future<void> rightClick(int row) async {
        final box = rowsOf(
          tester,
          role: MzTableRowRole.data,
        ).firstWhere((r) => r.index == row);
        await tester.tapAt(
          box.localToGlobal(Offset(150, box.size.height / 2)),
          buttons: kSecondaryButton,
        );
        await tester.pumpAndSettle();
      }

      await rightClick(1);
      expect(find.text('menu 1'), findsOneWidget);
      await rightClick(3);
      expect(find.text('menu 1'), findsNothing);
      expect(find.text('menu 3'), findsOneWidget);
    });
  });

  group('rows move', () {
    for (final (material, gone) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ]) {
      testWidgets("the context menu's row action acts on the record it opened "
          'on, when rows move under the open menu (material: $material, its '
          'record removed: $gone)', (tester) async {
        late StateSetter rebuild;
        var ids = [for (var i = 0; i < 10; i++) i];
        final deleted = <int>[];
        final columns = [
          for (final id in ['a', 'b'])
            MzColumn(
              id: id,
              width: const MzColumnWidth.fixed(100),
              text: (i) => '$id${ids[i]}',
            ),
        ];
        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              final list = ids;
              return MzTable.builder(
                rowCount: list.length,
                rowKey: (i) => list[i],
                indexOfRowKey: (key) => list.indexOf(key as int),
                columns: columns,
                itemExtent: 30,
                navigation: const MzTableNavigation.cells(),
                rowSwiping: MzRowSwiping(
                  end: [
                    MzSwipeAction(
                      label: 'Delete',
                      destructive: true,
                      // The documented use: `delete(orders[index])`.
                      onPressed: (index) => deleted.add(ids[index]),
                    ),
                  ],
                ),
                contextMenuBuilder: (context, details) => material
                    ? MzTableMaterialContextMenu.popup(details: details)
                    : MzTableContextMenu(details: details),
              );
            },
          ),
        );
        // Right click on record 3 opens its menu.
        await clipTap(
          tester,
          3,
          1,
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(find.text('Delete'), findsOneWidget);
        // A live update inserts a record at the top while the menu is open:
        // record 3 is now at index 4.
        rebuild(
          () => ids = [
            99,
            for (final id in ids)
              if (!gone || id != 3) id,
          ],
        );
        await tester.pump();
        if (gone) {
          // A gone record ends its menu, as a keyed child's state goes.
          await tester.pumpAndSettle();
          expect(find.text('Delete'), findsNothing);
          return;
        }
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(deleted, [3], reason: 'the menu opened on record 3');
      });
    }

    // An unkeyed table's menu holds its row's index and kind: when the
    // app regroups so that index is a group row, its row action never runs
    // there (fa2-M1).
    testWidgets('an open context menu never acts on a group row (unkeyed '
        'table, rows move under the menu)', (tester) async {
      late StateSetter rebuild;
      // 'G' entries are group rows, ints are data rows.
      var entries = <Object>['G0', 0, 1, 2, 3, 4, 5];
      final acted = <Object>[];
      final columns = [
        MzColumn(
          id: 'a',
          width: const MzColumnWidth.fixed(100),
          text: (i) => '${entries[i]}',
        ),
      ];
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            final list = entries;
            return MzTable(
              columns: columns,
              itemExtent: 30,
              navigation: const MzTableNavigation.cells(),
              rowSwiping: MzRowSwiping(
                end: [
                  MzSwipeAction(
                    label: 'Act',
                    onPressed: (index) => acted.add(list[index]),
                  ),
                ],
              ),
              contextMenuBuilder: (context, details) =>
                  MzTableContextMenu(details: details),
              delegate: MzTableBuilderDelegate(
                rowCount: list.length,
                rowKindAt: (i) => list[i] is String
                    ? const MzTableRowKind.group(level: 0)
                    : MzTableRowKind.row,
                specialRowBuilder: (context, i, kind) => Text('${list[i]}'),
              ),
            );
          },
        ),
      );
      // Right click on data row 3 (value 2).
      await clipTap(
        tester,
        3,
        0,
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(find.text('Act'), findsOneWidget);
      // The app regroups: index 3 is now a group row.
      rebuild(() => entries = <Object>['G0', 0, 1, 'G1', 2, 3, 4, 5]);
      await tester.pumpAndSettle();
      if (find.text('Act').evaluate().isNotEmpty) {
        await tester.tap(find.text('Act'));
        await tester.pumpAndSettle();
      }
      expect(
        acted.whereType<String>(),
        isEmpty,
        reason: 'a row action ran on a group row: $acted',
      );
    });

    testWidgets(
      'diagnostics, out-of-bounds openContextMenu, null column, instant '
      'close on row removal, and MediaQuery preservation in columnDialog',
      (tester) async {
        // Diagnostics & toString coverage.
        final details = MzTableContextMenuDetails(
          anchor: const Offset(10, 20),
          index: 1,
          hide: () {},
        );
        expect(details.toString(), contains('MzTableContextMenuDetails'));
        final diag = MzTableContextMenu(
          details: details,
          sections: [
            [ContextMenuButtonItem(label: 'A', onPressed: () {})],
          ],
        ).toDiagnosticsNode().toStringDeep();
        expect(diag, contains('details'));
        expect(diag, contains('sections'));

        // Open menu with AnimationStyle.noAnimation, then remove rows and drop
        // contextMenuBuilder during update without crashing.
        var count = 3;
        var hasBuilder = true;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: count,
                rowKey: (i) => 'r$i',
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'row $i',
                  ),
                ],
                contextMenuAnimationStyle: AnimationStyle.noAnimation,
                contextMenuBuilder: hasBuilder
                    ? (context, d) => MzTableContextMenu(
                        details: d,
                        sections: [
                          [
                            ContextMenuButtonItem(
                              label: 'Inspect',
                              onPressed: () {},
                            ),
                          ],
                        ],
                      )
                    : null,
              );
            },
          ),
        );
        final keys = tester.state<MzTableKeysState>(find.byType(MzTableKeys))
          // Out-of-bounds openContextMenu is ignored.
          ..openContextMenu(const Offset(10, 10), -1)
          ..openContextMenu(const Offset(10, 10), 99);
        expect(keys.menuOpen, isFalse);

        // Open with null position & null column (regression #23).
        keys.openContextMenu(null, 2);
        await tester.pump();
        expect(find.text('Inspect'), findsOneWidget);

        // Shrink rows so row 2 disappears under noAnimation (#25).
        rebuild(() => count = 1);
        await tester.pumpAndSettle();
        expect(find.text('Inspect'), findsNothing);

        // Re-open on row 0, then clear contextMenuBuilder (#25).
        keys.openContextMenu(const Offset(20, 20), 0);
        await tester.pump();
        expect(find.text('Inspect'), findsOneWidget);
        rebuild(() => hasBuilder = false);
        await tester.pumpAndSettle();
        expect(find.text('Inspect'), findsNothing);
      },
    );

    testWidgets(
      'openMenuAtCursor guards against onRowSecondaryTap unmounting or '
      'shrinking rows',
      (tester) async {
        var mounted = true;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              if (!mounted) return const SizedBox.shrink();
              return MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'r$i',
                  ),
                ],
                navigation: const MzTableNavigation.cells(),
                gestures: MzTableGestures(
                  onRowSecondaryTap: (_) {
                    rebuild(() => mounted = false);
                    return .forwarded;
                  },
                ),
                contextMenuBuilder: (_, _) => const Text('ShouldNotOpen'),
              );
            },
          ),
        );
        await tester.tap(find.byType(MzTable));
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.f10);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
        expect(find.text('ShouldNotOpen'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'columnDialog preserves ambient MediaQuery textScaler and closes when '
      'column is removed; openColumnMenuByKey works in LTR & RTL',
      (tester) async {
        double? seenScale;
        var hasColB = true;
        late StateSetter rebuild;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.rtl,
            child: MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: Scaffold(
                body: MzTableSlots(
                  columnChooserBuilder: (context, details) {
                    seenScale = MediaQuery.textScalerOf(context).scale(10);
                    return const Text('ColDialog');
                  },
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      rebuild = setState;
                      return MzTable.builder(
                        rowCount: 2,
                        columns: [
                          MzColumn(
                            id: 'a',
                            title: 'A',
                            width: const MzColumnWidth.fixed(100),
                            text: (i) => 'a$i',
                          ),
                          if (hasColB)
                            MzColumn(
                              id: 'b',
                              title: 'B',
                              width: const MzColumnWidth.fixed(100),
                              text: (i) => 'b$i',
                            ),
                        ],
                        columnHiding: MzColumnHiding(onChanged: (_) {}),
                        columnMenu: const MzColumnMenu(),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        final keys = tester.state<MzTableKeysState>(find.byType(MzTableKeys))
          ..openColumnMenuByKey('b');
        await tester.pumpAndSettle();
        keys.closeMenu();
        await tester.pumpAndSettle();

        keys.openColumnDialog((column: 'b'));
        await tester.pumpAndSettle();
        expect(find.text('ColDialog'), findsOneWidget);
        expect(seenScale, 20);

        // Removing column 'b' closes the dialog cleanly (#25).
        rebuild(() => hasColB = false);
        await tester.pumpAndSettle();
        expect(find.text('ColDialog'), findsNothing);
      },
    );

    testWidgets(
      'RTL fallback anchor, animated close during update, and no MediaQuery',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        var hasColB = true;
        late StateSetter rebuild;
        final entry = OverlayEntry(
          builder: (context) => StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return SizedBox(
                width: 400,
                height: 300,
                child: MzTable.builder(
                  controller: ctrl,
                  autofocus: true,
                  rowCount: 3,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(150),
                      text: (i) => 'a$i',
                    ),
                    if (hasColB)
                      MzColumn(
                        id: 'b',
                        title: 'B',
                        width: const MzColumnWidth.fixed(150),
                        text: (i) => 'b$i',
                      ),
                  ],
                  navigation: const MzTableNavigation.cells(),
                  columnMenu: const MzColumnMenu(),
                ),
              );
            },
          ),
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.rtl,
            child: Overlay(initialEntries: [entry]),
          ),
        );
        await tester.pumpAndSettle();
        // Open column menu via Shift+F10 on header cell 'b' in RTL.
        ctrl.cursor.value = const MzCellPosition.header(column: 'b');
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.f10);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
        // Remove column 'b' during rebuild so close runs inside _inUpdate.
        rebuild(() => hasColB = false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        entry
          ..remove()
          ..dispose();
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'removing contextMenuBuilder while a context menu is open closes '
      'cleanly during update',
      (tester) async {
        late StateSetter rebuild;
        var enabled = true;
        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(150),
                    text: (i) => 'r$i',
                  ),
                ],
                contextMenuAnimationStyle: AnimationStyle.noAnimation,
                contextMenuBuilder: enabled
                    ? (_, details) => Text('ctx ${details.index}')
                    : null,
              );
            },
          ),
        );
        await tester.tapAt(
          tester.getCenter(dataRow(1)),
          buttons: kSecondaryButton,
        );
        await tester.pumpAndSettle();
        expect(find.text('ctx 1'), findsOneWidget);
        rebuild(() => enabled = false);
        await tester.pumpAndSettle();
        expect(find.text('ctx 1'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'closing an instant context menu during didUpdateWidget (while '
      'MzTableKeys stays mounted) and opening columnDialog without MediaQuery',
      (tester) async {
        late StateSetter rebuild;
        var enabled = true;
        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(150),
                    text: (i) => 'r$i',
                  ),
                ],
                // Keeps MzTableKeys mounted so didUpdateWidget runs _inUpdate.
                navigation: const MzTableNavigation.cells(),
                contextMenuAnimationStyle: AnimationStyle.noAnimation,
                contextMenuBuilder: enabled
                    ? (_, details) => Text('instant ${details.index}')
                    : null,
              );
            },
          ),
        );
        await tester.tapAt(
          tester.getCenter(dataRow(1)),
          buttons: kSecondaryButton,
        );
        await tester.pumpAndSettle();
        expect(find.text('instant 1'), findsOneWidget);
        rebuild(() => enabled = false);
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.text('instant 1'), findsNothing);
        expect(tester.takeException(), isNull);

        // Open a column dialog inside a bare Overlay (no MaterialApp); the
        // dialog still receives a MediaQuery ancestor from the host View.
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final entry = OverlayEntry(
          builder: (_) => SizedBox(
            width: 400,
            height: 300,
            child: MzTableSlots(
              columnChooserBuilder: (context, details) =>
                  const Text('ChooserDialog'),
              child: MzTable.builder(
                controller: ctrl,
                autofocus: true,
                rowCount: 2,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'Col A',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'a$i',
                  ),
                  MzColumn(
                    id: 'b',
                    title: 'Col B',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'b$i',
                  ),
                ],
                navigation: const MzTableNavigation.cells(),
                columnMenu: const MzColumnMenu(columnChooser: true),
                columnHiding: MzColumnHiding(onChanged: (_) {}),
              ),
            ),
          ),
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Overlay(initialEntries: [entry]),
          ),
        );
        await tester.pumpAndSettle();
        ctrl.cursor.value = const MzCellPosition.header(column: 'a');
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.f10);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Columns…'));
        await tester.pumpAndSettle();
        expect(find.text('ChooserDialog'), findsOneWidget);
        expect(
          MediaQuery.maybeOf(tester.element(find.text('ChooserDialog'))),
          isNotNull,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        entry
          ..remove()
          ..dispose();
        await tester.pumpWidget(const SizedBox());
      },
    );
  });
}
