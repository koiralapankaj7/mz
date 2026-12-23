import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

enum _GuidePreset {
  off('Off'),
  solid('Solid'),
  dashed('Dashed'),
  rail('Rail'),
  custom('Custom');

  const _GuidePreset(this.label);
  final String label;
}

enum _GlowPreset {
  off('Off'),
  parentToChild('Parent → child'),
  childToParent('Child → parent'),
  bidirectional('Bidirectional');

  const _GlowPreset(this.label);
  final String label;
}

enum _ThemePreset {
  inherited('Inherited'),
  oceanCompact('Ocean compact'),
  darkNeon('Dark neon');

  const _ThemePreset(this.label);
  final String label;
}

/// Tree rows: an org chart (an [IndexTableData] with each employee under its
/// manager) gives each row an [MzTreeNode] (depth, children, expanded,
/// isLastSibling, ancestorLines) through `MzTableDelegate.treeAt`, with
/// paint-only [MzTreeGuides] and [MzAnimatedTableTheme].
class TreeRowsPage extends StatefulWidget {
  const TreeRowsPage({super.key});

  @override
  State<TreeRowsPage> createState() => _TreeRowsPageState();
}

class _TreeRowsPageState extends State<TreeRowsPage> with EmployeeTableData {
  static const _first = '';

