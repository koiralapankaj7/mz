import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzTreeGuides;
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/cells/mz_cell_marks.dart';
import 'package:mz_table/src/cells/mz_cell_tooltips.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/rows/mz_table_tree.dart'
    show MzTreeGuideHoverState;
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// The sideways offsets a table's rows paint at: one per region, as a
/// `RenderViewport` takes its `ViewportOffset` (`body` for the columns
/// between the pins, `leading` and `trailing` for the pinned scroll areas;
/// null when the table has no such area).
typedef MzTableHorizontalOffsets = ({
  ViewportOffset body,
  ViewportOffset? leading,
  ViewportOffset? trailing,
});

/// What a dependent of an [MzTableScope] reads of it
/// (`InheritedModel` aspects).
@internal
enum MzTableScopeAspect {
  /// The columns a widget cell builds from.
  cells,

  /// The column plan alone (`MzSliverTable.planOf`).
  plan,

  /// The body's sideways offset alone
  /// (`MzSliverTable.horizontalPositionOf`).
  horizontal,

  /// The text cache alone (`MzTextCache.maybeOf`).
  text,

  /// Where the cursor shows alone (`MzSliverTable.focusModeOf`).
  focusMode,
}

/// What the rows of one table read as their render objects are made and
/// updated: the values the table's State derives once per change of their
/// inputs (§1 of the design: the plan, the resolved theme), and the
/// table's own text cache and sideways offsets.
///
/// An inherited widget, as `Directionality` reaches
/// `RichText.updateRenderObject`: a row's render-object element depends
/// on it, so a new plan or theme updates those elements (and their render
/// objects lay out or paint again) with no row widget building.
/// [updateShouldNotify] tells by identity: the State hands the same
/// objects while their inputs are the same objects, and the text style, a
/// value, by `==`. The app's [style] is not compared: it is made in the
/// app's build, which builds the table, whose build updates every row on
/// screen with it (their setters compare what it gives). A widget
/// cell depends on the columns alone ([cellColumnOf]), an `InheritedModel`
/// aspect.
@internal
class MzTableScope extends InheritedModel<MzTableScopeAspect> {
  /// Creates an [MzTableScope] representing the scope of one table's rows.
  const MzTableScope({
    required this.plan,
    required this.columns,
    required this.theme,
    required this.textCache,
    required this.textStyle,
    required this.textScaler,
    required this.horizontal,
    required this.style,
    required this.columnCacheExtent,
    required super.child,
    this.hover,
    this.marks,
    this.flash,
    this.saving,
    this.savingReducedMotion = false,
    this.onSavingCellSeen,
    this.isSuppressingSavingTick,
    this.cursorMarks,
    this.tooltips,
    this.table,
    this.controller,
    this.tip,
    this.swipeOpen,
    this.rowSelection,
    this.textDirection,
    this.treeGuides,
    this.treeGuideHover,
    this.treeGuideGlow,
    this.activeGuideSpan,
    this.onConditionalGuideGlow,
    this.isSuppressingGuideGlowTick,
    super.key,
  });

  /// The table's columns, solved by the rows as they lay out.
  final MzColumnPlan plan;

  /// The nodes of the app's columns [plan] was made of
  /// (`MzSliverTable.columns`, each group and leaf): new ones (a column
  /// added, removed, moved or made anew) build the widget cells again; a
  /// new plan of the same nodes (fit widths measured again for new rows),
  /// or a new list of the same columns, does not.
  final List<MzColumnNode> columns;

  /// The table's resolved theme (heights grown for the text scale).
  final MzTableThemeData theme;

  /// The table's text cache, which every row lays its text out through.
  final MzTextCache textCache;

  /// The painted cells' base text style: the ambient `DefaultTextStyle`
  /// with the theme's row text style.
  final TextStyle textStyle;

  /// The text scale the rows lay out their text at.
  final TextScaler textScaler;

  /// The sideways offsets of the rows' regions.
  final MzTableHorizontalOffsets horizontal;

  /// The app's row, column and cell styles, read as rows paint.
  final MzTableStyle? style;

  /// How far past the body's edges rows keep their cells laid out
  /// (`MzTablePerformance.columnCacheExtent`).
  final double columnCacheExtent;

  /// The cell under the mouse (the table's hover state), which rows
  /// listen to and paint from.
  final ValueNotifier<MzTableVicinity?>? hover;

  /// The cells' marks from data, which rows listen to.
  final MzCellMarks? marks;

  /// The table's flash of marked cells, which rows repaint on.
  final Animation<double>? flash;

  /// Shared paint-only animation progress for saving cells, or `null` when
  /// saving indicators are disabled or unused.
  final Animation<double>? saving;

  /// Whether reduced motion suppresses animated saving indicators.
  final bool savingReducedMotion;

