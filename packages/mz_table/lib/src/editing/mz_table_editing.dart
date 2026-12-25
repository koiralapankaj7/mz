/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_table/src/cells/mz_cell_marks.dart';
/// @docImport 'package:mz_table/src/editing/mz_cell_editors.dart';
/// @docImport 'package:mz_table/src/navigation/mz_table_intents.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_style.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_style.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart'
    show Canvas, Color, FocusNode, Rect, TextDirection, TextEditingController;
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_type.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_table_navigation.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';

// ============================================================================
// MzTableEditing: cell and row editors that report what the user commits
// ============================================================================
//
// The table mounts an editor in the cell of its open draft (a tap, F2,
// Enter, typing on the focused cell), parses and validates what the
// editor commits, and reports it (MzTableEditing.onEdit); the app writes
// it into its data, or stages it and hands it back
// (MzTableEditing.pending). The table keeps nothing but the draft
// (MzEditDraft, MzTableController.draft). Every event comes from an
// input handler (a key, a tap, the focus leaving the editor), never as
// the table builds.

/// How committed edits from an [MzTable] or [MzSliverTable] are delivered to
/// the application.
///
/// Configured via [MzTableEditing.mode].
enum MzEditMode {
  /// Reports each cell immediately upon commit as an [MzCellEditEnd].
  ///
  /// The application persists each committed value directly.
  cell,

  /// Edits all editable cells of a row together before delivering a single
  /// [MzRowEditEnd].
  ///
  /// Tab and Shift+Tab cycle within the row's editable cells. Each committed
  /// cell fires [MzCellEditEnd] so the application can stage it in
  /// [MzTableEditing.pending]; the row holds what the application neither
  /// stages nor stores at once until its edit ends. Leaving the row or pressing
  /// Enter fires [MzRowEditEnd], with the result of
  /// [MzTableEditing.validateRow] when a value of the row changed; pressing
  /// Escape cancels the entire row with a canceled [MzRowEditEnd].
  row,

  /// Reports each committed cell as an [MzCellEditEnd] for application-managed
  /// staging and batch persistence.
  ///
  /// Staged values supplied back via [MzTableEditing.pending] are rendered with
  /// a dirty indicator until the application saves or discards the batch.
  batch,
}

/// Which cell editors are mounted simultaneously during an [MzEditMode.row]
/// edit.
///
/// Configured via [MzTableEditing.rowEditors].
enum MzRowEditors {
  /// Mounts only the active cell's editor while sibling cells paint their
  /// current or pending values.
  active,

  /// Mounts editors for every editable cell in the active row simultaneously.
  ///
  /// The draft's cell is the focused editor; sibling editors display their
  /// starting or pending values and become active when focused or tapped.
  all,
}

/// Built-in non-blocking progress indicator styles painted on cells whose edits
/// are currently saving.
///
/// Applies to cells listed in [MzTableEditing.saving] or matched by
/// [MzCellMarks.isSavingAt].
enum MzCellSavingStyle {
  /// Paints no saving indicator and starts no animation ticker.
  none,

  /// Paints a sweeping indeterminate progress hairline along a cell edge
  /// (bottom by default).
  line,

  /// Paints an animated shimmer highlight sweeping across the cell background.
  shimmer,

  /// Paints a compact rotating arc spinner in a cell corner (top-end by
  /// default).
  spinner,

  /// Paints a softly pulsing dot in a cell corner (top-end by default).
  dot,
}

/// Signature for custom canvas painters that replace the built-in
/// [MzCellSavingStyle] indicator for saving cells.
///
/// Applies to cells marked in [MzTableEditing.saving] or
/// [MzCellMarks.isSavingAt]. The [progress] parameter runs linearly in
/// `[0.0, 1.0)` over [MzTableCellThemeData.savingPeriod], or remains `0.0` when
/// reduced motion is enabled.
typedef MzCellSavingPainter = void Function(
  Canvas canvas,
  Rect cellRect,
  double progress,
  Color color,
  TextDirection textDirection,
);

/// How pointer taps open an inline cell editor.
///
/// Configured via [MzTableEditing.trigger].
enum MzEditTrigger {
  /// Focuses an unfocused cell on the first click and opens its editor on a
  /// click while already focused.
  ///
  /// When [MzTableNavigation] is not enabled, a single click opens the editor
  /// immediately.
  focusedTap,

  /// Focuses any editable cell, dismisses any hover tooltip, and opens its
  /// editor on the first click, including when switching directly from another
  /// open editor.
  tap,

  /// Opens the editor on double-tap while single taps only move focus or
  /// selection.
  doubleTap,

  /// Never opens an editor from pointer taps.
  ///
  /// Editing starts only from keyboard shortcuts (F2, Enter, typing) or
  /// programmatically through [MzTableController].
  manual,
}

/// Where keyboard focus moves after committing a cell edit with Enter in
/// [MzEditMode.cell] or [MzEditMode.batch].
///
/// Configured via [MzTableEditing.enterMove].
enum MzEnterMove {
  /// Keeps focus on the committed cell.
  stay,

  /// Moves focus down to the next data row in the same column.
  down,

  /// Moves focus to the next editable cell in reading order.
  nextEditable,
}

/// The user action that ended a cell or row edit.
///
/// Reported on [MzCellEditEnd.reason] and [MzRowEditEnd.reason].
enum MzCellEditEndReason {
  /// Committed via Enter, the input method's done action, Space on a checkbox
  /// cell, or selecting an item in a picker.
  enter,

  /// Committed by pressing Tab or Shift+Tab to advance editing.
  tab,

  /// Committed by pressing an arrow key to move out of the editor.
  arrow,

  /// Committed by tapping elsewhere or toggling a checkbox cell.
  tap,

  /// Committed because focus moved to another widget outside the editor.
  focusLeft,

