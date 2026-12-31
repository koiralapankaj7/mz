/// @docImport 'package:flutter/material.dart';
/// @docImport 'package:mz_table/src/cells/mz_cell_tooltips.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_hiding.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_menu.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_panel.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_plan.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_reordering.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_resizing.dart';
/// @docImport 'package:mz_table/src/footer/mz_table_footer.dart';
/// @docImport 'package:mz_table/src/grouping/mz_table_grouping.dart';
/// @docImport 'package:mz_table/src/header/mz_table_header.dart';
/// @docImport 'package:mz_table/src/localizations/mz_table_localizations.dart';
/// @docImport 'package:mz_table/src/navigation/mz_table_intents.dart';
/// @docImport 'package:mz_table/src/pinning/mz_pin_budget.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_gestures.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_style.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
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

/// Base type for nodes in a table's column tree: either a leaf [MzColumn] or a
/// grouped header band [MzColumnGroup].
///
/// Sealed so column tree walkers can switch over all node variants
/// exhaustively.
sealed class MzColumnNode {
  /// Creates an [MzColumnNode] for const subclasses.
  const MzColumnNode();
}

/// Signature for a builder ([MzColumn.cellBuilder]) that creates the widget for
/// the cell at [cell] ([MzTableVicinity]).
typedef MzColumnCellBuilder = Widget Function(
  BuildContext context,
  MzTableVicinity cell,
);

/// Signature for a builder ([MzColumn.editor] and [MzTableEditing.editorFor])
/// that creates an inline editor for the cell at [cell] backed by [draft].
///
/// While [MzEditDraft.holds] matches [cell], the editor mutates
/// [MzEditDraft.text] or [MzEditDraft.value] and communicates commit, cancel,
/// or change requests through [MzCommitEditIntent], [MzCancelEditIntent], and
/// [MzEditChangedIntent].
///
/// The table compares editor builders by identity; a stable top-level function
/// or method tear-off avoids unnecessary rebuilds of rows displaying editors.
typedef MzCellEditorBuilder = Widget Function(
  BuildContext context,
  MzTableVicinity cell,
  MzEditDraft draft,
);

/// Visibility rule for a leaf column inside a collapsible [MzColumnGroup]
/// ([MzColumn.groupShow]).
enum MzColumnGroupShow {
  /// Shown regardless of whether the enclosing group is expanded or collapsed.
  always,

  /// Shown only while the enclosing group is expanded (detail columns).
  open,

  /// Shown only while the enclosing group is collapsed (summary columns).
  closed,
}

/// Returns whether a column with [show] is visible when its collapsible group's
/// expanded state is [open] (`null` outside any collapsible group).
@internal
bool mzGroupShows(MzColumnGroupShow show, {bool? open}) => switch (show) {
  .always => true,
  .open => open ?? true,
  .closed => !(open ?? false),
};

/// Signature for a callback ([MzColumn.paint]) that paints the cell of data
/// row [row] into [rect] on [canvas].
typedef MzCellPaintCallback = void Function(Canvas canvas, Rect rect, int row);

/// Signature for a callback ([MzColumn.measure]) that returns the logical-pixel
/// width (including padding) needed by the cell at data row [row].
///
/// Uses [measure] to compute single-line text widths with the table's resolved
/// text style, direction, and text scaler.
typedef MzCellMeasureCallback = double Function(MzCellMeasure measure, int row);

/// Text measurement helper passed to [MzColumn.measure] with the resolved
/// [style], [direction], and [scaler] used by the table's rows.
@immutable
final class MzCellMeasure {
  /// Creates an [MzCellMeasure] backed by [textCache].
  @internal
  const MzCellMeasure({
    required this.textCache,
    required this.style,
    this.direction = .ltr,
    this.scaler = .noScaling,
  });

  /// The table's shared paragraph cache used to lay out measured strings once.
  @internal
  final MzTextCache textCache;

  /// The resolved text style for cells in this column (row text style with
  /// [MzColumn.cellStyle] merged over it).
  final TextStyle style;

  /// The text direction used when laying out row text.
  ///
  /// Defaults to [TextDirection.ltr].
  final TextDirection direction;

  /// The text scaler used when laying out row text.
  ///
  /// Defaults to [TextScaler.noScaling].
  final TextScaler scaler;

  /// Measures the single-line width of [text] in logical pixels using [style]
  /// merged over [MzCellMeasure.style].
  double text(String text, {TextStyle? style}) {
    final p = textCache.paragraph(
      text,
      style == null ? this.style : this.style.merge(style),
      direction,
      scaler,
    );
    final w = p.width;
    p.discard();
    return w;
  }
}

