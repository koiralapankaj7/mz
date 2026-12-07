import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/people.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// How the list page sizes its rows.
enum ExtentMode {
  /// Rows measure themselves (variable height with bios).
  measured('Measured'),

  /// `MzSliver.builder(itemExtent:)` fixes every row.
  fixed('Fixed itemExtent'),

  /// `MzSliver.builder(itemExtentBuilder:)` declares each row.
  perItem('Per-row itemExtentBuilder');

  const ExtentMode(this.label);

  /// Display text.
  final String label;
}

/// `MzSliver.builder` with `MzListLayout`: measured, fixed and
/// declared extents, spacing, padding, axis, reverse and sibling slivers.
class ListLayoutPage extends StatefulWidget {
  /// Creates the page.
  const ListLayoutPage({super.key});

  @override
  State<ListLayoutPage> createState() => _ListLayoutPageState();
}

class _ListLayoutPageState extends State<ListLayoutPage> {
  ExtentMode _mode = ExtentMode.measured;
  double _spacing = 0;
  double _padding = 0;
  bool _bio = true;
  Axis _axis = Axis.vertical;
  bool _reverse = false;
  bool _siblings = true;
  int _count = 0;
  MzSliverChildDelegate? _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount;
    if (count != _count) {
      _count = count;
      _data = null;
    }
  }

  bool get _horizontal => _axis == Axis.horizontal;

  /// Rebuilt only when rows change (their extents too); spacing and
  /// padding are layout.
  MzSliverChildDelegate get _rows => _data ??= MzSliverChildBuilderDelegate(
    childCount: _count,
    itemExtent: _mode == ExtentMode.fixed || _horizontal
        ? (_horizontal ? 200 : kPersonRowExtent)
        : null,
    itemExtentBuilder: _mode == ExtentMode.perItem && !_horizontal
        ? (i) => i.isEven ? kPersonRowExtent : kPersonRowExtent + 24
        : null,
    builder: (context, i) => _horizontal
        ? PersonTile(person: People.at(i))
        : PersonRow(
            person: People.at(i),
            showBio: _bio && _mode == ExtentMode.measured,
          ),
  );

  void _set(VoidCallback change, {bool rows = false}) => setState(() {
    change();
    if (rows) _data = null;
  });

  @override
  Widget build(BuildContext context) {
    final list = MzSliver(
      delegate: _rows,
      layout: MzListLayout(
        spacing: _spacing,
        padding: EdgeInsets.all(_padding),
      ),
    );
    final scheme = Theme.of(context).colorScheme;
    return DemoPage(
      title: 'List layout',
      description:
          'One MzSliver over indexed data: only mounted rows build, '
          'at any count. Measured rows size themselves; fixed extents skip '
          'measurement. Spacing, padding and axis are layout-only changes.',
      tryThis: const [
        'switch extent modes while scrolled',
        'drag spacing and padding',
        'flip to horizontal',
        'reverse the list',
      ],
      apis: const [
        'MzSliver',
        'MzSliverChildBuilderDelegate',
        'MzListLayout',
        'spacing',
        'padding',
        'itemExtent',
        'itemExtentBuilder',
      ],
      controls: [
        ControlSection(
          title: 'Extents',
          children: [
            ChoiceControl<ExtentMode>(
              label: 'Row extent',
              values: ExtentMode.values,
              value: _mode,
              labelOf: (m) => m.label,
              onChanged: (m) => _set(() => _mode = m, rows: true),
            ),
            SwitchControl(
              label: 'Variable-height bios',
              help: 'Measured mode only',
              value: _bio,
              onChanged: _mode == ExtentMode.measured && !_horizontal
                  ? (v) => _set(() => _bio = v, rows: true)
                  : null,
            ),
          ],
        ),
        ControlSection(
          title: 'Layout',
          children: [
            SliderControl(
              label: 'Spacing',
              value: _spacing,
              min: 0,
              max: 24,
              divisions: 12,
              onChanged: (v) => _set(() => _spacing = v),
            ),
            SliderControl(
              label: 'Padding',
              value: _padding,
              min: 0,
              max: 48,
              divisions: 12,
              onChanged: (v) => _set(() => _padding = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Scroll view',
          children: [
            ChoiceControl<Axis>(
              label: 'Axis',
              values: Axis.values,
              value: _axis,
              labelOf: (a) => a.name,
              onChanged: (a) => _set(() => _axis = a, rows: true),
            ),
            SwitchControl(
              label: 'Reverse',
              value: _reverse,
              onChanged: (v) => _set(() => _reverse = v),
            ),
            SwitchControl(
              label: 'Sibling slivers',
              help: 'SliverAppBar above, a box below (vertical only)',
              value: _siblings,
              onChanged: _horizontal ? null : (v) => _set(() => _siblings = v),
            ),
          ],
        ),
        ReadoutControl(label: 'Rows', value: '$_count'),
      ],
      child: CustomScrollView(
        key: ValueKey(_axis),
        scrollDirection: _axis,
        reverse: _reverse,
        slivers: [
          if (_siblings && !_horizontal)
            SliverAppBar(
              // Phones push this page on a route: no back button here.
              automaticallyImplyLeading: false,
              pinned: true,
              expandedHeight: 96,
              backgroundColor: scheme.tertiaryContainer,
              foregroundColor: scheme.onTertiaryContainer,
              flexibleSpace: const FlexibleSpaceBar(
                title: Text(
                  'SliverAppBar sibling',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          list,
          if (_siblings && !_horizontal)
            SliverToBoxAdapter(
              child: Container(
                height: 120,
                alignment: Alignment.center,
                color: scheme.secondaryContainer,
                child: Text(
                  'SliverToBoxAdapter after the list',
                  style: TextStyle(color: scheme.onSecondaryContainer),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
