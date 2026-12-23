import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart';
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/navigation/mz_cell_moves.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/rows/mz_row_reordering.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';

/// The editing role of the table's keys (§2.9): opening, typing into,
/// committing and canceling a cell's editor, row edits, and the fill
/// keys and the fill handle's report, mixed into `MzTableKeysState` as
/// `EditableTextState` mixes in its `TextSelectionDelegate` role
/// (widgets/editable_text.dart).
///
/// The open edit is a pure read: the cursor is active on a cell that
/// edits, and the draft is that cell's. Every report comes from an input
/// handler here (a key, a press, an editor's commit); code that moves the
/// cursor or the draft reports nothing (rule 5).
@internal
mixin MzTableEditActions on State<MzTableKeys> {
  // ---- What the keys give the editing role --------------------------------

  /// Returns whether row [index] takes the focus (an enabled data row).
  @protected
  bool rowEnabled(int index);

  /// The keys' grid of cells, as the moves read it.
  @protected
  MzCellGrid cellGrid();

  /// Returns whether shown column [column] of [row] starts its cell: a merged
  /// cell before it does not cover it (an editor's Tab skips covered cells).
  @protected
  bool startsCell(int row, int column);

  /// The cursor's (row, column index), clamped where it is read, or null.
  @protected
  (int, int)? cursorAt();

  /// Whether the selection takes cell ranges.
  @protected
  bool get cellsSelectable;

  /// Whether cell selection holds multi-cell ranges.
  @protected
  bool get rangesSelectable;

  /// Whether an open menu of the table holds the keyboard focus: its keys
  /// are its own, so typing edits no cell.
  bool get menuHoldsFocus;

  /// Moves the cursor to [row] and the column at index [column], reported
  /// with [cause]; a key's move is said on iOS unless not [announce].
  @protected
  void focusCell(
    int row,
    int column, {
    SelectionChangedCause cause = SelectionChangedCause.keyboard,
    bool announce = true,
  });

  /// Moves the cursor by [move], extending the range with [extend].
  @protected
  void moveCursor(MzTableMove move, {required bool extend});

  /// Reports the range change from [before].
  @protected
  void reportRange(
    List<MzCellRange> before, {
    bool columns = false,
    SelectionChangedCause cause = SelectionChangedCause.keyboard,
  });

  /// The range a key acts on: the last range, else the focused cell.
  @protected
  MzCellRange? actedRange();

  /// Escape with no edit: closes the menu, else clears the range.
  @protected
  void dismiss();

  // ---- Editing ------------------------------------------------------------

  MzEditDraft get draft => widget.controller.draft;

  MzTableEditing? get _editing => widget.editing;

  bool _committing = false;

  /// Whether [draftInput] holds an already-parsed value rather than raw text.
  @protected
  bool get draftPicked => draft.text == null || draft.hasCustomValue;

  @protected
  bool get rowMode => _editing?.mode == MzEditMode.row;

  /// The shown leaf column [id], or null.
  @protected
  MzColumn? leafOf(Object id) {
    for (final column in widget.leaves) {
      if (column.id == id) return column;
    }
    return null;
  }

  MzCellEditorBuilder? editorOf(MzColumn column) =>
      MzTableEditScope.editorOf(_editing, column);

  /// Returns whether [column] is one the table adds for a feature of its own
  /// (row numbers, the selection's checkbox, the row drag handle): it holds no
  /// data, so it never edits (even when `editorFor` gives every column an
  /// editor), copies, takes a paste or joins a range.
  @protected
  bool isFeatureColumn(MzColumn column) =>
      column.rowNumberStart != null ||
      column.id == widget.selection?.checkboxColumn?.id ||
      column.id == MzRowReordering.handleColumnId;

  /// The shown column a range or a copy takes for shown column [at]: [at],
  /// or for a feature column the nearest data column beside it (the one
  /// after it first, never a minimized one); null with none.
  @protected
  int? dataColumnAt(int at) {
    final leaves = widget.leaves;
    bool data(int i) =>
        i >= 0 &&
        i < leaves.length &&
        !isFeatureColumn(leaves[i]) &&
        (i == at || !leaves[i].minimized);
    for (var d = 0; d < leaves.length; d++) {
      if (data(at + d)) return at + d;
      if (data(at - d)) return at - d;
    }
    return null;
  }

  /// Returns whether the cell of [row] in column [id] edits: an enabled data
  /// row, its column shown and with an editor, and the keys' `canActivate`
  /// allowing it.
  @protected
  bool editsAt(int row, Object id) {
    if (_editing == null) return false;
    final rows = widget.delegate;
    if (row < 0 ||
        row >= rows.rowCount ||
        !rows.rowKindAt(row).isRow ||
        !rowEnabled(row)) {
      return false;
    }
    final column = leafOf(id);
    if (column == null ||
        !MzTableKeysState.takesKeys(column) ||
        isFeatureColumn(column) ||
        editorOf(column) == null) {
      return false;
    }
    final canActivate = widget.navigation?.canActivate;
    return canActivate == null ||
        canActivate(
          MzTableVicinity(row: row, column: id, rowKey: rows.rowKey(row)),
        );
  }

  /// The cell that shows the open editor, or null: derived from the
  /// cursor, the draft and the inputs, never written back (a cell that
  /// stops editing, its column hidden or its row disabled or gone, shows
  /// no editor while the cursor keeps the address code set; lead ruling
  /// on st4e).
  @protected
  MzTableVicinity? get openCell {
    final position = widget.controller.cursor.value;
    final id = position?.column;
    if (position == null || !position.active || id == null) return null;
    final row = widget.rowOf(MzScreenPointer.cursor(position));
    if (row == null) return null;
    final cell = MzTableVicinity(
      row: row,
      column: id,
      rowKey: widget.delegate.rowKey(row),
    );
    return draft.holds(cell) && editsAt(row, id) ? cell : null;
  }

  /// What the open editor commits from the table's side (a press
  /// elsewhere, Tab): the draft's text, else its value.
  @protected
  Object? get draftInput => draft.text == null || draft.hasCustomValue
      ? draft.value
      : draft.text!.text;

  Map<Object, Object?>? _pendingOf(int row) =>
      _editing?.pending[MzTableEditScope.identityOf(
        row,
        widget.delegate.rowKey(row),
      )];

  /// The value [cell]'s editor starts from (`MzTableEditScope.startOf`).
  Object? editValueOf(MzTableVicinity cell) {
    final column = leafOf(cell.column);
    if (column == null) return null;
    return MzTableEditScope.startOf(column, cell.row, _pendingOf(cell.row)).$1;
  }

  // Starts the draft of [cell] (its value, and a text editor's text:
  // [typed], else the cell's), reporting nothing; [moved] when the edit
  // moved on to it by Tab or an arrow key.
  void _seed(
    MzTableVicinity cell, {
    String? typed,
    bool moved = false,
    Map<Object, Object?> staged = const {},
  }) {
    final column = leafOf(cell.column)!;
    final (value, text) = MzTableEditScope.startOf(column, cell.row, {
      ...?_pendingOf(cell.row),
      ...staged,
    });
    final texts = text != null;
    draft.begin(
      cell,
      value: value,
      text: texts ? typed ?? text : null,
      typed: typed,
      moved: moved,
    );
    if (typed != null && texts) {
      draft
        ..text!.selection = TextSelection.collapsed(offset: typed.length)
        // Begun by typing: Enter mode, as a spreadsheet's.
        ..entering = true;
    } else if (texts && (_editing?.selectAllOnEdit ?? false)) {
      draft.text!.selection = TextSelection(
        baseOffset: 0,
        extentOffset: draft.text!.text.length,
      );
    }
  }

  /// Code made the cursor active on a cell: its editor opens with the
  /// cell's value, as a `TextField` follows its controller; nothing is
  /// reported.
  @protected
  void cursorChanged() {
    final position = widget.controller.cursor.value;
    final id = position?.column;
    if (position == null || !position.active || id == null) return;
    final row = widget.rowOf(MzScreenPointer.cursor(position));
    if (row == null || !editsAt(row, id)) return;
    final cell = MzTableVicinity(
      row: row,
      column: id,
      rowKey: widget.delegate.rowKey(row),
    );
    if (draft.holds(cell)) return;
    _seed(cell);
    // When the row is already mounted, reveal an off-screen column into view
    // so custom editors using autofocus (no explicit requestFocus) show.
    final seen = draft.inBuild ? null : widget.view.rowsInView;
    if (seen != null && row >= seen.first && row <= seen.last) {
      unawaited(widget.view.revealCell(row, id));
    }
    // An edit code opens: the table takes the focus before its editor
    // does, so the focus comes back to the table's keys when the app
    // takes the editor away (a detached node hands its focus to its
    // scope's previous child, `FocusAttachment.detach`), as when the user
    // opened it from the table.
    if (widget.navigation != null && !widget.focusNode.hasFocus) {
      widget.focusNode.requestFocus();
    }
  }

  /// The user opens the editor of [column] in [row]: the cursor moves
  /// there, active, and the edit's start is reported ([MzCellEditStart],
  /// with [MzCellEditUpdate] for the [typed] text it begins with); [moved]
  /// when an edit moves on to it by Tab or an arrow key.
  @protected
  bool beginEdit(
    int row,
    Object column, {
    required SelectionChangedCause cause,
    String? typed,
    bool moved = false,
  }) {
    if (!editsAt(row, column)) return false;
    widget.onDismissTip?.call();
    final rows = widget.delegate;
    final pointer = MzScreenPointer.at(rows, row);
    final at = widget.leaves.indexWhere((c) => c.id == column);
    if (widget.navigation != null) focusCell(row, at, cause: cause);
    if (!mounted) return false;
    final liveRow = widget.rowOf(pointer);
    if (liveRow == null || !editsAt(liveRow, column)) return false;
    final key = widget.delegate.rowKey(liveRow);
    final cell = MzTableVicinity(row: liveRow, column: column, rowKey: key);
    _seed(cell, typed: typed, moved: moved);
    widget.controller.cursor.value = MzCellPosition(
      row: liveRow,
      rowKey: key,
      column: column,
      active: true,
      byKeyboard: cause == SelectionChangedCause.keyboard,
    );
    if (!mounted || !draft.holds(cell)) return false;
    final onEdit = _editing?.onEdit;
    onEdit?.call(
      MzCellEditStart(
        row: liveRow,
        rowKey: key,
        columnId: column,
        value: editValueOf(cell),
      ),
    );
    if (!mounted || !draft.holds(cell)) return true;
    if (draft.text case final text? when typed != null) {
      onEdit?.call(
        MzCellEditUpdate(
          row: liveRow,
          rowKey: key,
          columnId: column,
          text: text.value,
        ),
      );
    }
    return true;
  }

  /// The focused cell, when it edits; in row focus, the row's first cell that
  /// edits.
  ///
  /// Null while an editor is open.
  @protected
  (int, Object)? focusedEditCell() {
    if (_editing == null || openCell != null) return null;
    final at = cursorAt();
    if (at == null) return null;
    final row = at.$1;
    final id = widget.leaves[at.$2].id;
    if (editsAt(row, id)) return (row, id);
    if (widget.navigation?.focusMode != MzCellFocusMode.row) return null;
    final grid = cellGrid();
    for (var i = 0; i < widget.leaves.length; i++) {
      if (grid.startOf(row, i) != i) continue;
      final column = widget.leaves[i];
      if (editsAt(row, column.id)) return (row, column.id);
    }
    return null;
  }

  /// Enter, F2 or typing on the focused cell: opens its editor.
  @protected
  bool editFocused({String? typed}) {
    final at = focusedEditCell();
    if (at == null) return false;
    return beginEdit(
      at.$1,
      at.$2,
      cause: SelectionChangedCause.keyboard,
      typed: typed,
    );
  }

  /// A key on the table's focus that no shortcut took: a printable character
  /// opens the focused cell's editor with it.
  ///
  /// One typed before the editor took the focus (faster than a frame) goes on
  /// in the draft's text.
  @protected
  KeyEventResult typedKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _editing == null || menuHoldsFocus) {
      return KeyEventResult.ignored;
    }
    final character = event.character;
    final keyboard = HardwareKeyboard.instance;
    // A command chord is no text; with Alt it is (AltGr is Control+Alt on
    // Windows and Linux, Option types characters on Apple), as the 1.x table.
    final command =
        (keyboard.isControlPressed || keyboard.isMetaPressed) &&
        !keyboard.isAltPressed;
    if (character == null ||
        character.isEmpty ||
        command ||
        character.runes.any((r) => r < 0x20 || r == 0x7f)) {
      return KeyEventResult.ignored;
    }
    if (openCell case final open?) {
      final text = draft.text;
      if (text == null) return KeyEventResult.ignored;
      final typed = text.text + character;
      text.value = TextEditingValue(
        text: typed,
        selection: TextSelection.collapsed(offset: typed.length),
      );
      editTyped(open, text.value);
      return KeyEventResult.handled;
    }
    return editFocused(typed: character)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  /// The text of [cell]'s editor changed ([MzEditChangedIntent]): reported
  /// as [MzCellEditUpdate].
  void editTyped(MzTableVicinity cell, TextEditingValue value) {
    final open = openCell;
    if (open == null || !draft.holds(cell)) return;
    if (value.text != draft.initialText) draft.markModified();
    _editing!.onEdit?.call(
      MzCellEditUpdate(
        row: open.row,
        rowKey: open.rowKey,
        columnId: open.column,
        text: value,
      ),
    );
  }

  Map<Object, Object?> _rowValues(int row, Map<Object, Object?> overrides) {
    final pending = _pendingOf(row);
    final out = <Object, Object?>{};
    for (final col in widget.plan.allLeaves) {
      if (isFeatureColumn(col)) continue;
      if (overrides.containsKey(col.id)) {
        out[col.id] = overrides[col.id];
      } else {
        out[col.id] = MzTableEditScope.startOf(col, row, pending).$1;
      }
    }
    return Map<Object, Object?>.unmodifiable(out);
  }

  // Parses and validates [input] for [cell]: the value and its result
  // (an error refuses it). When [picked] is true, [input] is already a
  // chosen option value (e.g. from a choice or date picker) rather than raw
  // typed text, so string parsing is skipped. When [unchanged] is true and the
  // column has a typed value accessor, [oldValue] is preserved directly so
  // lossy display/editor formatting (e.g. dates with time-of-day, non-finite
  // numbers, unknown choices, or null booleans) is not corrupted on traversal.
  (Object?, MzValidation?) _accept(
    MzTableVicinity cell,
    Object? input, {
    bool picked = false,
    bool unchanged = false,
    Object? oldValue,
  }) {
    final (editing, column) = (_editing!, leafOf(cell.column)!);
    var value = input;
    if (unchanged &&
        (column.value != null ||
            column.rawEditValue != null ||
            draft.text == null)) {
      value = oldValue;
    } else if (!picked && input is String) {
      try {
        value = editing.parse != null
            ? editing.parse!(column, input)
            : (column.parse != null ? column.parse!(input) : input);
      } on FormatException catch (error) {
        return (null, MzValidation.error(error.message));
      }
    }
    var result = MzValidation.of(
      editing.validate != null
          ? editing.validate!(cell.row, column, value)
          : column.validate?.call(cell.row, value),
    );
    if ((result == null || !result.isError) &&
        editing.mode == MzEditMode.cell &&
        editing.validateRow != null) {
      final row = MzValidation.of(
        editing.validateRow!(
          cell.row,
          _rowValues(cell.row, {column.id: value}),
        ),
      );
      if (row != null && row.isError) return (value, row);
      result ??= row;
    }
    return (value, result);
  }

  void _reportEnd(
    MzTableVicinity cell,
    Object? oldValue,
    Object? value,
    MzCellEditEndReason reason, {
    MzValidation? validation,
    ValueChanged<MzCellEditEvent>? onEdit,
  }) => (onEdit ?? _editing?.onEdit)?.call(
    MzCellEditEnd(
      row: cell.row,
      rowKey: cell.rowKey,
      columnId: cell.column,
      oldValue: oldValue,
      value: value,
      reason: reason,
      validation: validation,
    ),
  );

  /// An editor commits [input] for [cell] ([MzCommitEditIntent]): parsed,
  /// validated and reported ([MzCellEditEnd]); returns the message that refuses
  /// it (the editor stays open with it), or null.
  ///
  /// A cell that no longer shows its editor (its row or column left, its row
  /// disabled) takes nothing.
  String? commitEdit(
    MzTableVicinity cell,
    Object? input,
    MzCellEditEndReason reason, {
    bool picked = false,
  }) {
    final open = openCell;
    if (open == null || !draft.holds(cell)) return null;
    final checkbox =
        reason == MzCellEditEndReason.tap &&
        leafOf(open.column)?.editorKind == MzCellEditorKind.checkbox &&
        (draft.value == true || draft.value == 1) !=
            (input == true || input == 1);
    if (rowMode && (checkbox || picked)) {
      final (value, result) = _accept(open, input, picked: picked);
      if (result != null && result.isError) {
        return draft.error = result.message;
      }
      final oldValue = editValueOf(open);
      if (picked) {
        _seed(open, moved: true, staged: {open.column: value});
      } else {
        draft.value = value;
      }
      _reportEnd(open, oldValue, value, reason, validation: result);
      return null;
    }
    final enterMove = reason == MzCellEditEndReason.enter && !rowMode
        ? (_editing?.enterMove ?? MzEnterMove.stay)
        : MzEnterMove.stay;
    final target = switch (enterMove) {
      MzEnterMove.stay => null,
      MzEnterMove.down => _editTarget(open, MzTableMove.down, editable: false),
      MzEnterMove.nextEditable => _editTarget(
        open,
        MzTableMove.nextCell,
        editable: true,
      ),
    };
    final at = target == null
        ? null
        : MzScreenPointer.at(widget.delegate, target.row);
    final targetId = target == null ? null : widget.leaves[target.column].id;
    final error = commitOpen(
      open,
      input,
      reason,
      focusTable: reason != MzCellEditEndReason.focusLeft,
      picked: picked || draftPicked,
    );
    if (error != null || !mounted || target == null || openCell != null) {
      return error;
    }
    final row = widget.rowOf(at!);
    final liveCol = widget.leaves.indexWhere((c) => c.id == targetId);
    if (row != null && liveCol >= 0 && widget.navigation != null) {
      focusCell(row, liveCol);
    }
    return null;
  }

  /// Commits [input] for the open cell [open]: reported ([MzCellEditEnd]) and
  /// the edit closed, the table taking the focus back with [focusTable]; in row
  /// mode the row's edit ends too with [endsRow] ([MzRowEditEnd]).
  ///
  /// A refused value stays in the draft with its message; returns it.
  @protected
  String? commitOpen(
    MzTableVicinity open,
    Object? input,
    MzCellEditEndReason reason, {
    bool focusTable = true,
    bool close = true,
    bool? endsRow,
    bool picked = false,
  }) {
    if (_committing) return null;
    final oldValue = editValueOf(open);
    final unchanged =
        !picked &&
        !draft.hasCustomValue &&
        !draft.modified &&
        (draft.text == null
            ? input == draft.value
            : input == draft.initialText);
    final (value, result) = _accept(
      open,
      input,
      picked: picked,
      unchanged: unchanged,
      oldValue: oldValue,
    );
    if (result != null && result.isError) {
      return draft.error = result.message;
    }
    final onEdit = _editing?.onEdit;
    final shouldEndRow =
        rowMode && (endsRow ?? reason != MzCellEditEndReason.tab);
    _committing = true;
    try {
      if (close) _close(focusTable: focusTable);
      if (!mounted) return null;
      _reportEnd(
        open,
        oldValue,
        value,
        reason,
        validation: result,
        onEdit: onEdit,
      );
      if (mounted && shouldEndRow) {
        _endRow(
          open.row,
          open.column,
          reason,
          rowKey: open.rowKey,
          committed: value == oldValue ? const {} : {open.column: value},
        );
      }
      return null;
    } finally {
      _committing = false;
    }
  }

  // Closes the open edit: the cursor stays on the cell, inactive (in row
  // focus on the row's first column, where the keys keep it), and the
  // draft goes with the active flag (the table's one rule: no draft
  // while the cursor is not active); the table takes the focus back with
  // [focusTable].
  void _close({required bool focusTable}) {
    final cursor = widget.controller.cursor;
    if (cursor.value case final position? when position.active) {
      final rowFocus =
          widget.navigation?.focusMode == MzCellFocusMode.row &&
          widget.leaves.isNotEmpty;
      cursor.value = position.copyWith(
        active: false,
        column: rowFocus
            ? MzTableKeysState.rowFocusColumn(widget.leaves)!.id
            : position.column,
      );
    }
    if (focusTable && widget.navigation != null) {
      widget.focusNode.requestFocus();
    }
  }

  /// Code commits the open edit (`MzTableController.endEdit`): the draft's
  /// text (a text editor's), else its value, as the editor's Enter
  /// commits it; returns the message that refuses it, or null.
  String? commitDraft() {
    final open = openCell;
    if (open == null || !draft.holds(open)) return null;
    return commitOpen(
      open,
      draftInput,
      MzCellEditEndReason.enter,
      picked: draftPicked,
    );
  }

  /// An editor cancels the edit of [cell] ([MzCancelEditIntent]); in a
  /// row edit its picker closed without a pick: the row's edit goes on,
  /// on the cell, the picker waiting, as the 1.x table.
  void cancelEdit(MzTableVicinity cell) {
    final open = openCell;
    if (open == null || !draft.holds(cell)) return;
    if (rowMode) {
      return draft.begin(
        open,
        value: draft.value,
        text: draft.text?.text,
        moved: true,
      );
    }
    _cancelOpen(open);
  }

  // Escape in an editor: the edit ends cancelled ([MzCellEditEnd] with
  // its value unchanged), in row mode the row's too.
  void _cancelOpen(MzTableVicinity open) {
    final value = editValueOf(open);
    final onEdit = _editing?.onEdit;
    final wasRowMode = rowMode;
    _close(focusTable: true);
    if (!mounted) return;
    _reportEnd(open, value, value, MzCellEditEndReason.escape, onEdit: onEdit);
    if (mounted && wasRowMode && rowMode) {
      _endRow(
        open.row,
        open.column,
        MzCellEditEndReason.escape,
        rowKey: open.rowKey,
      );
    }
  }

  // Reports the end of the edit of [row] from [column] by [reason]
  // ([MzRowEditEnd]): the row's staged values ([MzTableEditing.pending])
  // with the one just [committed].
  void _endRow(
    int row,
    Object column,
    MzCellEditEndReason reason, {
    Object? rowKey,
    Map<Object, Object?> committed = const {},
  }) {
    if (!mounted) return;
    final editing = _editing;
    final onEdit = editing?.onEdit;
    if (editing == null || onEdit == null) return;
    final resolved = rowKey != null
        ? widget.rowOf(
            MzScreenPointer(row: row, rowKey: rowKey, kind: MzTableRowKind.row),
          )
        : (row >= 0 && row < widget.delegate.rowCount ? row : null);
    if (resolved == null) return;
    final values = Map<Object, Object?>.unmodifiable({
      ...?_pendingOf(resolved),
      ...committed,
    });
    final cancelled = reason == MzCellEditEndReason.escape;
    final validateRow = editing.validateRow;
    onEdit(
      MzRowEditEnd(
        row: resolved,
        rowKey: widget.delegate.rowKey(resolved),
        columnId: column,
        values: values,
        reason: reason,
        validation: cancelled || validateRow == null || values.isEmpty
            ? null
            : MzValidation.of(
                validateRow(resolved, _rowValues(resolved, values)),
              ),
      ),
    );
  }

  /// The focused row's staged values, in row mode, for Escape to drop.
  @protected
  int? pendingRowEdit() {
    if (!rowMode || openCell != null) return null;
    final at = cursorAt();
    if (at == null) return null;
    final pending = _pendingOf(at.$1);
    return pending == null || pending.isEmpty ? null : at.$1;
  }

  @protected
  void cancelNow() {
    if (widget.view.cancelActiveDrag()) return;
    if (openCell case final open?) return _cancelOpen(open);
    if (pendingRowEdit() case final row?) {
      final at = cursorAt()!;
      return _endRow(row, widget.leaves[at.$2].id, MzCellEditEndReason.escape);
    }
    dismiss();
  }

  /// A range extension (Shift and an arrow).
  ///
  /// From an Enter mode edit it commits first, as an arrow there does (a
  /// spreadsheet's); an Edit mode editor keeps the key (the action is disabled
  /// there, so the field extends its selection).
  @protected
  void extendRange(MzExtendRangeIntent intent) {
    if (openCell case final open?) {
      final error = commitOpen(
        open,
        draftInput,
        MzCellEditEndReason.arrow,
        picked: draftPicked,
      );
      if (error != null || !mounted) return;
    }
    moveCursor(intent.move, extend: true);
  }

  /// Returns whether [move] leaves an open editor: a row edit keeps the arrows
  /// in its row, so there only Tab and Shift+Tab move; for the others the
  /// action is disabled and the [Shortcuts] leave the key to the field.
  @protected
  bool movesFromEditor(MzTableMove move) =>
      !rowMode || move == .nextCell || move == .previousCell || _sideways(move);

  /// Commits any open edit on tap-away (header sort, menu open, group row);
  /// returns true when no edit remains open (or none was open).
  bool commitOpenEdit() =>
      openCell == null ||
      commitOpen(
            openCell!,
            draftInput,
            .tap,
            picked: draftPicked,
            focusTable: false,
            endsRow: rowMode,
          ) ==
          null;

  // Whether [move] is Left or Right from an open editor without a caret
  // (a choice, checkbox or date picker): it goes along the row to the next
  // cell that edits, as Tab does, and stays at the row's end.
  bool _sideways(MzTableMove move) =>
      (move == .left || move == .right) &&
      switch (leafOf(openCell!.column)?.editorKind) {
        .choice || .checkbox || .date => true,
        _ => false,
      };

  /// A key that moves from an open editor: Tab and Shift+Tab commit and move to
  /// the next or previous cell that edits, opening it (in row mode within the
  /// row, wrapping); Up and Down commit and move a row, opening the cell there.
  ///
  /// In Enter mode the moves commit and only move the focus, as in a
  /// spreadsheet.
  @protected
  void moveFromEditor(MzTableMove move) {
    final open = openCell!;
    final tab =
        move == MzTableMove.nextCell || move == MzTableMove.previousCell;
    final entering = draft.entering;
    final sideways = !entering && _sideways(move);
    final target = _editTarget(
      open,
      move,
      editable:
          (tab && (!entering || (_editing?.tabToEditable ?? false))) ||
          (sideways && !entering),
    );
    // Past the row's end the edit stays where it is.
    if (sideways &&
        target != null &&
        target.row == open.row &&
        widget.leaves[target.column].id == open.column) {
      return;
    }
    final reason = tab ? MzCellEditEndReason.tab : MzCellEditEndReason.arrow;
    final at = target == null
        ? null
        : MzScreenPointer.at(widget.delegate, target.row);
    final targetId = target == null ? null : widget.leaves[target.column].id;
    final error = commitOpen(
      open,
      draftInput,
      reason,
      picked: draftPicked,
      focusTable: target == null,
      close: target == null || entering,
      endsRow:
          rowMode && (target == null || entering || target.row != open.row),
    );
    if (!mounted || error != null || target == null) return;
    final row = widget.rowOf(at!);
    final liveCol = widget.leaves.indexWhere((c) => c.id == targetId);
    if (row == null || liveCol < 0) return _close(focusTable: true);
    if (!entering &&
        beginEdit(
          row,
          targetId!,
          cause: SelectionChangedCause.keyboard,
          moved: true,
        )) {
      return;
    }
    if (!mounted) return;
    _close(focusTable: true);
    if (mounted && widget.navigation != null) focusCell(row, liveCol);
  }

  // The cell a [move] from [open] goes to: with [editable], the next or
  // previous cell that edits (in row mode within the row, wrapping).
  MzCellMove? _editTarget(
    MzTableVicinity open,
    MzTableMove move, {
    required bool editable,
  }) {
    final column = widget.leaves.indexWhere((c) => c.id == open.column);
    if (column < 0) return null;
    if (rowMode) {
      final tab =
          move == MzTableMove.nextCell || move == MzTableMove.previousCell;
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final back = tab
          ? move == MzTableMove.previousCell
          : (move == MzTableMove.left) != rtl;
      final step = back ? -1 : 1;
      final count = widget.leaves.length;
      for (var i = 1; i <= count; i++) {
        // Tab wraps in the row; an arrow stops at its end.
        final c = tab ? (column + step * i) % count : column + step * i;
        if (c < 0 || c >= count) break;
        if (startsCell(open.row, c) && editsAt(open.row, widget.leaves[c].id)) {
          return (row: open.row, column: c, pastEnd: false);
        }
      }
      return tab ? null : (row: open.row, column: column, pastEnd: false);
    }
    final base = cellGrid();
    final grid = editable
        ? MzCellGrid(
            rowCount: base.rowCount,
            columnCount: base.columnCount,
            isRow: base.isRow,
            canFocus: (row, c) =>
                startsCell(row, c) && editsAt(row, widget.leaves[c].id),
            cellStart: base.cellStart,
            pageRows: base.pageRows,
            rtl: base.rtl,
          )
        : base;
    return mzMoveCell(grid, open.row, column, move);
  }

  /// The focused checkbox cell that edits (not in row focus): Space
  /// toggles it without opening its editor.
  @protected
  MzTableVicinity? focusedCheckbox() {
    if (_editing == null ||
        openCell != null ||
        widget.navigation?.focusMode == MzCellFocusMode.row) {
      return null;
    }
    final at = cursorAt();
    final col = at == null ? null : widget.leaves[at.$2];
    if (at == null ||
        col!.editorKind != MzCellEditorKind.checkbox ||
        !editsAt(at.$1, col.id)) {
      return null;
    }
    return MzTableVicinity(
      row: at.$1,
      column: col.id,
      rowKey: widget.delegate.rowKey(at.$1),
    );
  }

  /// Space on a checkbox cell: reports the other value ([MzCellEditEnd]
  /// alone), as a click on its checkbox does.
  @protected
  void toggleFocusedCheckbox() {
    final cell = focusedCheckbox();
    if (cell == null) return;
    final shown = editValueOf(cell);
    final (value, result) = _accept(cell, !(shown == true || shown == 1));
    if (result != null && result.isError) return;
    _reportEnd(
      cell,
      shown,
      value,
      MzCellEditEndReason.enter,
      validation: result,
    );
    if (mounted && rowMode) {
      _endRow(
        cell.row,
        cell.column,
        MzCellEditEndReason.enter,
        rowKey: cell.rowKey,
        committed: {cell.column: value},
      );
    }
  }

  // ---- Fill -----------------------------------------------------------------

  // The range the fill keys act on: the last range, else the focused
  // cell.
  MzCellRange? _fillRange() {
    if (_editing?.onFill == null || openCell != null) return null;
    return actedRange();
  }

  // The next data row from [from] in the direction [step], or null.
  int? _dataRowFrom(int from, int step) {
    final rows = widget.delegate;
    var at = from + step;
    while (at >= 0 && at < rows.rowCount && !rows.rowKindAt(at).isRow) {
      at += step;
    }
    return at >= 0 && at < rows.rowCount ? at : null;
  }

  /// Ctrl/Cmd+D: the range's top row fills the rows below it; a range of one
  /// row, as in a spreadsheet, fills from the data row above it.
  ///
  /// The source and the row the fill goes to.
  @protected
  (MzCellRange, int)? fillDownPlan() {
    final range = _fillRange();
    if (range == null) return null;
    var (top, bottom) = range.rows;
    final rows = widget.delegate;
    if (top == bottom) {
      final above = _dataRowFrom(top, -1);
      if (above == null) return null;
      top = above;
    } else {
      while (top <= bottom &&
          top < rows.rowCount &&
          !rows.rowKindAt(top).isRow) {
        top++;
      }
      if (top > bottom || top >= rows.rowCount) return null;
    }
    return (
      MzCellRange(top, range.anchorColumn, top, range.focusColumn),
      bottom,
    );
  }

  @protected
  void fillDown() {
    if (fillDownPlan() case (final source, final to)) _fill(source, to);
  }

  /// Alt+Shift+Down or Up: the range fills the data row below (or above)
  /// it, as a drag of the fill handle over that row does.
  @protected
  (MzCellRange, int)? fillRowPlan({required bool up}) {
    final range = _fillRange();
    if (range == null) return null;
    final (top, bottom) = range.rows;
    final next = up ? _dataRowFrom(top, -1) : _dataRowFrom(bottom, 1);
    return next == null ? null : (range, next);
  }

  @protected
  void fillRow({required bool up}) {
    if (fillRowPlan(up: up) case (final source, final to)) {
      if (_fill(source, to) case final target?) {
        _selectFilled(target, SelectionChangedCause.keyboard);
      }
    }
  }

  void fillTo(MzCellRange source, int to) {
    if (_editing?.onFill == null ||
        openCell != null ||
        source.rectIn(widget.leaves, widget.plan.allLeaves) == null) {
      return;
    }
    if (_fill(source, to) case final target? when mounted) {
      _selectFilled(target, SelectionChangedCause.drag);
    }
  }

  void _selectFilled(MzCellRange target, SelectionChangedCause cause) {
    if (!mounted || (cellsSelectable && !rangesSelectable)) return;
    final ranges = widget.controller.range;
    final before = ranges.ranges.toList();
    ranges.setRange(target);
    if (mounted && cellsSelectable) reportRange(before, cause: cause);
  }

  MzCellRange? _fill(MzCellRange source, int to) {
    final rowCount = widget.delegate.rowCount;
    final clamped = _editing?.onFill == null ? null : source.clampTo(rowCount);
    if (clamped == null) return null;
    final targetTo = to.clamp(0, rowCount - 1);
    final (top, bottom) = clamped.rows;
    if (targetTo >= top && targetTo <= bottom) return null;
    final down = targetTo > bottom;
    final next = down ? bottom + 1 : top - 1;
    MzCellRange range(int from, int far) =>
        MzCellRange(from, clamped.anchorColumn, far, clamped.focusColumn);
    final runs = down
        ? _fillRuns(next, targetTo)
        : _fillRuns(targetTo, next).reversed.toList();
    if (runs.isEmpty) return null;
    for (final (r0, r1) in runs) {
      if (!mounted) return null;
      final (near, far) = down ? (r0, r1) : (r1, r0);
      final liveFill = _editing?.onFill;
      if (liveFill == null ||
          near >= widget.delegate.rowCount ||
          far >= widget.delegate.rowCount) {
        break;
      }
      liveFill(
        MzCellFill(
          source: clamped,
          target: range(near == next ? (down ? top : bottom) : near, far),
        ),
      );
    }
    return mounted ? range(down ? top : bottom, targetTo) : null;
  }

  // The runs of rows [first] to [last] a fill writes: split at each
  // disabled data row, each holding a data row (group rows go with
  // their run).
  List<(int, int)> _fillRuns(int first, int last) {
    final rows = widget.delegate;
    final runs = <(int, int)>[];
    int? start;
    var data = false;
    for (var i = first; i <= last; i++) {
      final row = rows.rowKindAt(i).isRow;
      if (row && !rowEnabled(i)) {
        if (start != null && data) runs.add((start, i - 1));
        (start, data) = (null, false);
      } else {
        start ??= i;
        data |= row;
      }
    }
    if (start != null && data) runs.add((start, last));
    return runs;
  }
}
