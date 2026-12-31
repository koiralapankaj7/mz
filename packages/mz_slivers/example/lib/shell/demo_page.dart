import 'package:flutter/material.dart';

/// The frame every gallery page uses: a short description with things to
/// try, the live demo, and a control panel for the feature's options.
///
/// Wide pages put the controls in a side panel; narrow ones stack them in
/// a collapsible panel above the demo.
class DemoPage extends StatefulWidget {
  /// Creates a page frame.
  const DemoPage({
    super.key,
    required this.title,
    required this.description,
    required this.child,
    this.tryThis = const [],
    this.controls = const [],
    this.apis = const [],
  });

  /// Page title.
  final String title;

  /// What the feature does.
  final String description;

  /// Short things to try.
  final List<String> tryThis;

  /// Public API names the page exercises.
  final List<String> apis;

  /// Control panel content, usually `ControlSection`s.
  final List<Widget> controls;

  /// The live demo; usually a `CustomScrollView`.
  final Widget child;

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  /// Keeps the demo's state (scroll position, drags, focus) when a resize
  /// moves it between the wide and narrow frames.
  final GlobalKey<State<StatefulWidget>> _demoKey = GlobalKey();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 860;
      // Large text or short windows: the intro scrolls so the demo keeps
      // most of the height.
      final intro = ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: constraints.maxHeight * (wide ? 0.4 : 0.3),
        ),
        child: SingleChildScrollView(
          primary: false,
          child: _Intro(
            title: widget.title,
            description: widget.description,
            tryThis: widget.tryThis,
            apis: widget.apis,
          ),
        ),
      );
      // Each region is its own traversal group, so Tab finishes one before
      // the next instead of interleaving them by height.
      final demo = KeyedSubtree(
        key: _demoKey,
        child: FocusTraversalGroup(
          child: ClipRect(
            key: const ValueKey('demo-area'),
            child: widget.child,
          ),
        ),
      );
      if (wide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  intro,
                  const Divider(height: 1),
                  Expanded(child: demo),
                ],
              ),
            ),
            if (widget.controls.isNotEmpty) ...[
              const VerticalDivider(width: 1),
              SizedBox(
                // Wider for larger text, so control labels stay on one line.
                width: MediaQuery.textScalerOf(context)
                    .scale(320)
                    .clamp(320, 448),
                child: _ControlPanel(controls: widget.controls),
              ),
            ],
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          intro,
          if (widget.controls.isNotEmpty)
            _CollapsibleControls(
              maxHeight: constraints.maxHeight * 0.4,
              controls: widget.controls,
            ),
          const Divider(height: 1),
          Expanded(child: demo),
        ],
      );
    },
  );
}

class _Intro extends StatelessWidget {
  const _Intro({
    required this.title,
    required this.description,
    required this.tryThis,
    required this.apis,
  });

  final String title;
  final String description;
  final List<String> tryThis;
  final List<String> apis;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 2),
            Text(description, style: theme.textTheme.bodySmall),
            if (tryThis.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Try: ${tryThis.join(' · ')}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
            if (apis.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final api in apis)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        api,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ControlPanel extends StatelessWidget {
  const _ControlPanel({required this.controls});

  final List<Widget> controls;

  /// Every control is built (not lazily, as in a `ListView`) and taken in
  /// widget order, so Tab reaches the controls scrolled out of view.
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLowest,
    child: FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      // A Theme-free scroll behavior keeps the panel Scrollable off the Theme:
      // on a theme change (the Theming page controls) it would replace its
      // scroll position, the semantics node would drop its scroll data, and
      // the web engine would re-attach the controls and lose DOM focus.
      child: ScrollConfiguration(
        behavior: _PanelScrollBehavior(Theme.of(context).platform),
        child: SingleChildScrollView(
          key: const ValueKey('control-panel'),
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: controls,
          ),
        ),
      ),
    ),
  );
}

/// Material scrolling for a fixed [platform], read without the Theme.
class _PanelScrollBehavior extends MaterialScrollBehavior {
  const _PanelScrollBehavior(this.platform);

  final TargetPlatform platform;

  @override
  TargetPlatform getPlatform(BuildContext context) => platform;

  // The gallery is Material 3: stretch on Android, as Material does.
  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => switch (platform) {
    TargetPlatform.android ||
    TargetPlatform.fuchsia => StretchingOverscrollIndicator(
      axisDirection: details.direction,
      clipBehavior: details.decorationClipBehavior ?? Clip.hardEdge,
      child: child,
    ),
    _ => child,
  };

  @override
  bool shouldNotify(_PanelScrollBehavior oldDelegate) =>
      oldDelegate.platform != platform;
}

class _CollapsibleControls extends StatefulWidget {
  const _CollapsibleControls({required this.maxHeight, required this.controls});

  final double maxHeight;
  final List<Widget> controls;

  @override
  State<_CollapsibleControls> createState() => _CollapsibleControlsState();
}

class _CollapsibleControlsState extends State<_CollapsibleControls> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListTile(
        leading: const Icon(Icons.tune),
        title: const Text('Controls'),
        trailing: Icon(_open ? Icons.expand_less : Icons.expand_more),
        onTap: () => setState(() => _open = !_open),
      ),
      if (_open)
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.maxHeight),
          child: _ControlPanel(controls: widget.controls),
        ),
    ],
  );
}
