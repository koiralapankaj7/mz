import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzReorderSemanticActions;
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/rendering/mz_cell_parent_data.dart';
import 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_decoration.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableIconRole;

/// Builds the widget of [column]'s cell in a header or footer row; null
/// for an empty cell.
typedef MzTableRowCellBuilder = Widget? Function(
  BuildContext context,
  MzColumn column,
);

/// Builds the widget of [group]'s cell in a band of column groups, the
/// cell ending at column [end] (in the order the row shows them); null
/// paints the group's label.
typedef MzTableGroupCellBuilder = Widget? Function(
  BuildContext context,
  MzColumnGroup group,
  Object end,
);

// The size of a minimized column's expand marker without a toggle theme
// size: the table's icon size (`MzCellIcon`'s 16).
const double _kMarkerIconSize = 16;

/// One row of a table: a [RenderMzTableRow] over the table's columns,
/// with its widget cells made for the columns it shows.
///
/// Follows `RichText` for the ambient values (a new plan or theme updates
/// the render object with no build of the row) and
/// `SliverMultiBoxAdaptorWidget` for its children, made inside the row's
/// layout for its window's columns only.
///
/// A data row reads its painted cells by [index] and builds
/// `MzColumn.cellBuilder` cells; a header, footer or app row
/// ([MzTableRowRole.custom]) paints [cellText] and builds [cellBuilder]; a
/// band row paints its groups' labels and builds [groupCellBuilder] or
/// `MzColumnGroup.headerBuilder`. A minimized column's header cell is its
/// strip's expand marker.
@internal
class RawMzTableRow extends RenderObjectWidget {
  /// Creates a [RawMzTableRow]: a row of the table around [key]'s context.
  const RawMzTableRow({
    required this.role,
    super.key,
    this.index = 0,
    this.rowKey,
    this.groupKey,
    this.rowDepth = 0,
    this.extent,
    this.autoHeight = false,
    this.cellText,
    this.cellBuilder,
    this.decoration,
    this.groupCellBuilder,
    this.selected = false,
    this.semanticsActions,
    this.reorderable = false,
    this.checkboxColumn,
    this.onCheckboxTap,
    this.onCellTap,
    this.label,
    this.itemIndex,
    this.disclosure,
    this.onToggle,
    this.headerWords,
    this.decorationInset,
    this.decorationRadius,
    this.lines,
    this.geometry,
    this.keepMounted = const {},
    this.onOpenStrip,
  });

  /// The table's merged cells, for a data row; null when none merge.
  final MzCellGeometry? geometry;

  /// A header row's words for each cell (its sort state, its tap and the
  /// column menu's action); null for none.
  final MzHeaderCellWords? Function(MzColumn column)? headerWords;

  /// Keeps the row's own paint (fills, lines, selection, hover, focus)
  /// inside a decorated group (`MzGroupDecoration.rowInset`); only its
  /// left and right apply.
  final EdgeInsets? decorationInset;

  /// The corners of the row's own paint (`MzGroupDecoration.rowRadius` on
  /// a group's first and last rows).
  final BorderRadius? decorationRadius;

  /// The row's top and bottom lines where its group changes them; null
  /// for the border's.
  final MzRowLines? lines;

  /// Opens a minimized column from its header strip (a screen reader's
  /// tap; a pointer's comes through the row's taps); null when strips do
  /// not open.
  final ValueChanged<Object>? onOpenStrip;

  /// A group row's label ([MzTableRowRole.group]).
  final String? label;

  /// A data row's place among the data rows, for its row number
  /// (`MzTableDelegate.itemIndexOf`); null for [index].
  final int? itemIndex;

  /// The row's expand / collapse marker; null for none.
  final MzRowDisclosure? disclosure;

  /// Opens or closes the row: a tap on its [disclosure], a screen
  /// reader's expand or collapse; null when it does not toggle.
  final VoidCallback? onToggle;

  /// What this row shows.
  final MzTableRowRole role;

  /// The data row's index in the delegate.
  final int index;

  /// The data row's key.
  final Object? rowKey;

  /// Optional group key for group rows or data rows belonging to a group.
  final Object? groupKey;

  /// Zero-based tree or group nesting depth for this row.
  final int rowDepth;

  /// The row's fixed height; null for the theme's.
  final double? extent;

  /// Whether a header, band or footer row without an [extent] grows to
  /// its tallest own cell (`MzTableHeader.autoHeight`).
  final bool autoHeight;

  /// The painted text of a header or footer cell.
  final MzTableRowCellText? cellText;

