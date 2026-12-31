// The column menu's dialogs (columns/mz_column_menu.dart,
// mz_column_menu_host.dart): "Filter…" (MzColumnMenu.filterDialog) shows
// the column's filter box, or with a checklist its value checklist, on a
// route through its slot (MzTableSlots.showFilterBox, .showFilterDialog),
// as legacy did; "Columns…" (MzColumnMenu.columnChooser) a checklist of
// every column, built in the table's one menu anchor over a barrier by
// MzTableSlots.columnChooserBuilder. Each shows only with its setting and
// its callback, in legacy's sections, nothing without its slot (legacy
// showed none), reports through the feature's callback
// (MzTableFiltering.onChanged, MzColumnHiding.onChanged), and the chooser
// shows the app's columns once the app gives them back: the table keeps
// no filter and no visibility.
//
// Ported from test/legacy/columns/mz_column_menu_test.dart (the "Filter…"
// and chooser cases) and test/legacy/columns/mz_column_hiding_events_test
// .dart (the chooser's checkbox). Contract change (blueprint 2.15, the
// chooser reads the live columns): the chooser is not a route that
// records what the user asked (legacy's _MzAskedVisibility); it is built
// as the table builds, from the app's columns.

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart' show MzPlainButton;

import '../support/row_counters.dart';
import '../support/table_harness.dart';

List<MzColumnNode> _columns({Set<Object> hidden = const {}}) => [
  for (final (id, title) in [
    ('name', 'Name'),
    ('city', 'City'),
    ('age', 'Age'),
  ])
    MzColumn(
      id: id,
      title: title,
      width: const MzColumnWidth.fixed(150),
      hidden: hidden.contains(id),
      actions: id == 'age'
          ? ({...MzColumnAction.defaults}..remove(MzColumnAction.hide))
          : MzColumnAction.defaults,
      text: (i) => '$id$i',
    ),
];

Future<void> _openMenu(WidgetTester tester, String title) async {
  final row = renderRow(tester, headerRow());
  final rect = row.debugCellRects[title.toLowerCase()]!;
  await tester.tapAt(row.localToGlobal(rect.center), buttons: kSecondaryButton);
  await tester.pumpAndSettle();
}

/// The app's side: the filter inputs and hidden columns it keeps, and
/// whether it applies what the table reports.
class _App extends ChangeNotifier {
  Map<Object, MzColumnFilterInput> inputs = const {};
  Set<Object> hidden = const {};
  bool applies = true;
  final filters = <MzFilterChange>[];
  final hiding = <MzColumnHidingChange>[];

  void filter(MzFilterChange change) {
    filters.add(change);
    if (!applies) return;
    inputs = change.applyTo(inputs);
    notifyListeners();
  }

  void hide(MzColumnHidingChange change) {
    hiding.add(change);
    if (!applies || change is! MzColumnVisibilityChange) return;
    hidden = {
      for (final id in hidden)
        if (!change.columnIds.contains(id)) id,
      if (!change.visible) ...change.columnIds,
    };
    notifyListeners();
  }

  void setInputs(Map<Object, MzColumnFilterInput> value) {
    inputs = value;
    notifyListeners();
  }
}

const ValueKey<String> _chooserKey = ValueKey('chooser');

/// A plain chooser look: a button per column, checked while it shows,
/// and Done.
Widget _chooser(BuildContext context, MzColumnPanelDetails details) {
  final setVisible = details.setVisible;
  return Column(
    key: _chooserKey,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (index, column) in details.columns.indexed)
        if (details.isVisible(column.id) case final visible)
          MzPlainButton(
            autofocus: index == 0,
            checked: visible,
            onPressed:
                setVisible != null &&
                    (!visible || column.actions.contains(MzColumnAction.hide))
                ? () => setVisible(column.id, visible: !visible)
                : null,
            child: Text(column.label),
          ),
      MzPlainButton(onPressed: details.onClose, child: const Text('Done')),
    ],
  );
}

