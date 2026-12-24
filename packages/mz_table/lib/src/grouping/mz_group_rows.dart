import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzSectionDecoration, MzSectionInfo, MzSliverState;
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/grouping/mz_group_decoration.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart' show MzTableEdges;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_border.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

// ============================================================================
// The rows inside a decorated group (MzGroupDecoration.rowInset, rowRadius,
// lineUnderGroupRow) and the group row's own lines (MzTableBorder.group,
// groupTop): pure reads of the delegate by index, made as a row builds;
// the slot every group row builds in, which says a fold; and the table
// State's side that builds the group and special rows (MzGroupRowBuilder).
// ============================================================================

/// The slot of the group row at [index], whatever builds it (the default
/// row or `MzTableGrouping.groupRowBuilder`): when the fold the user
/// asked for ([asked], a tap, Enter, Space, Left / Right) reaches the row
/// ([group]'s `collapsed` changes) while it holds the cursor and semantics
/// are on, it says the fold ("West (1), collapsed, Row 4 of 4"), once, and
/// tells [onSaid]; a fold the app makes from code is not said (rule 5,
/// as the filter row says only the rows a typed filter leaves, L8-5).
@internal
class MzGroupRowSlot extends StatefulWidget {
  /// Creates an [MzGroupRowSlot] representing the slot of [child], the row of
  /// [group] at [index] keyed [rowKey].
  const MzGroupRowSlot({
    required this.index,
    required this.rowKey,
    required this.group,
    required this.column,
    required this.child,
    this.asked = false,
    this.onSaid,
    super.key,
  });

  /// Whether the user asked to fold or open [group] (the table's gesture
  /// record) and the app has not answered yet.
  final bool asked;

  /// Callback called once the row said the fold the user asked for.
  final VoidCallback? onSaid;

  /// The row's index in the delegate.
  final int index;

  /// The row's key (`MzTableDelegate.rowKey`), as the cursor names it.
  final Object? rowKey;

  /// The row's group.
  final MzTableGroup group;

  /// The column whose values [group] groups, which formats its label.
  final MzColumn? column;

  /// The group row.
  final Widget child;

  @override
  State<MzGroupRowSlot> createState() => _MzGroupRowSlotState();
}

class _MzGroupRowSlotState extends State<MzGroupRowSlot> {
  bool _announce = false;

  @override
  void didUpdateWidget(MzGroupRowSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    final g = widget.group;
    if (!widget.asked || g.key != oldWidget.group.key) return;
    if (g.collapsed == oldWidget.group.collapsed) {
      if (oldWidget.asked) widget.onSaid?.call();
      return;
    }
    widget.onSaid?.call();
    _announce = true;
  }

  @override
  Widget build(BuildContext context) {
    if (_announce) {
      _announce = false;
      final marks = SemanticsBinding.instance.semanticsEnabled
          ? MzTableScope.maybeOf(context)?.cursorMarks
          : null;
      if (marks != null && marks.holdsCursor(widget.index, widget.rowKey)) {
        final w = MzTableLocalizations.of(context);
        final label = mzGroupLabelText(widget.group, widget.column, w);
        unawaited(
          SemanticsService.sendAnnouncement(
            View.of(context),
            '${w.toggleLabel(label, expanded: !widget.group.collapsed)}, '
            '${w.rowPosition(widget.index + 1, marks.rowCount)}',
            Directionality.of(context),
          ),
        );
      }
    }
    return widget.child;
  }
}

