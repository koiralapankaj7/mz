import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// The options of a long choice list, built as they come into view.
///
/// Each option has the height its label needs, which the list measures as it
/// comes to it. The arrow keys and Tab walk through all of them.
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
  final _options = GlobalKey<MzSliverState>();

  @override
  Widget build(BuildContext context) => Shortcuts(
    // Next and previous know the options built so far only.
    shortcuts: const {
      SingleActivator(.arrowDown): DirectionalFocusIntent(.down),
      SingleActivator(.tab): DirectionalFocusIntent(.down),
      SingleActivator(.arrowUp): DirectionalFocusIntent(.up),
      SingleActivator(.tab, shift: true): DirectionalFocusIntent(.up),
    },
    child: SizedBox(
      width: widget.width,
      height: 320,
      child: CustomScrollView(
        primary: false,
        semanticChildCount: widget.count,
        slivers: [
          SliverPadding(
            padding: widget.padding,
            sliver: MzSliver.builder(
              key: _options,
              itemCount: widget.count,
              itemBuilder: (context, i) =>
                  _KeptWithFocus(child: widget.itemBuilder(context, i)),
            ),
          ),
          _Opening(options: _options, at: widget.current),
        ],
      ),
    ),
  );
}

// Asks for the option the list opens at once the options are mounted and before
// they are laid out, so that the first frame shows it.
class _Opening extends StatefulWidget {
  const _Opening({required this.options, required this.at});

  final GlobalKey<MzSliverState> options;
  final int at;

  @override
  State<_Opening> createState() => _OpeningState();
}

class _OpeningState extends State<_Opening> {
  @override
  void initState() {
    super.initState();
    unawaited(
      widget.options.currentState!.revealIndex(widget.at, alignment: 0.5),
    );
  }

  @override
  Widget build(BuildContext context) => const SliverToBoxAdapter();
}

// Keeps an option while it has the focus, for the keys to go on from there
// however far the list is scrolled.
class _KeptWithFocus extends StatefulWidget {
  const _KeptWithFocus({required this.child});

  final Widget child;

  @override
  State<_KeptWithFocus> createState() => _KeptWithFocusState();
}

class _KeptWithFocusState extends State<_KeptWithFocus>
    with AutomaticKeepAliveClientMixin {
  @override
  bool wantKeepAlive = false;

  void _focusChanged(bool focused) {
    wantKeepAlive = focused;
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Focus(
      canRequestFocus: false,
      onFocusChange: _focusChanged,
      child: widget.child,
    );
  }
}
