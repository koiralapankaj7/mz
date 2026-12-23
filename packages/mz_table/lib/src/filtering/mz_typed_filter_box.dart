import 'dart:async' show Timer;

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart' show SemanticsValidationResult;
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSemanticsAnnotation;
import 'package:mz_table/src/columns/mz_column_type.dart' show MzColumnType;
import 'package:mz_table/src/filtering/mz_plain_filter_inputs.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

// ============================================================================
// The filter boxes of the table without Material
// ============================================================================
//
// A typed box (text, number, date) that reports its text after a pause,
// plus pure-widgets set and boolean filter boxes; the Material looks
// (stage 7) wrap the typed box and can replace the set and boolean boxes.

/// How long a typed box waits after the last key before it reports.
const Duration kMzFilterTypingDelay = Duration(milliseconds: 250);

/// The text typed in one column's filter box: the box's
/// [TextEditingController], held by the table's controller
/// ([MzTableController.filterDraft]) so it outlives the box, as an app's
/// controller outlives the `TextField` given it.
///
/// The app's filter values stay the app's (`MzTableFiltering.inputs`): the
/// draft keeps which of them it last showed, and whether the user [typed] keys
/// no box has reported yet.
@internal
class MzFilterDraft extends TextEditingController {
  /// Creates an [MzFilterDraft]: an empty draft.
  MzFilterDraft();

  /// Whether the user typed keys a box has not reported yet: set by a box's
  /// input (`EditableText.onChanged`, which text set from code does not call),
  /// cleared as a box reports them.
  ///
  /// Screen state, as the text typed in an editor is.
  bool typed = false;

  // The wait after the last key, as `Tooltip` waits on its timer: the
  // typing's, so a box built again while it runs (a new table over the
  // controller) reports the keys as it ends.
  Timer? _wait;

  /// Reports the typed keys: the box that shows the draft now, null while
  /// none does.
  VoidCallback? report;

  void wait(Duration delay) {
    _wait?.cancel();
    _wait = Timer(delay, () {
      _wait = null;
      report?.call();
    });
  }

  /// Whether a debounced filter update is currently pending.
  bool get waiting => _wait != null;

  void stopWaiting() {
    _wait?.cancel();
    _wait = null;
  }

  /// Drops an unreported debounced draft so reopening the filter box reflects
  /// the filter currently in force rather than stale unapplied text.
  void dropUnreported() {
    typed = false;
    _seen = null;
  }

  bool _silent = false;

  @override
  void notifyListeners() {
    if (!_silent) super.notifyListeners();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  String? _seen;
  String? reported;

  bool follow(String input, {bool silent = false}) {
    if (input == _seen) return false;
    _seen = input;
    if (typed && input == (reported ?? '')) return false;
    typed = false;
    if (text == input) return false;
    final prev = _silent;
    _silent = silent;
    value = TextEditingValue(
      text: input,
      selection: TextSelection.collapsed(offset: input.length),
    );
    _silent = prev;
    return true;
  }
}

/// The box of [field] without Material: a typed box for text, number and
/// date columns over [c]'s draft, and pure-widgets token-styled boxes for
/// set and boolean columns.
@internal
Widget? mzPlainFilterField(
  MzColumnFilterField field,
  MzTableController c, {
  bool applySemantics = true,
}) => switch (field.kind) {
  .text || .number || .date => MzTypedFilterBox(
    field: field,
    controller: c,
    applySemantics: applySemantics,
  ),
  .set => MzPlainSetFilterBox(field: field),
  .boolean => MzPlainBooleanFilterBox(field: field),
  .none => null,
};

/// A typed filter box: reports its text [kMzFilterTypingDelay] after the
/// last key (at once on Enter).
///
/// Its text is [controller]'s draft for the column
/// ([MzTableController.filterDraft]), as `TextField(controller:)` shows
/// the app's text: the app's new input shows ([MzFilterDraft.follow]).
/// Only the user's keys are reported, as `TextField.onChanged` reports
/// them; keys a box that went left unreported are reported by the next
/// key or Enter, or as the wait ends. Its focus node is its own; a box
/// that mounts while the box it replaces (the same draft) has the focus
/// takes it, as `autofocus` does. Without a controller the box keeps a
/// draft of its own (the "Filter…" dialog's box).
@internal
class MzTypedFilterBox extends StatefulWidget {
  /// Creates an [MzTypedFilterBox] representing the box of [field] over
  /// [controller]'s draft.
  const MzTypedFilterBox({
    required this.field,
    super.key,
    this.controller,
    this.delay = kMzFilterTypingDelay,
    this.autofocus = false,
    this.onSubmitted,
    this.applySemantics = true,
  });

