/// @docImport 'package:mz_table/src/columns/mz_column_type.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
library;

import 'dart:async' show unawaited;
import 'dart:collection';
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

/// The category of value edited by a column's cell editor.
///
/// Exposed on [MzColumn.editorKind] and used for keyboard gestures that act on
/// a focused cell without opening its editor (such as pressing Space to toggle
/// a [checkbox] cell) as well as resolving per-kind styles in
/// [MzCellEditorThemeData].
enum MzCellEditorKind {
  /// Free-form text input.
  text,

  /// Numeric text input.
  number,

  /// Date input, typed or chosen through a date picker.
  date,

  /// Selection from a fixed list of options.
  choice,

  /// Boolean yes/no toggle.
  checkbox,
}

// Editor keyboard shortcuts handled by the enclosing table: Tab and Shift+Tab
// commit and move between editors, Up and Down commit and move vertically,
// Control+Tab leaves the table, Escape cancels, and F2 toggles Enter mode. In
// Enter mode (or sideways-enabled non-caret editors), Left and Right also
// commit and move, and Shift+Arrow commits and extends the selection range.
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

// Shortcuts for editors without a text caret (such as checkboxes): Left and
// Right move to adjacent cells just like Enter mode.
final _sidewaysKeys = _editorShortcuts(entering: false, sideways: true);

/// Inline text editor widget for an active cell in an [MzTable].
///
/// Wraps an [EditableText] bound directly to [MzEditDraft.text] while [draft]
/// holds [cell], keeping a single source of truth for the edited text. When
/// mounted as an inactive sibling in [MzRowEditors.all], displays a read-only
/// preview of the cell's starting or pending text.
///
/// Requests focus automatically when [draft] holds [cell], commits on Enter
/// ([MzCellEditEndReason.enter]) or when focus moves to another widget
/// ([MzCellEditEndReason.focusLeft], preserving the edit across window
/// switches), and displays a floating validation error popover when a value is
/// rejected. Binds table navigation shortcuts (Tab, arrow keys, Escape, F2,
/// and Control+Tab).
///
/// ```dart
/// MzColumn(
///   id: 'name',
///   text: (row) => people[row].name,
///   editor: (context, cell, draft) =>
///       MzCellTextEditor(cell: cell, draft: draft),
/// )
/// ```
///
/// See also:
///
///  * [MzCellEditorHost], which adapts custom input widgets into table cell
///    editors.
///  * [MzCellEditorStyle], which customizes the editor box and typography.
class MzCellTextEditor extends StatefulWidget {
  /// Creates an [MzCellTextEditor] for [cell] backed by [draft].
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

  /// The vicinity of the cell being edited.
  final MzTableVicinity cell;

  /// The table's shared edit draft provided by [MzCellEditorBuilder].
  ///
  /// While [draft] holds [cell], the editor modifies [MzEditDraft.text].
  final MzEditDraft draft;

  /// The kind of value edited by this field.
  ///
  /// Defaults to [MzCellEditorKind.text] and determines which per-kind entry in
  /// [MzCellEditorThemeData] is resolved.
  final MzCellEditorKind kind;

  /// The keyboard layout requested from the platform input method.
  ///
  /// Forwarded to [EditableText.keyboardType].
  final TextInputType? keyboardType;

  /// Input formatters applied to typed text.
  ///
  /// Forwarded to [EditableText.inputFormatters].
  final List<TextInputFormatter>? inputFormatters;

  /// The base text style for the editable text.
  ///
  /// Defaults to the ambient [DefaultTextStyle] when `null`, then merges any
  /// resolved [MzCellEditorStyle.textStyle] on top.
  final TextStyle? style;

  /// The visual style override for this editor, merged over the theme style for
  /// [kind] in [MzTableThemeData.editorTheme].
  ///
  /// When both this property and the theme entry are `null`, the editor renders
  /// densely without a border.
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

  // Preview text controller for an inactive sibling editor in MzRowEditors.all.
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

