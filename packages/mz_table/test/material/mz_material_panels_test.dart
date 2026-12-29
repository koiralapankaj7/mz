// The Material side sheet, columns panel, column chooser and group chip
// (material/mz_material_panels.dart, MzMaterialTableSlots.showSideSheet,
// .columnPanel, .columnChooser and .groupChip): the sheet slides in at the
// end edge and closes from its content or its barrier; the panel lists
// the columns with their visibility, pin, grouping and drag handle; the
// chooser ticks the shown columns and reports through setVisible; the chip
// names a grouped column and removes it.
//
// Ported from test/legacy/material/mz_material_panels_test.dart and
// test/legacy/columns/mz_column_panel_pins_test.dart (the pin menu checks
// a start pin under any policy); the
// chooser's cases from the column chooser half of
// test/legacy/material/mz_material_table_slots_test.dart's slots.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/material/mz_material_panels.dart';

final _name = MzColumn(id: 'name', title: 'Name', text: (i) => '');
final _city = MzColumn(
  id: 'city',
  title: 'City',
  actions: const {MzColumnAction.reorder},
  text: (i) => '',
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  TextDirection direction = TextDirection.ltr,
}) => tester.pumpWidget(
  MaterialApp(
    builder: (context, child) =>
        Directionality(textDirection: direction, child: child!),
    home: Scaffold(body: child),
  ),
);

/// The side sheet's surface.
final Finder _sheet = find.byWidgetPredicate(
  (widget) => widget is Material && widget.elevation == 8,
);

