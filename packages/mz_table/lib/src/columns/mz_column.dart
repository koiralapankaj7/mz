/// @docImport 'package:material_ui/material_ui.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_plan.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/columns/mz_column_type.dart';
import 'package:mz_table/src/columns/mz_column_width.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart'
    show MzFilterInputKind;
import 'package:mz_table/src/header/mz_header_cell.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/rows/mz_row_decoration.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/sorting/mz_table_sorting.dart';
import 'package:mz_table/src/theme/mz_table_border.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

// ============================================================================
// Column model: the app's columns (MzTable.columns)
// ============================================================================
//
// MzColumn / MzColumnGroup: the app owns the column list (which
// columns exist, their width specs, order, pins, hidden and minimized
// columns, and the groups' fold) and every row in the table renders cells
// against it. The table solves the pixel widths once per layout from it
// (MzColumnPlan) and keeps nothing of it; the pin model is in
// mz_table_pinning.dart.

// ----------------------------------------------------------------------------
// Column tree
// ----------------------------------------------------------------------------

/// Marker for a node in the column tree — either a leaf [MzColumn] or
/// a [MzColumnGroup]. Used so a column list can hold a heterogeneous
/// list with exhaustive `switch` support.
sealed class MzColumnNode {
  /// Const constructor for subclasses.
  const MzColumnNode();
}

/// Per-cell builder signature for [MzColumn.cellBuilder]: the widget of
/// the cell at [MzTableVicinity] (its row index, column id and row key),
/// as `TwoDimensionalChildBuilderDelegate` builds a child for a
/// `ChildVicinity`.
typedef MzColumnCellBuilder = Widget Function(
  BuildContext context,
  MzTableVicinity cell,
);

/// Builder signature for [MzColumn.editor] (and `MzTableEditing.editorFor`):
/// the editor of the cell at [MzTableVicinity], given the table's [draft]
/// (`MzTableController.draft`), as `FormField.builder` is given its
/// `FormFieldState`. The editor edits the draft (its `MzEditDraft.text`
/// controller or its `MzEditDraft.value`) while `MzEditDraft.holds` its
/// cell, and asks the table through its intents (`MzCommitEditIntent`,
/// `MzCancelEditIntent`, `MzEditChangedIntent`).
///
/// The table compares it by identity, as `SliverChildBuilderDelegate`
/// compares its builder: keep it stable (a method tear-off or a top-level
/// function), or each new closure rebuilds the rows that show editors.
typedef MzCellEditorBuilder = Widget Function(
  BuildContext context,
  MzTableVicinity cell,
  MzEditDraft draft,
);

/// When a column shows inside a collapsible [MzColumnGroup]
/// ([MzColumn.groupShow]).
enum MzColumnGroupShow {
  /// Whether the group is open or closed.
  always,

  /// Only while the group is open (detail columns).
  open,

  /// Only while the group is closed (a summary column).
  closed,
}

/// Whether a column with [show] is visible when its collapsible group is
/// [open] (null outside any collapsible group).
@internal
bool mzGroupShows(MzColumnGroupShow show, {bool? open}) => switch (show) {
  .always => true,
  .open => open ?? true,
  .closed => !(open ?? false),
};

/// Paints one cell of a column into [rect] on [canvas] for `item`
/// ([MzColumn.paint]).
typedef MzCellPaintCallback = void Function(Canvas canvas, Rect rect, int row);

/// The width `item`'s cell of a column needs, its padding included, which
/// an auto-fit of the column takes ([MzColumn.measure]); [measure] measures
/// text the way the table lays it out.
typedef MzCellMeasureCallback = double Function(MzCellMeasure measure, int row);

/// What an [MzColumn.measure] hook measures a cell's content with: the text
/// style, direction and text scale the table lays its rows out in.
@immutable
final class MzCellMeasure {
  /// Measures in [style] (the rows' text style with the column's
  /// [MzColumn.cellStyle]'s text style merged over it), [direction] and
  /// [scaler].
  @internal
  const MzCellMeasure({
    required this.textCache,
    required this.style,
    this.direction = .ltr,
    this.scaler = .noScaling,
  });

  /// The table's text cache, which lays the measured text out once.
  @internal
  final MzTextCache textCache;

  /// The text style of the column's cells.
  final TextStyle style;

  /// The direction the rows lay text out in.
  final TextDirection direction;

  /// The text scale the rows lay text out with.
  final TextScaler scaler;

  /// The width [text] takes on one line in [style] merged over this
  /// measure's [MzCellMeasure.style], from the table's text cache.
  double text(String text, {TextStyle? style}) => textCache
      .paragraph(
        text,
        style == null ? this.style : this.style.merge(style),
        direction,
        scaler,
      )
      .width;
}

/// Decides whether two vertically adjacent rows merge their cells of a
/// column ([MzColumn.spanRowsWhen]).
typedef MzRowSpanPredicate = bool Function(int above, int below);

/// What people may do to a column through the table's features
/// ([MzColumn.actions]).
enum MzColumnAction {
  /// Resize it by its header's edge (`MzColumnResizing`) or by an auto fit.
  resize,

  /// Move it by dragging its header (`MzColumnReordering`), or from the column
  /// panel.
  reorder,

  /// Pin or unpin it from the column menu and column panel; without it a
  /// move never takes the column to another section.
  pin,

  /// Hide it from the column menu, column panel and column chooser.
  hide,

  /// Minimize it to a narrow strip from the column menu, and before other
  /// pinned columns when the pin budget minimizes first
  /// (`MzPinBudget.minimizeFirst`). Off by default.
  minimize,

  /// Select it by a header tap (`MzColumnIntent.select`).
  select,

  /// Open its column menu (its header button and right click).
  menu;

  /// Every action but [minimize]: a column's default.
  static const Set<MzColumnAction> defaults = {
    resize,
    reorder,
    pin,
    hide,
    select,
    menu,
  };
}

