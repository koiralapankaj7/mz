import 'package:flutter/material.dart';

/// A compact button for the control panel.
class ActionButton extends StatelessWidget {
  const ActionButton(this.label, this.onPressed, {this.tooltip, super.key});

  final String label;
  final VoidCallback? onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = OutlinedButton(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}

/// A labelled on/off chip.
class ToggleChip extends StatelessWidget {
  const ToggleChip(
    this.label, {
    required this.value,
    this.onChanged,
    super.key,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => FilterChip(
    visualDensity: VisualDensity.compact,
    label: Text(label),
    selected: value,
    onSelected: onChanged,
  );
}

/// A labelled dropdown over [values].
class LabeledDropdown<V> extends StatelessWidget {
  const LabeledDropdown({
    required this.label,
    required this.value,
    required this.values,
    required this.onChanged,
    this.describe,
    super.key,
  });

  final String label;
  final V value;
  final List<V> values;
  final ValueChanged<V> onChanged;
  final String Function(V value)? describe;

  // IntrinsicWidth keeps the natural width when there is room; on a narrow
  // panel the button shrinks and the selected text ellipsizes instead of
  // overflowing.
  @override
  Widget build(BuildContext context) => IntrinsicWidth(
    child: Row(
      children: [
        Flexible(child: Text('$label: ', overflow: TextOverflow.ellipsis)),
        Flexible(
          child: DropdownButton<V>(
            value: value,
            isDense: true,
            isExpanded: true,
            items: [
              for (final option in values)
                DropdownMenuItem(
                  value: option,
                  child: Text(
                    describe?.call(option) ?? '$option',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            // V may be nullable: null is then a real choice, not "none".
            onChanged: (next) => onChanged(next as V),
          ),
        ),
      ],
    ),
  );
}

/// A small text field for the control panel.
class ControlField extends StatelessWidget {
  const ControlField({
    required this.label,
    this.controller,
    this.onChanged,
    this.onSubmitted,
    this.width = 180,
    super.key,
  });

  final String label;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    ),
  );
}

/// A titled box grouping related controls.
class ControlGroup extends StatelessWidget {
  const ControlGroup(this.title, this.children, {super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.labelMedium),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: children,
            ),
          ],
        ),
      ),
    );
  }
}

/// A row of `label: value` facts about the current state.
class StatusLine extends StatelessWidget {
  const StatusLine(this.facts, {super.key});

  final Map<String, Object?> facts;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 14,
    runSpacing: 2,
    children: [
      for (final MapEntry(:key, :value) in facts.entries)
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$key ',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              TextSpan(
                text: '$value',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
    ],
  );
}