  final _log = EventLog();
  final _repaint = ValueNotifier<int>(0);
  Object _treeColumn = _first;
  bool _filterRow = true;
  bool _rowNavigation = true;
  _GuidePreset _guidePreset = _GuidePreset.solid;
  bool _rounded = true;
  _GlowPreset _glowPreset = _GlowPreset.bidirectional;
  MzTreeGlowEffect _glowEffect = MzTreeGlowEffect.comet;
  bool _customEffect = false;
  bool _alwaysGlow = false;
  _ThemePreset _themePreset = _ThemePreset.inherited;
  MzTreeGuidePaintOrder _paintOrder = MzTreeGuidePaintOrder.behindItems;
  bool _useGradient = false;
  int? _activeIndex;
  int? _hoveredIndex;
  int? _hoveredLevel;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.name(),
    columns.role(),
    columns.department(),
    columns.level(),
    columns.city(),
    columns.salary(aggregate: null),
    columns.id(),
  ];

  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      IndexTableData<Employee>(
        keyOf: (e) => '${e.id}',
        parentKeyOf: (e) => e.managerId == null ? null : '${e.managerId}',
        copy: (e) => e.copy(),
        columns: buildColumns(columns),
        items: items,
      );

  Object? _focusLogged;

  /// Logs each new focused row the user moves to
  /// (`MzTableNavigation.onCursorChanged`, by key).
  void _logFocus(MzCursorChange event) {
    if (event.rowKey == _focusLogged) return;
    _focusLogged = event.rowKey;
    final rows = data.rows;
    final index = rows.indexOfRowKey(event.rowKey ?? '');
    _log.add(
      'cursor.focusRow = ${event.rowKey}'
      '${index == null ? '' : ' (${_describe(rows.treeAt(index))})'}',
    );
  }

  /// A row's place in the tree, as the delegate gives it.
  static String _describe(MzTreeNode? node) => switch (node) {
    null => 'not a tree row',
    MzTreeNode(:final depth, hasChildren: false) => 'depth $depth',
    MzTreeNode(:final depth, :final expanded) =>
      'depth $depth, ${expanded ? 'open' : 'closed'}',
  };

  void _toggle(Object key, {bool? expanded}) => data.onExpansionChanged(
    MzExpansionChange(key, expanded: expanded ?? !data.isExpanded(key)),
  );

  void _collapseAncestorAt(int index, int level) {
    final rows = data.rows;
    for (var i = index; i >= 0; i--) {
      final node = rows.treeAt(i);
      if (node != null && node.depth == level && node.hasChildren) {
        final key = rows.rowKey(i);
        if (key != null) {
          _toggle(key, expanded: false);
          _log.add('collapsed ancestor $key at level $level');
        }
        return;
      }
    }
  }

  void _handleGuideTap(int index, int level) {
    _log.add('onGuideTap row=$index level=$level');
    if (_guidePreset == _GuidePreset.rail) {
      _collapseAncestorAt(index, level);
    } else {
      setState(() => _activeIndex = _activeIndex == index ? null : index);
    }
  }

  void _handleGuideHover(int? index, int? level) {
    _hoveredIndex = index;
    _hoveredLevel = level;
  }

  MzTreeGuideTapCallback get _onGuideTap => _handleGuideTap;

  MzTreeGuideHoverCallback get _onGuideHover => _handleGuideHover;

  MzTreeGuidePainter get _customPainter => _paintCustomGuides;

  void _paintCustomGuides(
    Canvas canvas,
    Rect gutterRect,
    MzTreeGuideDetails details,
  ) {
    MzTreeGuides.paintDefaultGuides(canvas, gutterRect, details);
    if (details.info.depth <= 0) return;
    final isHot =
        details.isBranchActive ||
        details.isBranchHovered ||
        details.isActive ||
        details.isHovered;
    final accent = isHot ? const Color(0xff0284c7) : const Color(0xff64748b);
    final pulse = (_repaint.value % 3) * 0.6;
    final endX = details.elbowEndX();
    final cy = details.yForAnchor();
    canvas.drawCircle(
      Offset(endX, cy),
      (isHot ? 3.2 : 2.4) + math.min(pulse, 1.0),
      Paint()..color = accent,
    );
  }

  static bool _alwaysGlowManagers(int index, MzTreeItemInfo info) =>
      info.hasChildren && info.depth > 0;

  static Color? _rainbowWaveEffect(double position, double progress) {
    final head = progress * 1.3;
    final tail = head - 0.35;
    if (position < tail || position > head) return null;
    final frac = ((position - tail) / 0.35).clamp(0.0, 1.0);
    final hue = ((position * 180) + progress * 180) % 360;
    return HSLColor.fromAHSL(frac * frac, hue, 0.9, 0.52).toColor();
  }

  MzTreeGuides? _buildGuides(ColorScheme scheme) {
    if (_guidePreset == _GuidePreset.off) return null;
    final baseColor = scheme.outlineVariant;
    final hoverColor = scheme.primary;
    final activeColor = scheme.tertiary;
    final gradient = _useGradient
        ? const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF06B6D4), Color(0xFF6366F1), Color(0xFFEC4899)],
          )
        : null;
    final cond = _alwaysGlow ? _alwaysGlowManagers : null;
    final isDark = scheme.brightness == Brightness.dark;
    final beamColor = isDark
        ? const Color(0xFF38BDF8)
        : const Color(0xFF0284C7);
    final traceBaseColor =
        _glowEffect == MzTreeGlowEffect.trace && !_customEffect
        ? hoverColor
        : hoverColor.withValues(alpha: 0.35);
    final effectBuilder = _customEffect ? _rainbowWaveEffect : null;
    final highlight = switch (_glowPreset) {
      _GlowPreset.off => null,
      _GlowPreset.parentToChild => MzTreeGuideHighlight(
        effect: _glowEffect,
        effectBuilder: effectBuilder,
        color: traceBaseColor,
        glowColor: beamColor,
        duration: const Duration(milliseconds: 1100),
        alwaysGlowWhen: cond,
      ),
      _GlowPreset.childToParent => MzTreeGuideHighlight(
        direction: MzTreeGlowDirection.childToParent,
        effect: _glowEffect,
        effectBuilder: effectBuilder,
        color: traceBaseColor,
        glowColor: beamColor,
        duration: const Duration(milliseconds: 1100),
        alwaysGlowWhen: cond,
      ),
      _GlowPreset.bidirectional => MzTreeGuideHighlight(
        direction: MzTreeGlowDirection.bidirectional,
        effect: _glowEffect,
        effectBuilder: effectBuilder,
        color: traceBaseColor,
        glowColor: beamColor,
        duration: const Duration(milliseconds: 1100),
        alwaysGlowWhen: cond,
      ),
    };
    final cornerRadius = _rounded ? 6.0 : 0.0;
    final strokeWidth = _useGradient ? 2.2 : 1.5;

    return switch (_guidePreset) {
      _GuidePreset.off => null,
      _GuidePreset.solid =>
        _rounded
            ? MzTreeGuides.rounded(
                color: baseColor,
                gradient: gradient,
                hoverColor: hoverColor,
                activeColor: activeColor,
                strokeWidth: strokeWidth,
                hoverStrokeWidth: 2.2,
                activeStrokeWidth: 2.4,
                cornerRadius: cornerRadius,
                activeIndex: _activeIndex,
                paintOrder: _paintOrder,
                highlight: highlight,
                repaint: _repaint,
                onGuideTap: _onGuideTap,
                onGuideHover: _onGuideHover,
              )
            : MzTreeGuides.solid(
                color: baseColor,
                gradient: gradient,
                hoverColor: hoverColor,
                activeColor: activeColor,
                strokeWidth: strokeWidth,
                hoverStrokeWidth: 2.2,
                activeStrokeWidth: 2.4,
                activeIndex: _activeIndex,
                paintOrder: _paintOrder,
                highlight: highlight,
                repaint: _repaint,
                onGuideTap: _onGuideTap,
                onGuideHover: _onGuideHover,
              ),
      _GuidePreset.dashed => MzTreeGuides.dashed(
        color: baseColor,
        gradient: gradient,
        hoverColor: hoverColor,
        activeColor: activeColor,
        strokeWidth: strokeWidth,
        hoverStrokeWidth: 2.2,
        activeStrokeWidth: 2.4,
        cornerRadius: cornerRadius,
        activeIndex: _activeIndex,
        paintOrder: _paintOrder,
        highlight: highlight,
        repaint: _repaint,
        onGuideTap: _onGuideTap,
        onGuideHover: _onGuideHover,
      ),
      _GuidePreset.rail => MzTreeGuides.rail(
        color: baseColor,
        gradient: gradient,
        hoverColor: hoverColor,
        activeColor: activeColor,
        hoverStrokeWidth: 2.5,
        activeStrokeWidth: 2.5,
        activeIndex: _activeIndex,
        paintOrder: _paintOrder,
        highlight: highlight,
        repaint: _repaint,
        onGuideTap: _onGuideTap,
        onGuideHover: _onGuideHover,
      ),
      _GuidePreset.custom => MzTreeGuides.custom(
        painter: _customPainter,
        style: _rounded ? MzTreeGuideStyle.rounded : MzTreeGuideStyle.solid,
        color: baseColor,
        gradient: gradient,
        hoverColor: hoverColor,
        activeColor: activeColor,
        strokeWidth: strokeWidth,
        hoverStrokeWidth: 2.2,
        activeStrokeWidth: 2.4,
        cornerRadius: cornerRadius,
        activeIndex: _activeIndex,
        paintOrder: _paintOrder,
        highlight: highlight,
        repaint: _repaint,
        onGuideTap: _onGuideTap,
        onGuideHover: _onGuideHover,
      ),
    };
  }

  MzTableThemeData _animatedThemeFor(BuildContext context) {
    final base = MzTableTheme.of(context);
    return switch (_themePreset) {
      _ThemePreset.inherited => base,
      _ThemePreset.oceanCompact =>
        MzTableThemeData.fromTokens(
          MzTableTokens.fallback.copyWith(
            colors: MzTableColors.neutral.copyWith(
              primary: const Color(0xff0284c7),
              surface: const Color(0xfff0f9ff),
              outline: const Color(0xffbae6fd),
            ),
            density: MzTableDensity.compact,
          ),
        ).copyWith(
          toggleTheme: base.toggleTheme.copyWith(
            guideColor: const Color(0xff38bdf8),
            guideHoverColor: const Color(0xff0369a1),
            guideStrokeWidth: 1.5,
            guideHighlight: const MzTreeGuideHighlight(
              glowColor: Color(0xff0284c7),
            ),
          ),
        ),
      _ThemePreset.darkNeon =>
        MzTableThemeData.fromTokens(
          MzTableTokens.fallbackDark.copyWith(
            colors: MzTableColors.neutralDark.copyWith(
              primary: const Color(0xff38bdf8),
              surface: const Color(0xff0f172a),
              onSurface: const Color(0xffe2e8f0),
              outline: const Color(0xff334155),
            ),
            density: MzTableDensity.comfortable,
          ),
        ).copyWith(
          toggleTheme: base.toggleTheme.copyWith(
            guideColor: const Color(0xff38bdf8),
            guideHoverColor: const Color(0xfff472b6),
            guideStrokeWidth: 1.8,
            guideHighlight: const MzTreeGuideHighlight(
              effect: MzTreeGlowEffect.trace,
              glowColor: Color(0xfff472b6),
            ),
          ),
        ),
    };
  }

  @override
  void dispose() {
    _repaint.dispose();
    _log.dispose();
    super.dispose();
  }

  String _readout() {
    final rows = data.rows;
    var roots = 0;
    var open = 0;
    for (var i = 0; i < rows.rowCount; i++) {
      final node = rows.treeAt(i);
      if (node == null) continue;
      if (node.depth == 0) roots++;
      if (node.expanded) open++;
    }
    final sort = [
      for (final key in data.sortKeys) '${key.columnId} ${key.order.name}',
    ];
    final styleName = switch (_guidePreset) {
      _GuidePreset.off => 'off',
      _GuidePreset.solid => _rounded ? 'solid+rounded' : 'solid',
      _GuidePreset.dashed => _rounded ? 'dashed+rounded' : 'dashed',
      _GuidePreset.rail => MzTreeGuideStyle.rail.name,
      _GuidePreset.custom => 'custom',
    };
    final glowText =
        'guides: $styleName (glow: ${_glowPreset.label}, '
        'active: ${_activeIndex ?? 'none'}, '
        'hover: ${_hoveredIndex ?? '-'}:${_hoveredLevel ?? '-'})';
    return [
      'rows shown: ${rows.rowCount} (roots: $roots, expanded: $open)',
      glowText,
      'sort.keys: ${sort.isEmpty ? 'none' : sort.join(', ')}',
      'filters active: ${data.filters.isNotEmpty}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final leaves = data.leaves;
    final scheme = Theme.of(context).colorScheme;
    final guides = _buildGuides(scheme);
    return GalleryPage(
      title: 'Tree rows',
      description:
          'A delegate can return tree rows: MzTableDelegate.treeAt(index) '
          'gives each row an MzTreeNode (depth, hasChildren, expanded, '
          'isLastSibling, ancestorLines); MzTableTree(column:, guides:) '
          'indents that column and paints zero-widget tree connector lines '
          'directly inside the clipped cell rect (solid, dashed, rounded, '
          'clickable rail, or custom MzTreeGuidePainter), with optional '
          'gradient shaders, paint-only bidirectional glow, and smooth '
          'MzAnimatedTableTheme transitions.',
      table: MzAnimatedTableTheme(
        data: _animatedThemeFor(context),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeInOutCubic,
        child: MzTable(
          delegate: data.rows,
          columns: data.columns,
          controller: controller,
          tree: MzTableTree(
            column: _treeColumn == _first ? null : _treeColumn,
            guides: guides,
            onExpansionChanged: (change) {
              _log.add('onExpansionChanged $change');
              data.onExpansionChanged(change);
            },
          ),
          sorting: data.sorting,
          filtering: data.filtering(filterRow: _filterRow),
          navigation: _rowNavigation
              ? MzTableNavigation.rows(onCursorChanged: _logFocus)
              : null,
          gestures: MzTableGestures(
            onRowTap: (tap) {
              setState(() => _activeIndex = tap.index);
              _log.add(
                'onRowTap ${data.itemAt(tap.index)?.name} (row ${tap.index})',
              );
              return .forwarded;
            },
          ),
        ),
      ),
      below: EventLogView(log: _log),
      controls: [
        ControlSection(
          title: 'Tree guides',
          children: [
            ChoiceControl<_GuidePreset>(
              label: 'Guide style',
              help: 'MzTableTree.guides (zero-widget canvas connectors)',
              value: _guidePreset,
              options: {for (final p in _GuidePreset.values) p: p.label},
              onChanged: (v) => setState(() => _guidePreset = v),
            ),
            if (_guidePreset == _GuidePreset.solid ||
                _guidePreset == _GuidePreset.dashed)
              SwitchControl(
                label: 'Rounded elbows',
                help: 'Combine cornerRadius with solid or dashed strokes',
                value: _rounded,
                onChanged: (v) => setState(() => _rounded = v),
              ),
            ChoiceControl<_GlowPreset>(
              label: 'Branch glow',
              help: 'MzTreeGuideHighlight in-line glow on hover/click',
              value: _glowPreset,
              options: {for (final g in _GlowPreset.values) g: g.label},
              onChanged: (v) => setState(() => _glowPreset = v),
            ),
            if (_glowPreset != _GlowPreset.off) ...[
              ChoiceControl<MzTreeGlowEffect>(
                label: 'Glow effect',
                help: 'MzTreeGlowEffect progressive path animation style',
                value: _glowEffect,
                options: const {
                  MzTreeGlowEffect.comet: 'Comet',
                  MzTreeGlowEffect.trace: 'Trace',
                  MzTreeGlowEffect.beam: 'Beam',
                  MzTreeGlowEffect.pulse: 'Pulse',
                },
                onChanged: (v) => setState(() {
                  _glowEffect = v;
                  _customEffect = false;
                }),
              ),
              SwitchControl(
                label: 'Custom wave callback',
                help: 'MzTreeGlowEffectBuilder rainbow wave without Canvas',
                value: _customEffect,
                onChanged: (v) => setState(() => _customEffect = v),
              ),
              SwitchControl(
                label: 'Always glow managers',
                help: 'MzTreeGuideHighlight.alwaysGlowWhen conditional glow',
                value: _alwaysGlow,
                onChanged: (v) => setState(() => _alwaysGlow = v),
              ),
            ],
            ChoiceControl<MzTreeGuidePaintOrder>(
              label: 'Paint order',
              help: 'MzTreeGuides.paintOrder',
              value: _paintOrder,
              options: const {
                MzTreeGuidePaintOrder.behindItems: 'Behind cells',
                MzTreeGuidePaintOrder.aboveItems: 'Above cells',
              },
              onChanged: (v) => setState(() => _paintOrder = v),
            ),
            SwitchControl(
              label: 'Gradient shader',
              help: 'MzTreeGuides.gradient (Paint.shader)',
              value: _useGradient,
              onChanged: (v) => setState(() => _useGradient = v),
            ),
            ChoiceControl<_ThemePreset>(
              label: 'Animated theme',
              help: 'MzAnimatedTableTheme smooth color/density/guide lerp',
              value: _themePreset,
              options: {for (final t in _ThemePreset.values) t: t.label},
              onChanged: (v) => setState(() => _themePreset = v),
            ),
            ActionsControl(
              actions: {
                'Pulse repaint': () => _repaint.value++,
                'Clear active': () => setState(() => _activeIndex = null),
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Tree',
          children: [
            ChoiceControl<Object>(
              label: 'Tree column',
              help: 'MzTableTree.column (null: first visible column)',
              value: _treeColumn,
              options: {
                _first: 'null (first visible)',
                for (final column in leaves) column.id: column.label,
              },
              onChanged: (v) => setState(() => _treeColumn = v),
            ),
            ActionsControl(
              actions: {
                'Expand all': () => data.setAllExpanded(expanded: true),
                'Collapse all': () => data.setAllExpanded(expanded: false),
              },
            ),
            ActionsControl(
              actions: {
                'Expand manager 1': () => _toggle(1, expanded: true),
                'Toggle manager 9': () => _toggle(9),
              },
            ),
            const HintControl(
              'Click any rail in Rail style to collapse its ancestor branch; '
              'hover any row or guide rail to trace the glowing branch with '
              'zero widget rebuilds.',
            ),
          ],
        ),
        ControlSection(
          title: 'Sort and filter',
          children: [
            ActionsControl(
              actions: {
                'Sort by name': () => data.sortKeys = const [MzSortKey('name')],
                'Sort by salary': () =>
                    data.sortKeys = const [MzSortKey('salary')],
                'Clear sort': () => data.sortKeys = const [],
              },
            ),
            SwitchControl(
              label: 'Filter row',
              help: 'MzTableFiltering(filterRow:) (matches keep ancestors)',
              value: _filterRow,
              onChanged: (v) => setState(() => _filterRow = v),
            ),
            ActionsControl(
              actions: {
                'Filter role "Developer"': () => data.onFilterChanged(
                  const MzFilterChange(
                    MzColumnFilterInput(columnId: 'role', text: 'Developer'),
                  ),
                ),
                'Clear filters': () => data.filters = const {},
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Keyboard',
          children: [
            SwitchControl(
              label: 'Row navigation',
              help: 'MzTableNavigation.rows() (arrows expand / collapse)',
              value: _rowNavigation,
              onChanged: (v) => setState(() => _rowNavigation = v),
            ),
            ReadoutControl(listenable: data, text: _readout),
          ],
        ),
      ],
    );
  }
}
