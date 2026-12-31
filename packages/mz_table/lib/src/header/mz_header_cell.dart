/// @docImport 'package:mz_table/src/filtering/mz_table_filtering.dart';
/// @docImport 'package:mz_table/src/header/mz_table_header.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/sorting/mz_table_sorting.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;

// The looks of a header cell that the theme sets
// ([MzTableHeaderCellThemeData]): the band layout, the sort indicator's
// place and the label styles by column state.

/// Strategy for laying out [MzColumnGroup] bands above the leaf header row.
///
/// Configured via [MzTableHeaderCellThemeData.bandLayout].
enum MzBandLayout {
  /// Places each group depth in its own horizontal band aligned to the top.
  ///
  /// Columns nested at shallower depths leave the unused bands between their
  /// parent group and leaf header blank, and each band draws a full-width
  /// horizontal divider. This is the default layout.
  levels,

  /// Expands shallower groups and ungrouped leaf headers upward to fill unused
  /// band rows.
  ///
  /// A leaf column without enclosing groups spans the full header height. Each
  /// group cell draws its own bottom divider, and vertical column dividers stop
  /// at cell boundaries so every group and subgroup forms a self-contained box.
  spanned,
}

/// Horizontal placement of the sort indicator within a header cell.
///
/// Configured globally via [MzTableHeaderCellThemeData.sortIconPosition] or per
/// column via [MzColumn.sortIconPosition].
enum MzSortIconPosition {
  /// Places the sort indicator at the trailing edge of the header cell, after
  /// the label's allocated space.
  ///
  /// This is the default position.
  end,

  /// Places the sort indicator immediately after the label text, leaving the
  /// filter marker and menu button at the trailing edge.
  afterLabel,

  /// Places the sort indicator at the leading edge of the header cell, before
  /// the label.
  start,
}

/// Text style overrides applied to default header labels based on column state.
///
/// Configured via [MzTableHeaderCellThemeData.labelStyle]. Each non-null style
/// whose state holds in [MzHeaderCellState] is merged over
/// [MzTableThemeData.headerTheme]'s [MzTableRowThemeData.textStyle] in
/// increasing precedence order: [filtered], [sorted], [hovered], and [focused].
///
/// ```dart
/// const MzHeaderLabelStyle(
///   sorted: TextStyle(fontWeight: FontWeight.w600),
///   filtered: TextStyle(fontStyle: FontStyle.italic),
/// )
/// ```
///
/// See also:
///
///  * [MzHeaderCellState], the state snapshot passed to [resolve].
///  * [MzTableHeaderCellThemeData.labelStyle], where this style is configured.
@immutable
class MzHeaderLabelStyle with Diagnosticable {
  /// Creates an [MzHeaderLabelStyle] with optional per-state [TextStyle]
  /// overrides.
  const MzHeaderLabelStyle({
    this.sorted,
    this.filtered,
    this.hovered,
    this.focused,
  });

  /// The text style override applied when [MzHeaderCellState.sorted] is `true`.
  final TextStyle? sorted;

  /// The text style override applied when [MzHeaderCellState.filtered] is
  /// `true`.
  final TextStyle? filtered;

  /// The text style override applied when [MzHeaderCellState.hovered] is
  /// `true`.
  final TextStyle? hovered;

  /// The text style override applied when [MzHeaderCellState.focused] is
  /// `true`.
  final TextStyle? focused;

  /// Resolves the merged [TextStyle] for [state], or returns `null` when no
  /// matching style is set.
  ///
  /// Active styles merge in the order [filtered], [sorted], [hovered],
  /// [focused], so later styles override earlier properties.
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

  /// Returns a new [MzHeaderLabelStyle] with non-null properties from [other]
  /// merged over this style.
  ///
  /// Returns `this` when [other] is `null`.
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

  /// Returns a copy of this [MzHeaderLabelStyle] with the specified fields
  /// replaced.
  ///
  /// Pass `null` explicitly for any field to clear it; omit it to preserve the
  /// existing value.
  MzHeaderLabelStyle copyWith({
    Object? sorted = _unset,
    Object? filtered = _unset,
    Object? hovered = _unset,
    Object? focused = _unset,
  }) => MzHeaderLabelStyle(
    sorted: _opt(sorted, this.sorted),
    filtered: _opt(filtered, this.filtered),
    hovered: _opt(hovered, this.hovered),
    focused: _opt(focused, this.focused),
  );

  /// Linearly interpolates between two [MzHeaderLabelStyle] objects [a] and
  /// [b] at fraction [t] using [TextStyle.lerp].
  ///
  /// Returns [a] when `identical(a, b)` or [t] equals `0`, and returns [b]
  /// when [t] equals `1`.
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

/// Snapshot of a leaf header cell's interactive and data states used by
/// [MzHeaderLabelStyle.resolve].
@immutable
class MzHeaderCellState {
  /// Creates an [MzHeaderCellState].
  const MzHeaderCellState({
    this.order,
    this.filtered = false,
    this.hovered = false,
    this.focused = false,
  });

