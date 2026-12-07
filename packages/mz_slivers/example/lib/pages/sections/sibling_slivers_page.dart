import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Two `MzSliver`s with pinned headers between stock slivers, and
/// `MzSliverPinning.release` deciding how a pin chain leaves.
class SiblingSliversPage extends StatefulWidget {
  /// Creates the page.
  const SiblingSliversPage({super.key});

  @override
  State<SiblingSliversPage> createState() => _SiblingSliversPageState();
}

class _SiblingSliversPageState extends State<SiblingSliversPage> {
  bool _slides = false;
  bool _appBar = true;
  bool _between = true;
  int _count = -1;
  SectionPlan _first = SectionPlan([]);
  SectionPlan _second = SectionPlan([]);
  late MzSliverChildDelegate _firstData;
  late MzSliverChildDelegate _secondData;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount;
    if (count != _count) {
      _count = count;
      final half = (count / 2).ceil();
      _first = SectionPlan.grouped(itemCount: half, levels: 2, fanout: 2);
      _second = SectionPlan.grouped(itemCount: count - half, footers: true);
      _firstData = _first.toData(
        itemBuilder: (context, i) => buildPlanItem(_first[i]),
      );
      _secondData = _second.toData(
        itemBuilder: (context, i) => buildPlanItem(_second[i]),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget banner(String text, Color fill, Color ink) => SliverToBoxAdapter(
      child: Container(
        height: 72,
        alignment: Alignment.center,
        color: fill,
        child: Text(text, style: TextStyle(color: ink)),
      ),
    );
    return DemoPage(
      title: 'Sibling slivers',
      description:
          'MzSliver composes with any sliver. Each list keeps its own pin '
          'chain; MzSliverPinning.release decides whether the chain holds '
          'until the list has fully scrolled out (default, like a pinned '
          'SliverPersistentHeader) or slides out with the next sliver.',
      tryThis: const [
        'scroll from list A into the box between',
        'toggle slide-into-sibling and repeat',
      ],
      apis: const ['MzSliverPinning.release', 'CustomScrollView'],
      controls: [
        ControlSection(
          title: 'Composition',
          children: [
            SwitchControl(
              label: 'MzPinRelease.slide',
              value: _slides,
              onChanged: (v) => setState(() => _slides = v),
            ),
            SwitchControl(
              label: 'SliverAppBar',
              value: _appBar,
              onChanged: (v) => setState(() => _appBar = v),
            ),
            SwitchControl(
              label: 'Stock SliverList between',
              value: _between,
              onChanged: (v) => setState(() => _between = v),
            ),
          ],
        ),
      ],
      child: CustomScrollView(
        slivers: [
          if (_appBar)
            SliverAppBar(
              // Phones push this page on a route: no back button here.
              automaticallyImplyLeading: false,
              pinned: true,
              title: const Text('SliverAppBar (pinned)'),
              backgroundColor: scheme.tertiaryContainer,
              foregroundColor: scheme.onTertiaryContainer,
            ),
          banner(
            'List A: two-level pin chain',
            scheme.secondaryContainer,
            scheme.onSecondaryContainer,
          ),
          MzSliver(
            delegate: _firstData,
            pinning: MzSliverPinning(
              release: _slides ? MzPinRelease.slide : MzPinRelease.atEnd,
            ),
          ),
          if (_between)
            SliverList.builder(
              itemCount: 6,
              itemBuilder: (context, i) =>
                  ListTile(title: Text('Stock SliverList row $i')),
            ),
          banner(
            'List B: headers and pinned footers',
            scheme.secondaryContainer,
            scheme.onSecondaryContainer,
          ),
          MzSliver(
            delegate: _secondData,
            pinning: MzSliverPinning(
              release: _slides ? MzPinRelease.slide : MzPinRelease.atEnd,
            ),
          ),
          banner('The end', scheme.surfaceContainerHigh, scheme.onSurface),
        ],
      ),
    );
  }
}
