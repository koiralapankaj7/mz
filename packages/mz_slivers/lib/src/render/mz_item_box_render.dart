import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/widgets/mount_pacing.dart';

/// Has the box of [row] (an item's row element, or an element around it)
/// time its next layout and its next paint for [pacer], the first ones of
/// content recently mounted in it (mount pacing that counts them,
/// [MzMountPacing.mountBudgetIncludesLayout]).
///
/// The row's own render object does the timing, so it adds nothing to a
/// row: a layout or paint of a box always runs its `performLayout` or
/// `paint`, whether the list lays it out and paints it or the box, as a
/// relayout or repaint boundary, does so on its own (a placeholder filling
/// in under its repaint boundary).
@internal
void timeFirstLayoutAndPaint(Element row, MzMountPacer pacer) {
  if (row.renderObject case final MzItemBoxRender box) {
    box
      .._layoutTimer = pacer
      .._paintTimer = pacer;
  }
}

/// The render object of an item row without a repaint boundary.
@internal
class RenderMzItemBox extends RenderProxyBox with MzItemBoxRender {}

/// The render object of a boundary item row: a [RenderRepaintBoundary]
/// that is the item's box too.
@internal
class RenderMzBoundaryItemBox extends RenderRepaintBoundary
    with MzItemBoxRender {}

/// What an item's box carries: its reorder semantics and pointer, and its
/// semantic index.
@internal
mixin MzItemBoxRender on RenderProxyBox {
  int? _semanticIndex;
  bool _container = false;
  bool _hidden = false;
  Map<CustomSemanticsAction, VoidCallback>? _actions;

  /// Whether this row is hidden as the active drag source in hidden mode:
  /// excluded from semantics without unmounting its child subtree.
  set hidden(bool value) {
    if (_hidden == value) return;
    _hidden = value;
    clearSemantics();
    markNeedsSemanticsUpdate();
  }

  PointerDownEventListener? _onPointerDown;

  /// Updates the box's semantics and pointer-down fields in one pass.
  void updateFields({
    required int? semanticIndex,
    required bool container,
    required bool hidden,
    required Map<CustomSemanticsAction, VoidCallback>? actions,
    required PointerDownEventListener? onPointerDown,
  }) {
    _onPointerDown = onPointerDown;
    this.hidden = hidden;
    if (semanticIndex == _semanticIndex &&
        container == _container &&
        identical(actions, _actions)) {
      return;
    }
    _semanticIndex = semanticIndex;
    _container = container;
    _actions = actions;
    markNeedsSemanticsUpdate();
  }

  MzMountPacer? _layoutTimer;
  MzMountPacer? _paintTimer;

  @override
  void performLayout() {
    final pacer = _layoutTimer;
    if (pacer == null) return super.performLayout();
    _layoutTimer = null;
    final start = pacer.now;
    super.performLayout();
    pacer.recordLayout(pacer.now - start);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final pacer = _paintTimer;
    if (pacer == null) return super.paint(context, offset);
    _paintTimer = null;
    final start = pacer.now;
    super.paint(context, offset);
    pacer.recordPaint(pacer.now - start);
  }

  @override
  bool hitTestSelf(Offset position) => _onPointerDown != null;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    if (event is PointerDownEvent) _onPointerDown?.call(event);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (!_hidden) super.visitChildrenForSemantics(visitor);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (_hidden) return;
    if (_semanticIndex case final index?) {
      config
        ..isSemanticBoundary = true
        ..indexInParent = index;
    }
    if (_container) config.isSemanticBoundary = true;
    if (_actions case final actions?) config.customSemanticsActions = actions;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(
      IntProperty('semanticIndex', _semanticIndex, defaultValue: null),
    );
  }
}
