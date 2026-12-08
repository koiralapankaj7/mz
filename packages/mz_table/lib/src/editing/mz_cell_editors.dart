import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/editing/mz_cell_editor_theme.dart';
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/selection/mz_checkbox_column.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// What kind of value a column's editor edits (`MzColumn.editorKind`), as
/// `TextInputType` names a field's kind of input: the keys that act on a
/// cell without opening its editor read it (Space toggles a [checkbox]
/// cell).
enum MzCellEditorKind {
  /// Free text.
  text,

  /// A number, typed.
  number,

  /// A date, typed.
  date,

  /// One of a list of options, picked.
  choice,

  /// Yes or no, toggled.
  checkbox,
}

/// The keys of a text editor that the table answers: Tab and Shift+Tab
/// commit and move to the next or previous editor, Up and Down commit and
/// move a row, Control+Tab leaves the table, Escape cancels and F2 flips
/// Enter mode. In Enter mode (an edit begun by typing, as in a
/// spreadsheet) Left and Right commit and move too, and Shift with an
/// arrow commits and extends the range.
///
/// As `DefaultTextEditingShortcuts` binds a field's keys to intents whose
/// actions are above it: these are the table's (`MzTableKeys`).
Map<ShortcutActivator, Intent> _editorShortcuts({
  required bool entering,
  bool sideways = false,
}) => {
  const SingleActivator(.tab): const MzMoveIntent(.nextCell),
  const SingleActivator(.tab, shift: true): const MzMoveIntent(.previousCell),
  const SingleActivator(.tab, control: true): const MzLeaveTableIntent(),
  const SingleActivator(.tab, control: true, shift: true):
      const MzLeaveTableIntent(forward: false),
  const SingleActivator(.arrowUp): const MzMoveIntent(.up),
  const SingleActivator(.arrowDown): const MzMoveIntent(.down),
  if (entering || sideways) ...{
    const SingleActivator(.arrowLeft): const MzMoveIntent(.left),
    const SingleActivator(.arrowRight): const MzMoveIntent(.right),
  },
  if (entering) ...{
    // Shift and an arrow commit and extend the range.
    for (final (key, move) in const <(LogicalKeyboardKey, MzTableMove)>[
      (.arrowUp, .up),
      (.arrowDown, .down),
      (.arrowLeft, .left),
      (.arrowRight, .right),
    ])
      SingleActivator(key, shift: true): MzExtendRangeIntent(move),
  },
  const SingleActivator(.escape): const MzCancelIntent(),
  const SingleActivator(.f2): const MzEditCellIntent(),
};

final _editingKeys = _editorShortcuts(entering: false);
final _enteringKeys = _editorShortcuts(entering: true);

/// The keys of an editor without a caret (the checkbox): Left and Right
/// move too, as in Enter mode.
final _sidewaysKeys = _editorShortcuts(entering: false, sideways: true);

/// A text editor for the table's open cell: an [EditableText] on the
/// draft's `TextEditingController` (`MzEditDraft.text`), as
/// `TextField(controller:)` edits its controller's text. There is one
/// truth: the text the user types is the draft's.
///
/// It takes the focus as it mounts (`FocusNode.requestFocus` in
/// `initState`), commits on submit (Enter, `MzCellEditEndReason.enter`)
/// and when the focus goes to another widget
/// (`MzCellEditEndReason.focusLeft`; a window switch keeps the edit), and
/// shows the message of a refused value below the cell. Its keys are the
/// table's (Tab, the arrows, Escape, F2).
///
/// A column edits text with it as its editor:
///
/// ```dart
/// MzColumn(
///   id: 'name',
///   text: (row) => people[row].name,
///   editor: (context, cell, draft) =>
///       MzCellTextEditor(cell: cell, draft: draft),
/// )
/// ```
class MzCellTextEditor extends StatefulWidget {
  /// A text editor of [cell], on the table's [draft].
  const MzCellTextEditor({
    required this.cell,
    required this.draft,
    super.key,
    this.kind = MzCellEditorKind.text,
    this.keyboardType,
    this.inputFormatters,
    this.style,
    this.editorStyle,
  });

  /// The cell edited.
  final MzTableVicinity cell;

  /// The table's draft, as the editor builder is given it
  /// (`MzCellEditorBuilder`): the editor edits its text controller while
  /// it holds [cell].
  final MzEditDraft draft;

  /// What kind of value the text is.
  final MzCellEditorKind kind;

  /// The keyboard an input method shows ([EditableText.keyboardType]).
  final TextInputType? keyboardType;

  /// Formatters of the typed text ([EditableText.inputFormatters]).
  final List<TextInputFormatter>? inputFormatters;

  /// The text style; defaults to the cell's.
  final TextStyle? style;

  /// This editor's look (box, padding, text style), over the theme's
  /// (`MzTableThemeData.editorTheme`, for [kind]); dense and borderless
  /// when both are null.
  final MzCellEditorStyle? editorStyle;

  @override
  State<MzCellTextEditor> createState() => _MzCellTextEditorState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('cell', cell))
      ..add(DiagnosticsProperty('draft', draft))
      ..add(DiagnosticsProperty('editorStyle', editorStyle, defaultValue: null))
      ..add(EnumProperty('kind', kind, defaultValue: MzCellEditorKind.text))
      ..add(
        DiagnosticsProperty('keyboardType', keyboardType, defaultValue: null),
      )
      ..add(
        IterableProperty<TextInputFormatter>(
          'inputFormatters',
          inputFormatters,
          defaultValue: null,
        ),
      )
      ..add(DiagnosticsProperty('style', style, defaultValue: null));
  }
}

