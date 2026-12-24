import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_type.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

/// The cell that shows the table's editor: an `InheritedModel` whose
/// aspect is a row's identity (its key, else its index), so opening or
/// closing an edit rebuilds only the old and new cells' rows, as
/// `MediaQuery.sizeOf`.
///
/// The open cell is a pure read of the controller ([open]): the active
/// cursor on an editable cell of a shown, enabled data row, with that
/// cell's draft. Values only: an editor reads the [draft] here and asks
/// the table through intents (`MzCommitEditIntent`), as `EditableText`
/// keeps input apart from the actions that answer it.
@internal
class MzTableEditScope extends InheritedModel<Object> {
  /// Creates an [MzTableEditScope] representing the edit of [open] for the rows
  /// below.
  const MzTableEditScope({
    required this.draft,
    required this.editing,
    required this.open,
    required super.child,
    super.key,
    this.canActivate,
    this.focusNode,
    this.editors,
    this.editorsLeaves,
  });

  /// Whether the keys may act on a cell (`MzTableNavigation.canActivate`):
  /// a cell it refuses does not edit.
  final bool Function(MzTableVicinity cell)? canActivate;

  /// The table's draft (`MzTableController.draft`): the open editor's text
  /// controller or value.
  final MzEditDraft draft;

  /// The table's editing settings, or null when it does not edit.
  final MzTableEditing? editing;

  /// The table's own focus node: its focus is the open edit's.
  final FocusNode? focusNode;

  /// Precomputed non-minimized editable column ids for [editing] over
  /// [editorsLeaves], shared across every visible row build.
  final Set<Object>? editors;

  /// The leaf list [editors] was computed from.
  final List<MzColumn>? editorsLeaves;

  /// Computes the non-minimized editable column ids for [editing] over
  /// [leaves].
  static Set<Object> editableColumnsOf(
    MzTableEditing? editing,
    List<MzColumn> leaves,
  ) => editing == null
      ? const {}
      : {
          for (final column in leaves)
            if (!column.minimized && editorOf(editing, column) != null)
              column.id,
        };

  /// The editor of [column]'s cells under [editing]: its
  /// `MzTableEditing.editorFor`, else the column's `MzColumn.editor`.
  static MzCellEditorBuilder? editorOf(
    MzTableEditing? editing,
    MzColumn column,
  ) {
    if (editing == null) return null;
    final editorFor = editing.editorFor;
    return editorFor != null ? editorFor(column) : column.editor;
  }

  /// The cell that shows the editor, or null.
  final MzTableVicinity? open;

  /// The value [column] has in [row] as its editor commits it unchanged: its
  /// [MzColumn.value], else its text parsed ([MzColumn.parse]), else its text,
  /// also when that does not parse.
  ///
  /// A cell left as it was then reports no change.
  static Object? valueOf(MzColumn column, int row) {
    if (column.value case final value?) return value(row);
    final text = mzCellText(column, row);
    final parse = column.parse;
    if (text == null || parse == null) return text;
    try {
      return parse(text);
    } on FormatException {
      return text;
    }
  }

  /// What the editor of [column] in [row] starts from, given the row's
  /// staged values [pending] (`MzTableEditing.pending`): its value (the
  /// staged one, else the cell's; through the column's
  /// `MzColumn.editValue` for a checkbox or a choice), and a text editor's
  /// text (null for a checkbox or a choice): the column's `editValue` of
  /// that value, else the staged value formatted, else the cell's text.
  static (Object?, String?) startOf(
    MzColumn column,
    int row,
    Map<Object, Object?>? pending,
  ) {
    final staged = pending != null && pending.containsKey(column.id);
    final rawAt = !staged ? column.rawEditValue : null;
    final value = staged
        ? pending[column.id]
        : (rawAt != null ? rawAt(row) : valueOf(column, row));
    final start = column.editValue;
    final kind = column.editorKind;
    if (kind == MzCellEditorKind.checkbox || kind == MzCellEditorKind.choice) {
      return (rawAt == null && start != null ? start(value) : value, null);
    }
    return (
      value,
      start == null
          ? _cellText(column, row, pending)
          : _editText(column, value),
    );
  }

  // The text the cell of [column] in [row] shows, given [pending].
  static String _cellText(
    MzColumn column,
    int row,
    Map<Object, Object?>? pending,
  ) => pending != null && pending.containsKey(column.id)
      ? _formatOf(column)(pending[column.id])
      : mzCellText(column, row) ?? '';

  // The text the `editValue` of [column] gives its editor for [value].
  static String _editText(MzColumn column, Object? value) {
    final text = column.editValue!(value);
    return text is String ? text : _formatOf(column)(text);
  }