  /// Canceled via Escape.
  ///
  /// Produces an [MzCellEditEnd] or [MzRowEditEnd] whose `cancelled` getter is
  /// `true`.
  escape,
}

/// Signature for row-level validators configured on
/// [MzTableEditing.validateRow].
///
/// Receives the delegate [row] index and a map of column ids to candidate
/// [values]. Returning `null` accepts the row; returning a [String] or an
/// error-severity [MzValidation] rejects it; returning a warning or info
/// [MzValidation] accepts it with an advisory note.
typedef MzRowValidator = Object? Function(int row, Map<Object, Object?> values);

/// Base class for lifecycle events emitted by [MzTableEditing.onEdit].
///
/// Concrete subclasses include [MzCellEditStart], [MzCellEditUpdate],
/// [MzCellEditEnd], and [MzRowEditEnd]. Events are emitted exclusively from
/// user input handlers (keys, taps, or focus changes) and never from
/// programmatic state changes during widget builds.
///
/// This class is intentionally open (not `sealed`) so new event phases can be
/// introduced without breaking existing consumers.
@immutable
abstract class MzCellEditEvent {
  /// Creates an [MzCellEditEvent] for const subclasses.
  const MzCellEditEvent({
    required this.row,
    required this.rowKey,
    required this.columnId,
  });

  /// The index of the edited row in the table's [MzTableDelegate] when the
  /// event fired.
  final int row;

  /// The stable key of the edited row from [MzTableDelegate.rowKey], or `null`
  /// when the delegate does not assign row keys.
  final Object? rowKey;

  /// The identifier of the edited column.
  ///
  /// For [MzRowEditEnd], this is the column of the active cell when the row
  /// edit concluded.
  final Object columnId;

  /// The effective row identifier: [rowKey] when non-null, otherwise [row].
  ///
  /// Matches the outer key used by [MzTableEditing.pending],
  /// [MzTableEditing.errors], and [MzTableEditing.saving].
  Object get rowId => rowKey ?? row;
}

/// Edit event emitted when the user opens a cell editor.
///
/// Triggered by a pointer gesture matching [MzTableEditing.trigger], pressing
/// F2 or Enter, typing on a focused cell, or moving into the cell from another
/// open editor via Tab or arrow keys. An editor that code opens
/// ([MzTableController.cursor]) has none.
class MzCellEditStart extends MzCellEditEvent {
  /// Creates an [MzCellEditStart] event.
  const MzCellEditStart({
    required super.row,
    required super.rowKey,
    required super.columnId,
    required this.value,
  });

  /// The initial cell value when editing began.
  ///
  /// Resolves from [MzTableEditing.pending] if a staged value exists for this
  /// cell, otherwise from the column's value accessor.
  final Object? value;

  @override
  String toString() => 'MzCellEditStart($rowId, $columnId)';
}

/// Edit event emitted as the user types in a text-based cell editor.
///
/// Mirrors changes to [MzEditDraft.text] while the editor is open.
class MzCellEditUpdate extends MzCellEditEvent {
  /// Creates an [MzCellEditUpdate] event.
  const MzCellEditUpdate({
    required super.row,
    required super.rowKey,
    required super.columnId,
    required this.text,
  });

  /// The current text and selection in the editor.
  final TextEditingValue text;

  @override
  String toString() => 'MzCellEditUpdate($rowId, $columnId, "${text.text}")';
}

/// Edit event emitted when a cell edit commits or is canceled.
///
/// In [MzEditMode.cell], the application writes [value] directly. In
/// [MzEditMode.row] and [MzEditMode.batch], the application stages [value] and
/// passes it back through [MzTableEditing.pending].
///
/// However the user leaves an editor, the edit has its end, also when nothing
/// changed: [changed] tells the two apart, so an application writes or stages
/// [value] only when it is `true`. Direct edits performed without opening an
/// editor (such as toggling a checkbox via Space or a screen reader action)
/// emit [MzCellEditEnd] without a preceding [MzCellEditStart].
///
/// An edit that the application itself ends has no end reported, nor has its
/// row. The application does so when it
///
///  * takes away the row, the column or the whole table;
///  * lets nobody edit the cell: it disables the row ([MzRowStyle.enabled]),
///    refuses the cell ([MzTableNavigation.canActivate]), or takes away the
///    column's editor or the table's [MzTableEditing];
///  * gives the table another [MzTableController];
///  * turns [MzTableController.cursor] elsewhere, or cancels with
///    [MzTableController.endEdit].
///
/// But for the last, the edit stays in the [MzTableController.draft] of an
/// application that gave the table its controller, and goes on once the cell
/// is back.
class MzCellEditEnd extends MzCellEditEvent {
  /// Creates an [MzCellEditEnd] event.
  const MzCellEditEnd({
    required super.row,
    required super.rowKey,
    required super.columnId,
    required this.oldValue,
    required this.value,
    required this.reason,
    this.validation,
  });

  /// The value the cell held when the edit ended: the staged one, else the
  /// stored one (the text of a column that has only that and cannot parse it).
  final Object? oldValue;

  /// The parsed and validated value committed by the user, or [oldValue]
  /// itself, neither parsed nor validated, when the edit was canceled or left
  /// unchanged.
  final Object? value;

  /// Whether the edit gives the cell another value than [oldValue].
  ///
  /// `false` for a canceled edit and for an editor left as it was opened,
  /// including one whose text was edited and restored.
  bool get changed => !mzSameValue(value, oldValue);

  /// The user action that concluded the edit.
  final MzCellEditEndReason reason;

  /// Whether the edit was canceled via [MzCellEditEndReason.escape].
  ///
  /// When `true`, no data change should be written.
  bool get cancelled => reason == MzCellEditEndReason.escape;

  /// Non-blocking validation feedback (warning or info) returned for [value],
  /// or `null` when validation passed cleanly.
  ///
  /// The application can store this in [MzTableEditing.errors] to display cell
  /// decoration and tooltip feedback. Values rejected with
  /// [MzValidationSeverity.error] never produce an [MzCellEditEnd]; their
  /// editor remains open with the error message.
  final MzValidation? validation;

