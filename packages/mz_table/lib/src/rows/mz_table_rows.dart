import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/filtering/mz_filter_row.dart';
import 'package:mz_table/src/grouping/mz_group_rows.dart';
import 'package:mz_table/src/header/mz_table_header_row.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_details.dart';
import 'package:mz_table/src/rows/mz_row_gesture_builder.dart';
import 'package:mz_table/src/rows/mz_table_app_row.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/rows/mz_table_tree.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_table_scroll_context.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// The one rule for the rows stamp: whether a table whose delegate goes from
/// [old] to [next] reads its whole list again (a new rows generation: the
/// places of the rows it follows by key, their kinds and heights).
///
/// It never decides what the rows on screen show: every build reads them again
/// (contract A5).
///
/// The same object never moves it; another type or a new row count does,
/// as `SliverMultiBoxAdaptorElement` forgets its children's extents for a
/// new `childCount`. Without a [MzTableDelegate.dataVersion] every new
/// delegate may hold other rows, so it moves too, as
/// `SliverChildBuilderDelegate.shouldRebuild` is true: the table is
/// correct without a version. A version only spares that pass while it
/// holds (the app's promise that the count, order, kinds and heights did
/// not change). The stamp's other input is the same delegate telling it:
/// a [Listenable] delegate that notifies moves it too.
@internal
bool mzTableRowsChanged(MzTableDelegate old, MzTableDelegate next) {
  if (identical(old, next)) return false;
  if (next.runtimeType != old.runtimeType) return true;
  if (next.rowCount != old.rowCount) return true;
  final version = next.dataVersion;
  return version == null || version != old.dataVersion;
}

/// Checks that [rows] have keys when a feature of the table follows its rows'
/// data ([feature] names the table that has it: "An editable table", "A table
/// with row selection", ...; null for none): editing, row selection, row
/// details and tree expansion, and row drag follow a row by its key.
///
/// The one check of them all, run in an assert as the rows or the feature come
/// (`MzSliverTable`'s State). A row without a key is reported
/// ([FlutterError.reportError], saying why) and the table builds on, as a
/// `RenderFlex` reports its overflow and paints on. Checked on the first data
/// row; always true.
@internal
bool mzDebugCheckRowKeys(MzTableDelegate rows, String? feature) {
  if (feature == null) return true;
  var row = 0;
  while (row < rows.rowCount && !rows.rowKindAt(row).isRow) {
    row++;
  }
  if (row == rows.rowCount || rows.rowKey(row) != null) return true;
  FlutterError.reportError(
    FlutterErrorDetails(
      exception: FlutterError.fromParts([
        ErrorSummary('$feature needs a key on every row.'),
        ErrorDescription(
          'Row $row of the table has no row key (MzTableDelegate.rowKey is '
          'null).',
        ),
        ErrorDescription(
          'Editing (with its staged values and validation results), row '
          'selection, row details, tree expansion and row drag follow their '
          'row by its key, as ReorderableListView follows its children by '
          'their keys. Without keys, two equal rows (blank new rows, '
          'records, value types) cannot be told apart, and an index names '
          'another row once rows move: an open edit is dropped when the '
          'rows change, and a selection, an open row or a drag names a '
          'place, not a row.',
        ),
        ErrorHint(
          'Give the rows a key of their own, e.g. '
          'MzTable.builder(rowKey: (row) => ids[row], ...), or override '
          'MzTableDelegate.rowKey (and indexOfRowKey).',
        ),
      ]),
      library: 'mz_table',
    ),
  );
  return true;
}

/// The key of a data row that names its row ([MzTableDelegate.rowKey]): a
/// `ValueKey` of its own type, so the rows' index lookup tells it from the
/// table's other keys, with the row it was built at ([at], not compared).
@internal
class MzRowKey extends ValueKey<Object> {
  /// Creates an [MzRowKey] representing the key of the row named [value], built
  /// at [at].
  const MzRowKey(super.value, this.at);

