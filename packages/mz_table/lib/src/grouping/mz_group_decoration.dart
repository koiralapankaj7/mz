/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzSectionDecoration, MzSectionSpacing;
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/theme/mz_table_border.dart';

// ============================================================================
// Group decoration: a rail, an inset card or a tint around a group's rows
// ============================================================================
//
// MzTableGrouping.decoration resolves one MzGroupDecoration per group.
// The decoration is painted by the table's sliver behind the group's rows (one
// cached painter per visible group, no widget per group or row), so the
// painted row path stays as fast as without it. Rows inside a decorated
// group can inset their own paint (MzGroupDecoration.rowInset) to sit
// inside a narrower card.

/// Signature for callbacks passed to [MzTableGrouping.decoration] that resolve
/// an [MzGroupDecoration] for [group].
///
/// Returning `null` leaves [group] undecorated.
typedef MzGroupDecorationBuilder = MzGroupDecoration? Function(
  MzTableGroup group,
);

/// Signature for callbacks passed to [MzTableGrouping.spacing] that resolve
/// spacing around [group].
///
/// Returning `null` adds no extra spacing around [group].
typedef MzGroupSpacingBuilder = MzSectionSpacing? Function(MzTableGroup group);

/// Visual decoration painted around a group's rows in an [MzTable] or
/// [MzSliverTable].
///
/// Combines a section [decoration] painted behind the group (spanning from its
/// group header row, or the row below when [includeGroupRow] is `false`,
/// through its last row, including nested groups) with optional [rowInset] and
/// [rowRadius] geometry applied to the rows' own painted layers.
///
/// Horizontally, the decorated area spans the table's visible viewport width
/// shrunk by [margin] (which does not shift rows; layout gaps are configured
/// through [MzTableGrouping.spacing]). The decoration stays fixed to the
/// viewport rather than scrolling horizontally with columns, and pinned columns
/// paint above it. Nested groups paint over their enclosing parent groups.
///
/// Rows retain their column layout. With [rowInset], row fills, borders,
/// dividers, and selection, hover, and focus overlays stay inside the inset
/// bounds so a rail, gutter, or card edge remains visible alongside them; cell
/// content itself does not shift, so leading column padding or a dedicated
/// leading column can be used to clear wide insets.
///
/// ```dart
/// MzTableGrouping(
///   decoration: (group) => group.depth == 0
///       ? MzGroupDecoration.card(color: const Color(0xFFF5F7FA))
///       : MzGroupDecoration.rail(
///           color: const Color(0xFF1976D2),
///           indent: 12.0,
///         ),
/// )
/// ```
///
/// See also:
///
///  * [MzTableGrouping.decoration], where this decoration is returned per
///    group.
///  * [MzSectionDecoration], the underlying sliver section decoration.
@immutable
class MzGroupDecoration with Diagnosticable {
  /// Creates an [MzGroupDecoration].
  const MzGroupDecoration({
    this.decoration,
    this.margin = EdgeInsets.zero,
    this.includeGroupRow = true,
    this.rowInset,
    this.followsDrag = true,
    this.followsPin = false,
    this.rowRadius,
    this.lineUnderGroupRow = true,
    this.borderOnTop = true,
    this.clipBehavior,
  });

  /// Creates an [MzGroupDecoration] painting a vertical accent rail along the
  /// group's start edge.
  ///
  /// Draws a directional start border of [color] and thickness [width]
  /// (defaulting to `3.0`) offset by [indent] (defaulting to `0.0`) from the
  /// table's start edge. Stepping [indent] by [MzTableGroup.depth] nests rails
  /// cleanly. Supplying [rowInset] keeps row fills and highlights clear of the
  /// rail.
  factory MzGroupDecoration.rail({
    required Color color,
    double width = 3,
    double indent = 0,
    bool includeGroupRow = true,
    EdgeInsetsGeometry? rowInset,
    bool followsDrag = true,
    bool followsPin = false,
    bool borderOnTop = true,
  }) => MzGroupDecoration(
    decoration: BoxDecoration(
      border: BorderDirectional(
        start: BorderSide(color: color, width: width),
      ),
    ),
    margin: EdgeInsetsDirectional.only(start: indent),
    includeGroupRow: includeGroupRow,
    rowInset: rowInset,
    followsDrag: followsDrag,
    followsPin: followsPin,
    borderOnTop: borderOnTop,
  );