  /// The widget of a header or footer cell; for data rows, the columns'
  /// `cellBuilder`s build.
  final MzTableRowCellBuilder? cellBuilder;

  /// A header or footer row's own decoration, over the theme's.
  final MzRowDecoration? decoration;

  /// Whether the data row is selected (`DataRow.selected`); for a group
  /// row with a checkbox, whether all (true), none (false) or some (null)
  /// of its rows are, as a tristate `Checkbox.value`.
  final bool? selected;

  /// The row's own semantics actions (its swipe actions).
  final Map<CustomSemanticsAction, VoidCallback>? semanticsActions;

  /// Whether the row sits in a list that moves its rows
  /// (`MzSliverTable.rowReordering`): its node carries the list's move
  /// actions for it ([MzReorderSemanticActions]), beside its own.
  final bool reorderable;

  /// The widget of a band cell's group; null for a group's own
  /// `MzColumnGroup.headerBuilder`, then its painted label.
  final MzTableGroupCellBuilder? groupCellBuilder;

  /// The id of the checkbox column whose painted box shows [selected];
  /// null for none.
  final Object? checkboxColumn;

  /// Toggles the row from its checkbox (a screen reader's tap); null when the
  /// box cannot toggle (a disabled row).
  ///
  /// The row's node reads it through its element
  /// ([MzTableRowChildManager.onCheckboxTap]).
  final VoidCallback? onCheckboxTap;

  /// A screen reader's tap on a data cell of the row, by column, read as
  /// [onCheckboxTap] is ([MzTableRowChildManager.onCellTap]).
  final ValueChanged<Object>? onCellTap;

  /// The columns whose widget cells stay mounted (unpainted) out of the
  /// row's window: a filter row's boxes that Tab and the arrows reach.
  final Set<Object> keepMounted;

  /// Returns whether [column] may show a widget in this row: a data column's
  /// `MzColumn.cellBuilder`; in a header, [cellBuilder] or the column's
  /// `MzColumn.headerBuilder`, and a minimized column's marker; in a band,
  /// [groupCellBuilder] or the group's `MzColumnGroup.headerBuilder`; in a
  /// footer or an app row, [cellBuilder].
  ///
  /// A minimized data or footer cell shows none.
  bool buildsCell(
    MzColumn column, {
    MzColumnGroup? group,
    bool minimized = false,
    bool Function(Object id)? showsEditor,
  }) => switch (role) {
    .data =>
      !minimized &&
          (column.cellBuilder != null ||
              (showsEditor?.call(column.id) ?? false)),
    .header => minimized || cellBuilder != null || column.headerBuilder != null,
    .band =>
      group != null &&
          (groupCellBuilder != null || group.headerBuilder != null),
    .footer || .filter || .custom => !minimized && cellBuilder != null,
    .group || .placeholder => false,
  };

  Widget? buildCell(
    BuildContext context,
    MzTableRowCell cell, {
    bool Function(Object id)? showsEditor,
  }) {
    final c = cell.column;
    MzTableVicinity v() =>
        MzTableVicinity(row: index, column: c.id, rowKey: rowKey);
    return switch (role) {
      .data when showsEditor?.call(c.id) ?? false => _MzEditorCell(v()),
      .data when c.cellBuilder != null => _disclosed(
        context,
        c,
        _MzDataCell(c, v()),
      ),
      .header when cell.minimized => _marker(context, c),
      .header =>
        cellBuilder?.call(context, c) ?? c.headerBuilder?.call(context),
      .band when cell.group != null =>
        groupCellBuilder?.call(context, cell.group!, cell.end ?? c.id) ??
            cell.group!.headerBuilder?.call(context),
      .footer || .filter || .custom => cellBuilder?.call(context, c),
      _ => null,
    };
  }

