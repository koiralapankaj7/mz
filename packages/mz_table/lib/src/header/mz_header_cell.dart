import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/sorting/mz_table_sorting.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

// The looks of a header cell that the theme sets
// ([MzTableHeaderCellThemeData]): the band layout, the sort indicator's
// place and the label styles by column state.

/// How the header lays out the bands of column groups above the leaf
/// header row ([MzTableHeaderCellThemeData.bandLayout]).
enum MzBandLayout {
  /// One band per group level, top-aligned: a group's label sits in the
  /// band of its depth, and columns with fewer group levels leave the
  /// bands below their groups blank above their leaf headers (the
  /// default). Each band draws its line across the whole row.
  levels,

  /// A group sits right on top of its children, and a
  /// group or leaf header whose subtree has fewer levels than its
  /// siblings' grows upward to fill the rows they leave free. A leaf
  /// header without groups spans the whole header height. Every group
  /// cell draws its line under itself, and the column lines stop where
  /// the cells end, so each group and subgroup is boxed. Pointers over a
  /// grown cell reach it, wherever its label is.
  spanned,
}

/// Where a header cell puts its sort indicator
/// ([MzTableHeaderCellThemeData.sortIconPosition],
/// [MzColumn.sortIconPosition]).
enum MzSortIconPosition {
  /// At the cell's end, after the label's space (the default).
  end,

  /// Right after the label's text; the filter marker and menu button stay
  /// at the end.
  afterLabel,

  /// At the cell's start, before the label.
  start,
}

/// Header label text styles by column state, set on the theme
/// ([MzTableHeaderCellThemeData.labelStyle]).
///
/// Each style applies while its state holds, merged over the header text
/// style ([MzTableThemeData.headerTheme]) in the order filtered, sorted,
/// hovered, focused (later ones win).
@immutable
class MzHeaderLabelStyle with Diagnosticable {
  /// Creates header label styles.
  const MzHeaderLabelStyle({
    this.sorted,
    this.filtered,
    this.hovered,
    this.focused,
  });

  /// Style of a sorted column's label.
  final TextStyle? sorted;

  /// Style of a filtered column's label.
  final TextStyle? filtered;

  /// Style of a label under the mouse.
  final TextStyle? hovered;

  /// Style of a label with keyboard focus.
  final TextStyle? focused;

  /// The style for [state], or null when no style applies.
  TextStyle? resolve(MzHeaderCellState state) {
    TextStyle? out;
    for (final s in [
      if (state.filtered) ?filtered,
      if (state.sorted) ?sorted,
      if (state.hovered) ?hovered,
      if (state.focused) ?focused,
    ]) {
      out = out?.merge(s) ?? s;
    }
    return out;
  }

  /// These styles with [other]'s merged over them.
  MzHeaderLabelStyle merge(MzHeaderLabelStyle? other) {
    if (other == null) return this;
    TextStyle? m(TextStyle? a, TextStyle? b) => a?.merge(b) ?? b;
    return MzHeaderLabelStyle(
      sorted: m(sorted, other.sorted),
      filtered: m(filtered, other.filtered),
      hovered: m(hovered, other.hovered),
      focused: m(focused, other.focused),
    );
  }

  /// A copy with the given styles replaced.
  MzHeaderLabelStyle copyWith({
    TextStyle? sorted,
    TextStyle? filtered,
    TextStyle? hovered,
    TextStyle? focused,
  }) => MzHeaderLabelStyle(
    sorted: sorted ?? this.sorted,
    filtered: filtered ?? this.filtered,
    hovered: hovered ?? this.hovered,
    focused: focused ?? this.focused,
  );