/// Signature for a predicate ([MzColumn.spanRowsWhen]) that returns whether
/// vertically adjacent data rows [above] and [below] merge their cells in a
/// column.
typedef MzRowSpanPredicate = bool Function(int above, int below);

/// Interactive capabilities that a column permits through table features
/// ([MzColumn.actions]).
enum MzColumnAction {
  /// Permits interactive resizing via [MzColumnResizing] and auto-fit actions.
  resize,

  /// Permits interactive reordering via [MzColumnReordering] and
  /// [MzColumnPanel].
  reorder,

  /// Permits pinning or unpinning via the column menu, column panel, or
  /// cross-region reorder drags.
  pin,

  /// Permits hiding via the column menu, column panel, and column chooser.
  hide,

  /// Permits minimizing to a narrow strip from the column menu or under
  /// [MzPinBudget.minimizeFirst].
  ///
  /// Excluded from [defaults] by default.
  minimize,

  /// Permits selecting the column on a header tap ([MzColumnIntent.select]) and
  /// its cells: without it no copy, cut, clear, paste or fill takes them.
  select,

  /// Permits opening the column menu via header button, long press, or
  /// secondary tap.
  menu;

  /// Default set of enabled column actions: every action except [minimize].
  static const Set<MzColumnAction> defaults = {
    resize,
    reorder,
    pin,
    hide,
    select,
    menu,
  };
}

/// Specification for a single leaf column in an [MzTable] or [MzSliverTable].
///
/// Analogous to [DataColumn], an [MzColumn] defines a column's identity, width,
/// header, pin policy, and interactive capabilities, and also supplies per-row
/// cell callbacks indexed into the table's [MzTableDelegate]. Text columns
/// ([text], [richText], or formatted [value]) and painted columns ([paint])
/// render directly inside the row's render object without mounting a widget
/// per cell; [cellBuilder] mounts widgets on demand for visible columns.
///
/// ```dart
/// final columns = <MzColumn>[
///   MzColumn(
///     id: 'name',
///     title: 'Name',
///     width: const MzColumnWidth.flex(minExtent: 120),
///     text: (row) => people[row].name,
///   ),
///   MzColumn(
///     id: 'age',
///     title: 'Age',
///     numeric: true,
///     width: const MzColumnWidth.fixed(80),
///     value: (row) => people[row].age,
///   ),
/// ];
/// ```
///
/// See also:
///
///  * [MzColumnGroup], which groups leaf columns under stacked header bands.
///  * [MzColumnWidth], which defines column sizing strategies.
///  * [MzColumnType], which provides typed defaults for numbers, dates,
///    booleans, and choices.
@immutable
class MzColumn extends MzColumnNode {
  /// Creates an [MzColumn].
  ///
  /// At least one of [id] or [title] must be non-null; when [id] is omitted,
  /// [title] is used as the identifier. The [maxLines] and [headerMaxLines]
  /// arguments must be `null` or greater than `0`, [headerExtent] must be
  /// `null` or finite and non-negative, and [rowNumberStart] must be `null` or
  /// non-negative.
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

  /// Creates an [MzColumn] that paints sequential row numbers starting at
  /// [start] (`1` by default) for data rows.
  ///
  /// Group, custom, detail, and load-more rows are skipped in numbering and
  /// rendered blank. Numbers are painted directly without mounting cell
  /// widgets.
  ///
  /// Defaults to `id: rowNumberId`, `width: const MzColumnWidth.fixed(48)`,
  /// `pin: MzColumnPin.leading`, `title: '#'`, `numeric: true`, and
  /// `actions: const {}` (disabling sort, resize, reorder, pin, hide, and
  /// menu). Clipboard copy/cut/paste, select-all, and exports exclude this
  /// column.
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

  /// Returns a copy of this column with [width] replaced and all other settings
  /// preserved.
  ///
  /// Delegates to [copyWith]. Subclasses override [copyWith] to preserve their
  /// runtime type and custom fields; in debug mode, returning a different
  /// `runtimeType` triggers an assertion error.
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

  /// Returns a copy of this [MzColumn] with the specified fields replaced.
  ///
  /// Subclasses override this method to preserve their runtime type and
  /// additional fields when called by [withWidth] or column change helpers.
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

  /// The default [id] assigned by [MzColumn.rowNumber].
  static const Object rowNumberId = '\u0000mz-row-number';

  /// Unique identifier for this column within its table.
  ///
  /// Used as the lookup key in [MzColumnSolution.widthById], sort keys,
  /// filters, pinning, and reorder events. Defaults to [title] when omitted.
  final Object id;

  /// Whether this column displays numeric data.
  ///
  /// End-aligns default cell text and header labels unless overridden by
  /// [cellStyle], [headerStyle], or [type]. Defaults to `false`.
  final bool numeric;

