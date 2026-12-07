import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/shell/browser_fullscreen.dart';
import 'package:mz_table_example/shell/gallery_entry.dart';
import 'package:mz_table_example/shell/gallery_frame.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

/// The gallery frame: a searchable, grouped page list beside the selected
/// page, with the global toggles (theme, direction, text scale, density,
/// sample size) in the app bar.
///
/// In full screen the app bar and the page list step aside and the page
/// fills the window (on the web the browser goes full screen too); the
/// page keeps its state either way.
class GalleryShell extends StatefulWidget {
  const GalleryShell({
    required this.entries,
    this.initialPageId,
    this.title = 'mz_table',
    super.key,
  });

  final List<GalleryEntry> entries;
  final String? initialPageId;

  /// The package the pages show, before each page's title.
  final String title;

  @override
  State<GalleryShell> createState() => _GalleryShellState();
}

class _GalleryShellState extends State<GalleryShell>
    with WidgetsBindingObserver {
  late String _selected = _initialPage();
  final _search = TextEditingController();

  String _initialPage() {
    if (widget.initialPageId != null) return widget.initialPageId!;
    final fromUri = _pageIdFromUri(Uri.base);
    return fromUri ?? widget.entries.first.id;
  }

  String? _pageIdFromUri(Uri uri) {
    final candidate =
        uri.queryParameters['page'] ??
        uri.fragment.replaceFirst(RegExp('^/+'), '');
    if (candidate.isEmpty) return null;
    for (final entry in widget.entries) {
      if (entry.id == candidate) return entry.id;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  Future<bool> didPushRouteInformation(
    RouteInformation routeInformation,
  ) async {
    final uri = routeInformation.uri;
    final pathId = uri.path.replaceFirst(RegExp('^/+'), '');
    final candidate =
        uri.queryParameters['page'] ??
        (pathId.isNotEmpty
            ? pathId
            : uri.fragment.replaceFirst(RegExp('^/+'), ''));
    for (final entry in widget.entries) {
      if (entry.id == candidate) {
        _open(entry.id);
        return true;
      }
    }
    return false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    _frameFocus.dispose();
    _pageFocus.dispose();
    super.dispose();
  }

  GalleryEntry get _entry => widget.entries.firstWhere(
    (e) => e.id == _selected,
    orElse: () => widget.entries.first,
  );

  bool _fullscreen = false;

  /// Holds focus in full screen when nothing on the page has it, so Esc
  /// still reaches the shell.
  final _frameFocus = FocusNode(
    debugLabel: 'gallery frame',
    skipTraversal: true,
  );

  /// Tracks whether focus is inside the page subtree (which stays mounted
  /// across full-screen transitions) rather than the nav rail or app bar.
  final _pageFocus = FocusNode(
    debugLabel: 'gallery page',
    skipTraversal: true,
    canRequestFocus: false,
  );

  void _setFullscreen(bool value) {
    if (value == _fullscreen) return;
    setState(() => _fullscreen = value);
    if (value) {
      BrowserFullscreen.enter();
      final focused = FocusManager.instance.primaryFocus;
      if (focused == null || !_pageFocus.descendants.contains(focused)) {
        _frameFocus.requestFocus();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_fullscreen) return;
        final current = FocusManager.instance.primaryFocus;
        if (current == null ||
            (current != _frameFocus &&
                !_frameFocus.descendants.contains(current))) {
          _frameFocus.requestFocus();
        }
      });
    } else {
      BrowserFullscreen.exit();
    }
  }

  void _open(String id, {bool closeDrawer = false}) {
    setState(() => _selected = id);
    if (closeDrawer) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final settings = GallerySettingsScope.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final entry = _entry;
    // Each region is its own traversal group: in plain reading order Tab
    // alternated between the navigation and the page beside it.
    final nav = FocusTraversalGroup(
      child: _GalleryNav(
        entries: widget.entries,
        selected: _selected,
        search: _search,
        onOpen: (id) => _open(id, closeDrawer: !wide),
      ),
    );
    final page = Expanded(
      // Keyed so the page keeps its state when full screen removes the
      // page list in front of it.
      key: const ValueKey('gallery-page'),
      child: Focus(
        focusNode: _pageFocus,
        skipTraversal: true,
        canRequestFocus: false,
        child: FocusTraversalGroup(
          child: GalleryFrame(
            entry: entry,
            fullscreen: _fullscreen,
            onFullscreenChanged: _setFullscreen,
            child: KeyedSubtree(
              key: ValueKey('${entry.id}/${settings.rowCount}'),
              child: Builder(builder: entry.builder),
            ),
          ),
        ),
      ),
    );
    return CallbackShortcuts(
      // Esc leaves full screen unless something inside (an editor, a
      // menu) used it first.
      bindings: {
        if (_fullscreen)
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              _setFullscreen(false),
      },
      child: Focus(
        focusNode: _frameFocus,
        child: Scaffold(
          appBar: _fullscreen
              ? null
              : AppBar(
                  title: Text('${widget.title} · ${entry.title}'),
                  actions: const [_GlobalToggles()],
                ),
          drawer: wide || _fullscreen ? null : Drawer(width: 320, child: nav),
          body: Row(
            children: [
              if (wide && !_fullscreen) ...[
                SizedBox(width: 300, child: nav),
                const VerticalDivider(width: 1),
              ],
              page,
            ],
          ),
        ),
      ),
    );
  }
}

