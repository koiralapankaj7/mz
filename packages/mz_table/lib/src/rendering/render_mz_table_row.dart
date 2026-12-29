import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart'
    show TapGestureRecognizer, kPrimaryButton;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show
        MzDragSourceMode,
        MzTreeGuides,
        MzTreeItemInfo,
        RenderMzSemanticsAnnotation;
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/pinning/mz_pin_shadow.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/mz_cell_parent_data.dart';
import 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/rendering/render_mz_header_bands.dart';
import 'package:mz_table/src/rendering/render_mz_table_row_hits.dart';
import 'package:mz_table/src/rendering/render_mz_table_row_paint.dart';
import 'package:mz_table/src/rendering/render_mz_table_row_semantics.dart';
import 'package:mz_table/src/rendering/render_mz_table_row_show_on_screen.dart';
import 'package:mz_table/src/rendering/render_mz_table_row_text.dart';
import 'package:mz_table/src/rows/mz_row_style.dart';
import 'package:mz_table/src/rows/mz_table_tree.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// The top and bottom lines of a data or group row where its group
/// changes them (each null for none), worked out by the table from its
/// border and the row's group.
typedef MzRowLines = ({BorderSide? top, BorderSide? bottom});

/// What a [RenderMzTableRow] shows: a data row of the delegate, the header
/// labels or the footer.
enum MzTableRowRole {
  /// A data row: its cells read the columns by row index.
  data,

  /// The header row: the columns' labels.
  header,

  /// A band of column groups above the header row, in an `MzHeaderBands`:
  /// the groups' labels, each over its leaves.
  band,

  /// The footer row: totals or the app's cells.
  footer,

  /// A group row (`MzTableGrouping`): the group's label across a run of
  /// columns, after its expand marker, and its aggregates in theirs.
  group,

  /// The filter row under the header (`MzTableFiltering.filterRow`): its
  /// cells are the columns' filter boxes, widgets only.
  filter,

  /// A row not loaded yet (`MzTablePlaceholder`): a skeleton bar in each
  /// of its cells, painted by the row (no widget per cell), and one
  /// semantics row that says it is loading (`RenderMzTableRow.label`).
  placeholder,

  /// An app's row among the table's rows (`MzTableRow.cells` in a special or
  /// group row): the data rows' height and text, none of the border's lines,
  /// with the app's painted text ([RenderMzTableRow.cellText]) and widget cells
  /// in the table's columns, as the 1.x table's custom rows.
  ///
  /// Its one state is the mouse over it (the theme's hovered layer); selection,
  /// the cursor and edits are the data rows'.
  custom,
}

/// The expand / collapse marker a row paints before the text of one of
/// its cells (a tree branch, a detail toggle, a group row's label), past
/// the cell's text padding and a [lead] (the nesting indent): the
/// disclosure of an `ExpansionTile`'s header, painted.
@immutable
final class MzRowDisclosure {
  /// Creates an [MzRowDisclosure]: a marker in the cell of [column] (the label
  /// cell of a group row when null), [lead] past its text padding; [expanded]
  /// null indents the text by [lead] with no marker (a tree leaf).
  const MzRowDisclosure({this.column, this.lead = 0, this.expanded, this.icon});

  /// The column whose cell shows the marker; null for a group row's
  /// label cell.
  final Object? column;

  /// The indent before the marker.
  final double lead;

  /// Whether the row shows its children (the collapse marker); null for
  /// none.
  final bool? expanded;

  /// The marker's glyph: the theme's collapse icon while [expanded], its
  /// expand icon otherwise (`MzTableIcons`).
  final IconData? icon;

  Object get _fields => (column, lead, expanded, icon);

  @override
  bool operator ==(Object other) =>
      other is MzRowDisclosure && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;
}

/// The gap between an expand / collapse marker and the text after it.
const double kMzToggleGap = 4;

/// The indent per nesting level of group and tree rows without a toggle
/// theme indent.
const double kMzTreeIndent = 16;

/// The painted text of a header, footer, group or app row's cells, compared
/// with `==` as `RenderParagraph` compares its `InlineSpan`: an equal one
/// lays no text out again.
// A class, not function types: a function compares by identity.
abstract class MzTableRowCellText {
  /// Creates an [MzTableRowCellText] for abstract const constructor, for const
  /// subclasses.
  const MzTableRowCellText();

  /// The text of [column]'s cell in a row [width] wide showing [plan];
  /// null for none.
  String? textOf(MzColumnPlan plan, MzColumn column, double width);

  /// Whether [column]'s cell is for a total, not for a label.
  bool isTotal(MzColumn column) => column.aggregate != null;

  /// [column]'s own cell style in this row, over the column's; null for
  /// none (an app row's `MzTableRow.cells` `cellFormat`).
  MzCellStyle? styleOf(MzColumn column) => null;

  /// Whether a cell may span the columns after it ([spanOf]).
  bool get spans => false;

  /// How many shown columns [column]'s cell spans, counting itself, with
  /// [spans] (an app row's `MzTableRow.cells` `columnSpan`).
  int spanOf(MzColumn column) => 1;

  /// What a screen reader hears of [column]'s cell state; null for none (an app
  /// row's `MzTableRow.cells` `cellSemantics`).
  ///
  /// Asked only while semantics are on, as the row's node is made.
  MzCellSemantics? semanticsOf(MzColumn column) => null;
}

/// What one cell of a row shows, for its widget: the `column` it starts
/// at (its key), the `group` of a band cell, whether the column is
/// `minimized` (a strip), and the `textStyle` the row's layout resolved
/// for it (its `DefaultTextStyle`, as a painted cell lays out its text;
/// null while the row only asks whether the cell shows a widget), and the
/// `alignment` of its cell style (its `Align`, as a painted cell places
/// its text); a band cell's `end` is the id of the column it ends at, in
/// the order the row shows them (null for other cells).
typedef MzTableRowCell = ({
  MzColumn column,
  MzColumnGroup? group,
  Object? end,
  bool minimized,
  TextStyle? textStyle,
  AlignmentGeometry? alignment,
});

/// What a header cell's node says and does beyond its label
/// (`RawMzTableRow.headerWords`): the label of a widget cell the table
/// built itself (its own node says none), its sort state as its `value`,
/// the hint of its tap (it sorts), the tap, the column menu's action (its
/// button shows on hover only, so screen readers get it here) and, when
/// the keys reach the header, the focus action that puts the table's
/// cursor on it (the cell is then a focusable node), as the 1.x table's header
/// cell `Semantics` said.
typedef MzHeaderCellWords = ({
  String? label,
  String? value,
  String? tapHint,
  VoidCallback? onTap,
  String? menuLabel,
  VoidCallback? onMenu,
  VoidCallback? onFocus,
  Map<CustomSemanticsAction, VoidCallback>? moveActions,
});

/// One cell a [RenderMzTableRow] laid out, for tests
/// ([RenderMzTableRow.debugCells]).
typedef MzTableRowDebugCell = ({
  Object column,
  Object? group,
  String? text,
  Rect rect,
  Rect? textRect,
});

/// Makes and removes a row's widget cells for the columns its window shows, as
/// `RenderSliverBoxChildManager` makes a sliver's children
/// (rendering/sliver_multi_box_adaptor.dart).
///
/// The row's element implements it.
abstract class MzTableRowChildManager {
  /// Returns whether [column] may show a widget in this row rather than painted
  /// text.
  bool buildsCell(
    MzColumn column, {
    MzColumnGroup? group,
    bool minimized = false,
  });

  /// Whether the row currently holds any mounted or asked widget cells.
  bool get hasAnyCells;

  /// Returns whether [updateCells] must run for [cells] (false skips the layout
  /// callback and build scope when widget cells are unchanged).
  bool needsCellUpdate(List<MzTableRowCell> cells);

  /// Returns whether the cell of [columnId] has a widget since the last
  /// [updateCells] (a builder may answer null: the row paints the text).
  bool hasCell(Object columnId);

  /// The render box of [columnId]'s mounted widget cell, or null.
  RenderBox? childOf(Object columnId);

  /// Makes the row's widget cells exactly those of [cells] (in display order),
  /// keyed by their column id: new ones are built and inserted, gone ones
  /// removed.
  ///
  /// Called by the row from its layout callback
  /// (`RenderObjectWithLayoutCallbackMixin.layoutCallback`).
  void updateCells(List<MzTableRowCell> cells);

  /// The text styles of the row's widget cells follow the cells' own states
  /// (selected in a range, focused), which changed: [cells] are the cells the
  /// last [updateCells] gave, each in its text style now.
  ///
  /// Only the cells whose style changed take it, their builds kept; the row
  /// neither builds nor lays out (as an `InheritedWidget` rebuilds its
  /// dependents alone).
  void restyleCells(List<MzTableRowCell> cells);

  /// What a screen reader says of [column]'s painted cell of the row at [row]
  /// (`MzColumn.semanticsText`, which takes the row's context).
  ///
  /// Called by the row from its layout callback, only while semantics are on.
  String? semanticsTextOf(MzColumn column, int row);

  /// The row's checkbox tap (a screen reader's, on the checkbox column's box);
  /// null when the box cannot toggle.
  ///
  /// Read as the row's semantics update and as the tap comes, as
  /// `RenderSliverMultiBoxAdaptor` asks its child manager for what its widget
  /// holds.
  VoidCallback? get onCheckboxTap;

  /// A screen reader's tap on a data cell of the row, by column, as a finger's
  /// tap there (`GestureDetector.onTap`'s semantics tap); null: the row takes
  /// no taps.
  ///
  /// Read as [onCheckboxTap] is.
  ValueChanged<Object>? get onCellTap;

  /// Opens the editor of the row's cell in [column] (a screen reader's
  /// "Edit" on it).
  void editCell(Object column);
}

/// Tags the semantics nodes of the widget cell of column [columnId], so
/// the row puts them in that cell's node: what
/// `PlaceholderSpanIndexSemanticsTag` is to a `RichText`'s widget spans.
@internal
@immutable
final class MzCellSemanticsTag extends SemanticsTag {
  /// Creates an [MzCellSemanticsTag] representing the tag of [columnId]'s
  /// widget cell.
  const MzCellSemanticsTag(this.columnId) : super('MzCellSemanticsTag');

  /// The column of the tagged cell.
  final Object columnId;

  @override
  bool operator ==(Object other) =>
      other is MzCellSemanticsTag && other.columnId == columnId;

  @override
  int get hashCode => Object.hash(MzCellSemanticsTag, columnId);
}

/// Returns whether [object] lies inside a body cell of a data row (a widget of
/// a `MzColumn.cellBuilder` cell), not in the header, a footer or another row.
bool mzInBodyCell(RenderObject object) {
  for (var at = object.parent; at != null; at = at.parent) {
    if (at is RenderMzTableRow) return at.role == .data;
  }
  return false;
}