  @override
  String toString() =>
      'MzCellEditEnd($rowId, $columnId, ${reason.name}, $oldValue → $value)';
}

/// Edit event emitted when an [MzEditMode.row] edit concludes.
///
/// Fires when editing leaves the row (via Enter, Tab or a tap into another
/// row, or focus leaving the table) or is canceled via Escape.
///
/// The [values] map contains the row's changed values: those staged in
/// [MzTableEditing.pending] and the ones that the user gave its cells and the
/// application did not stage, without those equal to what the row already
/// stores. When [cancelled] is `true`, staged values for the row are discarded;
/// otherwise the application writes [values] atomically according to
/// [validation]. Unless that refuses them, the row's staged values are no
/// longer needed, also when [values] is empty.
class MzRowEditEnd extends MzCellEditEvent {
  /// Creates an [MzRowEditEnd] event.
  const MzRowEditEnd({
    required super.row,
    required super.rowKey,
    required super.columnId,
    required this.values,
    required this.reason,
    this.validation,
  });

  /// The row's changed values keyed by column identifier, empty when the row
  /// is left as it was.
  ///
  /// A [cancelled] edit has them too, for the application to see what the user
  /// gave up: do not save them then.
  final Map<Object, Object?> values;

  /// The user action that concluded the row edit.
  final MzCellEditEndReason reason;

  /// Whether the row edit was canceled via [MzCellEditEndReason.escape].
  ///
  /// When `true`, staged edits for the row should be discarded and [values] not
  /// saved.
  bool get cancelled => reason == MzCellEditEndReason.escape;

  /// Result returned by [MzTableEditing.validateRow] for [values], or `null`
  /// when valid or when [cancelled] is `true`.
  ///
  /// An [MzValidationSeverity.error] rejects the row commit; warning and info
  /// results accept it with an advisory note.
  final MzValidation? validation;

  @override
  String toString() =>
      'MzRowEditEnd($rowId, ${reason.name}, ${values.length} values)';
}

/// Description of a fill-handle drag or keyboard fill shortcut reported to
/// [MzTableEditing.onFill].
///
/// Triggered by dragging the selection fill handle, pressing Ctrl/Cmd+D (fill
/// down), or pressing Alt+Shift+Down/Up (fill row). For each of
/// [sourceColumns], the application copies the values of [sourceRows], or
/// continues them when [series] is `true`, into [targetRows] of the column at
/// the same place in [targetColumns].
///
/// Each action is reported once, however many columns it fills, so write it in
/// one go: a write can sort or filter the rows, and the indices name them as
/// they were before it. The rows skip disabled and non-data (group, header,
/// footer) ones, and the columns those the user may not select, consistently
/// with copy and paste, so the first value goes to `targetRows[0]`, the next to
/// `targetRows[1]`, and so on.
@immutable
class MzCellFill {
  /// Creates an [MzCellFill] from [source] over [target].
  const MzCellFill({
    required this.source,
    required this.target,
    required this.sourceRows,
    required this.sourceColumns,
    required this.targetRows,
    required this.targetColumns,
    this.covered = const {},
    this.series = true,
  });

  /// The original cell range supplying the fill values.
  ///
  /// It spans the rows and columns the fill skips too; [sourceRows] and
  /// [sourceColumns] are the ones to read.
  final MzCellRange source;

  /// The range covered by the fill operation: [source] and the rows it fills,
  /// from the edge of [source] the fill leaves behind
  /// ([MzCellRange.anchorRow]) to the row it reaches.
  ///
  /// It spans the rows and columns the fill skips too; [targetRows] and
  /// [targetColumns] are the ones to write.
  final MzCellRange target;

  /// The data row indices of [source] supplying the values, in fill order: from
  /// the top for a fill down, from the bottom for a fill up.
  final List<int> sourceRows;

  /// The identifiers of the columns of [source] supplying the values, in
  /// display order.
  final List<Object> sourceColumns;

  /// The data row indices to write, in fill order: from the row nearest
  /// [source] outward.
  final List<int> targetRows;

  /// The identifiers of the columns to write, in display order.
  ///
  /// The table fills down and up, so each column takes its own values: these
  /// are the [sourceColumns].
  final List<Object> targetColumns;

  /// The cells among these rows and columns that a merged cell covers
  /// ([MzMergedCells.columnSpan]), by row index and column identifier.
  ///
  /// They show nothing, so a fill neither reads nor writes them.
  final Set<(int row, Object column)> covered;

  /// Whether the filled cells may continue [source] as a series (1, 2, then
  /// 3).
  ///
  /// Defaults to `true`. `false` for fill down (Ctrl/Cmd+D), which copies the
  /// cells of [source] as they are.
  final bool series;

  @override
  bool operator ==(Object other) =>
      other is MzCellFill &&
      other.source == source &&
      other.target == target &&
      listEquals(other.sourceRows, sourceRows) &&
      listEquals(other.sourceColumns, sourceColumns) &&
      listEquals(other.targetRows, targetRows) &&
      listEquals(other.targetColumns, targetColumns) &&
      setEquals(other.covered, covered) &&
      other.series == series;

  @override
  int get hashCode => Object.hash(source, target, series);

  @override
  String toString() => 'MzCellFill($source → $target)';
}

/// Notification delivered to [MzTableEditing.onUndo] when the user triggers an
/// undo shortcut (Ctrl/Cmd+Z or [MzUndoIntent]).
///
/// Undo history is owned by the application; this marker carries no payload.
@immutable
class MzEditUndo {
  /// Creates an [MzEditUndo] event.
  const MzEditUndo();

  @override
  String toString() => 'MzEditUndo()';
}

