/// @docImport 'package:mz_slivers/mz_slivers.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart'
    show MzColumnMenuDetails;
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';

/// Internal bridge implemented by a mounted table state to serve an attached
/// [MzTableController].
@internal
abstract interface class MzTableViewClient {
  /// Where the table is in the app: above all that it builds.
  BuildContext get context;

  /// Scrolls the cell at [row] and [columnId] into view.
  Future<void> revealCell(
    int row,
    Object columnId, {
    Duration duration,
    Curve curve,
    double? alignment,
  });

  /// Scrolls the header cell of [columnId] horizontally into view without
  /// changing vertical scroll position.
  void revealHeaderCell(Object columnId);

  /// Whether a fill-handle, column-resize, or column-reorder drag is active.
  bool get hasActiveDrag;

  /// Cancels any active fill-handle, column-resize, or column-reorder drag and
  /// returns whether a drag was active.
  bool cancelActiveDrag();

  /// The first and last visible data row indices, or `null` when no data row is
  /// visible.
  ({int first, int last})? get rowsInView;

  /// The index of the data row at the top of the viewport below pinned headers
  /// and sticky group rows, or `null` when none is visible.
  int? get rowAtTop;

  /// The table's rows.
  MzTableDelegate get delegate;

  /// The horizontal [ScrollPosition] of the scrollable body area.
  ScrollPosition get horizontalPosition;

  /// Returns the global [Rect] of the cell at [row] and [column] while visible,
  /// or `null` if not currently laid out.
  ///
  /// When [clipped] is `true`, the rectangle is clipped to the visible viewport
  /// area; when `false`, the full cell bounds are returned.
  Rect? cellRect(int row, Object column, {bool clipped = true});

  /// Commits the active open editor draft and returns any validation error
  /// message that blocked the commit, or `null` on success.
  String? commitOpenEdit();

  /// Returns the current [MzColumnMenuDetails] for column [id] anchored at
  /// global [position], or `null` if the column has no menu.
  MzColumnMenuDetails? columnMenuOf(Object id, Offset position);

  /// Keeps what this table shows of rows by the keys that [newKeyOf] gives for
  /// those before ([MzTableController.rekeyRows]).
  void rekeyRows(MzRowKeyChange newKeyOf);

  /// The active [MzColumnPlan] resolved by this table, or `null` before the
  /// first plan is computed or after disposal.
  MzColumnPlan? get activeColumnPlan;
}

/// Controller for table-owned view state shared with surrounding widgets.
///
/// Exposes the keyboard [cursor], cell selection [range], active editor
/// [draft], and per-column [filterDraft] text controllers, along with
/// imperative actions such as [revealCell] and [endEdit].
///
/// Passing an [MzTableController] to [MzTable.controller] or
/// [MzSliverTable.controller] is optional; when omitted, the table creates and
/// disposes its own controller internally (or adopts one from an enclosing
/// [MzDefaultTableController]). Mutating [cursor], [range], or filter drafts
/// programmatically updates the table without firing user-interaction
/// callbacks.
///
/// An [MzTableController] created by application code must be disposed with
/// [dispose] when no longer needed.
///
/// ```dart
/// final controller = MzTableController();
///
/// // Scroll row 42, column 'status' into view:
/// await controller.revealCell(42, 'status');
/// ```
///
/// See also:
///
///  * [MzDefaultTableController], which shares a controller with descendant
///    tables via an [InheritedWidget].
///  * [MzTable.controller] and [MzSliverTable.controller], where this
///    controller is attached.
class MzTableController {
  /// Creates an [MzTableController] with an empty [cursor], [range], and
  /// [draft].
  MzTableController();

  bool _disposed = false;

  /// Whether [dispose] has been called on this controller.
  ///
  /// Once `true`, accessing [range], [draft], or [filterDraft] throws a
  /// [StateError], and imperative methods such as [revealCell] and [endEdit]
  /// become no-ops. Calling [dispose] again after [isDisposed] is `true` is
  /// idempotent.
  bool get isDisposed => _disposed;

  void _ensureActive() {
    if (_disposed) throw StateError('MzTableController is disposed.');
  }

  /// The keyboard focus cursor tracking the focused cell or row.
  final MzCellCursor cursor = MzCellCursor();

  MzCellRangeController? _range;

  /// The controller holding selected cell ranges and whole-column selections.
  ///
  /// Created lazily on first access.
  MzCellRangeController get range {
    _ensureActive();
    return _range ??= MzCellRangeController();
  }

  /// The [range] controller if already allocated, or `null` otherwise.
  @internal
  MzCellRangeController? get existingRange => _range;

  MzEditDraft? _draft;

  /// The draft state of the currently open inline cell editor.
  ///
  /// Created lazily on first access.
  MzEditDraft get draft {
    _ensureActive();
    return _draft ??= MzEditDraft();
  }

  /// The [draft] holder if already allocated, or `null` otherwise.
  @internal
  MzEditDraft? get existingDraft => _draft;

