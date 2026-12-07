import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/workflow_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The "Example Advanced Log" (Figma: IT'S LOG, frames 1:2181,
/// 672:1666 and 1135:1504): grouped by status, scroll area columns through
/// Type, status pills, inline row editing and a record count.
class AdvancedLogPage extends StatefulWidget {
  const AdvancedLogPage({super.key});

  @override
  State<AdvancedLogPage> createState() => _ShowcaseAdvancedLogPageState();
}

class _ShowcaseAdvancedLogPageState extends State<AdvancedLogPage> {
  final _sizers = ShowcaseSizers();

  /// The page's data layer: groups by status, sorts (newest first) and
  /// searches the entries in plain Dart.
  late final IndexTableData<LogEntry> _rows;

  /// The columns, the page's: widths, pins, visibility and order the user
  /// changes apply here (`applyTo`). The design freezes ID through Type.
  late List<MzColumnNode> _columnList;

  bool _initialized = false;
  Brightness? _brightness;

  /// The scroll area, which the controls drive too.
  final _controller = MzTableController();

  bool _grouped = true;
  bool _rail = false;
  bool _groupSums = false;
  bool _autoHeight = false;
  bool _allEditors = true;
  bool _outlined = true;

  /// The tablet layout: a grey gutter down each group with the expand
  /// marker in it, instead of the checkbox column, the chevron column and
  /// the card.
  bool _tablet = false;
  MzEditMode _editMode = MzEditMode.row;

  /// Width of the tablet gutter (the checkbox column's width).
  static const _tabletGutter = 40.0;

  /// Width of the desktop design's leading chevron column.
  static const _gutter = 48.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (!_initialized) {
      _initialized = true;
      _brightness = brightness;
      _columnList = _pinThrough(_columns(), 'type');
      _rows = IndexTableData<LogEntry>(
        items: LogEntry.generate(120),
        keyOf: (e) => '${e.id}',
        columns: _columnList,
        sortKeys: const [MzSortKey('created', MzSortOrder.descending)],
        groupBy: const ['status'],
      )..addListener(_changed);
    } else if (_brightness != brightness) {
      _brightness = brightness;
      _columnList = restyleColumns(_columnList, _columns());
      _rows.columns = _columnList;
    }
  }

  @override
  void dispose() {
    if (_initialized) _rows.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  bool get _anyCollapsed => _rows.collapsed.isNotEmpty;

  void _setAllCollapsed({required bool collapsed}) =>
      _rows.collapseAll(collapsed: collapsed);

  /// Ends the open edit (its value staged), then writes every staged row
  /// as one undo step; an invalid open editor stays open.
  void _saveAll() {
    if (_controller.endEdit()) _rows.commitAll();
  }

  void _discardAll() {
    _controller.endEdit(cancel: true);
    _rows.discardAll();
  }

  // ---- Columns ------------------------------------------------------------

  /// [column] with its reads per entry ([withItemReads]).
  MzColumn _column(
    MzColumn column, {
    String Function(LogEntry e)? text,
    Object? Function(LogEntry e)? value,
    LogEntry Function(LogEntry e, Object? value)? write,
    Object? Function(LogEntry e, Object? value)? validate,
  }) => withItemReads<LogEntry>(
    // Late: the data's own columns are made as it is.
    (row) => _rows.itemAt(row),
    column,
    text: text,
    value: value,
    write: write,
    validate: validate,
  );

  /// The entry of a widget cell's row.
  MzColumnCellBuilder _cell(
    Widget Function(BuildContext context, LogEntry e) build,
  ) => itemCell((row) => _rows.itemAt(row), build);

  /// A read of a typed column's value by row.
  R? Function(int row) _read<R>(R? Function(LogEntry e) read) =>
      byItem((row) => _rows.itemAt(row), read);

  /// The input of a column's filter in the column menu
  /// (MzTableFiltering.inputFor).
  static MzFilterInputKind _filterKind(MzColumn column) => switch (column.id) {
    'value' || 'amount' => MzFilterInputKind.number,
    'public' => MzFilterInputKind.boolean,
    'created' || 'required' => MzFilterInputKind.date,
    'status' || 'type' => MzFilterInputKind.set,
    _ => MzFilterInputKind.text,
  };

  static ShowcaseTone _tone(LogStatus s) => switch (s) {
    LogStatus.approved => ShowcaseTone.green,
    LogStatus.submitted => ShowcaseTone.blue,
    LogStatus.rejected => ShowcaseTone.red,
    LogStatus.draft => ShowcaseTone.yellow,
    LogStatus.closed => ShowcaseTone.grey,
  };

  /// A money column (Figma: Value, Amount): end-aligned, 32px before its
  /// end. Built as a plain [MzColumn] with the number editor because
  /// [MzColumnType.number] takes no cell decoration.
  MzColumn _money(
    String id,
    String title,
    double Function(LogEntry e) value,
    void Function(LogEntry e, double v) set, {
    MzAggregate? aggregate,
  }) {
    String show(Object? v) => v is num ? showcaseMoney(v) : '';
    return _column(
      MzColumn(
        id: id,
        title: title,
        width: _sizers.width(id, 152, min: 100),
        aggregate: aggregate,
        cellStyle: showcaseCellStyle(end: 32),
        headerBuilder: showcaseHeader(
          title,
          end: true,
          padding: EdgeInsets.zero,
        ),
        numeric: true,
        format: show,
        parse: MzColumnType.parseNumber,
        editor: _numberEditor,
      ),
      text: (e) => show(value(e)),
      value: value,
      write: (e, v) {
        set(e, (v as num? ?? 0).toDouble());
        return e;
      },
    );
  }

  static Widget _numberEditor(
    BuildContext context,
    MzTableVicinity cell,
    MzEditDraft draft,
  ) => MzCellTextEditor(
    cell: cell,
    draft: draft,
    kind: MzCellEditorKind.number,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
  );

  static Widget _textEditor(
    BuildContext context,
    MzTableVicinity cell,
    MzEditDraft draft,
  ) => MzCellTextEditor(cell: cell, draft: draft);

  static Widget _checkboxEditor(
    BuildContext context,
    MzTableVicinity cell,
    MzEditDraft draft,
  ) => MzCellCheckboxEditor(cell: cell, draft: draft);

  static Widget _dateEditor(
    BuildContext context,
    MzTableVicinity cell,
    MzEditDraft draft,
  ) => MzCellDateEditor(cell: cell, draft: draft);

  /// The status editor: the design edits the status in its pill, with a
  /// caret.
  Widget _statusEditor(
    BuildContext context,
    MzTableVicinity cell,
    MzEditDraft draft,
  ) {
    final status = _rows.itemAt(cell.row)?.status ?? LogStatus.draft;
    return MzCellChoiceEditor<LogStatus>(
      cell: cell,
      draft: draft,
      options: LogStatus.values,
      labelOf: (s) => s is LogStatus ? s.label : '',
      editorStyle: _outlined
          ? MzCellEditorStyle.outlined(
              color: Colors.transparent,
              focusedColor: ShowcaseColors.of(context).primary,
              fillColor: _tone(status).fill(context),
              radius: 28,
              padding: const EdgeInsets.symmetric(vertical: 16),
              contentPadding: const EdgeInsetsDirectional.only(
                start: 38,
                top: 8,
                bottom: 8,
              ),
            )
          : null,
    );
  }

  // Widths are the design's (Figma 672:1666): the 48px chevron column,
  // then each column's content plus 16px each side; Date Created has
  // 16px more before it, Value and Amount after, From and Public none
  // before.
  List<MzColumnNode> _columns() => [
    MzColumn(
      id: 'gutter',
      title: 'Expand',
      width: const MzColumnWidth.fixed(_gutter),
      cellStyle: MzCellStyle.from(padding: EdgeInsets.zero),
      headerBuilder: (context) => ShowcaseExpandAll(
        listenable: _rows,
        anyCollapsed: () => _anyCollapsed,
        setAllCollapsed: _setAllCollapsed,
      ),
      cellBuilder: (_, _) => const SizedBox.shrink(),
      actions: const {
        MzColumnAction.pin,
        MzColumnAction.hide,
        MzColumnAction.select,
        MzColumnAction.menu,
      },
    ),
    _column(
      MzColumn(
        id: 'number',
        title: 'ID',
        // The tablet layout widens it by the gutter it lies over.
        width: _tablet
            ? _sizers.width('number-tablet', 132 + _tabletGutter)
            : _sizers.width('number', 132),
        // The tablet gutter lies under the start of the first column.
        cellStyle: _tablet
            ? MzCellStyle.from(
                padding: const EdgeInsetsDirectional.only(
                  start: _tabletGutter + 16,
                  end: 16,
                ),
              )
            : null,
      ),
      text: (e) => e.number,
    ),
    _column(
      MzColumn(
        id: 'description',
        title: 'Description',
        width: _sizers.width('description', 382, min: 140),
        editor: _textEditor,
      ),
      text: (e) => e.description,
      write: (e, v) => e..description = '$v',
      validate: (e, v) => '$v'.trim().isEmpty ? 'Required' : null,
    ),
    _column(
      MzColumn(
        id: 'status',
        title: 'Status',
        width: _sizers.width('status', 176, min: 120),
        // The pill fills the cell up to 16px before its end; the header
        // label keeps its 16px.
        cellStyle: showcaseCellStyle(start: 0),
        headerBuilder: showcaseHeader(
          'Status',
          padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
        ),
        cellBuilder: _cell(
          (context, e) => Center(
            child: SizedBox(
              width: double.infinity,
              child: ShowcasePill(label: e.status.label, tone: _tone(e.status)),
            ),
          ),
        ),
        parse: (text) => MzColumnType.parseChoice<LogStatus>(
          text,
          LogStatus.values,
          (s) => s.label,
        ),
        editor: _statusEditor,
      ),
      // Group rows show the label: "Approved".
      value: (e) => e.status.label,
      write: (e, v) => e
        ..status = switch (v) {
          final LogStatus status => status,
          final String label => LogStatus.values.firstWhere(
            (s) => s.label.toLowerCase() == label.trim().toLowerCase(),
            orElse: () => e.status,
          ),
          _ => e.status,
        },
    ),
    _column(
      MzColumn(
        id: 'type',
        title: 'Type',
        width: _sizers.width('type', 152),
        type: MzColumnType.choice<String>(
          value: _read((e) => e.type),
          options: LogEntry.types,
          editable: true,
        ),
      ),
      value: (e) => e.type,
      write: (e, v) => e..type = v as String? ?? e.type,
    ),
    _created(),
    _column(
      MzColumn(
        id: 'required',
        title: 'Date Required',
        width: _sizers.width('required', 176),
        type: MzColumnType.date(
          value: _read((e) => e.required),
          format: showcaseDate,
          parse: parseShowcaseDate,
          formatInEditor: true,
          editable: true,
        ),
      ),
      value: (e) => e.required,
      write: (e, v) => e..required = v as DateTime?,
    ),
    _money('value', 'Value', (e) => e.value, (e, v) => e.value = v),
    _money(
      'amount',
      'Amount',
      (e) => e.amount,
      (e, v) => e.amount = v,
      aggregate: MzAggregate.sum,
    ),
    _column(
      MzColumn(
        id: 'from',
        title: 'From',
        width: _sizers.width('from', 256, min: 140),
        cellStyle: showcaseCellStyle(start: 0),
        headerBuilder: showcaseHeader('From'),
        // Several people stack 16px apart; the row grows
        // (itemExtentBuilder, or rows sized to their content).
        drivesHeight: true,
        cellBuilder: _cell(
          (context, e) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 16,
              children: [for (final p in e.from) ShowcasePerson(p)],
            ),
          ),
        ),
      ),
      value: (e) => e.from.join(', '),
    ),
    _column(
      MzColumn(
        id: 'public',
        title: 'Public',
        width: _sizers.width('public', 136, min: 90),
        // Centred in a 120px frame from the column's start.
        cellStyle: showcaseCellStyle(start: 0),
        headerBuilder: showcaseHeader(
          'Public',
          center: true,
          padding: EdgeInsets.zero,
        ),
        cellBuilder: _cell((context, e) => ShowcaseCheckMark(value: e.public)),
        editor: _checkboxEditor,
      ),
      value: (e) => e.public ? 1 : 0,
      write: (e, v) => e..public = v == true || v == 1,
    ),
    _column(
      MzColumn(
        id: 'attachments',
        title: 'Attachments',
        width: _sizers.width('attachments', 140, min: 110),
        // Centred under the header label (a 100px frame from the start).
        cellStyle: showcaseCellStyle(
          start: 0,
          end: 40,
          alignment: AlignmentDirectional.center,
          textStyle: TextStyle(color: ShowcaseColors.of(context).primary),
        ),
        headerBuilder: showcaseHeader(
          'Attachments',
          center: true,
          padding: EdgeInsets.zero,
        ),
      ),
      value: (e) => e.attachments,
      text: (e) => '${e.attachments}',
    ),
  ];

  /// Date Created: 32px before its date. A plain [MzColumn] with the date
  /// editor, as [MzColumnType.date] takes no cell decoration.
  MzColumn _created() {
    String show(Object? v) => v is DateTime ? showcaseDate(v) : '';
    return _column(
      MzColumn(
        id: 'created',
        title: 'Date Created',
        width: _sizers.width('created', 192),
        cellStyle: showcaseCellStyle(start: 32),
        headerBuilder: showcaseHeader('Date Created'),
        format: show,
        parse: parseShowcaseDate,
        editor: _dateEditor,
      ),
      text: (e) => show(e.created),
      value: (e) => e.created,
      write: (e, v) => e..created = v as DateTime? ?? e.created,
    );
  }

  /// The default column menu with the design's wording: the built-in
  /// "Pin up to here" / "Unfreeze" entries read "Lock from Column" /
  /// "Unlock Columns" and come first.
  List<List<MzColumnMenuItem>> _columnMenu(
    MzColumnMenuRequest request,
    List<List<MzColumnMenuItem>> defaults,
  ) {
    const freeze = {
      MzColumnMenuAction.pinUpToHere: 'Lock from Column',
      MzColumnMenuAction.unpinLeading: 'Unlock Columns',
    };
    final lock = [
      for (final section in defaults)
        for (final item in section)
          if (freeze[item.action] case final label?)
            MzColumnMenuItem(item.action, label, enabled: item.enabled),
    ];
    return [
      if (lock.isNotEmpty) lock,
      for (final section in defaults)
        if (section.where((i) => !freeze.containsKey(i.action)).toList()
            case final rest when rest.isNotEmpty)
          rest,
    ];
  }

  // ---- Rows ---------------------------------------------------------------

  /// Group rows (MzTableGrouping.groupRowBuilder; Figma: a 56px
  /// surface-bright row): the chevron in the gutter, a tri-state checkbox
  /// over the group's rows (MzTableGroup.selected), then a muted "Status",
  /// the value and a count badge across the scroll area columns
  /// (MzTableRow.cells). Amount shows its sum with "Sums on group rows"
  /// (and always in the tablet layout).
  Widget _groupRow(BuildContext context, int index, MzTableGroup group) =>
      MzTableRow.cells(
        plan: MzSliverTable.planOf(context),
        height: 56,
        columnSpan: (column) => column.id == 'number' ? 4 : 1,
        cellText: (column) => switch (column.id) {
          'number' || 'gutter' || 'select' => null,
          _ when _groupSums || _tablet => switch (group.aggregates[column.id]) {
            final value? => column.format?.call(value) ?? '$value',
            null => '',
          },
          _ => '',
        },
        cellFormat: (column) => switch (column.id) {
          'number' || 'gutter' || 'select' => null,
          _ => const MzCellStyle(
            alignment: AlignmentDirectional.centerEnd,
            padding: EdgeInsetsDirectional.only(start: 16, end: 32),
          ),
        },
        cellBuilder: (context, column) => switch (column.id) {
          'number' when _tablet => _TabletGroupLabel(
            group: group,
            onToggle: () => _rows.toggle(group.key),
          ),
          'gutter' => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _rows.toggle(group.key),
            child: ShowcaseGroupChevron(expanded: !group.collapsed),
          ),
          'number' => ShowcaseGroupLabel(
            label: 'Status',
            value: '${group.value}',
            count: group.count,
          ),
          'select' => Center(
            child: Checkbox(
              tristate: true,
              value: group.selected,
              onChanged: (_) =>
                  _rows.onRowSelection(MzRowSelectionChange(group: group.key)),
            ),
          ),
          _ => null,
        },
      );

  /// Each group's rows in a white card inset by the chevron column (the
  /// design); a rail in the status colour down each group's start edge;
  /// the tablet layout's grey gutter.
  MzGroupDecoration? _groupDecoration(MzTableGroup group) {
    final c = ShowcaseColors.of(context);
    if (_tablet) {
      return MzGroupDecoration.gutter(
        color: c.surfaceContainerHigh,
        side: BorderSide(color: c.outlineVariant),
        followsPin: true,
      );
    }
    if (!_rail) return showcaseGroupCard(context);
    final status = LogStatus.values.where((s) => s.label == group.value);
    return MzGroupDecoration.rail(
      color: status.isEmpty ? c.outline : _tone(status.first).icon(context),
      width: 4,
      rowInset: const EdgeInsetsDirectional.only(start: 4),
      followsPin: true,
    );
  }

  void _setColumns(List<MzColumnNode> columns) => setState(() {
    _columnList = columns;
    _rows.columns = columns;
  });

  /// [_columns] again (new widths, the tablet layout), keeping the pins,
  /// visibility and order the user gave [_columnList].
  void _rebuildColumns() =>
      _setColumns(restyleColumns(_columnList, _columns(), keepWidths: false));

  /// [columns] with every leaf through [id] pinned to the leading side and
  /// the other leading ones unpinned (none, with no [id]).
  static List<MzColumnNode> _pinThrough(
    List<MzColumnNode> columns,
    Object? id,
  ) {
    final leaves = mzLeaves(columns);
    final at = leaves.indexWhere((c) => c.id == id);
    return MzColumnPinChange({
      for (final (i, c) in leaves.indexed)
        if (i <= at)
          c.id: MzColumnPin.leading
        else if (c.pin == MzColumnPin.leading)
          c.id: MzColumnPin.none,
    }).applyTo(columns);
  }

  /// Switches the tablet layout: the gutter replaces the checkbox column.
  void _setTablet(bool tablet) {
    _tablet = tablet;
    _rebuildColumns();
    _setColumns(
      MzColumnVisibilityChange(const [
        'gutter',
      ], visible: !tablet).applyTo(_columnList),
    );
  }

  /// The Material editors of [_editorTheme]: dates and amounts sit in
  /// narrower columns (8px inside), dates and choices get an icon
  /// (`MzMaterialTableSlots.decoratedEditors`).
  static InputDecoration _decorateEditor(
    BuildContext context,
    MzCellEditorKind kind,
    InputDecoration decoration,
  ) => switch (kind) {
    // Dates and amounts sit in narrower columns: 8px inside.
    MzCellEditorKind.date => decoration.copyWith(
      contentPadding: const EdgeInsetsDirectional.only(
        start: 8,
        top: 8,
        bottom: 8,
      ),
      suffixIcon: const Icon(Icons.calendar_today_outlined, size: 24),
      suffixIconConstraints: const BoxConstraints(minWidth: 36),
    ),
    MzCellEditorKind.number => decoration.copyWith(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    ),
    MzCellEditorKind.choice => decoration.copyWith(
      suffixIcon: const Icon(Icons.arrow_drop_down, size: 24),
      suffixIconConstraints: const BoxConstraints(minWidth: 40),
    ),
    _ => decoration,
  };

  /// Outlined boxes for every editor of the edited row (the design's
  /// inputs: white, outline-variant, 8px corners, 40px high, text 16px
  /// in); null keeps the dense, borderless editors.
  MzCellEditorThemeData? _editorTheme(ShowcaseColors c) => _outlined
      ? MzCellEditorThemeData(
          all: MzCellEditorStyle.outlined(
            color: c.outlineVariant,
            focusedColor: c.primary,
            fillColor: c.surfaceContainerLowest,
            radius: 8,
            padding: const EdgeInsets.symmetric(vertical: 16),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            textStyle: ShowcaseText.body.copyWith(color: c.onSurface),
          ),
        )
      : null;

  /// The footer's "N Records", shown in the pinned description column (or the
  /// first visible column if description is hidden).
  Widget _footerCell(BuildContext context, MzColumn column) {
    final target = _rows.shownColumns.any((c) => c.id == 'description')
        ? 'description'
        : _rows.shownColumns.firstOrNull?.id;
    if (column.id != target) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: _rows,
      builder: (context, _) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          '${_rows.shown.length} Records',
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.visible,
          style: ShowcaseText.label.copyWith(
            color: ShowcaseColors.of(context).onSurface,
          ),
        ),
      ),
    );
  }

  // ---- Build --------------------------------------------------------------

  // A tear-off that stays the same across builds, so a rebuild keeps the
  // row heights. Group rows size to their content (56).
  double? _rowHeight(int index) => switch (_rows.itemAt(index)) {
    final e? => e.from.length > 1 ? 128 : 72,
    null => null,
  };

  /// The log's table: [_rows]' rows in [_columnList].
  Widget _table() => MzTable(
    delegate: _rows.rows,
    columns: _columnList,
    controller: _controller,
    header: const MzTableHeader(partsBuilder: showcaseHeaderParts),
    itemExtentBuilder: _autoHeight ? null : _rowHeight,
    sorting: _rows.sorting,
    filtering: _rows.filtering(filterRow: false, inputFor: _filterKind),
    columnResizing: _sizers.resizing(
      _rebuildColumns,
      // The tablet layout's ID column keeps a width of its own.
      keyOf: (id) => _tablet && id == 'number' ? 'number-tablet' : id,
    ),
    columnHiding: MzColumnHiding(
      onChanged: (change) => _setColumns(change.applyTo(_columnList)),
    ),
    // On a phone the pinned columns that do not fit scroll with
    // the body instead of overlapping.
    pinning: MzTablePinning(
      budget: const MzPinBudget(keepOutermost: false),
      onPinChanged: (change) => _setColumns(change.applyTo(_columnList)),
    ),
    selection: _rows.rowSelection(
      // The tablet layout's gutter replaces the checkbox column.
      checkboxColumn: _tablet
          ? null
          : const MzCheckboxColumn(width: MzColumnWidth.fixed(56), index: 1),
    ),
    navigation: const MzTableNavigation.cells(),
    // The rows write each value (MzColumn.write), stage a row or a
    // batch, and keep the undo steps.
    editing: _rows.editing(
      mode: _editMode,
      rowEditors: _allEditors ? MzRowEditors.all : MzRowEditors.active,
    ),
    grouping: _rows.grouping(
      groupRowBuilder: _groupRow,
      decoration: _groupDecoration,
    ),
    columnMenu: MzColumnMenu(
      builder: _columnMenu,
      filterDialog: true,
      columnChooser: true,
    ),
    footer: MzTableFooter(cellBuilder: _footerCell),
  );

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    final base = showcaseTableTheme(
      context,
      headerHeight: 60,
      pinnedDivider: true,
    );
    return GalleryPage(
      framed: false,
      title: "IT'S LOG advanced log",
      description:
          "The \"Example Advanced Log\" from the IT'S LOG file. Rows are "
          'grouped by Status (IndexTableData.groupBy); the group rows '
          '(MzTableGrouping.groupRowBuilder, MzTableRow.cells columnSpan) '
          'carry a chevron and a tri-state checkbox (MzTableGroup.selected), '
          'and each group sits in a card or on a status rail '
          '(MzGroupDecoration). ID through Type are pinned behind a divider '
          '(layout.pinUpTo); a header menu has "Lock from Column" / '
          '"Unlock Columns" (MzColumnMenu.builder). Click a cell twice (or '
          'press Enter) to edit the row (MzEditMode.row, MzRowEditors.all), '
          'outlined by MzTableThemeData.editorTheme. "Tablet layout" moves '
          'the marker into a grey gutter. The "N Records" count is in the '
          'footer.',
      above: ShowcaseTheme(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShowcasePageBar(
              title: 'Example Advanced Log',
              actions: [
                IconButton.filledTonal(
                  tooltip: 'More',
                  onPressed: () {},
                  icon: const Icon(Icons.more_vert),
                ),
              ],
            ),
            ShowcaseSearchRow(
              hint: 'Search...',
              filters: const [
                ShowcaseFilter('Status', count: 3),
                ShowcaseFilter('Type'),
                ShowcaseFilter.date('Date Created'),
                ShowcaseFilter.date('Date Required'),
                ShowcaseFilter.search('From'),
                ShowcaseFilter('Public', kind: ShowcaseChipKind.toggle),
                ShowcaseFilter.grouping(),
                ShowcaseFilter.columns(),
              ],
              // The saved view picker and the 40px settings button.
              trailingWidth: 256 + 40,
              trailing: [
                const _SavedView(),
                IconButton(
                  tooltip: 'View settings',
                  color: c.primary,
                  onPressed: () {},
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
              onSearch: (q) => _rows.onFilterChanged(
                MzFilterChange(
                  MzColumnFilterInput(columnId: 'description', text: q.trim()),
                ),
              ),
            ),
          ],
        ),
      ),
      table: ShowcaseTheme(
        child: MzTableTheme.merge(
          data: base
              .copyWith(
                // The gutter beside the group cards is the table's surface.
                color: _tablet || _rail ? null : c.surfaceBright,
                editorTheme: _editorTheme(c),
              )
              .merge(
                MzTableThemeData(
                  rowDecoration: WidgetStateProperty.fromMap({
                    MzTableState.editing: MzRowDecoration(
                      color: c.surfaceContainerLow,
                    ),
                  }),
                ),
              ),
          child: _outlined
              ? MzMaterialTableSlots.decoratedEditors(
                  decorationBuilder: _decorateEditor,
                  child: _table(),
                )
              : _table(),
        ),
      ),
      controls: [
        ControlSection(
          title: 'Layout',
          children: [
            SwitchControl(
              label: 'Group by status',
              help: "IndexTableData.groupBy = ['status']",
              value: _grouped,
              onChanged: (v) {
                setState(() => _grouped = v);
                _rows.groupBy = v ? const ['status'] : const [];
              },
            ),
            SwitchControl(
              label: 'Status rail',
              help:
                  'MzTableGrouping.decoration: MzGroupDecoration.rail '
                  '(off: MzGroupDecoration.card, the design)',
              value: _rail,
              onChanged: _tablet ? null : (v) => setState(() => _rail = v),
            ),
            SwitchControl(
              label: 'Sums on group rows',
              help: 'MzTableGroup.aggregates in the group row builder',
              value: _groupSums,
              onChanged: (v) => setState(() => _groupSums = v),
            ),
            SwitchControl(
              label: 'Tablet layout (gutter)',
              help: 'MzGroupDecoration.gutter, the marker in the gutter',
              value: _tablet,
              onChanged: _setTablet,
            ),
            ActionsControl(
              actions: {
                'Freeze through Type': () =>
                    _setColumns(_pinThrough(_columnList, 'type')),
                'Freeze ID only': () =>
                    _setColumns(_pinThrough(_columnList, 'number')),
                'Unfreeze': () => _setColumns(_pinThrough(_columnList, null)),
              },
            ),
            SwitchControl(
              label: 'Size rows to content',
              help: 'No itemExtentBuilder (off: a height per row)',
              value: _autoHeight,
              onChanged: (v) => setState(() => _autoHeight = v),
            ),
            ActionsControl(
              actions: {
                'Collapse all': () => _rows.collapseAll(),
                'Expand all': () => _rows.collapseAll(collapsed: false),
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Editing',
          children: [
            ChoiceControl<MzEditMode>(
              label: 'Edit mode',
              help: 'MzTableEditing.mode',
              value: _editMode,
              options: const {
                MzEditMode.cell: 'Cell',
                MzEditMode.row: 'Row (design)',
                MzEditMode.batch: 'Batch',
              },
              onChanged: (v) => setState(() => _editMode = v),
            ),
            ActionsControl(
              actions: {
                'Save all': _saveAll,
                'Discard all': _discardAll,
                'Undo': _rows.undo,
              },
            ),
            SwitchControl(
              label: 'Every editor of the row',
              help: 'MzTableEditing.rowEditors: MzRowEditors.all (row mode)',
              value: _allEditors,
              onChanged: (v) => setState(() => _allEditors = v),
            ),
            SwitchControl(
              label: 'Outlined editors',
              help: 'MzTableThemeData.editorTheme: MzCellEditorStyle.outlined',
              value: _outlined,
              onChanged: (v) => setState(() => _outlined = v),
            ),
          ],
        ),
      ],
    );
  }
}

/// The tablet layout's group label: the marker centred in the gutter,
/// "Status", the value and a count; a tap toggles the group.
class _TabletGroupLabel extends StatelessWidget {
  const _TabletGroupLabel({required this.group, required this.onToggle});

  final MzTableGroup group;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onToggle,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth;
          const gutter = _ShowcaseAdvancedLogPageState._tabletGutter;
          final icon = Icon(
            group.collapsed ? Icons.chevron_right : Icons.expand_more,
            color: c.onSurfaceVariant,
          );
          if (maxWidth <= gutter + 16) {
            return SizedBox(
              width: maxWidth,
              child: Center(
                child: FittedBox(fit: BoxFit.scaleDown, child: icon),
              ),
            );
          }
          final compact = maxWidth < 260;
          final showLabel = maxWidth >= 220;
          final showBadge = group.count > 0 && maxWidth >= 110;
          final gap = compact ? 8.0 : 24.0;
          final badgeGap = compact ? 6.0 : 16.0;
          return Row(
            children: [
              SizedBox(width: gutter, child: icon),
              if (showLabel) ...[
                Flexible(
                  child: Text(
                    'Status',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.onSurfaceVariant),
                  ),
                ),
                SizedBox(width: gap),
              ],
              Flexible(
                flex: 2,
                child: Text(
                  '${group.value}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (showBadge) ...[
                SizedBox(width: badgeGap),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: (maxWidth - gutter) * 0.35,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ShowcaseBadge(group.count),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// The toolbar's saved view picker (Figma: an outlined 256 x 40 select).
class _SavedView extends StatelessWidget {
  const _SavedView();

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    return Container(
      width: 256,
      height: 40,
      padding: const EdgeInsetsDirectional.only(start: 12, end: 8),
      decoration: BoxDecoration(
        color: c.surfaceContainerLowest,
        border: Border.all(color: c.outline),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Saved View 1',
              style: ShowcaseText.body.copyWith(color: c.onSurface),
            ),
          ),
          Icon(Icons.arrow_drop_down, color: c.onSurfaceVariant),
        ],
      ),
    );
  }
}