  /// Creates an [MzGroupDecoration] framing a group's rows inside a rounded
  /// card.
  ///
  /// Defaults to [includeGroupRow] as `false`, [borderRadius] of `8.0`,
  /// horizontal [margin] of `8.0`, [insetRows] as `true`, and [clipRows] as
  /// `true`. When [insetRows] is `true`, [rowInset] matches [margin] and
  /// [rowRadius] matches [borderRadius] (provided [clipRows] is also `true`).
  /// When [clipRows] is `false`, [clipBehavior] is set to [Clip.none]. Setting
  /// [lineUnderGroupRow] to `false` lets the card's top border act as the sole
  /// divider beneath the group header row.
  factory MzGroupDecoration.card({
    Color? color,
    BorderSide? side,
    BorderRadiusGeometry borderRadius = const BorderRadius.all(
      Radius.circular(8),
    ),
    List<BoxShadow>? shadows,
    EdgeInsetsGeometry margin = const EdgeInsets.symmetric(horizontal: 8),
    bool includeGroupRow = false,
    bool insetRows = true,
    bool clipRows = true,
    bool lineUnderGroupRow = true,
    bool followsDrag = true,
    bool followsPin = false,
    bool borderOnTop = true,
  }) => MzGroupDecoration(
    decoration: BoxDecoration(
      color: color,
      border: side == null ? null : Border.fromBorderSide(side),
      borderRadius: borderRadius,
      boxShadow: shadows,
    ),
    margin: margin,
    includeGroupRow: includeGroupRow,
    rowInset: insetRows ? margin : null,
    rowRadius: insetRows && clipRows ? borderRadius : null,
    lineUnderGroupRow: lineUnderGroupRow,
    followsDrag: followsDrag,
    followsPin: followsPin,
    borderOnTop: borderOnTop,
    clipBehavior: clipRows ? null : Clip.none,
  );

  /// Creates an [MzGroupDecoration] painting a solid start-edge gutter band of
  /// [color] and [width] (defaulting to `40.0`), offset by [indent] (defaulting
  /// to `0.0`), with an optional inner-edge [side] border (defaulting to
  /// [BorderSide.none]).
  ///
  /// When [width] is at least as wide as a group header's start padding plus
  /// its expand toggle (the default `40.0` fits a depth-0 toggle), the toggle
  /// sits visually inside the gutter. When [insetRows] is `true` (the default),
  /// [rowInset] starts at `indent + width` so row fills and highlights begin
  /// after the gutter; cell content does not move automatically.
  factory MzGroupDecoration.gutter({
    required Color color,
    double width = 40,
    double indent = 0,
    BorderSide side = BorderSide.none,
    bool includeGroupRow = true,
    bool insetRows = true,
    bool followsDrag = true,
    bool followsPin = false,
  }) => MzGroupDecoration(
    decoration: _MzGutterDecoration(color: color, width: width, side: side),
    margin: EdgeInsetsDirectional.only(start: indent),
    includeGroupRow: includeGroupRow,
    rowInset: insetRows
        ? EdgeInsetsDirectional.only(start: indent + width)
        : null,
    followsDrag: followsDrag,
    followsPin: followsPin,
  );

  /// The [Decoration] painted behind the group, typically a [BoxDecoration].
  ///
  /// When `null`, no section background or border is painted, allowing a
  /// decoration to configure [rowInset] alone.
  final Decoration? decoration;

  /// Insets shrinking the decorated region from the group's vertical bounds and
  /// the table's visible horizontal bounds.
  ///
  /// Defaults to [EdgeInsets.zero]. Directional insets resolve against the
  /// table's [TextDirection]; negative values expand the decorated region.
  final EdgeInsetsGeometry margin;

  /// Whether the decorated region begins at the group header row rather than
  /// the first row beneath it.
  ///
  /// Defaults to `true` (or `false` for [MzGroupDecoration.card]).
  final bool includeGroupRow;

  /// Horizontal inset applied to each member row's own painted layers (row
  /// decoration, divider line, selection, hover, and focus highlights).
  ///
  /// Only horizontal (`start`/`end` or `left`/`right`) components apply. Nested
  /// groups override their parent's inset when non-null and inherit it
  /// otherwise; the group header row receives this inset when [includeGroupRow]
  /// is `true` and its parent's inset otherwise. Detail panels and
  /// [MzTableRowKind.custom] rows are padded by this inset. When `null`, rows
  /// extend edge to edge (or inherit the parent group's inset).
  final EdgeInsetsGeometry? rowInset;

  /// Whether the decorated region tracks displaced rows during a row drag
  /// reorder so cards and rails do not intersect moved rows.
  ///
  /// Defaults to `true`, which repaints the row sliver on each drag animation
  /// frame. Setting this to `false` keeps the decoration at resting row
  /// positions mid-drag for minimal drag repaint work.
  final bool followsDrag;

  /// Whether the decoration's leading and trailing edges track the group's
  /// pinned header and footer so rounded corners and borders remain visible
  /// while body rows scroll inside.
  ///
  /// Defaults to `false`. Forwarded to [MzSectionDecoration.followsPin].
  final bool followsPin;

  /// Corner radius applied to the first row's top corners and the last row's
  /// bottom corners inside [rowInset] so row fills, hover states, and lines
  /// conform to rounded group decorations.
  ///
  /// When `null` (the default), rows paint with square corners.
  final BorderRadiusGeometry? rowRadius;

  /// Whether the group header row keeps the table's horizontal row border
  /// ([MzTableBorder.row]) when followed by child rows.
  ///
  /// Defaults to `true`. Setting this to `false` omits the line for expanded
  /// non-empty groups so a card's top border serves as the divider; collapsed
  /// and empty groups always retain their row line.
  final bool lineUnderGroupRow;