  // Keeps focus synced with the active draft and updates inactive sibling text.
  @override
  void _follow() {
    if (_needsInitialFocus()) {
      if (!_focus.hasFocus) _focus.requestFocus();
    } else if (!_ownsDraft) {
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

  // The active TextEditingController: draft.text when active, else _shown.
  TextEditingController? get _field => _ownsDraft ? _draft.text : _shown;

  // Overrides EditableText's vertical caret movement actions on single-line
  // fields to avoid a debug assertion on right-aligned/centered text.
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

  // Dispatches an intent to enclosing table Actions while mounted and active.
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

  // Commits on outside pointer-up so external buttons (e.g. Cancel/Discard)
  // process their tap handlers before a commit runs.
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
      plain: (c) => MzEditorContentPadding(
        padding:
            column?.cellStyle?.padding ??
            scope.theme.cellStyle?.padding ??
            const EdgeInsets.symmetric(horizontal: 8),
        expand: true,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          heightFactor: 1,
          child: c,
        ),
      ),
      wrap: (c) => Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: c,
      ),
      child: field,
    );
    if (owns) {
      boxed = Listener(
        onPointerDown: (_) {
          if (draft.entering) draft.entering = false;
        },
        child: TextSelectionGestureDetectorBuilder(delegate: this)
            .buildGestureDetector(
              behavior: HitTestBehavior.translucent,
              child: boxed,
            ),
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

// Single-line Up/Down/PageUp/PageDown caret action for MzCellTextEditor.
// Replaces EditableText's default action, which asserts in debug mode on
// right-aligned or centered text because computeLineMetrics returns a fresh
// list for nonzero paint offsets.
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

// Positions a validation error popover below (or above when constrained) its
// anchor cell, clamped to the overlay and optional viewport bounds.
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

/// Inline boolean checkbox editor for an active cell in an [MzTable].
///
/// Treats [MzEditDraft.value] equal to `true` or `1` as checked, and commits
/// the inverted boolean when tapped or activated with Space (or Enter in
/// [MzEditMode.cell] and [MzEditMode.batch]; in [MzEditMode.row], Enter commits
/// the row edit). Pressing Space on a focused checkbox column cell toggles it
/// directly without mounting the editor.
///
/// Renders via [MzTableSlots.checkboxBuilder] when provided in scope, falling
/// back to the table's painted checkbox otherwise.
///
/// ```dart
/// MzColumn(
///   id: 'active',
///   value: (row) => people[row].active,
///   editor: (context, cell, draft) =>
///       MzCellCheckboxEditor(cell: cell, draft: draft),
/// )
/// ```
///
/// See also:
///
///  * [MzCellEditorThemeData.checkbox], which styles checkbox editors.
///  * [MzColumnType.boolean], which configures a checkbox column and editor.
class MzCellCheckboxEditor extends StatefulWidget {
  /// Creates an [MzCellCheckboxEditor] for [cell] backed by [draft].
  const MzCellCheckboxEditor({
    required this.cell,
    required this.draft,
    super.key,
    this.editorStyle,
  });

  /// The vicinity of the cell being edited.
  final MzTableVicinity cell;

  /// The table's shared edit draft provided by [MzCellEditorBuilder].
  ///
  /// While [draft] holds [cell], toggling commits the negated boolean of
  /// [MzEditDraft.value].
  final MzEditDraft draft;

  /// The visual style override for this checkbox editor, merged over
  /// [MzCellEditorThemeData.checkbox].
  ///
  /// [MzCellEditorThemeData.all] does not apply to checkbox editors. When both
  /// this property and the theme entry are `null`, the checkbox fills the cell.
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

  // Wraps the checkbox in the resolved editor style (centered by default, and
  // boxed only when a border or fillColor is configured).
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

  // Builds the checkbox visual from MzTableSlots.checkboxBuilder or the default
  // MzCheckboxPainter.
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

/// Inline single-choice picker editor for an active cell in an [MzTable].
///
/// Displays the current option label and opens a [RawMenuAnchor] overlay
/// listing [options] when focused directly (rendering through
/// [MzTableSlots.choicePickerBuilder] if provided in scope, or a built-in
/// scrollable option list otherwise). When opened by typing a character on the
/// cell, filters [options] case-insensitively by prefix match against
/// [labelOf], falling back to all [options] when none match.
///
/// When editing arrived via Tab or arrow navigation ([MzEditDraft.moved] is
/// `true`), the menu stays closed until activated by tap, Enter, Space, F4, or
/// Alt+ArrowDown. Selecting an option commits it; closing the menu without a
/// selection cancels the cell edit (or returns focus to the cell in
/// [MzEditMode.row]). Scrolling the table dismisses an open menu.
///
/// ```dart
/// MzColumn(
///   id: 'status',
///   value: (row) => orders[row].status,
///   editor: (context, cell, draft) => MzCellChoiceEditor<String>(
///     cell: cell,
///     draft: draft,
///     options: const ['Open', 'Closed'],
///     labelOf: (value) => value?.toString() ?? '',
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzTableSlots.choicePickerBuilder], which customizes the popup option
///    list.
///  * [MzCellEditorThemeData.choice], which styles choice editors.
class MzCellChoiceEditor<V> extends StatefulWidget {
  /// Creates an [MzCellChoiceEditor] for [cell] selecting among [options].
  const MzCellChoiceEditor({
    required this.cell,
    required this.draft,
    required this.options,
    required this.labelOf,
    super.key,
    this.editorStyle,
  });

  /// The vicinity of the cell being edited.
  final MzTableVicinity cell;

  /// The table's shared edit draft provided by [MzCellEditorBuilder].
  ///
  /// While [draft] holds [cell], [MzEditDraft.value] represents the currently
  /// selected option.
  final MzEditDraft draft;

  /// The selectable options displayed in order.
  final List<V> options;

  /// Function returning the display label for an option (or for `null`).
  final String Function(Object? value) labelOf;

  /// The visual style override for this editor, merged over the theme style for
  /// [MzCellEditorKind.choice] in [MzTableThemeData.editorTheme].
  ///
  /// When both this property and the theme entry are `null`, the editor renders
  /// a plain text label.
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
                              labels: _MzChoiceLabels<V>(
                                options,
                                widget.labelOf,
                              ),
                              current: current < 0 ? null : current,
                              onPicked: (i) => _pick(options[i]),
                            ),
                          )
                        : _MzPlainChoiceList<V>(
                            options: options,
                            labelOf: widget.labelOf,
                            current: current,
                            selectedValue: draft.value,
                            anchorWidth: anchor.width,
                            surface: colors.surface,
                            outline: colors.outline,
                            onPick: _pick,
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

// Commits an open row edit on Enter from a non-text editor in MzEditMode.row.
class _MzSubmitRowIntent extends Intent {
  const _MzSubmitRowIntent();
}

// Keyboard shortcuts for a checkbox editor in MzEditMode.row: Enter commits the
// row edit while Space toggles the checkbox.
final Map<ShortcutActivator, Intent> _rowCheckboxKeys = {
  ..._sidewaysKeys,
  const SingleActivator(.enter): const _MzSubmitRowIntent(),
  const SingleActivator(.numpadEnter): const _MzSubmitRowIntent(),
  const SingleActivator(.space): const ActivateIntent(),
};

/// Keyboard shortcuts for picker-backed cell editor fields (such as
/// [MzCellChoiceEditor] and [MzCellDateEditor]).
///
/// Binds sideways navigation keys alongside Enter, Space, F4, and Alt+ArrowDown
/// to [ActivateIntent] to open the picker.
@internal
final Map<ShortcutActivator, Intent> mzPickerFieldKeys = {
  ..._sidewaysKeys,
  const SingleActivator(.enter): const ActivateIntent(),
  const SingleActivator(.numpadEnter): const ActivateIntent(),
  const SingleActivator(.space): const ActivateIntent(),
  const SingleActivator(.f4): const ActivateIntent(),
  const SingleActivator(.arrowDown, alt: true): const ActivateIntent(),
};

// Keyboard shortcuts for a picker editor field in MzEditMode.row when closed:
// Enter commits the row edit while Space, F4, and Alt+ArrowDown open the
// picker.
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

class _MzChoiceLabels<V> extends ListBase<String> {
  _MzChoiceLabels(this._options, this._labelOf);

  final List<V> _options;
  final String Function(V value) _labelOf;

  @override
  int get length => _options.length;

  @override
  set length(int newLength) => throw UnsupportedError('read-only');

  @override
  String operator [](int index) => _labelOf(_options[index]);

  @override
  void operator []=(int index, String value) =>
      throw UnsupportedError('read-only');
}

class _MzPlainChoiceList<V> extends StatefulWidget {
  const _MzPlainChoiceList({
    required this.options,
    required this.labelOf,
    required this.current,
    required this.selectedValue,
    required this.anchorWidth,
    required this.surface,
    required this.outline,
    required this.onPick,
  });

  final List<V> options;
  final String Function(V value) labelOf;
  final int current;
  final Object? selectedValue;
  final double anchorWidth;
  final Color surface;
  final Color outline;
  final ValueChanged<V> onPick;

  @override
  State<_MzPlainChoiceList<V>> createState() => _MzPlainChoiceListState<V>();
}

class _MzPlainChoiceListState<V> extends State<_MzPlainChoiceList<V>> {
  static const double _itemExtent = 36;
  static const double _maxHeight = 320;
  static const int _virtualizeThreshold = 24;

  ScrollController? _scroll;

  @override
  void initState() {
    super.initState();
    if (widget.options.length > _virtualizeThreshold) {
      final focusIndex = widget.current < 0 ? 0 : widget.current;
      _scroll = ScrollController(
        initialScrollOffset: math.max(
          0,
          focusIndex * _itemExtent - _itemExtent,
        ),
      );
    }
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.options;
    final focusIndex = widget.current < 0 ? 0 : widget.current;
    final Widget body;
    if (options.length <= _virtualizeThreshold) {
      body = SingleChildScrollView(
        primary: false,
        child: IntrinsicWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, option) in options.indexed)
                _MzChoiceOption(
                  label: widget.labelOf(option),
                  selected: option == widget.selectedValue,
                  focused: i == focusIndex,
                  onPick: () => widget.onPick(option),
                ),
            ],
          ),
        ),
      );
    } else {
      final width = math.min<double>(
        280,
        math.max<double>(160, widget.anchorWidth),
      );
      final height = math.min<double>(
        _maxHeight,
        options.length * _itemExtent,
      );
      body = SizedBox(
        width: width,
        height: height,
        child: ListView.builder(
          primary: false,
          controller: _scroll,
          itemCount: options.length,
          itemExtent: _itemExtent,
          itemBuilder: (_, i) {
            final option = options[i];
            return _MzChoiceOption(
              label: widget.labelOf(option),
              selected: option == widget.selectedValue,
              focused: i == focusIndex,
              onPick: () => widget.onPick(option),
            );
          },
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: widget.surface,
        border: Border.all(color: widget.outline),
      ),
      child: body,
    );
  }
}

