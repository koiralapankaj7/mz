import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// An interpolation between two [MzTableThemeData]s for
/// [MzAnimatedTableTheme] using [MzTableThemeData.lerp].
class MzTableThemeDataTween extends Tween<MzTableThemeData> {
  /// Creates an [MzTableThemeData] tween between [begin] and [end].
  MzTableThemeDataTween({super.begin, super.end});

  @override
  MzTableThemeData lerp(double t) => switch ((begin, end)) {
    (final a?, final b?) => a.lerp(b, t),
    (final a?, null) => a.lerp(const MzTableThemeData(), t),
    (null, final b?) => const MzTableThemeData().lerp(b, t),
    (null, null) => const MzTableThemeData(),
  };
}

/// Animated version of [MzTableTheme] that smoothly transitions [data]
/// (colors, light/dark tokens, density heights, borders, and tree guides)
/// over [duration] using [curve] whenever [data] changes.
///
/// Works identically in Material, Cupertino, and standalone non-Material
/// `WidgetsApp` applications.
class MzAnimatedTableTheme extends ImplicitlyAnimatedWidget {
  /// Creates an animated table theme wrapper around [child].
  const MzAnimatedTableTheme({
    required this.data,
    required this.child,
    super.curve = Curves.linear,
    super.duration = const Duration(milliseconds: 200),
    super.onEnd,
    super.key,
  });

  /// Target table theme data to animate toward.
  final MzTableThemeData data;

  /// The subtree rendered with the interpolated [MzTableTheme].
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
