import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart'
    show MzTableTokens, mzAmbientTableTokensOf;

/// Provides [MzTableThemeData] (and its design [MzTableThemeData.tokens]) to
/// the tables below it, over the defaults derived from the ambient
/// [MzTableTokens] ([MzTableTheme.of]).
///
/// Follows `DataTableTheme` (material/data_table_theme.dart) and
/// [IconTheme]: the nearest [MzTableTheme] wins, and an inner one replaces
/// an outer one rather than adding to it. Use [MzTableTheme.merge] to add
/// to the theme already in scope.
///
/// Routes opened from inside the theme (dialogs, menus, side sheets) keep
/// it: [InheritedTheme.capture] carries the nearest [MzTableTheme] into
/// them.
///
/// See also:
///
///  * [MzTableThemeData], the data this widget provides.
///  * [MzTableTokens], the design tokens carried in [MzTableThemeData.tokens].
///  * [MzTableTheme.of], which resolves the theme in effect.
class MzTableTheme extends InheritedTheme {
  /// Applies [data] to the tables in [child].
  const MzTableTheme({required this.data, required super.child, super.key});

  /// Creates a theme that merges [data] over the [MzTableTheme] already in
  /// scope ([MzTableThemeData.merge]) and applies the result to [child].
  static Widget merge({
    required MzTableThemeData data,
    required Widget child,
    Key? key,
  }) => Builder(
    key: key,
    builder: (context) =>
        MzTableTheme(data: maybeOf(context)?.merge(data) ?? data, child: child),
  );

  /// The theme data.
  final MzTableThemeData data;

  /// The table theme in effect at [context]: [MzTableThemeData.fromTokens]
  /// of the tokens in scope (the nearest [MzTableTheme]'s
  /// [MzTableThemeData.tokens], else the ambient Material, Cupertino or
  /// fallback [MzTableTokens]) with the nearest [MzTableTheme] on top (see
  /// [maybeOf]; use [merge] to add to an outer theme instead of replacing
  /// it), as `DataTableTheme.of` resolves a `DataTableThemeData`.
  ///
  /// It returns a new object on each call. A table keeps the one it
  /// resolved while the inputs are the same objects, as `ScrollableState`
  /// keeps its `_configuration`.
  static MzTableThemeData of(BuildContext context) {
    final local = maybeOf(context);
    final tokens = local?.tokens ?? mzAmbientTableTokensOf(context);
    final base = MzTableThemeData.fromTokens(tokens);
    return local == null ? base : base.merge(local);
  }

  /// The data of the nearest [MzTableTheme] above [context], or null
  /// without one. Widgets resolve the full theme with [MzTableTheme.of].
  static MzTableThemeData? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MzTableTheme>()?.data;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      MzTableTheme(data: data, child: child);

  @override
  bool updateShouldNotify(MzTableTheme oldWidget) => data != oldWidget.data;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    data.debugFillProperties(properties);
  }
}

/// The theme of a table's rows, mixed into the table's State as
/// `EditableTextState` mixes in its role parts: `MzTableTheme.of` with the
/// rows' text style (the ambient `DefaultTextStyle`) and their heights
/// grown for the text scale, resolved as the dependencies change (R12).
@internal
mixin MzTableThemeResolution on State<MzSliverTable> {
  final MzTableThemeCache _themeCache = MzTableThemeCache();

  /// The table's theme, its heights grown for the text scale.
  MzTableThemeData get theme => _themeCache.theme;

  /// The rows' text style: the ambient `DefaultTextStyle`.
  TextStyle get textStyle => _themeCache.textStyle;

  /// The text scale of the rows' text.
  TextScaler get textScaler => _themeCache.textScaler;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _themeCache.resolve(context);
  }
}

/// Memoized [MzTableTheme.of] grown for the ambient text scale
/// ([mzTableThemeWithTextScale]), re-resolved only when the ambient
/// [MzTableTokens], [MzTableThemeData], [TextScaler] or [DefaultTextStyle]
/// changes.
@internal
final class MzTableThemeCache {
  MzTableTokens? _tokens;
  MzTableThemeData? _tableTheme;
  TextScaler? _scaler;
  TextStyle? _ambient;
  MzTableThemeData? _theme;

  /// The theme from the last [resolve].
  MzTableThemeData get theme => _theme!;

  /// The ambient text style from the last [resolve].
  TextStyle get textStyle => _ambient!;

  /// The text scale from the last [resolve].
  TextScaler get textScaler => _scaler ?? TextScaler.noScaling;

  /// The resolved theme at [context]'s text scale.
  MzTableThemeData resolve(BuildContext context) {
    final tableTheme = MzTableTheme.maybeOf(context);
    final tokens = tableTheme?.tokens ?? mzAmbientTableTokensOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final ambient = DefaultTextStyle.of(context).style;
    // The tokens, the table theme and the ambient text style are values
    // (`==` by their fields), compared as `RichText.updateRenderObject`
    // compares its style: a `DefaultTextStyle.merge` above the table that
    // makes an equal style again on each build changes nothing.
    if (_theme case final theme?
        when tokens == _tokens &&
            tableTheme == _tableTheme &&
            scaler == _scaler &&
            ambient == _ambient) {
      return theme;
    }
    _tokens = tokens;
    _tableTheme = tableTheme;
    _scaler = scaler;
    _ambient = ambient;
    final base = MzTableThemeData.fromTokens(tokens);
    return _theme = mzTableThemeWithTextScale(
      tableTheme == null ? base : base.merge(tableTheme),
      ambient,
      scaler,
    );
  }
}
