import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

/// The same table under light and dark tokens, side by side or animated
/// between them.
class DarkModePage extends StatefulWidget {
  const DarkModePage({super.key});

  @override
  State<DarkModePage> createState() => _DarkModePageState();
}

enum _View { sideBySide, animated }

/// Where the tokens of the side-by-side tables come from.
enum _Source {
  material('MzTableTokens.fromMaterial(ThemeData(colorSchemeSeed: brand))'),
  cupertino('MzTableTokens.fromCupertino(CupertinoThemeData(brightness))'),
  neutral('MzTableTokens.fallback / fallbackDark (MzTableColors.neutral*)');

  const _Source(this.label);

  final String label;
}

class _DarkModePageState extends State<DarkModePage> {
  _View _view = _View.sideBySide;
  _Source _source = _Source.material;
  bool _followGlobal = true;
  bool _localDark = false;
  double _durationMs = 600;
  bool _tableExtension = true;

  /// Material themes by brand and brightness, so their tokens (cached per
  /// ThemeData by [MzTableTokens.fromMaterial]) stay identical between
  /// builds.
  final Map<(Color, Brightness), ThemeData> _themes = {};

  ThemeData _theme(Color brand, Brightness brightness) =>
      _themes[(brand, brightness)] ??= ThemeData(
        colorSchemeSeed: brand,
        brightness: brightness,
      );

  /// The table theme the animated view puts in [ThemeData.extensions]:
  /// colours from the theme's own tokens, so [MzTableThemeData.lerp]
  /// interpolates them while [AnimatedTheme] runs.
  static MzTableThemeData _extensionOf(ThemeData theme) {
    final colors = MzTableColors.fromColorScheme(theme.colorScheme);
    return MzTableThemeData(
      color: colors.surface,
      headerTheme: MzTableRowThemeData(
        decoration: MzRowDecoration(color: colors.surfaceVariant),
      ),
      border: MzTableBorder.horizontal(BorderSide(color: colors.outline)),
      headerCellTheme: MzTableHeaderCellThemeData(
        sortIconColor: colors.primary,
      ),
      toggleTheme: MzTableToggleThemeData(iconColor: colors.primary),
    );
  }

