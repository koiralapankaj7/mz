/// Compile-time check for G1: the collection barrel and the standalone
/// pagination library export together without an `ambiguous_export`.
/// `dart analyze` (CI) fails if a second `PageResponse` reappears.
library;

export 'package:mz_collection/mz_collection.dart';
export 'package:mz_collection/pagination.dart';
