import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Which `SliverGridDelegate` the grid page uses.
enum GridDelegateKind {
  /// `SliverGridDelegateWithFixedCrossAxisCount`.
  fixedCount('Fixed count'),

  /// `SliverGridDelegateWithMaxCrossAxisExtent`.
  maxExtent('Max extent');

  const GridDelegateKind(this.label);

  /// Display text.
  final String label;
}

/// `MzGridLayout` over any `SliverGridDelegate`, with pinned section
/// headers that restart the grid.
class GridLayoutPage extends StatefulWidget {
  /// Creates the page.
  const GridLayoutPage({super.key});

  @override
  State<GridLayoutPage> createState() => _GridLayoutPageState();
}

class _GridLayoutPageState extends State<GridLayoutPage> {
  GridDelegateKind _kind = GridDelegateKind.fixedCount;
  double _columns = 3;
  double _maxExtent = 200;
  double _aspect = 1.6;
  double _spacing = 8;
  double _padding = 8;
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
      groupSize: 17,
    );
    _data = _plan.toData(
      itemBuilder: (context, i) => _plan[i].isItem
          ? PersonTile(person: _plan[i].person)
          : buildPlanItem(_plan[i]),
    );
  }

  SliverGridDelegate get _delegate => switch (_kind) {
    GridDelegateKind.fixedCount => SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: _columns.round(),
      childAspectRatio: _aspect,
      mainAxisSpacing: _spacing,
      crossAxisSpacing: _spacing,
    ),
    GridDelegateKind.maxExtent => SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: _maxExtent,
      childAspectRatio: _aspect,
      mainAxisSpacing: _spacing,
      crossAxisSpacing: _spacing,
    ),
  };

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Grid layout',
    description:
        'MzGridLayout packs items with any SliverGridDelegate; headers stay '
        'full width and pinned, and each section restarts the grid. Grid '
        'cells take the cell extent (no measurement). Changing the delegate '
        're-runs layout only.',
    tryThis: const [
      'change columns while scrolled mid-section',
      'switch to max extent and resize the window',
      'turn sections off',
    ],
    apis: const [
      'MzGridLayout',
      'gridDelegate',
      'SliverGridDelegateWithFixedCrossAxisCount',
      'SliverGridDelegateWithMaxCrossAxisExtent',
      'padding',
    ],
    controls: [
      ControlSection(
        title: 'Delegate',
        children: [
          ChoiceControl<GridDelegateKind>(
            label: 'Grid delegate',
            values: GridDelegateKind.values,
            value: _kind,
            labelOf: (k) => k.label,
            onChanged: (k) => setState(() => _kind = k),
          ),
          if (_kind == GridDelegateKind.fixedCount)
            SliderControl(
              label: 'Columns',
              value: _columns,
              min: 1,
              max: 8,
              divisions: 7,
              onChanged: (v) => setState(() => _columns = v),
            )
          else
            SliderControl(
              label: 'Max cross extent',
              value: _maxExtent,
              min: 80,
              max: 400,
              divisions: 16,
              onChanged: (v) => setState(() => _maxExtent = v),
            ),
          SliderControl(
            label: 'Aspect ratio',
            value: _aspect,
            min: 0.6,
            max: 3,
            divisions: 24,
            format: (v) => v.toStringAsFixed(1),
            onChanged: (v) => setState(() => _aspect = v),
          ),
          SliderControl(
            label: 'Spacing',
            value: _spacing,
            min: 0,
            max: 24,
            divisions: 12,
            onChanged: (v) => setState(() => _spacing = v),
          ),
          SliderControl(
            label: 'Padding',
            value: _padding,
            min: 0,
            max: 32,
            divisions: 8,
            onChanged: (v) => setState(() => _padding = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Data',
        children: [
          SwitchControl(
            label: 'Pinned sections',
            value: _sections,
            onChanged: (v) => setState(() {
              _sections = v;
              _replan();
            }),
          ),
          ReadoutControl(label: 'Items', value: '${_plan.length}'),
        ],
      ),
    ],
    child: CustomScrollView(
      slivers: [
        MzSliver(
          delegate: _data,
          layout: MzGridLayout(
            gridDelegate: _delegate,
            padding: EdgeInsets.all(_padding),
          ),
        ),
      ],
    ),
  );
}
