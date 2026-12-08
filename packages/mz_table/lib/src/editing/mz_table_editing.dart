/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_table/src/navigation/mz_table_intents.dart';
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
    show Canvas, Color, Rect, TextDirection, TextEditingController;
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_table_navigation.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';

// ============================================================================
// MzTableEditing: cell and row editors that report what the user commits
// ============================================================================
//
// The table mounts an editor in the cell of its open draft (a tap, F2,
// Enter, typing on the focused cell), parses and validates what the
// editor commits, and reports it ([MzTableEditing.onEdit]); the app writes
// it into its data, or stages it and hands it back
// ([MzTableEditing.pending]). The table keeps nothing but the draft
// ([MzEditDraft], `MzTableController.draft`). Every event comes from an
// input handler (a key, a tap, the focus leaving the editor), never as
// the table builds: an edit code or new data ends is not reported, as
// `TextField.onChanged` is not for code.

/// How a table's edits reach the data; see [MzTableEditing.mode].
enum MzEditMode {
  /// Each cell's value is reported as its editor commits (Enter, Tab, an
  /// arrow, the focus leaving: [MzCellEditEnd]); the app writes it.
  cell,

  /// Editing a row edits its editable cells together: Tab and Shift+Tab
  /// move between the row's cells (wrapping within the row). Each cell's
  /// value is reported as it commits ([MzCellEditEnd]), and the app stages
  /// it and hands it back ([MzTableEditing.pending]), so it shows in the
  /// row. The row's end (Enter, the edit leaving the row) is reported
  /// with the row's values and [MzTableEditing.validateRow]'s result
  /// ([MzRowEditEnd]); the app then writes them as one step. Escape
  /// cancels the whole row (a cancelled [MzRowEditEnd]).
  row,

  /// Each cell's value is reported as it commits ([MzCellEditEnd]); the
  /// app stages it, hands it back ([MzTableEditing.pending]), shown in its
  /// cell with the dirty mark, and saves (or drops) the batch itself.
  batch,
}

/// Which editors a row edit ([MzEditMode.row]) mounts; see
/// [MzTableEditing.rowEditors].
enum MzRowEditors {
  /// Only the active cell's editor; the row's other cells paint their
  /// (pending) values.
  active,

  /// The editor of every editable cell of the row being edited, so the
  /// row reads as a form. The draft's cell is the active one; the others
  /// start from their (pending) values and commit as the focus leaves
  /// them.
  all,
}

/// Built-in non-blocking indicator styles painted on cells whose edit is
/// currently saving (`MzTableEditing.saving` or `MzCellMarks.isSavingAt`).
enum MzCellSavingStyle {
  /// Paints no saving indicator and starts no animation ticker.
  none,

  /// Sweeping indeterminate progress hairline along a cell edge (bottom by
  /// default).
  line,

  /// Subtle animated shimmer highlight sweeping across the cell background.
  shimmer,

  /// Compact rotating arc spinner in a cell corner (top-end by default).
  spinner,

  /// Softly pulsing dot in a cell corner (top-end by default).
  dot,
}

/// Custom canvas painter overriding the built-in [MzCellSavingStyle] indicator
/// for a cell currently saving (`MzTableEditing.saving` or
/// `MzCellMarks.isSavingAt`).
///
/// [progress] runs linearly in `[0, 1)` over the theme's `savingPeriod` (or
/// stays at `0.0` when reduced motion is enabled).
typedef MzCellSavingPainter = void Function(
  Canvas canvas,
  Rect cellRect,
  double progress,
  Color color,
  TextDirection textDirection,
);

/// How pointer taps open an inline cell editor (`MzTableEditing.trigger`).
enum MzEditTrigger {
  /// Default spreadsheet gesture: clicking an unfocused cell focuses it first,
  /// and clicking an already-focused cell opens its editor (without
  /// `MzTableNavigation`, any click edits immediately).
  focusedTap,

  /// Single-click instant edit: clicking any editable cell immediately focuses
  /// it, dismisses any hover tooltip, and opens its editor on click 1 (even
  /// when switching directly from another open editor).
  tap,

  /// Double-tap opens the editor; single taps only move focus/selection.
  doubleTap,

