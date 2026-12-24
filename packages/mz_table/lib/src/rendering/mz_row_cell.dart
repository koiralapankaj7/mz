import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mz_table/src/cells/mz_cell_marks.dart';
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';

// What a RenderMzTableRow keeps of each cell of its window between its
// layout and its paint, as RenderTable keeps its children's
// TableCellParentData and RenderParagraph its laid-out text: one
// MzRowCell per cell, with its MzRowCellText.

/// The painted text of one cell, as laid out for one layout of a row.
@internal
final class MzRowCellText {
  /// Creates an [MzRowCellText] for [paragraph] placed [x] from the cell's
  /// left, inside [padding], at [alignY] (-1 top, 1 bottom) of the room left.
  MzRowCellText(
    this.paragraph,
    this.x,
    this.padding,
    this.alignY, {
    required this.cut,
  });

  /// The laid-out text, held ([MzCachedParagraph.retain]) while the row
  /// paints it.
  final MzCachedParagraph paragraph;

  /// Where the text starts from the cell's left.
  final double x;

  /// The cell's text padding.
  final EdgeInsets padding;

  /// Where the text sits in the cell's height: -1 top, 1 bottom.
  final double alignY;

  /// Whether the text is cut off (clipped, or ended in an ellipsis): the
  /// overflow tooltip's test.
  final bool cut;

  /// The height the text needs, with its padding.
  double get height => paragraph.height + padding.vertical;

  /// Where the text starts in a cell of [height].
  Offset at(double height) {
    final room = height - padding.vertical - paragraph.height;
    return Offset(x, padding.top + room * (alignY + 1) / 2);
  }
}

/// One cell of a row's window, as one layout placed it: the column, its
/// laid-out text or widget, its resolved style.
@internal
final class MzRowCell {
  /// Creates an [MzRowCell] representing the cell of [column] in [region],
  /// [width] wide and, in a fixed row, [room] high.
  MzRowCell(
    this.column,
    this.region,
    this.width,
    this.room, {
    this.ids = const [],
    this.group,
    this.minimized = false,
  });

  /// The column the cell starts at (its key).
  final MzColumn column;

  /// The cell's width and, in a fixed row, its height, as laid out.
  final double width;
  final double? room;

  /// Where the cell shows: the plain pins, a scroll area or the body.
  final MzColumnPin region;

  /// The leaves a merged band cell covers, [column]'s first; empty for a
  /// cell of one column.
  final List<Object> ids;

  /// The column a band cell ends at, in the order the row shows them;
  /// null for other cells.
  Object? get end => group == null
      ? null
      : ids.isEmpty
      ? column.id
      : ids.last;

  /// The group a band cell shows.
  final MzColumnGroup? group;

  /// Whether the column is minimized: the cell is a strip.
  final bool minimized;

  /// Whether a data cell continues the cell above (it paints no text) and
  /// whether the cell below continues it (`MzCellGeometry.mergesUp`).
  bool joinsUp = false;
  bool joinsDown = false;

  /// How far the cell reaches above the row (a band cell rising over the
  /// rows above, `RenderMzTableRow.bandTops`).
  double rise = 0;

  /// Whether the cell's laid-out text must be re-laid out from [read]
  /// (set in-place by `RenderMzTableRow.readCells`).
  bool dirtyText = false;

  /// Whether the cell flashes (`MzCellMarks.flashesAt`), as its style was
  /// resolved.
  bool flashes = false;

  /// Whether the cell's edit is currently saving (`MzTableEditing.saving` or
  /// `MzCellMarks.isSavingAt`), as its style was resolved.
  bool saving = false;

  /// What the cell shows (a string or a span); null when it shows no text.
  Object? content;

  /// The plain text of [content], as `RenderParagraph.text` keeps its span.
  String? shown;

  /// The style of [content] (the row's states), for the table's painter.
  TextStyle? textStyle;

  /// [content] laid out in [textStyle], once `MzRowText.laidOut` was asked
  /// for it.
  MzRowCellText? laidOut;

  /// Whether the engine refused to lay out [content]: the cell shows no text.
  bool refused = false;
  RenderBox? child;
  MzCellStyle? style;

