import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// How section colours are chosen.
enum TintMode {
  /// One tint per nesting depth.
  byDepth('By depth'),

  /// Alternating tints between sibling sections.
  alternating('Alternating'),

  /// Only the innermost sections are tinted.
  innermost('Innermost only');

  const TintMode(this.label);

  /// Display text.
  final String label;
}

/// How each section is painted.
enum SectionStyle {
  /// A plain `BoxDecoration(color:)` fill.
  fill('Fill'),

  /// `sectionDecoration`: a rounded, inset card.
  card('Rounded card'),

  /// `sectionDecoration`: a rounded outline, no fill.
  outlined('Outlined'),

  /// `sectionDecoration`: a gradient along the section.
  gradient('Gradient'),

  /// `sectionDecoration`: a raised card with a shadow and wide margins.
  padded('Padded card');

  const SectionStyle(this.label);

  /// Display text.
  final String label;
}

/// `MzSliver(sectionDecoration: MzSectionDecoration.builder(...))`: a
/// colour or a decoration painted behind each section from its header to
/// its last item; nested sections paint over their parents.
class SectionBackgroundPage extends StatefulWidget {
  /// Creates the page.
  const SectionBackgroundPage({super.key});

  @override
  State<SectionBackgroundPage> createState() => _SectionBackgroundPageState();
}