  /// Callback that runs when a visible row lays out a saving cell while the
  /// shared saving ticker is idle.
  final VoidCallback? onSavingCellSeen;

  /// Guard preventing redundant `markNeedsPaint` on synchronous `repeat()`.
  final bool Function()? isSuppressingSavingTick;

  /// What the data rows show of the keyboard cursor and the cell range
  /// (stage 3), or null.
  final MzCursorRangeMarks? cursorMarks;

  /// The table's cell tooltips: rows paint note markers and hint notes
  /// and tooltips with them.
  final MzCellTooltips? tooltips;

  /// The table's settings, which the rows' pointer input reads when the user
  /// acts (`MzRowGestureBuilder`), as `TextSelectionGestureDetectorBuilder`
  /// reads `EditableText`'s widget as the user acts; null outside a table.
  ///
  /// Not compared: no row builds for new settings through the scope.
  final MzSliverTable? table;

  /// The table's cursor, range and draft ([table]'s controller or the
  /// table's own), read as the user acts.
  final MzTableController? controller;

  /// The cell whose tooltip may show (the table's screen state, §2.16).
  final ValueNotifier<MzCellTip?>? tip;

  /// The key of the row whose swipe actions are open (screen state).
  final ValueNotifier<MzScreenPointer?>? swipeOpen;

  /// The row selection's input (its anchor, screen state, §2.10).
  final MzRowSelectionInput? rowSelection;

  /// The reading direction resolved once for the table; null in standalone
  /// test scopes (rows fall back to `Directionality.of`).
  final TextDirection? textDirection;

  /// Resolved paint-only tree connector guides for this table; null when off.
  final MzTreeGuides? treeGuides;

  /// Shared screen-only hover state for tree guide rails.
  final MzTreeGuideHoverState? treeGuideHover;

  /// Shared paint-only animation progress for highlighted branch glow.
  final Animation<double>? treeGuideGlow;

  /// Precomputed `[startIndex, endIndex]` branch span for
  /// [MzTreeGuides.activeIndex], letting non-branch rows skip branch tracing
  /// in O(1).
  final (int, int)? activeGuideSpan;

  /// Callback that runs when a visible row matches `alwaysGlowWhen` while the
  /// shared glow animation is paused.
  final VoidCallback? onConditionalGuideGlow;

  /// Whether `_guideGlow` is currently starting from within a row paint pass
  /// (suppresses synchronous `markNeedsPaint()` during paint).
  final bool Function()? isSuppressingGuideGlowTick;

  /// The scope of the table around [context], read as the user acts: the
  /// current one, with no dependency (an event handler builds nothing),
  /// as `Actions.invoke` finds its `Actions` without depending on it.
  static MzTableScope eventOf(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<MzTableScope>();
    assert(scope != null, 'No MzSliverTable above this context.');
    return scope!;
  }

  /// The scope of the table around [context], or null outside a table.
  static MzTableScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MzTableScope>();

  /// The scope of the table around [context].
  static MzTableScope of(BuildContext context) {
    final scope = maybeOf(context);
    assert(scope != null, 'No MzSliverTable above this context.');
    return scope!;
  }

  /// [child] under a copy of the scope around [context], for a row built
  /// outside the table (a dragged row's copy in the overlay), as
  /// `InheritedTheme.capture` carries themes there; [child] alone outside a
  /// table.
  ///
  /// Adds no dependency.
  static Widget capture(BuildContext context, Widget child) {
    final s = context.getInheritedWidgetOfExactType<MzTableScope>();
    if (s == null) return child;
    return MzTableScope(
      plan: s.plan,
      columns: s.columns,
      theme: s.theme,
      textCache: s.textCache,
      textStyle: s.textStyle,
      textScaler: s.textScaler,
      horizontal: s.horizontal,
      style: s.style,
      columnCacheExtent: s.columnCacheExtent,
      marks: s.marks,
      flash: s.flash,
      saving: s.saving,
      savingReducedMotion: s.savingReducedMotion,
      onSavingCellSeen: s.onSavingCellSeen,
      isSuppressingSavingTick: s.isSuppressingSavingTick,
      tooltips: s.tooltips,
      table: s.table,
      controller: s.controller,
      tip: s.tip,
      swipeOpen: s.swipeOpen,
      rowSelection: s.rowSelection,
      textDirection: s.textDirection,
      treeGuides: s.treeGuides,
      treeGuideHover: s.treeGuideHover,
      treeGuideGlow: s.treeGuideGlow,
      activeGuideSpan: s.activeGuideSpan,
      onConditionalGuideGlow: s.onConditionalGuideGlow,
      isSuppressingGuideGlowTick: s.isSuppressingGuideGlowTick,
      child: child,
    );
  }