  /// The column's pin policy resolved during [MzColumnPlan.solve].
  ///
  /// Defaults to [MzColumnPin.none].
  final MzColumnPin pin;

  /// The effective width specification for this column.
  ///
  /// Resolves to the explicit width passed to the constructor, else
  /// [MzColumnType.width], else `const MzColumnWidth.flex()`.
  MzColumnWidth get width =>
      _width ?? type?.width ?? const MzColumnWidth.flex();
  final MzColumnWidth? _width;

  /// Builder that creates a widget for each visible cell in this column.
  ///
  /// Mounted only while the column is within the active horizontal window.
  /// Unlike painted text ([text] and [value]), which receives `8` px default
  /// horizontal padding and [textAlignment], built widgets fill the entire cell
  /// unless [cellStyle] (or [MzTableThemeData.cellStyle]) provides padding and
  /// alignment.
  final MzColumnCellBuilder? cellBuilder;

  /// Builder that creates the default widget for this column's header cell
  /// when [MzTableHeader.cellBuilder] does not supply one.
  final WidgetBuilder? headerBuilder;

  /// The resolved alignment of the default header label within its header cell.
  ///
  /// Uses [MzCellStyle.alignment] from [headerStyle] when set, else
  /// [AlignmentDirectional.centerEnd] when [numeric] is `true`, else `null`
  /// (deferring to [MzTableHeaderCellThemeData.alignsWithCells] or start
  /// alignment).
  AlignmentGeometry? get headerAlignment =>
      headerStyle?.alignment ??
      (numeric ? AlignmentDirectional.centerEnd : null);

  /// Maximum number of lines to which the default header label may wrap.
  ///
  /// When `null`, wraps to a single line. Must be greater than `0` when set.
  /// Headers with [MzTableHeader.autoHeight] enabled grow vertically to fit.
  final int? headerMaxLines;

  /// Minimum unscaled header height in logical pixels required by this column's
  /// header cell.
  ///
  /// Scaled by [TextScaler.scale]; the table header row is at least as tall as
  /// the largest [headerExtent] among visible columns. Must be finite and
  /// non-negative when set; `null` declares no minimum height.
  final double? headerExtent;

  /// State-aware style (fill, border, padding, alignment, and text style) for
  /// this column's header cell.
  ///
  /// When `null`, falls back to [cellStyle], then to
  /// [MzTableHeaderCellThemeData.style]. Its text style merges over
  /// [MzTableHeaderCellThemeData.labelStyle], its alignment drives
  /// [headerAlignment], and its padding replaces
  /// [MzTableHeaderCellThemeData.labelPadding].
  final MzCellStyle? headerStyle;

  /// State-aware style (fill, border, text style, mouse cursor, padding, and
  /// alignment) for data cells in this column.
  ///
  /// Painted and laid out directly by the row render object without mounting a
  /// widget per cell. When `null`, falls back to [MzTableThemeData.cellStyle].
  final MzCellStyle? cellStyle;

  /// Custom vertical divider painted along the trailing edge of this column's
  /// cells (including header and footer cells) in place of
  /// [MzTableBorder.column].
  ///
  /// Supplying [BorderSide.none] suppresses the divider; `null` inherits the
  /// table border. Standard boundary rules ([MzTableBorder.outerColumns] and
  /// [MzTableBorder.columnAtRegionEnds]) still apply, and horizontally merged
  /// cells draw the divider of their last covered column.
  final BorderSide? divider;

  /// Set of interactive actions permitted on this column through table
  /// features.
  ///
  /// Defaults to [MzColumnAction.defaults] (all actions except
  /// [MzColumnAction.minimize]). Feature-level predicates such as
  /// [MzColumnResizing.canResize] and [MzTableSorting.canSort] can further
  /// customize availability, and [MzColumnMenu.builder] can filter menu items.
  final Set<MzColumnAction> actions;

  /// Returns whether [actions] contains [action].
  @internal
  bool can(MzColumnAction action) => actions.contains(action);

  /// Callback that extracts plain display text for a data row index.
  ///
  /// Falls back to [MzColumnType.text] when not set directly. Painted directly
  /// by the row render object without mounting a widget per cell.
  String Function(int row)? get text => _text ?? type?.text;
  final String Function(int row)? _text;

  /// Callback that returns a styled [TextSpan] for a data row index.
  ///
  /// Painted directly without mounting a widget per cell, inheriting
  /// [maxLines], [textOverflow], [textAlignment], and [cellStyle]'s base text
  /// style. Returning `null` (or leaving this `null`) falls back to [text].
  /// Clipboard copy, export, filtering, and overflow tooltips still read [text]
  /// (or formatted [value]), and cells with pending edits render as plain text.
  ///
  /// Because painted text lays out a `dart:ui` paragraph without child widgets,
  /// [WidgetSpan] children are not supported (an [ArgumentError] is thrown) and
  /// gesture recognizers on spans are ignored; use [cellBuilder] when inline
  /// widgets or tap links are needed.
  final TextSpan? Function(int row)? richText;

