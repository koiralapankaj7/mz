import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_swiping.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart'
    show MzTableMotion, MzTableTokens;

/// A row's pointer input with the row's own [BuildContext] (its box gives
/// the row's size, for the column under the pointer).
typedef MzRowPointerCallback<D> = void Function(BuildContext row, D details);

/// A long press at its deadline and the kind of its pointer, which
/// [LongPressStartDetails] does not carry (the context menu opens for a
/// touch only, as in the 1.x table).
typedef MzRowLongPress = ({
  LongPressStartDetails start,
  PointerDeviceKind kind,
});

/// Whether a pointer of [kind] hovers: a mouse or a stylus, which
/// [MouseTracker] follows until it leaves.
///
/// A browser reports a hover of a finger that was lifted as well; nothing would
/// end that one.
@internal
bool mzHovers(PointerDeviceKind kind) => kind == .mouse || kind == .stylus;

/// The fixed shape of every row of a table (header, data and special
/// rows alike): one widget, one element, and one render box around the row,
/// taking the row's pointer input, its padding, its detail area, and its swipe.
///
/// Inactive features allocate nothing (no keep-alive handle, no swipe helper,
/// no animation controller, no clip layer, no gesture recognizers), while
/// turning any feature on or off keeps the row's subtree mounted.
@internal
class MzTableRowShape extends RenderObjectWidget {
  /// Creates an [MzTableRowShape] representing the shape around [child].
  const MzTableRowShape({
    required this.child,
    super.key,
    this.padding,
    this.detail,
    this.swiping,
    this.index = -1,
    this.open,
    this.swipes,
    this.swipeTheme,
    this.onSwipeAction,
    this.onTap,
    this.onDoubleTap,
    this.onSecondaryTap,
    this.onLongPress,
    this.onLongPressDown,
    this.onLongPressCancel,
    this.onLongPressEnd,
    this.longPressDevices,
    this.onEnter,
    this.onHover,
    this.onExit,
    this.onPress,
    this.onPressDrag,
    this.onPressDragEnd,
    this.cursorAt,
    this.onPickUp,
  });

  /// The row.
  final Widget child;

  /// Space around the row inside its box, outside its decoration; null for
  /// none.
  final EdgeInsetsGeometry? padding;

  /// The row's open detail area (`MzRowDetails`), laid out under the row,
  /// inside the padding; null while closed.
  final Widget? detail;

  /// The table's swipe actions; null: the row does not swipe now.
  final MzRowSwiping? swiping;

  /// The row's index in the delegate, which the swipe actions get.
  final int index;

  /// The row in [open]: its [key], the same wherever it moves, or its [index]
  /// without one.
  Key get row => key ?? ValueKey(index);

  /// The table's open row; null for a row that never swipes.
  final ValueNotifier<Key?>? open;

  /// Whether a drag swipes the row now (the columns fit), asked as a drag
  /// starts.
  final bool Function()? swipes;

  /// The look of the swipe action buttons.
  final MzSwipeActionThemeData? swipeTheme;

  /// Runs the swipe action at a place of a side, as the table has it when
  /// the user taps it; null runs [swiping]'s own.
  final void Function(MzSwipeSide side, int action)? onSwipeAction;

  /// Every primary tap, with its count in the series.
  final MzRowPointerCallback<TapDragUpDetails>? onTap;

  /// A primary double tap, where its second tap went down.
  final MzRowPointerCallback<TapDownDetails>? onDoubleTap;

  /// A secondary (right button) tap.
  final MzRowPointerCallback<TapUpDetails>? onSecondaryTap;

  /// A long press, at its deadline.
  final MzRowPointerCallback<MzRowLongPress>? onLongPress;

  /// A pointer that may become a long press went down.
  final MzRowPointerCallback<LongPressDownDetails>? onLongPressDown;

  /// The pointer of [onLongPressDown] did not become a long press.
  final MzRowPointerCallback<void>? onLongPressCancel;

  /// A long press was let go (the hold's end).
  final MzRowPointerCallback<LongPressEndDetails>? onLongPressEnd;

  /// The kinds of pointer a long press takes; null for every kind.
  final Set<PointerDeviceKind>? longPressDevices;

  /// The mouse came onto the row.
  final MzRowPointerCallback<PointerEnterEvent>? onEnter;