  /// Pointer taps never open an editor; editing starts only from keyboard
  /// gestures (F2, Enter, typing) or programmatically via the controller.
  manual,
}

/// Where keyboard focus moves after committing a cell edit with Enter in
/// [MzEditMode.cell] or [MzEditMode.batch] (`MzTableEditing.enterMove`).
enum MzEnterMove {
  /// Keeps focus on the committed cell (default).
  stay,

  /// Moves focus down to the next data row in the same column (spreadsheet
  /// numeric entry).
  down,

  /// Moves focus to the next editable cell in reading order.
  nextEditable,
}

/// How a cell's edit ended ([MzCellEditEnd.reason], [MzRowEditEnd.reason]).
enum MzCellEditEndReason {
  /// Enter or the input method's done action, Space on a checkbox cell, or
  /// a pick in an editor's picker.
  enter,

  /// Tab or Shift+Tab moved the edit on.
  tab,

  /// An arrow key moved the edit on.
  arrow,

  /// A tap elsewhere (another cell, outside the editor) or on the cell's
  /// checkbox.
  tap,

  /// The focus left the editor for another widget.
  focusLeft,

  /// Escape: the edit was cancelled ([MzCellEditEnd.cancelled]).
  escape,
}

/// Checks a row's new values together ([MzTableEditing.validateRow]):
/// null accepts them, a `String` or an error [MzValidation] refuses them,
/// a warning or info accepts them with a note. [row] is the row's index
/// in the table's delegate; [values] are by column id.
typedef MzRowValidator = Object? Function(int row, Map<Object, Object?> values);

/// A phase of a cell edit the user makes ([MzTableEditing.onEdit]):
/// [MzCellEditStart], [MzCellEditUpdate], [MzCellEditEnd], or the end of a
/// row's edit ([MzRowEditEnd], [MzEditMode.row]).
///
/// As `TextField.onChanged` and `onSubmitted` report what the user types
/// and commits, and never what code sets, each phase comes from an input
/// handler: a key, a tap, the focus leaving the editor. The family is open
/// (not sealed), as Flutter's `ScrollNotification` is, so a new phase does
/// not break a switch.
@immutable
abstract class MzCellEditEvent {
  /// Describes a phase of the edit of [columnId] in row [row].
  const MzCellEditEvent({
    required this.row,
    required this.rowKey,
    required this.columnId,
  });

  /// The edited row's index in the table's delegate, as the event fires.
  final int row;

  /// The edited row's key ([MzTableDelegate.rowKey]), or null when the
  /// delegate names no rows.
  final Object? rowKey;

  /// The edited column's id ([MzRowEditEnd]: the cell the row's edit
  /// ended from).
  final Object columnId;

  /// The row's identity: its key, else its index. The key the app's
  /// [MzTableEditing.pending] and [MzTableEditing.errors] use.
  Object get rowId => rowKey ?? row;
}

/// The user opened a cell's editor (a tap, F2, Enter, typing on the
/// focused cell, Tab or an arrow moving an edit on to it).
class MzCellEditStart extends MzCellEditEvent {
  /// Describes the start of an edit.
  const MzCellEditStart({
    required super.row,
    required super.rowKey,
    required super.columnId,
    required this.value,
  });

  /// The cell's value as the edit starts: the app's pending value
  /// ([MzTableEditing.pending]), else the column's.
  final Object? value;

  @override
  String toString() => 'MzCellEditStart($rowId, $columnId)';
}

/// The user typed in the cell's editor: the draft's text now
/// ([MzEditDraft.text]), as `TextField.onChanged` reports it.
class MzCellEditUpdate extends MzCellEditEvent {
  /// Describes the text typed so far.
  const MzCellEditUpdate({
    required super.row,
    required super.rowKey,
    required super.columnId,
    required this.text,
  });

  /// The text in the editor, with its selection.
  final TextEditingValue text;

  @override
  String toString() => 'MzCellEditUpdate($rowId, $columnId, "${text.text}")';
}

