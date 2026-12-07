import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/build_counter.dart';
import 'package:mz_sliver_example/data/people.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/pages/layouts/custom_layouts.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Layouts the swap page cycles through.
enum SwapLayout {
  /// `MzListLayout` with a fixed extent.
  list('List'),

  /// `MzGridLayout`, three columns.
  grid('Grid'),

  /// `MzGridLayout`, wide tiles.
  wideGrid('Wide grid'),

  /// `MzMasonryLayout`.
  masonry('Masonry'),

  /// The custom spotlight layout.
  spotlight('Spotlight');

  const SwapLayout(this.label);

  /// Display text.
  final String label;
}

/// Curves offered for the `layoutTransition` curve.
const transitionCurves = <String, Curve>{
  'easeInOut': Curves.easeInOut,
  'linear': Curves.linear,
  'fastOutSlowIn': Curves.fastOutSlowIn,
  'elasticOut': Curves.elasticOut,
  'bounceOut': Curves.bounceOut,
};

/// Layout swaps on one stable data instance: no row rebuilds, optionally
/// animated with `layoutTransition`.
class LayoutTransitionPage extends StatefulWidget {
  /// Creates the page.
  const LayoutTransitionPage({super.key});

  @override
  State<LayoutTransitionPage> createState() => _LayoutTransitionPageState();
}

class _LayoutTransitionPageState extends State<LayoutTransitionPage> {
  final _builds = BuildCounter();
  SwapLayout _layout = SwapLayout.list;
  bool _animate = true;
  double _durationMs = 400;
  String _curve = 'easeInOut';
  int _count = -1;
  late MzSliverChildDelegate _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount;
    if (count != _count) {
      _count = count;
      // One instance for the page's lifetime: layout swaps reuse it.
      _data = MzSliverChildBuilderDelegate(
        childCount: count,
        builder: (context, i) =>
            SwapCell(person: People.at(i), counter: _builds),
      );
    }
  }

  @override
  void dispose() {
    _builds.dispose();
    super.dispose();
  }

  MzSliverLayout _layoutFor(SwapLayout layout) => switch (layout) {
    SwapLayout.list => const MzListLayout(itemExtent: 56, spacing: 4),
    SwapLayout.grid => const MzGridLayout(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisExtent: 96,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      padding: EdgeInsets.all(8),
    ),
    SwapLayout.wideGrid => const MzGridLayout(
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 360,
        mainAxisExtent: 64,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      padding: EdgeInsets.all(4),
    ),
    SwapLayout.masonry => const MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
      ),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      estimatedItemExtent: 80,
      padding: EdgeInsets.all(8),
    ),
    SwapLayout.spotlight => const SpotlightLayout(tileExtent: 100),
  };

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Layout swap & transition',
    description:
        'The data instance never changes, so swapping layouts re-runs '
        'layout only: the build counter stays put. With a transition, each '
        'visible item slides from where it was painted to its new place '
        '(paint-only frames).',
    tryThis: const [
      'reset the counter, then swap layouts',
      'try the elastic curve',
      'swap while scrolled far down',
    ],
    apis: const [
      'layoutTransition (AnimationStyle)',
      'MzSliverChildDelegate (stable instance)',
      'shouldRelayout',
    ],
    controls: [
      ControlSection(
        title: 'Layout',
        children: [
          ChoiceControl<SwapLayout>(
            label: 'Current layout',
            values: SwapLayout.values,
            value: _layout,
            labelOf: (l) => l.label,
            onChanged: (l) => setState(() => _layout = l),
          ),
          ButtonsControl(
            children: [
              FilledButton.tonal(
                onPressed: () => setState(
                  () => _layout = SwapLayout
                      .values[(_layout.index + 1) % SwapLayout.values.length],
                ),
                child: const Text('Next layout'),
              ),
            ],
          ),
        ],
      ),
      ControlSection(
        title: 'Transition',
        children: [
          SwitchControl(
            label: 'Animate',
            value: _animate,
            onChanged: (v) => setState(() => _animate = v),
          ),
          SliderControl(
            label: 'Duration (ms)',
            value: _durationMs,
            min: 100,
            max: 1500,
            divisions: 14,
            onChanged: (v) => setState(() => _durationMs = v),
          ),
          ChoiceControl<String>(
            label: 'Curve',
            values: transitionCurves.keys.toList(),
            value: _curve,
            onChanged: (c) => setState(() => _curve = c),
          ),
        ],
      ),
      ControlSection(
        title: 'Row builds',
        children: [
          ListenableBuilder(
            listenable: _builds,
            builder: (context, _) => Column(
              children: [
                ReadoutControl(label: 'Total', value: '${_builds.total}'),
                ReadoutControl(
                  label: 'Most builds of one row',
                  value: '${_builds.maxPerKey}',
                ),
              ],
            ),
          ),
          ButtonsControl(
            children: [
              OutlinedButton(
                onPressed: _builds.reset,
                child: const Text('Reset counter'),
              ),
            ],
          ),
        ],
      ),
    ],
    child: CustomScrollView(
      slivers: [
        MzSliver(
          delegate: _data,
          layout: _layoutFor(_layout),
          layoutTransition: AnimationStyle(
            duration: _animate
                ? Duration(milliseconds: _durationMs.round())
                : null,
            curve: transitionCurves[_curve],
          ),
        ),
      ],
    ),
  );
}

/// A cell that fits lists, grids and masonry, and records its builds.
class SwapCell extends StatelessWidget {
  /// Creates a cell for [person].
  const SwapCell({super.key, required this.person, required this.counter});

  /// The record shown.
  final Person person;

  /// Receives one record per build.
  final BuildCounter counter;

  @override
  Widget build(BuildContext context) {
    counter.record('p${person.id}');
    final palette = GalleryPalette.of(context);
    final theme = Theme.of(context);
    return SizedBox(
      height: 56.0 + (person.id % 4) * 20,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.tile(person.id),
          borderRadius: BorderRadius.circular(palette.cornerRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: ClipOverflow(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge,
                ),
                Text(
                  person.company,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
