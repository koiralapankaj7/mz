import 'package:flutter/material.dart';

/// A titled group of controls in a page's control panel.
class ControlSection extends StatelessWidget {
  /// Creates a section.
  const ControlSection({
    super.key,
    required this.title,
    required this.children,
  });

  /// Heading text.
  final String title;

  /// The controls.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 4, 2),
          child: Text(
            title.toUpperCase(),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              letterSpacing: 0.8,
            ),
          ),
        ),
        ...children,
      ],
    ),
  );
}

/// A labelled on/off switch.
class SwitchControl extends StatelessWidget {
  /// Creates a switch row.
  const SwitchControl({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.help,
  });

  /// Label text.
  final String label;

  /// Current value.
  final bool value;

  /// Called with the new value; null disables the switch.
  final ValueChanged<bool>? onChanged;

  /// Optional one-line explanation.
  final String? help;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    key: ValueKey('switch:$label'),
    title: Text(label),
    subtitle: help == null ? null : Text(help!),
    value: value,
    onChanged: onChanged,
    contentPadding: const EdgeInsetsDirectional.only(start: 4, end: 4),
    visualDensity: VisualDensity.compact,
  );
}

/// A labelled slider showing its formatted value.
class SliderControl extends StatelessWidget {
  /// Creates a slider row.
  const SliderControl({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.format,
  });

  /// Label text.
  final String label;

  /// Current value.
  final double value;

  /// Lower bound.
  final double min;

  /// Upper bound.
  final double max;

  /// Discrete steps, or null for continuous.
  final int? divisions;

  /// Formats the value; defaults to whole numbers.
  final String Function(double value)? format;

  /// Called with the new value.
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = format?.call(value) ?? value.round().toString();
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, end: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              Text(text, style: Theme.of(context).textTheme.labelMedium),
            ],
          ),
          Slider(
            key: ValueKey('slider:$label'),
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: text,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// One choice among a few labelled options, shown as chips.
class ChoiceControl<T> extends StatelessWidget {
  /// Creates a choice row.
  const ChoiceControl({
    super.key,
    required this.label,
    required this.values,
    required this.value,
    required this.onChanged,
    this.labelOf,
  });

  /// Label text.
  final String label;

  /// The options.
  final List<T> values;

  /// The selected option.
  final T value;

  /// Option text; defaults to `toString`.
  final String Function(T value)? labelOf;

  /// Called with the chosen option.
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 4, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final option in values)
              ChoiceChip(
                key: ValueKey('choice:$label:${_text(option)}'),
                // Wraps rather than clips when the panel is too narrow.
                label: Text(_text(option), softWrap: true, maxLines: 3),
                selected: option == value,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onChanged(option),
              ),
          ],
        ),
      ],
    ),
  );

  String _text(T option) => labelOf?.call(option) ?? '$option';
}

/// A wrapping row of buttons.
class ButtonsControl extends StatelessWidget {
  /// Creates a button row.
  const ButtonsControl({super.key, required this.children});

  /// The buttons.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    child: Wrap(spacing: 8, runSpacing: 8, children: children),
  );
}

/// A label and a live value, for read-outs such as timings and counters.
class ReadoutControl extends StatelessWidget {
  /// Creates a read-out row.
  const ReadoutControl({super.key, required this.label, required this.value});

  /// Label text.
  final String label;

  /// Value text.
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            key: ValueKey('readout:$label'),
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
      ],
    ),
  );
}

/// The most recent lines of an event log, newest first.
class EventLogControl extends StatelessWidget {
  /// Creates a log view over [log].
  const EventLogControl({super.key, required this.log, this.lines = 6});

  /// The log; newest entries last.
  final ValueNotifier<List<String>> log;

  /// Lines shown.
  final int lines;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<String>>(
    valueListenable: log,
    builder: (context, entries, _) {
      final style = Theme.of(context).textTheme.bodySmall;
      final shown = entries.reversed.take(lines).toList();
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (shown.isEmpty) Text('No events yet', style: style),
            for (final line in shown) Text(line, style: style),
          ],
        ),
      );
    },
  );
}

/// Appends [line] to [log], keeping the newest [limit] entries.
void logEvent(ValueNotifier<List<String>> log, String line, {int limit = 50}) {
  final next = [...log.value, line];
  log.value = next.length > limit ? next.sublist(next.length - limit) : next;
}