  /// Linearly interpolates between two sets of header label styles, style
  /// by style with [TextStyle.lerp].
  static MzHeaderLabelStyle? lerp(
    MzHeaderLabelStyle? a,
    MzHeaderLabelStyle? b,
    double t,
  ) {
    if (identical(a, b)) return a;
    // The ends are the styles themselves (see MzTableThemeData.lerp).
    if (t == 0) return a;
    if (t == 1) return b;
    return MzHeaderLabelStyle(
      sorted: TextStyle.lerp(a?.sorted, b?.sorted, t),
      filtered: TextStyle.lerp(a?.filtered, b?.filtered, t),
      hovered: TextStyle.lerp(a?.hovered, b?.hovered, t),
      focused: TextStyle.lerp(a?.focused, b?.focused, t),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    for (final (k, v) in [
      ('sorted', sorted),
      ('filtered', filtered),
      ('hovered', hovered),
      ('focused', focused),
    ]) {
      properties.add(DiagnosticsProperty(k, v, defaultValue: null));
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzHeaderLabelStyle &&
          other.sorted == sorted &&
          other.filtered == filtered &&
          other.hovered == hovered &&
          other.focused == focused;

  @override
  int get hashCode => Object.hash(sorted, filtered, hovered, focused);
}

/// The state of a leaf header cell, which its label style resolves from
/// ([MzHeaderLabelStyle]).
@immutable
class MzHeaderCellState {
  /// Creates a header cell state.
  const MzHeaderCellState({
    this.order,
    this.filtered = false,
    this.hovered = false,
    this.focused = false,
  });

  /// The column's sort order, or null when it is not sorted.
  final MzSortOrder? order;

  /// Whether the column is sorted.
  bool get sorted => order != null;

  /// Whether the column has an active filter.
  final bool filtered;

  /// Whether the mouse is over the cell.
  final bool hovered;

  /// Whether the cell has keyboard focus.
  final bool focused;

  @override
  bool operator ==(Object other) =>
      other is MzHeaderCellState &&
      other.order == order &&
      other.filtered == filtered &&
      other.hovered == hovered &&
      other.focused == focused;

  @override
  int get hashCode => Object.hash(order, filtered, hovered, focused);
}

/// A header cell's parts ([child], a row of a label and its fixed parts:
/// the sort indicator, the filter marker, the menu button, a fold toggle)
/// in a cell narrower than they are: laid out as wide as the fixed parts
/// need and clipped at the cell's edge, as a column resized narrower than
/// its parts (a resizable column's minimum is 0) shows what fits, with no
/// overflow. The label takes no width of its own ([MzHeaderPartsLabel]),
/// so a cell wide enough for the fixed parts lays out as a plain row and
/// its label ellipsizes.
@internal
class MzHeaderPartsClip extends SingleChildRenderObjectWidget {
  /// Clips [child] to the cell.
  const MzHeaderPartsClip({required Widget super.child, super.key});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMzHeaderPartsClip(Directionality.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderMzHeaderPartsClip).setTextDirection(
      Directionality.of(context),
    );
  }
}

class _RenderMzHeaderPartsClip extends RenderProxyBox {
  _RenderMzHeaderPartsClip(this._textDirection);

  TextDirection _textDirection;
  void setTextDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsPaint();
  }

  final _clip = LayerHandle<ClipRectLayer>();

  /// Where the child starts: an overflowing row keeps its start edge.
  double get _dx => _textDirection == .rtl ? size.width - child!.size.width : 0;

  @override
  void performLayout() {
    final child = this.child;
    if (child == null || !constraints.hasBoundedWidth) {
      super.performLayout();
      return;
    }
    final width = math.max(
      constraints.maxWidth,
      child.getMinIntrinsicWidth(constraints.maxHeight),
    );
    child.layout(
      constraints.copyWith(minWidth: width, maxWidth: width),
      parentUsesSize: true,
    );
    size = constraints.constrain(child.size);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (child.size.width <= size.width) {
      _clip.layer = null;
      context.paintChild(child, offset);
      return;
    }
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (c, o) => c.paintChild(child, o + Offset(_dx, 0)),
      oldLayer: _clip.layer,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(_dx, 0, 0, 1);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      child != null &&
      result.addWithPaintOffset(
        offset: Offset(_dx, 0),
        position: position,
        hitTest: (r, p) => child!.hitTest(r, position: p),
      );

  @override
  Rect? describeApproximatePaintClip(RenderObject child) =>
      this.child!.size.width > size.width ? Offset.zero & size : null;

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }
}

/// A header cell's label in an [MzHeaderPartsClip]: it asks for no
/// width of its own (its minimum intrinsic width is 0), so it shrinks and
/// ellipsizes before the fixed parts clip.
@internal
class MzHeaderPartsLabel extends SingleChildRenderObjectWidget {
  /// The label [child].
  const MzHeaderPartsLabel({required Widget super.child, super.key});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMzHeaderPartsLabel();
}

class _RenderMzHeaderPartsLabel extends RenderProxyBox {
  @override
  double computeMinIntrinsicWidth(double height) => 0;
}

/// The header cell of a sorted or filtered column: its label, the sort
/// indicator (with the key's place when several keys sort) and the filter
/// marker; and of the hovered column with a menu: its label and the
/// [menuButton] at the end; and of a column whose label takes the theme's
/// hovered or focused style (`MzHeaderLabelStyle`) while it is [hovered]
/// or [focused].
///
/// Follows `DataTable`'s heading cell (material/data_table.dart), which
/// puts an arrow beside the label of the sorted column
/// (its private sort arrow). Only sorted or filtered columns and the
/// hovered or focused one build this widget; the other labels stay
/// painted by the header row.
@internal
class MzSortedHeaderCell extends StatelessWidget {
  /// The cell of [column], sorted in [order] (null: not sorted) and
  /// [filtered].
  const MzSortedHeaderCell({
    required this.column,
    required this.order,
    this.filtered = false,
    this.hovered = false,
    this.focused = false,
    this.index,
    this.menuButton,
    this.labelled = false,
    super.key,
  });