  /// The calendar day the cell of [column] in [row] shows, given the row's
  /// staged values [pending] (as [startOf]), or null when it holds no date.
  ///
  /// A cell with a text of its own (`MzColumn.text`), which no
  /// `MzColumn.format` writes, shows the day that reads as, when its date has
  /// that day in its zone, in local time or in UTC.
  static DateTime? shownDayOf(
    MzColumn column,
    int row,
    Map<Object, Object?>? pending,
  ) {
    final held = startOf(column, row, pending).$1;
    if (held is! DateTime) return null;
    final (format, parse) = (_formatOf(column), column.parse);
    final text = _cellText(column, row, pending);
    if (format(held) == text) return mzShownDay(held, format, parse);
    final read = mzDateIn(text, parse);
    final days = [held, held.toLocal(), held.toUtc()].map(mzCalendarDay);
    return days.firstWhere(
      (day) => read == null || day == mzCalendarDay(read),
      orElse: () => days.first,
    );
  }

  static String Function(Object?) _formatOf(MzColumn column) =>
      column.format ?? MzColumn.defaultFormat;

  /// The date that [given] leaves in the cell of [column] in [row], given the
  /// row's staged values [pending] (as [startOf]).
  ///
  /// A calendar day moves the date the cell holds, in its zone and at its time
  /// of day, to where the cell shows that day ([mzShowsDay]), whatever zone it
  /// shows; the one it shows already changes nothing. Where the clocks change
  /// that can be the same time a day further on, or no time but the one an hour
  /// from it. A date is a calendar day when the caller says so ([isDay]), or at
  /// midnight when the text it was [typed] in, else the cell, shows no time of
  /// day; any other is taken as it stands.
  static DateTime dateFor(
    MzColumn column,
    int row,
    Map<Object, Object?>? pending,
    DateTime given, {
    bool typed = false,
    bool isDay = false,
  }) {
    final held = startOf(column, row, pending).$1;
    if (held is! DateTime || (!isDay && mzHasTime(given))) return given;
    final text = _cellText(column, row, pending);
    final format = _formatOf(column);
    // A cell's own text (MzColumn.text) tells of the date it holds alone.
    final write = format(held) == text ? format : null;
    final String? Function(Object?)? entry = typed && column.editValue != null
        ? (value) => _editText(column, value)
        : write;
    final midnight = mzCalendarDay(held);
    // Of three times of a day, 8 hours apart, two are on one day in any zone.
    final showsDay = entry == null
        ? !mzHasTime(mzDateIn(text, column.parse) ?? held)
        : {
                for (final hour in const [0, 8, 16])
                  entry(mzOnClock(held, midnight.add(Duration(hours: hour)))),
              }.length <
              3;
    if (!isDay && !showsDay) return given;
    final day = mzCalendarDay(given);
    final shown = shownDayOf(column, row, pending)!;
    if (day == shown) return held;
    final time = held.copyWith(isUtc: true).difference(midnight);
    DateTime at(int days, int hours) =>
        mzOnClock(held, day.add(time + Duration(days: days, hours: hours)));
    return [
      for (final hours in const [0, -1, 1])
        for (final days in const [0, -1, 1]) at(days, hours),
    ].firstWhere(
      (date) => write != null && mzShowsDay(date, day, write, column.parse),
      orElse: () => at(mzCalendarDay(held).difference(shown).inDays, 0),
    );
  }

  /// What [read] makes of the open cell's row and its staged values, or null
  /// once the edit is closed.
  T? ofOpen<T>(T? Function(int row, Map<Object, Object?>? pending) read) =>
      switch (open) {
        final at? => read(at.row, _pendingOf(at)),
        null => null,
      };

  Map<Object, Object?>? _pendingOf(MzTableVicinity cell) =>
      stagedOf(editing, draft, identityOf(cell.row, cell.rowKey));

  /// What the row of [identity] ([identityOf]) holds in place of its stored
  /// values, by column: what the app staged of it ([MzTableEditing.pending]),
  /// and over that what it was told since ([MzEditDraft.reported]). Null in a
  /// table that does not edit.
  static Map<Object, Object?>? stagedOf(
    MzTableEditing? editing,
    MzEditDraft? draft,
    Object identity,
  ) {
    if (editing == null) return null;
    final pending = editing.pending[identity];
    return draft == null ||
            draft.reported.value.isEmpty ||
            _identityOf(draft.cell) != identity
        ? pending
        : heldOf(pending, draft.reported.value);
  }

  /// What a row holds of its app's [staged] values and those [reported] to it.
  static Map<Object, Object?> heldOf(
    Map<Object, Object?>? staged,
    MzToldValues reported,
  ) => {
    ...?staged,
    for (final MapEntry(key: id, value: told) in reported.entries)
      if (told.value case (final value,)) id: value,
  };

