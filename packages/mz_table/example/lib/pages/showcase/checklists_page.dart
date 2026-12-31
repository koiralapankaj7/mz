import 'package:flutter/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/showcase_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_tags.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The checklists table with a Tags column (Figma: Responsive Design,
/// Tags).
class ChecklistsPage extends StatefulWidget {
  const ChecklistsPage({super.key});

  @override
  State<ChecklistsPage> createState() => _ShowcaseChecklistsPageState();
}

class _ShowcaseChecklistsPageState extends State<ChecklistsPage> {
  final _sizers = ShowcaseSizers();
  final List<ChecklistItem> _items = ChecklistItem.generate(60);

  /// The table's rows: one per item, which the cells read.
  late final _rows = ListRows<ChecklistItem>(_items, keyOf: (c) => c.id);

  /// [column] with its reads per item ([withItemReads]).
  MzColumn _column(
    MzColumn column, {
    String Function(ChecklistItem c)? text,
    Object? Function(ChecklistItem c)? value,
  }) => withItemReads<ChecklistItem>(
    _rows.itemAt,
    column,
    text: text,
    value: value,
  );

  /// A widget cell of the row's item.
  MzColumnCellBuilder _cell(
    Widget Function(BuildContext context, ChecklistItem c) build,
  ) => itemCell(_rows.itemAt, build);
  int _maxRows = 2;
  double _maxLabel = 24;

  /// The table's columns, rebuilt (new objects) when a tag option changes.
  late List<MzColumnNode> _tableColumns = _columns();

  @override
  void dispose() {
    super.dispose();
  }

  // The design's rows (Figma 735:12338) are top-aligned: 16px above
  // 40px-high content, so one-line (24px) text sits 24px down.
  double get _rowHeight => _maxRows * 32 + (_maxRows - 1) * 8 + 32;

  /// Puts a 24px line 24px below the top of a [_rowHeight] row.
  AlignmentDirectional get _textAlignment =>
      AlignmentDirectional(-1, 24 / (_rowHeight - 24) * 2 - 1);

  MzColumn _text(
    String id,
    String title,
    double width,
    String Function(ChecklistItem c) text, {
    double start = 16,
  }) => _column(
    MzColumn(
      id: id,
      title: title,
      width: _sizers.width(id, width),
      cellStyle: start == 16
          ? MzCellStyle(alignment: _textAlignment)
          : showcaseCellStyle(start: start, alignment: _textAlignment),
      headerBuilder: start == 16 ? null : showcaseHeader(title),
    ),
    text: text,
    value: text,
  );

  /// A widget cell 16px down from the top.
  static Widget _top(Widget child) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Align(
      alignment: AlignmentDirectional.topStart,
      child: SizedBox(height: 40, child: child),
    ),
  );

  // Widths are the design's: content plus 16px each side; Status and
  // Partner have 16px more before their content.
  List<MzColumnNode> _columns() => [
    _text('id', 'ID', 92, (c) => (c.id + 1).toString().padLeft(6, '0')),
    _text('template', 'Checklist Template', 232, (c) => c.template),
    _column(
      value: (c) => c.onTime,
      MzColumn(
        id: 'status',
        title: 'Status',
        width: _sizers.width('status', 200),
        cellStyle: showcaseCellStyle(start: 32),
        headerBuilder: showcaseHeader('Status'),
        cellBuilder: _cell(
          (context, c) => _top(
            Row(
              spacing: 16,
              children: [
                Flexible(
                  child: SizedBox(
                    width: 124,
                    child: ShowcaseStatus(
                      label: c.onTime ? 'On Time' : 'Pending',
                      tone: c.onTime ? ShowcaseTone.blue : ShowcaseTone.yellow,
                    ),
                  ),
                ),
                Icon(
                  Icons.lock_outline,
                  size: 20,
                  color: ShowcaseColors.of(context).onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    _column(
      value: (c) => c.createdBy,
      MzColumn(
        id: 'createdBy',
        title: 'Created By',
        width: _sizers.width('createdBy', 272),
        cellBuilder: _cell((_, c) => _top(ShowcasePerson(c.createdBy))),
      ),
    ),
    _text('partner', 'Partner', 288, (c) => c.partner, start: 32),
    _text('created', 'Date Created', 136, (c) => showcaseDate(c.created)),
    _text('submitted', 'Date Submitted', 152, (c) => showcaseDate(c.submitted)),
    _column(
      value: (c) => c.tags.join(', '),
      MzColumn(
        id: 'tags',
        title: 'Tags',
        width: _sizers.width('tags', 595, min: 160),
        cellBuilder: _cell(
          (_, c) => Padding(
            padding: const EdgeInsets.only(top: 16),
            child: ShowcaseTags(
              tags: c.tags,
              maxRows: _maxRows,
              maxLabel: _maxLabel.round(),
            ),
          ),
        ),
      ),
    ),
  ];

  void _rebuild() => setState(() => _tableColumns = _columns());

  @override
  Widget build(BuildContext context) => GalleryPage(
    framed: false,
    title: 'Checklists & tags',
    description:
        'The Tags rules from the Responsive Design file: tags wrap as '
        'whole chips (text never wraps inside a chip) on at most two rows; '
        'tags that do not fit become one "+N More" chip whose tooltip lists '
        'the rest; labels over 24 characters end in "…" with the whole '
        'label in a tooltip. Drag the Tags header edge to resize the column '
        'and watch the chips reflow. The chip cell is a widget cell '
        '(MzColumn.cellBuilder); the other columns are painted text.',
    above: const ShowcaseTheme(child: ShowcasePageBar(title: 'Checklists')),
    table: ShowcaseTheme(
      child: MzTableTheme.merge(
        data: showcaseTableTheme(
          context,
          // Rows of 32px chips 8px apart, 16px above and below.
          rowHeight: _rowHeight,
          headerHeight: 60,
        ),
        child: MzTable(
          delegate: _rows,
          columns: _tableColumns,
          itemExtent: _rowHeight,
          columnResizing: _sizers.resizing(_rebuild),
          navigation: const MzTableNavigation.rows(),
        ),
      ),
    ),
    controls: [
      ControlSection(
        title: 'Tags',
        children: [
          ChoiceControl<int>(
            label: 'Rows of tags',
            value: _maxRows,
            options: const {1: '1', 2: '2 (design)', 3: '3'},
            onChanged: (v) {
              setState(() => _maxRows = v);
              _rebuild();
            },
          ),
          SliderControl(
            label: 'Max label length',
            value: _maxLabel,
            min: 8,
            max: 40,
            divisions: 32,
            format: (v) => '${v.round()} characters',
            onChanged: (v) {
              setState(() => _maxLabel = v);
              _rebuild();
            },
          ),
        ],
      ),
    ],
  );
}