/// One leaf column in a table.
///
/// Like `DataColumn` (material/data_table.dart), it describes one column;
/// unlike it, the column also reads its cells: each callback takes a row
/// index into the table's delegate (`MzTableDelegate`), read by the row's
/// render object as it lays out ([text], [richText]) and paints
/// ([cellFormat], [paint]).
@immutable
class MzColumn extends MzColumnNode {
  /// Creates a leaf column. Its [id] is [title] when not given (one of
  /// them is required).
  const MzColumn({
    Object? id,
    this.numeric = false,
    this._width,
    this.pin = MzColumnPin.none,
    this.cellBuilder,
    this.headerBuilder,
    this.headerMaxLines,
    this.headerExtent,
    this.headerStyle,
    this.cellStyle,
    this.actions = MzColumnAction.defaults,
    this._text,
    this.richText,
    this.maxLines = 1,
    this.textOverflow = TextOverflow.ellipsis,
    this.drivesHeight,
    this.maintainHeaderState = false,
    this.addRepaintBoundaries = true,
    this.paint,
    this.repaint,
    this.measure,
    this._value,
    this.aggregate,
    this._format,
    this.title,
    this._parse,
    this.cellFormat,
    this.tooltip,
    this.headerTooltip,
    this.sortIconPosition,
    this.overflowTooltip,
    this.noteOf,
    this.enabledOf,
    this._semanticsText,
    this.groupShow = MzColumnGroupShow.always,
    this.spanRows = false,
    this.spanRowsWhen,
    this.hidden = false,
    this.minimized = false,
    this.data,
    this.rowNumberStart,
    this.divider,
    this.type,
    this._editor,
    this._validate,
    this._filterKind,
  }) : assert(id != null || title != null, 'MzColumn: give an id or a title.'),
       id = id ?? title ?? '',
       assert(
         maxLines == null || maxLines > 0,
         'MzColumn: maxLines must be null or > 0.',
       ),
       assert(
         headerMaxLines == null || headerMaxLines > 0,
         'MzColumn: headerMaxLines must be null or > 0.',
       ),
       assert(
         headerExtent == null ||
             (headerExtent >= 0 && headerExtent < double.infinity),
         'MzColumn: headerExtent must be null or a finite value >= 0.',
       ),
       assert(
         rowNumberStart == null || rowNumberStart >= 0,
         'MzColumn: rowNumberStart must be null or >= 0.',
       );

  /// A row-number column, like a spreadsheet's: each item row shows its
  /// 1-based position among the item rows shown (counting from [start]);
  /// group, custom, detail and load-more rows are not counted and show
  /// nothing. The numbers are painted, so the column costs no widgets.
  ///
  /// By default it is pinned to the leading edge, 48 wide, end-aligned,
  /// titled "#", and cannot be sorted, resized, reordered, hidden or
  /// pinned elsewhere, with no column menu. Every argument changes that.
  /// Exports leave its cells empty; copies, cuts, pastes and select all
  /// leave the column out, as a checkbox column.
  factory MzColumn.rowNumber({
    Object id = rowNumberId,
    int start = 1,
    MzColumnWidth width = const MzColumnWidth.fixed(48),
    MzColumnPin pin = MzColumnPin.leading,
    String? title = '#',
    MzCellStyle? cellStyle,
    MzCellStyle? headerStyle,
    Set<MzColumnAction> actions = const {},
  }) => MzColumn(
    id: id,
    width: width,
    pin: pin,
    title: title,
    numeric: true,
    cellStyle: cellStyle,
    headerStyle: headerStyle,
    actions: actions,
    rowNumberStart: start,
  );

  /// This column with [width] instead of its own; every other setting is
  /// kept.
  ///
  /// The column layout calls it to bind a [MzColumnWidth.resizable] width to
  /// the sizer it keeps for the column. It returns `copyWith(width: width)`,
  /// so a subclass overrides [copyWith] to keep its own type and fields;
  /// overriding this method as well is not needed. In debug mode, a
  /// subclass whose [copyWith] returns another type fails an assert here.
  MzColumn withWidth(MzColumnWidth width) {
    final result = copyWith(width: width);
    assert(
      result.runtimeType == runtimeType,
      '$runtimeType.copyWith returned a ${result.runtimeType}: a subclass of '
      'MzColumn overrides copyWith to keep its type and fields when the '
      'column layout binds its width.',
    );
    return result;
  }

  /// A copy of this column with the given fields replaced.
  ///
  /// The copy is a plain [MzColumn]; a subclass overrides this method to
  /// keep its type and its own fields ([withWidth] calls it).
  MzColumn copyWith({
    Object? id,
    bool? numeric,
    MzColumnWidth? width,
    MzColumnPin? pin,
    MzColumnCellBuilder? cellBuilder,
    WidgetBuilder? headerBuilder,
    int? headerMaxLines,
    double? headerExtent,
    MzCellStyle? headerStyle,
    MzCellStyle? cellStyle,
    Set<MzColumnAction>? actions,
    String Function(int row)? text,
    TextSpan? Function(int row)? richText,
    int? maxLines,
    TextOverflow? textOverflow,
    bool? drivesHeight,
    bool? maintainHeaderState,
    bool? addRepaintBoundaries,
    MzCellPaintCallback? paint,
    Listenable? repaint,
    MzCellMeasureCallback? measure,
    Object? Function(int row)? value,
    MzAggregate? aggregate,
    String Function(Object? value)? format,
    String? title,
    Object? Function(String text)? parse,
    MzCellStyle? Function(int row)? cellFormat,
    String? Function(int row)? tooltip,
    String? headerTooltip,
    MzSortIconPosition? sortIconPosition,
    bool? overflowTooltip,
    String? Function(int row)? noteOf,
    bool Function(int row)? enabledOf,
    String? Function(BuildContext context, int row)? semanticsText,
    MzColumnGroupShow? groupShow,
    bool? spanRows,
    MzRowSpanPredicate? spanRowsWhen,
    bool? hidden,
    bool? minimized,
    Object? data,
    int? rowNumberStart,
    BorderSide? divider,
    MzColumnType? type,
    MzCellEditorBuilder? editor,
    MzCellValidator? validate,
    MzFilterInputKind? filterKind,
  }) => MzColumn(
    id: id ?? this.id,
    numeric: numeric ?? this.numeric,
    width: width ?? _width,
    pin: pin ?? this.pin,
    cellBuilder: cellBuilder ?? this.cellBuilder,
    headerBuilder: headerBuilder ?? this.headerBuilder,
    headerMaxLines: headerMaxLines ?? this.headerMaxLines,
    headerExtent: headerExtent ?? this.headerExtent,
    headerStyle: headerStyle ?? this.headerStyle,
    cellStyle: cellStyle ?? this.cellStyle,
    actions: actions ?? this.actions,
    text: text ?? _text,
    richText: richText ?? this.richText,
    maxLines: maxLines ?? this.maxLines,
    textOverflow: textOverflow ?? this.textOverflow,
    drivesHeight: drivesHeight ?? this.drivesHeight,
    maintainHeaderState: maintainHeaderState ?? this.maintainHeaderState,
    addRepaintBoundaries: addRepaintBoundaries ?? this.addRepaintBoundaries,
    paint: paint ?? this.paint,
    repaint: repaint ?? this.repaint,
    measure: measure ?? this.measure,
    value: value ?? _value,
    aggregate: aggregate ?? this.aggregate,
    format: format ?? _format,
    title: title ?? this.title,
    parse: parse ?? _parse,
    cellFormat: cellFormat ?? this.cellFormat,
    tooltip: tooltip ?? this.tooltip,
    headerTooltip: headerTooltip ?? this.headerTooltip,
    sortIconPosition: sortIconPosition ?? this.sortIconPosition,
    overflowTooltip: overflowTooltip ?? this.overflowTooltip,
    noteOf: noteOf ?? this.noteOf,
    enabledOf: enabledOf ?? this.enabledOf,
    semanticsText: semanticsText ?? _semanticsText,
    type: type ?? this.type,
    groupShow: groupShow ?? this.groupShow,
    spanRows: spanRows ?? this.spanRows,
    spanRowsWhen: spanRowsWhen ?? this.spanRowsWhen,
    hidden: hidden ?? this.hidden,
    minimized: minimized ?? this.minimized,
    data: data ?? this.data,
    rowNumberStart: rowNumberStart ?? this.rowNumberStart,
    divider: divider ?? this.divider,
    editor: editor ?? _editor,
    validate: validate ?? _validate,
    filterKind: filterKind ?? _filterKind,
  );

