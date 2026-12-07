import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/pages/layouts/layout_transition_page.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// `MzSliverState.revealIndex` (any item, mounted or not, landing
/// between the pin chains) and `MzSliverState.ensureVisible` (a
/// mounted item by context); both return a future that completes when the
/// item lands.
class RevealPage extends StatefulWidget {
  /// Creates the page.
  const RevealPage({super.key});

  @override
  State<RevealPage> createState() => _RevealPageState();
}

class _RevealPageState extends State<RevealPage> {
  final _list = GlobalKey<MzSliverState>();
  final _log = ValueNotifier<List<String>>([]);
  final Map<int, BuildContext> _mounted = {};
  final _random = math.Random(7);
  SectionPlan _plan = SectionPlan([]);
  late MzSliverChildDelegate _data;
  int _count = -1;
  int _target = 0;
  int? _highlight;
  bool _leastDistance = false;
  double _alignment = 0;
  double _durationMs = 400;
  String _curve = 'easeInOut';
  bool _footers = false;
  bool _grid = false;
  bool _declared = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount;
    if (count != _count) {
      _count = count;
      _replan();
    }
  }

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  void _replan() {
    _plan = SectionPlan.grouped(
      itemCount: _count,
      levels: 2,
      groupSize: 10,
      footers: _footers,
    );
    _target = _target.clamp(0, math.max(0, _plan.length - 1));
    _publish();
  }

  void _publish() {
    final highlight = _highlight;
    final grid = _grid;
    final declared = _declared;
    _data = _plan.toData(
      // Declared extents are structure: a new version re-indexes them.
      dataVersion: (_plan, declared),
      extentAt: (i) => declared && _plan[i].isItem ? kPersonRowExtent : null,
      revisionAt: (i) => (i == highlight, grid, declared),
      itemBuilder: (context, i) => _MountedProbe(
        index: i,
        registry: _mounted,
        child: _item(i, highlighted: i == highlight),
      ),
    );
  }

  Widget _item(int i, {required bool highlighted}) {
    final entry = _plan[i];
    final child = entry.isItem && _grid
        ? PersonTile(person: entry.person)
        : buildPlanItem(entry, showBio: !_declared);
    if (!highlighted) return child;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.all(
          color: Theme.of(context).colorScheme.error,
          width: 3,
        ),
      ),
      child: child,
    );
  }

  Duration get _duration => Duration(milliseconds: _durationMs.round());

  Future<void> _reveal(int index) async {
    final landed = _list.currentState!.revealIndex(
      index,
      duration: _duration,
      curve: transitionCurves[_curve]!,
      alignment: _leastDistance ? null : _alignment,
    );
    setState(() {
      _target = index;
      _highlight = index;
      _publish();
    });
    logEvent(_log, 'revealIndex($index)');
    await landed;
    logEvent(_log, 'revealIndex($index) done');
  }

  Future<void> _ensureVisible() async {
    final context = _mounted[_target];
    if (context == null || !context.mounted) {
      logEvent(_log, 'item $_target is not mounted: use revealIndex');
      return;
    }
    final target = _target;
    logEvent(_log, 'ensureVisible(item $target)');
    await MzSliver.of(context).ensureVisible(
      context,
      duration: _duration,
      curve: transitionCurves[_curve]!,
    );
    logEvent(_log, 'ensureVisible(item $target) done');
  }

  @override
  Widget build(BuildContext context) {
    final last = math.max(0, _plan.length - 1);
    return DemoPage(
      title: 'Reveal & scroll to item',
      description:
          'revealIndex scrolls any item into the unobstructed band between '
          'the pinned header chain and pinned footers, whether or not it is '
          'mounted. alignment 0 puts it just below the headers, 0.5 centres '
          'it, null scrolls the least distance. ensureVisible does the same '
          'for the context of a mounted widget.',
      tryThis: const [
        'reveal the last item',
        'reveal a row inside a deep section with alignment 0',
        'least distance from above and below',
        'ensureVisible on a mounted row, then scroll it half away',
      ],
      apis: const [
        'MzSliverState.revealIndex',
        'alignment',
        'duration',
        'curve',
        'MzSliverState.ensureVisible',
      ],
      controls: [
        ControlSection(
          title: 'Target',
          children: [
            SliderControl(
              label: 'Item index',
              value: _target.toDouble(),
              min: 0,
              max: math.max(1, last).toDouble(),
              onChanged: (v) => setState(() => _target = v.round()),
            ),
            ButtonsControl(
              children: [
                FilledButton(
                  onPressed: _plan.length == 0 ? null : () => _reveal(_target),
                  child: Text('Reveal item $_target'),
                ),
                OutlinedButton(
                  onPressed: _plan.length == 0 ? null : () => _reveal(0),
                  child: const Text('First'),
                ),
                OutlinedButton(
                  onPressed: _plan.length == 0
                      ? null
                      : () => _reveal(last ~/ 2),
                  child: const Text('Middle'),
                ),
                OutlinedButton(
                  onPressed: _plan.length == 0 ? null : () => _reveal(last),
                  child: const Text('Last'),
                ),
                OutlinedButton(
                  onPressed: _plan.length == 0
                      ? null
                      : () => _reveal(_random.nextInt(last + 1)),
                  child: const Text('Random'),
                ),
                OutlinedButton(
                  onPressed: _ensureVisible,
                  child: const Text('ensureVisible(target)'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'Placement',
          children: [
            SwitchControl(
              label: 'Least distance',
              help: 'alignment: null',
              value: _leastDistance,
              onChanged: (v) => setState(() => _leastDistance = v),
            ),
            SliderControl(
              label: 'Alignment',
              value: _alignment,
              min: 0,
              max: 1,
              divisions: 10,
              format: (v) => v.toStringAsFixed(1),
              onChanged: (v) => setState(() => _alignment = v),
            ),
            SliderControl(
              label: 'Duration (ms, 0 jumps)',
              value: _durationMs,
              min: 0,
              max: 2000,
              divisions: 20,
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
          title: 'List',
          children: [
            SwitchControl(
              label: 'Pinned footers',
              value: _footers,
              onChanged: (v) => setState(() {
                _footers = v;
                _replan();
              }),
            ),
            SwitchControl(
              label: 'Declared row extents',
              help: 'Off: rows show bios and are measured',
              value: _declared,
              onChanged: (v) => setState(() {
                _declared = v;
                _publish();
              }),
            ),
            SwitchControl(
              label: 'Grid items',
              value: _grid,
              onChanged: (v) => setState(() {
                _grid = v;
                _publish();
              }),
            ),
            EventLogControl(log: _log, lines: 4),
          ],
        ),
      ],
      child: CustomScrollView(
        slivers: [
          MzSliver(
            key: _list,
            delegate: _data,
            layout: _grid
                ? const MzGridLayout(
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220,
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
}

/// Records its context while mounted, so the page can call
/// `ensureVisible` on mounted items.
class _MountedProbe extends StatefulWidget {
  const _MountedProbe({
    required this.index,
    required this.registry,
    required this.child,
  });

  final int index;
  final Map<int, BuildContext> registry;
  final Widget child;

  @override
  State<_MountedProbe> createState() => _MountedProbeState();
}

class _MountedProbeState extends State<_MountedProbe> {
  @override
  void initState() {
    super.initState();
    widget.registry[widget.index] = context;
  }

  @override
  void didUpdateWidget(_MountedProbe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index &&
        identical(widget.registry[oldWidget.index], context)) {
      widget.registry.remove(oldWidget.index);
    }
    widget.registry[widget.index] = context;
  }

  @override
  void dispose() {
    if (identical(widget.registry[widget.index], context)) {
      widget.registry.remove(widget.index);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
