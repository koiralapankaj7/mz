import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';

/// The table's text input client, mixed into the keys' State as
/// `EditableTextState` is the client of its `TextInputConnection`: the
/// table holds a connection while its focus node has the primary focus
/// and it edits, so an input method's composition (keys the platform does
/// not send as characters, a CJK reading, a dead key's accent) reaches the
/// table, opens the focused cell's editor, and that editor takes the
/// connection over.
@internal
mixin MzTableTextInput on State<MzTableKeys>, TextInputClient {
  // ---- What the keys give the text input ----------------------------------

  /// The open edit's cell, or null.
  @protected
  MzTableVicinity? get openCell;

  /// The open edit's draft.
  @protected
  MzEditDraft get draft;

  /// Opens the focused cell's editor ([typed]: with that text), as a key
  /// typed on it does; whether it opened.
  @protected
  bool editFocused({String? typed});

  /// The open editor of [cell] took [value].
  @protected
  void editTyped(MzTableVicinity cell, TextEditingValue value);

  // The text input connection the table holds while its node has the
  // primary focus and it edits, and the text the input method sent since
  // it opened (`EditableTextState._textInputConnection` and its value).
  TextInputConnection? _connection;
  _MzTextInputClient? _client;
  TextEditingValue _inputValue = TextEditingValue.empty;

  /// The box the candidate window is placed by (the keys' box).
  @protected
  GlobalKey get menuAnchorKey;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_syncInput);
    _syncInput();
  }

  @override
  void didUpdateWidget(MzTableKeys oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.focusNode, oldWidget.focusNode)) {
      oldWidget.focusNode.removeListener(_syncInput);
      widget.focusNode.addListener(_syncInput);
    }
    _syncInput();
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_syncInput);
    _closeInput();
    super.dispose();
  }

  // Opens the text input while the table's node has the primary focus
  // and the table edits, else closes it (the open editor takes it over).
  // The soft keyboard is not asked for: a touch opens the editor, which
  // shows it. On the web with a screen reader the focused cell's
  // semantics node holds the input focus, which a text input would take:
  // none then.
  void _syncInput() {
    final open =
        widget.focusNode.hasPrimaryFocus &&
        widget.editing != null &&
        !(kIsWeb && SemanticsBinding.instance.semanticsEnabled);
    if (open == (_connection?.attached ?? false)) return;
    if (!open) return _closeInput();
    _inputValue = TextEditingValue.empty;
    _client?.detach();
    final client = _client = _MzTextInputClient(this);
    final connection = _connection = TextInput.attach(
      client,
      const TextInputConfiguration(
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
      ),
    )..setEditingState(_inputValue);
    final box = menuAnchorKey.currentContext?.findRenderObject() as RenderBox?;
    // Zero size so the hidden web <input> never blankets the table and
    // overrides its mouse cursors, while the transform still anchors the
    // input method's candidate window.
    connection.setEditableSizeAndTransform(
      Size.zero,
      box != null && box.hasSize
          ? box.getTransformTo(null)
          : Matrix4.identity(),
    );
    if (defaultTargetPlatform
        case TargetPlatform.macOS ||
            TargetPlatform.linux ||
            TargetPlatform.windows) {
      connection.show();
    }
  }

  // Closes the connection. Closing one another client took over is a
  // no-op (`TextInputConnection.close`).
  void _closeInput() {
    _client?.detach();
    _client = null;
    _connection?.close();
    _connection = null;
  }

  @override
  TextEditingValue get currentTextEditingValue => _inputValue;

  @override
  AutofillScope? get currentAutofillScope => null;

  // What the input method added since the last value goes to
  // [_typedText] with the part it still composes (the editor it opens
  // starts with it and the composition goes on there).
  void _resetInput() {
    _inputValue = TextEditingValue.empty;
    _connection?.setEditingState(_inputValue);
  }

  @override
  void updateEditingValue(TextEditingValue value) {
    final before = _inputValue.text;
    final TextEditingValue(:text, :composing) = value;
    final replacing = _inputValue.composing.isValid;
    final (
      String added,
      int offset,
    ) = !replacing && text.length > before.length && text.startsWith(before)
        ? (text.substring(before.length), before.length)
        : text.isNotEmpty &&
              text != before &&
              (composing.isValid || before.isNotEmpty)
        ? (text, 0)
        : ('', -1);
    if (offset < 0) {
      _inputValue = value;
      return;
    }
    if (added.runes.any((r) => r < 0x20 || r == 0x7f)) return _resetInput();
    var nextComposing = TextRange.empty;
    if (composing.isValid && composing.start >= offset) {
      final s = (composing.start - offset).clamp(0, added.length);
      final e = (composing.end - offset).clamp(s, added.length);
      if (e > s) nextComposing = TextRange(start: s, end: e);
    }
    final handled = _typedText(
      TextEditingValue(
        text: added,
        selection: TextSelection.collapsed(offset: added.length),
        composing: nextComposing,
      ),
    );
    if (!handled || !nextComposing.isValid) return _resetInput();
    _inputValue = value;
  }

  @override
  void connectionClosed() {
    _client?.detach();
    _client = null;
    _connection = null;
  }

  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void insertTextPlaceholder(Size size) {}

  @override
  void removeTextPlaceholder() {}

  @override
  void showToolbar() {}

  @override
  void didChangeInputControl(
    TextInputControl? oldControl,
    TextInputControl? newControl,
  ) {}

  @override
  void performSelector(String selectorName) {}

  @override
  void insertContent(KeyboardInsertedContent content) {}

  static bool _validRange(TextRange range, int length) =>
      range.isValid && range.isNormalized && range.end <= length;

  // What the input method added on the table's focus: it opens the
  // focused cell's editor with it (its composing range kept, so the
  // composition goes on there), or goes on in the open text editor.
  bool _typedText(TextEditingValue added) {
    if (widget.editing == null) return false;
    if (openCell case final open?) {
      final text = draft.text;
      if (text == null) return false;
      final c = text.value.composing;
      final valid = _validRange(c, text.text.length);
      final prefix = valid ? text.text.substring(0, c.start) : text.text;
      final suffix = valid ? text.text.substring(c.end) : '';
      final start = prefix.length;
      final typed = prefix + added.text + suffix;
      text.value = TextEditingValue(
        text: typed,
        selection: TextSelection.collapsed(offset: start + added.text.length),
        composing: _validRange(added.composing, added.text.length)
            ? TextRange(
                start: start + added.composing.start,
                end: start + added.composing.end,
              )
            : TextRange.empty,
      );
      editTyped(open, text.value);
      return true;
    }
    if (!editFocused(typed: added.text)) return false;
    if (draft.text case final text?
        when _validRange(added.composing, text.text.length)) {
      text.value = text.value.copyWith(composing: added.composing);
    }
    return true;
  }
}

// Detachable [TextInputClient] passed to [TextInput.attach] so Flutter's
// `TextInput._lastConnection` does not retain [MzTableKeysState] (and its
// widget tree) after the table closes its connection or unmounts.
class _MzTextInputClient with TextInputClient {
  _MzTextInputClient(this._client);

  TextInputClient? _client;

  void detach() => _client = null;

  @override
  TextEditingValue? get currentTextEditingValue =>
      _client?.currentTextEditingValue;

  @override
  AutofillScope? get currentAutofillScope => _client?.currentAutofillScope;

  @override
  void updateEditingValue(TextEditingValue value) =>
      _client?.updateEditingValue(value);

  @override
  void connectionClosed() => _client?.connectionClosed();

  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}
}
