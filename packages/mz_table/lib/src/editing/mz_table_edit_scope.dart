import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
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
  /// [MzColumn.value], else its text parsed ([MzColumn.parse]), else its text;
  /// null when that text does not parse (as the 1.x table did).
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
      return null;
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
    if (start == null && !staged) return (value, mzCellText(column, row) ?? '');
    return (value, _textOf(column, value));
  }

  // The text the editor of [column] starts from for [value].
  static String _textOf(MzColumn column, Object? value) {
    final start = column.editValue;
    final text = start != null ? start(value) : value;
    return text is String
        ? text
        : (column.format ?? MzColumn.defaultFormat)(text);
  }

  /// Returns whether the editor of [column] shows only the calendar day of
  /// [date]: its text is the same for the first and the last moment of the day.
  static bool showsOnlyDay(MzColumn column, DateTime date) {
    final next = mzStartOfDay(date.copyWith(day: date.day + 1));
    return _textOf(column, mzStartOfDay(date)) ==
        _textOf(column, next.subtract(const Duration(milliseconds: 1)));
  }

  /// The start (as [startOf]) of [cell]'s editor in the table above
  /// [context], for an editor that is not the draft's (a row's other
  /// editors, `MzRowEditors.all`): it depends on the scope for [cell]'s
  /// row alone, and builds again with its row's cells after each build of
  /// the table, so a value the app stages shows.
  static (Object?, String?)? startOfCell(
    BuildContext context,
    MzTableVicinity cell,
  ) {
    final identity = identityOf(cell.row, cell.rowKey);
    final scope = InheritedModel.inheritFrom<MzTableEditScope>(
      context,
      aspect: identity,
    );
    final column = MzTableScope.cellColumnOf(context, cell.column);
    if (scope == null || column == null) return null;
    return startOf(column, cell.row, scope.editing?.pending[identity]);
  }

  /// The identity of a row: its key, else its index.
  static Object identityOf(int row, Object? rowKey) => rowKey ?? row;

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
      InheritedModel.inheritFrom<MzTableEditScope>(
        context,
        aspect: identityOf(cell.row, cell.rowKey),
      )?.draft;

  /// The column whose editor the row at [row] (keyed [rowKey]) shows, or
  /// null; the row depends on the scope for its identity alone.
  static Object? editingColumnOf(
    BuildContext context,
    int row,
    Object? rowKey,
  ) {
    final identity = identityOf(row, rowKey);
    final scope = InheritedModel.inheritFrom<MzTableEditScope>(
      context,
      aspect: identity,
    );
    final open = scope?.open;
    if (open == null || identityOf(open.row, open.rowKey) != identity) {
      return null;
    }
    return open.column;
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
    final scope = InheritedModel.inheritFrom<MzTableEditScope>(
      context,
      aspect: identity,
    );
    final editing = table == null ? scope?.editing : table.editing;
    if (scope == null || editing == null) return null;
    final editors =
        scope.editors != null &&
            identical(editing, scope.editing) &&
            identical(leaves, scope.editorsLeaves)
        ? scope.editors!
        : editableColumnsOf(editing, leaves);
    final open = scope.open;
    final rowEdit =
        editing.mode == MzEditMode.row &&
        open != null &&
        identityOf(open.row, open.rowKey) == identity;
    final pending = editing.pending[identity];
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

  /// Returns whether [cell] shows the open editor.
  bool isOpen(MzTableVicinity cell) {
    final at = open;
    return at != null &&
        at.column == cell.column &&
        identityOf(at.row, at.rowKey) == identityOf(cell.row, cell.rowKey);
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
