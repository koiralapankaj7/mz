import 'package:flutter/material.dart';
import 'package:mz_sliver_example/shell/gallery_page_spec.dart';

/// Searchable navigation list of the gallery pages, grouped by area.
class GalleryNav extends StatefulWidget {
  /// Creates the list.
  const GalleryNav({
    super.key,
    required this.pages,
    required this.selectedId,
    required this.onSelect,
  });

  /// Every page.
  final List<GalleryPageSpec> pages;

  /// The open page, highlighted.
  final String? selectedId;

  /// Called with the tapped page.
  final ValueChanged<GalleryPageSpec> onSelect;

  @override
  State<GalleryNav> createState() => _GalleryNavState();
}

class _GalleryNavState extends State<GalleryNav> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final matches = widget.pages.where((p) => p.matches(_query)).toList();
    final tiles = <Widget>[];
    for (final area in GalleryArea.values) {
      final inArea = matches.where((p) => p.area == area).toList();
      if (inArea.isEmpty) continue;
      tiles.add(
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 4),
          child: Row(
            children: [
              Icon(area.icon, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  area.label,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      for (final page in inArea) {
        tiles.add(
          ListTile(
            key: ValueKey('nav:${page.id}'),
            title: Text(page.title),
            subtitle: Text(
              page.summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            selected: page.id == widget.selectedId,
            onTap: () => widget.onSelect(page),
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            key: const ValueKey('nav-search'),
            controller: _search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Search ${widget.pages.length} pages or APIs',
              border: const OutlineInputBorder(),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() {
                        _search.clear();
                        _query = '';
                      }),
                    ),
            ),
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: matches.isEmpty
              ? const Center(child: Text('No page matches'))
              : ListView(key: const ValueKey('nav-list'), children: tiles),
        ),
      ],
    );
  }
}
