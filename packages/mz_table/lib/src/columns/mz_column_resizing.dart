import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_hiding.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_resizing_handles.dart';
import 'package:mz_table/src/columns/mz_column_width.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/header/mz_header_cell.dart' show MzBandLayout;
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/pinning/mz_pin_budget.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_table_horizontal_scroll.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';

// ============================================================================
// Column resizing: a handle at each column's trailing edge in the header,
// dragged to resize, double-tapped to fit; Alt+Left and Alt+Right.
// ============================================================================

/// How a resize is shared with the other columns
/// ([MzColumnResizing.behavior]).
enum MzResizeBehavior {
  /// Only the resized column changes width.
  normal,

  /// The next resizable column gives up (or takes) the same width, so the
  /// columns after it keep their positions.
  pushAndPull,

  /// Like [pushAndPull], carried along the whole chain of sibling columns
  /// (the same column group and pinned side): dragging an edge to the end
  /// grows the columns before it, the grabbed one first and, once it
  /// reaches its maximum, the one before it and so on, while the columns
  /// after it give up the same width, nearest first, each down to its
  /// minimum. Dragging to the start does the reverse. With no sibling
  /// after the edge only the columns before it change.
  cascade,

  /// Like [cascade] over every resizable column of the pinned side (or the
  /// body), groups aside, where a column whose actions hold
  /// [MzColumnAction.minimize] shrinks on past its minimum down to its
  /// strip (with `MzColumnHiding.onChanged` set, which the strips are
  /// reported to): a column at its maximum pulls the ones before it, and
  /// a strip keeps its edge, so it can be dragged open again. A pinned
  /// side grows into the body down to `MzPinBudget.minBody`, or to a
  /// strip of its own under `MzPinBudget.collapsibleBody`. A column left
  /// between its strip and its minimum settles at the nearer one as the
  /// drag ends; the minimize changes are reported as
  /// `MzColumnMinimizeChange`s beside the [MzColumnResizeEnd].
  chain,
}

/// Where a column's resize grab zone runs ([MzColumnResizing.vicinity]).
enum MzResizeVicinity {
  /// At the trailing edge of its header cell.
  header,

  /// Down its whole trailing edge, header and rows. A mouse grabs it in
  /// the rows (a press there is the zone's, not the row's); a finger only
  /// in the header, so a swipe on the rows still scrolls them.
  column,
}

/// Column resizing of a table (`MzSliverTable.columnResizing`): a grab
/// zone at the trailing edge of each resizable column, down the header
/// and the rows ([vicinity]), dragged to resize and double-tapped to fit
/// the column to its content; Alt+Left and Alt+Right narrow and widen the
/// focused cell's column by [keyboardStep]; a screen reader's increase
/// and decrease actions on a header cell do the same.
///
/// Follows `Slider`: the widths are the app's ([MzColumn.width]); the
/// table owns the drag, previews it while the user makes it and reports
/// it to [onResize], and the app keeps the new widths by passing columns
/// with them (`MzColumnResizeEnd.applyTo`). A resize the app does not
/// apply snaps back when it ends. Columns resize when their width is
/// [MzColumnWidth.resizable] or [MzColumnWidth.fit] and their actions
/// hold [MzColumnAction.resize] (or [canResize] says so).
@immutable
class MzColumnResizing with Diagnosticable {
  /// Column resizing, reported to [onResize].
  const MzColumnResizing({
    required this.onResize,
    this.behavior,
    this.vicinity,
    this.canResize,
    this.fitOnDoubleTap = true,
    this.keyboardStep = 16,
    this.theme = const MzColumnResizeThemeData(),
  }) : assert(
         keyboardStep > 0 && keyboardStep < double.infinity,
         'keyboardStep must be finite and > 0',
       );

  /// Called with each phase of a resize the user makes: a drag of a
  /// handle ([MzColumnResizeStart], an [MzColumnResizeUpdate] per step,
  /// [MzColumnResizeEnd]), and a key's, a screen reader's or a fit's
  /// resize (one [MzColumnResizeEnd], as `ReorderableListView` reports a
  /// keyboard move only by `onReorder`). A width the app sets is not
  /// reported. Read when the user resizes, as a `GestureDetector` reads
  /// its `onTap`.
  final ValueChanged<MzColumnResizeEvent> onResize;

  /// How a resize is shared with the other columns; the [theme]'s
  /// ([MzColumnResizeThemeData.behavior], normal by default) when null.
  final MzResizeBehavior? behavior;

  /// Where a column's grab zone runs: its header cell's edge, or its
  /// whole edge; the [theme]'s ([MzColumnResizeThemeData.vicinity], the
  /// whole edge by default) when null.
  final MzResizeVicinity? vicinity;

  /// The [behavior] a resize takes: the settings', else the [theme]'s.
  @internal
  MzResizeBehavior get resolvedBehavior => behavior ?? theme.behavior;

  /// The [vicinity] the grab zones take: the settings', else the
  /// [theme]'s.
  @internal
  MzResizeVicinity get resolvedVicinity => vicinity ?? theme.vicinity;

  /// Whether a column shows a handle; [MzColumn.actions] when null.
  final bool Function(MzColumn column)? canResize;

  /// Whether a double tap on a handle fits the column to its content: its
  /// title and the text of the rows on screen, plus the rows
  /// `MzTableDelegate.fitRows` names (the app's sample of the rows off
  /// screen; the table never measures every row).
  final bool fitOnDoubleTap;

  /// How many pixels Alt+Left and Alt+Right (and a screen reader's step)
  /// resize a column by.
  final double keyboardStep;

  /// The look of the handles.
  final MzColumnResizeThemeData theme;

  /// Whether [column] resizes: a resizable or fit width, and the resize
  /// action.
  bool resizes(MzColumn column) =>
      _resizableWidth(column) &&
      (canResize?.call(column) ?? column.can(.resize));

  // Only whether there is an [onResize] counts: the table reads it when
  // the user resizes, so a new closure each build costs nothing.
  Object get _fields =>
      (behavior, vicinity, canResize, fitOnDoubleTap, keyboardStep, theme);

  @override
  bool operator ==(Object other) =>
      other is MzColumnResizing && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    const def = MzColumnResizeThemeData();
    final a = properties.add;
    a(EnumProperty('behavior', behavior, defaultValue: null));
    a(EnumProperty('vicinity', vicinity, defaultValue: null));
    a(ObjectFlagProperty<Function>.has('canResize', canResize));
    a(FlagProperty('fitOnDoubleTap', value: fitOnDoubleTap, ifFalse: 'no fit'));
    a(DoubleProperty('keyboardStep', keyboardStep, defaultValue: 16.0));
    a(DiagnosticsProperty('theme', theme, defaultValue: def));
  }
}

/// What made a resize ([MzColumnResizeEnd.reason]).
enum MzColumnResizeReason {
  /// A drag of a resize handle.
  drag,

  /// Alt+Left or Alt+Right.
  keyboard,

  /// A screen reader's increase or decrease action.
  semantics,