/// Notification delivered to [MzTableEditing.onRedo] when the user triggers a
/// redo shortcut (Ctrl/Cmd+Y, Ctrl/Cmd+Shift+Z, or [MzRedoIntent]).
///
/// Redo history is owned by the application; this marker carries no payload.
@immutable
class MzEditRedo {
  /// Creates an [MzEditRedo] event.
  const MzEditRedo();

  @override
  String toString() => 'MzEditRedo()';
}

/// Configuration for inline cell and row editing in an [MzTable] or
/// [MzSliverTable].
///
/// Editing is stateless with respect to application data: the table maintains
/// only the active [MzEditDraft] on [MzTableController.draft] and emits
/// [MzCellEditEvent] notifications through [onEdit]. Committed values are
/// parsed by [parse] and checked by [validate] (and [validateRow] in
/// [MzEditMode.cell]); rejected values keep the editor open with an error
/// message, while accepted values are delivered via [MzCellEditEnd]. A cell
/// the user leaves unchanged is neither parsed nor checked, so an already
/// invalid value or row never holds the user in it.
///
/// In [MzEditMode.row] and [MzEditMode.batch], the application stages edits and
/// passes them back through [pending] so cells paint a dirty mark and editors
/// open with staged values. Persisted validation messages can be passed back
/// via [errors], and asynchronous in-flight saves via [saving].
///
/// Providing stable row keys through [MzTableDelegate.rowKey] ensures active
/// drafts, [pending] entries, [errors], and [saving] indicators remain attached
/// to the right row if rows are sorted, filtered, or reordered. Without keys
/// they belong to the row's index, whatever row a sort puts there; a debug
/// build reports the missing keys.
///
/// ```dart
/// MzTable.builder(
///   rowCount: rows.length,
///   rowKey: (index) => rows[index].id,
///   columns: columns,
///   editing: MzTableEditing(
///     onEdit: (event) {
///       if (event is MzCellEditEnd && event.changed) {
///         // Persist event.value for (event.rowId, event.columnId).
///       }
///     },
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzEditDraft], which holds the transient state of the open editor.
///  * [MzCellTextEditor], [MzCellCheckboxEditor], [MzCellChoiceEditor],
///    [MzCellDateEditor], and [MzCellEditorHost], the built-in and custom cell
///    editor widgets.
@immutable
class MzTableEditing with Diagnosticable {
  /// Creates an [MzTableEditing] configuration.
  ///
  /// Setting [rowEditors] to [MzRowEditors.all] requires [mode] to be
  /// [MzEditMode.row].
  const MzTableEditing({
    this.editorFor,
    this.mode = MzEditMode.cell,
    this.rowEditors = MzRowEditors.active,
    this.parse,
    this.validate,
    this.validateRow,
    this.onEdit,
    this.pending = const {},
    this.errors = const {},
    this.saving = const {},
    this.savingStyle,
    this.savingPainter,
    this.trigger = MzEditTrigger.focusedTap,
    this.selectAllOnEdit = false,
    this.enterMove = MzEnterMove.stay,
    this.tabToEditable = false,
    this.onFill,
    this.onUndo,
    this.onRedo,
  }) : assert(
         rowEditors != MzRowEditors.all || mode == MzEditMode.row,
         'MzRowEditors.all needs MzEditMode.row',
       );

  /// Function returning the [MzCellEditorBuilder] for a given column, or `null`
  /// if the column is not editable.
  ///
  /// Defaults to [MzColumn.editor] when `null`. Compared by identity; using a
  /// stable tear-off or top-level function avoids unnecessary row rebuilds.
  final MzCellEditorBuilder? Function(MzColumn column)? editorFor;

  /// The commit granularity for edits: per cell, per row, or batched.
  ///
  /// Defaults to [MzEditMode.cell].
  final MzEditMode mode;

  /// Which editors are mounted during an [MzEditMode.row] edit.
  ///
  /// Defaults to [MzRowEditors.active], which mounts only the active cell's
  /// editor while sibling cells paint their pending values. Setting
  /// [MzRowEditors.all] mounts every editable cell in the row simultaneously
  /// and requires [mode] to be [MzEditMode.row].
  final MzRowEditors rowEditors;

  /// Function that parses typed text into the column's domain value.
  ///
  /// Throwing a [FormatException] rejects the edit and displays its message on
  /// the editor; any other exception propagates to the framework. Defaults to
  /// [MzColumn.parse], or the raw [String] if neither is specified.
  final Object? Function(MzColumn column, String text)? parse;

  /// Function that validates a candidate value for a cell at a delegate row
  /// index.
  ///
  /// Returning `null` accepts the value. Returning a [String] or an error
  /// [MzValidation] rejects the commit and keeps the editor open. Returning a
  /// warning or info [MzValidation] accepts the commit and attaches the result
  /// to [MzCellEditEnd.validation]. Defaults to [MzColumn.validate] when
  /// `null`.
  final Object? Function(int row, MzColumn column, Object? value)? validate;

  /// Function that validates all values of a row together.
  ///
  /// In [MzEditMode.cell], called as each cell commits so an error rejects the
  /// cell. In [MzEditMode.row], called when the row edit ends with a changed
  /// value, and attached to [MzRowEditEnd.validation]. Not called automatically
  /// in [MzEditMode.batch].
  final MzRowValidator? validateRow;

  /// Callback called for each user-driven editing event: [MzCellEditStart],
  /// [MzCellEditUpdate], [MzCellEditEnd], and (in [MzEditMode.row])
  /// [MzRowEditEnd].
  ///
  /// Never called for edits ended programmatically or by incoming data updates.
  /// When `null`, editing events are discarded.
  ///
  /// An application may give the focus to another widget as it hears of an end.
  /// It stays there: the cell that Enter, Tab, an arrow key or a press goes on
  /// to does not edit, and a row's edit ends. The table's own `focusNode` is no
  /// other widget: its focus is the open editor's.
  final ValueChanged<MzCellEditEvent>? onEdit;

