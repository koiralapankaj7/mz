import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/pages/reorder/reorder_options.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Which items may be picked up.
enum DragRule {
  /// Item rows only.
  items('Items only'),

  /// Items and headers (a header moves its section).
  everything('Items and headers'),

  /// Every other item.
  evenItems('Even items only');

  const DragRule(this.label);

  /// Display text.
  final String label;
}

/// Every `MzReorderConfig` option on a sectioned list, the list's
/// `MzSliverState` (through a `GlobalKey`) with live state, and the
/// reorder callbacks.
class ReorderListPage extends StatefulWidget {
  /// Creates the page.
  const ReorderListPage({super.key});

  @override
  State<ReorderListPage> createState() => _ReorderListPageState();
}

class _ReorderListPageState extends State<ReorderListPage> {
  final _log = ValueNotifier<List<String>>([]);
  List<ItemEntry> _entries = [];
  int _count = -1;
  int _version = 0;

  bool _enabled = true;
  HandleKind _handle = HandleKind.handle;
  LongPressMode _longPress = LongPressMode.platform;
  MzDragSourceMode _sourceMode = MzDragSourceMode.hidden;
  double _sourceOpacity = 0.4;
  IndicatorKind _indicator = IndicatorKind.automatic;
  ProxyKind _proxy = ProxyKind.elevated;
  bool _displace = true;
  double _displaceMs = 200;
  double _pickupMs = 250;
  double _autoScroll = 50;
  bool _strictTypes = true;
  bool _moveSections = true;
  DragRule _dragRule = DragRule.everything;
  bool _sameSection = false;
  bool _announce = true;
  bool _boundary = false;
  final _list = GlobalKey<MzSliverState>();

  /// Bumped by each drag callback, so the state readout rebuilds.
  final _dragTick = ValueNotifier<int>(0);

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

  @override
  void dispose() {
    _dragTick.dispose();
    _log.dispose();
    super.dispose();
  }

  /// Sections follow position: a row belongs to the nearest header above.
  String? _sectionOf(int index) {
    for (var i = index; i >= 0; i--) {
      if (_entries[i].kind.isHeader) {
        return i == index ? null : _entries[i].id;
      }
    }
    return null;
  }

  MzSliverChildDelegate get _data {
    return SectionPlan.rowsOf(
      _entries,
      dataVersion: (_version, _handle),
      itemBuilder: _buildItem,
    );
  }

  Widget _buildItem(BuildContext context, int i) {
    final entry = _entries[i];
    if (!entry.isItem) {
      return _dragRule == DragRule.everything
          ? withHandle(_handle, GroupHeader(entry: entry))
          : GroupHeader(entry: entry);
    }
    return PersonRow(
      person: entry.person,
      leading: gripFor(_handle),
      // `MzReorderableItemInfo.maybeOf` is a lookup, not a dependency: a
      // const badge would keep showing the index it was first built at.
      trailing: _ItemIndexBadge(key: ValueKey(i)),
    );
  }

  bool _canDrag(int index) => switch (_dragRule) {
    DragRule.items => _entries[index].isItem,
    DragRule.everything => true,
    DragRule.evenItems =>
      _entries[index].isItem && _entries[index].personId!.isEven,
  };

  /// A row moves alone; a dragged header moves its whole group
  /// ([MzReorderDrop.indices]).
  void _onReorder(MzReorderDrop drop) => setState(() {
    final from = drop.indices.first;
    final moved = _entries[from];
    SectionPlan.moveSection(_entries, from, drop.count, drop.toIndex);
    _version++;
    logEvent(
      _log,
      'onReorder($from, count ${drop.count}, to ${drop.toIndex}) ${moved.id}',
    );
  });

  void _moveFirstItem() {
    final list = _list.currentState;
    final from = _entries.indexWhere((e) => e.isItem);
    if (list == null || from < 0) return;
    logEvent(_log, 'moveItem($from, ${from + 2})');
    list.moveItem(from, from + 2);
  }

