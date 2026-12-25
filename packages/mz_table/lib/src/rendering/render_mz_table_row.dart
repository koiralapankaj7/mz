import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show
        MzDragSourceMode,
        MzTreeGuidePaintOrder,
        MzTreeGuides,
        MzTreeItemInfo,
        RenderMzSemanticsAnnotation;
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/cells/mz_cell_marks.dart';
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/cells/mz_cell_tooltips.dart';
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
import 'package:mz_table/src/rows/mz_row_decoration.dart';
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
  /// semantics row that says it is loading ([RenderMzTableRow.label]).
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
/// ([RenderMzTableRow.headerWords]): the label of a widget cell the table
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
        // Lays its text out again when the system's fonts change, as
        // RenderParagraph does (the table clears its text cache then).
        RelayoutWhenSystemFontsChangeMixin,
        // Builds its widget cells in its layout, as LayoutBuilder's
        // render object does (its element schedules the callback).
        RenderObjectWithLayoutCallbackMixin
    implements RenderAbstractViewport {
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
    if (_w.role != .data) return false;
    final pinning = _scope.plan.pinning;
    if (pinning == null || pinning.trailingRowCount <= 0) return false;
    final count = _scope.table?.delegate.rowCount ?? 0;
    if (count <= 0) return false;
    final lead = math.min(pinning.leadingRowCount, count);
    final trail = math.min(pinning.trailingRowCount, count - lead);
    return trail > 0 && _w.index == count - trail;
  }

  // ---- Properties -----------------------------------------------------------

  RawMzTableRow _w;
  MzTableScope _scope;
  TextDirection _textDirection;

  /// The table's columns.
  MzColumnPlan get plan => _scope.plan;

  /// The sideways offsets of the regions.
  MzTableHorizontalOffsets get horizontal => _scope.horizontal;

  /// The table's text cache.
  MzTextCache get textCache => _scope.textCache;

  /// The base text style of the painted cells.
  TextStyle get textStyle => _scope.textStyle;

  /// The text scale of the painted cells.
  TextScaler get textScaler => _scope.textScaler;

  /// The table's resolved theme.
  MzTableThemeData get theme => _scope.theme;

  /// The app's row, column and cell styles.
  MzTableStyle? get style => _scope.style;

  /// The cell under the mouse, the table's hover state.
  ValueListenable<MzTableVicinity?>? get hover => _scope.hover;

  /// The table's cell tooltips.
  MzCellTooltips? get tooltips => _scope.tooltips;

  /// The cells' marks from data (`MzSliverTable.cellMarks`).
  MzCellMarks? get marks => _scope.marks;

  /// The table's flash animation.
  Animation<double>? get flash => _scope.flash;

  /// Shared paint-only saving indicator animation.
  Animation<double>? get saving => _scope.saving;

  /// Whether reduced motion suppresses animated saving indicators.
  bool get savingReducedMotion => _scope.savingReducedMotion;

  /// Resolved paint-only tree connector guides for this table, or `null`.
  MzTreeGuides? get treeGuides => _scope.treeGuides;

  /// Shared screen-only hover state for tree guide rails.
  MzTreeGuideHoverState? get treeGuideHover => _scope.treeGuideHover;

  /// Shared glow animation controller value for highlighted branches.
  Animation<double>? get treeGuideGlow => _scope.treeGuideGlow;

  /// Precomputed `[startIndex, endIndex]` branch span for the active guide
  /// target, or null when inactive.
  (int, int)? get activeGuideSpan => _scope.activeGuideSpan;

  /// Notifies the owning table when this row evaluates `alwaysGlowWhen` to
  /// `true` while the shared glow animation is paused.
  void notifyConditionalGuideGlow() => _scope.onConditionalGuideGlow?.call();

  /// Cached resting tree-guide shader for testing scroll cache invariance.
  @visibleForTesting
  Shader? get debugCachedRestingGuideShader =>
      _painter.debugCachedRestingShader;

  /// Cached resting tree-guide shader rect for testing gradient continuity.
  @visibleForTesting
  Rect? get debugCachedRestingGuideRect => _painter.debugCachedRestingRect;

  /// Computes the vertical bounds of branch [span] relative to this row's
  /// [rect], respecting `MzSliverTable.itemExtentBuilder` when rows have
  /// variable heights.
  Rect guideSpanBounds((int, int) span, Rect rect) {
    final extentBuilder = _scope.table?.itemExtentBuilder;
    final h = rect.height;
    if (extentBuilder == null) {
      final top = rect.top - (index - span.$1) * h;
      final bottom = rect.bottom + (span.$2 - index) * h;
      return Rect.fromLTRB(rect.left, top, rect.right, bottom);
    }
    var above = 0.0;
    for (var i = span.$1; i < index; i++) {
      above += extentBuilder(i) ?? h;
    }
    var below = 0.0;
    for (var i = index + 1; i <= span.$2; i++) {
      below += extentBuilder(i) ?? h;
    }
    return Rect.fromLTRB(
      rect.left,
      rect.top - above,
      rect.right,
      rect.bottom + below,
    );
  }

  /// Whether this row participated in the glowing branch on its last paint.
  bool inGlowingBranch = false;

  /// Scroll offset of this row and its enclosing sliver's viewport extent,
  /// used to align continuous resting tree-guide gradients across rows.
  ({double scrollOffset, double viewportExtent})? get guideVerticalContext {
    for (
      RenderObject? n = this, up = parent;
      up != null;
      n = up, up = up.parent
    ) {
      if (up is RenderSliver) {
        final p = up.constraints.viewportMainAxisExtent;
        if (up.childScrollOffset(n!) case final off?) {
          return (
            scrollOffset: off,
            viewportExtent: p.isFinite && p > 0 ? p : 600.0,
          );
        }
        return null;
      }
    }
    return null;
  }

  /// Total data row count for bounded branch scans.
  int get treeItemCount => _scope.table?.delegate.rowCount ?? (index + 1);

  /// Indent step resolved from active tree guides, tree config, or theme.
  double get resolvedTreeIndent {
    if (_scope.table?.tree case final tree?) {
      return mzResolvedTreeIndent(tree, theme);
    }
    final g = treeGuides?.indent;
    if (g != null && g.isFinite && g > 0) return g;
    final th = theme.toggleTheme.indent;
    if (th != null && th.isFinite && th > 0) return th;
    return kMzTreeIndent;
  }

  /// Resolves [MzTreeItemInfo] for data row [rowIndex].
  MzTreeItemInfo? treeInfoAt(int rowIndex) {
    final delegate = _scope.table?.delegate;
    if (delegate != null) {
      if (rowIndex < 0 || rowIndex >= delegate.rowCount) return null;
      return delegate.treeAt(rowIndex)?.toTreeItemInfo();
    }
    if (rowIndex != index) return null;
    final d = disclosure;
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

  /// Optional group key for group rows or rows inside a group.
  Object? get groupKey => _w.groupKey;

  /// Zero-based tree or group nesting depth for this row.
  int get rowDepth => _w.rowDepth;

  /// The row's fixed height, or null for the theme's.
  double? get extent => _w.extent;

  /// Whether a header, band, footer or app row grows to its tallest cell.
  bool get autoHeight => _w.autoHeight;

  /// The painted text of a header or footer cell; null for data rows.
  MzTableRowCellText? get cellText => _w.cellText;

  /// A group row's label, or a placeholder row's semantics label.
  String? get label => _w.label;

  /// The row's place among the data rows (`MzTableDelegate.itemIndexOf`).
  int? get itemIndex => _w.itemIndex;

  /// The row's expand / collapse marker; null for none.
  MzRowDisclosure? get disclosure => _w.disclosure;

  /// Opens or closes the row (a tap on its [disclosure]).
  VoidCallback? get onToggle => _w.onToggle;

  /// A header row's words for each of its cells.
  MzHeaderCellWords? Function(MzColumn column)? get headerWords =>
      _w.headerWords;

  /// A header or footer row's own decoration, over the theme's.
  MzRowDecoration? get decoration => _w.decoration;

  /// The row's own semantics actions (its swipe actions).
  Map<CustomSemanticsAction, VoidCallback>? get semanticsActions =>
      _w.semanticsActions;

  /// The table's merged cells (`MzSliverTable.mergedCells`).
  MzCellGeometry? get geometry => _w.geometry;

  /// The id of the checkbox column (`MzCheckboxColumn`).
  Object? get checkboxColumn => _w.checkboxColumn;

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
    final heightBefore = _ownHeight;
    final changes = _RowChanges();
    if (!identical(scope, _scope)) _updateScope(scope, changes);
    final old = _w;
    _w = next;
    _syncSemanticsListener();
    if (textDirection != _textDirection) {
      _textDirection = textDirection;
      changes.textLayout = true;
    }
    _updateIdentity(old, changes);
    if (!identical(next.cellText, old.cellText)) {
      _updateCellText(old.cellText, changes);
    }
    if (editingColumn != _editingColumn) {
      _editingColumn = editingColumn;
      changes.textLayout = changes.semantics = true;
    }
    _updateLook(old, changes);
    if (!identical(moveActions, _moveActions)) {
      if (attached) _listen(_moveActions, markNeedsSemanticsUpdate, add: false);
      _moveActions = moveActions;
      if (attached) _listen(moveActions, markNeedsSemanticsUpdate, add: true);
      changes.semantics = true;
    }
    if (edits != _edits || edits?.canActivate != _edits?.canActivate) {
      _updateEdits(edits, changes);
    }
    if (cursorMarks != _cursorMarks) {
      _updateCursorMarks(cursorMarks, changes);
    } else if (changes.signature) {
      _updateSignature();
    }
    final firstTrail = isFirstTrailingPinnedRow;
    if (firstTrail != _wasFirstTrailingPinned) {
      _wasFirstTrailingPinned = firstTrail;
      changes.repaint = true;
    }

    if (changes.textLayout) {
      _markNeedsTextLayout();
    } else if (changes.layout) {
      markNeedsLayout();
    } else if (changes.repaint) {
      markNeedsPaint();
    }
    if (changes.checkHeight) _ownHeightChanged(heightBefore);
    if (changes.semantics) markNeedsSemanticsUpdate();
  }

  void _updateScope(MzTableScope scope, _RowChanges changes) {
    final old = _scope;
    final planChanged = !identical(scope.plan, old.plan);
    final (nh, oh) = (scope.horizontal, old.horizontal);
    final horizChanged =
        !identical(nh.body, oh.body) ||
        !identical(nh.leading, oh.leading) ||
        !identical(nh.trailing, oh.trailing);
    // What the row listens to, with what a tick of it does.
    final listened = [
      if (!identical(scope.hover, old.hover))
        (old.hover, scope.hover, _hoverChanged),
      if (!identical(scope.marks, old.marks))
        (old.marks, scope.marks, _marksChanged),
      if (!identical(scope.flash, old.flash))
        (old.flash, scope.flash, _flashTick),
      if (!identical(scope.saving, old.saving))
        (old.saving, scope.saving, _savingTick),
      if (!identical(scope.treeGuideHover, old.treeGuideHover))
        (old.treeGuideHover, scope.treeGuideHover, _guideRepaintTick),
      if (!identical(scope.treeGuideGlow, old.treeGuideGlow))
        (old.treeGuideGlow, scope.treeGuideGlow, _guideGlowTick),
      if (!identical(scope.treeGuides?.repaint, old.treeGuides?.repaint))
        (old.treeGuides?.repaint, scope.treeGuides?.repaint, _guideRepaintTick),
    ];
    if (attached) {
      if (planChanged) _bindPlan(add: false);
      if (horizChanged) _bindHorizontal(add: false);
      for (final (before, _, tick) in listened) {
        _listen(before, tick, add: false);
      }
    }
    _scope = scope;
    if (attached) {
      if (planChanged) _bindPlan(add: true);
      if (horizChanged) _bindHorizontal(add: true);
      for (final (_, after, tick) in listened) {
        _listen(after, tick, add: true);
      }
    }
    if (planChanged) changes.textLayout = changes.checkHeight = true;
    if (horizChanged || scope.columnCacheExtent != old.columnCacheExtent) {
      changes.layout = true;
    }
    if (!identical(scope.textCache, old.textCache) ||
        scope.textStyle != old.textStyle ||
        scope.textScaler != old.textScaler ||
        !identical(scope.marks, old.marks)) {
      changes.textLayout = true;
    }
    if (!identical(scope.theme, old.theme)) _updateTheme(old.theme, changes);
    if (!identical(scope.style, old.style)) _updateStyle(old.style, changes);
    if (!identical(scope.hover, old.hover)) _readHover();
    if (listened.isNotEmpty ||
        scope.savingReducedMotion != old.savingReducedMotion ||
        scope.treeGuides != old.treeGuides ||
        scope.activeGuideSpan != old.activeGuideSpan) {
      changes.repaint = true;
    }
    if (scope.tooltips != old.tooltips) {
      changes.textLayout = changes.semantics = true;
    }
  }

  void _updateTheme(MzTableThemeData old, _RowChanges changes) {
    final theme = _scope.theme;
    if (!theme.equalsLayoutForRows(old)) {
      changes.textLayout = changes.checkHeight = true;
      return;
    }
    if (theme.equalsPaintTextForRows(old)) {
      _cells.forEach(_text.restyle);
    } else {
      _rowText = _text.rowTextStyle(_rowStyle, _rowStates);
      _text.recolor(_cells, _rowText, _rowStates);
      if (_restyledCells case final cells?) {
        _childManager?.restyleCells(_askedCells = cells);
      }
    }
    changes.repaint = true;
  }

  void _updateStyle(MzTableStyle? old, _RowChanges changes) {
    if (_rowStyle != _laidOutRowStyle ||
        _cells.any(
          (c) => !MzRowText.laysOutSame(c.style, _text.cellStyleOf(c)),
        )) {
      changes.textLayout = true;
      return;
    }
    if (old?.painter != null || _scope.style?.painter != null) {
      changes.repaint = true;
    }
    for (final cell in _cells) {
      final style = _text.cellStyleOf(cell);
      final columnStyle = _text.columnStyleOf(cell);
      if (style != cell.style || columnStyle != cell.columnStyle) {
        cell
          ..style = style
          ..columnStyle = columnStyle;
        changes.repaint = true;
      }
    }
  }

  // Which row of the table this is.
  void _updateIdentity(RawMzTableRow old, _RowChanges changes) {
    if (_w.role != old.role) {
      changes
        ..signature = true
        ..textLayout = true
        ..checkHeight = true
        ..semantics = true;
    }
    if (_w.index != old.index) {
      _readHover();
      changes
        ..signature = true
        ..textLayout = true
        ..semantics = true;
    }
    if (_w.rowKey != old.rowKey) {
      changes
        ..signature = true
        ..repaint = true
        ..semantics = true;
    }
    if (_w.groupKey != old.groupKey || _w.rowDepth != old.rowDepth) {
      changes.semantics = true;
    }
    if ((_w.index != old.index || _w.rowKey != old.rowKey) &&
        owner?.semanticsOwner != null) {
      _markDescendantSemanticsSlotsDirty();
    }
  }

  void _updateCellText(MzTableRowCellText? old, _RowChanges changes) {
    final text = _w.cellText;
    if (text == null ||
        old == null ||
        text.runtimeType != old.runtimeType ||
        text.spans != old.spans ||
        (text.spans &&
            !listEquals(
              _ownStartsOf(text, _solution),
              _ownStartsOf(old, _solution),
            ))) {
      changes.textLayout = changes.semantics = true;
    } else if (SemanticsBinding.instance.semanticsEnabled &&
        _cells.any((c) => text.semanticsOf(c.column) != c.heard)) {
      changes.semantics = true;
    }
  }

  // The row's own size, words and paint.
  void _updateLook(RawMzTableRow old, _RowChanges changes) {
    if (_w.extent != old.extent || _w.autoHeight != old.autoHeight) {
      changes.layout = changes.checkHeight = true;
    }
    if (!setEquals(_w.keepMounted, old.keepMounted)) changes.layout = true;
    if (_w.label != old.label || _w.itemIndex != old.itemIndex) {
      changes.textLayout = changes.semantics = true;
    }
    if (_w.disclosure != old.disclosure || _w.geometry != old.geometry) {
      changes.textLayout = true;
    }
    if ((_w.onToggle == null) != (old.onToggle == null) ||
        !identical(_w.headerWords, old.headerWords) ||
        !identical(_w.semanticsActions, old.semanticsActions) ||
        _w.checkboxColumn != old.checkboxColumn) {
      changes.semantics = true;
    }
    if (_w.decoration != old.decoration ||
        _w.decorationInset != old.decorationInset ||
        _w.decorationRadius != old.decorationRadius ||
        _w.lines != old.lines) {
      changes.repaint = true;
    }
    if (_w.selected != old.selected) {
      final style = _rowStyle;
      if (_text.rowTextStyle(style, _states(style)) != _rowText) {
        changes.textLayout = true;
      } else {
        changes.repaint = true;
      }
      changes.semantics = true;
    }
  }

  void _updateEdits(MzRowEdits? edits, _RowChanges changes) {
    final old = _edits;
    _edits = edits;
    bool isPainted(Object id) =>
        _scope.plan.columnById(id)?.cellBuilder == null;
    final pending = _changedKeys(old?.pending, edits?.pending);
    if (old?.editing != edits?.editing ||
        old?.allEditors != edits?.allEditors ||
        !setEquals(old?.editors, edits?.editors) ||
        (edits?.allEditors ?? false) &&
            old?.canActivate != edits?.canActivate ||
        pending.any(isPainted)) {
      changes.textLayout = true;
    } else if (pending.isNotEmpty) {
      _cells.forEach(_text.restyle);
      changes.repaint = true;
    } else if (_changedKeys(old?.errors, edits?.errors).any(isPainted)) {
      changes.repaint = true;
    }
    if (!setEquals(old?.saving, edits?.saving) ||
        old?.savingStyle != edits?.savingStyle ||
        old?.savingPainter != edits?.savingPainter) {
      _syncSavingCells();
      changes.repaint = true;
    }
    changes.semantics = true;
  }

  void _updateCursorMarks(MzCursorRangeMarks? marks, _RowChanges changes) {
    final old = _cursorMarks;
    final listens = !identical(marks?.listenable, old?.listenable);
    if (attached && listens) {
      _listen(old?.listenable, _cursorMarksChanged, add: false);
    }
    _cursorMarks = marks;
    if (attached && listens) {
      _listen(marks?.listenable, _cursorMarksChanged, add: true);
    }
    final (signature, rowFocused) = (_signature, _rowFocused);
    _updateSignature();
    if (old == null ||
        marks == null ||
        !marks.paintsLike(old) ||
        _signature != signature ||
        _rowFocused != rowFocused) {
      changes.repaint = true;
    }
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
    // The spoken words, compared with the ones the row's node says.
    var spoken = false;
    for (final cell in _askedSpoken) {
      final words = spokenOf?.call(cell.column, _w.index);
      if (words == cell.spoken) continue;
      cell.spoken = words;
      spoken = true;
    }
    if (spoken) markNeedsSemanticsUpdate();
    // The app's painters (a row style's, a column's) paint data rows only;
    // what they read cannot be compared, so such a row paints again.
    final data = _w.role == .data;
    var repaint = data && _scope.style?.painter != null;
    var relayout = false;
    final hasTips = _scope.tooltips != null;
    for (final cell in _laidOut) {
      if (cell.minimized || cell.child != null) continue;
      final col = cell.column;
      repaint |= data && col.paint != null && col.id != _w.checkboxColumn;
      final (style, colStyle, enabled) = (
        _text.cellStyleOf(cell),
        _text.columnStyleOf(cell),
        cellEnabled(cell),
      );
      final note = hasTips ? col.noteOf?.call(_w.index) : null;
      final text = _text.textOf(col);
      final now = text == '' ? null : text;
      final was = cell.content == '' ? null : cell.content;
      if (cell.dirtyText ||
          !MzRowText.laysOutSame(cell.style, style) ||
          was != now ||
          (hasTips &&
              ((note == '' ? null : note) != cell.note ||
                  col.tooltip?.call(_w.index) != cell.tip))) {
        cell
          ..read = text
          ..dirtyText = true
          ..style = style
          ..columnStyle = colStyle
          ..enabled = enabled;
        relayout = true;
        continue;
      }
      if (style == cell.style &&
          colStyle == cell.columnStyle &&
          enabled == cell.enabled) {
        continue;
      }
      final enabledChanged = enabled != cell.enabled;
      cell
        ..style = style
        ..columnStyle = colStyle
        ..enabled = enabled;
      repaint = true;
      if (enabledChanged) markNeedsSemanticsUpdate();
    }
    relayout = relayout || _textMeasured.any(_measuresAnew);
    if (relayout) {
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
    final height = _ownHeight;
    _band = value;
    _markNeedsTextLayout();
    _ownHeightChanged(height);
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

  Object? _tableColOf(MzTableVicinity? at) =>
      _w.role == .data && at != null && at.row >= 0 ? at.column : null;

  void _readHover() {
    final at = _scope.hover?.value;
    _hovered = _hoverHere(at);
    _hoveredColumn = _hovered ? at!.column : null;
    _hoveredTableColumn = _tableColOf(at);
  }

  void _hoverChanged() {
    final at = _scope.hover?.value;
    final now = _hoverHere(at);
    final col = now ? at!.column : null;
    final tableCol = _tableColOf(at);
    final colChanged = tableCol != _hoveredTableColumn;
    _hoveredTableColumn = tableCol;
    if (now == _hovered) {
      final cellChanged = col != _hoveredColumn;
      _hoveredColumn = col;
      if ((cellChanged &&
              (_cells.any((c) => c.style?.followsHover ?? false) ||
                  (_edits != null &&
                      (_scope.theme.cellTheme.editableCellStyle?.followsHover ??
                          false)))) ||
          (colChanged &&
              _cells.any((c) => c.columnStyle?.decoration != null))) {
        markNeedsPaint();
      }
      return;
    }
    _hovered = now;
    _hoveredColumn = col;
    markNeedsPaint();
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
            enabled: isRowEnabled,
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
    final editSaving = _edits?.saving;
    final key = markKey;
    final marks = key == null ? null : _scope.marks;
    var anySaving = false;
    for (final cell in _cells) {
      final id = cell.column.id;
      final isSaving =
          (editSaving != null && editSaving.contains(id)) ||
          (marks != null &&
              marks.markedColumns.contains(id) &&
              marks.isSavingAt(key!, id));
      cell.saving = isSaving;
      if (isSaving) anySaving = true;
    }
    _saving = anySaving;
    if (anySaving) _scope.onSavingCellSeen?.call();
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
    if (_w.role == .group) {
      if (_holdsRowFocus == _rowFocused) return;
      _rowFocused = !_rowFocused;
      markNeedsSemanticsUpdate();
      return markNeedsPaint();
    }
    if (_w.role == .header) {
      final col = _cursorMarks?.headerColumn;
      if (col == _signature) return;
      _signature = col;
      markNeedsPaint();
      return markNeedsSemanticsUpdate();
    }
    if (_w.role != .data) return;
    final sig = _cursorMarks?.signatureOf(_w.index, _w.rowKey, _solution);
    final rf = _holdsRowFocus;
    if (rf != _rowFocused) {
      _rowFocused = rf;
      _signature = sig;
      if (_scope.theme.rowTextStyle != null || _scope.style?.row != null) {
        _markNeedsTextLayout();
      } else {
        markNeedsPaint();
      }
      return markNeedsSemanticsUpdate();
    }
    if (sig == _signature) return;
    _signature = sig;
    markNeedsPaint();
    if (_restyledCells case final cells?) {
      _childManager?.restyleCells(_askedCells = cells);
    }
    markNeedsSemanticsUpdate();
  }

  static void _listen(Listenable? l, VoidCallback fn, {required bool add}) =>
      add ? l?.addListener(fn) : l?.removeListener(fn);

  /// How the dragged column's cells look while a column reorder drag is active.
  MzDragSourceMode get dragSourceMode =>
      _scope.table?.columnReordering?.sourceMode ?? MzDragSourceMode.ghost;

  MzColumnPreview? _lastPreview;

  void _previewChanged() {
    final next = _scope.plan.preview?.value;
    final prev = _lastPreview;
    _lastPreview = next;
    if (!MzColumnPreview.sameLayout(next, prev)) {
      markNeedsLayout();
    } else if (next?.draggedId != prev?.draggedId) {
      markNeedsPaint();
    }
  }

  void _bindPlan({required bool add}) {
    if (add) _lastPreview = _scope.plan.preview?.value;
    _listen(_scope.plan.preview, _previewChanged, add: add);
    _listen(_scope.plan.slide, _slideChanged, add: add);
  }

  void _bindHorizontal({required bool add}) {
    final h = _scope.horizontal;
    _listen(h.body, _offsetChanged, add: add);
    _listen(h.leading, _offsetChanged, add: add);
    _listen(h.trailing, _offsetChanged, add: add);
  }

  void _bind({required bool add}) {
    _bindPlan(add: add);
    _bindHorizontal(add: add);
    _listen(_cursorMarks?.listenable, _cursorMarksChanged, add: add);
    _listen(_scope.hover, _hoverChanged, add: add);
    _listen(_scope.marks, _marksChanged, add: add);
    _listen(_scope.flash, _flashTick, add: add);
    _listen(_scope.saving, _savingTick, add: add);
    _listen(_scope.treeGuideHover, _guideRepaintTick, add: add);
    _listen(_scope.treeGuideGlow, _guideGlowTick, add: add);
    _listen(_scope.treeGuides?.repaint, _guideRepaintTick, add: add);
    _listen(_moveActions, markNeedsSemanticsUpdate, add: add);
  }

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
    _bind(add: false);
    _syncSemanticsListener(active: false);
    _presses?.clear();
    _guideTapLevel = null;
    _guideTapPointer = null;
    _mouseOver = false;
    _semantics.clear();
    super.detach();
  }

  void _releasePaintState() {
    if (_clipLayers case final layers?) {
      for (final h in layers) {
        h.layer = null;
      }
      _clipLayers = null;
    }
    _painter.clearStripClips();
    _pinBuckets = null;
  }

  @override
  void dispose() {
    _releaseTexts();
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
  final _textMeasured = <MzRowCell>[];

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
  // ([MzRowCellPainter]).
  late final MzRowCellPainter _painter = MzRowCellPainter(this);

  // Lays the row out again, its cells' text included.
  void _markNeedsTextLayout() {
    _laidOut = const [];
    markNeedsLayout();
    _repaintSpanNode();
  }

  @override
  void systemFontsDidChange() {
    _laidOut = const [];
    super.systemFontsDidChange();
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

  bool get _verticallyVisible {
    for (RenderObject? n = this; n != null; n = n.parent) {
      final up = n.parent;
      if (up is RenderFlex) return true;
      if (up is RenderSliver) {
        final c = up.constraints;
        final p = c.remainingPaintExtent;
        if (!p.isFinite || p <= 0) return true;
        if (up.childScrollOffset(n) case final off?) {
          final top = off - c.scrollOffset;
          return top + (hasSize ? size.height : _w.extent!) > 0 && top < p;
        }
        return true;
      }
    }
    return true;
  }

  double get _effectiveColumnCache {
    final c = _scope.columnCacheExtent;
    return _w.role != .data ||
            _w.extent == null ||
            !_scope.plan.hasWidgetColumns ||
            c <= 0 ||
            !c.isFinite ||
            _verticallyVisible
        ? c
        : 0;
  }

  /// Pre-computes widget cells during initial element mount when a solved
  /// column plan is already available; null falls back to layout.
  @internal
  List<MzTableRowCell>? preMountCells() {
    final sol = _scope.plan.lastSolution;
    final tStyle = _scope.theme.cellStyle;
    if (sol == null ||
        _w.role != .data ||
        _w.extent == null ||
        _w.geometry != null ||
        _w.disclosure != null ||
        _editingColumn != null ||
        (_edits?.editing ?? false) ||
        _scope.style != null ||
        _scope.theme.rowTextStyle != null ||
        tStyle?.textStyle != null ||
        !_scope.plan.hasWidgetColumns) {
      return null;
    }
    List<MzTableRowCell>? out;
    for (final s in _scope.plan.windowSlotsOf(sol, _windowOf(sol))) {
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
    return out;
  }

  // The ids the window shows at the current offsets, in display order
  // ([MzColumnSolution.windowAt]).
  List<Object> _windowOf(MzColumnSolution solution) => solution.windowAt(
    scroll: bodyPixels,
    leadingScrollAreaScroll: leadingPixels,
    trailingScrollAreaScroll: trailingPixels,
    cacheExtent: _effectiveColumnCache,
  );

  void _releaseTexts() {
    for (final cell in _cells) {
      cell.release();
    }
  }

  // The row's states, for resolving its styles.
  MzTableStates _states(MzRowStyle? rowStyle) {
    final disabled =
        !_delegateRowEnabled || (rowStyle != null && !rowStyle.enabled);
    final selected = (_w.selected ?? false) && !disabled;
    final highlighted = rowStyle?.highlighted ?? false;
    final editing = _edits?.editing ?? false;
    final pressed = _presses?.isNotEmpty ?? false;
    if (!(selected ||
        _hovered ||
        pressed ||
        _rowFocused ||
        disabled ||
        highlighted ||
        editing)) {
      return MzTableStates.none;
    }
    return MzTableStates({
      if (selected) WidgetState.selected,
      if (_hovered) WidgetState.hovered,
      if (pressed) WidgetState.pressed,
      if (_rowFocused) WidgetState.focused,
      if (disabled) WidgetState.disabled,
      if (highlighted) MzTableState.highlighted,
      if (editing) MzTableState.editing,
    });
  }

  /// Whether this data row is enabled by both the table's delegate and style.
  bool get isRowEnabled => _delegateRowEnabled && (_rowStyle?.enabled ?? true);

  bool get _delegateRowEnabled {
    if (_w.role != .data || _w.index < 0) return true;
    final table = _scope.table;
    if (table == null || _w.index >= table.delegate.rowCount) return true;
    return table.delegate.isRowEnabled(_w.index);
  }

  /// The app's style of this data row (`MzTableStyle.row`), read now;
  /// null for other rows.
  MzRowStyle? get rowStyle => _rowStyle;

  MzRowStyle? get _rowStyle {
    if (_w.role != .data || _w.index < 0) return null;
    if (_scope.table case final table?
        when _w.index >= table.delegate.rowCount) {
      return null;
    }
    return _scope.style?.row?.call(_w.index);
  }

  /// The mouse cursor over the cell of [column] (null: over no cell), as
  /// the 1.x table's rows chose it as the mouse tracker asked: the cell style's
  /// for the cell's states with the pointer on it (an enabled row), else
  /// the row style's (`MzRowStyle.cursor`), else [MouseCursor.defer].
  MouseCursor cursorOver(MzColumn? column) {
    final rowStyle = _rowStyle;
    if (column != null && _delegateRowEnabled && (rowStyle?.enabled ?? true)) {
      final row = _states(rowStyle);
      final states = MzTableStates([
        ...row,
        ...row.tableStates,
        WidgetState.hovered,
        MzTableState.rowHovered,
      ]);
      final cell = _cellById(column.id);
      final own = cell?.style?.cursor?.resolve(states);
      if (own != null && own != MouseCursor.defer) return own;
      if (cell != null && isEditableCell(cell) && !showsEditor(column.id)) {
        final editCursor = _scope.theme.cellTheme.editableCellStyle?.cursor
            ?.resolve(states);
        if (editCursor != null && editCursor != MouseCursor.defer) {
          return editCursor;
        }
      }
    }
    return rowStyle?.cursor ?? MouseCursor.defer;
  }

  MzRowCell? _cellById(Object id) {
    for (final cell in _cells) {
      if (cell.column.id == id) return cell;
    }
    return null;
  }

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
    final leaves = markLeaves;
    final rects = _resolveMarkRects(leaves);
    return {
      for (final cell in _cells)
        if (cell.textStyle case final style?)
          cell.column.id: cell.style?.textStyle == null
              ? style
              : _text.widgetTextStyle(
                  cell,
                  _rowText,
                  marksOn(cell, _states(_rowStyle), leaves, rects).states,
                ),
    };
  }

  /// The paragraph each painted text of the window paints now, by column
  /// id: the layout's, or the one laid out again at paint in the style of
  /// the cell's own states; for tests.
  @visibleForTesting
  Map<Object, MzCachedParagraph> get debugPaintedParagraphs {
    final styles = debugTextStyles;
    return {
      for (final cell in _cells)
        if (styles[cell.column.id] case final style?)
          cell.column.id: ?_text.paintedText(cell, style)?.paragraph,
    };
  }

  /// Where each cell of the window shows in the row, at the current
  /// offsets, by column id (cells scrolled out of their region left out):
  /// for tests, as a test of `Text` reads `tester.getRect`.
  @visibleForTesting
  Map<Object, Rect> get debugCellRects => {
    for (final cell in _cells)
      if (cellPlaceOf(cell) case (final left, final width))
        cell.column.id: Rect.fromLTWH(left, 0, width, size.height),
  };

  /// Where each painted text sits in the row, by column id: for tests, as
  /// a test of `Text` reads `tester.getRect` of its paragraph.
  @visibleForTesting
  Map<Object, Rect> get debugTextRects => {
    for (final cell in _cells)
      if ((cellPlaceOf(cell), _text.laidOut(cell))
          case ((final left, _), final text?) when !cell.joinsUp)
        cell.column.id:
            (Offset(left, 0) + text.at(size.height)) &
            Size(text.paragraph.exactWidth, text.paragraph.height),
  };

  /// The cells the row laid out, in display order: the column each starts
  /// at, the group a band cell shows, its text, its row-local rect (over
  /// the rows above for a rising cell) and its text's, where the offsets
  /// show them: for tests, as a test reads `RenderParagraph.text`.
  @visibleForTesting
  List<MzTableRowDebugCell> get debugCells => [
    for (final c in _cells)
      if (cellPlaceOf(c) case (final l, final w))
        (
          column: c.column.id,
          group: c.group?.id,
          text: c.shown,
          rect: Rect.fromLTWH(l, -c.rise, w, size.height + c.rise),
          textRect: switch (_text.laidOut(c)) {
            final t? =>
              (Offset(l, -c.rise) + t.at(size.height + c.rise)) &
                  Size(t.paragraph.exactWidth, t.paragraph.height),
            null => null,
          },
        ),
  ];

  /// The ids of the columns the row lays out (its window), in display
  /// order.
  @visibleForTesting
  List<Object> get debugWindow => List.unmodifiable(_windowIds);

  /// The ids of the laid-out cells the row paints selected (in a range, a
  /// selected column or selected by themselves): for tests.
  @visibleForTesting
  Set<Object> get debugSelectedCells => switch (_debugMarkInputs) {
    (final m?, final l?, final r?) when isRowEnabled => {
      for (final c in _cells)
        if (leafIndexOf(l)[c.column.id] case final at?
            when m.isSelectedIn(_w.index, at, l, r, end: lastPlaceOf(c, at)))
          c.column.id,
    },
    _ => const {},
  };

  /// The selection outline's edges the row paints on each laid-out cell,
  /// by column id (cells with none left out), in display order: for
  /// tests.
  @visibleForTesting
  Map<Object, ({bool top, bool bottom, bool left, bool right})>
  get debugRangeEdges => switch (_debugMarkInputs) {
    (final m?, final l?, final r?) => {
      for (final c in _cells)
        if (leafIndexOf(l)[c.column.id] case final at?)
          if (m.rangeEdgesIn(_w.index, at, r, end: lastPlaceOf(c, at))
              case final e when e.top || e.bottom || e.left || e.right)
            c.column.id: e,
    },
    _ => const {},
  };

  (MzCursorRangeMarks?, List<MzColumn>?, List<(int, int, int, int)>?)
  get _debugMarkInputs {
    final leaves = _w.role == .data ? markLeaves : null;
    final rects = _resolveMarkRects(leaves);
    return rects == null ? (null, null, null) : (_cursorMarks, leaves, rects);
  }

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

  static MzRowCell? _findKept(
    List<MzRowCell> laidOut,
    Map<Object, MzRowCell>? keptMap,
    Object id,
    int hint,
  ) {
    if (keptMap != null) return keptMap[id];
    if (hint < laidOut.length && laidOut[hint].column.id == id) {
      return laidOut[hint];
    }
    for (final c in laidOut) {
      if (c.column.id == id) return c;
    }
    return null;
  }

  // The cells the window shows at [solution], in display order: a band
  // row's merged cell once, keyed by the leaf it starts at; a hollow one
  // (left for a cell rising from a row below) not at all. A cell laid
  // out before ([_laidOut]) at the same columns, width and [room] is
  // kept, with its laid-out text.
  List<MzRowCell> _cellsOfWindow(
    MzColumnSolution solution,
    double? room,
    List<Object> ids,
  ) {
    final band = _band;
    final laidOut = _laidOut;
    final keptMap = laidOut.length > 24
        ? {for (final cell in laidOut) cell.column.id: cell}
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
    var hasPrevStarts = false;
    List<int>? prevStarts;
    List<int>? getPrevStarts() {
      if (!hasPrevStarts) {
        hasPrevStarts = true;
        prevStarts = data!.startsOf(_w.index - 1, solution: solution);
      }
      return prevStarts;
    }

    var hasNextStarts = false;
    List<int>? nextStarts;
    List<int>? getNextStarts() {
      if (!hasNextStarts) {
        hasNextStarts = true;
        nextStarts = data!.startsOf(_w.index + 1, solution: solution);
      }
      return nextStarts;
    }

    List<int>? getOwnStarts() => starts;

    final window = <MzRowCell>[];
    MzRowCell take(
      MzColumn col,
      MzColumnPin reg,
      double w, {
      required bool min,
      List<Object> cIds = const [],
      MzColumnGroup? grp,
      double rise = 0,
    }) {
      final old = _findKept(laidOut, keptMap, col.id, window.length);
      final cell =
          old != null &&
              identical(old.column, col) &&
              old.region == reg &&
              identical(old.group, grp) &&
              old.minimized == min &&
              (identical(old.ids, cIds) || listEquals(old.ids, cIds)) &&
              old.width == w &&
              old.room == room
          ? old
          : MzRowCell(col, reg, w, room, ids: cIds, group: grp, minimized: min);
      return cell
        ..joinsUp =
            joins &&
            data.mergesUp(
              _w.index,
              col,
              aboveStarts: spanJoins ? getPrevStarts : null,
              rowStarts: spanJoins ? getOwnStarts : null,
              resolvedLeaves: joinLeaves,
              leafIndex: joinLeafIndex,
            )
        ..joinsDown =
            joins &&
            data.mergesUp(
              _w.index + 1,
              col,
              aboveStarts: spanJoins ? getOwnStarts : null,
              rowStarts: spanJoins ? getNextStarts : null,
              resolvedLeaves: joinLeaves,
              leafIndex: joinLeafIndex,
            )
        ..rise = rise;
    }

    final isBand = _w.role == .band;
    if (band == null && starts == null && run.isEmpty) {
      return [
        for (final s in _scope.plan.windowSlotsOf(solution, ids))
          take(s.column, s.region, s.width, min: !isBand && s.minimized),
      ];
    }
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
      var cellIds = const <Object>[];
      var width = solution.widthById[start] ?? 0;
      final count = band?.spans[start] ?? 1;
      final span = place == null
          ? null
          : _spanIds(starts!, leaves, starts[place]);
      if (run.length > 1 && start == run.first) {
        cellIds = run;
      } else if (span != null && span.length > 1) {
        cellIds = span;
      } else if (count > 1) {
        final dLeaves = _scope.plan.displayLeavesAt(solution.viewportWidth);
        final at = (leafAt ??= leafIndexOf(dLeaves))[start]!;
        cellIds = [for (var i = at; i < at + count; i++) dLeaves[i].id];
      }
      if (cellIds.isNotEmpty) {
        width = cellIds.fold(0, (s, l) => s + (solution.widthById[l] ?? 0));
      }
      final rows = band?.rowsAbove[start] ?? 0;
      final tops = _bandTops;
      final rise = rows > 0 && tops != null && tops.isNotEmpty
          ? tops.last - tops[math.max(0, tops.length - 1 - rows)]
          : 0.0;
      window.add(
        take(
          column,
          solution.regionOf(start),
          width,
          min: !isBand && _isMinimized(solution, start),
          cIds: cellIds,
          grp: isBand ? band?.groups[start] : null,
          rise: rise,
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

  List<Object> _labelRunOf(MzColumnSolution solution) {
    final shown = _shownIds(solution);
    final runs = <List<Object>>[];
    List<Object>? open;
    MzColumnPin? region;
    for (final id in shown) {
      if (_scope.plan.columnById(id)?.aggregate != null ||
          id == _w.checkboxColumn) {
        open = null;
        continue;
      }
      final at = solution.regionOf(id);
      if (open == null || at != region) runs.add(open = []);
      region = at;
      open.add(id);
    }
    if (runs.isEmpty) {
      if (shown.isEmpty) return const [];
      return [
        shown.firstWhere(
          (id) => id != _w.checkboxColumn,
          orElse: () => shown.first,
        ),
      ];
    }
    double wOf(List<Object> r) =>
        r.fold(0, (sum, id) => sum + (solution.widthById[id] ?? 0));
    for (final run in runs) {
      if (wOf(run) >= _kMinLabelWidth) return run;
    }
    return runs.reduce((a, b) => wOf(b) > wOf(a) ? b : a);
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

  // The width of [cell]: its column's, or the sum of a merged cell's.
  static double _widthOf(MzColumnSolution solution, MzRowCell cell) {
    if (cell.ids.isEmpty) return solution.widthById[cell.column.id] ?? 0;
    var width = 0.0;
    for (final id in cell.ids) {
      width += solution.widthById[id] ?? 0;
    }
    return width;
  }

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
    final ids = _windowOf(solution);
    final least = _w.extent ?? _baseHeight;
    final fixed = constraints.hasTightHeight
        ? constraints.maxHeight
        : _measures
        ? null
        : least;

    // The window's cells, in display order: the ones laid out before at
    // the same size kept.
    final window = _cellsOfWindow(solution, fixed, ids);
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
    _askForWidgets(window, measured, width);

    var height = _showTexts(window, fixed, fixed ?? least);
    _textMeasured.clear();
    if (fixed == null) height = _measureTexts(measured, height);
    _releaseAllBut(window, shown);
    if (firstChild != null) {
      for (final cell in measured) {
        cell.child = _childManager?.childOf(cell.column.id);
      }
      if (fixed == null) {
        height = _measureBoxes(measured, _measureBoxes(window, height));
      }
      _layoutBoxes(window, height);
      _layoutBoxes(measured, height);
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
        invokeLayoutCallback<BoxConstraints>((_) => slot.markNeedsLayout());
      }
    }
  }

  // The cells out of the [window] that drive the height of a row without a
  // fixed one (MzColumn.drivesHeight), or null without one: their text is
  // measured from its metrics, their widgets mounted; only the window
  // paints. A band row's cells are its groups': it measures the window's.
  List<MzRowCell>? _measuredCells(
    MzColumnSolution solution,
    List<MzRowCell> window,
  ) {
    if (_w.role == .band) return null;
    // A merged cell's covered columns size nothing; a span out of the
    // window measures at its width (MzMergedCells).
    final shown = {
      for (final cell in window) ...[cell.column.id, ...cell.ids],
    };
    final spans = _w.role == .data ? _w.geometry : null;
    final starts = spans != null
        ? _laidOutStarts
        : _ownStartsOf(cellText, solution);
    final leaves =
        spans?.leavesFor(solution) ??
        _scope.plan.displayLeavesAt(solution.viewportWidth);
    final placeOf = starts == null ? null : leafIndexOf(leaves);
    List<MzRowCell>? cells;
    for (final id in _shownIds(solution)) {
      final col = _scope.plan.columnById(id);
      if (col == null || shown.contains(id) || _isMinimized(solution, id)) {
        continue;
      }
      final place = placeOf?[id];
      if (place != null && starts![place] != place) continue;
      final ids = place == null
          ? const <Object>[]
          : _spanIds(starts!, leaves, place);
      final spansMore = ids.length > 1;
      var width = spansMore ? 0.0 : solution.widthById[id]!;
      if (spansMore) {
        for (final id in ids) {
          width += solution.widthById[id] ?? 0;
        }
      }
      final cell =
          MzRowCell(
              col,
              solution.regionOf(id),
              width,
              null,
              ids: spansMore ? ids : const [],
            )
            ..joinsUp =
                _w.role == .data &&
                (_w.geometry?.mergesUp(_w.index, col) ?? false);
      if (_drives(cell)) (cells ??= []).add(cell);
    }
    return cells;
  }

  // The [measured] cells and the ones that stay mounted out of the [window],
  // laid out where their columns are and not painted: a header cell its
  // column keeps built (MzColumn.maintainHeaderState), the edited cell (its
  // editor keeps its focus and text input) and the cells the row keeps
  // mounted (a filter row's boxes).
  List<MzRowCell>? _keptMountedCells(
    MzColumnSolution solution,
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
          _isMinimized(solution, id)) {
        continue;
      }
      if ((_scope.plan.columnById(id), solution.widthById[id]) case (
        final column?,
        final width?,
      )) {
        (cells ??= []).add(
          MzRowCell(column, solution.regionOf(id), width, null),
        );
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
        cell.clear();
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
    _rowText = _text.rowTextStyle(rowStyle, states);
    _rowStates = states;
  }

  // Whether [cell] keeps what the last layout read: it is the object that
  // layout kept, marked by this one.
  bool _isCarried(MzRowCell cell) => cell.carriedIn == _layouts;

  // Asks the child manager for the widget cells of [window] and [measured],
  // which it builds now if they changed. A data row of texts has none.
  void _askForWidgets(
    List<MzRowCell> window,
    List<MzRowCell> measured,
    double width,
  ) {
    final manager = _childManager;
    List<MzTableRowCell>? asked;
    if (manager != null &&
        (_w.role != .data ||
            _scope.plan.hasWidgetColumns ||
            _editingColumn != null ||
            (_edits?.editing ?? false) ||
            _w.disclosure != null ||
            _w.checkboxColumn != null ||
            _w.cellBuilder != null ||
            _hasMinimized)) {
      // What the marks put on the cells, for their text styles.
      final leaves = _signature == null
          ? null
          : _scope.plan.displayLeavesAt(width);
      final rects = _resolveMarkRects(leaves);
      for (final cell in window) {
        if (_hasWidget(cell, manager)) {
          (asked ??= []).add(_askedCell(cell, leaves, rects));
        }
      }
      for (final cell in measured) {
        if (_hasWidget(cell, manager)) {
          (asked ??= []).add(_askedCell(cell, leaves, rects));
        }
      }
    }
    _askedCells = asked ?? const [];
    // While a screen reader is on, the painted cells' spoken words
    // (`MzColumn.semanticsText`), read with the widget cells.
    _askedSpoken =
        _w.role == .data && SemanticsBinding.instance.semanticsEnabled
        ? [
            for (final cell in window)
              if (cell.column.semanticsText != null && !cell.minimized) cell,
          ]
        : const [];
    if (manager != null &&
        (_askedSpoken.isNotEmpty ||
            manager.needsCellUpdate(_askedCells) ||
            (_askedCells.isEmpty &&
                (firstChild != null || manager.hasAnyCells)))) {
      runLayoutCallback();
    }
  }

  // Whether [manager] builds [cell]; an app row's or a footer's cell with a
  // text paints it.
  bool _hasWidget(MzRowCell cell, MzTableRowChildManager manager) {
    if (_w.role == .custom || _w.role == .footer) {
      final hasText = _isCarried(cell)
          ? cell.content != null
          : (cell.read = _text.plainTextOf(cell.column)) != null;
      if (hasText) return false;
    }
    return manager.buildsCell(
      cell.column,
      group: cell.group,
      minimized: cell.minimized,
    );
  }

  // The widget cell to build for [cell], in the text style of its states
  // where that is not the table's.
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
      final hasRowStates =
          leaves == null &&
          !_hovered &&
          !(cell.columnStyle?.highlighted ?? false) &&
          cell.column.enabledOf == null;
      textStyle = _text.widgetTextStyle(
        cell,
        _rowText,
        hasRowStates
            ? _rowStates
            : marksOn(cell, _rowStates, leaves, rects).states,
      );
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

  // Gives the [window]'s cells their children and the others their texts.
  // Returns [least], or what the texts of a row without a [fixed] height need:
  // only such a row lays them out here, any other when it paints.
  double _showTexts(List<MzRowCell> window, double? fixed, double least) {
    var height = least;
    final hasChildren = firstChild != null;
    var next = firstChild;
    _maxRise = 0;
    for (final cell in window) {
      _maxRise = math.max(_maxRise, cell.rise);
      final id = cell.column.id;
      if (next != null &&
          (next.parentData! as MzCellParentData).columnId == id) {
        cell.child = next;
        next = childAfter(next);
      } else {
        cell.child = hasChildren ? _childManager?.childOf(id) : null;
      }
      _showText(cell);
      if (fixed == null && _drives(cell)) {
        height = math.max(height, _text.laidOut(cell)?.height ?? 0);
      }
    }
    return height;
  }

  // Gives [cell] its text, its icon and its toggle, if it is not carried.
  void _showText(MzRowCell cell) {
    final hasWidget = cell.child != null;
    if (hasWidget && cell.hasPainted) cell.clear();
    // A carried widget cell whose builder now gives none paints its text:
    // it is read now.
    if (_isCarried(cell) && (cell.content != null || hasWidget)) return;
    if (cell.minimized) return;
    final column = cell.column;
    Object? text;
    if (!hasWidget) {
      text = _w.role != .band
          ? _readText(cell)
          : cell.group == null
          ? null
          : _groupName(cell.group!);
      if (cell.hasPainted) {
        cell.clear();
      } else {
        cell.read = MzRowCell.unread;
      }
    }
    if (_scope.tooltips != null && _w.role == .data) {
      final note = column.noteOf?.call(_w.index);
      if (note != null && note.isNotEmpty) cell.note = note;
      cell.tip = column.tooltip?.call(_w.index);
    }
    if (hasWidget) return;
    if (markKey case final key?
        when _scope.marks!.markedColumns.contains(column.id)) {
      cell.bar = _scope.marks!.barAt(key, column.id);
      if (_scope.marks!.iconAt(key, column.id) case final icon?) {
        _text.layoutIcon(cell, icon, _ownTextStyle(cell), cell.width);
      }
    }
    if (disclosesIn(cell)) _text.layoutToggle(cell, _ownTextStyle(cell));
    if (text != null && text != '') {
      _text.show(cell, text, _rowText, _rowStates);
    }
  }

  // The text of [cell], read before in this layout or now.
  Object? _readText(MzRowCell cell) => identical(cell.read, MzRowCell.unread)
      ? _text.textOf(cell.column)
      : cell.read;

  TextStyle _ownTextStyle(MzRowCell cell) =>
      _rowText.merge(cell.style?.textStyle?.resolve(_rowStates));

  // Whether [cell], whose text was measured out of the window, has another text
  // or layout style now.
  bool _measuresAnew(MzRowCell cell) {
    final text = _text.textOf(cell.column);
    return (text == '' ? null : text) != cell.content ||
        !MzRowText.laysOutSame(cell.style, _text.cellStyleOf(cell));
  }

  // Returns [least], or what the texts of the [measured] cells need.
  double _measureTexts(List<MzRowCell> measured, double least) {
    var height = least;
    for (final cell in measured) {
      final id = cell.column.id;
      if ((_childManager?.hasCell(id) ?? false) || !_drives(cell)) continue;
      _textMeasured.add(cell);
      final text = _readText(cell);
      if (text == null || text == '') continue;
      final key = markKey;
      _text.show(cell, text, _rowText, _rowStates);
      final laidOut = _text.laidOut(
        cell,
        hasIcon:
            key != null &&
            _scope.marks!.markedColumns.contains(id) &&
            _scope.marks!.iconAt(key, id) != null,
      );
      if (laidOut != null) {
        height = math.max(height, laidOut.height);
        laidOut.paragraph.release();
      }
      cell.laidOut = null;
    }
    return height;
  }

  // Lets go of the cells [shown] before that are not in the [window].
  void _releaseAllBut(List<MzRowCell> window, List<MzRowCell> shown) {
    _flashing = _saving = false;
    for (final cell in window) {
      cell.shownIn = _layouts;
      if (cell.flashes) _flashing = true;
      if (cell.saving) _saving = true;
    }
    for (final cell in shown) {
      if (cell.shownIn != _layouts) cell.release();
    }
    if (_saving) _scope.onSavingCellSeen?.call();
  }

  // Returns [least], or what the children of [cells] need.
  double _measureBoxes(List<MzRowCell> cells, double least) {
    var height = least;
    for (final cell in cells) {
      final box = cell.child;
      if (box == null || !_drives(cell)) continue;
      final pad = showsEditor(cell.column.id)
          ? EdgeInsets.zero
          : cell.style?.padding?.resolve(_textDirection) ?? EdgeInsets.zero;
      final width = math.max<double>(0, cell.width - pad.horizontal);
      final double needed;
      if (_needsBoxLayout(box)) {
        box.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
        needed = box.size.height;
      } else {
        needed = box.getMinIntrinsicHeight(width);
      }
      height = math.max(height, needed + pad.vertical);
    }
    return height;
  }

  void _layoutBoxes(List<MzRowCell> cells, double height) {
    for (final cell in cells) {
      if (cell.child case final box?) {
        _layoutChild(cell, box, cell.width, height + cell.rise);
      }
    }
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
  static bool _needsBoxLayout(RenderObject node) {
    if (node is RenderAbstractLayoutBuilderMixin ||
        node is RenderAbstractViewport ||
        node is RenderTwoDimensionalViewport) {
      return true;
    }
    var found = false;
    node.visitChildren((child) {
      if (!found && _needsBoxLayout(child)) found = true;
    });
    return found;
  }

  // The widget cells the last layout asked for, each in the text style
  // of its own states now, when a cell's style resolves its text by
  // state (`MzCellStyle.textStyle`); null when none does.
  List<MzTableRowCell>? get _restyledCells {
    if (_askedCells.isEmpty) return null;
    final byId = {for (final c in _cells.followedBy(_measured)) c.column.id: c};
    bool byState(MzRowCell? c) =>
        c?.style?.textStyle != null &&
        c!.style!.textStyle is! WidgetStatePropertyAll<TextStyle?>;
    if (!_askedCells.any((a) => byState(byId[a.column.id]))) return null;
    final leaves = markLeaves;
    final rects = _resolveMarkRects(leaves);
    return [
      for (final a in _askedCells)
        switch (byId[a.column.id]) {
          final c? when byState(c) => (
            column: a.column,
            group: a.group,
            end: a.end,
            minimized: a.minimized,
            textStyle: _text.widgetTextStyle(
              c,
              _rowText,
              marksOn(c, _rowStates, leaves, rects).states,
            ),
            alignment: a.alignment,
          ),
          _ => a,
        },
    ];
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
  void performResize() {
    size = computeDryLayout(constraints);
  }

  // The height a row sized by its constraints takes ([sizedByParent]),
  // or null for a row that grows to its cells.
  double? get _ownHeight => _measures ? null : _w.extent ?? _baseHeight;

  // After a change of [sizedByParent] or of the height it gives (it was
  // [before]), the row is sized again, as
  // `RenderConstrainedOverflowBox.fit` does.
  void _ownHeightChanged(double? before) {
    if (_ownHeight != before) markNeedsLayoutForSizedByParentChange();
  }

  bool _hasWideBandCell(MzColumnSolution solution) {
    final w = size.width;
    for (final cell in _cells) {
      if (cell.group == null || cell.child == null) continue;
      final (clipLeft, clipRight) = _regionBounds(solution, cell.region, w);
      final regionWidth = clipRight - clipLeft;
      if (regionWidth > 0 && _widthOf(solution, cell) > regionWidth) {
        return true;
      }
    }
    return false;
  }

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
    final padding = showsEditor(cell.column.id)
        ? EdgeInsets.zero
        : switch (cell.style?.padding) {
            null => EdgeInsets.zero,
            final EdgeInsets e => e,
            final g => g.resolve(_textDirection),
          };
    var boxWidth = width;
    var shiftX = 0.0;
    if (_w.role == .band && cell.group != null && _solution != null) {
      final s = _solution!;
      final w = constraints.maxWidth;
      final (clipLeft, clipRight) = _regionBounds(s, cell.region, w);
      final regionW = clipRight - clipLeft;
      if (regionW > 0 && width > regionW) {
        if (_cellLeftOf(s, cell, w, width) case final left?) {
          boxWidth = regionW;
          shiftX = (clipLeft - left).clamp(0.0, width - boxWidth);
        }
      }
    }
    box.layout(
      BoxConstraints.tightFor(
        width: math.max(0, boxWidth - padding.horizontal),
        height: math.max(0, height - padding.vertical),
      ),
    );
    (box.parentData! as MzCellParentData).offset = Offset(
      shiftX + padding.left,
      padding.top,
    );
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
      (_scope.plan.hasMinimized && _scope.plan.isMinimized(id)) ||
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
    final id = cell.column.id;
    final inArea =
        cell.region == .leadingScrollArea || cell.region == .trailingScrollArea;
    final span = inArea
        ? areaSpanOf(solution, id, cell.region)
        : solution.shownSpanOf(
            id,
            scroll: bodyPixels,
            leadingScrollAreaScroll: leadingPixels,
            trailingScrollAreaScroll: trailingPixels,
          );
    if (span == null) return null;
    final start = span.$1;
    return (rtl ? rowWidth - start - width : start) +
        (inArea ? 0 : _slideOf(cell));
  }

  /// The physical left of [cell] in the row, and its width, where the
  /// current offsets show it.
  (double, double)? cellPlaceOf(MzRowCell cell) {
    final s = _solution;
    if (s == null) return null;
    final w = _widthOf(s, cell);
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

  // Reusable cell buckets for pinned-row painting (bodyPlain, bodyStuck,
  // leadArea, trailArea, pins); cleared when unpinned or disposed.
  List<List<MzRowCell>>? _pinBuckets;

  @override
  bool get isRepaintBoundary => false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final solution = _solution;
    if (solution == null || size.isEmpty) return _releasePaintState();
    _paintedBody = bodyPixels;
    _paintedLeading = leadingPixels;
    _paintedTrailing = trailingPixels;
    final rowStyle = _rowStyle;
    final states = _states(rowStyle);
    _painter.beginMarksPass(solution);
    final radius = _w.decorationRadius;
    void withRadius(VoidCallback fn) {
      if (radius != null) {
        context.canvas
          ..save()
          ..clipRRect(radius.toRRect(ownRect(offset)));
      }
      fn();
      if (radius != null) context.canvas.restore();
    }

    Canvas canvasOf() => context.canvas;
    withRadius(
      () => _painter.paintDecorations(canvasOf, offset, rowStyle, states),
    );
    void paintPass(List<MzRowCell>? cells, Rect? clip, int layer) {
      if (cells != null && cells.isNotEmpty) {
        _paintCells(context, offset, states, cells, clip: clip, layer: layer);
      } else {
        _clipLayers?[layer].layer = null;
      }
    }

    final bodyClip = clipOf(solution, .none);
    var (Rect? c0, Rect? c1, Rect? c1b, Rect? c2, Rect? c3) = (
      null,
      null,
      null,
      null,
      null,
    );
    final pinned = solution.hasAnyPinning;
    if (!pinned) {
      _pinBuckets = null;
      c0 =
          solution.bodyContentWidth <= size.width &&
              bodyPixels == 0 &&
              _maxRise == 0
          ? null
          : bodyClip;
      if (c0 == null) _clipLayers?[0].layer = null;
      paintPass(_cells.isEmpty ? null : _cells, c0, 0);
      for (var i = 1; i < 5; i++) {
        _clipLayers?[i].layer = null;
      }
    } else {
      final b = _pinBuckets ??= [for (var i = 0; i < 6; i++) <MzRowCell>[]];
      for (final list in b) {
        list.clear();
      }
      for (final cell in _cells) {
        b[switch (cell.region) {
              .none => 0,
              .leadingWhenScrolledPast => 1,
              .trailingWhenScrolledPast => 2,
              .leadingScrollArea => 3,
              .trailingScrollArea => 4,
              .leading || .trailing => 5,
            }]
            .add(cell);
      }
      final (stuckLead, stuckTrail) = solution.stuckWidths(bodyPixels);
      final bodyW = math.max<double>(
        0,
        size.width - solution.leadingPinnedWidth - solution.trailingPinnedWidth,
      );
      final leadCap = math.min(
        stuckLead,
        math.max<double>(0, bodyW - stuckTrail),
      );
      c0 = b[0].isEmpty
          ? null
          : _plainBodyClip(solution, stuckLead, stuckTrail);
      c1 = b[1].isEmpty ? null : _plainBodyClip(solution, 0, stuckTrail);
      c1b = b[2].isEmpty ? null : _plainBodyClip(solution, leadCap, 0);
      c2 = b[3].isEmpty ? null : clipOf(solution, .leadingScrollArea);
      c3 = b[4].isEmpty ? null : clipOf(solution, .trailingScrollArea);
      paintPass(b[0], c0, 0);
      paintPass(b[1], c1, 3);
      paintPass(b[2], c1b, 4);
      if (solution.leadingPinnedWidth > 0 || solution.trailingPinnedWidth > 0) {
        _painter.paintPinnedFill(canvasOf, offset, solution, states);
      }
      paintPass(b[3], c2, 1);
      paintPass(b[4], c3, 2);
      if (b[5].isNotEmpty) _paintCells(context, offset, states, b[5]);
      _scope.textCache.pinEdges.paint(
        canvasOf,
        offset & size,
        solution,
        shadow: _scope.theme.pinTheme.shadow ?? const MzPinShadow(),
        line: _scope.theme.border?.pinned,
        rtl: rtl,
        body: bodyPixels,
        leading: leadingPixels,
        trailing: trailingPixels,
      );
    }
    withRadius(() {
      _painter
        ..paintRowLines(canvasOf, offset)
        ..paintRunJoins(canvasOf, offset, solution, states);
    });
    if (_painter.hasMarksPass) {
      _paintCellMarks(canvasOf, offset, pinned, c0, c1, c1b, c2, c3);
    }
    _painter.endMarksPass();
    if (pinned) {
      for (final list in _pinBuckets!) {
        list.clear();
      }
    }
    _painter.paintStrips(context, offset, solution);
  }

  /// The visible clip rect of [region] at the current horizontal offset
  /// (accounting for stuck scrolled-past columns).
  Rect visibleClipOf(MzColumnSolution solution, MzColumnPin region) {
    var clip = clipOf(solution, region);
    if (region == .none || mzIsScrolledPast(region)) {
      final (lead, trail) = solution.stuckWidths(bodyPixels);
      final bodyW = math.max<double>(
        0,
        size.width - solution.leadingPinnedWidth - solution.trailingPinnedWidth,
      );
      final plain = switch (region) {
        .leadingWhenScrolledPast => _plainBodyClip(solution, 0, trail),
        .trailingWhenScrolledPast => _plainBodyClip(
          solution,
          math.min(lead, math.max<double>(0, bodyW - trail)),
          0,
        ),
        _ => _plainBodyClip(solution, lead, trail),
      };
      clip = .fromLTRB(plain.left, clip.top, plain.right, clip.bottom);
    }
    return clip;
  }

  // The clip of plain body cells: the body region with stuck scrolled-past
  // strips cut out so body cells do not paint through scrolled-past pins.
  Rect _plainBodyClip(
    MzColumnSolution solution,
    double stuckLead,
    double stuckTrail,
  ) {
    if (stuckLead <= 0 && stuckTrail <= 0) {
      return clipOf(solution, MzColumnPin.none);
    }
    final w = size.width;
    final start = solution.leadingPinnedWidth + stuckLead;
    final end = math.max(start, w - solution.trailingPinnedWidth - stuckTrail);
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
  LayerHandle<ClipRectLayer> _clipLayer(int index) => (_clipLayers ??= [
    for (var i = 0; i < 5; i++) LayerHandle<ClipRectLayer>(),
  ])[index];

  /// Returns whether scrolled-past column [id] is stuck at the edge of the pins
  /// (the body scrolled past its own place), not at its own place.
  bool isStuck(Object id) {
    final solution = _solution;
    if (solution == null) return false;
    final shown = solution.shownSpanOf(id, scroll: bodyPixels);
    final own = solution.spanOf(id, scroll: bodyPixels);
    return shown != null && own != null && shown.$1 != own.$1;
  }

  void _paintCells(
    PaintingContext context,
    Offset offset,
    Set<WidgetState> states,
    List<MzRowCell> cells, {
    Rect? clip,
    int layer = 0,
  }) {
    if (cells.isEmpty || (clip != null && clip.isEmpty)) {
      if (clip != null && _clipLayers != null) _clipLayers![layer].layer = null;
      return;
    }
    final shownIn = clip?.shift(offset);
    Canvas? clipped;
    Canvas canvas() {
      if (shownIn == null) return context.canvas;
      return clipped ??= context.canvas
        ..save()
        ..clipRect(shownIn, doAntiAlias: false);
    }

    final hasWidgets = firstChild != null;
    final paintRects = _paintRects;
    if (!hasWidgets) {
      paintRects.clear();
    } else if (paintRects.length < cells.length) {
      paintRects.addAll(
        List<Rect?>.filled(cells.length - paintRects.length, null),
      );
    } else {
      paintRects.length = cells.length;
    }
    var hasChildren = false;
    for (var i = 0; i < cells.length; i++) {
      final cell = cells[i];
      if (cellRect(offset, cell) case final rect?
          when shownIn == null || rect.overlaps(shownIn)) {
        if (hasWidgets) paintRects[i] = rect;
        _painter.paintCell(canvas, offset, rect, cell, states);
        hasChildren |= hasWidgets && cell.child != null && !cell.minimized;
      } else if (hasWidgets) {
        paintRects[i] = null;
      }
    }
    clipped?.restore();
    if (!hasChildren) {
      if (clip != null) _clipLayers?[layer].layer = null;
      return;
    }
    void paintChildren(PaintingContext context, Offset offset) {
      final draggedId = _w.role == .header
          ? null
          : _scope.plan.preview?.value?.draggedId;
      final dragMode =
          _scope.table?.columnReordering?.sourceMode ?? MzDragSourceMode.ghost;
      for (var i = 0; i < cells.length; i++) {
        final rect = paintRects[i];
        final cell = cells[i];
        if (rect == null || cell.minimized) continue;
        if (cell.child case final child?) {
          final isDragged = draggedId != null && cell.column.id == draggedId;
          if (isDragged && dragMode == MzDragSourceMode.hidden) continue;
          final childOffset =
              rect.topLeft + (child.parentData! as MzCellParentData).offset;
          if (isDragged && dragMode == MzDragSourceMode.ghost) {
            context.pushOpacity(
              Offset.zero,
              90,
              (c, o) => c.paintChild(child, o + childOffset),
            );
          } else {
            context.paintChild(child, childOffset);
          }
          if (treeGuides?.paintOrder == MzTreeGuidePaintOrder.aboveItems &&
              disclosesIn(cell)) {
            _painter.paintTreeGuides(context.canvas, offset, rect, cell);
            if (cell.toggle case final toggle?) {
              _painter.paintToggleGlyph(context.canvas, rect, toggle, cell);
            }
          }
          if (cell.note != null && !cell.joinsUp) {
            _painter.paintNoteMarker(() => context.canvas, rect);
          }
          if (cell.saving && !showsEditor(cell.column.id)) {
            _painter.paintSaving(context.canvas, rect);
          }
        }
      }
    }

    if (clip == null) {
      paintChildren(context, offset);
    } else {
      final handle = _clipLayer(layer);
      handle.layer = context.pushClipRect(
        needsCompositing,
        offset,
        clip,
        paintChildren,
        oldLayer: handle.layer,
      );
    }
  }

  // The marks ([MzRowCellPainter.paintMarks]) of each cell pass; a plain
  // body cell's leave out the rects of scrolled-past cells over it.
  void _paintCellMarks(
    MzCanvasOf canvasOf,
    Offset offset,
    bool pinned,
    Rect? c0,
    Rect? c1,
    Rect? c1b,
    Rect? c2,
    Rect? c3,
  ) {
    final marks = _cursorMarks!;
    final canvas = canvasOf();
    final cursor = _cursorColumn;
    void pass(List<MzRowCell> cells, Rect? clip, [List<MzRowCell>? cutOut]) {
      if (cells.isEmpty || (clip != null && clip.isEmpty)) return;
      canvas.save();
      if (clip != null) canvas.clipRect(clip.shift(offset), doAntiAlias: false);
      if (cutOut != null) {
        for (final other in cutOut) {
          if (cellRect(offset, other) case final rect?) {
            canvas.clipRect(rect, clipOp: .difference, doAntiAlias: false);
          }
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

    if (!pinned) return pass(_cells, c0);
    final b = _pinBuckets!;
    final cutOut = b[1].isEmpty && b[2].isEmpty
        ? null
        : b[2].isEmpty
        ? b[1]
        : b[1].isEmpty
        ? b[2]
        : [...b[1], ...b[2]];
    pass(b[0], c0, cutOut);
    pass(b[1], c1);
    pass(b[2], c1b);
    pass(b[3], c2);
    pass(b[4], c3);
    pass(b[5], null);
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
  double cellRiseAtX(double x) {
    if (_maxRise == 0) return 0;
    final id = columnAtX(x);
    return id == null ? 0 : _cellById(id)?.rise ?? 0;
  }

  /// The row-local rect of column [id]'s cell where the current offsets
  /// show it, clipped to its region (the part that shows: a tooltip's
  /// anchor, the menu key's point); null while the row lays out no cell of
  /// it (scrolled out of the window).
  ///
  /// With [clipped] false, the whole cell's rect, wherever it is (a
  /// reveal's target: a cell past the view's edge).
  Rect? cellRectOf(Object id, {bool clipped = true}) {
    final solution = _solution;
    if (solution == null) return null;
    for (final cell in _cells) {
      if (cell.column.id != id && !cell.ids.contains(id)) continue;
      final place = cellPlaceOf(cell);
      if (place == null) return null;
      final rect = Rect.fromLTWH(
        place.$1,
        -cell.rise,
        place.$2,
        size.height + cell.rise,
      );
      if (!clipped) return rect;
      var clip = regionRect(solution, cell.region);
      if (cell.rise > 0) {
        clip = .fromLTRB(clip.left, -cell.rise, clip.right, clip.bottom);
      }
      if (cell.region == .none || mzIsScrolledPast(cell.region)) {
        final vis = visibleClipOf(solution, cell.region);
        if (vis.right <= vis.left) return null;
        clip = .fromLTRB(vis.left, clip.top, vis.right, clip.bottom);
      }
      final visible = rect.intersect(clip);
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
  TapGestureRecognizer? _guideTap;
  int? _guideTapLevel;
  int? _guideTapPointer;

  void _toggled() => _w.onToggle?.call();

  void _guideTapped() {
    final level = _guideTapLevel;
    _guideTapLevel = null;
    _guideTapPointer = null;
    if (level != null && attached) {
      _scope.treeGuides?.onGuideTap?.call(index, level);
    }
  }

  void _guideTapCanceled() {
    _guideTapLevel = null;
    _guideTapPointer = null;
  }

  // The pointers down on this data row: it paints its [WidgetState.pressed]
  // look while one is (the 1.x table's pressed pointers), screen state of the
  // row's own, as `InkWell` keeps its highlight, so a press builds nothing. A
  // set, not a count: an up of a pointer the row dropped ([detach]) takes
  // nothing away.
  Set<int>? _presses;

  // Reusable scratch rect slots for [_paintCells] (avoids per-frame
  // allocation).
  final List<Rect?> _paintRects = <Rect?>[];

  // Where a pointer lands on the row ([MzRowHits]).
  late final MzRowHits _hits = MzRowHits(this);

  void _press(PointerEvent event) {
    final was = _presses?.isNotEmpty ?? false;
    switch (event) {
      case PointerDownEvent() when _w.role == .data:
        (_presses ??= <int>{}).add(event.pointer);
      case PointerUpEvent() || PointerCancelEvent():
        _presses?.remove(event.pointer);
    }
    if ((_presses?.isNotEmpty ?? false) != was) markNeedsPaint();
  }

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    _press(event);
    if (event is PointerDownEvent) {
      final hasGuideTap = _scope.treeGuides?.onGuideTap != null;
      final isTouch = event.kind == .touch;
      // When guide rails are tappable, give the disclosure chevron itself
      // priority so clicking expand/collapse never triggers onGuideTap.
      if (hasGuideTap &&
          _w.onToggle != null &&
          _hits.onDisclosure(
            event.localPosition,
            touch: isTouch,
            excludeRails: true,
          )) {
        (_toggleTap ??= TapGestureRecognizer(
          debugOwner: this,
        )..onTap = _toggled).addPointer(event);
        return;
      }
      if (hasGuideTap) {
        if (_hits.onGuideLevel(event.localPosition) case final level?) {
          if (_guideTapPointer == null || _guideTapPointer == event.pointer) {
            _guideTapPointer = event.pointer;
            _guideTapLevel = level;
            (_guideTap ??= TapGestureRecognizer(debugOwner: this)
                  ..onTap = _guideTapped
                  ..onTapCancel = _guideTapCanceled)
                .addPointer(event);
          }
          return;
        }
      }
      if (_w.onToggle != null &&
          _hits.onDisclosure(event.localPosition, touch: isTouch)) {
        (_toggleTap ??= TapGestureRecognizer(
          debugOwner: this,
        )..onTap = _toggled).addPointer(event);
      }
    }
  }

  /// Returns whether this row has no vertical column boundary at [id]'s
  /// trailing edge — e.g. a horizontally merged cell spans past [id], or the
  /// row is a non-cell custom row with no column grid.
  bool mergesEdgeOf(Object id) {
    if (_w.role == .custom && _cells.isEmpty) return true;
    for (final cell in _cells) {
      if (cell.ids.length > 1 && cell.ids.last != id && cell.ids.contains(id)) {
        return true;
      }
    }
    return false;
  }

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
    final col = cursor?.column;
    return cursor != null &&
        cursor.active &&
        cursor.isRow(_w.index, _w.rowKey) &&
        hasWidget(col) &&
        (cellRectOf(col!)?.contains(position) ?? false);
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
    for (final cell in _cells) {
      if (cell.child case final child?) visitor(child);
    }
  }

  // ---- Semantics ------------------------------------------------------------

  void _markDescendantSemanticsSlotsDirty() {
    void visit(RenderObject child) {
      if (child is RenderMzTableNode) return;
      if (child is RenderMzSemanticsAnnotation) {
        child.markNeedsSemanticsUpdate();
      }
      child.visitChildren(visit);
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
    final solution = _solution;
    final cell = child is RenderBox ? cellOf(child) : null;
    if (cell == null || solution == null) return null;
    if (cell.region == .leading || cell.region == .trailing) {
      return null;
    }
    if (cellPlaceOf(cell) == null) return Rect.zero;
    // In this row's coordinates, as RenderClipRect describes its clip (a
    // rising band cell's reaches the rows above).
    return clipOf(solution, cell.region);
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
    final (:local, :region, :column) = _reveal.targetOf(descendant, rect);
    _showInRegion(
      local,
      region,
      column: column,
      descendant: descendant,
      rect: rect,
      duration: duration,
      curve: curve,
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
    if (_reveal.cellTargetOf(id) case (
      :final local,
      :final rect,
      :final region,
    )) {
      _showInRegion(
        local,
        region,
        column: id,
        rect: rect,
        duration: duration,
        curve: curve,
      );
    }
  }

  // Scrolls [region] to show [local] (row-local), then passes the rect
  // where it then shows on to the ancestors; without a region scroll,
  // passes [descendant] and [rect] on as they are.
  void _showInRegion(
    Rect? local,
    MzColumnPin region, {
    required Duration duration,
    required Curve curve,
    Object? column,
    RenderObject? descendant,
    Rect? rect,
  }) {
    final scroll = _reveal.scrollOf(region);
    if (local != null && scroll != null && scroll.hasPixels) {
      final to = _reveal.offsetToShow(local, region, column: column);
      final from = mzPixelsOf(scroll);
      if (to != from) {
        final delta = to - from;
        duration == Duration.zero
            ? scroll.jumpTo(to)
            : scroll.animateTo(to, duration: duration, curve: curve);
        return super.showOnScreen(
          rect: local.shift(Offset(rtl ? delta : -delta, 0)),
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
  void visit(RenderObject child) {
    if (found != null) return;
    if (child is RenderMzTableNode) {
      if (entered) return;
      entered = true;
      child.visitChildren(visit);
      entered = false;
      return;
    }
    if (child is! RenderMzTableRow) return child.visitChildren(visit);
    if (child.role == role && test(child)) found = child;
  }

  root?.visitChildren(visit);
  return found;
}

// What an update of a row changes.
final class _RowChanges {
  bool textLayout = false;
  bool layout = false;
  bool repaint = false;
  bool semantics = false;

  /// Whether the row's own height can be another one.
  bool checkHeight = false;

  /// Whether the marks of the row are to be read again.
  bool signature = false;
}
