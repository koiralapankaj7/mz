import 'package:mz_collection_example/pages/aggregation/aggregation_page.dart';
import 'package:mz_collection_example/pages/core/lifecycle_page.dart';
import 'package:mz_collection_example/pages/data/crud_page.dart';
import 'package:mz_collection_example/pages/edits/edits_page.dart';
import 'package:mz_collection_example/pages/overview/playground_page.dart';
import 'package:mz_collection_example/pages/paging/group_paging_page.dart';
import 'package:mz_collection_example/pages/paging/pagination_page.dart';
import 'package:mz_collection_example/pages/paging/remote_query_page.dart';
import 'package:mz_collection_example/pages/performance/large_collection_page.dart';
import 'package:mz_collection_example/pages/projection/projection_page.dart';
import 'package:mz_collection_example/pages/query/filtering_page.dart';
import 'package:mz_collection_example/pages/query/grouping_page.dart';
import 'package:mz_collection_example/pages/query/search_page.dart';
import 'package:mz_collection_example/pages/query/sorting_page.dart';
import 'package:mz_collection_example/pages/selection/selection_page.dart';
import 'package:mz_collection_example/pages/state/snapshot_page.dart';
import 'package:mz_collection_example/pages/structure/links_page.dart';
import 'package:mz_collection_example/pages/structure/node_page.dart';
import 'package:mz_collection_example/pages/trees/item_tree_page.dart';
import 'package:mz_collection_example/pages/trees/lazy_tree_page.dart';
import 'package:mz_collection_example/pagination/pages/pagination_pages.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';
import 'package:mz_collection_example/pagination/shell/pagination_page_view.dart';
import 'package:mz_collection_example/shell/feature_entry.dart';

