import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/pages/editing/fill_series.dart';
import 'package:mz_table_example/pages/tree/employee_detail_panel.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

enum _ReorderIndicator { defaultStyle, accentLine, highlight }

/// All-in-one interactive playground combining 100% of mz_table features in a
/// single table so every cross-feature combination can be toggled and tested
/// together: nested collapsible column groups, leading/trailing/scrolled-past
/// pins, pinned rows, resizing, customizable column & row reordering, row
/// swiping, column menu & side-sheet panel, group panel, sorting, filter row,
/// column & row spans (`MzRowSpanAlignment`), grouping, master/detail rows,
/// row/cell/range/column selection, cell/row/batch inline editing with
/// validation & undo/redo, fill handle, clipboard, notes, tooltips, context
/// menu, footer totals, status bar, and configurable scrollbars.
class PlaygroundPage extends StatefulWidget {
  const PlaygroundPage({super.key});

  @override
  State<PlaygroundPage> createState() => _PlaygroundPageState();
}

class _PlaygroundPageState extends State<PlaygroundPage>
    with EmployeeTableData {
  MzBandLayout _bandLayout = MzBandLayout.levels;
  bool _headerAutoHeight = false;
  bool _filterRow = true;
  bool _mergedCells = true;
  bool _rowSpans = false;
  MzRowSpanAlignment _rowSpanAlignment = MzRowSpanAlignment.sticky;
  bool _groupPanel = false;
  bool _details = true;
  bool _footer = true;
  bool _statusBar = true;
  bool _rowSelect = false;
  bool _pinnedRows = false;
  bool _scrolledPastCity = false;
  bool _rowReorder = false;
  bool _rowSwipe = false;
  bool _compactForSwipe = true;
  Set<Object>? _hiddenBeforeSwipe;
  bool _cellNotes = true;
  bool _contextMenu = true;
  MzResizeBehavior _resizeBehavior = MzResizeBehavior.normal;
  MzDragSourceMode _reorderSource = MzDragSourceMode.ghost;
  bool _displaceColumns = true;
  _ReorderIndicator _reorderIndicator = _ReorderIndicator.defaultStyle;
  MzEditMode _editMode = MzEditMode.cell;
  MzRowEditors _rowEditors = MzRowEditors.active;
  bool _validateRow = true;
  MzScrollbarPlacement _hScroll = MzScrollbarPlacement.overlay;
  MzScrollbarPlacement _vScroll = MzScrollbarPlacement.overlay;
  MzScrollbarSpan _vSpan = MzScrollbarSpan.table;

  @override
  bool get editable => true;

  @override
  void didCreateData() {
    data.openDetails = {'2'};
  }

  bool _isNextShown(Object id, Object nextId) {
    final shown = data.shownColumns;
    final at = shown.indexWhere((c) => c.id == id);
    return at >= 0 &&
        at + 1 < shown.length &&
        shown[at + 1].id == nextId &&
        shown[at].pin == shown[at + 1].pin;
  }

  static final Set<String> _knownCountries = {
    for (final (_, country) in EmployeeData.places) country,
  };

  static String _stripLevelSuffix(String raw) {
    for (final level in Level.values) {
      final suffix = ' (${level.label})';
      if (raw.endsWith(suffix)) {
        return raw.substring(0, raw.length - suffix.length);
      }
    }
    return raw;
  }

  String _stripCountrySuffix(Employee e, String raw) {
    final comma = raw.lastIndexOf(', ');
    if (comma < 0) return raw;
    final tail = raw.substring(comma + 2);
    if (tail == e.country ||
        _knownCountries.contains(tail) ||
        data.items.any((item) => item.country == tail) ||
        _mergesLocation(e)) {
      return raw.substring(0, comma);
    }
    return raw;
  }

  bool _mergesLocation(Employee e) =>
      _mergedCells &&
      !_scrolledPastCity &&
      e.remote &&
      _isNextShown('city', 'country');

  bool _mergesRole(Employee e) =>
      _mergedCells &&
      e.level == Level.principal &&
      _isNextShown('role', 'level');

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) {
    final dept = columns.department();
    return [
      columns.id(pin: MzColumnPin.leading),
      columns.name(pin: MzColumnPin.leading, notes: _cellNotes),
      MzColumnGroup(
        id: 'job',
        label: 'Job',
        children: [
          dept.copyWith(
            spanRows: _rowSpans,
            noteOf: _cellNotes
                ? columns.cell((e) => e.note.isEmpty ? null : e.note)
                : null,
          ),
          columns.column(
            MzColumn(
              id: 'role',
              title: 'Role',
              width: columns.width('role', 150),
              overflowTooltip: true,
              editor: columns.textEditor,
            ),
            text: (e) =>
                _mergesRole(e) ? '${e.role} (${e.level.label})' : e.role,
            value: (e) => e.role,
            write: (e, v) => e..role = _stripLevelSuffix('${v ?? ''}'),
          ),
          columns.level(),
        ],
      ),
      MzColumnGroup(
        id: 'location',
        label: 'Location',
        collapsible: true,
        children: [
          columns.column(
            MzColumn(
              id: 'city',
              title: 'City',
              pin: _scrolledPastCity
                  ? MzColumnPin.leadingWhenScrolledPast
                  : MzColumnPin.none,
              width: columns.width('city', 130),
              overflowTooltip: true,
              editor: columns.textEditor,
            ),
            text: (e) =>
                _mergesLocation(e) ? '${e.city}, ${e.country}' : e.city,
            value: (e) => e.city,
            write: (e, v) => e..city = _stripCountrySuffix(e, '${v ?? ''}'),
          ),
          columns.column(
            MzColumn(
              id: 'country',
              title: 'Country',
              width: columns.width('country', 120),
              groupShow: MzColumnGroupShow.open,
              editor: columns.textEditor,
            ),
            text: (e) => e.country,
            write: (e, v) => e..country = '${v ?? ''}',
          ),
        ],
      ),
      MzColumnGroup(
        id: 'comp',
        label: 'Compensation',
        collapsible: true,
        children: [
          MzColumnGroup(
            id: 'base',
            label: 'Base pay',
            children: [columns.salary(), columns.bonus()],
          ),
          MzColumnGroup(
            id: 'perf',
            label: 'Performance',
            collapsible: true,
            expanded: false,
            children: [
              columns.rating(),
              columns.column(
                MzColumn(
                  id: 'projects',
                  title: 'Projects',
                  width: columns.width('projects', 100),
                  groupShow: MzColumnGroupShow.open,
                  type: MzColumnType.number(
                    value: columns.cell((e) => e.projects),
                    editable: true,
                  ),
                ),
                value: (e) => e.projects,
                write: (e, v) =>
                    e..projects = (v as num?)?.round() ?? e.projects,
              ),
            ],
          ),
        ],
      ),
      columns.active(),
      columns.startDate(),
      columns.column(
        MzColumn(
          id: 'status',
          title: 'Status',
          width: columns.width('status', 110),
          pin: MzColumnPin.trailing,
        ),
        text: (e) => e.active ? 'Active' : 'Inactive',
        value: (e) => e.active,
      ),
    ];
  }

  int _columnSpan(int index, MzColumn column) {
    final e = itemAt(index);
    if (e == null) return 1;
    if (column.id == 'city' && _mergesLocation(e)) return 2;
    if (column.id == 'role' && _mergesRole(e)) return 2;
    return 1;
  }

  void _rebuildColumns() => data.restyle(buildColumns(columns));

  static const _swipeColumnsWide = {'id', 'name', 'department', 'active'};
  static const _swipeColumnsNarrow = {'name', 'active'};

  void _applySwipeColumns({required bool compact}) {
    if (compact) {
      _hiddenBeforeSwipe ??= data.hiddenColumns;
      final keep = MediaQuery.sizeOf(context).width < 600
          ? _swipeColumnsNarrow
          : _swipeColumnsWide;
      final toHide = [
        for (final leaf in data.leaves)
          if (!keep.contains(leaf.id) && !leaf.hidden) leaf.id,
      ];
      final toShow = [
        for (final leaf in data.leaves)
          if (keep.contains(leaf.id) && leaf.hidden) leaf.id,
      ];
      if (toHide.isNotEmpty) data.setColumnsVisible(toHide, visible: false);
      if (toShow.isNotEmpty) data.setColumnsVisible(toShow, visible: true);
    } else if (_hiddenBeforeSwipe case final before?) {
      _hiddenBeforeSwipe = null;
      final toShow = [
        for (final leaf in data.leaves)
          if (!before.contains(leaf.id) && leaf.hidden) leaf.id,
      ];
      final toHide = [
        for (final leaf in data.leaves)
          if (before.contains(leaf.id) && !leaf.hidden) leaf.id,
      ];
      if (toShow.isNotEmpty) data.setColumnsVisible(toShow, visible: true);
      if (toHide.isNotEmpty) data.setColumnsVisible(toHide, visible: false);
    }
  }

  Object? _validateEmployeeRow(Employee e, Map<Object, Object?> values) {
    final rawLevel = values.containsKey('level') ? values['level'] : e.level;
    final isPrincipal =
        rawLevel == Level.principal || rawLevel == Level.principal.label;
    final rawSalary = values.containsKey('salary')
        ? values['salary']
        : e.salary;
    final salary = rawSalary is num ? rawSalary : e.salary;
    if (isPrincipal && salary < 120000) {
      return const MzValidation.error(
        'Principal level requires salary >= 120,000',
      );
    }
    return null;
  }

  void _fill(MzCellFill fill) {
    final MzCellFill(:source, :target) = fill;
    final rowCount = data.rows.rowCount;
    final a = source.anchorRow;
    final b = source.focusRow;
    final to = target.focusRow;
    final leaves = data.shownColumns;
    final c0 = leaves.indexWhere((c) => c.id == source.anchorColumn);
    final c1 = leaves.indexWhere((c) => c.id == source.focusColumn);
    if (a < 0 ||
        b < 0 ||
        to < 0 ||
        a >= rowCount ||
        b >= rowCount ||
        to >= rowCount ||
        c0 < 0 ||
        c1 < 0) {
      return;
    }
    final top = math.min(a, b);
    final bottom = math.max(a, b);
    final down = to > bottom;
    final sourceItems = <Employee>[
      for (var i = top; i <= bottom; i++)
        if (itemAt(i) case final e?) e,
    ];
    final targetItems = <Employee>[];
    if (down) {
      for (var i = bottom + 1; i <= to; i++) {
        if (itemAt(i) case final e?) targetItems.add(e);
      }
    } else {
      for (var i = top - 1; i >= to; i--) {
        if (itemAt(i) case final e?) targetItems.add(e);
      }
    }
    if (sourceItems.isEmpty || targetItems.isEmpty) return;
    final selectedColumns = leaves.sublist(
      math.min(c0, c1),
      math.max(c0, c1) + 1,
    );
    data.batch(() {
      for (final column in selectedColumns) {
        final reads = data.readsOf(column.id);
        if (reads?.write == null) continue;
        final seeds = [
          for (final item in sourceItems)
            switch (reads!.value?.call(item)) {
              final value? => column.format?.call(value) ?? '$value',
              null => data.textOf(column.id, item),
            },
        ];
        final texts = fillSeries(
          down ? seeds : seeds.reversed.toList(),
          targetItems.length,
        );
        for (var k = 0; k < targetItems.length; k++) {
          Object? value = texts[k];
          if (column.parse case final parse?) {
            try {
              value = parse(texts[k]);
            } on FormatException {
              continue;
            }
          }
          data.write(targetItems[k], column.id, value);
        }
      }
    });
    controller.range.setRange(
      MzCellRange(
        down ? top : bottom,
        selectedColumns.first.id,
        to,
        selectedColumns.last.id,
      ),
    );
  }

  int get _selectedRowCount =>
      data.shown.where((e) => data.selected.contains(data.keyOf(e))).length;

  Widget _cellSelectionStatus(BuildContext context) {
    final ranges = controller.range.ranges;
    if (ranges.isEmpty) return const SizedBox.shrink();
    final rows = data.rows;
    final shownColumns = data.shownColumns;
    if (ranges.length == 1) {
      final clamped = ranges.single.clampTo(rows.rowCount);
      if (clamped == null) return const SizedBox.shrink();
      final (r0, r1) = clamped.rows;
      final c0 = shownColumns.indexWhere((c) => c.id == clamped.anchorColumn);
      final c1 = shownColumns.indexWhere((c) => c.id == clamped.focusColumn);
      if (r0 < 0 || c0 < 0 || c1 < 0) return const SizedBox.shrink();
      var dataRows = 0;
      for (var r = math.min(r0, r1); r <= math.max(r0, r1); r++) {
        if (rows.rowKindAt(r).isRow) dataRows++;
      }
      final colCount = (c1 - c0).abs() + 1;
      final cellCount = dataRows * colCount;
      if (cellCount == 0) return const SizedBox.shrink();
      if (cellCount == 1) return const Text('1 cell selected');
      return Text('$cellCount cells selected ($dataRows × $colCount)');
    }
    final cells = <(int, int)>{};
    for (final range in ranges) {
      final clamped = range.clampTo(rows.rowCount);
      if (clamped == null) continue;
      final (r0, r1) = clamped.rows;
      final c0 = shownColumns.indexWhere((c) => c.id == clamped.anchorColumn);
      final c1 = shownColumns.indexWhere((c) => c.id == clamped.focusColumn);
      if (r0 < 0 || c0 < 0 || c1 < 0) continue;
      for (var r = math.min(r0, r1); r <= math.max(r0, r1); r++) {
        if (!rows.rowKindAt(r).isRow) continue;
        for (var c = math.min(c0, c1); c <= math.max(c0, c1); c++) {
          cells.add((r, c));
        }
      }
    }
    if (cells.isEmpty) return const SizedBox.shrink();
    return Text('${cells.length} cells selected (${ranges.length} ranges)');
  }

  Map<MzRangeAggregate, num> _rangeAggregates(MzCellRange range) {
    final rows = data.rows;
    final shownColumns = data.shownColumns;
    final clamped = range.clampTo(rows.rowCount);
    if (clamped == null) return const {};
    final (r0, r1) = clamped.rows;
    final c0 = shownColumns.indexWhere((c) => c.id == clamped.anchorColumn);
    final c1 = shownColumns.indexWhere((c) => c.id == clamped.focusColumn);
    if (r0 < 0 || c0 < 0 || c1 < 0) return const {};
    final numbers = <num>[
      for (var r = math.min(r0, r1); r <= math.max(r0, r1); r++)
        if (rows.rowKindAt(r).isRow)
          for (var c = math.min(c0, c1); c <= math.max(c0, c1); c++)
            if (shownColumns[c].value?.call(r) case final num n when n.isFinite)
              n,
    ];
    if (numbers.isEmpty) return const {};
    final sum = numbers.fold<num>(0, (a, b) => a + b);
    return {
      MzRangeAggregate.count: numbers.length,
      MzRangeAggregate.sum: sum,
      MzRangeAggregate.average: sum / numbers.length,
    };
  }

  void _clearRanges(List<MzCellRange> ranges) {
    final leaves = data.shownColumns;
    final rowCount = data.rows.rowCount;
    data.batch(() {
      for (final range in ranges) {
        final clamped = range.clampTo(rowCount);
        if (clamped == null) continue;
        final (r0, r1) = clamped.rows;
        final c0 = leaves.indexWhere((c) => c.id == clamped.anchorColumn);
        final c1 = leaves.indexWhere((c) => c.id == clamped.focusColumn);
        if (r0 < 0 || c0 < 0 || c1 < 0) continue;
        for (var r = math.min(r0, r1); r <= math.max(r0, r1); r++) {
          final e = itemAt(r);
          if (e == null) continue;
          for (var c = math.min(c0, c1); c <= math.max(c0, c1); c++) {
            final col = leaves[c];
            if (col.id == 'start' ||
                col.id == 'level' ||
                data.readsOf(col.id)?.write == null) {
              continue;
            }
            final blank = switch (col.id) {
              'salary' || 'bonus' || 'rating' || 'projects' => 0,
              'active' => false,
              _ when col.filterKind == MzFilterInputKind.date => null,
              _ => '',
            };
            data.write(e, col.id, blank);
          }
        }
      }
    });
  }

  void _openColumnPanel() {
    showMzColumnPanel(
      context: context,
      builder: (context, close) => ListenableBuilder(
        listenable: data,
        builder: (context, _) => MzColumnPanel(
          columns: data.columns,
          hiding: columnHiding,
          pinning: tablePinning,
          reordering: columnReordering(),
          grouping: data.grouping(),
          onClose: close,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([data, controller.draft]),
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final base = MzTableTheme.of(context);
    final colors = MzTableTokens.of(context).colors;
    final grouping = data.grouping();
    final pinning = MzTablePinning(
      budget: pinBudget,
      onPinChanged: data.onPinChanged,
      leadingRowCount: _pinnedRows ? 1 : 0,
      trailingRowCount: _pinnedRows ? 1 : 0,
    );
    return GalleryPage(
      title: 'Feature playground',
      description:
          'All mz_table features combined in one table for interactive '
          'cross-feature testing: nested collapsible column groups, leading, '
          'trailing & scrolled-past pins, pinned rows, resizing behaviors, '
          'customizable column & row reordering, row swiping, full column '
          'menu & side-sheet panel, group panel, sorting, filter row, column '
          '& row spans, grouping, master/detail rows, row/cell/range '
          'selection, cell/row/batch inline editing with validation & '
          'undo/redo, fill handle, clipboard, notes, tooltips, context menu, '
          'footer totals, status bar, and configurable scrollbars.',
      above: _groupPanel
          ? MzTableGroupPanel(columns: data.columns, grouping: grouping)
          : null,
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          border: MzTableBorder(
            column: base.border?.column,
            row: base.border?.row,
            header: base.border?.header,
            footer: base.border?.footer,
            pinned: BorderSide(color: colors.outline),
          ),
          cellTheme: MzTableCellThemeData(rowSpanAlignment: _rowSpanAlignment),
          headerCellTheme: MzTableHeaderCellThemeData(bandLayout: _bandLayout),
          scrollbars: MzTableScrollbars(
            horizontalPlacement: _hScroll,
            verticalPlacement: _vScroll,
            verticalSpan: _vSpan,
            thumbVisibility: true,
          ),
        ),
        child: MzTable(
          delegate: data.rows,
          columns: data.columns,
          controller: controller,
          header: MzTableHeader(
            autoHeight: _headerAutoHeight,
            onFoldChanged: data.onFoldChanged,
          ),
          sorting: data.sorting,
          filtering: data.filtering(filterRow: _filterRow),
          columnMenu: const MzColumnMenu(
            filterDialog: true,
            checklist: MzValueChecklist(),
            columnChooser: true,
          ),
          columnHiding: columnHiding,
          columnResizing: MzColumnResizing(
            behavior: _resizeBehavior,
            vicinity: columnResizing.vicinity,
            onResize: data.onColumnResize,
          ),
          columnReordering: MzColumnReordering(
            onReorder: data.onColumnReorder,
            sourceMode: _reorderSource,
            displaceColumns: _displaceColumns,
            dropIndicator: switch (_reorderIndicator) {
              _ReorderIndicator.defaultStyle => null,
              _ReorderIndicator.accentLine => MzLineDropIndicator(
                color: colors.primary,
                thickness: 4,
              ),
              _ReorderIndicator.highlight => MzHighlightDropIndicator(
                color: colors.primary.withValues(alpha: 0.16),
              ),
            },
          ),
          pinning: pinning,
          mergedCells: _mergedCells
              ? MzMergedCells(columnSpan: _columnSpan)
              : null,
          grouping: _groupPanel || data.groupBy.isNotEmpty ? grouping : null,
          rowDetails: _details
              ? MzRowDetails(
                  toggleColumn: 'name',
                  expanded: data.openDetails,
                  onExpansionChanged: data.onDetailsChanged,
                  builder: (context, index) => switch (data.itemAt(index)) {
                    final e? => EmployeeDetailPanel(
                      employee: e,
                      nestedTable: false,
                    ),
                    null => const SizedBox.shrink(),
                  },
                )
              : null,
          rowReordering: _rowReorder
              ? MzRowReordering(onReorder: data.onRowReorder)
              : null,
          rowSwiping: _rowSwipe
              ? MzRowSwiping(
                  start: [
                    MzSwipeAction(
                      label: 'Toggle active',
                      icon: Icons.flag_outlined,
                      onPressed: (index) {
                        if (itemAt(index) case final e?) {
                          data.write(e, 'active', !e.active);
                        }
                      },
                    ),
                  ],
                  end: [
                    MzSwipeAction(
                      label: 'Delete',
                      icon: Icons.delete_outline,
                      destructive: true,
                      onPressed: (index) {
                        if (itemAt(index) case final e?) {
                          final key = data.keyOf(e);
                          if (controller.draft.cell?.rowKey == key) {
                            controller.endEdit(cancel: true);
                          }
                          data.edits.remove(key);
                        }
                      },
                    ),
                  ],
                )
              : null,
          contextMenuBuilder: _contextMenu
              ? (context, details) => MzTableMaterialContextMenu(
                  details: details,
                  buttonItems: [
                    ContextMenuButtonItem(
                      label: 'Toggle detail',
                      onPressed: () {
                        if (details.rowKey case final key?) {
                          final open = data.openDetails.contains(key);
                          data.onDetailsChanged(
                            MzExpansionChange(key, expanded: !open),
                          );
                        }
                        details.hide();
                      },
                    ),
                    const ContextMenuButtonItem(
                      label: 'Archive (disabled)',
                      onPressed: null,
                    ),
                  ],
                )
              : null,
          navigation: const MzTableNavigation.cells(),
          selection: _rowSelect
              ? data.rowSelection()
              : const MzTableSelection.cells(columns: true),
          editing: data.editing(
            mode: _editMode,
            rowEditors: _rowEditors,
            validateRow: _validateRow ? _validateEmployeeRow : null,
            onFill: _fill,
          ),
          cellMarks: data.marks,
          clipboard: MzTableClipboard(
            onPaste: data.paste(context),
            onClear: (e) => _clearRanges(e.ranges),
            onCut: (e) => _clearRanges(e.ranges),
          ),
          tooltips: const MzCellTooltips(overflow: true),
          emptyBuilder: (context) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('No matching rows'),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => data.filters = const {},
                  child: const Text('Clear filters'),
                ),
              ],
            ),
          ),
          footer: _footer
              ? MzTableFooter.totals(
                  totals: data.totals,
                  label: 'Total (${data.shownCount})',
                  labelColumn: 'name',
                )
              : null,
        ),
      ),
      below: _statusBar
          ? MzTableStatusBar(
              controller: controller,
              delegate: data.rows,
              selectedRowCount: _rowSelect ? _selectedRowCount : null,
              items: [
                const MzStatusItem.rowCount(),
                const MzStatusItem.selectedCount(),
                if (!_rowSelect) ...[
                  MzStatusItem.custom(_cellSelectionStatus),
                  MzStatusItem.range(aggregates: _rangeAggregates),
                ],
              ],
            )
          : null,
      controls: [
        ControlSection(
          title: 'Structure & Spans',
          children: [
            ChoiceControl<MzBandLayout>(
              label: 'Band layout',
              value: _bandLayout,
              options: const {
                MzBandLayout.levels: 'Levels (default)',
                MzBandLayout.spanned: 'Spanned',
              },
              onChanged: (v) => setState(() => _bandLayout = v),
            ),
            SwitchControl(
              label: 'Header autoHeight',
              value: _headerAutoHeight,
              onChanged: (v) => setState(() => _headerAutoHeight = v),
            ),
            SwitchControl(
              label: 'Filter row',
              value: _filterRow,
              onChanged: (v) => setState(() => _filterRow = v),
            ),
            SwitchControl(
              label: 'Merged cells (City+Country, Principal Role+Level)',
              value: _mergedCells,
              onChanged: (v) => setState(() {
                _mergedCells = v;
                _rebuildColumns();
              }),
            ),
            SwitchControl(
              label: 'Row spans (Department)',
              value: _rowSpans,
              onChanged: (v) => setState(() {
                _rowSpans = v;
                if (v && data.sortKeys.isEmpty) {
                  data.sortKeys = const [MzSortKey('department')];
                }
                _rebuildColumns();
              }),
            ),
            if (_rowSpans)
              ChoiceControl<MzRowSpanAlignment>(
                label: 'Row span alignment',
                value: _rowSpanAlignment,
                options: const {
                  MzRowSpanAlignment.sticky: 'Sticky',
                  MzRowSpanAlignment.center: 'Center',
                  MzRowSpanAlignment.top: 'Top',
                },
                onChanged: (v) => setState(() => _rowSpanAlignment = v),
              ),
            SwitchControl(
              label: 'Group by Department',
              value: data.groupBy.contains('department'),
              onChanged: (v) {
                data.groupBy = [
                  for (final id in data.groupBy)
                    if (id != 'department') id,
                  if (v) 'department',
                ];
              },
            ),
            SwitchControl(
              label: 'Group panel (drag header)',
              value: _groupPanel,
              onChanged: (v) => setState(() => _groupPanel = v),
            ),
            SwitchControl(
              label: 'Master / detail rows',
              value: _details,
              onChanged: (v) => setState(() => _details = v),
            ),
            SwitchControl(
              label: 'Pinned leading & trailing rows',
              value: _pinnedRows,
              onChanged: (v) => setState(() => _pinnedRows = v),
            ),
            SwitchControl(
              label: 'Scrolled-past City pin',
              value: _scrolledPastCity,
              onChanged: (v) => setState(() {
                _scrolledPastCity = v;
                _rebuildColumns();
                data.setColumnPins({
                  'city': v
                      ? MzColumnPin.leadingWhenScrolledPast
                      : MzColumnPin.none,
                });
              }),
            ),
            SwitchControl(
              label: 'Footer totals',
              value: _footer,
              onChanged: (v) => setState(() => _footer = v),
            ),
            SwitchControl(
              label: 'Status bar',
              value: _statusBar,
              onChanged: (v) => setState(() => _statusBar = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Columns & Rows',
          children: [
            ActionsControl(
              actions: {
                'Open column panel':
                    MzTableSlots.maybeOf(context)?.showSideSheet == null
                    ? null
                    : _openColumnPanel,
              },
            ),
            ChoiceControl<MzResizeBehavior>(
              label: 'Resize behavior',
              value: _resizeBehavior,
              options: const {
                MzResizeBehavior.normal: 'Normal',
                MzResizeBehavior.pushAndPull: 'Push & pull',
                MzResizeBehavior.cascade: 'Cascade',
                MzResizeBehavior.chain: 'Chain',
              },
              onChanged: (v) => setState(() => _resizeBehavior = v),
            ),
            ChoiceControl<MzDragSourceMode>(
              label: 'Column drag source',
              value: _reorderSource,
              options: const {
                MzDragSourceMode.ghost: 'Ghost',
                MzDragSourceMode.hidden: 'Hidden',
                MzDragSourceMode.original: 'Original',
              },
              onChanged: (v) => setState(() => _reorderSource = v),
            ),
            SwitchControl(
              label: 'Column reorder live slide',
              value: _displaceColumns,
              onChanged: (v) => setState(() => _displaceColumns = v),
            ),
            ChoiceControl<_ReorderIndicator>(
              label: 'Column drop indicator',
              value: _reorderIndicator,
              options: const {
                _ReorderIndicator.defaultStyle: 'Default',
                _ReorderIndicator.accentLine: 'Bold line',
                _ReorderIndicator.highlight: 'Highlight',
              },
              onChanged: (v) => setState(() => _reorderIndicator = v),
            ),
            SwitchControl(
              label: 'Row reordering',
              value: _rowReorder,
              onChanged: (v) => setState(() => _rowReorder = v),
            ),
            SwitchControl(
              label: 'Row swiping (touch)',
              value: _rowSwipe,
              onChanged: (v) => setState(() {
                _rowSwipe = v;
                if (v && _compactForSwipe) {
                  _applySwipeColumns(compact: true);
                } else if (!v) {
                  _applySwipeColumns(compact: false);
                }
              }),
            ),
            if (_rowSwipe) ...[
              SwitchControl(
                label: 'Compact columns (fit width for touch swipe)',
                value: _compactForSwipe,
                onChanged: (v) => setState(() {
                  _compactForSwipe = v;
                  _applySwipeColumns(compact: v);
                }),
              ),
              const HintControl(
                'Touch swipe activates when visible columns fit the table '
                'width (no horizontal scroll).',
              ),
            ],
            SwitchControl(
              label: 'Cell notes',
              value: _cellNotes,
              onChanged: (v) => setState(() {
                _cellNotes = v;
                _rebuildColumns();
              }),
            ),
            SwitchControl(
              label: 'Context menu',
              value: _contextMenu,
              onChanged: (v) => setState(() => _contextMenu = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Selection & Editing',
          children: [
            SwitchControl(
              label: 'Row selection (vs cell/range)',
              value: _rowSelect,
              onChanged: (v) => setState(() => _rowSelect = v),
            ),
            ChoiceControl<MzEditMode>(
              label: 'Edit mode',
              value: _editMode,
              options: const {
                MzEditMode.cell: 'Cell',
                MzEditMode.row: 'Row',
                MzEditMode.batch: 'Batch',
              },
              onChanged: (v) => setState(() => _editMode = v),
            ),
            if (_editMode == MzEditMode.row)
              ChoiceControl<MzRowEditors>(
                label: 'Row editors',
                value: _rowEditors,
                options: const {
                  MzRowEditors.active: 'Active cell',
                  MzRowEditors.all: 'All editable cells',
                },
                onChanged: (v) => setState(() => _rowEditors = v),
              ),
            SwitchControl(
              label: 'Row validation (Principal >= 120k)',
              value: _validateRow,
              onChanged: (v) => setState(() => _validateRow = v),
            ),
            ActionsControl(
              actions: {
                'Commit all':
                    data.pending.isNotEmpty || controller.draft.cell != null
                    ? () {
                        if (controller.endEdit()) {
                          data.commitAll(
                            validateRow: _validateRow
                                ? _validateEmployeeRow
                                : null,
                          );
                        }
                      }
                    : null,
                'Discard all':
                    data.pending.isNotEmpty || controller.draft.cell != null
                    ? () {
                        controller.endEdit(cancel: true);
                        data.discardAll();
                      }
                    : null,
                'Undo': data.canUndo ? data.undo : null,
                'Redo': data.canRedo ? data.redo : null,
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Scrollbars',
          children: [
            ChoiceControl<MzScrollbarPlacement>(
              label: 'Horizontal placement',
              value: _hScroll,
              options: const {
                MzScrollbarPlacement.overlay: 'Overlay',
                MzScrollbarPlacement.inside: 'Inside',
                MzScrollbarPlacement.outside: 'Outside',
              },
              onChanged: (v) => setState(() => _hScroll = v),
            ),
            ChoiceControl<MzScrollbarPlacement>(
              label: 'Vertical placement',
              value: _vScroll,
              options: const {
                MzScrollbarPlacement.overlay: 'Overlay',
                MzScrollbarPlacement.inside: 'Inside',
                MzScrollbarPlacement.outside: 'Outside',
              },
              onChanged: (v) => setState(() => _vScroll = v),
            ),
            ChoiceControl<MzScrollbarSpan>(
              label: 'Vertical align',
              value: _vSpan,
              options: const {
                MzScrollbarSpan.table: 'Table trailing edge',
                MzScrollbarSpan.body: 'Before trailing pins',
              },
              onChanged: (v) => setState(() => _vSpan = v),
            ),
          ],
        ),
      ],
    );
  }
}