  Map<Object, MzFilterDraft>? _filterDrafts;

  /// Returns the [TextEditingController] holding the filter input text for
  /// column [columnId].
  ///
  /// A controller is created on first request per [columnId] and retained for
  /// the lifetime of this [MzTableController] until [dispose] is called, so
  /// temporarily hidden or rebuilt filter boxes preserve their text. Updating
  /// the returned controller programmatically does not fire filter change
  /// callbacks.
  TextEditingController filterDraft(Object columnId) => filterDraftOf(columnId);

  /// Returns the internal [MzFilterDraft] for column [columnId], creating it if
  /// needed.
  @internal
  MzFilterDraft filterDraftOf(Object columnId) {
    _ensureActive();
    return (_filterDrafts ??= {}).putIfAbsent(columnId, MzFilterDraft.new);
  }

  /// Returns the existing [MzFilterDraft] for column [columnId], or `null` if
  /// none has been created.
  @internal
  MzFilterDraft? madeFilterDraft(Object columnId) => _filterDrafts?[columnId];

  /// Disposes and removes filter drafts for columns rejected by [keeps].
  @internal
  void dropFilterDrafts(bool Function(Object columnId) keeps) {
    _filterDrafts?.removeWhere((id, draft) {
      if (keeps(id)) return false;
      draft.dispose();
      return true;
    });
  }

  /// Drops unreported debounced filter drafts when the filter row hides on a
  /// live table so reopening the filter row reflects the active filter values.
  @internal
  void dropPendingFilterDrafts() {
    final drafts = _filterDrafts;
    if (drafts == null) return;
    for (final draft in drafts.values) {
      if (draft.waiting) {
        draft
          ..stopWaiting()
          ..dropUnreported();
      }
    }
  }

  /// Called by an attached table whenever its row set is rebuilt so subclasses
  /// can reconcile row-keyed transient view state.
  ///
  /// [rowGone] returns `true` when the row identified by a [MzTableVicinity] is
  /// no longer present in the delegate (resolved by key when keyed, or by index
  /// bounds otherwise). Intended to be called by attached tables rather than
  /// directly by applications.
  @mustCallSuper
  void didChangeRows(bool Function(MzTableVicinity cell) rowGone) {}

  /// Follows rows that go on under other keys: [newKeyOf] returns the key a row
  /// has from now on for the one it had, which is the same for most.
  ///
  /// Call it before a table builds with the new keys
  /// ([MzTableDelegate.rowKey]), as when a server has given a new row its key.
  /// The [cursor], the open editor with what was typed into it and where the
  /// caret is, the cell [range]s and a row that is being dragged stay on their
  /// rows then. To a table that is not told, a row with another key is another
  /// row, and the one before is gone.
  ///
  /// The widgets of the row itself are made anew, as for every widget that gets
  /// another [Key]. What they are to keep belongs outside of them.
  ///
  /// ```dart
  /// setState(() {
  ///   orders[index] = created;
  ///   controller.rekeyRows((key) => key == draft.id ? created.id : key);
  /// });
  /// ```
  @mustCallSuper
  void rekeyRows(Object Function(Object key) newKeyOf) {
    if (_disposed) return;
    Object? keyOf(Object? key) => key == null ? null : newKeyOf(key);
    cursor.rekey(keyOf);
    _range?.rekey(keyOf);
    _draft?.rekey(keyOf);
    for (final client in _clients) {
      client.rekeyRows(keyOf);
    }
  }

  final List<MzTableViewClient> _clients = [];

  /// Whether at least one table is currently attached to this controller.
  bool get hasClients => _clients.isNotEmpty;

  /// The active [MzColumnPlan] of the attached table, or `null` when detached,
  /// disposed, or before the table computes its first column plan.
  ///
  /// When multiple tables are briefly attached (for example during an
  /// [AnimatedSwitcher] transition), returns the most recently attached
  /// table's plan.
  MzColumnPlan? get columnPlan {
    if (_disposed) return null;
    for (var i = _clients.length - 1; i >= 0; i--) {
      if (_clients[i].activeColumnPlan case final plan?) return plan;
    }
    return null;
  }

  /// The single attached [MzTableViewClient], or `null` when detached.
  ///
  /// Throws a [StateError] if more than one table is attached.
  @internal
  MzTableViewClient? get client => _clients.isEmpty ? null : _clients.single;

  /// Attaches [client] to this controller.
  @internal
  void attach(MzTableViewClient client) {
    assert(!_clients.contains(client), 'Attached twice.');
    _clients.add(client);
  }

  /// Detaches [client] from this controller.
  @internal
  void detach(MzTableViewClient client) {
    assert(_clients.contains(client), 'Not attached.');
    _clients.remove(client);
    // What the user made on its rows is the next table's.
    if (cursor.of == client) cursor.of = null;
    if (_range?.of == client) _range!.of = null;
  }