  /// [stagedOf] the row at [row] of [rows]: asks no row for its key while
  /// nothing is staged or told.
  static Map<Object, Object?>? stagedIn(
    MzTableDelegate rows,
    int row,
    MzTableEditing? editing,
    MzEditDraft? draft,
  ) =>
      (editing?.pending.isEmpty ?? true) &&
          (draft?.reported.value.isEmpty ?? true)
      ? null
      : stagedOf(editing, draft, identityOf(row, rows.rowKey(row)));

  /// The start (as [startOf]) of [cell]'s editor in the table above
  /// [context], for an editor that is not the draft's (a row's other
  /// editors, `MzRowEditors.all`): it depends on the scope for [cell]'s
  /// row alone, and builds again with its row's cells after each build of
  /// the table, so a value the app stages shows.
  static (Object?, String?)? startOfCell(
    BuildContext context,
    MzTableVicinity cell,
  ) {
    final scope = _ofRow(context, _identityOf(cell)!);
    final column = MzTableScope.cellColumnOf(context, cell.column);
    return scope == null || column == null || !isInPlace(context, cell)
        ? null
        : startOf(column, cell.row, scope._pendingOf(cell));
  }

  /// Whether the row of [cell] is at its place in the rows of the table above
  /// [context]: after they change, an editor that depends on this scope builds
  /// before its list gives its row the new index, or takes it away.
  static bool isInPlace(BuildContext context, MzTableVicinity cell) {
    final rows = MzTableScope.eventOf(context).table?.delegate;
    return rows == null ||
        cell.row < rows.rowCount &&
            rows.rowKindAt(cell.row).isRow &&
            rows.rowKey(cell.row) == cell.rowKey;
  }

  /// The identity of a row: its key, else its index.
  static Object identityOf(int row, Object? rowKey) => rowKey ?? row;

  // The scope above [context], which depends on it for the row of [identity]
  // alone.
  static MzTableEditScope? _ofRow(BuildContext context, Object identity) =>
      InheritedModel.inheritFrom(context, aspect: identity);

  /// The scope above [context], without a dependency (a cell reads the
  /// editor it builds, as `Form.maybeOf` is read by a field's save).
  static MzTableEditScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MzTableEditScope>();

  /// The draft of the table above [context] (null outside a table), for the
  /// editor of [cell]: [context] depends on the scope for [cell]'s row alone
  /// (an editor builds again as its edit opens or closes, or as the table takes
  /// another controller).
  ///
  /// The editor shows while `MzEditDraft.holds` its cell.
  static MzEditDraft? draftOf(BuildContext context, MzTableVicinity cell) =>
      _ofRow(context, _identityOf(cell)!)?.draft;

  /// The column whose editor the row at [row] (keyed [rowKey]) shows, or
  /// null; the row depends on the scope for its identity alone.
  static Object? editingColumnOf(
    BuildContext context,
    int row,
    Object? rowKey,
  ) {
    final identity = identityOf(row, rowKey);
    final open = _ofRow(context, identity)?.open;
    return _identityOf(open) == identity ? open?.column : null;
  }

  /// What the row at [row] (keyed [rowKey]) shows of the table's edits, for its
  /// paint and semantics: the columns of [leaves] that have an editor, the
  /// keys' `canActivate` that the row asks with its index as it lays out (where
  /// the index is the row's now, as a cell's text is read; a row rebuilt for a
  /// dependency before its list gives it its new index asks nothing), the app's
  /// staged values and validation results (`MzTableEditing.pending`, `errors`),
  /// and whether a row edit is open in it.
  ///
  /// Null for a table that does not edit. The row depends on the scope for its
  /// identity alone, as for [editingColumnOf]; with [table], under its
  /// settings. The maps are copied: the app may change its own in place.
  static MzRowEdits? rowEditsOf(
    BuildContext context, {
    required int row,
    required Object? rowKey,
    required List<MzColumn> leaves,
    MzSliverTable? table,
  }) {
    final identity = identityOf(row, rowKey);
    final scope = _ofRow(context, identity);
    final editing = table == null ? scope?.editing : table.editing;
    if (scope == null || editing == null) return null;
    final editors =
        scope.editors != null &&
            identical(editing, scope.editing) &&
            identical(leaves, scope.editorsLeaves)
        ? scope.editors!
        : editableColumnsOf(editing, leaves);
    final rowEdit =
        editing.mode == MzEditMode.row && _identityOf(scope.open) == identity;
    final pending = stagedOf(editing, scope.draft, identity);
    final errors = editing.errors[identity];
    final saving = editing.saving[identity];
    return MzRowEdits(
      localizations: MzTableLocalizations.of(context),
      editors: editors,
      canActivate: table == null
          ? scope.canActivate
          : table.navigation?.canActivate,
      pending: pending == null ? null : Map.of(pending),
      errors: errors == null ? null : Map.of(errors),
      saving: saving == null || saving.isEmpty ? null : Set.of(saving),
      savingStyle: editing.savingStyle,
      savingPainter: editing.savingPainter,
      editing: rowEdit,
      allEditors: rowEdit && editing.rowEditors == MzRowEditors.all,
    );
  }

