import 'package:flutter/material.dart';
import 'package:mz_collection_example/shell/feature_entry.dart';

/// Searchable navigation grouped by area, and the selected page.
class GalleryHome extends StatefulWidget {
  const GalleryHome({
    required this.catalog,
    required this.isDark,
    required this.onToggleTheme,
    this.direction = TextDirection.ltr,
    this.onToggleDirection,
    this.textScale = 1,
    this.onTextScale,
    this.initialPage,
    super.key,
  });

  final List<FeatureEntry> catalog;
  final bool isDark;
  final VoidCallback onToggleTheme;

  /// Current reading direction.
  final TextDirection direction;

  /// Switches between left-to-right and right-to-left.
  final VoidCallback? onToggleDirection;

  /// Current text scale factor.
  final double textScale;

  /// Picks a text scale factor.
  final ValueChanged<double>? onTextScale;
  final String? initialPage;

  @override
  State<GalleryHome> createState() => _GalleryHomeState();
}

class _GalleryHomeState extends State<GalleryHome> {
  late String _selected = widget.initialPage ?? widget.catalog.first.id;
  String _query = '';

  // Shared by the side panel's and the drawer's search fields, so the
  // field crossing the breakpoint shows the query that filters its list.
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  FeatureEntry get _entry => widget.catalog.firstWhere(
    (entry) => entry.id == _selected,
    orElse: () => widget.catalog.first,
  );

  void _open(String id, {bool closeDrawer = false}) {
    setState(() => _selected = id);
    if (closeDrawer) Navigator.of(context).maybePop();
  }

  Widget _navigation({required bool inDrawer}) {
    final theme = Theme.of(context);
    final visible = widget.catalog.where((e) => e.matches(_query)).toList();
    final areas = <String>[];
    for (final entry in visible) {
      if (!areas.contains(entry.area)) areas.add(entry.area);
    }
    // Its own traversal group: Tab walks the whole list before the page.
    return FocusTraversalGroup(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              key: const ValueKey('nav-filter'),
              controller: _search,
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search),
                hintText: 'Search features or API names',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          Expanded(
            child: ListView(
              key: const ValueKey('nav-list'),
              children: [
                for (final area in areas) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(
                      area.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                  for (final entry in visible.where((e) => e.area == area))
                    ListTile(
                      key: ValueKey('nav-${entry.id}'),
                      dense: true,
                      selected: entry.id == _selected,
                      title: Text(entry.title),
                      subtitle: Text(
                        entry.blurb,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => _open(entry.id, closeDrawer: inDrawer),
                    ),
                ],
                if (visible.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No feature matches'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1100;
        final page = FocusTraversalGroup(
          child: KeyedSubtree(
            key: ValueKey('page-${entry.id}'),
            child: entry.builder(context),
          ),
        );
        return Scaffold(
          appBar: AppBar(
            title: Text('mz_collection · ${entry.title}'),
            actions: [
              IconButton(
                key: const ValueKey('theme-toggle'),
                tooltip: widget.isDark ? 'Light theme' : 'Dark theme',
                icon: Icon(
                  widget.isDark ? Icons.light_mode : Icons.dark_mode_outlined,
                ),
                onPressed: widget.onToggleTheme,
              ),
              if (widget.onToggleDirection case final onToggle?)
                IconButton(
                  key: const ValueKey('direction-toggle'),
                  tooltip: widget.direction == TextDirection.ltr
                      ? 'Right-to-left'
                      : 'Left-to-right',
                  icon: Icon(
                    widget.direction == TextDirection.ltr
                        ? Icons.format_textdirection_r_to_l
                        : Icons.format_textdirection_l_to_r,
                  ),
                  onPressed: onToggle,
                ),
              if (widget.onTextScale case final onTextScale?)
                PopupMenuButton<double>(
                  key: const ValueKey('text-scale'),
                  tooltip: 'Text size',
                  icon: const Icon(Icons.format_size),
                  initialValue: widget.textScale,
                  onSelected: onTextScale,
                  itemBuilder: (context) => [
                    for (final scale in const [1.0, 1.3, 1.6, 2.0])
                      PopupMenuItem(
                        key: ValueKey('text-scale-$scale'),
                        value: scale,
                        child: Text('${scale.toStringAsFixed(1)}x'),
                      ),
                  ],
                ),
            ],
          ),
          drawer: wide
              ? null
              : Drawer(
                  semanticLabel: 'Navigation',
                  child: SafeArea(child: _navigation(inDrawer: true)),
                ),
          // The page keeps its place in the Row, so crossing the breakpoint
          // keeps its state.
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide) ...[
                SizedBox(width: 290, child: _navigation(inDrawer: false)),
                const VerticalDivider(width: 1),
              ],
              Expanded(child: page),
            ],
          ),
        );
      },
    );
  }
}
