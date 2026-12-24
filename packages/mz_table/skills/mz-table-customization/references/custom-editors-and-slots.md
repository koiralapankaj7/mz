# Custom Editors & `MzTableSlots`

## 1. Built-In Cell Editors & Editor Styling

`mz_table` ships four core editor widgets covering `MzCellEditorKind` (`text`,
`number`, `date`, `choice`, `checkbox`):

- **`MzCellTextEditor`**: free text & numeric input (`kind:`, `keyboardType:`,
  `inputFormatters:`, `style:`, `editorStyle:`).
- **`MzCellDateEditor`**: ISO date text + date picker trigger (`firstDate:`,
  `lastDate:`, `editorStyle:`).
- **`MzCellChoiceEditor<V>`**: dropdown picker (`options:`, `labelOf:`,
  `editorStyle:`).
- **`MzCellCheckboxEditor`**: boolean toggle (`editorStyle:`).

Style built-in editors at three layers (most specific wins):

1. Per-editor `editorStyle: MzCellEditorStyle(...)` or
   `MzCellEditorStyle.outlined(color:, focusedColor:, width:, radius:, padding:, contentPadding:, fillColor:, textStyle:)`
   (note: `.outlined` asserts `width == 1 || color != null || focusedColor != null`).
2. Per-kind theme on `MzTableThemeData.editorTheme`:
   `MzCellEditorThemeData(all:, text:, number:, date:, choice:, checkbox:)`
   (resolved via `MzCellEditorStyle.of(context, kind, own)`). Note:
   `MzCellEditorThemeData.all` applies to `text`, `number`, `date`, and
   `choice` only — **not `checkbox`** (set `checkbox:` explicitly to style
   checkbox editors).
3. Material `InputDecoration` override via `package:mz_table/material.dart`:
   `MzMaterialTableSlots.decoratedEditors(decorationBuilder: MzCellEditorDecorationBuilder, child:)`.

## 2. Hosting Any Custom Input with `MzCellEditorHost` (Recommended)

Use `MzCellEditorHost` inside `MzColumn.editor` or `MzTableEditing.editorFor`
to host any caller-owned widget (such as a Material `TextField`, `DropdownMenu`,
or custom stepper) without re-implementing focus, keyboard shortcuts
(`Enter`, `Tab`, `Shift+Tab`, `Escape`), outside-tap commit, `MzRowEditors.all`
inactive previews, or validation error popovers:

- **`MzCellEditorHost(cell:, draft:, builder: MzCellEditorHostBuilder, kind:, editorStyle:, showErrorPopover: true, commitOnFocusLoss: true, handleNavigationKeys: true)`**
- **`MzCellEditorController`**: passed to `builder(context, editor)` exposing
  `focusNode`, `textController` (shared `TextEditingController` wired to
  `MzEditChangedIntent` and `selectAllOnEdit`), `value`, `validation`,
  `ownsDraft`, `isFocused`, `setText(...)`, `setValue(...)`, `commit([value])`,
  and `cancel()`.
- **Menus and suggestions**: a press on what the editor shows over the page does
  not end the edit, and what the user picks there is saved. This needs nothing
  from the app for all that `OverlayPortal` shows (`DropdownMenu`, `MenuAnchor`,
  `Autocomplete`), nor for the toolbar of a text field. An `OverlayEntry` that the
  app inserts itself is not known to belong to the cell: wrap both it and the
  editor's widget in a `TapRegion` with the same `groupId`. A dialog that the editor
  opens needs nothing: the edit goes on, and `editor.commit(...)` saves its result.
- **Buttons beside the table for the text being edited** (Bold, a spinner): wrap them
  in a `TextFieldTapRegion`, as for any `TextField`, and let them take no focus. A
  text field in the same region is another field: a press on it ends the edit.

```dart
import 'package:flutter/material.dart';
import 'package:mz_table/mz_table.dart';

Widget buildCustomTextFieldEditor(
  BuildContext context,
  MzTableVicinity cell,
  MzEditDraft draft,
) => MzCellEditorHost(
  cell: cell,
  draft: draft,
  builder: (context, editor) => TextField(
    focusNode: editor.focusNode,
    controller: editor.textController,
    autofillHints: null,
    onSubmitted: (_) => editor.commit(),
    decoration: InputDecoration(
      isDense: true,
      border: const OutlineInputBorder(),
      errorText: editor.validation?.isError ?? false ? '' : null,
      errorStyle: const TextStyle(height: 0, fontSize: 0),
    ),
  ),
);
```