void main() {
  testWidgets('the side sheet shows its content and closes from it', (
    tester,
  ) async {
    await _pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => MzMaterialTableSlots.showSideSheet(
            context,
            MzSideSheetDetails(
              title: 'Columns',
              builder: (context, close) =>
                  TextButton(onPressed: close, child: const Text('close')),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // At the end edge, 320 wide.
    final sheet = tester.getRect(_sheet);
    expect(sheet.right, 800);
    expect(sheet.width, 320);
    await tester.tap(find.text('close'));
    await tester.pumpAndSettle();
    expect(find.text('close'), findsNothing);
    // The barrier closes it too.
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 300));
    await tester.pumpAndSettle();
    expect(find.text('close'), findsNothing);
  });

  testWidgets('under RTL the sheet sits at the left edge', (tester) async {
    await _pump(
      tester,
      direction: TextDirection.rtl,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => MzMaterialTableSlots.showSideSheet(
            context,
            MzSideSheetDetails(
              title: 'Columns',
              builder: (context, close) => const Text('content'),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('content'), findsOneWidget);
    expect(tester.getRect(_sheet).left, 0);
  });

  testWidgets('the sheet keeps its content above the keyboard', (tester) async {
    await _pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => MzMaterialTableSlots.showSideSheet(
            context,
            MzSideSheetDetails(
              title: 'Columns',
              builder: (context, close) =>
                  const Column(children: [TextField(), Spacer(), Text('last')]),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('last')).bottom, 600);
    tester.view.viewInsets = FakeViewPadding(
      bottom: 250 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('last')).bottom, 350);
    expect(tester.getRect(_sheet).bottom, 600);
  });

  group('the columns panel', () {
    late Set<Object> shown;
    late Map<Object, MzColumnPin> pins;
    late Set<Object> groups;
    late List<(Object, int)> moves;
    var closes = 0;

    Future<void> pumpPanel(WidgetTester tester) async {
      shown = {'name', 'city'};
      pins = {};
      groups = {};
      moves = [];
      closes = 0;
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) => MzMaterialColumnPanel(
            details: MzColumnPanelDetails(
              title: 'Columns',
              columns: [_name, _city],
              isVisible: shown.contains,
              setVisible: (id, {required visible}) =>
                  setState(() => visible ? shown.add(id) : shown.remove(id)),
              pinOf: (id) => pins[id] ?? MzColumnPin.none,
              setPin: (id, pin) => setState(() => pins[id] = pin),
              canMove: (id) => id == 'city',
              move: (id, to) => moves.add((id, to)),
              canGroup: (id) => id == 'name',
              isGrouped: groups.contains,
              setGrouped: (id, {required grouped}) =>
                  setState(() => grouped ? groups.add(id) : groups.remove(id)),
              onClose: () => closes++,
            ),
          ),
        ),
      );
    }

    testWidgets('has a title and a done button', (tester) async {
      await pumpPanel(tester);
      expect(find.text('Columns'), findsOneWidget);
      await tester.tap(find.text('Done'));
      expect(closes, 1);
    });

    testWidgets('hides a hideable column and shows any', (tester) async {
      await pumpPanel(tester);
      final checks = find.byType(Checkbox);
      await tester.tap(checks.first);
      await tester.pump();
      expect(shown, {'city'});
      // City cannot be hidden: its box is disabled while it shows.
      expect(tester.widget<Checkbox>(checks.last).onChanged, isNull);
      await tester.tap(checks.first);
      await tester.pump();
      expect(shown, {'name', 'city'});
    });

    testWidgets('pins a column from its menu', (tester) async {
      await pumpPanel(tester);
      expect(find.byIcon(Icons.push_pin_outlined), findsNWidgets(2));
      await tester.tap(find.byTooltip('Pin Name'));
      await tester.pumpAndSettle();
      // The entry, not its label: the label sits under the entry's ink.
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<MzColumnPin>, 'Pin to end'),
      );
      await tester.pumpAndSettle();
      expect(pins['name'], MzColumnPin.trailing);
      expect(find.byIcon(Icons.push_pin), findsOneWidget);
      // City has no pin action: its menu is disabled.
      expect(
        tester
            .widget<PopupMenuButton<MzColumnPin>>(
              find.byType(PopupMenuButton<MzColumnPin>).last,
            )
            .enabled,
        isFalse,
      );
    });

    testWidgets('groups and ungroups a column that can group', (tester) async {
      await pumpPanel(tester);
      expect(find.byTooltip('Group by City'), findsNothing);
      await tester.tap(find.byTooltip('Group by Name'));
      await tester.pump();
      expect(groups, {'name'});
      await tester.tap(find.byTooltip('Ungroup Name'));
      await tester.pump();
      expect(groups, isEmpty);
    });

    testWidgets('a column that can move has a handle; a drop moves it', (
      tester,
    ) async {
      await pumpPanel(tester);
      expect(find.byTooltip('Reorder City'), findsOneWidget);
      expect(find.byTooltip('Reorder Name'), findsNothing);
      final list = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      list.onReorderItem!(0, 1);
      list.onReorderItem!(1, 0);
      expect(moves, [('name', 1), ('city', 0)]);
    });

    testWidgets('active pin and group icons use primary color', (tester) async {
      await pumpPanel(tester);
      final context = tester.element(find.byType(MzMaterialColumnPanel));
      final primary = Theme.of(context).colorScheme.primary;
      // Initially neither column is pinned or grouped.
      final unpinnedIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byTooltip('Pin Name'),
          matching: find.byType(Icon),
        ),
      );
      expect(unpinnedIcon.color, isNull);
      // Pin Name leading and group by Name.
      await tester.tap(find.byTooltip('Pin Name'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<MzColumnPin>, 'Pin to start'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Group by Name'));
      await tester.pump();
      final pinnedIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byTooltip('Pin Name'),
          matching: find.byType(Icon),
        ),
      );
      final groupedIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byTooltip('Ungroup Name'),
          matching: find.byType(Icon),
        ),
      );
      expect(pinnedIcon.color, primary);
      expect(groupedIcon.color, primary);
    });
  });

  testWidgets('the group chip names the column and removes it', (tester) async {
    var removes = 0;
    await _pump(
      tester,
      Builder(
        builder: (context) => MzMaterialTableSlots.groupChip(
          context,
          MzGroupChipDetails(
            column: _name,
            label: 'Name',
            onRemove: () => removes++,
            removeTooltip: 'Remove Name',
          ),
        ),
      ),
    );
    expect(find.text('Name'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove Name'));
    expect(removes, 1);
  });

  testWidgets("the pin menu opens on the column's pin; the arrows move", (
    tester,
  ) async {
    var pin = MzColumnPin.trailing;
    await _pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => MzMaterialColumnPanel(
          details: MzColumnPanelDetails(
            title: 'Columns',
            columns: [MzColumn(id: 'name', title: 'Name', text: (i) => '')],
            isVisible: (_) => true,
            setVisible: null,
            pinOf: (_) => pin,
            setPin: (id, value) => setState(() => pin = value),
            canMove: (_) => false,
            move: (_, _) {},
            canGroup: (_) => false,
            isGrouped: (_) => false,
            setGrouped: (_, {required grouped}) {},
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Pin Name'));
    await tester.pumpAndSettle();
    String? focused() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<CheckedPopupMenuItem<MzColumnPin>>()
        ?.value
        ?.name;
    // The checked entry has the focus as the menu opens.
    expect(focused(), 'trailing');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused(), 'none');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(focused(), 'leading');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(pin, MzColumnPin.leading);
  });

  group('the column chooser', () {
    late Set<Object> shown;
    var closes = 0;

    Future<void> pumpChooser(WidgetTester tester) async {
      shown = {'name', 'city'};
      closes = 0;
      final hideable = MzColumn(id: 'name', title: 'Name', text: (i) => '');
      final fixed = MzColumn(
        id: 'city',
        title: 'City',
        actions: const {},
        text: (i) => '',
      );
      final extra = MzColumn(id: 'age', title: 'Age', text: (i) => '');
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) => MzMaterialTableSlots.columnChooser(
            context,
            MzColumnPanelDetails(
              title: 'Columns',
              columns: [hideable, fixed, extra],
              isVisible: shown.contains,
              setVisible: (id, {required visible}) =>
                  setState(() => visible ? shown.add(id) : shown.remove(id)),
              pinOf: (_) => MzColumnPin.none,
              setPin: null,
              canMove: (_) => false,
              move: (_, _) {},
              canGroup: (_) => false,
              isGrouped: (_) => false,
              setGrouped: (_, {required grouped}) {},
              onClose: () => closes++,
            ),
          ),
        ),
      );
    }

    bool? ticked(WidgetTester tester, String label) => tester
        .widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, label))
        .value;

    testWidgets('ticks the shown columns; a tick reports', (tester) async {
      await pumpChooser(tester);
      expect(find.text('Columns'), findsOneWidget);
      expect(ticked(tester, 'Name'), isTrue);
      expect(ticked(tester, 'Age'), isFalse);
      await tester.tap(find.text('Age'));
      await tester.pump();
      expect(shown, {'name', 'city', 'age'});
      await tester.tap(find.text('Name'));
      await tester.pump();
      expect(shown, {'city', 'age'});
      await tester.tap(find.text('Done'));
      expect(closes, 1);
    });

    testWidgets('a column without hide shows, never hides', (tester) async {
      await pumpChooser(tester);
      final city = find.widgetWithText(CheckboxListTile, 'City');
      expect(tester.widget<CheckboxListTile>(city).onChanged, isNull);
    });

    testWidgets('the first column has the focus; Space ticks it', (
      tester,
    ) async {
      await pumpChooser(tester);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(shown, {'city'});
    });
  });

  testWidgets("a group panel's chips are Material's under the theme", (
    tester,
  ) async {
    var grouped = <Object>['name'];
    await tester.pumpWidget(
      MaterialApp(
        builder: MzMaterialTableTheme.builder,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => MzTableGroupPanel(
              columns: [_name, _city],
              grouping: MzTableGrouping(
                groupedColumns: grouped,
                onGroupingChanged: (change) =>
                    setState(() => grouped = change.columnIds),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.widgetWithText(InputChip, 'Name'), findsOneWidget);
    // The chip's delete button.
    await tester.tap(
      find.descendant(of: find.byType(InputChip), matching: find.byType(Icon)),
    );
    await tester.pump();
    expect(grouped, isEmpty);
  });

  // Ported from test/legacy/columns/mz_column_panel_pins_test.dart: the
  // panel checks the pin a column has where the table shows it, so a
  // column pinned to the start under any policy has "Pin to start" checked.
  for (final pin in [MzColumnPin.leading, MzColumnPin.leadingScrollArea]) {
    testWidgets('a column pinned to the start (${pin.name})', (tester) async {
      final columns = <MzColumnNode>[
        MzColumn(id: 'a', title: 'A', pin: pin, text: (i) => '$i'),
        MzColumn(id: 'b', title: 'B', text: (i) => '$i'),
      ];
      final pinning = MzTablePinning(onPinChanged: (_) {});
      await tester.pumpWidget(
        MaterialApp(
          builder: MzMaterialTableTheme.builder,
          home: Scaffold(
            body: MzColumnPanel(columns: columns, pinning: pinning),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Pin A'));
      await tester.pumpAndSettle();
      final items = tester
          .widgetList<CheckedPopupMenuItem<MzColumnPin>>(
            find.byType(CheckedPopupMenuItem<MzColumnPin>),
          )
          .toList();
      expect([for (final item in items) item.checked], [true, false, false]);
    });
  }

  // Ported from test/legacy/columns/mz_column_panel_test.dart: the
  // Material panel (MzColumnPanel under MzMaterialTableTheme) beside the
  // table it edits; the app applies each change it hears and both follow.
  group('the Material panel beside a table', () {
    late _PanelApp app;
    setUp(() => app = _PanelApp());
    tearDown(() => app.dispose());

    Future<void> pumpPanel(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(800, 600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: MzMaterialTableTheme.builder,
          home: Scaffold(
            body: ListenableBuilder(
              listenable: app,
              builder: (context, _) => Column(
                children: [
                  SizedBox(
                    height: 120,
                    child: MzTable.builder(
                      rowCount: 1,
                      columns: app.columns,
                      columnHiding: app.hiding,
                      columnReordering: app.reordering,
                      pinning: app.pinning,
                      grouping: app.grouping,
                    ),
                  ),
                  Expanded(
                    child: MzColumnPanel(
                      columns: app.columns,
                      hiding: app.hiding,
                      pinning: app.pinning,
                      reordering: app.reordering,
                      grouping: app.grouping,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Finder inPanel(Finder finder) =>
        find.descendant(of: find.byType(MzColumnPanel), matching: finder);

    testWidgets('lists every column with visibility, pin and group', (
      tester,
    ) async {
      app.hide('b');
      await pumpPanel(tester);
      expect(find.text('Columns'), findsOneWidget);
      for (final label in ['A', 'B', 'C']) {
        expect(inPanel(find.text(label)), findsOneWidget);
      }
      final boxes = inPanel(find.byType(Checkbox));
      expect(boxes, findsNWidgets(3));
      expect(tester.widget<Checkbox>(boxes.at(1)).value, isFalse);
      await tester.tap(boxes.at(1));
      await tester.pump();
      expect(app.column('b').hidden, isFalse);

      // Group by A.
      await tester.tap(find.byTooltip('Group by A'));
      await tester.pump();
      expect(app.grouped, ['a']);
      expect(find.byTooltip('Ungroup A'), findsOneWidget);

      // Pin B to the end.
      await tester.tap(find.byTooltip('Pin B'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<MzColumnPin>, 'Pin to end'),
      );
      await tester.pumpAndSettle();
      expect(app.column('b').pin, MzColumnPin.trailing);

      // Only reorderable columns have a drag handle.
      expect(find.byTooltip('Reorder A'), findsOneWidget);
      expect(find.byTooltip('Reorder C'), findsNothing);
    });

    testWidgets('visibility checkboxes are labelled with their column', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpPanel(tester);
      final box = find.descendant(
        of: find.byKey(const ValueKey<Object>('b')),
        matching: find.byType(Checkbox),
      );
      expect(
        tester.getSemantics(box),
        matchesSemantics(
          label: 'B',
          hasCheckedState: true,
          isChecked: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      semantics.dispose();
    });

    // Ported from test/legacy/columns/mz_column_menu_focus_test.dart
    // ("column panel: the first visibility checkbox"): the panel opened in
    // its side sheet puts the focus on the first column's checkbox.
    testWidgets('opened in its side sheet, the first visibility checkbox has '
        'the focus', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: MzMaterialTableTheme.builder,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showMzColumnPanel(
                  context: context,
                  builder: (context, close) => MzColumnPanel(
                    columns: app.columns,
                    hiding: app.hiding,
                    onClose: close,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final focused = FocusManager.instance.primaryFocus?.context;
      final box = focused?.widget is Checkbox
          ? focused!.widget as Checkbox
          : focused?.findAncestorWidgetOfExactType<Checkbox>();
      expect(box?.semanticLabel, 'A');
    });

    testWidgets('dragging a handle reorders the columns', (tester) async {
      await pumpPanel(tester);
      final handle = find.byTooltip('Reorder A');
      final drag = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 50));
      await drag.moveBy(const Offset(0, 60));
      await tester.pump(const Duration(milliseconds: 100));
      await drag.moveBy(const Offset(0, 60));
      await tester.pump(const Duration(milliseconds: 100));
      await drag.up();
      await tester.pumpAndSettle();
      final order = [for (final c in app.columns) (c as MzColumn).id];
      expect(order.indexOf('a'), greaterThan(order.indexOf('b')));
    });
  });

  // Ported from test/legacy/grouping/mz_table_group_panel_test.dart (its
  // Material chip keys): the focused Material chip moves with Alt+Left and
  // Alt+Right.
  testWidgets('Alt+Left and Alt+Right move the focused Material chip', (
    tester,
  ) async {
    var grouped = <Object>['name', 'city'];
    await tester.pumpWidget(
      MaterialApp(
        builder: MzMaterialTableTheme.builder,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => MzTableGroupPanel(
              columns: [_name, _city],
              grouping: MzTableGrouping(
                groupedColumns: grouped,
                onGroupingChanged: (change) =>
                    setState(() => grouped = change.columnIds),
              ),
            ),
          ),
        ),
      ),
    );
    // The first chip takes the focus.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    Future<void> alt(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
    }

    await alt(LogicalKeyboardKey.arrowRight);
    expect(grouped, ['city', 'name']);
    // The focus moved with the chip: it goes back.
    await alt(LogicalKeyboardKey.arrowLeft);
    expect(grouped, ['name', 'city']);
  });

  testWidgets(
    'MzMaterialColumnPanel handles narrow/0x0 constraints, diagnostics, and '
    'side sheet double-close guard (#56, #58)',
    (tester) async {
      final app = _PanelApp();
      addTearDown(app.dispose);
      final panel = MzMaterialTableTheme(
        child: MzColumnPanel(
          columns: app.columns,
          hiding: app.hiding,
          reordering: app.reordering,
          pinning: app.pinning,
          grouping: app.grouping,
          onClose: () {},
        ),
      );

      // Narrow constraints never throw overflow (#58).
      for (final size in const [Size(260, 200), Size(220, 140)]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox.fromSize(size: size, child: panel),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final rendered = tester.widget<MzMaterialColumnPanel>(
          find.byType(MzMaterialColumnPanel),
        );
        expect(
          rendered.toDiagnosticsNode().toStringDeep(),
          contains('MzMaterialColumnPanel'),
        );
      }

      // Side sheet guards against re-entrant close (#56).
      late BuildContext rootCtx;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                rootCtx = context;
                return const Text('SheetHome');
              },
            ),
          ),
        ),
      );
      VoidCallback? closeSheet;
      final f = mzShowMaterialSideSheet(
        rootCtx,
        MzSideSheetDetails(
          title: 'Columns',
          builder: (context, close) {
            closeSheet = close;
            return const Text('InsideSheet');
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('InsideSheet'), findsOneWidget);
      closeSheet!();
      closeSheet!();
      await tester.pumpAndSettle();
      await f;
      expect(find.text('SheetHome'), findsOneWidget);
    },
  );

  testWidgets('pin menu arrow wrapper forwards PopupMenuEntry height', (
    tester,
  ) async {
    await _pump(
      tester,
      MzMaterialColumnPanel(
        details: MzColumnPanelDetails(
          title: 'Columns',
          columns: [MzColumn(id: 'name', title: 'Name', text: (i) => '')],
          isVisible: (_) => true,
          setVisible: null,
          pinOf: (_) => MzColumnPin.none,
          setPin: (_, _) {},
          canMove: (_) => false,
          move: (_, _) {},
          canGroup: (_) => false,
          isGrouped: (_) => false,
          setGrouped: (_, {required grouped}) {},
        ),
      ),
    );
    await tester.tap(find.byTooltip('Pin Name'));
    await tester.pumpAndSettle();
    final entries = tester
        .widgetList<PopupMenuEntry<MzColumnPin>>(
          find.bySubtype<PopupMenuEntry<MzColumnPin>>(),
        )
        .toList();
    expect(entries, isNotEmpty);
    for (final entry in entries) {
      expect(entry.height, greaterThan(0));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  testWidgets(
    'MzMaterialColumnPanel omits pin menu when setPin is null, does not '
    'steal focus when embedded, and disables hiding the last visible column',
    (tester) async {
      final shown = <Object>{'a', 'b'};
      final colA = MzColumn(id: 'a', title: 'A', text: (i) => '');
      final colB = MzColumn(id: 'b', title: 'B', text: (i) => '');
      final otherFocus = FocusNode();
      addTearDown(otherFocus.dispose);

      await _pump(
        tester,
        Row(
          children: [
            Focus(
              focusNode: otherFocus,
              autofocus: true,
              child: const SizedBox(width: 40, height: 40),
            ),
            Expanded(
              child: StatefulBuilder(
                builder: (context, setState) => MzMaterialColumnPanel(
                  details: MzColumnPanelDetails(
                    title: 'Columns',
                    columns: [colA, colB],
                    isVisible: shown.contains,
                    setVisible: (id, {required visible}) => setState(
                      () => visible ? shown.add(id) : shown.remove(id),
                    ),
                    pinOf: (_) => MzColumnPin.none,
                    setPin: null,
                    canMove: (_) => false,
                    move: (_, _) {},
                    canGroup: (_) => false,
                    isGrouped: (_) => false,
                    setGrouped: (_, {required grouped}) {},
                  ),
                ),
              ),
            ),
          ],
        ),
      );

      // 1. Pin menu is omitted when setPin == null.
      expect(find.byType(PopupMenuButton<MzColumnPin>), findsNothing);
      // 2. Embedded panel (onClose == null) does not autofocus its checkbox.
      expect(otherFocus.hasFocus, isTrue);
      expect(
        tester.widget<Checkbox>(find.byType(Checkbox).first).autofocus,
        isFalse,
      );

      // 3. Hide 'a': only 'b' remains visible, so 'b''s checkbox is disabled.
      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      expect(shown, {'b'});
      expect(
        tester.widget<Checkbox>(find.byType(Checkbox).last).onChanged,
        isNull,
      );
      // Hidden column 'a' can still be re-enabled.
      expect(
        tester.widget<Checkbox>(find.byType(Checkbox).first).onChanged,
        isNotNull,
      );

      // 4. Column chooser also disables hiding the last remaining visible
      // column.
      await _pump(
        tester,
        Builder(
          builder: (context) => MzMaterialTableSlots.columnChooser(
            context,
            MzColumnPanelDetails(
              title: 'Columns',
              columns: [colA, colB],
              isVisible: shown.contains,
              setVisible: (_, {required visible}) {},
              pinOf: (_) => MzColumnPin.none,
              setPin: null,
              canMove: (_) => false,
              move: (_, _) {},
              canGroup: (_) => false,
              isGrouped: (_) => false,
              setGrouped: (_, {required grouped}) {},
              onClose: () {},
            ),
          ),
        ),
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, 'B'),
            )
            .onChanged,
        isNull,
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, 'A'),
            )
            .onChanged,
        isNotNull,
      );
    },
  );

  testWidgets(
    'MzColumnPanelDetails.filtered preserves full-table visibleCount in '
    'MzMaterialColumnPanel and mzMaterialColumnChooser',
    (tester) async {
      final colA = MzColumn(id: 'a', title: 'A', text: (i) => '');
      final colB = MzColumn(id: 'b', title: 'B', text: (i) => '');
      var shown = <Object>{'a', 'b'};

      MzColumnPanelDetails makeBase(
        void Function(Object, {required bool visible}) onToggle,
      ) => MzColumnPanelDetails(
        title: 'Columns',
        columns: [colA, colB],
        isVisible: shown.contains,
        setVisible: onToggle,
        pinOf: (_) => MzColumnPin.none,
        setPin: null,
        canMove: (_) => false,
        move: (_, _) {},
        canGroup: (_) => false,
        isGrouped: (_) => false,
        setGrouped: (_, {required grouped}) {},
        onClose: () {},
      );

      // 1. Two columns visible in the full table; filtering down to [colA]
      // preserves visibleCount == 2 and keeps colA's checkbox enabled in both
      // MzMaterialColumnPanel and mzMaterialColumnChooser.
      final baseTwo = makeBase((_, {required visible}) {});
      expect(baseTwo.visibleCount, 2);
      final filteredTwo = baseTwo.filtered([colA]);
      expect(filteredTwo.columns, [colA]);
      expect(filteredTwo.visibleCount, 2);
      expect(filteredTwo.title, 'Columns');
      expect(() => filteredTwo.columns.add(colB), throwsUnsupportedError);

      final customFiltered = baseTwo.filtered(
        [colA],
        totalVisibleCount: 5,
        title: 'Matches',
      );
      expect(customFiltered.visibleCount, 5);
      expect(customFiltered.title, 'Matches');
      expect(customFiltered.filtered(const []).visibleCount, 5);

      final toggles = <(Object, bool)>[];
      await _pump(
        tester,
        MzMaterialColumnPanel(
          details: makeBase(
            (id, {required visible}) => toggles.add((id, visible)),
          ).filtered([colA]),
        ),
      );
      final panelBox = tester.widget<Checkbox>(find.byType(Checkbox));
      expect(panelBox.onChanged, isNotNull);
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(toggles, [('a', false)]);

      toggles.clear();
      await _pump(
        tester,
        Builder(
          builder: (context) => MzMaterialTableSlots.columnChooser(
            context,
            makeBase(
              (id, {required visible}) => toggles.add((id, visible)),
            ).filtered([colA]),
          ),
        ),
      );
      final chooserTile = tester.widget<CheckboxListTile>(
        find.widgetWithText(CheckboxListTile, 'A'),
      );
      expect(chooserTile.onChanged, isNotNull);
      await tester.tap(find.widgetWithText(CheckboxListTile, 'A'));
      await tester.pump();
      expect(toggles, [('a', false)]);

      // 2. Only one column visible in the full table: filtering down to [colB]
      // keeps visibleCount == 1 and disables hiding colB in both panel and
      // chooser.
      shown = {'b'};
      final filteredOne = makeBase((_, {required visible}) {}).filtered([colB]);
      expect(filteredOne.visibleCount, 1);

      await _pump(tester, MzMaterialColumnPanel(details: filteredOne));
      expect(
        tester.widget<Checkbox>(find.byType(Checkbox)).onChanged,
        isNull,
      );

      await _pump(
        tester,
        Builder(
          builder: (context) =>
              MzMaterialTableSlots.columnChooser(context, filteredOne),
        ),
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, 'B'),
            )
            .onChanged,
        isNull,
      );
    },
  );

  testWidgets(
    'MzColumnPanel + MzMaterialColumnPanel with details.filtered remaps '
    'reorders into the full column order',
    (tester) async {
      late List<MzColumnNode> columns;
      late List<MzColumnReorderEnd> events;
      late MzColumnPanelDetails lastFiltered;

      List<MzColumnNode> makeColumns() => [
        for (final id in ['a', 'b', 'c', 'd', 'e'])
          MzColumn(
            id: id,
            title: id.toUpperCase(),
            width: const MzColumnWidth.fixed(100),
            text: (i) => '$id$i',
          ),
      ];

      List<Object> currentIds() => [
        for (final c in columns) (c as MzColumn).id,
      ];

      Future<void> pumpFilteredPanel(
        MzColumnPanelDetails Function(MzColumnPanelDetails) filter,
      ) async {
        columns = makeColumns();
        events = [];
        await _pump(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzColumnPanel(
              columns: columns,
              reordering: MzColumnReordering(
                onReorder: (e) {
                  if (e is MzColumnReorderEnd) {
                    events.add(e);
                    setState(() => columns = e.applyTo(columns));
                  }
                },
              ),
              builder: (context, details) {
                lastFiltered = filter(details);
                return MzMaterialColumnPanel(details: lastFiltered);
              },
            ),
          ),
        );
      }

      Future<void> dragColumn(
        String fromTitle,
        String overTitle, {
        required bool down,
      }) async {
        final fromCenter = tester.getCenter(
          find.byTooltip('Reorder $fromTitle'),
        );
        final overCenter = tester.getCenter(
          find.byTooltip('Reorder $overTitle'),
        );
        final targetY = overCenter.dy + (down ? 24 : -24);
        final midY = (fromCenter.dy + targetY) / 2;
        final drag = await tester.startGesture(fromCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await drag.moveTo(Offset(fromCenter.dx, midY));
        await tester.pump(const Duration(milliseconds: 100));
        await drag.moveTo(Offset(fromCenter.dx, targetY));
        await tester.pump(const Duration(milliseconds: 100));
        await drag.up();
        await tester.pumpAndSettle();
      }

      List<MzColumn> byIds(MzColumnPanelDetails d, Set<Object> ids) => [
        for (final c in d.columns)
          if (ids.contains(c.id)) c,
      ];

      // 1. Full [A, B, C, D, E], filtered [C, E]: drag C down below E ->
      // [A, B, D, E, C].
      await pumpFilteredPanel((d) => d.filtered(byIds(d, {'c', 'e'})));
      await dragColumn('C', 'E', down: true);
      expect(currentIds(), ['a', 'b', 'd', 'e', 'c']);
      expect(
        (events.single.columnId, events.single.from, events.single.to),
        (
          'c',
          2,
          4,
        ),
      );

      // 2. Full [A, B, C, D, E], filtered [B, C]: drag B down below C ->
      // [A, C, B, D, E].
      await pumpFilteredPanel((d) => d.filtered(byIds(d, {'b', 'c'})));
      await dragColumn('B', 'C', down: true);
      expect(currentIds(), ['a', 'c', 'b', 'd', 'e']);
      expect(
        (events.single.columnId, events.single.from, events.single.to),
        (
          'b',
          1,
          2,
        ),
      );

      // 3. Full [A, B, C, D, E], filtered [C, E]: drag E up before C ->
      // [A, B, E, C, D].
      await pumpFilteredPanel((d) => d.filtered(byIds(d, {'c', 'e'})));
      await dragColumn('E', 'C', down: false);
      expect(currentIds(), ['a', 'b', 'e', 'c', 'd']);
      expect(
        (events.single.columnId, events.single.from, events.single.to),
        (
          'e',
          4,
          2,
        ),
      );

      // 4. Chained .filtered(...) remaps step-by-step back into full order.
      await pumpFilteredPanel((d) {
        final step1 = d.filtered(byIds(d, {'a', 'c', 'd', 'e'}));
        return step1.filtered(byIds(step1, {'c', 'e'}));
      });
      await dragColumn('C', 'E', down: true);
      expect(currentIds(), ['a', 'b', 'd', 'e', 'c']);

      await pumpFilteredPanel((d) {
        final step1 = d.filtered(byIds(d, {'a', 'c', 'd', 'e'}));
        return step1.filtered(byIds(step1, {'c', 'e'}));
      });
      await dragColumn('E', 'C', down: false);
      expect(currentIds(), ['a', 'b', 'e', 'c', 'd']);

      // 5. Empty filtered list renders safely and move is a safe no-op.
      await pumpFilteredPanel((d) => d.filtered(const []));
      expect(find.byType(ListTile), findsNothing);
      expect(() => lastFiltered.move('c', 0), returnsNormally);
      expect(() => lastFiltered.move('c', 1), returnsNormally);
      await tester.pump();
      expect(events, isEmpty);
      expect(currentIds(), ['a', 'b', 'c', 'd', 'e']);
    },
  );
}

/// The app beside the panel: its columns and grouping, applying every
/// change it hears.
class _PanelApp extends ChangeNotifier {
  List<MzColumnNode> columns = [
    for (final id in ['a', 'b', 'c'])
      MzColumn(
        id: id,
        title: id.toUpperCase(),
        width: const MzColumnWidth.fixed(100),
        text: (i) => '$id$i',
        actions: id == 'c'
            ? ({...MzColumnAction.defaults}..remove(MzColumnAction.reorder))
            : MzColumnAction.defaults,
      ),
  ];
  List<Object> grouped = const [];

  MzColumn column(Object id) =>
      columns.whereType<MzColumn>().firstWhere((c) => c.id == id);

  void hide(Object id) {
    columns = [
      for (final c in columns)
        if (c is MzColumn && c.id == id) c.copyWith(hidden: true) else c,
    ];
  }

  void _apply(List<MzColumnNode> next) {
    columns = next;
    notifyListeners();
  }

  MzColumnHiding get hiding =>
      MzColumnHiding(onChanged: (c) => _apply(c.applyTo(columns)));
  MzTablePinning get pinning =>
      MzTablePinning(onPinChanged: (c) => _apply(c.applyTo(columns)));
  MzColumnReordering get reordering => MzColumnReordering(
    onReorder: (e) {
      if (e is MzColumnReorderEnd) _apply(e.applyTo(columns));
    },
  );
  MzTableGrouping get grouping => MzTableGrouping(
    groupedColumns: grouped,
    onGroupingChanged: (change) {
      grouped = change.columnIds;
      notifyListeners();
    },
  );
}