  /// The mouse moved over the row.
  final MzRowPointerCallback<PointerHoverEvent>? onHover;

  /// The mouse left the row.
  final MzRowPointerCallback<PointerExitEvent>? onExit;

  /// The mouse cursor at shape-local [Offset]; null for defer.
  final MouseCursor Function(BuildContext row, Offset local)? cursorAt;

  /// A primary press on the row: a mouse button as it goes down, a finger or a
  /// stylus as its tap is over or its drag begins.
  final MzRowPointerCallback<TapDragDownDetails>? onPress;

  /// Pointer movement during a press on the row.
  final MzRowPointerCallback<TapDragUpdateDetails>? onPressDrag;

  /// Callback that runs at the end of a press on the row (`null` when
  /// canceled).
  final MzRowPointerCallback<TapDragEndDetails?>? onPressDragEnd;

  /// A pointer down on the row, handed on before the row's own recognizers.
  final PointerDownEventListener? onPickUp;

  /// Last row index held by [context]'s [_MzRowShapeElement], readable even
  /// after unmount (for detached pointer-exit cleanup).
  static int indexOf(BuildContext context) =>
      (context as _MzRowShapeElement)._lastIndex;

  @override
  RenderObjectElement createElement() => _MzRowShapeElement(this);

  @override
  RenderMzRowShape createRenderObject(BuildContext context) {
    final h = context as _MzRowShapeElement;
    return RenderMzRowShape(this, h, h._resolvePadding(padding), null);
  }

  @override
  void updateRenderObject(BuildContext context, RenderMzRowShape renderObject) {
    final h = context as _MzRowShapeElement;
    renderObject._update(this, h._resolvePadding(padding), h._offset);
  }
}

enum _MzRowShapeSlot { strip, row, detail }

class _MzRowShapeElement extends RenderObjectElement {
  _MzRowShapeElement(MzTableRowShape super.widget);

  @override
  MzTableRowShape get widget => super.widget as MzTableRowShape;

  @override
  RenderMzRowShape get renderObject => super.renderObject as RenderMzRowShape;

  Element? _strip;
  Element? _row;
  Element? _detail;
  int _lastIndex = -1;
  KeepAliveHandle? _keepAlive;
  _MzRowSwipe? _swipe;
  Animation<double>? get _offset => _swipe?._offset;

  EdgeInsets? _resolvePadding(EdgeInsetsGeometry? p) => switch (p) {
    null => null,
    final EdgeInsets e => e,
    final g => g.resolve(Directionality.maybeOf(this)),
  };

  DeviceGestureSettings? _gestureSettings() => mounted
      ? getInheritedWidgetOfExactType<MediaQuery>()?.data.gestureSettings
      : null;

  void _enter(PointerEnterEvent e) {
    if (mounted) widget.onEnter?.call(this, e);
  }

  void _exit(PointerExitEvent e) {
    if (mounted) widget.onExit?.call(this, e);
  }

  void _pressDrag(TapDragUpdateDetails d) {
    final cb = widget.onPressDrag;
    if (!mounted || cb == null) return;
    if (_keepAlive == null) {
      KeepAliveNotification(_keepAlive = KeepAliveHandle()).dispatch(this);
    }
    cb(this, d);
  }

