/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart'
    show MzColumnMenuDetails;
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';

/// What a table that shows an [MzTableController] answers for it: scrolls
/// a cell into view, and says which rows show and where a cell is. The
/// table's State implements it and attaches itself, as a `ScrollPosition`
/// attaches to its `ScrollController` (`ScrollController.attach`) and
/// answers its metrics (`ScrollController.position`, read by Flutter's
/// `ScrollAction` for a page's size).
@internal
abstract interface class MzTableViewClient {
  /// Scrolls the cell at row [row] in column [columnId] into view.
  Future<void> revealCell(
    int row,
    Object columnId, {
    Duration duration,
    Curve curve,
    double? alignment,
  });

  /// Scrolls the header cell of [columnId] into view horizontally without
  /// moving the vertical scroll position.
  void revealHeaderCell(Object columnId);

  /// Whether a fill-handle, column-resize, or column-reorder drag is active.
  bool get hasActiveDrag;

  /// Cancels any active fill-handle, column-resize, or column-reorder drag
  /// (e.g. on Escape); returns whether a drag was active.
  bool cancelActiveDrag();

  /// The data rows that show, first and last, or null when none shows:
  /// the first is the first whose top shows (a row the view's top edge or
  /// the rows stuck there cut is left out, so focusing it scrolls
  /// nothing); the last may be partly shown, as in the 1.x table.
  ({int first, int last})? get rowsInView;

  /// The row at the top of the view, under the group rows stuck there
  /// (their section's row), or null when none shows.
  int? get rowAtTop;

  /// The body's horizontal position (the `ScrollPosition` a list's
  /// `ScrollAction` steps), which row focus's Left and Right scroll.
  ScrollPosition get horizontalPosition;

  /// The global rect of the cell of row [row] in column [column], while
  /// the row shows: the part in view, or with [clipped] false the whole
  /// cell.
  Rect? cellRect(int row, Object column, {bool clipped = true});

  /// Commits what the open editor holds (its draft), as Enter does;
  /// returns the message that refuses it, or null.
  String? commitOpenEdit();

  /// The details of column [id]'s menu at the global [position] as the
  /// features are now, or null when it has none: made again on every
  /// build of the open menu (A7).
  MzColumnMenuDetails? columnMenuOf(Object id, Offset position);
}

/// The screen state of a table that the widgets beside it share: its
/// keyboard [cursor], its cell [range], the editor's [draft] and the text
/// typed in its filter boxes ([filterDraft]).
///
/// Follows `TextEditingController`: optional, the table makes its own when
/// it is given none (as `TextField` does), and setting a value from code
/// reports nothing. Its holders are made when it is (eagerly) and never
/// point back at a table: the table clamps what they hold where it reads
/// them (R21). [revealCell] follows `ScrollController.animateTo`: it acts
/// on each table that shows this controller ([hasClients]), which attaches
/// itself as a `ScrollPosition` attaches to its `ScrollController`.
/// Several tables can show it (an `AnimatedSwitcher` fading two views), as
/// several positions attach to one `ScrollController`, sharing its holders
/// as two `TextField`s share one `TextEditingController`.
class MzTableController {
  /// A controller with an empty cursor, range and draft.
  MzTableController();

  /// The keyboard cursor: where the focused cell is.
  final MzCellCursor cursor = MzCellCursor();

  MzCellRangeController? _range;

  /// The selected cell ranges, whole columns and cells (their raw address).
  MzCellRangeController get range => _range ??= MzCellRangeController();

  /// [range] if already created, without allocating it on bare tables.
  @internal
  MzCellRangeController? get existingRange => _range;

  MzEditDraft? _draft;

  /// The open editor's draft (editing, stage 4).
  MzEditDraft get draft => _draft ??= MzEditDraft();

  /// [draft] if already created, without allocating it on read-only tables.
  @internal
  MzEditDraft? get existingDraft => _draft;

  Map<Object, MzFilterDraft>? _filterDrafts;

  /// The text typed in column [columnId]'s filter box: one controller per
  /// filter column, made when first asked (as its box mounts), so a box
  /// built again shows it. It lives as long as this controller: a column
  /// that leaves the table keeps its draft, which its box shows again when
  /// the column comes back, and the table never disposes it ([dispose]
  /// does), as an app's `TextEditingController` outlives the `TextField`s
  /// given it. (A table without a controller of the app's drops its own
  /// drafts with their columns.) Setting its text from code reports
  /// nothing, as setting `TextEditingController.text` does not call
  /// `TextField.onChanged`; a box shows it, and the app's new filter
  /// input wins over keys not reported yet.
  TextEditingController filterDraft(Object columnId) => filterDraftOf(columnId);

  /// [filterDraft] with what its box last reported.
  @internal
  MzFilterDraft filterDraftOf(Object columnId) =>
      (_filterDrafts ??= {}).putIfAbsent(columnId, MzFilterDraft.new);

  /// Column [columnId]'s draft, if one was made.
  @internal
  MzFilterDraft? madeFilterDraft(Object columnId) => _filterDrafts?[columnId];

