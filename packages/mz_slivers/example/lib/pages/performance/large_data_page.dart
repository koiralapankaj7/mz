import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:mz_sliver_example/data/people.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

const double _stressRowExtent = 40;

/// Positional structure of the stress list: optional headers every
/// [groupSize] rows, every id and index computed, nothing stored.
class StressStructure {
  /// Creates the structure for [rows] rows.
  const StressStructure({
    required this.rows,
    required this.grouped,
    this.groupSize = 100,
  });

  /// Person rows.
  final int rows;

  /// Whether a pinned header opens every group.
  final bool grouped;

  /// Rows per group.
  final int groupSize;

  int get _stride => groupSize + 1;

  /// Total items, headers included.
  int get itemCount => grouped ? rows + (rows / groupSize).ceil() : rows;

  /// Whether [item] is a header.
  bool isHeader(int item) => grouped && item % _stride == 0;

  /// The person id at [item] (not a header).
  int personAt(int item) =>
      grouped ? (item ~/ _stride) * groupSize + item % _stride - 1 : item;

  /// Group number of [item].
  int groupOf(int item) => grouped ? item ~/ _stride : 0;

  /// Item id: the value of the row widget's key.
  String idAt(int item) =>
      isHeader(item) ? 'h${groupOf(item)}' : 'p${personAt(item)}';

  /// Item index of [id], or null.
  int? indexOf(String id) {
    final n = int.tryParse(id.substring(1));
    if (n == null) return null;
    if (id.startsWith('h')) return grouped ? n * _stride : null;
    return grouped ? (n ~/ groupSize) * _stride + n % groupSize + 1 : n;
  }

  /// The section start of [item]: its group's header, -1 for a header or
  /// in an ungrouped list.
  int sectionOf(int item) =>
      !grouped || isHeader(item) ? -1 : item - item % _stride;
}

/// What fills rows that are not built yet while scrolling jumps.
enum StandIn {
  /// Nothing: blank until the rows fill in.
  none('Blank'),

  /// `MzSliver.skeleton`: bars painted by the sliver.
  skeleton('Painted skeleton'),

  /// `MzMountPacing.placeholderBuilder`: a light widget per
  /// row.
  placeholder('Placeholder widget');

  const StandIn(this.label);

  /// Display text.
  final String label;
}

/// 100k-row stress test: compiled runs, `findChildIndexCallback`,
/// placeholders while
/// the scrollbar thumb is dragged, and the per-item wrapper flags.
class LargeDataPage extends StatefulWidget {
  /// Creates the page.
  const LargeDataPage({super.key});

  @override
  State<LargeDataPage> createState() => _LargeDataPageState();
}

class _LargeDataPageState extends State<LargeDataPage> {
  final _list = GlobalKey<MzSliverState>();
  final _scroll = ScrollController();
  final _random = math.Random(3);
  int _rows = -1;
  bool _grouped = true;
  bool _lazy = true;
  StandIn _standIn = StandIn.placeholder;
  bool _progressive = false;
  bool _keepAlives = false;
  bool _repaintBoundaries = true;
  bool _semanticIndexes = true;
  final _frameTime = ValueNotifier<String>('-');
  late StressStructure _structure;
  late MzSliverChildDelegate _data;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = GalleryScope.of(context);
    if (!_choices(settings).contains(_rows)) {
      _rows = settings.stressCount;
      _rebuild();
    }
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _frameTime.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<int> _choices(GallerySettings settings) =>
      {...GallerySettings.stressCounts, settings.stressCount}.toList()..sort();

  void _onTimings(List<FrameTiming> timings) {
    if (!mounted || timings.isEmpty) return;
    final worst = timings
        .map((t) => t.totalSpan.inMicroseconds)
        .reduce(math.max);
    _frameTime.value = '${(worst / 1000).toStringAsFixed(1)} ms';
  }

  void _rebuild() {
    _structure = StressStructure(rows: _rows, grouped: _grouped);
    final structure = _structure;
    // Rows are keyed by id; the structure finds an id's index in O(1), so
    // no map of 100k keys is built.
    _data = MzSliverChildBuilderDelegate(
      childCount: structure.itemCount,
      itemKindBuilder: structure.grouped
          ? (i) => structure.isHeader(i)
                ? const MzSliverItemKind.header(level: 0)
                : MzSliverItemKind.item
          : null,
      itemExtentBuilder: (i) => structure.isHeader(i) ? null : _stressRowExtent,
      findChildIndexCallback: (key) =>
          key is ValueKey<String> ? structure.indexOf(key.value) : null,
      // With the section starts, the list reads the rows it shows;
      // without, it reads every row once.
      itemSectionBuilder: _lazy ? structure.sectionOf : null,
      dataVersion: (structure.rows, structure.grouped, _standIn),
      builder: (context, i) => KeyedSubtree(
        key: ValueKey<String>(structure.idAt(i)),
        child: structure.isHeader(i)
            ? _StressHeader(group: structure.groupOf(i), size: 100)
            : StressRow(person: People.at(structure.personAt(i))),
      ),
    );
  }

  void _change(VoidCallback change) => setState(() {
    change();
    _rebuild();
  });

  void _jump(int item) => _list.currentState!.revealIndex(item, alignment: 0);