  /// The column's box.
  final MzColumnFilterField field;

  /// The table's controller, which holds the column's draft; the box's
  /// own draft when null.
  final MzTableController? controller;

  /// How long the box waits after the last key before it reports; zero
  /// reports every key.
  final Duration delay;

  /// Whether the box takes the focus as it mounts.
  final bool autofocus;

  /// Callback called on Enter, after the box reported its text.
  final VoidCallback? onSubmitted;

  /// Whether this box overlays [MzTableFilterFieldTarget] semantics itself
  /// (`false` when already wrapped by `MzFilterRow`).
  final bool applySemantics;

  @override
  State<MzTypedFilterBox> createState() => _MzTypedFilterBoxState();
}

class _MzTypedFilterBoxState extends State<MzTypedFilterBox> {
  // The box's text field's focus node, as `TextField` makes its own.
  late _MzFilterBoxNode _node;
  final _editableKey = GlobalKey<EditableTextState>();

  MzFilterDraft get _draft => _node.draft;
  MzFilterDraft? _own;
  late Widget _editable;
  Object? _kept;

  late final Map<Type, Action<Intent>> _lineEnds = {
    DirectionalCaretMovementIntent:
        _MzFilterLineEndAction<DirectionalCaretMovementIntent>(() => _draft),
    ExtendSelectionVerticallyToAdjacentLineIntent:
        _MzFilterLineEndAction<ExtendSelectionVerticallyToAdjacentLineIntent>(
          () => _draft,
        ),
    ExtendSelectionVerticallyToAdjacentPageIntent:
        _MzFilterLineEndAction<ExtendSelectionVerticallyToAdjacentPageIntent>(
          () => _draft,
        ),
  };

  String get _input {
    final input = widget.field.input;
    if (input == null) return '';
    if (input.text case final text?) return text;
    if (input.min is DateTime || input.max is DateTime) {
      final lo = input.min is DateTime
          ? MzColumnType.isoDate(input.min! as DateTime)
          : '';
      final hi = input.max is DateTime
          ? MzColumnType.isoDate(input.max! as DateTime)
          : '';
      if (lo.isNotEmpty && hi.isNotEmpty) return '$lo..$hi';
      if (lo.isNotEmpty) return '>=$lo';
      if (hi.isNotEmpty) return '<=$hi';
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    _open();
  }

  void _open() {
    final draft =
        (widget.controller?.filterDraftOf(widget.field.column.id) ??
              (_own = MzFilterDraft()))
          ..follow(_input, silent: true)
          ..report = _report;
    _node = _MzFilterBoxNode(draft);
    if (FocusManager.instance.primaryFocus case final _MzFilterBoxNode old
        when identical(old.draft, draft)) {
      _node.requestFocus();
    }
  }

  @override
  void didUpdateWidget(MzTypedFilterBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.controller, oldWidget.controller) ||
        widget.field.column.id != oldWidget.field.column.id) {
      final (old, own) = (_node, _own);
      _own = null;
      _leave(old.draft);
      _open();
      if (old.hasFocus) _node.requestFocus();
      own?.dispose();
      old.dispose();
    } else if (_draft.follow(_input, silent: true)) {
      _kept = null;
      _editableKey.currentState
        ?..beginBatchEdit()
        ..endBatchEdit();
    }
  }

  void _leave(MzFilterDraft draft) {
    if (draft.report != _report) return;
    draft
      ..report = null
      ..stopWaiting();
  }

  @override
  void dispose() {
    _leave(_draft);
    _node.dispose();
    _own?.dispose();
    super.dispose();
  }

  void _requestKeyboard() {
    _node.requestFocus();
    _editableKey.currentState?.requestKeyboard();
  }

  void _changed(String _) {
    _draft.typed = true;
    widget.delay <= Duration.zero ? _report() : _draft.wait(widget.delay);
  }

