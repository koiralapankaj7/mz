import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/table_text.dart';
import 'package:mz_table_example/pages/i18n/table_translations.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Languages offered by the page and their table strings.
enum _Language {
  english('English', DefaultMzTableLocalizations()),
  german('Deutsch', GermanMzTableLocalizations()),
  french('Français', FrenchMzTableLocalizations());

  const _Language(this.label, this.strings);

  final String label;
  final MzTableLocalizations strings;
}

/// Every built-in string of the table, translated through an
/// MzTableLocalizations delegate applied to this page only.
class LocalizationPage extends StatefulWidget {
  const LocalizationPage({super.key});

  @override
  State<LocalizationPage> createState() => _LocalizationPageState();
}

class _LocalizationPageState extends State<LocalizationPage>
    with EmployeeTableData {
  static const _pageSizes = [25, 50, 100];

  /// Short words for one table, over whatever language is in scope.
  static const _customSemantics = MzTableSemanticsLabels(
    sortedAscending: '▲',
    sortedDescending: '▼',
    filtered: 'filter on',
    sortHint: 'tap to sort',
    cellPosition: _shortCell,
    rowPosition: _shortRow,
    tableSummary: _shortSummary,
  );

  static String _shortCell({
    required String header,
    required int row,
    required int rowCount,
    required int column,
    required int columnCount,
  }) => '$header · $row/$rowCount · $column/$columnCount';

  static String _shortRow(int row, int rowCount) => '#$row/$rowCount';

  static String _shortSummary(int rowCount, int columnCount) =>
      'Grid $rowCount × $columnCount';

  _Language _language = _Language.german;
  bool _filterRow = true;
  bool _contextMenu = true;
  bool _perTableSemantics = false;
  int _page = 0;
  int _pageSize = _pageSizes.first;
  final _search = TextEditingController();

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(pin: MzColumnPin.leading),
    columns.department(),
    columns.level(),
    columns.city(),
    columns.country(),
    columns.startDate(),
    columns.salary(),
    columns.rating(),
    columns.active(),
  ];

  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      super.createData(items)..groupBy = const ['department'];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _goTo(int page) {
    setState(() => _page = page);
    // Name is pinned: only the rows scroll.
    unawaited(controller.revealCell(page * _pageSize, 'name'));
  }

  Widget _contextMenuOf(
    BuildContext context,
    MzTableContextMenuDetails details,
  ) => MzTableMaterialContextMenu(
    details: details,
    buttonItems: [
      ContextMenuButtonItem(
        label: _language.strings.copyRow,
        onPressed: () {
          details.hide();
          unawaited(
            Clipboard.setData(
              ClipboardData(
                text: [
                  for (final c in data.shownColumns)
                    TableText.cell(c, details.index),
                ].join('\t'),
              ),
            ),
          );
        },
      ),
    ],
  );

  String _samples(MzTableLocalizations s) {
    final cell = s.cellPosition(
      header: 'Name',
      row: 3,
      rowCount: 500,
      column: 2,
      columnCount: 10,
    );
    final customCell = _shortCell(
      header: 'Name',
      row: 3,
      rowCount: 500,
      column: 2,
      columnCount: 10,
    );
    return [
      'sortAscending: ${s.sortAscending}',
      'groupBy: ${s.groupBy('City')}',
      'groupPanelHint: ${s.groupPanelHint}',
      'filterSelected(3): ${s.filterSelected(3)}',
      'rowCount(1): ${s.rowCount(1)}',
      'pageRange: ${s.pageRange(1, 25, 500)}',
      'toggleLabel: ${s.toggleLabel('Sales', expanded: true)}',
      'cellPosition: $cell',
      'tableSummary: ${s.tableSummary(500, 10)}',
      if (_perTableSemantics) ...[
        'per-table cellPosition: $customCell',
        'per-table tableSummary: ${_shortSummary(500, 10)}',
      ],
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final direction = Directionality.of(context);
    final strings = _language.strings;
    final grouping = data.grouping();
    final delegate = data.rows;
    final page = GalleryPage(
      title: 'Localization',
      description:
          'Every built-in string (column menu, filter row, filter dialog, '
          'column chooser, group panel, pager, status bar, context menu, '
          'selection checkbox and the words screen readers hear) comes from '
          'MzTableLocalizations. Deutsch and Français here are subclasses '
          'of DefaultMzTableLocalizations, loaded by a LocalizationsDelegate '
          'that Localizations.override applies to this page only (an app '
          'adds its delegate to MaterialApp.localizationsDelegates). Pick a '
          'language, hover a header and open its menu, type in the filter '
          'row, right-click a row, select rows and page through. The search '
          "box is the page's own TextField, labeled with the table's "
          'quickFilterHint.',
      above: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _search,
              textAlignVertical: TextAlignVertical.center,
              onChanged: (v) => data.search = v,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 18),
                hintText: strings.quickFilterHint,
                suffixIcon: IconButton(
                  tooltip: strings.clearQuickFilter,
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () {
                    _search.clear();
                    data.search = '';
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            MzTableGroupPanel(columns: data.columns, grouping: grouping),
          ],
        ),
      ),
      table: MzTable(
        delegate: delegate,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        header: MzTableHeader(
          semanticsLabels: _perTableSemantics ? _customSemantics : null,
        ),
        sorting: data.sorting,
        filtering: data.filtering(filterRow: _filterRow),
        grouping: grouping,
        columnMenu: const MzColumnMenu(filterDialog: true, columnChooser: true),
        columnReordering: columnReordering(),
        selection: data.rowSelection(
          checkboxColumn: const MzCheckboxColumn(),
          selectAll: MzSelectAllScope.all,
        ),
        navigation: const MzTableNavigation.cells(),
        clipboard: const MzTableClipboard(),
        contextMenuBuilder: _contextMenu ? _contextMenuOf : null,
      ),
      below: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MzTableStatusBar(controller: controller, delegate: delegate),
          MzTablePager(
            page: _page,
            pageSize: _pageSize,
            totalRows: data.shown.length,
            pageSizes: _pageSizes,
            onPageChanged: _goTo,
            onPageSizeChanged: (size) => setState(() {
              _pageSize = size;
              _page = 0;
            }),
          ),
        ],
      ),
      controls: [
        ControlSection(
          title: 'Language',
          children: [
            ChoiceControl<_Language>(
              label: 'Table strings',
              help: 'Localizations.override(delegates: [delegate])',
              value: _language,
              options: {for (final l in _Language.values) l: l.label},
              onChanged: (v) => setState(() => _language = v),
            ),
            const HintControl(
              'The Material locale stays English (Material ships no '
              'German or French without flutter_localizations); the '
              'delegate’s isSupported returns true for any locale and '
              'loads the chosen strings. Dialogs (filter dialog, filter '
              'builder, column side sheet) carry the strings of the table '
              'that opened them.',
            ),
          ],
        ),
        ControlSection(
          title: 'Show the strings',
          children: [
            SwitchControl(
              label: 'Filter row',
              help:
                  'MzTableFiltering(filterRow:): hints, All / Yes / No, '
                  'n selected',
              value: _filterRow,
              onChanged: (v) => setState(() => _filterRow = v),
            ),
            SwitchControl(
              label: 'Row context menu',
              help: 'MzTableMaterialContextMenu: Copy, plus a Copy row entry',
              value: _contextMenu,
              onChanged: (v) => setState(() => _contextMenu = v),
            ),
            ActionsControl(
              actions: {
                'Group by department': () =>
                    data.groupBy = const ['department'],
                'Ungroup': () => data.groupBy = const [],
                'Select 3 rows': () => data.selected = MzSelectedRows({
                  for (final e in data.shown.take(3)) data.keyOf(e),
                }),
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Semantics words',
          children: [
            SwitchControl(
              label: 'Per-table semantics labels',
              help: 'MzTableHeader(semanticsLabels: MzTableSemanticsLabels())',
              value: _perTableSemantics,
              onChanged: (v) => setState(() => _perTableSemantics = v),
            ),
            const HintControl(
              'MzTableHeader.semanticsLabels overrides, for one table, the '
              'words MzTableLocalizations.semanticsLabels gives every '
              'table: sort / filter states, cellPosition, rowPosition and '
              'tableSummary. Turn on the semantics debugger on the '
              'Accessibility page to hear them.',
            ),
          ],
        ),
        ControlSection(
          title: 'Strings in scope',
          children: [HintControl(_samples(strings))],
        ),
      ],
    );
    return Localizations.override(
      context: context,
      delegates: [FixedMzTableLocalizationsDelegate(strings)],
      // Localizations sets the Material (English) text direction; keep
      // the gallery's global direction instead.
      child: Directionality(textDirection: direction, child: page),
    );
  }
}