  /// The column's active sort order, or `null` when unsorted.
  final MzSortOrder? order;

  /// Whether the column currently has a non-null [order].
  bool get sorted => order != null;

  /// Whether the column currently has an active filter.
  ///
  /// Defaults to `false`.
  final bool filtered;

  /// Whether a pointer is currently hovering over the header cell.
  ///
  /// Defaults to `false`.
  final bool hovered;

  /// Whether the header cell currently has keyboard focus.
  ///
  /// Defaults to `false`.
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

/// Clips an overflowing header row of fixed icons and an [MzHeaderPartsLabel]
/// to the header cell width without triggering layout overflow errors.
@internal
class MzHeaderPartsClip extends SingleChildRenderObjectWidget {
  /// Creates an [MzHeaderPartsClip] wrapping [child].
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

  // Horizontal paint offset keeping the child's start edge visible on overflow.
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

/// Wrapper inside [MzHeaderPartsClip] that reports a zero minimum intrinsic
/// width so the label ellipsizes before fixed header icons clip.
@internal
class MzHeaderPartsLabel extends SingleChildRenderObjectWidget {
  /// Creates an [MzHeaderPartsLabel] wrapping [child].
  const MzHeaderPartsLabel({required Widget super.child, super.key});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMzHeaderPartsLabel();
}

class _RenderMzHeaderPartsLabel extends RenderProxyBox {
  @override
  double computeMinIntrinsicWidth(double height) => 0;
}

/// Default widget-backed header cell mounted only for columns that are sorted,
/// filtered, hovered, focused, or displaying a [menuButton].
///
/// Unadorned columns remain painted directly by the header row without
/// mounting this widget.
@internal
class MzSortedHeaderCell extends StatelessWidget {
  /// Creates an [MzSortedHeaderCell] for [column].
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

  /// Whether the enclosing header row already exposes the column label through
  /// semantics, in which case the inner label is wrapped in [ExcludeSemantics].
  final bool labelled;

  /// The leaf column represented by this header cell.
  final MzColumn column;

  /// The column's active sort order, or `null` when unsorted.
  final MzSortOrder? order;

  /// Whether the column currently has an active filter in
  /// [MzTableFiltering.inputs].
  final bool filtered;

  /// Whether a pointer is hovering over this header cell.
  final bool hovered;

  /// Whether this header cell has keyboard focus.
  final bool focused;

  /// The 1-based multi-sort priority index, or `null` when not applicable.
  final int? index;

  /// Optional column menu trigger widget placed at the trailing edge.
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

/// Signature for a builder ([MzTableHeader.partsBuilder]) that arranges a
/// header cell's standard [parts] into a custom widget.
///
/// Returning `null` falls back to [MzHeaderCellParts.arrange].
typedef MzHeaderPartsBuilder = Widget? Function(
  BuildContext context,
  MzHeaderCellParts parts,
);

/// The style of [column]'s header cell: its own, else that of [theme].
@internal
MzCellStyle? mzHeaderStyleOf(MzColumn column, MzTableThemeData theme) =>
    column.headerStyle ??
    column.cellStyle ??
    theme.headerTheme?.cellStyle ??
    theme.headerCellTheme.style;

/// Resolves a header cell's alignment from [column] and [theme], projecting
/// inherited data-cell alignment onto vertical center (`y = 0`).
@internal
AlignmentGeometry mzHeaderAlignmentOf(MzColumn column, MzTableThemeData theme) {
  if (column.headerAlignment case final own?) return own;
  if (column.cellStyle == null) {
    if (mzHeaderStyleOf(column, theme)?.alignment case final all?) return all;
  }
  if (!(theme.headerCellTheme.alignsWithCells ?? true)) {
    return AlignmentDirectional.centerStart;
  }
  return switch (column.textAlignment) {
    final AlignmentDirectional a => AlignmentDirectional(a.start, 0),
    final Alignment a => Alignment(a.x, 0),
    final other => other,
  };
}

/// Resolves shared alignment, inner padding, and merged text style for a
/// header cell label.
@internal
({AlignmentGeometry alignment, EdgeInsetsGeometry padding, TextStyle style})
mzHeaderLabelLook(
  MzTableThemeData theme,
  MzColumn column, {
  MzHeaderCellState state = const MzHeaderCellState(),
  bool inCell = true,
}) {
  final cells = theme.headerCellTheme;
  final cellPad = mzHeaderStyleOf(column, theme)?.padding;
  final padding = inCell && cellPad != null
      ? EdgeInsets.zero
      : (inCell ? null : column.headerStyle?.padding) ??
            cells.labelPadding ??
            const EdgeInsets.symmetric(horizontal: 8);
  final alignment = mzHeaderAlignmentOf(column, theme);
  final style = (theme.headerTheme?.textStyle ?? const TextStyle())
      .merge(column.headerStyle?.textStyle?.resolve(const {}))
      .merge(cells.labelStyle?.resolve(state));
  return (alignment: alignment, padding: padding, style: style);
}

/// The composable widgets and state that make up a column's default header
/// cell.
///
/// Passed to [MzTableHeader.partsBuilder] so applications can customize,
/// reorder, or wrap individual parts ([label], [sortIcon], [filterIcon], and
/// [menuButton]) while retaining the table's tap-to-sort handling, keyboard
/// navigation, and header semantics. Calling [arrange] on a [copyWith] copy
/// replaces one or more parts while preserving the standard row layout.
///
/// ```dart
/// MzTableHeader(
///   partsBuilder: (context, parts) => parts
///       .copyWith(
///         label: Text(
///           parts.column.label,
///           style: TextStyle(
///             fontWeight: parts.sortOrder == null
///                 ? FontWeight.normal
///                 : FontWeight.bold,
///           ),
///         ),
///         sortIcon: switch (parts.sortOrder) {
///           MzSortOrder.ascending => const Text('▲'),
///           MzSortOrder.descending => const Text('▼'),
///           null => null,
///         },
///       )
///       .arrange(),
/// )
/// ```
///
/// See also:
///
///  * [MzTableHeader.partsBuilder], which receives an [MzHeaderCellParts]
///    instance for each header cell.
///  * [MzHeaderLabelStyle], which themes the default label text style by state.
@immutable
final class MzHeaderCellParts {
  /// Creates an [MzHeaderCellParts] snapshot for [column].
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