  void _report() {
    _draft.stopWaiting();
    if (!mounted || !_draft.typed) return;
    final text = (_draft..typed = false).reported = _draft.text;
    widget.field.onChanged(
      MzColumnFilterInput(
        columnId: widget.field.column.id,
        text: text.isEmpty ? null : text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final field = widget.field;
    final strings = MzTableLocalizations.of(context);
    final colors = MzTableTokens.of(context).colors;
    final style =
        (MzTableTokens.of(context).typography.body ?? const TextStyle())
            .copyWith(color: field.invalid ? colors.error : colors.onSurface);
    final slot = MzTableSlots.maybeOf(context)?.filterBoxBuilder;
    final hint = switch (field.kind) {
      .number => strings.numberFilterHint,
      .date => strings.dateFilterHint,
      _ => strings.containsHint,
    };
    final scaler = mzFieldTextScalerOf(context);
    final kept = (_node, style, scaler, colors, field.kind, widget.autofocus);
    if (kept != _kept) {
      _kept = kept;
      _editable = Actions(
        actions: _lineEnds,
        child: Semantics(
          enabled: true,
          onTap: _requestKeyboard,
          onFocus: _requestKeyboard,
          child: EditableText(
            key: _editableKey,
            controller: _draft,
            focusNode: _node,
            autofillHints: null,
            style: style,
            textScaler: scaler,
            cursorColor: colors.onSurface,
            backgroundCursorColor: colors.outline,
            keyboardType: field.kind == .number
                ? const .numberWithOptions(decimal: true, signed: true)
                : .text,
            autofocus: widget.autofocus,
            onChanged: _changed,
            onEditingComplete: () {
              _report();
              if (mounted) widget.onSubmitted?.call();
            },
          ),
        ),
      );
    }
    final dir = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final invalidHint = field.invalid ? strings.invalidFilter : null;
    final validation = field.invalid
        ? SemanticsValidationResult.invalid
        : SemanticsValidationResult.none;
    final resolver = widget.applySemantics
        ? MzTableSemantics.maybeOf(context)
        : null;
    final scopeId = widget.applySemantics
        ? MzTableSemantics.scopeIdOf(context)
        : null;
    return MzSemanticsAnnotation<MzTableSemanticTarget>(
      resolver: resolver,
      target: MzTableFilterFieldTarget(
        scopeId: scopeId,
        columnId: field.column.id,
      ),
      baseSignature: (field.label, invalidHint, validation, dir),
      textDirection: dir,
      describeBase: (config) {
        config
          ..label = field.label
          ..textDirection = dir
          ..validationResult = validation;
        if (invalidHint != null) config.hint = invalidHint;
      },
      child: Container(
        alignment: .center,
        padding: .symmetric(horizontal: 8, vertical: slot == null ? 8 : 0),
        child: ListenableBuilder(
          listenable: _draft,
          builder: (context, child) => slot != null
              ? slot(
                  context,
                  MzFilterBoxDetails(
                    field: field,
                    hint: hint,
                    empty: _draft.text.isEmpty,
                    child: child!,
                  ),
                )
              : Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [
                    if (_draft.text.isEmpty)
                      IgnorePointer(
                        child: ExcludeSemantics(
                          child: Text(
                            hint,
                            maxLines: 1,
                            overflow: .ellipsis,
                            textDirection: mzTextDirectionOf(hint),
                            style: style.copyWith(
                              color: colors.onSurface.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                    child!,
                  ],
                ),
          child: _editable,
        ),
      ),
    );
  }
}

// A filter box's focus node, which knows the draft its box edits: a box
// that mounts over the same draft takes the focus from it.
class _MzFilterBoxNode extends FocusNode {
  _MzFilterBoxNode(this.draft) : super(debugLabel: 'MzTable filter box');

  final MzFilterDraft draft;
}

class _MzFilterLineEndAction<I extends DirectionalCaretMovementIntent>
    extends ContextAction<I> {
  _MzFilterLineEndAction(this._text);

  final TextEditingController Function() _text;

  @override
  bool isEnabled(I intent, [BuildContext? context]) =>
      _text().selection.isValid;

  @override
  Object? invoke(I intent, [BuildContext? context]) {
    final value = _text().value;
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
