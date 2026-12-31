// The table's strings and semantics labels
// (localizations/mz_table_localizations.dart): English defaults, formatCount
// localization, MzTableLocalizations.of nearest-ancestor resolution (including
// nested Localizations.override inside captured dialogs), mzTextDirectionOf,
// and MzTableSemanticsLabels merging, equality, and diagnostics.

import 'package:flutter/foundation.dart'
    show DiagnosticPropertiesBuilder, SynchronousFuture;
import 'package:flutter/rendering.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart'
    show mzTextDirectionOf;

import '../support/grouped_rows.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

class _Arabic extends DefaultMzTableLocalizations {
  const _Arabic();

  @override
  String formatCount(int count) => '#$count';
}

class _German extends DefaultMzTableLocalizations {
  const _German();

  @override
  String get sortedAscending => 'aufsteigend sortiert';

  @override
  String get sortHint => 'sortieren';

  @override
  String rowPosition(int row, int rowCount) => 'Zeile $row von $rowCount';
}

class _GermanDelegate extends LocalizationsDelegate<MzTableLocalizations> {
  const _GermanDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture(const _German());

  @override
  bool shouldReload(_GermanDelegate old) => false;
}

class _French extends DefaultMzTableLocalizations {
  const _French();

  @override
  String get copy => 'Copier';
}

class _FrenchDelegate extends LocalizationsDelegate<MzTableLocalizations> {
  const _FrenchDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture(const _French());

  @override
  bool shouldReload(_FrenchDelegate old) => false;
}

Widget _table({List<MzSortKey> sortKeys = const []}) => MzTable.builder(
  rowCount: 2,
  rowKey: (i) => i,
  columns: [
    MzColumn(
      id: 'a',
      title: 'A',
      width: const MzColumnWidth.fixed(100),
      text: (i) => 'a$i',
    ),
  ],
  sorting: MzTableSorting(sortKeys: sortKeys, onSort: (_) {}),
  header: const MzTableHeader(
    semanticsLabels: MzTableSemanticsLabels(sortHint: 'trier'),
  ),
);