/// The inset and corners of the own paint of the row at [index] of [rows]
/// (`MzGroupDecoration.rowInset`, `rowRadius`), whose groups [decorate] styles:
/// a row's from the nearest group around it with an inset, its corners from its
/// own group; a [group] row's from its own decoration when that includes the
/// group row, else its parent's inset.
///
/// Only the insets' left and right apply, resolved in [direction].
@internal
({EdgeInsets? inset, BorderRadius? radius}) mzGroupRowPaint(
  MzTableDelegate rows,
  MzGroupDecorationBuilder decorate,
  int index, {
  required bool group,
  required TextDirection direction,
}) {
  MzGroupDecoration? dec(int g) {
    final gr = rows.groupAt(g);
    return gr == null ? null : decorate(gr);
  }

  EdgeInsets? horiz(EdgeInsetsGeometry? inset) =>
      switch (inset?.resolve(direction)) {
        final e? => .only(left: e.left, right: e.right),
        null => null,
      };
  EdgeInsets? insetOf(int? g) {
    for (var cur = g; cur != null; cur = mzGroupAround(rows, cur)) {
      if (dec(cur)?.rowInset case final inset?) return horiz(inset);
    }
    return null;
  }

  if (group) {
    final own = dec(index);
    final inc = own?.includeGroupRow ?? false;
    return (
      inset: inc && own!.rowInset != null
          ? horiz(own.rowInset)
          : insetOf(rows.groupRowOf(index)),
      radius: inc ? _radiusOf(rows, index, index, own!, direction) : null,
    );
  }
  final gr = rows.groupRowOf(index);
  if (gr == null) return (inset: null, radius: null);
  final style = dec(gr);
  return (
    inset: insetOf(gr),
    radius: style == null ? null : _radiusOf(rows, index, gr, style, direction),
  );
}

/// The top and bottom lines of the data or [group] row at [index] of
/// [rows] where its group changes [border]'s (`MzTableBorder.group` and
/// `groupTop` with `skipFirst`; `MzGroupDecoration.lineUnderGroupRow` of
/// the groups [decorate] styles), else null.
@internal
MzRowLines? mzGroupRowLines(
  MzTableDelegate rows,
  MzGroupDecorationBuilder? decorate,
  MzTableBorder border,
  int index, {
  required bool group,
}) {
  bool dropsLine(int groupRow) => switch ((decorate, rows.groupAt(groupRow))) {
    (final decorate?, final g?) =>
      !(decorate(g)?.lineUnderGroupRow ?? true) &&
          !_endsGroup(rows, groupRow, groupRow),
    _ => false,
  };
  bool afterGroup() => index > 0 && rows.rowKindAt(index - 1).isGroup;
  final afterDrop = decorate != null && afterGroup() && dropsLine(index - 1);
  if (border.skipFirst) {
    // Each row draws the line above it.
    if (index == 0 || afterDrop) return (top: null, bottom: null);
    if (group && border.groupTop != null) {
      return (top: border.groupTop, bottom: null);
    }
    if (border.group != null && afterGroup()) {
      return (top: border.group, bottom: null);
    }
    return null;
  }
  final drops = group && dropsLine(index);
  if (!afterDrop && !drops) return null;
  return (
    top: afterDrop ? null : border.groupTop ?? border.rowTop,
    bottom: drops ? null : (group ? border.group ?? border.row : border.row),
  );
}

/// The group row around the row at [index], or null outside every group.
@internal
int? mzGroupAround(MzTableDelegate rows, int index) =>
    switch (rows.groupRowOf(index)) {
      final group? when group >= 0 && group < index => group,
      _ => null,
    };

/// The row after the last one of the group at [groupRow], nested groups
/// included.
@internal
int mzGroupEnd(MzTableDelegate rows, int groupRow) =>
    mzSearch(groupRow + 1, rows.rowCount, (i) => _inGroup(rows, groupRow, i));

// Whether the row at [index] is in the group at [groupRow] or one nested in it.
bool _inGroup(MzTableDelegate rows, int groupRow, int index) {
  var at = mzGroupAround(rows, index);
  while (at != null && at > groupRow) {
    at = mzGroupAround(rows, at);
  }
  return at == groupRow;
}

// The corners of the row at [index] in the group at [groupRow] styled
// [style]: its rowRadius' top corners on the group's first row (the
// group row itself with includeGroupRow), its bottom ones on its last;
// null between.
BorderRadius? _radiusOf(
  MzTableDelegate rows,
  int index,
  int groupRow,
  MzGroupDecoration style,
  TextDirection direction,
) {
  final radius = style.rowRadius?.resolve(direction);
  if (radius == null) return null;
  final first = index == groupRow
      ? style.includeGroupRow
      : !style.includeGroupRow && index == groupRow + 1;
  final last = _endsGroup(rows, groupRow, index);
  if (!first && !last) return null;
  return .only(
    topLeft: first ? radius.topLeft : .zero,
    topRight: first ? radius.topRight : .zero,
    bottomLeft: last ? radius.bottomLeft : .zero,
    bottomRight: last ? radius.bottomRight : .zero,
  );
}