  /// A fit to the content: a double tap on a handle.
  fit,

  /// A minimized column the pin budget made opened from its strip: the
  /// columns beside it give up the width it needs.
  restore,
}

/// A phase of a column resize the user makes ([MzColumnResizing.onResize]):
/// [MzColumnResizeStart], [MzColumnResizeUpdate] or [MzColumnResizeEnd].
///
/// Each phase says all a resize changed since it started: one drag can
/// change several columns ([MzResizeBehavior.pushAndPull] and cascade).
/// The family is open (not sealed), as `ScrollNotification` is.
@immutable
abstract class MzColumnResizeEvent {
  /// A phase of the resize of [columnId].
  const MzColumnResizeEvent({
    required this.columnId,
    required this.widths,
    this.leadingPinnedExtent = 0,
    this.trailingPinnedExtent = 0,
    this.position,
  });

  /// The id of the column the user grabbed.
  final Object columnId;

  /// The new width of every column the resize changed so far, by id
  /// ([MzColumnResizeStart]: every shown column's width as it starts).
  final Map<Object, double> widths;

  /// How wide the leading pinned area is now.
  final double leadingPinnedExtent;

  /// How wide the trailing pinned area is now.
  final double trailingPinnedExtent;

  /// The pointer's global position; null for a key, a screen reader or a
  /// fit.
  final Offset? position;
}

/// A drag of a column's resize handle started; [widths] holds every
/// shown column's width, so an app can keep them to undo the resize.
class MzColumnResizeStart extends MzColumnResizeEvent {
  /// The start of a resize.
  const MzColumnResizeStart({
    required super.columnId,
    required super.widths,
    super.leadingPinnedExtent,
    super.trailingPinnedExtent,
    super.position,
  });

  @override
  String toString() => 'MzColumnResizeStart($columnId)';
}

/// A step of a resize drag: the widths the table shows now, as
/// `Slider.onChanged` reports each value.
class MzColumnResizeUpdate extends MzColumnResizeEvent {
  /// A step of a resize.
  const MzColumnResizeUpdate({
    required super.columnId,
    required super.widths,
    super.leadingPinnedExtent,
    super.trailingPinnedExtent,
    super.position,
  });

  @override
  String toString() => 'MzColumnResizeUpdate($columnId, $widths)';
}

/// The end of a resize: of a drag, or the whole of a key's, a screen
/// reader's or a fit's resize.
class MzColumnResizeEnd extends MzColumnResizeEvent {
  /// The end of a resize.
  const MzColumnResizeEnd({
    required super.columnId,
    required super.widths,
    required this.reason,
    super.leadingPinnedExtent,
    super.trailingPinnedExtent,
    super.position,
    this.cancelled = false,
    this.bodyFloor,
  });

  /// What made the resize.
  final MzColumnResizeReason reason;

  /// Whether the drag's pointer was cancelled rather than let go.
  final bool cancelled;

  /// The width the scrolling body keeps below `MzPinBudget.minBody` after
  /// this resize (`MzPinBudget.collapsibleBody`: a chained resize grew
  /// the pinned columns past it); null for none. Every end reports it,
  /// so an app that keeps it in its `MzPinBudget.bodyFloor` keeps the
  /// body where the user left it.
  final double? bodyFloor;

  /// [columns] with the new [widths]: a pure function, as
  /// `TextEditingDelta.apply` is, so an app that owns the columns applies
  /// the resize in one line. A changed [MzColumnWidth.resizable] width
  /// keeps its bounds, a [MzColumnWidth.fit] one becomes resizable within
  /// the fit's bounds. Groups are kept.
  List<MzColumnNode> applyTo(List<MzColumnNode> columns) =>
      mzMapLeaves(columns, (column) {
        final width = widths[column.id];
        if (width == null) return column;
        final (min, max) = _resizeBoundsOf(column);
        return column.withWidth(
          _resizableWidth(column)
              ? .resizable(width, minExtent: min, maxExtent: max)
              : .fixed(width),
        );
      });

  @override
  String toString() =>
      'MzColumnResizeEnd($columnId, ${reason.name}, $widths'
      '${cancelled ? ', cancelled' : ''}'
      '${bodyFloor == null ? '' : ', bodyFloor: $bodyFloor'})';
}

// ---- The resize, a pure function of the widths it starts from -------------

/// Whether [column]'s width is one a resize changes: resizable or fit.
bool _resizableWidth(MzColumn column) => switch (column.width) {
  MzResizableColumnWidth() || MzFitColumnWidth() => true,
  _ => false,
};

/// The bounds a resize keeps [column] in.
(double, double) _resizeBoundsOf(MzColumn column) => switch (column.width) {
  MzResizableColumnWidth(:final minExtent, :final maxExtent) ||
  MzFitColumnWidth(
    :final minExtent,
    :final maxExtent,
  ) => (minExtent, maxExtent),
  _ => (0, double.infinity),
};

/// The columns a resize of [id] carries to, from the
/// columns [shown] in display order at [solution]: `before` is [id] and
/// the resizable siblings before it, nearest first; `after` the ones
/// after it, nearest first. Siblings are shown resizable columns of the
/// same innermost group on the same pinned side, not minimized.
@internal
({List<MzColumn> before, List<MzColumn> after}) mzResizeChainOf(
  MzColumnPlan plan,
  MzColumnSolution solution,
  List<MzColumn> shown,
  Object id,
  bool Function(MzColumn column) resizes,
) {
  const none = (before: <MzColumn>[], after: <MzColumn>[]);
  final at = shown.indexWhere((c) => c.id == id);
  if (at < 0) return none;
  final parents = plan.parentGroups;
  MzColumnPin side(MzColumn c) => switch (solution.pinById[c.id]) {
    .leading => .leading,
    .trailing => .trailing,
    _ => .none,
  };
  final group = parents[id];
  final pin = side(shown[at]);
  bool sibling(MzColumn c) => parents[c.id] == group && side(c) == pin;
  bool takes(MzColumn c) =>
      sibling(c) &&
      resizes(c) &&
      !plan.isMinimized(c.id) &&
      !solution.budgetMinimizedIds.contains(c.id);
  if (!takes(shown[at])) return none;
  return (
    before: [
      shown[at],
      for (var i = at - 1; i >= 0 && sibling(shown[i]); i--)
        if (takes(shown[i])) shown[i],
    ],
    after: [
      for (var i = at + 1; i < shown.length && sibling(shown[i]); i++)
        if (takes(shown[i])) shown[i],
    ],
  );
}

