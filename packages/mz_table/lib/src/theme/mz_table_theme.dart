/// @docImport 'package:material_ui/material_ui.dart';
/// @docImport 'package:mz_table/src/material/mz_material_table_slots.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_animated_table_theme.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_slots.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart'
    show MzTableTokens, mzAmbientTableTokensOf;

/// Applies an [MzTableThemeData] to descendant [MzTable] and [MzSliverTable]
/// widgets.
///
/// Follows the inheritance model of [DataTableTheme] and [IconTheme]: the
/// nearest enclosing [MzTableTheme] wins, and a nested [MzTableTheme] replaces
/// an outer one rather than merging with it. To layer overrides onto an
/// existing ancestor theme, consider [MzTableTheme.merge].
///
/// Because [MzTableTheme] extends [InheritedTheme], routes opened from inside
/// the subtree (such as dialogs, menus, and side sheets) inherit the theme
/// automatically through [InheritedTheme.capture].
///
/// ```dart
/// MzTableTheme(
///   data: const MzTableThemeData(
///     dataRowHeight: 40,
///     border: MzTableBorder.horizontal(BorderSide(color: Color(0xFFD5D8DC))),
///   ),
///   child: table,
/// )
/// ```
///
/// See also:
///
///  * [MzTableThemeData], which holds the theme values applied by this widget.
///  * [MzAnimatedTableTheme], which smoothly animates transitions between theme
///    values.
///  * [MzTableTokens], the design tokens carried in [MzTableThemeData.tokens].
///  * [MzMaterialTableTheme], which bridges Material [ThemeData] and
///    [MzTableThemeExtension] into [MzTableTheme] and [MzTableSlots].
class MzTableTheme extends InheritedTheme {
  /// Creates an [MzTableTheme] that applies [data] to descendant tables in
  /// [child].
  const MzTableTheme({required this.data, required super.child, super.key});

  /// Creates a widget that merges [data] over the nearest enclosing
  /// [MzTableTheme] and applies the result to [child].
  ///
  /// Non-null fields in [data] override the corresponding fields from the
  /// ancestor theme via [MzTableThemeData.merge]. If no ancestor [MzTableTheme]
  /// exists, [data] is applied directly.
  static Widget merge({
    required MzTableThemeData data,
    required Widget child,
    Key? key,
  }) => Builder(
    key: key,
    builder: (context) =>
        MzTableTheme(data: maybeOf(context)?.merge(data) ?? data, child: child),
  );

  /// The table styling defaults provided to descendant widgets.
  final MzTableThemeData data;

  /// Returns the effective [MzTableThemeData] for [context].
  ///
  /// Resolves defaults via [MzTableThemeData.fromTokens] using the nearest
  /// [MzTableTheme]'s [MzTableThemeData.tokens] when set, or the ambient
  /// platform-brightness fallback [MzTableTokens] otherwise, and merges the
  /// nearest [MzTableTheme]'s data over those defaults. Registers [context] as
  /// a dependent of the nearest [MzTableTheme] (and [MediaQuery] platform
  /// brightness when falling back to ambient tokens).
  ///
  /// Returns a newly constructed [MzTableThemeData] on each call.
  static MzTableThemeData of(BuildContext context) {
    final local = maybeOf(context);
    final tokens = local?.tokens ?? mzAmbientTableTokensOf(context);
    final base = MzTableThemeData.fromTokens(tokens);
    return local == null ? base : base.merge(local);
  }

  /// Returns the [MzTableThemeData] from the closest [MzTableTheme] ancestor
  /// enclosing [context], or `null` if none exists.
  ///
  /// Registers [context] as a dependent of the ancestor [MzTableTheme]. To
  /// obtain a fully resolved theme including token-derived defaults, call
  /// [MzTableTheme.of].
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

/// Mixin that resolves and caches the effective [MzTableThemeData],
/// [DefaultTextStyle], and [TextScaler] for an [MzSliverTable] state.
@internal
mixin MzTableThemeResolution on State<MzSliverTable> {
  final MzTableThemeCache _themeCache = MzTableThemeCache();

  /// The resolved table theme with row heights scaled for the ambient text
  /// scale.
  MzTableThemeData get theme => _themeCache.theme;

  /// The ambient [DefaultTextStyle] text style resolved during the last
  /// dependency update.
  TextStyle get textStyle => _themeCache.textStyle;

  /// The ambient [TextScaler] resolved during the last dependency update.
  TextScaler get textScaler => _themeCache.textScaler;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _themeCache.resolve(context);
  }
}