  /// Creates the default [MzHeaderCellParts] for [column] resolved against the
  /// ambient [MzTableThemeData] in [context].
  ///
  /// Builds [label] from [MzColumn.headerBuilder] or a styled [Text] widget
  /// applying [MzHeaderLabelStyle] for [order], [filtered], [hovered], and
  /// [focused]. Constructs themed [sortIcon] (including [index] when non-null)
  /// and [filterIcon] widgets as needed, and sets [menuShown] to
  /// `menuShown && menuButton != null`.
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

  /// The column represented by this header cell.
  final MzColumn column;

  /// The label widget built from [MzColumn.headerBuilder] or a styled [Text]
  /// widget displaying [MzColumn.label].
  final Widget label;

  /// The column's active sort order, or `null` when unsorted.
  final MzSortOrder? sortOrder;

  /// The 1-based priority index when multiple columns are sorted, or `null`.
  final int? sortIndex;

  /// Whether the column currently has an active filter.
  ///
  /// Defaults to `false`.
  final bool filtered;

  /// The themed sort indicator widget (including [sortIndex] when multi-sorted)
  /// or `null` when unsorted.
  final Widget? sortIcon;

  /// The themed filter indicator widget, or `null` when not filtered.
  final Widget? filterIcon;

  /// The button widget that opens the column menu, or `null` if the column has
  /// no menu.
  final Widget? menuButton;

  /// Whether [arrange] shows [menuButton] by default (for example while the
  /// column header is hovered).
  ///
  /// Defaults to `false`.
  final bool menuShown;

  /// The resolved placement for [sortIcon], taken from
  /// [MzColumn.sortIconPosition], [MzTableHeaderCellThemeData.sortIconPosition]
  /// or [MzSortIconPosition.end].
  final MzSortIconPosition sortIconPosition;

  /// The inner padding surrounding the arranged header parts.
  final EdgeInsetsGeometry padding;

  /// The alignment of [label] within its available space.
  final AlignmentGeometry alignment;

  /// Returns a copy of these parts with the specified widgets or layout
  /// properties replaced.
  ///
  /// State properties ([column], [sortOrder], [sortIndex], [filtered], and
  /// [menuShown]) are preserved from this instance. Pass `null` explicitly for
  /// [sortIcon], [filterIcon], or [menuButton] to omit them; omit the
  /// parameter to keep the existing widget.
  MzHeaderCellParts copyWith({
    Widget? label,
    Object? sortIcon = _unset,
    Object? filterIcon = _unset,
    Object? menuButton = _unset,
    MzSortIconPosition? sortIconPosition,
    EdgeInsetsGeometry? padding,
    AlignmentGeometry? alignment,
  }) => MzHeaderCellParts(
    column: column,
    label: label ?? this.label,
    sortOrder: sortOrder,
    sortIndex: sortIndex,
    filtered: filtered,
    sortIcon: _opt(sortIcon, this.sortIcon),
    filterIcon: _opt(filterIcon, this.filterIcon),
    menuButton: _opt(menuButton, this.menuButton),
    menuShown: menuShown,
    sortIconPosition: sortIconPosition ?? this.sortIconPosition,
    padding: padding ?? this.padding,
    alignment: alignment ?? this.alignment,
  );

  /// Arranges [label], [sortIcon], [filterIcon], and [menuButton] into the
  /// default header cell widget.
  ///
  /// Places [sortIcon] according to [sortIconPosition], followed by
  /// [filterIcon] and [menuButton] at the trailing edge. Includes [menuButton]
  /// when [menuShown] or [showMenuButton] is `true`. Clips overflowing parts
  /// cleanly when the column is narrower than its fixed indicators.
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
