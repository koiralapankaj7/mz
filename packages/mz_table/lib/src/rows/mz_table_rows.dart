import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/filtering/mz_filter_row.dart';
import 'package:mz_table/src/grouping/mz_group_rows.dart';
import 'package:mz_table/src/header/mz_table_header_row.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart' show MzRowSlotKinds;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_details.dart';
import 'package:mz_table/src/rows/mz_row_gesture_builder.dart';
import 'package:mz_table/src/rows/mz_table_app_row.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/rows/mz_table_tree.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_table_scroll_context.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart' show MzRowKeyChange;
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
          'another row once rows move: an open edit (dropped only when the '
          'number of rows changes), a selection, an open row or a drag '
          'names a place, not a row.',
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

/// The key of a data row that names its row ([MzRowNames]): a `ValueKey` of its
/// own type, so the rows' index lookup tells it from the table's other keys,
/// with the row it was built at ([at], not compared).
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

/// The names of a table's rows in their widgets' keys: a row's key
/// ([MzTableDelegate.rowKey]) as its widgets were made.
///
/// A row that goes on under another key keeps its name while its widgets are
/// there, and so keeps them, their State and a drag that began on them: a
/// widget with another [Key] is another widget.
@internal
final class MzRowNames {
  // The names that are not their row's key, by that key.
  final Map<Object, Object> _names = {};
  // The keys of the rows that have those names, by name.
  final Map<Object, Object> _keys = {};

  /// The name of the row keyed [key]: one of its own while another row, which
  /// had that key before, is named by it.
  Object of(Object key) {
    final name = _names[key] ?? (_keys.containsKey(key) ? Object() : key);
    _add(name, key);
    return name;
  }

  /// The row of [delegate] the row named [name] is at now: its key's index, or
  /// null when gone, or when another row has its key by now; a delegate with no
  /// key index keeps the row where it was built ([at], [MzRowKey.at]) while its
  /// key is there, read without building the row (`MzScreenPointer.rowIn`'s
  /// rule).
  int? rowIn(MzTableDelegate delegate, Object name, int at) {
    final key = _keyOf(name);
    if (of(key) != name) return null;
    return delegate.indexOfRowKey(key) ??
        (at < delegate.rowCount && delegate.rowKey(at) == key ? at : null);
  }

  /// Goes on with the keys that [newKeyOf] gives for those of the rows that
  /// have [names], and with the names of no other row.
  void rekey(Set<Object> names, MzRowKeyChange newKeyOf) {
    final keys = {for (final name in names) name: newKeyOf(_keyOf(name))!};
    _names.clear();
    _keys.clear();
    keys.forEach(_add);
  }

  Object _keyOf(Object name) => _keys[name] ?? name;

  void _add(Object name, Object key) {
    if (name == key) return;
    _names[key] = name;
    _keys[name] = key;
  }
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
  /// The rows' merged cells, null when no cell merges.
  @protected
  MzCellGeometry? get cellGeometry;

  /// The declared height of the pinned top band (header, filter row, and
  /// [leadingRows] leading pinned data rows).
  @protected
  double topExtent({bool filterRow = true, int leadingRows = 0});