  /// Staged edits owned by the application for [MzEditMode.row] or
  /// [MzEditMode.batch], keyed by row identifier (`rowKey ?? row`) and then
  /// column identifier.
  ///
  /// Defaults to an empty map. Each staged cell paints its pending value with a
  /// dirty mark, and opening its editor starts from the staged value. The table
  /// does not copy this map and reads only visible rows.
  ///
  /// While a row is edited ([MzEditMode.row]), it holds the value the user gave
  /// a cell to the end of its edit, unless the application answers [onEdit]
  /// before the table builds next. Then the application's value counts, also in
  /// the open editor:
  ///
  ///  * A cell that it has staged by then, or stages later, counts as staged,
  ///    whatever its value. One that it stages no more counts as stored.
  ///  * When it stored another value instead, it stores this column itself for
  ///    the rest of the edit: what it stores counts from each next build on.
  ///
  /// A stored value that changes later came from elsewhere and does not take
  /// the user's away. Values are compared with `==`. An [MzColumn.value] that
  /// makes an object without one at each read tells of no change, so the user's
  /// value holds.
  ///
  /// An application that stages later than that build shows the value it staged
  /// before until then, also in [MzRowEditEnd.values]. When it heard of two
  /// values of a cell by then, it stages the last alone: the table cannot tell
  /// which of them a value answers. One that keeps the very value it stores
  /// already looks like one that does not answer: refuse a value with
  /// [validate].
  ///
  /// When Enter ends the row right in the cell the user typed in, the table has
  /// not built with the answer yet. An application that stages corrected values
  /// then corrects those of [MzRowEditEnd.values] as well.
  final Map<Object, Map<Object, Object?>> pending;

  /// Persisted validation results keyed by row identifier (`rowKey ?? row`) and
  /// then column identifier.
  ///
  /// Defaults to an empty map. Matching cells are framed with
  /// [MzTableCellThemeData.errorColor], [MzTableCellThemeData.warningColor], or
  /// [MzTableCellThemeData.infoColor], and expose the message in tooltips and
  /// semantics hints.
  final Map<Object, Map<Object, MzValidation>> errors;

  /// Cells whose edits are currently saving asynchronously, keyed by row
  /// identifier (`rowKey ?? row`) to the set of saving column identifiers.
  ///
  /// Defaults to an empty map. Saving cells render a non-blocking indicator
  /// configured by [savingStyle], [savingPainter], and [MzTableCellThemeData],
  /// and remain interactive.
  final Map<Object, Set<Object>> saving;

  /// Per-table override for the built-in saving indicator style.
  ///
  /// Overrides [MzTableCellThemeData.savingStyle]. Setting this to
  /// [MzCellSavingStyle.none] disables the indicator with zero animation cost.
  /// Falls back to the theme when `null`.
  final MzCellSavingStyle? savingStyle;

  /// Custom canvas painter for saving cells, overriding both [savingStyle] and
  /// [MzTableCellThemeData.savingPainter].
  ///
  /// When `null`, the resolved [MzCellSavingStyle] or theme painter is used.
  final MzCellSavingPainter? savingPainter;

  /// Pointer gesture that opens an editable cell's inline editor.
  ///
  /// Defaults to [MzEditTrigger.focusedTap].
  final MzEditTrigger trigger;

  /// Whether opening a text-based editor selects all existing text.
  ///
  /// Applies to edits opened by tap, double-tap, F2, Enter, or Tab, and not to
  /// edits started by typing a replacement character. Defaults to `false`.
  final bool selectAllOnEdit;

  /// Focus movement applied after committing a cell edit with Enter in
  /// [MzEditMode.cell] or [MzEditMode.batch].
  ///
  /// Defaults to [MzEnterMove.stay].
  final MzEnterMove enterMove;

  /// Whether Tab and Shift+Tab skip read-only and feature columns even when
  /// committing from Enter mode (an edit started by typing on a focused cell).
  ///
  /// Defaults to `false`.
  final bool tabToEditable;

  /// Callback called when the user drags the selection fill handle or triggers
  /// fill down (Ctrl/Cmd+D) or fill row (Alt+Shift+Down/Up).
  ///
  /// When non-null, active cell ranges display the fill handle.
  final ValueChanged<MzCellFill>? onFill;

  /// Callback called when the user triggers undo (Ctrl/Cmd+Z or
  /// [MzUndoIntent]).
  final ValueChanged<MzEditUndo>? onUndo;

  /// Callback called when the user triggers redo (Ctrl/Cmd+Y, Ctrl/Cmd+Shift+Z,
  /// or [MzRedoIntent]).
  final ValueChanged<MzEditRedo>? onRedo;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    const active = MzRowEditors.active;
    a(EnumProperty('mode', mode, defaultValue: MzEditMode.cell));
    a(EnumProperty('rowEditors', rowEditors, defaultValue: active));
    a(IntProperty('pending', pending.length, defaultValue: 0));
    a(IntProperty('errors', errors.length, defaultValue: 0));
    a(IntProperty('saving', saving.length, defaultValue: 0));
    a(EnumProperty('savingStyle', savingStyle, defaultValue: null));
    a(EnumProperty('trigger', trigger, defaultValue: MzEditTrigger.focusedTap));
    a(
      FlagProperty(
        'selectAllOnEdit',
        value: selectAllOnEdit,
        ifTrue: 'selectAllOnEdit',
      ),
    );
    a(EnumProperty('enterMove', enterMove, defaultValue: MzEnterMove.stay));
    a(
      FlagProperty(
        'tabToEditable',
        value: tabToEditable,
        ifTrue: 'tabToEditable',
      ),
    );
    for (final (name, fn) in <(String, Function?)>[
      ('editorFor', editorFor),
      ('parse', parse),
      ('validate', validate),
      ('validateRow', validateRow),
      ('onEdit', onEdit),
      ('savingPainter', savingPainter),
      ('onFill', onFill),
      ('onUndo', onUndo),
      ('onRedo', onRedo),
    ]) {
      a(ObjectFlagProperty<Function>.has(name, fn));
    }
  }

  /// The default cell-based navigation configuration enabled when a table sets
  /// [MzTable.editing] without an explicit [MzTable.navigation].
  @internal
  MzTableNavigation get defaultNavigation => const MzTableNavigation.cells();
}

