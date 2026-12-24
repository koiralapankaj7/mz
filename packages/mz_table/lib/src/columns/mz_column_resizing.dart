/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSemanticsAnnotation;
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
import 'package:mz_table/src/rows/mz_drag_report.dart';
import 'package:mz_table/src/scrolling/mz_table_horizontal_scroll.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart';

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;

// ============================================================================
// Column resizing: a handle at each column's trailing edge in the header,
// dragged to resize, double-tapped to fit; Alt+Left and Alt+Right.
// ============================================================================

/// Strategy controlling how resizing one column affects neighboring columns
/// ([MzColumnResizing.behavior]).
enum MzResizeBehavior {
  /// Resizes only the dragged column, leaving all other columns unchanged.
  normal,

  /// Transfers width directly between the resized column and the immediately
  /// following resizable sibling so subsequent columns stay in place.
  pushAndPull,

  /// Propagates width changes across all resizable siblings in the same
  /// innermost column group and pinned section.
  ///
  /// Dragging toward the end grows columns before the handle (nearest first, up
  /// to each column's maximum) while shrinking columns after the handle
  /// (nearest first, down to each column's minimum). Dragging toward the start
  /// reverses the transfer. When no sibling follows the handle, only preceding
  /// columns change.
  cascade,

  /// Propagates width changes across every resizable column on the same pinned
  /// side (or body), ignoring group boundaries, and allows eligible columns to
  /// collapse into minimized strips.
  ///
  /// Columns whose [MzColumn.actions] contain [MzColumnAction.minimize] shrink
  /// past their minimum down to their minimized strip width when
  /// [MzColumnHiding.onChanged] is configured, and remain draggable from their
  /// strip edge. A pinned side can grow into the body down to
  /// [MzPinBudget.minBody] (or into a collapsed body strip under
  /// [MzPinBudget.collapsibleBody]). Columns left between their strip width
  /// and minimum settle to the nearer bound at drag end, reporting resulting
  /// [MzColumnMinimizeChange] events alongside [MzColumnResizeEnd].
  chain,
}

/// Region along which a column's resize grab handle is interactive
/// ([MzColumnResizing.vicinity]).
enum MzResizeVicinity {
  /// Restricts the resize grab zone to the trailing edge of the column's header
  /// cell.
  header,

  /// Extends the resize grab zone down the full height of the column's trailing
  /// edge across both header and rows.
  ///
  /// Pointer devices (mouse/stylus) can grab the handle anywhere along the
  /// column, whereas touch input only activates in the header so vertical
  /// swipes on rows continue to scroll.
  column,
}

/// Configuration for interactive column resizing on an [MzTable] or
/// [MzSliverTable].
///
/// Places a resize grab zone along the trailing edge of each resizable column
/// (controlled by [vicinity]) supporting pointer dragging, double-tap
/// auto-fitting ([fitOnDoubleTap]), keyboard stepping via Alt+Left and
/// Alt+Right by [keyboardStep], and screen-reader increase/decrease actions on
/// header cells.
///
/// The application owns column widths ([MzColumn.width]). While a drag is
/// active, the table previews the updated widths without rebuilding rows and
/// reports each phase to [onResize]. The application commits the result by
/// rebuilding with updated columns (for example with
/// [MzColumnResizeEnd.applyTo]); unapplied resizes snap back when the drag
/// ends. A column is resizable when its width is [MzColumnWidth.resizable] or
/// [MzColumnWidth.fit] and [canResize] (or [MzColumnAction.resize]) permits it.
///
/// ```dart
/// MzTable(
///   delegate: delegate,
///   columns: columns,
///   columnResizing: MzColumnResizing(
///     behavior: MzResizeBehavior.pushAndPull,
///     onResize: (event) {
///       if (event case MzColumnResizeEnd(cancelled: false)) {
///         setState(() {
///           columns = event.applyTo(columns);
///         });
///       }
///     },
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzSliverTable.columnResizing], where this configuration is supplied.
///  * [MzColumnResizeEvent], the event hierarchy delivered to [onResize].
///  * [MzColumnResizeThemeData], which configures handle widths and indicators.
@immutable
class MzColumnResizing with Diagnosticable {
  /// Creates an [MzColumnResizing] configuration reporting events to
  /// [onResize].
  ///
  /// The [keyboardStep] argument must be finite and greater than `0`.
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