  /// Scrolls the cell at [row] and [columnId] into view on every attached
  /// table.
  ///
  /// Vertical scrolling runs before horizontal scrolling. When [alignment] is
  /// non-null (`0.0` for the top edge below pinned rows and header, `1.0` for
  /// the bottom edge), the row aligns to that viewport fraction as in
  /// [MzSliver]; when `null`, the table scrolls the minimum distance needed to
  /// reveal the cell.
  ///
  /// [duration] defaults to [Duration.zero] (immediate jump) and [curve]
  /// defaults to [Curves.ease].
  Future<void> revealCell(
    int row,
    Object columnId, {
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
    double? alignment,
  }) => _disposed
      ? Future<void>.value()
      : Future.wait<void>([
          for (final client in List.of(_clients))
            if (_clients.contains(client))
              client.revealCell(
                row,
                columnId,
                duration: duration,
                curve: curve,
                alignment: alignment,
              ),
        ]);

  /// Commits or cancels the currently open cell edit and returns whether the
  /// edit closed.
  ///
  /// When [cancel] is `false` (the default), each attached table commits the
  /// open editor's [draft] as if the user pressed Enter, reporting an
  /// [MzCellEditEnd] with [MzCellEditEndReason.enter]. If validation rejects
  /// the value, the editor remains open and this method returns `false`.
  ///
  /// When [cancel] is `true`, the edit closes without reporting a commit
  /// callback and returns `true`. Also returns `true` when no edit is open.
  bool endEdit({bool cancel = false}) {
    if (_disposed) return true;
    if (!cancel) {
      final wasActive = cursor.value?.active ?? false;
      for (final client in List.of(_clients)) {
        if (!_clients.contains(client)) continue;
        if (client.commitOpenEdit() != null) return false;
        if (wasActive && !(cursor.value?.active ?? false)) return true;
      }
    }
    if (cursor.value case final at? when at.active) {
      cursor.value = at.copyWith(active: false);
    }
    return true;
  }

  /// Disposes [cursor], any lazily created [range] and [draft] controllers, and
  /// all created filter draft controllers.
  ///
  /// Must be called once when the controller is no longer needed. The
  /// controller must not be used after calling [dispose].
  @mustCallSuper
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    cursor.dispose();
    _range?.dispose();
    _draft?.dispose();
    _filterDrafts
      ?..values.forEach((d) => d.dispose())
      ..clear();
  }

  @override
  String toString() {
    final state = _disposed
        ? 'disposed'
        : '${hasClients ? 'attached' : 'detached'}, ${cursor.value}';
    return '${objectRuntimeType(this, 'MzTableController')}($state)';
  }
}

/// Provides a default [MzTableController] to descendant tables that display
/// [columnId] and do not specify their own [MzTable.controller].
///
/// The owner of [MzDefaultTableController] remains responsible for calling
/// [MzTableController.dispose]; descendant tables adopt [controller] without
/// disposing it. Supplying the same [controller] explicitly to a descendant
/// table is rejected by an assertion in debug mode. Setting [controller] to
/// `null` prevents descendants from inheriting an ancestor controller.
///
/// ```dart
/// MzDefaultTableController(
///   controller: controller,
///   columnId: 'timeline',
///   child: tableChild,
/// )
/// ```
///
/// See also:
///
///  * [MzTableController], the controller shared by this inherited widget.
///  * [MzTable.controller] and [MzSliverTable.controller], where a controller
///    can be supplied directly.
class MzDefaultTableController extends InheritedWidget {
  /// Creates an [MzDefaultTableController] that supplies [controller] to
  /// descendant tables (optionally restricted to tables containing [columnId]).
  const MzDefaultTableController({
    required this.controller,
    required super.child,
    this.columnId,
    super.key,
  });

  /// The [MzTableController] provided to matching descendant tables, or `null`
  /// to let descendants create their own controllers.
  final MzTableController? controller;

  /// Optional [MzColumn.id] that a descendant table must contain in order to
  /// inherit [controller].
  ///
  /// When `null`, every descendant table inherits [controller].
  final Object? columnId;

  /// Returns the [MzTableController] from the nearest enclosing
  /// [MzDefaultTableController] whose [columnId] is `null` or appears in
  /// [columns], or `null` if none matches.
  ///
  /// Registers [context] as a dependent of the enclosing
  /// [MzDefaultTableController] so it rebuilds when [controller] or [columnId]
  /// changes.
  static MzTableController? maybeOf(
    BuildContext context,
    List<MzColumnNode> columns,
  ) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<MzDefaultTableController>();
    if (scope == null) return null;
    return scope.columnId == null ||
            mzLeavesOf(columns).any((c) => c.id == scope.columnId)
        ? scope.controller
        : null;
  }

  @override
  bool updateShouldNotify(MzDefaultTableController oldWidget) =>
      !identical(controller, oldWidget.controller) ||
      columnId != oldWidget.columnId;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('controller', controller))
      ..add(DiagnosticsProperty('columnId', columnId));
  }
}
