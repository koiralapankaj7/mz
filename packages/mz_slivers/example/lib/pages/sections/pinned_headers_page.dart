import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Nested pinned headers (header chains) and pinned footers, built with
/// `itemKindBuilder` and the levels of `MzSliverItemKind`.
class PinnedHeadersPage extends StatefulWidget {
  /// Creates the page.
  const PinnedHeadersPage({super.key});

  @override
  State<PinnedHeadersPage> createState() => _PinnedHeadersPageState();
}

class _PinnedHeadersPageState extends State<PinnedHeadersPage> {
  double _levels = 3;
  double _groupSize = 8;
  bool _footers = true;
  bool _pin = true;
  bool _measuredRows = false;
  bool _grid = false;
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
      levels: _levels.round(),
      groupSize: _groupSize.round(),
      footers: _footers,
    );
    _data = _plan.toData(
      headersPin: _pin,
      extentAt: (i) =>
          _plan[i].isItem && !_measuredRows ? kPersonRowExtent : null,
      itemBuilder: (context, i) => _plan[i].isItem && _grid
          ? PersonTile(person: _plan[i].person)
          : buildPlanItem(_plan[i], showBio: _measuredRows),
    );
  }

  void _change(VoidCallback change) => setState(() {
    change();
    _replan();
  });

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Pinned headers & footers',
    description:
        'Headers pin to the top while their section scrolls; nested '
        'sections stack into a header chain (region › country › city). '
        'Footers pin to the bottom while their section is in view. A header '
        'that should scroll away is just an item row.',
    tryThis: const [
      'scroll across a region boundary',
      'turn pinning off (headers become items)',
      'measure rows with bios',
      'grid items under pinned headers',
    ],
    apis: const [
      'itemKindBuilder',
      'MzSliverItemKind.header',
      'MzSliverItemKind.footer',
      'level',
    ],
    controls: [
      ControlSection(
        title: 'Structure',
        children: [
          SliderControl(
            label: 'Nesting levels',
            value: _levels,
            min: 1,
            max: 3,
            divisions: 2,
            onChanged: (v) => _change(() => _levels = v),
          ),
          SliderControl(
            label: 'Rows per group',
            value: _groupSize,
            min: 1,
            max: 40,
            divisions: 39,
            onChanged: (v) => _change(() => _groupSize = v),
          ),
          SwitchControl(
            label: 'Footers',
            value: _footers,
            onChanged: (v) => _change(() => _footers = v),
          ),
          SwitchControl(
            label: 'Headers pin',
            help: 'Off: headers and footers become scrolling items',
            value: _pin,
            onChanged: (v) => _change(() => _pin = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Rows',
        children: [
          SwitchControl(
            label: 'Measured rows',
            value: _measuredRows,
            onChanged: _grid ? null : (v) => _change(() => _measuredRows = v),
          ),
          SwitchControl(
            label: 'Grid items',
            value: _grid,
            onChanged: (v) => _change(() {
              _grid = v;
              if (v) _measuredRows = false;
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
          layout: _grid
              ? const MzGridLayout(
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 200,
                    mainAxisExtent: 64,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                  ),
                  padding: EdgeInsets.all(6),
                )
              : const MzListLayout(),
        ),
      ],
    ),
  );
}