/// The widths a resize of the edge after `chain.before.first` by [delta]
/// (positive: wider) gives under [behavior], from the widths [start]
/// held as it began; only the widths it changes. A pure function of the
/// start and the whole travel, so the edge keeps with the pointer: what
/// the bounds held back is made up before the edge moves back.
@internal
Map<Object, double> mzResizedWidths(
  ({List<MzColumn> before, List<MzColumn> after}) chain,
  Map<Object, double> start,
  double delta,
  MzResizeBehavior behavior,
) {
  if (chain.before.isEmpty) return const {};
  final own = chain.before.first;
  double widthOf(MzColumn c) => start[c.id] ?? 0;
  final out = <Object, double>{};
  double avail(MzColumn c, {required bool grow}) {
    final (min, max) = _resizeBoundsOf(c);
    final w = widthOf(c);
    return math.max(0, grow ? max - w : w - min);
  }

  void spread(List<MzColumn> columns, double amount, {required bool grow}) {
    var left = amount;
    for (final c in columns) {
      if (left <= 0) break;
      final take = math.min(left, avail(c, grow: grow));
      if (take <= 0) continue;
      out[c.id] = widthOf(c) + (grow ? take : -take);
      left -= take;
    }
  }

  double room(List<MzColumn> columns, {required bool grow}) =>
      columns.fold(0, (sum, c) => sum + avail(c, grow: grow));

  final grow = delta > 0;
  switch (behavior) {
    case .normal:
      final (min, max) = _resizeBoundsOf(own);
      out[own.id] = (widthOf(own) + delta).clamp(min, max);
    case .pushAndPull:
      final (min, max) = _resizeBoundsOf(own);
      final w = widthOf(own);
      final grown = (w + delta).clamp(min, max) - w;
      if (chain.after.firstOrNull case final next?) {
        final (nMin, nMax) = _resizeBoundsOf(next);
        final nw = widthOf(next);
        final nextWidth = (nw - grown).clamp(nMin, nMax);
        out[own.id] = w + (nw - nextWidth);
        out[next.id] = nextWidth;
      } else {
        out[own.id] = w + grown;
      }
    // A chained resize runs on MzResizeChain; its widths here are the
    // cascade's.
    case .cascade || .chain:
      var amount = math.min(delta.abs(), room(chain.before, grow: grow));
      if (chain.after.isNotEmpty) {
        amount = math.min(amount, room(chain.after, grow: !grow));
      }
      if (amount <= 0) break;
      spread(chain.before, amount, grow: grow);
      spread(chain.after, amount, grow: !grow);
  }
  out.removeWhere((id, w) => (w - (start[id] ?? -1)).abs() < mzWidthEpsilon);
  return out;
}

// ---- The session: the State side of a resize -------------------------------