/// The user ended a cell's edit: committed [value] by [reason], or
/// cancelled it (Escape).
///
/// In [MzEditMode.cell] the app writes [value]; in [MzEditMode.row] and
/// [MzEditMode.batch] it stages it and hands it back
/// ([MzTableEditing.pending]). An edit ends once: when the user commits
/// (Enter, Tab, an arrow, a tap elsewhere, the focus leaving, a checkbox's
/// tap or a picker's pick); an edit left with nothing committed ends with
/// [value] the same as [oldValue]. An end a key, a screen reader or a
/// checkbox makes without an editor comes alone, with no
/// [MzCellEditStart], as `ReorderableListView` reports a key's move by
/// `onReorder` alone.
class MzCellEditEnd extends MzCellEditEvent {
  /// Describes the end of an edit.
  const MzCellEditEnd({
    required super.row,
    required super.rowKey,
    required super.columnId,
    required this.oldValue,
    required this.value,
    required this.reason,
    this.validation,
  });

  /// The cell's value as the edit started ([MzCellEditStart.value]).
  final Object? oldValue;

  /// The parsed, validated value the user committed; [oldValue] when the
  /// edit was cancelled or left unchanged.
  final Object? value;

  /// How the edit ended.
  final MzCellEditEndReason reason;

  /// Whether the edit was cancelled (Escape): nothing to write.
  bool get cancelled => reason == MzCellEditEndReason.escape;

  /// What the checks said of [value] when they accept it with a note (a
  /// warning or an info, [MzValidation]); null when fine. The app keeps it
  /// to show ([MzTableEditing.errors]). A refused value is never
  /// reported: its editor stays open with the message.
  final MzValidation? validation;

  @override
  String toString() =>
      'MzCellEditEnd($rowId, $columnId, ${reason.name}, $oldValue → $value)';
}

/// The user ended the edit of a row ([MzEditMode.row]): its edit left the
/// row (Enter, Tab or a tap into another row, the focus leaving the
/// table) or was cancelled (Escape).
///
/// [values] are the row's staged values by column id, as the app handed
/// them back ([MzTableEditing.pending]) with the one just committed. The
/// app writes them as one step, after [validation]; with [cancelled] it
/// drops them.
class MzRowEditEnd extends MzCellEditEvent {
  /// Describes the end of a row's edit.
  const MzRowEditEnd({
    required super.row,
    required super.rowKey,
    required super.columnId,
    required this.values,
    required this.reason,
    this.validation,
  });

  /// The row's values by column id.
  final Map<Object, Object?> values;

  /// How the row's edit ended.
  final MzCellEditEndReason reason;

  /// Whether the row's edit was cancelled (Escape): its staged values go.
  bool get cancelled => reason == MzCellEditEndReason.escape;

  /// What [MzTableEditing.validateRow] said of [values]: null when fine,
  /// an error refuses the row (the app keeps it staged and shows the
  /// error), a warning or info accepts it with a note. Null when
  /// [cancelled].
  final MzValidation? validation;

  @override
  String toString() =>
      'MzRowEditEnd($rowId, ${reason.name}, ${values.length} values)';
}

/// A drag of the fill handle (or Ctrl/Cmd+D, fill down; Alt+Shift+Down or
/// Up, fill a row) from [source] over [target], for
/// [MzTableEditing.onFill]: the app fills the cells of [target] outside
/// [source] (mz_collection's `fillSeries` continues a series).
///
/// A fill never writes a disabled row (`MzRowStyle.enabled`): a fill over
/// one is reported once per run of rows around it, all with the same
/// [source]. The run next to [source] has a [target] that holds it; a run
/// past a disabled row has a [target] of its own rows, from its end
/// nearer [source] ([MzCellRange.anchorRow]) to its far end.
@immutable
class MzCellFill {
  /// A fill from [source] over [target].
  const MzCellFill({required this.source, required this.target});

  /// The range the fill starts from.
  final MzCellRange source;

  /// The range the fill covers: [source] and the rows it fills next to
  /// it, or a run of rows past a disabled row.
  final MzCellRange target;

  @override
  bool operator ==(Object other) =>
      other is MzCellFill && other.source == source && other.target == target;

  @override
  int get hashCode => Object.hash(source, target);

  @override
  String toString() => 'MzCellFill($source → $target)';
}