  /// Default id of a [MzColumn.rowNumber] column.
  static const Object rowNumberId = '\u0000mz-row-number';

  /// Stable identifier — used as the lookup key in
  /// [MzColumnSolution.widthById] and for reorder anchors.
  /// Must be unique within a table's columns.
  final Object id;

  /// Whether the column shows numbers: its text and header align to the
  /// end unless [textAlignment] or [headerAlignment] say otherwise.
  final bool numeric;

  /// Pin policy, which the column plan solves at each width
  /// ([MzColumnPlan.solve]).
  /// Defaults to [MzColumnPin.none].
  final MzColumnPin pin;

  /// How wide the column is; see [MzColumnWidth] for the options. By
  /// default the column shares the space the other columns leave
  /// ([MzColumnWidth.flex]), as a [Table] column does.
  MzColumnWidth get width =>
      _width ?? type?.width ?? const MzColumnWidth.flex();
  final MzColumnWidth? _width;

  /// Builds the cell's widget, for cells that are not text or paint. A
  /// row mounts it only while the column is in view.
  ///
  /// The built widget gets the whole cell, as a [ListView.builder] item
  /// gets its slot: unlike the text the table paints ([text], [value]),
  /// which is padded (8 on each side by default) and placed at
  /// [textAlignment], it gets no padding and no alignment. For the look of
  /// the painted cells, give the column (or the theme,
  /// [MzTableThemeData.cellStyle]) a [cellStyle] with a
  /// `padding` and an `alignment`: the row pads and places built cells by
  /// it, and painted text takes the same padding.
  final MzColumnCellBuilder? cellBuilder;

  /// Column-default header builder. Used by header rows that don't
  /// supply their own per-cell content.
  final WidgetBuilder? headerBuilder;

  /// Where the default header label sits in its cell: the alignment of
  /// [headerStyle], else the end over a [numeric] column. Null uses
  /// [MzTableHeaderCellThemeData.alignsWithCells] or start-aligned.
  AlignmentGeometry? get headerAlignment =>
      headerStyle?.alignment ??
      (numeric ? AlignmentDirectional.centerEnd : null);

  /// Lines the default header label may wrap to. Null uses one line.
  /// A header without a fixed `MzTableHeader.height` grows to fit.
  final int? headerMaxLines;

  /// The height this column's header cell needs, before the text scale
  /// (the table scales it with its text, `TextScaler.scale`): the
  /// table's header row is at least the largest one its shown columns
  /// declare, with no setting of the app's, as a timeline column's
  /// header of calendar units sizes the header. Null declares none.
  final double? headerExtent;

  /// The look of this column's header cell (fill, border, padding, its
  /// looks by state). Null uses [cellStyle], or the theme's
  /// [MzTableHeaderCellThemeData.style] when that is null too.
  ///
  /// Its text style, by the header cell's states, goes over the theme's
  /// [MzTableHeaderCellThemeData.labelStyle] on the default label; its
  /// alignment places the label ([headerAlignment]); its padding is the
  /// label's padding, in place of
  /// [MzTableHeaderCellThemeData.labelPadding].
  final MzCellStyle? headerStyle;

  /// The look of this column's cells: fill, border, text style and mouse
  /// cursor by the cell's states, padding and alignment, painted and laid
  /// out by the row itself (no widget per cell). Null uses the theme's
  /// ([MzTableThemeData.cellStyle]). Its alignment places the painted
  /// [text] too ([textAlignment]).
  final MzCellStyle? cellStyle;

  /// The line this column's cells (header and footer cells included) draw
  /// at their trailing edge in place of the table's column line
  /// ([MzTableBorder.column]);
  /// [BorderSide.none] draws none. Null (default) draws the table's line.
  /// The table's rules for where lines go still apply: none at the row's
  /// end edge (unless [MzTableBorder.outerColumns]) or after a region's
  /// last column without [MzTableBorder.columnAtRegionEnds]. A merged
  /// cell draws the divider of the last column it covers.
  final BorderSide? divider;

  /// What people may do to this column through the table's features: the
  /// one place a column opts out of (or, for [MzColumnAction.minimize],
  /// into) them. By default [MzColumnAction.defaults]: everything but
  /// minimizing. A feature's own predicate (`MzColumnResizing.canResize`,
  /// `MzTableSorting.canSort`) decides over it; the column menu's
  /// `MzColumnMenu.builder` can drop any item. The app can still change
  /// any column: the columns it passes are the ones that show.
  final Set<MzColumnAction> actions;