/// The resize side of a table's State (`MzSliverTable.columnResizing`,
/// §2.12), as `EditableTextState` takes its roles from mixins: the drag
/// a handle starts, a key's, a screen reader's and a fit's resize, each
/// reported to `MzColumnResizing.onResize`.
///
/// As `Slider`: the app owns the widths, the table owns the drag. The
/// preview ([columnPreview]) shows the drag's widths (the rows lay out
/// again, building nothing) until it ends; the app applies the end to
/// keep them. It reads the settings from the widget
/// ([MzColumnStripSession]); the State gives the members marked
/// `@protected` and abstract.
@internal
mixin MzColumnResizeSession on MzColumnStripSession, TickerProvider {
  /// The widest content of [column]: its label and the cells of the data
  /// rows on screen and of the rows `MzTableDelegate.fitRows` names (never
  /// every row: O(visible) plus the app's sample).
  @protected
  double contentWidthOf(MzColumn column);

  void _emitEnd(
    Object id,
    Map<Object, double> widths,
    MzColumnResizeReason reason,
    MzColumnSolution? solution, {
    bool cancelled = false,
    Offset? position,
    double? bodyFloor,
  }) => columnResizing?.onResize(
    MzColumnResizeEnd(
      columnId: id,
      widths: Map.unmodifiable(widths),
      reason: reason,
      cancelled: cancelled,
      leadingPinnedExtent: solution?.leadingPinnedWidth ?? 0,
      trailingPinnedExtent: solution?.trailingPinnedWidth ?? 0,
      position: position,
      bodyFloor: bodyFloor,
    ),
  );

  /// Ends a chained resize ([MzResizeBehavior.chain]) where it is now,
  /// after [moves] (by default its settle, `MzResizeChain.end`): its
  /// [MzColumnResizeEnd] for [reason] with the widths it settles at, the
  /// columns it minimized or opened as [MzColumnMinimizeChange]s beside
  /// it, and the body's floor it leaves ([MzColumnResizeEnd.bodyFloor]);
  /// then the preview animates there ([settleChain]).
  void endChain(
    MzResizeChain chain,
    MzColumnResizeReason reason, {
    bool cancelled = false,
    Offset? position,
    Map<Object, double>? moves,
  }) {
    final end = chain.end(moves: moves);
    final width = columnsWidth;
    final solution = width == null ? null : columnPlan.solve(width);
    if (cancelled) settleChain(null, const {});
    _emitEnd(
      chain.columnId,
      end.widths,
      reason,
      solution,
      cancelled: cancelled,
      position: position,
      bodyFloor: cancelled ? columnPlan.bodyFloor : end.floor,
    );
    if (cancelled || !mounted) return;
    if (columnHiding?.onChanged case final onChanged?) {
      for (final (ids, min) in [(end.stripped, true), (end.opened, false)]) {
        if (ids.isEmpty) continue;
        onChanged(MzColumnMinimizeChange(ids, minimized: min));
        if (!mounted) return;
      }
    }
    settleChain(chain, end.moves);
  }

  /// Opens the collapsed body (a tap on its strip) back to
  /// `MzPinBudget.minBody`: the resizable leading pinned column at its
  /// edge, and the ones before it, give up the width, reported as a
  /// chained [MzColumnResizeEnd] for [MzColumnResizeReason.restore] with
  /// no [MzColumnResizeEnd.bodyFloor].
  void restoreBody() {
    final width = columnsWidth;
    final resizing = columnResizing;
    if (width == null || resizing == null || columnPlan.bodyFloor == null) {
      return;
    }
    final solution = columnPlan.solve(width);
    final minBody = columnPlan.pinBudget?.minBody?.resolve(width);
    final body =
        width - solution.leadingPinnedWidth - solution.trailingPinnedWidth;
    MzResizeChain? chain;
    if (minBody != null) {
      for (final id in [
        for (final id in solution.leadingIds.reversed)
          if (!solution.leadingScrollAreaIds.contains(id)) id,
        for (final id in solution.trailingIds.reversed)
          if (!solution.trailingScrollAreaIds.contains(id)) id,
      ]) {
        chain = MzResizeChain.of(
          columnPlan,
          solution,
          id,
          resizing.resizes,
          strips: columnHiding?.onChanged != null,
        );
        if (chain != null) break;
      }
    }
    if (chain == null || minBody == null) {
      // No edge gives the width back: the body only loses its floor.
      final id =
          solution.leadingIds.lastOrNull ??
          solution.trailingIds.firstOrNull ??
          solution.bodyIds.firstOrNull;
      if (id == null) return;
      return _emitEnd(id, const {}, .restore, solution);
    }
    // The edge moves back as a settle does, animated (the 1.x table
    // `restoreBodyMoves`).
    endChain(chain, .restore, moves: {chain.columnId: body - minBody});
  }

  /// How long the columns a chained resize leaves between their strip and
  /// their minimum take to settle (the 1.x table `_kSettleDuration`).
  static const Duration _kSettleDuration = Duration(milliseconds: 160);

  /// The settle of the chained resize that ended last, made with the first
  /// one that settles (a table that never chains makes no ticker), as
  /// `RawScrollbar` makes its fade controller.
  AnimationController? _settle;

  /// The chained resize settling now, and the preview it showed last.
  MzResizeChain? _settling;
  MzColumnPreview? _settled;

  /// Shows [chain]'s settle of [moves] (its [MzResizeChain.end]'s, already
  /// reported): the preview animates there over 160 ms, eased, then the
  /// app's columns show, as the 1.x table's settle ticker did. Without [chain]
  /// (a cancelled resize) or [moves], the app's columns show at once.
  void settleChain(MzResizeChain? chain, Map<Object, double> moves) {
    _stopSettle();
    if (chain == null || moves.isEmpty) {
      columnPreview.value = null;
      return;
    }
    _settling = chain..settle(moves);
    _settled = columnPreview.value;
    (_settle ??= AnimationController(
      vsync: this,
      duration: _kSettleDuration,
    )..addListener(_settleStep)).forward(from: 0);
  }

  void _settleStep() {
    final chain = _settling;
    // Another drag's preview took over: the settle is over.
    if (chain == null || !identical(columnPreview.value, _settled)) {
      return _stopSettle();
    }
    final t = _settle!.value;
    if (t >= 1) {
      _stopSettle();
      columnPreview.value = null;
    } else {
      columnPreview.value = _settled = chain.settleAt(
        Curves.easeOutCubic.transform(t),
      );
    }
  }

  /// Stops the settle where it is: a resize that starts now starts from
  /// what it shows.
  void _stopSettle() {
    _settle?.stop();
    _settling = _settled = null;
  }

  /// The column a resize drag resizes now (its edge shows the indicator).
  final ValueNotifier<Object?> _resizing = ValueNotifier(null);

  /// The resize in progress: the widths it started from, the columns it
  /// carries to (their ids: each step reads the app's columns, A7) and
  /// the table's width then.
  Map<Object, double>? _resizeFrom;
  late ({List<Object> before, List<Object> after}) _resizeChain;

  /// The shown resizable columns of [ids] now; none once the first is gone.
  List<MzColumn> _columnsOf(List<Object> ids) {
    final resizing = columnResizing;
    if (resizing == null) return const [];
    final byId = columnPlan.leavesById;
    final columns = [
      for (final id in ids)
        if (byId[id] case final c? when resizing.resizes(c)) c,
    ];
    return columns.firstOrNull?.id == ids.firstOrNull ? columns : const [];
  }

  double _resizeWidth = 0;
  Offset? _resizePosition;

  @override
  void didUpdateWidget(MzSliverTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_resizing.value != null) {
      final next = columnResizing;
      if (next == null ||
          next.resolvedBehavior != oldWidget.columnResizing?.resolvedBehavior) {
        cancelResize();
      } else {
        reconcileResize();
      }
    }
  }

  /// Cancels an active resize drag if `columnResizing` was removed or the
  /// resized column is no longer shown in [columnPlan] (removed, hidden, or
  /// collapsed inside a column group) or no longer resizable.
  @internal
  void reconcileResize() {
    if (_resizing.value case final id?) {
      final next = columnResizing;
      final col = columnPlan.leavesById[id];
      if (next == null || col == null || !next.resizes(col)) {
        cancelResize();
      }
    }
  }

  @override
  void dispose() {
    _resizing.dispose();
    _settle?.dispose();
    super.dispose();
  }

  /// The render object holding the table's rows (its sliver), or null.
  @protected
  RenderObject? get rowsRender;

  /// The handles of the resizable columns, for the overlay layer, under
  /// a [header] that declares its height (bands included; null without a
  /// header), bands [bandExtent] high in [bandLayout]; null without
  /// resizing.
  @protected
  Widget? resizeHandles({
    required double? header,
    required double bandExtent,
    required MzBandLayout bandLayout,
  }) {
    final resizing = columnResizing;
    if (resizing == null) return null;
    return MzResizeHandles(
      resizing: resizing,
      header: header,
      bandExtent: bandExtent,
      bandLayout: bandLayout,
      active: _resizing,
      onStart: _resizeStart,
      onUpdate: _resizeUpdate,
      onEnd: _resizeEnd,
      onFit: fitColumnByUser,
      onOpenStrip: openStrip,
      yieldsAt: _resizeYieldsAt,
    );
  }

  /// The keys of the horizontal scrollbars' regions (the strip under the
  /// rows), whose presses are the bars'.
  @protected
  List<GlobalKey> get scrollbarKeys;

  /// Whether a press at the global [position] is left to what is under a
  /// zone, as the 1.x table's `yieldsAt`: any scrollbar there (overlay
  /// vertical, horizontal strip, or ancestor [MzTableHorizontalScroll]), or
  /// the data/filter row there keeps it (`RenderMzTableRow.keepsPointerAt`:
  /// the fill handle, the active cell's widget), found by hit testing the
  /// rows there (the 1.x table `hitRows`), not by walking them.
  bool _resizeYieldsAt(Offset position, {bool inHeader = false}) {
    if ((MzScrollbarHostScope.maybeOf(context)?.hitsScrollbarAt(position) ??
            false) ||
        MzTableHorizontalScroll.hitsScrollbarAt(context, position)) {
      return true;
    }
    for (final key in scrollbarKeys) {
      if (key.currentContext?.findRenderObject() case final RenderBox bar
          when bar.attached &&
              bar.hasSize &&
              bar.paintBounds.contains(bar.globalToLocal(position))) {
        return true;
      }
    }
    if (inHeader) return false;
    final rows = rowsRender;
    if (rows is! RenderSliver || !rows.attached || rows.geometry == null) {
      return false;
    }
    final toRows = Matrix4.tryInvert(rows.getTransformTo(null));
    if (toRows == null) return false;
    final local = MatrixUtils.transformPoint(toRows, position);
    final result = SliverHitTestResult();
    final v = rows.constraints.axis == .vertical;
    rows.hitTest(
      result,
      mainAxisPosition: v ? local.dy : local.dx,
      crossAxisPosition: v ? local.dx : local.dy,
    );
    for (final entry in result.path) {
      if (entry.target case final RenderMzTableRow row
          when row.role == .data || row.role == .filter) {
        return row.keepsPointerAt(row.globalToLocal(position));
      }
    }
    return false;
  }

  /// [child], [column]'s header cell, with its resize for a screen
  /// reader, as `Slider` describes its value: the width as the node's
  /// value (`MzTableLocalizations.columnWidth`), the increase and decrease
  /// actions and the widths they give, and the keys that resize it as its
  /// hint; [child] alone when the column does not resize.
  @protected
  Widget resizeSemantics(BuildContext context, MzColumn column, Widget child) {
    final resizing = columnResizing;
    final width = columnsWidth;
    if (resizing == null || !resizing.resizes(column)) return child;
    final strings = MzTableLocalizations.of(context);
    final now = width == null
        ? null
        : columnPlan.solve(width).widthById[column.id];
    final (min, max) = _resizeBoundsOf(column);
    final step = resizing.keyboardStep;
    String? say(double by) => now == null
        ? null
        : strings.columnWidth((now + by).clamp(min, max).round());
    VoidCallback stepBy(double by) =>
        () => resizeByStep(column.id, by, reason: .semantics);
    return Semantics(
      value: say(0),
      increasedValue: say(step),
      decreasedValue: say(-step),
      hint: strings.resizeColumn(column.labelOr(strings.untitledColumn)),
      onIncrease: stepBy(step),
      onDecrease: stepBy(-step),
      child: child,
    );
  }

  /// The resize key's action (Alt+Left, Alt+Right) on the column that
  /// has the cursor; one for the State's life.
  @protected
  late final Action<MzResizeColumnIntent> resizeColumnAction =
      MzColumnKeyAction<MzResizeColumnIntent>(() => columnResizing != null, (
        intent,
        id,
      ) {
        final rtl = Directionality.of(context) == .rtl;
        final step = columnResizing!.keyboardStep;
        // The edge moves the way the key points.
        return resizeByStep(id, intent.left == rtl ? step : -step);
      }, () => cursorColumn);

  /// The column of the cell that has the cursor, or null.
  @protected
  Object? get cursorColumn;

  /// Starts a resize of [id] in a table [width] wide: the widths it starts
  /// from, the columns it carries to (`MzColumnResizing.behavior`).
  bool _beginResize(Object id, double width) {
    final resizing = columnResizing;
    if (resizing == null || isMovingColumn) return false;
    _stopSettle();
    final plan = columnPlan;
    final solution = plan.solve(width);
    _chain = resizing.resolvedBehavior == .chain
        ? MzResizeChain.of(
            plan,
            solution,
            id,
            resizing.resizes,
            strips: columnHiding?.onChanged != null,
          )
        : null;
    // A chain starts from any column it links, a strip's too.
    final chain = _chain != null
        ? (before: [?plan.columnById(id)], after: const <MzColumn>[])
        : mzResizeChainOf(
            plan,
            solution,
            plan.displayLeavesAt(width),
            id,
            resizing.resizes,
          );
    if (chain.before.isEmpty) return false;
    _resizeFrom = Map.of(solution.widthById);
    _cascaded = null;
    _cascadeTravel = 0;
    _resizeChain = (
      before: [for (final c in chain.before) c.id],
      after: [for (final c in chain.after) c.id],
    );
    _resizeWidth = width;
    _resizeRoom = mzPinnedGrowthRoom(plan, solution, id);
    return true;
  }

  /// How far a minimizeFirst budget lets the resized pinned column grow.
  double _resizeRoom = double.infinity;

  /// The chained resize in progress ([MzResizeBehavior.chain]).
  MzResizeChain? _chain;

  /// What a resize shows after [travel].
  MzColumnPreview _resizePreview(double travel) =>
      _chain?.update(travel) ?? MzColumnPreview(widths: _resized(travel));

  /// The widths a resize changed so far. A cascade steps from where the
  /// last step left the columns, by the travel the edge has not carried
  /// out yet, as the 1.x table's did: once every column before the edge stops,
  /// the edge waits for the pointer, and the width it takes back goes to
  /// the column at the edge first.
  Map<Object, double> _resized(double travel) {
    final behavior = columnResizing!.resolvedBehavior;
    final to = math.min(travel, _resizeRoom);
    final ids = _resizeChain;
    final chain = (
      before: _columnsOf(ids.before),
      after: _columnsOf(ids.after),
    );
    if (behavior != .cascade) {
      return mzResizedWidths(chain, _resizeFrom!, to, behavior);
    }
    final from = _resizeFrom!;
    final now = _cascaded ??= {};
    double edge() =>
        ids.before.fold(0, (sum, id) => sum + (now[id] ?? from[id] ?? 0));
    final before = edge();
    now.addAll(
      mzResizedWidths(chain, {...from, ...now}, to - _cascadeTravel, behavior),
    );
    _cascadeTravel += edge() - before;
    return {
      for (final MapEntry(:key, :value) in now.entries)
        if ((value - (from[key] ?? -1)).abs() >= mzWidthEpsilon) key: value,
    };
  }

  /// A cascade's widths after its last step, and how far its edge moved.
  Map<Object, double>? _cascaded;
  double _cascadeTravel = 0;

  void _resizeStart(Object id, Offset position, double width) {
    if (!_beginResize(id, width)) return;
    _resizePosition = position;
    _resizing.value = id;
    final s = columnPlan.solve(width);
    columnResizing!.onResize(
      MzColumnResizeStart(
        columnId: id,
        widths: Map.unmodifiable(s.widthById),
        leadingPinnedExtent: s.leadingPinnedWidth,
        trailingPinnedExtent: s.trailingPinnedWidth,
        position: position,
      ),
    );
  }

  void _resizeUpdate(double travel, Offset position) {
    final id = _resizing.value;
    final resizing = columnResizing;
    if (id == null || resizing == null || _resizeFrom == null) return;
    final basePlan = columnPlan.withoutPreview;
    final activeCol = basePlan.leavesById[id];
    if (activeCol == null ||
        !resizing.resizes(activeCol) ||
        (_chain == null && _columnsOf(_resizeChain.before).isEmpty)) {
      return cancelResize();
    }
    final liveWidth = columnsWidth ?? _resizeWidth;
    if ((liveWidth - _resizeWidth).abs() > mzWidthEpsilon) {
      _resizeWidth = liveWidth;
      final baseSolution = basePlan.solve(liveWidth);
      _resizeRoom = mzPinnedGrowthRoom(basePlan, baseSolution, id);
      if (_chain != null) {
        _chain = MzResizeChain.of(
          basePlan,
          baseSolution,
          id,
          resizing.resizes,
          strips: columnHiding?.onChanged != null,
        );
        if (_chain == null) return cancelResize();
      }
    }
    _resizePosition = position;
    final preview = _resizePreview(travel);
    final shown = columnPreview.value;
    if (mapEquals(preview.widths, shown?.widths ?? const {}) &&
        mapEquals(preview.minimized, shown?.minimized ?? const {}) &&
        preview.bodyFloor == shown?.bodyFloor) {
      return;
    }
    // The widths reported leave the strips out.
    final widths = {
      for (final MapEntry(:key, :value) in preview.widths.entries)
        if (preview.minimized[key] != true) key: value,
    };
    columnPreview.value = preview;
    final s = columnPlan.solve(_resizeWidth);
    resizing.onResize(
      MzColumnResizeUpdate(
        columnId: id,
        widths: Map.unmodifiable(widths),
        leadingPinnedExtent: s.leadingPinnedWidth,
        trailingPinnedExtent: s.trailingPinnedWidth,
        position: position,
      ),
    );
  }

  /// Cancels an active resize drag without reporting it (when `columnResizing`
  /// is removed mid-drag).
  void cancelResize() {
    if (_resizing.value == null) return;
    _resizing.value = null;
    _resizeFrom = null;
    _chain = null;
    columnPreview.value = null;
  }

  /// Whether a column resize drag is active.
  @override
  bool get isResizingColumn => _resizing.value != null;

  /// Cancels an active resize drag via Escape (reports `cancelled: true`);
  /// returns whether a resize was active.
  bool cancelResizeByKey() {
    if (_resizing.value == null) return false;
    _resizeEnd(true);
    return true;
  }

  void _resizeEnd(bool cancelled) {
    final id = _resizing.value;
    if (id == null) return;
    final widths = columnPreview.value?.widths ?? const <Object, double>{};
    final solution = columnPlan.solve(columnsWidth ?? _resizeWidth);
    final bodyFloor = columnPlan.bodyFloor;
    _resizing.value = null;
    _resizeFrom = null;
    if (_chain case final chain?) {
      _chain = null;
      return endChain(
        chain,
        .drag,
        cancelled: cancelled,
        position: _resizePosition,
      );
    }
    // Clear preview before external callback so synchronous unmount cannot
    // write to a disposed ValueNotifier.
    columnPreview.value = null;
    // The app's columns show from the end on: it applies the end in its
    // callback, in this frame.
    _emitEnd(
      id,
      widths,
      .drag,
      solution,
      cancelled: cancelled,
      position: _resizePosition,
      bodyFloor: bodyFloor,
    );
  }

  /// A resize in one step (a key, a screen reader, a fit): [widths] of
  /// [id], reported as one [MzColumnResizeEnd] for [reason].
  void _reportResize(
    Object id,
    Map<Object, double> widths,
    MzColumnResizeReason reason,
  ) {
    final width = columnsWidth;
    if (columnResizing == null || width == null || widths.isEmpty) return;
    // A settle in progress ends: the app's columns show the new widths.
    if (_settling != null) {
      _stopSettle();
      columnPreview.value = null;
    }
    _emitEnd(
      id,
      widths,
      reason,
      columnPlan.solve(width),
      bodyFloor: columnPlan.bodyFloor,
    );
  }

  /// Moves [id]'s trailing edge [delta] pixels towards the row's end.
  @protected
  bool resizeByStep(
    Object id,
    double delta, {
    MzColumnResizeReason reason = .keyboard,
  }) {
    final width = columnsWidth;
    if (_resizeFrom != null || width == null || !_beginResize(id, width)) {
      return false;
    }
    if (_chain case final chain?) {
      _chain = _resizeFrom = null;
      chain.update(delta);
      endChain(chain, reason);
      return true;
    }
    final widths = _resized(delta);
    _resizeFrom = null;
    _reportResize(id, widths, reason);
    return widths.isNotEmpty;
  }

  /// Fits [id] to its content for the user (a double tap on its handle,
  /// the column menu's entry): its label and the cells of the rows on
  /// screen and of the rows `MzTableDelegate.fitRows` names
  /// ([contentWidthOf]), within its bounds.
  void fitColumnByUser(Object id) {
    final column = columnPlan.columnById(id);
    if (column == null) return;
    final widest = _fitWidthOf(column);
    final now = columnPlan.solve(columnsWidth ?? 0).widthById[id];
    if (now != null && (now - widest).abs() < mzWidthEpsilon) return;
    _reportResize(id, {id: widest}, .fit);
  }

  /// Fits every shown resizable column to its content for the user (the
  /// column menu's "Auto-fit all columns"), reported as one end for the
  /// first of them.
  void fitAllColumnsByUser() {
    final now = columnPlan.solve(columnsWidth ?? 0).widthById;
    _reportAll({
      for (final column in _sizable()) column.id: _fitWidthOf(column),
    }, now);
  }

  /// Shares the table's width among the shown resizable columns for the
  /// user (the column menu's "Size columns to fit"), keeping their
  /// proportions within their bounds: the columns a bound clamps keep it
  /// and the rest share what is left (as in the 1.x table).
  /// Reported as one end for the first of them.
  void sizeColumnsToFitByUser() {
    final width = columnsWidth;
    if (width == null || !width.isFinite) return;
    final solution = columnPlan.solve(width);
    final sized = _sizable().toList();
    if (sized.isEmpty) return;
    final ids = {for (final c in sized) c.id};
    var space = width;
    var leadFixed = 0.0;
    var trailFixed = 0.0;
    for (final c in columnPlan.leaves) {
      if (ids.contains(c.id)) continue;
      final w = solution.widthById[c.id] ?? 0;
      if (solution.leadingScrollAreaIds.contains(c.id)) {
        leadFixed += w;
      } else if (solution.trailingScrollAreaIds.contains(c.id)) {
        trailFixed += w;
      } else {
        space -= w;
      }
    }
    space = math.max(
      0,
      space -
          math.min(leadFixed, solution.leadingScrollAreaWidth) -
          math.min(trailFixed, solution.trailingScrollAreaWidth),
    );
    final total = sized.fold<double>(
      0,
      (s, c) => s + (solution.widthById[c.id] ?? 0),
    );
    final out = Float64List(sized.length);
    final specs = List<MzFlexColumnWidth?>.filled(sized.length, null);
    for (var i = 0; i < sized.length; i++) {
      final (min, max) = _resizeBoundsOf(sized[i]);
      final flex = total > 0 ? (solution.widthById[sized[i].id] ?? 0) : 1.0;
      if (flex <= 0) {
        out[i] = min;
        space = math.max(0, space - min);
      } else {
        out[i] = double.nan;
        specs[i] = MzFlexColumnWidth(
          flex: flex,
          minExtent: min,
          maxExtent: max,
        );
      }
    }
    mzResolveFlex(out, (i) => specs[i]!, space, snap: false);
    _reportAll({
      for (var i = 0; i < sized.length; i++) sized[i].id: out[i],
    }, solution.widthById);
  }

  /// The shown columns the user resizes: not minimized (by the app or the
  /// pin budget).
  Iterable<MzColumn> _sizable() {
    final resizing = columnResizing;
    if (resizing == null) return const [];
    final budget = columnPlan.solve(columnsWidth ?? 0).budgetMinimizedIds;
    return columnPlan.leaves.where(
      (c) =>
          resizing.resizes(c) &&
          !columnPlan.isMinimized(c.id) &&
          !budget.contains(c.id),
    );
  }

  /// Reports the [widths] that differ from [now] as one fit, for the
  /// first column that changes.
  void _reportAll(Map<Object, double> widths, Map<Object, double> now) {
    final changed = {
      for (final MapEntry(:key, :value) in widths.entries)
        if (((now[key] ?? -1) - value).abs() >= mzWidthEpsilon) key: value,
    };
    if (changed.isNotEmpty) _reportResize(changed.keys.first, changed, .fit);
  }

  /// [column]'s width fitted to its content, within its bounds.
  double _fitWidthOf(MzColumn column) {
    final (min, max) = _resizeBoundsOf(column);
    final padding = switch (column.width) {
      MzFitColumnWidth(:final padding) => padding,
      _ => 0.0,
    };
    return (contentWidthOf(column) + padding).clamp(min, max);
  }
}