class _MzChoiceOption extends StatelessWidget {
  const _MzChoiceOption({
    required this.label,
    required this.selected,
    required this.focused,
    required this.onPick,
  });

  final String label;
  final bool selected;

  // Whether this option takes autofocus when the choice menu opens.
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

// Accessible label for a cell editor: the column label or its id.
String _editorName(BuildContext context, MzColumn? column, Object id) =>
    column?.labelOr(MzTableLocalizations.of(context).untitledColumn) ?? '$id';

// Shared box-decoration chrome for built-in and hosted cell editors.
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

/// Inline date editor for an active cell in an [MzTable].
///
/// When [MzTableSlots.showDatePicker] is available in scope and the edit did
/// not start by typing ([MzEditDraft.entering] is `false`), displays the cell's
/// formatted date and opens the date picker automatically upon direct
/// activation (tap, Enter, F2, or programmatic activation) as well as on tap,
/// Enter, Space, F4, or Alt+ArrowDown. When editing arrived via Tab or arrow
/// navigation ([MzEditDraft.moved] is `true`), the picker stays closed until
/// activated. Picking a date commits it; dismissing the picker without a
/// selection cancels the cell edit.
///
/// When no [MzTableSlots.showDatePicker] is in scope or when the edit began by
/// typing ([MzEditDraft.entering] is `true`), delegates to [MzCellTextEditor]
/// with [TextInputType.datetime].
///
/// ```dart
/// MzColumn(
///   id: 'dueDate',
///   text: (row) => orders[row].dueDate.toIso8601String().substring(0, 10),
///   editor: (context, cell, draft) => MzCellDateEditor(
///     cell: cell,
///     draft: draft,
///     firstDate: DateTime(2020),
///     lastDate: DateTime(2035),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzColumnType.date], which builds a date column using this editor.
///  * [MzTableSlots.showDatePicker], which supplies the modal date picker.
class MzCellDateEditor extends StatefulWidget {
  /// Creates an [MzCellDateEditor] for [cell] backed by [draft].
  const MzCellDateEditor({
    required this.cell,
    required this.draft,
    super.key,
    this.firstDate,
    this.lastDate,
    this.editorStyle,
  });

