import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Theming: everything the sliver paints (dividers, section backgrounds,
/// drop indicators) takes plain colours, so pages pass colours from the
/// app theme. Changing the seed or brightness restyles every page.
class ThemingPage extends StatefulWidget {
  /// Creates the page.
  const ThemingPage({super.key});

  @override
  State<ThemingPage> createState() => _ThemingPageState();
}

class _ThemingPageState extends State<ThemingPage> {
  SectionPlan _plan = SectionPlan([]);
  MzSliverChildDelegate? _data;
  int _count = -1;
  bool _skeletons = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount;
    if (count != _count) {
      _count = count;
      _plan = SectionPlan.grouped(
        itemCount: count,
        levels: 3,
        groupSize: 5,
        fanout: 2,
        footers: true,
      );
      _data = null;
    }
  }

  /// Rows rebuild on theme changes through `Theme.of`, so one instance per
  /// structure is enough.
  MzSliverChildDelegate get _rows => _data ??= _plan.toData(
    itemBuilder: (context, i) => _skeletons && _plan[i].isItem
        ? const RowSkeleton(height: kPersonRowExtent)
        : buildPlanItem(_plan[i], opaqueRows: false),
    extentAt: (i) => _plan[i].isItem ? kPersonRowExtent : null,
  );

  @override
  Widget build(BuildContext context) {
    final settings = GalleryScope.of(context);
    final palette = GalleryPalette.of(context);
    return DemoPage(
      title: 'Theming',
      description:
          'mz_sliver has no theme of its own: dividers, section backgrounds '
          'and drop indicators take colours, rows are your widgets. The '
          'gallery derives every colour from the app theme (a ThemeExtension '
          'built from the colour scheme), so this page restyles all pages.',
      tryThis: const [
        'pick another seed colour',
        'toggle dark mode',
        'show skeleton placeholders',
      ],
      apis: const [
        'MzSectionDecoration.builder',
        'MzSliverDivider',
        'ThemeExtension',
      ],
      controls: [
        ControlSection(
          title: 'App theme',
          children: [
            ChoiceControl<String>(
              label: 'Seed colour',
              values: GallerySettings.seedColors.keys.toList(),
              value: GallerySettings.seedColors.entries
                  .firstWhere(
                    (e) => e.value == settings.seedColor,
                    orElse: () => GallerySettings.seedColors.entries.first,
                  )
                  .key,
              onChanged: (name) =>
                  settings.seedColor = GallerySettings.seedColors[name]!,
            ),
            ChoiceControl<ThemeMode>(
              label: 'Brightness',
              values: const [ThemeMode.light, ThemeMode.dark],
              value: settings.themeMode,
              labelOf: (m) => m.name,
              onChanged: (m) => settings.themeMode = m,
            ),
            SwitchControl(
              label: 'Skeleton rows',
              value: _skeletons,
              onChanged: (v) => setState(() {
                _skeletons = v;
                _data = null;
              }),
            ),
          ],
        ),
        ControlSection(
          title: 'Palette',
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final color in [
                  ...palette.headerBackgrounds,
                  ...palette.sectionTints,
                  ...palette.tileColors,
                  palette.divider,
                  palette.placeholder,
                ])
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: palette.divider),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ],
      child: CustomScrollView(
        slivers: [
          MzSliver(
            delegate: _rows,
            sectionDecoration: MzSectionDecoration.builder(
              (section) => MzSectionDecoration(
                decoration: BoxDecoration(
                  color: palette.sectionTint(section.depth),
                ),
              ),
            ),
            layout: MzListLayout(
              divider: MzSliverDivider(color: palette.divider, indent: 54),
            ),
          ),
        ],
      ),
    );
  }
}