/// The look of a table's resize handles ([MzColumnResizing.theme]).
///
/// Holds values only, as `ScrollbarThemeData` does: the table places the
/// handles and carries out the resize.
@immutable
class MzColumnResizeThemeData with Diagnosticable {
  /// A resize look.
  const MzColumnResizeThemeData({
    this.behavior = MzResizeBehavior.normal,
    this.vicinity = MzResizeVicinity.column,
    this.handleWidth = 12,
    this.touchHandleWidth = 24,
    this.hoverIndicator,
    this.indicator,
  }) : assert(
         handleWidth >= 0 && handleWidth < double.infinity,
         'handleWidth must be finite and >= 0',
       ),
       assert(
         touchHandleWidth >= 0 && touchHandleWidth < double.infinity,
         'touchHandleWidth must be finite and >= 0',
       );

  /// How a resize is shared with the other columns when the settings
  /// give none ([MzColumnResizing.behavior]), as the 1.x table's theme did.
  final MzResizeBehavior behavior;

  /// Where a column's grab zone runs when the settings give none
  /// ([MzColumnResizing.vicinity]): its whole edge by default.
  final MzResizeVicinity vicinity;

  /// Width of the grab zone inside each column's trailing edge.
  final double handleWidth;

  /// Width of the zone a finger grabs inside each column's trailing edge
  /// in the header, when wider than [handleWidth]: 24 by default, the
  /// smallest target WCAG 2.5.8 allows. A header's zone is the wider of
  /// the two: a hit test does not know the pointer's kind.
  final double touchHandleWidth;

