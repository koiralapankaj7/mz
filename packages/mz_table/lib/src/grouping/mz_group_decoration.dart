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
// [MzTableGrouping.decoration] resolves one [MzGroupDecoration] per group.
// The decoration is painted by the table's sliver behind the group's rows (one
// cached painter per visible group, no widget per group or row), so the
// painted row path stays as fast as without it. Rows inside a decorated
// group can inset their own paint ([MzGroupDecoration.rowInset]) to sit
// inside a narrower card.

/// Decides how each group of an [MzTable] is decorated
/// (`MzTableGrouping.decoration`); null leaves the group plain.
typedef MzGroupDecorationBuilder = MzGroupDecoration? Function(
  MzTableGroup group,
);

/// Decides the empty space around each group of an [MzTable]
/// (`MzTableGrouping.spacing`); null adds none.
typedef MzGroupSpacingBuilder = MzSectionSpacing? Function(MzTableGroup group);

/// How one group of an [MzTable] is decorated: a [decoration] painted
/// behind the group (its group row and every row in it, nested groups
/// included), and a [rowInset] for the rows' own paint.
///
/// The decorated area spans the group along the rows, from its group row
/// (or the row below, without [includeGroupRow]) through its last row, and
/// the table's visible width across, shrunk by [margin] (which does not
/// move rows; `MzTableGrouping.spacing` does). It is fixed to the
/// table's viewport: it does not scroll horizontally with the columns, and
/// pinned columns lie over it. Nested groups paint over their parents.
///
/// Rows keep their layout. With [rowInset] the rows' fills, borders, row
/// lines and selection, hover and focus layers stay inside the card, so a
/// rail or the card's edge shows beside them; cell content does not move,
/// so give the leading column room (padding, or a narrow leading column)
/// when the inset is wide.
///
/// ```dart
/// grouping: MzTableGrouping(
///   decoration: (group) => group.depth == 0
///       ? MzGroupDecoration.card(color: Colors.blueGrey.shade50)
///       : MzGroupDecoration.rail(color: Colors.blue, indent: 12),
/// ),
/// ```
@immutable
class MzGroupDecoration with Diagnosticable {
  /// Creates a group decoration.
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

  /// A rail: a [width] line of [color] down the group's start edge, [indent]
  /// from the table's start (indent nested groups by their depth), from
  /// the group row (or the row below, without [includeGroupRow]) to the
  /// group's last row. [rowInset] keeps the rows' own paint off the rail.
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

  /// An inset card: the group's rows sit in a rounded card [margin] inside
  /// the table, under the group row (or around it too, with
  /// [includeGroupRow]). The rows' own paint stays inside the card unless
  /// [insetRows] is false, and with [clipRows] (default) the first and
  /// last rows' fills and lines follow the card's rounded corners. False
  /// [lineUnderGroupRow] leaves the card's top edge as the only line under
  /// the group row.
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

  /// A gutter: a [width] band of [color] down the group's start edge,
  /// [indent] from the table's start, from the group row (or the row
  /// below, without [includeGroupRow]) to the group's last row, with an
  /// optional [side] line along its inner edge. The group row's expand
  /// marker sits in it when the gutter is at least as wide as the label's
  /// start padding plus the marker (the default 40 fits a depth-0 marker).
  /// Rows' own paint (fills, lines, selection) starts after the gutter
  /// unless [insetRows] is false; cell content does not move, so give the
  /// first column room (a leading column of [width], or start padding).
  ///
  /// A tablet layout's grey gutter with the chevron in it is
  /// `MzGroupDecoration.gutter(color: Colors.grey.shade200)`; nested
  /// groups can step their [indent] by depth.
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

  /// What to paint behind the group, typically a [BoxDecoration] (colour,
  /// rounded corners, border or a single directional side, gradient,
  /// shadows); nothing when null (a decoration with only a [rowInset]).
  final Decoration? decoration;

  /// Insets of the decorated area from the group's rows and the table's
  /// visible width. Directional insets follow the table's text direction.
  /// Negative values extend it.
  final EdgeInsetsGeometry margin;

  /// Whether the decoration starts at the group row (default) or at the
  /// row below it, for a group row that heads a card of rows.
  final bool includeGroupRow;

  /// Insets the own paint of every row in the group (row decoration, row
  /// line, selection, hover and focus layers) from the table's edges; only
  /// its start and end (left and right) apply. Rows of a nested group take
  /// that group's inset when it sets one, else this one; the group row
  /// takes this inset with [includeGroupRow], else its parent group's.
  /// Detail panels and custom rows (`MzTableRowKind.custom`) are padded
  /// by it. Null leaves rows edge to edge (or at the parent's inset).
  final EdgeInsetsGeometry? rowInset;

  /// Whether the decoration follows the group's rows while a row drag
  /// displaces them (default), so a card or rail never cuts through rows
  /// that moved aside for the drop gap. Following repaints the table's
  /// row sliver once per animation frame, and only during a drag; false
  /// keeps the decoration at the rows' resting positions mid-drag (the
  /// cheapest drag). Outside drags both paint the same.
  final bool followsDrag;

  /// Whether the decoration's leading and trailing edges follow the group's
  /// pinned header and footer while pinned, keeping its rounded corners and
  /// borders visible while rows scroll and clip inside it.
  ///
  /// See [MzSectionDecoration.followsPin].
  final bool followsPin;

  /// Corners for the own paint of the group's first and last rows (their
  /// top and bottom corners), so fills, hover and lines stay inside a
  /// rounded decoration; resolved inside [rowInset]. Null (default) paints
  /// square rows.
  final BorderRadiusGeometry? rowRadius;

  /// Whether the group row keeps the table's row line ([MzTableBorder.row])
  /// while rows follow it (default). False drops it, for a card whose own
  /// top edge is the line under the group row; a collapsed or empty group
  /// keeps its line.
  final bool lineUnderGroupRow;

  /// Whether a [BoxDecoration]'s border paints over the group's rows
  /// (default), so a selected or hovered row never covers it; the fill
  /// and shadows stay behind the rows. False paints the whole decoration
  /// behind them. See [MzSectionDecoration.borderOnTop].
  final bool borderOnTop;

  /// How rows inside this group are clipped to [decoration]'s bounds and
  /// rounded corners. See [MzSectionDecoration.clipBehavior].
  final Clip? clipBehavior;

  /// The sliver's section decoration for this group, or null. With
  /// [openBottom] (resolved in [direction]), bottom corners are squared and
  /// the bottom border extends past the clip edge so a continuing `followsPin`
  /// card does not close mid-group.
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

  /// The sliver's section decoration for this group, or null.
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

/// A band of [color], [width] wide, along the start edge of the painted
/// rect, with [side] along its inner edge ([MzGroupDecoration.gutter]).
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