  @override
  Widget build(BuildContext context) {
    final settings = GalleryScope.of(context);
    final last = math.max(0, _structure.itemCount - 1);
    return DemoPage(
      title: 'Large data (100k)',
      description:
          'Only mounted rows build at any count. Structure is compiled once '
          'from runs (headers every 100 rows) and keys resolve through '
          'findChildIndexCallback without a map. Drag the scrollbar thumb: '
          'while scrolling jumps past the window only placeholders build, '
          'and real rows promote once '
          'it settles. The stand-in is a placeholder widget, bars the sliver '
          'paints itself (skeleton), or nothing.',
      tryThis: const [
        'drag the scrollbar thumb top to bottom',
        'jump to random items',
        'turn off the lazy reads and switch sizes',
      ],
      apis: const [
        'itemSectionBuilder',
        'findChildIndexCallback',
        'MzMountPacing.placeholderBuilder',
        'MzSliver.skeleton',
        'addAutomaticKeepAlives',
        'addRepaintBoundaries',
        'addSemanticIndexes',
      ],
      controls: [
        ControlSection(
          title: 'Size',
          children: [
            ChoiceControl<int>(
              label: 'Rows',
              values: _choices(settings),
              value: _rows,
              onChanged: (n) => _change(() => _rows = n),
            ),
            SwitchControl(
              label: 'Pinned group headers',
              value: _grouped,
              onChanged: (v) => _change(() => _grouped = v),
            ),
            SwitchControl(
              label: 'Lazy reads (itemSectionBuilder)',
              value: _lazy,
              onChanged: (v) => _change(() => _lazy = v),
            ),
            ReadoutControl(label: 'Items', value: '${_structure.itemCount}'),
            ValueListenableBuilder<String>(
              valueListenable: _frameTime,
              builder: (context, value, _) =>
                  ReadoutControl(label: 'Worst recent frame', value: value),
            ),
          ],
        ),
        ControlSection(
          title: 'Rows',
          children: [
            ChoiceControl<StandIn>(
              label: 'While flinging',
              values: StandIn.values,
              value: _standIn,
              labelOf: (v) => v.label,
              onChanged: (v) => _change(() => _standIn = v),
            ),
            SwitchControl(
              label: 'progressiveMounting',
              value: _progressive,
              onChanged: (v) => setState(() => _progressive = v),
            ),
            SwitchControl(
              label: 'addAutomaticKeepAlives',
              value: _keepAlives,
              onChanged: (v) => setState(() => _keepAlives = v),
            ),
            SwitchControl(
              label: 'addRepaintBoundaries',
              value: _repaintBoundaries,
              onChanged: (v) => setState(() => _repaintBoundaries = v),
            ),
            SwitchControl(
              label: 'addSemanticIndexes',
              value: _semanticIndexes,
              onChanged: (v) => setState(() => _semanticIndexes = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Jump',
          children: [
            ButtonsControl(
              children: [
                OutlinedButton(
                  onPressed: () => _jump(last ~/ 2),
                  child: const Text('Middle'),
                ),
                OutlinedButton(
                  onPressed: () => _jump(last),
                  child: const Text('Last'),
                ),
                OutlinedButton(
                  onPressed: () => _jump(_random.nextInt(last + 1)),
                  child: const Text('Random'),
                ),
                OutlinedButton(
                  onPressed: () => _jump(0),
                  child: const Text('Top'),
                ),
              ],
            ),
          ],
        ),
      ],
      child: Scrollbar(
        controller: _scroll,
        thumbVisibility: true,
        interactive: true,
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            MzSliver(
              // A new wrapper flag rebuilds the mounted rows' wrappers.
              key: _list,
              delegate: _data,
              skeleton: _standIn == StandIn.skeleton
                  ? MzSliverSkeleton(
                      color: GalleryPalette.of(context).placeholder,
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                      lines: 1,
                      lineExtent: 12,
                    )
                  : null,
              pacing: MzMountPacing(
                progressiveMounting: _progressive,
                placeholderBuilder: _standIn == StandIn.placeholder
                    ? (context, i) =>
                          const RowSkeleton(height: _stressRowExtent)
                    : null,
              ),
              addAutomaticKeepAlives: _keepAlives,
              addRepaintBoundaries: _repaintBoundaries,
              addSemanticIndexes: _semanticIndexes,
            ),
          ],
        ),
      ),
    );
  }
}

/// A light row of text cells.
class StressRow extends StatelessWidget {
  /// Creates a row for [person].
  const StressRow({super.key, required this.person});

  /// The record shown.
  final Person person;

  @override
  Widget build(BuildContext context) {
    // Fixed columns grow with the text scale so 2x amounts do not clip.
    final textScaler = MediaQuery.textScalerOf(context);
    double scaled(double width) => textScaler.scale(width);
    Widget cell(String text, {double? width, bool end = false}) {
      final Widget child = Align(
        alignment: end
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: Text(text, maxLines: 1, softWrap: false),
      );
      return width == null
          ? Expanded(child: child)
          : SizedBox(width: textScaler.scale(width), child: child);
    }

    return ColoredBox(
      color: GalleryPalette.of(context).rowBackground,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Narrow rows drop the middle columns, then the id, rather
            // than overflow; the name keeps at least this much room.
            final room = constraints.maxWidth - scaled(80);
            final showMiddle = room >= scaled(72 + 110 + 90 + 100);
            final showId = room >= scaled(72 + 100);
            return Row(
              children: [
                if (showId) cell('#${person.id}', width: 72),
                cell(person.name),
                if (showMiddle) ...[
                  cell(person.city, width: 110),
                  cell(person.status.label, width: 90),
                ],
                cell(person.amountLabel, width: 100, end: true),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StressHeader extends StatelessWidget {
  const _StressHeader({required this.group, required this.size});

  final int group;
  final int size;

  @override
  Widget build(BuildContext context) {
    final palette = GalleryPalette.of(context);
    return ColoredBox(
      color: palette.headerBackground(1),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          'Rows ${group * size} – ${group * size + size - 1}',
          style: TextStyle(color: palette.headerForeground(1)),
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
  }
}
