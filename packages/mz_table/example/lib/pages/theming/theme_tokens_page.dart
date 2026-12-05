import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

/// The app-root design tokens ([MzTableTokens]): the brand colour the Material
/// theme is seeded from, the [MzTableColors] every table derives its
/// colours from, and the [MzTableIcons] its glyphs come from.
class ThemeTokensPage extends StatefulWidget {
  const ThemeTokensPage({super.key});

  @override
  State<ThemeTokensPage> createState() => _ThemeTokensPageState();
}

/// The icon sets offered for [MzTableTokens.icons].
enum _IconChoice {
  material('Material defaults (const MzTableIcons())'),
  alternative('Alternative glyphs (MzTableIcons(sortAscending: ...))'),
  builder('Custom builder (MzTableIcons(builder: ...))');

  const _IconChoice(this.label);

  final String label;

  MzTableIcons get icons => switch (this) {
    _IconChoice.material => const MzTableIcons(),
    _IconChoice.alternative => GalleryIconSets.alternative,
    _IconChoice.builder => GalleryIconSets.circled,
  };

  static _IconChoice of(MzTableIcons icons) => values.firstWhere(
    (choice) => choice.icons == icons,
    orElse: () => _IconChoice.material,
  );
}

/// Icon sets of the tokens page; public so other theming pages may reuse
/// them.
abstract final class GalleryIconSets {
  /// Other Material glyphs for every role.
  static const alternative = MzTableIcons(
    expand: Icons.add_box_outlined,
    collapse: Icons.indeterminate_check_box_outlined,
    sortAscending: Icons.north,
    sortDescending: Icons.south,
    filter: Icons.filter_list,
    menu: Icons.menu,
    dragHandle: Icons.drag_handle,
    firstPage: Icons.skip_previous,
    previousPage: Icons.navigate_before,
    nextPage: Icons.navigate_next,
    lastPage: Icons.skip_next,
    search: Icons.manage_search,
    clear: Icons.backspace_outlined,
  );

  /// The default glyphs drawn by [circled]: a tinted disc behind each.
  static const circled = MzTableIcons(builder: circledIcon);

  /// An [MzTableIconBuilder]: the glyph on a disc tinted with the tokens'
  /// primary colour. A static method, so the set stays equal between
  /// builds.
  static Widget circledIcon(
    BuildContext context,
    MzTableIconRole role,
    IconData data, {
    double? size,
    Color? color,
  }) {
    final colors = MzTableTokens.of(context).colors;
    final extent = size ?? 18;
    return Container(
      key: ValueKey('circled-${role.name}'),
      width: extent,
      height: extent,
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(data, size: extent * 0.7, color: color ?? colors.primary),
    );
  }
}