/// Severity level of an [MzValidation] result.
enum MzValidationSeverity {
  /// Blocking error that prevents committing the value and keeps the editor
  /// open with the message until corrected or canceled.
  error,

  /// Non-blocking warning that allows committing the value while marking the
  /// cell with the message.
  warning,

  /// Non-blocking informational note that allows committing the value while
  /// attaching the message to the cell.
  info,
}

/// Result returned by a cell or row validator, pairing a user-facing [message]
/// with a [severity].
///
/// ```dart
/// MzValidation? validateAmount(int row, Object? value) {
///   final amount = value as num?;
///   if (amount == null || amount < 0) {
///     return const MzValidation.error('Amount must be non-negative.');
///   }
///   if (amount > 10000) {
///     return const MzValidation.warning('Exceeds standard approval limit.');
///   }
///   return null;
/// }
/// ```
///
/// See also:
///
///  * [MzTableEditing.validate], which checks individual cell values.
///  * [MzTableEditing.validateRow], which checks an entire row's values.
@immutable
final class MzValidation {
  /// Creates an [MzValidation] with the given [message] and [severity].
  const MzValidation(this.message, this.severity);

  /// Creates an [MzValidation] with [MzValidationSeverity.error].
  const MzValidation.error(this.message) : severity = .error;

  /// Creates an [MzValidation] with [MzValidationSeverity.warning].
  const MzValidation.warning(this.message) : severity = .warning;

  /// Creates an [MzValidation] with [MzValidationSeverity.info].
  const MzValidation.info(this.message) : severity = .info;

  /// The human-readable message displayed in error popovers, tooltips, and
  /// semantics announcements.
  final String message;

  /// The severity level determining whether the edit is blocked or allowed with
  /// feedback.
  final MzValidationSeverity severity;

  /// Whether [severity] is [MzValidationSeverity.error], rejecting the edit.
  bool get isError => severity == MzValidationSeverity.error;

  /// Normalizes a raw validator return value [result] into an [MzValidation].
  ///
  /// Returns `null` when [result] is `null`, returns [result] unchanged when it
  /// is already an [MzValidation], and wraps a [String] in
  /// [MzValidation.error]. Any other type triggers an assertion in debug mode
  /// and converts to an error via `'$result'` in release mode.
  static MzValidation? of(Object? result) => switch (result) {
    null => null,
    final MzValidation validation => validation,
    final String message => MzValidation.error(message),
    _ => () {
      assert(
        false,
        'A validator returned a ${result.runtimeType}; return null, a String '
        '(an error) or an MzValidation.',
      );
      return MzValidation.error('$result');
    }(),
  };

  @override
  bool operator ==(Object other) =>
      other is MzValidation &&
      other.message == message &&
      other.severity == severity;

  @override
  int get hashCode => Object.hash(message, severity);

  @override
  String toString() => 'MzValidation.${severity.name}($message)';
}

/// Signature for column-level validators configured on [MzColumn.validate].
///
/// Receives the delegate [row] index and the candidate [value]. Returning
/// `null` accepts the value; returning a [String] or an error [MzValidation]
/// rejects it; returning a warning or info [MzValidation] accepts it with an
/// advisory note.
typedef MzCellValidator = Object? Function(int row, Object? value);

/// Formats [result] with localized severity prefixes from [strings] for cell
/// tooltips and screen-reader announcements.
@internal
String mzValidationText(MzValidation result, MzTableLocalizations strings) =>
    switch (result.severity) {
      MzValidationSeverity.error => result.message,
      MzValidationSeverity.warning => strings.validationWarning(result.message),
      MzValidationSeverity.info => strings.validationInfo(result.message),
    };

/// Returns whether [a] and [b] are the same cell value: by `==`, but numbers by
/// `compareTo`, so NaN equals itself and `-0.0` is not `0.0`.
@internal
bool mzSameValue(Object? a, Object? b) =>
    a is num && b is num ? a.compareTo(b) == 0 : a == b;

/// Returns whether [date] says a time of day other than midnight.
@internal
bool mzHasTime(DateTime date) => mzOnClock(date, mzCalendarDay(date)) != date;

/// The calendar day of [date], as midnight in UTC: the same for a date of any
/// zone, and always 24 hours from the next.
@internal
DateTime mzCalendarDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

/// The date [parse], else the ISO 8601 format, reads in [text], or `null`.
///
/// [parse] was written for what users type: it may throw anything at a text of
/// the cell.
@internal
DateTime? mzDateIn(String text, Object? Function(String text)? parse) {
  try {
    final value = parse?.call(text) ?? DateTime.tryParse(text);
    return value is DateTime ? value : null;
  } on Object {
    return null;
  }
}

/// Returns whether [date] shows as the calendar day [day] ([mzCalendarDay]) in
/// a column that writes dates with [format] and reads them with [parse].
///
/// It does when it has the text that all of [day] has, from its first moment to
/// its last, in local time or in UTC. When [day] has more texts than one in
/// both (they say a time of day, or the column shows another zone, and [day] or
/// the next one begins what they name), it does when it has the text of the
/// moment that is in [day] all over the world, or when its text reads as [day]
/// and would not read so on any day (it says a month and a time).
@internal
bool mzShowsDay(
  DateTime date,
  DateTime day,
  String Function(Object? value) format,
  Object? Function(String text)? parse,
) {
  final text = format(date);
  for (final make in const [DateTime.new, DateTime.utc]) {
    final first = format(make(day.year, day.month, day.day));
    if (first == format(make(day.year, day.month, day.day, 23, 59))) {
      return first == text;
    }
  }
  // At this time of a day in UTC it is that day from Hawaii to New Zealand.
  if (format(day.add(const Duration(hours: 10))) == text) return true;
  final time = date.copyWith(isUtc: true).difference(mzCalendarDay(date));
  final there = mzOnClock(date, day.add(time));
  final read = mzDateIn(text, parse);
  return read != null &&
      mzCalendarDay(read) == day &&
      (there == date || format(there) != text);
}

