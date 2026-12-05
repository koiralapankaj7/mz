import 'package:flutter/widgets.dart';
import 'package:mz_collection_example/shell/feature_api_names.dart';

/// One page of the gallery.
@immutable
class FeatureEntry {
  const FeatureEntry({
    required this.id,
    required this.area,
    required this.title,
    required this.blurb,
    required this.builder,
    this.smokeAction,
    this.keywords = const [],
  });

  /// Stable id (also the navigation key `nav-<id>`).
  final String id;

  /// Navigation group.
  final String area;
  final String title;

  /// One line shown under the title in the navigation list.
  final String blurb;

  /// Label of a control the smoke test taps on this page; null for the
  /// pagination engine pages, which `test/pagination/` covers.
  final String? smokeAction;
  final WidgetBuilder builder;

  /// API names the navigation search matches besides title and blurb (and
  /// the names `FEATURES.md` maps to this page, see [featureApiNames]).
  final List<String> keywords;

  /// Whether the navigation search [query] matches this page: its title,
  /// area, blurb, [keywords] or API names, ignoring case.
  bool matches(String query) {
    final lower = query.trim().toLowerCase();
    if (lower.isEmpty) return true;
    return [
      title,
      area,
      blurb,
      ...keywords,
      ...?featureApiNames[id],
    ].any((text) => text.toLowerCase().contains(lower));
  }
}