/// The user asked to undo (Ctrl/Cmd+Z, [MzUndoIntent]):
/// [MzTableEditing.onUndo]. The undo state is the data's, as
/// `UndoHistoryController.onUndo` only tells its listeners; the event
/// carries no value.
@immutable
class MzEditUndo {
  /// The user asked to undo.
  const MzEditUndo();

  @override
  String toString() => 'MzEditUndo()';
}

/// The user asked to redo (Ctrl/Cmd+Y, Ctrl/Cmd+Shift+Z, [MzRedoIntent]):
/// [MzTableEditing.onRedo].
@immutable
class MzEditRedo {
  /// The user asked to redo.
  const MzEditRedo();

  @override
  String toString() => 'MzEditRedo()';
}

/// Editing for an [MzTable] or [MzSliverTable] (`editing:`): an editor in
/// the draft's cell, which reports what the user commits ([onEdit]).
///
/// A tap on a cell (on the focused cell with [MzTableNavigation]), F2,
/// Enter or typing on the focused cell opens the cell's editor
/// ([editorFor], by default the column's `MzColumn.editor`). What the
/// editor commits is parsed ([parse]) and validated ([validate], and in
/// [MzEditMode.cell] [validateRow]); a refused value keeps its editor
/// open with the message. An accepted one is reported ([MzCellEditEnd])
/// and the app writes it, as a `Form`'s fields report and the app saves.
/// In [MzEditMode.row] and [MzEditMode.batch] the app stages it and hands
/// its staged values back ([pending]); the table paints them with the
/// dirty mark, and reports a row's end ([MzRowEditEnd], row mode). The
/// validation results the app keeps are handed back too ([errors]).
///
/// The table keeps only the draft (`MzTableController.draft`), as a
/// `TextField` keeps only its controller's text. Without [onEdit]
/// nothing is reported. Rows are named by their key, else their index
/// ([MzTableDelegate.rowKey]): give an editable table keys so an edit,
/// its staged values and its results follow their row as rows move.
@immutable
class MzTableEditing with Diagnosticable {
  /// Editing with these callbacks; every one is optional.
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

  /// The editor of a column; null for none. Defaults to the column's
  /// `MzColumn.editor`.
  ///
  /// Compared by identity, as `SliverChildBuilderDelegate` compares its
  /// builder: a new function rebuilds every row, so keep it stable (a
  /// method tear-off or a top-level function, not a closure made in
  /// `build`).
  final MzCellEditorBuilder? Function(MzColumn column)? editorFor;

  /// How edits reach the app: per cell, per row, or in a batch.
  final MzEditMode mode;

  /// Which editors a row edit ([MzEditMode.row]) shows: only the active
  /// cell's (the default; the row's other cells paint their pending
  /// values), or with [MzRowEditors.all] the editor of every editable cell
  /// of the row at once. Either way Tab and Shift+Tab move between the
  /// row's editable cells, and the row's end is reported as a whole
  /// ([MzRowEditEnd]).
  final MzRowEditors rowEditors;

  /// Turns typed text into the column's value; a thrown [FormatException]
  /// refuses the text with its message (any other error is a bug and goes
  /// on to the framework). Defaults to the column's [MzColumn.parse], else
  /// the text itself.
  final Object? Function(MzColumn column, String text)? parse;

  /// Checks a value for the cell of a row (its index): null accepts
  /// it, a `String` or an error [MzValidation] refuses it, a warning or
  /// info [MzValidation] accepts it with a note
  /// ([MzCellEditEnd.validation]). Defaults to the column's
  /// `MzColumn.validate`.
  final Object? Function(int row, MzColumn column, Object? value)? validate;

  /// Checks a row's new values together: in [MzEditMode.cell] each value
  /// as it commits (an error refuses it), in [MzEditMode.row] the row's
  /// values as its edit ends ([MzRowEditEnd.validation]). A batch
  /// ([MzEditMode.batch]) is the app's to check as it saves.
  final MzRowValidator? validateRow;

  /// Called with each phase of an edit the user makes: [MzCellEditStart],
  /// [MzCellEditUpdate], [MzCellEditEnd] and, in [MzEditMode.row],
  /// [MzRowEditEnd]. Never called for an edit code or new data ends.
  final ValueChanged<MzCellEditEvent>? onEdit;

