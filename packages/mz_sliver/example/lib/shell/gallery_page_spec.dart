import 'package:flutter/material.dart';

/// Feature areas the navigation groups pages under.
enum GalleryArea {
  /// Data and widget fundamentals.
  basics('Basics', Icons.view_list_outlined),

  /// List, grid, masonry and custom layouts.
  layouts('Layouts', Icons.dashboard_outlined),

  /// Painted dividers and section backgrounds.
  decoration('Decoration', Icons.format_paint_outlined),

  /// Pinned headers, footers and sibling slivers.
  sections('Sections & pinning', Icons.vertical_align_top),

  /// Indexed data, revisions and index edits.
  data('Data & index', Icons.storage_outlined),

  /// Revealing items, focus and scroll anchoring.
  navigation('Navigation & focus', Icons.my_location_outlined),

  /// Drag and drop.
  reorder('Reorder', Icons.drag_indicator),

  /// Mount pacing and large data.
  performance('Performance', Icons.speed_outlined),

  /// Element and state lifetime.
  state('State', Icons.memory_outlined),

  /// Direction, accessibility and theming.
  platform('Platform', Icons.public),

  /// The original ported lab.
  labs('Labs', Icons.science_outlined);

  const GalleryArea(this.label, this.icon);

  /// Display name.
  final String label;

  /// Navigation icon.
  final IconData icon;
}

/// One entry of the gallery catalog.
@immutable
class GalleryPageSpec {
  /// Creates an entry.
  const GalleryPageSpec({
    required this.id,
    required this.area,
    required this.title,
    required this.summary,
    required this.builder,
    this.keywords = const [],
  });

  /// Stable id, used for navigation keys and tests.
  final String id;

  /// Navigation group.
  final GalleryArea area;

  /// Title in the navigation list.
  final String title;

  /// One-line summary under the title.
  final String summary;

  /// API names and terms matched by the search field.
  final List<String> keywords;

  /// Builds the page.
  final WidgetBuilder builder;

  /// Whether the page matches the lower-case [query].
  bool matches(String query) {
    if (query.isEmpty) return true;
    return [
      title,
      summary,
      area.label,
      ...keywords,
    ].any((text) => text.toLowerCase().contains(query));
  }
}
