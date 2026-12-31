// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Pure Dart collection state management for lists, grids, tables, and trees.
///
/// Operates directly on caller domain objects `T` without per-item wrappers:
///
/// * [CollectionController] owns domain items by key, applies borrowed query
///   managers, and exposes the resulting [Node] hierarchy.
/// * Reactive stream bindings ([CollectionController.bindStream],
///   [CollectionController.bindEvents], and [CollectionStreamEvent]) ingest
///   snapshot and delta feeds with optional diffing and coalescing.
/// * [FilterManager], [SortManager], and [GroupManager] provide independent
///   filtering, search, fuzzy search, multi-level sorting, and nested or
///   multi-value grouping.
/// * [SelectionManager] tracks selected keys per scope with tri-state queries
///   and inverted selection.
/// * [CollectionProjection] exposes an O(1)-indexed flat slot view (headers,
///   items, tree rows, and per-section load-more slots) for virtualized UIs.
/// * [CollectionEdits] tracks staged cell edits with dirty detection and
///   bounded undo/redo.
/// * [AggregationManager] computes live section-level aggregates.
/// * [ValueFilter], [FieldFilter], and [ValueFilterParser] provide typed
///   column filter predicates, expression parsing, and JSON serialization.
/// * [CellSearch] searches formatted cell text incrementally across fields.
/// * [HighlightRules] evaluates conditional formatting rules and column
///   statistics.
/// * [fillSeries] extrapolates arithmetic, date, and pattern sequences for
///   spreadsheet fill handles.
/// * [LinkManager] tracks directed acyclic relationships between nodes.
/// * [DataLoader], [PageRequest], [PageResponse], and [PageToken] drive remote
///   pagination through [CollectionController.load].
/// * [CollectionSnapshot] serializes query, selection, and expansion state as
///   JSON or a URL query string.
///
/// ```dart
/// import 'package:mz_collection/mz_collection.dart';
///
/// typedef Task = ({String id, String status});
///
/// void main() {
///   final filter = FilterManager<Task>(
///     filters: [
///       Filter<Task, String>(id: 'status', test: (t, s) => t.status == s),
///     ],
///   );
///   final controller = CollectionController<Task>(
///     keyOf: (task) => task.id,
///     filter: filter,
///   )..addAll([(id: '1', status: 'active'), (id: '2', status: 'done')]);
///
///   controller.addChangeListener(() {
///     print('Collection changed: ${controller.length} items');
///   });
///   filter['status']!.add('active'); // Collection changed: 1 items
///
///   controller.dispose();
///   filter.close();
/// }
/// ```
///
/// Companion libraries:
///
/// * `package:mz_collection/pagination.dart` for standalone [Paginator],
///   [PageStore], [PaginationState], and generation-safe request engines.
/// * `package:mz_collection/export.dart` for formula-safe CSV, TSV, HTML, JSON,
///   and XLSX writers via [ExportGrid].
/// * `package:mz_collection/scheduling.dart` for pure-Dart timeline
///   dependency scheduling via [Schedule].
///
/// @docImport 'export.dart';
/// @docImport 'mz_collection.dart';
/// @docImport 'pagination.dart';
/// @docImport 'scheduling.dart';
library;

export 'src/controller/collection_controller.dart';
export 'src/controller/collection_edits.dart';
export 'src/controller/collection_overlay.dart';
export 'src/controller/collection_projection.dart';
export 'src/controller/collection_stream.dart';
export 'src/core/core.dart';
export 'src/core/sliced_work.dart';
export 'src/paging/pagination.dart';
export 'src/paging/pagination_adapter.dart';
export 'src/query/aggregation.dart' hide AggregateTally;
export 'src/query/cell_search.dart';
export 'src/query/fill_series.dart';
export 'src/query/filter_manager.dart';
export 'src/query/fuzzy_search.dart';
export 'src/query/group_manager.dart';
export 'src/query/highlight_rules.dart';
// sortPositions is @internal: the controller imports it from its file.
export 'src/query/sort_manager.dart' hide sortPositions;
export 'src/query/value_filter.dart'
    hide
        calendarDay,
        civilDayNumber,
        compareToOperand,
        isDateOnly,
        isSameValue,
        readIsoDate,
        valueHash;
export 'src/selection/selection_manager.dart' hide HeldItems;
export 'src/structure/link_manager.dart';
export 'src/structure/node.dart';