/// Memoizes the resolved [MzTableThemeData] scaled for the ambient
/// [TextScaler] via [mzTableThemeWithTextScale].
///
/// Recomputes only when the ambient [MzTableTokens], [MzTableThemeData],
/// [TextScaler], or [DefaultTextStyle] changes by value.
@internal
final class MzTableThemeCache {
  MzTableTokens? _tokens;
  MzTableThemeData? _tableTheme;
  TextScaler? _scaler;
  late TextStyle _ambient;
  TextStyle? _rawAmbient;
  bool _boldText = false;
  double? _letterSpacingOverride;
  double? _wordSpacingOverride;
  double? _lineHeightOverride;
  MzTableThemeData? _theme;

  /// The resolved theme from the most recent [resolve] call.
  MzTableThemeData get theme => _theme!;

  /// The ambient text style from the most recent [resolve] call.
  TextStyle get textStyle => _ambient;

  /// The text scaler from the most recent [resolve] call, or
  /// [TextScaler.noScaling] before [resolve] has been called.
  TextScaler get textScaler => _scaler ?? TextScaler.noScaling;

  /// Resolves and caches the effective [MzTableThemeData] for [context],
  /// growing row heights for the ambient [TextScaler] and applying bold-text
  /// and WCAG text-spacing overrides.
  MzTableThemeData resolve(BuildContext context) {
    final tableTheme = MzTableTheme.maybeOf(context);
    final tokens = tableTheme?.tokens ?? mzAmbientTableTokensOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final boldText = MediaQuery.boldTextOf(context);
    final letterSpacingOverride = MediaQuery.maybeLetterSpacingOverrideOf(
      context,
    );
    final wordSpacingOverride = MediaQuery.maybeWordSpacingOverrideOf(context);
    final lineHeightOverride = MediaQuery.maybeLineHeightScaleFactorOverrideOf(
      context,
    );
    final ambient = DefaultTextStyle.of(context).style;
    // The tokens, the table theme and the ambient text style are values
    // (`==` by their fields), compared as `RichText.updateRenderObject`
    // compares its style: a `DefaultTextStyle.merge` above the table that
    // makes an equal style again on each build changes nothing.
    if (_theme case final theme?
        when tokens == _tokens &&
            tableTheme == _tableTheme &&
            scaler == _scaler &&
            ambient == _rawAmbient &&
            boldText == _boldText &&
            letterSpacingOverride == _letterSpacingOverride &&
            wordSpacingOverride == _wordSpacingOverride &&
            lineHeightOverride == _lineHeightOverride) {
      return theme;
    }
    _tokens = tokens;
    _tableTheme = tableTheme;
    _scaler = scaler;
    _rawAmbient = ambient;
    _boldText = boldText;
    _letterSpacingOverride = letterSpacingOverride;
    _wordSpacingOverride = wordSpacingOverride;
    _lineHeightOverride = lineHeightOverride;
    var effectiveAmbient = ambient;
    if (boldText) {
      effectiveAmbient = effectiveAmbient.merge(
        const TextStyle(fontWeight: FontWeight.bold),
      );
    }
    if (letterSpacingOverride != null ||
        wordSpacingOverride != null ||
        lineHeightOverride != null) {
      effectiveAmbient = effectiveAmbient.copyWith(
        letterSpacing: letterSpacingOverride ?? effectiveAmbient.letterSpacing,
        wordSpacing: wordSpacingOverride ?? effectiveAmbient.wordSpacing,
        height: lineHeightOverride != null
            ? (effectiveAmbient.height ?? 1.0) * lineHeightOverride
            : effectiveAmbient.height,
      );
    }
    _ambient = effectiveAmbient;
    final base = MzTableThemeData.fromTokens(tokens);
    return _theme = mzTableThemeWithTextScale(
      tableTheme == null ? base : base.merge(tableTheme),
      effectiveAmbient,
      scaler,
    );
  }
}
