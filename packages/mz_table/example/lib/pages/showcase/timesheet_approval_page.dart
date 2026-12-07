import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/workflow_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The Timesheet Approval (Figma: Timesheet Approval, "Hours" 3:3470,
/// list 175:1249 and batch selection 180:694): two weeks of hours per
/// employee with per-day totals, row actions and batch approval.
class TimesheetApprovalPage extends StatefulWidget {
  const TimesheetApprovalPage({super.key});

  @override
  State<TimesheetApprovalPage> createState() =>
      _ShowcaseTimesheetApprovalPageState();
}

/// What a row action does to a timesheet.
enum _Action {
  // Icons per the design (Figma 180:694): upload, thumbs up, thumbs down.
  submit('Submit', 'submitted', Icons.upload, SheetStatus.submitted),
  approve('Approve', 'approved', Icons.thumb_up_outlined, SheetStatus.approved),
  reject('Reject', 'rejected', Icons.thumb_down_outlined, SheetStatus.pending);

  const _Action(this.label, this.done, this.icon, this.result);
  final String label;
  final String done;
  final IconData icon;
  final SheetStatus result;

  bool allows(TimesheetRow t) => switch (this) {
    submit => t.canSubmit,
    approve => t.canApprove,
    reject => t.canReject,
  };
}

class _ShowcaseTimesheetApprovalPageState extends State<TimesheetApprovalPage> {
  /// The page's data layer (sort, totals), in plain Dart.
  TimesheetRow? _itemAt(int row) => _rows.itemAt(row);

  late final IndexTableData<TimesheetRow> _rows = IndexTableData<TimesheetRow>(
    items: TimesheetRow.generate(24),
    keyOf: (t) => '${t.id}',
    columns: _columnList,
  )..addListener(_changed);
  late List<MzColumnNode> _columnList = _columns();

  /// The ticked timesheets; the actions read them.
  MzSelectedRows _selection = MzSelectedRows.none;

  final _controller = MzTableController();
  bool _actionColumn = true;

  @override
  void dispose() {
    _rows.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  // ---- Actions ------------------------------------------------------------

  void _run(_Action action, Iterable<TimesheetRow> sheets) {
    final changed = [
      for (final t in sheets)
        if (action.allows(t)) (t, t.status),
    ];
    if (changed.isEmpty) return;
    for (final (t, _) in changed) {
      t.status = action.result;
    }
    // Values changed in place: their rows repaint.
    _rows.revised(changed.map((c) => c.$1));
    setState(() => _selection = MzSelectedRows.none);
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '${changed.length} timesheet${changed.length == 1 ? '' : 's'} '
            '${action.done}',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              for (final (t, before) in changed) {
                t.status = before;
              }
              _rows.revised(changed.map((c) => c.$1));
            },
          ),
        ),
      );
  }

  List<TimesheetRow> get _selected => [
    for (final t in _rows.items)
      if (_selection.contains('${t.id}')) t,
  ];

  // ---- Columns ------------------------------------------------------------

  static ShowcaseTone _tone(SheetStatus s) => switch (s) {
    SheetStatus.pending => ShowcaseTone.yellow,
    SheetStatus.submitted => ShowcaseTone.blue,
    SheetStatus.approved => ShowcaseTone.green,
    SheetStatus.nonSelf => ShowcaseTone.grey,
  };

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  /// "Mon" over "Aug 17" (Figma 3:3470: two lines of title/medium),
  /// right-aligned like the numbers under it.
  Widget Function(BuildContext) _dayHeader(DateTime day) =>
      (context) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        // Large text scales shrink to fit the header's height.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerEnd,
          child: Text(
            '${_weekdays[day.weekday - 1]}\n'
            '${showcaseDate(day).substring(0, 6)}',
            textAlign: TextAlign.end,
          ),
        ),
      );

  /// Hours, right-aligned, zero in grey.
  MzColumn _hours(
    String id,
    String title,
    double Function(TimesheetRow t) value, {
    WidgetBuilder? header,
    double width = 90,
    MzColumnPin pin = MzColumnPin.none,
    bool bold = false,
  }) => withItemReads<TimesheetRow>(
    _itemAt,
    MzColumn(
      id: id,
      title: title,
      width: MzColumnWidth.fixed(width),
      pin: pin,
      headerBuilder: header,
      cellStyle: MzCellStyle.from(
        alignment: AlignmentDirectional.centerEnd,
        textStyle: bold ? ShowcaseText.title : null,
      ),
      // Zero hours fade to outline-variant (Figma 180:694).
      cellFormat: byItem(
        _itemAt,
        (t) => value(t) == 0
            ? MzCellStyle.from(
                textStyle: TextStyle(
                  color: ShowcaseColors.of(context).outlineVariant,
                ),
              )
            : null,
      ),
      aggregate: MzAggregate.sum,
      format: (v) => v is num ? v.toStringAsFixed(2) : '',
    ),
    value: value,
    text: (t) => value(t).toStringAsFixed(2),
  );

  List<MzColumnNode> _columns() => [
    MzColumn(
      id: 'menu',
      title: 'Actions menu',
      width: const MzColumnWidth.fixed(48),
      pin: MzColumnPin.leading,
      headerBuilder: (_) => const SizedBox.shrink(),
      cellStyle: MzCellStyle.from(padding: EdgeInsets.zero),
      cellBuilder: itemCell(
        _itemAt,
        (context, t) => PopupMenuButton<_Action?>(
          tooltip: 'Actions',
          icon: Icon(
            Icons.more_vert,
            color: ShowcaseColors.of(context).primary,
          ),
          onSelected: (a) {
            if (a != null) _run(a, [t]);
          },
          itemBuilder: (_) => [
            const PopupMenuItem(child: Text('Edit')),
            for (final a in _Action.values)
              PopupMenuItem(
                value: a,
                enabled: a.allows(t),
                child: Text(a.label),
              ),
          ],
        ),
      ),
      actions: const {
        MzColumnAction.pin,
        MzColumnAction.hide,
        MzColumnAction.select,
        MzColumnAction.menu,
      },
    ),
    withItemReads<TimesheetRow>(
      _itemAt,
      MzColumn(
        id: 'name',
        title: 'Employee',
        width: const MzColumnWidth.fixed(200),
        pin: MzColumnPin.leading,
        cellBuilder: itemCell(_itemAt, (context, t) => ShowcasePerson(t.name)),
      ),
      value: (t) => t.name,
    ),
    _hours(
      'total',
      'Total',
      (t) => t.total,
      width: 84,
      pin: MzColumnPin.leading,
      bold: true,
    ),
    withItemReads<TimesheetRow>(
      _itemAt,
      MzColumn(
        id: 'status',
        title: 'Status',
        width: const MzColumnWidth.fixed(152),
        cellBuilder: itemCell(
          _itemAt,
          (context, t) =>
              ShowcaseStatus(label: t.status.label, tone: _tone(t.status)),
        ),
      ),
      value: (t) => t.status.index,
    ),
    for (var d = 0; d < TimesheetRow.days; d++)
      () {
        final day = TimesheetRow.start.add(Duration(days: d));
        return _hours(
          'd$d',
          '${_weekdays[day.weekday - 1]} ${showcaseDate(day).substring(0, 6)}',
          (t) => t.hours[d],
          header: _dayHeader(day),
        );
      }(),
    // One trailing column per action (Figma 180:694): the label over a
    // 24px primary icon, lighter when the row does not allow it.
    if (_actionColumn)
      for (final a in _Action.values)
        MzColumn(
          id: 'act-${a.name}',
          title: a.label,
          width: const MzColumnWidth.fixed(88),
          pin: MzColumnPin.trailing,
          headerBuilder: showcaseHeader(
            a.label,
            center: true,
            padding: EdgeInsets.zero,
          ),
          cellBuilder: itemCell(
            _itemAt,
            (context, t) => Center(
              child: IconButton(
                tooltip: a.label,
                padding: EdgeInsets.zero,
                // No 48px touch-target padding around the small icon.
                style: const ButtonStyle(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                iconSize: 24,
                color: ShowcaseColors.of(context).primary,
                disabledColor: ShowcaseColors.of(context).primary
                    .withValues(alpha: 0.38),
                icon: Icon(a.icon),
                onPressed: a.allows(t) ? () => _run(a, [t]) : null,
              ),
            ),
          ),
          actions: const {
            MzColumnAction.pin,
            MzColumnAction.hide,
            MzColumnAction.select,
            MzColumnAction.menu,
          },
        ),
  ];

  // ---- Build --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    return GalleryPage(
      framed: false,
      title: 'Timesheet approval',
      description:
          'The Timesheet Approval hours sheet: the selection, row menu, '
          'employee and Total columns are pinned left behind a divider '
          '(MzColumnPin.leading) while 14 day '
          'columns with two-line headers (MzColumn.headerBuilder) scroll. '
          'Zero hours are grey (MzColumn.cellFormat). The Total footer sums '
          'every day (MzColumn.aggregate, summed by the plain-Dart rows, '
          'TableData.totals, in MzTableFooter). Each row has a kebab menu and trailing Submit / '
          "Approve / Reject columns of icons, lighter when the row's status "
          'does not allow them; right-click a row for the same actions '
          '(MzTable.contextMenuBuilder, MzTableMaterialContextMenu). Tick '
          'rows for the "N Selected" bar with batch actions and an Undo '
          'snackbar.',
      above: ShowcaseTheme(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Builder(
            builder: (context) {
              final selected = _selected;
              if (selected.isEmpty) {
                // Figma 3:3470: a back arrow and the bulk actions.
                return ShowcasePageBar(
                  title: 'Timesheet Approval',
                  leading: IconButton(
                    tooltip: 'Back',
                    color: c.primary,
                    onPressed: () {},
                    icon: const Icon(Icons.arrow_back),
                  ),
                  actions: [
                    ShowcaseButton(
                      label: 'Submit Pending',
                      icon: Icons.cloud_upload_outlined,
                      filled: true,
                      onPressed: () => _run(_Action.submit, _rows.items),
                    ),
                    ShowcaseButton(
                      label: 'Reject Submitted',
                      icon: Icons.thumb_down_outlined,
                      filled: true,
                      onPressed: () => _run(_Action.reject, _rows.items),
                    ),
                    ShowcaseButton(
                      label: 'Approve Submitted',
                      icon: Icons.thumb_up_outlined,
                      filled: true,
                      onPressed: () => _run(_Action.approve, _rows.items),
                    ),
                  ],
                );
              }
              return ShowcaseSelectionBar(
                count: selected.length,
                onClear: () => setState(() => _selection = MzSelectedRows.none),
                icons: const {
                  'Submit': Icons.check,
                  'Approve': Icons.thumb_up_outlined,
                  'Reject': Icons.thumb_down_outlined,
                },
                actions: {
                  for (final a in _Action.values)
                    a.label: selected.any(a.allows)
                        ? () => _run(a, selected)
                        : null,
                },
              );
            },
          ),
        ),
      ),
      table: ShowcaseTheme(
        // Two-line day headers (84px), 72px rows, the 60px Total footer.
        child: MzTableTheme.merge(
          data: showcaseTableTheme(
            context,
            headerHeight: 84,
            pinnedDivider: true,
          ),
          child: MzTable(
            delegate: _rows.rows,
            columns: _columnList,
            controller: _controller,
            // On a phone the pinned columns that do not fit scroll with
            // the body instead of overlapping.
            pinning: const MzTablePinning(
              budget: MzPinBudget(
                minBody: MzPinExtent.pixels(160),
                keepOutermost: false,
              ),
            ),
            sorting: _rows.sorting,
            selection: MzTableSelection.rows(
              selected: _selection,
              onChanged: (change) =>
                  setState(() => _selection = change.applyTo(_selection)),
              checkboxColumn: const MzCheckboxColumn(
                width: MzColumnWidth.fixed(56),
              ),
            ),
            navigation: const MzTableNavigation.rows(),
            clipboard: const MzTableClipboard(),
            footer: MzTableFooter.totals(
              totals: _rows.totals,
              label: 'Total',
              labelColumn: 'name',
            ),
            contextMenuBuilder: (context, details) =>
                MzTableMaterialContextMenu(
                  details: details,
                  buttonItems: [
                    for (final a in _Action.values)
                      ContextMenuButtonItem(
                        label: a.label,
                        onPressed: a.allows(_itemAt(details.index)!)
                            ? () {
                                details.hide();
                                _run(a, [_itemAt(details.index)!]);
                              }
                            : null,
                      ),
                  ],
                ),
          ),
        ),
      ),
      controls: [
        ControlSection(
          title: 'Actions',
          children: [
            SwitchControl(
              label: 'Trailing action icons',
              help: 'A trailing-pinned widget column',
              value: _actionColumn,
              onChanged: (v) => setState(() {
                _actionColumn = v;
                _columnList = _columns();
                _rows.columns = _columnList;
              }),
            ),
            ActionsControl(
              actions: {
                'Select submitted': () => setState(
                  () => _selection = MzSelectedRows({
                    ..._selection.keys,
                    for (final t in _rows.items)
                      if (t.status == SheetStatus.submitted) _rows.keyOf(t),
                  }),
                ),
              },
            ),
          ],
        ),
      ],
    );
  }
}