  // [cell], the widget of [column]'s cell, past the [disclosure]'s indent
  // and marker when it is the disclosure's column, so a widget cell lines
  // up with a painted one (the row's text padding, then the lead).
  Widget _disclosed(BuildContext context, MzColumn column, Widget cell) {
    final d = disclosure;
    if (d == null || d.column != column.id) return cell;
    final theme = MzTableScope.of(context).theme;
    final dir = Directionality.of(context);
    final pad =
        ((column.cellStyle ?? theme.cellStyle)?.padding ??
                const EdgeInsets.symmetric(horizontal: 8))
            .resolve(dir);
    final start = (dir == .rtl ? pad.right : pad.left) + d.lead;
    var child = cell;
    if (d.expanded case final exp?) {
      final sz = theme.toggleTheme.iconSize ?? _kMarkerIconSize;
      child = ClipRect(
        child: Stack(
          fit: StackFit.passthrough,
          alignment: AlignmentDirectional.centerStart,
          children: [
            PositionedDirectional(
              start: 0,
              width: sz,
              height: sz,
              child: Center(
                child: MzTableThemeData.icon(
                  context,
                  exp ? MzTableIconRole.collapse : MzTableIconRole.expand,
                  size: sz,
                  color: theme.toggleTheme.iconColor,
                ),
              ),
            ),
            Padding(
              padding: EdgeInsetsDirectional.only(start: sz + kMzToggleGap),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: sz),
                child: cell,
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(start: start),
      child: child,
    );
  }

  Widget _marker(BuildContext context, MzColumn column) {
    final theme = MzTableScope.of(context).theme;
    final line = theme.border?.column;
    final marker = Padding(
      padding: EdgeInsetsDirectional.only(
        end: line == null || line.style == .none ? 0 : line.width,
      ),
      child: Center(
        child: MzTableThemeData.icon(
          context,
          MzTableIconRole.expand,
          size: theme.toggleTheme.iconSize ?? _kMarkerIconSize,
          color: theme.toggleTheme.iconColor,
        ),
      ),
    );
    final open = onOpenStrip;
    if (open == null) return marker;
    final s = MzTableLocalizations.of(context);
    return Semantics(
      button: true,
      label: column.labelOr(s.untitledColumn),
      hint: s.restoreColumn,
      onTap: () => open(column.id),
      excludeSemantics: true,
      child: marker,
    );
  }

  @override
  RenderObjectElement createElement() => MzTableRowElement(this);

  @override
  RenderMzTableRow createRenderObject(BuildContext context) {
    final scope = MzTableScope.of(context);
    return RenderMzTableRow(
      this,
      scope,
      scope.textDirection ?? Directionality.of(context),
      childManager: context as MzTableRowElement,
      moveActions: reorderable
          ? MzReorderSemanticActions.maybeOf(context)
          : null,
      cursorMarks: _marksOf(scope),
      editingColumn: _editingColumnOf(context, scope),
      edits: _editsOf(context, scope),
    );
  }

  bool _hasEditing(MzTableScope s) =>
      role == .data && (s.table == null || s.table!.editing != null);

  MzCursorRangeMarks? _marksOf(MzTableScope scope) => switch (role) {
    .data || .group || .header => scope.cursorMarks,
    _ => null,
  };

  MzRowEdits? _editsOf(
    BuildContext context,
    MzTableScope scope, {
    MzSliverTable? table,
  }) => _hasEditing(scope)
      ? MzTableEditScope.rowEditsOf(
          context,
          row: index,
          rowKey: rowKey,
          leaves: scope.plan.leaves,
          table: table,
        )
      : null;

  Object? _editingColumnOf(BuildContext context, MzTableScope scope) =>
      _hasEditing(scope)
      ? MzTableEditScope.editingColumnOf(context, index, rowKey)
      : null;

  @override
  void updateRenderObject(BuildContext context, RenderMzTableRow renderObject) {
    final scope = MzTableScope.of(context);
    renderObject.update(
      this,
      scope,
      scope.textDirection ?? Directionality.of(context),
      moveActions: reorderable
          ? MzReorderSemanticActions.maybeOf(context)
          : null,
      cursorMarks: _marksOf(scope),
      editingColumn: _editingColumnOf(context, scope),
      edits: _editsOf(context, scope),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(EnumProperty('role', role))
      ..add(IntProperty('index', index))
      ..add(DiagnosticsProperty('rowKey', rowKey, defaultValue: null));
  }
}

/// The element of a [RawMzTableRow]: it holds one child element per widget
/// cell of the row's window, keyed by column id, and makes, rebuilds or
/// removes them when the row's layout asks ([updateCells]).
///
/// Follows `SliverMultiBoxAdaptorElement` (widgets/sliver.dart), which
/// makes a sliver's children in `createChild` inside the sliver's layout,
/// and `LayoutBuilder`'s element (widgets/layout_builder.dart) for when the
/// built cells build again: a new row widget, or a change of the row's
/// own dependencies, schedules the row's layout callback
/// (`RenderObjectWithLayoutCallbackMixin.scheduleLayoutCallback`), and the
/// cells build in that layout, with what the layout read. A data cell
/// builds in its own context and depends on the columns itself
/// ([MzTableScope.cellColumnOf], an `InheritedModel` aspect), so only a
/// new row widget builds it again from here.
@internal
class MzTableRowElement extends RenderObjectElement
    implements MzTableRowChildManager {
  /// Creates an [MzTableRowElement] representing the element of [widget].
  MzTableRowElement(RawMzTableRow super.widget);

  @override
  RawMzTableRow get widget => super.widget as RawMzTableRow;

  @override
  RenderMzTableRow get renderObject => super.renderObject as RenderMzTableRow;

  @override
  VoidCallback? get onCheckboxTap => widget.onCheckboxTap;

  @override
  ValueChanged<Object>? get onCellTap => widget.onCellTap;

  /// A screen reader's "Edit" on the row's cell in [column]: asks the
  /// table to open its editor ([MzEditCellIntent] with the cell).
  @override
  void editCell(Object column) {
    Actions.maybeInvoke(this, MzEditCellIntent(cell: _placeOf(column)));
  }

  MzTableVicinity _placeOf(Object column) => MzTableVicinity(
    row: widget.index,
    column: column,
    rowKey: widget.rowKey,
  );

  // The widget cells, by column id, in the order the row asked for them.
  Map<Object, Element>? _cells;
  List<Element>? _mountedList;

  Map<Object, Element>? _ensureCells() {
    if (_mountedList case final list?) {
      _mountedList = null;
      final map = _cells ??= {};
      for (final e in list) {
        map[e.slot!] = e;
      }
    }
    return _cells;
  }

  // What the row's last layout asked each widget cell to show, by column
  // id, for a data row's cells to build again in place ([update]).
  Map<Object, MzTableRowCell>? _asked;
  Map<Object, MzTableRowCell>? _prevAsked;
  List<MzTableRowCell>? _mountedAsked;

  Map<Object, MzTableRowCell>? _ensureAsked() =>
      _asked ??= _mountedAsked == null
      ? null
      : {for (final c in _mountedAsked!) c.column.id: c};

  // Whether the cells build again in the row's next layout, as
  // the needs-build flag of `LayoutBuilder`'s element.
  bool _needsBuild = false;

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    final cells = renderObject.preMountCells();
    if (cells == null || cells.isEmpty) return;
    _mountedAsked = cells;
    final (idx, key, dir) = (
      widget.index,
      widget.rowKey,
      renderObject.textDirection,
    );
    final onTap = widget.onCellTap != null ? _tapCell : null;
    _mountedList = [
      for (final c in cells)
        updateChild(
          null,
          _MzCellSemantics(
            MzTableVicinity(row: idx, column: c.column.id, rowKey: key),
            c.column,
            1,
            c.textStyle,
            dir,
            c.alignment,
            c.column.semanticsText,
            onTap != null && (c.column.enabledOf?.call(idx) ?? true)
                ? onTap
                : null,
            null,
            editing: false,
            boundary: c.column.addRepaintBoundaries,
          ),
          c.column.id,
        )!,
    ];
  }

  @override
  bool needsCellUpdate(List<MzTableRowCell> cells) {
    if (_needsBuild) return true;
    if (_asked == null && identical(cells, _mountedAsked)) {
      return cells.any((c) => renderObject.showsEditor(c.column.id));
    }
    final asked = _ensureAsked();
    if (cells.isEmpty) {
      return (asked?.isNotEmpty ?? false) ||
          (_mountedList?.isNotEmpty ?? false) ||
          (_cells?.isNotEmpty ?? false);
    }
    if (asked == null || asked.length != cells.length) return true;
    final cellMap = _ensureCells();
    for (final c in cells) {
      final p = asked[c.column.id];
      final frame = cellMap?[c.column.id]?.widget as _MzCellSemantics?;
      if (p == null ||
          !identical(p.column, c.column) ||
          !identical(p.group, c.group) ||
          (p.minimized, p.end, p.textStyle, p.alignment) !=
              (c.minimized, c.end, c.textStyle, c.alignment) ||
          (frame?.editing ?? false) != renderObject.showsEditor(c.column.id)) {
        return true;
      }
    }
    return false;
  }

  @override
  bool buildsCell(
    MzColumn column, {
    MzColumnGroup? group,
    bool minimized = false,
  }) => widget.buildsCell(
    column,
    group: group,
    minimized: minimized,
    showsEditor: renderObject.showsEditor,
  );

  @override
  bool get hasAnyCells =>
      (_mountedList?.isNotEmpty ?? false) ||
      (_cells?.isNotEmpty ?? false) ||
      (_asked?.isNotEmpty ?? false) ||
      (_mountedAsked?.isNotEmpty ?? false);

  @override
  bool hasCell(Object columnId) =>
      _ensureCells()?.containsKey(columnId) ?? false;

  @override
  RenderBox? childOf(Object columnId) =>
      _ensureCells()?[columnId]?.renderObject as RenderBox?;

  // What a screen reader says of [column]'s painted cell of [row] now,
  // read in the row's update (the build it is part of).
  String? _spokenNow(MzColumn column, int row) =>
      column.semanticsText?.call(this, row);

  @override
  String? semanticsTextOf(MzColumn column, int row) {
    String? text;
    // In the row's layout callback, as its cells build: the words may
    // read the row's inherited widgets (its localizations).
    owner!.buildScope(this, () => text = column.semanticsText?.call(this, row));
    return text;
  }

  @override
  void updateCells(List<MzTableRowCell> cells) {
    // Painted cells alone build nothing: no child to make or update.
    final cellMap = _ensureCells();
    if (cells.isEmpty && (cellMap == null || cellMap.isEmpty)) {
      _asked?.clear();
      _mountedAsked = null;
      return;
    }
    owner!.buildScope(this, () {
      final rebuild = _needsBuild;
      _needsBuild = false;
      final before = _ensureAsked();
      _mountedAsked = null;
      final nextAsked = (_prevAsked ?? <Object, MzTableRowCell>{})..clear();
      _prevAsked = before;
      _asked = nextAsked;
      for (final cell in cells) {
        nextAsked[cell.column.id] = cell;
      }
      List<Object>? dropped;
      for (final id in cellMap?.keys ?? const <Object>[]) {
        if (!nextAsked.containsKey(id)) (dropped ??= <Object>[]).add(id);
      }
      if (dropped != null) {
        dropped.forEach(_drop);
      }
      for (final cell in cells) {
        final asked = before?[cell.column.id];
        _build(
          cell,
          rebuild:
              rebuild ||
              asked == null ||
              !identical(asked.column, cell.column) ||
              asked.minimized != cell.minimized ||
              !identical(asked.group, cell.group) ||
              asked.end != cell.end,
          textStyle: asked?.textStyle,
        );
      }
      before?.clear();
    });
  }

  @override
  void restyleCells(List<MzTableRowCell> cells) {
    final asked = _ensureAsked();
    if (asked == null) return;
    _mountedAsked = null;
    final map = _ensureCells();
    for (final cell in cells) {
      final id = cell.column.id;
      if (asked[id]?.textStyle == cell.textStyle) continue;
      asked[id] = cell;
      if (map?[id] case final _MzCellElement el) {
        el.setRestyledTextStyle(cell.textStyle);
      }
    }
  }

  void _drop(Object id) {
    if (_ensureCells()?.remove(id) case final element?) {
      updateChild(element, null, null);
    }
  }

  // Builds the cell of [cell]'s column, as `Element.updateChild` does: a
  // cell already built keeps its build when the row's layout asks for it
  // again unless the cells build again ([rebuild]) or it shows something
  // else (another group, a minimized strip); a new text style updates
  // only the cell's `DefaultTextStyle`, around the same widget (whose
  // element then builds nothing). [textStyle] is the style the cell had
  // before.
  void _build(
    MzTableRowCell cell, {
    required bool rebuild,
    TextStyle? textStyle,
  }) {
    final id = cell.column.id;
    final existing = _ensureCells()?[id];
    final frame = existing?.widget as _MzCellSemantics?;
    final editing = renderObject.showsEditor(id);
    // A data widget cell's words and tap target for screen readers.
    final data =
        widget.role == .data &&
        !editing &&
        !cell.minimized &&
        cell.column.cellBuilder != null;
    final words = data ? cell.column.semanticsText : null;
    // The cell's tap is the row's, read as it comes: this element's.
    final onTap =
        data &&
            widget.onCellTap != null &&
            (cell.column.enabledOf?.call(widget.index) ?? true)
        ? _tapCell
        : null;
    final directData =
        data &&
        cell.textStyle == null &&
        (widget.disclosure == null || widget.disclosure!.column != id);
    final vicinity = _placeOf(id);
    final needsContent =
        frame == null ||
        rebuild ||
        frame.editing != editing ||
        (directData != (frame.dataColumn != null));
    Widget? content;
    int version;
    if (needsContent) {
      if (directData) {
        content = null;
      } else {
        final built = widget.buildCell(
          this,
          cell,
          showsEditor: renderObject.showsEditor,
        );
        if (built == null) return _drop(id);
        content = built;
      }
      version = (frame?.buildVersion ?? 0) + 1;
    } else if (textStyle == cell.textStyle &&
        frame.alignment == cell.alignment &&
        frame.onTap == onTap &&
        frame.words == words &&
        frame.vicinity == vicinity &&
        frame.textDirection == renderObject.textDirection) {
      return;
    } else {
      content = frame.child;
      version = frame.buildVersion;
    }
    (_cells ??= <Object, Element>{})[id] = updateChild(
      existing,
      _MzCellSemantics(
        vicinity,
        directData ? cell.column : null,
        version,
        cell.textStyle,
        renderObject.textDirection,
        cell.alignment,
        words,
        onTap,
        content,
        editing: editing,
        boundary: cell.column.addRepaintBoundaries,
      ),
      id,
    )!;
  }

  // A screen reader's tap on the widget cell of [column]: the row's cell
  // tap now.
  void _tapCell(Object column) => widget.onCellTap?.call(column);

  @override
  void update(RawMzTableRow newWidget) {
    final old = widget;
    super.update(newWidget);
    if ((old.onCheckboxTap == null) != (newWidget.onCheckboxTap == null) ||
        (old.onCellTap == null) != (newWidget.onCellTap == null)) {
      renderObject.markNeedsSemanticsUpdate();
    }
    renderObject.readCells(_spokenNow);
    final asked = _ensureAsked();
    if (asked == null || asked.isEmpty) return;
    final plan = renderObject.plan;
    final byId = plan.leavesById;
    var hasBand = false;
    for (final MapEntry(key: id, value: cell) in asked.entries) {
      if (cell.group != null) {
        hasBand = true;
        continue;
      }
      final col = byId[id];
      if (col == null) continue;
      final now = identical(col, cell.column)
          ? cell
          : (
              column: col,
              group: cell.group,
              end: cell.end,
              minimized: cell.minimized,
              textStyle: cell.textStyle,
              alignment: cell.alignment,
            );
      asked[id] = now;
      _build(now, rebuild: true);
    }
    if (hasBand) _scheduleCellBuild();
  }

  @override
  void performRebuild() {
    super.performRebuild();
    // A data or filter cell builds in its own context (its dependencies
    // are its own); a header, band or footer cell builds in the row's, so
    // the row's dependencies are its too.
    if (widget.role != .data && widget.role != .filter) {
      _scheduleCellBuild();
    }
  }

  // The cells build again in the row's next layout, as
  // `LayoutBuilder`'s element schedules its builder; a row that asked for
  // no widget cell lays out for nothing.
  void _scheduleCellBuild() {
    if (!renderObject.asksForCells) return;
    _needsBuild = true;
    renderObject.scheduleLayoutCallback();
  }

  @override
  void visitChildren(ElementVisitor visitor) =>
      (_mountedList ?? _cells?.values)?.forEach(visitor);

  @override
  void forgetChild(Element child) {
    _ensureCells()?.remove(child.slot);
    super.forgetChild(child);
  }

  @override
  void insertRenderObjectChild(RenderBox child, Object? slot) {
    renderObject.add(child);
    (child.parentData! as MzCellParentData).columnId = slot;
  }

  @override
  void moveRenderObjectChild(RenderBox c, Object? oldSlot, Object? newSlot) =>
      (c.parentData! as MzCellParentData).columnId = newSlot;

  @override
  void removeRenderObjectChild(RenderBox child, Object? slot) =>
      renderObject.remove(child);
}

class _MzCellSemantics extends RenderObjectWidget {
  const _MzCellSemantics(
    this.vicinity,
    this.dataColumn,
    this.buildVersion,
    this.textStyle,
    this.textDirection,
    this.alignment,
    this.words,
    this.onTap,
    this.child, {
    required this.editing,
    required this.boundary,
  });

  final MzTableVicinity vicinity;
  final MzColumn? dataColumn;
  final int buildVersion;
  final bool editing;
  final bool boundary;
  final TextStyle? textStyle;
  final TextDirection textDirection;
  final AlignmentGeometry? alignment;
  final String? Function(BuildContext context, int row)? words;
  final ValueChanged<Object>? onTap;
  final Widget? child;

  @override
  RenderObjectElement createElement() => _MzCellElement(this);

  @override
  _RenderMzCellSemantics createRenderObject(BuildContext context) =>
      _RenderMzCellSemantics(
        vicinity.column,
        words?.call(context, vicinity.row),
        _tapOf(context),
        textDirection,
        alignment,
        boundary: boundary,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMzCellSemantics renderObject,
  ) => renderObject.update(
    vicinity.column,
    // A stale row's words stay, as what its cell built does.
    words == null || MzTableEditScope.isInPlace(context, vicinity)
        ? words?.call(context, vicinity.row)
        : renderObject._words,
    _tapOf(context),
    textDirection,
    alignment,
    boundary: boundary,
  );

  VoidCallback? _tapOf(BuildContext context) => onTap == null
      ? null
      : () => context.mounted ? onTap!(vicinity.column) : null;
}

mixin _MzCellBuild on Element {
  Widget? _built;
  bool _asks = false;

  Widget _buildFor(MzTableVicinity cell, Widget? Function() build) {
    if (_built == null || (_asks && MzTableEditScope.isInPlace(this, cell))) {
      _built = build() ?? const SizedBox.shrink();
      _asks = false;
    }
    return _built!;
  }

  @override
  void markNeedsBuild() {
    _asks = true;
    super.markNeedsBuild();
  }
}

class _MzCellElement extends RenderObjectElement with _MzCellBuild {
  _MzCellElement(_MzCellSemantics super.widget);

  Element? _child;
  (TextStyle?,)? _restyled;

  void setRestyledTextStyle(TextStyle? style) {
    _restyled = (style,);
    markNeedsBuild();
  }

  @override
  _MzCellSemantics get widget => super.widget as _MzCellSemantics;

  @override
  _RenderMzCellSemantics get renderObject =>
      super.renderObject as _RenderMzCellSemantics;

  Widget _inner() {
    final child = switch (widget.dataColumn) {
      final col? => _buildFor(
        widget.vicinity,
        () => col.cellBuilder?.call(this, widget.vicinity),
      ),
      null => widget.child!,
    };
    final style = _restyled != null ? _restyled!.$1 : widget.textStyle;
    if (style == null && !widget.editing) return child;
    final parent = DefaultTextStyle.of(this);
    return DefaultTextStyle(
      style: parent.style.merge(style),
      textAlign: parent.textAlign,
      softWrap: parent.softWrap,
      overflow: parent.overflow,
      maxLines: parent.maxLines,
      textWidthBasis: parent.textWidthBasis,
      textHeightBehavior: parent.textHeightBehavior,
      child: child,
    );
  }

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    _child = updateChild(_child, _inner(), null);
  }

  @override
  void update(_MzCellSemantics newWidget) {
    final old = widget;
    super.update(newWidget);
    _restyled = null;
    if (newWidget.buildVersion != old.buildVersion ||
        !identical(newWidget.dataColumn, old.dataColumn) ||
        newWidget.vicinity != old.vicinity) {
      _built = null;
    }
    _child = updateChild(_child, _inner(), null);
  }

  @override
  void performRebuild() {
    super.performRebuild();
    _child = updateChild(_child, _inner(), null);
  }

  @override
  void visitChildren(ElementVisitor visitor) {
    if (_child != null) visitor(_child!);
  }

  @override
  void forgetChild(Element child) {
    _child = null;
    super.forgetChild(child);
  }

  @override
  void insertRenderObjectChild(RenderBox child, Object? slot) =>
      renderObject.child = child;

  @override
  void moveRenderObjectChild(RenderBox c, Object? from, Object? to) {}

  @override
  void removeRenderObjectChild(RenderBox child, Object? slot) =>
      renderObject.child = null;
}

class _RenderMzCellSemantics extends RenderShiftedBox {
  _RenderMzCellSemantics(
    this._columnId,
    this._words,
    this._onTap,
    this._textDirection,
    this._alignment, {
    required this._boundary,
  }) : _resolved = _alignment is Alignment
           ? _alignment
           : _alignment?.resolve(_textDirection),
       super(null);

  bool _boundary;
  Alignment? _resolved;
  AlignmentGeometry? _alignment;
  final Object _columnId;
  MzCellSemanticsTag? _cachedTag;
  MzCellSemanticsTag get _tag => _cachedTag ??= MzCellSemanticsTag(_columnId);
  String? _words;
  VoidCallback? _onTap;
  TextDirection _textDirection;

  void update(
    Object columnId,
    String? words,
    VoidCallback? onTap,
    TextDirection textDirection,
    AlignmentGeometry? alignment, {
    required bool boundary,
  }) {
    assert(columnId == _columnId, 'cell semantics slot columnId cannot change');
    if (boundary != _boundary) {
      _boundary = boundary;
      parent?.markNeedsPaint();
      markNeedsPaint();
      markNeedsCompositingBitsUpdate();
    }
    final dirChanged = textDirection != _textDirection;
    final alignChanged = alignment != _alignment;
    final semChanged =
        dirChanged || words != _words || (onTap == null) != (_onTap == null);
    final layoutChanged =
        alignChanged || (dirChanged && _alignment is! Alignment?);
    _alignment = alignment;
    _textDirection = textDirection;
    if (alignChanged || dirChanged) {
      _resolved = alignment?.resolve(textDirection);
    }
    _words = words;
    _onTap = onTap;
    if (layoutChanged) markNeedsLayout();
    if (semChanged) markNeedsSemanticsUpdate();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    if (_alignment == null) return child.getDryLayout(constraints);
    if (constraints.isTight) return constraints.biggest;
    final childSize = child.getDryLayout(constraints.loosen());
    return constraints.constrain(_alignedSize(constraints, childSize));
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final resolved = _resolved;
    if (resolved == null) {
      child.layout(constraints, parentUsesSize: true);
      size = child.size;
      (child.parentData! as BoxParentData).offset = Offset.zero;
      return;
    }
    child.layout(constraints.loosen(), parentUsesSize: true);
    size = constraints.isTight
        ? constraints.biggest
        : constraints.constrain(_alignedSize(constraints, child.size));
    final dx = size.width - child.size.width;
    final dy = size.height - child.size.height;
    (child.parentData! as BoxParentData).offset = Offset(
      (resolved.x + 1) * 0.5 * dx,
      (resolved.y + 1) * 0.5 * dy,
    );
  }

  // RenderPositionedBox's size: the constraints' largest, the child's
  // where they are unbounded.
  static Size _alignedSize(BoxConstraints constraints, Size child) => Size(
    constraints.maxWidth == double.infinity ? child.width : double.infinity,
    constraints.maxHeight == double.infinity ? child.height : double.infinity,
  );

  bool get _ownNode => _words != null || _onTap != null;

  // The cell's own layer (_MzCellFrame).
  @override
  bool get isRepaintBoundary => _boundary;

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    // The column's words replace the widget's.
    if (_words == null) super.visitChildrenForSemantics(visitor);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (!_ownNode) {
      config.addTagForChildren(_tag);
      return;
    }
    config.isSemanticBoundary = true;
    if (_onTap != null) {
      // A tappable cell is a button, as a 1.x cell with a tap was.
      config
        ..isMergingSemanticsOfDescendants = true
        ..isButton = true
        ..onTap = _tap;
    }
    if (_words case final words?) {
      config
        ..label = words
        ..textDirection = _textDirection;
    }
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    // The cell's own node carries its column's tag, as the nodes under a
    // tagging annotation do (the tags its parents gave are set first, as
    // the node is made).
    (node.tags ??= <SemanticsTag>{}).add(_tag);
    super.assembleSemanticsNode(node, config, children);
  }

  void _tap() => _onTap?.call();
}

// The widget in a data cell, built in its own context: as a list item is its
// own widget, an inherited widget the cell reads rebuilds that cell, and a
// change of the row's own inputs leaves it be.
abstract class _MzRowCell extends StatelessWidget {
  const _MzRowCell(this.vicinity);
  final MzTableVicinity vicinity;
  @override
  StatelessElement createElement() => _MzRowCellElement(this);
}

class _MzRowCellElement extends StatelessElement with _MzCellBuild {
  _MzRowCellElement(_MzRowCell super.widget);

