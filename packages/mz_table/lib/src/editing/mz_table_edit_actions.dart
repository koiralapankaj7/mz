import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/clipboard/mz_table_clipboard_actions.dart';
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
import 'package:mz_table/src/selection/mz_selection_resolution.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';

/// The editing role of the table's keys: opening, typing into,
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
mixin MzTableEditActions on State<MzTableKeys>, MzTableClipboardActions {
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

  /// Whether an open menu of the table holds the keyboard focus: its keys
  /// are its own, so typing edits no cell.
  bool get menuHoldsFocus;

  /// Moves the cursor to [row] and the column at index [column], and unless not
  /// [selects] the selection with it, reported with [cause]; a key's move is
  /// said on iOS unless not [announce].
  @protected
  void focusCell(
    int row,
    int column, {
    SelectionChangedCause cause = SelectionChangedCause.keyboard,
    bool announce = true,
    bool selects = true,
  });

  /// Moves the cursor by [move], extending the range with [extend].
  @protected
  void moveCursor(MzTableMove move, {required bool extend});

  /// Escape with no edit: closes the menu, else leaves the focused cell alone
  /// selected.
  @protected
  void dismiss();

  // ---- Editing ------------------------------------------------------------

  MzEditDraft get draft => widget.controller.draft;

  MzTableEditing? get _editing => widget.editing;

  bool _committing = false;

  @protected
  bool get rowMode => _editing?.mode == MzEditMode.row;

  /// The shown leaf column [id], or null.
  @protected
  MzColumn? leafOf(Object id) =>
      widget.leaves.where((c) => c.id == id).firstOrNull;

  MzCellEditorBuilder? editorOf(MzColumn column) =>
      MzTableEditScope.editorOf(_editing, column);

  /// Returns whether [column] is one the table adds for a feature of its own
  /// (row numbers, the selection's checkbox, the row drag handle): it holds no
  /// data, so it never edits (even when `editorFor` gives every column an
  /// editor).
  @protected
  bool isFeatureColumn(MzColumn column) =>
      column.rowNumberStart != null ||
      column.id == widget.selection?.checkboxColumn?.id ||
      column.id == MzRowReordering.handleColumnId;

  /// The shown column a range takes for shown column [at]: [at], or for one the
  /// user may not select the nearest beside it that is ([at] on first, never a
  /// minimized one); null with none.
  @protected
  int? dataColumnAt(int at) {
    final leaves = widget.leaves;
    bool data(int i) =>
        i >= 0 &&
        i < leaves.length &&
        MzSelectionResolution.takesColumn(leaves[i]) &&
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
    return widget.navigation?.canActivate?.call(_cellAt(row, id)) ?? true;
  }

  MzTableVicinity _cellAt(int row, Object column) => MzTableVicinity(
    row: row,
    column: column,
    rowKey: widget.delegate.rowKey(row),
  );

  /// The cell that shows the open editor, or null: derived from the
  /// cursor, the draft and the inputs, never written back (a cell that
  /// stops editing, its column hidden or its row disabled or gone, shows
  /// no editor while the cursor keeps the address code set; lead ruling
  /// on st4e).
  @protected
  MzTableVicinity? get openCell => switch (_activeCell) {
    final cell? when draft.holds(cell) => cell,
    _ => null,
  };

  // The cell that edits the cursor is active on, or null.
  MzTableVicinity? get _activeCell {
    final position = widget.controller.cursor.value;
    final id = position?.column;
    if (position == null || !position.active || id == null) return null;
    final row = widget.rowOf(MzScreenPointer.cursor(position), live: true);
    return row != null && editsAt(row, id) ? _cellAt(row, id) : null;
  }

  @override
  Map<Object, Object?>? stagedOf(int row) => MzTableEditScope.stagedIn(
    widget.delegate,
    row,
    _editing,
    widget.controller.existingDraft,
  );

  // What the edit of [row] told the app, when it is open.
  MzToldValues _reportedIn(int row) =>
      draft.isRow(row, widget.delegate.rowKey(row))
      ? draft.reported.value
      : const {};

  // What the table has for [cell]: what its editor starts from.
  (Object?, String?) _startOf(MzTableVicinity cell) => MzTableEditScope.startOf(
    leafOf(cell.column)!,
    cell.row,
    stagedOf(cell.row),
  );

  /// The value [cell] holds: the one its editor starts from
  /// (`MzTableEditScope.startOf`).
  Object? editValueOf(MzTableVicinity cell) =>
      leafOf(cell.column) == null ? null : _startOf(cell).$1;

  // The value of column [id] in [row] with [staged] there: the one staged, else
  // the one the app stores; [or] when the app has no such column.
  Object? _valueIn(
    int row,
    Object id,
    Map<Object, Object?>? staged, {
    Object? or,
  }) {
    final column = widget.plan.allLeaves.where((c) => c.id == id).firstOrNull;
    return column == null
        ? or
        : MzTableEditScope.startOf(column, row, staged).$1;
  }

  // What the app itself staged of [row].
  Map<Object, Object?>? _pendingOf(int row) =>
      MzTableEditScope.stagedIn(widget.delegate, row, _editing, null);

  // What the row's edit has told the app once it hears [value] of [cell].
  // Where the app stores a column itself, what it has there next is its answer,
  // also when that is the value it had.
  MzToldValues _told(MzTableVicinity cell, Object? value) {
    final (row, id) = (cell.row, cell.column);
    final reported = _settled(row, _reportedIn(row));
    final staged = _pendingOf(row);
    final own = switch (reported[id]) {
      (value: null, before: _) => #stored,
      _ => _valueIn(row, id, staged),
    };
    return {
      ...reported,
      id: (value: (value,), before: (staged?.containsKey(id) ?? false, own)),
    };
  }

  // Whether [read] gives another value now than [was]. An object made at each
  // read, without a `==`, never equals itself, so it tells of no change.
  bool _isOther(Object? was, Object? Function() read) =>
      !mzSameValue(was, read()) && mzSameValue(read(), read());

  // What is left of the values [told] of [row] with what the app has there
  // now. It answers by staging a cell, by staging it no more, or by storing
  // another value. Once the table is [built] with it, a staged cell is an
  // answer whatever its value, and what is not answered the row holds to its
  // end: a stored value that changes later came from elsewhere.
  MzToldValues _settled(int row, MzToldValues told, {bool built = false}) {
    final staged = _pendingOf(row);
    return {
      for (final MapEntry(key: id, value: last) in told.entries)
        id: ?switch ((last.before, staged?.containsKey(id) ?? false)) {
          (final before, true) when built || !(before?.$1 ?? false) => null,
          ((true, _), false) => null,
          ((_, final own), final isStaged)
              when _isOther(own, () => _valueIn(row, id, staged, or: own)) =>
            isStaged ? null : (value: null, before: null),
          _ => built ? (value: last.value, before: null) : last,
        },
    };
  }

  /// The table is built with what the app made of the open row edit: the open
  /// editor goes on from what its cell holds now.
  @protected
  void editingBuilt() {
    final open = rowMode ? openCell : null;
    if (open == null) return;
    final reported = draft.reported;
    reported.value = _settled(open.row, reported.value, built: true);
    final (value, text) = _startOf(open);
    draft.follow((text: text, value: value));
  }

  // Starts the draft of [cell] (its value, and a text editor's text:
  // [typed], else the cell's), reporting nothing; [moved] when the edit
  // moved on to it by Tab or an arrow key, [reported] what its row's edit
  // told the app before.
  void _seed(
    MzTableVicinity cell,
    MzToldValues reported, {
    String? typed,
    bool moved = false,
  }) {
    final (value, text) = MzTableEditScope.startOf(
      leafOf(cell.column)!,
      cell.row,
      MzTableEditScope.heldOf(_pendingOf(cell.row), reported),
    );
    draft
      ..reported.value = reported
      ..begin(cell, value: value, text: text, typed: typed, moved: moved);
    if (draft.text case final field?
        when typed == null && (_editing?.selectAllOnEdit ?? false)) {
      field.selection = TextSelection(
        baseOffset: 0,
        extentOffset: field.text.length,
      );
    }
  }

  /// Code made the cursor active on a cell: its editor opens with the
  /// cell's value, as a `TextField` follows its controller; nothing is
  /// reported.
  @protected
  void cursorChanged() {
    final cell = _activeCell;
    if (cell == null || draft.holds(cell)) return;
    _seed(cell, _reportedIn(cell.row));
    // When the row is already mounted, reveal an off-screen column into view
    // so custom editors using autofocus (no explicit requestFocus) show.
    final seen = draft.inBuild ? null : widget.view.rowsInView;
    if (seen != null && cell.row >= seen.first && cell.row <= seen.last) {
      unawaited(widget.view.revealCell(cell.row, cell.column));
    }
    // An edit code opens: the table takes the focus before its editor
    // does, so the focus comes back to the table's keys when the app
    // takes the editor away (a detached node hands its focus to its
    // scope's previous child, `FocusAttachment.detach`), as when the user
    // opened it from the table.
    if (!widget.focusNode.hasFocus) widget.focusNode.requestFocus();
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
    widget.onTip?.call(null);
    final pointer = MzScreenPointer.at(widget.delegate, row);
    final reported = _reportedIn(row);
    final at = widget.leaves.indexWhere((c) => c.id == column);
    focusCell(row, at, cause: cause);
    if (!mounted) return false;
    final liveRow = widget.rowOf(pointer, live: true);
    if (liveRow == null || !editsAt(liveRow, column)) return false;
    final cell = _cellAt(liveRow, column);
    _seed(cell, reported, typed: typed, moved: moved);
    final before = widget.controller.range.ranges;
    widget.controller.cursor.value = MzCellPosition(
      row: liveRow,
      rowKey: cell.rowKey,
      column: column,
      active: true,
      byKeyboard: cause == SelectionChangedCause.keyboard,
    );
    if (mounted) reportRange(before, cause: cause);
    if (!mounted || !draft.holds(cell)) return false;
    _editing?.onEdit?.call(
      MzCellEditStart(
        row: liveRow,
        rowKey: cell.rowKey,
        columnId: column,
        value: editValueOf(cell),
      ),
    );
    if (!mounted || !draft.holds(cell)) return true;
    if (draft.text case final text? when typed != null) {
      editTyped(cell, text.value);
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
    return at != null &&
        beginEdit(at.$1, at.$2, cause: .keyboard, typed: typed);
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
    final pending = stagedOf(row);
    return Map.unmodifiable({
      for (final col in widget.plan.allLeaves)
        if (!isFeatureColumn(col))
          col.id: overrides.containsKey(col.id)
              ? overrides[col.id]
              : MzTableEditScope.startOf(col, row, pending).$1,
    });
  }

  Object? _parse(MzColumn column, String text) => switch (_editing!.parse) {
    final parse? => parse(column, text),
    null => (column.parse ?? (text) => text)(text),
  };

  // What the open edit of [cell] leaves in it with the input of [intent] (else
  // what the draft holds), and the check's result (an error refuses it). An
  // input that changes nothing leaves [held], the value the table has for the
  // cell: nothing is parsed, which could lose what its text does not show, and
  // nothing is checked, so a cell or row that was invalid before can be left. A
  // value the user picked is one to have, also when the edit began with it and
  // the cell holds another by now.
  (Object?, MzValidation?) _accept(
    MzTableVicinity cell,
    MzCommitEditIntent? intent,
    Object? held,
  ) {
    final (picked, given) = (intent?.picked ?? false, intent?.input);
    final input = intent?.fromDraft ?? true
        ? draft.input
        : (text: !picked && given is String ? given : null, value: given);
    if (!picked && draft.keeps(input)) return (held, null);
    final Object? value;
    try {
      final column = leafOf(cell.column)!;
      value = switch (input.text) {
        null => input.value,
        final text => switch (_parse(column, text)) {
          final DateTime date => MzTableEditScope.dateFor(
            column,
            cell.row,
            stagedOf(cell.row),
            date,
            typed: true,
          ),
          final value => value,
        },
      };
    } on FormatException catch (error) {
      return (null, MzValidation.error(error.message));
    }
    return mzSameValue(value, held)
        ? (held, null)
        : (value, _check(cell, value));
  }

  // Validates [value] for [cell], in cell mode with the row it would make.
  MzValidation? _check(MzTableVicinity cell, Object? value) {
    final (editing, column) = (_editing!, leafOf(cell.column)!);
    final result = MzValidation.of(
      editing.validate != null
          ? editing.validate!(cell.row, column, value)
          : column.validate?.call(cell.row, value),
    );
    final validateRow = editing.validateRow;
    if ((result?.isError ?? false) ||
        editing.mode != MzEditMode.cell ||
        validateRow == null) {
      return result;
    }
    final row = MzValidation.of(
      validateRow(cell.row, _rowValues(cell.row, {column.id: value})),
    );
    return (row?.isError ?? false) ? row : result ?? row;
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

  /// An editor commits its cell ([MzCommitEditIntent]): what it gives is
  /// parsed, validated and reported ([MzCellEditEnd]); returns the message that
  /// refuses it (the editor stays open with it), or null.
  ///
  /// A cell that no longer shows its editor (its row or column left, its row
  /// disabled) takes nothing.
  String? commitEdit(MzCommitEditIntent intent) {
    final open = openCell;
    if (open == null || !draft.holds(intent.cell)) return null;
    final MzCommitEditIntent(:reason, :picked) = intent;
    if (rowMode && picked) return commitOpen(open, reason, intent: intent);
    final target = switch (_editing!.enterMove) {
      _ when rowMode || reason != MzCellEditEndReason.enter => null,
      MzEnterMove.stay => null,
      MzEnterMove.down => _editTarget(open, MzTableMove.down, editable: false),
      MzEnterMove.nextEditable => _editTarget(
        open,
        MzTableMove.nextCell,
        editable: true,
      ),
    };
    return _leave(open, target, reason, intent: intent);
  }

  // Commits [open] by [reason] and goes on to the cell at [target], wherever
  // the app's answer put it: its editor opens with [edit], unless the app gave
  // the focus to something else. Returns the message that refuses to leave.
  String? _leave(
    MzTableVicinity open,
    MzCellMove? target,
    MzCellEditEndReason reason, {
    MzCommitEditIntent? intent,
    bool edit = false,
    bool? endsRow,
    SelectionChangedCause cause = SelectionChangedCause.keyboard,
    bool moved = true,
  }) {
    final at = target == null
        ? null
        : MzScreenPointer.at(
            widget.delegate,
            target.row,
            column: _idAt(target),
          );
    final edits = edit && at != null;
    final focus = mzFocusTarget();
    final error = commitOpen(
      open,
      reason,
      intent: intent,
      focusTable: reason != MzCellEditEndReason.focusLeft,
      close: !edits,
      endsRow: endsRow,
    );
    if (error != null || !mounted || at == null) return error;
    // The app opened another editor as it heard of the end.
    if (openCell != null && !(edits && draft.holds(open))) return null;
    final reported = draft.reported.value;
    final row = widget.rowOf(at, live: true);
    final column = widget.leaves.indexWhere((c) => c.id == at.column);
    final found = row != null && column >= 0;
    if (edits && !_gaveAway(focus)) {
      if (found && beginEdit(row, at.column!, cause: cause, moved: moved)) {
        return null;
      }
      if (!mounted) return null;
      _close(focusTable: true);
      if (rowMode) _endRow(open, reason, reported);
    }
    if (mounted && found) focusCell(row, column, cause: cause);
    return null;
  }

  /// A press on another cell of the row of [open], in the column at index
  /// [column], goes on with the row's edit there ([moved] as in [beginEdit]).
  ///
  /// Returns whether its editor opened; a refused edit has the keyboard back.
  @protected
  bool pressInRow(MzTableVicinity open, int column, {required bool moved}) {
    final id = widget.leaves[column].id;
    final error = _leave(
      open,
      (row: open.row, column: column, pastEnd: false),
      .tap,
      edit: true,
      endsRow: false,
      cause: SelectionChangedCause.tap,
      moved: moved,
    );
    if (error != null && mounted) focusEditor();
    return error == null && mounted && openCell?.column == id;
  }

  Object _idAt(MzCellMove target) => widget.leaves[target.column].id;

  /// Commits the input of [intent] (else what the draft holds) for the open
  /// cell [open]: reported ([MzCellEditEnd]) and the edit closed, the table
  /// taking the focus back with [focusTable]; in row mode the row's edit ends
  /// too with [endsRow] ([MzRowEditEnd]).
  ///
  /// A row's edit goes on in the cell after a pick (a toggled checkbox, an
  /// option, a date): the draft keeps the value.
  ///
  /// When the app gives the focus to something else as it hears of the end, no
  /// editor of the edit has the keyboard: the edit is over, a row's too.
  ///
  /// A refused value stays in the draft with its message; returns it.
  @protected
  String? commitOpen(
    MzTableVicinity open,
    MzCellEditEndReason reason, {
    MzCommitEditIntent? intent,
    bool focusTable = true,
    bool close = true,
    bool? endsRow,
  }) {
    if (_committing) return null;
    final oldValue = editValueOf(open);
    final (value, result) = _accept(open, intent, oldValue);
    if (result != null && result.isError) {
      return draft.error = result.message;
    }
    final onEdit = _editing?.onEdit;
    final goesOn = rowMode && (intent?.picked ?? false);
    if (rowMode && !mzSameValue(value, oldValue)) {
      draft.reported.value = _told(open, value);
    }
    final reported = draft.reported.value;
    _committing = !goesOn;
    try {
      if (goesOn) {
        final (chosen, text) = _startOf(open);
        draft.resume(told: (text: text, value: chosen));
      } else if (close) {
        _close(focusTable: focusTable);
      }
      if (!mounted) return null;
      final focus = mzFocusTarget();
      _reportEnd(
        open,
        oldValue,
        value,
        reason,
        validation: result,
        onEdit: onEdit,
      );
      if (!mounted) return null;
      var rowEnds = !goesOn && (endsRow ?? reason != MzCellEditEndReason.tab);
      final closed = close && !goesOn;
      if (_gaveAway(focus) && (closed || draft.holds(open))) {
        if (!closed) _close(focusTable: false);
        rowEnds = true;
      }
      if (mounted && rowMode && rowEnds) {
        _endRow(open, reason, reported);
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
    if (focusTable) widget.focusNode.requestFocus();
  }

  /// Toggles the checkbox open in [cell], as a tap on it does: a cell without a
  /// value is checked.
  @protected
  void toggleOpen(MzTableVicinity cell) => commitEdit(
    MzCommitEditIntent(
      cell,
      !(mzCheckedOf(draft.value) ?? false),
      .tap,
      picked: true,
    ),
  );

  /// The table's own focus came ([focused]) or went.
  ///
  /// With an edit open it is the edit's: its editor takes it, also one that
  /// comes into sight later, unless the user went to another control before.
  @protected
  void tableFocusMoved({required bool focused}) {
    final draft = widget.controller.existingDraft;
    if (draft?.editorFocus case final editor?) {
      if (focused) editor.requestFocus();
    } else {
      draft?.takesFocus = focused;
    }
  }

  /// Gives the keyboard to the open editor, or to the table while the editor is
  /// scrolled away: a press refused for the open edit leaves the user there.
  @protected
  void focusEditor() => (draft.editorFocus ?? widget.focusNode).requestFocus();

  /// Code commits the open edit (`MzTableController.endEdit`) as the editor's
  /// Enter does; returns the message that refuses it, or null.
  String? commitDraft() {
    final open = openCell;
    if (open == null || !draft.holds(open)) return null;
    return commitOpen(open, MzCellEditEndReason.enter);
  }

  /// An editor cancels the edit of [cell] ([MzCancelEditIntent]); in a
  /// row edit its picker closed without a pick: the row's edit goes on,
  /// on the cell, the picker waiting, as the 1.x table.
  void cancelEdit(MzTableVicinity cell) {
    final open = openCell;
    if (open == null || !draft.holds(cell)) return;
    rowMode ? draft.resume() : _cancelOpen(open);
  }

  // Escape in an editor: the edit ends cancelled ([MzCellEditEnd] with
  // its value unchanged), in row mode the row's too.
  void _cancelOpen(MzTableVicinity open) {
    final value = editValueOf(open);
    final onEdit = _editing?.onEdit;
    final wasRowMode = rowMode;
    final reported = draft.reported.value;
    _close(focusTable: true);
    if (!mounted) return;
    _reportEnd(open, value, value, MzCellEditEndReason.escape, onEdit: onEdit);
    if (mounted && wasRowMode && rowMode) {
      _endRow(open, MzCellEditEndReason.escape, reported);
    }
  }

  // Reports the end of the edit of the row of [cell] by [reason]
  // ([MzRowEditEnd]): what the row held, its staged values
  // ([MzTableEditing.pending]) and those [reported] since, but for those it
  // stores already.
  void _endRow(
    MzTableVicinity cell,
    MzCellEditEndReason reason,
    MzToldValues reported,
  ) {
    if (!mounted) return;
    final editing = _editing;
    final onEdit = editing?.onEdit;
    if (editing == null || onEdit == null) return;
    final resolved = widget.rowOf(
      MzScreenPointer(
        row: cell.row,
        rowKey: cell.rowKey,
        kind: MzTableRowKind.row,
      ),
      live: true,
    );
    if (resolved == null) return;
    final values = Map<Object, Object?>.unmodifiable({
      for (final MapEntry(key: id, :value) in MzTableEditScope.heldOf(
        _pendingOf(resolved),
        _settled(resolved, reported),
      ).entries)
        if (!mzSameValue(value, _valueIn(resolved, id, null, or: #none)))
          id: value,
    });
    final cancelled = reason == MzCellEditEndReason.escape;
    final validateRow = editing.validateRow;
    onEdit(
      MzRowEditEnd(
        row: resolved,
        rowKey: widget.delegate.rowKey(resolved),
        columnId: cell.column,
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
    final row = cursorAt()?.$1;
    return row != null && (stagedOf(row)?.isNotEmpty ?? false) ? row : null;
  }

  @protected
  void cancelNow() {
    if (widget.view.cancelActiveDrag()) return;
    if (openCell case final open?) return _cancelOpen(open);
    if (pendingRowEdit() case final row?) {
      final column = widget.leaves[cursorAt()!.$2].id;
      return _endRow(_cellAt(row, column), .escape, const {});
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
      final error = commitOpen(open, MzCellEditEndReason.arrow);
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

  /// Ends the open edit as the user presses another place of the table.
  ///
  /// Returns whether the table may take the focus: not when the app gave it to
  /// something else as it heard of the end. Null when an editor is still open
  /// (this one, refused, which has the keyboard back, or one the app opened),
  /// or the table is gone.
  @protected
  bool? endForPress() {
    final open = openCell;
    if (open == null) return true;
    final focus = mzFocusTarget();
    final error = commitOpen(open, .tap);
    if (error != null && mounted) focusEditor();
    if (!mounted || openCell != null) return null;
    return !_gaveAway(focus);
  }

  // Whether the app gave the [focus] of an edit to something else. The table's
  // own node is not: its focus is the open edit's.
  bool _gaveAway(FocusNode focus) {
    final now = mzFocusTarget();
    return !identical(now, focus) && !identical(now, widget.focusNode);
  }

  /// Commits any open edit on tap-away (header sort, menu open, group row);
  /// returns true when no edit remains open (or none was open).
  bool commitOpenEdit() => endForPress() != null;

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
          sideways ||
          (tab && (!entering || (_editing?.tabToEditable ?? false))),
    );
    // Past the row's end the edit stays where it is.
    if (sideways && target?.row == open.row && _idAt(target!) == open.column) {
      return;
    }
    _leave(
      open,
      target,
      tab ? MzCellEditEndReason.tab : MzCellEditEndReason.arrow,
      edit: !entering,
      endsRow: entering || target?.row != open.row,
    );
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
            nextRow: base.nextRow,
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
    return _cellAt(at.$1, col.id);
  }

  /// Space on a checkbox cell: reports the other value ([MzCellEditEnd]
  /// alone), as a click on its checkbox does.
  @protected
  void toggleFocusedCheckbox() {
    final cell = focusedCheckbox();
    if (cell == null) return;
    final shown = editValueOf(cell);
    final value = !(mzCheckedOf(shown) ?? false);
    final result = _check(cell, value);
    if (result != null && result.isError) return;
    final reported = _told(cell, value);
    _reportEnd(
      cell,
      shown,
      value,
      MzCellEditEndReason.enter,
      validation: result,
    );
    if (mounted && rowMode) {
      _endRow(cell, MzCellEditEndReason.enter, reported);
    }
  }

  // ---- Fill -----------------------------------------------------------------

  // The cells a fill key takes: one range that shows, or the focused cell with
  // none; not the ticked rows, which are no block to go on from.
  MzCellRange? _fillRange() {
    if (_editing?.onFill == null || openCell != null) return null;
    final cells = resolveSelection();
    return cells.isRange && !cells.isEmpty ? cells.outline : null;
  }

  bool _fills(int index) =>
      MzRowSelectionInput.takesRowAt(widget.delegate, widget.style, index);

  // The next row a fill takes from [from] in the direction [step], or null.
  int? _fillRowFrom(int from, int step) {
    final count = widget.delegate.rowCount;
    for (var at = from + step; at >= 0 && at < count; at += step) {
      if (_fills(at)) return at;
    }
    return null;
  }

  // The rows a fill takes from [from] to [to], in that order.
  List<int> _fillRows(int from, int to) {
    final step = from <= to ? 1 : -1;
    return List.unmodifiable([
      for (var at = from; at != to + step; at += step)
        if (_fills(at)) at,
    ]);
  }

  /// Ctrl/Cmd+D: the range's top row fills the rows below it; a range of one
  /// row, as in a spreadsheet, fills from the row above it.
  ///
  /// The source and the row the fill goes to.
  @protected
  (MzCellRange, int)? fillDownPlan() {
    final range = _fillRange();
    if (range == null) return null;
    final (first, bottom) = range.rows;
    final top = first == bottom
        ? _fillRowFrom(first, -1)
        : _fillRowFrom(first - 1, 1);
    if (top == null || top > bottom) return null;
    return (
      MzCellRange(top, range.anchorColumn, top, range.focusColumn),
      bottom,
    );
  }

  @protected
  void fillDown() {
    final plan = fillDownPlan();
    if (plan != null) _fill(plan.$1, plan.$2, series: false);
  }

  /// Alt+Shift+Down or Up: the range fills the next enabled row below (or
  /// above) it, as a drag of the fill handle to that row does.
  @protected
  (MzCellRange, int)? fillRowPlan({required bool up}) {
    final range = _fillRange();
    if (range == null) return null;
    final (top, bottom) = range.rows;
    final next = up ? _fillRowFrom(top, -1) : _fillRowFrom(bottom, 1);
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
    if (openCell != null) return;
    if (_fill(source, to) case final target?) {
      _selectFilled(target, SelectionChangedCause.drag);
    }
  }

  void _selectFilled(MzCellRange target, SelectionChangedCause cause) {
    if (!mounted || (cellsSelectable && !rangesSelectable)) return;
    final ranges = widget.controller.range;
    final before = ranges.ranges;
    ranges.put([target], on: widget.view);
    if (mounted && cellsSelectable) reportRange(before, cause: cause);
  }

  MzCellRange? _fill(MzCellRange source, int to, {bool series = true}) {
    final onFill = _editing?.onFill;
    final cells = resolveRanges([source]);
    if (onFill == null || cells.isEmpty) return null;
    final far = to.clamp(0, widget.delegate.rowCount - 1);
    final (:top, :bottom, columns: places) = cells.blocks.single;
    if (far >= top && far <= bottom) return null;
    final down = far > bottom;
    final (first, last) = down ? (top, bottom) : (bottom, top);
    final sourceRows = _fillRows(first, last);
    final targetRows = _fillRows(down ? last + 1 : last - 1, far);
    if (sourceRows.isEmpty || targetRows.isEmpty) return null;
    final columns = List<Object>.unmodifiable([
      for (final at in places) cells.leaves[at].id,
    ]);
    MzCellRange over(int from, int to) =>
        MzCellRange(from, columns.first, to, columns.last);
    final target = over(first, far);
    onFill(
      MzCellFill(
        source: over(top, bottom),
        target: target,
        sourceRows: sourceRows,
        sourceColumns: columns,
        targetRows: targetRows,
        targetColumns: columns,
        covered: {
          if (widget.geometry?.spansColumns ?? false)
            for (final row in sourceRows.followedBy(targetRows))
              for (final id in columns)
                if (cellColumnOf(row, id) != id) (row, id),
        },
        series: series,
      ),
    );
    return mounted ? target : null;
  }
}