// Whether the row at [index] is the last of the group at [groupRow]: the
// row after it is outside that group.
bool _endsGroup(MzTableDelegate rows, int groupRow, int index) =>
    index + 1 >= rows.rowCount || !_inGroup(rows, groupRow, index + 1);

/// The group rows and the other special rows of a table's State
/// ([MzSliverTable.grouping], [MzTableDelegate.buildSpecialRow]): the table
/// stores no group state; the delegate tells each row's group (`groupAt`), and
/// a fold reports an [MzExpansionChange] the app applies to its rows, as
/// `DataRow.selected` and `onSelectChanged`.
///
/// A State mixin.
@internal
mixin MzGroupRowBuilder on State<MzSliverTable> {
  /// The table's row selection input, or null without a selection.
  MzRowSelectionInput? get rowSelection;

  /// The table's columns as they show.
  @protected
  MzColumnPlan get columnPlan;

  /// The table's resolved theme.
  @protected
  MzTableThemeData get theme;

  /// The rows' list, which reveals a folded group row.
  @protected
  MzSliverState? get rowList;

  /// The list's slot of data row [row], or null for a pinned row.
  @protected
  int? rowSlotOf(int row);

  /// The data row in the list's [slot], or null for none.
  @protected
  int? rowAtSlot(int slot);

  /// The height of the trailing rows and the footer from what they declare
  /// (`mzPinnedBottomExtent`).
  @protected
  double get trailingPinnedExtent;

  /// Where the rows around the body are, as last laid out.
  @protected
  MzTableEdges get bodyEdges;

  /// The row of [kind] (not a data row) at [index]: the grouping's
  /// builders, the delegate's ([MzTableDelegate.buildSpecialRow]), else
  /// the default group row.
  Widget specialRow(BuildContext context, int index, MzTableRowKind kind) {
    final delegate = widget.delegate;
    final grouping = widget.grouping;
    if (grouping != null) {
      if (kind.isGroup) {
        if (delegate.groupAt(index) case final group?) {
          // Any group row builds in the slot that says its fold.
          return MzGroupRowSlot(
            index: index,
            rowKey: delegate.rowKey(index),
            group: group,
            column: columnPlan.columnById(group.columnId),
            asked: _foldAsked == group.key,
            onSaid: _foldSaid,
            child:
                grouping.groupRowBuilder?.call(context, index, group) ??
                _groupRow(context, index, group, grouping),
          );
        }
      } else if (kind.isGroupFooter) {
        final footer = grouping.footerBuilder;
        if (footer?.call(context, index, delegate.groupAt(index))
            case final row?) {
          return row;
        }
      }
    }
    final row = delegate.buildSpecialRow(context, index, kind);
    if (kind != .placeholder || widget.placeholder == null) {
      return row ?? const SizedBox.shrink();
    }
    return row != null
        ? SizedBox(height: theme.rowHeight, child: row)
        : RawMzTableRow(
            role: .placeholder,
            index: index,
            rowKey: delegate.rowKey(index),
            extent: widget.itemExtentBuilder?.call(index),
            label: MzTableLocalizations.of(context).loadingRow,
          );
  }

  // The default row of [group] at [index]: its marker and label across
  // the label run, its aggregates in their columns (painted by the row).
  Widget _groupRow(
    BuildContext context,
    int index,
    MzTableGroup group,
    MzTableGrouping grouping,
  ) {
    final tokens = MzTableTokens.of(context);
    final expanded = !group.collapsed;
    final checkbox = MzRowSelectionInput.groupCheckboxesOf(widget);
    final paint = ownPaintAt(context, index, group: true);
    return ColoredBox(
      // Always there, so pinning on or off keeps the row; carries an explicit
      // table surface colour when set while leaving transparent tables clear
      // (scrolled rows are clipped cleanly at the pinned edge).
      color: grouping.pinned && theme.color != null
          ? theme.color!
          : const Color(0x00000000),
      child: RawMzTableRow(
        role: MzTableRowRole.group,
        index: index,
        rowKey: widget.delegate.rowKey(index),
        groupKey: group.key,
        rowDepth: group.depth,
        extent: widget.itemExtentBuilder?.call(index),
        checkboxColumn: checkbox ? widget.selection?.checkboxColumn?.id : null,
        selected: checkbox ? group.selected : false,
        onCheckboxTap: checkbox
            ? () => rowSelection!.selectGroup(widget, index)
            : null,
        label: mzGroupLabelText(
          group,
          columnPlan.columnById(group.columnId),
          MzTableLocalizations.of(context),
        ),
        cellText: MzGroupRowCells(group),
        reorderable: widget.rowReordering != null,
        disclosure: MzRowDisclosure(
          lead: group.depth * (theme.toggleTheme.indent ?? kMzTreeIndent),
          expanded: expanded,
          icon: expanded ? tokens.icons.collapse : tokens.icons.expand,
        ),
        onToggle: grouping.onExpansionChanged == null
            ? null
            : () => toggleGroup(index),
        decorationInset: paint.inset,
        decorationRadius: paint.radius,
        lines: linesAt(index, group: true),
      ),
    );
  }

  /// The inset and corners of the own paint of the row at [index] in a
  /// decorated group.
  ({EdgeInsets? inset, BorderRadius? radius}) ownPaintAt(
    BuildContext context,
    int index, {
    required bool group,
  }) => switch (widget.grouping?.decoration) {
    final d? => mzGroupRowPaint(
      widget.delegate,
      d,
      index,
      group: group,
      direction: Directionality.of(context),
    ),
    null => (inset: null, radius: null),
  };

  /// The lines of the data or group row at [index] where its group changes
  /// the border's (`mzGroupRowLines`).
  MzRowLines? linesAt(int index, {required bool group}) =>
      switch ((theme.border, widget.grouping)) {
        (final b?, final g?) => mzGroupRowLines(
          widget.delegate,
          g.decoration,
          b,
          index,
          group: group,
        ),
        _ => null,
      };

  /// The section decoration of [s], keeping its bottom open when `followsPin`
  /// clamps a group that continues below the visible area without an own
  /// pinned group footer.
  MzSectionDecoration? groupSectionOf(
    MzSectionInfo s,
    MzGroupDecorationBuilder d,
    TextDirection dir,
  ) {
    final g = groupOfSlot(s.headerIndex);
    final gd = g == null ? null : d(g);
    return gd?.sectionFor(
      openBottom: gd.followsPin && _groupOpenBottom(s),
      direction: dir,
    );
  }

  bool _groupOpenBottom(MzSectionInfo s) {
    final lastSlot = s.headerIndex + s.itemCount - 1;
    final lastRow = rowAtSlot(lastSlot);
    if ((widget.grouping?.pinFooters ?? false) &&
        lastRow != null &&
        widget.delegate.rowKindAt(lastRow).isGroupFooter) {
      return false;
    }
    final range = rowList?.visibleRange();
    if (range == null || lastSlot < range.last) return false;
    if (lastSlot > range.last) return true;
    final end = rowList?.itemSpan(lastSlot)?.end;
    final sliver = rowList?.context.findRenderObject();
    if (end == null || sliver is! RenderSliver) return false;
    final painted = sliver.geometry?.paintExtent ?? double.infinity;
    return end > math.min(painted, bodyEdges.bottom) + 0.5;
  }

  /// The group of the group row in [slot] of the list, or null.
  MzTableGroup? groupOfSlot(int slot) {
    final i = rowAtSlot(slot);
    final d = widget.delegate;
    return i != null && d.rowKindAt(i).isGroup ? d.groupAt(i) : null;
  }

  /// Asks the app to open or close the group whose row is at [index].
  ///
  /// A group row folded while it sticks is revealed first: the list places it
  /// with the rows the app gives next, so the person stays at the group rather
  /// than deep in the next one.
  void toggleGroup(int index) {
    final changed = widget.grouping?.onExpansionChanged;
    final group = widget.delegate.groupAt(index);
    if (changed == null || group == null) return;
    if (!group.collapsed) {
      if (rowSlotOf(index) case final slot?) {
        unawaited(rowList?.revealIndex(slot));
      }
    }
    _foldAsked = group.key;
    changed(MzExpansionChange(group.key, expanded: group.collapsed));
  }

  // The group the user last asked to fold or open, until its row says
  // the fold (a gesture record, as the filter row's last report).
  Object? _foldAsked;

  void _foldSaid() => _foldAsked = null;
}