class _MzCellTextEditorState extends State<MzCellTextEditor>
    with _MzDraftEditorMixin<MzCellTextEditor>
    implements TextSelectionGestureDetectorBuilderDelegate {
  @override
  final GlobalKey<EditableTextState> editableTextKey =
      GlobalKey<EditableTextState>();

  @override
  bool get forcePressEnabled => false;

  @override
  bool get selectionEnabled => _ownsDraft;

  bool _wasEmpty = true;

  /// The text a row's other editor shows (`MzRowEditors.all`): its cell's
  /// start, a staged value too, while the draft is another cell's; as a
  /// `TextField` makes its own controller when given none.
  TextEditingController? _shown;

  @override
  MzEditDraft _draftOf(MzCellTextEditor w) => w.draft;

  @override
  MzTableVicinity get _cell => widget.cell;

  @override
  MzCellEditorKind get _kind => widget.kind;

  @override
  MzCellEditorStyle? get _editorStyle => widget.editorStyle;

  @override
  String get _focusLabel => 'MzCellTextEditor';

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  /// Follows the edit: the open editor takes the focus (FL-26: on mount, a
  /// node not yet in the tree takes it as it attaches; or a row's other
  /// editor becoming the open one, as `Focus` applies its autofocus); a
  /// row's other editor shows its cell's start.
  @override
  void _follow() {
    if (_ownsDraft) {
      if (!_focus.hasFocus) _focus.requestFocus();
    } else {
      final text = MzTableEditScope.startOfCell(context, widget.cell)?.$2;
      final shown = _shown ??= TextEditingController();
      if (shown.text != (text ?? '')) shown.text = text ?? '';
    }
  }

  @override
  void dispose() {
    _shown?.dispose();
    _focus.removeListener(_focusChanged);
    super.dispose();
  }

  /// The text the field edits: the draft's, or [_shown].
  TextEditingController? get _field => _ownsDraft ? _draft.text : _shown;

  /// Up and Down (Page Up and Page Down) of the field's single line, which
  /// override the field's own ([_MzLineEndAction]), as `EditableText`'s
  /// overridable actions allow. The field looks its override up by
  /// [DirectionalCaretMovementIntent], the type its action takes; the two
  /// intents' own types stand in case that changes.
  late final Map<Type, Action<Intent>> _lineEnds = {
    DirectionalCaretMovementIntent:
        _MzLineEndAction<DirectionalCaretMovementIntent>(() => _field),
    ExtendSelectionVerticallyToAdjacentLineIntent:
        _MzLineEndAction<ExtendSelectionVerticallyToAdjacentLineIntent>(
          () => _field,
        ),
    ExtendSelectionVerticallyToAdjacentPageIntent:
        _MzLineEndAction<ExtendSelectionVerticallyToAdjacentPageIntent>(
          () => _field,
        ),
  };

  bool _active = true;

  @override
  void activate() {
    super.activate();
    _active = true;
  }

  @override
  void deactivate() {
    _active = false;
    super.deactivate();
  }

  /// Asks the table for [intent] (its `Actions`), as `EditableText` does.
  Object? _ask(Intent intent) =>
      mounted && _active ? Actions.maybeInvoke(context, intent) : null;

  void _focusChanged() {
    if (!mounted || !_active) return;
    // A style's box shows the focus.
    setState(() {});
    if (_focus.hasFocus || !_focusLeftToOther(_focus)) return;
    // Another widget took it: the text is committed (a refused one keeps
    // the editor with its message). An edit already ended takes nothing.
    final text = _draft.text;
    if (text == null || !_ownsDraft) return;
    _ask(
      MzCommitEditIntent(widget.cell, text.text, MzCellEditEndReason.focusLeft),
    );
  }

  /// A press outside the field: commits after pointer-up routing finishes so
  /// external buttons (such as Discard / Cancel) run their `onPressed` first
  /// and can cancel cleanly before a commit occurs.
  @override
  void _onOutsideTapUp(Offset position) {
    if (_hitsDataRow(context, position)) return;
    if (_draft.text case final text? when _ownsDraft) {
      return _commitOutsideTap(position, text.text);
    }
    if (!_inTable(context, position)) _unfocusOutside();
  }

  void _submit() {
    final text = _draft.text;
    if (text == null || !_ownsDraft) return;
    _ask(MzCommitEditIntent(widget.cell, text.text, MzCellEditEndReason.enter));
  }

  void _requestKeyboard() {
    _focus.requestFocus();
    editableTextKey.currentState?.requestKeyboard();
  }

  void _changed(String _) {
    final text = _draft.text;
    if (text != null && _ownsDraft) {
      final empty = text.text.isEmpty;
      if (empty != _wasEmpty && mounted) setState(() => _wasEmpty = empty);
      _ask(MzEditChangedIntent(widget.cell, text.value));
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final owns = draft.holds(widget.cell);
    final controller = owns ? draft.text : _shown;
    if (controller == null) return const SizedBox.shrink();
    _wasEmpty = controller.text.isEmpty;
    final scope = MzTableScope.of(context);
    final column = MzTableScope.cellColumnOf(context, widget.cell.column);
    final colors = MzTableTokens.of(context).colors;
    final look = _look();
    final style = (widget.style ?? DefaultTextStyle.of(context).style).merge(
      look?.textStyle,
    );
    final x = (column?.textAlignment ?? AlignmentDirectional.centerStart)
        .resolve(Directionality.of(context))
        .x;
    final error = owns ? draft.error : null;
    Widget field = Shortcuts(
      includeSemantics: false,
      shortcuts: draft.entering ? _enteringKeys : _editingKeys,
      child: Actions(
        actions: _lineEnds,
        child: Semantics(
          label: _editorName(context, column, widget.cell.column),
          enabled: owns,
          onTap: owns ? _requestKeyboard : null,
          onFocus: owns ? _requestKeyboard : null,
          child: EditableText(
            key: editableTextKey,
            controller: controller,
            focusNode: _focus,
            autofillHints: null,
            readOnly: !owns,
            rendererIgnoresPointer: true,
            selectAllOnFocus: false,
            style: style,
            textScaler: mzFieldTextScalerOf(context),
            cursorColor: style.color ?? colors.onSurface,
            backgroundCursorColor: colors.surface,
            selectionColor: colors.selection,
            textAlign: x < 0 ? .left : (x > 0 ? .right : .center),
            keyboardType: widget.keyboardType,
            inputFormatters: widget.inputFormatters,
            onChanged: _changed,
            onEditingComplete: _submit,
            onTapOutside: _watchOutsideTap,
          ),
        ),
      ),
    );
    // On Web, EditableText's AutomaticKeepAliveClientMixin parks the focused
    // row in the sliver's keep-alive bucket while its DOM <input> is detached
    // from semantics; when scrolled back, SemanticTextField creates an empty
    // <input> and focuses it, overwriting draft.text with "". The table's
    // MzEditDraft already preserves the edit across unmount/remount, so
    // absorbing KeepAliveNotification lets EditableText dispose and re-attach
    // cleanly with the draft's text intact.
    if (kIsWeb) {
      field = NotificationListener<KeepAliveNotification>(
        onNotification: (_) => true,
        child: field,
      );
    }
    var boxed = _mzBoxedEditor(
      context,
      kind: widget.kind,
      look: look,
      focused: owns && _focus.hasFocus,
      error: error != null,
      empty: controller.text.isEmpty,
      plain: (c) => Padding(
        padding:
            scope.theme.cellStyle?.padding ??
            const EdgeInsets.symmetric(horizontal: 8),
        child: Align(alignment: AlignmentDirectional.centerStart, child: c),
      ),
      wrap: (c) => Align(alignment: AlignmentDirectional.centerStart, child: c),
      child: field,
    );
    if (owns) {
      boxed = TextSelectionGestureDetectorBuilder(delegate: this)
          .buildGestureDetector(
            behavior: HitTestBehavior.translucent,
            child: boxed,
          );
    }
    return _MzErrorFrame(
      draft: draft,
      cell: widget.cell,
      showBorder: look?.errorBorder == null,
      liveLabel: true,
      child: boxed,
    );
  }
}

/// Up / Page Up (Down / Page Down) in an [MzCellTextEditor]: to the start
/// (the end) of its single line, extending the selection with Shift, as a
/// single-line text field does.
///
/// It stands in for the field's own action, which fails an assertion in
/// debug builds when the text is right-aligned or centered (a number
/// column): `TextPainter.computeLineMetrics` returns a new list for a
/// nonzero paint offset, so the caret run that action starts is never
/// valid.
class _MzLineEndAction<I extends DirectionalCaretMovementIntent>
    extends ContextAction<I> {
  _MzLineEndAction(this._text);

  final TextEditingController? Function() _text;

  @override
  bool isEnabled(I intent, [BuildContext? context]) =>
      _text()?.selection.isValid ?? false;

  @override
  Object? invoke(I intent, [BuildContext? context]) {
    final value = _text()!.value;
    final end = TextPosition(offset: intent.forward ? value.text.length : 0);
    final selection = intent.collapseSelection
        ? TextSelection.fromPosition(end)
        : value.selection.extendTo(end);
    return Actions.invoke(
      context!,
      UpdateSelectionIntent(value, selection, SelectionChangedCause.keyboard),
    );
  }
}

/// Places a refused value's message below its cell, from the cell's start
/// edge, kept on the overlay (and inside [bounds] when given).
class _MzEditorErrorLayout extends SingleChildLayoutDelegate {
  const _MzEditorErrorLayout({
    required this.cell,
    required this.direction,
    this.bounds,
  });

  final Rect cell;
  final TextDirection direction;
  final Rect? bounds;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.max(0, constraints.maxWidth),
        maxHeight: math.max(0, constraints.maxHeight),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final minX = bounds == null ? 0.0 : math.max<double>(0, bounds!.left);
    final maxX = bounds == null
        ? math.max<double>(0, size.width - childSize.width)
        : math.max(minX, math.min(size.width, bounds!.right) - childSize.width);
    final start = direction == TextDirection.rtl
        ? cell.right - childSize.width
        : cell.left;
    final x = start.clamp(minX, maxX);
    var y = cell.bottom;
    if (bounds case final b?) {
      if (y + childSize.height > b.bottom &&
          cell.top - childSize.height >= b.top) {
        y = cell.top - childSize.height;
      }
    }
    if (y + childSize.height > size.height) y = cell.top - childSize.height;
    return Offset(x, math.max(0, y));
  }

  @override
  bool shouldRelayout(_MzEditorErrorLayout oldDelegate) =>
      cell != oldDelegate.cell ||
      direction != oldDelegate.direction ||
      bounds != oldDelegate.bounds;
}

