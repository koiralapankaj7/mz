import 'package:flutter/widgets.dart';

/// A navigation group in the gallery.
@immutable
class GalleryArea {
  /// Creates an area.
  const GalleryArea(this.title, this.icon);

  /// Group header text.
  final String title;

  /// Group icon.
  final IconData icon;
}

/// One feature page: metadata for navigation/search plus its builder.
@immutable
class GalleryPage {
  /// Creates a page entry.
  const GalleryPage({
    required this.id,
    required this.area,
    required this.title,
    required this.summary,
    required this.tryThis,
    required this.builder,
    this.keywords = const [],
  });

  /// Stable identifier (used for keys and tests).
  final String id;

  /// Navigation group.
  final GalleryArea area;

  /// Navigation and header title.
  final String title;

  /// One or two sentences on what the page demonstrates.
  final String summary;

  /// Short list of things to try.
  final List<String> tryThis;

  /// API names searched by the navigation filter.
  final List<String> keywords;

  /// Builds the live demo.
  final WidgetBuilder builder;

  /// Whether this page matches a lower-case search [query].
  bool matches(String query) {
    if (query.isEmpty) return true;
    return [
      title,
      area.title,
      summary,
      ...keywords,
    ].any((text) => text.toLowerCase().contains(query));
  }
}