  /// Whether [actions] contains [action].
  @internal
  bool can(MzColumnAction action) => actions.contains(action);

  /// The cell's display text. Text columns are drawn by the row itself
  /// (no widget per cell) in `MzTable`; the fast path for most cells.
  String Function(int row)? get text => _text ?? type?.text;
  final String Function(int row)? _text;

  /// The cell's text with its own styles per run ([TextSpan]): a grey
  /// line among bold ones, a coloured word. Painted like [text] (no widget
  /// per cell, [maxLines], [textOverflow], [textAlignment], row height)
  /// with the [cellStyle]'s text style under the span's styles; null (or a
  /// null return) paints [text] as usual. Rich text is laid out as a
  /// paragraph per cell, without the plain text's shared cache.
  ///
  /// Copy, export, find, filter and the cut-off tooltip read [text] (else
  /// [value]); give [text] the same plain text. A cell with a pending
  /// edit shows the edited value as plain text.
  final TextSpan? Function(int row)? richText;

  /// Position of [text] inside the cell's padding: the alignment of
  /// [cellStyle], else the `type`'s, else the end for a [numeric] column
  /// and the start for others.
  AlignmentGeometry get textAlignment =>
      cellStyle?.alignment ??
      type?.textAlignment ??
      (numeric
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart);

  /// Lines [text] may wrap to (null for no limit). Rows with a fixed
  /// height show as many of them as fit; rows without one (no `itemExtent`)
  /// grow to them.
  final int? maxLines;

  /// What happens to [text] that does not fit its lines: ellipsized by
  /// default; [TextOverflow.clip] cuts it at the cell edge (cheapest).
  final TextOverflow textOverflow;

  /// Whether this column's cells size rows without a fixed height
  /// (a table without `itemExtent`).
  ///
  /// Such rows still window their columns (`columnCacheExtent`): they
  /// measure the driving columns in every row (painted cells from their
  /// text metrics, widget cells mounted even outside the window) and lay
  /// the other cells out at the resulting height. Null (the default)
  /// drives unless the column shows single-line [text] or [value]
  /// ([maxLines] 1) or only [paint]: those fit any row tall enough for one
  /// line, such as the table's minimum row height. Set false for widget
  /// columns that never need more than the row's minimum height, so they
  /// window too.
  final bool? drivesHeight;

  /// Whether the column's header cell stays built while the column is
  /// outside the header row's column window (`MzTablePerformance
  /// .columnCacheExtent`), as `Visibility.maintainState` keeps a hidden
  /// child's state: laid out where its column is, not painted. For a
  /// header cell that does more than draw itself, such as the timeline's,
  /// which attaches its controller to the table as it builds (mz_timeline's
  /// timeline column sets it), so the controller reaches the table
  /// when the table opens on the columns before it. False (the default):
  /// the header cell is built as its column comes into the window, as the
  /// other cells are. A row that grows to its cells measures its header
  /// cells out of the window already ([drivesHeight]).
  final bool maintainHeaderState;

  /// Whether each widget cell of the column ([cellBuilder], [editor]), and
  /// its header and band cells ([headerBuilder]), has
  /// a repaint boundary of its own, as
  /// [SliverChildBuilderDelegate.addRepaintBoundaries] gives each child
  /// one: a cell that repaints (a spinner, a hover) then repaints alone,
  /// and its row repaints without it, at the cost of a layer per cell.
  /// Set false for cells that only draw what they show (a text, an icon,
  /// a chip), which then paint into their row's layer.
  ///
  /// Defaults to true.
  final bool addRepaintBoundaries;

  /// [drivesHeight] resolved: explicit, else true unless the column shows
  /// single-line [text] or [value], or only [paint].
  bool get drivesRowHeight =>
      drivesHeight ??
      !(cellBuilder == null &&
          (((text != null || value != null || richText != null) &&
                  maxLines == 1) ||
              (text == null && richText == null && paint != null)));

  /// Custom drawing inside the cell (progress, badges, symbols), done by
  /// the row with no widget; drawn under [text] when both are set. See
  /// `MzCellPaints` for ready-made ones.
  final MzCellPaintCallback? paint;

  /// Repaints the rows when it notifies, for a [paint] that draws state
  /// kept outside the items (a hover, a drag preview, a zoom level). Rows
  /// only repaint; they don't rebuild or lay out again.
  final Listenable? repaint;

  /// The width an item's cell needs, its padding included, for an auto-fit of
  /// the column: its [MzColumnWidth.fit] width, the column menu's "fit" and a
  /// double tap on its resize handle. Give it to a column whose cells are
  /// widgets ([cellBuilder]) or a [paint]ing, which the table cannot
  /// measure from their text:
  ///
  /// ```dart
  /// measure: (measure, item) => 24 + 8 + measure.text(item.name) + 16,
  /// ```
  ///
  /// The table measures the rows' data, never their widgets: a cell whose
  /// content changes without new data is measured again when the rows change
  /// (new rows or a new delegate). When null a fit measures the cell's [text]
  /// (or [value], formatted) in the [cellStyle]'s text style with the cell
  /// padding the table paints text with, and nothing for a column with
  /// neither.
  final MzCellMeasureCallback? measure;

  /// The cell's data value, which the table's data layer sorts,
  /// filters, groups and aggregates by; falls back to [text].
  Object? Function(int row)? get value => _value ?? type?.value;
  final Object? Function(int row)? _value;

  /// Aggregate shown in group rows and in the footer's totals
  /// (`MzTableFooter.totals`).
  final MzAggregate? aggregate;

  /// Turns an editor's text into this column's value; the text itself when
  /// null. Throw a [FormatException] for invalid text.
  Object? Function(String text)? get parse => _parse ?? type?.parse;
  final Object? Function(String text)? _parse;

  /// The editor of this column's cells (`MzTableEditing`): built in the
  /// cell of the table's open draft (`MzTableController.draft`), as
  /// [cellBuilder] builds a cell. [MzCellTextEditor] edits text; the
  /// [type] gives one for its kind of value. Null (and no `editorFor`)
  /// leaves the cells read-only.
  MzCellEditorBuilder? get editor => _editor ?? type?.editor;
  final MzCellEditorBuilder? _editor;