  void _pressDragEnd(TapDragEndDetails? d) {
    _keepAlive?.dispose();
    _keepAlive = null;
    if (mounted) widget.onPressDragEnd?.call(this, d);
  }

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    _lastIndex = widget.index;
    if (widget.swiping != null) _swipe = _MzRowSwipe(this)..mount();
    _syncChildren();
  }

  @override
  void update(MzTableRowShape newWidget) {
    final oldWidget = widget;
    super.update(newWidget);
    _lastIndex = newWidget.index;
    if (_keepAlive != null && newWidget.onPressDrag == null) {
      _keepAlive!.dispose();
      _keepAlive = null;
      oldWidget.onPressDragEnd?.call(this, null);
    }
    if (newWidget.swiping != null) {
      _swipe == null
          ? _swipe = (_MzRowSwipe(this)..mount())
          : _swipe!.didUpdate(oldWidget);
    } else if (_swipe case final swipe?) {
      swipe.didUpdate(oldWidget);
      if (swipe._x == 0) {
        renderObject._setOffset(null);
        swipe.dispose();
        _swipe = null;
      }
    }
    _syncChildren();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _swipe?.didChangeDependencies();
    if (widget.padding != null && widget.padding is! EdgeInsets) {
      renderObject._update(widget, _resolvePadding(widget.padding), _offset);
    }
    if (_strip != null) markNeedsBuild();
  }

  @override
  void performRebuild() {
    super.performRebuild();
    _syncStrip();
  }

  void _syncChildren() {
    _row = updateChild(_row, widget.child, _MzRowShapeSlot.row);
    if (_detail != null || widget.detail != null) {
      _detail = updateChild(_detail, widget.detail, _MzRowShapeSlot.detail);
    }
    if (_strip != null || widget.swiping != null) _syncStrip();
  }

  void _syncStrip() {
    final side = widget.swiping == null ? null : _swipe?._side;
    final child = side == null
        ? null
        : ExcludeSemantics(child: _swipe!._buildStrip(side));
    if (_strip != null || child != null) {
      _strip = updateChild(_strip, child, _MzRowShapeSlot.strip);
    }
  }

  @override
  void unmount() {
    final onEnd = _keepAlive != null ? widget.onPressDragEnd : null;
    _keepAlive?.dispose();
    _keepAlive = null;
    renderObject._setOffset(null);
    _swipe?.dispose();
    _swipe = null;
    super.unmount();
    onEnd?.call(this, null);
  }

  @override
  void visitChildren(ElementVisitor visitor) {
    if (_strip case final e?) visitor(e);
    if (_row case final e?) visitor(e);
    if (_detail case final e?) visitor(e);
  }

  @override
  void forgetChild(Element child) {
    if (identical(_strip, child)) _strip = null;
    if (identical(_row, child)) _row = null;
    if (identical(_detail, child)) _detail = null;
    super.forgetChild(child);
  }

  @override
  void insertRenderObjectChild(RenderBox child, _MzRowShapeSlot slot) =>
      renderObject._setSlot(slot, child);

  @override
  void moveRenderObjectChild(
    RenderBox c,
    _MzRowShapeSlot oldSlot,
    _MzRowShapeSlot newSlot,
  ) => renderObject
    .._setSlot(oldSlot, null)
    .._setSlot(newSlot, c);

  @override
  void removeRenderObjectChild(RenderBox child, _MzRowShapeSlot slot) =>
      renderObject._setSlot(slot, null);
}

// Optional swipe-to-reveal controller for [_MzRowShapeElement], allocated
// only when `MzTableRowShape.swiping != null`.
final class _MzRowSwipe implements TickerProvider {
  _MzRowSwipe(this._el);

  final _MzRowShapeElement _el;
  MzTableRowShape get _w => _el.widget;

  Ticker? _ticker;
  AnimationController? _offset;
  MzSwipeSide? _side;
  late MzTableMotion _motion;
  TextDirection? _direction;
  bool _inUpdate = false;
  _MzSwipeDrag? _drag;
  TapGestureRecognizer? _close;

  double get _x => _offset?.value ?? 0;

  @override
  Ticker createTicker(TickerCallback onTick) =>
      _ticker = Ticker(onTick)..muted = !TickerMode.valuesOf(_el).enabled;

  AnimationController get _controller {
    if (_offset case final c?) return c;
    final c = _offset = AnimationController.unbounded(vsync: this)
      ..addListener(_moved);
    _el.renderObject._setOffset(c);
    return c;
  }

  void mount() {
    _motion = MzTableTokens.of(_el).motion;
    _direction = Directionality.maybeOf(_el);
    _w.open?.addListener(_openChanged);
  }

  void _setSilentOffset(double value) =>
      (_inUpdate = true, _offset!.value = value, _inUpdate = false);

  void didChangeDependencies() {
    if (_w.swiping != null) _motion = MzTableTokens.of(_el).motion;
    _ticker?.muted = !TickerMode.valuesOf(_el).enabled;
    final dir = Directionality.maybeOf(_el);
    if (_x != 0 && _direction != null && _direction != dir) {
      _clearOpen(_w);
      _setSilentOffset(0);
    }
    _direction = dir;
  }

  void _clearOpen(MzTableRowShape of) {
    if (of.open?.value == of.row) of.open?.value = null;
  }