  MzReorderConfig _config(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The list has no kind rule of its own: the page keeps rows among
    // rows and headers among headers with its own canDropTo, a drop
    // landing next to a row of the dragged one's kind (and section).
    bool nextTo(int from, int? to) =>
        to != null &&
        (!_strictTypes || _entries[from].isItem == _entries[to].isItem) &&
        (!_sameSection || _sectionOf(from) == _sectionOf(to));
    return MzReorderConfig(
      onReorder: _onReorder,
      headerDragMovesSection: _moveSections,
      canDrag: _canDrag,
      canDropTo: _strictTypes || _sameSection
          ? (drop) =>
                nextTo(drop.fromIndex, drop.beforeIndex) ||
                nextTo(drop.fromIndex, drop.afterIndex)
          : null,
      onReorderStart: (i) {
        _dragTick.value++;
        logEvent(_log, 'onReorderStart($i)');
      },
      onReorderUpdate: (_) => _dragTick.value++,
      onReorderEnd: (end) {
        _dragTick.value++;
        logEvent(
          _log,
          'onReorderEnd(${end.fromIndex}'
          '${end.cancelled
              ? ', cancelled'
              : end.dropped
              ? ', dropped'
              : ''})',
        );
      },
      longPressEnabled: _handle == HandleKind.wholeRow
          ? true
          : _longPress.value,
      proxyDecorator: _proxy.decorator,
      dragSourceMode: _sourceMode,
      dragSourceOpacity: _sourceOpacity,
      dropIndicator: indicatorFor(_indicator, scheme),
      motion: MzReorderMotion(
        displaceDuringDrag: _displace,
        displaceAnimationDuration: Duration(milliseconds: _displaceMs.round()),
        pickupAnimationDuration: Duration(milliseconds: _pickupMs.round()),
        autoScrollerVelocityScalar: _autoScroll,
      ),
      dragBoundaryProvider: _boundary ? DragBoundary.forRectMaybeOf : null,
      semanticAnnouncementBuilder: _announce
          ? MzReorderConfig.englishAnnouncements
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = CustomScrollView(
      slivers: [
        MzSliver(
          delegate: _data,
          reorder: _enabled ? _config(context) : null,
          key: _list,
        ),
      ],
    );
    return DemoPage(
      title: 'Reorder: list',
      description:
          'Drag rows by the grip (or long-press, per the options). Indices are '
          'structural: headers count. onReorder receives the moved items and '
          'their final index, and the page performs the move. Dragging a '
          'header moves its whole group: it drags like a row, neighbours '
          'sliding aside, and the drop reports all its items. Every option '
          'repaints at the renderer level; rows do not rebuild during a drag.',
      tryThis: const [
        'drag a row into another section',
        'drag a group header: the whole group moves',
        'ghost source + custom bracket indicator',
        "watch the list's live state while dragging",
        'drag near the edge to auto-scroll',
        'press Escape mid-drag: the row slides back',
      ],
      apis: const [
        'MzReorderConfig',
        'MzReorderMotion',
        'englishAnnouncements',
        'headerDragMovesSection',
        'onReorder',
        'MzSliverState',
        'MzDragHandle',
        'MzDragHandle.longPress',
        'MzProxyDecorators',
        'MzDragSourceMode',
        'MzDropIndicator',
        'MzReorderableItemInfo',
      ],
      controls: [
        ControlSection(
          title: 'Pickup',
          children: [
            SwitchControl(
              label: 'Reorder enabled',
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
            ChoiceControl<HandleKind>(
              label: 'Pickup',
              values: HandleKind.values,
              value: _handle,
              labelOf: (h) => h.label,
              onChanged: (h) => setState(() => _handle = h),
            ),
            ChoiceControl<LongPressMode>(
              label: 'longPressEnabled',
              values: LongPressMode.values,
              value: _longPress,
              labelOf: (m) => m.label,
              onChanged: (m) => setState(() => _longPress = m),
            ),
            ChoiceControl<DragRule>(
              label: 'canDrag',
              values: DragRule.values,
              value: _dragRule,
              labelOf: (r) => r.label,
              onChanged: (r) => setState(() => _dragRule = r),
            ),
            SwitchControl(
              label: 'canDropTo: same section only',
              value: _sameSection,
              onChanged: (v) => setState(() => _sameSection = v),
            ),
            SwitchControl(
              label: 'Kind rule (canDropTo: same kind)',
              value: _strictTypes,
              onChanged: (v) => setState(() => _strictTypes = v),
            ),
            SwitchControl(
              label: 'headerDragMovesSection',
              help: 'Off: a header moves alone',
              value: _moveSections,
              onChanged: (v) => setState(() => _moveSections = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Visuals',
          children: [
            ChoiceControl<MzDragSourceMode>(
              label: 'dragSourceMode',
              values: MzDragSourceMode.values,
              value: _sourceMode,
              labelOf: (m) => m.name,
              onChanged: (m) => setState(() => _sourceMode = m),
            ),
            SliderControl(
              label: 'dragSourceOpacity',
              value: _sourceOpacity,
              min: 0,
              max: 1,
              divisions: 10,
              format: (v) => v.toStringAsFixed(1),
              onChanged: (v) => setState(() => _sourceOpacity = v),
            ),
            ChoiceControl<IndicatorKind>(
              label: 'dropIndicator',
              values: IndicatorKind.values,
              value: _indicator,
              labelOf: (k) => k.label,
              onChanged: (k) => setState(() => _indicator = k),
            ),
            ChoiceControl<ProxyKind>(
              label: 'proxyDecorator',
              values: ProxyKind.values,
              value: _proxy,
              labelOf: (p) => p.label,
              onChanged: (p) => setState(() => _proxy = p),
            ),
            SwitchControl(
              label: 'displaceDuringDrag',
              value: _displace,
              onChanged: (v) => setState(() => _displace = v),
            ),
            SliderControl(
              label: 'displaceAnimationDuration',
              value: _displaceMs,
              min: 0,
              max: 1000,
              divisions: 20,
              onChanged: (v) => setState(() => _displaceMs = v),
            ),
            SliderControl(
              label: 'pickupAnimationDuration',
              value: _pickupMs,
              min: 0,
              max: 1000,
              divisions: 20,
              onChanged: (v) => setState(() => _pickupMs = v),
            ),
            SliderControl(
              label: 'autoScrollerVelocityScalar',
              value: _autoScroll,
              min: 5,
              max: 200,
              divisions: 39,
              onChanged: (v) => setState(() => _autoScroll = v),
            ),
            SwitchControl(
              label: 'dragBoundaryProvider',
              help: 'Keep the proxy inside the list',
              value: _boundary,
              onChanged: (v) => setState(() => _boundary = v),
            ),
            SwitchControl(
              label: 'Semantic announcements',
              help: 'MzReorderConfig.englishAnnouncements',
              value: _announce,
              onChanged: (v) => setState(() => _announce = v),
            ),
          ],
        ),
        ControlSection(
          title: 'List state',
          children: [
            ListenableBuilder(
              listenable: _dragTick,
              builder: (context, _) => _ListState(_list.currentState),
            ),
            ButtonsControl(
              children: [
                OutlinedButton(
                  onPressed: _moveFirstItem,
                  child: const Text('moveItem(first row, +2)'),
                ),
                OutlinedButton(
                  onPressed: () => _list.currentState?.cancelReorder(),
                  child: const Text('cancelReorder'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'Callbacks',
          children: [EventLogControl(log: _log)],
        ),
      ],
      child: _boundary ? DragBoundary(child: list) : list,
    );
  }
}

/// The drag state the list's [MzSliverState] reports, null before the
/// list mounts.
class _ListState extends StatelessWidget {
  const _ListState(this.list);

  final MzSliverState? list;

  @override
  Widget build(BuildContext context) {
    final origin = list?.proxyOrigin;
    final size = list?.sourceItemSize;
    return Column(
      children: [
        ReadoutControl(label: 'mounted', value: '${list != null}'),
        ReadoutControl(label: 'isDragging', value: '${list?.isDragging}'),
        ReadoutControl(label: 'sourceIndex', value: '${list?.sourceIndex}'),
        ReadoutControl(label: 'insertIndex', value: '${list?.insertIndex}'),
        ReadoutControl(label: 'currentTarget', value: '${list?.currentTarget}'),
        ReadoutControl(
          label: 'sourceItemSize',
          value: size == null
              ? 'null'
              : '${size.width.round()}×${size.height.round()}',
        ),
        ReadoutControl(
          label: 'proxyOrigin',
          value: origin == null
              ? 'null'
              : '${origin.dx.round()}, ${origin.dy.round()}',
        ),
        ReadoutControl(
          label: 'scrollDirection · reverse',
          value: '${list?.scrollDirection?.name} · ${list?.reverse}',
        ),
      ],
    );
  }
}

/// Shows the item's structural index from `MzReorderableItemInfo`.
class _ItemIndexBadge extends StatelessWidget {
  const _ItemIndexBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final info = MzReorderableItemInfo.maybeOf(context);
    if (info == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 8),
      child: Text(
        'item ${info.index}',
        style: Theme.of(context).textTheme.labelSmall,
      ),
    );
  }
}