  /// Checks a value an editor commits for the cell of a row: null accepts
  /// it, a `String` or an error [MzValidation] refuses it (the editor
  /// stays open with the message), a warning or info accepts it with a
  /// note (`MzCellEditEnd.validation`). Defaults to the [type]'s.
  MzCellValidator? get validate => _validate ?? type?.validate;
  final MzCellValidator? _validate;

  /// The kind of the column's filter box (`MzTableFiltering`): its own,
  /// else its [type]'s (number, date, yes / no, a set of choices); null
  /// for the table's default (text for a column that shows data).
  MzFilterInputKind? get filterKind => _filterKind ?? type?.filterKind;
  final MzFilterInputKind? _filterKind;

  /// What kind of value [editor] edits, for the keys that act on a cell
  /// without opening it: Space toggles an [MzCellEditorKind.checkbox]
  /// cell. The [type] sets it; null for a text or custom editor.
  MzCellEditorKind? get editorKind => type?.editorKind;

  /// What the column's [editor] starts from for a cell's [value] (or the
  /// app's staged one, `MzTableEditing.pending`), when it is not the value
  /// itself, as a `TextField` starts from its controller's text: a text
  /// editor's text (a `String`; every digit of a number the format
  /// rounds, an ISO date), a checkbox's `bool`, a choice's option. The
  /// [type] sets it.
  Object? Function(Object? value)? get editValue => type?.editValue;

  /// Conditional formatting of a painted cell from its item (for example
  /// red text for negative amounts, a highlighted background over a
  /// threshold), resolved with no states: its fill, border and text style
  /// ([MzCellStyle.from] makes one of plain values); none when it returns
  /// null.
  final MzCellStyle? Function(int row)? cellFormat;

  /// A tooltip for the item's cell, or null for none. `MzTable` shows it
  /// while the mouse (or a stylus) rests on the cell, painted or widget,
  /// from the row's hit testing (no widget per cell), styled by the
  /// ambient [TooltipTheme].
  ///
  /// Touch has no hover, and a cell's long press is the row's (selection,
  /// `MzTableGestures.onRowLongPress`), so touch shows no cell tooltip:
  /// text a touch user needs belongs in the cell, or in what the app shows
  /// from `MzTableGestures.onCellTap`.
  final String? Function(int row)? tooltip;

  /// A tooltip on the column's header cell (for example the full name of
  /// an abbreviated title).
  final String? headerTooltip;

  /// Where the header puts this column's sort indicator; the theme's
  /// [MzTableHeaderCellThemeData.sortIconPosition] (else the cell's end) when
  /// null.
  final MzSortIconPosition? sortIconPosition;

  /// Whether `MzTable` shows a painted cell's whole text as a tooltip when
  /// it does not fit the cell (it is ellipsized); [tooltip] wins when it
  /// returns text. The table's `MzCellTooltips.overflow` (off by default)
  /// when null.
  final bool? overflowTooltip;

  /// A note (comment) on the item's cell, or null (or empty) for none.
  ///
  /// `MzTable` paints a small triangle in the cell's top end corner
  /// ([MzTableCellThemeData.noteMarkerColor]) on painted cells with a note and
  /// shows the note as the cell's tooltip on a mouse or stylus hover,
  /// after [tooltip] (or the [overflowTooltip] text) when there is one;
  /// touch shows no tooltip (see [tooltip]), so an app whose touch users
  /// read notes shows them itself, for example from
  /// `MzTableGestures.onCellTap`. Screen readers hear it after the cell's
  /// position (`MzTableLocalizations.cellNote`). Like
  /// every cell callback it runs per visible row, so keep it cheap (a
  /// field or map lookup).
  final String? Function(int row)? noteOf;

  /// Whether the column's cell of data row `row` is enabled, or null for
  /// every cell enabled (its row's `MzRowStyle.enabled` still applies). A
  /// disabled cell resolves its look with `WidgetState.disabled`, is never
  /// hovered, takes no cell tap (`MzTableGestures.onCellTap`, a screen
  /// reader's too) and tells screen readers it is disabled, as a disabled
  /// `DataCell` would. Read as the row paints, hit tests and describes
  /// itself, once per cell, so keep it cheap (a field or map lookup).
  final bool Function(int row)? enabledOf;

  /// What screen readers hear for the item's cell in place of its [text]
  /// (a painted cell) or of its widget's own words ([cellBuilder]), or
  /// null to read those. For cells whose text is a glyph or empty, such
  /// as `MzColumnType.boolean`'s check mark, or a widget cell of icons;
  /// it gets the table's context (a widget cell's) for localized words.
  String? Function(BuildContext context, int row)? get semanticsText =>
      _semanticsText ?? type?.semanticsText;
  final String? Function(BuildContext context, int row)? _semanticsText;

  /// Human-readable name: the default header label, and the column's name
  /// in menus, the column chooser and exports; defaults to the id.
  final String? title;

  /// Whether the column shows [text] or a [value] (read here, where the
  /// callbacks have their declared types).
  @internal
  bool get showsData => text != null || value != null;

  /// When the column shows inside its nearest collapsible
  /// [MzColumnGroup]s: always, only while open, or only while closed.
  /// Ignored outside collapsible groups.
  final MzColumnGroupShow groupShow;

  /// Merges this column's cells of adjacent rows with equal values into
  /// one cell, painted once over the merged rows (row spanning, like a
  /// merged spreadsheet cell). Values compare by [value], else by [text].
  /// See [spanRowsWhen] for a custom rule.
  ///
  /// Runs follow the rows as shown (after sorting, filtering and
  /// grouping); group rows and open detail rows end a run. The merged
  /// cell is painted by each row it covers (each paints its slice), so it
  /// works with windowed rows and costs no widgets; its text sits at the
  /// [textAlignment] of the whole run. It fills with
  /// [MzTableCellThemeData.rowSpanColor] over the row decorations, shows the
  /// selection of the rows it covers, and taps, cursor and semantics stay
  /// per row. Needs a painted cell ([text], [value] or
  /// `MzTableStyle.painter`); cells mounted as widgets do not merge.
  final bool spanRows;

  /// Merges this column's cells of two adjacent rows when it returns true
  /// (`above` is the upper row); implies [spanRows].
  final MzRowSpanPredicate? spanRowsWhen;

