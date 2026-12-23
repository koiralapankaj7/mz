// The stage-1 pictures of the box table: the scenes of the legacy
// test/legacy/core/mz_table_golden_test.dart on the new table, with the
// same size, fonts, theme, columns and rows, so old and new lie side by
// side (test/legacy/goldens/linux/table_*.png and
// test/goldens/linux/table_*.png). The grouped scene (stage 5) matches
// the legacy picture pixel for pixel; the focus and selection scenes
// come with their stages. The column-group bands (both
// layouts) and minimized-strip scenes have no legacy golden; drawn by the
// legacy table, the band scenes match these pixel for pixel, and so does
// the minimized one: with the strip overlay's sideways labels the strips
// now match legacy pixel for pixel.
@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';

import '../support/goldens.dart';
import '../support/grouped_rows.dart' show GroupedRows;

const _size = Size(560, 360);

const _customers = ['Avery', 'Blake', 'Casey', 'Devon', 'Emery', 'Finley'];
const _cities = ['Toronto', 'Calgary', 'Ottawa', 'Halifax'];
const _statuses = ['Approved', 'Pending', 'Closed'];

String _orderText(int i) => '#${1000 + i}';
String _customerText(int i) => _customers[i % _customers.length];
String _cityText(int i) => _cities[i % _cities.length];
String _amountText(int i) => '\$${(i * 379) % 5000}.00';
String _statusText(int i) => _statuses[i % _statuses.length];
String _noteText(int i) => 'Delivery ${(1000 + i) % 7 + 1}';

const _columns = <MzColumnNode>[
  MzColumn(
    id: 'id',
    title: 'Order',
    width: MzColumnWidth.fixed(80),
    pin: MzColumnPin.leading,
    text: _orderText,
  ),
  MzColumn(
    id: 'customer',
    title: 'Customer',
    width: MzColumnWidth.fixed(110),
    pin: MzColumnPin.leading,
    text: _customerText,
  ),
  MzColumn(
    id: 'city',
    title: 'City',
    width: MzColumnWidth.fixed(120),
    text: _cityText,
  ),
  MzColumn(
    id: 'amount',
    title: 'Amount',
    width: MzColumnWidth.fixed(110),
    cellStyle: MzCellStyle(alignment: Alignment.centerRight),
    text: _amountText,
  ),
  MzColumn(
    id: 'status',
    title: 'Status',
    width: MzColumnWidth.fixed(120),
    text: _statusText,
  ),
  MzColumn(
    id: 'note',
    title: 'Note',
    width: MzColumnWidth.fixed(160),
    text: _noteText,
  ),
];

MzTableGroup _group(String key, int count, {int depth = 0}) => MzTableGroup(
  key: key,
  columnId: depth == 0 ? 'city' : 'status',
  value: key,
  depth: depth,
  count: count,
  collapsed: false,
);

/// The legacy grouped scene: two-level group rows above their orders (the
/// orders' indices).
final _groupRows = <Object>[
  _group('Toronto', 6),
  _group('Toronto/Approved', 3, depth: 1),
  0,
  1,
  2,
  _group('Toronto/Pending', 3, depth: 1),
  3,
  4,
  5,
  _group('Calgary', 6),
  _group('Calgary/Closed', 6, depth: 1),
  for (var i = 6; i < 12; i++) i,
];

/// [_columns] reading the order of each data row of [_groupRows].
final _groupedColumns = <MzColumnNode>[
  for (final column in _columns.cast<MzColumn>())
    column.copyWith(text: (i) => column.text!(_groupRows[i] as int)),
];

Future<void> _loadFont(String family, String path) async {
  final bytes = File(path).readAsBytesSync();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}