  /// The names of the rows in their widgets' keys.
  @protected
  final MzRowNames rowNames = MzRowNames();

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
    final paint = widget.grouping?.decoration == null
        ? null
        : ownPaintAt(context, index, group: false);
    bool? rowEnabled;
    if (kind.isRow) {
      padding = widget.style?.row?.call(index)?.padding;
      final extent = widget.itemExtent ?? widget.itemExtentBuilder?.call(index);
      final sel = widget.selection;
      final cb = sel?.checkboxColumn?.id;
      final enabled = rowEnabled = rowEnabledAt(index);
      final hasExpand = widget.tree != null || widget.rowDetails != null;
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
        disclosure: hasExpand ? disclosureAt(context, index, key) : null,
        onToggle: hasExpand
            ? switch (toggleAt(index, key)) {
                final t? when widget.navigation?.rows ?? false => () {
                  keys.currentState?.pressRow(index);
                  t();
                },
                final t => t,
              }
            : null,
        decorationInset: paint?.inset,
        decorationRadius: paint?.radius,
        lines: widget.grouping == null ? null : linesAt(index, group: false),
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
          inset: paint?.inset,
        );
      }
    } else {
      final special = specialRow(context, index, kind);
      if (kind == .custom && special is MzTableRow && special.role == .footer) {
        row = paint != null && (paint.inset != null || paint.radius != null)
            ? MzRowDecorationInset(
                inset: paint.inset,
                radius: paint.radius,
                child: special,
              )
            : special;
      } else {
        row = special;
        if (kind == .custom) padding = paint?.inset;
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
      key: key == null ? null : MzRowKey(rowNames.of(key), index),
      padding: padding,
      detail: detail,
      isEnabled: rowEnabled,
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

  // The slots of the rows whose detail area is open, and the version of the
  // slots and the keys they are for: a copy, as the app may change its own set
  // in place.
  (Object?, Set<Object>, List<int>) _open = (null, const {}, const []);

  // By the delegate's key index, or without one in one search over its rows.
  List<int> _openSlots(MzTableDelegate delegate, Object version) {
    final keys = widget.rowDetails?.expanded ?? const {};
    if (_open.$1 == version && setEquals(keys, _open.$2)) return _open.$3;
    final all = Iterable<int>.generate(keys.isEmpty ? 0 : delegate.rowCount);
    bool isRow(int row) => delegate.rowKindAt(row).isRow;
    final key = all.any(isRow) ? delegate.rowKey(all.firstWhere(isRow)) : null;
    final found = key != null && delegate.indexOfRowKey(key) == null
        ? all
        : {
            for (final key in keys)
              delegate.indexOfRowKey(key) ?? (key is int ? key : -1),
          }.where((row) => row >= 0 && row < all.length);
    final open = found.where(
      (row) => isRow(row) && detailOpen(row, delegate.rowKey(row)),
    );
    final (:lead, trail: _, :top, :body) = slotShape;
    final slots = open.map((r) => (r - lead + top).clamp(top - 1, top + body));
    return (_open = (version, {...keys}, slots.toList())).$3;
  }

  // The kinds and extents of the slots, and the version they were read for.
  (Object, MzSliverItemRuns)? _slots;

  MzSliverChildDelegate rowSlots(MzTableDelegate delegate) {
    final count = delegate.rowCount;
    final (:lead, :trail, :top, :body) = slotShape;
    final MzSliverTable(:header, :footer, :grouping, :itemExtent) = widget;
    final strip = _showsInlineScrollbarStrip;
    // While the empty view shows, the footer follows it (_emptyView).
    final bottom = showsEmpty || (footer == null && trail == 0 && !strip)
        ? 0
        : 1;
    final splitTop = top == 2;
    final pinnedTop = splitTop || (top > 0 && (header?.pinned ?? true));
    final rowPin = widget.pinning?.rowPin;

    final extents = widget.itemExtentBuilder;
    final filtering = widget.filtering;
    final geometry = cellGeometry;

    double? extentOf(int row) => extents == null ? itemExtent : extents(row);
    bool declared(int from, int n) =>
        Iterable<int>.generate(n).every((i) => extentOf(from + i) != null);
    final led = declared(0, lead);
    final headerExtent = (header?.autoHeight ?? false) || !(splitTop || led)
        ? null
        : topExtent(leadingRows: splitTop ? 0 : lead);
    final leadExtent = led ? topExtent(leadingRows: lead) - topExtent() : null;
    final bottomExtent = !strip && declared(count - trail, trail)
        ? trailingPinnedExtent
        : null;

    final kinds = MzRowSlotKinds(delegate, lead, grouping, rowPin);
    MzSliverItemKind kindAt(int slot) {
      if (slot >= top + body) return const .footer(level: 0);
      if (slot >= top) return kinds.of(slot - top + lead);
      // A header that scrolls away opens no section: it is a row above them.
      return pinnedTop && slot == top - 1 ? const .header(level: 0) : .item;
    }

    double? extentAt(int slot) {
      final row = slot - top + lead;
      if (slot < top) return slot == 0 ? headerExtent : leadExtent;
      if (slot >= top + body) return bottomExtent;
      // A pinned group row measures: it is as tall as its content.
      final fits = extents != null || delegate.rowKindAt(row).isRow;
      return fits || !kinds.of(row).pinned ? extentOf(row) : null;
    }

    // An extent or a pin of its own for each row: the list asks for it.
    final perRow = extents != null || rowPin != null;
    // What the slots are, never who tells: the list asks another extent
    // builder for the rows it lays out.
    final version = (
      generation,
      itemExtent,
      extents != null,
      grouping?.pinned,
      grouping?.pinFooters,
      slotShape,
      bottom,
      pinnedTop,
      // A row off screen that another builder pins shows at once, which no row
      // laid out could tell.
      rowPin,
      headerExtent,
      leadExtent,
      bottomExtent,
    );
    if (!perRow && _slots?.$1 != version) {
      final told = delegate.rowRuns;
      final runs = grouping == null
          ? null
          : told ?? MzTableRowRuns.of(delegate);
      assert(runs == null || runs.rowCount == count, 'rowRuns cover every row');
      if (!kReleaseMode && runs != told) {
        debugMzSliverCounters?.indexItemsRead += count;
      }
      final slots = MzSliverItemRuns.build((add) {
        for (var i = 0; i < top; i++) {
          add(1, kind: kindAt(i), extent: extentAt(i));
        }
        if (grouping == null) add(body, extent: itemExtent);
        final end = lead + body;
        runs?.forEach((start, n, kind, level) {
          final shown = math.min(start + n, end) - math.max<int>(start, lead);
          if (shown <= 0) return;
          final slot = kinds.ofRun(kind, level);
          add(shown, kind: slot, extent: slot.pinned ? null : itemExtent);
        });
        add(bottom, kind: kindAt(top + body), extent: bottomExtent);
      });
      _slots = (version, slots);
    }
    // Every row on screen builds again with each table build (no revision),
    // as a `ListView.builder`'s visible children do; their render objects'
    // setters compare what they are given (contract A5).
    return MzSliverChildBuilderDelegate(
      childCount: top + body + bottom,
      dataVersion: version,
      itemRuns: perRow ? null : _slots!.$2,
      itemKindBuilder: perRow ? kindAt : null,
      itemExtentBuilder: perRow ? extentAt : null,
      // A row with an open detail area is taller than the extent declared for
      // it, and so is the slot of the pinned rows it is in.
      measuredItems: itemExtent == null && extents == null
          ? const []
          : _openSlots(delegate, version),
      findChildIndexCallback: (key) {
        if (key == _kTrailingSlotKey) return bottom == 0 ? null : top + body;
        if (key is! MzRowKey) return null;
        final row = rowNames.rowIn(delegate, key.value, key.at);
        return row == null ? null : rowSlotOf(row);
      },
      builder: (context, slot) {
        if (rowAtSlot(slot) case final row?) {
          return row >= delegate.rowCount
              ? const SizedBox.shrink()
              : _dataRow(context, row, geometry: geometry);
        }
        final tokens = MzTableTokens.of(context);
        if (slot < top) {
          return pinnedSlot(tokens, [
            if (!splitTop || slot == 0) ...[
              if (header != null) headerShape(header, columnPlan.bandDepth),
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
    final strip = host?.inlineStrip ?? scrollbarStrip;
    final beforeFooter = theme.scrollbars?.horizontalBeforeFooter ?? true;
    return [
      if (_showsInlineScrollbarStrip && beforeFooter) strip,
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
      if (_showsInlineScrollbarStrip && !beforeFooter) strip,
    ];
  }
}