  Widget _pane(GallerySettings settings, Brightness brightness) {
    final theme = _theme(settings.brand, brightness);
    final dark = brightness == Brightness.dark;
    return Theme(
      data: theme,
      // Under the Theme, so Cupertino colours resolve for its brightness.
      child: Builder(
        builder: (context) {
          final tokens = switch (_source) {
            _Source.material => MzTableTokens.fromMaterial(theme),
            _Source.cupertino => MzTableTokens.fromCupertino(
              CupertinoThemeData(brightness: brightness).resolveFrom(context),
            ),
            _Source.neutral =>
              dark ? MzTableTokens.fallbackDark : MzTableTokens.fallback,
          }.copyWith(density: settings.density, icons: settings.icons);
          return MzTableTheme.merge(
            data: MzTableThemeData(tokens: tokens),
            // Material gives the cells the theme's DefaultTextStyle: the
            // table paints text in the ambient style, not a token colour.
            child: Material(
              color: tokens.colors.surface,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      dark ? 'Dark tokens' : 'Light tokens',
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(color: tokens.colors.onSurface),
                    ),
                  ),
                  Expanded(child: _ThemedTable(key: ValueKey(brightness))),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _animated(BuildContext context, GallerySettings settings) {
    final brightness = _followGlobal
        ? Theme.of(context).brightness
        : (_localDark ? Brightness.dark : Brightness.light);
    final base = _theme(settings.brand, brightness);
    final target = _tableExtension
        ? base.copyWith(extensions: [MzTableThemeExtension(_extensionOf(base))])
        : base;
    return AnimatedTheme(
      data: target,
      duration: Duration(milliseconds: _durationMs.round()),
      child: Builder(
        builder: (context) {
          // Every frame of the animation: lerped ThemeData → lerped tokens
          // (MzTableTokens.lerp) and a lerped table extension
          // (MzTableThemeData.lerp), passed on as the page's MzTableTheme
          // (the app-root MzTableTheme would otherwise win over it).
          final theme = Theme.of(context);
          final extension = theme.extension<MzTableThemeExtension>()?.data;
          final tokens = MzTableTokens.fromMaterial(theme)
              .copyWith(density: settings.density, icons: settings.icons);
          return MzTableTheme(
            data: settings
                .tableThemeFor(tokens.colors)
                .merge(extension)
                .copyWith(tokens: tokens),
            child: Material(
              color: tokens.colors.surface,
              child: const _ThemedTable(key: ValueKey('animated')),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = GallerySettingsScope.of(context);
    return GalleryPage(
      title: 'Light & dark',
      description:
          'Tables take every colour from the MzTableColors of the nearest '
          'MzTableTheme, so one table follows any brightness. Side by side: '
          'the same table under a local Theme + MzTableTheme built from '
          'ThemeData(brightness: light / dark, colorSchemeSeed: brand) '
          '(MzTableTokens.fromMaterial), or from the neutral fallbacks '
          'MzTableColors.neutral / neutralDark (MzTableTokens.fallback / '
          'fallbackDark, used when no Material or Cupertino theme is '
          'around), or from a Cupertino theme (MzTableTokens.fromCupertino; '
          'the Look menu in the top bar puts the whole gallery in it). '
          'Animated: flip "Dark" (or the global theme button in '
          'the top bar) and AnimatedTheme lerps the ThemeData; the tokens '
          'lerp (MzTableTokens.lerp / MzTableColors.lerp) and an '
          'MzTableThemeExtension lerps (MzTableThemeData.lerp: '
          'colours and sizes interpolate, decorations and borders switch '
          'half-way). Slow the duration down to watch it. Click rows to see '
          'the selection colour in both.',
      table: switch (_view) {
        _View.sideBySide => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _pane(settings, Brightness.light)),
            const SizedBox(width: 8),
            Expanded(child: _pane(settings, Brightness.dark)),
          ],
        ),
        _View.animated => _animated(context, settings),
      },
      controls: [
        ControlSection(
          title: 'View',
          children: [
            ChoiceControl<_View>(
              label: 'Layout',
              value: _view,
              options: const {
                _View.sideBySide: 'Light and dark side by side',
                _View.animated: 'One table, animated switch',
              },
              onChanged: (v) => setState(() => _view = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Side by side',
          children: [
            ChoiceControl<_Source>(
              label: 'Token source',
              help: 'MzTableTheme.merge(data: MzTableThemeData(tokens: ...))',
              value: _source,
              options: {for (final s in _Source.values) s: s.label},
              onChanged: (v) => setState(() => _source = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Animated',
          children: [
            SwitchControl(
              label: 'Follow the global theme button',
              help: 'GallerySettings.themeMode (top bar)',
              value: _followGlobal,
              onChanged: (v) => setState(() => _followGlobal = v),
            ),
            SwitchControl(
              label: 'Dark',
              help: _followGlobal
                  ? 'flips the app-root themeMode'
                  : 'page-local AnimatedTheme only',
              value: _followGlobal ? settings.isDark : _localDark,
              onChanged: (v) {
                if (_followGlobal) {
                  settings.themeMode = v ? ThemeMode.dark : ThemeMode.light;
                } else {
                  setState(() => _localDark = v);
                }
              },
            ),
            SliderControl(
              label: 'AnimatedTheme duration',
              value: _durationMs,
              min: 100,
              max: 3000,
              divisions: 29,
              format: (v) => '${v.round()} ms',
              onChanged: (v) => setState(() => _durationMs = v),
            ),
            SwitchControl(
              label: 'MzTableThemeExtension',
              help: 'ThemeData(extensions: [MzTableThemeExtension(...)])',
              value: _tableExtension,
              onChanged: (v) => setState(() => _tableExtension = v),
            ),
            const HintControl(
              'MzTableTheme.of reads the nearest MzTableTheme; the '
              'ThemeData extension reaches it through MzMaterialTableTheme, '
              'under the MzTableTheme of the gallery root, which wins over '
              'it, so this page re-provides the lerped extension '
              'as its own MzTableTheme to let it win. The global button '
              'animates every page the same way through MaterialApp’s '
              'built-in AnimatedTheme.',
            ),
          ],
        ),
      ],
    );
  }
}

/// An employee table that takes its colours from the [MzTableTokens] around it.
class _ThemedTable extends StatefulWidget {
  const _ThemedTable({super.key});

  @override
  State<_ThemedTable> createState() => _ThemedTableState();
}

class _ThemedTableState extends State<_ThemedTable> with EmployeeTableData {
  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.name(pin: MzColumnPin.leading),
    columns.department(),
    columns.level(),
    columns.salary(),
    columns.rating(),
    columns.utilization(),
    columns.active(),
  ];

  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      IndexTableData<Employee>(
        keyOf: (e) => '${e.id}',
        copy: (e) => e.copy(),
        columns: buildColumns(columns),
        items: items,
        sortKeys: const [MzSortKey('name')],
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => MzTable(
    delegate: data.rows,
    columns: data.columns,
    columnHiding: columnHiding,
    pinning: tablePinning,
    controller: controller,
    sorting: data.sorting,
    columnResizing: columnResizing,
    navigation: const MzTableNavigation.rows(),
  );
}