void main() {
  late _App app;
  late List<MzColumnFilterField> boxes;
  late List<MzColumnFilterDetails> checklists;
  setUp(() {
    app = _App();
    boxes = [];
    checklists = [];
  });
  tearDown(() => app.dispose());

  Widget table({
    MzColumnMenu menu = const MzColumnMenu(
      filterDialog: true,
      columnChooser: true,
    ),
    bool filters = true,
    bool hides = true,
    bool slots = true,
  }) => MzTableSlots(
    showFilterBox: slots ? (context, field) async => boxes.add(field) : null,
    showFilterDialog: slots
        ? (context, details) async => checklists.add(details)
        : null,
    columnChooserBuilder: slots ? _chooser : null,
    child: ListenableBuilder(
      listenable: app,
      builder: (context, _) => MzTable.builder(
        rowCount: 20,
        columns: _columns(hidden: app.hidden),
        itemExtent: 30,
        columnMenu: menu,
        filtering: MzTableFiltering(
          onChanged: filters ? app.filter : null,
          filterRow: false,
          inputs: app.inputs,
        ),
        columnHiding: hides ? MzColumnHiding(onChanged: app.hide) : null,
      ),
    ),
  );

  Finder dialog() => find.byKey(_chooserKey);

  group('the entries', () {
    testWidgets('show with their setting and callback, in legacy order', (
      tester,
    ) async {
      await pumpApp(tester, table());
      await _openMenu(tester, 'City');
      final filter = tester.getTopLeft(find.text('Filter…')).dy;
      final hide = tester.getTopLeft(find.text('Hide column')).dy;
      final columns = tester.getTopLeft(find.text('Columns…')).dy;
      // "Filter…" in the filter and group section, "Columns…" last.
      expect(filter, lessThan(hide));
      expect(hide, lessThan(columns));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      // Off without their settings.
      await pumpApp(tester, table(menu: const MzColumnMenu()));
      await _openMenu(tester, 'City');
      expect(find.text('Filter…'), findsNothing);
      expect(find.text('Columns…'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      // Off without their callbacks.
      await pumpApp(tester, table(filters: false, hides: false));
      await _openMenu(tester, 'City');
      expect(find.text('Filter…'), findsNothing);
      expect(find.text('Columns…'), findsNothing);
    });

    testWidgets('"Filter…" shows only for a column with a box', (tester) async {
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 20,
          columns: [
            ..._columns(),
            MzColumn(
              id: 'none',
              title: 'None',
              width: const MzColumnWidth.fixed(150),
              filterKind: MzFilterInputKind.none,
              text: (i) => '$i',
            ),
          ],
          itemExtent: 30,
          columnMenu: const MzColumnMenu(filterDialog: true),
          filtering: MzTableFiltering(onChanged: app.filter, filterRow: false),
        ),
      );
      await _openMenu(tester, 'None');
      expect(find.text('Filter…'), findsNothing);
    });

    test('MzColumnMenu compares its settings', () {
      expect(
        const MzColumnMenu(filterDialog: true, columnChooser: true),
        const MzColumnMenu(filterDialog: true, columnChooser: true),
      );
      expect(
        const MzColumnMenu(filterDialog: true),
        isNot(const MzColumnMenu()),
      );
      expect(
        const MzColumnMenu(checklist: MzValueChecklist(maxValues: 5)),
        isNot(const MzColumnMenu(checklist: MzValueChecklist())),
      );
      expect(
        const MzColumnMenu(columnChooser: true).hashCode,
        const MzColumnMenu(columnChooser: true).hashCode,
      );
    });
  });

  group('the "Filter…" dialog', () {
    testWidgets("shows the column's box through its slot; it reports", (
      tester,
    ) async {
      app.inputs = const {
        'city': MzColumnFilterInput(columnId: 'city', text: 'c'),
      };
      await pumpApp(tester, table());
      await _openMenu(tester, 'City');
      await tester.tap(find.text('Filter…'));
      await tester.pumpAndSettle();
      // The menu closed; the slot got the column's box as it is now.
      expect(find.text('Filter…'), findsNothing);
      final field = boxes.single;
      expect(field.column.id, 'city');
      expect(field.kind, MzFilterInputKind.text);
      expect(field.input?.text, 'c');
      expect(field.label, 'Filter City');
      expect(checklists, isEmpty);
      field.onChanged(const MzColumnFilterInput(columnId: 'city', text: 'x'));
      await tester.pump();
      expect(app.filters.single.input.text, 'x');
      expect(app.inputs['city']?.text, 'x');
    });

    testWidgets('with a checklist, the value checklist over the counts', (
      tester,
    ) async {
      final counts = <MzColumn>[];
      await pumpApp(
        tester,
        MzTableSlots(
          showFilterBox: (context, field) async => boxes.add(field),
          showFilterDialog: (context, details) async => checklists.add(details),
          child: MzTable.builder(
            rowCount: 20,
            columns: _columns(),
            itemExtent: 30,
            columnMenu: const MzColumnMenu(
              filterDialog: true,
              checklist: MzValueChecklist(maxValues: 2),
            ),
            filtering: MzTableFiltering(
              onChanged: app.filter,
              filterRow: false,
              countsFor: (column) {
                counts.add(column);
                return column.id == 'city'
                    ? const {'Oslo': 2, 'Rome': 1}
                    : null;
              },
            ),
          ),
        ),
      );
      await _openMenu(tester, 'City');
      await tester.tap(find.text('Filter…'));
      await tester.pumpAndSettle();
      final details = checklists.single;
      expect(details.title, 'Filter City');
      expect(details.values, ['Oslo', 'Rome']);
      expect(details.counts, {'Oslo': 2, 'Rome': 1});
      // The counts were read once, as it opened.
      expect(counts, hasLength(1));
      details.onChanged(
        const MzColumnFilterInput(columnId: 'city', values: {'Oslo'}),
      );
      expect(app.filters.single.input.values, {'Oslo'});
      // No counts (the app gave none): the column's box.
      await _openMenu(tester, 'Name');
      await tester.tap(find.text('Filter…'));
      await tester.pumpAndSettle();
      expect(boxes.single.column.id, 'name');
      expect(checklists, hasLength(1));
    });

    testWidgets(
      'Filter… and Columns… are omitted when their slots are not provided',
      (tester) async {
        await pumpApp(tester, table(slots: false));
        await _openMenu(tester, 'City');
        expect(find.text('Hide column'), findsOneWidget);
        expect(find.text('Filter…'), findsNothing);
        expect(find.text('Columns…'), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        // Only showFilterBox provided -> Filter… shows, Columns… omitted.
        await pumpApp(
          tester,
          MzTableSlots(
            showFilterBox: (context, field) async => boxes.add(field),
            child: MzTable.builder(
              rowCount: 4,
              columns: _columns(),
              columnMenu: const MzColumnMenu(
                filterDialog: true,
                columnChooser: true,
              ),
              filtering: MzTableFiltering(
                onChanged: app.filter,
                filterRow: false,
              ),
              columnHiding: MzColumnHiding(onChanged: app.hide),
            ),
          ),
        );
        await _openMenu(tester, 'City');
        expect(find.text('Filter…'), findsOneWidget);
        expect(find.text('Columns…'), findsNothing);
      },
    );

    testWidgets(
      'column menu filter dialogs inherit Localizations.override and scoped '
      'MzTableTheme',
      (tester) async {
        MzTableThemeData? seenBoxTheme;
        MzTableLocalizations? seenBoxStrings;
        MzTableThemeData? seenDialogTheme;
        MzTableLocalizations? seenDialogStrings;
        const customTheme = MzTableThemeData(dataRowHeight: 77);

        Widget buildTable({required bool withChecklist}) => Builder(
          builder: (context) => Localizations.override(
            context: context,
            delegates: const [_CustomMenuL10nDelegate()],
            child: MzTableTheme(
              data: customTheme,
              child: MzTableSlots(
                showFilterBox: (ctx, _) async {
                  seenBoxTheme = MzTableTheme.maybeOf(ctx);
                  seenBoxStrings = MzTableLocalizations.of(ctx);
                },
                showFilterDialog: (ctx, _) async {
                  seenDialogTheme = MzTableTheme.maybeOf(ctx);
                  seenDialogStrings = MzTableLocalizations.of(ctx);
                },
                child: MzTable.builder(
                  rowCount: 4,
                  columns: _columns(),
                  columnMenu: MzColumnMenu(
                    filterDialog: true,
                    checklist: withChecklist ? const MzValueChecklist() : null,
                  ),
                  filtering: MzTableFiltering(
                    onChanged: app.filter,
                    filterRow: false,
                    countsFor: withChecklist ? (_) => const {'City0': 1} : null,
                  ),
                ),
              ),
            ),
          ),
        );

        await pumpApp(tester, buildTable(withChecklist: false));
        await _openMenu(tester, 'City');
        await tester.tap(find.text('FILTER_CUSTOM'));
        await tester.pumpAndSettle();
        expect(seenBoxTheme?.dataRowHeight, 77);
        expect(seenBoxStrings?.apply, 'APPLY_CUSTOM');

        await pumpApp(tester, buildTable(withChecklist: true));
        await _openMenu(tester, 'City');
        await tester.tap(find.text('FILTER_CUSTOM'));
        await tester.pumpAndSettle();
        expect(seenDialogTheme?.dataRowHeight, 77);
        expect(seenDialogStrings?.apply, 'APPLY_CUSTOM');
      },
    );
  });

  group('the column chooser', () {
    testWidgets('lists every column, hidden ones too; a box reports', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      app.hidden = {'name'};
      await pumpApp(tester, table());
      await _openMenu(tester, 'City');
      await tester.tap(find.text('Columns…'));
      await tester.pumpAndSettle();
      expect(dialog(), findsOneWidget);
      expect(
        find.descendant(of: dialog(), matching: find.text('Name')),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(of: dialog(), matching: find.text('City')),
      );
      await tester.pump();
      final change = app.hiding.single as MzColumnVisibilityChange;
      expect(change.columnIds, ['city']);
      expect(change.visible, isFalse);
      // The app applied it: the chooser and the table show it.
      expect(
        tester.getSemantics(
          find.descendant(of: dialog(), matching: find.text('City')),
        ),
        isSemantics(isChecked: false),
      );
      expect(renderRow(tester, headerRow()).debugCellRects['city'], isNull);
      // The hidden one shows again.
      await tester.tap(
        find.descendant(of: dialog(), matching: find.text('Name')),
      );
      await tester.pump();
      expect((app.hiding.last as MzColumnVisibilityChange).visible, isTrue);
      expect(app.hidden, {'city'});
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(dialog(), findsNothing);
      semantics.dispose();
    });

    testWidgets("a change the app refuses shows the app's columns", (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      app.applies = false;
      await pumpApp(tester, table());
      await _openMenu(tester, 'City');
      await tester.tap(find.text('Columns…'));
      await tester.pumpAndSettle();
      final city = find.descendant(of: dialog(), matching: find.text('City'));
      await tester.tap(city);
      await tester.pump();
      expect(app.hiding, hasLength(1));
      expect(tester.getSemantics(city), isSemantics(isChecked: true));
      // Asked again: reported again, nothing recorded on the table's side.
      await tester.tap(city);
      await tester.pump();
      expect(app.hiding, hasLength(2));
      expect((app.hiding.last as MzColumnVisibilityChange).visible, isFalse);
      semantics.dispose();
    });

    testWidgets('a column without the hide action is never hidden', (
      tester,
    ) async {
      await pumpApp(tester, table());
      await _openMenu(tester, 'City');
      await tester.tap(find.text('Columns…'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: dialog(), matching: find.text('Age')),
      );
      await tester.pump();
      expect(app.hiding, isEmpty);
    });

    testWidgets('the keys walk it: the first entry has the focus', (
      tester,
    ) async {
      await pumpApp(tester, table());
      await _openMenu(tester, 'City');
      await tester.tap(find.text('Columns…'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(app.hiding.single.columnIds, ['city']);
    });
  });

  testWidgets('opening and closing the chooser builds no row', (tester) async {
    await pumpApp(tester, table());
    final counters = RowCounters(tableRows);
    await counters.record(() async {
      await _openMenu(tester, 'City');
      await tester.tap(find.text('Columns…'));
      await tester.pumpAndSettle();
      expect(dialog(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(dialog(), findsNothing);
    });
    expect(counters.buildCount, 0);
    expect(counters.layouts, 0);
  });

  testWidgets('the barrier closes the chooser', (tester) async {
    await pumpApp(tester, table());
    await _openMenu(tester, 'City');
    await tester.tap(find.text('Columns…'));
    await tester.pumpAndSettle();
    // The barrier: showDialog's colour, over the table.
    expect(
      find.byWidgetPredicate(
        (w) => w is ColoredBox && w.color == const Color(0x8A000000),
      ),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(dialog(), findsNothing);
    expect(app.hiding, isEmpty);
  });

  testWidgets('the chooser shows and reports without Material', (tester) async {
    tester.view
      ..physicalSize = const Size(600, 400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF2196F3),
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
        home: table(),
      ),
    );
    await _openMenu(tester, 'City');
    await tester.tap(find.text('Columns…'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(
      find.descendant(of: dialog(), matching: find.text('Name')),
    );
    await tester.pump();
    expect(app.hidden, {'name'});
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(dialog(), findsNothing);
  });
}

class _CustomMenuL10n extends DefaultMzTableLocalizations {
  const _CustomMenuL10n();

  @override
  String get filterMenuItem => 'FILTER_CUSTOM';

  @override
  String get apply => 'APPLY_CUSTOM';
}

class _CustomMenuL10nDelegate
    extends LocalizationsDelegate<MzTableLocalizations> {
  const _CustomMenuL10nDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture(const _CustomMenuL10n());

  @override
  bool shouldReload(_CustomMenuL10nDelegate old) => false;
}