  /// Whether the header row's cell node says the label
  /// (`MzHeaderCellWords.label`): the label's own node is left out, so
  /// the cell is one node with its name and its sort state, as the 1.x table's
  /// header cell `Semantics` was.
  final bool labelled;

  /// The column.
  final MzColumn column;

  /// Its sort order, or null when it is not sorted.
  final MzSortOrder? order;

  /// Whether it is filtered (`MzTableFiltering.inputs`): its label takes
  /// the filtered style and the filter marker follows it.
  final bool filtered;

  /// Whether the mouse is on it: its label takes the hovered style.
  final bool hovered;

  /// Whether the keyboard focuses it: its label takes the focused style.
  final bool focused;

  /// Its 1-based place among several sort keys, or null.
  final int? index;

  /// The column menu's button, at the cell's end; null for none.
  final Widget? menuButton;

  @override
  Widget build(BuildContext context) {
    final parts = MzHeaderCellParts.of(
      context,
      column,
      order: order,
      index: index,
      filtered: filtered,
      hovered: hovered,
      focused: focused,
      menuButton: menuButton,
      menuShown: true,
    );
    // The header row's cell node says the label: its own node is left out.
    return (labelled
            ? parts.copyWith(label: ExcludeSemantics(child: parts.label))
            : parts)
        .arrange();
  }
}

/// Builds a header cell from its [parts], or null for the default
/// arrangement ([MzHeaderCellParts.arrange]) (`MzTableHeader.partsBuilder`).
typedef MzHeaderPartsBuilder = Widget? Function(
  BuildContext context,
  MzHeaderCellParts parts,
);

/// Resolves a header cell's alignment from [column] and [cells], projecting
/// inherited data-cell alignment onto vertical center (`y = 0`) so headers
/// never slam against the top or bottom edge when data cells align vertically.
@internal
AlignmentGeometry mzHeaderAlignmentOf(
  MzColumn column,
  MzTableHeaderCellThemeData cells,
) {
  if (column.headerAlignment case final own?) return own;
  if (!(cells.alignsWithCells ?? true)) {
    return AlignmentDirectional.centerStart;
  }
  return switch (column.textAlignment) {
    final AlignmentDirectional a => AlignmentDirectional(a.start, 0),
    final Alignment a => Alignment(a.x, 0),
    final other => other,
  };
}

/// Shared alignment, inner padding, and resolved label style for a header cell
/// ([MzHeaderCellParts.of] and `MzHeaderLabel.resolve`).
@internal
({AlignmentGeometry alignment, EdgeInsetsGeometry padding, TextStyle style})
mzHeaderLabelLook(
  MzTableThemeData theme,
  MzColumn column, {
  MzHeaderCellState state = const MzHeaderCellState(),
  bool inCell = true,
}) {
  final cells = theme.headerCellTheme;
  final cellPad =
      (column.headerStyle ??
              column.cellStyle ??
              theme.headerTheme?.cellStyle ??
              cells.style)
          ?.padding;
  final padding = inCell && cellPad != null
      ? EdgeInsets.zero
      : (inCell ? null : column.headerStyle?.padding) ??
            cells.labelPadding ??
            const EdgeInsets.symmetric(horizontal: 8);
  final alignment = mzHeaderAlignmentOf(column, cells);
  final style = (theme.headerTheme?.textStyle ?? const TextStyle())
      .merge(column.headerStyle?.textStyle?.resolve(const {}))
      .merge(cells.labelStyle?.resolve(state));
  return (alignment: alignment, padding: padding, style: style);
}

/// The parts of a column's header cell, each the widget the default cell
/// shows: its [label], the sort indicator ([sortIcon]), the filter marker
/// ([filterIcon]) and the column menu's [menuButton], with the state they
/// show ([sortOrder], [sortIndex], [filtered]).
///
/// `MzTableHeader.partsBuilder` gets them for every header cell and
/// arranges them in a widget of its own, as `DataTable`'s heading cell
/// puts its arrow beside its label; [arrange] is the default arrangement.
/// To change one part and keep the arrangement, arrange a [copyWith]:
///
/// ```dart
/// MzTableHeader(
///   partsBuilder: (context, parts) => Tooltip(
///     message: parts.column.label,
///     child: parts
///         .copyWith(
///           // A label of the app's that follows the sort, as a
///           // `DataColumn.label` the app builds from its sort.
///           label: Text(
///             parts.column.label,
///             style: TextStyle(
///               fontWeight: parts.sortOrder == null ? null : FontWeight.bold,
///             ),
///           ),
///           // A sort indicator of the app's for this column.
///           sortIcon: switch (parts.sortOrder) {
///             MzSortOrder.ascending => const Icon(Icons.north, size: 16),
///             MzSortOrder.descending => const Icon(Icons.south, size: 16),
///             null => null,
///           },
///         )
///         .arrange(),
///   ),
/// )
/// ```
///
/// The cell around the widget stays the table's: a tap on it sorts, the
/// keys reach it and screen readers hear its label and sort state.
@immutable
final class MzHeaderCellParts {
  /// The parts of [column]'s header cell.
  const MzHeaderCellParts({
    required this.column,
    required this.label,
    required this.sortIconPosition,
    required this.padding,
    required this.alignment,
    this.sortOrder,
    this.sortIndex,
    this.filtered = false,
    this.sortIcon,
    this.filterIcon,
    this.menuButton,
    this.menuShown = false,
  });

