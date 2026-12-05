import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/footer/mz_table_footer.dart';
import 'package:mz_table/src/header/mz_table_header.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_decoration.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_table_horizontal_scroll.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart';

/// One row of a table's columns outside any table: an app's own row over
/// the tables, between them or in a list of its own.
///
/// The row shows [plan] (the app's columns and pins, a value it makes
/// from its own columns, as a table does) at the row's width, in the
/// table theme around it, and scrolls sideways with the
/// [MzTableHorizontalScroll] above it, pinned columns staying put. With
/// no [MzTableHorizontalScroll] above, the row shows the start of its
/// columns.
///
/// - [MzTableRow.new] shows the data row at [index], as a table's row
///   does: its painted cells read the columns by index
///   (`MzColumn.text`) and `MzColumn.cellBuilder` builds its widget cells.
/// - [MzTableRow.header] shows the columns' labels, as a table's header.
/// - [MzTableRow.cells] shows the app's cells per column, as a table's
///   footer: a ruler, a summary, a toolbar per column. Each cell is
///   [cellText]'s painted text (no widget), styled by [cellFormat], else
///   [cellBuilder]'s widget; [columnSpan] merges a cell over the columns
///   after it; [semanticsLabel] and [cellSemantics] say what a screen
///   reader hears of the row and of its cells; [autoHeight] grows the
///   row to its content.
///
/// The row takes no input of its own: wrap it in the gesture detectors it
/// needs. A table's row features (selection, the cursor, editing, the
/// drag preview of a column move or resize) are the table's alone and do
/// not reach the row (§2.19 of the design, R23).
///
/// Inside a table, a special row or a group row
/// (`MzTableDelegate.buildSpecialRow`, `MzTableGrouping.groupRowBuilder`)
/// reads the table's own plan with [MzSliverTable.planOf]; an
/// [MzTableRow.cells] of that plan is then one of the table's rows: it
/// lays out as a data row does (the table's text cache, its pinned
/// regions and sideways scroll, the data rows' height and text), draws
/// no row lines of the border (its [decoration] does), and has one state
/// of its own: the theme's hovered layer while the mouse is over it.
///
/// ```dart
/// groupRowBuilder: (context, index, group) => MzTableRow.cells(
///   plan: MzSliverTable.planOf(context),
///   columnSpan: (column) => column.id == 'name' ? 2 : 1,
///   cellText: (column) => column.id == 'name'
///       ? '${group.value} (${group.count})'
///       : null,
///   cellBuilder: (context, column) => const AddLineButton(),
/// ),
/// ```
class MzTableRow extends StatefulWidget {
  /// The data row at [index] of [plan]'s columns.
  const MzTableRow({
    required this.plan,
    super.key,
    this.index = 0,
    this.rowKey,
    this.height,
  }) : role = MzTableRowRole.data,
       cellBuilder = null,
       cellText = null,
       cellFormat = null,
       columnSpan = null,
       decoration = null,
       semanticsLabel = null,
       cellSemantics = null,
       autoHeight = false;

  /// The labels of [plan]'s columns, as a table's header row.
  const MzTableRow.header({
    required this.plan,
    super.key,
    this.height,
    this.decoration,
  }) : role = MzTableRowRole.header,
       index = 0,
       rowKey = null,
       cellBuilder = null,
       cellText = null,
       cellFormat = null,
       columnSpan = null,
       semanticsLabel = null,
       cellSemantics = null,
       autoHeight = false;

  /// The app's cell for each of [plan]'s columns ([cellBuilder]'s widget,
  /// else [cellText]'s painted text), as a table's footer row; among a
  /// table's rows, as one of them.
  const MzTableRow.cells({
    required this.plan,
    super.key,
    this.cellBuilder,
    this.cellText,
    this.cellFormat,
    this.columnSpan,
    this.semanticsLabel,
    this.cellSemantics,
    this.height,
    this.autoHeight = false,
    this.decoration,
  }) : role = MzTableRowRole.footer,
       index = 0,
       rowKey = null;

  /// The columns and pins the row shows.
  final MzColumnPlan plan;

  /// The row index the columns read the data row's cells at.
  final int index;

  /// The data row's identity, which its widget cells see
  /// (`MzTableVicinity.rowKey`).
  final Object? rowKey;

