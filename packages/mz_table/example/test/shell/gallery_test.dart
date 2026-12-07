import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSliver;
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/pages/editing/editing_widgets.dart';
import 'package:mz_table_example/shell/catalog.dart';
import 'package:mz_table_example/shell/gallery_app.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

import '../pages/page_test_utils.dart' show headerAt;

/// Desktop-sized, so pages lay out their control panels beside the table.
const _surface = Size(1600, 1000);

Future<GallerySettings> _pumpGallery(
  WidgetTester tester, {
  String? page,
  ThemeMode themeMode = ThemeMode.light,
  int rowCount = 20,
}) async {
  tester.view
    ..physicalSize = _surface
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final settings = GallerySettings(rowCount: rowCount, themeMode: themeMode);
  addTearDown(settings.dispose);
  await tester.pumpWidget(GalleryApp(settings: settings, initialPageId: page));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  return settings;
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  // Let debounce and save timers of the unmounted pages run out.
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  test('page ids are unique', () {
    final ids = [for (final e in galleryEntries) e.id];
    expect(ids.toSet(), hasLength(ids.length));
  });

  for (final entry in galleryEntries) {
    testWidgets('opens ${entry.id}', (tester) async {
      await _pumpGallery(tester, page: entry.id);
      expect(tester.takeException(), isNull);
      expect(find.text(entry.title), findsWidgets);
      await _unmount(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('every page opens from the navigation in dark RTL', (
    tester,
  ) async {
    final settings = await _pumpGallery(tester, themeMode: ThemeMode.dark);
    settings
      ..direction = TextDirection.rtl
      ..textScale = 1.25;
    await tester.pump();
    for (final entry in galleryEntries) {
      final tile = find.byKey(ValueKey('nav-${entry.id}'));
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('gallery-nav')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(tile);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull, reason: entry.id);
    }
    await _unmount(tester);
  });

  testWidgets('navigation search narrows the pages', (tester) async {
    await _pumpGallery(tester);
    await tester.enterText(
      find.byKey(const ValueKey('gallery-search')),
      'TableText',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('nav-export')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-quick-start')), findsNothing);
    await _unmount(tester);
  });

  testWidgets('the abbreviated headers of the tooltips page have tooltips', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'tooltips');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    for (final (header, tooltip) in [
      ('#', 'Employee number'),
      ('Util.', 'Utilization (painted bar)'),
      ('Sal.', 'Annual salary'),
    ]) {
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      // Onto the painted header cell (it enters the header row, then
      // hovers the cell), the hover wait, then the bubble's frame and fade.
      final at = headerAt(tester, header);
      await mouse.moveTo(at - const Offset(0, 2));
      await tester.pump();
      await mouse.moveTo(at);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text(tooltip), findsOneWidget, reason: header);
    }
    await mouse.removePointer();
    await _unmount(tester);
  });

  testWidgets('the highlight rules page edits rules and saves them', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'highlight-rules');
    // One tile per rule, each with a Remove button.
    int rules() => find.byTooltip('Remove').evaluate().length;
    final tiles = find.descendant(
      of: find.byKey(const ValueKey('rules-list')),
      matching: find.byType(ListTile),
    );
    String subtitle(int at) => tester
        .widgetList<ListTile>(tiles)
        .map((t) => (t.subtitle! as Text).data!)
        .elementAt(at);
    String title(int at) => tester
        .widgetList<ListTile>(tiles)
        .map((t) => ((t.title! as Row).children.last as Expanded).child)
        .map((t) => (t as Text).data!)
        .elementAt(at);
    final marks = tester.widget<MzTable>(find.byType(MzTable)).cellMarks!;
    expect(rules(), 6);
    // The top 10 % of salaries are bold green with an arrow (rows are
    // keyed by the id's text).
    final top = [
      for (var id = 0; id < 20; id++)
        if (marks.iconAt('$id', 'salary') != null) '$id',
    ];
    expect(top, hasLength(2));
    expect(
      marks
          .formatAt(top.first, 'salary')
          ?.textStyle
          ?.resolve(MzTableStates.none)
          ?.fontWeight,
      FontWeight.bold,
    );

    // Add a rule in the editor dialog.
    await tester.ensureVisible(find.text('Add rule…'));
    await tester.tap(find.text('Add rule…'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Value (number, text or date)'),
      '100000',
    );
    await tester.tap(find.byKey(const ValueKey('rule-save')));
    await tester.pumpAndSettle();
    expect(rules(), 7);
    expect(subtitle(6), 'salary · > 100000');

    // Remove the first; the rules save after a delay.
    await tester.tap(find.byTooltip('Remove').first);
    await tester.pump(const Duration(seconds: 1));
    expect(rules(), 6);
    expect(title(0), 'Top 10 % salary');

    // Leave and come back: the saved rules are restored.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await _pumpGallery(tester, page: 'highlight-rules');
    await tester.pump(const Duration(milliseconds: 100));
    expect(rules(), 6);
    expect(title(0), 'Top 10 % salary');
    expect(subtitle(5), 'salary · > 100000');
    await tester.ensureVisible(find.text('Forget saved rules'));
    await tester.tap(find.text('Forget saved rules'));
    await _unmount(tester);
  });

  // On the web, keyboard focus on a panel control drops when the semantics
  // tree moves under it: a Material Slider mounting or unmounting adds or
  // removes an overlay entry, and a ListView panel regrouped its controls
  // when it started or stopped overflowing (both seen on pin-budget).
  testWidgets('Tab finishes the page controls before the navigation', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'saved-views');
    bool inNav() =>
        primaryFocus?.context?.findAncestorWidgetOfExactType<ListView>()?.key ==
        const ValueKey('gallery-nav');
    final save = find.widgetWithText(OutlinedButton, 'Save current as…');
    Focus.of(
      tester.element(find.descendant(of: save, matching: find.byType(Text))),
    ).requestFocus();
    await tester.pump();
    expect(find.ancestor(of: save, matching: find.byType(Card)), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(inNav(), isFalse);
    // From the first nav entry, Tab walks the nav, not the page.
    Focus.of(
      tester.element(
        find.descendant(
          of: find.byKey(const ValueKey('nav-quick-start')),
          matching: find.byType(Text),
        ),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(inNav(), isTrue);
    await _unmount(tester);
  });

  testWidgets('the Cupertino look takes the tokens from a Cupertino theme and '
      "shows the table's own menus", (tester) async {
    await _pumpGallery(tester, page: 'quick-start');
    expect(find.byType(MzMaterialTableTheme), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('toggle-look')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cupertino').last);
    await tester.pumpAndSettle();
    final table = tester.element(find.byType(MzTable).first);
    expect(
      MzTableTokens.of(table).colors.primary.toARGB32(),
      CupertinoColors.systemBlue.color.toARGB32(),
    );
    expect(find.byType(MzMaterialTableTheme), findsNothing);
    // Dark: the dark system blue.
    GallerySettingsScope.of(table).themeMode = ThemeMode.dark;
    await tester.pumpAndSettle();
    final dark = tester.element(find.byType(MzTable).first);
    expect(
      MzTableTokens.of(dark).colors.primary.toARGB32(),
      CupertinoColors.systemBlue.darkColor.toARGB32(),
    );
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('an app bar menu focuses the current choice', (tester) async {
    await _pumpGallery(tester, page: 'quick-start');
    await tester.tap(find.byKey(const ValueKey('toggle-density')));
    await tester.pumpAndSettle();
    final item = primaryFocus?.context
        ?.findAncestorWidgetOfExactType<PopupMenuItem<MzTableDensity>>();
    expect(item?.value, MzTableDensity.standard);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('toggle-density')),
        matching: find.text(
          MzTableDensity.values[MzTableDensity.standard.index + 1].name,
        ),
      ),
      findsOneWidget,
    );
    await _unmount(tester);
  });

  testWidgets('the app bar menus are tap targets of at least 48 pixels', (
    tester,
  ) async {
    // Smaller ones are hard to hit with a finger, and on the web, with
    // semantics on, the wrapped tooltip of one took the taps meant for
    // the page's Full screen button below it on a phone.
    await _pumpGallery(tester, page: 'quick-start');
    for (final key in [
      'toggle-text-scale',
      'toggle-look',
      'toggle-density',
      'toggle-rows',
    ]) {
      final size = tester.getSize(find.byKey(ValueKey(key)));
      expect(size.width, greaterThanOrEqualTo(48), reason: key);
      expect(size.height, greaterThanOrEqualTo(48), reason: key);
    }
    await _unmount(tester);
  });

  testWidgets('a choice control is one semantics node with its label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pumpGallery(tester, page: 'table-theme');
    final choice = find.byKey(const ValueKey('choice-Behavior'));
    await tester.ensureVisible(choice);
    await tester.pumpAndSettle();
    // The floating label is not a node of its own: on the web its rect
    // drifted and re-sorted the panel, dropping keyboard focus.
    final node = tester.getSemantics(choice);
    expect(node.label, contains('Behavior'));
    expect(node.label, contains('normal'));
    handle.dispose();
    await _unmount(tester);
  });

  testWidgets('a button that relabels itself keeps keyboard focus', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'stress');
    final start = find.widgetWithText(OutlinedButton, 'Scroll stress (8 s)');
    await tester.ensureVisible(start);
    await tester.pumpAndSettle();
    Focus.of(
      tester.element(find.descendant(of: start, matching: find.byType(Text))),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final stop = find.widgetWithText(OutlinedButton, 'Stop');
    expect(stop, findsOneWidget);
    expect(
      Focus.of(
        tester.element(find.descendant(of: stop, matching: find.byType(Text))),
      ).hasPrimaryFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(start, findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('the rating editor names its stars', (tester) async {
    final handle = tester.ensureSemantics();
    final draft = MzEditDraft();
    addTearDown(draft.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MzTableTheme(
          data: MzTableThemeData(
            tokens: MzTableTokens.fromMaterial(ThemeData()),
          ),
          child: Material(
            child: RatingStarsEditor(
              cell: const MzTableVicinity(row: 0, column: 'rating'),
              draft: draft,
            ),
          ),
        ),
      ),
    );
    for (var i = 1; i <= 5; i++) {
      expect(find.bySemanticsLabel('Rate $i of 5'), findsOneWidget);
    }
    handle.dispose();
  });

  testWidgets('the custom rows page shows and hides its custom rows', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'custom-rows', rowCount: 60);
    expect(find.textContaining('custom row of the rows source'), findsOne);
    expect(find.byTooltip('Group actions'), findsWidgets);
    final banner = find.byKey(const ValueKey('switch-Summary banner'));
    await tester.ensureVisible(banner);
    await tester.tap(banner);
    await tester.pump();
    expect(find.textContaining('custom row of the rows source'), findsNothing);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('the group drag page moves a line into another phase', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'group-drag');
    expect(find.textContaining('No lines in'), findsNothing);
    // Drag the first Design line (below the header and the Design row)
    // with the mouse down among the Build lines.
    final table = tester.getTopLeft(
      find.byKey(const ValueKey('group-drag-table')),
    );
    final from = table + const Offset(300, 112);
    final to = from + const Offset(0, 240);
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    const steps = 20;
    final step = Offset(0, (to.dy - from.dy + 12) / steps);
    for (var i = 0; i < steps; i++) {
      await gesture.moveBy(step);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('MzRowMove('), findsWidgets);
    await _unmount(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('the custom rows page switches group looks', (tester) async {
    await _pumpGallery(tester, page: 'custom-rows', rowCount: 60);
    final look = find.byKey(const ValueKey('choice-Group look'));
    for (final option in [
      'Rail (MzGroupDecoration.rail)',
      'Tint per level',
      'Plain',
    ]) {
      await tester.ensureVisible(look);
      await tester.tap(look);
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    final scrolledPast = find.byKey(const ValueKey('switch-Pinned group rows'));
    await tester.ensureVisible(scrolledPast);
    await tester.tap(scrolledPast);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Group actions'), findsWidgets);
    await _unmount(tester);
  });

  testWidgets('the header page moves the sort icon and arranges parts', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'header-hooks');
    await tester.tap(find.text('ID').first);
    await tester.pump();
    final position = find.byKey(const ValueKey('choice-Sort icon position'));
    for (final option in ['After the label', 'Start of cell']) {
      await tester.ensureVisible(position);
      await tester.tap(position);
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(find.byIcon(Icons.more_vert), findsNothing);
    final parts = find.byKey(const ValueKey('switch-Parts builder'));
    await tester.ensureVisible(parts);
    await tester.tap(parts);
    await tester.pump();
    // The arrangement shows every menu button and the sort badge.
    expect(find.byIcon(Icons.more_vert), findsWidgets);
    expect(find.text('↑'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('the flashing page flashes the cells a tick changes', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'flashing');
    final running = find.byKey(const ValueKey('switch-Running'));
    await tester.ensureVisible(running);
    await tester.tap(running);
    await tester.pump();
    int flashing() {
      final table = tester.widget<MzTable>(find.byType(MzTable));
      final marks = table.cellMarks!;
      var n = 0;
      final rows = table.delegate;
      for (var i = 0; i < rows.rowCount; i++) {
        for (final column in marks.markedColumns) {
          if (marks.flashesAt(rows.rowKey(i)!, column)) n++;
        }
      }
      return n;
    }

    expect(flashing(), 0);
    await tester.ensureVisible(find.text('Tick once'));
    await tester.tap(find.text('Tick once'));
    await tester.pump();
    expect(flashing(), greaterThan(0));
    // The flashes fade out and the table stops repainting them.
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('the clipboard page clears a cell with undo and a dirty mark', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'clipboard');
    final table = tester.widget<MzTable>(find.byType(MzTable));
    final marks = table.cellMarks!;
    // A click on a Name cell selects it as a range of one cell.
    // The header paints its labels: the cell 60 px under the Name header's
    // center.
    final header = headerAt(tester, 'Name');
    await tester.tapAt(header + const Offset(0, 60));
    await tester.pump();
    final range = table.controller!.range.ranges.last;
    expect(range.anchorColumn, 'name');
    // The range is a row index; the marks are by row key. A write gives
    // the row a new item (the data writes copies): read the shown one.
    final row = table.delegate.rowKey(range.anchorRow)!;
    String shownName() =>
        (tester.widget<MzTable>(find.byType(MzTable)).delegate
                as ItemRows<Employee>)
            .itemAt(range.anchorRow)!
            .name;
    final name = shownName();
    expect(name, isNotEmpty);
    expect(marks.isDirtyAt(row, 'name'), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(shownName(), '');
    expect(marks.isDirtyAt(row, 'name'), isTrue);

    Finder button(String label) => find.widgetWithText(OutlinedButton, label);
    await tester.ensureVisible(button('Undo'));
    await tester.tap(button('Undo'));
    await tester.pump();
    expect(shownName(), name);
    await tester.ensureVisible(button('Accept changes'));
    await tester.tap(button('Accept changes'));
    await tester.pump();
    expect(marks.isDirtyAt(row, 'name'), isFalse);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('the export page writes the current view', (tester) async {
    await _pumpGallery(tester, page: 'export');
    String preview() => tester
        .widget<SelectableText>(
          find.descendant(
            of: find.byKey(const ValueKey('export-preview')),
            matching: find.byType(SelectableText),
          ),
        )
        .data!;
    final csv = const LineSplitter().convert(preview());
    expect(csv.first, startsWith('ID,Name,'));
    // A row per employee, then the totals.
    expect(csv, hasLength(1 + 20 + 1));
    expect(csv.last, startsWith('Total,'));
    final group = find.byKey(const ValueKey('switch-Group by Department'));
    await tester.ensureVisible(group);
    await tester.tap(group);
    await tester.pump();
    expect(preview(), contains('\nDepartment: '));
    final active = find.byKey(const ValueKey('switch-Only active employees'));
    await tester.ensureVisible(active);
    await tester.tap(active);
    await tester.pump();
    expect(
      const LineSplitter().convert(preview()).length,
      lessThan(csv.length + 6),
    );
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('the rich text page paints spans and switches them off', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'rich-text');
    MzColumn profile() =>
        MzColumnPlan(tester.widget<MzTable>(find.byType(MzTable)).columns)
            .columnById('profile')!;
    expect(profile().richText, isNotNull);
    final rich = find.byKey(const ValueKey('switch-Rich text'));
    await tester.ensureVisible(rich);
    await tester.tap(rich);
    await tester.pump();
    expect(profile().richText, isNull);
    final auto = find.byKey(const ValueKey('switch-Size rows to content'));
    await tester.ensureVisible(auto);
    await tester.tap(auto);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('the forecasting page shows a units row per cost code', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'forecasting');
    MzTable table() => tester.widget(find.byType(MzTable));
    int units() {
      final rows = table().delegate;
      var n = 0;
      for (var i = 0; i < rows.rowCount; i++) {
        if (rows.rowKey(i) case ('extra', ('units', _))) n++;
      }
      return n;
    }

    expect(units(), greaterThan(0));
    final toggle = find.byKey(
      const ValueKey('switch-Units (LF) row in each group'),
    );
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    expect(units(), 0);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('the advanced log outlines its row editors and has a tablet '
      'gutter', (tester) async {
    await _pumpGallery(tester, page: 'advanced-log');
    final table = tester.widget<MzTable>(find.byType(MzTable));
    var first = 0;
    while (!table.delegate.rowKindAt(first).isRow) {
      first++;
    }
    // The description cell's editor opens (an active cursor).
    table.controller!.cursor.value = MzCellPosition(
      row: first,
      rowKey: table.delegate.rowKey(first),
      column: 'description',
      active: true,
    );
    await tester.pump();
    await tester.pump();
    // The Material editor boxes (an InputDecorator around each editor's
    // EditableText).
    final fields = find.descendant(
      of: find.byType(MzTable),
      matching: find.byType(InputDecorator),
    );
    expect(fields, findsWidgets);
    expect(
      tester.widget<InputDecorator>(fields.first).decoration.border,
      isA<OutlineInputBorder>(),
    );
    table.controller!.cursor.clear();
    await tester.pump();
    final tablet = find.byKey(const ValueKey('switch-Tablet layout (gutter)'));
    await tester.ensureVisible(tablet);
    await tester.tap(tablet);
    await tester.pump();
    // The gutter replaces the checkbox column: the table shows none.
    final shown = tester.widget<MzTable>(find.byType(MzTable));
    expect(
      MzColumnPlan(shown.columns).leaves.where((c) => c.id == 'select'),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('the crew hours page greys zero lines with rich text', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'crew-hours');
    final table = tester.widget<MzTable>(find.byType(MzTable));
    // The page passes its columns to the table (it has no controller).
    final column = mzLeaves(table.columns).firstWhere((c) => c.id == 'a0');
    // Row 0 is the pinned Units row; row 1 is the first crew line.
    final span = column.richText!(1)!;
    expect(span.toPlainText(), column.text!(1));
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('the crew hours days keep apart on a phone', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = GallerySettings(rowCount: 20);
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      GalleryApp(settings: settings, initialPageId: 'crew-hours'),
    );
    await tester.pump(const Duration(milliseconds: 100));
    final days = [
      for (final (i, name) in const [
        'Mon',
        'Tue',
        'Wed',
        'Thu',
        'Fri',
        'Sat',
        'Sun',
      ].indexed)
        tester.getRect(find.text('$name Jul ${7 + i}')),
    ];
    for (var d = 1; d < days.length; d++) {
      expect(days[d].left - days[d - 1].right, greaterThanOrEqualTo(4));
    }
    await _unmount(tester);
  });

  testWidgets('pin-budget switches keep the sliders mounted', (tester) async {
    await _pumpGallery(tester, page: 'pin-budget');
    expect(find.byKey(const ValueKey('gallery-controls')), isNot(findsNothing));
    expect(
      find.ancestor(
        of: find.byType(SwitchListTile).first,
        matching: find.byType(SliverList),
      ),
      findsNothing,
    );
    for (final label in ['maxLeading', 'maxTrailing', 'minBody']) {
      final toggle = find.byKey(ValueKey('switch-$label'));
      final sliders = tester.elementList(find.byType(Slider)).toList();
      for (var i = 0; i < 2; i++) {
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pump();
        expect(tester.elementList(find.byType(Slider)).toList(), sliders);
      }
    }
    await _unmount(tester);
  });

  testWidgets('no page overflows or overlaps its pinned columns on a phone', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = GallerySettings(rowCount: 20);
    addTearDown(settings.dispose);
    final problems = <String>[];
    for (final entry in galleryEntries) {
      await tester.pumpWidget(
        GalleryApp(
          key: ValueKey(entry.id),
          settings: settings,
          initialPageId: entry.id,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      for (Object? e; (e = tester.takeException()) != null;) {
        problems.add('${entry.id}: threw ${e.toString().split('\n').first}');
      }
      final tables = find.byWidgetPredicate((w) => w is MzTable);
      for (final (i, table) in tester.widgetList<MzTable>(tables).indexed) {
        // The columns as the table solves them at its width.
        final width = tester.getSize(tables.at(i)).width;
        final result = MzColumnPlan(
          table.columns,
          pinning: table.pinning,
        ).solve(width);
        final pinned = result.leadingPinnedWidth + result.trailingPinnedWidth;
        if (pinned > result.viewportWidth + 0.5) {
          problems.add(
            '${entry.id}: ${pinned.round()} > '
            '${result.viewportWidth.round()}',
          );
        }
      }
    }
    await _unmount(tester);
    expect(problems, isEmpty);
  });

  testWidgets('the table keeps its state across the panel breakpoint', (
    tester,
  ) async {
    await _pumpGallery(tester, page: 'quick-start');
    // The stateless table keeps its state in its sliver table.
    final table = find.descendant(
      of: find.byType(MzTable),
      matching: find.byType(MzSliverTable),
    );
    final before = tester.state(table);
    tester.view.physicalSize = const Size(1200, 1000);
    await tester.pump();
    expect(find.text('Options'), findsOneWidget);
    expect(tester.state(table), same(before));
    // The navigation folds into a drawer.
    tester.view.physicalSize = const Size(900, 1000);
    await tester.pump();
    expect(tester.state(table), same(before));
    tester.view.physicalSize = _surface;
    await tester.pump();
    expect(tester.state(table), same(before));
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  group('deferred editor', () {
    Finder inList(Finder matching) =>
        find.descendant(of: find.byType(MzSliver), matching: matching);
    Finder textOf(String text) =>
        inList(find.byWidgetPredicate((w) => w is Text && w.data == text));

    testWidgets('a note cell mounts a text field only while edited', (
      tester,
    ) async {
      await _pumpGallery(tester, page: 'deferred-editor', rowCount: 500);
      final fields = inList(find.byType(TextField));
      expect(fields, findsNothing);
      await tester.tap(textOf('Add a note').first);
      await tester.pump();
      expect(fields, findsOneWidget);
      await tester.enterText(fields, 'call back');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(fields, findsNothing);
      expect(textOf('call back'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('rows leave room for the row label on a phone', (tester) async {
      await _pumpGallery(tester, page: 'deferred-editor');
      tester.view.physicalSize = const Size(360, 640);
      await tester.pumpAndSettle();
      final label = inList(
        find.byWidgetPredicate(
          (w) => w is Text && (w.data?.startsWith('Row 0 ') ?? false),
        ),
      );
      expect(tester.getSize(label).width, greaterThan(72));
      await _unmount(tester);
    });
  });
}