  /// Whether the cell is enabled on its own (`MzColumn.enabledOf`), as
  /// its style was resolved.
  bool enabled = true;

  /// The look of the cell's column (`MzTableStyle.column`) in a data row,
  /// resolved with [style], as the row paints its highlight.
  MzColumnStyle? columnStyle;

  /// [content] laid out again in the style of the cell's own states (selected
  /// in a range, focused), as the row last painted it: kept while that
  /// style stays, held as [laidOut] is.
  (TextStyle, MzRowCellText)? restyled;

  /// The marks' icon glyph (`MzCellMarks.iconAt`), laid out and held as
  /// [laidOut] is, and where it starts from the cell's left.
  MzCachedParagraph? icon;
  double iconX = 0;
  bool iconMirror = false;

  /// The row's expand / collapse marker glyph (`MzRowDisclosure`), when
  /// this cell shows it, and where it starts from the cell's left.
  MzCachedParagraph? toggle;
  double toggleX = 0;
  bool toggleMirror = false;

  /// The marks' data bar (`MzCellMarks.barAt`).
  MzCellBar? bar;

  /// With cell tooltips, the cell's note (`MzColumn.noteOf`, non-empty)
  /// and tooltip (`MzColumn.tooltip`), read in layout for its marker and
  /// its semantics hint.
  String? note;
  String? tip;

  /// While a screen reader is on, what it says of a painted cell whose
  /// column has `MzColumn.semanticsText` (read in the row's layout
  /// callback, which has a context), else null: the shown text.
  String? spoken;

  /// The app's state of the cell (`MzTableRowCellText.semanticsOf`) its
  /// semantics node was last made with.
  MzCellSemantics? heard;

  /// The row's layouts (by its count of them) that last carried this cell
  /// as it was laid out before, and that last showed it in the window: a
  /// layout tells its cells apart by these, not by hashing the cells.
  int carriedIn = -1;
  int shownIn = -1;

  /// Lets go of the laid-out texts.
  void release() {
    laidOut?.paragraph.release();
    restyled?.$2.paragraph.release();
    icon?.release();
    toggle?.release();
  }

  /// An app or footer row's text, read before its widgets build: it paints
  /// its text
  /// first and builds a widget only where it has none, as the 1.x
  /// table's custom rows (its painter, else its builder); [unread] until
  /// then.
  Object? read = unread;

  /// [read] before the row read the text.
  static const Object unread = Object();

  /// Whether this cell holds any painted content from a prior layout.
  bool get hasPainted =>
      content != null ||
      icon != null ||
      toggle != null ||
      bar != null ||
      note != null;

  /// Lets go of what the cell's last layout read and laid out, for a
  /// kept cell laid out again.
  void clear() {
    release();
    read = unread;
    content = null;
    shown = null;
    textStyle = null;
    laidOut = null;
    refused = false;
    restyled = null;
    icon = null;
    iconMirror = false;
    toggle = null;
    toggleMirror = false;
    bar = null;
    note = null;
    tip = null;
    spoken = null;
  }
}

/// The size of a marks' icon (`MzCellIcon`) and the gap after it.
const double kMzCellIconSize = 16;

/// The gap between a marks' icon and the text after it.
const double kMzCellIconGap = 4;

/// The room a data bar (`MzCellBar`) leaves inside its cell.
const EdgeInsets kMzCellBarInset = EdgeInsets.symmetric(
  horizontal: 2,
  vertical: 3,
);

/// How far [offset] is scrolled; 0 for none, or before it has pixels.
double mzPixelsOf(ViewportOffset? offset) =>
    offset == null || !offset.hasPixels ? 0 : offset.pixels;

/// Returns whether a cell in [region] shows in a row's body: a plain body cell
/// or a scrolled-past one (stuck at the pins' edge, or at its own place).
bool mzIsBody(MzColumnPin region) =>
    region == MzColumnPin.none || mzIsScrolledPast(region);

/// Returns whether [region] is a scrolled-past pin's
/// (`MzColumnPin.leadingWhenScrolledPast`, `trailingWhenScrolledPast`).
bool mzIsScrolledPast(MzColumnPin region) =>
    region == MzColumnPin.leadingWhenScrolledPast ||
    region == MzColumnPin.trailingWhenScrolledPast;