  /// The effective alignment of painted [text] inside the cell's padding.
  ///
  /// Resolves from [MzCellStyle.alignment] on [cellStyle], then
  /// [MzColumnType.textAlignment], then [AlignmentDirectional.centerEnd] when
  /// [numeric] is `true`, otherwise [AlignmentDirectional.centerStart].
  AlignmentGeometry get textAlignment =>
      cellStyle?.alignment ??
      type?.textAlignment ??
      (numeric
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart);

  /// Maximum number of lines to which painted cell text may wrap, or `null` for
  /// unlimited lines.
  ///
  /// Must be `null` or greater than `0`. Defaults to `1`. Fixed-height rows
  /// display as many lines as fit; variable-height rows grow to accommodate
  /// wrapped lines.
  final int? maxLines;

  /// Visual overflow strategy when painted cell text exceeds [maxLines].
  ///
  /// Defaults to [TextOverflow.ellipsis]. [TextOverflow.clip] avoids ellipsis
  /// shaping for maximum paint performance.
  final TextOverflow textOverflow;

  /// Whether this column contributes to measuring variable-height rows (when
  /// `itemExtent` is `null`).
  ///
  /// Variable-height rows measure driving columns across every row—even
  /// outside the horizontal column cache window
  /// ([MzTablePerformance.columnCacheExtent])—and lay out non-driving columns
  /// at the resulting row height. When `null` (the default), [drivesRowHeight]
  /// resolves to `false` for single-line text columns (`maxLines == 1`) and
  /// paint-only columns, and `true` otherwise. Setting this to `false` on
  /// fixed-height widget columns allows them to window horizontally as well.
  ///
  /// The text, [cellFormat] and cell style of a driving column are read for
  /// every row in view whenever the table builds, wherever the column is. In a
  /// table with many columns, let only those with long texts drive the height.
  final bool? drivesHeight;

  /// Whether this column's header cell remains built while scrolled outside the
  /// header row's horizontal column window
  /// ([MzTablePerformance.columnCacheExtent]).
  ///
  /// Analogous to [Visibility.maintainState]: the header cell stays mounted and
  /// laid out (without painting) so stateful header cells—such as timeline
  /// headers attaching a controller—remain active before scrolling into view.
  /// Defaults to `false`.
  final bool maintainHeaderState;

  /// Whether each widget cell ([cellBuilder], [editor]) and widget header cell
  /// ([headerBuilder]) in this column is wrapped in a [RepaintBoundary].
  ///
  /// Analogous to [SliverChildBuilderDelegate.addRepaintBoundaries]: isolates
  /// animated or frequently repainting cells into their own layer at the cost
  /// of one layer per cell. Setting this to `false` lets static widget cells
  /// paint directly into their row's layer. Defaults to `true`.
  final bool addRepaintBoundaries;

  /// Whether this column effectively drives variable-height row measurement.
  ///
  /// Returns [drivesHeight] when non-null; otherwise returns `false` when
  /// [cellBuilder] is `null` and the column renders single-line text/value/rich
  /// text (`maxLines == 1`) or custom [paint] only, and `true` otherwise.
  bool get drivesRowHeight =>
      drivesHeight ??
      !(cellBuilder == null &&
          (((text != null || value != null || richText != null) &&
                  maxLines == 1) ||
              (text == null && richText == null && paint != null)));

  /// Callback that performs custom canvas painting inside each cell without
  /// mounting a widget.
  ///
  /// Painted beneath [text] when both are present. See [MzCellPaints] for
  /// built-in painters.
  final MzCellPaintCallback? paint;

  /// Listenable that triggers row repaints whenever it notifies.
  ///
  /// Intended for [paint] callbacks that read external state (such as hover or
  /// zoom level); rows repaint without rebuilding or re-laying out.
  final Listenable? repaint;

  /// Callback that returns the required cell width (including padding) for
  /// auto-fitting this column.
  ///
  /// Used by [MzColumnWidth.fit], the column menu's auto-fit action, and
  /// double-tapping a resize handle for widget ([cellBuilder]) or custom
  /// [paint] columns whose width cannot be inferred from [text]:
  ///
  /// ```dart
  /// measure: (measure, row) => 24 + 8 + measure.text(items[row].name) + 16,
  /// ```
  ///
  /// When `null`, auto-fit measures [text] (or formatted [value]) using
  /// [cellStyle]'s text style and cell padding.
  final MzCellMeasureCallback? measure;

