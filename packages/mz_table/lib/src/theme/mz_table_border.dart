/// @docImport 'package:mz_table/src/pinning/mz_pin_budget.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/header/mz_header_cell.dart' show MzBandLayout;
import 'package:mz_table/src/rows/mz_row_decoration.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// Grid lines of an `MzTable`: [column] between cells, [row] under each
/// data row, [header] under the header rows and [footer] above the footer.
/// Lines at the table's outer edge are left out unless [outerColumns] asks
/// for them.
///
/// Every line kind has a second, opposite side: [rowTop], [headerTop] and
/// [footerBottom]. Group rows can take their own lines ([group],
/// [groupTop]) instead of the row lines. Every extra side is null by
/// default, which draws nothing. A row whose own decoration has a border
/// ([MzRowDecoration.border]) keeps that border instead.
///
/// See also:
///
///  * [MzTableThemeData.border], where a table takes its grid lines from.
@immutable
class MzTableBorder with Diagnosticable {
  /// Creates a border with the given sides.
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

  /// Every line in [side].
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

  /// Row, header and footer lines only.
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

  /// Column lines only.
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

  /// Vertical line between cells.
  final BorderSide? column;

  /// Line under each data row.
  final BorderSide? row;

  /// Line under the header rows.
  final BorderSide? header;

  /// Line above the footer row.
  final BorderSide? footer;

  /// Line at the inner edge of the pinned sections.
  final BorderSide? pinned;

  /// Whether [row] lines only separate rows: each row draws its line at
  /// its top edge and the first row (index 0) draws none, so no row line
  /// doubles the [header] line. False draws the
  /// line under every row. With it, [rowTop] is ignored (the row line is
  /// already at the top) and [group] is the line above the row after a
  /// group row.
  final bool skipFirst;

  /// Line along the top of each data row, with [row] along its bottom.
  /// Null (default) draws none.
  final BorderSide? rowTop;

  /// Line along the top of the header (its first band with column groups),
  /// with [header] under it. Null (default) draws none.
  final BorderSide? headerTop;

  /// Line along the bottom of the footer row, with [footer] above it. Null
  /// (default) draws none.
  final BorderSide? footerBottom;

  /// Line under each group row instead of [row]; [BorderSide.none] removes
  /// it. Null (default) gives group rows the [row] line.
  final BorderSide? group;

  /// Line along the top of each group row instead of [rowTop];
  /// [BorderSide.none] removes it. Null (default) gives group rows the
  /// [rowTop] line.
  final BorderSide? groupTop;

  /// Whether [column] is also drawn at the table's start and end edges, so
  /// every cell is boxed. False (default) leaves the outer edges to the
  /// table's
  /// [MzTableThemeData.shape].
  final bool outerColumns;

  /// Whether the last column of a region draws its [column] line: the
  /// last of the leading pinned columns, of the body and of the trailing
  /// scroll area. True (default) draws it. False leaves it out, so
  /// [column] lines only separate the columns of one region and [pinned]
  /// separates the regions; space a region's columns leave blank (a body
  /// narrower than the table, [MzScrollAreaFit.extent]) then has no line
  /// at its start. A trailing scroll area with plain
  /// trailing pins after it draws its [column] line at its own end edge,
  /// against the pins, wherever its last column ends.
  final bool columnAtRegionEnds;

  /// Whether, without [columnAtRegionEnds], the last column of a region
  /// whose columns leave blank space after them ([MzScrollAreaFit.extent],
  /// a body narrower than the table) still draws its [column] line, at its
  /// own edge: every header cell ending there (leaf header and group
  /// cells of [MzBandLayout.spanned]) and every cell below it is boxed,
  /// and the blank space stays open. A region whose columns
  /// fill it, or scroll in it, gets none: its edge line closes them.
  /// False (default) draws none.
  final bool columnBeforeGap;

  /// A copy with the given sides replaced.
  MzTableBorder copyWith({
    BorderSide? column,
    BorderSide? row,
    BorderSide? header,
    BorderSide? footer,
    BorderSide? pinned,
    bool? skipFirst,
    BorderSide? rowTop,
    BorderSide? headerTop,
    BorderSide? footerBottom,
    BorderSide? group,
    BorderSide? groupTop,
    bool? outerColumns,
    bool? columnAtRegionEnds,
    bool? columnBeforeGap,
  }) => MzTableBorder(
    column: column ?? this.column,
    row: row ?? this.row,
    header: header ?? this.header,
    footer: footer ?? this.footer,
    pinned: pinned ?? this.pinned,
    skipFirst: skipFirst ?? this.skipFirst,
    rowTop: rowTop ?? this.rowTop,
    headerTop: headerTop ?? this.headerTop,
    footerBottom: footerBottom ?? this.footerBottom,
    group: group ?? this.group,
    groupTop: groupTop ?? this.groupTop,
    outerColumns: outerColumns ?? this.outerColumns,
    columnAtRegionEnds: columnAtRegionEnds ?? this.columnAtRegionEnds,
    columnBeforeGap: columnBeforeGap ?? this.columnBeforeGap,
  );

  /// Linearly interpolates between two borders.
  ///
  /// Each line interpolates with [BorderSide.lerp] when both borders set
  /// it, and switches at the midpoint otherwise; the flags switch at the
  /// midpoint.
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