/// The calendar day a column shows for [date] ([mzShowsDay]), which is not the
/// day [date] has when the column shows it in another zone; the day [date] has
/// when its text tells no day.
@internal
DateTime mzShownDay(
  DateTime date,
  String Function(Object? value) format,
  Object? Function(String text)? parse,
) {
  final day = mzCalendarDay(date);
  return [
    for (final days in const [0, -1, 1]) day.add(Duration(days: days)),
  ].firstWhere((d) => mzShowsDay(date, d, format, parse), orElse: () => day);
}

/// The checkbox state of a cell's [value]: `null` (no value) is indeterminate.
@internal
bool? mzCheckedOf(Object? value) =>
    value == null ? null : value == true || value == 1;

/// What an editor hands to a commit: a typed text to parse, or (when the text
/// is `null`) a chosen value taken as it is.
@internal
typedef MzEditInput = ({String? text, Object? value});

/// The values of a row that the app was told, by column, each with what it had
/// for the cell itself before, until the table builds: whether it had staged
/// one, and its own value (the staged one, else the stored). Without a value,
/// the app stores the column itself.
@internal
typedef MzToldValues =
    Map<Object, ({(Object?,)? value, (bool, Object?)? before})>;

/// Observable transient state for a table's currently open cell editor.
///
/// Tracks which [cell] is being edited, what it started from ([initialValue]
/// and [initialText]), and what the user made of it: the edited [text] of a
/// text-based editor, or the [value] chosen in any editor (such as a checkbox,
/// choice, or date editor), whichever came last. Whether the edit is [changed]
/// follows from comparing the two.
///
/// Owned and disposed by [MzTableController] (accessible via
/// [MzTableController.draft]). Any standalone instance must be disposed by its
/// owner via [dispose] so its internal [TextEditingController] is released.
///
/// ```dart
/// final draft = MzEditDraft();
/// draft.begin(
///   const MzTableVicinity(row: 0, column: 'name'),
///   text: 'Ada',
/// );
/// ```
///
/// See also:
///
///  * [MzTableController.draft], which exposes a table's active draft.
///  * [MzCellEditorHost], which adapts custom input widgets to an
///    [MzEditDraft].
class MzEditDraft extends ChangeNotifier {
  /// Creates an empty [MzEditDraft] with no open cell.
  MzEditDraft();

  /// The cell currently being edited, or `null` when no editor is open.
  MzTableVicinity? get cell => _cell;
  MzTableVicinity? _cell;

  /// The [TextEditingController] backing the open text editor, or `null` when
  /// no text draft is active.
  ///
  /// Created lazily on [begin] when a non-null `text` argument is passed, and
  /// disposed when [dispose] is called on this draft.
  TextEditingController? get text => initialText == null ? null : _text;
  TextEditingController? _text;

  /// The value the cell held when [begin] was called.
  Object? get initialValue => _start?.value;
  MzEditInput? _start;

  /// The text the cell's editor starts from, or `null` when the open editor
  /// edits no text.
  ///
  /// Always the cell's own text, also when the edit began by typing over it
  /// ([typed]).
  String? get initialText => _start?.text;

  /// The text typed onto the focused cell that began this edit, or `null` when
  /// it began in another way.
  String? get typed => _typed;
  String? _typed;

  /// The value the user chose, else [initialValue].
  ///
  /// Assigning a value makes it what the edit commits, in place of [text],
  /// until the text is edited again. Clears any active [error] and notifies
  /// listeners unless the same value was already chosen and [error] is `null`.
  Object? get value => (_chosen ?? _start)?.value;
  // The chosen value, with the text it was chosen over.
  MzEditInput? _chosen;
  set value(Object? value) {
    if (_chosen case final last? when _error == null && last.value == value) {
      return;
    }
    _chosen = (value: value, text: text?.text);
    _error = null;
    notifyListeners();
  }

  void _textEdited() {
    if (_chosen case final last? when last.text != text?.text) _chosen = null;
  }

  /// Makes [text] what the edit commits, in place of a chosen [value].
  @internal
  void enterText(String text) {
    _chosen = null;
    if (this.text case final field? when field.text != text) field.text = text;
  }

  /// What a commit takes from the open editor.
  @internal
  MzEditInput get input => switch (text) {
    final field? when _chosen == null => (text: field.text, value: null),
    _ => (text: null, value: value),
  };

  // What the cell held as the app last heard of this edit, which goes on
  // ([resume]).
  MzEditInput? _told;

  /// Returns whether [input] leaves the cell as this edit found it, or as it
  /// last reported it.
  @internal
  bool keeps(MzEditInput input) => _same(input, _told ?? _start);

  /// The values of the row whose edit is open that the app was told, by column,
  /// and did not answer yet: the row holds them over what the app staged of it
  /// (`MzTableEditScope.stagedOf`).
  @internal
  final ValueNotifier<MzToldValues> reported = ValueNotifier(const {});

  static bool _same(MzEditInput input, MzEditInput? other) => input.text != null
      ? input.text == other?.text
      : mzSameValue(input.value, other?.value);

  /// Whether the user made the edit differ from what it started from: other
  /// text than [initialText], or another chosen [value] than [initialValue].
  bool get changed => !_same(input, _start);