  void didUpdate(MzTableRowShape old) {
    if (_w.swiping != null && old.swiping == null) {
      _motion = MzTableTokens.of(_el).motion;
    }
    if (!identical(_w.open, old.open)) {
      old.open?.removeListener(_openChanged);
      _w.open?.addListener(_openChanged);
    }
    if (!setEquals(
      _w.swiping?.supportedDevices,
      old.swiping?.supportedDevices,
    )) {
      _drag?.dispose();
      _drag = null;
    }
    if (_x == 0) return;
    final target = _w.swiping == null ? 0.0 : _x.clamp(_bounds.$1, _bounds.$2);
    if (target != _x) {
      if (target == 0) _clearOpen(old);
      _setSilentOffset(target);
    }
  }

  void dispose() {
    _w.open?.removeListener(_openChanged);
    _clearOpen(_w);
    _offset?.dispose();
    _drag?.dispose();
    _close?.dispose();
  }

  double get _actionWidth {
    final raw =
        _w.swipeTheme?.actionWidth ?? MzSwipeActionThemeData.defaultActionWidth;
    return raw.isFinite && raw > 0 ? raw : 0.0;
  }

  bool get _rtl => _direction == TextDirection.rtl;

  double _itemWidthFor(int count) {
    final raw = _actionWidth;
    if (count <= 0 || raw <= 0) return 0;
    final box = _el.renderObject;
    final w = box.hasSize ? box.size.width : 0.0;
    return w > 0 ? math.min(raw, (w > 32 ? w - 32 : w) / count) : raw;
  }

  double _widthOf(MzSwipeSide side) {
    final count = _w.swiping?.actionsOn(side).length ?? 0;
    return count * _itemWidthFor(count);
  }

  bool _syncSide() {
    final x = _x;
    final side = x == 0
        ? null
        : (x > 0) != _rtl
        ? MzSwipeSide.start
        : MzSwipeSide.end;
    if (side == _side) return false;
    _side = side;
    return true;
  }

  void _moved() {
    if (_syncSide() && !_inUpdate && _el.mounted) _el.markNeedsBuild();
  }

  void _openChanged() {
    if (_w.open?.value != _w.row && _x != 0) _animate(0);
  }

  void _animate(double x) {
    if (x == 0) {
      _clearOpen(_w);
    } else {
      _w.open?.value = _w.row;
    }
    _controller.animateTo(x, duration: _motion.short, curve: _motion.curve);
  }

  (double, double) get _bounds {
    final start = _widthOf(MzSwipeSide.start);
    final end = _widthOf(MzSwipeSide.end);
    return _rtl ? (-start, end) : (-end, start);
  }

  void _dragStart(DragStartDetails d) => _controller.stop();

  void _dragUpdate(DragUpdateDetails d) {
    final (low, high) = _bounds;
    _controller.value = (_x + d.primaryDelta!).clamp(low, high);
  }

  void _dragEnd(DragEndDetails d) {
    final (low, high) = _bounds;
    final x = _x;
    final v = d.primaryVelocity ?? 0;
    final target = v.abs() > 700
        ? (v > 0 ? (x < 0 ? 0.0 : high) : (x > 0 ? 0.0 : low))
        : x > 0 && x >= high / 2 && high > 0
        ? high
        : x < 0 && x <= low / 2 && low < 0
        ? low
        : 0.0;
    _animate(target);
  }

  void _run(MzSwipeSide side, int i, MzSwipeAction action) {
    _animate(0);
    if (_w.onSwipeAction case final run?) return run(side, i);
    action.onPressed(_w.index);
  }

  _MzSwipeDrag get _dragRecognizer => _drag ??=
      _MzSwipeDrag(
          allows: () => (_w.swipes?.call() ?? false) || _x != 0,
          debugOwner: this,
          supportedDevices:
              _w.swiping?.supportedDevices ??
              const {.touch, .stylus, .invertedStylus},
        )
        ..onStart = _dragStart
        ..onUpdate = _dragUpdate
        ..onEnd = _dragEnd;

  TapGestureRecognizer get _closeRecognizer =>
      _close ??= TapGestureRecognizer(debugOwner: this)
        ..onTap = () => _animate(0);

