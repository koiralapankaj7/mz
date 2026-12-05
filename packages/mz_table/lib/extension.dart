/// What a package that extends the table builds on, below the app's API
/// in `package:mz_table/mz_table.dart`, as Flutter's `rendering.dart` sits
/// under `widgets.dart`: the table's text cache, which a widget painting
/// text in a table lays it out through (`MzTextCache.maybeOf`), and its
/// foreground, which a drawing across rows places itself by
/// (`MzTableForeground.maybeOf`), and the row its cursor is on now, by key
/// (`mzTableCursorRowOf`). The
/// package mz_timeline is built on it; an app needs none of it.
library;

export 'src/rendering/mz_table_node.dart' show MzTableForeground;
export 'src/rendering/mz_text_cache.dart' show MzCachedParagraph, MzTextCache;
export 'src/table/mz_sliver_table.dart' show mzTableCursorRowOf;