  /// The parts the table shows for [column] in [context] (under the
  /// table): its label in the header's text style, the theme's sort
  /// indicator for [order] (with [index] when several keys sort), the
  /// filter marker when [filtered], and [menuButton], shown by
  /// [arrange] while [menuShown] (the mouse is on the column). The label
  /// takes the theme's label styles (`MzHeaderLabelStyle`) for its sort,
  /// its filter, and while it is [hovered] or [focused].
  factory MzHeaderCellParts.of(
    BuildContext context,
    MzColumn column, {
    MzSortOrder? order,
    int? index,
    bool filtered = false,
    bool hovered = false,
    bool focused = false,
    Widget? menuButton,
    bool menuShown = false,
  }) {
    final theme = MzTableScope.of(context).theme;
    final cells = theme.headerCellTheme;
    final look = mzHeaderLabelLook(
      theme,
      column,
      state: MzHeaderCellState(
        order: order,
        filtered: filtered,
        hovered: hovered,
        focused: focused,
      ),
    );
    final label =
        column.headerBuilder?.call(context) ??
        Text(
          column.label,
          maxLines: column.headerMaxLines ?? 1,
          overflow: .ellipsis,
          style: look.style,
        );
    final size = cells.sortIconSize ?? 20;
    var sortIcon = order == null
        ? null
        : MzTableThemeData.icon(
            context,
            order == .ascending ? .sortAscending : .sortDescending,
            size: size,
            color: cells.sortIconColor,
          );
    if ((sortIcon, index) case (final sort?, final index?)) {
      sortIcon = Row(
        mainAxisSize: .min,
        children: [
          sort,
          ExcludeSemantics(
            child: Text(
              '$index',
              style: TextStyle(
                fontSize: size * 0.55,
                color: cells.sortIconColor,
              ),
            ),
          ),
        ],
      );
    }
    return MzHeaderCellParts(
      column: column,
      label: label,
      sortOrder: order,
      sortIndex: order == null ? null : index,
      filtered: filtered,
      sortIcon: sortIcon,
      filterIcon: filtered
          ? MzTableThemeData.icon(
              context,
              .filter,
              size: cells.filterIconSize ?? 14,
              color: cells.sortIconColor,
            )
          : null,
      menuButton: menuButton,
      menuShown: menuShown && menuButton != null,
      sortIconPosition:
          column.sortIconPosition ?? cells.sortIconPosition ?? .end,
      padding: look.padding,
      alignment: look.alignment,
    );
  }