/// Every gallery page, in navigation order. `example/FEATURES.md` maps the
/// public API to these ids.
final List<FeatureEntry> featureCatalog = [
  FeatureEntry(
    id: 'playground',
    area: 'Overview',
    title: 'Playground',
    blurb: 'All managers together over 100–100k records',
    smokeAction: 'Add item',
    builder: (_) => const PlaygroundPage(),
  ),
  FeatureEntry(
    id: 'crud',
    area: 'Data',
    title: 'CRUD & keyed mutations',
    blurb: 'add, insert, update, upsert, remove, move, applyDiff, replaceAll',
    smokeAction: 'add',
    keywords: const ['prependAll', 'removeWhere', 'getAll', 'changes'],
    builder: (_) => const CrudPage(),
  ),
  FeatureEntry(
    id: 'edits',
    area: 'Data',
    title: 'Edits, undo & redo',
    blurb: 'CollectionEdits: setField, transactions, accept, revert',
    smokeAction: 'raise Engineering 10%',
    keywords: const ['CollectionEdits', 'undo', 'redo', 'dirty', 'record'],
    builder: (_) => const EditsPage(),
  ),
  FeatureEntry(
    id: 'sorting',
    area: 'Query',
    title: 'Sorting',
    blurb: 'Value, comparable, comparator, custom; chains; tri-state',
    smokeAction: 'primary salary',
    keywords: const [
      'SortManager',
      'ValueSortOption',
      'ComparableSortOption',
      'ComparatorSortOption',
      'CustomSortOption',
      'SortOrder',
      'nullsLast',
    ],
    builder: (_) => const SortingPage(),
  ),
  FeatureEntry(
    id: 'filtering',
    area: 'Query',
    title: 'Filtering',
    blurb: 'Filters, any/all, single select, AND/OR, expressions',
    smokeAction: 'Engineering',
    keywords: const [
      'FilterManager',
      'FilterMode',
      'CompositionMode',
      'FilterExpression',
      'setExpression',
    ],
    builder: (_) => const FilteringPage(),
  ),
  FeatureEntry(
    id: 'search',
    area: 'Query',
    title: 'Search & fuzzy search',
    blurb: 'SearchFilter, FuzzySearchFilter, Levenshtein utilities',
    smokeAction: 'distances',
    keywords: const ['FuzzyMatchStrategy', 'levenshtein', 'similarity'],
    builder: (_) => const SearchPage(),
  ),
  FeatureEntry(
    id: 'grouping',
    area: 'Query',
    title: 'Grouping',
    blurb: 'Nested, sorted, multi-value groups; collapse',
    smokeAction: 'collapseAll',
    keywords: const ['GroupManager', 'GroupOption', 'multi', 'reorder'],
    builder: (_) => const GroupingPage(),
  ),
  FeatureEntry(
    id: 'remote',
    area: 'Query',
    title: 'Remote queries',
    blurb: 'TransformSource remote / combined, PageRequest criteria',
    smokeAction: 'sort by salary',
    keywords: const ['TransformSource', 'FilterCriteria', 'SortCriteria'],
    builder: (_) => const RemoteQueryPage(),
  ),
  FeatureEntry(
    id: 'selection',
    area: 'Selection',
    title: 'Selection & scopes',
    blurb: 'Single / multi, scopes, tri-state groups, snapshots',
    smokeAction: 'select all visible',
    keywords: const ['SelectionManager', 'SelectionState', 'Tristate'],
    builder: (_) => const SelectionPage(),
  ),
  FeatureEntry(
    id: 'tree',
    area: 'Trees',
    title: 'Item trees',
    blurb: 'parentKeyOf, expand / collapse, tree filter, selectTree',
    smokeAction: 'expandAll',
    keywords: const ['parentKeyOf', 'treeAt', 'selectTree', 'childKeysOf'],
    builder: (_) => const ItemTreePage(),
  ),
  FeatureEntry(
    id: 'lazy-tree',
    area: 'Trees',
    title: 'Lazy tree & per-node paging',
    blurb: 'childHints, loadChildren, load-more rows, retry',
    smokeAction: 'mayHaveChildren(root-1)',
    keywords: const ['loadChildren', 'childHints', 'refreshChildren'],
    builder: (_) => const LazyTreePage(),
  ),
  FeatureEntry(
    id: 'projection',
    area: 'Projection',
    title: 'CollectionProjection',
    blurb: 'Slots, headers, ids, runs, lookups, change events',
    smokeAction: 'toggle first group',
    keywords: const ['ProjectionInsert', 'slotIds', 'forEachRun', 'indexOfKey'],
    builder: (_) => const ProjectionPage(),
  ),
  FeatureEntry(
    id: 'pagination',
    area: 'Pagination',
    title: 'Pagination',
    blurb: 'dataLoader, tokens, both edges, errors, retry, adapter',
    smokeAction: 'load trailing',
    keywords: const [
      'PageToken',
      'PageResponse',
      'PaginationState',
      'CollectionPaginationAdapter',
    ],
    builder: (_) => const PaginationPage(),
  ),
  FeatureEntry(
    id: 'group-paging',
    area: 'Pagination',
    title: 'Per-group paging',
    blurb: 'Group child hints, loadChildren per group',
    smokeAction: 'load more Engineering',
    builder: (_) => const GroupPagingPage(),
  ),
  ...paginationPages.map(_paginationEntry),
  FeatureEntry(
    id: 'aggregation',
    area: 'Analysis',
    title: 'Aggregation',
    blurb: 'count, sum, avg, min, max, distinct, custom per group',
    smokeAction: 'add employee',
    keywords: const ['AggregationManager', 'AggregateResult'],
    builder: (_) => const AggregationPage(),
  ),
  FeatureEntry(
    id: 'large',
    area: 'Performance',
    title: 'Large collections',
    blurb: '100k items, sliceThreshold, yieldSlice, settle',
    smokeAction: 'add one',
    keywords: const ['sliceThreshold', 'whenSettled', 'isRebuilding'],
    builder: (_) => const LargeCollectionPage(),
  ),
  FeatureEntry(
    id: 'snapshots',
    area: 'State',
    title: 'Snapshots & restore',
    blurb: 'CollectionSnapshot JSON / query string round trips',
    smokeAction: 'capture',
    keywords: const ['captureState', 'restoreState', 'toQueryString'],
    builder: (_) => const SnapshotPage(),
  ),
  FeatureEntry(
    id: 'links',
    area: 'Structure',
    title: 'Links',
    blurb: 'LinkManager: typed links, paths, reachability',
    smokeAction: 'findPath',
    keywords: const ['NodeLink', 'LinkDirection'],
    builder: (_) => const LinksPage(),
  ),
  FeatureEntry(
    id: 'node',
    area: 'Structure',
    title: 'Node tree',
    blurb: 'Node<T>: children, moves, collapse, traversal, clone',
    smokeAction: 'sort items',
    keywords: const ['Node', 'CollapseSnapshot'],
    builder: (_) => const NodePage(),
  ),
  FeatureEntry(
    id: 'lifecycle',
    area: 'Core',
    title: 'Identity & lifecycle',
    blurb: 'Dispose vs close, ChangeListenable, Tristate',
    smokeAction: 'disposed controller',
    keywords: const ['ChangeListenable', 'Tristate'],
    builder: (_) => const LifecyclePage(),
  ),
];

/// A page of the pagination engine (`package:mz_collection/pagination.dart`)
/// in the Pagination section; `test/pagination/` covers these pages.
FeatureEntry _paginationEntry(GalleryPage page) => FeatureEntry(
  id: page.id,
  area: 'Pagination',
  title: page.title,
  blurb: page.summary,
  keywords: page.keywords,
  builder: (_) => PaginationPageView(page: page),
);