  /// Callback called for each phase of a user-initiated column resize.
  ///
  /// Handle drags emit [MzColumnResizeStart], zero or more
  /// [MzColumnResizeUpdate] events, and a final [MzColumnResizeEnd]. Keyboard,
  /// screen-reader, auto-fit, and strip-restore resizes emit a single
  /// [MzColumnResizeEnd]. Programmatic width changes are not reported. Not
  /// compared by [operator ==].
  ///
  /// A drag whose column, resizing or table goes away is reported as a
  /// canceled [MzColumnResizeEnd] after the frame that took it. As with
  /// [Draggable.onDraggableCanceled], the callback may therefore need to check
  /// [State.mounted].
  final ValueChanged<MzColumnResizeEvent> onResize;

  /// The neighbor-sharing resize behavior override.
  ///
  /// When `null`, inherits [MzColumnResizeThemeData.behavior] from [theme]
  /// (defaulting to [MzResizeBehavior.normal]).
  final MzResizeBehavior? behavior;

  /// The resize grab-zone extent override.
  ///
  /// When `null`, inherits [MzColumnResizeThemeData.vicinity] from [theme]
  /// (defaulting to [MzResizeVicinity.column]).
  final MzResizeVicinity? vicinity;

  /// The resolved [MzResizeBehavior] taking [behavior] over
  /// [MzColumnResizeThemeData.behavior].
  @internal
  MzResizeBehavior get resolvedBehavior => behavior ?? theme.behavior;

  /// The resolved [MzResizeVicinity] taking [vicinity] over
  /// [MzColumnResizeThemeData.vicinity].
  @internal
  MzResizeVicinity get resolvedVicinity => vicinity ?? theme.vicinity;

  /// Predicate that determines whether a column with a resizable or fit width
  /// exposes a resize handle.
  ///
  /// When `null`, checks whether [MzColumn.actions] contains
  /// [MzColumnAction.resize].
  final bool Function(MzColumn column)? canResize;

  /// Whether double-tapping a resize handle auto-fits the column to its
  /// measured content.
  ///
  /// Measures the column header, visible data rows, and any rows returned by
  /// [MzTableDelegate.fitRows]. Defaults to `true`.
  final bool fitOnDoubleTap;

  /// The logical-pixel increment applied per Alt+Left/Alt+Right key press or
  /// screen-reader step.
  ///
  /// The keys resize the focused cell's column. A table without
  /// [MzSliverTable.navigation] has no focused cell: it is a Tab stop while one
  /// of its columns can be resized, and the keys resize the column whose header
  /// was pressed last, or the first that can be resized while that one cannot.
  ///
  /// Must be finite and greater than `0`. Defaults to `16`.
  final double keyboardStep;

  /// Visual and default interaction settings for resize handles and indicators.
  ///
  /// Defaults to `const MzColumnResizeThemeData()`.
  final MzColumnResizeThemeData theme;

  /// Returns whether [column] can be resized interactively.
  ///
  /// Requires [MzColumn.width] to be [MzResizableColumnWidth] or
  /// [MzFitColumnWidth], and [canResize] (or [MzColumnAction.resize] when
  /// [canResize] is `null`) to return `true`.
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

/// Trigger that initiated a completed column resize
/// ([MzColumnResizeEnd.reason]).
enum MzColumnResizeReason {
  /// Triggered by dragging a column resize handle.
  drag,

  /// Triggered by Alt+Left or Alt+Right keyboard shortcuts.
  keyboard,

  /// Triggered by a screen reader's increase or decrease semantic action.
  semantics,

  /// Triggered by double-tapping a resize handle or choosing an auto-fit menu
  /// action.
  fit,