## 3. Authoring a Low-Level `MzCellEditorBuilder`

A custom editor matches:

```dart
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

class PriorityCellEditor extends StatefulWidget {
  const PriorityCellEditor({
    required this.cell,
    required this.draft,
    super.key,
  });

  final MzTableVicinity cell;
  final MzEditDraft draft;

  @override
  State<PriorityCellEditor> createState() => _PriorityCellEditorState();
}

class _PriorityCellEditorState extends State<PriorityCellEditor> {
  final FocusNode _focus = FocusNode(debugLabel: 'PriorityCellEditor');
  late int _value;

  @override
  void initState() {
    super.initState();
    _value = widget.draft.holds(widget.cell) && widget.draft.value is int
        ? widget.draft.value! as int
        : 1;
    widget.draft.addListener(_syncDraft);
    if (widget.draft.holds(widget.cell)) {
      _focus.requestFocus();
    }
  }

  @override
  void didUpdateWidget(PriorityCellEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draft != widget.draft) {
      oldWidget.draft.removeListener(_syncDraft);
      widget.draft.addListener(_syncDraft);
    }
  }

  @override
  void dispose() {
    widget.draft.removeListener(_syncDraft);
    _focus.dispose();
    super.dispose();
  }

  void _syncDraft() {
    if (!mounted) return;
    if (widget.draft.holds(widget.cell)) {
      if (widget.draft.value is int) {
        setState(() => _value = widget.draft.value! as int);
      }
      if (!_focus.hasFocus) _focus.requestFocus();
    } else {
      setState(() {});
    }
  }

  void _commit(MzCellEditEndReason reason) {
    if (!widget.draft.holds(widget.cell)) return;
    Actions.maybeInvoke(
      context,
      MzCommitEditIntent(widget.cell, _value, reason, picked: true),
    );
  }

  void _cancel() {
    if (!widget.draft.holds(widget.cell)) return;
    Actions.maybeInvoke(context, MzCancelEditIntent(widget.cell));
  }

  @override
  Widget build(BuildContext context) {
    final label = Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Text('P$_value'),
      ),
    );
    // In MzEditMode.row with MzRowEditors.all, non-active cells also mount
    // their editor: pass taps through and never mutate another cell's draft.
    if (!widget.draft.holds(widget.cell)) {
      return IgnorePointer(child: label);
    }
    return Focus(
      focusNode: _focus,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _cancel();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter) {
          _commit(MzCellEditEndReason.enter);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          setState(() => _value = (_value + 1).clamp(1, 5));
          widget.draft.value = _value;
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          setState(() => _value = (_value - 1).clamp(1, 5));
          widget.draft.value = _value;
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: () {
          setState(() => _value = (_value % 5) + 1);
          widget.draft.value = _value;
          _commit(MzCellEditEndReason.tap);
        },
        child: label,
      ),
    );
  }
}
```

Key contract points when writing a custom editor:

- Read the initial value from `draft.initialValue` (`draft.initialText` for
  text-based editors) and what the user made of it from `draft.value`
  (`draft.text`); `draft.typed` is the text typed onto the cell that opened it.
- Check `draft.holds(cell)` before claiming focus, mutating `draft.value`, or
  dispatching commit/cancel intents, and wrap inactive editors in
  `IgnorePointer` (essential when `MzTableEditing.rowEditors == MzRowEditors.all`).
  Listen to `draft` so focus attaches if the row edit moves onto this cell.
- Always commit through `MzCommitEditIntent(cell, value, reason, picked: true)`
  (or `picked: false` to run `MzColumn.parse` on a raw `String`) and cancel
  through `MzCancelEditIntent(cell)`. Note: in `MzEditMode.row`,
  `MzCommitEditIntent(..., picked: true)` commits the cell and keeps the row
  edit open on that cell rather than ending the whole row edit. When the user
  only leaves the editor, send `MzCommitEditIntent.draft(cell, draft, reason)`:
  a draft that is not `changed` keeps the cell's stored value.
- For text inputs that update live on every keystroke, notify
  `MzEditChangedIntent(cell, textEditingValue)` so `MzCellEditUpdate` fires,
  and pass `autofillHints: null` on custom `TextField` / `EditableText` editors
  to avoid registering empty browser autofill forms per edited cell on Flutter
  Web.
- Inspect `draft.error` (a `String?`) to display validation failure feedback
  while the editor stays open.

## 4. Lazy Widget-Cell Editing with `MzDeferredEditor`

