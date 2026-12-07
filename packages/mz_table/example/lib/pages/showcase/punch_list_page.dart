import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/showcase_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The "Punch Lists" screen (Figma: Responsive Design, Large / Medium /
/// Small breakpoints and the Table Columns rules).
class PunchListPage extends StatefulWidget {
  const PunchListPage({super.key});

  @override
  State<PunchListPage> createState() => _ShowcasePunchListPageState();
}

/// The design's three breakpoints, previewed by narrowing the table.
enum _Breakpoint {
  fill('Window width'),
  large('Large (1920)'),
  medium('Medium (1024)'),
  small('Small (500)');

  const _Breakpoint(this.label);
  final String label;

  double? get width => switch (this) {
    fill => null,
    large => 1840,
    medium => 944,
    small => 420,
  };
}

class _ShowcasePunchListPageState extends State<PunchListPage> {
  final _sizers = ShowcaseSizers();

  /// The page's data layer: sorts (Trade descending first) and searches
  /// the punch items in plain Dart.
  late final IndexTableData<PunchItem> _rows = IndexTableData<PunchItem>(
    items: PunchItem.generate(170),
    keyOf: (p) => '${p.id}',
    columns: _columnList,
    sortKeys: const [MzSortKey('trade', MzSortOrder.descending)],
  )..addListener(_rowsChanged);
  late List<MzColumnNode> _columnList = _columns();

  /// The page of rows the table shows, which the cells read.
  ListRows<PunchItem> _shown = ListRows(const []);

  /// [column] with its reads per item ([withItemReads]).
  MzColumn _column(
    MzColumn column, {
    String Function(PunchItem p)? text,
    Object? Function(PunchItem p)? value,
  }) => withItemReads<PunchItem>(
    (row) => _shown.itemAt(row),
    column,
    text: text,
    value: value,
  );

  /// A widget cell of the row's item.
  MzColumnCellBuilder _cell(
    Widget Function(BuildContext context, PunchItem p) build,
  ) => itemCell((row) => _shown.itemAt(row), build);
  MzSelectedRows _selected = MzSelectedRows.none;
  int _page = 0;
  int _pageSize = 10;

  bool _wrap = false;
  bool _alwaysScrollbar = true;
  _Breakpoint _breakpoint = _Breakpoint.fill;

  @override
  void dispose() {
    _rows.dispose();
    super.dispose();
  }

  // ---- Columns ------------------------------------------------------------

  /// Text cells: one line, or (after a manual resize, per the design) up to
  /// three lines wrapped at word boundaries, top-aligned, with "…" on the
  /// third line and the whole text in a tooltip only when cut off.
  MzColumn _text(
    String id,
    String title,
    double width,
    String Function(PunchItem p) text, {
    double min = 80,
    MzCellStyle? decoration,
  }) => _column(
    text: text,
    value: text,
    MzColumn(
      id: id,
      title: title,
      width: _sizers.width(id, width, min: min),
      // Wrapped text from the top.
      cellStyle: decoration == null
          ? (_wrap
                ? const MzCellStyle(alignment: AlignmentDirectional.topStart)
                : null)
          : _wrap
          ? decoration.copyWith(
              padding: switch (decoration.padding) {
                final EdgeInsetsDirectional p => EdgeInsetsDirectional.only(
                  start: p.start,
                  end: p.end,
                  top: 24,
                  bottom: 24,
                ),
                final EdgeInsets p => p.copyWith(top: 24, bottom: 24),
                _ => const EdgeInsets.symmetric(vertical: 24),
              },
              alignment: AlignmentDirectional.topStart,
            )
          : decoration,
      headerBuilder: decoration == null ? null : showcaseHeader(title),
      maxLines: _wrap ? 3 : 1,
    ),
  );

  MzColumn _date(
    String id,
    String title,
    DateTime Function(PunchItem p) date,
  ) => _column(
    text: (p) => showcaseDate(date(p)),
    value: date,
    MzColumn(
      id: id,
      title: title,
      width: _sizers.width(id, 136, min: 110),
      cellStyle: MzCellStyle(
        alignment: _wrap
            ? AlignmentDirectional.topStart
            : AlignmentDirectional.centerStart,
      ),
    ),
  );

  // Widths are the design's (Figma 37:1988, 1792px wide): each column's
  // content plus 16px each side; Status and Trade have 16px more before
  // their content.
  List<MzColumnNode> _columns() => [
    _text('number', 'Number', 92, (p) => p.number),
    _text('description', 'Description', 432, (p) => p.description, min: 140),
    _column(
      value: (p) => p.status.index,
      MzColumn(
        id: 'status',
        title: 'Status',
        width: _sizers.width('status', 192, min: 110),
        cellStyle: showcaseCellStyle(start: 32),
        headerBuilder: showcaseHeader('Status'),
        cellBuilder: _cell(
          (context, p) => ShowcaseStatus(
            label: p.status.label,
            tone: switch (p.status) {
              PunchStatus.open => ShowcaseTone.blue,
              PunchStatus.passed => ShowcaseTone.green,
              PunchStatus.failed => ShowcaseTone.red,
            },
          ),
        ),
      ),
    ),
    _text(
      'trade',
      'Trade',
      162,
      (p) => p.trade,
      decoration: showcaseCellStyle(start: 32),
    ),
    _date('created', 'Creation Date', (p) => p.created),
    _date('due', 'Due Date', (p) => p.due),
    _text('location', 'Location', 312, (p) => p.location, min: 120),
    _column(
      value: (p) => p.uploadedBy,
      MzColumn(
        id: 'uploadedBy',
        title: 'Uploaded By',
        width: _sizers.width('uploadedBy', 258, min: 140),
        cellBuilder: _cell(
          (context, p) => ShowcasePerson(p.uploadedBy, maxLines: _wrap ? 3 : 1),
        ),
      ),
    ),
  ];

  void _rebuildColumns() => setState(() {
    _columnList = _columns();
    _rows.columns = _columnList;
  });

  // ---- Paging and search --------------------------------------------------

  /// Search: the number, description, trade, location and uploader
  /// contain the query ([IndexTableData.where]).
  void _search(String query) {
    final q = query.trim().toLowerCase();
    _rows.where = q.isEmpty
        ? null
        : (p) =>
              '${p.number} ${p.description} ${p.trade} ${p.location} '
                      '${p.uploadedBy}'
                  .toLowerCase()
                  .contains(q);
  }

  int get _pageCount => math.max(1, (_rows.shown.length / _pageSize).ceil());

  /// The shown page of the sorted, searched rows.
  /// The rows of [_pageRows]: the same rows while the page's items stay.
  ListRows<PunchItem> _shownRows() {
    final items = _pageRows();
    final shown = _shown.items;
    if (items.length == shown.length &&
        Iterable<int>.generate(items.length)
            .every((i) => identical(items[i], shown[i]))) {
      return _shown;
    }
    return ListRows(items, keyOf: (p) => p.id);
  }

  List<PunchItem> _pageRows() {
    final all = _rows.shown;
    _page = _page.clamp(0, _pageCount - 1);
    final start = math.min(_page * _pageSize, all.length);
    return all.sublist(start, math.min(start + _pageSize, all.length));
  }

  void _rowsChanged() => setState(() => _page = 0);

  // ---- Build --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final width = _breakpoint.width;
    final theme = showcaseTableTheme(
      context,
      alwaysShowScrollbars: _alwaysScrollbar,
    );
    var table = MzTableTheme.merge(
      data: theme.copyWith(
        // Wrapped text starts where a one-line cell's text sits.
        cellStyle: _wrap
            ? MzCellStyle.from(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 24,
                ),
              )
            : null,
      ),
      child: MzTable(
        delegate: _shown = _shownRows(),
        columns: _columnList,
        // Wrapped rows size to their text; one-line rows take the theme's
        // height.
        itemExtent: _wrap ? null : theme.dataRowHeight,
        sorting: _rows.sorting,
        columnResizing: _sizers.resizing(
          () => setState(() => _columnList = _columns()),
        ),
        selection: MzTableSelection.rows(
          selected: _selected,
          onChanged: (change) =>
              setState(() => _selected = change.applyTo(_selected)),
          checkboxColumn: const MzCheckboxColumn(
            width: MzColumnWidth.fixed(72),
          ),
        ),
        navigation: const MzTableNavigation.rows(),
        // Cut-off text shows its whole value on hover (opt-in).
        tooltips: const MzCellTooltips(overflow: true),
      ),
    );
    if (width != null) {
      table = Align(
        alignment: AlignmentDirectional.topStart,
        child: SizedBox(width: width, child: table),
      );
    }
    return GalleryPage(
      framed: false,
      title: 'Punch Lists',
      description:
          'The Punch Lists screen from the Responsive Design file: page '
          'bar, view toggle, search and filter chips, a selectable sortable '
          'table with status dots and people, and the pager. The sorted '
          'header is blue with its arrow right after the label '
          '(MzTableHeaderCellThemeData.sortIconPosition: afterLabel + '
          'labelStyle.sorted). Per the design '
          'rules, headers stay on one line, the horizontal scrollbar stays '
          'visible whenever columns are cut off, and after resizing a '
          'column by hand its text can wrap to three lines, top-aligned, '
          'with "…" and a tooltip only when cut off. Use "Breakpoint" to '
          'preview the Large / Medium / Small widths.',
      above: ShowcaseTheme(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ShowcasePageBar(
              title: 'Punch Lists',
              actions: [
                ShowcaseButton(
                  label: 'Create Punch List',
                  icon: Icons.add,
                  filled: true,
                ),
              ],
            ),
            ShowcaseSearchRow(
              hint: 'Search Punch Lists',
              leading: const [ShowcaseViewToggle()],
              filters: const [
                ShowcaseFilter('Status'),
                ShowcaseFilter('Trade'),
                ShowcaseFilter('Punch Lists'),
                ShowcaseFilter.search('Location'),
                ShowcaseFilter.search('Responsible Contractor'),
                ShowcaseFilter.grouping(),
                ShowcaseFilter.columns(),
              ],
              onSearch: _search,
            ),
          ],
        ),
      ),
      table: ShowcaseTheme(child: table),
      below: ShowcaseTheme(
        child: ShowcasePager(
          page: _page,
          pageCount: _pageCount,
          pageSize: _pageSize,
          onPage: (p) => setState(() => _page = p),
          onPageSize: (s) => setState(() {
            _pageSize = s;
            _page = 0;
          }),
        ),
      ),
      controls: [
        ControlSection(
          title: 'Design rules',
          children: [
            ChoiceControl<_Breakpoint>(
              label: 'Breakpoint',
              value: _breakpoint,
              options: {for (final b in _Breakpoint.values) b: b.label},
              onChanged: (b) => setState(() => _breakpoint = b),
            ),
            SwitchControl(
              label: 'Wrap text to 3 lines (after manual resize)',
              help: 'itemExtent: null (rows fit their text) + maxLines: 3',
              value: _wrap,
              onChanged: (v) {
                setState(() => _wrap = v);
                _rebuildColumns();
              },
            ),
            SwitchControl(
              label: 'Scrollbar always visible',
              help: 'MzTableScrollbars(thumbVisibility: true)',
              value: _alwaysScrollbar,
              onChanged: (v) => setState(() => _alwaysScrollbar = v),
            ),
            const HintControl(
              'Tooltips on cut-off text: tooltips: '
              'MzCellTooltips(overflow: true). Columns keep a minimum width '
              'so essential content stays visible.',
            ),
          ],
        ),
      ],
    );
  }
}
