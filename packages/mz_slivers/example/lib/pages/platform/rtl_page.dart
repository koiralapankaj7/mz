import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Directions the page can force.
enum DirectionChoice {
  /// Follow the toolbar.
  inherit('Inherit'),

  /// Left to right.
  ltr('LTR'),

  /// Right to left.
  rtl('RTL');

  const DirectionChoice(this.label);

  /// Display text.
  final String label;
}

/// Layouts shown mirrored.
enum RtlLayout {
  /// List with an asymmetric divider.
  list('List'),

  /// Grid filling from the start edge.
  grid('Grid'),

  /// Masonry columns from the start edge.
  masonry('Masonry');

  const RtlLayout(this.label);

  /// Display text.
  final String label;
}

/// Right-to-left: grids and masonry fill from the start edge, divider
/// indents are logical, handles and pinned headers mirror.
class RtlPage extends StatefulWidget {
  /// Creates the page.
  const RtlPage({super.key});

  @override
  State<RtlPage> createState() => _RtlPageState();
}

class _RtlPageState extends State<RtlPage> {
  DirectionChoice _direction = DirectionChoice.rtl;
  RtlLayout _layout = RtlLayout.list;
  List<ItemEntry> _entries = [];
  int _count = -1;
  int _version = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount.clamp(0, 5000);
    if (count != _count) {
      _count = count;
      _entries = SectionPlan.grouped(itemCount: count).entries.toList();
      _version++;
    }
  }

  MzSliverLayout get _sliverLayout => switch (_layout) {
    RtlLayout.list => MzListLayout(
      divider: MzSliverDivider(
        color: GalleryPalette.of(context).divider,
        indent: 54,
        endIndent: 8,
      ),
    ),
    RtlLayout.grid => const MzGridLayout(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisExtent: 64,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
      ),
      // Layout padding is EdgeInsets (physical): 24 stays on the left.
      padding: EdgeInsets.only(left: 24, right: 6, top: 6),
    ),
    RtlLayout.masonry => const MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
      ),
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      padding: EdgeInsets.all(6),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final inherited = Directionality.of(context);
    final direction = switch (_direction) {
      DirectionChoice.inherit => inherited,
      DirectionChoice.ltr => TextDirection.ltr,
      DirectionChoice.rtl => TextDirection.rtl,
    };
    final data = SectionPlan.rowsOf(
      _entries,
      dataVersion: (_version, _layout),
      itemBuilder: (context, i) {
        final entry = _entries[i];
        if (!entry.isItem) return buildPlanItem(entry);
        const grip = MzDragHandle(child: Icon(Icons.drag_indicator, size: 18));
        return switch (_layout) {
          RtlLayout.list => PersonRow(person: entry.person, leading: grip),
          RtlLayout.grid => PersonTile(person: entry.person, handle: grip),
          RtlLayout.masonry => PersonTile(
            person: entry.person,
            handle: grip,
            extraHeight: (entry.personId! * 23) % 70.0,
          ),
        };
      },
    );
    return DemoPage(
      title: 'Right-to-left',
      description:
          'The sliver mirrors in right-to-left: grid and masonry columns '
          'start at the right, divider indent and endIndent are logical, '
          'and handles and pinned headers follow the text direction. Layout '
          'padding is physical EdgeInsets (the grid keeps 24 px on the '
          'left). The toolbar flips the whole gallery; this page can force '
          'either way.',
      tryThis: const [
        'compare LTR and RTL in each layout',
        'drag a tile in RTL',
      ],
      apis: const [
        'Directionality',
        'MzSliverDivider.indent',
        'MzGridLayout',
        'MzMasonryLayout',
      ],
      controls: [
        ControlSection(
          title: 'Direction',
          children: [
            ChoiceControl<DirectionChoice>(
              label: 'Direction',
              values: DirectionChoice.values,
              value: _direction,
              labelOf: (d) => d.label,
              onChanged: (d) => setState(() => _direction = d),
            ),
            ChoiceControl<RtlLayout>(
              label: 'Layout',
              values: RtlLayout.values,
              value: _layout,
              labelOf: (l) => l.label,
              onChanged: (l) => setState(() => _layout = l),
            ),
            ReadoutControl(label: 'Effective', value: direction.name),
          ],
        ),
      ],
      child: Directionality(
        textDirection: direction,
        child: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: data,
              layout: _sliverLayout,
              reorder: MzReorderConfig(
                canDrag: (i) => _entries[i].isItem,
                proxyDecorator: (child, index, animation) {
                  final radius =
                      _layout != RtlLayout.list && _entries[index].isItem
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
                // Rows land among rows: the list has no kind rule of its
                // own.
                canDropTo: (drop) => [
                  drop.beforeIndex,
                  drop.afterIndex,
                ].any((i) => i != null && _entries[i].isItem),
                onReorder: (drop) => setState(() {
                  _entries.insert(
                    drop.toIndex,
                    _entries.removeAt(drop.fromIndex),
                  );
                  SectionPlan.recountPositional(_entries);
                  _version++;
                }),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
