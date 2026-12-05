import 'package:material_ui/material_ui.dart';

/// Feature areas of the gallery's navigation, in display order.
enum GalleryGroup {
  showcase('Real-world screens', Icons.business_outlined),
  basics('Basics', Icons.table_chart_outlined),
  columns('Columns & sizing', Icons.view_column_outlined),
  pinning('Pinning', Icons.push_pin_outlined),
  sorting('Sorting', Icons.sort),
  filtering('Filtering', Icons.filter_alt_outlined),
  grouping('Grouping & aggregates', Icons.account_tree_outlined),
  tree('Tree & detail rows', Icons.subdirectory_arrow_right),
  selection('Selection', Icons.check_box_outlined),
  editing('Editing', Icons.edit_outlined),
  clipboard('Clipboard & export', Icons.content_copy),
  menus('Menus & panels', Icons.menu_open),
  views('Saved views & find', Icons.bookmark_border),
  keyboard('Keyboard & focus', Icons.keyboard_outlined),
  spans('Row & column spans', Icons.merge_type),
  cells('Cell decorations', Icons.format_paint_outlined),
  rows('Rows', Icons.reorder),
  data('Data loading', Icons.cloud_download_outlined),
  composition('Composition', Icons.dashboard_customize_outlined),
  // mz_timeline's example (packages/mz_timeline/example) shows its pages
  // in this gallery under this group.
  timeline('Timeline', Icons.view_timeline_outlined),
  touch('Touch', Icons.swipe_outlined),
  theming('Theming', Icons.palette_outlined),
  i18n('Localization & accessibility', Icons.translate),
  performance('Performance', Icons.speed);

  const GalleryGroup(this.label, this.icon);

  /// Navigation heading.
  final String label;

  /// Navigation icon.
  final IconData icon;
}

/// One page of the gallery.
@immutable
class GalleryEntry {
  const GalleryEntry({
    required this.id,
    required this.title,
    required this.group,
    required this.summary,
    required this.source,
    required this.builder,
    this.keywords = const [],
  });

  /// Stable id (navigation keys, tests, deep links).
  final String id;

  /// Navigation and page title.
  final String title;

  /// Navigation group.
  final GalleryGroup group;

  /// One line shown under the title in the navigation search results.
  final String summary;

  /// API names and words the navigation search matches besides the title.
  final List<String> keywords;

  /// The page's source file, relative to the example package (for example
  /// `lib/pages/basics/quick_start_page.dart`); the code view loads it as
  /// an asset.
  final String source;

  /// Builds the page.
  final WidgetBuilder builder;

  /// Whether the navigation search [query] matches this page.
  bool matches(String query) {
    final words = query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    final haystack = [
      title,
      summary,
      group.label,
      ...keywords,
    ].join(' ').toLowerCase();
    return words.every(haystack.contains);
  }
}