  Widget _buildStrip(MzSwipeSide side) {
    final colors = MzTableTokens.of(_el).colors;
    final theme = _w.swipeTheme;
    final actions = _w.swiping!.actionsOn(side);
    final itemWidth = _itemWidthFor(actions.length);
    Widget tile(int i, MzSwipeAction a) {
      final bg =
          a.color ??
          (a.destructive
              ? theme?.destructiveColor ?? colors.error
              : theme?.color ?? colors.primary);
      final fg =
          a.foregroundColor ??
          theme?.foregroundColor ??
          _contrastForeground(bg, colors.onPrimary);
      return GestureDetector(
        onTap: () => _run(side, i, a),
        child: Container(
          width: itemWidth,
          height: .infinity,
          color: bg,
          child: _label(a, fg, theme?.textStyle),
        ),
      );
    }

    return Align(
      alignment: side == .start
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: switch (MzTableSlots.maybeOf(_el)?.swipeActionsBuilder) {
        final build? => SizedBox(
          width: actions.length * itemWidth,
          height: .infinity,
          child: build(
            _el,
            MzSwipeActionsDetails(
              side: side,
              actions: actions,
              actionWidth: itemWidth,
              theme: theme,
              perform: (i) => _run(side, i, actions[i]),
            ),
          ),
        ),
        null => Row(
          mainAxisSize: .min,
          children: [for (final (i, a) in actions.indexed) tile(i, a)],
        ),
      },
    );
  }

  // Picks [preferred] when it meets WCAG AA (>= 4.5:1) against [bg], else
  // black or white (whichever gives the higher contrast, always >= 4.58:1).
  static Color _contrastForeground(Color bg, Color preferred) {
    final bgLum = bg.computeLuminance();
    double ratio(double a, double b) =>
        a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05);
    if (ratio(bgLum, preferred.computeLuminance()) >= 4.5) return preferred;
    return ratio(bgLum, 0) >= ratio(bgLum, 1)
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF);
  }

  static Widget _label(MzSwipeAction a, Color c, TextStyle? s) =>
      ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (a.icon case final icon?) Icon(icon, color: c, size: 20),
              Text(
                a.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (s ?? const TextStyle()).copyWith(color: c),
              ),
            ],
          ),
        ),
      );
}

/// The render object of a row's fixed shape ([MzTableRowShape]).
@internal
class RenderMzRowShape extends RenderBox implements MouseTrackerAnnotation {
  RenderMzRowShape(this._w, this._host, this._padding, this._offset);

  MzTableRowShape _w;
  final _MzRowShapeElement _host;
  EdgeInsets? _padding;
  Animation<double>? _offset;
  BuildContext get _ctx => _host;
  DeviceGestureSettings? get _gestureSettings => _host._gestureSettings();

  final List<RenderBox?> _slots = .filled(3, null);
  RenderBox? get _strip => _slots[0];
  RenderBox? get _row => _slots[1];
  RenderBox? get _detail => _slots[2];

  void _setSlot(_MzRowShapeSlot slot, RenderBox? child) {
    final i = slot.index;
    final old = _slots[i];
    if (identical(old, child)) return;
    if (old != null) dropChild(old);
    if ((_slots[i] = child) != null) adoptChild(child!);
    markNeedsLayout();
  }

  static T? _keep<T extends GestureRecognizer>(T? r, {required bool when}) {
    if (when) return r;
    r?.dispose();
    return null;
  }

  void _update(
    MzTableRowShape widget,
    EdgeInsets? padding,
    Animation<double>? offset,
  ) {
    _w = widget;
    if (padding != _padding) {
      _padding = padding;
      markNeedsLayout();
    }
    _setOffset(offset);
    _primary = _keep(
      _primary,
      when: widget.onTap != null || widget.onPress != null,
    );
    _doubleTap = _keep(_doubleTap, when: widget.onDoubleTap != null);
    _secondaryTap = _keep(_secondaryTap, when: widget.onSecondaryTap != null);
    _longPress = _keep(
      _longPress,
      when: widget.onLongPress != null || widget.onLongPressEnd != null,
    );
    if (_longPress case final lp?
        when !setEquals(_w.longPressDevices, lp.supportedDevices)) {
      lp.supportedDevices = _w.longPressDevices;
    }
  }

