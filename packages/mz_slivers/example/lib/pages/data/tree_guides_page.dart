import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

enum _GuideDemoMode {
  fileTree('File tree'),
  reddit('Reddit rails'),
  thread('X thread'),
  custom('Custom');

  const _GuideDemoMode(this.label);
  final String label;
}

class _GuideRowData {
  _GuideRowData({
    required this.id,
    required this.depth,
    required this.title,
    required this.subtitle,
    this.author = '@dev',
    this.hasChildren = false,
    this.connectsToPrevious = false,
    this.connectsToNext = false,
    this.accent = Colors.blue,
  });

  final String id;
  final int depth;
  final String title;
  final String subtitle;
  final String author;
  final bool hasChildren;
  bool expanded = true;
  bool isLastSibling = false;
  List<bool> ancestorLines = const [];
  final bool connectsToPrevious;
  final bool connectsToNext;
  final Color accent;
  final List<_GuideRowData> children = [];

  MzTreeItemInfo toInfo() => MzTreeItemInfo(
    depth: depth,
    hasChildren: hasChildren,
    expanded: expanded,
    isLastSibling: isLastSibling,
    ancestorLines: ancestorLines,
    connectsToPrevious: connectsToPrevious,
    connectsToNext: connectsToNext,
  );
}

/// Interactive showcase of zero-widget, 120 FPS [MzTreeGuides]:
/// File Tree presets (solid/dashed/rounded), Reddit-style clickable vertical
/// rails (`onGuideTap`), Twitter/X variable-height thread cards across spacing
/// gaps, custom `Canvas` painters, gradients, `repaint` hooks, and directional
/// (`parentToChild` / `childToParent` / `bidirectional`) branch glow.
class TreeGuidesPage extends StatefulWidget {
  /// Creates the tree & thread guides gallery page.
  const TreeGuidesPage({super.key});

  @override
  State<TreeGuidesPage> createState() => _TreeGuidesPageState();
}

class _TreeGuidesPageState extends State<TreeGuidesPage> {
  _GuideDemoMode _mode = _GuideDemoMode.fileTree;
  bool _dashed = false;
  bool _rounded = true;
  bool _useGradient = true;
  bool _enableGlow = true;
  bool _alwaysGlow = false;
  bool _customEffect = false;
  bool _behindItems = false;
  MzTreeGlowDirection _glowDirection = MzTreeGlowDirection.parentToChild;
  MzTreeGlowEffect _glowEffect = MzTreeGlowEffect.comet;
  double _spacing = 4;

  final _repaintHook = ValueNotifier<int>(0);
  final _hoverReadout = ValueNotifier<String>('none');
  final _activeReadout = ValueNotifier<String>('none');
  int? _activeIndex;
  int? _activeLevel;
  int _rowBuilds = 0;
  int _version = 0;
  int _sampleCount = -1;