/// Roboto for the text and Flutter's own Material icon font for the
/// icons (the minimized header's expand marker), as the legacy goldens
/// load them.
Future<void> _loadFonts() async {
  await _loadFont('Roboto', 'example/assets/Roboto-Regular.ttf');
  final flutter =
      Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
  await _loadFont(
    'MaterialIcons',
    '$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
}

Future<void> _pump(
  WidgetTester tester, {
  TextDirection direction = TextDirection.ltr,
  Brightness brightness = Brightness.light,
  double textScale = 1,
  ScrollController? horizontal,
  List<MzColumnNode> columns = _columns,
  MzTableThemeData? theme,
  MzTableDelegate? delegate,
  MzTableNavigation? navigation,
  MzTableEditing? editing,
}) async {
  tester.view
    ..physicalSize = _size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final table = delegate == null
      ? MzTable.builder(
          rowCount: 24,
          rowKey: (i) => 1000 + i,
          columns: columns,
          horizontalDetails: ScrollableDetails.horizontal(
            controller: horizontal,
          ),
          navigation: navigation,
          editing: editing,
        )
      : MzTable(
          delegate: delegate,
          columns: columns,
          grouping: const MzTableGrouping(),
          horizontalDetails: ScrollableDetails.horizontal(
            controller: horizontal,
          ),
          navigation: navigation,
          editing: editing,
        );
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: brightness,
        colorSchemeSeed: const Color(0xFF1565C0),
        fontFamily: 'Roboto',
      ),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(
            textDirection: direction,
            child: Scaffold(
              body: MzTableTheme(
                data: (theme ?? const MzTableThemeData()).copyWith(
                  tokens: mzTableTokensFromMaterial(Theme.of(context)),
                ),
                child: table,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _golden(String name, Future<void> Function(WidgetTester) body) =>
    testGolden(name, of: () => find.byType(MzTable), (tester) async {
      await _loadFonts();
      await body(tester);
    });

void main() {
  _golden('plain', _pump);
  _golden(
    'grouped',
    (tester) => _pump(
      tester,
      columns: _groupedColumns,
      delegate: GroupedRows(_groupRows, keyOf: (o) => o),
    ),
  );
  _golden('pinned_scrolled', (tester) async {
    final horizontal = ScrollController();
    addTearDown(horizontal.dispose);
    await _pump(tester, horizontal: horizontal);
    horizontal.jumpTo(150);
    await tester.pumpAndSettle();
  });
  _golden('rtl', (tester) => _pump(tester, direction: TextDirection.rtl));
  _golden('dark', (tester) => _pump(tester, brightness: Brightness.dark));
  _golden('large_text', (tester) => _pump(tester, textScale: 2));
  for (final layout in MzBandLayout.values) {
    _golden(
      'bands_${layout.name}',
      (tester) => _pump(
        tester,
        columns: _grouped,
        theme: MzTableThemeData(
          headerCellTheme: MzTableHeaderCellThemeData(bandLayout: layout),
        ),
      ),
    );
  }
  _golden(
    'minimized',
    (tester) => _pump(
      tester,
      columns: [
        for (final c in _columns)
          if (c case MzColumn(id: 'city' || 'note'))
            c.copyWith(minimized: true)
          else
            c,
      ],
      theme: _stripTheme,
    ),
  );
  _golden('open_editor', (tester) async {
    // A caret that does not blink, so the image holds still.
    EditableText.debugDeterministicCursor = true;
    addTearDown(() => EditableText.debugDeterministicCursor = false);
    await _pump(
      tester,
      navigation: const MzTableNavigation.cells(),
      editing: const MzTableEditing(),
      columns: [
        for (final c in _columns)
          if (c case MzColumn(id: 'customer'))
            c.copyWith(
              editor: (context, cell, draft) =>
                  MzCellTextEditor(cell: cell, draft: draft),
            )
          else
            c,
      ],
    );
    // As the legacy scene: Tab into the table, Down, Right to the
    // customer cell, Enter opens its editor.
    for (final key in [
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.enter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    await tester.pumpAndSettle();
  });

  // 1. Row/cell range selection + checkbox column + fill handle + focus ring.
  _goldenScene('selection_range', (tester) async {
    final ctrl = MzTableController();
    addTearDown(ctrl.dispose);
    await _pumpScene(
      tester,
      MzTable.builder(
        controller: ctrl,
        autofocus: true,
        rowCount: 10,
        rowKey: (i) => 1000 + i,
        columns: _columns,
        navigation: const MzTableNavigation.cells(),
        selection: MzTableSelection.rows(
          checkboxColumn: const MzCheckboxColumn(),
          selected: const MzSelectedRows({1000, 1002}),
          onChanged: (_) {},
          cells: const MzTableSelection.cells(),
        ),
        editing: MzTableEditing(onFill: (_) {}),
      ),
    );
    ctrl.cursor.value = const MzCellPosition(
      row: 1,
      rowKey: 1001,
      column: 'customer',
      byKeyboard: true,
    );
    ctrl.range.setRange(const MzCellRange(1, 'customer', 3, 'amount'));
    await tester.pumpAndSettle();
  });

  // 2. Filter row + active sort indicators + footer + status bar.
  _goldenScene('filter_sort_footer', (tester) async {
    final ctrl = MzTableController();
    addTearDown(ctrl.dispose);
    final delegate = MzTableBuilderDelegate(
      rowCount: 12,
      rowKey: (i) => 1000 + i,
    );
    await _pumpScene(
      tester,
      MzMaterialTableTheme(
        child: Column(
          children: [
            Expanded(
              child: MzTable(
                controller: ctrl,
                delegate: delegate,
                columns: [
                  for (final c in _columns.cast<MzColumn>())
                    if (c.id == 'amount')
                      c.copyWith(aggregate: MzAggregate.sum)
                    else if (c.id == 'status')
                      c.copyWith(aggregate: MzAggregate.count)
                    else
                      c,
                ],
                sorting: MzTableSorting(
                  sortKeys: const [
                    MzSortKey('amount', MzSortOrder.descending),
                    MzSortKey('customer'),
                  ],
                  onSort: (_) {},
                ),
                filtering: MzTableFiltering(
                  inputs: const {
                    'city': MzColumnFilterInput(columnId: 'city', text: 'Tor'),
                  },
                  onChanged: (_) {},
                ),
                footer: const MzTableFooter.totals(
                  label: 'Totals',
                  labelColumn: 'id',
                  totals: {'amount': r'$18,950.00', 'status': '12 orders'},
                ),
              ),
            ),
            MzTableStatusBar(
              controller: ctrl,
              delegate: delegate,
              totalRows: 24,
              selectedRowCount: 3,
            ),
          ],
        ),
      ),
    );
  });

  // 3. Tree indentation + expanded row details + group decoration cards.
  _goldenScene('tree_details_groups', (tester) async {
    final rows = <Object>[
      _group('Toronto', 3),
      0,
      1,
      2,
      _group('Calgary', 2),
      3,
      4,
    ];
    final cols = <MzColumnNode>[
      for (final c in _columns.cast<MzColumn>())
        c.copyWith(pin: MzColumnPin.none, text: (i) => c.text!(rows[i] as int)),
    ];
    await _pumpScene(
      tester,
      MzTable(
        delegate: _TreeGroupedDelegate(
          rows: rows,
          treeAtBuilder: (i) => switch (i) {
            1 => const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
            2 => const MzTreeNode(
              depth: 1,
              hasChildren: false,
              expanded: false,
            ),
            3 => const MzTreeNode(
              depth: 1,
              hasChildren: false,
              expanded: false,
            ),
            5 => const MzTreeNode(depth: 0, hasChildren: true, expanded: false),
            6 => const MzTreeNode(
              depth: 0,
              hasChildren: false,
              expanded: false,
            ),
            _ => null,
          },
        ),
        columns: cols,
        grouping: MzTableGrouping(
          pinned: false,
          decoration: (_) => MzGroupDecoration(
            margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            rowInset: const EdgeInsets.symmetric(horizontal: 8),
            rowRadius: const BorderRadius.all(Radius.circular(8)),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F9FC),
              border: Border.all(color: const Color(0xFFD0D8E2)),
              borderRadius: const BorderRadius.all(Radius.circular(8)),
            ),
          ),
        ),
        tree: MzTableTree(column: 'customer', onExpansionChanged: (_) {}),
        rowDetails: MzRowDetails(
          expanded: const {1000},
          toggleColumn: 'id',
          onExpansionChanged: (_) {},
          builder: (context, row) => Container(
            color: const Color(0xFFEFF4FA),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: const Text(
              'Expanded detail panel: Express courier, Priority #1',
            ),
          ),
        ),
      ),
    );
  });

  // 4. Inline edit validation error frame + cell marks/bars/notes + 0 rows empty state.
  _goldenScene('validation_marks_empty', (tester) async {
    EditableText.debugDeterministicCursor = true;
    addTearDown(() => EditableText.debugDeterministicCursor = false);
    final ctrl = MzTableController();
    final marks = _GoldenMarks();
    addTearDown(() {
      ctrl.dispose();
      marks.dispose();
    });
    final cols = <MzColumnNode>[
      const MzColumn(
        id: 'id',
        title: 'Order',
        width: MzColumnWidth.fixed(84),
        text: _orderText,
      ),
      MzColumn(
        id: 'customer',
        title: 'Customer',
        width: const MzColumnWidth.fixed(136),
        text: _customerText,
        editor: (context, cell, draft) =>
            MzCellTextEditor(cell: cell, draft: draft),
        validate: (row, value) => 'Invalid name',
      ),
      const MzColumn(
        id: 'amount',
        title: 'Amount',
        width: MzColumnWidth.fixed(120),
        cellStyle: MzCellStyle(alignment: Alignment.centerRight),
        text: _amountText,
      ),
      MzColumn(
        id: 'status',
        title: 'Status',
        width: const MzColumnWidth.fixed(110),
        text: _statusText,
        noteOf: (row) => row == 1 ? 'Needs review' : null,
      ),
      const MzColumn(
        id: 'note',
        title: 'Note',
        width: MzColumnWidth.fixed(110),
        text: _noteText,
      ),
    ];
    await _pumpScene(
      tester,
      Column(
        children: [
          Expanded(
            flex: 3,
            child: MzTable.builder(
              controller: ctrl,
              autofocus: true,
              rowCount: 3,
              rowKey: (i) => 1000 + i,
              columns: cols,
              cellMarks: marks,
              tooltips: const MzCellTooltips(),
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(onEdit: (_) {}),
            ),
          ),
          const Divider(height: 1, thickness: 1),
          Expanded(
            flex: 2,
            child: MzTable.builder(
              rowCount: 0,
              rowKey: (i) => i,
              columns: cols,
              emptyBuilder: (context) =>
                  const Center(child: Text('No matching orders')),
            ),
          ),
        ],
      ),
    );
    ctrl.cursor.value = const MzCellPosition(
      row: 0,
      rowKey: 1000,
      column: 'customer',
      active: true,
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Bad!');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  });

  // 5. Scrollbar placement + trailing pinned columns + pinned bottom rows.
  _goldenScene('scrollbars_pins_bottom', (tester) async {
    final horizontal = ScrollController();
    addTearDown(horizontal.dispose);
    final cols = <MzColumnNode>[
      const MzColumn(
        id: 'id',
        title: 'Order',
        width: MzColumnWidth.fixed(84),
        pin: MzColumnPin.leading,
        text: _orderText,
      ),
      const MzColumn(
        id: 'customer',
        title: 'Customer',
        width: MzColumnWidth.fixed(120),
        text: _customerText,
      ),
      const MzColumn(
        id: 'city',
        title: 'City',
        width: MzColumnWidth.fixed(120),
        text: _cityText,
      ),
      const MzColumn(
        id: 'note',
        title: 'Note',
        width: MzColumnWidth.fixed(150),
        text: _noteText,
      ),
      const MzColumn(
        id: 'amount',
        title: 'Amount',
        width: MzColumnWidth.fixed(110),
        cellStyle: MzCellStyle(alignment: Alignment.centerRight),
        text: _amountText,
      ),
      MzColumn(
        id: 'status',
        title: 'Status',
        width: const MzColumnWidth.fixed(96),
        pin: MzColumnPin.trailing,
        text: (i) => i == 19 ? 'SUMMARY' : _statusText(i),
      ),
    ];
    await _pumpScene(
      tester,
      MzTableTheme.merge(
        data: const MzTableThemeData(
          scrollbars: MzTableScrollbars(
            horizontalPlacement: MzScrollbarPlacement.outside,
            verticalPlacement: MzScrollbarPlacement.inside,
            thumbVisibility: true,
            trackVisibility: true,
          ),
          border: MzTableBorder(
            row: BorderSide(color: Color(0xFFE0E4EA)),
            column: BorderSide(color: Color(0xFFE0E4EA)),
          ),
        ),
        child: MzTable.builder(
          rowCount: 20,
          rowKey: (i) => 1000 + i,
          columns: cols,
          horizontalDetails: ScrollableDetails.horizontal(
            controller: horizontal,
          ),
          pinning: MzTablePinning(
            rowPin: (i) => i == 19 ? const MzRowPin.trailing() : null,
          ),
        ),
      ),
    );
    horizontal.jumpTo(120);
    await tester.pumpAndSettle();
  });
}

const _sceneKey = ValueKey<String>('golden_scene');

void _goldenScene(String name, Future<void> Function(WidgetTester) body) =>
    testGolden(name, of: () => find.byKey(_sceneKey), (tester) async {
      await _loadFonts();
      await body(tester);
    });

Future<void> _pumpScene(WidgetTester tester, Widget child) async {
  tester.view
    ..physicalSize = _size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF1565C0),
        fontFamily: 'Roboto',
      ),
      home: Builder(
        builder: (context) => MzTableTheme(
          data: MzTableThemeData(
            tokens: mzTableTokensFromMaterial(Theme.of(context)),
          ),
          child: Scaffold(
            body: KeyedSubtree(key: _sceneKey, child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final class _GoldenMarks extends MzCellMarks with ChangeNotifier {
  @override
  Set<Object> get markedColumns => const {'customer', 'amount', 'status'};

  @override
  List<MzTextMark>? textMarksAt(Object rowKey, Object columnId) =>
      rowKey == 1001 && columnId == 'customer'
      ? const [MzTextMark(0, 3, current: true)]
      : null;

  @override
  MzCellBar? barAt(Object rowKey, Object columnId) => columnId == 'amount'
      ? MzCellBar(((rowKey as int) - 999) * 0.22, const Color(0x441565C0))
      : null;

  @override
  MzCellIcon? iconAt(Object rowKey, Object columnId) =>
      rowKey == 1002 && columnId == 'status'
      ? const MzCellIcon(Icons.check_circle, color: Color(0xFF2E7D32))
      : null;

  @override
  bool isDirtyAt(Object rowKey, Object columnId) =>
      rowKey == 1002 && columnId == 'customer';
}

final class _TreeGroupedDelegate extends MzTableDelegate {
  _TreeGroupedDelegate({required this.rows, required this.treeAtBuilder});

  final List<Object> rows;
  final MzTreeNode? Function(int index) treeAtBuilder;

  @override
  int get rowCount => rows.length;

  @override
  Object rowKey(int index) => rows[index] is MzTableGroup
      ? (rows[index] as MzTableGroup).key
      : 1000 + (rows[index] as int);

  @override
  MzTableRowKind rowKindAt(int index) => rows[index] is MzTableGroup
      ? const MzTableRowKind.group(level: 0)
      : MzTableRowKind.row;

  @override
  MzTableGroup? groupAt(int index) =>
      rows[index] is MzTableGroup ? rows[index] as MzTableGroup : null;

  @override
  int? groupRowOf(int index) => rows[index] is MzTableGroup
      ? null
      : rows.lastIndexWhere((row) => row is MzTableGroup, index);

  @override
  MzTreeNode? treeAt(int index) => treeAtBuilder(index);
}

/// The columns under groups: the pinned two in one, the rest in another
/// with a nested group, so the spanned layout raises the shallow cells.
final _grouped = <MzColumnNode>[
  MzColumnGroup(id: 'who', label: 'Who', children: _columns.sublist(0, 2)),
  _columns[2],
  MzColumnGroup(
    id: 'order',
    label: 'Order details',
    children: [
      _columns[3],
      MzColumnGroup(id: 'state', label: 'State', children: [_columns[4]]),
      _columns[5],
    ],
  ),
];

const _stripTheme = MzTableThemeData(
  pinTheme: MzTablePinThemeData(minimizedFill: Color(0xFFDDE3EA)),
  border: MzTableBorder(column: BorderSide(color: Color(0xFFB0B8C0))),
);