  /// Callback that extracts the typed data value for a row index, used for
  /// sorting, filtering, grouping, and aggregation.
  ///
  /// Falls back to [MzColumnType.value] when not set directly.
  Object? Function(int row)? get value => _value ?? type?.value;
  final Object? Function(int row)? _value;

  /// Aggregate reduction displayed for this column in group rows
  /// ([MzTableGroup.aggregates]) and footer totals ([MzTableFooter.totals]).
  ///
  /// Declares the requested reduction; values are supplied by the application's
  /// data layer rather than computed by the table.
  final MzAggregate? aggregate;

  /// Callback that parses edited or pasted text into this column's value type.
  ///
  /// Falls back to [MzColumnType.parse]; when both are `null`, the raw text is
  /// kept. Invalid input throws a [FormatException].
  Object? Function(String text)? get parse => _parse ?? type?.parse;
  final Object? Function(String text)? _parse;

  /// Builder that creates an inline cell editor for [MzTableEditing] backed by
  /// [MzTableController.draft].
  ///
  /// Falls back to [MzColumnType.editor]. When both this and
  /// [MzTableEditing.editorFor] are `null`, cells in this column are read-only.
  MzCellEditorBuilder? get editor => _editor ?? type?.editor;
  final MzCellEditorBuilder? _editor;

  /// Validator that checks a candidate value before an inline edit commits.
  ///
  /// Returning `null` accepts the value; returning a [String] or an error
  /// [MzValidation] keeps the editor open with the message; returning a warning
  /// or info [MzValidation] accepts the value with a note on
  /// [MzCellEditEnd.validation]. Falls back to [MzColumnType.validate].
  MzCellValidator? get validate => _validate ?? type?.validate;
  final MzCellValidator? _validate;

  /// The filter input kind used for this column's filter control.
  ///
  /// Falls back to [MzColumnType.filterKind]; when both are `null`, defaults to
  /// text filtering for columns showing data.
  MzFilterInputKind? get filterKind => _filterKind ?? type?.filterKind;
  final MzFilterInputKind? _filterKind;

  /// The editing kind from [MzColumnType.editorKind], or `null` for text or
  /// custom editors.
  ///
  /// Controls shortcuts that act without opening an editor (such as toggling an
  /// [MzCellEditorKind.checkbox] cell with Space).
  MzCellEditorKind? get editorKind => type?.editorKind;

  /// Callback from [MzColumnType.editValue] that converts a stored or staged
  /// cell value ([MzTableEditing.pending]) into the initial editor value.
  Object? Function(Object? value)? get editValue => type?.editValue;

  /// Raw per-row value accessor from [MzColumnType.rawEditValue], unless this
  /// column's own [value] replaces the type's.
  @internal
  Object? Function(int row)? get rawEditValue =>
      _value == null ? type?.rawEditValue : null;

  /// Callback that returns per-row conditional formatting for painted cells,
  /// or `null` for default styling.
  ///
  /// Resolved with an empty state set for fill, border, and text style (such as
  /// via [MzCellStyle.from]).
  final MzCellStyle? Function(int row)? cellFormat;

  /// Callback that returns a hover tooltip message for a data row's cell, or
  /// `null` for none.
  ///
  /// Shown on mouse or stylus hover over painted and widget cells without
  /// mounting a tooltip widget per cell, styled by the ambient [TooltipTheme].
  /// Touch devices do not show hover tooltips because long press is reserved
  /// for row actions ([MzTableGestures.onRowLongPress]).
  final String? Function(int row)? tooltip;

  /// Optional tooltip message displayed when hovering over this column's header
  /// cell (for example, the full name of an abbreviated [title]).
  final String? headerTooltip;

  /// Placement override for this column's sort indicator in the header cell.
  ///
  /// When `null`, falls back to [MzTableHeaderCellThemeData.sortIconPosition]
  /// and then [MzSortIconPosition.end].
  final MzSortIconPosition? sortIconPosition;

  /// Whether truncated (ellipsized) painted cell text is shown in a hover
  /// tooltip.
  ///
  /// A non-null result from [tooltip] takes precedence. When `null`, inherits
  /// [MzCellTooltips.overflow] (disabled by default).
  final bool? overflowTooltip;

  /// Callback that returns a note (comment) string for a data row's cell, or
  /// `null`/empty for none.
  ///
  /// Painted cells with a note display a corner triangle in
  /// [MzTableCellThemeData.noteMarkerColor] and include the note in the hover
  /// tooltip after [tooltip] or [overflowTooltip]. Screen readers announce the
  /// note via [MzTableLocalizations.cellNote]. Runs per visible row and should
  /// stay O(1).
  final String? Function(int row)? noteOf;