/// One row of a table: its cells side by side at the widths of the
/// table's column plan, the pinned regions at the edges and the body
/// between them at the table's sideways offsets.
///
/// Follows `RenderTable` (cells at solved widths, [MzCellParentData]) and
/// `RenderViewport` (listens to a `ViewportOffset`).
///
/// - **Render-time reads.** Layout reads the window's cell text and lays it
///   out through [textCache], as `RenderParagraph`; paint reads the styles
///   and calls `MzColumn.paint`. A sideways scroll that keeps the window
///   only paints.
/// - **Widget cells** are children the row's element ([childManager])
///   makes in `invokeLayoutCallback`, the `SliverMultiBoxAdaptorElement`
///   shape.
/// - **Sideways reveal.** As a horizontal [RenderAbstractViewport],
///   [getOffsetToReveal] and [showOnScreen] move the body offset beside the
///   pins first, as `RenderViewportBase` does.
class RenderMzTableRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, MzCellParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, MzCellParentData>,
        // Builds its widget cells in its layout, as LayoutBuilder's
        // render object does (its element schedules the callback).
        RenderObjectWithLayoutCallbackMixin
    implements RenderAbstractViewport, MzRowSignalTarget {
  /// Creates a [RenderMzTableRow]: a row of [_w] in [_scope] and
  /// [_textDirection].
  RenderMzTableRow(
    this._w,
    this._scope,
    this._textDirection, {
    this._childManager,
    this._moveActions,
    this._cursorMarks,
    this._editingColumn,
    this._edits,
  }) {
    _updateSignature();
    _wasFirstTrailingPinned = isFirstTrailingPinnedRow;
  }

  bool _wasFirstTrailingPinned = false;

  /// Whether this row is the first pinned trailing row
  /// (`MzTablePinning.trailingRowCount`), whose top edge separates the
  /// pinned bottom rows from the scrolling body rows above it.
  @internal
  bool get isFirstTrailingPinnedRow {
    final p = _w.role == .data ? _scope.plan.pinning : null;
    final n = (p?.trailingRowCount ?? 0) > 0
        ? _scope.table?.delegate.rowCount ?? 0
        : 0;
    if (n <= 0) return false;
    final t = math.min(p!.trailingRowCount, n - math.min(p.leadingRowCount, n));
    return t > 0 && _w.index == n - t;
  }

  // ---- Properties -----------------------------------------------------------

  RawMzTableRow _w;
  MzTableScope _scope;
  TextDirection _textDirection;

  /// The enclosing table scope.
  @internal
  MzTableScope get scope => _scope;

  /// The backing row widget configuration.
  @internal
  RawMzTableRow get raw => _w;

  /// The table's columns.
  MzColumnPlan get plan => _scope.plan;

  /// The sideways offsets of the regions.
  MzTableHorizontalOffsets get horizontal => _scope.horizontal;

  /// The table's text cache.
  MzTextCache get textCache => _scope.textCache;

  /// The table's resolved theme.
  MzTableThemeData get theme => _scope.theme;

  /// The cell under the mouse, the table's hover state.
  ValueListenable<MzTableVicinity?>? get hover => _scope.hover;

  /// Resolved paint-only tree connector guides for this table, or `null`.
  MzTreeGuides? get treeGuides => _scope.treeGuides;

  /// Shared glow animation controller value for highlighted branches.
  Animation<double>? get treeGuideGlow => _scope.treeGuideGlow;

  /// Cached resting tree-guide shader for testing scroll cache invariance.
  @visibleForTesting
  Shader? get debugCachedRestingGuideShader =>
      _painterField?.debugCachedRestingShader;

  /// Cached resting tree-guide shader rect for testing gradient continuity.
  @visibleForTesting
  Rect? get debugCachedRestingGuideRect =>
      _painterField?.debugCachedRestingRect;

  /// Cached static branch tree-guide shader for testing shader reuse.
  @visibleForTesting
  Shader? get debugCachedBranchGuideShader =>
      _painterField?.debugCachedBranchShader;

  /// Whether this row participated in the glowing branch on its last paint.
  bool inGlowingBranch = false;

  /// Indent step resolved from active tree guides, tree config, or theme.
  double get resolvedTreeIndent {
    if (_scope.table?.tree case final t?) return mzResolvedTreeIndent(t, theme);
    for (final v in [treeGuides?.indent, theme.toggleTheme.indent]) {
      if (v != null && v.isFinite && v > 0) return v;
    }
    return kMzTreeIndent;
  }

  /// Resolves [MzTreeItemInfo] for data row [rowIndex].
  MzTreeItemInfo? treeInfoAt(int rowIndex) {
    assert(
      debugDisposed != true,
      'treeInfoAt called on a disposed RenderMzTableRow',
    );
    if (_scope.table?.delegate case final d?) {
      return rowIndex >= 0 && rowIndex < d.rowCount
          ? d.treeAt(rowIndex)?.toTreeItemInfo()
          : null;
    }
    final d = rowIndex == index ? disclosure : null;
    if (d == null) return null;
    final step = resolvedTreeIndent;
    return MzTreeItemInfo(
      depth: step > 0 ? math.max(0, (d.lead / step).round()) : 0,
      hasChildren: d.expanded != null,
      expanded: d.expanded ?? false,
    );
  }

  /// Returns the guide rail column (`0 .. depth - 1`) under row-local [local],
  /// or `null`.
  int? hitTestGuideLevel(Offset local) => _hits.onGuideLevel(local);

  /// The reading direction.
  TextDirection get textDirection => _textDirection;

  /// What this row shows.
  MzTableRowRole get role => _w.role;

  /// The row's index in the delegate (data rows).
  int get index => _w.index;

  /// The row's key (`MzTableVicinity.rowKey` of its cells).
  Object? get rowKey => _w.rowKey;

  /// The row's fixed height, or null for the theme's.
  double? get extent => _w.extent;

  /// Whether a header, band, footer or app row grows to its tallest cell.
  bool get autoHeight => _w.autoHeight;

  /// The painted text of a header or footer cell; null for data rows.
  MzTableRowCellText? get cellText => _w.cellText;

  /// A group row's label, or a placeholder row's semantics label.
  String? get label => _w.label;

  /// The row's expand / collapse marker; null for none.
  MzRowDisclosure? get disclosure => _w.disclosure;

  /// The table's merged cells (`MzSliverTable.mergedCells`).
  MzCellGeometry? get geometry => _w.geometry;

  /// Whether the row is selected (`DataRow.selected`).
  bool? get selected => _w.selected;

  /// The sides of the row's own paint kept off inside a decorated group.
  EdgeInsets? get decorationInset => _w.decorationInset;

  /// The corners of the row's own paint inside [decorationInset].
  BorderRadius? get decorationRadius => _w.decorationRadius;

  /// The row's top and bottom lines where its group changes them.
  MzRowLines? get lines => _w.lines;

  // The row style the row last laid out with ([_rowStyle] then).
  MzRowStyle? _laidOutRowStyle;

  static const int _fText = 1;
  static const int _fLay = 2;
  static const int _fPaint = 4;
  static const int _fSem = 8;
  static const int _fH = 16;
  static const int _fSig = 32;

  /// Updates the row from [next] and [scope] in one pass.
  void update(
    RawMzTableRow next,
    MzTableScope scope,
    TextDirection textDirection, {
    ValueListenable<Map<CustomSemanticsAction, VoidCallback>>? moveActions,
    MzCursorRangeMarks? cursorMarks,
    Object? editingColumn,
    MzRowEdits? edits,
  }) {
    final (heightBefore, ghostBefore) = (_ownHeight, alwaysNeedsCompositing);
    _pre = null;
    var f = identical(scope, _scope) ? 0 : _updateScope(scope);
    final old = _w;
    _w = next;
    _syncSemanticsListener();
    if (textDirection != _textDirection) {
      _textDirection = textDirection;
      f |= _fText;
    }
    if (next.role != old.role) f |= _fSig | _fText | _fH | _fSem;
    if (next.index != old.index) {
      _readHover();
      f |= _fSig | _fText | _fSem;
    }
    if (next.rowKey != old.rowKey) f |= _fSig | _fPaint | _fSem;
    if (next.groupKey != old.groupKey || next.rowDepth != old.rowDepth) {
      f |= _fSem;
    }
    if ((next.index != old.index || next.rowKey != old.rowKey) &&
        owner?.semanticsOwner != null) {
      _markDescendantSemanticsSlotsDirty();
    }
    if (!identical(next.cellText, old.cellText)) {
      f |= _updateCellText(old.cellText);
    }
    if (editingColumn != _editingColumn) {
      _editingColumn = editingColumn;
      f |= _fText | _fSem;
    }
    f |= _updateLook(old);
    if (!identical(moveActions, _moveActions)) {
      if (attached) _listen(_moveActions, markNeedsSemanticsUpdate, add: false);
      _moveActions = moveActions;
      if (attached) _listen(moveActions, markNeedsSemanticsUpdate, add: true);
      f |= _fSem;
    }
    if (edits != _edits || edits?.canActivate != _edits?.canActivate) {
      f |= _updateEdits(edits);
    }
    if (cursorMarks != _cursorMarks) {
      f |= _updateCursorMarks(cursorMarks, needsText: f & _fText != 0);
    } else if (f & _fSig != 0) {
      f |= _refreshSignature(needsText: f & _fText != 0);
    }
    final firstTrail = isFirstTrailingPinnedRow;
    if (firstTrail != _wasFirstTrailingPinned) {
      _wasFirstTrailingPinned = firstTrail;
      f |= _fPaint;
    }
    if (f & _fText != 0) {
      _markNeedsTextLayout();
    } else if (f & _fLay != 0) {
      markNeedsLayout();
    } else if (f & _fPaint != 0) {
      markNeedsPaint();
    }
    if (f & _fH != 0 && _ownHeight != heightBefore) {
      markNeedsLayoutForSizedByParentChange();
    }
    if (f & _fSem != 0) markNeedsSemanticsUpdate();
    if (alwaysNeedsCompositing != ghostBefore) markNeedsCompositingBitsUpdate();
  }

  List<(Listenable?, VoidCallback)> _scopeListens(MzTableScope s) => [
    (s.marks, _marksChanged),
    (s.flash, _flashTick),
    (s.saving, _savingTick),
    (s.treeGuideHover, _guideRepaintTick),
    (s.treeGuideGlow, _guideGlowTick),
    (s.treeGuides?.repaint, _guideRepaintTick),
  ];

  int _updateScope(MzTableScope s) {
    final (o, planCh) = (_scope, !identical(s.plan, _scope.plan));
    final (h, ho) = (s.horizontal, o.horizontal);
    final hCh =
        !identical(h.body, ho.body) ||
        !identical(h.leading, ho.leading) ||
        !identical(h.trailing, ho.trailing);
    final hovCh = !identical(s.hover, o.hover);
    final coreCh =
        planCh || hCh || hovCh || !identical(s.textCache, o.textCache);
    final (oldL, newL) = (_scopeListens(o), _scopeListens(s));
    var extraCh = false;
    void bind({required bool add}) {
      if (coreCh) _bindCore(add: add);
      for (var i = 0; i < oldL.length; i++) {
        if (identical(oldL[i].$1, newL[i].$1)) continue;
        extraCh = true;
        final (l, fn) = add ? newL[i] : oldL[i];
        _listen(l, fn, add: add);
      }
    }

    if (attached) bind(add: false);
    _scope = s;
    if (attached) bind(add: true);
    if (s.treeGuides == null && o.treeGuides != null) {
      inGlowingBranch = false;
      _painterField?.clearGuides();
    }
    var f = planCh ? (_fText | _fH) : 0;
    if (hCh || s.columnCacheExtent != o.columnCacheExtent) f |= _fLay;
    if (!identical(s.textCache, o.textCache) ||
        s.textStyle != o.textStyle ||
        s.textScaler != o.textScaler ||
        !identical(s.marks, o.marks)) {
      f |= _fText;
    }
    if (!identical(s.theme, o.theme)) f |= _updateTheme(o.theme);
    if (!identical(s.style, o.style)) f |= _updateStyle(o.style);
    if (hovCh) _readHover();
    if (hovCh ||
        extraCh ||
        s.savingReducedMotion != o.savingReducedMotion ||
        s.treeGuides != o.treeGuides ||
        s.activeGuideSpan != o.activeGuideSpan) {
      f |= _fPaint;
    }
    return s.tooltips != o.tooltips ? (f | _fText | _fSem) : f;
  }

  int _restyleCells({bool textMetricsOnly = false}) {
    var f = 0;
    for (final c in _measured.isEmpty ? _cells : _cells.followedBy(_measured)) {
      final (st, cs, sav, en) = (c.style, c.columnStyle, c.saving, c.enabled);
      _text.restyle(c);
      f |=
          (c.saving != sav || c.enabled != en ? _fText | _fSem : 0) |
          (!MzRowText.laysOutSame(
                    st,
                    c.style,
                    textMetricsOnly: textMetricsOnly,
                  ) ||
                  (c.child != null &&
                      c.style?.textStyle != null &&
                      cs?.highlighted != c.columnStyle?.highlighted)
              ? _fText
              : st != c.style || cs != c.columnStyle
              ? _fPaint
              : 0);
    }
    return f;
  }

  int _updateTheme(MzTableThemeData old) {
    final theme = _scope.theme;
    if (!theme.equalsLayoutForRows(old)) return _fText | _fH;
    if (_rowStyle != _laidOutRowStyle) return _fText | _fSem;
    final textCh = !theme.equalsPaintTextForRows(old);
    final f = _restyleCells(textMetricsOnly: textCh);
    if (f & _fText != 0) return f;
    if (textCh) {
      _rowStates = _states(_rowStyle);
      _rowText = _text.rowTextStyle(_rowStyle, _rowStates);
      _text.recolor(_cells, _rowText, _rowStates);
      if (_restyledCells(all: true) case final cells?) {
        _childManager?.restyleCells(_askedCells = cells);
      }
    }
    return f | _fPaint;
  }

  int _updateStyle(MzTableStyle? old) => _rowStyle != _laidOutRowStyle
      ? _fText | _fSem
      : (old?.painter != null || _scope.style?.painter != null ? _fPaint : 0) |
            _restyleCells();

  int _updateCellText(MzTableRowCellText? old) {
    final t = _w.cellText;
    if (t == null ||
        old == null ||
        t.runtimeType != old.runtimeType ||
        t.spans != old.spans ||
        (t.spans &&
            !listEquals(
              _ownStartsOf(t, _solution),
              _ownStartsOf(old, _solution),
            ))) {
      return _fText | _fSem;
    }
    return SemanticsBinding.instance.semanticsEnabled &&
            _cells.any((x) => t.semanticsOf(x.column) != x.heard)
        ? _fSem
        : 0;
  }

  int _updateLook(RawMzTableRow old) {
    var f =
        (_w.extent != old.extent || _w.autoHeight != old.autoHeight
            ? _fLay | _fH
            : 0) |
        (setEquals(_w.keepMounted, old.keepMounted) ? 0 : _fLay) |
        (_w.label != old.label || _w.itemIndex != old.itemIndex
            ? _fText | _fSem
            : 0) |
        (_w.disclosure != old.disclosure || _w.geometry != old.geometry
            ? _fText
            : 0) |
        ((_w.onToggle == null) != (old.onToggle == null) ||
                !identical(_w.headerWords, old.headerWords) ||
                !identical(_w.semanticsActions, old.semanticsActions) ||
                _w.checkboxColumn != old.checkboxColumn
            ? _fSem
            : 0) |
        (_w.decoration != old.decoration ||
                _w.decorationInset != old.decorationInset ||
                _w.decorationRadius != old.decorationRadius ||
                _w.lines != old.lines
            ? _fPaint
            : 0);
    if (_w.selected != old.selected) {
      final style = _rowStyle;
      final states = _states(style);
      if (_text.rowTextStyle(style, states) != _rowText) {
        f |= _fText | _fSem;
      } else {
        _rowStates = states;
        _text.recolor(_cells, _rowText, states);
        if (_restyledCells() case final cells?) {
          _childManager?.restyleCells(_askedCells = cells);
        }
        f |= _fSem | _fPaint;
      }
    }
    return f;
  }

  int _updateEdits(MzRowEdits? e) {
    final o = _edits;
    _edits = e;
    bool painted(Object id) => _scope.plan.columnById(id)?.cellBuilder == null;
    final pend = _changedKeys(o?.pending, e?.pending);
    var f = _fSem;
    if (o?.editing != e?.editing ||
        o?.allEditors != e?.allEditors ||
        !setEquals(o?.editors, e?.editors) ||
        ((e?.allEditors ?? false) && o?.canActivate != e?.canActivate) ||
        pend.any(painted)) {
      f |= _fText;
    } else if (pend.isNotEmpty) {
      f |= _restyleCells() | _fPaint;
    } else if (_changedKeys(o?.errors, e?.errors).isNotEmpty) {
      f |= _fPaint;
    }
    if (!setEquals(o?.saving, e?.saving) ||
        o?.savingStyle != e?.savingStyle ||
        o?.savingPainter != e?.savingPainter) {
      _syncSavingCells();
      f |= _fPaint;
    }
    return f;
  }

  int _updateCursorMarks(MzCursorRangeMarks? m, {required bool needsText}) {
    final o = _cursorMarks;
    if (attached && !identical(m?.listenable, o?.listenable)) {
      _listen(o?.listenable, _cursorMarksChanged, add: false);
      _listen(m?.listenable, _cursorMarksChanged, add: true);
    }
    _cursorMarks = m;
    final paint = o == null || m == null || !m.paintsLike(o) ? _fPaint : 0;
    return paint | _refreshSignature(needsText: needsText);
  }

  int _refreshSignature({bool needsText = false}) {
    final (sig, rf) = (_signature, _rowFocused);
    _updateSignature();
    final (rfCh, sigCh) = (_rowFocused != rf, _signature != sig);
    if (!rfCh && !sigCh) return 0;
    if (_w.role == .data) {
      if (needsText) return _fSem;
      if (rfCh &&
          (_scope.theme.rowTextStyle != null || _scope.style?.row != null)) {
        return _fText | _fSem;
      }
      if (rfCh) {
        _rowStates = _states(_rowStyle);
        _text.recolor(_cells, _rowText, _rowStates);
      }
      if (_restyledCells() case final c?) {
        _childManager?.restyleCells(_askedCells = c);
      }
      return _fSem | _fPaint;
    }
    return _w.role == .group || _w.role == .header ? _fSem | _fPaint : 0;
  }

  /// Reads the laid-out painted cells again and compares them, as
  /// `RenderParagraph.text` does: another text or layout style lays that
  /// cell out again, other merges lay the row out, another look repaints,
  /// other spoken words ([spokenOf], `MzColumn.semanticsText` read in the
  /// row's update) update its semantics, equal costs nothing.
  void readCells([String? Function(MzColumn column, int row)? spokenOf]) {
    if (_laidOut.isEmpty) return;
    if (_rowStyle != _laidOutRowStyle || !_mergesHold()) {
      return _markNeedsTextLayout();
    }
    var spoken = false;
    for (final c in _askedSpoken) {
      final w = spokenOf?.call(c.column, _w.index);
      if (w == c.spoken) continue;
      c.spoken = w;
      spoken = true;
    }
    if (spoken) markNeedsSemanticsUpdate();
    final (data, tips, key) = (
      _w.role == .data,
      _w.role == .data && _scope.tooltips != null,
      markKey,
    );
    var (repaint, relayout) = (data && _scope.style?.painter != null, false);
    final marks = key == null ? null : _scope.marks;
    for (final c in _laidOut) {
      if (c.minimized) continue;
      final col = c.column;
      repaint |= data && col.paint != null && col.id != _w.checkboxColumn;
      final wasSaving = c.saving;
      final (st, cs, en) = (
        _text.cellStyleOf(c),
        _text.columnStyleOf(c),
        cellEnabled(c),
      );
      final (rawNote, tip) = tips
          ? (col.noteOf?.call(_w.index), col.tooltip?.call(_w.index))
          : (null, null);
      final note = rawNote == '' ? null : rawNote;
      final (enCh, noteCh, tipCh, savCh) = (
        en != c.enabled,
        tips && note != c.note,
        tips && tip != c.tip,
        c.saving != wasSaving,
      );
      final rel = savCh || (enCh && (_edits?.allEditors ?? false));
      final paintCh = st != c.style || cs != c.columnStyle || enCh || noteCh;
      if (c.child != null) {
        final layCh =
            !MzRowText.laysOutSame(c.style, st) ||
            (st?.textStyle != null &&
                (cs?.highlighted != c.columnStyle?.highlighted || enCh));
        if (!layCh && !paintCh && !rel && !tipCh) continue;
        c
          ..style = st
          ..columnStyle = cs
          ..enabled = en;
        if (tips) {
          c
            ..note = note
            ..tip = tip;
        }
        if (layCh || rel) {
          relayout = true;
        } else {
          if (enCh || noteCh || tipCh) markNeedsSemanticsUpdate();
          repaint |= paintCh;
        }
        continue;
      }
      final m = marks != null && marks.markedColumns.contains(col.id)
          ? marks
          : null;
      final (icon, bar, text) = (
        m?.iconAt(key!, col.id),
        m?.barAt(key!, col.id),
        _text.textOf(col),
      );
      if (c.dirtyText ||
          !MzRowText.laysOutSame(c.style, st) ||
          (text == '' ? null : text) != (c.content == '' ? null : c.content) ||
          icon != c.cellIcon ||
          rel ||
          noteCh ||
          tipCh) {
        c
          ..read = text
          ..dirtyText = true
          ..style = st
          ..columnStyle = cs
          ..enabled = en;
        relayout = true;
      } else if (paintCh || bar != c.bar) {
        if (enCh) markNeedsSemanticsUpdate();
        c
          ..style = st
          ..columnStyle = cs
          ..enabled = en
          ..bar = bar;
        repaint = true;
      }
    }
    if (relayout || (_textMeasured?.any(_measuresAnew) ?? false)) {
      markNeedsLayout();
      markNeedsSemanticsUpdate();
      _repaintSpanNode();
    } else if (repaint) {
      markNeedsPaint();
      _repaintSpanNode();
    }
  }

  void _repaintSpanNode() {
    if (_w.role != .data ||
        (_w.geometry?.merged?.mergesDown == null && !_scope.plan.spansRows)) {
      return;
    }
    for (var p = parent; p != null; p = p.parent) {
      if (p is RenderMzTableNode) {
        p.markNeedsPaint();
        return;
      }
    }
  }

  /// Makes the row's widget cells.
  MzTableRowChildManager? get childManager => _childManager;
  final MzTableRowChildManager? _childManager;

  /// The cells of this row in a header with column groups.
  MzHeaderBandRow? get band => _band;
  MzHeaderBandRow? _band;
  set band(MzHeaderBandRow? value) {
    if (identical(value, _band)) return;
    final before = _ownHeight;
    _band = value;
    _markNeedsTextLayout();
    if (_ownHeight != before) markNeedsLayoutForSizedByParentChange();
  }

  /// The tops of the header rows above this one and its own.
  Float64List? get bandTops => _bandTops;
  Float64List? _bandTops;
  set bandTops(Float64List? value) {
    if (identical(value, _bandTops) || listEquals(value, _bandTops)) return;
    _bandTops = value == null ? null : Float64List.fromList(value);
    markNeedsLayout();
  }

  /// How far the tallest rising cell of the last layout reaches above
  /// the row: it paints and takes pointers there.
  double get maxRise => _maxRise;
  double _maxRise = 0;

  // Whether the mouse was on this row as it last painted.
  bool _hovered = false;

  bool _hoverHere(MzTableVicinity? at) =>
      _w.role == .data && at != null && at.row == _w.index;

  Object? _hoveredColumn;
  Object? _hoveredTableColumn;

  /// The column currently hovered anywhere in the table's data rows, or null.
  Object? get hoveredTableColumn => _hoveredTableColumn;

  void _readHover() {
    final at = _scope.hover?.value;
    _hovered = _hoverHere(at);
    _hoveredColumn = _hovered ? at!.column : null;
    _hoveredTableColumn = _w.role == .data && at != null && at.row >= 0
        ? at.column
        : null;
  }

  void _hoverChanged() {
    final at = _scope.hover?.value;
    final (now, tableCol) = (
      _hoverHere(at),
      _w.role == .data && at != null && at.row >= 0 ? at.column : null,
    );
    final col = now ? at!.column : null;
    final (was, wasCol, colCh) = (
      _hovered,
      _hoveredColumn,
      tableCol != _hoveredTableColumn,
    );
    _hovered = now;
    _hoveredColumn = col;
    _hoveredTableColumn = tableCol;
    if (_solution == null) return;
    final rowCh = now != was;
    var restyledAll = false;
    if (rowCh) {
      final hasRowStyle =
          _scope.theme.rowTextStyle != null || _scope.style?.row != null;
      final style = hasRowStyle ? _rowStyle : null;
      final states = _states(style);
      final next = hasRowStyle ? _text.rowTextStyle(style, states) : _rowText;
      if (next != _rowText) {
        if (!mzSameTextMetrics(_rowText, next)) return _markNeedsTextLayout();
        _rowStates = states;
        _rowText = next;
        _text.recolor(_cells, _rowText, _rowStates);
        if (_restyledCells(all: true) case final c?) {
          _childManager?.restyleCells(_askedCells = c);
        }
        restyledAll = true;
      } else if (_rowStates.contains(WidgetState.hovered) != now) {
        _rowStates = states;
        _text.recolor(_cells, _rowText, _rowStates);
      }
    }
    final cellHover =
        !rowCh &&
        col != wasCol &&
        _cells.any((c) => c.style?.followsHover ?? false);
    if (!restyledAll && (rowCh || cellHover)) {
      if (_restyledCells() case final c?) {
        _childManager?.restyleCells(_askedCells = c);
      }
    }
    if (rowCh ||
        cellHover ||
        (col != wasCol && _scope.style?.painter != null) ||
        (col != wasCol &&
            _edits != null &&
            (_scope.theme.cellTheme.editableCellStyle?.followsHover ??
                false)) ||
        (colCh && _cells.any((c) => c.columnStyle?.decoration != null))) {
      markNeedsPaint();
    }
  }

  /// [cell]'s states in a row of [rowStates]: hovered only under the
  /// mouse, every cell of the hovered row rowHovered
  /// ([MzTableState.rowHovered]), a disabled row's cells never hovered,
  /// as a disabled `InkWell` is not, and the cells of a highlighted column
  /// (`MzColumnStyle.highlighted`) columnHighlighted
  /// ([MzTableState.columnHighlighted]); the range's cells are selected
  /// and the cursor's focused.
  Set<WidgetState> cellStatesOf(
    MzRowCell cell,
    Set<WidgetState> rowStates, {
    bool selected = false,
    bool focused = false,
  }) {
    final highlighted = cell.columnStyle?.highlighted ?? false;
    final disabled = !cellEnabled(cell);
    if (!_hovered && !highlighted && !selected && !focused && !disabled) {
      return rowStates;
    }
    final off = disabled || rowStates.contains(WidgetState.disabled);
    final here = _hovered && _hoveredColumn == cell.column.id && !off;
    return MzTableStates([
      for (final state in rowStates)
        if (state != WidgetState.hovered || here) state,
      if (disabled) WidgetState.disabled,
      if (rowStates is MzTableStates) ...rowStates.tableStates,
      if (_hovered) MzTableState.rowHovered,
      if (highlighted) MzTableState.columnHighlighted,
      if (selected) WidgetState.selected,
      if (focused && !off) WidgetState.focused,
    ]);
  }

  /// What the cursor and the range put on [cell] in a row of [rowStates]
  /// whose cells show as [leaves] (null while the row shows no marks):
  /// whether the cursor is on it, whether it is selected, and its states
  /// ([cellStatesOf]): focused only while the focus shows
  /// ([MzCursorRangeMarks.focusShows]).
  ({bool cursorHere, bool selectedHere, Set<WidgetState> states}) marksOn(
    MzRowCell cell,
    Set<WidgetState> rowStates,
    List<MzColumn>? leaves,
    List<(int, int, int, int)>? rects, {
    int? at,
  }) {
    final place =
        at ?? (leaves == null ? -1 : leafIndexOf(leaves)[cell.column.id] ?? -1);
    final marks = place < 0 ? null : _cursorMarks;
    final cursorHere = marks != null && _cursorColumn == cell.column.id;
    final selectedHere =
        marks != null &&
        !cursorHere &&
        _w.role != .header &&
        !rowStates.contains(WidgetState.disabled) &&
        rects != null &&
        marks.isSelectedIn(
          _w.index,
          place,
          leaves!,
          rects,
          end: lastPlaceOf(cell, place),
        );
    return (
      cursorHere: cursorHere,
      selectedHere: selectedHere,
      states: cellStatesOf(
        cell,
        rowStates,
        selected: selectedHere,
        focused: cursorHere && marks.focusShows,
      ),
    );
  }

  /// Returns whether [cell] is enabled on its own (`MzColumn.enabledOf`; a data
  /// row's cells only): read where the row paints, hit tests and describes the
  /// cell, O(1).
  bool cellEnabled(MzRowCell cell) =>
      _w.role != .data || (cell.column.enabledOf?.call(_w.index) ?? true);

  /// The list's move actions of this row (`MzSliverTable.rowReordering`).
  ValueListenable<Map<CustomSemanticsAction, VoidCallback>>? get moveActions =>
      _moveActions;
  ValueListenable<Map<CustomSemanticsAction, VoidCallback>>? _moveActions;

  // Whether the merges the cells were laid out with hold now.
  bool _mergesHold() {
    final g = _w.role == .data ? _w.geometry : null;
    if (g == null) return true;
    if (!listEquals(
      g.startsOf(_w.index, solution: _solution),
      _laidOutStarts,
    )) {
      return false;
    }
    final j = g.mergesRows;
    return _laidOut.every(
      (c) =>
          c.joinsUp == (j && g.mergesUp(_w.index, c.column)) &&
          c.joinsDown == (j && g.mergesUp(_w.index + 1, c.column)),
    );
  }

  List<int>? _laidOutStarts;

  Object? _editingColumn;

  /// What the row shows of its table's edits (`MzTableEditScope`).
  MzRowEdits? get edits => _edits;
  MzRowEdits? _edits;

  static Iterable<Object> _changedKeys(
    Map<Object, Object?>? a,
    Map<Object, Object?>? b,
  ) => {
    ...?a?.keys,
    ...?b?.keys,
  }.where((id) => a?.containsKey(id) != b?.containsKey(id) || a?[id] != b?[id]);

  /// Returns whether the cell of column [id] shows an editor.
  bool showsEditor(Object id) =>
      id == _editingColumn ||
      (_edits?.showsEditor(
            id,
            row: _w.index,
            rowKey: _w.rowKey,
            enabled:
                isRowEnabled &&
                (_scope.plan.columnById(id)?.enabledOf?.call(_w.index) ?? true),
          ) ??
          false);

  /// Returns whether [cell] is currently editable (data row, cell and row
  /// enabled, column has an editor, and permitted by `canActivate`).
  bool isEditableCell(MzRowCell cell) =>
      _w.role == .data &&
      cell.enabled &&
      (_edits?.edits(
            cell.column.id,
            row: _w.index,
            rowKey: _w.rowKey,
            enabled: isRowEnabled,
          ) ??
          false);

  void _marksChanged() {
    final key = markKey;
    if (key == null) return;
    final changed = _scope.marks!.changedRowKeys;
    if (changed == null || changed.contains(key)) _markNeedsTextLayout();
  }

  bool _flashing = false;
  bool _saving = false;

  /// Whether a cell of the row's window flashes (read in layout).
  bool get flashing => _flashing;

  void _flashTick() {
    if (_flashing) markNeedsPaint();
  }

  void _savingTick() {
    if (_saving && !(_scope.isSuppressingSavingTick?.call() ?? false)) {
      markNeedsPaint();
    }
  }

  void _syncSavingCells() {
    final (editSaving, key) = (_edits?.saving, markKey);
    final marks = key == null ? null : _scope.marks;
    _saving = false;
    for (final c in _cells) {
      final id = c.column.id;
      if (c.saving =
          (editSaving?.contains(id) ?? false) ||
          (marks != null &&
              marks.markedColumns.contains(id) &&
              marks.isSavingAt(key!, id))) {
        _saving = true;
      }
    }
    if (_saving) _scope.onSavingCellSeen?.call();
  }

  void _guideRepaintTick() {
    if (_w.role == .data && _scope.treeGuides != null) markNeedsPaint();
  }

  void _guideGlowTick() {
    if (_w.role == .data &&
        inGlowingBranch &&
        !(_scope.isSuppressingGuideGlowTick?.call() ?? false)) {
      markNeedsPaint();
    }
  }

  /// The marks' key of this data row, or null when it has no marks.
  Object? get markKey =>
      _w.role == .data && _scope.marks != null ? _w.rowKey : null;

  /// The row's own paint area: the row, less [decorationInset], clamped to
  /// non-negative extents.
  Rect ownRect(Offset offset) {
    final full = offset & size;
    if (_w.decorationInset case final inset?) {
      final r = inset.deflateRect(full);
      return Rect.fromLTWH(
        r.left,
        r.top,
        math.max(0, r.width),
        math.max(0, r.height),
      );
    }
    return full;
  }

  /// Whether the row reads right to left.
  bool get rtl => _textDirection == .rtl;

  // ---- Offsets --------------------------------------------------------------

  /// How far the body is scrolled sideways.
  double get bodyPixels => mzPixelsOf(_scope.horizontal.body);

  /// How far the leading scroll area is scrolled.
  double get leadingPixels => mzPixelsOf(_scope.horizontal.leading);

  /// How far the trailing scroll area is scrolled.
  double get trailingPixels => mzPixelsOf(_scope.horizontal.trailing);

  // ---- The cursor and the range -----------------------------------

  /// What the row shows of the table's cursor and cell range, or null.
  MzCursorRangeMarks? get cursorMarks => _cursorMarks;
  MzCursorRangeMarks? _cursorMarks;

  // What this row shows of the cursor and the range
  // ([MzCursorRangeMarks.signatureOf]), worked out where they or the row
  // change (the listener and the setters), never in paint: a
  // notification repaints the row only when it changed, as
  // `RenderEditable` repaints only for a new selection.
  Object? _signature;
  bool _rowFocused = false;

  /// What this row shows of the cursor and the range now (for the header
  /// row, the column of the cursor's header cell); null for none.
  Object? get marksSignature => _signature;

  /// Whether the row shows the keyboard focus as a row (row focus, or a
  /// group row that holds the cursor).
  bool get rowFocused => _rowFocused;

  // Works [_signature] and [_rowFocused] out again for the row's place.
  void _updateSignature() {
    _signature = switch (_w.role) {
      .data => _cursorMarks?.signatureOf(_w.index, _w.rowKey, _solution),
      .header => _cursorMarks?.headerColumn,
      _ => null,
    };
    _rowFocused = _holdsRowFocus;
  }

  // The column of the cell that shows the cursor: in a data row, or the
  // header row's (`MzCellPosition.header`).
  Object? get _cursorColumn => _w.role == .header
      ? _cursorMarks?.headerColumn
      : _cursorMarks?.cursorColumnOf(_w.index, _w.rowKey);

  /// The shown columns while the row shows marks (the plan's, memoized
  /// at this width), else null.
  List<MzColumn>? get markLeaves => _signature == null || !hasSize
      ? null
      : _scope.plan.displayLeavesAt(size.width);

  List<MzColumn>? _leafIndexFor;
  Map<Object, int>? _leafIndex;

  /// Cached column-id -> index lookup for [leaves] (reuses
  /// `plan.leafIndexById` when [leaves] is `plan.leaves`, otherwise rebuilt
  /// only when [leaves] identity changes).
  Map<Object, int> leafIndexOf(List<MzColumn> leaves) {
    if (identical(leaves, _scope.plan.leaves)) return _scope.plan.leafIndexById;
    if (identical(leaves, _leafIndexFor)) return _leafIndex!;
    _leafIndexFor = leaves;
    return _leafIndex = {
      for (var i = 0; i < leaves.length; i++) leaves[i].id: i,
    };
  }

  // Resolves active range rects once for [leaves], or null when inactive.
  List<(int, int, int, int)>? _resolveMarkRects(List<MzColumn>? leaves) {
    final marks = _cursorMarks;
    if (marks == null || leaves == null) return null;
    return marks.resolveRects(
      leaves,
      marks.shownRangesFor(_solution),
      leafIndexOf(leaves),
      _solution,
    );
  }

  // Whether the row shows the focus as a row: a data row in row focus,
  // or a group row (which holds the focus as a row in either mode); not
  // while the row's open editor holds it.
  bool get _holdsRowFocus =>
      (_w.role == .group ||
          (_w.role == .data &&
              _cursorMarks?.focusMode == MzCellFocusMode.row &&
              !(_cursorMarks?.cursor.value?.active ?? false))) &&
      (_cursorMarks?.holdsCursor(_w.index, _w.rowKey) ?? false);

  // The cursor, the range or the focus changed: a paint when what this
  // row shows of them did (a layout when the row's focus restyles it).
  void _cursorMarksChanged() {
    final f = _refreshSignature();
    if (f == 0) return;
    f & _fText != 0 ? _markNeedsTextLayout() : markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  static void _listen(Listenable? l, VoidCallback fn, {required bool add}) =>
      add ? l?.addListener(fn) : l?.removeListener(fn);

  /// How the dragged column's cells look while a column reorder drag is active.
  MzDragSourceMode get dragSourceMode =>
      _scope.table?.columnReordering?.sourceMode ?? MzDragSourceMode.ghost;

  MzColumnPreview? _lastPreview;

  MzColumnPreview? _takePreview() {
    final next = _scope.plan.preview?.value;
    if ((next?.draggedId == null) != (_lastPreview?.draggedId == null)) {
      markNeedsCompositingBitsUpdate();
    }
    return _lastPreview = next;
  }

  void _previewChanged() {
    final (prev, next) = (_lastPreview, _takePreview());
    if (!MzColumnPreview.sameLayout(next, prev)) {
      markNeedsLayout();
    } else if (next?.draggedId != prev?.draggedId) {
      markNeedsPaint();
    }
  }

  MzRowSignals get _coreSignals => (
    _scope.horizontal.body,
    _scope.horizontal.leading,
    _scope.horizontal.trailing,
    _scope.hover,
    _scope.plan.preview,
    _scope.plan.slide,
  );

  void _bindCore({required bool add}) {
    if (add) {
      _takePreview();
      _scope.textCache.rowHub.attach(this, _coreSignals);
    } else {
      _scope.textCache.rowHub.detach(this, _coreSignals);
    }
  }

  void _bind({required bool add}) {
    _bindCore(add: add);
    for (final (l, fn) in [
      (_cursorMarks?.listenable, _cursorMarksChanged),
      ..._scopeListens(_scope),
      (_moveActions, markNeedsSemanticsUpdate),
    ]) {
      _listen(l, fn, add: add);
    }
  }

  @override
  void onRowSignal(int kind) => switch (kind) {
    1 => _offsetChanged(),
    2 => _hoverChanged(),
    3 => _previewChanged(),
    _ => _slideChanged(),
  };

  // A sideways scroll: a layout when a column comes into or leaves the
  // window (its text is read and laid out, and its semantics built
  // again, as after any layout), else only a paint, as `RenderEditable`
  // paints its scrolled text. The window is the solution's memo, worked
  // out once a tick for all the rows: one identity check here.
  //
  // The cells' nodes move with the offset (and the ones scrolled out
  // hide), so a paint-only scroll marks the row's semantics too, as a
  // scrolled list's slivers update theirs after every layout; with no
  // screen reader on, that call returns at once
  // (`RenderObject.markNeedsSemanticsUpdate`).
  double _paintedBody = 0;
  double _paintedLeading = 0;
  double _paintedTrailing = 0;
  bool _listensSemantics = false;

  void _offsetChanged() {
    if (_solution != null &&
        bodyPixels == _paintedBody &&
        leadingPixels == _paintedLeading &&
        trailingPixels == _paintedTrailing) {
      return;
    }
    _slideChanged();
  }

  // A move's slide (or offset change): relayout if window changed, else paint.
  void _slideChanged() {
    final solution = _solution;
    if (solution == null) return markNeedsLayout();
    if (_w.role == .band && firstChild != null && _hasWideBandCell(solution)) {
      return markNeedsLayout();
    }
    final next = _windowOf(solution);
    if (!identical(next, _windowIds) && !listEquals(next, _windowIds)) {
      return markNeedsLayout();
    }
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  // A screen reader came or went: a row with spoken cell words lays out
  // to read them (or let them go), as the words are read in layout.
  void _semanticsToggled() {
    if (_w.role != .data) return;
    if (_askedSpoken.isNotEmpty ||
        _scope.plan.leaves.any((c) => c.semanticsText != null)) {
      markNeedsLayout();
    }
  }

  void _syncSemanticsListener({bool active = true}) {
    final want =
        active && attached && _w.role == .data && _scope.plan.hasSemanticsText;
    if (want == _listensSemantics) return;
    _listensSemantics = want;
    final sb = SemanticsBinding.instance;
    want
        ? sb.addSemanticsEnabledListener(_semanticsToggled)
        : sb.removeSemanticsEnabledListener(_semanticsToggled);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _bind(add: true);
    _syncSemanticsListener();
    _readHover();
  }

  @override
  void detach() {
    _pre = null;
    _bind(add: false);
    _syncSemanticsListener(active: false);
    _presses?.clear();
    _guideTap?.clear();
    _mouseOver = false;
    _painterField?.clearGuides();
    _semanticsField?.clear();
    super.detach();
  }

  void _releasePaintState() {
    for (final h in _clipLayers ?? const <LayerHandle<ClipRectLayer>>[]) {
      h.layer = null;
    }
    _clipLayers = null;
    _ghostOpacityLayer?.layer = null;
    _ghostOpacityLayer = null;
    _painterField?.clearStripClips();
  }

  @override
  void dispose() {
    for (final c in _cells) {
      c.release();
    }
    _releasePaintState();
    _paintRects.clear();
    _leafIndexFor = _leafIndex = null;
    _semanticsField?.clear();
    _toggleTap?.dispose();
    _guideTap?.dispose();
    super.dispose();
  }

  // ---- Children -------------------------------------------------------------

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! MzCellParentData) {
      child.parentData = MzCellParentData();
    }
  }

  // ---- Layout ---------------------------------------------------------------

  /// The solution of the last layout, kept until the next one as
  /// `RenderTable` keeps its column widths.
  MzColumnSolution? get solution => _solution;
  MzColumnSolution? _solution;

  /// The cells of the window, in display order, as the last layout placed
  /// them.
  List<MzRowCell> get windowCells => _cells;
  List<MzRowCell> _cells = const [];

  // The cells outside the window that a row without a fixed height
  // measured (MzColumn.drivesHeight): their widgets are mounted where
  // the columns are, unpainted.
  List<MzRowCell> _measured = const [];

  // Those of them whose text the last layout measured.
  List<MzRowCell>? _textMeasured;

  // The cells whose layout the next layout may keep: [_cells], until a
  // change of what the cells show lets go of them (as a new
  // `RenderParagraph.text` drops its painter's layout), so a sideways
  // scroll lays out only the cells that come into the window.
  List<MzRowCell> _laidOut = const [];

  // The row's layouts so far, which mark its cells ([MzRowCell.shownIn]).
  int _layouts = 0;

  // The text of the row's painted cells: their styles and laid-out
  // lines ([MzRowText]).
  late final MzRowText _text = MzRowText(this);

  /// The text of the row's painted cells ([MzRowText]).
  MzRowText get texts => _text;

  // The painting of the row's decorations, lines and painted cells
  // ([MzRowCellPainter]), created lazily so plain widget rows allocate none.
  MzRowCellPainter? _painterField;
  MzRowCellPainter get _painter => _painterField ??= MzRowCellPainter(this);

  // Lays the row out again, its cells' text included.
  void _markNeedsTextLayout() {
    _laidOut = const [];
    markNeedsLayout();
    _repaintSpanNode();
  }

  @override
  void systemFontsDidChange() {
    _laidOut = const [];
    markNeedsLayout();
  }

  // The ids of [_cells], for telling whether a scroll moves the window.
  List<Object> _windowIds = const [];

  /// The logical span of scroll area column [id] where its area's scroll
  /// puts it, unclipped by the area.
  (double, double)? areaSpanOf(
    MzColumnSolution solution,
    Object id,
    MzColumnPin region,
  ) {
    final at = solution.pinnedStartOf(id);
    final width = solution.widthById[id];
    if (at == null || width == null) return null;
    final start =
        at - (region == .leadingScrollArea ? leadingPixels : trailingPixels);
    return (start, start + width);
  }

  _PreMount? _pre;

  /// Pre-computes widget cells during initial element mount when a solved
  /// column plan is already available; null falls back to layout.
  @internal
  List<MzTableRowCell>? preMountCells() {
    final (sol, tStyle) = (_scope.plan.lastSolution, _scope.theme.cellStyle);
    if (sol == null ||
        _w.role != .data ||
        _w.extent == null ||
        _w.geometry != null ||
        _w.disclosure != null ||
        _w.keepMounted.isNotEmpty ||
        _editingColumn != null ||
        _edits != null ||
        markKey != null ||
        _scope.style != null ||
        _scope.theme.rowTextStyle != null ||
        tStyle?.textStyle != null ||
        !_scope.plan.hasWidgetColumns) {
      return null;
    }
    final key = (
      bodyPixels,
      leadingPixels,
      trailingPixels,
      _scope.columnCacheExtent,
    );
    final ids = _windowOf(sol);
    final cache = _scope.textCache;
    if (cache.preMountMemo case final _PreMemo m
        when identical(m.$1, sol) &&
            identical(m.$2, ids) &&
            identical(m.$3, tStyle)) {
      if (m.$5 != null) _pre = (sol, key, ids, m.$4, m.$5!);
      return m.$5;
    }
    final slots = _scope.plan.windowSlotsOf(sol, ids);
    List<MzTableRowCell>? out;
    for (final s in slots) {
      final col = s.column;
      if (s.minimized || col.cellBuilder == null) continue;
      if (col.cellFormat != null || col.cellStyle?.textStyle != null) {
        return null;
      }
      (out ??= []).add((
        column: col,
        group: null,
        end: null,
        minimized: false,
        textStyle: null,
        alignment: (col.cellStyle ?? tStyle)?.alignment,
      ));
    }
    cache.preMountMemo = (sol, ids, tStyle, slots, out);
    if (out != null) _pre = (sol, key, ids, slots, out);
    return out;
  }

  List<Object> _windowOf(MzColumnSolution solution) => solution.windowAt(
    scroll: bodyPixels,
    leadingScrollAreaScroll: leadingPixels,
    trailingScrollAreaScroll: trailingPixels,
    cacheExtent: _scope.columnCacheExtent,
  );

  MzTableStates _states(MzRowStyle? rs) {
    final dis = !_delegateRowEnabled || (rs != null && !rs.enabled);
    final (sel, hl, ed, pr) = (
      (_w.selected ?? false) && !dis,
      rs?.highlighted ?? false,
      _edits?.editing ?? false,
      _presses?.isNotEmpty ?? false,
    );
    if (!(sel || _hovered || pr || _rowFocused || dis || hl || ed)) {
      return MzTableStates.none;
    }
    return MzTableStates({
      if (sel) WidgetState.selected,
      if (_hovered) WidgetState.hovered,
      if (pr) WidgetState.pressed,
      if (_rowFocused) WidgetState.focused,
      if (dis) WidgetState.disabled,
      if (hl) MzTableState.highlighted,
      if (ed) MzTableState.editing,
    });
  }

  /// Whether this data row is enabled by both the table's delegate and style.
  bool get isRowEnabled => _delegateRowEnabled && (_rowStyle?.enabled ?? true);

  bool get _delegateRowEnabled {
    final d = _w.role == .data && _w.index >= 0 ? _scope.table?.delegate : null;
    return d == null || _w.index >= d.rowCount || d.isRowEnabled(_w.index);
  }

  /// The app's style of this data row (`MzTableStyle.row`), read now;
  /// null for other rows.
  MzRowStyle? get rowStyle => _rowStyle;

  MzRowStyle? get _rowStyle {
    if (_w.role != .data || _w.index < 0) return null;
    final d = _scope.table?.delegate;
    return d != null && _w.index >= d.rowCount
        ? null
        : _scope.style?.row?.call(_w.index);
  }

  /// The mouse cursor over the cell of [column] (null: over no cell).
  MouseCursor cursorOver(MzColumn? column) {
    final rs = _w.role == .data && _w.index >= 0 ? _rowStyle : null;
    if (column != null && _delegateRowEnabled && (rs?.enabled ?? true)) {
      final cell = _cellById(column.id);
      final cellOn = cell != null
          ? cellEnabled(cell)
          : _w.role != .data || (column.enabledOf?.call(_w.index) ?? true);
      final r = _states(rs);
      final st = MzTableStates([
        for (final s in r)
          if (cellOn || s != WidgetState.hovered) s,
        ...r.tableStates,
        if (cellOn) WidgetState.hovered else WidgetState.disabled,
        MzTableState.rowHovered,
      ]);
      for (final c in [
        cell?.style?.cursor?.resolve(st),
        if (cell != null &&
            cellOn &&
            isEditableCell(cell) &&
            !showsEditor(column.id))
          _scope.theme.cellTheme.editableCellStyle?.cursor?.resolve(st),
      ]) {
        if (c != null && c != MouseCursor.defer) return c;
      }
    }
    return rs?.cursor ?? MouseCursor.defer;
  }

  MzRowCell? _cellById(Object id) =>
      _cells.where((c) => c.column.id == id).firstOrNull;

  /// Whether the row shows the keyboard focus as a row (row focus, or a
  /// group row that holds the cursor), for tests.
  @visibleForTesting
  bool get debugRowFocused => _rowFocused;

  /// The painted texts of the cells laid out, by column id, in display
  /// order: what the row paints, for tests (as a test reads
  /// `RenderParagraph.text`).
  @visibleForTesting
  Map<Object, String> get debugCellTexts => {
    for (final cell in _cells) cell.column.id: ?cell.shown,
  };

  /// The laid-out paragraphs the row holds now: for tests, as a test
  /// reads `RenderParagraph.text`.
  @visibleForTesting
  Iterable<MzCachedParagraph> get debugParagraphs => [
    for (final cell in _cells) ?cell.laidOut?.paragraph,
  ];

  /// The text style each painted text paints in now, by column id (the
  /// style of the cell's own states, as [paint] resolves it): for tests,
  /// as a test reads `RenderParagraph.text`'s style.
  @visibleForTesting
  Map<Object, TextStyle> get debugTextStyles {
    final (l, r) = (markLeaves, _resolveMarkRects(markLeaves));
    return {
      for (final c in _cells)
        if (c.textStyle case final st?)
          c.column.id: c.style?.textStyle == null
              ? st
              : _text.widgetTextStyle(
                  c,
                  _rowText,
                  marksOn(c, _states(_rowStyle), l, r).states,
                ),
    };
  }

  /// The paragraph each painted text of the window paints now, by column id.
  @visibleForTesting
  Map<Object, MzCachedParagraph> get debugPaintedParagraphs {
    final styles = debugTextStyles;
    return {
      for (final c in _cells)
        if (styles[c.column.id] case final st?)
          c.column.id: ?_text.paintedText(c, st)?.paragraph,
    };
  }

  /// Where each cell of the window shows in the row, at the current offsets.
  @visibleForTesting
  Map<Object, Rect> get debugCellRects => {
    for (final c in _cells)
      if (cellPlaceOf(c) case (final l, final w))
        c.column.id: .fromLTWH(l, 0, w, size.height),
  };

  Rect? _textRectOf(MzRowCell c, double l, double top, double h) =>
      switch (_text.laidOut(c)) {
        final t? =>
          (Offset(l, top) + t.at(h)) &
              Size(t.paragraph.exactWidth, t.paragraph.height),
        null => null,
      };

  /// Where each painted text sits in the row, by column id.
  @visibleForTesting
  Map<Object, Rect> get debugTextRects => {
    for (final c in _cells)
      if (!c.joinsUp)
        if (cellPlaceOf(c) case (final l, _))
          c.column.id: ?_textRectOf(c, l, 0, size.height),
  };

  /// The cells the row laid out, in display order.
  @visibleForTesting
  List<MzTableRowDebugCell> get debugCells => [
    for (final c in _cells)
      if (cellPlaceOf(c) case (final l, final w))
        (
          column: c.column.id,
          group: c.group?.id,
          text: c.shown,
          rect: .fromLTWH(l, -c.rise, w, size.height + c.rise),
          textRect: _textRectOf(c, l, -c.rise, size.height + c.rise),
        ),
  ];

  /// The ids of the columns the row lays out (its window), in display order.
  @visibleForTesting
  List<Object> get debugWindow => List.unmodifiable(_windowIds);

  /// The ids of the laid-out cells the row paints selected: for tests.
  @visibleForTesting
  Set<Object> get debugSelectedCells =>
      _w.role == .data && isRowEnabled && _resolveMarkRects(markLeaves) != null
      ? {
          for (final c in _cells)
            if (leafIndexOf(markLeaves!)[c.column.id] case final at?
                when _cursorMarks!.isSelectedIn(
                  _w.index,
                  at,
                  markLeaves!,
                  _resolveMarkRects(markLeaves)!,
                  end: lastPlaceOf(c, at),
                ))
              c.column.id,
        }
      : const {};

  /// The selection outline's edges the row paints on each laid-out cell.
  @visibleForTesting
  Map<Object, ({bool top, bool bottom, bool left, bool right})>
  get debugRangeEdges =>
      _w.role == .data && _resolveMarkRects(markLeaves) != null
      ? {
          for (final c in _cells)
            if (leafIndexOf(markLeaves!)[c.column.id] case final at?)
              if (_cursorMarks!.rangeEdgesIn(
                    _w.index,
                    at,
                    _resolveMarkRects(markLeaves)!,
                    end: lastPlaceOf(c, at),
                  )
                  case final e when e.top || e.bottom || e.left || e.right)
                c.column.id: e,
        }
      : const {};

  // The row's height before its cells: the role's theme height.
  double get _baseHeight => switch (_w.role) {
    .data => _scope.theme.rowHeight,
    // At least the largest header a shown column declares (a timeline's
    // rows of units), scaled with the text.
    .header => switch (_scope.plan.headerExtent) {
      0 => _scope.theme.headerHeight,
      final declared => math.max(
        _scope.theme.headerHeight,
        _scope.textScaler.scale(declared),
      ),
    },
    .band => _scope.theme.bandHeight,
    .footer => _scope.theme.footerHeight,
    .group => _scope.theme.groupTheme?.height ?? _scope.theme.rowHeight,
    .filter => _scope.theme.filterRowHeight,
    .placeholder || .custom => _scope.theme.rowHeight,
  };

  List<MzRowCell> _cellsOfWindow(
    MzColumnSolution solution,
    double? room,
    List<Object> ids, {
    List<MzWindowSlot>? slots,
  }) {
    final (band, laidOut, isBand) = (_band, _laidOut, _w.role == .band);
    final keptMap = laidOut.length > 24
        ? {for (final c in laidOut) c.column.id: c}
        : null;
    final run = _w.role == .group
        ? _labelRun = _labelRunOf(solution)
        : const <Object>[];
    final data = _w.role == .data ? _w.geometry : null;
    final starts = data != null
        ? data.startsOf(_w.index, solution: solution)
        : _ownStartsOf(cellText, solution);
    _laidOutStarts = data == null ? null : starts;
    final joins = data != null && data.mergesRows;
    final spanJoins = joins && data.spansColumns;
    final joinLeaves = spanJoins ? data.leavesFor(solution) : null;
    final joinLeafIndex = joinLeaves != null ? leafIndexOf(joinLeaves) : null;
    List<int>? Function() lazyStarts(int r) {
      var done = false;
      List<int>? c;
      return () => done
          ? c
          : (done = true, c = data!.startsOf(r, solution: solution)).$2;
    }

    final (prevStarts, nextStarts) = spanJoins
        ? (lazyStarts(_w.index - 1), lazyStarts(_w.index + 1))
        : (null, null);
    List<int>? ownStarts() => starts;
    var atIdx = 0;
    MzRowCell take(
      MzColumn col,
      MzColumnPin reg,
      double w, {
      required bool min,
      List<Object> cIds = const [],
      MzColumnGroup? grp,
      double rise = 0,
      double? start,
    }) {
      final old = laidOut.isEmpty
          ? null
          : keptMap != null
          ? keptMap[col.id]
          : (atIdx < laidOut.length && laidOut[atIdx].column.id == col.id
                ? laidOut[atIdx]
                : laidOut.where((c) => c.column.id == col.id).firstOrNull);
      atIdx++;
      final cell =
          old != null &&
              identical(old.column, col) &&
              old.region == reg &&
              identical(old.group, grp) &&
              old.minimized == min &&
              (identical(old.ids, cIds) || listEquals(old.ids, cIds)) &&
              old.width == w &&
              old.room == room
          ? (old..start = start)
          : MzRowCell(
              col,
              reg,
              w,
              room,
              ids: cIds,
              group: grp,
              minimized: min,
              start: start,
            );
      if (!joins) {
        return cell
          ..joinsUp = false
          ..joinsDown = false
          ..rise = rise;
      }
      bool m(int r, List<int>? Function()? up, List<int>? Function()? own) =>
          data.mergesUp(
            r,
            col,
            aboveStarts: up,
            rowStarts: own,
            resolvedLeaves: joinLeaves,
            leafIndex: joinLeafIndex,
          );
      return cell
        ..joinsUp = m(_w.index, prevStarts, spanJoins ? ownStarts : null)
        ..joinsDown = m(_w.index + 1, spanJoins ? ownStarts : null, nextStarts)
        ..rise = rise;
    }

    if (band == null && starts == null && run.isEmpty) {
      final resolved = slots ?? _scope.plan.windowSlotsOf(solution, ids);
      return [
        for (final s in resolved)
          take(
            s.column,
            s.region,
            s.width,
            min: !isBand && s.minimized,
            start: s.start,
          ),
      ];
    }
    final window = <MzRowCell>[];
    Map<Object, int>? leafAt;
    final seen = <Object>{};
    final leaves =
        data?.leavesFor(solution) ??
        _scope.plan.displayLeavesAt(solution.viewportWidth);
    final placeOf = starts == null ? null : leafIndexOf(leaves);
    for (final id in ids) {
      final place = placeOf?[id];
      final start = run.length > 1 && run.contains(id)
          ? run.first
          : place != null
          ? leaves[starts![place]].id
          : band?.startOf[id] ?? id;
      if (!seen.add(start) || (band?.rowsAbove[start] ?? 0) < 0) continue;
      final column = _scope.plan.columnById(start);
      if (column == null) continue;
      final count = band?.spans[start] ?? 1;
      final span = place == null
          ? null
          : _spanIds(starts!, leaves, starts[place]);
      final cellIds = run.length > 1 && start == run.first
          ? run
          : span != null && span.length > 1
          ? span
          : count > 1
          ? [
              for (
                var i = (leafAt ??= leafIndexOf(leaves))[start]!, k = 0;
                k < count;
                k++
              )
                leaves[i + k].id,
            ]
          : const <Object>[];
      final width = cellIds.isNotEmpty
          ? cellIds.fold<double>(0, (s, l) => s + (solution.widthById[l] ?? 0))
          : solution.widthById[start] ?? 0;
      final (rows, tops) = (band?.rowsAbove[start] ?? 0, _bandTops);
      window.add(
        take(
          column,
          solution.regionOf(start),
          width,
          min: !isBand && _isMinimized(solution, start),
          cIds: cellIds,
          grp: isBand ? band?.groups[start] : null,
          rise: rows > 0 && tops != null && tops.isNotEmpty
              ? tops.last - tops[math.max(0, tops.length - 1 - rows)]
              : 0,
        ),
      );
    }
    return window;
  }

  // Where the cells of a row that spans its own columns start
  // ([MzTableRowCellText.spans], as [MzCellGeometry.startsOf] places a
  // data row's); null when none spans.
  List<int>? _ownStartsOf(
    MzTableRowCellText? text,
    MzColumnSolution? solution,
  ) => switch (text) {
    final text? when text.spans => mzSpanStarts(
      solution != null
          ? _scope.plan.displayLeavesAt(solution.viewportWidth)
          : _scope.plan.displayLeaves,
      text.spanOf,
      regionOf: solution != null ? (c) => solution.regionOf(c.id) : null,
    ),
    _ => null,
  };

  // The ids of the merged cell whose first leaf is at [first] of
  // [leaves], as [starts] (`MzCellGeometry.startsOf`) places them.
  static List<Object> _spanIds(
    List<int> starts,
    List<MzColumn> leaves,
    int first,
  ) => [
    for (var i = first; i < starts.length && starts[i] == first; i++)
      leaves[i].id,
  ];

  // The columns a group row's label spans, in display order, as the last
  // layout placed it ([_labelRunOf]).
  List<Object> _labelRun = const [];

  // The narrowest a group row's label run is before a wider one wins.
  static const double _kMinLabelWidth = 120;

  // The columns a group row's label spans at [solution]: a run of shown
  // columns in one region, up to a column with an aggregate (which shows
  // the group's). The first run, in display order, at least
  // [_kMinLabelWidth] wide wins, else the widest; with no run, every
  // column.
  static List<Object> _shownIds(MzColumnSolution s) => [
    ...s.leadingIds,
    ...s.bodyIds,
    ...s.trailingIds,
  ];

  List<Object> _labelRunOf(MzColumnSolution s) {
    final shown = _shownIds(s);
    final runs = <List<Object>>[];
    List<Object>? open;
    MzColumnPin? reg;
    for (final id in shown) {
      if (_scope.plan.columnById(id)?.aggregate != null ||
          id == _w.checkboxColumn) {
        open = null;
        continue;
      }
      final at = s.regionOf(id);
      if (open == null || at != reg) runs.add(open = []);
      reg = at;
      open.add(id);
    }
    if (runs.isEmpty) {
      return shown.isEmpty
          ? const []
          : [
              shown.firstWhere(
                (id) => id != _w.checkboxColumn,
                orElse: () => shown.first,
              ),
            ];
    }
    double wOf(List<Object> r) =>
        r.fold(0, (sum, id) => sum + (s.widthById[id] ?? 0));
    return runs.firstWhere(
      (r) => wOf(r) >= _kMinLabelWidth,
      orElse: () => runs.reduce((a, b) => wOf(b) > wOf(a) ? b : a),
    );
  }

  /// Returns whether [cell] shows the row's [disclosure]: the disclosure's
  /// column, or a group row's label cell.
  bool disclosesIn(MzRowCell cell) => switch (disclosure) {
    null => false,
    MzRowDisclosure(:final column?) => cell.column.id == column,
    _ => _w.role == .group && isLabel(cell.column.id),
  };

  /// Returns whether [id] is the column of a group row's label cell (the first
  /// of its label run).
  bool isLabel(Object id) => _labelRun.isNotEmpty && id == _labelRun.first;

  // Whether [cell] grows a row that measures its cells: a data column
  // that drives the height; every cell of an [autoHeight] footer or app
  // row; in a header or band, a cell ending in this row (not one rising
  // over the rows above, nor an empty band cell).
  bool _drives(MzRowCell cell) => switch (_w.role) {
    .data => cell.column.drivesRowHeight && !cell.joinsUp,
    .footer || .custom => _w.autoHeight,
    .filter => false,
    .header => cell.rise == 0,
    .band => cell.rise == 0 && cell.group != null,
    .group || .placeholder => false,
  };

  // The painted label of a band cell: its group's label, else its kind
  // and size, never its internal id.
  static String _groupName(MzColumnGroup group) =>
      group.label ??
      'Column group, ${mzLeavesOf(group.children).length} columns';

  @override
  void performLayout() {
    final constraints = this.constraints;
    assert(
      constraints.hasBoundedWidth,
      'An MzTable row needs a bounded width: the table is as wide as its '
      'viewport.',
    );
    final width = constraints.maxWidth;
    final before = _solution;
    final solution = _solution = _scope.plan.solve(width);
    final pre = _pre;
    _pre = null;
    final hit =
        pre != null &&
        identical(pre.$1, solution) &&
        pre.$2 ==
            (
              bodyPixels,
              leadingPixels,
              trailingPixels,
              _scope.columnCacheExtent,
            );
    final ids = hit ? pre.$3 : _windowOf(solution);
    final least = _w.extent ?? _baseHeight;
    final fixed = constraints.hasTightHeight
        ? constraints.maxHeight
        : _measures
        ? null
        : least;

    // The window's cells, in display order: the ones laid out before at
    // the same size kept.
    final window = _cellsOfWindow(
      solution,
      fixed,
      ids,
      slots: hit ? pre.$4 : null,
    );
    final measured =
        _keptMountedCells(
          solution,
          window,
          fixed == null ? _measuredCells(solution, window) : null,
        ) ??
        const <MzRowCell>[];
    final shown = _cells;
    _layouts++;
    // The label of a footer or a group row goes to another column with the
    // solution.
    final labels = _w.role == .footer || _w.role == .group;
    _readStyles(
      window,
      measured,
      carries: !labels || identical(solution, before),
    );
    if (hit && !SemanticsBinding.instance.semanticsEnabled) {
      _askedCells = pre.$5;
      _askedSpoken = const [];
    } else {
      _askForWidgets(window, measured, width);
    }

    var height = _showTexts(window, fixed, fixed ?? least);
    _textMeasured?.clear();
    if (fixed == null) height = _measureTexts(measured, height);
    _releaseAllBut(window, shown);
    if (firstChild != null) {
      for (final c in measured) {
        c.child = _childManager?.childOf(c.column.id);
      }
      if (fixed == null) {
        height = _measureBoxes(measured, _measureBoxes(window, height));
      }
      for (final c in measured.isEmpty ? window : window.followedBy(measured)) {
        if (c.child case final ch?) {
          _layoutChild(c, ch, c.width, height + c.rise);
        }
      }
    }
    _cells = _laidOut = window;
    _measured = measured;
    _windowIds = ids;
    _paintedBody = bodyPixels;
    _paintedLeading = leadingPixels;
    _paintedTrailing = trailingPixels;
    if (!sizedByParent) size = constraints.constrain(Size(width, height));
    // The table's tooltip on a cell of this row lays out after it, deeper
    // ([RenderMzTipSlot]): its rect and its cut are this layout's.
    if (_scope.tooltips != null || _w.role == .header) {
      if (table?.tipSlotOf(this) case final slot?) {
        invokeLayoutCallback<BoxConstraints>((_) => slot.markFrom(this));
      }
    }
  }

  List<MzRowCell>? _measuredCells(MzColumnSolution s, List<MzRowCell> window) {
    if (_w.role == .band) return null;
    final shown = {
      for (final c in window) ...[c.column.id, ...c.ids],
    };
    final spans = _w.role == .data ? _w.geometry : null;
    final starts = spans != null ? _laidOutStarts : _ownStartsOf(cellText, s);
    final leaves =
        spans?.leavesFor(s) ?? _scope.plan.displayLeavesAt(s.viewportWidth);
    final placeOf = starts == null ? null : leafIndexOf(leaves);
    List<MzRowCell>? cells;
    for (final id in _shownIds(s)) {
      final col = _scope.plan.columnById(id);
      final place = placeOf?[id];
      if (col == null ||
          shown.contains(id) ||
          _isMinimized(s, id) ||
          (place != null && starts![place] != place)) {
        continue;
      }
      final ids = place == null
          ? const <Object>[]
          : _spanIds(starts!, leaves, place);
      final w = ids.length > 1
          ? ids.fold<double>(0, (sum, l) => sum + (s.widthById[l] ?? 0))
          : s.widthById[id]!;
      final cell =
          MzRowCell(
              col,
              s.regionOf(id),
              w,
              null,
              ids: ids.length > 1 ? ids : const [],
            )
            ..joinsUp =
                _w.role == .data &&
                (_w.geometry?.mergesUp(_w.index, col) ?? false);
      if (_drives(cell)) (cells ??= []).add(cell);
    }
    return cells;
  }

  List<MzRowCell>? _keptMountedCells(
    MzColumnSolution sol,
    List<MzRowCell> window,
    List<MzRowCell>? measured,
  ) {
    if (_w.role != .header &&
        (_w.role != .data || _editingColumn == null) &&
        _w.keepMounted.isEmpty) {
      return measured;
    }
    var cells = measured;
    for (final id in [
      if (_w.role == .header)
        for (final c in _scope.plan.leaves)
          if (c.maintainHeaderState) c.id,
      if (_w.role == .data) ?_editingColumn,
      ..._w.keepMounted,
    ]) {
      if (window.any((c) => c.column.id == id) ||
          (cells?.any((c) => c.column.id == id) ?? false) ||
          _isMinimized(sol, id)) {
        continue;
      }
      final (c, w) = (_scope.plan.columnById(id), sol.widthById[id]);
      if (c != null && w != null) {
        (cells ??= []).add(MzRowCell(c, sol.regionOf(id), w, null));
      }
    }
    return cells;
  }

  // Reads the row's style and the cells', now (render time): a kept cell
  // laid out again lets go of what it held first. A cell the last layout
  // read (its text, or its widget) is carried as it is when the row [carries],
  // so a sideways scroll reads only the cells that come into the window, as a
  // list lays out only the children it adds.
  void _readStyles(
    List<MzRowCell> window,
    List<MzRowCell> measured, {
    required bool carries,
  }) {
    final isPlain =
        _w.role == .data &&
        _scope.style == null &&
        _edits?.pending == null &&
        _edits?.saving == null &&
        markKey == null;
    _hasMinimized = false;
    for (final cell in window) {
      if (cell.minimized) _hasMinimized = true;
      if (cell.dirtyText) {
        cell.dirtyText = false;
      } else if (carries && (cell.content != null || cell.child != null)) {
        cell.carriedIn = _layouts;
      } else {
        if (cell.hasPainted) cell.clear();
        final col = cell.column;
        if (isPlain && col.cellFormat == null && col.enabledOf == null) {
          cell
            ..flashes = false
            ..saving = false
            ..style = col.cellStyle ?? _scope.theme.cellStyle
            ..columnStyle = null
            ..enabled = true;
        } else {
          _text.restyle(cell);
        }
      }
    }
    if (measured.isNotEmpty) measured.forEach(_text.restyle);
    final rowStyle = _laidOutRowStyle = _rowStyle;
    final states = _states(rowStyle);
    _rowText =
        _w.role == .data &&
            rowStyle == null &&
            _scope.theme.rowTextStyle == null &&
            states.isEmpty
        ? _scope.textStyle
        : _text.rowTextStyle(rowStyle, states);
    _rowStates = states;
  }

  void _askForWidgets(
    List<MzRowCell> window,
    List<MzRowCell> measured,
    double width,
  ) {
    final m = _childManager;
    List<MzTableRowCell>? asked;
    if (m != null &&
        (_w.role != .data ||
            _scope.plan.hasWidgetColumns ||
            _editingColumn != null ||
            (_edits?.editing ?? false) ||
            _w.disclosure != null ||
            _w.checkboxColumn != null ||
            _w.cellBuilder != null ||
            _hasMinimized)) {
      final leaves = _signature == null
          ? null
          : _scope.plan.displayLeavesAt(width);
      final rects = _resolveMarkRects(leaves);
      for (final c in measured.isEmpty ? window : window.followedBy(measured)) {
        if ((_w.role == .custom || _w.role == .footer) &&
            (c.carriedIn == _layouts
                ? c.content != null
                : (c.read = _text.plainTextOf(c.column)) != null)) {
          continue;
        }
        if (m.buildsCell(c.column, group: c.group, minimized: c.minimized)) {
          (asked ??= []).add(_askedCell(c, leaves, rects));
        }
      }
    }
    _askedCells = asked ?? const [];
    _askedSpoken =
        _w.role == .data && SemanticsBinding.instance.semanticsEnabled
        ? [
            for (final c in window)
              if (c.column.semanticsText != null && !c.minimized) c,
          ]
        : const [];
    if (m != null &&
        (_askedSpoken.isNotEmpty ||
            m.needsCellUpdate(_askedCells) ||
            (_askedCells.isEmpty && (firstChild != null || m.hasAnyCells)))) {
      runLayoutCallback();
    }
  }

  MzTableRowCell _askedCell(
    MzRowCell cell,
    List<MzColumn>? leaves,
    List<(int, int, int, int)>? rects,
  ) {
    final ownText = cell.style?.textStyle;
    final hasRowStyle =
        _scope.theme.rowTextStyle != null || _scope.style?.row != null;
    TextStyle? textStyle;
    if (hasRowStyle ||
        ownText != null ||
        !identical(_rowText, _scope.textStyle)) {
      final states =
          leaves == null &&
              !_hovered &&
              !(cell.columnStyle?.highlighted ?? false) &&
              cell.column.enabledOf == null
          ? _rowStates
          : marksOn(cell, _rowStates, leaves, rects).states;
      textStyle = _text.widgetTextStyle(cell, _rowText, states);
      if (!hasRowStyle &&
          identical(textStyle, _scope.textStyle) &&
          (ownText == null || ownText is WidgetStatePropertyAll<TextStyle?>)) {
        textStyle = null;
      }
    }
    return (
      column: cell.column,
      group: cell.group,
      end: cell.end,
      minimized: cell.minimized,
      textStyle: textStyle,
      alignment: cell.style?.alignment,
    );
  }

  double _showTexts(List<MzRowCell> window, double? fixed, double least) {
    var height = least;
    final hasChildren = firstChild != null;
    var next = firstChild;
    _maxRise = 0;
    final fastPlain =
        fixed != null &&
        !hasChildren &&
        _w.role == .data &&
        _scope.tooltips == null &&
        markKey == null &&
        _w.disclosure == null &&
        _edits?.pending == null &&
        _w.itemIndex == null;
    final idx = _w.index;
    for (final cell in window) {
      if (cell.rise > _maxRise) _maxRise = cell.rise;
      if (fastPlain) {
        cell.child = null;
        if ((cell.carriedIn == _layouts && cell.content != null) ||
            cell.minimized) {
          continue;
        }
        if (cell.column.text case final fn?
            when cell.column.richText == null &&
                identical(cell.read, MzRowCell.unread) &&
                !cell.hasPainted) {
          final s = fn(idx);
          if (s.isNotEmpty) {
            cell
              ..content = s
              ..shown = s
              ..textStyle = cell.style == null
                  ? _rowText
                  : _text.widgetTextStyle(cell, _rowText, _rowStates);
          }
          continue;
        }
        _showText(cell);
        continue;
      }
      final id = cell.column.id;
      if (hasChildren) {
        if (next != null &&
            (next.parentData! as MzCellParentData).columnId == id) {
          cell.child = next;
          next = childAfter(next);
        } else {
          cell.child = _childManager?.childOf(id);
        }
      } else {
        cell.child = null;
      }
      if (cell.child == null || _scope.tooltips != null || cell.hasPainted) {
        _showText(cell);
      }
      if (fixed == null && _drives(cell)) {
        height = math.max(height, _text.laidOut(cell)?.height ?? 0);
      }
    }
    return height;
  }

  void _showText(MzRowCell cell) {
    final hasWidget = cell.child != null;
    if (hasWidget && cell.hasPaintedContent) {
      cell.clear();
    } else if ((cell.carriedIn == _layouts &&
            (cell.content != null || hasWidget)) ||
        cell.minimized) {
      return;
    }
    final col = cell.column;
    Object? text;
    if (!hasWidget) {
      text = _w.role != .band
          ? (identical(cell.read, MzRowCell.unread)
                ? _text.textOf(col)
                : cell.read)
          : cell.group == null
          ? null
          : _groupName(cell.group!);
      cell.hasPainted ? cell.clear() : cell.read = MzRowCell.unread;
    }
    if (_scope.tooltips != null && _w.role == .data) {
      final note = col.noteOf?.call(_w.index);
      cell
        ..note = note == '' ? null : note
        ..tip = col.tooltip?.call(_w.index);
    }
    if (hasWidget) return;
    TextStyle ownStyle() =>
        _rowText.merge(cell.style?.textStyle?.resolve(_rowStates));
    if (markKey case final key?
        when _scope.marks!.markedColumns.contains(col.id)) {
      cell.bar = _scope.marks!.barAt(key, col.id);
      if (_scope.marks!.iconAt(key, col.id) case final ic?) {
        _text.layoutIcon(cell, ic, ownStyle(), cell.width);
      }
    }
    if (disclosesIn(cell)) _text.layoutToggle(cell, ownStyle());
    if (text != null && text != '') {
      _text.show(cell, text, _rowText, _rowStates);
    }
  }

  bool _measuresAnew(MzRowCell cell) {
    final text = _text.textOf(cell.column);
    return (text == '' ? null : text) != cell.content ||
        !MzRowText.laysOutSame(cell.style, _text.cellStyleOf(cell));
  }

  double _measureTexts(List<MzRowCell> measured, double least) {
    var height = least;
    for (final cell in measured) {
      final id = cell.column.id;
      if ((_childManager?.hasCell(id) ?? false) || !_drives(cell)) continue;
      (_textMeasured ??= []).add(cell);
      final text = identical(cell.read, MzRowCell.unread)
          ? _text.textOf(cell.column)
          : cell.read;
      if (text == null || text == '') continue;
      final key = markKey;
      _text.show(cell, text, _rowText, _rowStates);
      if (_text.laidOut(
            cell,
            hasIcon:
                key != null &&
                _scope.marks!.markedColumns.contains(id) &&
                _scope.marks!.iconAt(key, id) != null,
          )
          case final lo?) {
        height = math.max(height, lo.height);
        lo.paragraph.release();
      }
      cell.laidOut = null;
    }
    return height;
  }

  void _releaseAllBut(List<MzRowCell> window, List<MzRowCell> shown) {
    _flashing = _saving = false;
    for (final cell in window) {
      cell.shownIn = _layouts;
      _flashing |= cell.flashes;
      _saving |= cell.saving;
    }
    for (final cell in shown) {
      if (cell.shownIn != _layouts) cell.release();
    }
    if (_saving) _scope.onSavingCellSeen?.call();
  }

  double _measureBoxes(List<MzRowCell> cells, double least) {
    var height = least;
    for (final cell in cells) {
      final box = cell.child;
      if (box == null || !_drives(cell)) continue;
      final pad = showsEditor(cell.column.id)
          ? EdgeInsets.zero
          : cell.style?.padding?.resolve(_textDirection) ?? EdgeInsets.zero;
      final w = math.max<double>(0, cell.width - pad.horizontal);
      final needed = _needsBoxLayout(box)
          ? (box..layout(
                  BoxConstraints.tightFor(width: w),
                  parentUsesSize: true,
                ))
                .size
                .height
          : box.getMinIntrinsicHeight(w);
      height = math.max(height, needed + pad.vertical);
    }
    return height;
  }

  /// The table node above the row, or null.
  RenderMzTableNode? get table {
    var up = parent;
    while (up != null && up is! RenderMzTableNode) {
      up = up.parent;
    }
    return up is RenderMzTableNode ? up : null;
  }

  TextStyle _rowText = const TextStyle();

  /// The base text style of the row's cells, as the last layout resolved
  /// it: the cells' own states resolve their text styles over it.
  TextStyle get baseTextStyle => _rowText;

  // The row's states as the last layout resolved them.
  Set<WidgetState> _rowStates = const {};

  /// The row states used to lay out painted text in the last layout pass.
  Set<WidgetState> get laidOutStates => _rowStates;

  // Whether [node]'s subtree contains a render object that cannot report
  // intrinsic dimensions (such as `LayoutBuilder` or a viewport) and must
  // be measured via box layout instead.
  bool _needsBoxLayout(RenderObject node) {
    if (node is RenderAbstractLayoutBuilderMixin ||
        node is RenderAbstractViewport ||
        node is RenderTwoDimensionalViewport) {
      return true;
    }
    var found = false;
    node.visitChildren((c) => found = found || _needsBoxLayout(c));
    return found;
  }

  // The widget cells the last layout asked for, each in its newly resolved
  // text style; when [all] is false, only cells whose style resolves text by
  // state (`MzCellStyle.textStyle`) are checked. Returns null when no cell's
  // text style changed.
  List<MzTableRowCell>? _restyledCells({bool all = false}) {
    if (_askedCells.isEmpty) return null;
    final byId = {for (final c in _cells.followedBy(_measured)) c.column.id: c};
    bool takes(MzRowCell? c) =>
        c != null &&
        (all ||
            (c.style?.textStyle != null &&
                c.style!.textStyle is! WidgetStatePropertyAll<TextStyle?>));
    if (!all && !_askedCells.any((a) => takes(byId[a.column.id]))) return null;
    final leaves = markLeaves;
    final rects = _resolveMarkRects(leaves);
    final out = [
      for (final a in _askedCells)
        if (byId[a.column.id] case final c? when takes(c))
          _askedCell(c, leaves, rects)
        else
          a,
    ];
    for (var i = 0; i < out.length; i++) {
      if (out[i].textStyle != _askedCells[i].textStyle) return out;
    }
    return null;
  }

  // The widget cells the last layout asked its child manager for.
  List<MzTableRowCell> _askedCells = const [];

  /// Whether the last layout asked for widget cells: only then does a new
  /// row widget, or a change of what its cells depend on, lay the row out
  /// to build them again (`MzTableRowElement`).
  bool get asksForCells => _askedCells.isNotEmpty || _askedSpoken.isNotEmpty;

  // The painted cells whose spoken words the last layout asked for.
  List<MzRowCell> _askedSpoken = const [];

  @override
  void layoutCallback() {
    final manager = _childManager;
    manager?.updateCells(_askedCells);
    for (final cell in _askedSpoken) {
      cell.spoken = manager?.semanticsTextOf(cell.column, _w.index);
    }
  }

  /// A row that does not grow to its cells is as high as its [extent] or
  /// the theme's height for its role, whatever its cells: its size comes
  /// from its constraints alone, so it is a relayout boundary, and a
  /// sideways scroll that lays its cells out again lays out nothing above
  /// it (the row's shape), as a `RenderConstrainedOverflowBox` with
  /// `OverflowBoxFit.max` sizes itself by its constraints.
  @override
  bool get sizedByParent => !_measures;

  @override
  void performResize() => size = computeDryLayout(constraints);

  double? get _ownHeight => _measures ? null : _w.extent ?? _baseHeight;

  bool _hasWideBandCell(MzColumnSolution s) => _cells.any((c) {
    if (c.group == null || c.child == null) return false;
    final (l, r) = _regionBounds(s, c.region, size.width);
    return r > l && c.width > r - l;
  });

  // Lays [box] out in its [width] x [height] cell, tight, as a
  // `ListView.builder` item fills its slot, inside the cell style's
  // padding (`RenderPadding`); a cell style's alignment is the cell's
  // own `Align` (`MzTableRowCell.alignment`), so a change inside the cell
  // never lays the row out again. Its offset in the cell goes in its
  // parent data, as `RenderPadding` places its child.
  void _layoutChild(
    MzRowCell cell,
    RenderBox box,
    double width,
    double height,
  ) {
    final pad = showsEditor(cell.column.id)
        ? EdgeInsets.zero
        : switch (cell.style?.padding) {
            null => EdgeInsets.zero,
            final EdgeInsets e => e,
            final g => g.resolve(_textDirection),
          };
    var (bw, sx) = (width, 0.0);
    if (_w.role == .band && cell.group != null && _solution != null) {
      final (s, w) = (_solution!, constraints.maxWidth);
      final (cl, cr) = _regionBounds(s, cell.region, w);
      final rw = cr - cl;
      if (rw > 0 && width > rw) {
        if (_cellLeftOf(s, cell, w, width) case final left?) {
          bw = rw;
          sx = (cl - left).clamp(0.0, width - bw);
        }
      }
    }
    box.layout(
      BoxConstraints.tightFor(
        width: math.max(0, bw - pad.horizontal),
        height: math.max(0, height - pad.vertical),
      ),
    );
    (box.parentData! as MzCellParentData).offset =
        sx == 0 && pad.left == 0 && pad.top == 0
        ? Offset.zero
        : Offset(sx + pad.left, pad.top);
  }

  // Whether the row grows to its cells (no fixed height): a data row
  // without an [extent] with a column that drives the height; a header,
  // footer or app row with [autoHeight]; a spanned band with [autoHeight].
  bool get _measures => switch (_w.role) {
    .data =>
      _w.extent == null && _scope.plan.leaves.any((c) => c.drivesRowHeight),
    .header => _w.autoHeight,
    .band => _w.autoHeight && (_band?.spanned ?? false),
    .footer || .custom => _w.autoHeight,
    .group || .placeholder || .filter => false,
  };

  bool _isMinimized(MzColumnSolution solution, Object id) =>
      (_scope.plan.hasAnyMinimized && _scope.plan.isMinimized(id)) ||
      solution.budgetMinimizedIds.contains(id);

  @override
  double computeMinIntrinsicHeight(double width) => _w.extent ?? _baseHeight;

  @override
  double computeMaxIntrinsicHeight(double width) => _w.extent ?? _baseHeight;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    Size(constraints.maxWidth, _w.extent ?? _baseHeight),
  );

  // ---- Geometry -------------------------------------------------------------

  double? _cellLeftOf(
    MzColumnSolution solution,
    MzRowCell cell,
    double rowWidth,
    double width,
  ) {
    final region = cell.region;
    final inArea =
        region == .leadingScrollArea || region == .trailingScrollArea;
    final double? start;
    if (cell.start case final s?) {
      start = region == .none
          ? solution.leadingPinnedWidth - bodyPixels + s
          : s;
    } else {
      final id = cell.column.id;
      start =
          (inArea
                  ? areaSpanOf(solution, id, region)
                  : solution.shownSpanOf(
                      id,
                      scroll: bodyPixels,
                      leadingScrollAreaScroll: leadingPixels,
                      trailingScrollAreaScroll: trailingPixels,
                    ))
              ?.$1;
    }
    if (start == null) return null;
    final base = rtl ? rowWidth - start - width : start;
    return inArea || _scope.plan.slide == null || _scope.plan.preview == null
        ? base
        : base + _slideOf(cell);
  }

  /// The physical left of [cell] in the row, and its width, where the
  /// current offsets show it.
  (double, double)? cellPlaceOf(MzRowCell cell) {
    final s = _solution;
    if (s == null) return null;
    final w = cell.width;
    return switch (_cellLeftOf(s, cell, size.width, w)) {
      final left? => (left, w),
      null => null,
    };
  }

  // Slide offset for [cell]: multi-column cells (group bands or merged data
  // cells) only slide when every leaf they span moves together, so reordering
  // leaves inside a group/span keeps the unmoved span anchored in place.
  double _slideOf(MzRowCell cell) {
    final slide = _scope.plan.slideOf(cell.column.id);
    if (slide == 0 || cell.ids.length <= 1) return slide;
    for (var i = 1; i < cell.ids.length; i++) {
      if ((_scope.plan.slideOf(cell.ids[i]) - slide).abs() > kMzEdgeTolerance) {
        return 0;
      }
    }
    return slide;
  }

  /// The cell whose widget is [child], in the window or measured out of
  /// it; null for none.
  MzRowCell? cellOf(RenderBox child) {
    final id = (child.parentData! as MzCellParentData).columnId;
    return id == null
        ? null
        : _cellById(id) ??
              _measured.where((c) => c.column.id == id).firstOrNull;
  }

  (double, double) _regionBounds(
    MzColumnSolution solution,
    MzColumnPin region,
    double w,
  ) {
    final (double start, double end) = switch (region) {
      .leadingScrollArea => (
        solution.leadingScrollAreaStart,
        solution.leadingScrollAreaStart + solution.leadingScrollAreaWidth,
      ),
      .trailingScrollArea => (
        solution.trailingScrollAreaStart,
        solution.trailingScrollAreaStart + solution.trailingScrollAreaWidth,
      ),
      .leading || .trailing => (0, w),
      _ => (solution.leadingPinnedWidth, w - solution.trailingPinnedWidth),
    };
    return rtl ? (w - end, w - start) : (start, end);
  }

  /// The physical rect of the region [region] shows in.
  Rect regionRect(MzColumnSolution solution, MzColumnPin region) {
    final (left, right) = _regionBounds(solution, region, size.width);
    return Rect.fromLTRB(left, 0, right, size.height);
  }

  // ---- Paint ----------------------------------------------------------------

  /// Whether any cell in the last laid-out window is minimized.
  bool get hasMinimized => _hasMinimized;
  bool _hasMinimized = false;

  static const _pinBucket = [0, 5, 5, 1, 2, 3, 4];

  @override
  bool get isRepaintBoundary => false;

  @override
  bool get alwaysNeedsCompositing =>
      firstChild != null &&
      _w.role != .header &&
      dragSourceMode == .ghost &&
      _scope.plan.preview?.value?.draggedId != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final solution = _solution;
    if (solution == null || size.isEmpty) return _releasePaintState();
    _usedGhostOpacity = false;
    _paintedBody = bodyPixels;
    _paintedLeading = leadingPixels;
    _paintedTrailing = trailingPixels;
    final rowStyle = _rowStyle;
    final states = _states(rowStyle);
    if (_cursorMarks != null && _signature != null) {
      _painter.beginMarksPass(solution);
    }
    final (radius, t) = (_w.decorationRadius, _scope.theme);
    Canvas canvasOf() => context.canvas;
    void withRadius(VoidCallback fn) {
      if (radius != null) {
        context.canvas
          ..save()
          ..clipRRect(radius.toRRect(ownRect(offset)));
      }
      fn();
      if (radius != null) context.canvas.restore();
    }

    withRadius(
      () => _painter.paintDecorations(canvasOf, offset, rowStyle, states),
    );
    final hasMarks = _painterField?.hasMarksPass ?? false;
    final clips = hasMarks ? List<Rect?>.filled(5, null) : null;
    void pass(List<MzRowCell> cells, Rect? clip, int layer) => cells.isNotEmpty
        ? _paintCells(context, offset, states, cells, clip: clip, layer: layer)
        : _clipLayers?[layer].layer = null;
    List<List<MzRowCell>>? buckets;
    if (!solution.hasAnyPinning) {
      final c0 =
          solution.bodyContentWidth <= size.width &&
              bodyPixels == 0 &&
              _maxRise == 0
          ? null
          : clipOf(solution, .none);
      clips?[0] = c0;
      if (c0 == null) _clipLayers?[0].layer = null;
      pass(_cells, c0, 0);
      for (var i = 1; i < 5; i++) {
        _clipLayers?[i].layer = null;
      }
    } else {
      final b = buckets = _scope.textCache.pinBuckets;
      for (final l in b) {
        l.clear();
      }
      for (final c in _cells) {
        b[_pinBucket[c.region.index]].add(c);
      }
      final (sL, sT) = solution.stuckWidths(bodyPixels);
      final bodyW = math.max<double>(
        0,
        size.width - solution.leadingPinnedWidth - solution.trailingPinnedWidth,
      );
      void run(int idx, Rect clip, int layer) {
        final c = b[idx].isEmpty ? null : clip;
        clips?[idx] = c;
        pass(b[idx], c, layer);
      }

      run(0, _plainBodyClip(solution, sL, sT), 0);
      run(1, _plainBodyClip(solution, 0, sT), 3);
      run(
        2,
        _plainBodyClip(solution, math.min(sL, math.max(0, bodyW - sT)), 0),
        4,
      );
      if (t.pinTheme.fill != null &&
          (solution.leadingPinnedWidth > 0 ||
              solution.trailingPinnedWidth > 0)) {
        _painter.paintPinnedFill(context.canvas, offset, solution, states);
      }
      run(3, clipOf(solution, .leadingScrollArea), 1);
      run(4, clipOf(solution, .trailingScrollArea), 2);
      if (b[5].isNotEmpty) _paintCells(context, offset, states, b[5]);
      _scope.textCache.pinEdges.paint(
        canvasOf,
        offset & size,
        solution,
        shadow: t.pinTheme.shadow ?? const MzPinShadow(),
        line: t.border?.pinned,
        rtl: rtl,
        body: bodyPixels,
        leading: leadingPixels,
        trailing: trailingPixels,
      );
    }
    if (t.border != null) {
      withRadius(() {
        _painter.paintRowLinesDirect(context.canvas, offset);
        if (_w.geometry != null) {
          _painter.paintRunJoins(canvasOf, offset, solution, states);
        }
      });
    }
    if (hasMarks) {
      _paintCellMarks(context.canvas, offset, buckets, clips!);
      _painterField!.endMarksPass();
    }
    if (_hasMinimized || (_painterField?.hasStripClips ?? false)) {
      _painter.paintStrips(context, offset, solution);
    }
    if (!_usedGhostOpacity && _ghostOpacityLayer != null) {
      _ghostOpacityLayer!.layer = null;
      _ghostOpacityLayer = null;
    }
  }

  /// The visible clip rect of [reg] at the current horizontal offset
  /// (accounting for stuck scrolled-past columns, and for trailing pins that
  /// lie over the leading ones where the table is too narrow for both).
  Rect visibleClipOf(MzColumnSolution s, MzColumnPin reg) {
    final clip = clipOf(s, reg);
    if (reg == .leading) {
      final covered = s.trailingPinnedWidth;
      return rtl
          ? .fromLTRB(covered, clip.top, clip.right, clip.bottom)
          : .fromLTRB(clip.left, clip.top, clip.right - covered, clip.bottom);
    }
    if (reg != .none && !mzIsScrolledPast(reg)) return clip;
    final (lead, trail) = s.stuckWidths(bodyPixels);
    final bw = math.max<double>(
      0,
      size.width - s.leadingPinnedWidth - s.trailingPinnedWidth,
    );
    final plain = switch (reg) {
      .leadingWhenScrolledPast => _plainBodyClip(s, 0, trail),
      .trailingWhenScrolledPast => _plainBodyClip(
        s,
        math.min(lead, math.max<double>(0, bw - trail)),
        0,
      ),
      _ => _plainBodyClip(s, lead, trail),
    };
    return .fromLTRB(plain.left, clip.top, plain.right, clip.bottom);
  }

  Rect _plainBodyClip(MzColumnSolution s, double lead, double trail) {
    if (lead <= 0 && trail <= 0) return clipOf(s, .none);
    final w = size.width;
    final start = s.leadingPinnedWidth + lead;
    final end = math.max(start, w - s.trailingPinnedWidth - trail);
    final top = _maxRise > 0 && end > start ? -_maxRise : 0.0;
    return rtl
        ? Rect.fromLTRB(w - end, top, w - start, size.height)
        : Rect.fromLTRB(start, top, end, size.height);
  }

  /// The clip of [region]'s cells: its rect, reaching up over the rows
  /// above as far as a rising cell does.
  Rect clipOf(MzColumnSolution solution, MzColumnPin region) {
    final rect = regionRect(solution, region);
    return _maxRise > 0 && !rect.isEmpty
        ? Rect.fromLTRB(rect.left, -_maxRise, rect.right, rect.bottom)
        : rect;
  }

  List<LayerHandle<ClipRectLayer>>? _clipLayers;
  LayerHandle<ClipRectLayer> _clipLayer(int index) => (_clipLayers ??=
      List.generate(5, (_) => LayerHandle<ClipRectLayer>()))[index];
  LayerHandle<OpacityLayer>? _ghostOpacityLayer;
  bool _usedGhostOpacity = false;

  /// Returns whether scrolled-past column [id] is stuck at the edge of the pins
  /// (the body scrolled past its own place), not at its own place.
  bool isStuck(Object id) {
    final s = _solution;
    final a = s?.shownSpanOf(id, scroll: bodyPixels);
    final b = s?.spanOf(id, scroll: bodyPixels);
    return a != null && b != null && a.$1 != b.$1;
  }

  static bool _isPlainCell(MzRowCell c) =>
      !c.minimized &&
      !c.joinsUp &&
      !c.joinsDown &&
      c.column.paint == null &&
      c.column.divider == null &&
      c.icon == null &&
      c.toggle == null &&
      c.bar == null;

  static bool _isPlainTextCell(MzRowCell c) =>
      _isPlainCell(c) && c.child == null && c.style == null && c.note == null;

  static bool _isPlainWidgetCell(MzRowCell c) =>
      _isPlainCell(c) &&
      c.ids.isEmpty &&
      !mzIsScrolledPast(c.region) &&
      c.columnStyle == null &&
      !(c.style?.paints ?? false);

  void _paintCells(
    PaintingContext context,
    Offset offset,
    Set<WidgetState> states,
    List<MzRowCell> cells, {
    Rect? clip,
    int layer = 0,
  }) {
    if (cells.isEmpty || (clip != null && clip.isEmpty)) {
      if (clip != null) _clipLayers?[layer].layer = null;
      return;
    }
    final shownIn = clip?.shift(offset);
    Canvas? clipped;
    Canvas canvas() => shownIn == null
        ? context.canvas
        : (clipped ??= context.canvas
            ..save()
            ..clipRect(shownIn, doAntiAlias: false));

    final hasWidgets = firstChild != null;
    final paintRects = _paintRects..length = hasWidgets ? cells.length : 0;
    final plainBase =
        _w.role == .data &&
        !_flashing &&
        !(_painterField?.hasMarksPass ?? false) &&
        _scope.style == null &&
        _scope.treeGuides == null &&
        !(_scope.theme.cellTheme.editableCellStyle?.paints ?? false) &&
        _scope.plan.preview?.value == null &&
        _scope.theme.border?.column == null;
    final plainRow = hasWidgets && plainBase;
    final plainText =
        plainBase &&
        !rtl &&
        !_hovered &&
        _scope.marks == null &&
        _edits?.errors == null &&
        !_saving;
    final (leadW, bodyPx, rowH, cache) = (
      _solution!.leadingPinnedWidth,
      bodyPixels,
      size.height,
      _scope.textCache,
    );
    MzTextStyleSlot? plainSlot;
    var (hasChildren, clipsChild) = (false, false);
    for (var i = 0; i < cells.length; i++) {
      final cell = cells[i];
      if (plainText && cell.start != null && _isPlainTextCell(cell)) {
        if (hasWidgets) paintRects[i] = null;
        final left =
            offset.dx +
            (cell.region == .none ? leadW - bodyPx : 0.0) +
            cell.start!;
        if (shownIn == null ||
            (left + cell.width > shownIn.left && left < shownIn.right)) {
          if (cell.laidOut == null &&
              plainSlot == null &&
              _w.disclosure == null) {
            plainSlot = cache.plainSlotOf(
              _rowText,
              _textDirection,
              _scope.textScaler,
            );
          }
          if (cell.laidOut ?? _text.laidOut(cell, slot: plainSlot)
              case final t?) {
            MzRowCellPainter.paintParagraph(
              canvas(),
              t.paragraph,
              left,
              offset.dy,
              cell.width,
              rowH,
              left + t.x,
              offset.dy + t.topOffset(rowH),
            );
          }
        }
        continue;
      }
      if (cellRect(offset, cell) case final rect?
          when shownIn == null || rect.overlaps(shownIn)) {
        if (hasWidgets) paintRects[i] = rect;
        final child = hasWidgets && !cell.minimized ? cell.child : null;
        if (!(plainRow && child != null && _isPlainWidgetCell(cell))) {
          _painter.paintCell(canvas, offset, rect, cell, states);
        }
        if (child != null) {
          hasChildren = true;
          clipsChild |=
              shownIn != null &&
              (rect.left < shownIn.left ||
                  rect.right > shownIn.right ||
                  rect.top < shownIn.top ||
                  rect.bottom > shownIn.bottom);
        }
      } else if (hasWidgets) {
        paintRects[i] = null;
      }
    }
    clipped?.restore();
    if (!hasChildren) {
      if (clip != null) _clipLayers?[layer].layer = null;
      return;
    }
    void paintChildren(PaintingContext ctx, Offset off) {
      final dragId = _w.role == .header
          ? null
          : _scope.plan.preview?.value?.draggedId;
      for (var i = 0; i < cells.length; i++) {
        final (rect, cell) = (paintRects[i], cells[i]);
        final child = rect == null || cell.minimized ? null : cell.child;
        if (child == null) continue;
        final dragged = dragId != null && cell.column.id == dragId;
        if (dragged && dragSourceMode == .hidden) continue;
        final at =
            rect!.topLeft + (child.parentData! as MzCellParentData).offset;
        if (dragged && dragSourceMode == .ghost) {
          _usedGhostOpacity = true;
          final h = _ghostOpacityLayer ??= LayerHandle<OpacityLayer>();
          h.layer = ctx.pushOpacity(
            .zero,
            90,
            (c, o) => c.paintChild(child, o + at),
            oldLayer: h.layer,
          );
        } else {
          ctx.paintChild(child, at);
        }
        if (treeGuides?.paintOrder == .aboveItems && disclosesIn(cell)) {
          _painter.paintTreeGuides(ctx.canvas, off, rect, cell);
          if (cell.toggle case final t?) {
            _painter.paintToggleGlyph(ctx.canvas, rect, t, cell);
          }
        }
        if (cell.note != null && !cell.joinsUp) {
          _painter.paintNoteMarker(() => ctx.canvas, rect);
        }
        if (!showsEditor(cell.column.id)) {
          if (_edits?.errors?[cell.column.id] case final result?) {
            _painter.paintValidation(ctx.canvas, rect, result);
          }
          if (cell.saving) _painter.paintSaving(ctx.canvas, rect);
        }
      }
    }

    if (clip == null || !clipsChild) {
      if (clip != null) _clipLayers?[layer].layer = null;
      paintChildren(context, offset);
    } else {
      final h = _clipLayer(layer);
      h.layer = context.pushClipRect(
        needsCompositing,
        offset,
        clip,
        paintChildren,
        oldLayer: h.layer,
      );
    }
  }

  // The marks ([MzRowCellPainter.paintMarks]) of each cell pass; a plain
  // body cell's leave out the rects of scrolled-past cells over it.
  void _paintCellMarks(
    Canvas canvas,
    Offset offset,
    List<List<MzRowCell>>? b,
    List<Rect?> clips,
  ) {
    final (marks, cursor) = (_cursorMarks!, _cursorColumn);
    void pass(List<MzRowCell> cells, Rect? clip, [List<MzRowCell>? cutOut]) {
      if (cells.isEmpty || (clip != null && clip.isEmpty)) return;
      canvas.save();
      if (clip != null) canvas.clipRect(clip.shift(offset), doAntiAlias: false);
      for (final other in cutOut ?? const <MzRowCell>[]) {
        if (cellRect(offset, other) case final rect?) {
          canvas.clipRect(rect, clipOp: .difference, doAntiAlias: false);
        }
      }
      for (final cell in cells) {
        final at = _painter.markIndexOf(cell.column.id);
        if ((cellRect(offset, cell), at) case (final rect?, >= 0)) {
          _painter.paintMarks(
            canvas,
            rect,
            marks,
            at,
            lastPlaceOf(cell, at),
            cursorHere: cursor == cell.column.id,
          );
        }
      }
      canvas.restore();
    }

    if (b == null) return pass(_cells, clips[0]);
    final cut = b[1].isEmpty && b[2].isEmpty ? null : [...b[1], ...b[2]];
    for (var i = 0; i < 6; i++) {
      pass(b[i], i < 5 ? clips[i] : null, i == 0 ? cut : null);
    }
  }

  /// Where [cell] paints, or null for a cell out of sight.
  ///
  /// A rising cell paints over the rows above, whose hollow cells leave it the
  /// room.
  Rect? cellRect(Offset offset, MzRowCell cell) => switch (cellPlaceOf(cell)) {
    (final l, final w) => .fromLTWH(
      offset.dx + l,
      offset.dy - cell.rise,
      w,
      size.height + cell.rise,
    ),
    null => null,
  };

  /// The last place a data row's merged [cell] at place [at] covers (its
  /// [MzRowCell.ids]); [at] for a plain cell.
  int lastPlaceOf(MzRowCell cell, int at) =>
      _w.role == .data && cell.ids.length > 1 ? at + cell.ids.length - 1 : at;

  /// The id of the column whose cell shows at row-local [x] at the
  /// current offsets (`MzColumnPlan.columnAtX`), or null.
  Object? columnAtX(double x) => _scope.plan.columnAtX(
    x,
    size.width,
    textDirection: _textDirection,
    scroll: bodyPixels,
    leadingScrollAreaScroll: leadingPixels,
    trailingScrollAreaScroll: trailingPixels,
  );

  /// How far above this row's top edge the cell at row-local [x] rises
  /// (non-zero for a grown leaf header under `MzBandLayout.spanned`), or 0.
  double cellRiseAtX(double x) => _maxRise == 0
      ? 0
      : switch (columnAtX(x)) {
          final id? => _cellById(id)?.rise ?? 0,
          null => 0,
        };

  /// The row-local rect of column [id]'s cell where the current offsets
  /// show it, clipped to its region (the part that shows: a tooltip's
  /// anchor, the menu key's point); null while the row lays out no cell of
  /// it (scrolled out of the window).
  ///
  /// With [clipped] false, the whole cell's rect, wherever it is (a
  /// reveal's target: a cell past the view's edge).
  Rect? cellRectOf(Object id, {bool clipped = true}) {
    final s = _solution;
    if (s == null) return null;
    for (final cell in _cells) {
      if (cell.column.id != id && !cell.ids.contains(id)) continue;
      final rect = cellRect(.zero, cell);
      if (rect == null || !clipped) return rect;
      final vis = visibleClipOf(s, cell.region);
      if (vis.right <= vis.left) return null;
      final visible = rect.intersect(
        .fromLTRB(vis.left, -cell.rise, vis.right, vis.bottom),
      );
      return visible.isEmpty ? null : visible;
    }
    return null;
  }

  /// Returns whether column [id]'s laid-out text is cut off.
  bool isCutAt(Object id) => switch (_cellById(id)) {
    final cell? => _text.laidOut(cell)?.cut ?? false,
    null => false,
  };

  /// Returns whether column [id]'s cell is currently shown as a minimized
  /// strip.
  bool isMinimizedAt(Object id) => _cellById(id)?.minimized ?? false;

  /// Returns whether row-local [position] lands on this row's active fill
  /// handle.
  bool onFillHandle(Offset position) => _hits.onFillHandle(position);

  // ---- Hit testing and transforms ----------------------------------------

  @override
  bool hitTestSelf(Offset position) => true;

  // ---- An app row's hover ---------------------------------------------------
  //
  // The table tracks the mouse over its data rows (its hover state); an app
  // row tracks its own for the theme's hovered layer alone, with an
  // annotation in its hit path, as a `RenderParagraph` adds the `TextSpan`
  // under the pointer. Other rows add none.

  bool _mouseOver = false;

  /// Whether the mouse is over this app row ([MzTableRowRole.custom]).
  bool get mouseOver => _mouseOver;

  set mouseOver(bool value) {
    if (value == _mouseOver) return;
    _mouseOver = value;
    markNeedsPaint();
  }

  // The tap on the [disclosure]'s marker: the row adds a pointer that
  // goes down on it, as the Material slider's render object adds its
  // pointers to its own recognizers; made at the first such press.
  TapGestureRecognizer? _toggleTap;
  _MzGuideTap? _guideTap;

  Set<int>? _presses;

  // Reusable scratch rect slots for [_paintCells] (avoids per-frame
  // allocation).
  final List<Rect?> _paintRects = <Rect?>[];

  // Where a pointer lands on the row ([MzRowHits]).
  late final MzRowHits _hits = MzRowHits(this);

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    final was = _presses?.isNotEmpty ?? false;
    switch (event) {
      case PointerDownEvent() when _w.role == .data:
        (_presses ??= <int>{}).add(event.pointer);
      case PointerUpEvent() || PointerCancelEvent():
        _presses?.remove(event.pointer);
    }
    if ((_presses?.isNotEmpty ?? false) != was) markNeedsPaint();
    if (event is! PointerDownEvent) return;
    final hasGuide = _scope.treeGuides?.onGuideTap != null;
    final (pos, touch) = (event.localPosition, event.kind == .touch);
    void toggle() => (_toggleTap ??= TapGestureRecognizer(
      debugOwner: this,
    )..onTap = () => _w.onToggle?.call()).addPointer(event);
    if (hasGuide) {
      if (_w.onToggle != null &&
          _hits.onDisclosure(pos, touch: touch, excludeRails: true)) {
        return toggle();
      }
      if (_hits.onGuideLevel(pos) case final level?) {
        (_guideTap ??= _MzGuideTap(this)).arm(event, level);
        return;
      }
    }
    if (_w.onToggle != null && _hits.onDisclosure(pos, touch: touch)) toggle();
  }

  /// Returns whether this row has no vertical column boundary at [id]'s
  /// trailing edge.
  bool mergesEdgeOf(Object id) =>
      (_w.role == .custom && _cells.isEmpty) ||
      _cells.any(
        (c) => c.ids.length > 1 && c.ids.last != id && c.ids.contains(id),
      );

  /// Returns whether the row keeps a press at the row-local [position] from a
  /// column's resize zone over it: its fill handle, or the active cell's widget
  /// (its open editor, or the widget cell that has the keys), as the 1.x
  /// table's `yieldsAt` (a painted cell with the cursor keeps nothing).
  bool keepsPointerAt(Offset position) {
    if (!hasSize) return false;
    bool hasWidget(Object? id) =>
        id != null && _cells.any((c) => c.column.id == id && c.child != null);
    if (_w.role == .filter) return hasWidget(columnAtX(position.dx));
    if (_hits.onFillHandle(position) ||
        ((_edits?.allEditors ?? false) && hasWidget(columnAtX(position.dx)))) {
      return true;
    }
    final cursor = _cursorMarks?.cursor.value;
    return cursor != null &&
        cursor.active &&
        cursor.isRow(_w.index, _w.rowKey) &&
        hasWidget(cursor.column) &&
        (cellRectOf(cursor.column!)?.contains(position) ?? false);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _hits.hitTestCells(result, position);

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final cell = cellOf(child);
    final place = cell == null ? null : cellPlaceOf(cell);
    if (place == null) return;
    final at = (child.parentData! as MzCellParentData).offset;
    transform.translateByDouble(place.$1 + at.dx, at.dy - cell!.rise, 0, 1);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (final c in _cells) {
      if (c.child case final child?) visitor(child);
    }
  }

  void _markDescendantSemanticsSlotsDirty() {
    void visit(RenderObject c) {
      if (c is RenderMzTableNode) return;
      if (c is RenderMzSemanticsAnnotation) c.markNeedsSemanticsUpdate();
      c.visitChildren(visit);
    }

    visitChildren(visit);
  }

  MzRowSemantics? _semanticsField;
  MzRowSemantics get _semantics => _semanticsField ??= MzRowSemantics(this);

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    _semantics.describe(config);
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) => _semantics.assemble(node, config, children);

  @override
  void clearSemantics() {
    super.clearSemantics();
    _semanticsField?.clear();
  }

  /// The cell semantics nodes the row keeps for its next update: for
  /// tests, as `RenderParagraph` keeps its span nodes.
  @visibleForTesting
  int get debugCellSemanticsCount => _semanticsField?.cellNodeCount ?? 0;

  @override
  Rect? describeApproximatePaintClip(RenderObject child) {
    final (s, c) = (_solution, child is RenderBox ? cellOf(child) : null);
    if (c == null ||
        s == null ||
        c.region == .leading ||
        c.region == .trailing) {
      return null;
    }
    return cellPlaceOf(c) == null ? Rect.zero : clipOf(s, c.region);
  }

  // ---- Sideways reveal ------------------------------------------------------

  // Where the row's regions scroll to show a cell ([MzRowReveal]).
  late final MzRowReveal _reveal = MzRowReveal(this);

  @override
  RevealedOffset getOffsetToReveal(
    RenderObject target,
    double alignment, {
    Rect? rect,
    Axis? axis,
  }) => axis == .horizontal
      ? _reveal.bodyOffsetToReveal(target, rect)
      : RenderAbstractViewport.maybeOf(
              parent,
            )?.getOffsetToReveal(target, alignment, rect: rect, axis: axis) ??
            RevealedOffset(offset: 0, rect: rect ?? target.paintBounds);

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    final t = _reveal.targetOf(descendant, rect);
    _showInRegion(
      t.local,
      t.region,
      duration,
      curve,
      column: t.column,
      descendant: descendant,
      rect: rect,
    );
  }

  /// Shows the whole cell of column [id] on screen: its region scrolls to it
  /// (the body, or the pinned scroll area that holds it), then the ancestors,
  /// as [showOnScreen] does for a widget cell's descendant; a painted cell has
  /// none to pass.
  ///
  /// Nothing for a column the row does not show.
  void showCellOnScreen(
    Object id, {
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    if (_reveal.cellTargetOf(id) case final t?) {
      _showInRegion(
        t.local,
        t.region,
        duration,
        curve,
        column: id,
        rect: t.rect,
      );
    }
  }

  void _showInRegion(
    Rect? local,
    MzColumnPin region,
    Duration duration,
    Curve curve, {
    Object? column,
    RenderObject? descendant,
    Rect? rect,
  }) {
    final scroll = _reveal.scrollOf(region);
    if (local != null && scroll != null && scroll.hasPixels) {
      final (to, from) = (
        _reveal.offsetToShow(local, region, column: column),
        mzPixelsOf(scroll),
      );
      if (to != from) {
        duration == .zero
            ? scroll.jumpTo(to)
            : scroll.animateTo(to, duration: duration, curve: curve);
        return super.showOnScreen(
          rect: local.shift(Offset(rtl ? to - from : from - to, 0)),
          duration: duration,
          curve: curve,
        );
      }
    }
    super.showOnScreen(
      descendant: descendant,
      rect: rect,
      duration: duration,
      curve: curve,
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(EnumProperty('role', _w.role))
      ..add(IntProperty('index', _w.index))
      ..add(DiagnosticsProperty('rowKey', _w.rowKey, defaultValue: null))
      ..add(DoubleProperty('extent', _w.extent, defaultValue: null));
  }
}

/// Visits each painted, on-stage child of [n], skipping parked and offstage
/// kept-alive sliver children.
@internal
void mzVisitPainted(RenderObject n, RenderObjectVisitor visit) =>
    n.visitChildren((c) {
      if (!n.paintsChild(c)) return;
      if (c.parentData case KeepAliveParentDataMixin(keptAlive: true)) return;
      visit(c);
    });

/// The first laid-out row of [role] (a data row by default) under [root] that
/// [test] holds for, found among the rows the list lays out (O(rows in view)),
/// as a viewport's children are visited.
///
/// The table's one row lookup: every event-time or layout-time search for a row
/// goes through it, never a hit test.
@internal
RenderMzTableRow? mzDataRowWhere(
  RenderObject? root,
  bool Function(RenderMzTableRow row) test, {
  MzTableRowRole role = MzTableRowRole.data,
}) {
  var entered = false;
  for (var n = root; n != null && !entered; n = n.parent) {
    entered = n is RenderMzTableNode;
  }
  RenderMzTableRow? found;
  void visit(RenderObject c) {
    if (found != null) return;
    if (c is RenderMzTableNode) {
      if (entered) return;
      entered = true;
      mzVisitPainted(c, visit);
      entered = false;
    } else if (c is! RenderMzTableRow) {
      mzVisitPainted(c, visit);
    } else if (c.role == role && c.attached && c.hasSize && test(c)) {
      found = c;
    }
  }

  if (root != null) mzVisitPainted(root, visit);
  return found;
}

typedef _PreMount = (
  MzColumnSolution,
  (double, double, double, double),
  List<Object>,
  List<MzWindowSlot>,
  List<MzTableRowCell>,
);

typedef _PreMemo = (
  MzColumnSolution,
  List<Object>,
  MzCellStyle?,
  List<MzWindowSlot>,
  List<MzTableRowCell>?,
);

class _MzGuideTap extends TapGestureRecognizer {
  _MzGuideTap(this._row) : super(debugOwner: _row) {
    onTap = () {
      final l = _hit?.$2;
      _hit = null;
      if (l != null && _row.attached) {
        _row._scope.treeGuides?.onGuideTap?.call(_row.index, l);
      }
    };
    onTapCancel = clear;
  }

  final RenderMzTableRow _row;
  (int, int)? _hit;

  void arm(PointerDownEvent e, int level) {
    if (state == .ready &&
        (e.buttons == 0 || e.buttons == kPrimaryButton) &&
        (_hit == null || _hit!.$1 == e.pointer)) {
      _hit = (e.pointer, level);
      addPointer(e);
    }
  }

  void clear([int? p]) {
    if (p == null || _hit?.$1 == p) _hit = null;
  }

  @override
  void rejectGesture(int p) {
    super.rejectGesture(p);
    clear(p);
  }

  @override
  void handleNonAllowedPointer(PointerDownEvent e) {
    super.handleNonAllowedPointer(e);
    clear(e.pointer);
  }
}