class _ThemeTokensPageState extends State<ThemeTokensPage>
    with EmployeeTableData {
  bool _filtered = false;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      IndexTableData<Employee>(
        keyOf: (e) => '${e.id}',
        copy: (e) => e.copy(),
        columns: buildColumns(columns),
        items: items,
        sortKeys: const [MzSortKey('name')],
        groupBy: const ['department'],
      );

  void _setFiltered(bool on) {
    setState(() => _filtered = on);
    data.onFilterChanged(
      MzFilterChange(
        MzColumnFilterInput(columnId: 'city', text: on ? 'a' : null),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final settings = GallerySettingsScope.of(context);
    final tokens = MzTableTokens.of(context);
    final brightness = Theme.of(context).brightness.name;
    final brands = {
      for (final MapEntry(:key, :value) in GallerySettings.brands.entries)
        value: key,
      if (!GallerySettings.brands.containsValue(settings.brand))
        settings.brand: 'Custom',
    };
    return GalleryPage(
      title: 'Design tokens (MzTableTokens)',
      description:
          'The look of every table comes from the app root: GalleryApp '
          'seeds a Material ThemeData from the brand colour, derives '
          'MzTableTokens.fromMaterial(theme).copyWith(density, icons) into an '
          'MzTableTheme, and every MzTable derives its colours from those '
          'MzTableColors (MzTableThemeData.fromTokens). The controls on the '
          'right edit those app-root settings, so EVERY page of the gallery '
          'changes, not just this one. Pick a brand and watch the swatches, '
          'the focus highlight (click rows) and the hover tint follow; pick an '
          'icon set and look at the sort arrow on Name, the menu glyph '
          '(hover a header), the filter glyph (switch on the City filter) '
          'and the group expand markers (click a Department group row). '
          '"Reset theme" restores the defaults.',
      table: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        filtering: data.filtering(filterRow: false),
        grouping: data.grouping(),
        columnResizing: columnResizing,
        columnMenu: const MzColumnMenu(filterDialog: true, columnChooser: true),
        navigation: const MzTableNavigation.rows(),
      ),
      controls: [
        ControlSection(
          title: 'Brand (app root)',
          children: [
            ChoiceControl<Color>(
              label: 'Brand colour',
              help: 'ThemeData(colorSchemeSeed:) → MzTableTokens.fromMaterial',
              value: settings.brand,
              options: brands,
              onChanged: (v) => settings.brand = v,
            ),
            HintControl(
              'Light / dark comes from the global theme button in the top '
              'bar (themeMode); MzTableColors.fromColorScheme maps the '
              'scheme: surfaceVariant = surfaceContainerHighest, outline = '
              'outlineVariant, success / warning from MzTableColors.neutral '
              '(or neutralDark). Brightness now: $brightness.',
            ),
          ],
        ),
        ControlSection(
          title: 'Icons (MzTableTokens.icons)',
          children: [
            ChoiceControl<_IconChoice>(
              label: 'Icon set',
              help: 'GallerySettings.icons → MzTableTokens.icons',
              value: _IconChoice.of(settings.icons),
              options: {for (final c in _IconChoice.values) c: c.label},
              onChanged: (v) => settings.icons = v.icons,
            ),
            const HintControl(
              'The builder renders header icons (sort, filter, menu, '
              'column-group toggles) and group-row expand markers through '
              'MzTableIcons.builder.',
            ),
            SwitchControl(
              label: 'Filter City (shows the filter icon)',
              help: "a filter on City: MzColumnFilterInput(text: 'a')",
              value: _filtered,
              onChanged: _setFiltered,
            ),
            ActionsControl(
              actions: {
                'Collapse groups': data.collapseAll,
                'Expand groups': () => data.collapseAll(collapsed: false),
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Resolved colour tokens',
          children: [_Swatches(colors: tokens.colors)],
        ),
        ControlSection(
          title: 'Other tokens',
          children: [_TokenReadout(tokens: tokens)],
        ),
        ControlSection(
          title: 'Reset',
          children: [
            ActionsControl(actions: {'Reset theme': settings.resetTheme}),
            const HintControl(
              'GallerySettings.resetTheme(): brand, icons and the app-root '
              'MzTableThemeData back to their defaults.',
            ),
          ],
        ),
      ],
    );
  }
}

/// A swatch per [MzTableColors] colour, with its name and hex value.
class _Swatches extends StatelessWidget {
  const _Swatches({required this.colors});

  final MzTableColors colors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = {
      'primary': colors.primary,
      'onPrimary': colors.onPrimary,
      'surface': colors.surface,
      'onSurface': colors.onSurface,
      'surfaceVariant': colors.surfaceVariant,
      'outline': colors.outline,
      'error': colors.error,
      'success': colors.success,
      'warning': colors.warning,
      'shadow': colors.shadow,
      'selection': colors.selection,
      'hover': colors.hover,
      'focus': colors.focus,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final MapEntry(key: name, value: color) in entries.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Container(
                  key: ValueKey('swatch-$name'),
                  width: 28,
                  height: 20,
                  decoration: BoxDecoration(
                    color: color,
                    border: Border.all(color: colors.outline),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name,
                    style: theme.textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  _hex(color),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  static String _hex(Color color) =>
      '#${color.toARGB32().toRadixString(16).padLeft(8, '0')}';
}

/// Typography, radii, spacing, density and motion of [tokens].
class _TokenReadout extends StatelessWidget {
  const _TokenReadout({required this.tokens});

  final MzTableTokens tokens;

  @override
  Widget build(BuildContext context) {
    String style(TextStyle? s) => s == null
        ? 'null'
        : '${s.fontSize?.toStringAsFixed(0) ?? '-'}px '
              'w${s.fontWeight?.value ?? 400}';
    final t = tokens.typography;
    final r = tokens.radii;
    final m = tokens.motion;
    final table = MzTableTheme.of(context);
    return SelectableText(
      'typography.body:    ${style(t.body)}\n'
      'typography.label:   ${style(t.label)}\n'
      'typography.caption: ${style(t.caption)}\n'
      'radii: small ${r.small}, medium ${r.medium}, large ${r.large}\n'
      'spacing: ${tokens.spacing}\n'
      'density: ${tokens.density.name} '
      '(row ${table.rowHeight.toStringAsFixed(0)} px, '
      'header ${table.headerHeight.toStringAsFixed(0)} px)\n'
      'motion: ${m.short.inMilliseconds} / ${m.medium.inMilliseconds} / '
      '${m.long.inMilliseconds} ms',
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(fontFamily: 'monospace'),
    );
  }
}