  void _setOffset(Animation<double>? value) {
    if (identical(value, _offset)) return;
    if (attached) _offset?.removeListener(markNeedsPaint);
    _offset = value;
    if (attached) _offset?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  PointerEnterEventListener? get onEnter =>
      _w.onEnter == null ? null : _host._enter;

  @override
  PointerExitEventListener? get onExit =>
      _w.onExit == null ? null : _host._exit;

  Offset? _hitAt;

  @override
  MouseCursor get cursor => switch ((_w.cursorAt, _hitAt)) {
    (final at?, final local?) when _host.mounted => at(_ctx, local),
    _ => MouseCursor.defer,
  };

  bool _validForMouseTracker = false;

  @override
  bool get validForMouseTracker =>
      _validForMouseTracker &&
      (_w.onEnter != null || _w.onExit != null || _w.cursorAt != null);

  TapAndPanGestureRecognizer? _primary;
  DoubleTapGestureRecognizer? _doubleTap;
  TapGestureRecognizer? _secondaryTap;
  _MzRowLongPress? _longPress;

  @visibleForTesting
  List<GestureRecognizer> get debugRecognizers => [
    ?_primary,
    ?_doubleTap,
    ?_secondaryTap,
    ?_longPress,
  ];

  void _tell<D>(MzRowPointerCallback<D>? cb, D d) {
    if (_host.mounted) cb?.call(_ctx, d);
  }

  // The press that is not told yet. A finger or a stylus may rest and then
  // scroll: its press waits until the gesture is a tap or a drag on this row.
  TapDragDownDetails? _waiting;

  void _press() {
    if (_waiting case final down?) _tell(_w.onPress, down);
    _waiting = null;
  }

  TapAndPanGestureRecognizer get _primaryRecognizer =>
      _primary ??= TapAndPanGestureRecognizer(debugOwner: this)
        ..dragStartBehavior = DragStartBehavior.down
        ..gestureSettings = _gestureSettings
        ..onTapDown = ((d) {
          _waiting = d;
          if (d.kind == .mouse || d.kind == .trackpad) _press();
        })
        ..onTapUp = ((d) {
          _press();
          _tell(_w.onTap, d);
        })
        ..onDragStart = ((_) => _press())
        ..onDragUpdate = _host._pressDrag
        ..onDragEnd = _host._pressDragEnd
        ..onCancel = (() => _host._pressDragEnd(null));

  late TapDownDetails _secondDown;

  DoubleTapGestureRecognizer get _doubleTapRecognizer =>
      _doubleTap ??= DoubleTapGestureRecognizer(debugOwner: this)
        ..gestureSettings = _gestureSettings
        ..onDoubleTapDown = ((d) => _secondDown = d)
        ..onDoubleTap = (() => _tell(_w.onDoubleTap, _secondDown));

  TapGestureRecognizer get _secondaryTapRecognizer =>
      _secondaryTap ??= TapGestureRecognizer(debugOwner: this)
        ..gestureSettings = _gestureSettings
        ..onSecondaryTapUp = ((d) => _tell(_w.onSecondaryTap, d));

  _MzRowLongPress get _longPressRecognizer => _longPress ??=
      _MzRowLongPress(debugOwner: this, supportedDevices: _w.longPressDevices)
        ..gestureSettings = _gestureSettings
        ..onLongPressStart = ((d) =>
            _tell(_w.onLongPress, (start: d, kind: _longPress!.pressKind)))
        ..onLongPressDown = ((d) => _tell(_w.onLongPressDown, d))
        ..onLongPressCancel = (() => _tell(_w.onLongPressCancel, null))
        ..onLongPressEnd = ((d) => _tell(_w.onLongPressEnd, d));

  /// The row's render object (the shape's child).
  RenderBox? get row => _row;

  /// Where [row] sits in this box (its padding's top left), at rest.
  Offset get rowOffset =>
      (_row?.parentData as BoxParentData?)?.offset ?? Offset.zero;

  double get _x => _offset?.value ?? 0;

  LayerHandle<ClipRectLayer>? _clip;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    for (var i = 0; i < _slots.length; i++) {
      _slots[i]?.attach(owner);
    }
    _offset?.addListener(markNeedsPaint);
    _validForMouseTracker = true;
  }

