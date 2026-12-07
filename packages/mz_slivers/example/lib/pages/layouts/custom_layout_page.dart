import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/pages/layouts/custom_layouts.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Custom layouts the page offers.
enum CustomLayoutKind {
  /// [SpotlightLayout]: rigid tiles, two per row after a full one.
  spotlight('Spotlight'),

  /// [CenteredColumnLayout]: measured rows in a centred column.
  column('Centred column');

  const CustomLayoutKind(this.label);

  /// Display text.
  final String label;
}

/// Subclassing `MzSliverLayout`: write offsets and extents into the
/// `MzItemLayoutSink`, read sizes and kinds from `MzItemExtentSource`.
class CustomLayoutPage extends StatefulWidget {
  /// Creates the page.
  const CustomLayoutPage({super.key});

  @override
  State<CustomLayoutPage> createState() => _CustomLayoutPageState();
}

class _CustomLayoutPageState extends State<CustomLayoutPage> {
  CustomLayoutKind _kind = CustomLayoutKind.spotlight;
  double _tileExtent = 120;
  double _gap = 8;
  double _maxWidth = 520;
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
      groupSize: 10,
    );
    _data = _plan.toData(itemBuilder: _buildItem);
  }

  Widget _buildItem(BuildContext context, int i) {
    final entry = _plan[i];
    if (!entry.isItem) return buildPlanItem(entry);
    return _kind == CustomLayoutKind.spotlight
        ? PersonTile(person: entry.person)
        : PersonRow(person: entry.person, showBio: true);
  }

  MzSliverLayout get _layout => switch (_kind) {
    CustomLayoutKind.spotlight => SpotlightLayout(
      tileExtent: _tileExtent,
      gap: _gap,
      padding: EdgeInsets.all(_gap),
    ),
    CustomLayoutKind.column => CenteredColumnLayout(
      maxWidth: _maxWidth,
      spacing: _gap,
    ),
  };

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Custom layout',
    description:
        'A custom MzSliverLayout writes, per item, the offset, extent, cross '
        'offset and cross extent; pinning, paint, hit testing and reorder '
        'work unchanged. Spotlight has rigid tiles; the centred column '
        'measures its rows and relies on the default applyExtentChanges.',
    tryThis: const [
      'switch layouts (only layout re-runs)',
      'change the tile extent',
      'resize the window with the centred column',
    ],
    apis: const [
      'MzSliverLayout',
      'computeLayout',
      'shouldRelayout',
      'MzItemLayoutSink',
      'MzItemExtentSource',
      'itemsHaveRigidMainExtent',
      'supportsTwoAxisReorder',
    ],
    controls: [
      ControlSection(
        title: 'Layout',
        children: [
          ChoiceControl<CustomLayoutKind>(
            label: 'Layout',
            values: CustomLayoutKind.values,
            value: _kind,
            labelOf: (k) => k.label,
            onChanged: (k) => setState(() {
              _kind = k;
              _replan();
            }),
          ),
          if (_kind == CustomLayoutKind.spotlight)
            SliderControl(
              label: 'Tile extent',
              value: _tileExtent,
              min: 60,
              max: 240,
              divisions: 18,
              onChanged: (v) => setState(() => _tileExtent = v),
            )
          else
            SliderControl(
              label: 'Max width',
              value: _maxWidth,
              min: 240,
              max: 900,
              divisions: 22,
              onChanged: (v) => setState(() => _maxWidth = v),
            ),
          SliderControl(
            label: 'Gap',
            value: _gap,
            min: 0,
            max: 24,
            divisions: 12,
            onChanged: (v) => setState(() => _gap = v),
          ),
          SwitchControl(
            label: 'Pinned sections',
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
      slivers: [MzSliver(delegate: _data, layout: _layout)],
    ),
  );
}
