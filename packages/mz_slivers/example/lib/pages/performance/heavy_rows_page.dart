import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/keyed_rows.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

const double _heavyRowExtent = 56;

/// How new rows are paced.
enum MountPacing {
  /// Every visible row mounts in the frame it appears.
  immediate('Immediate'),

  /// `progressiveMounting: true` (optionally with `mountTimeBudget`).
  progressive('progressiveMounting'),

  /// `chunkedMountBudget` (optionally with `mountTimeBudget`).
  chunked('chunkedMountBudget');

  const MountPacing(this.label);

  /// Display text.
  final String label;
}

/// Groups of heavy rows (a checkbox and three text fields each). Expanding
/// or collapsing everything, or swapping list and grid, changes many
/// visible rows at once: compare the mount pacing options, with a
/// skeleton placeholder or none.
class HeavyRowsPage extends StatefulWidget {
  /// Creates the page.
  const HeavyRowsPage({super.key});

  @override
  State<HeavyRowsPage> createState() => _HeavyRowsPageState();
}

class _HeavyRowsPageState extends State<HeavyRowsPage> {
  static const _rowsPerGroup = 30;

  List<bool> _expanded = [];
  MountPacing _pacing = MountPacing.progressive;
  bool _skeleton = true;
  bool _grid = false;
  bool _animate = true;
  bool _timeBudget = false;
  double _budgetMs = 1;
  double _chunk = 8;
  int _version = 0;
  int _count = -1;
  List<int?> _items = [];
  final _scroll = ScrollController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount;
    if (count != _count) {
      _count = count;
      _expanded = List.filled(
        (count / _rowsPerGroup).ceil().clamp(1, 1000),
        true,
      );
      _project();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// One item per group header (null row) and per row of open groups.
  void _project() {
    _items = [
      for (var g = 0; g < _expanded.length; g++) ...[
        null,
        if (_expanded[g])
          for (var r = 0; r < _rowsPerGroup; r++) g * _rowsPerGroup + r,
      ],
    ];
    _version++;
  }

  void _setAll(bool expanded) => setState(() {
    _expanded.fillRange(0, _expanded.length, expanded);
    _project();
  });

  int _groupAt(int item) {
    var g = -1;
    for (var i = 0; i <= item; i++) {
      if (_items[i] == null) g++;
    }
    return g;
  }

  Duration? get _budget =>
      _timeBudget ? Duration(microseconds: (_budgetMs * 1000).round()) : null;

  @override
  Widget build(BuildContext context) {
    final data = keyedRows(
      itemCount: _items.length,
      keyAt: (i) => switch (_items[i]) {
        final row? => 'row$row',
        null => 'group${_groupAt(i)}',
      },
      itemExtent: _heavyRowExtent,
      dataVersion: _version,
      itemBuilder: (context, i) => switch (_items[i]) {
        final row? => HeavyRow(row: row),
        null => _HeavyGroupHeader(
          group: _groupAt(i),
          onTap: () => setState(() {
            final g = _groupAt(i);
            _expanded[g] = !_expanded[g];
            _project();
          }),
        ),
      },
    );
    return DemoPage(
      title: 'Heavy rows & mount pacing',
      description:
          'Each row holds a checkbox and three text fields. When many appear '
          'at once (expand all, list ↔ grid), progressiveMounting or '
          'chunkedMountBudget mount a few per frame within a measured time '
          'budget, visible rows first, behind skeleton placeholders.',
      tryThis: const [
        'Collapse all, then Expand all in each mode',
        'swap Grid / List',
        'drag the scrollbar thumb fast (placeholders while flinging)',
      ],
      apis: const [
        'progressiveMounting',
        'chunkedMountBudget',
        'mountTimeBudget',
        'MzMountPacing.placeholderBuilder',
        'layoutTransition',
      ],
      controls: [
        ControlSection(
          title: 'Pacing',
          children: [
            ChoiceControl<MountPacing>(
              label: 'Mounting',
              values: MountPacing.values,
              value: _pacing,
              labelOf: (p) => p.label,
              onChanged: (p) => setState(() => _pacing = p),
            ),
            if (_pacing == MountPacing.chunked)
              SliderControl(
                label: 'chunkedMountBudget (rows/frame)',
                value: _chunk,
                min: 1,
                max: 40,
                divisions: 39,
                onChanged: (v) => setState(() => _chunk = v),
              ),
            SwitchControl(
              label: 'mountTimeBudget',
              value: _timeBudget,
              onChanged: _pacing == MountPacing.immediate
                  ? null
                  : (v) => setState(() => _timeBudget = v),
            ),
            if (_timeBudget)
              SliderControl(
                label: 'Budget (ms)',
                value: _budgetMs,
                min: 0.25,
                max: 8,
                divisions: 31,
                format: (v) => v.toStringAsFixed(2),
                onChanged: (v) => setState(() => _budgetMs = v),
              ),
            SwitchControl(
              label: 'Skeleton placeholder',
              value: _skeleton,
              onChanged: (v) => setState(() => _skeleton = v),
            ),
            SwitchControl(
              label: 'Animate layout swap',
              value: _animate,
              onChanged: (v) => setState(() => _animate = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Bulk changes',
          children: [
            ButtonsControl(
              children: [
                TextButton(
                  onPressed: () => _setAll(true),
                  child: const Text('Expand all'),
                ),
                TextButton(
                  onPressed: () => _setAll(false),
                  child: const Text('Collapse all'),
                ),
                TextButton(
                  onPressed: () => setState(() => _grid = !_grid),
                  child: Text(_grid ? 'List' : 'Grid'),
                ),
              ],
            ),
            ReadoutControl(label: 'Items', value: '${_items.length}'),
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
              // A new key resets the list when the pacing changes.
              key: ValueKey((_pacing, _chunk.round())),
              pacing: MzMountPacing(
                progressiveMounting: _pacing == MountPacing.progressive,
                chunkedMountBudget: _pacing == MountPacing.chunked
                    ? _chunk.round()
                    : null,
                mountTimeBudget: _budget,
                placeholderBuilder: _skeleton
                    ? (context, i) => const RowSkeleton(height: _heavyRowExtent)
                    : null,
              ),
              layoutTransition: AnimationStyle(
                duration: _animate ? const Duration(milliseconds: 300) : null,
              ),
              delegate: data,
              layout: _grid
                  ? const MzGridLayout(
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 640,
                        mainAxisExtent: _heavyRowExtent,
                      ),
                    )
                  : const MzListLayout(),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeavyGroupHeader extends StatelessWidget {
  const _HeavyGroupHeader({required this.group, required this.onTap});

  final int group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = GalleryPalette.of(context);
    return Material(
      color: palette.headerBackground(3),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'Group $group',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: palette.headerForeground(3),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row with a checkbox and three text fields: expensive to mount.
class HeavyRow extends StatefulWidget {
  /// Creates row [row].
  const HeavyRow({super.key, required this.row});

  /// Row number, shown as `Row n`.
  final int row;

  @override
  State<HeavyRow> createState() => _HeavyRowState();
}

class _HeavyRowState extends State<HeavyRow> {
  var _checked = false;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(
      children: [
        Checkbox(
          value: _checked,
          onChanged: (v) => setState(() => _checked = v!),
          semanticLabel: 'Select row ${widget.row}',
        ),
        // Scales with the text so larger text neither wraps nor clips.
        SizedBox(
          width: MediaQuery.textScalerOf(context).scale(72),
          child: Text('Row ${widget.row}', maxLines: 1, softWrap: false),
        ),
        for (final hint in const ['Name', 'Amount', 'Note'])
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TextField(
                decoration: InputDecoration(isDense: true, hintText: hint),
              ),
            ),
          ),
      ],
    ),
  );
}
