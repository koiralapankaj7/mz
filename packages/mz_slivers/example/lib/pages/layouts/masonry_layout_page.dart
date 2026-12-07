import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/keyed_rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// A staggered grid of measured tiles (`MzMasonryLayout`), with drag
/// reorder that reflows the grid around the dragged tile.
class MasonryLayoutPage extends StatefulWidget {
  /// Creates the page.
  const MasonryLayoutPage({super.key});

  @override
  State<MasonryLayoutPage> createState() => _MasonryLayoutPageState();
}

class _MasonryLayoutPageState extends State<MasonryLayoutPage> {
  /// Tile numbers in display order; negative entries are headers.
  List<int> _order = [];
  int _count = -1;
  int _version = 0;
  bool _autoColumns = true;
  double _columns = 3;
  double _spacing = 8;
  double _estimate = 140;
  double _padding = 8;
  bool _headers = false;
  bool _reorder = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount;
    if (count != _count) {
      _count = count;
      _order = [for (var i = 0; i < count; i++) i];
      _setHeaders(_headers);
    }
  }

  /// Puts a full-width pinned header before every 24 tiles, or removes
  /// the headers.
  void _setHeaders(bool on) {
    _headers = on;
    final tiles = _order.where((n) => n >= 0).toList();
    _order = [
      for (var i = 0; i < tiles.length; i++) ...[
        if (on && i % 24 == 0) -(i ~/ 24) - 1,
        tiles[i],
      ],
    ];
    _version++;
  }

  bool _isHeader(int item) => _order[item] < 0;

  /// Tiles keep their state across shuffles: keyed by number.
  MzSliverChildDelegate get _data => keyedRows(
    itemCount: _order.length,
    keyAt: (i) => _order[i],
    itemKindBuilder: (i) => _isHeader(i)
        ? const MzSliverItemKind.header(level: 0)
        : MzSliverItemKind.item,
    dataVersion: _version,
    itemBuilder: (context, i) => _isHeader(i)
        ? _MasonryHeader(label: 'Section ${-_order[i]}')
        : MasonryTile(number: _order[i]),
  );

  /// Columns at most 180 wide (as many as fit the width), or a fixed
  /// count.
  MzMasonryGridDelegate get _columnsDelegate => _autoColumns
      ? const MzMasonryGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 180,
        )
      : MzMasonryGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: _columns.round(),
        );

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Masonry layout',
    description:
        'MzMasonryLayout places measured tiles in the shortest column; '
        'headers span every column. Drag a tile by its handle (or '
        'long-press it): the following tiles reflow to where they would land.',
    tryThis: const [
      'drag Tile 0 onto Tile 4',
      'change the column count',
      'add pinned headers',
    ],
    apis: const [
      'MzMasonryLayout',
      'MzMasonryGridDelegateWithMaxCrossAxisExtent',
      'MzMasonryGridDelegateWithFixedCrossAxisCount',
      'mainAxisSpacing',
      'crossAxisSpacing',
      'estimatedItemExtent',
      'MzDragHandle',
    ],
    controls: [
      ControlSection(
        title: 'Layout',
        children: [
          SwitchControl(
            label: 'Columns from width',
            value: _autoColumns,
            onChanged: (v) => setState(() => _autoColumns = v),
          ),
          if (!_autoColumns)
            SliderControl(
              label: 'Columns',
              value: _columns,
              min: 1,
              max: 8,
              divisions: 7,
              onChanged: (v) => setState(() => _columns = v),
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
            label: 'Estimated extent',
            value: _estimate,
            min: 40,
            max: 300,
            divisions: 13,
            onChanged: (v) => setState(() => _estimate = v),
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
        title: 'Behaviour',
        children: [
          SwitchControl(
            label: 'Pinned headers',
            value: _headers,
            onChanged: (v) => setState(() => _setHeaders(v)),
          ),
          SwitchControl(
            label: 'Reorder',
            value: _reorder,
            onChanged: (v) => setState(() => _reorder = v),
          ),
          ButtonsControl(
            children: [
              OutlinedButton(
                onPressed: () => setState(() {
                  _order.shuffle();
                  _setHeaders(_headers);
                }),
                child: const Text('Shuffle'),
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
          layout: MzMasonryLayout(
            gridDelegate: _columnsDelegate,
            mainAxisSpacing: _spacing,
            crossAxisSpacing: _spacing,
            estimatedItemExtent: _estimate,
            padding: EdgeInsets.all(_padding),
          ),
          reorder: _reorder
              ? MzReorderConfig(
                  longPressEnabled: true,
                  // Tiles land among tiles, headers among headers: the
                  // list has no kind rule of its own.
                  canDropTo: (drop) => [drop.beforeIndex, drop.afterIndex].any(
                    (i) =>
                        i != null && _isHeader(drop.fromIndex) == _isHeader(i),
                  ),
                  // A tile moves alone; a dragged header moves its
                  // section of tiles.
                  onReorder: (drop) => setState(() {
                    final from = drop.indices.first;
                    final count = drop.count;
                    final moved = _order.sublist(from, from + count);
                    _order
                      ..removeRange(from, from + count)
                      ..insertAll(drop.toIndex, moved);
                    _version++;
                  }),
                )
              : null,
        ),
      ],
    ),
  );
}

/// A masonry tile whose height derives from [number].
class MasonryTile extends StatelessWidget {
  /// Creates tile [number].
  const MasonryTile({super.key, required this.number});

  /// Tile number, shown as `Tile n`.
  final int number;

  @override
  Widget build(BuildContext context) {
    final palette = GalleryPalette.of(context);
    return Container(
      height: 80.0 + (number * 37) % 140,
      decoration: BoxDecoration(
        color: palette.tile(number),
        borderRadius: BorderRadius.circular(palette.cornerRadius),
      ),
      child: Stack(
        children: [
          Center(child: Text('Tile $number')),
          const PositionedDirectional(
            top: 4,
            end: 4,
            child: MzDragHandle(child: Icon(Icons.drag_indicator, size: 18)),
          ),
        ],
      ),
    );
  }
}

class _MasonryHeader extends StatelessWidget {
  const _MasonryHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = GalleryPalette.of(context);
    return ColoredBox(
      color: palette.headerBackground(1),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          label,
          style: TextStyle(color: palette.headerForeground(1)),
        ),
      ),
    );
  }
}