  /// Whether the column is hidden: it takes no room and shows no cells,
  /// but the column panel, the column chooser and the menus still list it,
  /// so the user can show it again (through `MzColumnHiding.onChanged`,
  /// which the app answers by passing the column back with `hidden:
  /// false`), as a `Checkbox` shows its `value` and reports `onChanged`.
  final bool hidden;

  /// Whether the column is minimized: it keeps its place but shows as a
  /// narrow strip (`MzTablePinning.minimizedExtent` wide) with its title
  /// turned on its side; a tap on the strip asks to restore it
  /// (`MzColumnHiding.onChanged`). Its [width] is the width it comes back
  /// to.
  final bool minimized;

  /// Your own data on the column, such as a field name or a permission
  /// key. The table never reads it.
  final Object? data;

  /// The number of the first item row when this is a row-number column
  /// ([MzColumn.rowNumber]); null for other columns.
  final int? rowNumberStart;

  /// Whether this column merges equal cells of adjacent rows.
  bool get spansRows => spanRows || spanRowsWhen != null;

  /// [title], or the id as text: what the header paints without a
  /// [headerBuilder]. What people see and hear elsewhere is [labelOr].
  String get label => title ?? '$id';

  /// The name people see and hear for this column in the menus, chips,
  /// strips, hints and announcements: what its header shows ([label]),
  /// else, for a header the app builds ([headerBuilder]) without a
  /// [title], [untitled] (`MzTableLocalizations.untitledColumn`): never an
  /// id the header does not show.
  @internal
  String labelOr(String untitled) =>
      title ?? (headerBuilder == null ? '$id' : untitled);

  /// Display text of a value of this column (aggregates, export, and
  /// [value]-only columns); defaults to [defaultFormat].
  String Function(Object? value)? get format => _format ?? type?.format;

  /// The kind of value the column shows: the defaults of its width,
  /// alignment, text, value, format and parsing; the column's own
  /// settings win.
  final MzColumnType? type;
  final String Function(Object? value)? _format;

  /// Whole numbers without decimals, other doubles with two, null as empty.
  /// A double that rounds to zero shows no minus sign.
  static String defaultFormat(Object? value) => switch (value) {
    null => '',
    // -0.0 == 0, and a tiny negative double would round to "-0.00".
    final double d when d == 0 => '0',
    final double d when d.abs() < 0.005 => '0.00',
    final double d when d == d.roundToDouble() => d.toStringAsFixed(0),
    final double d => d.toStringAsFixed(2),
    _ => '$value',
  };

  // No operator ==: a column, like `DataColumn`, is compared by nothing.
  // A new columns list makes a new plan (blueprint §2.3, R13); the rows
  // read the cells again as they lay out, and no closure is compared.

  @override
  String toString() => 'MzColumn(id: $id, pin: $pin, width: $width)';
}

/// A grouped header band over one or more leaf columns (or nested
/// groups). The header row reads the groups at each depth to render
/// group bands; data rows ignore groups.
///
/// A [collapsible] group opens and closes from a toggle in its band
/// (reported through `MzTableHeader.onFoldChanged`; [expanded] is the
/// app's): its columns show by their
/// [MzColumn.groupShow], so a closed group can keep a summary column and
/// hide its detail columns. A group whose columns would all hide keeps
/// the first one the user did not hide, so its band and toggle stay.
@immutable
class MzColumnGroup extends MzColumnNode {
  /// Creates a column group.
  const MzColumnGroup({
    required this.id,
    required this.children,
    this.label,
    this.headerBuilder,
    this.collapsible = false,
    this.expanded = true,
  });

  /// This group with [children] instead of its own.
  MzColumnGroup withChildren(List<MzColumnNode> children) => MzColumnGroup(
    id: id,
    children: children,
    label: label,
    headerBuilder: headerBuilder,
    collapsible: collapsible,
    expanded: expanded,
  );

  /// Whether the group opens and closes (a toggle in its band).
  final bool collapsible;

  /// Whether a [collapsible] group is open: app data, as
  /// `ExpansionTile`'s state is when the app gives `controller`. The
  /// group's toggle asks for the other value through
  /// `MzTableHeader.onFoldChanged` (`MzColumnFoldChange`); the table shows
  /// this value until the app passes another.
  final bool expanded;

  /// Stable identifier for the group.
  final Object id;

  /// Optional display label — typically rendered by [headerBuilder].
  final String? label;

  /// Child nodes — leaf [MzColumn]s or nested [MzColumnGroup]s, in slot
  /// order.
  final List<MzColumnNode> children;

  /// Builder for the group's header cell. Receives a context that's
  /// expected to be wrapped in a sized box matching the group's
  /// computed width (sum of leaf widths under this group).
  final WidgetBuilder? headerBuilder;

  @override
  String toString() =>
      'MzColumnGroup(id: $id, label: $label, children: ${children.length})';
}

/// The leaf columns of [nodes], depth first, in their order.
@internal
List<MzColumn> mzLeavesOf(List<MzColumnNode> nodes) => [
  for (final node in nodes)
    ...switch (node) {
      MzColumn() => [node],
      MzColumnGroup(:final children) => mzLeavesOf(children),
    },
];

/// Where column [id] sits among the [shown] leaf columns (in display
/// order), as (before, after): its place twice while it shows. While it
/// does not (hidden, or in a closed group) it keeps its place between its
/// shown neighbours in the order [all] would show, its pin placing it (the
/// app's order within each pin): the gap before shown place `after` (that
/// of the first shown column after it, else one past the last shown one
/// before it), with `before == after - 1`. Null when [all] has no column
/// [id].
///
/// The one clamp on read of a column address: the cursor's moves, the
/// cell ranges, their copy and their paint read a column through it, as
/// `TextSelection` is clamped to the text where it is used.
@internal
(int, int)? mzColumnPlaceOf(
  Object id,
  List<MzColumn> shown,
  List<MzColumn> all,
) {
  int placeOf(Object id) => shown.indexWhere((c) => c.id == id);
  final place = placeOf(id);
  if (place >= 0) return (place, place);
  // Each pin's place in the display order (MzColumnPin's order of values).
  int side(MzColumn c) => const [2, 0, 4, 2, 2, 1, 3][c.pin.index];
  final order = [for (var s = 0; s < 5; s++) ...all.where((c) => side(c) == s)];
  final at = order.indexWhere((c) => c.id == id);
  if (at < 0) return null;
  for (var i = at + 1; i < order.length; i++) {
    if (placeOf(order[i].id) case final next when next >= 0) {
      return (next - 1, next);
    }
  }
  for (var i = at - 1; i >= 0; i--) {
    if (placeOf(order[i].id) case final last when last >= 0) {
      return (last, last + 1);
    }
  }
  return (-1, 0);
}

