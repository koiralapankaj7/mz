import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/keyed_rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

enum _PlaygroundLayout {
  list('List'),
  grid('Grid'),
  masonry('Masonry');

  const _PlaygroundLayout(this.label);
  final String label;
}

enum _PlaygroundDecoration {
  none('None'),
  card('Card'),
  outlined('Outlined'),
  gradient('Gradient');

  const _PlaygroundDecoration(this.label);
  final String label;
}

final class _PlayEntry {
  _PlayEntry({
    required this.id,
    required this.kind,
    required this.title,
    this.subtitle = '',
    this.extraLines = 0,
    this.sectionId,
  });

  final String id;
  final MzSliverItemKind kind;
  final String title;
  final String subtitle;
  final int extraLines;
  final String? sectionId;
}

/// All major `mz_slivers` features combined in one interactive playground:
/// list/grid/masonry layout swap with transition, nested collapsible sticky
/// headers and pinned footers, section decorations (`followsPin`,
/// `followsDrag`), section spacing, dividers, drag-and-drop reordering
/// (single items & sections, drop-into-section), horizontal & reverse scroll,
/// upstream `SliverAppBar`, scroll anchoring, `revealIndex`, focus traversal,
/// keep-alive state, and mount pacing.
class PlaygroundPage extends StatefulWidget {
  /// Creates the playground page.
  const PlaygroundPage({super.key});

  @override
  State<PlaygroundPage> createState() => _PlaygroundPageState();
}

class _PlaygroundPageState extends State<PlaygroundPage> {
  final _scroll = ScrollController();
  final _sliverKey = GlobalKey<MzSliverState>();
  final _log = ValueNotifier<List<String>>([]);

  List<_PlayEntry> _all = [];
  final Set<String> _collapsed = {};
  final Map<String, int> _clicks = {};
  int _clickRevision = 0;
  int _nextId = 1000;
  int _version = 0;
  int _sampleCount = -1;

  _PlaygroundLayout _layout = _PlaygroundLayout.list;
  bool _animateLayout = true;
  bool _horizontal = false;
  bool _reverse = false;
  bool _appBar = true;

  bool _pinHeaders = true;
  bool _pinFooters = true;
  bool _clipRows = true;
  MzPinRelease _pinRelease = MzPinRelease.atEnd;
  _PlaygroundDecoration _decoration = _PlaygroundDecoration.card;
  bool _followsPin = true;
  bool _followsDrag = true;
  bool _spacing = true;
  bool _dividers = true;

  bool _reorder = true;
  bool _displace = true;
  bool _headerMovesSection = true;
  bool _allowDropInto = true;
  MzDragSourceMode _sourceMode = MzDragSourceMode.ghost;