/// The page list: a search field over grouped entries.
class _GalleryNav extends StatefulWidget {
  const _GalleryNav({
    required this.entries,
    required this.selected,
    required this.search,
    required this.onOpen,
  });

  final List<GalleryEntry> entries;
  final String selected;
  final TextEditingController search;
  final ValueChanged<String> onOpen;

  @override
  State<_GalleryNav> createState() => _GalleryNavState();
}

class _GalleryNavState extends State<_GalleryNav> {
  @override
  Widget build(BuildContext context) {
    final query = widget.search.text;
    final shown = [
      for (final entry in widget.entries)
        if (entry.matches(query)) entry,
    ];
    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            key: const ValueKey('gallery-search'),
            controller: widget.search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search),
              hintText: 'Search ${widget.entries.length} pages, APIs…',
              border: const OutlineInputBorder(),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(widget.search.clear),
                    ),
            ),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? const Center(child: Text('No page matches'))
              : ListView(
                  key: const ValueKey('gallery-nav'),
                  primary: false,
                  children: [
                    for (final group in GalleryGroup.values)
                      if (shown.any((e) => e.group == group)) ...[
                        Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            16,
                            16,
                            16,
                            4,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                group.icon,
                                size: 16,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  group.label,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (final entry in shown)
                          if (entry.group == group)
                            ListTile(
                              key: ValueKey('nav-${entry.id}'),
                              dense: true,
                              selected: entry.id == widget.selected,
                              title: Text(entry.title),
                              subtitle: query.isEmpty
                                  ? null
                                  : Text(
                                      entry.summary,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                              onTap: () => widget.onOpen(entry.id),
                            ),
                      ],
                  ],
                ),
        ),
      ],
    );
  }
}

/// Theme, direction, text scale, density and sample size, applied to the
/// whole app.
class _GlobalToggles extends StatelessWidget {
  const _GlobalToggles();

  @override
  Widget build(BuildContext context) {
    final settings = GallerySettingsScope.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: const ValueKey('toggle-theme'),
          tooltip: settings.isDark ? 'Light theme' : 'Dark theme',
          icon: Icon(settings.isDark ? Icons.light_mode : Icons.dark_mode),
          onPressed: () => settings.themeMode = settings.isDark
              ? ThemeMode.light
              : ThemeMode.dark,
        ),
        IconButton(
          key: const ValueKey('toggle-direction'),
          tooltip: settings.direction == TextDirection.ltr
              ? 'Right-to-left'
              : 'Left-to-right',
          icon: Icon(
            settings.direction == TextDirection.ltr
                ? Icons.format_textdirection_r_to_l
                : Icons.format_textdirection_l_to_r,
          ),
          onPressed: () =>
              settings.direction = settings.direction == TextDirection.ltr
              ? TextDirection.rtl
              : TextDirection.ltr,
        ),
        _MenuToggle<double>(
          key: const ValueKey('toggle-text-scale'),
          tooltip: 'Text scale',
          icon: Icons.format_size,
          label: '${settings.textScale}×',
          value: settings.textScale,
          options: {
            0.85: '0.85×',
            1.0: '1×',
            1.25: '1.25×',
            1.5: '1.5×',
            2.0: '2×',
          },
          onSelected: (v) => settings.textScale = v,
        ),
        _MenuToggle<GalleryLook>(
          key: const ValueKey('toggle-look'),
          tooltip: 'Look (MzTableTokens.fromMaterial / fromCupertino)',
          icon: Icons.palette_outlined,
          label: settings.look.label,
          value: settings.look,
          options: {for (final l in GalleryLook.values) l: l.label},
          onSelected: (v) => settings.look = v,
        ),
        _MenuToggle<MzTableDensity>(
          key: const ValueKey('toggle-density'),
          tooltip: 'Density (MzTableTokens)',
          icon: Icons.density_medium,
          label: settings.density.name,
          value: settings.density,
          options: {for (final d in MzTableDensity.values) d: d.name},
          onSelected: (v) => settings.density = v,
        ),
        _MenuToggle<int>(
          key: const ValueKey('toggle-rows'),
          tooltip: 'Sample rows per page',
          icon: Icons.dataset_outlined,
          label: '${settings.rowCount} rows',
          value: settings.rowCount,
          options: {for (final n in GallerySettings.rowCounts) n: '$n rows'},
          onSelected: (v) => settings.rowCount = v,
        ),
        const SizedBox(width: 8),
      ],
    );
  }
}

class _MenuToggle<T> extends StatelessWidget {
  const _MenuToggle({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.value,
    required this.options,
    required this.onSelected,
    super.key,
  });

  final String tooltip;
  final IconData icon;
  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: tooltip,
    initialValue: value,
    onSelected: onSelected,
    itemBuilder: (context) => [
      for (final MapEntry(:key, value: text) in options.entries)
        PopupMenuItem(
          value: key,
          // The current choice takes focus, so arrow keys work at once.
          child: Focus(autofocus: key == value, child: Text(text)),
        ),
    ],
    // A tap target of at least 48 pixels, as an IconButton's.
    child: ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: kMinInteractiveDimension,
        minHeight: kMinInteractiveDimension,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 20),
            if (MediaQuery.sizeOf(context).width >= 1200) ...[
              const SizedBox(width: 4),
              Text(label),
            ],
          ],
        ),
      ),
    ),
  );
}
