import 'package:material_ui/material_ui.dart';

/// A titled block of controls in a page's control panel.
class ControlSection extends StatelessWidget {
  const ControlSection({
    required this.title,
    required this.children,
    super.key,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

/// An on / off option.
class SwitchControl extends StatelessWidget {
  const SwitchControl({
    required this.label,
    required this.value,
    required this.onChanged,
    this.help,
    super.key,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// The API it maps to, shown under the label.
  final String? help;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    key: ValueKey('switch-$label'),
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: help == null ? null : Text(help!),
    value: value,
    onChanged: onChanged,
  );
}

/// One choice out of a few options.
class ChoiceControl<T> extends StatelessWidget {
  const ChoiceControl({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.help,
    super.key,
  });

  final String label;
  final T value;

  /// Option values and their labels, in display order.
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  final String? help;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    // One node with its label: on the web the floating label's own node
    // got a drifting rect that re-sorted the panel and dropped focus.
    child: MergeSemantics(
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          helperText: help,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            key: ValueKey('choice-$label'),
            isDense: true,
            isExpanded: true,
            value: value,
            items: [
              for (final MapEntry(:key, value: text) in options.entries)
                DropdownMenuItem(value: key, child: Text(text)),
            ],
            onChanged: (v) {
              if (v is T) onChanged(v);
            },
          ),
        ),
      ),
    ),
  );
}

/// A number in a range.
class SliderControl extends StatelessWidget {
  const SliderControl({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.format,
    this.id,
    super.key,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;

  /// Null disables the slider.
  final ValueChanged<double>? onChanged;
  final String Function(double value)? format;

  /// Identifies the slider (its key) when [label] changes; [label] by
  /// default.
  final String? id;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('$label: ${format?.call(value) ?? value.toStringAsFixed(0)}'),
      // Isolate Slider's semantics boundary so Flutter 3.47 does not hit a
      // parent mismatch when Slider toggles enabled/disabled while a sibling
      // DropdownButton route pops, while keeping the Slider State mounted.
      Semantics(
        container: true,
        child: Slider(
          key: ValueKey('slider-${id ?? label}'),
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ),
    ],
  );
}

/// Buttons that run actions on the table.
class ActionsControl extends StatelessWidget {
  const ActionsControl({required this.actions, super.key});

  /// Button labels and their actions (null disables a button).
  final Map<String, VoidCallback?> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        // Keyed by position: a button that relabels itself (Start / Stop)
        // stays the same button and keeps keyboard focus.
        for (final (index, MapEntry(key: label, value: action))
            in actions.entries.indexed)
          OutlinedButton(
            key: ValueKey('action-$index'),
            onPressed: action,
            child: Text(label),
          ),
      ],
    ),
  );
}

/// A live read-out of table state, rebuilt when [listenable] notifies.
class ReadoutControl extends StatelessWidget {
  const ReadoutControl({
    required this.listenable,
    required this.text,
    super.key,
  });

  final Listenable listenable;
  final String Function() text;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: listenable,
    builder: (context, _) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: SelectableText(
        text(),
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(fontFamily: 'monospace'),
      ),
    ),
  );
}

/// A short hint in the control panel (keyboard shortcuts, caveats).
class HintControl extends StatelessWidget {
  const HintControl(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
  );
}