  /// The column.
  final MzColumn column;

  /// The label: the column's `headerBuilder`, else its title in the
  /// header's text style (the sorted and filtered styles included).
  final Widget label;

  /// The column's sort order, or null when it is not sorted.
  final MzSortOrder? sortOrder;

  /// Its 1-based place among several sort keys, or null.
  final int? sortIndex;

  /// Whether the column is filtered.
  final bool filtered;

  /// The sort indicator (with [sortIndex] when several keys sort), or
  /// null when the column is not sorted.
  final Widget? sortIcon;

  /// The filter marker, or null when the column is not filtered.
  final Widget? filterIcon;

  /// The column menu's button (it opens the menu), or null for a column
  /// without a menu.
  final Widget? menuButton;

  /// Whether the default cell shows [menuButton] now: the mouse is on the
  /// column.
  final bool menuShown;

  /// Where the default cell puts [sortIcon] (the column's, else the
  /// theme's).
  final MzSortIconPosition sortIconPosition;

  /// The cell's padding around its parts.
  final EdgeInsetsGeometry padding;

  /// Where the label sits in its space.
  final AlignmentGeometry alignment;

  /// These parts with the given ones replaced; the state they show
  /// ([column], [sortOrder], [sortIndex], [filtered], [menuShown]) stays
  /// the cell's.
  MzHeaderCellParts copyWith({
    Widget? label,
    Widget? sortIcon,
    Widget? filterIcon,
    Widget? menuButton,
    MzSortIconPosition? sortIconPosition,
    EdgeInsetsGeometry? padding,
    AlignmentGeometry? alignment,
  }) => MzHeaderCellParts(
    column: column,
    label: label ?? this.label,
    sortOrder: sortOrder,
    sortIndex: sortIndex,
    filtered: filtered,
    sortIcon: sortIcon ?? this.sortIcon,
    filterIcon: filterIcon ?? this.filterIcon,
    menuButton: menuButton ?? this.menuButton,
    menuShown: menuShown,
    sortIconPosition: sortIconPosition ?? this.sortIconPosition,
    padding: padding ?? this.padding,
    alignment: alignment ?? this.alignment,
  );

  /// The default cell: [label], [sortIcon] at [sortIconPosition] and
  /// [filterIcon] after it, and [menuButton] at the end while it is
  /// [menuShown] (always with [showMenuButton]). A cell narrower than its
  /// parts clips them.
  Widget arrange({bool showMenuButton = false}) {
    final menu = menuShown || showMenuButton ? menuButton : null;
    final sort = sortIcon;
    return Padding(
      padding: padding,
      child: MzHeaderPartsClip(
        child: Row(
          children: [
            if (sort != null && sortIconPosition == .start) sort,
            if (sort != null && sortIconPosition == .afterLabel)
              Expanded(
                child: Align(
                  alignment: alignment,
                  child: Row(
                    mainAxisSize: .min,
                    children: [
                      Flexible(child: MzHeaderPartsLabel(child: label)),
                      sort,
                    ],
                  ),
                ),
              )
            else
              Expanded(
                child: MzHeaderPartsLabel(
                  child: Align(alignment: alignment, child: label),
                ),
              ),
            if (sort != null && sortIconPosition == .end) sort,
            ?filterIcon,
            ?menu,
          ],
        ),
      ),
    );
  }

  @override
  String toString() =>
      'MzHeaderCellParts(${column.id}, $sortOrder, $sortIndex, '
      '${filtered ? 'filtered' : 'not filtered'})';
}