  static MzTableScope? _of(BuildContext context, MzTableScopeAspect aspect) =>
      InheritedModel.inheritFrom<MzTableScope>(context, aspect: aspect);

  /// The column [id] of the table's columns, for a widget cell that
  /// builds from it: the cell depends on the columns only
  /// ([MzTableScopeAspect.cells]), as `MediaQuery.sizeOf` depends on the
  /// size alone, so nothing else of the table builds it again.
  static MzColumn? cellColumnOf(BuildContext context, Object id) =>
      _of(context, .cells)?.plan.columnById(id);

  /// The plan of the table around [context], for a descendant that builds
  /// from it (a special row, a header slot): it depends on the plan alone
  /// ([MzTableScopeAspect.plan]), so the table's hover, marks or style
  /// build it no more than they build a data row.
  static MzColumnPlan planOf(BuildContext context) {
    final plan = maybePlanOf(context);
    assert(plan != null, 'No MzSliverTable above this context.');
    return plan!;
  }

  /// [planOf], or null outside a table.
  static MzColumnPlan? maybePlanOf(BuildContext context) =>
      _of(context, .plan)?.plan;

  /// The body's sideways offset of the table around [context], or null
  /// outside a table: [context] depends on it alone
  /// ([MzTableScopeAspect.horizontal]).
  static ViewportOffset? horizontalOf(BuildContext context) =>
      _of(context, .horizontal)?.horizontal.body;

  /// Where the cursor of the table around [context] shows (none outside a
  /// table, or without cursor marks): [context] depends on it alone
  /// ([MzTableScopeAspect.focusMode]).
  static MzCellFocusMode focusModeOf(BuildContext context) =>
      _of(context, .focusMode)?.cursorMarks?.focusMode ?? .none;

  /// The text cache of the table around [context], or null outside a
  /// table: [context] depends on it alone ([MzTableScopeAspect.text]).
  static MzTextCache? textCacheOf(BuildContext context) =>
      _of(context, .text)?.textCache;

  @override
  bool updateShouldNotifyDependent(
    MzTableScope oldWidget,
    Set<MzTableScopeAspect> dependencies,
  ) =>
      (dependencies.contains(MzTableScopeAspect.plan) &&
          !identical(plan, oldWidget.plan)) ||
      (dependencies.contains(MzTableScopeAspect.horizontal) &&
          !identical(horizontal.body, oldWidget.horizontal.body)) ||
      (dependencies.contains(MzTableScopeAspect.text) &&
          !identical(textCache, oldWidget.textCache)) ||
      (dependencies.contains(MzTableScopeAspect.focusMode) &&
          cursorMarks?.focusMode != oldWidget.cursorMarks?.focusMode) ||
      (dependencies.contains(MzTableScopeAspect.cells) &&
          // The columns the plan was made of (new nodes build the widget
          // cells), not the plan: a plan made again for the same columns
          // (fit widths measured again for new rows) builds no cell. The
          // style is the rows': a cell takes its text style from its row's
          // layout (its DefaultTextStyle), so a new one builds no cell.
          !identical(columns, oldWidget.columns));

  @override
  bool updateShouldNotify(MzTableScope oldWidget) =>
      !identical(plan, oldWidget.plan) ||
      !identical(columns, oldWidget.columns) ||
      !identical(theme, oldWidget.theme) ||
      !identical(textCache, oldWidget.textCache) ||
      // A value: an equal style made again above the table (a
      // DefaultTextStyle.merge) changes nothing, as RichText compares it.
      textStyle != oldWidget.textStyle ||
      textScaler != oldWidget.textScaler ||
      textDirection != oldWidget.textDirection ||
      !identical(horizontal.body, oldWidget.horizontal.body) ||
      !identical(horizontal.leading, oldWidget.horizontal.leading) ||
      !identical(horizontal.trailing, oldWidget.horizontal.trailing) ||
      columnCacheExtent != oldWidget.columnCacheExtent ||
      !identical(hover, oldWidget.hover) ||
      !identical(tip, oldWidget.tip) ||
      !identical(swipeOpen, oldWidget.swipeOpen) ||
      !identical(rowSelection, oldWidget.rowSelection) ||
      !identical(controller, oldWidget.controller) ||
      !identical(marks, oldWidget.marks) ||
      !identical(flash, oldWidget.flash) ||
      !identical(saving, oldWidget.saving) ||
      savingReducedMotion != oldWidget.savingReducedMotion ||
      cursorMarks != oldWidget.cursorMarks ||
      tooltips != oldWidget.tooltips ||
      treeGuides != oldWidget.treeGuides ||
      activeGuideSpan != oldWidget.activeGuideSpan ||
      !identical(treeGuideHover, oldWidget.treeGuideHover) ||
      !identical(treeGuideGlow, oldWidget.treeGuideGlow);
}