  /// Line shown at a column's edge while the mouse is over its grab zone
  /// and while it is dragged, so users see where to grab before they
  /// press. A 2 px line in the theme's primary colour when null;
  /// [BorderSide.none] hides it (the cursor still changes).
  final BorderSide? hoverIndicator;

  /// Line drawn down the whole table at the resized column's edge while
  /// it is dragged; none when null.
  final BorderSide? indicator;

  /// A copy with the given fields replaced.
  MzColumnResizeThemeData copyWith({
    MzResizeBehavior? behavior,
    MzResizeVicinity? vicinity,
    double? handleWidth,
    double? touchHandleWidth,
    BorderSide? hoverIndicator,
    BorderSide? indicator,
  }) => MzColumnResizeThemeData(
    behavior: behavior ?? this.behavior,
    vicinity: vicinity ?? this.vicinity,
    handleWidth: handleWidth ?? this.handleWidth,
    touchHandleWidth: touchHandleWidth ?? this.touchHandleWidth,
    hoverIndicator: hoverIndicator ?? this.hoverIndicator,
    indicator: indicator ?? this.indicator,
  );

  Object get _fields => (
    behavior,
    vicinity,
    handleWidth,
    touchHandleWidth,
    hoverIndicator,
    indicator,
  );

  @override
  bool operator ==(Object other) =>
      other is MzColumnResizeThemeData && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    const d = MzColumnResizeThemeData();
    final a = properties.add;
    a(EnumProperty('behavior', behavior, defaultValue: d.behavior));
    a(EnumProperty('vicinity', vicinity, defaultValue: d.vicinity));
    a(DoubleProperty('handleWidth', handleWidth, defaultValue: 12.0));
    a(DoubleProperty('touchHandleWidth', touchHandleWidth, defaultValue: 24.0));
    a(
      DiagnosticsProperty('hoverIndicator', hoverIndicator, defaultValue: null),
    );
    a(DiagnosticsProperty('indicator', indicator, defaultValue: null));
  }
}

