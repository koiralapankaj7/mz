/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_border.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_tokens.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// An interpolation between two [MzTableThemeData] values.
///
/// This class specializes the interpolation of [Tween] to use
/// [MzTableThemeData.lerp]. When either [begin] or [end] is `null`, an empty
/// `const MzTableThemeData()` is used in its place.
///
/// See also:
///
///  * [MzAnimatedTableTheme], which uses this tween to animate theme changes.
///  * [MzTableThemeData.lerp], which performs the per-property interpolation.
class MzTableThemeDataTween extends Tween<MzTableThemeData> {
  /// Creates an [MzTableThemeDataTween] that interpolates between [begin] and
  /// [end].
  ///
  /// Both [begin] and [end] may be `null`; a `null` endpoint defaults to
  /// `const MzTableThemeData()` during [lerp].
  MzTableThemeDataTween({super.begin, super.end});

  /// Returns the [MzTableThemeData] interpolated at [t].
  ///
  /// When [begin] or [end] is `null`, `const MzTableThemeData()` is substituted
  /// for the missing endpoint.
  @override
  MzTableThemeData lerp(double t) => switch ((begin, end)) {
    (final a?, final b?) => a.lerp(b, t),
    (final a?, null) => a.lerp(const MzTableThemeData(), t),
    (null, final b?) => const MzTableThemeData().lerp(b, t),
    (null, null) => const MzTableThemeData(),
  };
}

/// Animated version of [MzTableTheme] that smoothly transitions [data]
/// whenever it changes.
///
/// Changes to [data] — including colors, light and dark [MzTableTokens],
/// density heights, [MzTableBorder] sides, and tree guides — animate over
/// [duration] using [curve]. Because this widget depends only on the widgets
/// layer, it works identically in Material, Cupertino, and standalone
/// [WidgetsApp] applications.
///
/// ```dart
/// MzAnimatedTableTheme(
///   data: isCompact
///       ? MzTableThemeData.fromTokens(
///           const MzTableTokens(density: MzTableDensity.compact),
///         )
///       : MzTableThemeData.fromTokens(MzTableTokens.fallback),
///   duration: const Duration(milliseconds: 250),
///   curve: Curves.easeOutCubic,
///   child: table,
/// )
/// ```
///
/// See also:
///
///  * [MzTableTheme], the non-animated inherited widget this wraps.
///  * [MzTableThemeDataTween], which interpolates between theme values.
///  * [MzTable], which reads the interpolated theme from the widget tree.
class MzAnimatedTableTheme extends ImplicitlyAnimatedWidget {
  /// Creates an [MzAnimatedTableTheme] that animates transitions to [data] for
  /// [child].
  ///
  /// The [curve] defaults to [Curves.linear] and [duration] defaults to
  /// 200 milliseconds.
  const MzAnimatedTableTheme({
    required this.data,
    required this.child,
    super.curve = Curves.linear,
    super.duration = const Duration(milliseconds: 200),
    super.onEnd,
    super.key,
  });

  /// The target table theme data to animate toward.
  final MzTableThemeData data;

  /// The widget subtree rendered with the interpolated [MzTableTheme].
  final Widget child;

  @override
  AnimatedWidgetBaseState<MzAnimatedTableTheme> createState() =>
      _MzAnimatedTableThemeState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<MzTableThemeData>('data', data))
      ..add(
        DiagnosticsProperty<Curve>('curve', curve, defaultValue: Curves.linear),
      );
  }
}

class _MzAnimatedTableThemeState
    extends AnimatedWidgetBaseState<MzAnimatedTableTheme> {
  MzTableThemeDataTween? _data;

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) {
    _data = visitor(
      _data,
      widget.data,
      (dynamic value) =>
          MzTableThemeDataTween(begin: value as MzTableThemeData),
    ) as MzTableThemeDataTween?;
  }

  @override
  Widget build(BuildContext context) =>
      MzTableTheme(data: _data!.evaluate(animation), child: widget.child);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder description) {
    super.debugFillProperties(description);
    description.add(
      DiagnosticsProperty<MzTableThemeDataTween>(
        'data',
        _data,
        showName: false,
        defaultValue: null,
      ),
    );
  }
}
