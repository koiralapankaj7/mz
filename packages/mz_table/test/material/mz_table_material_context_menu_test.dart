// MzTableMaterialContextMenu (material/mz_table_material_context_menu.dart),
// ported from the legacy material/mz_table_material_context_menu_test: the
// platform's menu of a row offers its swipe actions, Copy (with a
// clipboard, in the table's strings) and the app's items, and closes on
// one.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart'
    show MzTableRowRole;

import '../support/table_harness.dart';

final List<MzColumn> _columns = [
  for (var c = 0; c < 3; c++)
    MzColumn(
      id: 'c$c',
      title: 'C$c',
      width: const MzColumnWidth.fixed(100),
      text: (r) => 'r$r c$c',
    ),
];

/// A secondary (or primary) mouse click on cell [column] of row [row]
/// (rows are 30 high under a 56 header).
Future<void> _click(
  WidgetTester tester,
  int row,
  int column, {
  int buttons = kPrimaryButton,
}) async {
  final at = rowsOf(
    tester,
    role: MzTableRowRole.data,
  ).firstWhere((r) => r.index == row);
  await tester.tapAt(
    at.localToGlobal(Offset(50 + 100.0 * column, at.size.height / 2)),
    buttons: buttons,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets("a right click offers the row's swipe actions and closes on "
      'one', (tester) async {
    final flagged = <int>[];
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 10,
        columns: _columns,
        itemExtent: 30,
        rowSwiping: MzRowSwiping(
          end: [MzSwipeAction(label: 'Flag', onPressed: flagged.add)],
        ),
        contextMenuBuilder: (context, details) =>
            MzTableMaterialContextMenu(details: details),
      ),
    );
    await _click(tester, 2, 1, buttons: kSecondaryButton);
    await tester.tap(find.text('Flag'));
    await tester.pumpAndSettle();
    expect(flagged, [2]);
    expect(find.text('Flag'), findsNothing);
  });

  testWidgets('Copy copies the cell and closes the menu; app items follow', (
    tester,
  ) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final opened = <int>[];
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 10,
        columns: _columns,
        itemExtent: 30,
        navigation: const MzTableNavigation.cells(),
        clipboard: const MzTableClipboard(),
        contextMenuBuilder: (context, details) => MzTableMaterialContextMenu(
          details: details,
          buttonItems: [
            ContextMenuButtonItem(
              label: 'Open',
              onPressed: () {
                details.hide();
                opened.add(details.index);
              },
            ),
          ],
        ),
      ),
    );
    await _click(tester, 2, 1);
    await _click(tester, 2, 1, buttons: kSecondaryButton);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(clipboard, 'r2 c1');
    expect(find.text('Copy'), findsNothing);

    await _click(tester, 4, 0, buttons: kSecondaryButton);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(opened, [4]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets("Copy carries the table's strings, not Material's", (
    tester,
  ) async {
    await pumpTable(
      tester,
      Builder(
        builder: (context) => Localizations.override(
          context: context,
          delegates: const [_StringsDelegate()],
          child: MzTable.builder(
            rowCount: 10,
            columns: _columns,
            itemExtent: 30,
            navigation: const MzTableNavigation.cells(),
            clipboard: const MzTableClipboard(),
            contextMenuBuilder: (context, details) =>
                MzTableMaterialContextMenu(details: details),
          ),
        ),
      ),
    );
    await _click(tester, 2, 1);
    await _click(tester, 2, 1, buttons: kSecondaryButton);
    expect(find.text('Kopieren'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  // The popup form: ported from the legacy
  // test/legacy/context_menu/mz_context_menu_host_test.dart (the animation
  // style, the panel, empty sections) and the Material panel of
  // MzMaterialTableSlots.contextMenu.
  group('popup', () {
    late List<String> chosen;
    setUp(() => chosen = []);

    Widget table({AnimationStyle? style}) => MzTable.builder(
      rowCount: 10,
      columns: _columns,
      itemExtent: 30,
      navigation: const MzTableNavigation.cells(),
      contextMenuAnimationStyle: style,
      contextMenuBuilder: (context, details) =>
          MzTableMaterialContextMenu.popup(
            details: details,
            sections: [
              [
                ContextMenuButtonItem(
                  label: 'Open ${details.index}',
                  onPressed: () => chosen.add('open ${details.index}'),
                ),
              ],
              const [],
              const [ContextMenuButtonItem(label: 'Off', onPressed: null)],
            ],
          ),
    );

    testWidgets('a right click opens the entries at the pointer; an entry '
        'closes the menu, then runs', (tester) async {
      await pumpTable(tester, table());
      await _click(tester, 3, 1, buttons: kSecondaryButton);
      expect(find.text('Open 3'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      // One divider: the empty section is left out.
      expect(find.byType(PopupMenuDivider), findsOneWidget);
      // The first enabled entry has the focus.
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<Semantics>(),
        isNotNull,
      );
      await tester.tap(find.text('Off'));
      await tester.pumpAndSettle();
      expect(chosen, isEmpty, reason: 'a disabled entry does nothing');
      await tester.tap(find.text('Open 3'));
      await tester.pumpAndSettle();
      expect(chosen, ['open 3']);
      expect(find.text('Open 3'), findsNothing);
    });

    testWidgets('the arrows move the focus and Enter chooses', (tester) async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 10,
          columns: _columns,
          itemExtent: 30,
          navigation: const MzTableNavigation.cells(),
          contextMenuBuilder: (context, details) =>
              MzTableMaterialContextMenu.popup(
                details: details,
                sections: [
                  [
                    ContextMenuButtonItem(
                      label: 'One',
                      onPressed: () => chosen.add('one'),
                    ),
                    ContextMenuButtonItem(
                      label: 'Two',
                      onPressed: () => chosen.add('two'),
                    ),
                  ],
                ],
              ),
        ),
      );
      await _click(tester, 1, 1, buttons: kSecondaryButton);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(chosen, ['two']);
      expect(find.text('One'), findsNothing);
    });

    testWidgets('the menu opens and closes as its animation style says', (
      tester,
    ) async {
      await pumpTable(
        tester,
        table(
          style: const AnimationStyle(
            duration: Duration(milliseconds: 600),
            reverseDuration: Duration(milliseconds: 600),
          ),
        ),
      );
      final row = rowsOf(
        tester,
        role: MzTableRowRole.data,
      ).firstWhere((r) => r.index == 1);
      await tester.tapAt(
        row.localToGlobal(Offset(150, row.size.height / 2)),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      FadeTransition fade() => tester.widget<FadeTransition>(
        find
            .ancestor(
              of: find.byType(MzTableMaterialContextMenu),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(fade().opacity.value, lessThan(1));
      await tester.pump(const Duration(milliseconds: 600));
      expect(fade().opacity.value, 1);
      // Escape fades it out: still shown, out of the pointer's way, then
      // gone.
      // As a popup menu route's: the fade is in the last part of the close.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Open 1'), findsOneWidget);
      expect(fade().opacity.value, lessThan(1));
      await tester.pumpAndSettle();
      expect(find.text('Open 1'), findsNothing);

      // No animation: it shows and goes at once.
      await pumpTable(tester, table(style: AnimationStyle.noAnimation));
      await tester.tapAt(
        row.localToGlobal(Offset(150, row.size.height / 2)),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(fade().opacity.value, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('Open 1'), findsNothing);
    });

    testWidgets('the panel takes the popup menu theme', (tester) async {
      await pumpTable(
        tester,
        Theme(
          data: ThemeData(
            popupMenuTheme: const PopupMenuThemeData(
              color: Color(0xFF123456),
              elevation: 11,
            ),
          ),
          child: table(),
        ),
      );
      await _click(tester, 0, 1, buttons: kSecondaryButton);
      final panel = tester.widget<Material>(
        find
            .ancestor(of: find.text('Open 0'), matching: find.byType(Material))
            .first,
      );
      expect(panel.color, const Color(0xFF123456));
      expect(panel.elevation, 11);
    });

    testWidgets(
      'diagnostics, empty non-popup menu shrinks, and unlabelled custom '
      'popup item falls back to type name (#61)',
      (tester) async {
        final details = MzTableContextMenuDetails(
          anchor: const Offset(40, 40),
          index: 0,
          hide: () {},
        );
        final menu = MzTableMaterialContextMenu(details: details);
        final diag = menu.toDiagnosticsNode().toStringDeep();
        expect(diag, contains('details'));
        final popup = MzTableMaterialContextMenu.popup(
          details: details,
          sections: [
            [ContextMenuButtonItem(onPressed: () {})],
          ],
        );
        expect(popup.toDiagnosticsNode().toStringDeep(), contains('popup'));

        // Empty non-popup renders SizedBox.shrink().
        await tester.pumpWidget(MaterialApp(home: menu));
        await tester.pump();
        expect(find.byType(SizedBox), findsOneWidget);

        // Unlabelled custom item in popup uses 'custom' fallback (#61).
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 3,
            rowKey: (i) => i,
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(160),
                text: (i) => 'r$i',
              ),
            ],
            contextMenuBuilder: (_, d) => MzTableMaterialContextMenu.popup(
              details: d,
              sections: [
                [
                  ContextMenuButtonItem(onPressed: () {}),
                  ContextMenuButtonItem(
                    type: ContextMenuButtonType.copy,
                    onPressed: () {},
                  ),
                ],
              ],
            ),
          ),
        );
        await _click(tester, 0, 1, buttons: kSecondaryButton);
        expect(find.text('custom'), findsOneWidget);
        expect(find.text('Copy'), findsOneWidget);
      },
    );
  });

  testWidgets('disabled entries (onPressed: null) render dimmed on macOS', (
    tester,
  ) async {
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 5,
        columns: _columns,
        itemExtent: 30,
        contextMenuBuilder: (context, details) => MzTableMaterialContextMenu(
          details: details,
          buttonItems: [
            ContextMenuButtonItem(label: 'Enabled', onPressed: () {}),
            const ContextMenuButtonItem(label: 'Disabled', onPressed: null),
          ],
        ),
      ),
    );
    await _click(tester, 1, 1, buttons: kSecondaryButton);
    expect(find.text('Enabled'), findsOneWidget);
    expect(find.text('Disabled'), findsOneWidget);

    final disabledOpacity = tester.widget<Opacity>(
      find
          .ancestor(of: find.text('Disabled'), matching: find.byType(Opacity))
          .first,
    );
    expect(disabledOpacity.opacity, lessThan(1.0));
    expect(
      find.ancestor(of: find.text('Enabled'), matching: find.byType(Opacity)),
      findsNothing,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}

class _Strings extends DefaultMzTableLocalizations {
  const _Strings();

  @override
  String get copy => 'Kopieren';
}

class _StringsDelegate extends LocalizationsDelegate<MzTableLocalizations> {
  const _StringsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture(const _Strings());

  @override
  bool shouldReload(_StringsDelegate old) => false;
}
