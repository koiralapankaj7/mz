import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Drop indicators the reorder pages offer.
enum IndicatorKind {
  /// Null: the list picks a line (1-D) or highlight (grids).
  automatic('Default'),

  /// [MzLineDropIndicator] in the theme's primary colour.
  line('Line'),

  /// [MzHighlightDropIndicator] in a primary tint.
  highlight('Highlight'),

  /// [BracketDropIndicator], a custom subclass.
  custom('Custom bracket');

  const IndicatorKind(this.label);

  /// Display text.
  final String label;
}

/// Proxy decorators the reorder pages offer.
enum ProxyKind {
  /// [MzProxyDecorators.elevated].
  elevated('Elevated'),

  /// [MzProxyDecorators.original].
  original('Original'),

  /// [MzProxyDecorators.transparent].
  transparent('Transparent'),

  /// [liftedProxy]: scales up and tilts.
  lifted('Lifted (custom)');

  const ProxyKind(this.label);

  /// Display text.
  final String label;

  /// The decorator.
  ReorderItemProxyDecorator get decorator => switch (this) {
    ProxyKind.elevated => MzProxyDecorators.elevated,
    ProxyKind.original => MzProxyDecorators.original,
    ProxyKind.transparent => MzProxyDecorators.transparent,
    ProxyKind.lifted => liftedProxy,
  };
}

/// How rows are picked up.
enum HandleKind {
  /// An [MzDragHandle] grip: picks up on the first move.
  handle('MzDragHandle'),

  /// An [MzDragHandle.longPress] grip.
  longPressHandle('MzDragHandle.longPress'),

  /// No handle: long-press anywhere on the row.
  wholeRow('Long-press row');

  const HandleKind(this.label);

  /// Display text.
  final String label;
}

/// Values of [MzReorderConfig.longPressEnabled].
enum LongPressMode {
  /// Null: follow the platform.
  platform('Platform'),

  /// Always on.
  on('On', value: true),

  /// Always off.
  off('Off', value: false);

  const LongPressMode(this.label, {this.value});

  /// Display text.
  final String label;

  /// The config value.
  final bool? value;
}

/// A custom [MzDropIndicator]: brackets on the drop edge, or a box when
/// dropping onto a row.
@immutable
class BracketDropIndicator extends MzDropIndicator {
  /// Creates the indicator.
  const BracketDropIndicator({required this.color, this.thickness = 3});

  /// Stroke colour.
  final Color color;

  /// Stroke width.
  final double thickness;

  @override
  void paint(
    Canvas canvas,
    Rect itemRect,
    MzDropEdge edge,
    AxisDirection axisDirection,
  ) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness;
    if (edge == MzDropEdge.onto) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(itemRect.deflate(2), const Radius.circular(8)),
        paint,
      );
      return;
    }
    // The demo list is vertical: `before` is the top edge unless the list
    // grows upwards.
    final top =
        (edge == MzDropEdge.before) != (axisDirection == AxisDirection.up);
    final y = top ? itemRect.top : itemRect.bottom;
    const arm = 10.0;
    final dir = top ? arm : -arm;
    canvas
      ..drawLine(Offset(itemRect.left, y), Offset(itemRect.right, y), paint)
      ..drawLine(
        Offset(itemRect.left, y),
        Offset(itemRect.left, y + dir),
        paint,
      )
      ..drawLine(
        Offset(itemRect.right, y),
        Offset(itemRect.right, y + dir),
        paint,
      );
  }

  @override
  bool operator ==(Object other) =>
      other is BracketDropIndicator &&
      other.color == color &&
      other.thickness == thickness;

  @override
  int get hashCode => Object.hash(color, thickness);
}

/// A proxy decorator that scales the row up and tilts it while dragged.
Widget liftedProxy(Widget child, int index, Animation<double> animation) =>
    AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final t = Curves.easeOut.transform(animation.value);
        return Transform.rotate(
          angle: 0.03 * t,
          child: Transform.scale(
            scale: 1 + 0.04 * t,
            child: Material(
              elevation: 12 * t,
              borderRadius: BorderRadius.circular(8),
              clipBehavior: Clip.antiAlias,
              child: child,
            ),
          ),
        );
      },
      child: child,
    );

/// The indicator for [kind], coloured from [scheme].
MzDropIndicator? indicatorFor(IndicatorKind kind, ColorScheme scheme) =>
    switch (kind) {
      IndicatorKind.automatic => null,
      IndicatorKind.line => MzLineDropIndicator(
        color: scheme.primary,
        thickness: 3,
      ),
      IndicatorKind.highlight => MzHighlightDropIndicator(
        color: scheme.primary.withValues(alpha: 0.2),
      ),
      IndicatorKind.custom => BracketDropIndicator(color: scheme.tertiary),
    };

/// The grip for [kind], or null when the whole row is the handle.
Widget? gripFor(HandleKind kind) {
  const grip = Padding(
    padding: EdgeInsetsDirectional.only(end: 8),
    child: Icon(Icons.drag_indicator),
  );
  return switch (kind) {
    HandleKind.handle => const MzDragHandle(child: grip),
    HandleKind.longPressHandle => const MzDragHandle.longPress(
      cursor: SystemMouseCursors.grab,
      child: grip,
    ),
    HandleKind.wholeRow => null,
  };
}

/// Puts the grip for [kind] before [child], which fills the rest.
Widget withHandle(HandleKind kind, Widget child) {
  final grip = gripFor(kind);
  if (grip == null) return child;
  return Row(
    children: [
      grip,
      Expanded(child: child),
    ],
  );
}
