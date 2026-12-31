/// @docImport 'package:mz_table/src/cells/mz_cell_geometry.dart';
/// @docImport 'package:mz_table/src/grouping/mz_table_grouping.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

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

/// A single column-aligned row rendered against an [MzColumnPlan], either
/// standalone outside a table or as a custom or group row inside one.
///
/// The row lays out [plan] at its available width using the ambient
/// [MzTableTheme] and synchronizes horizontal scrolling with an enclosing
/// [MzTableHorizontalScroll] while keeping pinned columns stationary. Without
/// an enclosing [MzTableHorizontalScroll], the row displays from offset `0.0`.
///
/// Three constructors correspond to distinct row roles:
///
///  * [MzTableRow.new] renders a data row at [index] using each column's
///    [MzColumn.text] and [MzColumn.cellBuilder].
///  * [MzTableRow.header] renders the column labels as a standalone header
///    row.
///  * [MzTableRow.cells] renders custom per-column content from [cellText] and
///    [cellBuilder], with optional [cellFormat], [columnSpan],
///    [semanticsLabel], [cellSemantics], and [autoHeight].
///
/// When an [MzTableRow.cells] widget is built inside a table (such as from
/// [MzTableDelegate.buildSpecialRow] or [MzTableGrouping.groupRowBuilder])
/// with the same [MzColumnPlan] obtained from [MzSliverTable.planOf], it
/// reuses the table's scope, text cache, pinned regions, and horizontal
/// scroll offsets directly. Standalone rows attach no built-in table gesture
/// handlers, selection, cursor, or editing support.
///
/// ```dart
/// MzTableRow.cells(
///   plan: MzSliverTable.planOf(context),
///   columnSpan: (column) => column.id == 'name' ? 2 : 1,
///   cellText: (column) => column.id == 'name' ? 'Subtotal' : null,
///   cellBuilder: (context, column) => const SizedBox.shrink(),
/// );
/// ```
///
/// See also:
///
///  * [MzColumnPlan], which defines the columns and pins laid out by this row.
///  * [MzTableHorizontalScroll], which links horizontal scrolling across
///    standalone rows and tables.
///  * [MzSliverTable.planOf], which retrieves the active [MzColumnPlan] inside
///    a table's custom or group row builder.
class MzTableRow extends StatefulWidget {
  /// Creates an [MzTableRow] displaying the data row at [index] across the
  /// columns in [plan].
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

  /// Creates an [MzTableRow] displaying the column labels of [plan] as a
  /// header row.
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

  /// Creates an [MzTableRow] rendering custom per-column cells across [plan].
  ///
  /// For each column, painted text from [cellText] takes precedence when
  /// non-null; otherwise [cellBuilder] builds a widget cell.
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

  /// The column layout plan defining which columns and pinned regions this row
  /// renders.
  final MzColumnPlan plan;

  /// The data row index passed to column callbacks when constructed with
  /// [MzTableRow.new].
  ///
  /// Defaults to `0`. Unused for [MzTableRow.header] and [MzTableRow.cells].
  final int index;

  /// The optional row identity exposed as [MzTableVicinity.rowKey] to widget
  /// cells in [MzTableRow.new].
  final Object? rowKey;

  /// The explicit height of the row in logical pixels.
  ///
  /// When `null`, falls back to the corresponding data, header, or footer row
  /// height from [MzTableThemeData].
  final double? height;

  /// Whether an [MzTableRow.cells] row expands vertically to fit its tallest
  /// cell.
  ///
  /// Defaults to `false`, fixing the row to [height] (or the theme default).
  /// When `true`, the row grows to the tallest widget or wrapped painted text
  /// cell (bounded by [MzColumn.maxLines]), never shrinking below [height] or
  /// the theme default. Inside a table, fixed [MzSliverTable.itemExtent]
  /// overrides this unless [MzSliverTable.itemExtentBuilder] returns `null`
  /// for the row.
  final bool autoHeight;