@internal
List<MzColumnNode> mzMapLeaves(
  List<MzColumnNode> nodes,
  MzColumn Function(MzColumn column) map,
) => [
  for (final node in nodes)
    switch (node) {
      MzColumn() => map(node),
      MzColumnGroup(:final children) => () {
        final mapped = mzMapLeaves(children, map);
        for (var i = 0; i < mapped.length; i++) {
          if (!identical(mapped[i], children[i])) {
            return node.withChildren(mapped);
          }
        }
        return node;
      }(),
    },
];

/// [nodes] with their leaves in [order] (ids; leaves it leaves out go
/// last, in their order): the pure helper of the `applyTo` methods of the
/// column events that move columns. The tree's leaf order is the order the
/// columns show: a column keeps its groups, and a group whose columns no
/// longer stand together shows over each run of them (one node per run,
/// with the group's id and settings). Groups without leaves stay last.
@internal
List<MzColumnNode> mzOrderLeaves(List<MzColumnNode> nodes, List<Object> order) {
  final paths = <Object, (MzColumn, List<MzColumnGroup>)>{};
  final empty = <MzColumnGroup>[];
  void walk(List<MzColumnNode> list, List<MzColumnGroup> path) {
    for (final node in list) {
      if (node is MzColumn) {
        paths.putIfAbsent(node.id, () => (node, path));
      } else if (node is MzColumnGroup) {
        if (mzLeavesOf([node]).isEmpty) {
          if (path.isEmpty) empty.add(node);
        } else {
          walk(node.children, [...path, node]);
        }
      }
    }
  }

  walk(nodes, const []);
  final placed = <Object>{};
  final items = [
    for (final id in order)
      if (paths[id] case final item? when placed.add(id)) item,
    for (final MapEntry(:key, :value) in paths.entries)
      if (!placed.contains(key)) value,
  ];
  List<MzColumnNode> build(
    List<(MzColumn, List<MzColumnGroup>)> items,
    int depth,
  ) {
    final result = <MzColumnNode>[];
    for (var i = 0; i < items.length;) {
      final (leaf, path) = items[i];
      if (path.length <= depth) {
        result.add(leaf);
        i++;
      } else {
        final group = path[depth];
        var j = i + 1;
        while (j < items.length &&
            items[j].$2.length > depth &&
            items[j].$2[depth].id == group.id) {
          j++;
        }
        result.add(group.withChildren(build(items.sublist(i, j), depth + 1)));
        i = j;
      }
    }
    return result;
  }

  return [...build(items, 0), ...empty];
}

/// What [column] shows in data row [row]: its row number, its rich text
/// (an [InlineSpan]), its text or its formatted value (a [String]), the
/// first it has; null when it shows none. With [formatsValue] false a
/// value-only column shows none (it paints its value itself, `MzColumn.paint`).
///
/// A row number counts the data rows ([itemIndexOf], the delegate's
/// `MzTableDelegate.itemIndexOf`; [row] without one).
///
/// The one reader of a cell's text, as `RichText` reads its `text`: the
/// row paints it, and copy, fit widths and tooltips read [mzCellText].
@internal
Object? mzCellContent(
  MzColumn column,
  int row, {
  bool formatsValue = true,
  int Function(int row)? itemIndexOf,
}) {
  if (column.rowNumberStart case final start?) {
    return '${(itemIndexOf?.call(row) ?? row) + start}';
  }
  if (column.richText?.call(row) case final span?) return span;
  if (column.text case final text?) return text(row);
  if (column.value case final value? when formatsValue) {
    return (column.format ?? MzColumn.defaultFormat)(value(row));
  }
  return null;
}

/// [mzCellContent] as plain text (`InlineSpan.toPlainText`): what a copy
/// puts on the clipboard, a fit column measures and an overflow tooltip
/// tells.
@internal
String? mzCellText(
  MzColumn column,
  int row, {
  int Function(int row)? itemIndexOf,
}) => switch (mzCellContent(column, row, itemIndexOf: itemIndexOf)) {
  final InlineSpan span => span.toPlainText(),
  final String text => text,
  _ => null,
};

/// The padding of a cell's text when its style gives none (8 a side), as
/// the rows paint it.
const EdgeInsets _kFitTextPadding = EdgeInsets.symmetric(horizontal: 8);

/// The width of a fit column (null for another), measured in layout, as
/// `IntrinsicColumnWidth` does (rendering/table.dart): [measure]'s widest
/// of its label and the cells of its sample, with the column's padding:
/// the table's column measurer, below. A column's sample is the data rows
/// [rows] names for it (`MzTableDelegate.fitRows`), else its first
/// `MzFitColumnWidth.sampleSize` data rows, found once for all columns.
///
/// Each column is measured once for the function: a drag's frames solve
/// again with the preview and measure nothing (O9).
@internal
double? Function(MzColumn column) mzFitWidthOf(
  MzTableDelegate rows,
  double Function(MzColumn column, Iterable<int> rows) measure,
) {
  final measured = <Object, double?>{};
  final first = <int>[];
  var read = 0;
  Iterable<int> firstRows(int count) {
    for (; first.length < count && read < rows.rowCount; read++) {
      if (rows.rowKindAt(read).isRow) first.add(read);
    }
    return first.take(count);
  }

  return (column) => measured.putIfAbsent(
    column.id,
    () => switch (column.width) {
      final MzFitColumnWidth width =>
        measure(column, switch (rows.fitRows(column.id)) {
              final named? => _dataRows(rows, named),
              null => firstRows(width.sampleSize),
            }) +
            width.padding,
      _ => null,
    },
  );
}