void main() {
  _everyNumber();
  const en = DefaultMzTableLocalizations();

  test('the English strings', () {
    expect(en.rowCount(1), '1 row');
    expect(en.rowCount(3), '3 rows');
    expect(en.selectedRowCount(2), '2 selected');
    expect(en.rangeAggregate(MzRangeAggregate.sum, '6'), 'Sum: 6');
    expect(en.rangeAggregate(MzRangeAggregate.average, '3'), 'Average: 3');
    expect(en.rangeAggregate(MzRangeAggregate.count, '2'), 'Count: 2');
    expect(en.rangeAggregate(MzRangeAggregate.min, '1'), 'Min: 1');
    expect(en.rangeAggregate(MzRangeAggregate.max, '5'), 'Max: 5');
    expect(en.rowPosition(2, 9), 'Row 2 of 9');
    expect(
      en.cellPosition(
        header: 'Name',
        row: 2,
        rowCount: 9,
        column: 1,
        columnCount: 3,
      ),
      'Name, row 2 of 9, column 1 of 3',
    );
    expect(en.copy, 'Copy');
    expect(en.dismissMenu, 'Dismiss menu');
    expect(en.savingCell, 'saving');
  });

  test('formatCount alone localizes the numbers', () {
    expect(const _Arabic().rowCount(3), '#3 rows');
    expect(const _Arabic().rowPosition(1, 2), 'Row #1 of #2');
  });

  testWidgets('of falls back to English; the delegate loads it', (
    tester,
  ) async {
    late MzTableLocalizations found;
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          found = MzTableLocalizations.of(context);
          return const SizedBox();
        },
      ),
    );
    expect(found, isA<DefaultMzTableLocalizations>());
    expect(
      MzTableLocalizations.delegate.isSupported(const Locale('en')),
      isTrue,
    );
    expect(
      MzTableLocalizations.delegate.isSupported(const Locale('de')),
      isFalse,
    );
    expect(
      MzTableLocalizations.delegate.shouldReload(MzTableLocalizations.delegate),
      isFalse,
    );
    expect(
      await MzTableLocalizations.delegate.load(const Locale('en')),
      isA<DefaultMzTableLocalizations>(),
    );
  });

  testWidgets(
    'scope + InheritedTheme.capture forwards strings into dialogs while '
    'nearer Localizations.override wins',
    (tester) async {
      late MzTableLocalizations wrappedFound;
      late MzTableLocalizations overriddenFound;
      late MzTableLocalizations fallbackFound;
      late CapturedThemes captured;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            _GermanDelegate(),
            DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => MzTableLocalizations.scope(
              context,
              child: Builder(
                builder: (inner) {
                  captured = InheritedTheme.capture(from: inner, to: null);
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: captured.wrap(
            Builder(
              builder: (outer) => Column(
                children: [
                  Builder(
                    builder: (context) {
                      wrappedFound = MzTableLocalizations.of(context);
                      return const SizedBox();
                    },
                  ),
                  Localizations.override(
                    context: outer,
                    delegates: const [_FrenchDelegate()],
                    child: Builder(
                      builder: (context) {
                        overriddenFound = MzTableLocalizations.of(context);
                        return const SizedBox();
                      },
                    ),
                  ),
                  Localizations.override(
                    context: outer,
                    locale: const Locale('en'),
                    child: Builder(
                      builder: (context) {
                        fallbackFound = MzTableLocalizations.of(context);
                        return const SizedBox();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(wrappedFound, isA<_German>());
      expect(overriddenFound, isA<_French>());
      expect(fallbackFound, isA<_German>());
    },
  );

  test(
    'the menus, pager, filter, editing, and semantics strings (full set)',
    () {
      expect(en.sortAscending, 'Sort ascending');
      expect(en.sortDescending, 'Sort descending');
      expect(en.clearSort, 'Clear sort');
      expect(en.pinLeading, 'Pin to start');
      expect(en.pinTrailing, 'Pin to end');
      expect(en.unpin, 'Unpin');
      expect(en.pinUpToHere, 'Pin up to here');
      expect(en.unpinLeading, 'Unpin leading columns');
      expect(en.autoFitWidth, 'Auto-fit width');
      expect(en.autoFitAllColumns, 'Auto-fit all columns');
      expect(en.sizeColumnsToFit, 'Size columns to fit');
      expect(en.groupBy('City'), 'Group by City');
      expect(en.ungroup('City'), 'Ungroup City');
      expect(en.filterMenuItem, 'Filter…');
      expect(en.clearFilter, 'Clear filter');
      expect(en.hideColumn, 'Hide column');
      expect(en.minimizeColumn, 'Minimize column');
      expect(en.restoreColumn, 'Restore column');
      expect(en.chooseColumnsMenuItem, 'Columns…');
      expect(en.filterTitle('City'), 'Filter City');
      expect(en.containsHint, 'Contains…');
      expect(en.clear, 'Clear');
      expect(en.apply, 'Apply');
      expect(en.filterSearchHint, 'Search');
      expect(en.filterSelectAll, '(Select all)');
      expect(en.filterBlanks, '(Blanks)');
      expect(en.filterNoMatches, 'No matching values');
      expect(en.rowSelected, 'selected');
      expect(en.moveColumnLeft, 'Move left');
      expect(en.moveColumnRight, 'Move right');
      expect(en.pasteRejected(1), '1 pasted cell was not accepted');
      expect(en.pasteRejected(3), '3 pasted cells were not accepted');
      expect(en.validationWarning('low'), 'Warning: low');
      expect(en.validationInfo('hint'), 'Info: hint');
      expect(en.columns, 'Columns');
      expect(en.done, 'Done');
      expect(en.total, 'Total');
      expect(en.filterRowLabel('City'), 'Filter City');
      expect(en.numberFilterHint, '=, <, >, a..b');
      expect(en.dateFilterHint, 'yyyy-mm-dd, a..b');
      expect(en.invalidFilter, 'Invalid filter');
      expect(en.filterAll, 'All');
      expect(en.filterSelected(2), '2 selected');
      expect(en.filterYes, 'Yes');
      expect(en.filterNo, 'No');
      expect(en.cellChecked, 'checked');
      expect(en.cellNotChecked, 'not checked');
      expect(en.pickDateRange, 'Pick dates');
      expect(en.reorderColumn('City'), 'Reorder City');
      expect(en.pinColumn('City'), 'Pin City');
      expect(en.groupPanelHint, 'Drag a column header here to group by it');
      expect(en.selectAllRows, 'Select all rows');
      expect(en.selectionColumnTitle, 'Select');
      expect(en.selectRow('Ada'), 'Select Ada');
      expect(en.untitledColumn, 'Untitled column');
      expect(en.columnMenu, 'Column menu');
      expect(en.resizeColumn('City'), 'Alt+Left or Alt+Right resizes City');
      expect(en.columnWidth(120), '120 pixels wide');
      expect(en.columnGroup(1), 'Column group, 1 column');
      expect(en.columnGroup(3), 'Column group, 3 columns');
      expect(en.numberedAction('Edit', 2), 'Edit (2)');
      expect(en.sortedAscending, 'sorted ascending');
      expect(en.sortedDescending, 'sorted descending');
      expect(en.filtered, 'filtered');
      expect(en.sortHint, 'sort');
      expect(en.editableCell, 'editable');
      expect(en.editCell, 'Edit');
      expect(en.sortPriority(2), 'sort priority 2');
      expect(en.toggleLabel('Details', expanded: true), 'Details, expanded');
      expect(en.toggleLabel('Details', expanded: false), 'Details, collapsed');
      expect(en.quickFilterHint, 'Search');
      expect(en.clearQuickFilter, 'Clear search');
      expect(en.loadingRow, 'Loading');
      expect(en.cancel, 'Cancel');
      expect(en.cellNote('x'), 'Note: x');
      expect(en.copyWithHeaders, 'Copy with headers');
      expect(en.copyRow, 'Copy row');
      expect(en.tableSummary(1, 2), 'Table, 1 row, 2 columns');
      expect(en.rowsPerPage, 'Rows per page');
      expect(en.pageRange(1, 10, 95), '1–10 of 95');
      expect(en.pageRange(0, 0, 0), '0 of 0');
      expect(
        en.pageRange(1, 10, 95, totalIsApproximate: true),
        '1–10 of about 95',
      );
      expect(en.firstPage, 'First page');
      expect(en.previousPage, 'Previous page');
      expect(en.nextPage, 'Next page');
      expect(en.lastPage, 'Last page');
      expect(en.groupLabel('Paris', 3), 'Paris (3)');
    },
  );

  test('a string keeps the direction of its first strong letter', () {
    expect(mzTextDirectionOf('Filter…'), TextDirection.ltr);
    expect(mzTextDirectionOf('…سنة'), TextDirection.rtl);
    expect(mzTextDirectionOf('\u3001\uFE00\uFF01hello'), TextDirection.ltr);
    expect(mzTextDirectionOf('12 – 3'), isNull);
  });

  group('MzTableSemanticsLabels', () {
    test('the default labels are English', () {
      final labels = const DefaultMzTableLocalizations().semanticsLabels;
      expect(labels.sortedAscending, 'sorted ascending');
      expect(labels.sortedDescending, 'sorted descending');
      expect(labels.filtered, 'filtered');
      expect(labels.sortHint, 'sort');
      expect(labels.sortPriority!(2), 'sort priority 2');
      expect(
        labels.cellPosition!(
          header: 'City',
          row: 3,
          rowCount: 10,
          column: 2,
          columnCount: 4,
        ),
        'City, row 3 of 10, column 2 of 4',
      );
      expect(labels.rowPosition!(1, 5), 'Row 1 of 5');
    });

    test('the summary counts rows and columns, singular for one', () {
      expect(en.tableSummary(1, 1), 'Table, 1 row, 1 column');
      expect(en.tableSummary(0, 3), 'Table, 0 rows, 3 columns');
    });

    test('each label can be replaced', () {
      final labels = MzTableSemanticsLabels(
        sortedAscending: 'croissant',
        sortedDescending: 'décroissant',
        filtered: 'filtré',
        sortHint: 'trier',
        sortPriority: (index) => 'priorité $index',
        cellPosition: ({
          required header,
          required row,
          required rowCount,
          required column,
          required columnCount,
        }) => '$header $row/$rowCount $column/$columnCount',
        rowPosition: (row, rowCount) => 'ligne $row/$rowCount',
        tableSummary: (rowCount, columnCount) => '$rowCount × $columnCount',
      );
      expect(labels.sortedAscending, 'croissant');
      expect(labels.sortedDescending, 'décroissant');
      expect(labels.filtered, 'filtré');
      expect(labels.sortHint, 'trier');
      expect(labels.sortPriority!(1), 'priorité 1');
      expect(
        labels.cellPosition!(
          header: 'Ville',
          row: 1,
          rowCount: 2,
          column: 3,
          columnCount: 4,
        ),
        'Ville 1/2 3/4',
      );
      expect(labels.rowPosition!(1, 2), 'ligne 1/2');
      expect(labels.tableSummary!(2, 3), '2 × 3');
      expect(labels.hashCode, equals(labels.copyWith().hashCode));
      final props = DiagnosticPropertiesBuilder();
      labels.debugFillProperties(props);
      expect(props.properties.map((p) => p.name), contains('sortedAscending'));
    });

    test('a partial override merges into full labels, keeping the rest', () {
      final base = const DefaultMzTableLocalizations().semanticsLabels;
      const override = MzTableSemanticsLabels(sortHint: 'trier');
      expect(override.sortedAscending, isNull, reason: 'unset stays unset');
      final merged = base.merge(override);
      expect(merged.sortHint, 'trier');
      expect(merged.sortedAscending, 'sorted ascending');
      expect(merged.rowPosition!(1, 2), 'Row 1 of 2');
      expect(base.merge(null), same(base));
      expect(
        base.copyWith(filtered: 'filtré'),
        base.merge(const MzTableSemanticsLabels(filtered: 'filtré')),
      );
    });

    testWidgets("a header's partial labels keep the locale's other words", (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [
              _GermanDelegate(),
              DefaultMaterialLocalizations.delegate,
              DefaultWidgetsLocalizations.delegate,
            ],
            home: Material(child: _table(sortKeys: const [MzSortKey('a')])),
          ),
        );
        expect(find.semantics.byLabel('Zeile 1 von 2'), findsOneWidget);
        expect(find.semantics.byLabel('Row 1 of 2'), findsNothing);
        final header = find.semantics
            .byValue('aufsteigend sortiert')
            .evaluate()
            .single;
        expect(
          header.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
        );
        expect(header.hintOverrides?.onTapHint, 'trier');
      });
    });

    testWidgets('the table node says its summary', (tester) async {
      await withSemantics(tester, () async {
        await tester.pumpWidget(MaterialApp(home: Material(child: _table())));
        expect(
          find.semantics.byLabel('Table, 2 rows, 1 column'),
          findsOneWidget,
        );
      });
    });

    testWidgets('MzTableLocalizations.scope wraps via InheritedTheme.capture', (
      tester,
    ) async {
      late BuildContext inner;
      late BuildContext outer;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (o) {
              outer = o;
              return Localizations.override(
                context: o,
                delegates: const [_BracketedDelegate()],
                child: Builder(
                  builder: (src) => MzTableLocalizations.scope(
                    src,
                    child: Builder(
                      builder: (i) {
                        inner = i;
                        return const SizedBox();
                      },
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      final captured = InheritedTheme.capture(from: inner, to: outer);
      late MzTableLocalizations found;
      await tester.pumpWidget(
        MaterialApp(
          home: captured.wrap(
            Builder(
              builder: (c) {
                found = MzTableLocalizations.of(c);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(found.formatCount(3), '<3>');
    });
  });
}

/// English strings with every number in brackets, so a number the table
/// writes itself (not through formatCount) shows.
class _Bracketed extends DefaultMzTableLocalizations {
  const _Bracketed();

  @override
  String formatCount(int count) => '<$count>';
}

class _BracketedDelegate extends LocalizationsDelegate<MzTableLocalizations> {
  const _BracketedDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture(const _Bracketed());

  @override
  bool shouldReload(_BracketedDelegate old) => false;
}

void _everyNumber() {
  testWidgets('every number the table says goes through formatCount', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          _BracketedDelegate(),
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        home: Scaffold(
          body: MzTable(
            delegate: GroupedRows([
              tableGroup('Oslo', columnId: 'city', count: 2),
              people[0],
              people[3],
            ]),
            columns: personColumns(rows: [people[0], people[0], people[3]]),
            grouping: MzTableGrouping(onExpansionChanged: (_) {}),
          ),
        ),
      ),
    );
    await tester.pump();
    final labels = <String>[];
    bool visit(SemanticsNode n) {
      if (n.label.isNotEmpty) labels.add(n.label);
      if (n.hint.isNotEmpty) labels.add(n.hint);
      n.visitChildren(visit);
      return true;
    }

    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!
        .visitChildren(visit);
    semantics.dispose();
    final withDigits = labels
        .where((l) => RegExp(r'(?<![<\d])\d+(?![>\d])').hasMatch(l))
        .where((l) => !RegExp(r'^\d+$').hasMatch(l)) // a cell's own text
        .toList();
    expect(labels, isNotEmpty);
    expect(withDigits, isEmpty);
  });
}