  List<_GuideRowData> _roots = [];
  List<_GuideRowData> _visible = [];
  List<_GuideRowData> _threads = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount;
    if (count != _sampleCount) {
      _sampleCount = count;
      _rebuildSampleData(count);
    }
  }

  @override
  void dispose() {
    _repaintHook.dispose();
    _hoverReadout.dispose();
    _activeReadout.dispose();
    super.dispose();
  }

  void _rebuildSampleData(int count) {
    if (count <= 0) {
      _roots = [];
      _visible = [];
      _threads = [];
      _activeIndex = null;
      return;
    }

    const palette = [
      Color(0xFF2563EB),
      Color(0xFF7C3AED),
      Color(0xFF0D9488),
      Color(0xFFD97706),
    ];

    final rootA = _GuideRowData(
      id: 'pkg',
      depth: 0,
      title: 'packages/mz_slivers',
      subtitle: 'Zero-widget 120 FPS sliver engine',
      author: 'pankaj',
      hasChildren: true,
      accent: palette[0],
    );
    final src = _GuideRowData(
      id: 'src',
      depth: 1,
      title: 'lib/src/render',
      subtitle: 'Pinned chains, reveal & canvas painting',
      author: 'render_bot',
      hasChildren: true,
      accent: palette[1],
    );
    src.children.addAll([
      _GuideRowData(
        id: 'painter',
        depth: 2,
        title: 'tree_guides_painter.dart',
        subtitle: 'O(1) gutter hit-test & directional shader pulse',
        author: 'ui_eng',
        accent: palette[2],
      ),
      _GuideRowData(
        id: 'sliver',
        depth: 2,
        title: 'render_mz_sliver.dart',
        subtitle: 'Single null-check fast path when guides disabled',
        author: 'core_dev',
        accent: palette[3],
      ),
    ]);
    final widgets = _GuideRowData(
      id: 'widgets',
      depth: 1,
      title: 'lib/src/widgets',
      subtitle: 'MzSliver & immutable MzTreeGuides value API',
      author: 'api_team',
      hasChildren: true,
      accent: palette[0],
    );
    widgets.children.add(
      _GuideRowData(
        id: 'guides',
        depth: 2,
        title: 'tree_guides.dart',
        subtitle: 'solid, dashed, rounded, rail, thread & custom Canvas',
        author: 'dx_lead',
        accent: palette[2],
      ),
    );
    rootA.children.addAll([src, widgets]);

    final rootB = _GuideRowData(
      id: 'table',
      depth: 0,
      title: 'packages/mz_table',
      subtitle: 'Native column-clipped guides & MzAnimatedTableTheme',
      author: 'table_eng',
      hasChildren: true,
      accent: palette[1],
    );
    final limit = math.max(1, math.min(count, 24));
    for (var i = 0; i < limit ~/ 2; i++) {
      rootB.children.add(
        _GuideRowData(
          id: 'item_$i',
          depth: 1,
          title: 'node_$i.dart',
          subtitle: 'Ancestor rail + hover branch highlight sample #$i',
          author: '@eng_$i',
          accent: palette[i % palette.length],
        ),
      );
    }

    _roots = [rootA, rootB];
    _flattenVisible();

    final threadLen = math.min(count, 16);
    _threads = [
      for (var i = 0; i < threadLen; i++)
        _GuideRowData(
          id: 'tweet_$i',
          depth: 0,
          title: switch (i % 3) {
            0 => '1/$threadLen Why paint tree connectors on RenderObject?',
            1 =>
              'Zero Widget allocations, zero extra RenderObjects, and '
                  'seamless bridging across MzListLayout spacing gaps — even '
                  'with variable-height cards!',
            _ =>
              '${i + 1}/$threadLen Plus O(1) rail hit-testing & paint-only '
                  'glow shaders keep every scroll frame well under 8.33 ms '
                  'at 120 FPS on Chrome.',
          },
          subtitle: 'Thread post #${i + 1} · ${12 + (i % 4) * 7} replies',
          author: switch (i % 3) {
            0 => 'Ada Lovelace',
            1 => 'Grace Hopper',
            _ => 'Alan Kay',
          },
          connectsToPrevious: i > 0,
          connectsToNext: i < threadLen - 1,
          accent: palette[i % palette.length],
        ),
    ];

    if (_activeIndex != null && _activeIndex! >= _visible.length) {
      _activeIndex = null;
    }
  }

  void _flattenVisible() {
    final flat = <_GuideRowData>[];
    void visit(List<_GuideRowData> siblings, List<bool> ancestors) {
      for (var i = 0; i < siblings.length; i++) {
        final node = siblings[i];
        final isLast = i == siblings.length - 1;
        node
          ..isLastSibling = isLast
          ..ancestorLines = List<bool>.from(ancestors);
        flat.add(node);
        if (node.hasChildren && node.expanded && node.children.isNotEmpty) {
          visit(node.children, [...ancestors, !isLast]);
        }
      }
    }

    visit(_roots, const []);
    _visible = flat;
    _version++;
  }

  void _toggleNode(int index) {
    final items = _activeItems;
    if (index < 0 || index >= items.length) return;
    final node = items[index];
    if (!node.hasChildren) {
      setState(() {
        _activeIndex = index;
        _activeLevel = node.depth > 0 ? node.depth - 1 : null;
        _activeReadout.value = 'row $index (${node.title})';
      });
      return;
    }
    setState(() {
      node.expanded = !node.expanded;
      _flattenVisible();
      _activeIndex = math.min(index, math.max(0, _visible.length - 1));
    });
  }

  void _onGuideTap(int index, int level) {
    if (_mode == _GuideDemoMode.thread) {
      setState(() {
        _activeIndex = index;
        _activeLevel = level;
        _activeReadout.value = 'thread post $index';
      });
      return;
    }
    // Walk backward from index to find enclosing ancestor at depth == level
    // and toggle it (Reddit-style collapse-ancestor rail).
    var target = index;
    while (target >= 0 && _visible[target].depth > level) {
      target--;
    }
    if (target >= 0 &&
        _visible[target].depth == level &&
        _visible[target].hasChildren) {
      setState(() {
        _visible[target].expanded = !_visible[target].expanded;
        _flattenVisible();
        _activeIndex = target;
        _activeLevel = level;
        _activeReadout.value =
            'rail L$level collapsed row $target (${_visible[target].title})';
      });
    } else {
      setState(() {
        _activeIndex = index;
        _activeLevel = level;
        _activeReadout.value = 'rail row $index, level $level';
      });
    }
  }

  List<_GuideRowData> get _activeItems =>
      _mode == _GuideDemoMode.thread ? _threads : _visible;

  static bool _alwaysGlowBranches(int index, MzTreeItemInfo info) =>
      info.hasChildren && info.depth > 0;

  static Color? _rainbowWaveEffect(double position, double progress) {
    final head = progress * 1.3;
    final tail = head - 0.35;
    if (position < tail || position > head) return null;
    final frac = ((position - tail) / 0.35).clamp(0.0, 1.0);
    final hue = ((position * 180) + progress * 180) % 360;
    return HSLColor.fromAHSL(frac * frac, hue, 0.9, 0.52).toColor();
  }

  MzTreeGuides _buildGuides(ColorScheme scheme) {
    final baseColor = scheme.outline;
    final activeColor = scheme.primary;
    final hoverColor = scheme.tertiary;
    final restGradient = _useGradient
        ? const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF06B6D4), Color(0xFF6366F1), Color(0xFFEC4899)],
          )
        : null;
    final activeGradient = _useGradient
        ? const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0284C7), Color(0xFF7C3AED), Color(0xFFDB2777)],
          )
        : null;
    final isDark = scheme.brightness == Brightness.dark;
    final beamColor = isDark
        ? const Color(0xFF38BDF8)
        : const Color(0xFF0284C7);
    final highlight = _enableGlow
        ? MzTreeGuideHighlight(
            direction: _glowDirection,
            effect: _glowEffect,
            effectBuilder: _customEffect ? _rainbowWaveEffect : null,
            color: _glowEffect == MzTreeGlowEffect.trace && !_customEffect
                ? activeColor
                : activeColor.withValues(alpha: 0.35),
            glowColor: beamColor,
            strokeWidth: 2.5,
            duration: const Duration(milliseconds: 1100),
            alwaysGlowWhen: _alwaysGlow ? _alwaysGlowBranches : null,
          )
        : null;
    final order = _behindItems
        ? MzTreeGuidePaintOrder.behindItems
        : MzTreeGuidePaintOrder.aboveItems;

    void onHover(int? index, int? level) {
      _hoverReadout.value = index == null
          ? 'none'
          : level == null
          ? 'row $index'
          : 'row $index, level $level';
    }

    switch (_mode) {
      case _GuideDemoMode.fileTree:
        final style = _dashed
            ? MzTreeGuideStyle.dashed
            : (_rounded ? MzTreeGuideStyle.rounded : MzTreeGuideStyle.solid);
        return MzTreeGuides(
          style: style,
          indent: 24,
          startIndent: 12,
          color: baseColor,
          gradient: restGradient,
          hoverColor: hoverColor,
          activeColor: activeColor,
          activeGradient: activeGradient,
          strokeWidth: _useGradient ? 2.25 : 1.75,
          hoverStrokeWidth: 2.5,
          activeStrokeWidth: 2.5,
          cornerRadius: _rounded ? 8 : 0,
          highlight: highlight,
          paintOrder: order,
          activeIndex: _activeIndex,
          activeLevel: _activeLevel,
          onGuideTap: _onGuideTap,
          onGuideHover: onHover,
          repaint: _repaintHook,
        );
      case _GuideDemoMode.reddit:
        return MzTreeGuides.rail(
          indent: 22,
          startIndent: 12,
          color: baseColor,
          gradient: restGradient,
          hoverColor: hoverColor,
          activeColor: activeColor,
          activeGradient: activeGradient,
          hoverStrokeWidth: 3.5,
          activeStrokeWidth: 3.5,
          highlight: highlight,
          paintOrder: order,
          activeIndex: _activeIndex,
          activeLevel: _activeLevel,
          onGuideTap: _onGuideTap,
          onGuideHover: onHover,
          repaint: _repaintHook,
        );
      case _GuideDemoMode.thread:
        return MzTreeGuides.thread(
          anchorX: 34,
          anchorY: 28,
          anchorGap: 40,
          color: baseColor,
          gradient: restGradient,
          hoverColor: hoverColor,
          activeColor: activeColor,
          activeGradient: activeGradient,
          strokeWidth: 2.5,
          hoverStrokeWidth: 3.5,
          activeStrokeWidth: 3.5,
          highlight: highlight,
          paintOrder: order,
          activeIndex: _activeIndex,
          activeLevel: _activeLevel,
          onGuideTap: _onGuideTap,
          onGuideHover: onHover,
          repaint: _repaintHook,
        );
      case _GuideDemoMode.custom:
        return MzTreeGuides.custom(
          indent: 24,
          startIndent: 12,
          color: baseColor,
          gradient: restGradient,
          hoverColor: hoverColor,
          activeColor: activeColor,
          activeGradient: activeGradient,
          strokeWidth: 2,
          hoverStrokeWidth: 3,
          activeStrokeWidth: 3,
          cornerRadius: 10,
          style: MzTreeGuideStyle.rounded,
          highlight: highlight,
          paintOrder: order,
          activeIndex: _activeIndex,
          activeLevel: _activeLevel,
          onGuideTap: _onGuideTap,
          onGuideHover: onHover,
          repaint: _repaintHook,
          painter: (canvas, gutterRect, details) {
            MzTreeGuides.paintDefaultGuides(canvas, gutterRect, details);
            if (details.info.depth > 0) {
              final dotCenter = Offset(
                details.elbowEndX(),
                details.yForAnchor(),
              );
              final isHot =
                  details.isBranchHovered ||
                  details.isBranchActive ||
                  details.isHovered ||
                  details.isActive;
              canvas.drawCircle(
                dotCenter,
                isHot ? 4.2 : 2.8,
                Paint()..color = isHot ? scheme.primary : scheme.secondary,
              );
            }
          },
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = _activeItems;
    final guides = _buildGuides(scheme);
    final layoutGap = _mode == _GuideDemoMode.thread
        ? math.max<double>(_spacing, 12)
        : _spacing;

    return DemoPage(
      title: 'Tree & Thread Guides',
      description:
          'Paint-only tree, clickable Reddit rail, and variable-height X '
          'thread connectors drawn on RenderMzSliver with zero extra widgets, '
          'spanning spacing gaps and directional glow animations.',
      tryThis: const [
        'Switch between File Tree, Reddit Rails, X Thread & Custom Canvas',
        'Hover rows/rails to trace ancestor & child branches with zero rebuilds',
        'Click any Reddit vertical rail to collapse its ancestor subtree',
        'Tap Trigger Repaint Hook to animate via Listenable without relayout',
      ],
      apis: const [
        'MzTreeGuides',
        'MzTreeItemInfo',
        'MzTreeGuideHighlight',
        'MzTreeGuideDetails',
        'MzTreeGuidePainter',
      ],
      controls: [
        ControlSection(
          title: 'Mode & Preset',
          children: [
            ChoiceControl<_GuideDemoMode>(
              label: 'Demo',
              values: _GuideDemoMode.values,
              value: _mode,
              labelOf: (m) => m.label,
              onChanged: (m) => setState(() {
                _mode = m;
                _activeIndex = null;
                _activeLevel = null;
                _activeReadout.value = 'none';
              }),
            ),
            if (_mode == _GuideDemoMode.fileTree) ...[
              ChoiceControl<bool>(
                label: 'Line pattern',
                values: const [false, true],
                value: _dashed,
                labelOf: (d) => d ? 'Dashed' : 'Solid',
                onChanged: (d) => setState(() => _dashed = d),
              ),
              SwitchControl(
                label: 'Rounded elbows',
                value: _rounded,
                onChanged: (v) => setState(() => _rounded = v),
              ),
            ],
            SliderControl(
              label: 'Row spacing',
              value: _spacing,
              min: 0,
              max: 16,
              divisions: 4,
              format: (v) => '${v.round()} px',
              onChanged: (v) => setState(() => _spacing = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Visuals & Animation',
          children: [
            SwitchControl(
              label: 'Gradient shader',
              value: _useGradient,
              onChanged: (v) => setState(() => _useGradient = v),
            ),
            SwitchControl(
              label: 'Branch glow',
              value: _enableGlow,
              onChanged: (v) => setState(() => _enableGlow = v),
            ),
            if (_enableGlow) ...[
              ChoiceControl<MzTreeGlowEffect>(
                label: 'Glow effect',
                values: MzTreeGlowEffect.values,
                value: _glowEffect,
                labelOf: (e) => switch (e) {
                  MzTreeGlowEffect.comet => 'Comet',
                  MzTreeGlowEffect.trace => 'Trace',
                  MzTreeGlowEffect.beam => 'Beam',
                  MzTreeGlowEffect.pulse => 'Pulse',
                },
                onChanged: (e) => setState(() {
                  _glowEffect = e;
                  _customEffect = false;
                }),
              ),
              SwitchControl(
                label: 'Custom wave',
                value: _customEffect,
                onChanged: (v) => setState(() => _customEffect = v),
              ),
              ChoiceControl<MzTreeGlowDirection>(
                label: 'Glow direction',
                values: MzTreeGlowDirection.values,
                value: _glowDirection,
                labelOf: (d) => switch (d) {
                  MzTreeGlowDirection.parentToChild => 'Down',
                  MzTreeGlowDirection.childToParent => 'Up',
                  MzTreeGlowDirection.bidirectional => 'Both',
                },
                onChanged: (d) => setState(() => _glowDirection = d),
              ),
              SwitchControl(
                label: 'Always glow',
                value: _alwaysGlow,
                onChanged: (v) => setState(() => _alwaysGlow = v),
              ),
            ],
            SwitchControl(
              label: 'Paint behind rows',
              value: _behindItems,
              onChanged: (v) => setState(() => _behindItems = v),
            ),
            ButtonsControl(
              children: [
                OutlinedButton.icon(
                  onPressed: () => _repaintHook.value++,
                  icon: const Icon(Icons.bolt, size: 16),
                  label: const Text('Repaint hook'),
                ),
              ],
            ),
          ],
        ),
        ControlSection(
          title: 'Live Interaction',
          children: [
            ValueListenableBuilder<String>(
              valueListenable: _hoverReadout,
              builder: (_, v, __) => ReadoutControl(label: 'Hovered', value: v),
            ),
            ValueListenableBuilder<String>(
              valueListenable: _activeReadout,
              builder: (_, v, __) => ReadoutControl(label: 'Active', value: v),
            ),
            ReadoutControl(label: 'Item builds', value: '$_rowBuilds'),
          ],
        ),
      ],
      child: items.isEmpty
          ? const Center(child: Text('No items (sampleCount == 0)'))
          : CustomScrollView(
              slivers: [
                MzSliver.builder(
                  itemCount: items.length,
                  dataVersion: (_mode, _version),
                  layout: MzListLayout(spacing: layoutGap),
                  treeInfoBuilder: (i) => items[i].toInfo(),
                  treeGuides: guides,
                  itemBuilder: (context, index) {
                    _rowBuilds++;
                    final node = items[index];
                    if (_mode == _GuideDemoMode.thread) {
                      return _ThreadCard(
                        key: ValueKey(node.id),
                        node: node,
                        isActive: _activeIndex == index,
                        onTap: () => _toggleNode(index),
                      );
                    }
                    return _TreeGuideRow(
                      key: ValueKey(node.id),
                      node: node,
                      isReddit: _mode == _GuideDemoMode.reddit,
                      isActive: _activeIndex == index,
                      onTap: () => _toggleNode(index),
                    );
                  },
                ),
              ],
            ),
    );
  }
}

class _TreeGuideRow extends StatelessWidget {
  const _TreeGuideRow({
    super.key,
    required this.node,
    required this.isReddit,
    required this.isActive,
    required this.onTap,
  });

  final _GuideRowData node;
  final bool isReddit;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lead = 12.0 + node.depth * (isReddit ? 22.0 : 24.0);
    return InkWell(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isActive
              ? scheme.primaryContainer.withValues(alpha: 0.22)
              : Colors.transparent,
        ),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(lead + 6, 8, 12, 8),
          child: Row(
            children: [
              if (node.hasChildren)
                Icon(
                  node.expanded ? Icons.expand_more : Icons.chevron_right,
                  size: 18,
                  color: node.accent,
                )
              else
                Icon(
                  isReddit ? Icons.forum_outlined : Icons.description_outlined,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      node.title,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: node.hasChildren
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                    Text(
                      isReddit
                          ? '${node.author} · ${node.subtitle}'
                          : node.subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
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
  }
}

class _ThreadCard extends StatelessWidget {
  const _ThreadCard({
    super.key,
    required this.node,
    required this.isActive,
    required this.onTap,
  });

  final _GuideRowData node;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: isActive
                ? scheme.primaryContainer.withValues(alpha: 0.25)
                : scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isActive ? scheme.primary : scheme.outlineVariant,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: node.accent,
                  child: Text(
                    node.author.substring(0, 1).toUpperCase(),
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        node.author,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(node.title),
                      const SizedBox(height: 4),
                      Text(
                        node.subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