  /// The row's height; null for the theme's (the data, header or footer
  /// height of `MzTableThemeData`).
  final double? height;

  /// Whether an [MzTableRow.cells] row grows to its content: its tallest
  /// cell, in every column wherever it shows (a widget cell's height,
  /// painted text wrapped to its column's `MzColumn.maxLines`), never
  /// shorter than [height] or the theme's, as `MzTableHeader.autoHeight`
  /// grows the header to its tallest label. In a table, the table's list
  /// measures the row, unless the table gives it a fixed height
  /// (`MzSliverTable.itemExtent`; an `itemExtentBuilder` that answers
  /// null for it leaves it to its content). False: the row is [height]
  /// tall.
  final bool autoHeight;

  /// The widget of a column's cell that [cellText] does not paint, for
  /// [MzTableRow.cells]; null for an empty cell.
  final MzFooterCellBuilder? cellBuilder;

  /// The painted text of a column's cell, for [MzTableRow.cells], read as
  /// the row lays out (as `MzColumn.text`); null builds [cellBuilder]'s
  /// widget there instead (an empty string paints an empty cell).
  final String? Function(MzColumn column)? cellText;

  /// What a screen reader says of the row, for [MzTableRow.cells]; null
  /// for its cells' words alone.
  final String? semanticsLabel;

  /// What a screen reader hears of a column's cell state (enabled,
  /// selected, focused, its actions), for [MzTableRow.cells]; asked only
  /// while semantics are on. Null for none.
  final MzCellSemantics? Function(MzColumn column)? cellSemantics;

  /// A column's own cell style in the row, over the column's
  /// `MzColumn.cellStyle` (as `MzColumn.cellFormat` is for a data row):
  /// its text style, alignment, padding and fill.
  final MzCellStyle? Function(MzColumn column)? cellFormat;

  /// How many shown columns a column's cell spans, counting itself (1 for
  /// a plain cell), for [MzTableRow.cells]; the columns it covers show
  /// nothing of their own. A span ends where the columns' region (their
  /// `MzColumn.pin`) changes, as `MzMergedCells.columnSpan`'s does.
  final int Function(MzColumn column)? columnSpan;

  /// A header or cells row's own decoration, over the theme's.
  final MzRowDecoration? decoration;

  /// What the row shows.
  @internal
  final MzTableRowRole role;

  @override
  State<MzTableRow> createState() => _MzTableRowState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('plan', plan))
      ..add(EnumProperty('role', role))
      ..add(IntProperty('index', index))
      ..add(DiagnosticsProperty('rowKey', rowKey, defaultValue: null))
      ..add(DoubleProperty('height', height, defaultValue: null))
      ..add(
        FlagProperty('autoHeight', value: autoHeight, ifTrue: 'auto height'),
      )
      ..add(
        StringProperty('semanticsLabel', semanticsLabel, defaultValue: null),
      )
      ..add(DiagnosticsProperty('decoration', decoration, defaultValue: null));
    for (final (n, f) in [
      ('cellBuilder', cellBuilder),
      ('cellText', cellText),
      ('cellFormat', cellFormat),
      ('columnSpan', columnSpan),
      ('cellSemantics', cellSemantics),
    ]) {
      properties.add(ObjectFlagProperty<Function>.has(n, f));
    }
  }
}

/// The row's own text cache and its theme at the text scale, kept while
/// their inputs are the same values, as a table's State keeps them (§1 of
/// the design, R12). A row of the table around it has neither: it lays
/// out in the table's.
class _MzTableRowState extends State<MzTableRow> {
  MzTextCache? _textCache;
  ViewportOffset? _still;
  final MzTableThemeCache _themeCache = MzTableThemeCache();

  MzTextCache get _cache => _textCache ??= () {
    PaintingBinding.instance.systemFonts.addListener(_clearText);
    return MzTextCache();
  }();

  void _clearText() => _textCache?.clear();

  @override
  void dispose() {
    if (_textCache case final cache?) {
      PaintingBinding.instance.systemFonts.removeListener(_clearText);
      cache.dispose();
    }
    _still?.dispose();
    super.dispose();
  }

  /// The row's sideways offsets: the ancestor's for the body; the plain
  /// pins do not scroll, and a scroll area shows its start.
  MzTableHorizontalOffsets? _horizontal;

