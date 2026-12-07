import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/pages/reorder/reorder_options.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Two-dimensional layouts the grid reorder page offers.
enum ReorderGridKind {
  /// `MzGridLayout`: cells shift into their neighbours' cells.
  grid('Grid'),

  /// `MzMasonryLayout`: tiles reflow around the hovered position.
  masonry('Masonry');

  const ReorderGridKind(this.label);

  /// Display text.
  final String label;
}

/// Drag reorder in two dimensions: grid cells shift into neighbouring
/// cells, masonry tiles reflow, and a dragged header moves its section.
class ReorderGridPage extends StatefulWidget {
  /// Creates the page.
  const ReorderGridPage({super.key});

  @override
  State<ReorderGridPage> createState() => _ReorderGridPageState();
}

class _ReorderGridPageState extends State<ReorderGridPage> {
  final _log = ValueNotifier<List<String>>([]);
  List<ItemEntry> _entries = [];
  int _count = -1;
  int _version = 0;
  ReorderGridKind _kind = ReorderGridKind.grid;
  bool _sections = true;
  bool _displace = true;
  bool _dragHeaders = true;
  IndicatorKind _indicator = IndicatorKind.automatic;
  MzDragSourceMode _sourceMode = MzDragSourceMode.hidden;
  double _columns = 4;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount.clamp(0, 5000);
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
    _entries = SectionPlan.grouped(
      itemCount: _count,
      levels: _sections ? 1 : 0,
      groupSize: 16,
    ).entries.toList();
    _version++;
  }

  MzSliverChildDelegate get _data {
    return SectionPlan.rowsOf(
      _entries,
      dataVersion: _version,
      itemBuilder: (context, i) => _entries[i].isItem
          ? PersonTile(
              person: _entries[i].person,
              extraHeight: _kind == ReorderGridKind.masonry
                  ? 10.0 + (_entries[i].personId! * 29) % 90
                  : null,
              handle: const MzDragHandle(
                child: Icon(Icons.drag_indicator, size: 18),
              ),
            )
          : buildPlanItem(_entries[i]),
    );
  }

  MzSliverLayout get _layout => switch (_kind) {
    ReorderGridKind.grid => MzGridLayout(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _columns.round(),
        mainAxisExtent: 72,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      padding: const EdgeInsets.all(8),
    ),
    ReorderGridKind.masonry => MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _columns.round(),
      ),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      padding: const EdgeInsets.all(8),
    ),
  };

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Reorder: grid & masonry',
    description:
        'Grid and masonry layouts reorder in two dimensions (rect '
        'containment instead of an axis). In a grid the following cells '
        'shift into the neighbouring cells; masonry reflows every '
        'following tile to where it would land. Long-press works anywhere: '
        'on a section header it moves the whole section.',
    tryThis: const [
      'drag a tile across a section header',
      'long-press a section header and move the section',
      'turn displacement off to see the highlight indicator',
      'switch to masonry and drag a tall tile',
    ],
    apis: const [
      'supportsTwoAxisReorder',
      'MzHighlightDropIndicator',
      'MzGridLayout',
      'MzMasonryLayout',
    ],
    controls: [
      ControlSection(
        title: 'Layout',
        children: [
          ChoiceControl<ReorderGridKind>(
            label: 'Layout',
            values: ReorderGridKind.values,
            value: _kind,
            labelOf: (k) => k.label,
            onChanged: (k) => setState(() {
              _kind = k;
              _version++;
            }),
          ),
          SliderControl(
            label: 'Columns',
            value: _columns,
            min: 2,
            max: 8,
            divisions: 6,
            onChanged: (v) => setState(() => _columns = v),
          ),
          SwitchControl(
            label: 'Sections',
            value: _sections,
            onChanged: (v) => setState(() {
              _sections = v;
              _replan();
            }),
          ),
        ],
      ),
      ControlSection(
        title: 'Drag',
        children: [
          SwitchControl(
            label: 'Drag headers',
            help: 'A header moves its section',
            value: _dragHeaders,
            onChanged: (v) => setState(() => _dragHeaders = v),
          ),
          SwitchControl(
            label: 'displaceDuringDrag',
            value: _displace,
            onChanged: (v) => setState(() => _displace = v),
          ),
          ChoiceControl<IndicatorKind>(
            label: 'dropIndicator',
            values: IndicatorKind.values,
            value: _indicator,
            labelOf: (k) => k.label,
            onChanged: (k) => setState(() => _indicator = k),
          ),
          ChoiceControl<MzDragSourceMode>(
            label: 'dragSourceMode',
            values: MzDragSourceMode.values,
            value: _sourceMode,
            labelOf: (m) => m.name,
            onChanged: (m) => setState(() => _sourceMode = m),
          ),
          EventLogControl(log: _log),
        ],
      ),
    ],
    child: CustomScrollView(
      slivers: [
        MzSliver(
          delegate: _data,
          layout: _layout,
          reorder: MzReorderConfig(
            longPressEnabled: true,
            canDrag: (i) => _dragHeaders || _entries[i].isItem,
            motion: MzReorderMotion(displaceDuringDrag: _displace),
            proxyDecorator: (child, index, animation) {
              final radius = _entries[index].isItem
                  ? BorderRadius.circular(
                      GalleryPalette.of(context).cornerRadius,
                    )
                  : null;
              return MzProxyDecorators.elevatedWith(borderRadius: radius)(
                child,
                index,
                animation,
              );
            },
            dropIndicator: indicatorFor(
              _indicator,
              Theme.of(context).colorScheme,
            ),
            dragSourceMode: _sourceMode,
            // Cells land among cells, headers among headers: the list
            // has no kind rule of its own.
            canDropTo: (drop) => [drop.beforeIndex, drop.afterIndex].any(
              (i) =>
                  i != null &&
                  _entries[drop.fromIndex].isItem == _entries[i].isItem,
            ),
            // A cell moves alone; a dragged header moves its section.
            onReorder: (drop) => setState(() {
              final from = drop.indices.first;
              SectionPlan.moveSection(_entries, from, drop.count, drop.toIndex);
              _version++;
              logEvent(
                _log,
                'onReorder($from, count ${drop.count}, to ${drop.toIndex})',
              );
            }),
          ),
        ),
      ],
    ),
  );
}