  /// Triggered by restoring a collapsed body or budget-minimized strip, causing
  /// neighboring pinned columns to yield width.
  restore,
}

/// Base class for lifecycle events reported to [MzColumnResizing.onResize].
///
/// Built-in subclasses are [MzColumnResizeStart], [MzColumnResizeUpdate], and
/// [MzColumnResizeEnd]. Because a single drag can affect multiple columns
/// (under [MzResizeBehavior.pushAndPull], [MzResizeBehavior.cascade], or
/// [MzResizeBehavior.chain]), [widths] maps every affected column id to its
/// width. This class is intentionally open (not `sealed`), matching
/// [ScrollNotification].
@immutable
abstract class MzColumnResizeEvent {
  /// Creates an [MzColumnResizeEvent] for the resize of [columnId].
  const MzColumnResizeEvent({
    required this.columnId,
    required this.widths,
    this.leadingPinnedExtent = 0,
    this.trailingPinnedExtent = 0,
    this.position,
  });

  /// The identifier of the column whose edge was grabbed or targeted.
  final Object columnId;

  /// Unmodifiable map of affected column ids to their logical-pixel widths.
  ///
  /// For [MzColumnResizeStart], contains every visible column's starting width
  /// so applications can snapshot widths for undo. For updates and ends,
  /// contains only the columns whose widths changed.
  final Map<Object, double> widths;

  /// The current total width of the leading pinned area in logical pixels.
  ///
  /// Defaults to `0`.
  final double leadingPinnedExtent;

  /// The current total width of the trailing pinned area in logical pixels.
  ///
  /// Defaults to `0`.
  final double trailingPinnedExtent;

  /// The pointer's global position during a drag, or `null` for keyboard,
  /// semantics, fit, or restore resizes.
  final Offset? position;
}

/// Event emitted when the user begins dragging a column's resize handle.
///
/// The [widths] map holds every visible column's initial width so the
/// application can record an undo snapshot.
class MzColumnResizeStart extends MzColumnResizeEvent {
  /// Creates an [MzColumnResizeStart] event.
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

/// Event emitted for each step of a column resize drag with the live preview
/// [widths].
class MzColumnResizeUpdate extends MzColumnResizeEvent {
  /// Creates an [MzColumnResizeUpdate] event.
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

/// Event emitted when a resize finishes, either at drag end/cancellation or as
/// the sole event for a keyboard, semantics, fit, or restore resize.
class MzColumnResizeEnd extends MzColumnResizeEvent {
  /// Creates an [MzColumnResizeEnd] event.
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

  /// The user action that caused this resize.
  final MzColumnResizeReason reason;

  /// Whether the resize drag was canceled (for example, pointer cancellation or
  /// Escape key press) rather than committed.
  ///
  /// Defaults to `false`.
  final bool cancelled;

  /// The resulting scrolling body width floor below [MzPinBudget.minBody] after
  /// a chained resize under [MzPinBudget.collapsibleBody], or `null` when no
  /// floor applies.
  ///
  /// Applications using [MzPinBudget.collapsibleBody] persist this value into
  /// [MzPinBudget.bodyFloor] to preserve the collapsed body width.
  final double? bodyFloor;