/// The rows a fit by the user measures (a double tap on a resize handle,
/// the column menu's auto-fit): the data rows on screen ([view], first and
/// last), then the data rows [rows] names for the column
/// (`MzTableDelegate.fitRows`, the app's sample of the rest). O(visible)
/// plus the app's sample: it never walks every row, as a spreadsheet
/// fits to the rows it has laid out.
@internal
Iterable<int> mzUserFitRows(
  MzTableDelegate rows,
  Object id,
  ({int first, int last})? view,
) sync* {
  if (view != null) {
    yield* _dataRows(rows, [for (var i = view.first; i <= view.last; i++) i]);
  }
  if (rows.fitRows(id) case final named?) yield* _dataRows(rows, named);
}

Iterable<int> _dataRows(MzTableDelegate rows, Iterable<int> named) sync* {
  for (final i in named) {
    if (i >= 0 && i < rows.rowCount && rows.rowKindAt(i).isRow) yield i;
  }
}

/// The widest of a column's label and the cells of the data rows given,
/// measured through the text cache (with [leadOf]'s room before a
/// row's text). The label is measured in its style for the column's sort
/// order ([sorting]), with room for the sort indicator when the column
/// sorts (as in the 1.x table).
@internal
double Function(MzColumn column, Iterable<int> rows) mzColumnMeasurer({
  required MzTableDelegate rows,
  required MzTextCache cache,
  required MzTableThemeData theme,
  required TextStyle textStyle,
  required TextDirection direction,
  required TextScaler scaler,
  double Function(int row, Object column)? leadOf,
  bool Function(int row, MzColumn column)? skipCell,
  MzTableSorting? sorting,
}) {
  final style = textStyle.merge(
    theme.rowTextStyle?.resolve(MzTableStates.none),
  );
  final header = textStyle.merge(theme.headerTheme?.textStyle);
  final cells = theme.headerCellTheme;
  return (column, sample) {
    final title = header.merge(
      cells.labelStyle?.resolve(
        MzHeaderCellState(order: sorting?.orderOf(column.id)),
      ),
    );
    final indicator = sorting != null && sorting.sorts(column)
        ? cells.sortIconSize ?? 20
        : 0.0;
    double text(String s, TextStyle st) =>
        cache.paragraph(s, st, direction, scaler).width;
    final pad =
        (column.headerStyle?.padding ?? cells.labelPadding ?? _kFitTextPadding)
            .horizontal;
    final cellPad =
        ((column.cellStyle ?? theme.cellStyle)?.padding ?? _kFitTextPadding)
            .horizontal;
    var widest =
        text(
          column.label,
          title.merge(column.headerStyle?.textStyle?.resolve(const {})),
        ) +
        indicator +
        pad;
    final cellStyle = style.merge(
      column.cellStyle?.textStyle?.resolve(MzTableStates.none),
    );
    final measure = column.measure;
    final hook = measure == null
        ? null
        : MzCellMeasure(
            textCache: cache,
            style: cellStyle,
            direction: direction,
            scaler: scaler,
          );
    for (final i in sample) {
      if (skipCell?.call(i, column) ?? false) continue;
      final double w;
      if (hook != null) {
        w = measure!(hook, i);
        if (!w.isFinite || w < 0) continue;
      } else {
        final shown = mzCellText(column, i, itemIndexOf: rows.itemIndexOf);
        if (shown == null) continue;
        w = text(shown, cellStyle) + cellPad;
      }
      widest = math.max(widest, w + (leadOf?.call(i, column.id) ?? 0));
    }
    return widest;
  };
}

/// That a column shows a total in group rows and the footer, and which
/// reduction its values take. A request: the table computes nothing, it
/// shows the values the app's data layer gives it
/// (`MzTableGroup.aggregates`, `MzTableFooter.totals`); a reduction of the
/// app's own is the data layer's, not the column's.
@immutable
class MzAggregate {
  const MzAggregate._(this.kind);

  /// Sum of numeric values.
  static const sum = MzAggregate._(.sum);

  /// Mean of numeric values; null when there are none.
  static const avg = MzAggregate._(.avg);

  /// Smallest comparable value.
  static const min = MzAggregate._(.min);

  /// Largest comparable value.
  static const max = MzAggregate._(.max);

  /// Number of non-null values.
  static const count = MzAggregate._(.count);

  /// Which reduction.
  final MzAggregateKind kind;

  /// Short name, for labels.
  String get name => kind.name;

  @override
  bool operator ==(Object other) => other is MzAggregate && other.kind == kind;

  @override
  int get hashCode => kind.hashCode;
}

/// The reductions of [MzAggregate].
enum MzAggregateKind {
  /// Sum of numeric values.
  sum,

  /// Mean of numeric values; null when there are none.
  avg,

  /// Smallest comparable value.
  min,

  /// Largest comparable value.
  max,

  /// Number of non-null values.
  count,
}

/// The look of the leaf column whose id is [columnId]
/// ([MzTableStyle.column]), like `TableView`'s `columnBuilder` by the
/// column rather than its place: a look stays with its column as columns
/// move, hide and show. Null for a plain column.
typedef MzColumnStyleBuilder = MzColumnStyle? Function(Object columnId);

/// How one column looks over the rows' cells and reacts to the mouse
/// ([MzTableStyle.column]). Hovering repaints the rows without rebuilding
/// them.
@immutable
class MzColumnStyle with Diagnosticable {
  /// Creates a column style.
  const MzColumnStyle({
    this.decoration,
    this.highlighted = false,
    this.onEnter,
    this.onExit,
  });

  /// Painted over the column's cells in every row: resolved with no state,
  /// and with [WidgetState.hovered] while the mouse is over one of the
  /// column's cells (a crosshair, with the row's hover). Null states paint
  /// nothing, unless [highlighted].
  final WidgetStateProperty<MzRowDecoration?>? decoration;

  /// Whether the column shows as highlighted: [decoration], or the theme's
  /// highlighted column look
  /// (`MzTableCellThemeData.highlightedColumnDecoration`)
  /// where it resolves to null.
  final bool highlighted;

  /// Called when a mouse enters the column's cells.
  final PointerEnterEventListener? onEnter;

  /// Called when a mouse leaves the column's cells.
  final PointerExitEventListener? onExit;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('decoration', decoration, defaultValue: null))
      ..add(
        FlagProperty('highlighted', value: highlighted, ifTrue: 'highlighted'),
      );
  }

  Object get _fields => (decoration, highlighted, onEnter, onExit);

  @override
  bool operator ==(Object other) =>
      other is MzColumnStyle && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;
}
