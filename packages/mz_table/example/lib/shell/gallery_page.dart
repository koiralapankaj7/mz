import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mz_table_example/shell/gallery_frame.dart';
import 'package:mz_table_example/shell/source_view.dart';

/// The layout every gallery page shares: the title and a paragraph on what
/// to try, the live table (with optional bars [above] and [below] it) and
/// a control panel for the feature's options.
///
/// The control panel sits beside the table on wide windows and folds into
/// an expandable section above it on narrow ones; the table keeps its
/// state (scroll offsets, an open editor) when the layout switches.
///
/// Inside the gallery shell the title row also offers the page's source
/// code and a full screen mode, where only a slim bar and the table show
/// and the control panel opens on demand.
class GalleryPage extends StatefulWidget {
  const GalleryPage({
    required this.title,
    required this.description,
    required this.table,
    this.controls = const [],
    this.above,
    this.below,
    this.framed = true,
    super.key,
  });

  final String title;

  /// One paragraph: what the feature does and what to try.
  final String description;

  /// The live table (or tables).
  final Widget table;

  /// Switches, dropdowns, sliders and buttons for the feature's options;
  /// usually `ControlSection`s.
  final List<Widget> controls;

  /// Bars above the table (toolbars, group panel, quick filter).
  final Widget? above;

  /// Bars below the table (status bar, pager, event log).
  final Widget? below;

  /// Whether the table sits in a 1px outline-variant frame. Off for pages
  /// whose table draws its own outline (the designs).
  final bool framed;

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  /// Moves the table between the wide and the narrow layout instead of
  /// mounting a new one.
  final GlobalKey<State<StatefulWidget>> _bodyKey = GlobalKey();

  /// Keeps the table's frame (and the table) when a low window gives it a
  /// height of its own ([_short]).
  final GlobalKey<State<StatefulWidget>> _tableKey = GlobalKey();

  /// Below this height (a phone on its side) the bars above and below the
  /// table scroll with the page, and the table alone has the window's
  /// height: under the bars it would have room for a row or none.
  static const _short = 480.0;