class _SectionBackgroundPageState extends State<SectionBackgroundPage> {
  bool _enabled = true;
  TintMode _mode = TintMode.byDepth;
  SectionStyle _style = SectionStyle.fill;
  bool _coverHeader = true;
  bool _followsPin = false;
  bool _borderOnTop = true;
  bool _clipToDecoration = true;
  double _levels = 2;
  double _startMargin = 6;
  double _endMargin = 0;
  double _startIndent = 12;
  double _endIndent = 0;
  double _topStartRadius = 12;
  double _topEndRadius = 0;
  double _bottomStartRadius = 12;
  double _bottomEndRadius = 0;
  bool _grid = false;
  int _count = -1;
  SectionPlan _plan = SectionPlan([]);
  Map<String, int> _ordinals = {};
  late MzSliverChildDelegate _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount;
    if (count != _count) {
      _count = count;
      _replan();
    }
  }

  void _replan() {
    final levels = _levels.round();
    _plan = SectionPlan.grouped(
      itemCount: _count,
      levels: levels,
      groupSize: 6,
      fanout: 2,
    );
    // Header id → ordinal among headers of that depth.
    final counts = <int, int>{};
    _ordinals = {
      for (final e in _plan.entries.where((e) => !e.isItem))
        e.id: counts[e.depth] = (counts[e.depth] ?? -1) + 1,
    };
    _data = _plan.toData(
      extentAt: (i) => _plan[i].isItem ? kPersonRowExtent : null,
      itemBuilder: (context, i) => _plan[i].isItem && _grid
          ? Padding(
              padding: const EdgeInsets.all(4),
              child: PersonTile(person: _plan[i].person),
            )
          : buildPlanItem(_plan[i], opaqueRows: false),
    );
  }

  Color? _tint(GalleryPalette palette, MzSectionInfo section, String id) {
    final ordinal = _ordinals[id] ?? 0;
    return switch (_mode) {
      TintMode.byDepth => palette.sectionTint(section.depth),
      TintMode.alternating => palette.sectionTint(ordinal),
      TintMode.innermost => section.isInnermost ? palette.sectionTint(0) : null,
    };
  }

  MzSectionDecoration? _decoration(BuildContext context) {
    if (!_enabled) return null;
    final palette = GalleryPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final style = _style;
    final coverHeader = _coverHeader;
    final followsPin = _followsPin;
    final borderOnTop = _borderOnTop;
    final clipBehavior = _clipToDecoration ? null : Clip.none;
    final startMargin = _startMargin;
    final endMargin = _endMargin;
    final startIndent = _startIndent;
    final endIndent = _endIndent;
    final radius = BorderRadiusDirectional.only(
      topStart: Radius.circular(_topStartRadius),
      topEnd: Radius.circular(_topEndRadius),
      bottomStart: Radius.circular(_bottomStartRadius),
      bottomEnd: Radius.circular(_bottomEndRadius),
    );
    final plan = _plan;
    return MzSectionDecoration.builder((section) {
      final id = plan[section.headerIndex].id;
      final tint = _tint(palette, section, id);
      if (tint == null) return null;
      final depth = section.depth;
      final extra = style == SectionStyle.padded ? 6.0 : 0.0;
      final start = startMargin + extra + startIndent * depth;
      final end = endMargin + (endMargin > 0 ? extra : 0) + endIndent * depth;
      final vertical = style == SectionStyle.padded ? 8.0 : 3.0;
      final margin = EdgeInsetsDirectional.fromSTEB(
        start,
        vertical,
        end,
        vertical,
      );
      final Decoration decoration;
      switch (style) {
        case SectionStyle.fill:
          return MzSectionDecoration(
            decoration: BoxDecoration(color: tint),
            margin: EdgeInsetsDirectional.only(
              start: startIndent * depth,
              end: endIndent * depth,
            ),
            includeHeader: coverHeader,
            followsPin: followsPin,
            clipBehavior: clipBehavior,
          );
        case SectionStyle.card:
          decoration = BoxDecoration(
            color: tint.withValues(alpha: (tint.a * 2).clamp(0, 1)),
            borderRadius: radius,
          );
        case SectionStyle.outlined:
          decoration = BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: scheme.outline.withValues(alpha: 0.6 - 0.15 * depth),
            ),
          );
        case SectionStyle.gradient:
          decoration = BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              colors: [
                tint.withValues(alpha: (tint.a * 6).clamp(0, 1)),
                tint.withValues(alpha: 0),
              ],
            ),
          );
        case SectionStyle.padded:
          decoration = BoxDecoration(
            color: Color.alphaBlend(tint, scheme.surface),
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: scheme.shadow.withValues(alpha: 0.18),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          );
      }
      return MzSectionDecoration(
        decoration: decoration,
        margin: margin,
        includeHeader: coverHeader,
        followsPin: followsPin,
        borderOnTop: borderOnTop,
        clipBehavior: clipBehavior,
      );
    });
  }

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Section backgrounds',
    description:
        'MzSectionDecoration.builder receives MzSectionInfo (headerIndex, '
        'depth, itemCount, isInnermost). Set margin to 0 on any side to keep '
        'that edge flush with the sliver boundary (for example end: 0 lets '
        'even the innermost section take the full trailing width), or inset '
        'each side independently with directional EdgeInsetsDirectional.',
    tryThis: const [
      'nest three levels: End margin 0 keeps every level flush trailing',
      'adjust Start / End margin and per-level indent independently',
      'pick Rounded card or Outlined, then toggle Cover header / Border on top',
      'Padded card in the grid layout',
      'toggle dark mode or RTL: directional margins follow Directionality',
    ],
    apis: const [
      'MzSliver.sectionDecoration',
      'MzSectionDecoration.builder',
      'MzSectionInfo',
    ],
    controls: [
      ControlSection(
        title: 'Background',
        children: [
          SwitchControl(
            label: 'Paint sections',
            value: _enabled,
            onChanged: (v) => setState(() => _enabled = v),
          ),
          ChoiceControl<SectionStyle>(
            label: 'Style',
            values: SectionStyle.values,
            value: _style,
            labelOf: (m) => m.label,
            onChanged: (m) => setState(() => _style = m),
          ),
          SliderControl(
            label: 'Start margin (0 = flush)',
            value: _startMargin,
            min: 0,
            max: 24,
            divisions: 12,
            onChanged: (v) => setState(() => _startMargin = v),
          ),
          SliderControl(
            label: 'End margin (0 = flush)',
            value: _endMargin,
            min: 0,
            max: 24,
            divisions: 12,
            onChanged: (v) => setState(() => _endMargin = v),
          ),
          SliderControl(
            label: 'Start indent / level',
            value: _startIndent,
            min: 0,
            max: 24,
            divisions: 12,
            onChanged: (v) => setState(() => _startIndent = v),
          ),
          SliderControl(
            label: 'End indent / level',
            value: _endIndent,
            min: 0,
            max: 24,
            divisions: 12,
            onChanged: (v) => setState(() => _endIndent = v),
          ),
          SliderControl(
            label: 'Top-start radius',
            value: _topStartRadius,
            min: 0,
            max: 24,
            divisions: 12,
            onChanged: (v) => setState(() => _topStartRadius = v),
          ),
          SliderControl(
            label: 'Top-end radius',
            value: _topEndRadius,
            min: 0,
            max: 24,
            divisions: 12,
            onChanged: (v) => setState(() => _topEndRadius = v),
          ),
          SliderControl(
            label: 'Bottom-start radius',
            value: _bottomStartRadius,
            min: 0,
            max: 24,
            divisions: 12,
            onChanged: (v) => setState(() => _bottomStartRadius = v),
          ),
          SliderControl(
            label: 'Bottom-end radius',
            value: _bottomEndRadius,
            min: 0,
            max: 24,
            divisions: 12,
            onChanged: (v) => setState(() => _bottomEndRadius = v),
          ),
          SwitchControl(
            label: 'Cover header',
            value: _coverHeader,
            onChanged: (v) => setState(() => _coverHeader = v),
          ),
          SwitchControl(
            label: 'Keep frame pinned',
            value: _followsPin,
            onChanged: (v) => setState(() => _followsPin = v),
          ),
          SwitchControl(
            label: 'Border on top',
            value: _borderOnTop,
            onChanged: (v) => setState(() => _borderOnTop = v),
          ),
          SwitchControl(
            label: 'Clip rows to decoration',
            value: _clipToDecoration,
            onChanged: (v) => setState(() => _clipToDecoration = v),
          ),
          ChoiceControl<TintMode>(
            label: 'Tint',
            values: TintMode.values,
            value: _mode,
            labelOf: (m) => m.label,
            onChanged: (m) => setState(() => _mode = m),
          ),
          SliderControl(
            label: 'Nesting levels',
            value: _levels,
            min: 1,
            max: 3,
            divisions: 2,
            onChanged: (v) => setState(() {
              _levels = v;
              _replan();
            }),
          ),
          SwitchControl(
            label: 'Grid layout',
            value: _grid,
            onChanged: (v) => setState(() {
              _grid = v;
              _replan();
            }),
          ),
        ],
      ),
    ],
    child: CustomScrollView(
      slivers: [
        MzSliver(
          delegate: _data,
          sectionDecoration: _decoration(context),
          layout: _grid
              ? const MzGridLayout(
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisExtent: 72,
                  ),
                  padding: EdgeInsets.all(8),
                )
              : const MzListLayout(),
        ),
      ],
    ),
  );
}
