/// @docImport 'package:mz_table/src/pinning/mz_pin_budget.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/header/mz_header_cell.dart' show MzBandLayout;
import 'package:mz_table/src/rows/mz_row_decoration.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;

/// Grid line configuration for an [MzTable] or [MzSliverTable].
///
/// Primary lines draw [column] dividers between cells, [row] dividers under
/// each data row, [header] dividers under header rows, [footer] dividers above
/// the footer row, and [pinned] dividers at the inner edges of pinned column
/// sections. Outer vertical edges are omitted unless [outerColumns] is `true`.
///
/// Opposite-edge lines ([rowTop], [headerTop], and [footerBottom]) and
/// dedicated group row lines ([group] and [groupTop]) default to `null`,
/// drawing nothing unless set. A row whose own [MzRowDecoration.border] is
/// non-null draws that border instead of the table's row lines.
///
/// ```dart
/// const MzTableThemeData(
///   border: MzTableBorder.horizontal(
///     BorderSide(color: Color(0xFFD5D8DC)),
///     skipFirst: true,
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzTableThemeData.border], which applies grid lines to a table.
///  * [MzTableThemeData.shape], which draws the outer border around the table
///    surface.
///  * [MzRowDecoration.border], which overrides row lines for individual rows.
@immutable
class MzTableBorder with Diagnosticable {
  /// Creates an [MzTableBorder] with the specified line sides and placement
  /// options.
  const MzTableBorder({
    this.column,
    this.row,
    this.header,
    this.footer,
    this.pinned,
    this.skipFirst = false,
    this.rowTop,
    this.headerTop,
    this.footerBottom,
    this.group,
    this.groupTop,
    this.outerColumns = false,
    this.columnAtRegionEnds = true,
    this.columnBeforeGap = false,
  });

  /// Creates an [MzTableBorder] that draws [column], [row], [header], [footer],
  /// and [pinned] lines using [side].
  ///
  /// Opposite-edge lines ([rowTop], [headerTop], [footerBottom]) and group
  /// overrides ([group], [groupTop]) remain `null`.
  const MzTableBorder.all(BorderSide side, {this.skipFirst = false})
    : column = side,
      row = side,
      header = side,
      footer = side,
      pinned = side,
      rowTop = null,
      headerTop = null,
      footerBottom = null,
      group = null,
      groupTop = null,
      outerColumns = false,
      columnAtRegionEnds = true,
      columnBeforeGap = false;

  /// Creates an [MzTableBorder] with only [row], [header], and [footer] lines
  /// drawn using [side].
  ///
  /// Vertical lines ([column] and [pinned]) remain `null`.
  const MzTableBorder.horizontal(BorderSide side, {this.skipFirst = false})
    : column = null,
      row = side,
      header = side,
      footer = side,
      pinned = null,
      rowTop = null,
      headerTop = null,
      footerBottom = null,
      group = null,
      groupTop = null,
      outerColumns = false,
      columnAtRegionEnds = true,
      columnBeforeGap = false;

  /// Creates an [MzTableBorder] with only [column] and [pinned] vertical lines
  /// drawn using [side].
  ///
  /// Horizontal lines ([row], [header], [footer]) remain `null`.
  const MzTableBorder.vertical(BorderSide side, {this.outerColumns = false})
    : column = side,
      row = null,
      header = null,
      footer = null,
      pinned = side,
      skipFirst = false,
      rowTop = null,
      headerTop = null,
      footerBottom = null,
      group = null,
      groupTop = null,
      columnAtRegionEnds = true,
      columnBeforeGap = false;

  /// The vertical line drawn between adjacent cells.
  ///
  /// Defaults to `null`, which draws no column dividers.
  final BorderSide? column;

  /// The horizontal line drawn under each data row, or above each data row
  /// after the first when [skipFirst] is `true`.
  ///
  /// Defaults to `null`, which draws no data row dividers.
  final BorderSide? row;

  /// The horizontal line drawn under the header rows.
  ///
  /// Defaults to `null`, which draws no header divider.
  final BorderSide? header;

  /// The horizontal line drawn above the footer row.
  ///
  /// Defaults to `null`, which draws no footer divider.
  final BorderSide? footer;