  /// The focus node of the editor in the tree that has this edit, or `null`
  /// while none has.
  @internal
  FocusNode? editorFocus;

  /// Whether an editor that comes into the tree for this edit takes the focus:
  /// the user went to no other control since the edit opened, or since its
  /// editor, or the table in its place, had it last.
  @internal
  bool takesFocus = true;

  /// What tells the date picker open for this edit from any other, or `null`
  /// while none is.
  @internal
  Key? picker;

  /// The active blocking validation error message for the open editor, or
  /// `null` when no error is present.
  String? get error => _error;
  String? _error;
  set error(String? value) {
    if (value == _error) return;
    _error = value;
    notifyListeners();
  }

  /// Whether the active edit began by typing directly onto a focused cell
  /// (spreadsheet Enter mode).
  ///
  /// In Enter mode, Left and Right arrow keys commit and move to adjacent cells
  /// instead of moving the caret inside the text field.
  bool get entering => _entering;
  bool _entering = false;
  set entering(bool value) {
    if (value == _entering) return;
    _entering = value;
    _typing |= value;
    notifyListeners();
  }

  /// Whether [entering] was on at any time in this edit: a date is then typed
  /// rather than chosen in a picker.
  @internal
  bool get typing => _typing;
  bool _typing = false;

  /// Whether editing arrived at [cell] by navigating from another open editor
  /// via Tab or an arrow key.
  ///
  /// Picker editors such as [MzCellChoiceEditor] and [MzCellDateEditor] remain
  /// collapsed when [moved] is `true` so keyboard traversal passes smoothly.
  bool get moved => _moved;
  bool _moved = false;

  /// Returns whether this draft currently targets [cell].
  bool holds(MzTableVicinity cell) =>
      _cell?.column == cell.column && isRow(cell.row, cell.rowKey);

  /// Returns whether this draft currently targets the row identified by [row]
  /// and [rowKey].
  ///
  /// Compares [rowKey] when the draft's [cell] carries a non-null key, and
  /// falls back to comparing [row] indices otherwise.
  bool isRow(int row, Object? rowKey) => switch (_cell) {
    final c? => c.rowKey != null ? c.rowKey == rowKey : c.row == row,
    null => false,
  };

  /// Begins editing [cell] and notifies listeners.
  ///
  /// The edit starts from [value] and, for a text editor, from the cell's
  /// [text]. When the edit begins by typing, [typed] replaces that text in the
  /// field and turns [entering] on. Resets [error] to `null` and [moved] to
  /// [moved].
  void begin(
    MzTableVicinity cell, {
    Object? value,
    String? text,
    String? typed,
    bool moved = false,
  }) {
    if (!holds(cell)) {
      editorFocus = null;
      takesFocus = true;
    }
    _cell = cell;
    _start = (text: text, value: value);
    _chosen = _told = picker = null;
    _typed = typed;
    _entering = _typing = typed != null && text != null;
    if (text != null) {
      (_text ??= TextEditingController()..addListener(_textEdited)).value =
          typed == null
          ? TextEditingValue(text: text)
          : TextEditingValue(
              text: typed,
              selection: TextSelection.collapsed(offset: typed.length),
            );
    }
    _error = null;
    _moved = moved;
    notifyListeners();
  }

  /// Goes on with the edit under the key that [newKeyOf] gives for that of its
  /// row. An editor comes into the tree for it with the row.
  @internal
  void rekey(MzRowKeyChange newKeyOf) => _cell = _cell?.rekeyed(newKeyOf);

  /// Goes on with the edit after its picker closed, as the user made it so far:
  /// the picker waits to be opened again.
  ///
  /// With the value [told] to the app, and the text that shows it: the user is
  /// done with what the edit began by typing.
  @internal
  void resume({MzEditInput? told}) {
    if (told != null) {
      _holds(told);
      _typed = null;
      _entering = false;
    }
    _moved = true;
    _error = null;
    notifyListeners();
  }

  void _holds(MzEditInput told) {
    if (told.text case final shown?) enterText(shown);
    _chosen = _told = told;
  }

  /// Goes on from what the cell [held] when the table was built again, unless
  /// the user changed the edit since the app heard of it. The editor builds
  /// again with its row.
  @internal
  void follow(MzEditInput held) {
    if (_told case final told? when keeps(input) && !_same(held, told)) {
      _holds(held);
    }
  }

  /// The user opened the edit's option list, which belongs to its editor: it no
  /// longer waits, and is open in the editor that a sort makes for the row.
  @internal
  void pickerOpened() => _moved = false;

  /// The user opened a date picker for the edit, whose editor waits from now on
  /// to be asked again. Returns the [picker].
  @internal
  Key pickerAsked() {
    _moved = true;
    return picker = UniqueKey();
  }

  /// Whether the table changes this draft as it builds ([whileBuilding]).
  @internal
  bool get inBuild => _inBuild;
  bool _inBuild = false;

  /// Makes [change] while widgets build, when no listener can be told and no
  /// overlay shown.
  @internal
  void whileBuilding(VoidCallback change) {
    final outer = _inBuild;
    _inBuild = true;
    try {
      change();
    } finally {
      _inBuild = outer;
    }
  }

  @override
  void notifyListeners() {
    if (!_inBuild) super.notifyListeners();
  }

  /// Clears the active draft state and notifies listeners.
  ///
  /// Does nothing when [cell] is already `null`.
  void clear() {
    if (_cell == null) return;
    _entering = _typing = _moved = false;
    _cell = _start = _typed = _error = null;
    _chosen = _told = picker = editorFocus = null;
    reported.value = const {};
    notifyListeners();
  }

  @override
  void dispose() {
    _text?.dispose();
    reported.dispose();
    super.dispose();
  }

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzEditDraft')}(${_cell ?? 'closed'}'
      '${text == null ? '' : ', "${text!.text}"'})';
}