// ---- The chained resize (MzResizeBehavior.chain) ---------------------------

/// One column of a chained resize: its bounds, the width it started at and
/// the one the resize gives it (its column id lives in `MzResizeChain._ids`
/// at [index]).
class _MzChainLink {
  _MzChainLink(this.index, this.min, this.high, this.low, this.start)
    : width = start;

  final int index;
  final double min;
  final double high;
  final double low;
  final double start;
  double width;

  bool get strip => low < min && width < min - mzWidthEpsilon;

  _MzChainLink copy() =>
      _MzChainLink(index, min, high, low, start)..width = width;
}

/// A chained resize ([MzResizeBehavior.chain]) of one column's trailing
/// edge, from the plan and solution it starts at: the drag in progress
/// (screen state, as a `Slider`'s drag), which [update] moves step by
/// step as the 1.x table's `resizeChained` did, [end] reports and [settle]
/// animates.
@internal
final class MzResizeChain {
  MzResizeChain._(
    this.columnId,
    this._ids,
    this._starts,
    this._at,
    this._room,
    this._minBody,
    this._body,
    this._minimizedExtent,
    this._appMinimized,
    this._stripsBefore,
    this._floor,
  );

  /// The chain of the edge of [id] in [plan] at [solution], or null when
  /// [id] does not resize ([resizes]). Columns whose actions hold
  /// [MzColumnAction.minimize] shrink to strips when [strips].
  static MzResizeChain? of(
    MzColumnPlan plan,
    MzColumnSolution solution,
    Object id,
    bool Function(MzColumn column) resizes, {
    required bool strips,
  }) {
    final pin = solution.pinById[id];
    final leading = pin == .leading;
    final pinned = leading || pin == .trailing;
    final (sideIds, areas) = switch (pin) {
      .leading => (solution.leadingIds, solution.leadingScrollAreaIds),
      .trailing => (solution.trailingIds, solution.trailingScrollAreaIds),
      _ => (solution.bodyIds, const <Object>{}),
    };
    final extent = plan.minimizedExtent;
    bool isStrip(Object other) =>
        plan.isMinimized(other) || solution.budgetMinimizedIds.contains(other);
    final ids = <Object>[];
    final links = <_MzChainLink>[];
    for (final other in sideIds) {
      final column = plan.columnById(other);
      if (areas.contains(other) || column == null || !resizes(column)) continue;
      final (min, max) = _resizeBoundsOf(column);
      final low = strips && column.can(.minimize) ? math.min(extent, min) : min;
      final start = isStrip(other)
          ? plan.previewWidthOf(other) ?? extent
          : solution.widthById[other] ?? min;
      links.add(_MzChainLink(ids.length, min, max, low, start));
      ids.add(other);
    }
    final at = ids.indexOf(id);
    if (at < 0) return null;
    final budget = plan.pinBudget;
    final width = solution.viewportWidth;
    final body =
        width - solution.leadingPinnedWidth - solution.trailingPinnedWidth;
    final minBody = pinned ? budget?.minBody?.resolve(width) : null;
    final collapsible =
        budget != null && budget.collapsibleBody && minBody != null;
    var room = double.infinity;
    if (budget != null && pinned) {
      if (collapsible ? extent : plan.minBodyOf(budget, width) case final l?) {
        room = body - l;
      }
      if ((leading ? budget.maxLeading : budget.maxTrailing)?.resolve(width)
          case final max?) {
        final sideW = leading
            ? solution.leadingPinnedWidth
            : solution.trailingPinnedWidth;
        room = math.min(room, max - sideW);
      }
      room = math.max(0, room);
    }
    return MzResizeChain._(
      id,
      ids,
      links,
      at,
      room,
      collapsible ? minBody : null,
      body,
      extent,
      {for (final o in ids) o: plan.columnById(o)?.minimized ?? false},
      {
        for (final o in ids)
          if (isStrip(o)) o,
      },
      plan.bodyFloor,
    );
  }

