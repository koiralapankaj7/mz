import 'package:flutter/material.dart';

/// Keeps keyboard focus in [child] while its focused control is swapped for
/// another, such as a "Load more" button replaced by a spinner and then by a
/// "Retry" button.
///
/// Without it, focus jumps to some previously focused control elsewhere on
/// the page when the focused button leaves the tree or is disabled. The
/// keeper holds focus itself in between and hands it to the first control
/// that appears (or is still enabled).
class FocusKeeper extends StatefulWidget {
  /// Creates the keeper.
  const FocusKeeper({required this.child, super.key});

  /// The region whose controls come and go.
  final Widget child;

  @override
  State<FocusKeeper> createState() => _FocusKeeperState();
}

class _FocusKeeperState extends State<FocusKeeper> {
  final _node = FocusNode(debugLabel: 'FocusKeeper', skipTraversal: true);

  /// The control inside [FocusKeeper.child] that last had focus.
  FocusNode? _focused;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focusChanged);
  }

  void _focusChanged() {
    final primary = FocusManager.instance.primaryFocus;
    if (primary == _node) {
      // Focus fell back here: forget the control that had it, so a later
      // move away is not mistaken for losing it, and pass focus on if a
      // control is already there.
      _focused = null;
      _focusFirstControl();
      return;
    }
    if (primary != null && primary.ancestors.contains(_node)) {
      _focused = primary;
      return;
    }
    final lost = _focused;
    _focused = null;
    // The focused control left the tree (it has no parent any more) or was
    // disabled, so the focus moved because of it, not because the user
    // moved it.
    if (lost != null && (lost.parent == null || !lost.canRequestFocus)) {
      if (mounted) _node.requestFocus();
    }
  }

  void _focusFirstControl() {
    if (mounted && _node.hasPrimaryFocus) {
      _node.traversalDescendants.firstOrNull?.requestFocus();
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusChanged);
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_node.hasPrimaryFocus) {
      // The new controls are built after this; hand over once they are.
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusFirstControl());
    }
    return Focus(focusNode: _node, child: widget.child);
  }
}

/// A thin progress bar above a demo that stays in the tree while idle.
///
/// Inserting a progress indicator above other controls changes the order
/// of their semantics nodes; on the web that moves the focused control's
/// element and drops keyboard focus. The bar's own semantics container
/// stays put, so only its content comes and goes.
class LoadingBar extends StatelessWidget {
  /// Creates the bar; it shows an indeterminate indicator while [loading].
  const LoadingBar({required this.loading, required this.label, super.key});

  /// Whether to show the indicator.
  final bool loading;

  /// Semantics label of the indicator.
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: SizedBox(
      height: 4,
      child: loading ? LinearProgressIndicator(semanticsLabel: label) : null,
    ),
  );
}

/// A titled group of controls in the control panel.
class ControlSection extends StatelessWidget {
  /// Creates a section.
  const ControlSection({
    required this.title,
    required this.children,
    super.key,
  });

  /// Section header.
  final String title;

  /// Controls.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: .stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 6),
        ...children,
      ],
    ),
  );
}

/// Wraps action buttons so they flow onto several lines.
class ActionWrap extends StatelessWidget {
  /// Creates the wrap.
  const ActionWrap({required this.children, super.key});

  /// Buttons.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 8, runSpacing: 8, children: children);
}

/// A compact switch row.
class LabeledSwitch extends StatelessWidget {
  /// Creates a switch row.
  const LabeledSwitch({
    required this.label,
    required this.value,
    required this.onChanged,
    super.key,
  });

  /// Text beside the switch.
  final String label;

  /// Current value.
  final bool value;

  /// Change callback.
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    value: value,
    onChanged: onChanged,
  );
}

/// A compact labelled slider showing its value.
class LabeledSlider extends StatelessWidget {
  /// Creates a slider row.
  const LabeledSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.format,
    super.key,
  });

  /// Text before the value.
  final String label;

  /// Current value.
  final double value;

  /// Lower bound.
  final double min;

  /// Upper bound.
  final double max;

  /// Optional number of steps.
  final int? divisions;

  /// Formats the value label.
  final String Function(double value)? format;

  /// Change callback.
  final ValueChanged<double> onChanged;

  String _format(double value) =>
      format?.call(value) ?? value.toStringAsFixed(0);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      // The slider below announces the label and value itself.
      ExcludeSemantics(child: Text('$label: ${_format(value)}')),
      MergeSemantics(
        child: Semantics(
          label: label,
          child: Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            semanticFormatterCallback: _format,
            onChanged: onChanged,
          ),
        ),
      ),
    ],
  );
}

/// Read-only key/value table for live state.
class StateTable extends StatelessWidget {
  /// Creates the table.
  const StateTable({required this.rows, super.key});

  /// Label to value pairs.
  final Map<String, Object?> rows;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        for (final MapEntry(:key, :value) in rows.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: .start,
              children: [
                Expanded(flex: 2, child: Text(key, style: style)),
                Expanded(
                  flex: 3,
                  child: Text(
                    '$value',
                    style: style?.copyWith(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