  @override
  void update(_MzRowCell newWidget) {
    _built = null;
    super.update(newWidget);
  }

  @override
  Widget build() =>
      _buildFor((widget as _MzRowCell).vicinity, () => super.build());
}

// A data cell's widget. Its column is the one the row gave it: new columns
// reach it through the row, which every table build updates (contract A5). It
// depends on nothing of the table.
class _MzDataCell extends _MzRowCell {
  const _MzDataCell(this.column, super.vicinity);

  final MzColumn column;

  @override
  Widget build(BuildContext context) =>
      column.cellBuilder?.call(context, vicinity) ?? const SizedBox.shrink();
}

// The open editor of a data cell (`MzTableEditScope`): the table's
// `MzTableEditing.editorFor`, else its column's editor.
class _MzEditorCell extends _MzRowCell {
  const _MzEditorCell(super.vicinity);

  @override
  Widget build(BuildContext context) {
    final column = MzTableScope.cellColumnOf(context, vicinity.column);
    // The draft of the cell's row: a new controller, or the edit coming to
    // or leaving the row, builds the editor again.
    final draft = MzTableEditScope.draftOf(context, vicinity);
    final editor = column == null || draft == null
        ? null
        : MzTableEditScope.editorOf(
            MzTableEditScope.maybeOf(context)?.editing,
            column,
          );
    final built = editor?.call(context, vicinity, draft!);
    if (built == null) return const SizedBox.shrink();
    return mzWrapTableSemantics(
      context,
      target: (scopeId) => MzTableCellEditorTarget(
        scopeId: scopeId,
        rowIndex: vicinity.row,
        rowKey: vicinity.rowKey,
        columnId: vicinity.column,
      ),
      child: built,
    );
  }
}