When a widget cell (`MzColumn.cellBuilder`) manages its own inline field
outside `MzTableEditing`, wrap it in `MzDeferredEditor` so hundreds of visible
cells render a lightweight `display` widget until focused or tapped, and only
mount the heavy `editor` (`MzDeferredEditorBuilder`) for the active cell:

```dart
import 'package:flutter/material.dart';
import 'package:mz_table/mz_table.dart';

Widget buildDeferredNoteCell(TextEditingController controller) =>
    MzDeferredEditor(
      mouseCursor: SystemMouseCursors.text,
      display: (context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(controller.text, overflow: TextOverflow.ellipsis),
        ),
      ),
      editor: (context, focusNode) => TextField(
        controller: controller,
        focusNode: focusNode,
        autofillHints: null,
        decoration: const InputDecoration(
          isDense: true,
          border: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(horizontal: 8),
        ),
      ),
    );
```

## 5. Replacing Built-In UI Chrome with `MzTableSlots`

`MzTableSlots` is an `InheritedTheme` (so opened routes/dialogs inherit it)
holding 16 pluggable UI builder slots. Always prefer `MzTableSlots.merge(...)`
to keep outer slots (such as Material defaults installed by
`MzMaterialTableTheme`) intact:

| Slot on `MzTableSlots` | Typedef / Details | Purpose |
|---|---|---|
| `columnMenuBuilder` | `MzColumnMenuWidgetBuilder` / `MzColumnMenuDetails` | Column header menu panel. |
| `tooltipBuilder` | `MzTooltipBuilder` (`Widget Function(BuildContext, String)`) | Painted cell tooltip bubble. |
| `swipeActionsBuilder` | `MzSwipeActionsBuilder` / `MzSwipeActionsDetails` | Row swipe action strip. |
| `showDatePicker` | `MzShowDatePicker` / `MzDatePickerDetails` | Date cell editor picker dialog. A picker of days alone completes with `details.valueOn(day)`. |
| `editorBoxBuilder` | `MzCellEditorBoxBuilder` / `MzCellEditorBoxDetails` | Chrome around every built-in cell editor. |
| `checkboxBuilder` | `MzCheckboxBuilder` | Checkbox widget inside `MzCellCheckboxEditor`; its value is `null` for a cell without one. |
| `scrollbarBuilder` | `MzScrollbarBuilder` / `MzScrollbarDetails` | Table scrollbar wrapper. |
| `showFilterDialog` | `MzShowColumnFilter` / `MzColumnFilterDetails` | Column menu value checklist filter dialog. |
| `showFilterBox` | `MzShowFilterBox` / `MzColumnFilterField` | Column menu single-field filter dialog. |
| `filterBoxBuilder` | `MzFilterBoxBuilder` / `MzFilterBoxDetails` | Chrome around typed filter row inputs. |
| `filterInputBuilder` | `MzColumnFilterFieldBuilder` / `MzColumnFilterField` | Non-typed filter row inputs (set/boolean). |
| `columnChooserBuilder` | `MzColumnPanelBuilder` / `MzColumnPanelDetails` | Column menu visibility chooser dialog. |
| `columnPanelBuilder` | `MzColumnPanelBuilder` / `MzColumnPanelDetails` | Body of `MzColumnPanel`. |
| `showSideSheet` | `MzShowSideSheet` / `MzSideSheetDetails` | Side sheet opened by `showMzColumnPanel`. |
| `choicePickerBuilder` | `MzChoicePickerBuilder` / `MzChoicePickerDetails` | Dropdown list of `MzCellChoiceEditor`. |
| `groupChipBuilder` | `MzGroupChipBuilder` / `MzGroupChipDetails` | Chips inside `MzTableGroupPanel`. |

```dart
import 'package:flutter/material.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';

Widget wrapWithCustomEditorChrome(Widget table) =>
    MzMaterialTableSlots.decoratedEditors(
      decorationBuilder: (context, kind, decoration) => switch (kind) {
        MzCellEditorKind.date => decoration.copyWith(
          suffixIcon: const Icon(Icons.event, size: 16),
        ),
        MzCellEditorKind.number => decoration.copyWith(prefixText: '# '),
        _ => decoration,
      },
      child: MzTableSlots.merge(
        tooltipBuilder: (context, message) => Material(
          elevation: 4,
          borderRadius: const BorderRadius.all(Radius.circular(6)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text(message),
          ),
        ),
        child: table,
      ),
    );
```
