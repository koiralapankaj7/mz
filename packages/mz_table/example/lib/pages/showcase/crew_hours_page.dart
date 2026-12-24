import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/workflow_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The crew hours matrix (Figma: Timesheet, "Hybrid" 370:6340,
/// "Equipment" 370:6049, "Pinned Footer" 1381:4740): crew members down,
/// activities across, hours per hours type.
class CrewHoursPage extends StatefulWidget {
  const CrewHoursPage({super.key});

  @override
  State<CrewHoursPage> createState() => _ShowcaseCrewHoursPageState();
}

class _ShowcaseCrewHoursPageState extends State<CrewHoursPage> {
  final List<CrewRow> _rows = CrewRow.generate();

  /// The "Units" row pinned under the header (the delegate's first row,
  /// MzTablePinning.leadingRowCount: 1).
  final _units = CrewRow(
    id: 'units',
    name: 'Units',
    types: const [''],
    hours: [],
  );
  late final List<MzColumnNode> _tableColumns = _columns();

  /// Sub-lines stacked in one row (the design), or one child row each.
  bool _stacked = true;
  bool _showUnits = true;
  int _day = 0;

  static const _lineHeight = 24.0;

  /// The table's rows: the Units row first while it shows.
  List<CrewRow> _list = const [];

  /// The rows the table shows ([_list]), which the cells read.
  ListRows<CrewRow> _shown = ListRows(const []);

  CrewRow? _itemAt(int row) => _shown.itemAt(row);

  /// A read of a row's crew row, for a column's per-row callbacks.
  R? Function(int row) _at<R>(R? Function(CrewRow r) read) => (row) {
    final r = _itemAt(row);
    return r == null ? null : read(r);
  };

  /// [column] with its reads per crew row ([withItemReads]).
  MzColumn _column(
    MzColumn column, {
    String Function(CrewRow r)? text,
    Object? Function(CrewRow r)? value,
  }) => withItemReads<CrewRow>(_itemAt, column, text: text, value: value);

  List<CrewRow> _rowList() => [
    if (_showUnits) _units,
    if (_stacked) ..._rows else for (final r in _rows) ...r.split(),
  ];

  // ---- Columns ------------------------------------------------------------

  /// An hours value as the design writes it: "8.0", and a bare "0".
  static String _fmt(double v) => v == 0 ? '0' : v.toStringAsFixed(1);

  /// One value per line ("8.0\n2.0\n0"), painted as multi-line text.
  static String _lines(List<double> values) => values.map(_fmt).join('\n');

  /// The same lines as rich text: each zero line grey (outline-variant),
  /// the others in the column's style (painted, one span per line).
  TextSpan _richLines(List<double> values) {
    final grey = TextStyle(color: ShowcaseColors.of(context).outlineVariant);
    return TextSpan(
      children: [
        for (final (i, v) in values.indexed)
          TextSpan(
            text: '${i == 0 ? '' : '\n'}${_fmt(v)}',
            style: v == 0 ? grey : null,
          ),
      ],
    );
  }

  /// The Hours Type lines (Figma): the type in muted body small, then its
  /// hours in medium weight, an em space apart, end-aligned.
  TextSpan _typeLines(CrewRow r) {
    final c = ShowcaseColors.of(context);
    return TextSpan(
      children: [
        for (final (i, type) in r.types.indexed) ...[
          TextSpan(
            text: '${i == 0 ? '' : '\n'}$type',
            style: ShowcaseText.bodySmall.copyWith(color: c.onSurfaceVariant),
          ),
          const TextSpan(text: '\u2003'),
          TextSpan(
            text: _fmt(r.totalOfLine(i)),
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
        ],
      ],
    );
  }

  static String _typeText(CrewRow r) => [
    for (final (i, type) in r.types.indexed)
      '$type\u2003${_fmt(r.totalOfLine(i))}',
  ].join('\n');

  /// A painted column whose lines line up with the other stacked columns
  /// ([_lineHeight] per line).
  MzColumn _lineColumn({
    required String id,
    required String title,
    required double width,
    required String Function(CrewRow r) text,
    Object? Function(CrewRow r)? value,
    TextSpan? Function(CrewRow r)? richText,
    MzCellStyle? Function(CrewRow r)? cellFormat,
    WidgetBuilder? header,
    bool end = true,
  }) => _column(
    text: text,
    value: value,
    MzColumn(
      id: id,
      title: title,
      width: MzColumnWidth.fixed(width),
      headerBuilder: header,
      richText: richText == null ? null : _at(richText),
      maxLines: 3,
      // Figma: 14px values on 24px lines.
      cellStyle: MzCellStyle.from(
        textStyle: ShowcaseText.bodyMedium.copyWith(height: _lineHeight / 14),
        alignment: end
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
      ),
      cellFormat: cellFormat == null ? null : _at(cellFormat),
    ),
  );

  /// Activity headers (Figma): the name (title/medium) over the code and
  /// the category (body small, muted), end-aligned.
  Widget Function(BuildContext) _activityHeader(CrewActivity a) => (context) {
    final muted = ShowcaseText.bodySmall.copyWith(
      color: ShowcaseColors.of(context).onSurfaceVariant,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(
          a.code.replaceAll('•', '◦'),
          style: muted,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          a.category,
          style: muted,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  };

  /// The name cell: a 24px primary settings button 16px in and the name
  /// at 56px; equipment and the Units row have only the name.
  Widget _name(BuildContext context, CrewRow r) {
    final c = ShowcaseColors.of(context);
    if (r.name.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: r == _units || r.equipment
                ? null
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: IconButton(
                      tooltip: 'Crew member settings',
                      padding: EdgeInsets.zero,
                      // No 48px touch-target padding around the small icon.
                      style: const ButtonStyle(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      constraints: const BoxConstraints.tightFor(
                        width: 24,
                        height: 24,
                      ),
                      color: c.primary,
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: () {},
                    ),
                  ),
          ),
          Flexible(
            child: Text(
              r.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: r == _units
                  ? ShowcaseText.title.copyWith(color: c.onSurface)
                  : null,
            ),
          ),
          if (r.inactive)
            Flexible(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: Text(
                  '(Inactive)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.onSurfaceVariant),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<MzColumnNode> _columns() => [
    _column(
      value: (r) => r.name,
      MzColumn(
        id: 'name',
        title: 'Crew Members',
        width: const MzColumnWidth.fixed(238),
        pin: MzColumnPin.leading,
        // Over the names, 56px in.
        headerBuilder: showcaseHeader(
          'Crew Members',
          padding: const EdgeInsetsDirectional.only(start: 40, end: 8),
        ),
        // The name sits on the first line of a stacked row.
        cellBuilder: itemCell(
          _itemAt,
          (context, r) => Align(
            alignment: r == _units
                ? AlignmentDirectional.centerStart
                : AlignmentDirectional.topStart,
            child: _name(context, r),
          ),
        ),
      ),
    ),
    _column(
      text: (r) => r.inOut,
      MzColumn(
        id: 'inOut',
        title: 'In & Out',
        // Wider than the design's 100px: the demo shows clock times.
        width: const MzColumnWidth.fixed(160),
        // On the first line, like the name (medium weight).
        cellStyle: MzCellStyle.from(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          alignment: AlignmentDirectional.topStart,
          textStyle: ShowcaseText.bodyMedium.copyWith(
            fontWeight: FontWeight.w500,
            height: _lineHeight / 14,
          ),
        ),
      ),
    ),
    // The row's total on its first line (Figma: before Hours Type).
    _column(
      value: (r) => r.total,
      text: (r) => r == _units ? '' : _fmt(r.total),
      MzColumn(
        id: 'total',
        title: 'Total',
        // 10px wider than the design: Roboto Medium sums up to "293.0".
        width: const MzColumnWidth.fixed(76),
        headerBuilder: showcaseHeader(
          'Total',
          end: true,
          padding: EdgeInsets.zero,
        ),
        cellStyle: MzCellStyle.from(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          alignment: AlignmentDirectional.topEnd,
          textStyle: ShowcaseText.bodyMedium.copyWith(
            fontWeight: FontWeight.w500,
            height: _lineHeight / 14,
          ),
        ),
      ),
    ),
    _lineColumn(
      id: 'type',
      title: 'Hours Type',
      // Room for "Overtime  10.0" on one line.
      width: 140,
      text: (r) => r == _units ? '' : _typeText(r),
      richText: (r) => r == _units ? null : _typeLines(r),
      header: showcaseHeader('Hours Type', end: true, padding: EdgeInsets.zero),
    ),
    for (final (i, a) in CrewRow.activities.indexed)
      _lineColumn(
        id: 'a$i',
        title: a.name,
        width: 144,
        header: _activityHeader(a),
        value: (r) =>
            r == _units ? a.units : r.hours[i].fold<double>(0, (s, v) => s + v),
        text: (r) => r == _units ? a.units : _lines(r.hours[i]),
        // Zero lines grey, line by line (MzColumn.richText).
        richText: (r) => r == _units ? null : _richLines(r.hours[i]),
        cellFormat: (r) => r != _units
            ? null
            : a.units == '0'
            ? MzCellStyle.from(
                textStyle: TextStyle(
                  color: ShowcaseColors.of(context).outlineVariant,
                ),
              )
            : MzCellStyle.from(
                textStyle: const TextStyle(fontWeight: FontWeight.w500),
              ),
      ),
  ];

  // ---- Build --------------------------------------------------------------

  /// Crew hours (not equipment) per column, for the Total footer.
  double _sum(Object id) {
    var sum = 0.0;
    for (final r in _rows.where((r) => !r.equipment)) {
      if (id == 'total') {
        sum += r.total;
      } else if (id case final String s when s.startsWith('a')) {
        sum += r.hours[int.parse(s.substring(1))].fold(0, (a, b) => a + b);
      }
    }
    return sum;
  }

  Widget _footerCell(BuildContext context, MzColumn column) {
    final id = column.id;
    final total = id == 'total' || (id is String && id.startsWith('a'));
    final text = id == 'name'
        ? 'Total'
        : total
        ? _sum(id).toStringAsFixed(1)
        : '';
    // Figma: "Total" at the names' 56px, the sums in medium weight.
    return Padding(
      padding: EdgeInsetsDirectional.only(start: id == 'name' ? 40 : 0),
      child: Align(
        alignment: total
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: Text(
          text,
          style: id == 'name'
              ? null
              : ShowcaseText.bodyMedium.copyWith(fontWeight: FontWeight.w500),
        ),
      ),
    );
  }

  /// The page bar (Figma 370:6340, tablet): the crew and the week, then
  /// a row of day tabs, in primary-container.
  Widget _pageBar(BuildContext context) {
    final c = ShowcaseColors.of(context);
    final start = DateTime(2023, 7, 7);
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return ColoredBox(
      color: c.primaryContainer,
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 720;
              final dateRange = Text(
                'Jul 7, 2023 - Jul 13, 2023',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (narrow ? ShowcaseText.title : ShowcaseText.titleLarge)
                    .copyWith(color: c.onSurface),
              );
              final weekButtons = [
                IconButton(
                  tooltip: 'Pick a week',
                  onPressed: () {},
                  icon: const Icon(Icons.calendar_month_outlined),
                ),
                IconButton(
                  tooltip: 'More',
                  onPressed: () {},
                  icon: const Icon(Icons.more_vert),
                ),
              ];
              if (narrow) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Skyline Towers ◦ Delta Crew (Evening)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ShowcaseText.titleLarge.copyWith(
                          color: c.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(child: dateRange),
                          ...weekButtons,
                        ],
                      ),
                    ],
                  ),
                );
              }
              return ShowcasePageBar(
                title: 'Skyline Towers ◦ Delta Crew (Evening)',
                actions: [dateRange, ...weekButtons],
              );
            },
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Previous day',
                  color: c.primary,
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(() => _day = (_day + 6) % 7),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final scale = MediaQuery.textScalerOf(context).scale(1);
                      final minTab = 96 * scale;
                      final scroll = constraints.maxWidth < 7 * minTab;
                      Widget tab(int d) => InkWell(
                        onTap: () => setState(() => _day = d),
                        child: Container(
                          constraints: BoxConstraints(
                            minHeight: 48,
                            minWidth: scroll ? minTab : 0,
                          ),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: _day == d
                                    ? c.primary
                                    : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                          child: Text(
                            '${weekdays[d]} Jul '
                            '${start.add(Duration(days: d)).day}',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: ShowcaseText.label.copyWith(
                              color: _day == d
                                  ? c.onSurface
                                  : c.onSurfaceVariant,
                              fontWeight: _day == d
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      );
                      if (scroll) {
                        return SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [for (var d = 0; d < 7; d++) tab(d)],
                          ),
                        );
                      }
                      return Row(
                        children: [
                          for (var d = 0; d < 7; d++) Expanded(child: tab(d)),
                        ],
                      );
                    },
                  ),
                ),
                IconButton(
                  tooltip: 'Next day',
                  color: c.primary,
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => setState(() => _day = (_day + 1) % 7),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Crew / Equipment tabs and the add buttons (Figma: tonal, 40px); on a
  /// narrow screen the buttons go under the tabs, which narrow to fit.
  Widget _toolbar(BuildContext context) {
    final c = ShowcaseColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tabWidth = math.min<double>(180, constraints.maxWidth / 2);
          return Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, label) in ['Crew', 'Equipment'].indexed)
                    Container(
                      width: tabWidth,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: i == 0 ? c.primary : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                      child: Text(
                        label,
                        style: ShowcaseText.label.copyWith(
                          color: i == 0 ? c.primary : c.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
              const Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  ShowcaseButton(
                    label: 'Activity',
                    icon: Icons.add,
                    tonal: true,
                  ),
                  ShowcaseButton(
                    label: 'Crew Member',
                    icon: Icons.add,
                    tonal: true,
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  // 8px above and below 24px lines; the Units row is 56. A method, so the
  // function stays the same across builds and a rebuild keeps the row
  // heights.
  // Tear-offs that stay the same across builds.
  /// The rows of a new [_rowList], or the same rows while it holds the
  /// same crew rows.
  ListRows<CrewRow> _shownRows() {
    final list = _rowList();
    final shown = _shown.items;
    if (list.length == shown.length &&
        Iterable<int>.generate(list.length)
            .every((i) => identical(list[i], shown[i]))) {
      return _shown;
    }
    return ListRows(_list = list, keyOf: (r) => r.id);
  }

  double _rowHeight(int index) {
    final r = _list[index];
    return r == _units ? 56 : (16 + _lineHeight * r.types.length);
  }

  /// Equipment and the Units row on surface-bright.
  MzRowStyle? _rowSpan(int index) {
    final r = _list[index];
    return r.equipment || r == _units
        ? MzRowStyle(
            decoration: WidgetStatePropertyAll(
              MzRowDecoration(color: ShowcaseColors.of(context).surfaceBright),
            ),
          )
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // Three-line activity headers (title + 2x bodySmall):
    // mzTableThemeWithTextScale adds one line of title growth, so add the
    // two bodySmall lines' growth.
    final headerHeight =
        84.0 + math.max(0.0, 2 * (scaler.scale(12) - 12) * (16 / 12));
    return GalleryPage(
      framed: false,
      title: 'Crew hours',
      description:
          'The crew hours matrix from the Timesheet file. Crew Members '
          'stay pinned behind a divider while activity columns scroll; '
          'activity headers have three lines (name, code, category; '
          'MzColumn.headerBuilder). A Units row is pinned under the header '
          '(MzTablePinning.leadingRowCount). Each crew member is one taller '
          'row with a '
          'line per hours type (Normal / Overtime / Other): Hours Type, '
          'Total and the activity cells are painted multi-line text (one '
          'value per line, MzColumn.maxLines: 3, no widgets), each zero line '
          'grey on its own (MzColumn.richText: one TextSpan per line, still '
          'painted); MzTable.rowExtentBuilder sizes each row by its line '
          'count. Equipment (Use / Idle) follows its operator as a grey, '
          'indented row (MzTableStyle.row). Switch "Sub-lines" to '
          'show one child row per hours type instead, with the name only on '
          'the first. The Total footer sums crew hours per activity.',
      above: ShowcaseTheme(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [_pageBar(context), _toolbar(context)],
        ),
      ),
      table: ShowcaseTheme(
        child: MzTableTheme.merge(
          data: showcaseTableTheme(
            context,
            headerHeight: headerHeight,
            pinnedDivider: true,
          ),
          child: MzTable(
            delegate: _shown = _shownRows(),
            columns: _tableColumns,
            pinning: MzTablePinning(leadingRowCount: _showUnits ? 1 : 0),
            itemExtentBuilder: _rowHeight,
            style: MzTableStyle(row: _rowSpan),
            footer: MzTableFooter(cellBuilder: _footerCell),
          ),
        ),
      ),
      controls: [
        ControlSection(
          title: 'Layout',
          children: [
            ChoiceControl<bool>(
              label: 'Sub-lines',
              value: _stacked,
              options: const {
                true: 'Stacked in one row (design)',
                false: 'One child row each',
              },
              onChanged: (v) => setState(() => _stacked = v),
            ),
            SwitchControl(
              label: 'Units row',
              help: 'MzTablePinning.leadingRowCount: 1',
              value: _showUnits,
              onChanged: (v) => setState(() => _showUnits = v),
            ),
          ],
        ),
      ],
    );
  }
}