  /// The vicinity of the cell being edited.
  final MzTableVicinity cell;

  /// The table's shared edit draft provided by [MzCellEditorBuilder].
  ///
  /// While [draft] holds [cell], [MzEditDraft.text] supplies the displayed date
  /// string and initial picker value.
  final MzEditDraft draft;

  /// The earliest selectable date offered by the date picker.
  ///
  /// Defaults to 100 years before the current year when `null`. If later than
  /// [lastDate], bounds are clamped so the picker receives a valid range.
  final DateTime? firstDate;

  /// The latest selectable date offered by the date picker.
  ///
  /// Defaults to 100 years after the current year when `null`.
  final DateTime? lastDate;

  /// The visual style override for this editor, merged over the theme style for
  /// [MzCellEditorKind.date] in [MzTableThemeData.editorTheme].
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
  bool _typedSession = false;
  int _sessionOpen = -1;

  void _syncSession() {
    if (_draft.holds(widget.cell)) {
      final open = _draft.openCount;
      if (_sessionOpen != open) {
        _sessionOpen = open;
        _typedSession = _draft.entering;
        _autoOpened = false;
      } else if (_draft.entering) {
        _typedSession = true;
      }
    } else {
      _sessionOpen = -1;
      _typedSession = false;
      _autoOpened = false;
    }
  }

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