  /// Predicate that returns whether the cell at a data row index is enabled.
  ///
  /// When `null`, every cell is enabled (subject to [MzRowStyle.enabled]).
  /// Disabled cells resolve styling with [WidgetState.disabled], ignore hover
  /// and [MzTableGestures.onCellTap], and report disabled semantics like a
  /// disabled [DataCell]. Runs during paint, hit testing, and semantics
  /// generation and should stay O(1).
  final bool Function(int row)? enabledOf;

  /// Callback that returns custom screen-reader text for a cell in place of its
  /// painted [text] or [cellBuilder] semantics, or `null` to read those.
  ///
  /// Falls back to [MzColumnType.semanticsText]. Useful for glyph or icon-only
  /// cells such as [MzColumnType.boolean].
  String? Function(BuildContext context, int row)? get semanticsText =>
      _semanticsText ?? type?.semanticsText;
  final String? Function(BuildContext context, int row)? _semanticsText;

  /// Human-readable column name used for the default header label, menus,
  /// column chooser, and exports.
  ///
  /// When `null`, [label] falls back to `'$id'`.
  final String? title;

  /// Whether this column provides [text] or [value] callbacks.
  @internal
  bool get showsData => text != null || value != null;

  /// Visibility rule within the nearest collapsible [MzColumnGroup].
  ///
  /// Defaults to [MzColumnGroupShow.always]. Ignored outside collapsible
  /// groups.
  final MzColumnGroupShow groupShow;

  /// Whether adjacent rows with equal values merge vertically into a single
  /// spanned cell.
  ///
  /// Compares rows by [value] (falling back to [text]), a row with staged or
  /// just edited values by those ([MzTableEditing.pending]); see [spanRowsWhen]
  /// for a custom predicate. Runs follow visible display order and break at
  /// group or open detail rows. Applies only to painted cells ([text], [value],
  /// or [MzTableStyle.painter]), fills with
  /// [MzTableCellThemeData.rowSpanColor], and keeps taps, cursor, and semantics
  /// per row. Defaults to `false`.
  final bool spanRows;

  /// Predicate that merges vertically adjacent rows when it returns `true`.
  ///
  /// Supplying a non-null predicate enables row spanning even when [spanRows]
  /// is `false` (see [spansRows]).
  final MzRowSpanPredicate? spanRowsWhen;

  /// Whether this column is hidden from layout and painting.
  ///
  /// Hidden columns remain listed in the column panel, column chooser, and
  /// menus so users can restore them via [MzColumnHiding.onChanged]. Defaults
  /// to `false`.
  final bool hidden;

  /// Whether this column is minimized to a narrow strip.
  ///
  /// Minimized columns occupy [MzTablePinning.minimizedExtent] pixels with a
  /// rotated title; tapping the strip requests restoration through
  /// [MzColumnHiding.onChanged], returning to [width]. Defaults to `false`.
  final bool minimized;

  /// Opaque application-specific metadata attached to this column (such as a
  /// field name or permission key).
  ///
  /// Ignored by the table.
  final Object? data;

  /// Starting number for row-number columns created with [MzColumn.rowNumber],
  /// or `null` for regular columns.
  ///
  /// Must be `null` or non-negative.
  final int? rowNumberStart;

  /// Whether this column merges adjacent cells vertically (`spanRows` or
  /// non-null [spanRowsWhen]).
  bool get spansRows => spanRows || spanRowsWhen != null;

  /// The display label painted in default headers: [title], or `'$id'` when
  /// [title] is `null`.
  String get label => title ?? '$id';

  /// Returns the user-facing column name for menus, chips, strips, and
  /// announcements, falling back to [untitled] when [title] is empty or a
  /// custom [headerBuilder] has none.
  @internal
  String labelOr(String untitled) => switch (title) {
    null when headerBuilder == null => '$id',
    null || '' => untitled,
    final title => title,
  };

  /// Callback that formats a typed value into display text for aggregates,
  /// exports, and [value]-only columns.
  ///
  /// Falls back to [MzColumnType.format]; when both are `null`, the table uses
  /// [defaultFormat].
  String Function(Object? value)? get format => _format ?? type?.format;

  /// Optional preset value type providing default [width], [textAlignment],
  /// [text], [value], [format], [parse], [semanticsText], [editor], [validate],
  /// and [filterKind].
  ///
  /// Explicit properties on this [MzColumn] take precedence over [type].
  final MzColumnType? type;
  final String Function(Object? value)? _format;

  /// Formats [value] into display text using the table's default rules.
  ///
  /// Formats `null` as `''`, exact integer-valued doubles without decimals,
  /// other doubles to two decimal places (suppressing `-0.00` for values
  /// rounding to zero), and all other values via `'$value'`.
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
  // A new columns list makes a new plan; the rows
  // read the cells again as they lay out, and no closure is compared.

