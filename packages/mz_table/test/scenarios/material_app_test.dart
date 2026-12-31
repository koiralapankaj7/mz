// The Material adapter (package:mz_table/material.dart) in the two apps it
// runs in: one on package:flutter/material.dart, and one on
// package:material_ui, which has a Theme, a Material and MaterialLocalizations
// of its own, with that package's bridge and a Material above the tables.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as material_ui;
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';

const _seed = Color(0xFFFF0000);

Widget _flutterApp(Widget home) => MaterialApp(
  theme: ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
    ),
  ),
  builder: MzMaterialTableTheme.builder,
  home: Scaffold(body: home),
);

Widget _materialUiApp(Widget home) => material_ui.MaterialApp(
  theme: material_ui.ThemeData(
    colorScheme: material_ui.ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
    ),
  ),
  // The bridge is deprecated because it goes when flutter/material goes.
  // ignore: deprecated_member_use
  builder: (context, child) => material_ui.MaterialUiCompatibilityBridge(
    child: MzMaterialTableTheme(child: child!),
  ),
  home: material_ui.Scaffold(
    body: Material(type: MaterialType.transparency, child: home),
  ),
);

/// A table with every menu of the Material adapter.
final _table = MzTable.builder(
  rowCount: 5,
  columns: [
    MzColumn(id: 'name', title: 'Name', text: (row) => 'Row $row'),
    MzColumn(id: 'city', title: 'City', text: (row) => 'City $row'),
  ],
  clipboard: const MzTableClipboard(),
  filtering: MzTableFiltering(filterRow: false, onChanged: (_) {}),
  columnHiding: MzColumnHiding(onChanged: (_) {}),
  columnMenu: const MzColumnMenu(filterDialog: true, columnChooser: true),
  contextMenuBuilder: (context, details) =>
      MzTableMaterialContextMenu.popup(details: details),
);

const _onHeader = Offset(30, 15);
const _onRow = Offset(30, 100);

Future<void> _rightClick(WidgetTester tester, Offset at) async {
  await tester.tapAt(
    tester.getTopLeft(find.byType(MzTable)) + at,
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  for (final (name, app) in [
    ('flutter/material', _flutterApp),
    ('material_ui, with its bridge', _materialUiApp),
  ]) {
    group('in an app on $name', () {
      testWidgets("the tables have the app's colours", (tester) async {
        late MzTableThemeData data;
        await tester.pumpWidget(
          app(
            Builder(
              builder: (context) {
                data = MzTableTheme.of(context);
                return const SizedBox();
              },
            ),
          ),
        );
        final scheme = ColorScheme.fromSeed(
          seedColor: _seed,
          brightness: Brightness.dark,
        );
        expect(data.tokens?.colors.surface, scheme.surface);
        expect(data.tokens?.colors.primary, scheme.primary);
      });

      testWidgets('the context menu of a row opens', (tester) async {
        await tester.pumpWidget(app(_table));
        await _rightClick(tester, _onRow);
        expect(find.text('Copy'), findsOneWidget);
      });

      testWidgets('the column menu opens its filter and its column list', (
        tester,
      ) async {
        await tester.pumpWidget(app(_table));
        await _rightClick(tester, _onHeader);
        await tester.tap(find.text('Filter…'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tapAt(Offset.zero);
        await tester.pumpAndSettle();

        await _rightClick(tester, _onHeader);
        await tester.tap(find.text('Columns…'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(CheckboxListTile), findsNWidgets(2));
      });

      testWidgets('the pager is shown', (tester) async {
        await tester.pumpWidget(
          app(
            MzTablePager(
              page: 0,
              pageSize: 10,
              totalRows: 45,
              onPageChanged: (_) {},
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(IconButton), findsWidgets);
      });
    });
  }
}
