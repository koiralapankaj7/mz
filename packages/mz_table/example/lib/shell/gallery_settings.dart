import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

/// App-wide gallery settings: the global toggles of the shell (theme,
/// direction, text scale, density, sample size) and the app-root theme
/// the theming pages edit.
///
/// Every table in the gallery takes its look from the app root: the
/// [MzTableTokens] tokens built from [brand], [themeMode], [density] and
/// [icons], plus [tableTheme] in an [MzTableTheme] above every page.
class GallerySettings extends ChangeNotifier {
  GallerySettings({this._rowCount = 500, this._themeMode = ThemeMode.light});

  /// Sample sizes offered by the shell.
  static const rowCounts = [20, 500, 5000, 50000];

  /// Brand colours offered by the theming page.
  static const brands = <String, Color>{
    'Indigo': Color(0xff3f51b5),
    'Teal': Color(0xff00897b),
    'Crimson': Color(0xffc62828),
    'Amber': Color(0xffff8f00),
    'Slate': Color(0xff455a64),
  };

  ThemeMode _themeMode;
  ThemeMode get themeMode => _themeMode;
  set themeMode(ThemeMode value) => _set(() => _themeMode = value);

  /// Whether the dark theme is in use.
  bool get isDark => _themeMode == ThemeMode.dark;

  TextDirection _direction = TextDirection.ltr;
  TextDirection get direction => _direction;
  set direction(TextDirection value) => _set(() => _direction = value);

  double _textScale = 1;
  double get textScale => _textScale;
  set textScale(double value) => _set(() => _textScale = value);

  MzTableDensity _density = MzTableDensity.standard;
  MzTableDensity get density => _density;
  set density(MzTableDensity value) => _set(() => _density = value);

  int _rowCount;

  /// Rows of sample data each page generates.
  int get rowCount => _rowCount;
  set rowCount(int value) => _set(() => _rowCount = value);

  Color _brand = brands.values.first;
  Color get brand => _brand;
  set brand(Color value) => _set(() => _brand = value);

  MzTableIcons _icons = const MzTableIcons();

  /// The tokens' icon set (sort, filter, menu, expand glyphs).
  MzTableIcons get icons => _icons;
  set icons(MzTableIcons value) => _set(() => _icons = value);

  MzTableThemeData _tableTheme = const MzTableThemeData();
  MzTableThemeData Function(MzTableColors colors)? _tableThemeBuilder;

  /// The app-root [MzTableTheme] every table reads, when no
  /// [tableThemeBuilder] is set. Setting it clears [tableThemeBuilder].
  MzTableThemeData get tableTheme => _tableTheme;
  set tableTheme(MzTableThemeData value) => _set(() {
    _tableTheme = value;
    _tableThemeBuilder = null;
  });

  /// Builds the app-root theme from the current colour tokens, so a brand
  /// or brightness change gives it new colours in the same frame; null
  /// uses [tableTheme].
  MzTableThemeData Function(MzTableColors colors)? get tableThemeBuilder =>
      _tableThemeBuilder;
  set tableThemeBuilder(MzTableThemeData Function(MzTableColors)? value) =>
      _set(() => _tableThemeBuilder = value);

  /// The app-root theme for [colors]: [tableThemeBuilder]'s, else
  /// [tableTheme] with full grid borders so every non-showcase gallery page
  /// clearly shows column and row extents.
  MzTableThemeData tableThemeFor(MzTableColors colors) {
    if (_tableThemeBuilder case final build?) return build(colors);
    if (_tableTheme.border != null) return _tableTheme;
    return _tableTheme.copyWith(
      border: MzTableBorder.all(BorderSide(color: colors.outline)),
    );
  }

  MzColumnResizing? Function(
    ValueChanged<MzColumnResizeEvent> onResize,
    MzTableColors colors,
  )?
  _columnResizing;

  /// The column resizing every gallery table takes (the table theme
  /// page's resize choices): resizing is each table's setting
  /// (`MzTable.columnResizing`), not the theme's. Null for the defaults.
  MzColumnResizing? Function(
    ValueChanged<MzColumnResizeEvent> onResize,
    MzTableColors colors,
  )?
  get columnResizing => _columnResizing;
  set columnResizing(
    MzColumnResizing? Function(
      ValueChanged<MzColumnResizeEvent> onResize,
      MzTableColors colors,
    )?
    value,
  ) => _set(() => _columnResizing = value);

  /// The column resizing of a table that reports to [onResize]:
  /// [columnResizing]'s, else the defaults.
  MzColumnResizing columnResizingFor(
    ValueChanged<MzColumnResizeEvent> onResize,
    MzTableColors colors,
  ) =>
      _columnResizing?.call(onResize, colors) ??
      MzColumnResizing(onResize: onResize);

  bool _semanticsDebugger = false;

  /// Whether Flutter's semantics debugger overlays the app.
  GalleryLook _look = GalleryLook.material;

  /// The look of the tokens and the table's built-in menus and dialogs.
  GalleryLook get look => _look;
  set look(GalleryLook value) => _set(() => _look = value);

  bool get semanticsDebugger => _semanticsDebugger;
  set semanticsDebugger(bool value) => _set(() => _semanticsDebugger = value);

  /// Restores the theming pages' defaults.
  void resetTheme() => _set(() {
    _brand = brands.values.first;
    _icons = const MzTableIcons();
    _tableTheme = const MzTableThemeData();
    _tableThemeBuilder = null;
    _columnResizing = null;
  });

  void _set(VoidCallback change) {
    change();
    notifyListeners();
  }
}

/// The gallery's look: which theme the [MzTableTokens] tokens come from.
enum GalleryLook {
  /// Material: tokens from the seeded Material theme
  /// (MzTableTokens.fromMaterial), the table's menus and dialogs in
  /// Material's look (MzMaterialTableTheme).
  material('Material'),

  /// Cupertino: tokens from a Cupertino theme (MzTableTokens.fromCupertino,
  /// iOS system blue), the table's own menus and dialogs (MzTableContextMenu
  /// and the other built-ins, in the tokens' colours).
  cupertino('Cupertino');

  const GalleryLook(this.label);

  final String label;
}

/// Provides [GallerySettings] to the gallery; rebuilds dependents when a
/// setting changes.
class GallerySettingsScope extends InheritedNotifier<GallerySettings> {
  const GallerySettingsScope({
    required GallerySettings settings,
    required super.child,
    super.key,
  }) : super(notifier: settings);

  /// The settings in scope.
  static GallerySettings of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<GallerySettingsScope>()!
      .notifier!;

  /// The settings in scope, without rebuilding on changes.
  static GallerySettings read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<GallerySettingsScope>()!.notifier!;
}