/// A yes / no editor of the table's open cell: a checkbox that commits
/// the other value when tapped, Space or Enter pressed (`ActivateIntent`),
/// as `Checkbox` toggles. Space on a focused checkbox cell toggles it
/// without opening the editor. It takes the focus as the edit comes to its
/// cell (as it mounts, or a row's other editor becoming the open one, as
/// the text editor does); inside a row edit a toggle reports the cell and
/// the row's edit goes on.
class MzCellCheckboxEditor extends StatefulWidget {
  /// A checkbox editor of [cell], on the table's [draft].
  const MzCellCheckboxEditor({
    required this.cell,
    required this.draft,
    super.key,
    this.editorStyle,
  });

  /// The cell edited.
  final MzTableVicinity cell;

  /// The table's draft (`MzCellEditorBuilder`): the editor commits the
  /// other value of its `MzEditDraft.value` while it holds [cell].
  final MzEditDraft draft;

  /// This editor's look (padding, alignment, box), over the theme's
  /// `MzCellEditorThemeData.checkbox` (`all` does not apply to a
  /// checkbox); the checkbox fills its cell when both are null.
  final MzCellEditorStyle? editorStyle;

  @override
  State<MzCellCheckboxEditor> createState() => _MzCellCheckboxEditorState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('cell', cell))
      ..add(DiagnosticsProperty('draft', draft))
      ..add(
        DiagnosticsProperty('editorStyle', editorStyle, defaultValue: null),
      );
  }
}

