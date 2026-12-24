import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/header/mz_header_cell.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

// The pointers a header drag starts at once: a mouse's, as a `Draggable`
// starts. The others (touch, stylus) hold first (D4).
const Set<PointerDeviceKind> _kAtOnce = {
  PointerDeviceKind.mouse,
  PointerDeviceKind.trackpad,
};

/// The pointers whose hold on a header cell opens its column menu as it lets
/// go: those without a hover to show the menu button (as in the 1.x table).
///
/// A mouse's slow click stays a click.
@internal
const Set<PointerDeviceKind> mzHoldDevices = {
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
};

/// A header cell's drag source: the column's id (a pointer, A7), dragged
/// to another place in the header, onto a group panel or any
/// `DragTarget<Object>`.
///
/// A `Draggable` whose recognizer depends on the pointer (D4, R19): a
/// mouse drags at once ([ImmediateMultiDragGestureRecognizer]); a finger
/// holds first ([DelayedMultiDragGestureRecognizer], as
/// `LongPressDraggable`), which accepts in the gesture arena **at the
/// deadline**, with haptic feedback, so the page's scroll cannot take the
/// moves after it. Then the move decides: sideways the column moves along
/// the header, vertically it leaves the header (to a group panel), and a
/// lift in place is a hold (the table opens the column's menu). Two of
/// them stand around a cell, one per kind of pointer, as `Draggable` and
/// `LongPressDraggable` are two widgets.
@internal
class MzHeaderDraggable extends Draggable<Object> {
  /// Creates an [MzHeaderDraggable] representing the drag source of the header
  /// cell [child] of the column whose id is [data].
  const MzHeaderDraggable({
    required Object super.data,
    required super.child,
    required super.feedback,
    required this.delayed,
    required this.onPickedUp,
    this.canStart,
    this.onDragHandle,
    this.onCancel,
    super.key,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDragEnd,
    super.onDraggableCanceled,
    super.onDragCompleted,
    super.childWhenDragging,
    bool anchorAtGrab = false,
  }) : super(
         // A lifted cell follows the pointer at its middle; a group chip
         // keeps the point of the cell it was taken by (to a group panel).
         dragAnchorStrategy: anchorAtGrab
             ? childDragAnchorStrategy
             : pointerDragAnchorStrategy,
         maxSimultaneousDrags: 1,
         ignoringFeedbackSemantics: true,
         // The whole cell picks the column up, not only its label.
         hitTestBehavior: HitTestBehavior.opaque,
       );

  /// Whether this one holds first (touch and stylus); else it drags at
  /// once (a mouse).
  final bool delayed;

  /// Callback called with the global position the column was picked up at,
  /// after [onDragStarted].
  final ValueChanged<Offset> onPickedUp;

  /// Optional guard returning whether a drag may begin at pointer pickup.
  final bool Function()? canStart;

  /// Callback called with the active [Drag] handle once the drag starts, so the
  /// caller can cancel the drag programmatically (e.g. on Escape).
  final ValueChanged<Drag>? onDragHandle;

  /// Callback that runs when the drag pointer is canceled, before [onDragEnd]
  /// (a `DragTarget` receives it as a leave).
  final VoidCallback? onCancel;

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) {
    final recognizer = delayed
        ? DelayedMultiDragGestureRecognizer(
            supportedDevices: {
              for (final k in PointerDeviceKind.values)
                if (!_kAtOnce.contains(k)) k,
            },
          )
        : ImmediateMultiDragGestureRecognizer(supportedDevices: _kAtOnce);
    return recognizer
      ..onStart = (position) {
        if (!(canStart?.call() ?? true)) return null;
        final drag = onStart(position);
        if (drag == null) return null;
        final wrapped = _MzHeaderDrag(drag, onCancel);
        onDragHandle?.call(wrapped);
        onPickedUp(position);
        if (delayed) unawaited(HapticFeedback.selectionClick());
        return wrapped;
      };
  }
}

// A header cell's [Drag] (the `Draggable`'s own) that tells [onCancel]
// as its pointer is cancelled, as `SliverReorderableList`'s own drag
// (widgets/reorderable_list.dart) hears its cancel.
class _MzHeaderDrag implements Drag {
  _MzHeaderDrag(this.drag, this.onCancel);

