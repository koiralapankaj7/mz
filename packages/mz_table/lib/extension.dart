/// @docImport 'package:mz_table/extension.dart';
/// @docImport 'package:mz_table/mz_table.dart';
///
/// Low-level extension primitives for packages built on top of
/// `package:mz_table/mz_table.dart`.
///
/// This library exposes table internals intended for companion packages (such
/// as timeline or chart overlays) rather than typical application code:
///
///  * [MzTextCache] and [MzCachedParagraph], obtained via
///    [MzTextCache.maybeOf], for sharing the table's laid-out text cache.
///  * [MzTableForeground], obtained via [MzTableForeground.maybeOf], for
///    positioning custom drawings across rows in the table foreground layer.
///  * [mzTableCursorRowOf], which observes the key of the row currently
///    holding the table cursor.
library;

export 'src/rendering/mz_table_node.dart' show MzTableForeground;
export 'src/rendering/mz_text_cache.dart' show MzCachedParagraph, MzTextCache;
export 'src/table/mz_sliver_table.dart' show mzTableCursorRowOf;