  /// Whether full screen shows the control panel beside the table.
  bool _fullscreenControls = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 1300;
    final GalleryPage(:title, :description, :table, :controls, :above, :below) =
        widget;
    final tableFrame = DecoratedBox(
      key: _tableKey,
      decoration: BoxDecoration(
        border: widget.framed
            ? Border.all(color: theme.colorScheme.outlineVariant)
            : null,
      ),
      // The same 1px inset either way, so the table keeps its size. The
      // table scrolls its own rows: it is not the page's primary scroll
      // view (the page, its control panel), so a table whose scrollbars
      // always show holds a controller of its own.
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: PrimaryScrollController.none(child: table),
      ),
    );
    // The bars and the table, which fills the height left, or which has
    // [tableHeight] of its own in a page that scrolls.
    Widget bodyOf({double? tableHeight}) => FocusTraversalGroup(
      key: _bodyKey,
      child: Column(
        mainAxisSize: tableHeight == null ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?above,
          if (tableHeight == null)
            Expanded(child: tableFrame)
          else
            SizedBox(height: tableHeight, child: tableFrame),
          ?below,
        ],
      ),
    );
    final body = bodyOf();
    // Not a ListView: a sliver viewport puts its children's semantics under
    // an extra node only while they overflow, so a control that grows or
    // shrinks the panel across that point re-parents every control's node,
    // and on the web the focused control loses keyboard focus.
    final panel = FocusTraversalGroup(
      child: SingleChildScrollView(
        key: const ValueKey('gallery-controls'),
        primary: false,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: controls,
        ),
      ),
    );
    final frame = GalleryFrame.maybeOf(context);
    // No taller than the title line, so the table keeps its height.
    const compact = BoxConstraints.tightFor(width: 32, height: 32);
    const shrink = ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap);
    final actions = [
      if (frame != null) ...[
        IconButton(
          key: const ValueKey('gallery-source'),
          constraints: compact,
          padding: EdgeInsets.zero,
          iconSize: 20,
          style: shrink,
          tooltip: 'Show source code',
          icon: const Icon(Icons.code),
          onPressed: () => showSourceView(context, frame.entry),
        ),
        IconButton(
          key: const ValueKey('gallery-fullscreen'),
          constraints: compact,
          padding: EdgeInsets.zero,
          iconSize: 20,
          style: shrink,
          tooltip: frame.fullscreen ? 'Exit full screen (Esc)' : 'Full screen',
          icon: Icon(
            frame.fullscreen ? Icons.close_fullscreen : Icons.open_in_full,
          ),
          onPressed: () => frame.onFullscreenChanged(!frame.fullscreen),
        ),
      ],
    ];
    if (frame != null && frame.fullscreen) {
      final fullscreenTitle = Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (controls.isNotEmpty)
            IconButton(
              key: const ValueKey('gallery-fullscreen-controls'),
              constraints: compact,
              padding: EdgeInsets.zero,
              iconSize: 20,
              style: shrink,
              tooltip: _fullscreenControls ? 'Hide options' : 'Show options',
              isSelected: _fullscreenControls,
              icon: const Icon(Icons.tune),
              onPressed: () =>
                  setState(() => _fullscreenControls = !_fullscreenControls),
            ),
          ...actions,
        ],
      );
      return LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxHeight < _short || constraints.maxWidth < 720) {
            // Low or narrow: the page scrolls, the table keeps full width and
            // the options go below it.
            return SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  fullscreenTitle,
                  const SizedBox(height: 4),
                  bodyOf(tableHeight: constraints.maxHeight),
                  if (controls.isNotEmpty && _fullscreenControls) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 260,
                      child: Card.outlined(
                        margin: EdgeInsets.zero,
                        child: panel,
                      ),
                    ),
                  ],
                ],
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                fullscreenTitle,
                const SizedBox(height: 4),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: body),
                      if (controls.isNotEmpty && _fullscreenControls) ...[
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 320,
                          child: Card.outlined(
                            margin: EdgeInsets.zero,
                            child: panel,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
    }
    final intro = [
      Row(
        children: [
          Expanded(child: Text(title, style: theme.textTheme.headlineSmall)),
          ...actions,
        ],
      ),
      const SizedBox(height: 4),
      Text(description, style: theme.textTheme.bodyMedium),
      const SizedBox(height: 12),
    ];
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final scrollable =
            !wide ||
            constraints.maxHeight < _short * textScale ||
            textScale > 1.2;
        final wideTableHeight = math.max(320, constraints.maxHeight).toDouble();
        final narrowTableHeight = math
            .max(320, constraints.maxHeight - 48)
            .toDouble();
        return SingleChildScrollView(
          primary: false,
          physics: scrollable ? null : const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: wide ? math.max(0, constraints.maxHeight - 32) : 0,
              maxHeight: scrollable
                  ? double.infinity
                  : math.max(0, constraints.maxHeight - 32),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...intro,
                if (wide && scrollable)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: bodyOf(tableHeight: wideTableHeight)),
                      if (controls.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 320,
                          height: wideTableHeight,
                          child: Card.outlined(
                            margin: EdgeInsets.zero,
                            child: panel,
                          ),
                        ),
                      ],
                    ],
                  )
                else if (wide)
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: body),
                        if (controls.isNotEmpty) ...[
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 320,
                            child: Card.outlined(
                              margin: EdgeInsets.zero,
                              child: panel,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                else ...[
                  if (controls.isNotEmpty)
                    Card.outlined(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ExpansionTile(
                        title: const Text('Options'),
                        children: [SizedBox(height: 260, child: panel)],
                      ),
                    ),
                  bodyOf(tableHeight: narrowTableHeight),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
