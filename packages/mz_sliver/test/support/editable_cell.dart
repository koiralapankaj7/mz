// ignore_for_file: public_member_api_docs
// ignore_for_file: avoid_setters_without_getters

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

// ============================================================================
// EditableCell — heavy-cell pattern for data-grid use cases
// ============================================================================
//
// This is a standalone widget — it has no dependency on the
// `mz_sliver_list` item/render machinery and used to live inside that
// library purely for marketing reasons. Moved out so consumers who
// don't need slivers (forms, tables) can use it without pulling in
// the renderer.

/// A cell that displays a `Text` with hover affordance by default and
/// elevates to a `TextField` when focused (Tab arrives, or the cell is
/// clicked). Only the focused cell is ever a live `EditableText`, so a
/// viewport of N cells mounts at most one `TextField` regardless of
/// how many cells are visible.
///
/// Pattern this implements (and why):
///
///   * **Single live `EditableText` at a time.** A `TextField` is the
///     most expensive cell content in Flutter (focus node, render
///     editable, mouse region, semantics, IME hooks, internal
///     scroller). Production data-grids — Google Sheets, Notion,
///     ag-Grid, AirTable — all keep cells in a read-mode by default
///     and switch the *one* focused cell into edit-mode on click /
///     tab. Mounting 1 `EditableText` instead of N cuts visible-row
///     mount cost by roughly that factor.
///   * **Tab-traversal preserves item order.** The read-mode is
///     wrapped in a `Focus`, so Tab/Shift-Tab can land on it. When
///     focus arrives, the cell rebuilds into a `TextField` whose
///     `focusNode` is the same node Tab landed on — the IME opens
///     immediately, no `autofocus` round-trip needed.
///   * **One-click focus.** `GestureDetector` on the read chrome
///     calls `requestFocus()` on the same node, which triggers the
///     same read→edit rebuild as Tab.
///
/// State lives on the cell's `_EditableCellState`: a `FocusNode` and
/// a `_hovered` boolean. The `TextEditingController` is supplied by
/// the parent — typically a row-level `State` so values survive
/// scroll-induced unmount via the parent's `AutomaticKeepAlive`.
class EditableCell extends StatefulWidget {
  const EditableCell({
    required this.controller,
    this.hint,
    this.height = 36,
    super.key,
  });

  final TextEditingController controller;
  final String? hint;

  /// Fixed cell height. Both read-mode and edit-mode render at this
  /// height so the row doesn't reflow on focus/blur.
  final double height;

  @override
  State<EditableCell> createState() => _EditableCellState();
}

class _EditableCellState extends State<EditableCell> {
  late final FocusNode _focusNode;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(debugLabel: 'EditableCell');
    _focusNode.addListener(_onFocusChanged);
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant EditableCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  void _onFocusChanged() {
    // Rebuild so we swap between read-mode and edit-mode chrome.
    if (mounted) setState(() {});
  }

  void _onTextChanged() {
    // Only matters in read-mode (edit-mode shows the controller via
    // TextField directly). Skipping the rebuild while focused keeps
    // typing cheap.
    //
    // Defer the rebuild to a post-frame callback. Parent widgets that
    // own the `TextEditingController` may mutate `controller.text`
    // from inside their own `build` (a common form-rebuild pattern),
    // which fires this listener synchronously — calling `setState`
    // during another widget's build phase throws. Scheduling for the
    // next frame is cheap (read-mode rebuilds are uncommon) and
    // sidesteps the lifecycle hazard entirely.
    if (!mounted || _focusNode.hasFocus) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      setState(() {});
    } else {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_focusNode.hasFocus) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(height: widget.height, child: _buildInner(context));
  }

  Widget _buildInner(BuildContext context) {
    if (_focusNode.hasFocus) {
      return TextField(
        controller: widget.controller,
        focusNode: _focusNode,
        decoration: InputDecoration(
          hintText: widget.hint,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 6,
            vertical: 8,
          ),
          border: const OutlineInputBorder(),
        ),
      );
    }
    final value = widget.controller.text;
    final theme = Theme.of(context);
    return Focus(
      focusNode: _focusNode,
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _focusNode.requestFocus,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              border: Border.all(
                color: _hovered
                    ? theme.colorScheme.primary
                    : Colors.grey.shade300,
              ),
              borderRadius: BorderRadius.circular(4),
              color: _hovered
                  ? theme.colorScheme.primary.withValues(alpha: 0.05)
                  : null,
            ),
            child: Text(
              value.isEmpty ? widget.hint ?? '' : value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: value.isEmpty ? Colors.grey : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