  @override
  void detach() {
    _validForMouseTracker = false;
    _offset?.removeListener(markNeedsPaint);
    super.detach();
    for (var i = 0; i < _slots.length; i++) {
      _slots[i]?.detach();
    }
  }

  @override
  void redepthChildren() => visitChildren(redepthChild);

  @override
  void visitChildren(RenderObjectVisitor visitor) {
    for (var i = 0; i < _slots.length; i++) {
      if (_slots[i] case final c?) visitor(c);
    }
  }

  @override
  void dispose() {
    _clip?.layer = null;
    for (final r in debugRecognizers) {
      r.dispose();
    }
    super.dispose();
  }

  EdgeInsets get _inset => _padding ?? EdgeInsets.zero;

  double _widthOf(double h, double Function(RenderBox, double) w) =>
      math.max(
        _row == null ? 0.0 : w(_row!, math.max<double>(0, h - _inset.vertical)),
        _detail == null ? 0.0 : w(_detail!, .infinity),
      ) +
      _inset.horizontal;

  double _heightOf(double w, double Function(RenderBox, double) h) {
    final cw = math.max<double>(0, w - _inset.horizontal);
    return (_row == null ? 0.0 : h(_row!, cw)) +
        (_detail == null ? 0.0 : h(_detail!, cw)) +
        _inset.vertical;
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _widthOf(height, (b, y) => b.getMinIntrinsicWidth(y));
  @override
  double computeMaxIntrinsicWidth(double height) =>
      _widthOf(height, (b, y) => b.getMaxIntrinsicWidth(y));
  @override
  double computeMinIntrinsicHeight(double width) =>
      _heightOf(width, (b, x) => b.getMinIntrinsicHeight(x));
  @override
  double computeMaxIntrinsicHeight(double width) =>
      _heightOf(width, (b, x) => b.getMaxIntrinsicHeight(x));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final inset = _inset;
    final row = _row?.getDryLayout(constraints.deflate(inset));
    if (row == null) return constraints.constrain(inset.collapsedSize);
    final d = _detail?.getDryLayout(.tightFor(width: row.width)).height ?? 0;
    return constraints.constrain(
      Size(row.width + inset.horizontal, row.height + d + inset.vertical),
    );
  }