  @override
  String toString() => 'MzColumn(id: $id, pin: $pin, width: $width)';
}

/// A header group node spanning one or more child [MzColumn] or nested
/// [MzColumnGroup] nodes.
///
/// The table header stacks group bands above the leaf header row according to
/// [MzTableHeaderCellThemeData.bandLayout]; data rows operate on leaf columns
/// only.
///
/// When [collapsible] is `true` and [MzTableHeader.onFoldChanged] is
/// configured, the group band displays a fold toggle that emits
/// [MzColumnFoldChange]. Leaf visibility inside the group follows
/// [MzColumn.groupShow] and [expanded]; if collapsing would hide every leaf,
/// the first non-hidden leaf remains visible so the group band and toggle stay
/// reachable.
///
/// ```dart
/// const MzColumnGroup(
///   id: 'q1',
///   label: 'Q1',
///   collapsible: true,
///   children: [
///     MzColumn(
///       id: 'jan',
///       title: 'Jan',
///       groupShow: MzColumnGroupShow.open,
///     ),
///     MzColumn(
///       id: 'q1_total',
///       title: 'Total',
///       groupShow: MzColumnGroupShow.always,
///     ),
///   ],
/// )
/// ```
///
/// See also:
///
///  * [MzColumn], a leaf column node.
///  * [MzColumnGroupShow], which controls child visibility when folded.
///  * [MzTableHeader.onFoldChanged], which receives expand/collapse requests.
@immutable
class MzColumnGroup extends MzColumnNode {
  /// Creates an [MzColumnGroup] with identifier [id] and child nodes
  /// [children].
  const MzColumnGroup({
    required this.id,
    required this.children,
    this.label,
    this.headerBuilder,
    this.collapsible = false,
    this.expanded = true,
  });

  /// Returns a copy of this [MzColumnGroup] with [children] replaced.
  MzColumnGroup withChildren(List<MzColumnNode> children) => MzColumnGroup(
    id: id,
    children: children,
    label: label,
    headerBuilder: headerBuilder,
    collapsible: collapsible,
    expanded: expanded,
  );

  /// Whether this group can expand and collapse via a header band toggle.
  ///
  /// Defaults to `false`. Requires [MzTableHeader.onFoldChanged] to display the
  /// toggle.
  final bool collapsible;

  /// Whether this [collapsible] group is currently expanded.
  ///
  /// Owned by the application and updated in response to
  /// [MzTableHeader.onFoldChanged] (for example with
  /// [MzColumnFoldChange.applyTo]). Defaults to `true`.
  final bool expanded;

  /// Unique stable identifier for this column group.
  final Object id;

  /// Optional display label painted in the group band when neither
  /// [MzTableHeader.groupCellBuilder] nor [headerBuilder] builds a widget.
  final String? label;

  /// Ordered child nodes (leaf [MzColumn] or nested [MzColumnGroup] nodes).
  final List<MzColumnNode> children;

  /// Builder that creates a custom widget for this group's header band cell
  /// when [MzTableHeader.groupCellBuilder] returns `null`.
  final WidgetBuilder? headerBuilder;

  @override
  String toString() =>
      'MzColumnGroup(id: $id, label: $label, children: ${children.length})';
}

/// Returns all leaf [MzColumn] nodes of [nodes] in depth-first order.
@internal
List<MzColumn> mzLeavesOf(List<MzColumnNode> nodes) => [
  for (final node in nodes)
    ...switch (node) {
      MzColumn() => [node],
      MzColumnGroup(:final children) => mzLeavesOf(children),
    },
];

/// [columns] in display order, each in the region [pinOf] gives for it.
@internal
List<MzColumn> mzDisplayOrder(
  List<MzColumn> columns,
  MzColumnPin Function(MzColumn column) pinOf,
) {
  // Each pin's place in the display order (MzColumnPin's order of values).
  int side(MzColumn c) => const [2, 0, 4, 2, 2, 1, 3][pinOf(c).index];
  return [for (var s = 0; s < 5; s++) ...columns.where((c) => side(c) == s)];
}