  /// Returns a new column tree with [widths] applied to matching leaves.
  ///
  /// This is a pure transformation that preserves column groups and unaffected
  /// nodes. Matching [MzResizableColumnWidth] columns keep their bounds,
  /// matching [MzFitColumnWidth] columns become [MzColumnWidth.resizable] with
  /// the fit column's bounds, and any other column width in [widths] becomes
  /// [MzColumnWidth.fixed].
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

// Whether column's width spec is resizable or fit.
bool _resizableWidth(MzColumn column) => switch (column.width) {
  MzResizableColumnWidth() || MzFitColumnWidth() => true,
  _ => false,
};

// (minExtent, maxExtent) resize bounds for column.
(double, double) _resizeBoundsOf(MzColumn column) => switch (column.width) {
  MzResizableColumnWidth(:final minExtent, :final maxExtent) ||
  MzFitColumnWidth(
    :final minExtent,
    :final maxExtent,
  ) => (minExtent, maxExtent),
  _ => (0, double.infinity),
};

/// Returns the `(before, after)` lists of resizable sibling columns in [shown]
/// participating in a resize of [id] (same innermost group and pinned side,
/// excluding minimized columns, ordered nearest-first).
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

/// Computes the map of changed column widths resulting from moving the trailing
/// edge of `chain.before.first` by [delta] logical pixels from [start] under
/// [behavior].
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

/// State mixin on [MzSliverTable] that manages column resize drags, keyboard
/// and semantics stepping, auto-fit operations, and chained settle animations.
@internal
mixin MzColumnResizeSession on MzColumnStripSession, TickerProvider {
  /// Returns the measured content width of [column] across visible rows and
  /// [MzTableDelegate.fitRows].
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
  }) =>
      (reason == .drag ? _resizeReport?.send : columnResizing?.onResize)?.call(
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

  // Duration of the chained-resize settle animation.
  static const Duration _kSettleDuration = Duration(milliseconds: 160);

  // Lazily created settle animation controller, disposed in dispose().
  AnimationController? _settle;

  // Currently settling chain and its last emitted preview.
  MzResizeChain? _settling;
  MzColumnPreview? _settled;

  /// Animates [chain]'s settle [moves] over 160 ms before clearing the drag
  /// preview, or clears the preview immediately when [chain] is `null` or
  /// [moves] is empty.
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

  // Stops any active settle animation without clearing the preview.
  void _stopSettle() {
    _settle?.stop();
    _settling = _settled = null;
  }

  // Currently dragged column id (drives the active resize handle indicator).
  final ValueNotifier<Object?> _resizing = ValueNotifier(null);
  MzDragReport<MzColumnResizeEvent>? _resizeReport;

  // Starting widths and sibling id chain captured when a resize begins.
  Map<Object, double>? _resizeFrom;
  late ({List<Object> before, List<Object> after}) _resizeChain;

  // Resolves current visible resizable MzColumn entries for ids; empty if head
  // is gone.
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
    final next = columnResizing;
    final behaviorChanged =
        next == null ||
        next.resolvedBehavior != oldWidget.columnResizing?.resolvedBehavior;
    if (_settling != null &&
        (behaviorChanged ||
            !_settling!.columnIds.every(columnPlan.leavesById.containsKey))) {
      _stopSettle();
      columnPreview.value = null;
    }
    if (_resizing.value != null) {
      behaviorChanged ? cancelResize() : reconcileResize();
    }
  }