  @override
  bool updateShouldNotify(MzTableEditScope oldWidget) =>
      !identical(draft, oldWidget.draft) ||
      (editing == null) != (oldWidget.editing == null) ||
      _identityOf(open) != _identityOf(oldWidget.open) ||
      open?.column != oldWidget.open?.column;

  @override
  bool updateShouldNotifyDependent(
    MzTableEditScope oldWidget,
    Set<Object> dependencies,
  ) {
    // Another controller: every editor reads the new draft. Editing
    // turned on or off: every row reads its edits again.
    if (!identical(draft, oldWidget.draft) ||
        (editing == null) != (oldWidget.editing == null)) {
      return true;
    }
    final now = _identityOf(open);
    final before = _identityOf(oldWidget.open);
    return (now != null && dependencies.contains(now)) ||
        (before != null && dependencies.contains(before));
  }

  static Object? _identityOf(MzTableVicinity? cell) =>
      cell == null ? null : identityOf(cell.row, cell.rowKey);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty('open', open, defaultValue: null));
  }
}

/// What a row shows of its table's edits ([MzTableEditScope.rowEditsOf]):
/// a value, compared by content, so a row updated with the same edits
/// lays out, paints and builds its semantics no more.
@internal
@immutable
class MzRowEdits {
  /// Creates an [MzRowEdits] representing the edits of a row.
  const MzRowEdits({
    required this.localizations,
    required this.editors,
    this.canActivate,
    this.pending,
    this.errors,
    this.saving,
    this.savingStyle,
    this.savingPainter,
    this.editing = false,
    this.allEditors = false,
  });

  /// The words screen readers hear for the edits.
  final MzTableLocalizations localizations;

  /// The columns with an editor (not minimized): of these, the cells the
  /// keys may act on ([canActivate]) in an enabled row edit ([edits]).
  final Set<Object> editors;

  /// The keys' `MzTableNavigation.canActivate`: a cell it refuses does not
  /// edit.
  ///
  /// Asked by [edits], with the row's index as it lays out.
  final bool Function(MzTableVicinity cell)? canActivate;

  /// Returns whether the cell of column [id] in the row at [row] (keyed
  /// [rowKey], [enabled]) edits: it says so to screen readers and has an "Edit"
  /// action.
  bool edits(
    Object id, {
    required int row,
    required Object? rowKey,
    required bool enabled,
  }) =>
      enabled &&
      editors.contains(id) &&
      (canActivate?.call(
            MzTableVicinity(row: row, column: id, rowKey: rowKey),
          ) ??
          true);

  /// The app's staged values of the row, by column id: each shows in its
  /// cell with the dirty mark.
  final Map<Object, Object?>? pending;

  /// The app's validation results of the row, by column id: each frames
  /// its cell and is said with it.
  final Map<Object, MzValidation>? errors;

  /// Column ids of this row currently saving (`MzTableEditing.saving`).
  final Set<Object>? saving;

  /// Optional per-table saving indicator style override.
  final MzCellSavingStyle? savingStyle;

  /// Optional per-table custom saving painter override.
  final MzCellSavingPainter? savingPainter;

  /// Whether a row edit ([MzEditMode.row]) is open in the row: it has the
  /// `MzTableState.editing` state.
  final bool editing;

  /// Whether every cell of [editors] shows its editor: a row edit open
  /// in the row with `MzRowEditors.all`, so the row reads as a form.
  final bool allEditors;

  /// Returns whether the cell of column [id] shows an editor beside the open
  /// one (the row's place as for [edits]).
  bool showsEditor(
    Object id, {
    required int row,
    required Object? rowKey,
    required bool enabled,
  }) => allEditors && edits(id, row: row, rowKey: rowKey, enabled: enabled);

  @override
  bool operator ==(Object other) =>
      other is MzRowEdits &&
      identical(other.localizations, localizations) &&
      other.editing == editing &&
      other.allEditors == allEditors &&
      setEquals(other.editors, editors) &&
      // Not `canActivate`: a function, asked as the row lays out and
      // builds its semantics (a new one is no news by itself).
      mapEquals(other.pending, pending) &&
      mapEquals(other.errors, errors) &&
      setEquals(other.saving, saving) &&
      other.savingStyle == savingStyle &&
      other.savingPainter == savingPainter;

  @override
  int get hashCode => Object.hash(
    editing,
    Object.hashAllUnordered(editors),
    pending == null ? null : Object.hashAllUnordered(pending!.keys),
    errors == null ? null : Object.hashAllUnordered(errors!.keys),
    saving == null ? null : Object.hashAllUnordered(saving!),
    savingStyle,
    savingPainter,
  );
}