  @override
  void performLayout() {
    final row = _row;
    if (row == null) {
      size = constraints.constrain(_inset.collapsedSize);
      return;
    }
    if (_padding == null && _detail == null && _strip == null) {
      row.layout(constraints, parentUsesSize: true);
      (row.parentData! as BoxParentData).offset = .zero;
      size = row.size;
      return;
    }
    final inset = _inset;
    row.layout(constraints.deflate(inset), parentUsesSize: true);
    (row.parentData! as BoxParentData).offset = inset.topLeft;
    var detail = 0.0;
    if (_detail case final box?) {
      box.layout(
        BoxConstraints.tightFor(width: row.size.width),
        parentUsesSize: true,
      );
      (box.parentData! as BoxParentData).offset =
          inset.topLeft + Offset(0, row.size.height);
      detail = box.size.height;
    }
    size = constraints.constrain(
      Size(
        row.size.width + inset.horizontal,
        row.size.height + detail + inset.vertical,
      ),
    );
    if (_strip case final strip?) {
      strip.layout(BoxConstraints.tight(row.size));
      (strip.parentData! as BoxParentData).offset = inset.topLeft;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final row = _row;
    if (row == null) {
      _clip?.layer = null;
      return;
    }
    if (_padding == null && _detail == null && _offset == null) {
      return context.paintChild(row, offset);
    }
    final at = offset + _inset.topLeft;
    if (_detail case final d?) {
      context.paintChild(d, offset + (d.parentData! as BoxParentData).offset);
    }
    final x = _x;
    if (x == 0) {
      _clip?.layer = null;
      return context.paintChild(row, at);
    }
    (_clip ??= LayerHandle<ClipRectLayer>()).layer = context.pushClipRect(
      needsCompositing,
      at,
      Offset.zero & row.size,
      (context, offset) {
        if (_strip case final strip?) context.paintChild(strip, offset);
        context.paintChild(row, offset + Offset(x, 0));
      },
      oldLayer: _clip?.layer,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final at = (child.parentData! as BoxParentData).offset;
    final x = identical(child, _row) ? _x : 0.0;
    transform.translateByDouble(at.dx + x, at.dy, 0, 1);
  }

  bool _onDetail(Offset position) =>
      _detail != null &&
      position.dy >= (_detail!.parentData! as BoxParentData).offset.dy;

  @override
  bool hitTestSelf(Offset position) =>
      !_onDetail(position) && (_w.onPickUp != null || _onRow(position));

  bool _onRow(Offset p) => _row != null && (rowOffset & _row!.size).contains(p);

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position)) _hitAt = _onRow(position) ? position : null;
    final hit = super.hitTest(result, position: position);
    if (_row case final RenderMzTableRow r
        when hit &&
            _w.onEnter != null &&
            _x == 0 &&
            _onRow(position) &&
            r.hasSize) {
      final (exit, ctx) = (_w.onExit, _ctx);
      result.add(
        HitTestEntry(
          _MzHoveredCell(
            this,
            r.columnAtX(position.dx - rowOffset.dx),
            exit == null ? null : (e) => exit(ctx, e),
          ),
        ),
      );
    }
    return hit;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final row = _row;
    final exposed =
        row != null &&
        (_x > 0
            ? position.dx - rowOffset.dx < _x
            : position.dx - rowOffset.dx > row.size.width + _x);
    final child = _onDetail(position)
        ? _detail
        : (_x == 0 ? row : (exposed ? _strip : null));
    if (child == null) return false;
    return result.addWithPaintOffset(
      offset: (child.parentData! as BoxParentData).offset,
      position: position,
      hitTest: (r, p) => child.hitTest(r, position: p),
    );
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (!_host.mounted) return;
    if (event is PointerHoverEvent) {
      if (!mzHovers(event.kind)) return;
      _onDetail(entry.localPosition)
          ? _host._exit(
              PointerExitEvent(
                position: event.position,
                kind: event.kind,
                device: event.device,
                pointer: event.pointer,
              ),
            )
          : _w.onHover?.call(_ctx, event);
      return;
    }
    if (event is! PointerDownEvent || _onDetail(entry.localPosition)) return;
    final w = _w;
    if (w.swiping != null) {
      final swipe = _host._swipe!;
      swipe._dragRecognizer.addPointer(event);
      if (swipe._side != null) swipe._closeRecognizer.addPointer(event);
    }
    if (_x != 0) return;
    w.onPickUp?.call(event);
    if (w.onTap != null || w.onPress != null) {
      _primaryRecognizer
        ..eagerVictoryOnDrag = w.onPressDrag != null
        ..addPointer(event);
    }
    if (w.onDoubleTap != null) _doubleTapRecognizer.addPointer(event);
    if (w.onSecondaryTap != null) _secondaryTapRecognizer.addPointer(event);
    if (w.onLongPress != null || w.onLongPressEnd != null) {
      _longPressRecognizer.addPointer(event);
    }
  }
}

class _MzRowLongPress extends LongPressGestureRecognizer {
  _MzRowLongPress({super.debugOwner, super.supportedDevices});

  PointerDeviceKind get pressKind => getKindForPointer(primaryPointer!);
}

class _MzSwipeDrag extends HorizontalDragGestureRecognizer {
  _MzSwipeDrag({
    required this.allows,
    super.debugOwner,
    super.supportedDevices,
  });

  final bool Function() allows;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      allows() && super.isPointerAllowed(event);
}

@immutable
final class _MzHoveredCell
    with Diagnosticable
    implements MouseTrackerAnnotation, HitTestTarget {
  const _MzHoveredCell(this.shape, this.column, this.onDetachedExit);

  final RenderMzRowShape shape;
  final Object? column;
  final PointerExitEventListener? onDetachedExit;

  @override
  MouseCursor get cursor => MouseCursor.defer;

  @override
  PointerEnterEventListener? get onEnter =>
      shape.attached ? shape.onEnter : null;

  @override
  PointerExitEventListener? get onExit =>
      shape.attached ? null : onDetachedExit;

  @override
  bool get validForMouseTracker => true;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {}

  @override
  bool operator ==(Object other) =>
      other is _MzHoveredCell &&
      identical(other.shape, shape) &&
      other.column == column;

  @override
  int get hashCode => Object.hash(identityHashCode(shape), column);
}