  /// The index the row was built at: where the lookup (as
  /// `SliverChildBuilderDelegate.findChildIndexCallback`) keeps the row
  /// while the delegate cannot look its key up but still has it there.
  final int at;
}

/// The row of [delegate] (of [rowCount] rows) the row keyed [key] is at
/// now: its key's index, or null when gone; a delegate with no key index
/// keeps the row where it was built ([MzRowKey.at]) while its key is
/// there, read without building the row (`MzScreenPointer.rowIn`'s rule).
@internal
int? mzRowOfKey(
  MzTableDelegate delegate,
  MzRowKey key, {
  required int rowCount,
}) {
  final at = key.at;
  return delegate.indexOfRowKey(key.value) ??
      (at < rowCount && delegate.rowKey(at) == key.value ? at : null);
}

// The key of the footer slot, so it keeps its state when rows come or
// go and its slot moves.
const Key _kTrailingSlotKey = ValueKey<String>('mz-table trailing slot');

/// The rows' list of a table's State ([MzSliverTable]): its slots as one
/// `MzSliverChildBuilderDelegate` ([rowSlots]: the header slot with the header,
/// the filter row and the leading pinned rows; the body rows; the footer slot
/// with the trailing pinned rows, the footer and the scrollbar strip) and each
/// data row in them, as `SliverChildBuilderDelegate` builds a list's children.
///
/// A State mixin over the mixins whose rows it builds, listed in `on` as
/// `RenderProxyBoxMixin` lists the mixins it builds on.
@internal
mixin MzTableRowSlots
    on
        State<MzSliverTable>,
        MzTableScrollContext,
        MzGroupRowBuilder,
        MzRowExpansion,
        MzHeaderRowBuilder,
        MzColumnPlanning,
        MzTableThemeResolution,
        MzFilterRowSlot {
  /// The slots' shape: the leading and trailing pinned rows, the slots
  /// before the body rows and the body rows.
  @protected
  ({int lead, int trail, int top, int body}) get slotShape;

  /// The rows' merged cells, null when no cell merges.
  @protected
  MzCellGeometry? get cellGeometry;

  /// The row selection's input (its anchor), or null without selection.
  @protected
  MzRowSelectionInput? get rowSelection;

  /// The declared height of the pinned top band (header, filter row, and
  /// [leadingRows] leading pinned data rows).
  @protected
  double topExtent({bool filterRow = true, int leadingRows = 0});

  Widget _dataRow(
    BuildContext context,
    int index, {
    required MzCellGeometry? geometry,
  }) {
    final delegate = widget.delegate;
    final key = delegate.rowKey(index);
    final kind = delegate.rowKindAt(index);
    final Widget row;
    EdgeInsetsGeometry? padding;
    Widget? detail;
    final paint = ownPaintAt(context, index, group: false);
    if (kind.isRow) {
      padding = widget.style?.row?.call(index)?.padding;
      final extent = widget.itemExtent ?? widget.itemExtentBuilder?.call(index);
      final sel = widget.selection;
      final cb = sel?.checkboxColumn?.id;
      final enabled = rowEnabledAt(index);
      row = RawMzTableRow(
        role: .data,
        index: index,
        itemIndex: _itemIndexAt(index),
        rowKey: key,
        extent: extent == null || padding == null
            ? extent
            : math.max(0, extent - padding.vertical),
        geometry: geometry,
        selected:
            sel != null &&
            rowSelection!.isSelectedAt(sel, delegate, widget.style, index),
        semanticsActions: widget.rowSwiping == null
            ? null
            : gestures.swipeActionsAt(context, index),
        reorderable: widget.rowReordering != null,
        checkboxColumn: cb,
        onCheckboxTap: cb != null && enabled
            ? () => MzRowGestureBuilder.checkboxTap(context, index)
            : null,
        onCellTap: enabled && gestures.cellTapsOf(widget)
            ? (col) => gestures.cellTapped(context, index, key, col)
            : null,
        disclosure: disclosureAt(context, index, key),
        onToggle: switch (toggleAt(index, key)) {
          final t? when widget.navigation?.rows ?? false => () {
            keys.currentState?.pressRow(index);
            t();
          },
          final t => t,
        },
        decorationInset: paint.inset,
        decorationRadius: paint.radius,
        lines: linesAt(index, group: false),
      );
      if (widget.rowDetails != null) {
        detail = mzDetailArea(
          context,
          index: index,
          rowKey: key,
          details: widget.rowDetails,
          open: detailOpen(index, key),
          table: rowFocusNode,
          onLeave: ({required forward, required tab}) =>
              keys.currentState?.leaveDetail(index, forward: forward, tab: tab),
          inset: paint.inset,
        );
      }
    } else {
      final special = specialRow(context, index, kind);
      if (kind == MzTableRowKind.custom &&
          special is MzTableRow &&
          special.role == MzTableRowRole.footer) {
        row = paint.inset != null || paint.radius != null
            ? MzRowDecorationInset(
                inset: paint.inset,
                radius: paint.radius,
                child: special,
              )
            : special;
      } else {
        row = special;
        if (kind == MzTableRowKind.custom) padding = paint.inset;
      }
    }
    return gestures.buildDataRow(
      context,
      row,
      index: index,
      rowKey: key,
      kind: kind,
      // The row's identity: a row the list gives another item mounts anew
      // (`Widget.canUpdate`), with or without row reuse.
      key: key == null ? null : MzRowKey(key, index),
      padding: padding,
      detail: detail,
    );
  }

  // The row number's place of data row [index]
  // (`MzTableDelegate.itemIndexOf`), read only when a row-number column
  // shows.
  int? _itemIndexAt(int index) =>
      columnPlan.hasRowNumber ? widget.delegate.itemIndexOf(index) : null;

  Widget pinnedSlot(MzTableTokens tokens, List<Widget> rows) => ColoredBox(
    color: theme.opaqueFill(tokens),
    child: Column(mainAxisSize: MainAxisSize.min, children: rows),
  );

  MzSliverChildDelegate rowSlots(MzTableDelegate delegate) {
    final count = delegate.rowCount;
    final (:lead, :trail, :top, :body) = slotShape;
    final header = widget.header;
    final footer = widget.footer;
    final strip = _showsInlineScrollbarStrip;
    // While the empty view shows, the footer follows it (_emptyView).
    final bottom = showsEmpty || (footer == null && trail == 0 && !strip)
        ? 0
        : 1;
    final pinnedHeader = header?.pinned ?? true;
    final splitTop = top == 2;
    final pinnedTopSlot = splitTop ? 1 : (top > 0 && pinnedHeader ? 0 : -1);
    final grouping = widget.grouping;
    final pinnedGroups = grouping?.pinned ?? true;
    final pinnedFooters = pinnedGroups && (grouping?.pinFooters ?? false);
    final rowPin = widget.pinning?.rowPin;
    final hasRowPin = rowPin != null;

    // The bands of column groups the shown columns need above the header.
    final bands = columnPlan.bandDepth;
    bool isBody(int slot) => slot >= top && slot < top + body;
    int rowOf(int slot) => slot - top + lead;
    // The slot of the group row the body row at [slot] is in, or null.
    // A group starts before its rows: a row named its own group (a
    // delegate's groupRowOf that answers a group row with itself) is in
    // none, as MzTableKeys reads it.
    int? groupSlotOf(int slot) {
      if (grouping == null || !isBody(slot)) return null;
      final row = rowOf(slot);
      final group = delegate.groupRowOf(row);
      return group == null || group < lead || group >= row
          ? null
          : group - lead + top;
    }

    // The list reads the slots it shows (mz_slivers wave 3): their kinds,
    // extents, section start (the header) and the footer that closes
    // it, as `SliverChildBuilderDelegate` reads its children.
    MzSliverItemKind kindOf(int slot) {
      if (slot < top) {
        return MzSliverItemKind.header(level: 0, pinned: slot == pinnedTopSlot);
      }
      if (!isBody(slot)) return const MzSliverItemKind.footer(level: 0);
      // Without grouping or rowPin every row is an item: a table of data
      // rows reads no row kind for its slots.
      if (grouping == null && !hasRowPin) return MzSliverItemKind.item;
      final row = rowOf(slot);
      final kind = grouping == null
          ? MzTableRowKind.row
          : delegate.rowKindAt(row);
      final pin = rowPin?.call(row);
      if (kind.isGroup) {
        final extra = pin != null && pin.isLeading ? pin.level : 0;
        return MzSliverItemKind.header(
          level: kind.level + 1 + extra,
          pinned: pin == null ? pinnedGroups : pin.isLeading,
        );
      }
      if (kind.isGroupFooter) {
        final extra = pin != null && pin.isTrailing ? pin.level : 0;
        return MzSliverItemKind.footer(
          level: kind.level + 1 + extra,
          pinned: pin == null ? pinnedFooters : pin.isTrailing,
        );
      }
      if (pin == null || !pin.isPinned) return MzSliverItemKind.item;
      final g = grouping != null ? delegate.groupRowOf(row) : null;
      final base = g != null && g >= lead && g < row
          ? delegate.rowKindAt(g).level + 2
          : (pinnedTopSlot >= 0 ? 1 : 0);
      return pin.isLeading
          ? MzSliverItemKind.header(level: base + pin.level)
          : MzSliverItemKind.footer(level: base + pin.level);
    }

    final extents = widget.itemExtentBuilder;
    final hasExpanded = widget.rowDetails?.expanded.isNotEmpty ?? false;
    final filtering = widget.filtering;
    final geometry = cellGeometry;
    final knownHeader = !(header?.autoHeight ?? false);
    final knownRows = !hasExpanded && (fixedExtent != null || extents != null);
    final headerOnlyExtent = knownHeader ? topExtent() : null;
    final fullTopExtent = knownHeader && (lead == 0 || knownRows)
        ? topExtent(leadingRows: lead)
        : null;
    double? topSlotExtent(int slot) {
      if (splitTop) {
        if (slot == 0) return headerOnlyExtent;
        return fullTopExtent != null && headerOnlyExtent != null
            ? fullTopExtent - headerOnlyExtent
            : null;
      }
      return fullTopExtent;
    }

    final bottomSlotExtent =
        !strip && bottom > 0 && (trail == 0 || knownRows)
        ? trailingPinnedExtent
        : null;
    // Every row on screen builds again with each table build (no revision),
    // as a `ListView.builder`'s visible children do; their render objects'
    // setters compare what they are given (contract A5).
    return MzSliverChildBuilderDelegate(
      childCount: top + body + bottom,
      dataVersion: (
        generation,
        hasExpanded ? null : fixedExtent,
        !hasExpanded && extents != null,
        top,
        lead,
        trail,
        bottom,
        pinnedHeader,
        pinnedGroups,
        pinnedFooters,
        rowPin,
        fullTopExtent,
        bottomSlotExtent,
      ),
      itemKindBuilder: kindOf,
      itemExtentBuilder: switch ((extents, fixedExtent)) {
        _ when hasExpanded => null,
        (final e?, _) => (s) => isBody(s)
            ? e(rowOf(s))
            : s < top
            ? topSlotExtent(s)
            : bottomSlotExtent,
        (null, final e?) => (s) => isBody(s)
            ? (grouping == null ||
                      delegate.rowKindAt(rowOf(s)).isRow ||
                      !kindOf(s).pinned
                  ? e
                  : null)
            : s < top
            ? topSlotExtent(s)
            : bottomSlotExtent,
        _ =>
          (top > 0 && (headerOnlyExtent != null || fullTopExtent != null)) ||
                  bottomSlotExtent != null
              ? (s) => isBody(s)
                    ? null
                    : s < top
                    ? topSlotExtent(s)
                    : bottomSlotExtent
              : null,
      },
      itemSectionBuilder: hasRowPin
          ? null
          : (slot) =>
                groupSlotOf(slot) ??
                (pinnedTopSlot >= 0 && slot >= top ? pinnedTopSlot : -1),
      itemSectionEndBuilder: hasRowPin
          ? null
          : (slot) {
              if (groupSlotOf(slot) != null) {
                if (!pinnedFooters) return -1;
                final end = delegate.groupEndOf(rowOf(slot));
                return end == null || end < lead || end >= lead + body
                    ? -1
                    : end - lead + top;
              }
              return bottom > 0 && (top == 0 || slot >= top) ? top + body : -1;
            },
      findChildIndexCallback: (key) {
        if (key == _kTrailingSlotKey) return bottom == 0 ? null : top + body;
        if (key is! MzRowKey) return null;
        final i = mzRowOfKey(delegate, key, rowCount: count);
        return i == null || i < lead || i >= lead + body
            ? null
            : i - lead + top;
      },
      builder: (context, slot) {
        if (isBody(slot)) {
          final row = rowOf(slot);
          return row < 0 || row >= delegate.rowCount
              ? const SizedBox.shrink()
              : _dataRow(context, row, geometry: geometry);
        }
        final tokens = MzTableTokens.of(context);
        if (slot < top) {
          return pinnedSlot(tokens, [
            if (!splitTop || slot == 0) ...[
              if (header != null) headerShape(header, bands),
              if (filtering?.filterRow ?? false) filterRow(filtering!, count),
            ],
            if (!splitTop || slot == 1)
              for (var i = 0; i < lead; i++)
                _dataRow(context, i, geometry: geometry),
          ]);
        }
        return KeyedSubtree(
          key: _kTrailingSlotKey,
          child: pinnedSlot(
            tokens,
            trailingRows(context, count - trail, geometry: geometry),
          ),
        );
      },
    );
  }

  /// Whether the [MzSliverTable.emptyBuilder] view shows.
  bool get showsEmpty =>
      widget.emptyBuilder != null && widget.delegate.rowCount == 0;

  // Whether the horizontal scrollbar strip is mounted inline inside
  // [trailingRows] (always true for [MzScrollbarPlacement.inside] and for
  // standalone [MzSliverTable] without an enclosing [MzTableScrollbarHost]).
  bool get _showsInlineScrollbarStrip =>
      showsScrollbarStrip &&
      !(MzScrollbarHostScope.maybeOf(context)?.handlesHorizontal ?? false);

  /// The rows of the footer slot: the pinned rows from [from], the footer
  /// and (when inline) the horizontal scrollbar strip.
  List<Widget> trailingRows(
    BuildContext context,
    int from, {
    MzCellGeometry? geometry,
  }) {
    final footer = widget.footer;
    final host = MzScrollbarHostScope.maybeOf(context);
    final inlineStrip =
        showsScrollbarStrip && !(host?.handlesHorizontal ?? false);
    final strip = host?.inlineStrip ?? scrollbarStrip;
    final beforeFooter = theme.scrollbars?.horizontalBeforeFooter ?? true;
    return [
      if (inlineStrip && beforeFooter) strip,
      for (var i = from; i < widget.delegate.rowCount; i++)
        _dataRow(context, i, geometry: geometry ?? cellGeometry),
      // The footer takes no pointer input of its own (its sideways drag
      // and wheel are the table's): it needs no row shape.
      if (footer != null)
        RawMzTableRow(
          role: MzTableRowRole.footer,
          index: -1,
          extent: footer.height,
          cellText: footer.totalsText,
          cellBuilder: footer.cellBuilder,
          decoration: footer.decoration,
        ),
      if (inlineStrip && !beforeFooter) strip,
    ];
  }

  /// The rows' one extent ([MzSliverTable.itemExtent]), while no open
  /// detail area makes a row taller.
  double? get fixedExtent => widget.rowDetails?.expanded.isNotEmpty ?? false
      ? null
      : widget.itemExtent;
}
