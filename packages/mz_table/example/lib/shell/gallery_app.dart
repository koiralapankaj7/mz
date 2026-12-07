import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/shell/catalog.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';
import 'package:mz_table_example/shell/gallery_shell.dart';

/// The mz_table feature gallery.
///
/// The app root owns the look: a Material theme seeded from the brand
/// colour, the [MzTableTokens] tokens derived from it, or from a Cupertino
/// theme in the Cupertino look (density and icons from the gallery
/// settings), and the table themes every table reads. Pages build their
/// tables without colours of their own.
///
/// Both tables read the one [MzTableTheme] (with its [MzTableTokens]).
/// The gallery's table theme ([GallerySettings.tableTheme]) is the
/// app-root [MzTableTheme].
class GalleryApp extends StatefulWidget {
  const GalleryApp({
    this.settings,
    this.initialPageId,
    this.entries,
    this.title = 'mz_table',
    super.key,
  });

  /// Settings to start from (tests pass a small row count).
  final GallerySettings? settings;

  /// The page shown first; the first catalog page when null.
  final String? initialPageId;

  /// The pages; [galleryEntries] when null.
  final List<GalleryEntry>? entries;

  /// The package the gallery shows, in the window and page titles
  /// (mz_timeline's example shows its pages in this gallery).
  final String title;

  @override
  State<GalleryApp> createState() => _GalleryAppState();
}

class _GalleryAppState extends State<GalleryApp> {
  late final GallerySettings _settings = widget.settings ?? GallerySettings();
  final Map<
    (ThemeData, GalleryLook, MzTableDensity, MzTableIcons),
    MzTableTokens
  >
  _tokens = {};

  @override
  void dispose() {
    if (widget.settings == null) _settings.dispose();
    super.dispose();
  }

  ThemeData _theme(Brightness brightness) => ThemeData(
    colorSchemeSeed: _settings.brand,
    brightness: brightness,
    visualDensity: switch (_settings.density) {
      MzTableDensity.compact => VisualDensity.compact,
      MzTableDensity.standard => VisualDensity.standard,
      MzTableDensity.comfortable => VisualDensity.comfortable,
    },
  );

  static MzTableTokens _cupertinoTokens(CupertinoThemeData theme) {
    final dark = theme.brightness == Brightness.dark;
    Color pick(CupertinoDynamicColor c) => dark ? c.darkColor : c.color;
    Color pickContrast(CupertinoDynamicColor c) =>
        dark ? c.darkHighContrastColor : c.highContrastColor;
    final neutral = dark ? MzTableColors.neutralDark : MzTableColors.neutral;
    return MzTableTokens(
      colors: MzTableColors(
        primary: theme.primaryColor,
        onPrimary: theme.primaryContrastingColor,
        surface: theme.scaffoldBackgroundColor,
        onSurface: theme.textTheme.textStyle.color ?? neutral.onSurface,
        surfaceVariant: theme.barBackgroundColor,
        outline: pick(CupertinoColors.separator),
        error: pickContrast(CupertinoColors.systemRed),
        success: pickContrast(CupertinoColors.systemGreen),
        warning: pickContrast(CupertinoColors.systemOrange),
        shadow: neutral.shadow,
      ),
      typography: MzTableTypography(
        body: theme.textTheme.textStyle,
        label: theme.textTheme.actionTextStyle,
        caption: theme.textTheme.tabLabelTextStyle,
      ),
    );
  }

  MzTableTokens _tokensOf(BuildContext context, ThemeData theme) {
    final look = _settings.look;
    final key = (theme, look, _settings.density, _settings.icons);
    if (_tokens.length > 8) _tokens.clear();
    return _tokens[key] ??= switch (look) {
      GalleryLook.material => mzTableTokensFromMaterial(theme),
      GalleryLook.cupertino => _cupertinoTokens(
        // Resolved as CupertinoTheme.of resolves it, for this brightness.
        CupertinoThemeData(brightness: theme.brightness).resolveFrom(context),
      ),
    }.copyWith(density: _settings.density, icons: _settings.icons);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _settings,
    builder: (context, _) => MaterialApp(
      title: '${widget.title} gallery',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: _settings.themeMode,
      showSemanticsDebugger: _settings.semanticsDebugger,
      builder: (context, child) => GallerySettingsScope(
        settings: _settings,
        child: Directionality(
          textDirection: _settings.direction,
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(_settings.textScale)),
            child: Builder(
              builder: (context) {
                final tokens = _tokensOf(context, Theme.of(context));
                return MzTableTheme(
                  data: _settings
                      .tableThemeFor(tokens.colors)
                      .copyWith(tokens: tokens),
                  // The table's built-in menus, dialogs, chips and boxes
                  // in Material's look (package:mz_table/material.dart),
                  // or their own in the Cupertino look.
                  child: switch (_settings.look) {
                    GalleryLook.material => MzMaterialTableTheme(child: child!),
                    GalleryLook.cupertino => child!,
                  },
                );
              },
            ),
          ),
        ),
      ),
      home: GalleryShell(
        entries: widget.entries ?? galleryEntries,
        initialPageId: widget.initialPageId,
        title: widget.title,
      ),
    ),
  );
}
