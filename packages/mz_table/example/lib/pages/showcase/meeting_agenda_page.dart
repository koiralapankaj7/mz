import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/workflow_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The meeting agenda (Figma: Meetings, Agenda view 59:4743 with its
/// "Sort Topic", "Sort Item", "Search" and "Filter Closed" variants):
/// agenda items under topics, both reordered by dragging.
class MeetingAgendaPage extends StatefulWidget {
  const MeetingAgendaPage({super.key});

  @override
  State<MeetingAgendaPage> createState() => _ShowcaseMeetingAgendaPageState();
}

class _ShowcaseMeetingAgendaPageState extends State<MeetingAgendaPage> {
  final _random = math.Random(41);

  /// The topics, in the order they show.
  final List<AgendaTopic> _topics = [];

  /// The items, grouped by topic in [_topics]' order (empty topics shown).
  late final IndexTableData<AgendaItem> _data = () {
    final (:topics, :items) = AgendaItem.generate();
    _topics.addAll(topics);
    return IndexTableData<AgendaItem>(
      keyOf: (item) => '${item.id}',
      columns: _columns(),
      items: items,
      groupBy: const ['topic'],
    )..setGroupOrder('topic', [for (final t in topics) t.id]);
  }();

  /// "2.03" per item id, from the topic's place and the item's place in
  /// it; renumbered whenever the rows change.
  final Map<int, String> _numbers = {};
  bool _hideClosed = false;

  /// The table's expand marker before topic names (the design has none;
  /// the controls collapse topics).
  bool _markers = false;
  String _query = '';
  int _nextTopic = 100;

  @override
  void initState() {
    super.initState();
    _renumber();
    _data.addListener(_renumber);
  }

  @override
  void dispose() {
    _data
      ..removeListener(_renumber)
      ..dispose();
    super.dispose();
  }

  AgendaTopic _topic(Object? id) => _topics.firstWhere((t) => t.id == id);

  /// Shows [_topics]' order again (a topic came, went or moved).
  void _topicsChanged() =>
      _data.setGroupOrder('topic', [for (final t in _topics) t.id]);

  /// Numbers each item by its topic's place and its place in the topic;
  /// the rows whose number changed build again.
  void _renumber() {
    final order = _data.groupOrderOf('topic') ?? const [];
    final counts = <Object?, int>{};
    final changed = <AgendaItem>[];
    for (final item in _data.items) {
      final at = counts[item.topic] = (counts[item.topic] ?? 0) + 1;
      final number = item.numberIn(order.indexOf(item.topic), at - 1);
      if (_numbers[item.id] != number) {
        _numbers[item.id] = number;
        changed.add(item);
      }
    }
    if (changed.isNotEmpty) _data.revised(changed);
  }

  /// Search and "Hide Closed" filter the items inside their topics; a
  /// topic shows while its name or one of its items matches.
  void _filter() {
    _data.where = (item) =>
        !(_hideClosed && item.status == AgendaStatus.closed) &&
        item.title.toLowerCase().contains(_query);
    _data.keepEmptyGroup = _query.isEmpty
        ? null
        : (Object? id) => _topic(id).name.toLowerCase().contains(_query);
  }

  void _removeItem(AgendaItem item) => _data.remove(_data.keyOf(item));

  // ---- Columns ------------------------------------------------------------

  static ShowcaseTone _tone(AgendaStatus s) => switch (s) {
    AgendaStatus.open => ShowcaseTone.green,
    AgendaStatus.closed => ShowcaseTone.grey,
    AgendaStatus.onHold => ShowcaseTone.yellow,
  };

  /// The grip (Figma: a primary drag handle, centred).
  static Widget _handle(BuildContext context) => MzRowDragHandle(
    child: Tooltip(
      message: 'Move',
      child: Center(
        child: Icon(
          Icons.drag_handle,
          color: ShowcaseColors.of(context).primary,
        ),
      ),
    ),
  );

  /// A remove button (Figma: a 24px primary minus-circle).
  static Widget _remove(String tooltip, VoidCallback onPressed) => Builder(
    builder: (context) => Center(
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        // No 48px touch-target padding around the small icon.
        style: const ButtonStyle(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
        color: ShowcaseColors.of(context).primary,
        icon: const Icon(Icons.do_not_disturb_on_outlined),
        onPressed: onPressed,
      ),
    ),
  );

  /// Width of the leading gutter that holds the topic rows' grips.
  static const _gutter = 48.0;

  // Widths are the design's (Figma 59:4743, 1784px wide): the topic grip
  // gutter, the item grip, then content plus 16px each side.
  /// [column] with its reads per item ([withItemReads]).
  MzColumn _column(
    MzColumn column, {
    String Function(AgendaItem i)? text,
    Object? Function(AgendaItem i)? value,
    AgendaItem Function(AgendaItem i, Object? value)? write,
  }) => withItemReads<AgendaItem>(
    // Late: the data's own columns are made as it is.
    (row) => _data.itemAt(row),
    column,
    text: text,
    value: value,
    write: write,
  );

  /// The item of a widget cell's row.
  MzColumnCellBuilder _cell(
    Widget Function(BuildContext context, AgendaItem item) build,
  ) => itemCell((row) => _data.itemAt(row), build);

  List<MzColumnNode> _columns() => [
    MzColumn(
      id: 'gutter',
      title: 'Topic',
      width: const MzColumnWidth.fixed(_gutter),
      pin: MzColumnPin.leading,
      cellStyle: MzCellStyle.from(padding: EdgeInsets.zero),
      headerBuilder: (_) => const SizedBox.shrink(),
      cellBuilder: (_, _) => const SizedBox.shrink(),
      actions: const {
        MzColumnAction.pin,
        MzColumnAction.hide,
        MzColumnAction.select,
        MzColumnAction.menu,
      },
    ),
    MzColumn(
      id: 'drag',
      title: 'Move',
      width: const MzColumnWidth.fixed(72),
      cellStyle: MzCellStyle.from(padding: EdgeInsets.zero),
      headerBuilder: (_) => const SizedBox.shrink(),
      cellBuilder: (context, _) => _handle(context),
      actions: const {
        MzColumnAction.pin,
        MzColumnAction.hide,
        MzColumnAction.select,
        MzColumnAction.menu,
      },
    ),
    _column(
      const MzColumn(id: 'id', title: 'ID', width: MzColumnWidth.fixed(151)),
      text: (item) => _numbers[item.id] ?? '',
    ),
    _column(
      const MzColumn(
        id: 'item',
        title: 'Item',
        width: MzColumnWidth.fixed(327),
      ),
      text: (item) => item.title,
    ),
    MzColumn(
      id: 'status',
      title: 'Status',
      width: const MzColumnWidth.fixed(212),
      cellBuilder: _cell(
        (context, item) =>
            ShowcaseStatus(label: item.status.label, tone: _tone(item.status)),
      ),
    ),
    _column(
      MzColumn(
        id: 'minutes',
        title: 'Minutes',
        width: const MzColumnWidth.fixed(110),
        headerBuilder: showcaseHeader(
          'Minutes',
          center: true,
          padding: EdgeInsets.zero,
        ),
        cellBuilder: _cell(
          (context, item) => ShowcaseCheckMark(value: item.minutes),
        ),
      ),
      value: (item) => item.minutes ? 1 : 0,
    ),
    _column(
      const MzColumn(
        id: 'due',
        title: 'Due Date',
        width: MzColumnWidth.fixed(191),
      ),
      text: (item) => switch (item.due) {
        final due? => showcaseDate(due),
        null => '',
      },
    ),
    MzColumn(
      id: 'responsibility',
      title: 'Responsibility',
      width: const MzColumnWidth.fixed(307),
      // The person over their company (body small).
      cellBuilder: _cell(
        (context, item) =>
            ShowcasePerson(item.responsible, subtitle: item.company),
      ),
    ),
    for (final (id, title, count) in [
      ('actions', 'Action Items', (AgendaItem i) => i.actionItems),
      ('linked', 'Linked Records', (AgendaItem i) => i.linkedRecords),
    ])
      MzColumn(
        id: id,
        title: title,
        width: MzColumnWidth.fixed(id == 'actions' ? 146 : 141),
        headerBuilder: showcaseHeader(
          title,
          center: true,
          padding: EdgeInsets.zero,
        ),
        // 24px count badges, centred under the label.
        cellBuilder: _cell(
          (context, item) =>
              Center(child: ShowcaseBadge(count(item), size: 24)),
        ),
      ),
    MzColumn(
      id: 'remove',
      title: 'Remove',
      width: const MzColumnWidth.fixed(79),
      pin: MzColumnPin.trailing,
      headerBuilder: (_) => const SizedBox.shrink(),
      cellBuilder: _cell(
        (context, item) => _remove('Remove item', () => _removeItem(item)),
      ),
      actions: const {
        MzColumnAction.pin,
        MzColumnAction.hide,
        MzColumnAction.select,
        MzColumnAction.menu,
      },
    ),
    // The grouped column: hidden, its write moves an item to a topic.
    _column(
      const MzColumn(id: 'topic', title: 'Topic', hidden: true),
      value: (item) => item.topic,
      write: (item, topic) => item..topic = topic! as int,
    ),
  ];

  // ---- Rows ---------------------------------------------------------------

  /// Topic rows (MzTableGrouping.groupRowBuilder): a grip (a topic drags
  /// with all its items), the numbered topic name, an "Add New Item"
  /// button and a remove button, in the table's columns
  /// (MzTableRow.cells). An empty topic's custom row is its drop zone
  /// ([ExtraRows.underGroup]).
  Widget _groupRow(BuildContext context, int index, MzTableGroup group) {
    final topic = _topic(group.value);
    return MzTableRow.cells(
      plan: MzSliverTable.planOf(context),
      height: 72,
      // The topic name spans the item grip through the responsibility
      // column (7 columns); "Add New Item" ends the scrolling columns.
      columnSpan: (column) => switch (column.id) {
        'drag' => 7,
        'actions' => 2,
        _ => 1,
      },
      cellText: (column) => switch (column.id) {
        'gutter' || 'remove' || 'drag' || 'actions' => null,
        _ => '',
      },
      cellBuilder: (context, column) => switch (column.id) {
        'gutter' => _handle(context),
        'remove' => _remove('Remove topic', () {
          _topics.remove(topic);
          for (final item in [..._data.items]) {
            if (item.topic == topic.id) _removeItem(item);
          }
          _topicsChanged();
        }),
        'drag' => _topicLabel(group, topic),
        'actions' => Align(
          alignment: AlignmentDirectional.centerEnd,
          child: ShowcaseButton(
            label: 'Add New Item',
            icon: Icons.add,
            tonal: true,
            onPressed: () =>
                _data.add(AgendaItem.random(_random, topic: topic.id)),
          ),
        ),
        _ => null,
      },
    );
  }

  /// A topic row's name (title/medium), 15px into the item grip's column
  /// (Figma). An expand marker shows only with "Expand markers on
  /// topics"; a tap on the name collapses or expands the topic.
  Widget _topicLabel(MzTableGroup group, AgendaTopic topic) => Builder(
    builder: (context) {
      final name = Text(
        topic.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ShowcaseText.title.copyWith(
          color: ShowcaseColors.of(context).onSurface,
        ),
      );
      return Container(
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsetsDirectional.only(start: 15),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _data.toggle(group.key),
          child: _markers
              ? Row(
                  spacing: 4,
                  children: [
                    Icon(
                      group.collapsed ? Icons.chevron_right : Icons.expand_more,
                      size: 20,
                    ),
                    Flexible(child: name),
                  ],
                )
              : name,
        ),
      );
    },
  );

  Widget _feedback(BuildContext context, MzRowDragDetails drag) =>
      ShowcaseDragChip(
        label: switch (drag.group?.value) {
          final int id => 'Move topic "${_topic(id).name}"',
          _ when drag.indexes.length == 1 => 'Move 1 item here',
          _ => 'Move ${drag.indexes.length} items here',
        },
      );

  // ---- Build --------------------------------------------------------------

  // A tear-off that stays the same across builds, so a rebuild keeps
  // the row heights.
  double? _rowExtent(int index) =>
      _delegate.rowKindAt(index) == MzTableRowKind.custom ? 72 : null;

  /// The data's rows with a drop zone under each empty topic row.
  late MzTableDelegate _delegate;

  MzTableDelegate _rows() => _data.rowsWith(
    ExtraRows<AgendaItem>(
      underGroup: (group) => [
        if (group.count == 0 && !group.collapsed) ('empty', group.key),
      ],
      builder: (_, _) => const ShowcaseDropZone(
        label: 'Drag and drop agenda items here',
        indent: _gutter - 8,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final c = ShowcaseColors.of(context);
    _delegate = _rows();
    return GalleryPage(
      framed: false,
      title: 'Meeting agenda',
      description:
          'The Agenda view of the Meetings file: agenda items grouped '
          "under topics (an IndexTableData grouped by topic in the page's "
          'order, '
          'empty topics shown). MzTableGrouping.groupRowBuilder redraws '
          'each topic row '
          'with MzTableRow.cells: a grip in a 48px gutter column, the name '
          'spanning the item columns (columnSpan), an "Add New Item" button '
          'and a remove button; MzTableGrouping.decoration puts its items in '
          'an inset card. Drag a topic by its grip to move it with all its '
          'items (MzRowReordering.canDrag), or an item to reorder it within '
          'its topic or move it to another; MzRowReordering.onReorder ends '
          'with an MzRowMove and the data applies it '
          '(IndexTableData.onRowReorder), '
          'and IDs renumber. The '
          'empty Procurement topic shows a custom row as its drop zone '
          '(MzTableRowKind.custom, ExtraRows.underGroup). Search and "Hide '
          'Closed" filter the items inside their topics, and dragging still '
          'works on the filtered rows.',
      above: ShowcaseTheme(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShowcasePageBar(
              title: 'OAC-001 ◦ Weekly OAC - Clear Spa',
              leading: IconButton(
                tooltip: 'Back',
                onPressed: () {},
                icon: const Icon(Icons.arrow_back),
              ),
              actions: [
                const ShowcaseButton(
                  label: 'Save',
                  icon: Icons.save_outlined,
                  filled: true,
                ),
                const ShowcaseButton(
                  label: 'Publish',
                  icon: Icons.check,
                  filled: true,
                ),
                IconButton(
                  tooltip: 'More',
                  onPressed: () {},
                  icon: const Icon(Icons.more_vert),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 8,
                top: 24,
                bottom: 16,
              ),
              child: Text(
                'Agenda',
                style: ShowcaseText.titleLarge.copyWith(color: c.primary),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              // One line (search and chip at the start, buttons at the end)
              // when it fits; wrapped on narrow screens.
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final search = SizedBox(
                    width: math.min(518, constraints.maxWidth),
                    child: ShowcaseSearchBar(
                      hint: 'Search',
                      onChanged: (q) {
                        _query = q.trim().toLowerCase();
                        _filter();
                      },
                    ),
                  );
                  final chip = ShowcaseChip(
                    ShowcaseFilter(
                      'Hide Closed',
                      kind: ShowcaseChipKind.toggle,
                      selected: _hideClosed,
                    ),
                    onPressed: () {
                      setState(() => _hideClosed = !_hideClosed);
                      _filter();
                    },
                  );
                  final buttons = [
                    const _TertiaryButton(label: 'Import Minutes'),
                    ShowcaseButton(
                      label: 'Add New Topic',
                      icon: Icons.add,
                      tonal: true,
                      onPressed: () {
                        _topics.add(
                          AgendaTopic(id: _nextTopic++, name: 'New Topic'),
                        );
                        _topicsChanged();
                      },
                    ),
                  ];
                  final scale = MediaQuery.textScalerOf(context).scale(1);
                  if (constraints.maxWidth < 1100 * scale) {
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [search, chip, ...buttons],
                    );
                  }
                  return Row(
                    spacing: 8,
                    children: [search, chip, const Spacer(), ...buttons],
                  );
                },
              ),
            ),
          ],
        ),
      ),
      table: ShowcaseTheme(
        // Header 76, topic rows 72 on surface-bright, items in white cards.
        child: MzTableTheme.merge(
          data: showcaseTableTheme(
            context,
            groupHeight: 72,
          ).copyWith(color: c.surfaceBright),
          child: MzTable(
            delegate: _delegate,
            columns: _data.columns,
            itemExtentBuilder: _rowExtent,
            grouping: _data.grouping(
              groupRowBuilder: _groupRow,
              decoration: (_) => showcaseGroupCard(context),
            ),
            rowReordering: MzRowReordering(
              pickup: MzRowPickup.handle,
              showHandleColumn: false,
              onReorder: _data.onRowReorder,
              canDrag: (_, kind) => kind.isRow || kind.isGroup,
              feedbackBuilder: _feedback,
              groupDropIndicator: ShowcaseDashedDropIndicator(color: c.primary),
            ),
            emptyBuilder: (_) =>
                const Center(child: Text('No agenda items found')),
          ),
        ),
      ),
      controls: [
        ControlSection(
          title: 'Agenda',
          children: [
            SwitchControl(
              label: 'Expand markers on topics',
              help: 'In the group row builder (the design has none)',
              value: _markers,
              onChanged: (v) => setState(() => _markers = v),
            ),
            ActionsControl(
              actions: {
                'Move last topic first': _topics.length > 1
                    ? () {
                        if (_topics.length <= 1) return;
                        _topics.insert(0, _topics.removeLast());
                        _topicsChanged();
                      }
                    : null,
                'Collapse all': _data.collapseAll,
                'Expand all': () => _data.collapseAll(collapsed: false),
              },
            ),
            const HintControl(
              'MzRowReordering(pickup: MzRowPickup.handle, onReorder: …, '
              'canDrag: items and topics): only the grip picks a row '
              'up, so the buttons stay clickable.',
            ),
          ],
        ),
      ],
    );
  }
}

/// The design's tertiary tonal button ("Import Minutes": an AI action).
class _TertiaryButton extends StatelessWidget {
  const _TertiaryButton({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    return FilledButton.icon(
      onPressed: () {},
      style: FilledButton.styleFrom(
        backgroundColor: c.tertiaryContainer,
        foregroundColor: c.tertiary,
        minimumSize: const Size(0, 40),
        textStyle: ShowcaseText.label,
        iconSize: 18,
        padding: const EdgeInsetsDirectional.only(start: 16, end: 24),
      ),
      icon: const Icon(Icons.auto_awesome_outlined),
      label: Text(label),
    );
  }
}