  /// Builder that creates a widget cell for columns where [cellText] returns
  /// `null` in [MzTableRow.cells].
  ///
  /// When `null`, columns without painted text render empty.
  final MzFooterCellBuilder? cellBuilder;

  /// Callback that returns painted text for a column in [MzTableRow.cells].
  ///
  /// Returning `null` falls back to [cellBuilder] for that column; returning
  /// an empty string paints an empty cell without building a widget.
  final String? Function(MzColumn column)? cellText;

  /// The optional semantics label announced for an [MzTableRow.cells] row.
  ///
  /// When `null`, screen readers read the row's cell semantics alone.
  final String? semanticsLabel;

  /// Callback that returns per-cell semantics metadata (enabled, selected,
  /// focused, or actions) for [MzTableRow.cells].
  ///
  /// Queried only when semantics are enabled. When `null`, cells carry no
  /// extra semantics state.
  final MzCellSemantics? Function(MzColumn column)? cellSemantics;

  /// Callback that returns a per-column [MzCellStyle] override merged over
  /// [MzColumn.cellStyle] for [MzTableRow.cells].
  final MzCellStyle? Function(MzColumn column)? cellFormat;

  /// Callback that returns how many consecutive visible columns a cell spans
  /// in [MzTableRow.cells], including itself.
  ///
  /// Returning `1` (or `null` callback) produces an unmerged cell. Spans stop
  /// at pinned region boundaries ([MzColumn.pin]), matching
  /// [MzMergedCells.columnSpan].
  final int Function(MzColumn column)? columnSpan;

  /// The row decoration painted for [MzTableRow.header] and [MzTableRow.cells]
  /// rows, overriding the theme's default decoration.
  final MzRowDecoration? decoration;

  /// The internal row role represented by this widget.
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
      ..add(DoubleProperty('height', height, defaultValue: null))
      ..add(
        FlagProperty('autoHeight', value: autoHeight, ifTrue: 'auto height'),
      )
      ..add(
        StringProperty('semanticsLabel', semanticsLabel, defaultValue: null),
      );
    for (final (n, v) in [('rowKey', rowKey), ('decoration', decoration)]) {
      properties.add(DiagnosticsProperty(n, v, defaultValue: null));
    }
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

// Holds a standalone row's own text cache and scaled theme cache; rows inside
// a table reuse the enclosing MzTableScope instead.
class _MzTableRowState extends State<MzTableRow> {
  MzTextCache? _textCache;
  ViewportOffset? _still;
  final MzTableThemeCache _themeCache = MzTableThemeCache();

  MzTextCache _takeCache() {
    if (_textCache == null) {
      PaintingBinding.instance.systemFonts.addListener(_clearText);
    }
    return _textCache = (_textCache ?? MzTextCache()).forContext(context);
  }

  void _clearText() => _textCache?.clear();

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_clearText);
    _textCache?.dispose();
    _still?.dispose();
    super.dispose();
  }

  // Cached horizontal offset record for standalone rows.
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
      textCache: _takeCache(),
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

// Wraps MzTableRow.cells callbacks with value equality to avoid redundant text
// layout passes.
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

/// An [InheritedWidget] that supplies group decoration [inset] and [radius] to
/// descendant [MzTableRow.cells] rows so their painted decoration stays inside
/// the group's card or gutter while columns stay aligned with the table.
@internal
final class MzRowDecorationInset extends InheritedWidget {
  /// Creates an [MzRowDecorationInset] providing [inset] and [radius] to
  /// [child].
  const MzRowDecorationInset({
    required super.child,
    super.key,
    this.inset,
    this.radius,
  });

  /// The horizontal inset applied to the row's own decoration paint.
  final EdgeInsets? inset;

  /// The clip radius applied to the row's own decoration paint.
  final BorderRadius? radius;

  /// Returns the nearest enclosing [MzRowDecorationInset], registering a
  /// dependency on [context], or `null` if none is present.
  static MzRowDecorationInset? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MzRowDecorationInset>();

  @override
  bool updateShouldNotify(MzRowDecorationInset oldWidget) =>
      inset != oldWidget.inset || radius != oldWidget.radius;
}
