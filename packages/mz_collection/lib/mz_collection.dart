// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Pure Dart collection state management for lists, grids, tables, and trees.
///
/// - **CollectionController** - Owns direct domain objects by key and applies
///   the borrowed managers; exposes the result as a `Node` tree
/// - **Reactive stream bindings** - `CollectionController.bindStream`,
///   `bindEvents`, and `CollectionStreamEvent` for Drift/Firestore snapshots
///   and delta feeds with optional diffing and coalescing
/// - **FilterManager** / **SortManager** / **GroupManager** - Independent
///   query managers (filters with search and fuzzy search, multi-level
///   sorting, nested and multi-value grouping)
/// - **SelectionManager** - Selected keys per scope with tri-state queries
/// - **CollectionProjection** - Indexed view (headers, items, tree rows) for
///   virtualized rendering
/// - **CollectionEdits** - Undoable edits with dirty tracking
/// - **AggregationManager** - Group-level aggregates
/// - **ValueFilter** / **FieldFilter** / **ValueFilterParser** - Column
///   value filters, typed filter text and JSON
/// - **CellSearch** - Find in grid over cell texts
/// - **HighlightRules** - Conditional formatting rules and their column
///   statistics
/// - **fillSeries** - What a fill handle continues
/// - Export writers (CSV, TSV, HTML, XLSX) are in
///   `package:mz_collection/export.dart`; standalone pagination is in
///   `package:mz_collection/pagination.dart`; timeline scheduling is in
///   `package:mz_collection/scheduling.dart`
/// - **LinkManager** - DAG relationships between nodes
/// - **DataLoader**, **PageRequest**, **PageResponse**, **PageToken** -
///   Remote pages through `CollectionController.load`
/// - **CollectionSnapshot** - Query, selection and expansion state as JSON
///   or a query string
///
/// ## Quick Start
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
library;

export 'src/controller/collection_controller.dart';
export 'src/controller/collection_edits.dart';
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
    hide calendarDay, civilDayNumber, compareToOperand, isDateOnly;
export 'src/selection/selection_manager.dart';
export 'src/structure/link_manager.dart';
export 'src/structure/node.dart';
