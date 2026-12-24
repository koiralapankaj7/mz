import 'package:flutter/material.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';

/// Standard page body: live demo, control panel and live log.
///
/// Wide windows show the demo on the left and controls above the log on the
/// right; narrow windows stack all three in one scroll view. The demo and the
/// log keep their state (such as scroll positions) across the switch.
class DemoLayout extends StatefulWidget {
  /// Creates the layout.
  const DemoLayout({
    required this.demo,
    required this.controls,
    required this.log,
    super.key,
  });

  /// The live demo.
  final Widget demo;

  /// Control panel content (usually ControlSection widgets).
  final List<Widget> controls;

  /// The page's live log.
  final EventLog log;

  @override
  State<DemoLayout> createState() => _DemoLayoutState();
}

class _DemoLayoutState extends State<DemoLayout> {
  // Global keys move the demo and the log between the two layouts instead
  // of rebuilding them.
  final GlobalKey<State<StatefulWidget>> _demoKey = GlobalKey(
    debugLabel: 'demo',
  );
  final GlobalKey<State<StatefulWidget>> _logKey = GlobalKey(debugLabel: 'log');

  @override
  Widget build(BuildContext context) {
    final DemoLayout(:demo, :controls, :log) = widget;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Tab finishes the demo, then the controls, then the log.
        final panel = FocusTraversalGroup(
          child: Card(
            margin: EdgeInsets.zero,
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: controls,
            ),
          ),
        );
        final card = FocusTraversalGroup(
          key: _demoKey,
          child: _DemoCard(child: demo),
        );
        final logView = FocusTraversalGroup(
          key: _logKey,
          child: EventLogView(log: log),
        );
        if (constraints.maxWidth >= 900) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: .stretch,
              children: [
                Expanded(flex: 3, child: card),
                const SizedBox(width: 12),
                SizedBox(
                  width: 360,
                  child: Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      Expanded(flex: 3, child: panel),
                      const SizedBox(height: 12),
                      Expanded(flex: 2, child: logView),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
        // Not a lazy ListView: the demo and log moving out of its sliver by
        // GlobalKey left stale nodes in the web engine's semantics map.
        return SingleChildScrollView(
          // The demo's own scroll view stays the primary one in both layouts.
          primary: false,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              SizedBox(height: 420 * _textScale(context), child: card),
              const SizedBox(height: 12),
              ...controls,
              const SizedBox(height: 12),
              SizedBox(height: 280, child: logView),
            ],
          ),
        );
      },
    );
  }
}

/// Text scale used to grow fixed demo heights (1 to 2).
double _textScale(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);

class _DemoCard extends StatelessWidget {
  const _DemoCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Below this height demos with fixed rows overflow at large text sizes,
    // so the card scrolls a demo of this height instead.
    final minHeight = 360 * _textScale(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: .antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxHeight >= minHeight
            ? child
            : SingleChildScrollView(
                child: SizedBox(height: minHeight, child: child),
              ),
      ),
    );
  }
}