  /// The column whose edge moves.
  final Object columnId;

  final List<Object> _ids;
  final List<_MzChainLink> _starts;
  final int _at;
  final double _room;
  final double _body;
  final double _minimizedExtent;
  final double? _minBody;
  final double? _floor;
  final Map<Object, bool> _appMinimized;
  final Set<Object> _stripsBefore;

  late final List<_MzChainLink> _links = [for (final l in _starts) l.copy()];

  double _applied = 0;
  Map<Object, double> _settleMoves = const {};
  Map<Object, double> _settleMoved = const {};

  double _move(List<_MzChainLink> links, int at, double delta) {
    if (delta == 0) return 0;
    final before = links.sublist(0, at + 1).reversed.toList();
    final after = links.sublist(at + 1);
    double avail(_MzChainLink k, {required bool grow}) =>
        math.max(0, grow ? k.high - k.width : k.width - k.low);
    double room(Iterable<_MzChainLink> l, {required bool grow}) =>
        l.fold(0, (sum, k) => sum + avail(k, grow: grow));
    void spread(Iterable<_MzChainLink> l, double amount, {required bool grow}) {
      var left = amount;
      for (final k in l) {
        if (left <= 0) break;
        final take = math.min(left, avail(k, grow: grow));
        k.width += grow ? take : -take;
        left -= take;
      }
    }

    if (delta < 0) {
      final amount = math.min(-delta, room(before, grow: false));
      if (amount <= 0) return 0;
      spread(before, amount, grow: false);
      spread(after, math.min(amount, room(after, grow: true)), grow: true);
      return -amount;
    }
    final afterRoom = room(after, grow: false);
    final grown = links.fold<double>(0, (sum, k) => sum + k.width - k.start);
    var free = afterRoom + math.max(0, _room - grown);
    var fromFree = 0.0;
    var left = delta;
    var i = 0;
    var j = before.length - 1;
    while (left > 0 && i < before.length) {
      final grower = before[i];
      final space = grower.high - grower.width;
      if (space <= 0) {
        i++;
      } else if (free > 0) {
        final take = math.min(left, math.min(space, free));
        grower.width += take;
        free -= take;
        fromFree += take;
        left -= take;
      } else if (j <= i) {
        break;
      } else if (before[j].width - before[j].low <= 0) {
        j--;
      } else {
        final donor = before[j];
        final take = math.min(left, math.min(space, donor.width - donor.low));
        grower.width += take;
        donor.width -= take;
        left -= take;
      }
    }
    spread(after, math.min(fromFree, afterRoom), grow: false);
    return delta - left;
  }

  void _moveOf(List<_MzChainLink> links, Object id, double delta) {
    final at = _ids.indexOf(id);
    if (at >= 0) _move(links, at, delta);
  }

  /// What the resize shows once the pointer has travelled [travel] pixels
  /// towards the end from where it started.
  MzColumnPreview update(double travel) {
    _applied += _move(_links, _at, travel - _applied);
    return _previewOf(_links);
  }

  MzColumnPreview _previewOf(List<_MzChainLink> links) {
    final widths = <Object, double>{};
    final minimized = <Object, bool>{};
    for (final k in links) {
      final id = _ids[k.index];
      final wasStrip = _stripsBefore.contains(id);
      if (k.strip) {
        minimized[id] = true;
        if (k.width > k.low + mzWidthEpsilon) widths[id] = k.width;
      } else {
        if (wasStrip) minimized[id] = false;
        if (wasStrip || (k.width - k.start).abs() >= mzWidthEpsilon) {
          widths[id] = math.max(k.min, k.width);
        }
      }
    }
    double? floor;
    if (_minBody case final minBody?) {
      final body =
          _body - links.fold<double>(0, (s, k) => s + k.width - k.start);
      floor = body < minBody - mzWidthEpsilon
          ? math.max(_minimizedExtent, body)
          : double.infinity;
    }
    return MzColumnPreview(
      widths: widths,
      minimized: minimized,
      bodyFloor: floor,
    );
  }

  Map<Object, double> _settleMovesOf(List<_MzChainLink> links) => {
    for (final k in links)
      if (k.strip && k.width > k.low + mzWidthEpsilon)
        _ids[k.index]:
            (k.width < (k.low + k.min) / 2 ? k.low : k.min) - k.width,
  };

  /// Where the resize ends from where it is now, settling columns left
  /// between their strip and minimum to the nearer one.
  ({
    Map<Object, double> widths,
    List<Object> stripped,
    List<Object> opened,
    double? floor,
    Map<Object, double> moves,
  })
  end({Map<Object, double>? moves}) {
    final first = moves ?? _settleMovesOf(_links);
    final links = [for (final k in _links) k.copy()];
    var next = first;
    for (var round = 0; round < 3 && next.isNotEmpty; round++) {
      for (final MapEntry(key: id, value: distance) in next.entries) {
        _moveOf(links, id, distance);
      }
      next = _settleMovesOf(links);
    }
    final preview = _previewOf(links);
    return (
      widths: {
        for (final MapEntry(:key, :value) in preview.widths.entries)
          if (preview.minimized[key] != true) key: value,
      },
      stripped: [
        for (final k in links)
          if (k.strip && !_stripsBefore.contains(_ids[k.index])) _ids[k.index],
      ],
      opened: [
        for (final k in links)
          if (!k.strip && _appMinimized[_ids[k.index]]!) _ids[k.index],
      ],
      floor: _minBody == null
          ? _floor
          : (preview.bodyFloor?.isFinite ?? false)
          ? preview.bodyFloor
          : null,
      moves: first,
    );
  }

  /// Starts animating [moves] (an [end]'s) from where the resize is now.
  void settle(Map<Object, double> moves) {
    _settleMoves = moves;
    _settleMoved = {for (final id in moves.keys) id: 0.0};
  }

  /// What the settle shows at [t] of the way (eased, 0 to 1).
  MzColumnPreview settleAt(double t) {
    for (final MapEntry(key: id, value: distance) in _settleMoves.entries) {
      final step = distance * t - _settleMoved[id]!;
      _settleMoved[id] = distance * t;
      if (step != 0) _moveOf(_links, id, step);
    }
    return _previewOf(_links);
  }
}
