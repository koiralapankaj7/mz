import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The options of a long choice list, built as they come into view.
///
/// Each option has the height its label needs, so the list cannot know how far
/// down the current one is. It is the [Viewport.center] instead: what is before
/// it grows upwards from there, and what is after it downwards.
@internal
class MzOptionList extends StatefulWidget {
  /// Creates an [MzOptionList] of [count] options, more than [few], that opens
  /// at [current].
  const MzOptionList({
    required this.count,
    required this.current,
    required this.width,
    required this.itemBuilder,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  /// How many options a menu builds at once, sized to the widest of them.
  static const int few = 24;

  /// The number of options.
  final int count;

  /// The option in view as the list opens.
  final int current;

  /// The list's width.
  final double width;

  /// The space around the options, which scrolls with them.
  final EdgeInsetsGeometry padding;

  /// Builds an option.
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<MzOptionList> createState() => _MzOptionListState();
}

class _MzOptionListState extends State<MzOptionList> {
  final Key _center = UniqueKey();
  final _scroll = ScrollController();

  // The current option opens as far down the view as it is down the list: the
  // first at the top, the last at the bottom. So there are always options
  // enough on both sides of it to fill the view, whatever its height.
  late final int _before = widget.current + widget.current * 2 ~/ widget.count;
  late final double _place = _before / widget.count;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  // The option beside the focused one is built once the edge between them is in
  // view, so an arrow first shows that edge: of an option that is higher than
  // the view, or scrolled away.
  void _walk({required bool down}) {
    final focus = primaryFocus!;
    final order = FocusTraversalOrder.maybeOf(focus.context!);
    if (order is NumericFocusOrder) {
      final from = _scroll.offset;
      final edge = Offset(0, down ? focus.size.height : 0);
      focus.context!.findRenderObject()!.showOnScreen(rect: edge & Size.zero);
      if (_scroll.offset != from) return;
      if (order.order == (down ? widget.count - 1 : 0)) return;
    }
    down ? focus.nextFocus() : focus.previousFocus();
  }

  // Ordered by its place in the list: the part of the list that is out of view
  // keeps an option where it last was.
  Widget _options(int count, int Function(int i) at) => _Options(
    delegate: SliverChildBuilderDelegate(
      childCount: count,
      semanticIndexCallback: (_, i) => at(i),
      (context, i) => FocusTraversalOrder(
        order: NumericFocusOrder(at(i).toDouble()),
        child: widget.itemBuilder(context, at(i)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final padding = widget.padding.resolve(Directionality.of(context));
    // The app may take options away while the list is open: those left fill the
    // view.
    final before = math.min(_before, widget.count);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(.arrowDown): () => _walk(down: true),
        const SingleActivator(.tab): () => _walk(down: true),
        const SingleActivator(.arrowUp): () => _walk(down: false),
        const SingleActivator(.tab, shift: true): () => _walk(down: false),
      },
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: SizedBox(
          width: widget.width,
          height: 320,
          child: Scrollable(
            controller: _scroll,
            semanticChildCount: widget.count,
            viewportBuilder: (_, offset) => _Viewport(
              anchor: math.max(_place, before / widget.count),
              offset: offset,
              center: _center,
              slivers: [
                if (before > 0)
                  SliverPadding(
                    padding: padding.copyWith(bottom: 0),
                    sliver: _options(before, (i) => before - 1 - i),
                  ),
                SliverPadding(
                  key: _center,
                  padding: before > 0 ? padding.copyWith(top: 0) : padding,
                  sliver: _options(widget.count - before, (i) => before + i),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Options extends SliverList {
  const _Options({required super.delegate});

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderOptions(childManager: context as SliverMultiBoxAdaptorElement);
}

class _RenderOptions extends RenderSliverList {
  _RenderOptions({required super.childManager});

  // A screen reader counts the options in view from the first one it hears of.
  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    final options = <RenderObject>[];
    super.visitChildrenForSemantics(options.add);
    final up = constraints.growthDirection == .reverse;
    (up ? options.reversed : options).forEach(visitor);
  }
}

class _Viewport extends Viewport {
  // First to last, also for a screen reader.
  _Viewport({required super.offset, super.anchor, super.center, super.slivers})
    : super(paintOrder: .lastIsTop);

  @override
  RenderViewport createRenderObject(BuildContext context) {
    final view = _RenderViewport(crossAxisDirection: .right, offset: offset);
    updateRenderObject(context, view);
    return view;
  }
}

class _RenderViewport extends RenderViewport {
  _RenderViewport({required super.crossAxisDirection, required super.offset});

  // Flutter's viewport shows a child as if the centre were at its top.
  @override
  double scrollOffsetOf(RenderSliver child, double scrollOffsetWithinChild) =>
      super.scrollOffsetOf(child, scrollOffsetWithinChild) +
      size.height * anchor;
}