/// Returns the `(before, after)` display index pair of column [id] among
/// [shown] columns, or `null` when [all] contains no column [id].
///
/// When [id] is visible, returns `(place, place)`. When [id] is hidden or
/// collapsed, returns the gap `(after - 1, after)` between its visible
/// neighbors in the order of [solution], without one in pin-grouped order.
@internal
(int, int)? mzColumnPlaceOf(
  Object id,
  List<MzColumn> shown,
  List<MzColumn> all, [
  MzColumnSolution? solution,
]) {
  int placeOf(Object id) => shown.indexWhere((c) => c.id == id);
  final place = placeOf(id);
  if (place >= 0) return (place, place);
  final order = mzDisplayOrder(all, solution?.pinOf ?? (c) => c.pin);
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

/// Maps leaf [MzColumn] nodes of [nodes] through [map], preserving object
/// identity for groups whose children did not change.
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

/// Reorders the leaf columns of [nodes] to match [order] (appending any
/// unlisted leaves in their original order) while preserving [MzColumnGroup]
/// wrappers.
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

/// Returns the rendered content for [column] at data [row]: row number string,
/// [InlineSpan] from [MzColumn.richText], plain [MzColumn.text], or formatted
/// [MzColumn.value] (when [formatsValue] is `true`), or `null` if none applies.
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

/// Returns [mzCellContent] flattened to plain text (calling
/// [InlineSpan.toPlainText] for rich spans), or `null` if none applies.
@internal
String? mzCellText(
  MzColumn column,
  int row, {
  int Function(int row)? itemIndexOf,
}) => switch (mzCellContent(column, row, itemIndexOf: itemIndexOf)) {
  final InlineSpan span => span.toPlainText(),
  final text => text as String?,
};

// Default horizontal text padding (8 px each side) when no cellStyle padding
// is specified.
const EdgeInsets _kFitTextPadding = EdgeInsets.symmetric(horizontal: 8);

/// Returns a memoized [MzFitWidthOf] callback measuring [MzColumnWidth.fit]
/// columns against [rows] via [measure].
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

/// Yields data row indices for user-initiated auto-fit: currently visible rows
/// in [view] followed by any indices returned by [MzTableDelegate.fitRows].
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

/// Returns a measurer function computing the maximum logical-pixel width of a
/// column's header label and sampled data row cells through [cache].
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
    double text(String s, TextStyle st) {
      final p = cache.paragraph(s, st, direction, scaler);
      final w = p.width;
      p.discard();
      return w;
    }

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

/// Descriptor requesting that a column display an aggregate total in group
/// rows ([MzTableGroup.aggregates]) and footer totals ([MzTableFooter.totals]).
///
/// The table does not compute aggregates itself; values are supplied by the
/// application's data layer.
@immutable
class MzAggregate {
  const MzAggregate._(this.kind);

  /// Aggregate representing the sum of numeric values.
  static const sum = MzAggregate._(.sum);

  /// Aggregate representing the arithmetic mean of numeric values, or `null`
  /// when empty.
  static const avg = MzAggregate._(.avg);

  /// Aggregate representing the smallest comparable value.
  static const min = MzAggregate._(.min);

  /// Aggregate representing the largest comparable value.
  static const max = MzAggregate._(.max);

  /// Aggregate representing the count of non-null values.
  static const count = MzAggregate._(.count);

  /// The reduction kind represented by this aggregate.
  final MzAggregateKind kind;

  /// The short identifier name of [kind], suitable for labels.
  String get name => kind.name;

  @override
  bool operator ==(Object other) => other is MzAggregate && other.kind == kind;

  @override
  int get hashCode => kind.hashCode;
}

/// Built-in reduction kinds supported by [MzAggregate].
enum MzAggregateKind {
  /// Sum of numeric values.
  sum,

  /// Arithmetic mean of numeric values, or `null` when empty.
  avg,

  /// Smallest comparable value.
  min,

  /// Largest comparable value.
  max,

  /// Count of non-null values.
  count,
}

/// Signature for a builder ([MzTableStyle.column]) that returns the
/// [MzColumnStyle] for the leaf column identified by [columnId], or `null` for
/// default column styling.
typedef MzColumnStyleBuilder = MzColumnStyle? Function(Object columnId);

/// Visual overlay and pointer hover callbacks applied across all rows of a
/// single column ([MzTableStyle.column]).
///
/// Hover state changes repaint rows directly without rebuilding them.
@immutable
class MzColumnStyle with Diagnosticable {
  /// Creates an [MzColumnStyle].
  const MzColumnStyle({
    this.decoration,
    this.highlighted = false,
    this.onEnter,
    this.onExit,
  });

  /// State-aware [MzRowDecoration] painted over this column's cells in every
  /// row.
  ///
  /// Resolved with an empty state set at rest, and with [WidgetState.hovered]
  /// while a pointer hovers over any cell in the column. When a state resolves
  /// to `null`, paints nothing unless [highlighted] is `true`.
  final WidgetStateProperty<MzRowDecoration?>? decoration;

  /// Whether this column renders with highlighted styling.
  ///
  /// Uses [decoration] when it resolves to a non-null decoration, or falls back
  /// to [MzTableCellThemeData.highlightedColumnDecoration]. Defaults to
  /// `false`.
  final bool highlighted;

  /// Callback called when a mouse pointer enters any cell in this column.
  final PointerEnterEventListener? onEnter;

  /// Callback called when a mouse pointer exits this column's cells.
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