  /// The values the app staged ([MzEditMode.row], [MzEditMode.batch]), by
  /// row key (the row's index without keys), then column id: each cell
  /// shows its value with the dirty mark, and its editor starts from it.
  /// The app's data, as `DataRow.selected` is: the table keeps no copy and
  /// reads it only for the rows it shows.
  final Map<Object, Map<Object, Object?>> pending;

  /// The validation results the app keeps, by row key (the row's index
  /// without keys), then column id: each cell is framed in its result's
  /// colour ([MzTableCellThemeData.errorColor], `warningColor`,
  /// `infoColor`), and its tooltip and screen reader hint tell the
  /// message.
  final Map<Object, Map<Object, MzValidation>> errors;

  /// Cells whose edits are currently saving, by row key (the row's index
  /// without keys) to the set of saving column ids.
  ///
  /// Saving cells paint a non-blocking indicator (controlled by [savingStyle],
  /// [savingPainter], and [MzTableCellThemeData]) and remain editable.
  final Map<Object, Set<Object>> saving;

  /// Per-table override for the built-in saving indicator style; overrides
  /// [MzTableCellThemeData.savingStyle]. Set to [MzCellSavingStyle.none] to
  /// opt out with zero animation cost.
  final MzCellSavingStyle? savingStyle;

  /// Per-table custom canvas painter for saving cells; overrides
  /// [MzTableCellThemeData.savingPainter] and [savingStyle].
  final MzCellSavingPainter? savingPainter;

  /// How pointer taps open an editable cell's editor. Defaults to
  /// [MzEditTrigger.focusedTap].
  final MzEditTrigger trigger;

  /// Whether opening a text-based editor (by tap, double-tap, F2, Enter, or
  /// Tab — not by typing a replacement character) selects all existing text.
  /// Defaults to `false`.
  final bool selectAllOnEdit;

  /// Where focus moves after committing a cell edit with Enter in
  /// [MzEditMode.cell] or [MzEditMode.batch]. Defaults to [MzEnterMove.stay].
  final MzEnterMove enterMove;

  /// Whether Tab and Shift+Tab skip read-only and feature columns even when
  /// committing from Enter mode (an edit started by typing directly on a
  /// focused cell). Defaults to `false`.
  final bool tabToEditable;

  /// Called when the fill handle is dragged (or Ctrl/Cmd+D fills down,
  /// Alt+Shift+Down or Up fills a row); with it the active range shows the
  /// handle.
  final ValueChanged<MzCellFill>? onFill;

  /// Called for Ctrl/Cmd+Z ([MzUndoIntent]): the app undoes (undo state is
  /// the data's), as `UndoHistoryController.onUndo` tells its listeners.
  final ValueChanged<MzEditUndo>? onUndo;

  /// Called for Ctrl/Cmd+Y and Ctrl/Cmd+Shift+Z ([MzRedoIntent]).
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

  /// Default keyboard navigation enabled when a table turns on editing without
  /// explicit `navigation:` (kept on the settings object so unused editing
  /// tree-shakes `MzTableNavigation` and `MzTableKeys` out of bare web
  /// bundles).
  @internal
  MzTableNavigation get defaultNavigation => const MzTableNavigation.cells();
}

/// How serious a validation result ([MzValidation]) is.
enum MzValidationSeverity {
  /// The value is wrong: it is not reported, and the editor keeps the
  /// message until the user corrects or cancels the edit.
  error,

  /// The value is reported, and the cell is marked with the message (a
  /// figure over budget, a date in the past).
  warning,

  /// The value is reported, and the cell carries the message as a note.
  info,
}

/// What a validator says about a value: a [message] with a [severity].
@immutable
final class MzValidation {
  /// A result of [severity] with [message].
  const MzValidation(this.message, this.severity);

  /// An error: the value is not reported.
  const MzValidation.error(this.message) : severity = .error;

  /// A warning: the value is reported and the cell is marked.
  const MzValidation.warning(this.message) : severity = .warning;

  /// An info note: the value is reported and the cell carries [message].
  const MzValidation.info(this.message) : severity = .info;

  /// What the user reads.
  final String message;

  /// How serious it is.
  final MzValidationSeverity severity;

  /// Whether the value is refused (an [MzValidationSeverity.error]).
  bool get isError => severity == MzValidationSeverity.error;