  /// The vertical line drawn at the inner edges of pinned column sections.
  ///
  /// Defaults to `null`, which draws no pinned section divider.
  final BorderSide? pinned;

  /// Whether [row] lines separate data rows at their top edges instead of
  /// drawing under every row.
  ///
  /// When `true`, each data row draws [row] along its top edge except the first
  /// row (index `0`), preventing a double line against [header]. In this mode,
  /// [rowTop] is ignored and [group] draws above the row immediately following
  /// a group row.
  ///
  /// Defaults to `false`, which draws [row] under every data row.
  final bool skipFirst;

  /// The horizontal line drawn along the top edge of each data row alongside
  /// [row] at the bottom edge.
  ///
  /// Ignored when [skipFirst] is `true`. Defaults to `null`, which draws no
  /// top line.
  final BorderSide? rowTop;

  /// The horizontal line drawn along the top edge of the header (the topmost
  /// band when column groups are present) alongside [header] below it.
  ///
  /// Defaults to `null`, which draws no top header line.
  final BorderSide? headerTop;

  /// The horizontal line drawn along the bottom edge of the footer row
  /// alongside [footer] above it.
  ///
  /// Defaults to `null`, which draws no bottom footer line.
  final BorderSide? footerBottom;

  /// The horizontal line drawn for group rows instead of [row].
  ///
  /// Setting this to [BorderSide.none] suppresses the line on group rows.
  /// Defaults to `null`, which falls back to [row].
  final BorderSide? group;

  /// The horizontal line drawn along the top edge of each group row instead of
  /// [rowTop].
  ///
  /// Setting this to [BorderSide.none] suppresses the top line on group rows.
  /// Defaults to `null`, which falls back to [rowTop].
  final BorderSide? groupTop;

  /// Whether [column] is also drawn at the table's leading and trailing outer
  /// edges so that every cell is enclosed on both sides.
  ///
  /// Defaults to `false`, leaving outer edges to [MzTableThemeData.shape].
  final bool outerColumns;

  /// Whether the last column in a horizontal region draws its trailing [column]
  /// line.
  ///
  /// This applies to the last column of the leading pinned section, the body,
  /// and the trailing scroll area. When `false`, [column] only separates
  /// columns within the same region and [pinned] separates regions, so blank
  /// space left by columns narrower than the viewport
  /// ([MzScrollAreaFit.extent]) has no line at its start. A trailing scroll
  /// area followed by plain trailing pinned columns still draws its [column]
  /// line at its own trailing edge against the pins.
  ///
  /// Defaults to `true`.
  final bool columnAtRegionEnds;

  /// Whether the last column of a region whose columns leave trailing blank
  /// space still draws its [column] line when [columnAtRegionEnds] is `false`.
  ///
  /// When `true` and a region's columns are narrower than its viewport
  /// ([MzScrollAreaFit.extent]), every leaf header, spanned group header
  /// ([MzBandLayout.spanned]), and body cell ending at that boundary draws its
  /// trailing [column] line while the remaining blank space stays open. Regions
  /// whose columns fill or scroll within the region draw no extra end line.
  ///
  /// Defaults to `false`.
  final bool columnBeforeGap;

  /// Creates a copy of this border with the given fields replaced.
  ///
  /// Pass `null` explicitly for nullable border sides to clear them; omit them
  /// to preserve the existing sides.
  MzTableBorder copyWith({
    Object? column = _unset,
    Object? row = _unset,
    Object? header = _unset,
    Object? footer = _unset,
    Object? pinned = _unset,
    bool? skipFirst,
    Object? rowTop = _unset,
    Object? headerTop = _unset,
    Object? footerBottom = _unset,
    Object? group = _unset,
    Object? groupTop = _unset,
    bool? outerColumns,
    bool? columnAtRegionEnds,
    bool? columnBeforeGap,
  }) => MzTableBorder(
    column: _opt(column, this.column),
    row: _opt(row, this.row),
    header: _opt(header, this.header),
    footer: _opt(footer, this.footer),
    pinned: _opt(pinned, this.pinned),
    skipFirst: skipFirst ?? this.skipFirst,
    rowTop: _opt(rowTop, this.rowTop),
    headerTop: _opt(headerTop, this.headerTop),
    footerBottom: _opt(footerBottom, this.footerBottom),
    group: _opt(group, this.group),
    groupTop: _opt(groupTop, this.groupTop),
    outerColumns: outerColumns ?? this.outerColumns,
    columnAtRegionEnds: columnAtRegionEnds ?? this.columnAtRegionEnds,
    columnBeforeGap: columnBeforeGap ?? this.columnBeforeGap,
  );

