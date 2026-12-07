import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Divider colours offered, resolved from the theme.
enum DividerTone {
  /// `GalleryPalette.divider` (outline variant).
  subtle('Subtle'),

  /// The scheme's primary colour.
  primary('Primary'),

  /// The scheme's error colour.
  error('Error');

  const DividerTone(this.label);

  /// Display text.
  final String label;
}

/// `MzListLayout(divider:)`: painted lines between items, never next to
/// headers or footers, mirrored in right-to-left lists.
class DividersPage extends StatefulWidget {
  /// Creates the page.
  const DividersPage({super.key});

  @override
  State<DividersPage> createState() => _DividersPageState();
}

class _DividersPageState extends State<DividersPage> {
  bool _enabled = true;
  DividerTone _tone = DividerTone.subtle;
  double _thickness = 1;
  double _indent = 54;
  double _endIndent = 0;
  double _spacing = 0;
  bool _sections = true;
  int _count = -1;
  SectionPlan _plan = SectionPlan([]);
  late MzSliverChildDelegate _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount;
    if (count != _count) {
      _count = count;
      _replan();
    }
  }

  void _replan() {
    _plan = SectionPlan.grouped(
      itemCount: _count,
      levels: _sections ? 1 : 0,
      footers: _sections,
    );
    _data = _plan.toData(
      extentAt: (i) => _plan[i].isItem ? kPersonRowExtent : null,
      itemBuilder: (context, i) => buildPlanItem(_plan[i]),
    );
  }

  Color _color(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (_tone) {
      DividerTone.subtle => GalleryPalette.of(context).divider,
      DividerTone.primary => scheme.primary,
      DividerTone.error => scheme.error,
    };
  }

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Dividers',
    description:
        'MzSliverDivider lines are painted by the sliver between consecutive '
        'items, centred in the spacing gap, with no widget per row. Indents '
        'are logical (mirrored in RTL). Changing only the divider repaints '
        'without relayout.',
    tryThis: const [
      'raise the thickness and indent',
      'switch to RTL from the toolbar',
      'note: no line next to headers or footers',
    ],
    apis: const [
      'MzListLayout.divider',
      'MzSliverDivider',
      'color',
      'thickness',
      'indent',
      'endIndent',
    ],
    controls: [
      ControlSection(
        title: 'Divider',
        children: [
          SwitchControl(
            label: 'Divider',
            value: _enabled,
            onChanged: (v) => setState(() => _enabled = v),
          ),
          ChoiceControl<DividerTone>(
            label: 'Colour',
            values: DividerTone.values,
            value: _tone,
            labelOf: (t) => t.label,
            onChanged: (t) => setState(() => _tone = t),
          ),
          SliderControl(
            label: 'Thickness',
            value: _thickness,
            min: 0,
            max: 8,
            divisions: 16,
            format: (v) => v.toStringAsFixed(1),
            onChanged: (v) => setState(() => _thickness = v),
          ),
          SliderControl(
            label: 'Indent',
            value: _indent,
            min: 0,
            max: 120,
            divisions: 20,
            onChanged: (v) => setState(() => _indent = v),
          ),
          SliderControl(
            label: 'End indent',
            value: _endIndent,
            min: 0,
            max: 120,
            divisions: 20,
            onChanged: (v) => setState(() => _endIndent = v),
          ),
          SliderControl(
            label: 'Spacing',
            value: _spacing,
            min: 0,
            max: 24,
            divisions: 12,
            onChanged: (v) => setState(() => _spacing = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Data',
        children: [
          SwitchControl(
            label: 'Headers and footers',
            value: _sections,
            onChanged: (v) => setState(() {
              _sections = v;
              _replan();
            }),
          ),
        ],
      ),
    ],
    child: CustomScrollView(
      slivers: [
        MzSliver(
          delegate: _data,
          layout: MzListLayout(
            spacing: _spacing,
            divider: _enabled
                ? MzSliverDivider(
                    color: _color(context),
                    thickness: _thickness,
                    indent: _indent,
                    endIndent: _endIndent,
                  )
                : null,
          ),
        ),
      ],
    ),
  );
}