  bool _scrollAnchoring = true;
  bool _mountPacing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final raw = GalleryScope.of(context).sampleCount;
    final count = raw == 0 ? 0 : raw.clamp(12, 200);
    if (count != _sampleCount) {
      _sampleCount = count;
      _buildDataset(count);
    }
  }

  void _buildDataset(int targetItems) {
    if (targetItems == 0) {
      _all = [];
      _collapsed.clear();
      _version++;
      return;
    }
    final entries = <_PlayEntry>[];
    final perSub = (targetItems ~/ 6).clamp(3, 18);
    for (var g = 0; g < 3; g++) {
      final topId = 'top-$g';
      entries.add(
        _PlayEntry(
          id: topId,
          kind: MzSliverItemKind.header(level: 0, pinned: _pinHeaders),
          title: 'Workspace ${g + 1}',
          subtitle: 'Outer section · level 0',
        ),
      );
      for (var s = 0; s < 2; s++) {
        final subId = 'sub-$g-$s';
        entries.add(
          _PlayEntry(
            id: subId,
            kind: MzSliverItemKind.header(level: 1, pinned: _pinHeaders),
            title: 'Sprint ${g + 1}.${s + 1}',
            subtitle: 'Nested section · level 1',
            sectionId: topId,
          ),
        );
        for (var i = 0; i < perSub; i++) {
          final n = g * 2 * perSub + s * perSub + i + 1;
          entries.add(
            _PlayEntry(
              id: 'item-$n',
              kind: MzSliverItemKind.item,
              title: 'Task #$n',
              subtitle: 'Workspace ${g + 1} / Sprint ${g + 1}.${s + 1}',
              extraLines: n % 3,
              sectionId: subId,
            ),
          );
        }
        entries.add(
          _PlayEntry(
            id: 'foot-$g-$s',
            kind: MzSliverItemKind.footer(
              level: 1,
              pinned: _pinHeaders && _pinFooters,
            ),
            title: 'Sprint ${g + 1}.${s + 1} summary',
            subtitle: '$perSub tasks',
            sectionId: subId,
          ),
        );
      }
      entries.add(
        _PlayEntry(
          id: 'top-foot-$g',
          kind: MzSliverItemKind.footer(
            level: 0,
            pinned: _pinHeaders && _pinFooters,
          ),
          title: 'Workspace ${g + 1} total',
          subtitle: '${perSub * 2} tasks',
          sectionId: topId,
        ),
      );
    }
    _all = entries;
    _collapsed.clear();
    _version++;
  }

  List<_PlayEntry> get _visible {
    final out = <_PlayEntry>[];
    int? hiddenLevel;
    for (final e in _all) {
      if (hiddenLevel != null) {
        final level = e.kind.level;
        if (e.kind.isHeader && level != null && level <= hiddenLevel) {
          hiddenLevel = null;
        } else if (e.kind.isFooter && level != null && level < hiddenLevel) {
          hiddenLevel = null;
        } else {
          continue;
        }
      }
      out.add(e);
      if (e.kind.isHeader && _collapsed.contains(e.id)) {
        hiddenLevel = e.kind.level ?? 0;
      }
    }
    return out;
  }

  void _record(String message) {
    final next = [message, ..._log.value];
    if (next.length > 12) next.removeLast();
    _log.value = next;
  }

  void _toggleSection(String id) {
    setState(() {
      if (!_collapsed.remove(id)) _collapsed.add(id);
      _version++;
    });
    _record('${_collapsed.contains(id) ? 'Collapsed' : 'Expanded'} $id');
  }

  void _prependItem() {
    final id = 'item-${_nextId++}';
    setState(() {
      final firstItem = _all.indexWhere((e) => e.kind.isItem);
      final at = firstItem < 0 ? 0 : firstItem;
      _all.insert(
        at,
        _PlayEntry(
          id: id,
          kind: MzSliverItemKind.item,
          title: 'Prepended $id',
          subtitle: 'Inserted above viewport',
          extraLines: 1,
          sectionId: 'sub-0-0',
        ),
      );
      _version++;
    });
    _record('Prepended $id');
  }

  void _removeFirstItem() {
    final at = _all.indexWhere((e) => e.kind.isItem);
    if (at < 0) return;
    final removed = _all[at];
    setState(() {
      _all.removeAt(at);
      _version++;
    });
    _record('Removed ${removed.id}');
  }

  void _handleReorder(MzReorderDrop drop) {
    final shown = _visible;
    if (drop.indices.isEmpty) return;
    final movedIds = <String>{for (final i in drop.indices) shown[i].id};
    // If a collapsed header is dragged as a section, carry its hidden children
    // and footer along in `_all` so they stay attached to their header.
    for (final i in drop.indices) {
      final entry = shown[i];
      if (entry.kind.isHeader && _collapsed.contains(entry.id)) {
        final headerLevel = entry.kind.level ?? 0;
        final start = _all.indexWhere((e) => e.id == entry.id);
        if (start >= 0) {
          for (var k = start + 1; k < _all.length; k++) {
            final child = _all[k];
            final level = child.kind.level;
            if (child.kind.isHeader && level != null && level <= headerLevel) {
              break;
            }
            if (child.kind.isFooter && level != null && level < headerLevel) {
              break;
            }
            movedIds.add(child.id);
          }
        }
      }
    }
    final moved = [
      for (final e in _all)
        if (movedIds.contains(e.id)) e,
    ];
    if (moved.isEmpty) return;

    final intoEntry =
        drop.intoIndex != null &&
            drop.intoIndex! >= 0 &&
            drop.intoIndex! < shown.length
        ? shown[drop.intoIndex!]
        : null;

    final targetIndex = drop.insertIndex.clamp(0, shown.length);
    String? anchorId;
    if (intoEntry == null && targetIndex < shown.length) {
      anchorId = shown[targetIndex].id;
    }

    setState(() {
      _all.removeWhere((e) => movedIds.contains(e.id));
      if (intoEntry != null) {
        final targetPos = _all.indexWhere((e) => e.id == intoEntry.id);
        if (targetPos >= 0) {
          var insertAt = targetPos + 1;
          // Dropping a plain task onto an outer level-0 workspace header puts
          // it at the top of that workspace's first nested sprint when present.
          if (moved.first.kind.isItem &&
              intoEntry.kind.isHeader &&
              (intoEntry.kind.level ?? 0) == 0 &&
              insertAt < _all.length &&
              _all[insertAt].kind.isHeader &&
              (_all[insertAt].kind.level ?? 0) > 0) {
            insertAt++;
          }
          _all.insertAll(insertAt, moved);
        } else {
          _all.addAll(moved);
        }
      } else if (anchorId != null) {
        final at = _all.indexWhere((e) => e.id == anchorId);
        if (at >= 0) {
          _all.insertAll(at, moved);
        } else {
          _all.addAll(moved);
        }
      } else {
        _all.addAll(moved);
      }
      _version++;
    });
    _record(
      intoEntry != null
          ? 'Dropped ${moved.first.title} into ${intoEntry.title}'
          : 'Moved ${moved.length} (${moved.first.title}) -> slot '
                '${drop.insertIndex}',
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _log.dispose();
    super.dispose();
  }

  MzSliverLayout _sliverLayout(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (_layout) {
      _PlaygroundLayout.list => MzListLayout(
        estimatedItemExtent: 68,
        divider: _dividers
            ? MzSliverDivider(
                color: scheme.outlineVariant.withValues(alpha: 0.6),
                indent: 24,
              )
            : null,
      ),
      _PlaygroundLayout.grid => const MzGridLayout(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 240,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          mainAxisExtent: 96,
        ),
      ),
      _PlaygroundLayout.masonry => MzMasonryLayout.extent(
        maxCrossAxisExtent: 240,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        estimatedItemExtent: 84,
      ),
    };
  }

  MzSectionDecoration? _sectionDecoration(BuildContext context) {
    if (_decoration == _PlaygroundDecoration.none) return null;
    final palette = GalleryPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    return MzSectionDecoration.builder((section) {
      final depth = section.depth;
      final tint = depth == 0 ? palette.sectionTint(0) : palette.sectionTint(1);
      final margin = EdgeInsetsDirectional.fromSTEB(
        8.0 + depth * 8.0,
        4,
        8.0 + depth * 8.0,
        4,
      );
      final radius = BorderRadius.circular(12);
      final Decoration dec = switch (_decoration) {
        _PlaygroundDecoration.none => const BoxDecoration(),
        _PlaygroundDecoration.card => BoxDecoration(
          color: Color.alphaBlend(tint, scheme.surfaceContainerLow),
          borderRadius: radius,
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        _PlaygroundDecoration.outlined => BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: scheme.primary.withValues(alpha: 0.45)),
        ),
        _PlaygroundDecoration.gradient => BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: AlignmentDirectional.centerStart,
            end: AlignmentDirectional.centerEnd,
            colors: [
              tint.withValues(alpha: 0.55),
              scheme.surface.withValues(alpha: 0.05),
            ],
          ),
        ),
      };
      return MzSectionDecoration(
        decoration: dec,
        margin: margin,
        followsPin: _followsPin,
        followsDrag: _followsDrag,
      );
    });
  }

  Widget _buildRow(BuildContext context, _PlayEntry entry, int index) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    if (entry.kind.isHeader) {
      final level = entry.kind.level ?? 0;
      final collapsed = _collapsed.contains(entry.id);
      final bg = level == 0
          ? scheme.primaryContainer
          : scheme.secondaryContainer;
      final fg = level == 0
          ? scheme.onPrimaryContainer
          : scheme.onSecondaryContainer;
      final header = Material(
        color: bg,
        child: InkWell(
          onTap: () => _toggleSection(entry.id),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              12.0 + level * 14.0,
              10,
              12,
              10,
            ),
            child: Row(
              children: [
                if (_reorder)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: MzDragHandle(
                      child: Icon(Icons.drag_indicator, size: 18, color: fg),
                    ),
                  ),
                Icon(
                  collapsed ? Icons.chevron_right : Icons.expand_more,
                  size: 18,
                  color: fg,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(color: fg),
                      ),
                      Text(
                        entry.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelSmall?.copyWith(
                          color: fg.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return _horizontal ? SizedBox(width: 180, child: header) : header;
    }
    if (entry.kind.isFooter) {
      final level = entry.kind.level ?? 0;
      final bg = level == 0
          ? scheme.surfaceContainerHighest
          : scheme.surfaceContainerHigh;
      final footer = Material(
        color: bg,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            16.0 + level * 12.0,
            8,
            16.0 + level * 12.0,
            8,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  entry.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(entry.subtitle, style: text.labelSmall),
            ],
          ),
        ),
      );
      return _horizontal ? SizedBox(width: 160, child: footer) : footer;
    }

    final clicks = _clicks[entry.id] ?? 0;
    final body = Material(
      color: _layout == _PlaygroundLayout.list
          ? Colors.transparent
          : scheme.surface,
      borderRadius: _layout == _PlaygroundLayout.list
          ? null
          : BorderRadius.circular(8),
      child: InkWell(
        onTap: () => setState(() {
          _clicks[entry.id] = clicks + 1;
          _clickRevision++;
        }),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            _layout == _PlaygroundLayout.list ? 24 : 10,
            10,
            12,
            10,
          ),
          child: Row(
            children: [
              if (_reorder)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: MzDragHandle(
                    child: Icon(
                      Icons.drag_handle,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      entry.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (_layout != _PlaygroundLayout.grid &&
                        entry.extraLines > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Variable height note ' * entry.extraLines,
                          maxLines: entry.extraLines,
                          overflow: TextOverflow.ellipsis,
                          style: text.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (clicks > 0)
                Chip(
                  label: Text('$clicks'),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ),
      ),
    );
    return _horizontal ? SizedBox(width: 220, child: body) : body;
  }

  @override
  Widget build(BuildContext context) {
    final shown = _visible;
    final scheme = Theme.of(context).colorScheme;
    final effectivePinFooters = _pinHeaders && _pinFooters;
    final delegate = keyedRows<String>(
      itemCount: shown.length,
      dataVersion: (
        _version,
        _layout,
        _horizontal,
        _pinHeaders,
        effectivePinFooters,
        _reorder,
        _clickRevision,
      ),
      keyAt: (i) => shown[i].id,
      itemKindBuilder: (i) {
        final k = shown[i].kind;
        if (k.isHeader) {
          return MzSliverItemKind.header(
            level: k.level ?? 0,
            pinned: _pinHeaders,
          );
        }
        if (k.isFooter) {
          return MzSliverItemKind.footer(
            level: k.level ?? 0,
            pinned: effectivePinFooters,
          );
        }
        return MzSliverItemKind.item;
      },
      itemBuilder: (context, i) => _buildRow(context, shown[i], i),
    );

    return DemoPage(
      title: 'Feature playground',
      description:
          'All major mz_sliver features combined in one interactive screen: '
          'list/grid/masonry layout swaps, nested collapsible pinned headers '
          'and footers, section decorations & spacing, drag-and-drop reorder, '
          'horizontal/reverse scrolling, scroll anchoring, revealIndex, focus '
          'traversal, and mount pacing.',
      tryThis: const [
        'Switch between List, Grid, and Masonry while scrolled down',
        'Collapse a pinned header or drag a task / section across headers',
        'Toggle Horizontal or Reverse with pinned headers and decorations',
        'Prepend items above the viewport with scroll anchoring enabled',
      ],
      apis: const [
        'MzSliver',
        'MzListLayout',
        'MzGridLayout',
        'MzMasonryLayout',
        'MzSliverPinning',
        'MzSectionDecoration',
        'MzSectionSpacing',
        'MzReorderConfig',
        'MzSliverFocus',
        'MzMountPacing',
      ],
      controls: [
        ControlSection(
          title: 'Layout & Axis',
          children: [
            ChoiceControl<_PlaygroundLayout>(
              label: 'Layout',
              values: _PlaygroundLayout.values,
              value: _layout,
              labelOf: (v) => v.label,
              onChanged: (v) => setState(() => _layout = v),
            ),
            SwitchControl(
              label: 'Animate layout swap',
              value: _animateLayout,
              onChanged: (v) => setState(() => _animateLayout = v),
            ),
            SwitchControl(
              label: 'Horizontal axis',
              value: _horizontal,
              onChanged: (v) => setState(() => _horizontal = v),
            ),
            SwitchControl(
              label: 'Reverse scroll',
              value: _reverse,
              onChanged: (v) => setState(() => _reverse = v),
            ),
            SwitchControl(
              label: 'Pinned SliverAppBar',
              value: _appBar,
              onChanged: _horizontal
                  ? null
                  : (v) => setState(() => _appBar = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Pinning & Decoration',
          children: [
            SwitchControl(
              label: 'Pin headers',
              value: _pinHeaders,
              onChanged: (v) => setState(() {
                _pinHeaders = v;
                _version++;
              }),
            ),
            SwitchControl(
              label: 'Pin footers',
              value: effectivePinFooters,
              onChanged: _pinHeaders
                  ? (v) => setState(() {
                      _pinFooters = v;
                      _version++;
                    })
                  : null,
            ),
            SwitchControl(
              label: 'Clip rows under pins',
              value: _clipRows,
              onChanged: (v) => setState(() => _clipRows = v),
            ),
            ChoiceControl<MzPinRelease>(
              label: 'Pin release',
              values: MzPinRelease.values,
              value: _pinRelease,
              labelOf: (v) => v.name,
              onChanged: (v) => setState(() => _pinRelease = v),
            ),
            ChoiceControl<_PlaygroundDecoration>(
              label: 'Section decoration',
              values: _PlaygroundDecoration.values,
              value: _decoration,
              labelOf: (v) => v.label,
              onChanged: (v) => setState(() => _decoration = v),
            ),
            SwitchControl(
              label: 'Decoration follows pin',
              value: _followsPin,
              onChanged: _decoration == _PlaygroundDecoration.none
                  ? null
                  : (v) => setState(() => _followsPin = v),
            ),
            SwitchControl(
              label: 'Decoration follows drag',
              value: _followsDrag,
              onChanged: _decoration == _PlaygroundDecoration.none
                  ? null
                  : (v) => setState(() => _followsDrag = v),
            ),
            SwitchControl(
              label: 'Section spacing',
              value: _spacing,
              onChanged: (v) => setState(() => _spacing = v),
            ),
            SwitchControl(
              label: 'Dividers',
              value: _dividers,
              onChanged: _layout == _PlaygroundLayout.list
                  ? (v) => setState(() => _dividers = v)
                  : null,
            ),
          ],
        ),
        ControlSection(
          title: 'Reorder',
          children: [
            SwitchControl(
              label: 'Enable drag reorder',
              value: _reorder,
              onChanged: (v) => setState(() => _reorder = v),
            ),
            SwitchControl(
              label: 'Displace during drag',
              value: _displace,
              onChanged: _reorder ? (v) => setState(() => _displace = v) : null,
            ),
            SwitchControl(
              label: 'Header drags section',
              value: _headerMovesSection,
              onChanged: _reorder
                  ? (v) => setState(() => _headerMovesSection = v)
                  : null,
            ),
            SwitchControl(
              label: 'Allow drop into header',
              value: _allowDropInto,
              onChanged: _reorder
                  ? (v) => setState(() => _allowDropInto = v)
                  : null,
            ),
            ChoiceControl<MzDragSourceMode>(
              label: 'Source mode',
              values: MzDragSourceMode.values,
              value: _sourceMode,
              labelOf: (v) => v.name,
              onChanged: (v) => setState(() => _sourceMode = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Mutations, Reveal & Pacing',
          children: [
            SwitchControl(
              label: 'Scroll anchoring',
              value: _scrollAnchoring,
              onChanged: (v) => setState(() => _scrollAnchoring = v),
            ),
            SwitchControl(
              label: 'Mount pacing (budget 8)',
              value: _mountPacing,
              onChanged: (v) => setState(() => _mountPacing = v),
            ),
            ButtonsControl(
              children: [
                FilledButton.tonal(
                  onPressed: _prependItem,
                  child: const Text('Prepend'),
                ),
                OutlinedButton(
                  onPressed: _removeFirstItem,
                  child: const Text('Remove 1st'),
                ),
                OutlinedButton(
                  onPressed: () {
                    final mid = shown.length ~/ 2;
                    unawaited(
                      _sliverKey.currentState?.revealIndex(
                        mid,
                        duration: const Duration(milliseconds: 200),
                      ),
                    );
                    _record('Revealed #$mid');
                  },
                  child: const Text('Reveal mid'),
                ),
                OutlinedButton(
                  onPressed: () {
                    if (shown.isEmpty) return;
                    unawaited(
                      _sliverKey.currentState?.revealIndex(
                        shown.length - 1,
                        duration: const Duration(milliseconds: 200),
                      ),
                    );
                    _record('Revealed last');
                  },
                  child: const Text('Reveal last'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'Event log',
          children: [
            ValueListenableBuilder<List<String>>(
              valueListenable: _log,
              builder: (context, items, _) => items.isEmpty
                  ? const Text('Interact with the sliver to see events.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final line in items.take(6))
                          Text(
                            line,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ],
      child: CustomScrollView(
        controller: _scroll,
        scrollDirection: _horizontal ? Axis.horizontal : Axis.vertical,
        reverse: _reverse,
        slivers: [
          if (_appBar && !_horizontal)
            SliverAppBar(
              pinned: true,
              primary: false,
              automaticallyImplyLeading: false,
              backgroundColor: scheme.surfaceContainer,
              title: const Text('Upstream pinned SliverAppBar'),
            ),
          MzSliver(
            key: _sliverKey,
            delegate: delegate,
            layout: _sliverLayout(context),
            layoutTransition: _animateLayout
                ? const AnimationStyle(duration: Duration(milliseconds: 220))
                : AnimationStyle.noAnimation,
            pinning: MzSliverPinning(release: _pinRelease, clipRows: _clipRows),
            sectionDecoration: _sectionDecoration(context),
            sectionSpacing: _spacing
                ? MzSectionSpacing.builder(
                    (s) => s.depth == 0
                        ? const MzSectionSpacing(
                            before: 10,
                            afterHeader: 4,
                            beforeFooter: 4,
                            after: 12,
                          )
                        : const MzSectionSpacing(
                            before: 6,
                            afterHeader: 2,
                            beforeFooter: 2,
                            after: 6,
                          ),
                  )
                : null,
            scrollAnchoring: _scrollAnchoring,
            focus: const MzSliverFocus(arrowKeyTraversal: true),
            pacing: _mountPacing
                ? const MzMountPacing(
                    chunkedMountBudget: 8,
                    progressiveMounting: true,
                  )
                : null,
            reorder: MzReorderConfig(
              enabled: _reorder,
              dragSourceMode: _sourceMode,
              motion: MzReorderMotion(displaceDuringDrag: _displace),
              headerDragMovesSection: _headerMovesSection,
              allowDropInto: _allowDropInto,
              canDrag: (i) => !shown[i].kind.isFooter,
              canDropTo: (drop) {
                if (!drop.isInto) return true;
                final into = drop.intoIndex!;
                if (into < 0 || into >= shown.length) return false;
                return shown[into].kind.isHeader;
              },
              onDropIntoHover: (targetIndex) {
                if (targetIndex < 0 || targetIndex >= shown.length) return;
                final target = shown[targetIndex];
                if (target.kind.isHeader && _collapsed.contains(target.id)) {
                  setState(() {
                    _collapsed.remove(target.id);
                    _version++;
                  });
                  _record('Auto-expanded ${target.title} on drag hover');
                }
              },
              onReorder: _handleReorder,
            ),
          ),
        ],
      ),
    );
  }
}