  /// Whether a [BoxDecoration]'s border paints above the group's rows so
  /// selection or hover fills do not cover it.
  ///
  /// Defaults to `true`; background fills and shadows remain behind the rows.
  /// When `false`, the entire decoration paints behind the rows. Forwarded to
  /// [MzSectionDecoration.borderOnTop].
  final bool borderOnTop;

  /// Clipping behavior applied to rows inside this group against
  /// [decoration]'s bounds and rounded corners.
  ///
  /// Forwarded to [MzSectionDecoration.clipBehavior].
  final Clip? clipBehavior;

  /// Converts this group decoration into an [MzSectionDecoration], or `null`
  /// when [decoration] is `null`.
  ///
  /// When [openBottom] is `true`, squares bottom corners in [direction] and
  /// extends the bottom margin past the bottom border so a continuing
  /// [followsPin] card does not close mid-group.
  @internal
  MzSectionDecoration? sectionFor({
    bool openBottom = false,
    TextDirection direction = TextDirection.ltr,
  }) {
    final dec = decoration;
    if (dec == null) return null;
    var (nextDec, nextMargin) = (dec, margin);
    if (openBottom && dec is BoxDecoration) {
      if (dec.borderRadius?.resolve(direction) case final r?
          when r.bottomLeft != .zero || r.bottomRight != .zero) {
        nextDec = dec.copyWith(
          borderRadius: .only(topLeft: r.topLeft, topRight: r.topRight),
        );
      }
      if (dec.border?.bottom.width case final bw? when bw > 0) {
        final m = margin.resolve(direction);
        nextMargin = .fromLTRB(m.left, m.top, m.right, -bw);
      }
    }
    return MzSectionDecoration(
      decoration: nextDec,
      margin: nextMargin,
      includeHeader: includeGroupRow,
      followsDrag: followsDrag,
      followsPin: followsPin,
      borderOnTop: borderOnTop,
      clipBehavior: clipBehavior,
    );
  }

  /// The default [MzSectionDecoration] for this group, or `null` when
  /// [decoration] is `null`.
  @internal
  MzSectionDecoration? get section => sectionFor();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    for (final (n, v, d) in [
      ('decoration', decoration, null),
      ('margin', margin, EdgeInsets.zero),
      ('rowInset', rowInset, null),
      ('rowRadius', rowRadius, null),
    ]) {
      properties.add(DiagnosticsProperty(n, v, defaultValue: d));
    }
    properties.add(
      EnumProperty<Clip>('clipBehavior', clipBehavior, defaultValue: null),
    );
    for (final (n, v, t, f) in [
      ('includeGroupRow', includeGroupRow, null, 'group row outside'),
      ('followsDrag', followsDrag, null, 'stays'),
      ('followsPin', followsPin, 'follows pin', null),
      ('lineUnderGroupRow', lineUnderGroupRow, null, 'no line under group row'),
      ('borderOnTop', borderOnTop, null, 'border under rows'),
    ]) {
      properties.add(FlagProperty(n, value: v, ifTrue: t, ifFalse: f));
    }
  }

  Object get _fields => (
    decoration,
    margin,
    includeGroupRow,
    rowInset,
    followsDrag,
    followsPin,
    rowRadius,
    lineUnderGroupRow,
    borderOnTop,
    clipBehavior,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzGroupDecoration && other._fields == _fields);

  @override
  int get hashCode => _fields.hashCode;
}

// A solid band along the start edge of the painted rect with an optional inner
// BorderSide, backing MzGroupDecoration.gutter.
@immutable
class _MzGutterDecoration extends Decoration {
  const _MzGutterDecoration({
    required this.color,
    required this.width,
    required this.side,
  });

  final Color color;
  final double width;
  final BorderSide side;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _MzGutterPainter(this);

  @override
  bool operator ==(Object other) =>
      other is _MzGutterDecoration &&
      other.color == color &&
      other.width == width &&
      other.side == side;

  @override
  int get hashCode => Object.hash(color, width, side);
}

class _MzGutterPainter extends BoxPainter {
  _MzGutterPainter(this.decoration);

  final _MzGutterDecoration decoration;
  final Paint _fill = Paint();

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    final w = decoration.width;
    if (size == null || size.isEmpty || !w.isFinite || w <= 0) return;
    final rtl = configuration.textDirection == .rtl;
    final band = math.min(w, size.width);
    final left = rtl ? offset.dx + size.width - band : offset.dx;
    canvas.drawRect(
      .fromLTWH(left, offset.dy, band, size.height),
      _fill..color = decoration.color,
    );
    final side = decoration.side;
    if (side.style == .none || !side.width.isFinite || side.width <= 0) return;
    final sw = math.min(side.width, band);
    final x = rtl ? left : left + band - sw;
    canvas.drawRect(
      .fromLTWH(x, offset.dy, sw, size.height),
      _fill..color = side.color,
    );
  }
}