  /// The result a validator returned: null when the value is fine, a
  /// `String` is an error with that message, an [MzValidation] is itself.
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

/// Checks the value an editor commits for the cell of row [row].
typedef MzCellValidator = Object? Function(int row, Object? value);

/// What [result] says in words (a cell's tooltip, and what screen readers
/// hear after its text).
@internal
String mzValidationText(MzValidation result, MzTableLocalizations strings) =>
    switch (result.severity) {
      MzValidationSeverity.error => result.message,
      MzValidationSeverity.warning => strings.validationWarning(result.message),
      MzValidationSeverity.info => strings.validationInfo(result.message),
    };

/// The value being typed or picked in a table's open editor: the cell it
/// is for and either a [TextEditingController] (a text editor) or an
/// [Object] value (a checkbox, choice or date editor).
class MzEditDraft extends ChangeNotifier {
  /// An empty draft.
  MzEditDraft();

  /// The cell being edited, or null when no editor is open.
  MzTableVicinity? get cell => _cell;
  MzTableVicinity? _cell;

  /// The text editor's controller, while the draft is a text editor's.
  TextEditingController? get text => _texts ? _text : null;
  TextEditingController? _text;
  bool _texts = false;

  /// The value of a non-text editor.
  Object? get value => _value;
  Object? _value;
  bool _customValue = false;

  /// Whether [value] was explicitly written after [begin] (for custom editors
  /// using `MzCellEditorController.setValue` on columns that also have text).
  @internal
  bool get hasCustomValue => _customValue;

  /// Clears [hasCustomValue] when the text controller takes precedence again.
  @internal
  void clearCustomValue() => _customValue = false;

  /// The text the edit started from.
  String? get initialText => _initialText;
  String? _initialText;

  /// The message of the value the checks refused; null for none.
  String? get error => _error;
  String? _error;
  set error(String? value) {
    if (value == _error) return;
    _error = value;
    notifyListeners();
  }

  /// Whether the edit began by typing (a spreadsheet's Enter mode).
  bool get entering => _entering;
  bool _entering = false;
  set entering(bool value) {
    if (value == _entering) return;
    _entering = value;
    notifyListeners();
  }

  /// Whether the edit moved on to this cell from another editor (Tab or
  /// an arrow).
  bool get moved => _moved;
  bool _moved = false;

  /// Whether the draft is for [cell].
  bool holds(MzTableVicinity cell) =>
      _cell?.column == cell.column && isRow(cell.row, cell.rowKey);

  /// Whether the draft is for row [row] whose key is [rowKey].
  bool isRow(int row, Object? rowKey) => switch (_cell) {
    final c? => c.rowKey != null ? c.rowKey == rowKey : c.row == row,
    null => false,
  };

  /// Starts a draft of [cell].
  void begin(
    MzTableVicinity cell, {
    Object? value,
    String? text,
    String? typed,
    bool moved = false,
  }) {
    _cell = cell;
    _value = value;
    _customValue = false;
    _initialText = text ?? typed;
    _texts = text != null;
    if (text != null) {
      (_text ??= TextEditingController()).value = TextEditingValue(text: text);
    }
    _error = null;
    _entering = false;
    _moved = moved;
    notifyListeners();
  }

  /// Sets the non-text value, clearing any validation error.
  set value(Object? value) {
    if (value == _value && _error == null && _customValue) return;
    _value = value;
    _customValue = true;
    _error = null;
    notifyListeners();
  }

  /// Whether the table is updating this draft inside `didUpdateWidget` (build
  /// phase), where `OverlayPortalController.show`/`hide` and synchronous
  /// listener notifications cannot run (as `ScrollPosition.correctPixels`).
  @internal
  bool inBuild = false;

  @override
  void notifyListeners() {
    if (!inBuild) super.notifyListeners();
  }

  /// Drops the draft.
  void clear() {
    if (_cell == null) return;
    _texts = _entering = _moved = _customValue = false;
    _cell = _value = _initialText = _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _text?.dispose();
    super.dispose();
  }

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzEditDraft')}(${_cell ?? 'closed'}'
      '${text == null ? '' : ', "${text!.text}"'})';
}