  /// Cancels an active resize drag if `columnResizing` was removed or the
  /// resized column is no longer shown in [columnPlan] (removed, hidden, or
  /// collapsed inside a column group) or no longer resizable.
  @internal
  void reconcileResize() {
    if (_resizing.value case final id?) {
      final next = columnResizing;
      final byId = columnPlan.leavesById;
      final col = byId[id];
      if (next == null ||
          col == null ||
          !next.resizes(col) ||
          (_chain != null && !_chain!.columnIds.every(byId.containsKey))) {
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

  /// The render object backing the table's rows sliver, or `null`.
  @protected
  RenderObject? get rowsRender;

  /// Builds the resize-handle overlay widget for the table, or returns `null`
  /// when column resizing is disabled.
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

  /// Keys for horizontal scrollbar strips whose pointer hits take precedence
  /// over resize grab zones.
  @protected
  List<GlobalKey> get scrollbarKeys;

  // Returns whether a pointer press at global position should yield to a
  // scrollbar or an interactive row element under the resize grab zone.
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

  /// Wraps [column]'s header cell [child] with semantic width values and
  /// increase/decrease resize actions when [column] is resizable.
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
    final dir = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final val = say(0);
    final inc = say(step);
    final dec = say(-step);
    final label = strings.resizeColumn(column.labelOr(strings.untitledColumn));
    final onInc = stepBy(step);
    final onDec = stepBy(-step);
    final resolver = MzTableSemantics.maybeOf(context);
    final scopeId = MzTableSemantics.scopeIdOf(context);
    return MzSemanticsAnnotation<MzTableSemanticTarget>(
      resolver: resolver,
      target: MzTableHeaderResizeTarget(scopeId: scopeId, columnId: column.id),
      baseSignature: (val, inc, dec, label, dir),
      textDirection: dir,
      describeBase: (config) {
        if (val != null) config.value = val;
        if (inc != null) config.increasedValue = inc;
        if (dec != null) config.decreasedValue = dec;
        config
          ..label = label
          ..textDirection = dir
          ..onIncrease = onInc
          ..onDecrease = onDec;
      },
      child: child,
    );
  }

  /// Keyboard action handling [MzResizeColumnIntent] on the cursor column.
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

  /// The column id currently holding the keyboard cursor, or `null`.
  @protected
  Object? get cursorColumn;

  // Initializes resize state for column id at viewport width.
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

  // Remaining pinned growth budget for a minimizeFirst pin budget.
  double _resizeRoom = double.infinity;

  // Active chained resize solver when MzResizeBehavior.chain is in effect.
  MzResizeChain? _chain;

  // Builds the preview snapshot after horizontal pointer travel.
  MzColumnPreview _resizePreview(double travel) =>
      _chain?.update(travel) ?? MzColumnPreview(widths: _resized(travel));

  // Computes changed widths for non-chain behaviors after travel.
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

  // Incremental cascade widths and cumulative edge travel.
  Map<Object, double>? _cascaded;
  double _cascadeTravel = 0;

  void _resizeStart(Object id, Offset position, double width) {
    if (!_beginResize(id, width)) return;
    _resizePosition = position;
    _resizing.value = id;
    _resizeReport = MzDragReport(
      callback: () => columnResizing?.onResize,
      gone: () {
        if (mounted && isResizingColumn) return null;
        final s = columnPlan.solve(_resizeWidth);
        return MzColumnResizeEnd(
          columnId: id,
          widths: const {},
          reason: .drag,
          cancelled: true,
          leadingPinnedExtent: s.leadingPinnedWidth,
          trailingPinnedExtent: s.trailingPinnedWidth,
          position: _resizePosition,
          bodyFloor: columnPlan.bodyFloor,
        );
      },
    );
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
      return _resizeEnd(true);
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
        if (_chain == null) return _resizeEnd(true);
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

  /// Cancels an active resize drag as the table builds (when `columnResizing`
  /// or the column is removed mid-drag); its [MzDragReport] tells the app once
  /// the frame is over.
  void cancelResize() {
    if (_resizing.value == null) return;
    _resizing.value = null;
    _resizeFrom = null;
    _chain = null;
    columnPreview.value = null;
  }

  @override
  bool get isResizingColumn => _resizing.value != null;

  /// Cancels an active resize drag via Escape (reporting `cancelled: true`)
  /// and returns whether a drag was active.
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

  // Reports a single-step resize (keyboard, semantics, or fit) as an end event.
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

  /// Shares the table's width among the shown resizable columns for the user
  /// (the column menu's "Size columns to fit"), keeping their proportions
  /// within their bounds: the columns a bound clamps keep it and the rest share
  /// what is left (as in the 1.x table).
  ///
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

  // Visible non-minimized columns eligible for user resizing.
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

  // Reports all widths differing from now as a single MzColumnResizeReason.fit.
  void _reportAll(Map<Object, double> widths, Map<Object, double> now) {
    final changed = {
      for (final MapEntry(:key, :value) in widths.entries)
        if (((now[key] ?? -1) - value).abs() >= mzWidthEpsilon) key: value,
    };
    if (changed.isNotEmpty) _reportResize(changed.keys.first, changed, .fit);
  }

  // Clamped content-fitted width for column.
  double _fitWidthOf(MzColumn column) {
    final (min, max) = _resizeBoundsOf(column);
    final padding = switch (column.width) {
      MzFitColumnWidth(:final padding) => padding,
      _ => 0.0,
    };
    return (contentWidthOf(column) + padding).clamp(min, max);
  }
}

/// Visual styling and default interaction settings for column resize handles
/// ([MzColumnResizing.theme]).
///
/// See also:
///
///  * [MzColumnResizing], which attaches this theme data to a table.
@immutable
class MzColumnResizeThemeData with Diagnosticable {
  /// Creates an [MzColumnResizeThemeData].
  ///
  /// Both [handleWidth] and [touchHandleWidth] must be finite and non-negative.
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

  /// The default [MzResizeBehavior] used when [MzColumnResizing.behavior] is
  /// `null`.
  ///
  /// Defaults to [MzResizeBehavior.normal].
  final MzResizeBehavior behavior;

  /// The default [MzResizeVicinity] used when [MzColumnResizing.vicinity] is
  /// `null`.
  ///
  /// Defaults to [MzResizeVicinity.column].
  final MzResizeVicinity vicinity;

  /// The logical-pixel width of the pointer grab zone inside each resizable
  /// column's trailing edge.
  ///
  /// Must be finite and non-negative. Defaults to `12`.
  final double handleWidth;

  /// The logical-pixel width of the touch grab zone inside each resizable
  /// column's trailing edge in the header.
  ///
  /// Header hit testing uses the larger of [handleWidth] and
  /// [touchHandleWidth]. Must be finite and non-negative. Defaults to `24`
  /// (the minimum target size in WCAG 2.5.8).
  final double touchHandleWidth;

  /// Border line painted along the column's trailing edge while a pointer
  /// hovers over its grab zone or drags it.
  ///
  /// When `null`, draws a `2` px line in the table's primary color. Supplying
  /// [BorderSide.none] hides the indicator while keeping the resize cursor.
  final BorderSide? hoverIndicator;

  /// Full-height guide line painted down the table at the resized column's edge
  /// during an active drag.
  ///
  /// When `null`, no full-height guide line is drawn.
  final BorderSide? indicator;

  /// Returns a copy of this [MzColumnResizeThemeData] with the specified fields
  /// replaced.
  ///
  /// Pass `null` explicitly for [hoverIndicator] or [indicator] to clear them;
  /// omit them to preserve the existing values.
  MzColumnResizeThemeData copyWith({
    MzResizeBehavior? behavior,
    MzResizeVicinity? vicinity,
    double? handleWidth,
    double? touchHandleWidth,
    Object? hoverIndicator = _unset,
    Object? indicator = _unset,
  }) => MzColumnResizeThemeData(
    behavior: behavior ?? this.behavior,
    vicinity: vicinity ?? this.vicinity,
    handleWidth: handleWidth ?? this.handleWidth,
    touchHandleWidth: touchHandleWidth ?? this.touchHandleWidth,
    hoverIndicator: _opt(hoverIndicator, this.hoverIndicator),
    indicator: _opt(indicator, this.indicator),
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

// Mutable per-column link state during a chained resize drag.
class _MzChainLink {
  _MzChainLink(
    this.index,
    this.min,
    this.high,
    this.low,
    this.start, {
    this.startedStrip = false,
  }) : width = start;

  final int index;
  final double min;
  final double high;
  final double low;
  final double start;
  final bool startedStrip;
  double width;

  bool get strip => low < min
      ? width < min - mzWidthEpsilon
      : startedStrip && (width - start).abs() < mzWidthEpsilon;

  _MzChainLink copy() =>
      _MzChainLink(index, min, high, low, start, startedStrip: startedStrip)
        ..width = width;
}

/// Stateful solver for an active chained resize ([MzResizeBehavior.chain])
/// along one column's trailing edge.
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

  /// Creates an [MzResizeChain] anchored at column [id] in [plan] and
  /// [solution], or returns `null` if [id] is not resizable.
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
      final stripStart = isStrip(other);
      final start = stripStart
          ? plan.previewWidthOf(other) ?? extent
          : solution.widthById[other] ?? min;
      final low = stripStart
          ? math.min(start, extent)
          : (strips && column.can(.minimize) ? math.min(extent, min) : min);
      links.add(
        _MzChainLink(
          ids.length,
          min,
          max,
          low,
          start,
          startedStrip: stripStart,
        ),
      );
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

  /// The column ids participating in this chain.
  List<Object> get columnIds => _ids;

  double _move(List<_MzChainLink> links, int at, double delta) {
    if (!delta.isFinite || delta == 0) return 0;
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

  /// Advances the chain to cumulative horizontal [travel] and returns the
  /// updated [MzColumnPreview].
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

  /// Computes the settled final widths, minimized/opened column lists, body
  /// floor, and settle animation [moves].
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

  /// Begins animating settle [moves] from the chain's current state.
  void settle(Map<Object, double> moves) {
    _settleMoves = moves;
    _settleMoved = {for (final id in moves.keys) id: 0.0};
  }

  /// Advances the settle animation to eased fraction [t] in `[0.0, 1.0]` and
  /// returns the resulting [MzColumnPreview].
  MzColumnPreview settleAt(double t) {
    for (final MapEntry(key: id, value: distance) in _settleMoves.entries) {
      final step = distance * t - _settleMoved[id]!;
      _settleMoved[id] = distance * t;
      if (step != 0) _moveOf(_links, id, step);
    }
    return _previewOf(_links);
  }
}