  MzTableHorizontalOffsets _offsetsFor(ViewportOffset body) {
    final last = _horizontal;
    if (last != null && identical(last.body, body)) return last;
    return _horizontal = (body: body, leading: null, trailing: null);
  }

  @override
  Widget build(BuildContext context) {
    final widget = this.widget;
    final plan = widget.plan;
    // Among the rows of the table whose plan it shows, a cells row is one
    // of them (the table's scope, its regions and sideways scroll), as
    // the table's own rows are; it depends on nothing here, its row does.
    final table = widget.role == .footer
        ? context.getInheritedWidgetOfExactType<MzTableScope>()
        : null;
    final inTable = table != null && identical(table.plan, plan);
    final paint = inTable ? MzRowDecorationInset.maybeOf(context) : null;
    final row = RawMzTableRow(
      role: inTable ? .custom : widget.role,
      index: widget.index,
      rowKey: widget.rowKey,
      extent: widget.height,
      autoHeight: widget.autoHeight,
      cellText: switch (widget.role) {
        .header => MzTableHeader.labels,
        .footer => _MzAppRowCells(
          widget.cellText,
          widget.cellFormat,
          widget.columnSpan,
          widget.cellSemantics,
        ),
        _ => null,
      },
      cellBuilder: widget.cellBuilder,
      decoration: widget.decoration,
      decorationInset: paint?.inset,
      decorationRadius: paint?.radius,
      label: widget.semanticsLabel,
    );
    if (inTable) return row;
    final body =
        MzTableHorizontalScroll.maybePositionOf(context) ??
        (_still ??= ViewportOffset.zero());
    final theme = _themeCache.resolve(context);
    return MzTableScope(
      plan: plan,
      textDirection: Directionality.of(context),
      columns: plan.columns,
      theme: theme,
      textCache: _cache,
      textStyle: _themeCache.textStyle,
      textScaler: _themeCache.textScaler,
      horizontal: _offsetsFor(body),
      style: null,
      columnCacheExtent: MzTablePerformance.defaultColumnCacheExtent,
      // A row node is a table's child (Flutter's semantics checks it): an
      // app row is a table of one row, as `RenderTable` gives its rows a
      // table node.
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        role: .table,
        child: row,
      ),
    );
  }
}

/// The painted cells of an [MzTableRow.cells]: the app's callbacks,
/// compared by `==` (a builder's same callbacks lay no text out again).
@immutable
final class _MzAppRowCells extends MzTableRowCellText {
  const _MzAppRowCells(this.text, this.format, this.span, this.semantics);

  final String? Function(MzColumn column)? text;
  final MzCellStyle? Function(MzColumn column)? format;
  final int Function(MzColumn column)? span;
  final MzCellSemantics? Function(MzColumn column)? semantics;

  @override
  String? textOf(MzColumnPlan plan, MzColumn column, double width) =>
      text?.call(column);

  @override
  MzCellStyle? styleOf(MzColumn column) => format?.call(column);

  @override
  bool get spans => span != null;

  @override
  int spanOf(MzColumn column) => span?.call(column) ?? 1;

  @override
  MzCellSemantics? semanticsOf(MzColumn column) => semantics?.call(column);

  Object get _fields => (text, format, span, semantics);

  @override
  bool operator ==(Object other) =>
      other is _MzAppRowCells && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;
}

/// Carries a group decoration's [inset] and [radius] to an [MzTableRow.cells]
/// custom row so its columns stay aligned with the table while its own paint
/// stays inside the group's card or gutter.
@internal
final class MzRowDecorationInset extends InheritedWidget {
  /// Passes [inset] and [radius] to [child].
  const MzRowDecorationInset({
    required super.child,
    super.key,
    this.inset,
    this.radius,
  });

  /// Horizontal inset for the row's own decoration paint.
  final EdgeInsets? inset;

  /// Clip radius for the row's own decoration paint.
  final BorderRadius? radius;

  /// Nearest [MzRowDecorationInset], registering a dependency on it.
  static MzRowDecorationInset? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MzRowDecorationInset>();

  @override
  bool updateShouldNotify(MzRowDecorationInset oldWidget) =>
      inset != oldWidget.inset || radius != oldWidget.radius;
}