  bool get _textMode {
    _syncSession();
    return context
                .getInheritedWidgetOfExactType<MzTableSlots>()
                ?.showDatePicker ==
            null ||
        (_typedSession && _draft.holds(widget.cell));
  }

  @override
  void _follow() {
    if (!_textMode) super._follow();
  }

  @override
  void didUpdateWidget(MzCellDateEditor oldWidget) {
    if (widget.cell != oldWidget.cell || !widget.draft.holds(widget.cell)) {
      _autoOpened = false;
      _typedSession = false;
      _sessionOpen = -1;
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
    _syncSession();
    final show = MzTableSlots.maybeOf(context)?.showDatePicker;
    if (show == null || (_typedSession && _draft.holds(widget.cell))) {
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
  void deactivate() {
    _stopOutsideTap();
    super.deactivate();
  }

  @override
  void dispose() {
    _stopOutsideTap();
    _draft.removeListener(_draftChanged);
    _focusNode?.dispose();
    super.dispose();
  }

  int _focusedOpen = -1;

  bool _needsInitialFocus() {
    if (!_ownsDraft) {
      _focusedOpen = -1;
      return false;
    }
    final open = _draft.openCount;
    if (_focusedOpen == open) return false;
    _focusedOpen = open;
    return true;
  }

  void _follow() {
    if (_needsInitialFocus() && !_hasFocus) _focus.requestFocus();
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

// Displays a validation error border and overlay popover whenever draft holds
// cell with a non-null error.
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

/// Signature for builders passed to [MzCellEditorHost.builder].
///
/// Receives the host-managed [MzCellEditorController] so custom input widgets
/// integrate with the table's editing lifecycle without re-implementing focus,
/// shortcuts, outside-tap commits, or validation error popovers.
typedef MzCellEditorHostBuilder = Widget Function(
  BuildContext context,
  MzCellEditorController editor,
);

/// Controller supplied by [MzCellEditorHost] to connect a custom input widget
/// to the table's editing lifecycle.
///
/// Created and owned by [MzCellEditorHost]; callers do not construct or dispose
/// this controller directly. Both [textController] and [focusNode] are managed
/// by the host and disposed automatically when the host unmounts.
///
/// ```dart
/// MzCellEditorHost(
///   cell: cell,
///   draft: draft,
///   builder: (context, editor) => EditableText(
///     controller: editor.textController!,
///     focusNode: editor.focusNode,
///     style: DefaultTextStyle.of(context).style,
///     cursorColor: const Color(0xFF000000),
///     backgroundCursorColor: const Color(0xFFFFFFFF),
///     onSubmitted: (_) => editor.commit(),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzCellEditorHost], the widget that creates and manages this controller.
///  * [MzEditDraft], the underlying table draft state.
class MzCellEditorController {
  MzCellEditorController._(this._state);

  final _MzCellEditorHostState _state;

  /// The vicinity of the cell being edited.
  MzTableVicinity get cell => _state.widget.cell;

  /// The table's shared edit draft.
  MzEditDraft get draft => _state.widget.draft;

  /// The [TextEditingController] for text-based columns.
  ///
  /// Returns [MzEditDraft.text] while [ownsDraft] is `true`, or a host-managed
  /// preview controller initialized to the cell's starting text when mounted as
  /// an inactive sibling in [MzRowEditors.all]. Returns `null` for non-text
  /// columns without text drafts.
  TextEditingController? get textController => _state._activeTextController;

  /// The [FocusNode] owned by [MzCellEditorHost] and focused automatically when
  /// [ownsDraft] becomes `true`.
  FocusNode get focusNode => _state._focus;

  /// The current candidate value while [ownsDraft] is `true`, otherwise the
  /// cell's starting or pending value.
  Object? get value => _state._currentValue;

  /// Whether this host's [cell] currently owns [draft].
  bool get ownsDraft => _state._ownsDraft;

  /// Whether this edit began by typing directly onto the focused cell (Enter
  /// mode).
  ///
  /// Returns `false` when [ownsDraft] is `false`.
  bool get entering => ownsDraft && draft.entering;

  /// The active blocking validation error message for [cell], or `null` when
  /// none is active or [ownsDraft] is `false`.
  String? get errorText => ownsDraft ? draft.error : null;

  /// The active [MzValidation] for [cell], or `null` when valid.
  ///
  /// Returns an [MzValidation.error] constructed from [errorText] if a blocking
  /// draft error is active; otherwise reads [MzTableEditing.errors] for [cell].
  MzValidation? get validation => _state._currentValidation;

  /// Updates [MzEditDraft.text] to [text] and clears any custom value override.
  ///
  /// Does nothing when [ownsDraft] is `false` or the draft has no text
  /// controller. Listeners on [textController] notify the table with
  /// [MzEditChangedIntent].
  void setText(String text) => _state._setText(text);

  /// Updates [MzEditDraft.value] directly to [value] and marks it as taking
  /// precedence over [textController] on commit.
  ///
  /// Does nothing when [ownsDraft] is `false`.
  void setValue(Object? value) => _state._setValue(value);

  /// Commits [value] through the table's parse, validate, and
  /// [MzTableEditing.onEdit] pipeline using [MzCellEditEndReason.enter].
  ///
  /// When [value] is omitted, commits the current draft text or custom value.
  /// Does nothing when [ownsDraft] is `false`.
  void commit([Object? value = _mzUseDraftInput]) => _state._commit(value);

  /// Cancels the active edit, matching Escape ([MzCancelEditIntent]).
  ///
  /// Does nothing when [ownsDraft] is `false`.
  void cancel() => _state._cancel();
}

/// Headless host widget that adapts any custom input widget into a first-class
/// [MzTable] cell editor.
///
/// Manages automatic focus on mount, table navigation shortcuts (Tab,
/// Shift+Tab, Up/Down arrows, Enter-mode or non-caret Left/Right arrows,
/// Escape, F2, and Control+Tab), window-switch-safe focus-loss commits,
/// outside-tap pointer routing, optional [MzCellEditorStyle] boxing, and
/// validation error popovers.
///
/// ```dart
/// MzColumn(
///   id: 'rating',
///   value: (row) => items[row].rating,
///   editor: (context, cell, draft) => MzCellEditorHost(
///     cell: cell,
///     draft: draft,
///     kind: MzCellEditorKind.number,
///     builder: (context, editor) => EditableText(
///       controller: editor.textController!,
///       focusNode: editor.focusNode,
///       style: DefaultTextStyle.of(context).style,
///       cursorColor: const Color(0xFF000000),
///       backgroundCursorColor: const Color(0xFFFFFFFF),
///       onSubmitted: (_) => editor.commit(),
///     ),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzCellEditorController], the controller passed to [builder].
///  * [MzCellTextEditor], the built-in text cell editor.
class MzCellEditorHost extends StatefulWidget {
  /// Creates an [MzCellEditorHost] for [cell] on [draft].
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

  /// The vicinity of the cell being edited.
  final MzTableVicinity cell;

  /// The table's shared edit draft provided by [MzCellEditorBuilder].
  final MzEditDraft draft;

  /// Builder for the custom input widget using the host-managed
  /// [MzCellEditorController].
  final MzCellEditorHostBuilder builder;

  /// The category of value edited by this host.
  ///
  /// Defaults to [MzCellEditorKind.text]. Affects sideways arrow shortcut
  /// handling ([MzCellEditorKind.checkbox] and [MzCellEditorKind.choice] bind
  /// Left and Right arrows to cell movement) and theme style lookup when
  /// [editorStyle] is non-null.
  final MzCellEditorKind kind;

  /// Optional editor box style for the hosted child.
  ///
  /// When non-null, merges over the theme style for [kind] in
  /// [MzTableThemeData.editorTheme] and wraps the built child in its decorated
  /// box and padding. When `null`, no box wrapper is added.
  final MzCellEditorStyle? editorStyle;

  /// Whether to paint the table's error border and floating validation error
  /// popover when validation fails.
  ///
  /// Defaults to `true`. Setting this to `false` allows the hosted input widget
  /// to render its own inline error presentation.
  final bool showErrorPopover;

  /// Whether moving focus to another widget or tapping outside the table
  /// commits the current draft value automatically.
  ///
  /// Defaults to `true`.
  final bool commitOnFocusLoss;

  /// Whether to bind the table's editor navigation shortcuts (Tab, Shift+Tab,
  /// Up and Down arrows, Escape, F2, Control+Tab, plus Left and Right arrows in
  /// Enter mode or for checkbox and choice kinds).
  ///
  /// Defaults to `true`.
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
  TextEditingValue? _lastValue;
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

  Object? get _draftInput => _draft.hasCustomValue || _draft.text == null
      ? _draft.value
      : _draft.text!.text;

  bool get _isPicked => _draft.hasCustomValue || _draft.text == null;

  Object? _ask(Intent intent) =>
      mounted && _active ? Actions.maybeInvoke(context, intent) : null;

  void _syncWatchedText() {
    final next = _ownsDraft ? _draft.text : null;
    if (identical(_watchedText, next)) {
      _lastValue = next?.value;
      return;
    }
    _watchedText?.removeListener(_onTextControllerChanged);
    _watchedText = next;
    _lastValue = next?.value;
    _watchedText?.addListener(_onTextControllerChanged);
  }

  void _onTextControllerChanged() {
    if (!_ownsDraft || !mounted || !_active) return;
    final ctrl = _watchedText;
    if (ctrl == null || ctrl.text == _lastValue?.text) return;
    _lastValue = ctrl.value;
    _draft.clearCustomValue();
    _ask(MzEditChangedIntent(widget.cell, ctrl.value));
  }

  void _setText(String text) {
    if (!_ownsDraft) return;
    _draft.clearCustomValue();
    final ctrl = _draft.text;
    if (ctrl != null && ctrl.text != text) {
      ctrl.text = text;
    }
  }

  void _setValue(Object? value) {
    if (!_ownsDraft) return;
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
    if (_needsInitialFocus()) {
      if (!_focus.hasFocus) _focus.requestFocus();
    } else if (!_ownsDraft) {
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