  /// Linearly interpolates between two [MzTableBorder] values [a] and [b] at
  /// fraction [t].
  ///
  /// Returns [a] when `t == 0` or `identical(a, b)`, [b] when `t == 1`, and
  /// switches at `t < 0.5` when either [a] or [b] is `null`. Each [BorderSide]
  /// interpolates via [BorderSide.lerp] when both borders define it and
  /// switches at `t < 0.5` otherwise. Boolean flags switch at `t < 0.5`.
  static MzTableBorder? lerp(MzTableBorder? a, MzTableBorder? b, double t) {
    if (identical(a, b)) return a;
    if (t == 0) return a;
    if (t == 1) return b;
    if (a == null || b == null) return t < 0.5 ? a : b;
    BorderSide? side(BorderSide? x, BorderSide? y) =>
        x == null || y == null ? (t < 0.5 ? x : y) : BorderSide.lerp(x, y, t);
    final flags = t < 0.5 ? a : b;
    return MzTableBorder(
      column: side(a.column, b.column),
      row: side(a.row, b.row),
      header: side(a.header, b.header),
      footer: side(a.footer, b.footer),
      pinned: side(a.pinned, b.pinned),
      skipFirst: flags.skipFirst,
      rowTop: side(a.rowTop, b.rowTop),
      headerTop: side(a.headerTop, b.headerTop),
      footerBottom: side(a.footerBottom, b.footerBottom),
      group: side(a.group, b.group),
      groupTop: side(a.groupTop, b.groupTop),
      outerColumns: flags.outerColumns,
      columnAtRegionEnds: flags.columnAtRegionEnds,
      columnBeforeGap: flags.columnBeforeGap,
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    void side(String name, BorderSide? value) =>
        properties.add(DiagnosticsProperty(name, value, defaultValue: null));
    side('column', column);
    side('row', row);
    side('header', header);
    side('footer', footer);
    side('pinned', pinned);
    side('rowTop', rowTop);
    side('headerTop', headerTop);
    side('footerBottom', footerBottom);
    side('group', group);
    side('groupTop', groupTop);
    properties
      ..add(FlagProperty('skipFirst', value: skipFirst, ifTrue: 'skipFirst'))
      ..add(
        FlagProperty(
          'outerColumns',
          value: outerColumns,
          ifTrue: 'outerColumns',
        ),
      )
      ..add(
        FlagProperty(
          'columnAtRegionEnds',
          value: columnAtRegionEnds,
          ifFalse: 'no columnAtRegionEnds',
        ),
      )
      ..add(
        FlagProperty(
          'columnBeforeGap',
          value: columnBeforeGap,
          ifTrue: 'columnBeforeGap',
        ),
      );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTableBorder &&
          other.column == column &&
          other.row == row &&
          other.header == header &&
          other.footer == footer &&
          other.pinned == pinned &&
          other.skipFirst == skipFirst &&
          other.rowTop == rowTop &&
          other.headerTop == headerTop &&
          other.footerBottom == footerBottom &&
          other.group == group &&
          other.groupTop == groupTop &&
          other.outerColumns == outerColumns &&
          other.columnAtRegionEnds == columnAtRegionEnds &&
          other.columnBeforeGap == columnBeforeGap;

  @override
  int get hashCode => Object.hash(
    column,
    row,
    header,
    footer,
    pinned,
    skipFirst,
    rowTop,
    headerTop,
    footerBottom,
    group,
    groupTop,
    outerColumns,
    columnAtRegionEnds,
    columnBeforeGap,
  );
}