class _MzCellCheckboxEditorState extends State<MzCellCheckboxEditor>
    with _MzDraftEditorMixin<MzCellCheckboxEditor> {
  @override
  MzEditDraft _draftOf(MzCellCheckboxEditor w) => w.draft;

  @override
  MzTableVicinity get _cell => widget.cell;

  @override
  MzCellEditorKind get _kind => MzCellEditorKind.checkbox;

  @override
  MzCellEditorStyle? get _editorStyle => widget.editorStyle;

  @override
  String get _focusLabel => 'MzCellCheckboxEditor';

  /// The checkbox [box] in the editor's style: placed (centred by
  /// default) and boxed when the style has a border or fill.
  Widget _styled(Widget box, MzCellEditorStyle? look, {bool error = false}) =>
      _mzBoxedEditor(
        context,
        kind: _kind,
        look: look,
        focused: _hasFocus,
        error: error,
        fallback: Alignment.center,
        wrap: (c) => SizedBox.square(dimension: 40, child: c),
        boxIf: (l) =>
            l.border != null ||
            l.enabledBorder != null ||
            l.focusedBorder != null ||
            l.errorBorder != null ||
            l.fillColor != null,
        child: box,
      );

  /// The checkbox showing [value]: the slot's (Material's `Checkbox`),
  /// else the table's painted one.
  Widget _check({
    required bool value,
    required MzTableThemeData theme,
    ValueChanged<bool?>? onChanged,
  }) =>
      MzTableSlots.maybeOf(context)?.checkboxBuilder
          ?.call(context, value, onChanged) ??
      CustomPaint(
        painter: MzCheckboxPainter(
          value: value,
          style: mzCheckboxStyle(null, theme),
        ),
        child: const SizedBox.expand(),
      );

  @override
  void _onOutsideTapUp(Offset position) {
    if (_hitsDataRow(context, position)) return;
    if (_ownsDraft) {
      return _commitOutsideTap(
        position,
        _draft.value == true || _draft.value == 1,
      );
    }
    if (!_inTable(context, position)) _unfocusOutside();
  }

  @override
  Widget build(BuildContext context) {
    final cell = widget.cell;
    final draft = widget.draft;
    final theme = MzTableScope.of(context).theme;
    final look = _look();
    if (!draft.holds(cell)) {
      // A row's other editor (`MzRowEditors.all`): its cell's start, a
      // staged value too; a press on it is the row's, which moves the
      // edit there.
      final start = MzTableEditScope.startOfCell(context, cell)?.$1;
      return IgnorePointer(
        child: _styled(
          _check(value: start == true || start == 1, theme: theme),
          look,
        ),
      );
    }
    final value = draft.value == true || draft.value == 1;
    void toggle() => Actions.maybeInvoke(
      context,
      MzCommitEditIntent(cell, !value, MzCellEditEndReason.tap),
    );
    void commitAway(MzCellEditEndReason reason) {
      if (!draft.holds(cell)) return;
      Actions.maybeInvoke(context, MzCommitEditIntent(cell, value, reason));
    }

    final column = MzTableScope.cellColumnOf(context, cell.column);
    final rowMode =
        MzTableEditScope.maybeOf(context)?.editing?.mode == MzEditMode.row;
    return Semantics(
      label: _editorName(context, column, cell.column),
      checked: value,
      onTap: toggle,
      child: TapRegion(
        onTapOutside: _watchOutsideTap,
        child: _MzErrorFrame(
          draft: draft,
          cell: cell,
          showBorder: look?.errorBorder == null,
          child: Shortcuts(
            includeSemantics: false,
            shortcuts: rowMode ? _rowCheckboxKeys : _sidewaysKeys,
            child: FocusableActionDetector(
              focusNode: _focus,
              mouseCursor: SystemMouseCursors.click,
              onFocusChange: (focused) {
                setState(() {});
                if (!focused && _focusLeftToOther(_focus)) {
                  commitAway(MzCellEditEndReason.focusLeft);
                }
              },
              actions: {
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) => toggle(),
                ),
                if (rowMode)
                  _MzSubmitRowIntent: CallbackAction<_MzSubmitRowIntent>(
                    onInvoke: (_) => commitAway(MzCellEditEndReason.enter),
                  ),
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: toggle,
                child: _styled(
                  _check(
                    value: value,
                    theme: theme,
                    onChanged: (_) => toggle(),
                  ),
                  look,
                  error: draft.error != null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A choice editor of the table's open cell: the current option, and the
/// list of [options] it opens as it mounts (a `RawMenuAnchor`), as
/// `DropdownMenu` lists its entries; opened by a key typed on the cell,
/// the options whose label starts with it. An edit that moved on to it
/// by Tab or an arrow key waits for Enter, Space or a tap. Picking one
/// commits it;
/// closing the list without a pick cancels the edit.
class MzCellChoiceEditor<V> extends StatefulWidget {
  /// A choice editor of [cell] over [options].
  const MzCellChoiceEditor({
    required this.cell,
    required this.draft,
    required this.options,
    required this.labelOf,
    super.key,
    this.editorStyle,
  });

  /// The cell edited.
  final MzTableVicinity cell;

  /// The table's draft (`MzCellEditorBuilder`): the editor's current
  /// option is its `MzEditDraft.value` while it holds [cell].
  final MzEditDraft draft;

  /// The options, in order.
  final List<V> options;

  /// The label of an option (or of none, null).
  final String Function(Object? value) labelOf;

  /// This editor's look (box, padding, text style), over the theme's
  /// (`MzTableThemeData.editorTheme`, choice); the plain label when both
  /// are null.
  final MzCellEditorStyle? editorStyle;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('cell', cell))
      ..add(DiagnosticsProperty('draft', draft))
      ..add(DiagnosticsProperty('editorStyle', editorStyle, defaultValue: null))
      ..add(IterableProperty<V>('options', options))
      ..add(
        ObjectFlagProperty<String Function(Object? value)>.has(
          'labelOf',
          labelOf,
        ),
      );
  }

  @override
  State<MzCellChoiceEditor<V>> createState() => _MzCellChoiceEditorState<V>();
}

class _MzCellChoiceEditorState<V> extends State<MzCellChoiceEditor<V>>
    with _MzDraftEditorMixin<MzCellChoiceEditor<V>> {
  final MenuController _menu = MenuController();
  Map<ViewportOffset, double>? _scrollOffsets;
  bool _picked = false;
  bool _scrollDismissed = false;

  void _attachScrollListeners() =>
      _watchTableScrolls(context, _scrollOffsets ??= {}, _onScroll);

  void _detachScrollListeners() {
    if (_scrollOffsets case final offsets?) {
      _unwatchTableScrolls(offsets, _onScroll);
    }
  }

  void _onScroll() {
    final offsets = _scrollOffsets;
    if (offsets == null) return;
    for (final MapEntry(key: offset, value: initial) in offsets.entries) {
      if (offset.hasPixels && offset.pixels != initial) {
        _detachScrollListeners();
        if (!mounted || !_menu.isOpen) return;
        _scrollDismissed = true;
        try {
          _menu.close();
        } finally {
          _scrollDismissed = false;
        }
        return;
      }
    }
  }

  @override
  void deactivate() {
    _detachScrollListeners();
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    if (_menu.isOpen) _attachScrollListeners();
  }

  @override
  void dispose() {
    _detachScrollListeners();
    super.dispose();
  }

  @override
  MzEditDraft _draftOf(MzCellChoiceEditor<V> w) => w.draft;

  @override
  MzTableVicinity get _cell => widget.cell;

  @override
  MzCellEditorKind get _kind => MzCellEditorKind.choice;

  @override
  MzCellEditorStyle? get _editorStyle => widget.editorStyle;

  @override
  String get _focusLabel => 'MzCellChoiceEditor';

  // The pick commits first: the draft then holds no cell, so the list
  // closing after it cancels nothing (in a row edit it still holds it,
  // waiting: see _closed). A refused pick keeps the list open.
  void _pick(V option) {
    final refused = Actions.maybeInvoke(
      context,
      MzCommitEditIntent(
        widget.cell,
        option,
        MzCellEditEndReason.enter,
        picked: true,
      ),
    );
    if (refused == null) {
      _picked = true;
      try {
        _menu.close();
      } finally {
        _picked = false;
      }
      if (mounted && _draft.holds(widget.cell)) _focus.requestFocus();
    }
  }

  void _closed() {
    _detachScrollListeners();
    // Closed without a pick (Escape, a tap outside, or scroll): the edit
    // ends cancelled, once (the draft holds the cell until then). In a row
    // edit the row's edit goes on in the cell, which takes the keyboard
    // back, the list waiting (MzCancelEditIntent).
    if (_picked) return;
    if (mounted && _draft.holds(widget.cell)) {
      Actions.maybeInvoke(context, MzCancelEditIntent(widget.cell));
      if (!_scrollDismissed && mounted && _draft.holds(widget.cell)) {
        _focus.requestFocus();
      }
    }
  }

  void _commitAway(MzCellEditEndReason reason) {
    if (_menu.isOpen || !_draft.holds(widget.cell)) return;
    Actions.maybeInvoke(
      context,
      MzCommitEditIntent(widget.cell, _draft.value, reason),
    );
  }

  @override
  void _onOutsideTapUp(Offset position) {
    if (_hitsDataRow(context, position) || _menu.isOpen) return;
    if (_ownsDraft) return _commitOutsideTap(position, _draft.value);
    if (!_inTable(context, position)) _unfocusOutside();
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final look = _look();
    if (!draft.holds(widget.cell)) {
      // A row's other editor (`MzRowEditors.all`): its option, the list
      // closed; a press on it is the row's, which moves the edit there.
      final start = MzTableEditScope.startOfCell(context, widget.cell)?.$1;
      return IgnorePointer(child: _pickerLabel(widget.labelOf(start), look));
    }
    final colors = MzTableTokens.of(context).colors;
    final label = widget.labelOf(draft.value);
    // A key typed on the cell lists the options whose label starts with
    // it (all when none does).
    // (A text draft's start is its text, not a key typed.)
    final typed = draft.text == null ? draft.initialText?.toLowerCase() : null;
    final matching = [
      if (typed != null)
        for (final option in widget.options)
          if (widget.labelOf(option).toLowerCase().startsWith(typed)) option,
    ];
    final options = matching.isEmpty ? widget.options : matching;
    return RawMenuAnchor(
      controller: _menu,
      childFocusNode: _focus,
      onOpen: _attachScrollListeners,
      onClose: _closed,
      overlayBuilder: (context, info) {
        final anchor = info.anchorRect;
        final current = options.indexWhere((o) => o == draft.value);
        final slot = MzTableSlots.maybeOf(context)?.choicePickerBuilder;
        return Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: _MzEditorErrorLayout(
              cell: anchor,
              direction: Directionality.of(context),
            ),
            child: TapRegion(
              groupId: info.tapRegionGroupId,
              // The list's own keys, as a menu's: the arrows walk its
              // options and Enter or Space picks one, before the table's
              // keys (which move the cell) hear them.
              child: Shortcuts(
                shortcuts: _choiceKeys,
                // Its own scope, so that the option it opens on takes the
                // focus from the editor (autofocus), and its own Tab order
                // (the table is one Tab stop; a list's options are many).
                child: FocusScope(
                  child: FocusTraversalGroup(
                    child: slot != null
                        ? slot(
                            context,
                            MzChoicePickerDetails(
                              labels: [
                                for (final option in options)
                                  widget.labelOf(option),
                              ],
                              current: current < 0 ? null : current,
                              onPicked: (i) => _pick(options[i]),
                            ),
                          )
                        : DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surface,
                              border: Border.all(color: colors.outline),
                            ),
                            child: SingleChildScrollView(
                              primary: false,
                              child: IntrinsicWidth(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (final (i, option) in options.indexed)
                                      _MzChoiceOption(
                                        label: widget.labelOf(option),
                                        selected: option == draft.value,
                                        // The current option, else the first.
                                        focused:
                                            i == (current < 0 ? 0 : current),
                                        onPick: () => _pick(option),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: _mzPickerShell(
        context,
        draft: draft,
        cell: widget.cell,
        focus: _focus,
        label: label,
        showBorder: look?.errorBorder == null,
        onActivate: _open,
        onTap: _open,
        onSubmit: () => _commitAway(MzCellEditEndReason.enter),
        onTapOutside: (event) {
          if (!_menu.isOpen) _watchOutsideTap(event);
        },
        onFocusChange: (focused) {
          setState(() {});
          if (focused && !_draft.moved) {
            _open();
          } else if (!focused && !_menu.isOpen && _focusLeftToOther(_focus)) {
            _commitAway(MzCellEditEndReason.focusLeft);
          }
        },
        child: _pickerLabel(label, look, error: draft.error != null),
      ),
    );
  }

  void _open() {
    if (!_menu.isOpen && _draft.holds(widget.cell)) _menu.open();
  }
}

/// Commits the open row edit on Enter from a non-text editor (checkbox,
/// choice, date) in [MzEditMode.row].
class _MzSubmitRowIntent extends Intent {
  const _MzSubmitRowIntent();
}

/// The keys of a checkbox editor in [MzEditMode.row]: Enter commits the row
/// edit while Space toggles the checkbox.
final Map<ShortcutActivator, Intent> _rowCheckboxKeys = {
  ..._sidewaysKeys,
  const SingleActivator(.enter): const _MzSubmitRowIntent(),
  const SingleActivator(.numpadEnter): const _MzSubmitRowIntent(),
  const SingleActivator(.space): const ActivateIntent(),
};

/// The keys of a picker editor's field (the choice list's, the date
/// picker's): the checkbox's, and Enter, Space, F4 or Alt+ArrowDown open the
/// picker ([ActivateIntent]), as a menu button's.
@internal
final Map<ShortcutActivator, Intent> mzPickerFieldKeys = {
  ..._sidewaysKeys,
  const SingleActivator(.enter): const ActivateIntent(),
  const SingleActivator(.numpadEnter): const ActivateIntent(),
  const SingleActivator(.space): const ActivateIntent(),
  const SingleActivator(.f4): const ActivateIntent(),
  const SingleActivator(.arrowDown, alt: true): const ActivateIntent(),
};

/// The keys of a picker editor's field in [MzEditMode.row] when the picker is
/// closed: Enter commits the row edit while Space, F4 or Alt+ArrowDown open
/// the picker.
final Map<ShortcutActivator, Intent> _rowPickerFieldKeys = {
  ..._sidewaysKeys,
  const SingleActivator(.enter): const _MzSubmitRowIntent(),
  const SingleActivator(.numpadEnter): const _MzSubmitRowIntent(),
  const SingleActivator(.space): const ActivateIntent(),
  const SingleActivator(.f4): const ActivateIntent(),
  const SingleActivator(.arrowDown, alt: true): const ActivateIntent(),
};

const Map<ShortcutActivator, Intent> _choiceKeys = {
  SingleActivator(.arrowDown): NextFocusIntent(),
  SingleActivator(.arrowUp): PreviousFocusIntent(),
  SingleActivator(.enter): ActivateIntent(),
  SingleActivator(.numpadEnter): ActivateIntent(),
  SingleActivator(.space): ActivateIntent(),
};

class _MzChoiceOption extends StatelessWidget {
  const _MzChoiceOption({
    required this.label,
    required this.selected,
    required this.focused,
    required this.onPick,
  });

  final String label;
  final bool selected;

  /// Whether the option takes the focus as the list opens.
  final bool focused;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: FocusableActionDetector(
      autofocus: focused,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => onPick(),
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPick,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(label),
        ),
      ),
    ),
  );
}

/// The name a cell's editor is read by: its column's name
/// (`MzColumn.labelOr`), else its id.
String _editorName(BuildContext context, MzColumn? column, Object id) =>
    column?.labelOr(MzTableLocalizations.of(context).untitledColumn) ?? '$id';

/// Shared boxed-editor chrome for text, checkbox, choice and date editors.
Widget _mzBoxedEditor(
  BuildContext context, {
  required MzCellEditorKind kind,
  required MzCellEditorStyle? look,
  required bool focused,
  required bool error,
  required Widget child,
  bool empty = false,
  AlignmentGeometry fallback = AlignmentDirectional.centerStart,
  Widget Function(Widget child)? plain,
  Widget Function(Widget child)? wrap,
  bool Function(MzCellEditorStyle look)? boxIf,
}) {
  if (MzTableSlots.maybeOf(context)?.editorBoxBuilder case final slot?) {
    final boxed = slot(
      context,
      MzCellEditorBoxDetails(
        kind: kind,
        style: look,
        focused: focused,
        error: error,
        empty: empty,
        child: child,
      ),
    );
    return look?.place(boxed, fallback: fallback) ?? boxed;
  }
  if (look == null) return plain != null ? plain(child) : child;
  final inner = wrap != null ? wrap(child) : child;
  final box = boxIf == null || boxIf(look)
      ? look.box(context, inner, focused: focused, error: error)
      : inner;
  return look.place(box, fallback: fallback);
}

/// A date editor of the table's open cell: with a date picker in scope
/// ([MzTableSlots.showDatePicker], Material's under `MzMaterialTableTheme`)
/// the cell's date and its picker. The picker opens as the user opens the
/// edit (a tap, Enter, F2, code activating the cell) and on a tap, Enter
/// or Space on the editor; an edit that only moved on to the cell (Tab, an
/// arrow: `MzEditDraft.moved`) leaves it shut, so Tab passes the
/// pickers. A pick commits it, closing the picker without one cancels the
/// edit. An edit begun by typing (`MzEditDraft.entering`) types the date,
/// as does the plain look without a picker (a [MzCellTextEditor] of the
/// column's text).
///
/// `MzColumnType.date(editable: true)` makes one for each date cell.
class MzCellDateEditor extends StatefulWidget {
  /// A date editor of [cell], picking between [firstDate] and [lastDate].
  const MzCellDateEditor({
    required this.cell,
    required this.draft,
    super.key,
    this.firstDate,
    this.lastDate,
    this.editorStyle,
  });

  /// The cell edited.
  final MzTableVicinity cell;

  /// The table's draft (`MzCellEditorBuilder`): its text is the cell's
  /// date as the editor shows it while it holds [cell].
  final MzEditDraft draft;

  /// The earliest date the picker offers; 100 years before today when
  /// null.
  final DateTime? firstDate;

  /// The latest date the picker offers; 100 years after today when null.
  final DateTime? lastDate;

  /// This editor's look, over the theme's (`MzTableThemeData.editorTheme`,
  /// date).
  final MzCellEditorStyle? editorStyle;

  @override
  State<MzCellDateEditor> createState() => _MzCellDateEditorState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('cell', cell))
      ..add(DiagnosticsProperty('draft', draft))
      ..add(DiagnosticsProperty('editorStyle', editorStyle, defaultValue: null))
      ..add(DiagnosticsProperty('firstDate', firstDate))
      ..add(DiagnosticsProperty('lastDate', lastDate));
  }
}

class _MzCellDateEditorState extends State<MzCellDateEditor>
    with _MzDraftEditorMixin<MzCellDateEditor> {
  bool _picking = false;
  bool _autoOpened = false;

  @override
  MzEditDraft _draftOf(MzCellDateEditor w) => w.draft;

  @override
  MzTableVicinity get _cell => widget.cell;

  @override
  MzCellEditorKind get _kind => MzCellEditorKind.date;

  @override
  MzCellEditorStyle? get _editorStyle => widget.editorStyle;

  @override
  String get _focusLabel => 'MzCellDateEditor';

  bool get _textMode =>
      context.getInheritedWidgetOfExactType<MzTableSlots>()?.showDatePicker ==
          null ||
      (_draft.entering && _draft.holds(widget.cell));

  @override
  void _follow() {
    if (!_textMode) super._follow();
  }

  @override
  void didUpdateWidget(MzCellDateEditor oldWidget) {
    if (widget.cell != oldWidget.cell || !widget.draft.holds(widget.cell)) {
      _autoOpened = false;
    }
    super.didUpdateWidget(oldWidget);
  }

  DateTime? _date() {
    final text = _draft.text?.text ?? '';
    final column = MzTableScope.cellColumnOf(context, widget.cell.column);
    try {
      final value = column?.parse?.call(text) ?? DateTime.tryParse(text);
      return value is DateTime ? value : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _pick(MzShowDatePicker show) async {
    if (_picking || !_draft.holds(widget.cell)) return;
    final now = DateTime.now();
    var first = widget.firstDate ?? DateTime(now.year - 100);
    var last = widget.lastDate ?? DateTime(now.year + 100);
    if (first.isAfter(last)) {
      widget.firstDate == null ? first = last : last = first;
    }
    var initial = _date() ?? DateTime(now.year, now.month, now.day);
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    _picking = true;
    final DateTime? picked;
    try {
      picked = await show(
        context,
        MzDatePickerDetails(
          initialDate: initial,
          firstDate: first,
          lastDate: last,
        ),
      );
    } finally {
      _picking = false;
    }
    if (!mounted || !_draft.holds(widget.cell)) return;
    Actions.maybeInvoke(
      context,
      picked == null
          ? MzCancelEditIntent(widget.cell)
          : MzCommitEditIntent(widget.cell, picked, .enter, picked: true),
    );
    if (mounted && _draft.holds(widget.cell)) _focus.requestFocus();
  }

  @override
  void _onOutsideTapUp(Offset position) {
    if (_hitsDataRow(context, position) || _picking) return;
    if (_ownsDraft) {
      return _commitOutsideTap(position, _draft.text?.text ?? '');
    }
    if (!_inTable(context, position)) _unfocusOutside();
  }

  @override
  Widget build(BuildContext context) {
    final show = MzTableSlots.maybeOf(context)?.showDatePicker;
    if (show == null || (_draft.entering && _draft.holds(widget.cell))) {
      return MzCellTextEditor(
        cell: widget.cell,
        draft: widget.draft,
        editorStyle: widget.editorStyle,
        kind: .date,
        keyboardType: TextInputType.datetime,
      );
    }
    final draft = _draft;
    final look = _look();
    if (!draft.holds(widget.cell)) {
      final label =
          MzTableEditScope.startOfCell(context, widget.cell)?.$2 ?? '';
      return IgnorePointer(
        child: _pickerLabel(label, look, empty: label.isEmpty),
      );
    }
    final label = draft.text?.text ?? '';
    void commitAway(MzCellEditEndReason reason) {
      if (_picking || !draft.holds(widget.cell)) return;
      Actions.maybeInvoke(
        context,
        MzCommitEditIntent(widget.cell, label, reason),
      );
    }

    void open() => unawaited(_pick(show));
    return _mzPickerShell(
      context,
      draft: draft,
      cell: widget.cell,
      focus: _focus,
      label: label,
      showBorder: look?.errorBorder == null,
      onActivate: open,
      onTap: open,
      onSubmit: () => commitAway(.enter),
      onTapOutside: (event) {
        if (!_picking) _watchOutsideTap(event);
      },
      onFocusChange: (focused) {
        setState(() {});
        if (focused && !_draft.moved && !_autoOpened) {
          _autoOpened = true;
          open();
        } else if (!focused && _focusLeftToOther(_focus)) {
          commitAway(.focusLeft);
        }
      },
      child: _pickerLabel(
        label,
        look,
        error: draft.error != null,
        empty: label.isEmpty,
      ),
    );
  }
}

mixin _MzDraftEditorMixin<W extends StatefulWidget> on State<W> {
  FocusNode? _focusNode;
  int? _outsidePointer;
  FocusNode get _focus => _focusNode ??= FocusNode(debugLabel: _focusLabel);
  bool get _hasFocus => _focusNode?.hasFocus ?? false;

  void _onOutsideTapUp(Offset position) {}

  void _commitOutsideTap(
    Offset position,
    Object? value, {
    bool picked = false,
  }) {
    final inTable = _inTable(context, position);
    final error = Actions.maybeInvoke(
      context,
      MzCommitEditIntent(
        _cell,
        value,
        inTable ? MzCellEditEndReason.tap : MzCellEditEndReason.focusLeft,
        picked: picked,
      ),
    );
    if (error == null && !inTable) _unfocusOutside();
  }

  void _unfocusOutside() {
    if (_focusNode case final node? when _isStillTargetFocus(node)) {
      node.unfocus();
    }
  }

  void _watchOutsideTap(PointerDownEvent event) {
    if (_hitsDataRow(context, event.position)) return;
    _stopOutsideTap();
    _outsidePointer = event.pointer;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handleOutsidePointer);
  }

  void _stopOutsideTap() {
    if (_outsidePointer == null) return;
    _outsidePointer = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _handleOutsidePointer,
    );
  }

  void _handleOutsidePointer(PointerEvent event) {
    if (event.pointer != _outsidePointer) return;
    if (event is PointerUpEvent) {
      _stopOutsideTap();
      if (mounted) _onOutsideTapUp(event.position);
    } else if (event is PointerCancelEvent) {
      _stopOutsideTap();
    }
  }

  MzEditDraft _draftOf(W widget);
  MzEditDraft get _draft => _draftOf(widget);
  MzTableVicinity get _cell;
  MzCellEditorKind get _kind;
  MzCellEditorStyle? get _editorStyle;
  String get _focusLabel;
  bool get _ownsDraft => _draft.holds(_cell);

  MzCellEditorStyle? _look() =>
      MzCellEditorStyle.of(context, _kind, _editorStyle);

  Widget _pickerLabel(
    String label,
    MzCellEditorStyle? look, {
    bool error = false,
    bool empty = false,
  }) => _mzBoxedEditor(
    context,
    kind: _kind,
    look: look,
    focused: _hasFocus,
    error: error,
    empty: empty,
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: look?.textStyle,
      ),
    ),
  );

  @override
  void initState() {
    super.initState();
    _draft.addListener(_draftChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(W oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldDraft = _draftOf(oldWidget);
    if (!identical(_draft, oldDraft)) {
      oldDraft.removeListener(_draftChanged);
      _draft.addListener(_draftChanged);
    }
    _follow();
  }

  @override
  void dispose() {
    _stopOutsideTap();
    _draft.removeListener(_draftChanged);
    _focusNode?.dispose();
    super.dispose();
  }

  void _follow() {
    if (_ownsDraft && !_hasFocus) _focus.requestFocus();
  }

  void _draftChanged() {
    if (mounted) setState(() {});
  }
}

Widget _mzPickerShell(
  BuildContext context, {
  required MzEditDraft draft,
  required MzTableVicinity cell,
  required FocusNode focus,
  required String label,
  required bool showBorder,
  required VoidCallback onActivate,
  required VoidCallback onTap,
  required ValueChanged<PointerDownEvent> onTapOutside,
  required ValueChanged<bool> onFocusChange,
  required Widget child,
  VoidCallback? onSubmit,
}) {
  final rowSubmit =
      onSubmit != null &&
      MzTableEditScope.maybeOf(context)?.editing?.mode == MzEditMode.row;
  return TapRegion(
    onTapOutside: onTapOutside,
    child: _MzErrorFrame(
      draft: draft,
      cell: cell,
      showBorder: showBorder,
      child: Shortcuts(
        includeSemantics: false,
        shortcuts: rowSubmit ? _rowPickerFieldKeys : mzPickerFieldKeys,
        child: Actions(
          actions: {
            ActivateIntent: CallbackAction(onInvoke: (_) => onActivate()),
            if (rowSubmit)
              _MzSubmitRowIntent: CallbackAction<_MzSubmitRowIntent>(
                onInvoke: (_) => onSubmit(),
              ),
          },
          child: Focus(
            focusNode: focus,
            onFocusChange: onFocusChange,
            child: Semantics(
              button: true,
              label: _editorName(
                context,
                MzTableScope.cellColumnOf(context, cell.column),
                cell.column,
              ),
              value: label,
              onTap: onTap,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: child,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

RenderMzTableNode? _tableNodeOf(BuildContext context) {
  var node = context.findRenderObject();
  while (node != null && node is! RenderMzTableNode) {
    node = node.parent;
  }
  return node is RenderMzTableNode ? node : null;
}

RenderMzTableRow? _tableRowOf(BuildContext context) {
  var node = context.findRenderObject();
  while (node != null && node is! RenderMzTableRow) {
    node = node.parent;
  }
  return node is RenderMzTableRow ? node : null;
}

void _watchTableScrolls(
  BuildContext context,
  Map<ViewportOffset, double> offsets,
  VoidCallback listener,
) {
  _unwatchTableScrolls(offsets, listener);
  void watch(ViewportOffset? offset) {
    if (offset == null || offsets.containsKey(offset)) return;
    offsets[offset] = offset.hasPixels ? offset.pixels : 0;
    offset.addListener(listener);
  }

  if (context.getInheritedWidgetOfExactType<MzTableScope>() case final scope?) {
    watch(scope.horizontal.body);
    watch(scope.horizontal.leading);
    watch(scope.horizontal.trailing);
  }
  context.visitAncestorElements((element) {
    if (element is StatefulElement && element.state is ScrollableState) {
      watch((element.state as ScrollableState).position);
    }
    return true;
  });
}

void _unwatchTableScrolls(
  Map<ViewportOffset, double> offsets,
  VoidCallback listener,
) {
  for (final offset in offsets.keys) {
    offset.removeListener(listener);
  }
  offsets.clear();
}

bool _inTable(BuildContext context, Offset position) {
  if (_tableNodeOf(context) case final node?) {
    return node.globalViewport?.contains(position) ?? false;
  }
  final table = Scrollable.maybeOf(
    context,
    axis: Axis.vertical,
  )?.context.findRenderObject();
  return table is RenderBox &&
      table.hasSize &&
      table.paintBounds.contains(table.globalToLocal(position));
}

bool _hitsDataRow(BuildContext context, Offset position) =>
    _tableNodeOf(context)?.hitsDataRow(position) ?? _inTable(context, position);

bool _focusLeftToOther(FocusNode focus) {
  final primary = FocusManager.instance.primaryFocus;
  return primary != null &&
      !(primary is FocusScopeNode && focus.ancestors.contains(primary));
}

bool _isStillTargetFocus(FocusNode focus) {
  if (!focus.hasFocus) return false;
  FocusNode? current = FocusManager.instance.rootScope;
  while (current is FocusScopeNode) {
    current = current.focusedChild;
  }
  return current == focus;
}

/// Shows a validation error frame and popover for cell editors whenever
/// [draft] holds [cell] with an error.
class _MzErrorFrame extends StatefulWidget {
  const _MzErrorFrame({
    required this.draft,
    required this.cell,
    required this.child,
    this.showBorder = true,
    this.liveLabel = false,
  });

  final MzEditDraft draft;
  final MzTableVicinity cell;
  final Widget child;
  final bool showBorder;
  final bool liveLabel;

  @override
  State<_MzErrorFrame> createState() => _MzErrorFrameState();
}

class _MzErrorFrameState extends State<_MzErrorFrame> {
  OverlayPortalController _portal = OverlayPortalController(
    debugLabel: 'mz_table editor error',
  );
  Map<ViewportOffset, double>? _scrollOffsets;

  String? get _error =>
      widget.draft.holds(widget.cell) ? widget.draft.error : null;

  void _attachScrollListeners() =>
      _watchTableScrolls(context, _scrollOffsets ??= {}, _onScroll);

  void _detachScrollListeners() {
    if (_scrollOffsets case final offsets?) {
      _unwatchTableScrolls(offsets, _onScroll);
    }
  }

  void _onScroll() {
    final offsets = _scrollOffsets;
    if (offsets == null) return;
    var moved = false;
    for (final entry in offsets.entries) {
      final offset = entry.key;
      if (offset.hasPixels && offset.pixels != entry.value) {
        offsets[offset] = offset.pixels;
        moved = true;
      }
    }
    if (moved && mounted) setState(() {});
  }

  void _sync() {
    if (!mounted || widget.draft.inBuild) return;
    if (_error == null) {
      _detachScrollListeners();
      if (_portal.isShowing) _portal.hide();
    } else {
      _attachScrollListeners();
      if (Overlay.maybeOf(context) != null && !_portal.isShowing) {
        _portal.show();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    widget.draft.addListener(_onDraft);
    if (_error != null) _portal.show();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_error != null) {
      _attachScrollListeners();
    } else {
      _detachScrollListeners();
    }
  }

  @override
  void didUpdateWidget(_MzErrorFrame old) {
    super.didUpdateWidget(old);
    if (widget.draft != old.draft) {
      old.draft.removeListener(_onDraft);
      widget.draft.addListener(_onDraft);
    }
    if (_error != null) {
      _attachScrollListeners();
    } else {
      _detachScrollListeners();
    }
    if ((_error != null) != _portal.isShowing) {
      _portal = OverlayPortalController(debugLabel: 'mz_table editor error');
      if (_error != null) _portal.show();
    }
  }

  @override
  void deactivate() {
    _detachScrollListeners();
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    if (_error != null) _attachScrollListeners();
  }

  void _onDraft() {
    _sync();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _detachScrollListeners();
    widget.draft.removeListener(_onDraft);
    super.dispose();
  }

  ({Rect anchor, Rect? bounds})? _visibleAnchor(Rect cell) {
    final node = _tableNodeOf(context);
    if (node == null) return (anchor: cell, bounds: null);
    final overlay = Overlay.maybeOf(context)?.context.findRenderObject();
    final viewport = node.bodyViewport(
      ancestor: overlay,
      rowIndex: widget.cell.row,
    );
    if (viewport == null || viewport.isEmpty) return null;
    if (cell.bottom <= viewport.top + 0.5 ||
        cell.top >= viewport.bottom - 0.5 ||
        cell.right <= viewport.left + 0.5 ||
        cell.left >= viewport.right - 0.5) {
      return null;
    }
    var left = cell.left;
    var right = cell.right;
    if (_tableRowOf(context) case final row? when row.attached && row.hasSize) {
      final rowVisible = row.cellRectOf(widget.cell.column);
      if (rowVisible == null || rowVisible.isEmpty) return null;
      final clipped = MatrixUtils.transformRect(
        row.getTransformTo(overlay),
        rowVisible,
      );
      left = math.max(left, clipped.left);
      right = math.min(right, clipped.right);
    }
    left = math.max(left, viewport.left);
    right = math.min(right, viewport.right);
    final top = math.max(cell.top, viewport.top);
    final bottom = math.min(cell.bottom, viewport.bottom);
    if (right - left <= 0.5 || bottom - top <= 0.5) return null;
    return (anchor: Rect.fromLTRB(left, top, right, bottom), bounds: viewport);
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    final colors = MzTableTokens.of(context).colors;
    final cells = MzTableScope.of(context).theme.cellTheme;
    final errorColor = cells.errorColor ?? colors.error;
    Widget body = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: error == null || !widget.showBorder
          ? const BoxDecoration()
          : BoxDecoration(border: Border.all(color: errorColor, width: 1.5)),
      child: widget.child,
    );
    if (Overlay.maybeOf(context) != null) {
      final direction = Directionality.of(context);
      body = OverlayPortal.overlayChildLayoutBuilder(
        controller: _portal,
        overlayChildBuilder: (overlayContext, info) {
          final message = _error;
          if (message == null) return const SizedBox.shrink();
          final cell = MatrixUtils.transformRect(
            info.childPaintTransform,
            Offset.zero & info.childSize,
          );
          final visible = _visibleAnchor(cell);
          if (visible == null) return const SizedBox.shrink();
          return Positioned.fill(
            child: CustomSingleChildLayout(
              delegate: _MzEditorErrorLayout(
                cell: visible.anchor,
                direction: direction,
                bounds: visible.bounds,
              ),
              child: ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    border: Border.all(color: errorColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(
                      message,
                      style: DefaultTextStyle.of(overlayContext).style
                          .merge(cells.errorTextStyle),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        child: body,
      );
    }
    if (widget.liveLabel) {
      return Semantics(
        container: true,
        liveRegion: error != null,
        label: error,
        child: body,
      );
    }
    return Semantics(liveRegion: error != null, hint: error, child: body);
  }
}

const Object _mzUseDraftInput = Object();

/// Builder signature for [MzCellEditorHost], receiving the table-managed
/// [MzCellEditorController] so any custom input widget can plug into the
/// table's editing lifecycle without re-implementing shortcuts, focus
/// management, outside-tap commits, or validation error popovers.
typedef MzCellEditorHostBuilder = Widget Function(
  BuildContext context,
  MzCellEditorController editor,
);

/// Controller provided by [MzCellEditorHost] to wrap any custom input widget
/// (`TextField`, `CupertinoTextField`, custom numeric/date/lookup field) with
/// full table editing integration.
class MzCellEditorController {
  MzCellEditorController._(this._state);

  final _MzCellEditorHostState _state;

  /// The cell being edited.
  MzTableVicinity get cell => _state.widget.cell;

  /// The table's shared edit draft.
  MzEditDraft get draft => _state.widget.draft;

  /// The `TextEditingController` backed by `draft.text` while this cell owns
  /// the draft, or a preview controller when mounted as an inactive editor in
  /// `MzRowEditors.all`.
  TextEditingController? get textController => _state._activeTextController;

  /// The focus node managed by [MzCellEditorHost] and focused on mount.
  FocusNode get focusNode => _state._focus;

  /// Current draft value while this cell owns the draft, else the cell's
  /// starting value (`MzTableEditScope.startOfCell`).
  Object? get value => _state._currentValue;

  /// Whether this cell currently owns the table's active [draft].
  bool get ownsDraft => _state._ownsDraft;

  /// Whether this edit began by typing directly onto the cell (Enter mode).
  bool get entering => ownsDraft && draft.entering;

  /// Active validation error message for this cell, if any.
  String? get errorText => ownsDraft ? draft.error : null;

  /// Active validation result for this cell from `MzTableEditing.errors`, or
  /// an error constructed from [errorText], if any.
  MzValidation? get validation => _state._currentValidation;

  /// Updates the draft text and notifies the table (`MzCellEditUpdate`).
  void setText(String text) => _state._setText(text);

  /// Updates the draft value directly and notifies the table.
  void setValue(Object? value) => _state._setValue(value);

  /// Commits [value] (defaulting to the current draft text or value) through
  /// the table's parse, validate, and `onEdit` pipeline.
  void commit([Object? value = _mzUseDraftInput]) => _state._commit(value);

  /// Cancels the active edit (equivalent to pressing Escape).
  void cancel() => _state._cancel();
}

/// Headless host widget that adapts any custom input widget into a full
/// first-class `MzTable` cell editor.
///
/// Handles auto-focus on mount, table navigation shortcuts (Tab, Shift+Tab,
/// Up/Down arrows, Enter-mode Left/Right arrows, Escape, F2, and Ctrl+Tab),
/// focus-loss commits (window-switch safe),
/// outside-tap pointer routing, optional [MzCellEditorStyle] boxing, and
/// validation error popovers — leaving the caller responsible only for
/// rendering their input widget and forwarding its value.
class MzCellEditorHost extends StatefulWidget {
  /// Creates a headless editor host for [cell] on [draft].
  const MzCellEditorHost({
    required this.cell,
    required this.draft,
    required this.builder,
    super.key,
    this.kind = MzCellEditorKind.text,
    this.editorStyle,
    this.showErrorPopover = true,
    this.commitOnFocusLoss = true,
    this.handleNavigationKeys = true,
  });

  /// The cell being edited.
  final MzTableVicinity cell;

  /// The table's edit draft from `MzCellEditorBuilder`.
  final MzEditDraft draft;

  /// Builds the caller's custom input widget using the managed
  /// [MzCellEditorController].
  final MzCellEditorHostBuilder builder;

  /// What kind of value this editor edits (affects sideways-arrow shortcut
  /// handling and theme editor style lookup).
  final MzCellEditorKind kind;

  /// Optional editor box style; when non-null, wraps the built child with
  /// [MzCellEditorStyle] box decoration and padding.
  final MzCellEditorStyle? editorStyle;

  /// Whether to render the table's floating validation error popover when
  /// validation fails. Set to `false` when the custom input renders its own
  /// inline error decoration.
  final bool showErrorPopover;

  /// Whether moving focus away from this editor (or tapping outside the table)
  /// automatically commits the current value.
  final bool commitOnFocusLoss;

  /// Whether to bind the table's editor navigation shortcuts (`Tab`,
  /// Shift+Tab, Up/Down arrows, Escape, F2, Ctrl+Tab).
  final bool handleNavigationKeys;

  @override
  State<MzCellEditorHost> createState() => _MzCellEditorHostState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('cell', cell))
      ..add(DiagnosticsProperty('draft', draft))
      ..add(ObjectFlagProperty<Function>.has('builder', builder))
      ..add(EnumProperty('kind', kind, defaultValue: MzCellEditorKind.text))
      ..add(DiagnosticsProperty('editorStyle', editorStyle, defaultValue: null))
      ..add(
        FlagProperty(
          'showErrorPopover',
          value: showErrorPopover,
          ifFalse: 'no error popover',
        ),
      )
      ..add(
        FlagProperty(
          'commitOnFocusLoss',
          value: commitOnFocusLoss,
          ifFalse: 'no commit on focus loss',
        ),
      )
      ..add(
        FlagProperty(
          'handleNavigationKeys',
          value: handleNavigationKeys,
          ifFalse: 'no navigation keys',
        ),
      );
  }
}

class _MzCellEditorHostState extends State<MzCellEditorHost>
    with _MzDraftEditorMixin<MzCellEditorHost> {
  late final MzCellEditorController _controller = MzCellEditorController._(
    this,
  );
  TextEditingController? _previewText;
  TextEditingController? _watchedText;
  bool _valueOverridden = false;
  bool _active = true;

  @override
  MzEditDraft _draftOf(MzCellEditorHost w) => w.draft;

  @override
  MzTableVicinity get _cell => widget.cell;

  @override
  MzCellEditorKind get _kind => widget.kind;

  @override
  MzCellEditorStyle? get _editorStyle => widget.editorStyle;

  @override
  String get _focusLabel => 'MzCellEditorHost';

  TextEditingController? get _activeTextController =>
      _ownsDraft ? _draft.text : _previewText;

  Object? get _currentValue => _ownsDraft
      ? _draft.value
      : MzTableEditScope.startOfCell(context, widget.cell)?.$1;

  MzValidation? get _currentValidation {
    if (_ownsDraft && _draft.error != null) {
      return MzValidation.error(_draft.error!);
    }
    final identity = MzTableEditScope.identityOf(
      widget.cell.row,
      widget.cell.rowKey,
    );
    return MzTableEditScope.maybeOf(context)
        ?.editing
        ?.errors[identity]?[widget.cell.column];
  }

  Object? get _draftInput => _valueOverridden || _draft.text == null
      ? _draft.value
      : _draft.text!.text;

  bool get _isPicked => _valueOverridden || _draft.text == null;

  Object? _ask(Intent intent) =>
      mounted && _active ? Actions.maybeInvoke(context, intent) : null;

  void _syncWatchedText() {
    final next = _ownsDraft ? _draft.text : null;
    if (identical(_watchedText, next)) return;
    _watchedText?.removeListener(_onTextControllerChanged);
    _watchedText = next;
    _watchedText?.addListener(_onTextControllerChanged);
  }

  void _onTextControllerChanged() {
    if (!_ownsDraft || !mounted || !_active) return;
    final ctrl = _watchedText;
    if (ctrl == null) return;
    _valueOverridden = false;
    _draft.clearCustomValue();
    _ask(MzEditChangedIntent(widget.cell, ctrl.value));
  }

  void _setText(String text) {
    if (!_ownsDraft) return;
    _valueOverridden = false;
    _draft.clearCustomValue();
    final ctrl = _draft.text;
    if (ctrl != null && ctrl.text != text) {
      ctrl.text = text;
    }
  }

  void _setValue(Object? value) {
    if (!_ownsDraft) return;
    _valueOverridden = true;
    _draft.value = value;
  }

  void _commit([Object? value = _mzUseDraftInput]) {
    if (!_ownsDraft) return;
    final explicit = !identical(value, _mzUseDraftInput);
    final input = explicit ? value : _draftInput;
    final picked = explicit ? value is! String : _isPicked;
    _ask(
      MzCommitEditIntent(
        widget.cell,
        input,
        MzCellEditEndReason.enter,
        picked: picked,
      ),
    );
  }

  void _cancel() {
    if (!_ownsDraft) return;
    _ask(MzCancelEditIntent(widget.cell));
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  @override
  void activate() {
    super.activate();
    _active = true;
  }

  @override
  void deactivate() {
    _active = false;
    super.deactivate();
  }

  @override
  void _follow() {
    _syncWatchedText();
    if (_ownsDraft) {
      if (!_focus.hasFocus) _focus.requestFocus();
    } else {
      _valueOverridden = false;
      final text = MzTableEditScope.startOfCell(context, widget.cell)?.$2;
      if (text != null) {
        final preview = _previewText ??= TextEditingController();
        if (preview.text != text) preview.text = text;
      }
    }
  }

  void _focusChanged() {
    if (!mounted || !_active) return;
    setState(() {});
    if (!widget.commitOnFocusLoss ||
        _focus.hasFocus ||
        !_focusLeftToOther(_focus) ||
        !_ownsDraft) {
      return;
    }
    _ask(
      MzCommitEditIntent(
        widget.cell,
        _draftInput,
        MzCellEditEndReason.focusLeft,
        picked: _isPicked,
      ),
    );
  }

  @override
  void _onOutsideTapUp(Offset position) {
    if (_hitsDataRow(context, position)) return;
    if (_ownsDraft && widget.commitOnFocusLoss) {
      return _commitOutsideTap(position, _draftInput, picked: _isPicked);
    }
    if (!_inTable(context, position)) _unfocusOutside();
  }

  @override
  void dispose() {
    _watchedText?.removeListener(_onTextControllerChanged);
    _previewText?.dispose();
    _focus.removeListener(_focusChanged);
    super.dispose();
  }

  Map<ShortcutActivator, Intent> _shortcuts() {
    if (_ownsDraft && _draft.entering) return _enteringKeys;
    if (widget.kind == MzCellEditorKind.checkbox ||
        widget.kind == MzCellEditorKind.choice) {
      return _sidewaysKeys;
    }
    return _editingKeys;
  }

  @override
  Widget build(BuildContext context) {
    _syncWatchedText();
    final owns = _ownsDraft;
    final look = widget.editorStyle == null ? null : _look();
    var child = widget.builder(context, _controller);
    if (look != null) {
      final text = _activeTextController?.text;
      child = _mzBoxedEditor(
        context,
        kind: widget.kind,
        look: look,
        focused: _hasFocus,
        error: owns && _draft.error != null,
        empty: text != null && text.isEmpty,
        child: child,
      );
    }
    if (widget.handleNavigationKeys) {
      child = Shortcuts(
        includeSemantics: false,
        shortcuts: _shortcuts(),
        child: child,
      );
    }
    if (widget.showErrorPopover) {
      child = _MzErrorFrame(
        draft: _draft,
        cell: widget.cell,
        showBorder: look?.errorBorder == null,
        child: child,
      );
    }
    if (owns) {
      child = TapRegion(onTapOutside: _watchOutsideTap, child: child);
    }
    return child;
  }
}