  /// Drops (and disposes) the drafts of the columns the table no longer
  /// has ([keeps] says which it has): only a table's own controller, whose
  /// drafts no app holds.
  @internal
  void dropFilterDrafts(bool Function(Object columnId) keeps) {
    _filterDrafts?.removeWhere((id, draft) {
      if (keeps(id)) return false;
      draft.dispose();
      return true;
    });
  }

  /// Called by the table that shows this controller on each build its
  /// app (or a listenable delegate) makes, with [rowGone], which tells
  /// whether a cell's row left the rows: a keyed row is looked for again
  /// each time; an unkeyed row is its index (as `ListView` keeps state by
  /// index), gone only past the row count.
  /// Screen state a subclass keeps on rows (a timeline's link
  /// started from the keys) follows them here, as the table's own drafts
  /// do, whoever holds the controller. Reports nothing (rule 5). As
  /// `ScrollController.attach`, called by the table, not by apps.
  @mustCallSuper
  void didChangeRows(bool Function(MzTableVicinity cell) rowGone) {}

  final List<MzTableViewClient> _clients = [];

  /// Whether a table shows this controller.
  bool get hasClients => _clients.isNotEmpty;

  /// The one table that shows this controller (throws for several), as
  /// `ScrollController.position` is the one attached position; null for none.
  @internal
  MzTableViewClient? get client => _clients.isEmpty ? null : _clients.single;

  /// Hands this controller to the table that shows it.
  @internal
  void attach(MzTableViewClient client) {
    assert(!_clients.contains(client), 'Attached twice.');
    _clients.add(client);
  }

  /// Takes the table's hands off this controller.
  @internal
  void detach(MzTableViewClient client) {
    assert(_clients.contains(client), 'Not attached.');
    _clients.remove(client);
  }

  /// Scrolls the cell at row [row] (an index into the table's delegate) in
  /// column [columnId] into view: the rows to it, then the columns.
  /// With [alignment] the row lands at that place in the rows' view (0 at
  /// the top, under pinned rows and the header; 1 at the bottom), as
  /// `MzSliver.revealIndex` places an item; null scrolls the least
  /// distance that shows it. Each table that shows this controller
  /// scrolls, as `ScrollController.animateTo` moves each position.
  Future<void> revealCell(
    int row,
    Object columnId, {
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
    double? alignment,
  }) => Future.wait<void>([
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

  /// Ends the open edit from code, as the 1.x cursor's `endEdit` did: the
  /// open editor commits what it holds ([draft], the text typed
  /// in it), as the user's Enter does, and the edit closes; a value the
  /// editor refuses keeps it open with its message and returns false
  /// (an app's save tells the user what is still invalid). With [cancel]
  /// the edit closes and the draft goes, reporting nothing, as clearing
  /// [cursor]'s `active` flag does. True when no edit is open.
  ///
  /// The commit is reported as the user's Enter is (`MzCellEditEnd` with
  /// `MzCellEditEndReason.enter`): the one report code causes, since the
  /// value is the user's typing, which the app has not seen yet, checked
  /// by the editor's own rules. [cancel] reports nothing.
  ///
  /// Follows `ScrollController.animateTo`: the tables that show this
  /// controller commit; without one it only closes the edit (the draft
  /// goes when a table shows this controller).
  bool endEdit({bool cancel = false}) {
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

  /// Discards the holders. The controller cannot be used after.
  @mustCallSuper
  void dispose() {
    cursor.dispose();
    _range?.dispose();
    _draft?.dispose();
    _filterDrafts
      ?..values.forEach((d) => d.dispose())
      ..clear();
  }

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzTableController')}('
      '${hasClients ? 'attached' : 'detached'}, ${cursor.value})';
}

/// The controller a widget owns (as mz_timeline's timeline does) for
/// the table below that is given none and shows the column [columnId],
/// as `DefaultTabController` gives its controller to the tab bar below it.
///
/// Such a table shows [controller] as its own: its drafts go as their
/// rows and columns leave (rule A2; an app controller keeps them), and it
/// never disposes it. Passing it to the table as well is caught in debug
/// mode. A null [controller] gives none. Another table below (a list
/// beside a Gantt chart) keeps a controller of its own.
class MzDefaultTableController extends InheritedWidget {
  /// Gives [controller] (none when null) to the tables in [child] that are
  /// given none and show the column [columnId].
  const MzDefaultTableController({
    required this.controller,
    required this.columnId,
    required super.child,
    super.key,
  });

  /// The controller the table below takes; null for its own.
  final MzTableController? controller;

  /// The column (`MzColumn.id`) a table shows to take [controller].
  final Object columnId;

  /// The controller of the nearest [MzDefaultTableController] around
  /// [context] for a table of [columns], or null. [context] builds again
  /// when it changes.
  static MzTableController? maybeOf(
    BuildContext context,
    List<MzColumnNode> columns,
  ) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<MzDefaultTableController>();
    return scope != null &&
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