  final Drag drag;
  final VoidCallback? onCancel;
  bool _ended = false;

  @override
  void update(DragUpdateDetails details) {
    if (_ended) return;
    drag.update(details);
  }

  @override
  void end(DragEndDetails details) {
    if (_ended) return;
    _ended = true;
    drag.end(details);
  }

  @override
  void cancel() {
    if (_ended) return;
    _ended = true;
    onCancel?.call();
    drag.cancel();
  }
}

/// The label of a header cell as a widget: what the header row paints for
/// a column without a widget cell (its `MzColumn.label` in the header
/// cell theme's label style, padded and aligned the same), for the cells
/// that carry a drag source or semantics actions.
@internal
class MzHeaderLabel extends StatelessWidget {
  /// Creates an [MzHeaderLabel] representing the label of [column].
  const MzHeaderLabel({required this.column, super.key});

  /// The column.
  final MzColumn column;

  @override
  Widget build(BuildContext context) => resolve(context, column, inCell: true);

  /// [column]'s label with what it reads from the table around [context]
  /// resolved: a widget that needs no table above it (a drag's feedback shows
  /// in the overlay).
  ///
  /// When [inCell] is true (mounted inside a padded header cell), avoids
  /// duplicating cell padding already applied by `RenderMzTableRow`.
  static Widget resolve(
    BuildContext context,
    MzColumn column, {
    bool inCell = false,
  }) {
    final look = mzHeaderLabelLook(
      MzTableScope.of(context).theme,
      column,
      inCell: inCell,
    );
    return Padding(
      padding: look.padding,
      child: Align(
        alignment: look.alignment,
        child: Text(
          column.label,
          maxLines: column.headerMaxLines ?? 1,
          overflow: .ellipsis,
          style: look.style,
        ),
      ),
    );
  }
}

/// The copy of a dragged header cell that follows the pointer: the cell's
/// [child], [width] wide and [height] high, lifted with a shadow, as
/// `ReorderableListView`'s proxy decorator lifts a dragged item.
@internal
class MzHeaderDragFeedback extends StatelessWidget {
  /// Creates an [MzHeaderDragFeedback] representing the lifted copy of a header
  /// cell.
  const MzHeaderDragFeedback({
    required this.width,
    required this.height,
    required this.color,
    required this.shadowColor,
    required this.textDirection,
    required this.style,
    required this.child,
    this.borderColor,
    this.borderRadius = const BorderRadius.all(Radius.circular(6)),
    super.key,
  });

  /// Creates an [MzHeaderDragFeedback] representing the feedback of a header
  /// cell of [width] in the table around [context], showing [child]: the
  /// feedback leaves the table, so [child] reads nothing from it
  /// ([MzHeaderLabel.resolve]).
  factory MzHeaderDragFeedback.of(
    BuildContext context, {
    required double width,
    required double height,
    required Widget child,
  }) {
    final tokens = MzTableTokens.of(context);
    final scope = MzTableScope.of(context);
    return MzHeaderDragFeedback(
      width: width,
      height: height,
      color: scope.theme.opaqueFill(tokens),
      borderColor: tokens.colors.primary.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(tokens.radii.medium),
      shadowColor:
          scope.theme.headerCellTheme.reorderShadowColor ??
          tokens.colors.shadow,
      textDirection: Directionality.of(context),
      style: DefaultTextStyle.of(context).style,
      child: child,
    );
  }

  /// The cell's width.
  final double width;

  /// The cell's height.
  final double height;

  /// The cell's fill.
  final Color color;

  /// Accent border color around the lifted header card.
  final Color? borderColor;

  /// Corner radius of the lifted header card.
  final BorderRadius borderRadius;

  /// The lift's shadow.
  final Color shadowColor;

  /// The table's reading direction (the copy sits in the overlay).
  final TextDirection textDirection;

  /// The table's text style.
  final TextStyle style;

  /// The cell's content.
  final Widget child;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: textDirection,
    child: DefaultTextStyle(
      style: style,
      child: Transform.translate(
        // The pointer holds the copy at its middle.
        offset: Offset(-width / 2, -height / 2),
        child: SizedBox(
          width: width,
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: borderRadius,
              border: borderColor == null
                  ? null
                  : Border.all(color: borderColor!, width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: shadowColor,
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: child,
          ),
        ),
      ),
    ),
  );
}
