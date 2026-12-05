import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/workflow_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The "Requisitions: Finalize PO" (Figma: Requisitions 349:4305,
/// 352:2913, 362:3671, drop target 383:4666, failed move 368:7084):
/// requisition lines grouped under purchase orders, dragged between them.
class RequisitionsPage extends StatefulWidget {
  const RequisitionsPage({super.key});

  @override
  State<RequisitionsPage> createState() => _ShowcaseRequisitionsPageState();
}

class _ShowcaseRequisitionsPageState extends State<RequisitionsPage> {
  /// The purchase orders, in the order they show.
  final List<PurchaseOrder> _orders = [];

  /// The lines, grouped by PO in [_orders]' order (empty POs shown).
  late final IndexTableData<ReqLine> _data = () {
    final (:orders, :lines) = ReqLine.generate();
    _orders.addAll(orders);
    return IndexTableData<ReqLine>(
      keyOf: (l) => '${l.id}',
      columns: _columns(),
      items: lines,
      groupBy: const ['po'],
    )..setGroupOrder('po', [for (final po in orders) po.id]);
  }();

  /// Lines whose last move failed (red rows, banner).
  final Set<int> _failed = {};
  bool _failToLast = false;

  /// The table's tri-state checkbox on PO rows (the design has none).
  bool _poCheckbox = false;

  /// PO totals on the PO rows (the design shows none).
  bool _poTotals = false;

  /// Width of the leading gutter that holds the PO rows' chevrons.
  static const _gutter = 48.0;

  @override
  void dispose() {
    _data.dispose();
    super.dispose();
  }

  PurchaseOrder _po(Object? id) => _orders.firstWhere((po) => po.id == id);

  /// Shows [_orders]' order again (a PO went).
  void _ordersChanged() =>
      _data.setGroupOrder('po', [for (final po in _orders) po.id]);

  // ---- Moving lines -------------------------------------------------------

  /// A drop (`MzRowReordering.onReorder`): the data moves the dragged lines
  /// (every selected line when a selected one is picked up) into the PO
  /// they are dropped in (`IndexTableData.onRowReorder`, through the PO
  /// column's write). With "Moves to the last PO fail" such a move is
  /// refused after the drop, as a server would: the lines stay and turn
  /// red.
  void _onReorder(MzRowReorderEvent event) {
    if (event case MzRowReorderEnd(cancelled: false, :final move?)) {
      final items = [for (final key in move.keys) ?_data.itemOf(key)];
      if (_failToLast &&
          move.changesGroup &&
          move.toGroup?.value == _orders.last.id) {
        _failed.addAll(items.map((l) => l.id));
        // The rows' looks changed: they build again.
        _data.revised(items);
        return;
      }
      _failed.removeAll(items.map((l) => l.id));
    }
    _data.onRowReorder(event);
  }

  void _dismissFailure() {
    final failed = [for (final id in _failed) ?_data.itemOf('$id')];
    _failed.clear();
    _data.revised(failed);
  }

  /// The lines of the PO [id], in order.
  List<ReqLine> _linesOf(int id) => [
    for (final line in _data.items)
      if (line.order == id) line,
  ];

  // ---- Columns ------------------------------------------------------------

  /// [column] with its reads per line ([withItemReads]).
  MzColumn _column(
    MzColumn column, {
    String Function(ReqLine l)? text,
    Object? Function(ReqLine l)? value,
    ReqLine Function(ReqLine l, Object? value)? write,
  }) => withItemReads<ReqLine>(
    // Late: the data's own columns are made as it is.
    (row) => _data.itemAt(row),
    column,
    text: text,
    value: value,
    write: write,
  );

  /// The line of a widget cell's row.
  MzColumnCellBuilder _cell(
    Widget Function(BuildContext context, ReqLine line) build,
  ) => itemCell((row) => _data.itemAt(row), build);

  MzColumn _text(
    String id,
    String title,
    double width,
    String Function(ReqLine l) text, {
    bool end = false,
  }) => _column(
    MzColumn(
      id: id,
      title: title,
      width: MzColumnWidth.fixed(width),
      headerBuilder: end ? showcaseHeader(title, end: true) : null,
      cellStyle: MzCellStyle(
        alignment: end
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
      ),
    ),
    text: text,
  );

  // Widths are the design's (Figma 352:2913, 1792px wide): the 48px
  // chevron gutter, the grip and checkbox columns, then each column's
  // content plus 16px each side.
  List<MzColumnNode> _columns() => [
    MzColumn(
      id: 'gutter',
      title: 'Expand',
      width: const MzColumnWidth.fixed(_gutter),
      pin: MzColumnPin.leading,
      cellStyle: MzCellStyle.from(padding: EdgeInsets.zero),
      headerBuilder: (context) => ShowcaseExpandAll(
        listenable: _data,
        anyCollapsed: () => _data.collapsed.isNotEmpty,
        setAllCollapsed: _data.collapseAll,
      ),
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
      width: const MzColumnWidth.fixed(64),
      pin: MzColumnPin.leading,
      // The grip sits 24px into the card.
      cellStyle: showcaseCellStyle(start: 24, end: 0),
      headerBuilder: (_) => const SizedBox.shrink(),
      cellBuilder: (context, _) => MzRowDragHandle(
        child: Tooltip(
          message: 'Move',
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Icon(
              Icons.drag_handle,
              color: ShowcaseColors.of(context).primary,
            ),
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
    _text('class', 'Class', 192, (l) => l.itemClass),
    _text('itemCode', 'Item Code', 152, (l) => l.itemCode),
    _column(
      const MzColumn(
        id: 'name',
        title: 'Item name',
        width: MzColumnWidth.fixed(292),
        maxLines: 2,
      ),
      text: (l) => l.name,
    ),
    _text('type', 'Type', 192, (l) => l.type),
    _text('location', 'Location', 192, (l) => l.location),
    _text('wm', 'WM', 112, (l) => l.wm),
    _text(
      'quantity',
      'Quantity',
      93,
      (l) => showcaseMoney(l.quantity, decimals: 0),
      end: true,
    ),
    _text(
      'price',
      'Price (USD)',
      152,
      (l) => showcaseMoney(l.price),
      end: true,
    ),
    _column(
      MzColumn(
        id: 'amount',
        title: 'Amount (USD)',
        width: const MzColumnWidth.fixed(152),
        headerBuilder: showcaseHeader('Amount (USD)', end: true),
        numeric: true,
        // The PO total on the group row (the source's aggregates).
        aggregate: MzAggregate.sum,
        format: (v) => v is num ? showcaseMoney(v) : '',
      ),
      value: (l) => l.amount,
      text: (l) => showcaseMoney(l.amount),
    ),
    MzColumn(
      id: 'remove',
      title: 'Remove',
      width: const MzColumnWidth.fixed(86),
      pin: MzColumnPin.trailing,
      // A 24px icon 24px before the end.
      cellStyle: showcaseCellStyle(start: 0, end: 24),
      headerBuilder: (_) => const SizedBox.shrink(),
      cellBuilder: _cell(
        (context, line) => IconButton(
          tooltip: 'Remove line',
          padding: EdgeInsets.zero,
          // No 48px touch-target padding around the small icon.
          style: const ButtonStyle(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          constraints: const BoxConstraints.tightFor(width: 24, height: 24),
          alignment: AlignmentDirectional.centerEnd,
          color: ShowcaseColors.of(context).primary,
          icon: const Icon(Icons.do_not_disturb_on_outlined),
          onPressed: () => _data.remove(_data.keyOf(line)),
        ),
      ),
      actions: const {
        MzColumnAction.pin,
        MzColumnAction.hide,
        MzColumnAction.select,
        MzColumnAction.menu,
      },
    ),
    // The grouped column: hidden, its write moves a line to a PO.
    _column(
      const MzColumn(id: 'po', title: 'PO', hidden: true),
      value: (l) => l.order,
      write: (l, po) => l..order = po! as int,
    ),
  ];

  // ---- Rows ---------------------------------------------------------------

  /// PO headers (MzTableGrouping.groupRowBuilder) are plain non-scrolling
  /// viewport-width containers (not MzTableRow.cells): a chevron in the
  /// gutter, optional tri-state group checkbox (MzTableGroup.selected), the
  /// PO number, vendor and link buttons, and an optional PO total
  /// (MzTableGroup.aggregates) pinned to the trailing edge. An empty PO's
  /// custom row is the drop zone ([ExtraRows.underGroup]).
  Widget _groupRow(BuildContext context, int index, MzTableGroup group) {
    final c = ShowcaseColors.of(context);
    final po = _po(group.value);
    final total = (group.aggregates['amount'] as num?) ?? 0;
    final totalText = _poTotals && group.count > 0
        ? showcaseMoney(total)
        : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final compact = constraints.maxWidth < 520 * scale.clamp(1.0, 2.0);
        return Container(
          constraints: const BoxConstraints(minHeight: 72),
          color: c.surfaceBright,
          padding: EdgeInsetsDirectional.only(
            end: compact ? 12 : 24,
            top: compact ? 8 : 0,
            bottom: compact ? 8 : 0,
          ),
          child: Row(
            children: [
              SizedBox(
                width: _gutter,
                height: compact ? 48 : 72,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _data.toggle(group.key),
                  child: ShowcaseGroupChevron(expanded: !group.collapsed),
                ),
              ),
              if (_poCheckbox)
                SizedBox(
                  width: compact ? 44 : 64,
                  child: Center(
                    child: Checkbox(
                      tristate: true,
                      value: group.selected,
                      onChanged: (_) => _data.onRowSelection(
                        MzRowSelectionChange(group: group.key),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: _PoHeader(
                  po: po,
                  empty: group.count == 0,
                  compact: compact,
                  indent: _poCheckbox ? 0 : (compact ? 4 : 9),
                  total: totalText,
                  onLink: () => setState(() {}),
                  onRemove: _orders.length < 2 ? null : _removePo,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Removing a PO sends its lines to the first other PO.
  void _removePo(PurchaseOrder po) {
    _orders.remove(po);
    final to = _orders.first.id;
    for (final line in _linesOf(po.id)) {
      _data.changed(line..order = to);
    }
    _ordersChanged();
  }

  // ---- Build --------------------------------------------------------------

  // Tear-offs that stay the same across builds, so a rebuild keeps the
  // row heights and looks.
  double? _rowExtent(int index) =>
      _delegate.rowKindAt(index) == MzTableRowKind.custom ? 72 : null;

  /// The data's rows with a drop zone under each empty PO row.
  late MzTableDelegate _delegate;

  MzTableDelegate _rows() => _data.rowsWith(
    ExtraRows<ReqLine>(
      underGroup: (group) => [
        if (group.count == 0 && !group.collapsed) ('empty', group.key),
      ],
      builder: (_, _) => const ShowcaseDropZone(
        label: 'Drag and drop requisition detail lines here',
        indent: _gutter - 7,
      ),
    ),
  );

  /// Lines whose move failed show as highlighted (red).
  MzRowStyle? _rowSpan(int index) => switch (_data.itemAt(index)) {
    final line? when _failed.contains(line.id) => const MzRowStyle(
      highlighted: true,
    ),
    _ => null,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _data.selected;
    final selectedCount = selected.all
        ? math.max(0, _data.shownCount - selected.keys.length)
        : selected.keys.length;
    _delegate = _rows();
    return GalleryPage(
      framed: false,
      title: 'Requisitions finalize PO',
      description:
          'The Finalize PO step of the Requisitions file: requisition '
          'lines grouped under their purchase orders (an IndexTableData '
          'grouped '
          "by PO in the page's order, empty POs shown). "
          'MzTableGrouping.groupRowBuilder renders each PO header as a plain '
          'non-scrolling Container: a chevron, the PO number, the vendor and '
          '"Link Blanket" / "Remove" link buttons, and on request a tri-state '
          'group checkbox (MzTableGroup.selected) and the PO total '
          '(MzTableGroup.aggregates). MzTableGrouping.decoration puts the '
          'lines of each PO in an inset card (MzGroupDecoration.card). Drag '
          'a line by its handle (MzRowDragHandle) to another PO: '
          'MzRowReordering.onReorder ends with an MzRowMove and the data '
          'moves the lines (IndexTableData.onRowReorder). Tick several '
          'lines '
          'and drag one to move them all, with a "Move N Lines Here" chip '
          '(feedbackBuilder) and a '
          'dashed outline on the target PO (groupDropIndicator). An empty PO '
          'shows a custom row as its drop zone (MzTableRowKind.custom). '
          'Turn on "Moves to the last PO fail" for the failed-move state: '
          'red rows (MzTableStyle.row: MzRowStyle(highlighted: true)) and a '
          'banner.',
      above: ShowcaseTheme(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (selectedCount == 0)
              const ShowcasePageBar(
                title: 'Finalize PO',
                actions: [
                  ShowcaseButton(
                    label: 'Create PO',
                    icon: Icons.shopping_cart_outlined,
                    filled: true,
                  ),
                ],
              )
            else
              ShowcaseSelectionBar(
                count: selectedCount,
                onClear: () => _data.selected = MzSelectedRows.none,
                icons: const {
                  'Move': Icons.open_with,
                  'Create PO Slot': Icons.add_shopping_cart,
                  'Create PO': Icons.shopping_cart_outlined,
                },
                actions: {
                  'Move': () {},
                  'Create PO Slot': () {},
                  'Create PO': () {},
                },
              ),
            if (_failed.isNotEmpty)
              MaterialBanner(
                backgroundColor: scheme.errorContainer,
                content: Text(
                  'Move to ${_orders.last.number} failed. Red-highlighted '
                  'items could not be moved.',
                ),
                actions: [
                  TextButton(
                    onPressed: _dismissFailure,
                    child: const Text('Dismiss'),
                  ),
                ],
              ),
            const SizedBox(height: 24),
          ],
        ),
      ),
      table: ShowcaseTheme(
        child: MzTableTheme.merge(
          data: showcaseTableTheme(context, groupHeight: 72)
              .copyWith(
                // The gutter beside the PO cards is the table's surface.
                color: ShowcaseColors.of(context).surfaceBright,
              )
              .merge(
                MzTableThemeData(
                  rowDecoration: WidgetStateProperty.fromMap({
                    MzTableState.highlighted: MzRowDecoration(
                      color: scheme.errorContainer,
                    ),
                  }),
                ),
              ),
          child: MzTable(
            delegate: _delegate,
            columns: _data.columns,
            selection: _data.rowSelection(
              // The checkbox column scrolls with the data (not pinned like
              // the grip) so a PO row's label can span from it into the data
              // columns (spans stop at pins).
              checkboxColumn: const MzCheckboxColumn(
                width: MzColumnWidth.fixed(64),
                pin: MzColumnPin.none,
                index: 2,
              ),
            ),
            itemExtentBuilder: _rowExtent,
            style: MzTableStyle(row: _rowSpan),
            grouping: _data.grouping(
              groupRowBuilder: _groupRow,
              decoration: (_) => showcaseGroupCard(context),
            ),
            rowReordering: MzRowReordering(
              pickup: MzRowPickup.handle,
              showHandleColumn: false,
              onReorder: _onReorder,
              feedbackBuilder: (context, drag) => ShowcaseDragChip(
                label: drag.indexes.length == 1
                    ? 'Move 1 Line Here'
                    : 'Move ${drag.indexes.length} Lines Here',
              ),
              groupDropIndicator: ShowcaseDashedDropIndicator(
                color: scheme.primary,
              ),
            ),
          ),
        ),
      ),
      controls: [
        ControlSection(
          title: 'Moving lines',
          children: [
            SwitchControl(
              label: 'Checkbox on PO rows',
              help: 'MzTableGroup.selected: a tri-state group checkbox',
              value: _poCheckbox,
              onChanged: (v) => setState(() => _poCheckbox = v),
            ),
            SwitchControl(
              label: 'PO totals',
              help: 'MzTableGroup.aggregates on the PO rows',
              value: _poTotals,
              onChanged: (v) => setState(() => _poTotals = v),
            ),
            SwitchControl(
              label: 'Moves to the last PO fail',
              help: 'MzRowStyle.highlighted + MzTableState.highlighted',
              value: _failToLast,
              onChanged: (v) => setState(() => _failToLast = v),
            ),
            ActionsControl(
              actions: {
                'Select first PO': () {
                  final poKeys = {
                    for (final line in _linesOf(_orders.first.id))
                      _data.keyOf(line),
                  };
                  final current = _data.selected;
                  _data.selected = current.all
                      ? MzSelectedRows.allExcept(
                          current.keys.difference(poKeys),
                        )
                      : MzSelectedRows({...current.keys, ...poKeys});
                },
                'Clear selection': () => _data.selected = MzSelectedRows.none,
              },
            ),
            const HintControl(
              'MzRowReordering(pickup: handle, onReorder: …, '
              'feedbackBuilder: …, groupDropIndicator: …). Drop on a PO row '
              'to add lines at its end (dropOntoGroups).',
            ),
          ],
        ),
      ],
    );
  }
}

/// A PO group row's label cell (Figma): the PO number, the vendor and a
/// "Link Blanket" link; an empty PO shows "Remove" instead.
class _PoHeader extends StatelessWidget {
  const _PoHeader({
    required this.po,
    required this.empty,
    required this.onLink,
    this.compact = false,
    this.indent = 9,
    this.total,
    this.onRemove,
  });

  final PurchaseOrder po;

  /// Whether the PO holds no lines.
  final bool empty;
  final bool compact;
  final VoidCallback onLink;
  final double indent;
  final String? total;
  final ValueChanged<PurchaseOrder>? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    final link = ShowcaseText.labelMedium.copyWith(color: c.primary);
    Widget actionButton(String label, VoidCallback? onPressed) => TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: c.primary,
        textStyle: link,
        padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 12),
        minimumSize: Size(0, compact ? 36 : 40),
        tapTargetSize: compact
            ? MaterialTapTargetSize.shrinkWrap
            : MaterialTapTargetSize.padded,
      ),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    final action = !empty
        ? actionButton(
            po.blanketLinked ? 'Unlink Blanket' : 'Link Blanket',
            () {
              po.blanketLinked = !po.blanketLinked;
              onLink();
            },
          )
        : actionButton('Remove', onRemove == null ? null : () => onRemove!(po));
    if (compact) {
      return Padding(
        padding: EdgeInsetsDirectional.only(start: indent),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    po.number,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ShowcaseText.body.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
                if (!empty) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 2,
                    child: Text(
                      po.vendor,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ShowcaseText.title.copyWith(color: c.onSurface),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                action,
                if (total != null)
                  Text(
                    total!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ShowcaseText.title.copyWith(color: c.onSurface),
                  ),
              ],
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(start: indent),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    po.number,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ShowcaseText.body.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 20),
                if (!empty) ...[
                  Flexible(
                    flex: 2,
                    child: Text(
                      po.vendor,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ShowcaseText.title.copyWith(color: c.onSurface),
                    ),
                  ),
                  const SizedBox(width: 20),
                ],
                Flexible(child: action),
              ],
            ),
          ),
          if (total != null) ...[
            const SizedBox(width: 12),
            Text(
              total!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ShowcaseText.title.copyWith(color: c.onSurface),
            ),
          ],
        ],
      ),
    );
  }
}
