import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The options of a long choice list, built as they come into view.
///
/// Each option has the height its label needs, so the list cannot know how far
/// down the current one is. It is the [CustomScrollView.center] instead: what
/// is before it grows upwards from there, and what is after it downwards.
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
  static const double _height = 320;
  static const _down = SingleActivator(.arrowDown);
  static const _up = SingleActivator(.arrowUp);
  static const _tab = SingleActivator(.tab);
  static const _shiftTab = SingleActivator(.tab, shift: true);
  final Key _center = UniqueKey();

  // The current option opens as far down the view as it is down the list: the
  // first at the top, the last at the bottom. So there are always options
  // enough on both sides of it to fill the view.
  late final double _place = widget.current / (widget.count - 1);
  late final int _before = _place > 0.5 ? widget.current + 1 : widget.current;
  late final _scroll = ScrollController(initialScrollOffset: -_place * _height);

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
  Widget _options(int count, int Function(int i) at) => SliverList.builder(
    itemCount: count,
    itemBuilder: (context, i) => FocusTraversalOrder(
      order: NumericFocusOrder(at(i).toDouble()),
      child: widget.itemBuilder(context, at(i)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final padding = widget.padding.resolve(Directionality.of(context));
    // The app may take options away while the list is open.
    final before = math.min(_before, widget.count);
    return CallbackShortcuts(
      bindings: {
        for (final key in const [_down, _tab]) key: () => _walk(down: true),
        for (final key in const [_up, _shiftTab]) key: () => _walk(down: false),
      },
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: SizedBox(
          width: widget.width,
          height: _height,
          child: CustomScrollView(
            primary: false,
            controller: _scroll,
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
    );
  }
}
