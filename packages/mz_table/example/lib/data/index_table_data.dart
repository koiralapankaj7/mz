import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_table/mz_table.dart';

/// All the data state a gallery page gives its rebuilt table
/// (`package:mz_table/mz_table.dart`), on mz_collection: the rows (sort,
/// filter, group, tree, expansion, row selection, paging) and the columns
/// (width spec, order, pin, visibility, fold), with committed and batch
/// edits and their validation results.
///
/// The table owns none of it (the app owns data state): it reads the rows
/// by index ([rows]) and reports what the user does, one event family per
/// callback. Each handler here applies one family (the column events
/// through their pure `applyTo`), and this notifies; a page is
///
/// ```dart
/// ListenableBuilder(
///   listenable: data,
///   builder: (context, _) => MzTable(
///     delegate: data.rows,
///     columns: data.columns,
///     sorting: data.sorting,
///     columnResizing: MzColumnResizing(onResize: data.onColumnResize),
///   ),
/// )
/// ```
///
/// The table's columns read their cells by row index; the data reads the
/// same columns per item (to sort, filter, group, search, total and write
/// them) through the [ItemReads] a column carries in `MzColumn.data`
/// ([itemColumn] makes both from one set of item reads), or through the
/// `values` and `texts` given by column id.
///
/// [rows] reads mz_collection's [CollectionProjection]: each read is O(1)
/// (a key lookup O(log n)), so the table's work stays O(visible) or
/// O(changed), never O(rows).
///
/// Like a [TextEditingController], it is made once (in `initState`) and
/// disposed with the page.
class IndexTableData<T> extends ChangeNotifier {
  /// Data over [items], keyed by [keyOf], shown in [columns].
  ///
  /// `values` gives a column id the value a sort, a grouping, a filter or
  /// a total by that column reads, and `texts` the text a [search] looks
  /// in, beside the columns' own [ItemReads]. [compare] gives a column its
  /// own order instead. [parentKeyOf] makes the items a tree, kept inside
  /// each group when grouped with [treeInGroups]. [loader] loads them in
  /// pages. `copy` makes the copy of an item an edit writes into.
  IndexTableData({
    required this._keyOf,
    List<MzColumnNode> columns = const [],
    Iterable<T> items = const [],
    this._values = const {},
    this._texts = const {},
    this._compare = const {},
    String? Function(T item)? parentKeyOf,
    bool initiallyExpanded = false,
    bool treeInGroups = false,
    this._copy,
    List<MzSortKey> sortKeys = const [],
    List<Object> groupBy = const [],
    DataLoader<T>? loader,
    bool loadMoreRows = false,
    this.groupFooters = false,
    this._groupPageSize,
  }) {
    collection = CollectionController<T>(
      keyOf: _keyOf,
      parentKeyOf: parentKeyOf,
      initiallyExpanded: initiallyExpanded,
      treeInGroups: treeInGroups,
      dataLoader: loader,
      sort: _sort,
      filter: _filter,
      group: _group,
    )..addAll(items);
    projection = CollectionProjection<T>(
      controller: collection,
      aggregations: _aggregations,
      loadMore: loadMoreRows,
    );
    edits = CollectionEdits<T>(collection);
    _sortKeys = List.unmodifiable(sortKeys);
    _groupBy = List.unmodifiable(groupBy);
    this.columns = columns;
    projection.addChangeListener(notifyListeners);
    collection.selection.addChangeListener(notifyListeners);
    collection.addChangeListener(_collectionChanged);
    edits.addChangeListener(_editsChanged);
  }

  /// The items, their order, sections and expansion, selection and pages:
  /// mz_collection's controller, which this data owns.
  late final CollectionController<T> collection;

  /// The rows the collection shows, by position (headers, items, tree
  /// rows, load-more rows).
  late final CollectionProjection<T> projection;

  /// Undoable edits of the items, dirty since the last [save].
  late final CollectionEdits<T> edits;

  final _sort = SortManager<T>();
  final _filter = FilterManager<T>();
  final _group = GroupManager<T>();
  final _aggregations = AggregationManager<T>();

  final String Function(T item) _keyOf;
  final Map<Object, Object? Function(T item)> _values;
  final Map<Object, String Function(T item)> _texts;
  final T Function(T item)? _copy;

  // --------------------------------------------------------------- items

  /// The key of [item] (mz_collection's identity, a String): the row key
  /// the table names its row by.
  String keyOf(T item) => _keyOf(item);

  /// Every item, in source order (filters, sort and groups not applied).
  List<T> get items => collection.sourceItems;

  /// Replaces every item (a new sample, a reload).
  set items(Iterable<T> value) => collection.replaceAll(value);

  /// The item keyed [key], if any.
  T? itemOf(Object key) => collection['$key'];

  /// The items whose parent ([CollectionController.parentKeyOf]) is the
  /// item keyed [key], or the items without a parent for null; in source
  /// order, filters not applied. The first read after a change of the
  /// items indexes them once, O(items).
  List<T> childrenOf(Object? key) =>
      (_children ??= _indexChildren())[key == null ? null : '$key'] ?? const [];

  Map<String?, List<T>>? _children;

  void _collectionChanged() {
    _children = null;
    _pruneMissingRows();
  }

  void _pruneMissingRows() {
    if (_pending.isEmpty &&
        _errors.isEmpty &&
        _rowErrors.isEmpty &&
        _refused.isEmpty &&
        _checked.isEmpty) {
      return;
    }
    bool missing(Object key) => collection['$key'] == null;
    var changed = false;
    if (_pending.keys.any(missing)) {
      _pending = {
        for (final MapEntry(:key, :value) in _pending.entries)
          if (!missing(key)) key: value,
      };
      changed = true;
    }
    if (_errors.keys.any(missing)) {
      _errors = {
        for (final MapEntry(:key, :value) in _errors.entries)
          if (!missing(key)) key: value,
      };
      changed = true;
    }
    if (_rowErrors.keys.any(missing)) {
      _rowErrors = {
        for (final MapEntry(:key, :value) in _rowErrors.entries)
          if (!missing(key)) key: value,
      };
      changed = true;
    }
    final refusedBefore = _refused.length;
    _refused.removeWhere((cell) => missing(cell.$1));
    if (_refused.length != refusedBefore) changed = true;
    final checkedBefore = _checked.length;
    _checked.removeWhere((cell, _) => missing(cell.$1));
    if (_checked.length != checkedBefore) changed = true;
    if (changed) _resultsChanged();
  }

  Map<String?, List<T>> _indexChildren() {
    final children = <String?, List<T>>{};
    for (final item in collection.sourceItems) {
      final parent = collection.parentKeyOf(item);
      (children[collection[parent ?? ''] == null ? null : parent] ??= []).add(
        item,
      );
    }
    return children;
  }

  /// Adds [item] at the end of the source order.
  void add(T item) => collection.add(item);

  /// Inserts [item] at [index] of the source order.
  void insert(int index, T item) => collection.insert(index, item);

  /// Removes the item keyed [key]; returns it.
  T? remove(Object key) => collection.remove('$key');

  /// Replaces the item keyed [key] by [update] of it.
  void update(Object key, T Function(T item) update) =>
      collection.update('$key', update);

  /// Tells the data that [item] changed in place: its row builds again and
  /// takes its place under the sort, filters and groups.
  void changed(T item) {
    final key = _keyOf(item);
    collection.update(key, (_) => item);
    revised([item]);
  }

  /// Tells the data that [items] changed in place while their rows keep
  /// their places: the table builds again and its rows on screen read
  /// their cells again; nothing moves ([requery] places them), so the
  /// [dataVersion] holds.
  // ignore: avoid_unused_parameters, the items that changed (the table
  // reads every row it shows again on each build).
  void revised(Iterable<T> items) => notifyListeners();

  /// Runs the sort, filters and groups again over every item (items that
  /// changed in place).
  void requery() => collection.replaceAll(List.of(collection.sourceItems));

  List<T> _shownItems = const [];
  Object? _shownAt;

  /// The items the rows show, in their order (group rows and load-more
  /// rows left out), read once per change of the rows.
  List<T> get shown {
    final version = projection.version;
    if (version != _shownAt) {
      _shownItems = List.unmodifiable([
        for (var i = 0; i < projection.totalSlots; i++)
          if (_isItem(i)) projection.getItem(i) as T,
      ]);
      _shownAt = version;
    }
    return _shownItems;
  }

  // ------------------------------------------------------- the index reads

  /// The number of rows shown: items, group rows and load-more rows.
  int get rowCount => projection.totalSlots;

  /// What the rows are now: it moves on every change of the rows shown
  /// (their order, kinds and count), so a table that last placed the rows
  /// at another version places them again. An item changed in place
  /// ([revised]) keeps it: the table reads the rows on screen on every
  /// build (contract A6).
  Object get dataVersion => projection.version;

  /// Whether the projection row at [index] is a group row.
  bool isGroupAt(int index) => projection.isHeader(index);

  /// Whether the projection row at [index] is a group's load-more row.
  bool isLoadMoreAt(int index) => projection.loadMoreAt(index) != null;

  /// Whether the projection row at [index] shows an item (not a group or
  /// load-more row).
  bool isItemAt(int index) => _isItem(index);

  bool _isItem(int index) =>
      index >= 0 &&
      index < projection.totalSlots &&
      !projection.isHeader(index) &&
      projection.loadMoreAt(index) == null;

  /// The item the table row at [index] shows; null for a group, footer,
  /// load-more or custom row. It reads the rows the data last handed the
  /// table ([rows] or [rowsWith]), so a column's cell reads
  /// (`MzColumn.text`, `cellBuilder`, ...) find their item through it.
  T? itemAt(int index) => (_handed ?? _hand(_itemRows())).itemAt(index);

  /// A read of the item of a table row, for a column's cell callbacks:
  /// `cellFormat: data.cell((e) => ...)`. Null for a row without an item.
  R? Function(int row) cell<R>(R? Function(T item) read) => (row) {
    final item = itemAt(row);
    return item == null ? null : read(item);
  };

  /// The key of the item the projection row at [index] shows; null for a
  /// group or load-more row.
  Object? rowKey(int index) => rowKeyAt(index);

  /// The key of the projection row at [index], or null for a group or
  /// load-more row.
  String? rowKeyAt(int index) =>
      _isItem(index) ? projection.slotIdAt(index) : null;

  /// The projection row that shows the item keyed [key], or null when no
  /// row shows it (filtered out, in a collapsed group, or gone).
  int? indexOfRowKey(Object key) {
    if (key is! String) return null;
    final index = projection.indexOfSlotId(key);
    return index < 0 ? null : index;
  }

  /// The nesting of the projection row at [index]: a group row's level,
  /// or a row's level under its groups.
  int depthAt(int index) => projection.depthAt(index);

  /// The projection row of the group row the row at [index] is in, or
  /// null outside any group.
  int? groupRowOf(int index) =>
      switch (projection.sectionHeaderIndexAt(index)) {
        < 0 => null,
        final row => row,
      };

  /// The group the projection group row at [index] shows; null for other
  /// rows.
  GroupInfo<T>? groupAt(int index) => projection.headerAt(index);

  /// The grouped column id of the group row at [index]; null for other
  /// rows.
  Object? groupColumnAt(int index) => switch (groupAt(index)?.option?.id) {
    final id? => _ids[id] ?? id,
    null => null,
  };

  /// The tree place of the projection row at [index] (depth, branch,
  /// expanded); null when the items are not a tree.
  TreeRowInfo? treeAt(int index) => projection.treeAt(index);

  // ------------------------------------------------------------- columns

  List<MzColumnNode> _columns = const [];
  Map<Object, MzColumn> _leaves = const {};

  /// The column id of each mz_collection option id (`'$columnId'`).
  Map<String, Object> _ids = const {};

  bool _disposed = false;

  void _notifyForColumns() {
    if (!hasListeners) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
  }

  /// The table's columns, in order, with their width spec, pin and group
  /// fold: `MzTable(columns: data.columns)`.
  List<MzColumnNode> get columns => _columns;
  set columns(List<MzColumnNode> value) {
    final had = _leaves.keys.toSet();
    _columns = List.unmodifiable(value);
    _leaves = {for (final column in mzLeaves(value)) column.id: column};
    _shownColumns = null;
    _plan = null;
    _ids = {
      for (final id in _leaves.keys) '$id': id,
      for (final id in _values.keys) '$id': id,
    };
    collection.batch(() {
      _applyAggregations();
      if (!setEquals(had, _leaves.keys.toSet())) {
        // The sort, groups and search read the columns there are.
        _sort.clear();
        _applySort();
        _applyGroups();
        if (_search.isNotEmpty) _applySearch();
      }
    });
    _notifyForColumns();
  }

  /// [column] with its cell reads made from per-item reads, which the
  /// data reads per item too ([withItemReads] over [itemAt]).
  MzColumn itemColumn(
    MzColumn column, {
    String Function(T item)? text,
    Object? Function(T item)? value,
    T Function(T item, Object? value)? write,
    Object? Function(T item, Object? value)? validate,
  }) => withItemReads<T>(
    itemAt,
    column,
    text: text,
    value: value,
    write: write,
    validate: validate,
  );

  /// Takes [fresh], the same columns with a new look (a theme or text
  /// direction switch), keeping what the user made of them
  /// ([restyleColumns]).
  void restyle(List<MzColumnNode> fresh) =>
      columns = restyleColumns(_columns, fresh);

  /// The leaf column [id], if any.
  MzColumn? column(Object id) => _leaves[id];

  /// The leaf columns, in order.
  Iterable<MzColumn> get leaves => _leaves.values;

  /// The item reads of column [id] ([column]), if any.
  ItemReads<T>? readsOf(Object id) => switch (_leaves[id]?.data) {
    final ItemReads<T> reads => reads,
    _ => null,
  };

  /// The ids of the hidden columns ([MzColumn.hidden]).
  Set<Object> get hiddenColumns => {
    for (final c in _leaves.values)
      if (c.hidden) c.id,
  };

  /// The ids of the minimized columns ([MzColumn.minimized]).
  Set<Object> get minimizedColumns => {
    for (final c in _leaves.values)
      if (c.minimized) c.id,
  };

  // Each column handler applies the table's report to [columns] through
  // the event's `applyTo`: the columns hold every column state.

  /// `MzColumnResizing.onResize`: the end of a resize sets the new widths
  /// and strips (the table previews the drag itself until then).
  void onColumnResize(MzColumnResizeEvent event) {
    if (event is! MzColumnResizeEnd || event.cancelled) return;
    columns = event.applyTo(_columns);
  }

  /// `MzColumnReordering.onReorder`: the end of a move sets the new order.
  void onColumnReorder(MzColumnReorderEvent event) {
    if (event is! MzColumnReorderEnd || event.cancelled) return;
    columns = event.applyTo(_columns);
  }

  /// `MzTablePinning.onPinChanged`.
  void onPinChanged(MzColumnPinChange change) =>
      columns = change.applyTo(_columns);

  /// `MzColumnHiding.onChanged`: hides, shows, minimizes or opens columns.
  void onColumnHiding(MzColumnHidingChange change) =>
      columns = change.applyTo(_columns);

  /// `MzTableHeader.onFoldChanged`: opens or closes a column group.
  void onFoldChanged(MzColumnFoldChange change) =>
      columns = change.applyTo(_columns);

  /// The page hiding or showing [ids] itself (a page's own control),
  /// through the same pure `applyTo` as the table's reports.
  void setColumnsVisible(Iterable<Object> ids, {required bool visible}) =>
      onColumnHiding(MzColumnVisibilityChange([...ids], visible: visible));

  /// The page pinning columns itself.
  void setColumnPins(Map<Object, MzColumnPin> pins) =>
      onPinChanged(MzColumnPinChange(pins));

  /// The page putting the leaf columns in [ids]'s order itself (the
  /// others after them, in their order).
  void setColumnOrder(List<Object> ids) {
    if (_leaves.isEmpty) return;
    final order = [
      ...ids,
      for (final id in _leaves.keys)
        if (!ids.contains(id)) id,
    ];
    columns = MzColumnReorderEnd(
      columnId: order.first,
      from: 0,
      to: 0,
      pin: _leaves[order.first]?.pin ?? MzColumnPin.none,
      order: order,
    ).applyTo(_columns);
  }

  /// Whether column [id] is hidden ([MzColumn.hidden]).
  bool isColumnHidden(Object id) => _leaves[id]?.hidden ?? false;

  // ---------------------------------------------------------------- sort

  List<MzSortKey> _sortKeys = const [];

  /// The sort, primary key first.
  List<MzSortKey> get sortKeys => _sortKeys;
  set sortKeys(List<MzSortKey> value) {
    _sortKeys = List.unmodifiable(value);
    collection.batch(() {
      _applySort();
      // Groups follow the order of their column when it is sorted.
      if (_groupBy.isNotEmpty) _applyGroups();
    });
  }

  /// Sorts by [columnId] alone, or adds it after the sorts there are with
  /// [add].
  void sortBy(Object columnId, {bool descending = false, bool add = false}) =>
      sortKeys = [
        if (add)
          for (final key in _sortKeys)
            if (key.columnId != columnId) key,
        MzSortKey(
          columnId,
          descending ? MzSortOrder.descending : MzSortOrder.ascending,
        ),
      ];

  /// Shows the items in their source order.
  void clearSort() => sortKeys = const [];

  /// `MzTableSorting.onSort`.
  void onSort(MzSortChange change) => sortKeys = change.keys;

  Map<Object, Comparator<T>> _compare;

  /// How the sort compares items by column id, in place of the columns'
  /// values (a folder-first order, a name order).
  Map<Object, Comparator<T>> get compare => _compare;
  set compare(Map<Object, Comparator<T>> value) {
    _compare = Map.unmodifiable(value);
    collection.batch(() {
      _sort.clear();
      _applySort();
    });
  }

  /// The header sort, reporting to [onSort].
  MzTableSorting get sorting =>
      MzTableSorting(sortKeys: _sortKeys, onSort: onSort);

  bool _knows(Object columnId) =>
      _leaves.containsKey(columnId) ||
      _values.containsKey(columnId) ||
      _compare.containsKey(columnId);

  void _applySort() {
    final chain = [
      for (final key in _sortKeys)
        if (_knows(key.columnId)) key,
    ];
    if (chain.isEmpty) return _sort.clearSorts();
    for (final (i, key) in chain.indexed) {
      _sort.add(
        _sortOption(key.columnId),
        reset: i == 0,
        order: key.order == MzSortOrder.descending
            ? SortOrder.descending
            : SortOrder.ascending,
      );
    }
  }

  SortOption<T, dynamic> _sortOption(Object columnId) {
    final id = '$columnId';
    if (_sort[id] case final option?) return option;
    if (_compare[columnId] case final compare?) {
      return ComparatorSortOption<T>(id: id, comparator: compare);
    }
    return ValueSortOption<T, Object?>(
      id: id,
      sortIdentifier: (item) => valueOf(columnId, item),
    );
  }

  // -------------------------------------------------------------- filter

  Map<Object, MzColumnFilterInput> _filters = const {};

  /// The column filters, by column id.
  Map<Object, MzColumnFilterInput> get filters => _filters;
  set filters(Map<Object, MzColumnFilterInput> value) {
    _filters = Map.unmodifiable(value);
    collection.batch(() {
      for (final filter in _filter.filters.toList()) {
        if (filter.id.startsWith(_columnFilter) &&
            !_filters.containsKey(_ids[filter.id.substring(1)])) {
          _filter.remove(filter.id);
        }
      }
      for (final input in _filters.values) {
        final spec = _valueFilter(input);
        final filter = _columnFilterOf(input.columnId);
        if (spec == null) {
          filter.clear();
        } else {
          filter.setAll([spec]);
        }
      }
    });
  }

  Filter<T, ValueFilter> _columnFilterOf(Object columnId) {
    final id = '$_columnFilter$columnId';
    var filter = _filter[id] as Filter<T, ValueFilter>?;
    if (filter == null) {
      filter = FieldFilter<T>(
        id: id,
        valueOf: (item) => valueOf(columnId, item),
      );
      _filter.add(filter);
    }
    return filter;
  }

  static const _columnFilter = '\u0000';
  static const _whereFilter = '\u0001where';

  /// `MzTableFiltering.onChanged`.
  void onFilterChanged(MzFilterChange change) =>
      filters = change.applyTo(_filters);

  Map<Object, Set<Object?>> _valueFilters = const {};

  /// The values each column filtered by [setValueFilter] keeps, by column
  /// id.
  Map<Object, Set<Object?>> get valueFilters => _valueFilters;

  /// Keeps the items whose [columnId] value is one of [values]; null or
  /// none drops the column's filter (a page's own checklist).
  void setValueFilter(Object columnId, Set<Object?>? values) {
    final keep = values != null && values.isNotEmpty;
    _valueFilters = Map.unmodifiable({
      for (final MapEntry(:key, :value) in _valueFilters.entries)
        if (key != columnId) key: value,
      if (keep) columnId: Set<Object?>.unmodifiable(values),
    });
    if (!keep && _filter['$_columnFilter$columnId'] == null) return;
    final filter = _columnFilterOf(columnId);
    if (keep) {
      filter.setAll([ValueFilter.values(values)]);
    } else {
      filter.clear();
    }
  }

  /// A filter of the page's own beside the column filters; null for none.
  bool Function(T item)? get where => _where;
  bool Function(T item)? _where;
  set where(bool Function(T item)? test) {
    _where = test;
    var filter = _filter[_whereFilter] as Filter<T, bool Function(T)>?;
    if (filter == null) {
      filter = Filter<T, bool Function(T)>(
        id: _whereFilter,
        test: (item, test) => test(item),
      );
      _filter.add(filter);
    }
    if (test == null) {
      filter.clear();
    } else {
      filter.setAll([test]);
    }
  }

  static const _searchFilter = '\u0002search';

  /// A quick filter: every word of it (case-insensitively) is in the text
  /// of some [searchColumns] column of each shown row; empty shows all.
  String get search => _search;
  String _search = '';
  set search(String value) {
    if (value == _search) return;
    _search = value;
    _applySearch();
  }

  /// The ids of the columns [search] looks in; null for every column.
  Set<Object>? get searchColumns => _searchColumns;
  Set<Object>? _searchColumns;
  set searchColumns(Set<Object>? value) {
    if (setEquals(value, _searchColumns)) return;
    _searchColumns = value == null ? null : Set.unmodifiable(value);
    if (_search.isNotEmpty) _applySearch();
  }

  void _applySearch() {
    var filter = _filter[_searchFilter] as Filter<T, List<String>>?;
    if (filter == null) {
      filter = Filter<T, List<String>>(
        id: _searchFilter,
        test: (item, words) {
          final only = _searchColumns ?? {..._leaves.keys, ..._texts.keys};
          final texts = [for (final id in only) textOf(id, item).toLowerCase()];
          return words.every((w) => texts.any((t) => t.contains(w)));
        },
      );
      _filter.add(filter);
    }
    final words = [
      for (final word in _search.toLowerCase().split(RegExp(r'\s+')))
        if (word.isNotEmpty) word,
    ];
    if (words.isEmpty) {
      filter.clear();
    } else {
      // A new list each time: the filter hears a new value.
      filter.setAll([words]);
    }
  }

  /// Whether [item] passes every filter ([filters], [where], [search]).
  bool matches(T item) => _filter.apply(item);

  /// The distinct values of [column] over every item, sorted (the column
  /// menu's checklist: a value a filter hides can be ticked again).
  List<Object?> valuesOf(MzColumn column) =>
      {for (final item in collection.sourceItems) valueOf(column.id, item)}
          .toList()
        ..sort(compareSortValues);

  /// How many items have each value of [column], over the items every
  /// other filter keeps (mz_collection's `FilterManager.countValues`).
  Map<Object?, int> countsOf(MzColumn column) => _filter.countValues(
    collection.sourceItems,
    (item) => valueOf(column.id, item),
    except: '$_columnFilter${column.id}',
  );

  /// The filter row and the column menu's filters, reporting to
  /// [onFilterChanged]; a checklist counts each value over the items the
  /// other filters keep. [inputFor] picks a column's box.
  MzTableFiltering filtering({
    bool filterRow = true,
    MzFilterInputKind Function(MzColumn column)? inputFor,
    MzColumnFilterFieldBuilder? inputBuilder,
  }) => MzTableFiltering(
    onChanged: onFilterChanged,
    filterRow: filterRow,
    inputs: _filters,
    inputFor: inputFor,
    valuesFor: valuesOf,
    countsFor: countsOf,
    inputBuilder: inputBuilder,
  );

  /// The mz_collection filter of a column's box: a typed number or date
  /// comparison or range, else the text the value contains; ticked values;
  /// a picked range. A column with no `filterKind` types its box by its
  /// values (numbers or dates).
  ValueFilter? _valueFilter(MzColumnFilterInput input) {
    final kind =
        _leaves[input.columnId]?.filterKind ??
        switch (collection.sourceItems
            .map((item) => valueOf(input.columnId, item))
            .firstWhere((value) => value != null, orElse: () => null)) {
          num() => MzFilterInputKind.number,
          DateTime() => MzFilterInputKind.date,
          _ => null,
        };
    ValueFilter? typed(String text) {
      try {
        return switch (kind) {
          MzFilterInputKind.number => ValueFilterParser.number(text),
          MzFilterInputKind.date => ValueFilterParser.date(text),
          _ => ValueFilterParser.text(text),
        };
      } on FormatException {
        return ValueFilterParser.text(text);
      }
    }

    final parts = [
      if (input.text case final text?) ?typed(text),
      if (input.values case final values?) ValueFilter.values(values),
      if (input.min != null || input.max != null)
        ValueFilter.range(min: input.min, max: input.max),
    ];
    return switch (parts) {
      [] => null,
      [final one] => one,
      _ => ValueFilter.all(parts),
    };
  }

  // --------------------------------------------------------------- group

  List<Object> _groupBy = const [];

  /// The grouped column ids, outermost first.
  List<Object> get groupBy => _groupBy;
  set groupBy(List<Object> value) {
    _groupBy = List.unmodifiable(value);
    _applyGroups();
  }

  /// `MzTableGrouping.onGroupingChanged`.
  void onGroupingChanged(MzGroupingChange change) => groupBy = change.columnIds;

  /// `onExpansionChanged` of `MzTableGrouping` and `MzTableTree`: opens or
  /// closes a group or a tree branch.
  void onExpansionChanged(MzExpansionChange change) =>
      collection.setExpanded('${change.key}', expanded: change.expanded);

  /// Opens or closes the group or tree branch keyed [key].
  void setExpanded(Object key, {required bool expanded}) =>
      collection.setExpanded('$key', expanded: expanded);

  /// Opens or closes the group or branch keyed [key], as a tap on its row
  /// does.
  void toggle(Object key) =>
      onExpansionChanged(MzExpansionChange(key, expanded: !isExpanded(key)));

  /// Whether the group or tree branch [key] is open.
  bool isExpanded(Object key) => collection.isExpanded('$key');

  /// Opens (or closes) every group and branch.
  ///
  /// With [depth], only the tree's branches: those with at most [depth]
  /// parents open (0 opens the top level's only) and every other one
  /// closes; the groups keep their state.
  void setAllExpanded({required bool expanded, int? depth}) {
    if (depth == null) {
      collection.setAllExpanded(expanded: expanded);
      return;
    }
    final children = _children ??= _indexChildren();
    final depths = <String, int>{};
    int depthOf(String key) {
      final known = depths[key];
      if (known != null) return known;
      // A parent cycle (a grouped tree allows one) counts from where it
      // closes.
      depths[key] = 0;
      final parent = switch (collection[key]) {
        final item? => collection.parentKeyOf(item),
        null => null,
      };
      final value = parent == null || !children.containsKey(parent)
          ? 0
          : depthOf(parent) + 1;
      return depths[key] = value;
    }

    collection.batch(() {
      for (final key in children.keys) {
        if (key == null) continue;
        collection.setExpanded(
          key,
          expanded: expanded && depthOf(key) <= depth,
        );
      }
    });
  }

  /// Closes (or opens) every group and branch.
  void collapseAll({bool collapsed = true}) =>
      setAllExpanded(expanded: !collapsed);

  /// The keys of the closed groups and branches (what a saved view keeps).
  Set<Object> get collapsed => {
    for (final node in collection.root.descendants())
      if (node.isCollapsed) node.id,
  };
  set collapsed(Set<Object> value) => collection.batch(() {
    for (final node in collection.root.descendants()) {
      final close = value.contains(node.id);
      if (node.isCollapsed != close) {
        collection.setExpanded(node.id, expanded: !close);
      }
    }
  });

  /// Whether every group ends with a footer row
  /// (`MzTableRowKind.groupFooter`, built by `MzTableGrouping.footerBuilder`).
  final bool groupFooters;

  /// Rows a group shows before a load-more row; null shows them all
  /// (client-side paging of each group, [loadMore] shows the next page).
  int? get groupPageSize => _groupPageSize;
  int? _groupPageSize;
  set groupPageSize(int? value) {
    if (value == _groupPageSize) return;
    _groupPageSize = value;
    _pages.clear();
    _pagedChanged();
  }

  /// The pages each group shows, by group key ([groupPageSize]).
  final Map<Object, int> _pages = {};

  /// Builds a section's load-more custom row when [groupPageSize] or
  /// `loadMoreRows` adds one.
  Widget Function(BuildContext context, Object sectionKey)? loadMoreBuilder;

  /// The row grouping, reporting to [onGroupingChanged] and
  /// [onExpansionChanged].
  MzTableGrouping grouping({
    bool pinned = true,
    MzTableGroupRowBuilder? groupRowBuilder,
    MzTableGroupFooterBuilder? footerBuilder,
    MzGroupDecorationBuilder? decoration,
    MzGroupSpacingBuilder? spacing,
  }) => MzTableGrouping(
    pinned: pinned,
    groupRowBuilder: groupRowBuilder,
    footerBuilder: footerBuilder,
    decoration: decoration,
    spacing: spacing,
    groupedColumns: _groupBy,
    onGroupingChanged: onGroupingChanged,
    onExpansionChanged: onExpansionChanged,
  );

  void _applyGroups() {
    final options = <GroupOption<T, dynamic>>[];
    for (final (level, columnId) in _groupBy.indexed) {
      if (!_knows(columnId)) continue;
      final sorted = _sortKeys.where((k) => k.columnId == columnId);
      final order = _groupOrders[columnId];
      options.add(
        GroupOption<T, Object?>(
          id: '$columnId',
          valueBuilder: (item) => valueOf(columnId, item),
          order: level,
          sortOption: order != null
              ? SortOption<Object?, Never>.withComparator(
                  id: '$columnId',
                  comparator: (a, b) {
                    int rank(Object? v) => switch (order.indexOf(v)) {
                      -1 => order.length,
                      final i => i,
                    };
                    final result = rank(a).compareTo(rank(b));
                    return result != 0 ? result : compareSortValues(a, b);
                  },
                )
              : ValueSortOption<Object?, Object?>(
                  id: '$columnId',
                  sortIdentifier: _identity,
                  sortOrder: sorted.firstOrNull?.order == MzSortOrder.descending
                      ? SortOrder.descending
                      : SortOrder.ascending,
                ),
        ),
      );
    }
    collection.batch(() {
      _group.setAll(options);
      // The outermost grouped column's ordered groups show while empty
      // (mz_collection's declared sections).
      final outer = _groupBy.firstOrNull;
      final keep = _keepEmptyGroup;
      final declared = [
        for (final value in _groupOrders[outer] ?? const <Object?>[])
          if (keep == null || keep(value)) [value],
      ];
      final now = collection.declaredSections;
      if (now.length != declared.length ||
          !now.indexed.every((e) => e.$2.single == declared[e.$1].single)) {
        collection.clearDeclaredSections();
        declared.forEach(collection.declareSection);
      }
    });
  }

  final Map<Object, List<Object?>> _groupOrders = {};

  /// The groups of column [columnId] in the user's order (null: by value,
  /// as the sort says). The groups of the outermost grouped column in it
  /// show while empty (mz_collection's declared sections); groups not in
  /// it follow, by value.
  List<Object?>? groupOrderOf(Object columnId) => _groupOrders[columnId];

  /// Which groups of the outermost column's [groupOrderOf] show while
  /// empty (a search that hides a group no item of it matches); null for
  /// all of them.
  bool Function(Object? value)? get keepEmptyGroup => _keepEmptyGroup;
  bool Function(Object? value)? _keepEmptyGroup;
  set keepEmptyGroup(bool Function(Object? value)? value) {
    _keepEmptyGroup = value;
    _applyGroups();
  }

  /// Sets [groupOrderOf] column [columnId] (null for the order by value).
  void setGroupOrder(Object columnId, List<Object?>? values) {
    if (values == null) {
      if (_groupOrders.remove(columnId) == null) return;
    } else {
      _groupOrders[columnId] = List.unmodifiable(values);
    }
    _applyGroups();
  }

  static Object? _identity(Object? value) => value;

  // ----------------------------------------------------------- selection

  MzSelectedRows _selected = MzSelectedRows.none;
  int _selectionSeen = 0;

  /// The selected rows, as the table shows them: mz_collection's selection
  /// ([CollectionController.selection]), followed change by change
  /// (`SelectionManager.lastChange`, O(changed)).
  MzSelectedRows get selected {
    final selection = collection.selection;
    final version = selection.version;
    if (version == _selectionSeen) return _selected;
    final change = selection.lastChange;
    _selected =
        version == _selectionSeen + 1 && change != null && change.scope == null
        ? MzRowSelectionChange(
            selected: change.selected,
            deselected: change.deselected,
          ).applyTo(_selected)
        : selection.isInverted()
        ? MzSelectedRows.allExcept(Set.of(selection.excludedKeys()))
        : MzSelectedRows(Set.of(selection.allSelectedIn()));
    _selectionSeen = version;
    return _selected;
  }

  /// Sets the selection to [rows] (the page's own change, never reported
  /// back by the table).
  set selected(MzSelectedRows rows) {
    final selection = collection.selection;
    if (rows.all) {
      selection.selectAllExcept(except: rows.keys.map((k) => '$k'));
    } else {
      selection
        ..clear()
        ..selectAll(rows.keys.map((k) => '$k'));
    }
  }

  /// Selects or deselects the item keyed [key] (toggles it by default).
  void select(Object key, {Tristate state = Tristate.toggle}) =>
      collection.selection.select('$key', state: state);

  /// Whether the item keyed [key] is selected.
  bool isSelected(Object key) => collection.selection.isSelected('$key');

  /// The item keys of the group (mz_collection's section) keyed [group]:
  /// read by the app, never by the table.
  Iterable<String> _sectionKeys(Object group) =>
      collection.root.findNode('$group')?.flattenedItems.map(_keyOf) ??
      const [];

  /// Each shown group's selection, for one selection version.
  final Map<Object, bool?> _groupStates = {};
  int _groupStatesAt = -1;

  /// Whether all, none or some of the group's rows are selected, as
  /// mz_collection counts its section (once per group per selection
  /// change): the group row's `MzTableGroup.selected`.
  bool? groupSelected(Object group) {
    final version = collection.selection.version;
    if (version != _groupStatesAt) {
      _groupStates.clear();
      _groupStatesAt = version;
    }
    return _groupStates.putIfAbsent(
      group,
      () => switch (collection.selection.stateOf(_sectionKeys(group))) {
        SelectionState.all => true,
        SelectionState.none => false,
        SelectionState.partial => null,
      },
    );
  }

  /// `MzTableSelection.rows(onChanged:)`. A group row's checkbox names its
  /// group ([MzRowSelectionChange.group]): its section's keys are
  /// mz_collection's, so the table never lists the group's rows.
  void onRowSelection(MzRowSelectionChange change) {
    final selection = collection.selection;
    if (change.allExcept case final except?) {
      return selection.selectAllExcept(except: except.map((k) => '$k'));
    }
    if (change.group case final group?) {
      final select = groupSelected(group) != true;
      selection.selectAll(
        _sectionKeys(group),
        state: select ? Tristate.yes : Tristate.no,
      );
      return;
    }
    if (change.only) {
      selection
        ..clear()
        ..selectAll(change.selected.map((k) => '$k'));
      return;
    }
    selection
      ..selectAll(change.selected.map((k) => '$k'))
      ..selectAll(change.deselected.map((k) => '$k'), state: Tristate.no);
  }

  /// The row selection, showing [selected] and reporting to
  /// [onRowSelection]; [log] hears each change too. [cells] selects cells
  /// beside the rows (`MzTableSelection.cells`).
  MzTableSelection rowSelection({
    MzCheckboxColumn? checkboxColumn,
    MzSelectAllScope selectAll = MzSelectAllScope.loaded,
    int? selectableRowCount,
    MzSelectionMode mode = MzSelectionMode.multi,
    MzRowClickSelect? selectOnTap = MzRowClickSelect.desktop,
    bool checkboxShiftRange = false,
    MzTableSelection? cells,
    ValueChanged<MzRowSelectionChange>? log,
  }) {
    _selectsGroups = checkboxColumn != null;
    return MzTableSelection.rows(
      selected: selected,
      onChanged: log == null
          ? onRowSelection
          : (change) {
              onRowSelection(change);
              log(change);
            },
      checkboxColumn: checkboxColumn,
      selectAll: selectAll,
      selectableRowCount: selectableRowCount,
      mode: mode,
      selectOnTap: selectOnTap,
      checkboxShiftRange: checkboxShiftRange,
      cells: cells,
    );
  }

  /// Whether group rows show their selection ([rowSelection] with a
  /// checkbox column): only then does a group row read it.
  bool _selectsGroups = false;

  // ------------------------------------------------------------- details

  Set<Object> _details = const {};

  /// The keys of the rows whose details show (`MzRowDetails`).
  Set<Object> get openDetails => _details;
  set openDetails(Set<Object> keys) {
    _details = Set.unmodifiable(keys);
    notifyListeners();
  }

  /// `MzRowDetails.onExpansionChanged`.
  void onDetailsChanged(MzExpansionChange change) {
    _details = change.applyTo(_details);
    notifyListeners();
  }

  // ---------------------------------------------------------- row moves

  /// `MzRowReordering.onReorder`: the end of a drop moves the rows in the
  /// source order (the order an unsorted list, or an unsorted group,
  /// shows): after the row before the drop, else first in the group they
  /// land in (last when dropped onto its group row). Rows that land in
  /// another group take its value through the grouped column's write
  /// ([ItemReads.write]). A dragged group row moves its group in
  /// [groupOrderOf] its column.
  void onRowReorder(MzRowReorderEvent event) {
    if (event is! MzRowReorderEnd || event.cancelled) return;
    final move = event.move;
    if (move == null) return;
    if (move.group case final group?) return _moveGroup(group, move.after);
    final keys = [for (final key in move.keys) '$key'];
    final moving = keys.toSet();
    final target = move.toGroup;
    final section = target == null
        ? const <String>[]
        : [
            for (final item
                in collection.root.findNode('${target.key}')?.flattenedItems ??
                    const <Never>[])
              if (!moving.contains(_keyOf(item))) _keyOf(item),
          ];
    String? itemKey(MzRowNeighbour? row) =>
        row == null || !row.kind.isRow || row.key == null ? null : '${row.key}';
    // The anchor: after it (true) or before it (false); none: the end.
    final before = itemKey(move.before);
    final after = itemKey(move.after);
    final anchor = switch (before) {
      final key? when !moving.contains(key) => (key, true),
      _ when move.into && section.isNotEmpty => (section.last, true),
      _ when section.isNotEmpty => (section.first, false),
      _ when target == null && after != null => (after, false),
      _ when move.before == null && move.after == null => (
        _keyAtOrAfter(move.insertIndex, moving),
        false,
      ),
      _ => (null, false),
    };
    collection.batch(() {
      for (final group in move.toGroupPath) {
        final columnId = group.columnId;
        if (readsOf(columnId)?.write == null) continue;
        for (final key in keys) {
          final item = collection[key];
          if (item != null && valueOf(columnId, item) != group.value) {
            setValue(key, columnId, group.value);
          }
        }
      }
      var (at, after) = anchor;
      for (final key in keys) {
        final from = collection.sourceIndexOf(key);
        if (from < 0) continue;
        var to = at == null
            ? collection.length - 1
            : collection.sourceIndexOf(at) + (after ? 1 : 0);
        if (from < to && at != null) to--;
        collection.move(from, to);
        // The next rows go after this one.
        if (after) at = key;
      }
    });
  }

  /// The first item key from projection row [index] on that does not
  /// move (a move made without its neighbours).
  String? _keyAtOrAfter(int index, Set<String> moving) {
    for (var i = index; i < projection.totalSlots; i++) {
      final key = rowKeyAt(i);
      if (key != null && !moving.contains(key)) return key;
    }
    return null;
  }

  /// Moves [group] before the group row [after] (of its level), or last.
  void _moveGroup(MzTableGroup group, MzRowNeighbour? after) {
    final columnId = group.columnId;
    final order = [..._groupOrders[columnId] ?? _shownGroupValues(group.depth)]
      ..remove(group.value);
    final next = after?.group;
    final at = next != null && next.depth == group.depth
        ? order.indexOf(next.value)
        : -1;
    order.insert(at < 0 ? order.length : at, group.value);
    setGroupOrder(columnId, order);
  }

  /// The values of the shown groups of nesting [depth], in order.
  List<Object?> _shownGroupValues(int depth) {
    final values = <Object?>[];
    projection.forEachRun((start, count, {required header, required section}) {
      if (!header) return;
      if (projection.headerAt(start) case final info?
          when info.depth == depth) {
        values.add(info.value);
      }
    });
    return values;
  }

  // --------------------------------------------------------------- edits

  /// The value column [columnId] has for [item]: the data's `values`
  /// read, else the column's [ItemReads.value], else its text.
  Object? valueOf(Object columnId, T item) {
    if (_values[columnId] case final value?) return value(item);
    final reads = readsOf(columnId);
    if (reads == null) return _texts[columnId]?.call(item);
    if (reads.value case final value?) return value(item);
    return reads.text?.call(item);
  }

  /// The text column [columnId] shows for [item]: its text read, else its
  /// formatted value.
  String textOf(Object columnId, T item) {
    if (_texts[columnId] case final text?) return text(item);
    if (readsOf(columnId)?.text case final text?) return text(item);
    final value = valueOf(columnId, item);
    return _leaves[columnId]?.format?.call(value) ?? '${value ?? ''}';
  }

  /// Writes [value] into [column] of [item] with the column's
  /// [ItemReads.write] (into a copy of the item when the data was given
  /// `copy`), one undo step or part of a [batch]; the cell is dirty until
  /// [save].
  void write(T item, Object columnId, Object? value) =>
      _write(_keyOf(item), columnId, value);

  void _write(String key, Object columnId, Object? value) {
    final write = readsOf(columnId)?.write;
    if (write == null) return;
    _refused.remove((key, columnId));
    final copy = _copy;
    edits.setField(
      key,
      columnId,
      value,
      read: (item) => valueOf(columnId, item),
      write: (item, value) => write(copy == null ? item : copy(item), value),
    );
  }

  /// Writes [value] into [columnId] of the item keyed [key] (into a copy
  /// when the data was given `copy`), not as an edit: a move.
  void setValue(Object key, Object columnId, Object? value) {
    final item = collection['$key'];
    final write = readsOf(columnId)?.write;
    if (item == null || write == null) return;
    final copy = _copy;
    final next = write(copy == null ? item : copy(item), value);
    if (identical(next, item)) {
      changed(item);
    } else {
      collection.update('$key', (_) => next);
    }
  }

  /// Runs [run] (a raise of many values, a paste, a row's values) as one
  /// undo step.
  void batch(VoidCallback run) => edits.transaction(run);

  /// `MzTableEditing.onEdit`: a value the user commits is written (cell
  /// mode) or staged (row and batch modes), its result kept in [errors]
  /// until the cell is fixed; a row's end writes the row's values as one
  /// undo step, keeps them staged with the error that refused them
  /// ([rowErrorOf]), or drops them (Escape).
  void onEdit(MzCellEditEvent event) {
    _log?.call(event);
    switch (event) {
      case MzCellEditEnd(cancelled: false):
        final key = '${event.rowKey}';
        final column = _leaves[event.columnId];
        final staged = _pending[key]?.containsKey(event.columnId) ?? false;
        if (column == null || (event.value == event.oldValue && !staged)) {
          return;
        }
        _setResult(key, column.id, event.validation);
        _checked[(key, column.id)] = event.value;
        if (_mode == MzEditMode.cell) {
          _write(key, column.id, event.value);
          _resultsChanged();
        } else {
          stageKey(key, column.id, event.value);
        }
      case MzRowEditEnd(:final rowKey, :final values):
        final key = '$rowKey';
        if (event.cancelled) {
          discardRow(key);
        } else if (event.validation case final error? when error.isError) {
          _refuse(key, error);
        } else {
          _writeRow(key, values);
        }
      default:
    }
  }

  /// Stages [value] for [columnId] of [item], as an edit in row or batch
  /// mode does: it shows as pending until [commitRow] or [discardRow].
  void stage(T item, Object columnId, Object? value) =>
      stageKey(_keyOf(item), columnId, value);

  /// [stage] by the item's key.
  void stageKey(Object key, Object columnId, Object? value) {
    _pending = {
      ..._pending,
      '$key': {...?_pending['$key'], columnId: value},
    };
    _resultsChanged();
  }

  /// The values staged in row and batch modes, by row key, then column
  /// id (`MzTableEditing.pending`): a new map after each change.
  Map<Object, Map<Object, Object?>> get pending => _pending;

  /// The keys of the rows with staged values.
  List<Object> get pendingRows => [..._pending.keys];

  /// The staged value of a cell, or null.
  Object? stagedValueOf(Object key, Object columnId) =>
      _pending['$key']?[columnId];

  /// The staged values of the row keyed [key] (empty for none).
  Map<Object, Object?> stagedOf(Object key) => _pending['$key'] ?? const {};

  /// The error that refused the staged row keyed [key], or null.
  MzValidation? rowErrorOf(Object key) => _rowErrors['$key'];

  /// The result kept for a cell, or null.
  MzValidation? validationOf(Object key, Object columnId) =>
      _errors['$key']?[columnId];

  /// Keeps [result] for a cell (null clears it), as the app's own checks
  /// do.
  void setValidation(Object key, Object columnId, MzValidation? result) {
    _setResult('$key', columnId, result);
    _resultsChanged();
  }

  /// Drops every result kept.
  void clearErrors() {
    _errors = const {};
    _rowErrors = const {};
    _refused.clear();
    _checked.clear();
    _resultsChanged();
  }

  /// Writes the staged row keyed [key] as one undo step, unless
  /// [validateRow] refuses it (it stays staged with the error); returns
  /// whether it was written.
  bool commitRow(
    Object key, {
    Object? Function(T item, Map<Object, Object?> values)? validateRow,
  }) {
    final id = '$key';
    final values = _pending[id];
    final item = collection[id];
    if (item == null) {
      if (_pending.containsKey(id) ||
          _errors.containsKey(id) ||
          _rowErrors.containsKey(id)) {
        discardRow(id);
      }
      return true;
    }
    if (values == null) return true;
    final result = MzValidation.of(validateRow?.call(item, values));
    if (result != null && result.isError) {
      _refuse(id, result);
      return false;
    }
    _writeRow(id, values);
    return true;
  }

  /// Writes every staged row (a batch's save), each as [commitRow] does;
  /// false when a row was refused.
  bool commitAll({
    Object? Function(T item, Map<Object, Object?> values)? validateRow,
  }) {
    var all = true;
    batch(() {
      for (final key in pendingRows) {
        if (!commitRow(key, validateRow: validateRow)) all = false;
      }
    });
    return all;
  }

  /// Drops the staged values of the row keyed [key] and its results.
  void discardRow(Object key) {
    final id = '$key';
    _pending = {..._pending}..remove(id);
    _errors = {..._errors}..remove(id);
    _rowErrors = {..._rowErrors}..remove(id);
    _refused.removeWhere((cell) => cell.$1 == id);
    _checked.removeWhere((cell, _) => cell.$1 == id);
    _resultsChanged();
  }

  /// Drops every staged value and the results.
  void discardAll() {
    _pending = const {};
    clearErrors();
  }

  void _writeRow(String key, Map<Object, Object?> values) {
    batch(() {
      for (final MapEntry(key: id, :value) in values.entries) {
        if (_leaves.containsKey(id)) _write(key, id, value);
      }
    });
    _pending = {..._pending}..remove(key);
    _rowErrors = {..._rowErrors}..remove(key);
    _resultsChanged();
  }

  void _refuse(String key, MzValidation error) {
    _rowErrors = {..._rowErrors, key: error};
    _resultsChanged();
  }

  /// The leaf columns as the table shows them, without a width: hidden
  /// ones and those a closed group hides left out, the leading pins first
  /// and the trailing pins last, each side's scroll area next to the body
  /// (what a paste or a cell index walks).
  List<MzColumn> get shownColumns => _shownColumns ??= _orderShown();
  List<MzColumn>? _shownColumns;

  /// The plan of [columns] (mz_table's pure column solver, without the
  /// table's screen state): the shown leaves, the open groups, the
  /// minimized columns; `plan.solve(width)` gives the widths and regions
  /// at a width.
  MzColumnPlan get plan => _plan ??= MzColumnPlan(_columns);
  MzColumnPlan? _plan;

  List<MzColumn> _orderShown() {
    final leaves = plan.leaves;
    // A side's plain pins at the edge, its scroll area next to the body.
    int side(MzColumn c) => switch (c.pin) {
      MzColumnPin.leading => 0,
      MzColumnPin.leadingScrollArea => 1,
      MzColumnPin.trailingScrollArea => 3,
      MzColumnPin.trailing => 4,
      _ => 2,
    };
    return List.unmodifiable([
      for (final at in [0, 1, 2, 3, 4])
        for (final c in leaves)
          if (side(c) == at) c,
    ]);
  }

  /// `MzTableClipboard.onPaste`: each pasted line goes to the next row the
  /// table shows from the pasted one, each text to the next column in
  /// [shownColumns] (or [columns]), parsed (`MzColumn.parse`) and checked
  /// (`MzColumn.validate`); the values taken are written as one undo step
  /// (staged in row and batch modes), a refused one keeps the cell's value
  /// and its error ([errors]). A screen reader hears what was refused
  /// (`MzTableLocalizations.pasteRejected`), told in [context].
  ValueChanged<MzCellPaste> paste(
    BuildContext context, {
    List<MzColumn>? columns,
  }) => (event) {
    final leaves = columns ?? shownColumns;
    final shown = _handed ?? _hand(_itemRows());
    final first = leaves.indexWhere((c) => c.id == event.column);
    var at = shown.indexOfRowKey('${event.rowKey}') ?? -1;
    if (first < 0 || at < 0) return;
    // The rows as they show before the paste: a write under a sort moves
    // its row.
    final keys = <String>[];
    if (event.targetRows case final rows?) {
      for (final r in rows) {
        if (r >= 0 && r < shown.rowCount && shown.rowKindAt(r).isRow) {
          keys.add('${shown.rowKey(r)}');
        }
      }
    } else {
      for (; at < shown.rowCount && keys.length < event.values.length; at++) {
        if (shown.rowKindAt(at).isRow) keys.add('${shown.rowKey(at)}');
      }
    }
    final refused = <String>[];
    batch(() {
      for (final (k, key) in keys.indexed) {
        final line = event.values[k];
        final item = collection[key];
        if (item == null) continue;
        for (final (j, text) in line.indexed) {
          if (first + j >= leaves.length) break;
          final column = leaves[first + j];
          final reads = readsOf(column.id);
          if (column.editor == null || reads?.write == null) continue;
          Object? value = text;
          MzValidation? error;
          // A column takes its own values as copied; its parse reads other
          // text.
          final source = event.sourceAt?.call(k, j);
          if (source != null && source.columnId == column.id) {
            value = source.value;
          } else if (column.parse case final parse?) {
            try {
              value = parse(text);
            } on FormatException catch (e) {
              error = MzValidation.error(e.message);
            }
          }
          error ??= switch (MzValidation.of(
            reads?.validate?.call(item, value),
          )) {
            final result? when result.isError => result,
            _ => null,
          };
          _setResult(key, column.id, error);
          if (error != null) {
            refused.add(error.message);
            _refused.add((key, column.id));
          } else if (_mode == MzEditMode.cell) {
            _write(key, column.id, value);
          } else {
            stageKey(key, column.id, value);
          }
        }
      }
    });
    _resultsChanged();
    if (refused.isEmpty ||
        !SemanticsBinding.instance.semanticsEnabled ||
        !context.mounted) {
      return;
    }
    SemanticsService.sendAnnouncement(
      View.of(context),
      refused.length == 1 && event.values.length == 1
          ? refused.single
          : MzTableLocalizations.of(context).pasteRejected(refused.length),
      Directionality.of(context),
    );
  };

  /// Whether there is an edit step to [undo] / [redo].
  bool get canUndo => edits.canUndo;
  bool get canRedo => edits.canRedo;

  /// Undoes the last edit step (`MzTableEditing.onUndo`).
  void undo() => edits.undo();

  /// Redoes the last undone step (`MzTableEditing.onRedo`).
  void redo() => edits.redo();

  /// Editing in [mode] that writes through [onEdit], with the staged
  /// values and the [errors] handed back, and undo and redo; [log] hears
  /// each phase of an edit too.
  MzTableEditing editing({
    MzEditMode mode = MzEditMode.cell,
    MzRowEditors rowEditors = MzRowEditors.active,
    MzEditTrigger trigger = MzEditTrigger.focusedTap,
    bool selectAllOnEdit = false,
    bool tabToEditable = false,
    MzEnterMove enterMove = MzEnterMove.stay,
    Map<Object, Set<Object>> saving = const {},
    MzCellSavingStyle? savingStyle,
    MzCellSavingPainter? savingPainter,
    Object? Function(T item, Map<Object, Object?> values)? validateRow,
    ValueChanged<MzCellFill>? onFill,
    ValueChanged<MzCellEditEvent>? log,
  }) {
    _mode = mode;
    _log = log;
    return MzTableEditing(
      mode: mode,
      rowEditors: mode == MzEditMode.row ? rowEditors : MzRowEditors.active,
      trigger: trigger,
      selectAllOnEdit: selectAllOnEdit,
      tabToEditable: tabToEditable,
      enterMove: enterMove,
      saving: saving,
      savingStyle: savingStyle,
      savingPainter: savingPainter,
      validateRow: validateRow == null
          ? null
          : (row, values) => switch (itemAt(row)) {
              final item? => validateRow(item, values),
              null => null,
            },
      onEdit: onEdit,
      pending: _pending,
      errors: _shownErrors,
      onFill: onFill,
      onUndo: (_) => undo(),
      onRedo: (_) => redo(),
    );
  }

  MzEditMode _mode = MzEditMode.cell;
  ValueChanged<MzCellEditEvent>? _log;
  Map<Object, Map<Object, Object?>> _pending = const {};
  Map<Object, MzValidation> _rowErrors = const {};

  /// The cells whose pasted value was refused (never written): their
  /// error stays though the cell is not dirty.
  final _refused = <(String, Object)>{};

  /// The value each edit's result checked: the result stays while the
  /// cell holds it (written, or put back by a later edit), and goes when
  /// an undo gives the cell another value.
  final _checked = <(String, Object), Object?>{};
  Map<Object, Map<Object, MzValidation>> _errors = const {};
  Map<Object, Map<Object, MzValidation>> _shownErrors = const {};

  /// The validation results of the edited cells (each column's
  /// `MzColumn.validate`), by row key, then column id
  /// (`MzTableEditing.errors`, which frames the cells), a refused row's
  /// error on each of its staged cells: a batch is saved only when none is
  /// an error.
  Map<Object, Map<Object, MzValidation>> get errors => _shownErrors;

  /// How many cells [errors] refuses.
  int get refusedCount => [
    for (final row in _shownErrors.values)
      for (final result in row.values)
        if (result.isError) result,
  ].length;

  void _setResult(String key, Object columnId, MzValidation? result) {
    final row = {...?_errors[key]};
    if (result == null) {
      row.remove(columnId);
    } else {
      row[columnId] = result;
    }
    _errors = {..._errors, key: row}..removeWhere((_, r) => r.isEmpty);
  }

  /// Hands back new maps (a row's error shows on each of its staged
  /// cells) and notifies.
  void _resultsChanged() {
    _shownErrors = _rowErrors.isEmpty
        ? _errors
        : {
            ..._errors,
            for (final MapEntry(:key, value: error) in _rowErrors.entries)
              key: {
                ...?_errors[key],
                for (final column in stagedOf(key).keys) column: error,
              },
          };
    _marks.notify();
    notifyListeners();
  }

  /// Checks every edited cell; true when none is refused.
  bool validate() {
    final errors = <Object, Map<Object, MzValidation>>{};
    for (final key in edits.dirtyKeys) {
      final item = collection[key];
      if (item == null) continue;
      for (final id in _leaves.keys) {
        if (!edits.isDirtyAt(key, id)) continue;
        final result = MzValidation.of(
          readsOf(id)?.validate?.call(item, valueOf(id, item)),
        );
        if (result != null) (errors[key] ??= {})[id] = result;
      }
    }
    _errors = errors;
    _resultsChanged();
    return refusedCount == 0;
  }

  /// Saves the batch: when every edited cell passes, makes the values the
  /// accepted ones (no cell is dirty) and returns true.
  bool save() {
    if (!validate()) return false;
    edits.accept();
    return true;
  }

  /// How many cells hold a written value not yet accepted.
  int get dirtyCount => [
    for (final key in edits.dirtyKeys)
      for (final id in _leaves.keys)
        if (edits.isDirtyAt(key, id)) id,
  ].length;

  /// Makes the written values the accepted ones without a check (no cell
  /// is dirty).
  void accept() => edits.accept();

  /// Gives every edited cell back its accepted value and drops the staged
  /// ones.
  Future<void> discard() async {
    await edits.revert();
    _errors = const {};
    _rowErrors = const {};
    _pending = const {};
    _refused.clear();
    _checked.clear();
    _resultsChanged();
  }

  void _editsChanged() {
    // A cell back at its accepted value by an undo drops its result; a
    // refused paste's error, a staged cell's and one for the value the
    // cell holds stay.
    if (_errors.isNotEmpty) {
      final kept = <Object, Map<Object, MzValidation>>{};
      for (final MapEntry(:key, value: row) in _errors.entries) {
        for (final MapEntry(key: id, :value) in row.entries) {
          final cell = ('$key', id);
          if (edits.isDirtyAt('$key', id) ||
              _refused.contains(cell) ||
              (_pending[key]?.containsKey(id) ?? false) ||
              (_checked.containsKey(cell) &&
                  _checked[cell] == _currentValue(cell))) {
            (kept[key] ??= {})[id] = value;
          }
        }
      }
      _errors = kept;
    }
    _checked.removeWhere(
      (cell, _) => !(_errors[cell.$1]?.containsKey(cell.$2) ?? false),
    );
    _resultsChanged();
  }

  Object? _currentValue((String, Object) cell) => switch (collection[cell.$1]) {
    final item? => valueOf(cell.$2, item),
    null => null,
  };

  /// The dirty marks of the edited cells and the look of refused ones
  /// ([invalidStyle]), for `MzTable.cellMarks`.
  MzCellMarks get marks => _marks;
  late final _marks = _DataMarks<T>(this);

  /// The look of a cell whose edit [validate] refused.
  MzCellStyle? invalidStyle;

  // ------------------------------------------------------------- paging

  /// Loads the next page of the collection's loader.
  Future<void> loadNextPage() => collection.load();

  /// Loads the first page again, in place of every item.
  Future<void> reload() => collection.refresh();

  /// Whether the loader is fetching the next page.
  bool get isLoading =>
      collection.pagination.isLoading(PaginationEdge.trailing.id);

  /// Whether the loader has more pages after the loaded ones.
  bool get hasMore =>
      !collection.pagination.isExhausted(PaginationEdge.trailing.id);

  /// Loads the next page of the section (a group or a branch) [key]: what a
  /// custom load-more row asks; with a [groupPageSize], shows the group's
  /// next page.
  Future<void> loadMore(Object key) async {
    if (_groupPageSize != null) {
      _pages[key] = (_pages[key] ?? 1) + 1;
      return _pagedChanged();
    }
    await collection.loadChildren('$key');
  }

  // --------------------------------------------------------------- rows

  _DataRows<T>? _rows;
  _PagedRows<T>? _paged;
  int _pagedVersion = 0;

  /// The delegate the data last handed the table ([rows] or [rowsWith]):
  /// what [itemAt] reads.
  ItemRows<T>? _handed;

  void _pagedChanged() {
    _pagedVersion++;
    notifyListeners();
  }

  _DataRows<T> _rowsAt(Object version) {
    final rows = _rows;
    if (rows != null && rows.madeAt == version) return rows;
    return _rows = _DataRows<T>(this, version);
  }

  /// The rows for `MzTable(delegate:)`: a new delegate when the rows
  /// changed (its `dataVersion` is the projection's version), the same one
  /// otherwise. Grouped with [groupFooters] or a [groupPageSize], the
  /// projection's rows with each group's footer and page.
  MzTableDelegate get rows => _hand(_itemRows());

  ItemRows<T> _itemRows() {
    final rows = _rowsAt(dataVersion);
    if (!projection.isGrouped || (!groupFooters && _groupPageSize == null)) {
      return rows;
    }
    final paged = _paged;
    if (paged != null &&
        identical(paged._inner, rows) &&
        paged._pagedVersion == _pagedVersion) {
      return paged;
    }
    return _paged = _PagedRows<T>(rows, _pagedVersion);
  }

  ItemRows<T> _hand(ItemRows<T> rows) => _handed = rows;

  _ExtraRowsDelegate<T>? _extraRows;

  /// [rows] with rows of the page's own among them ([ExtraRows]: a banner,
  /// a row under each group row, a drop zone in an empty group, a pager
  /// row, an item shown as a notice or a placeholder) and cut to its
  /// [ExtraRows.window]: presentation only, the data's rows stay as they
  /// are. Laid out once per change of [rows] or of [ExtraRows.version].
  MzTableDelegate rowsWith(ExtraRows<T> extras) {
    final inner = _itemRows();
    final cached = _extraRows;
    if (cached != null &&
        identical(cached.inner, inner) &&
        cached.stamp == extras._stamp) {
      return _hand(cached..extras = extras);
    }
    return _hand(_extraRows = _ExtraRowsDelegate<T>(inner, extras));
  }

  /// The items the filters keep, in sort order.
  int get shownCount => collection.length;

  /// Each column's `MzColumn.aggregate` over the items the filters keep,
  /// kept as items change (`CollectionProjection.totalAggregates`):
  /// `MzTableFooter.totals(totals: data.totals)`. Over no items a sum is
  /// blank (null), as an average, a min and a max are.
  Map<Object, Object?> get totals => {
    ..._byColumn(projection.totalAggregates),
    if (shownCount == 0)
      for (final column in _leaves.values)
        if (column.aggregate?.kind == MzAggregateKind.sum) column.id: null,
  };

  Map<Object, Object?> _byColumn(AggregateResult? result) => {
    for (final MapEntry(:key, :value) in result?.entries ?? const [])
      ?_ids[key]: value,
  };

  /// The columns' aggregates, as configured state: the change of columns
  /// tells the listeners once.
  void _applyAggregations() => _aggregations.configure(
    remove: [for (final a in _aggregations.aggregations) a.id],
    add: [
      for (final column in _leaves.values)
        if (column.aggregate case final aggregate?)
          _aggregation(column.id, aggregate),
    ],
  );

  Aggregation<T, dynamic> _aggregation(Object columnId, MzAggregate aggregate) {
    final id = '$columnId';
    num? number(T item) => switch (valueOf(columnId, item)) {
      final num n => n,
      _ => null,
    };
    return switch (aggregate.kind) {
      MzAggregateKind.sum => Aggregation.sum<T>(id: id, valueGetter: number),
      MzAggregateKind.avg => Aggregation.average<T>(
        id: id,
        valueGetter: number,
      ),
      MzAggregateKind.min => Aggregation.min<T, num>(
        id: id,
        valueGetter: number,
      ),
      MzAggregateKind.max => Aggregation.max<T, num>(
        id: id,
        valueGetter: number,
      ),
      MzAggregateKind.count => Aggregation.count<T>(id: id),
    };
  }

  @override
  void dispose() {
    _disposed = true;
    projection.removeChangeListener(notifyListeners);
    collection.selection.removeChangeListener(notifyListeners);
    collection.removeChangeListener(_collectionChanged);
    _marks.dispose();
    edits.dispose();
    projection.dispose();
    collection.dispose();
    _sort.dispose();
    _filter.dispose();
    _group.close();
    _aggregations.dispose();
    super.dispose();
  }
}

/// The reads of a column per item, which an [IndexTableData] makes its
/// cell reads from and reads itself ([IndexTableData.itemColumn]): kept in the
/// column's `MzColumn.data`.
@immutable
final class ItemReads<T> {
  /// Reads of a column per item.
  const ItemReads({this.text, this.value, this.write, this.validate});

  /// The text the cell shows (and a search looks in).
  final String Function(T item)? text;

  /// The value a sort, a filter, a grouping or a total reads.
  final Object? Function(T item)? value;

  /// Writes an edit's value into the item, returning it (or its copy).
  final T Function(T item, Object? value)? write;

  /// Checks a value for the item (an edit, a paste, a batch's save).
  final Object? Function(T item, Object? value)? validate;
}

/// [column] with cell reads made from per-item reads, the item of a row
/// found by [itemAt] (`IndexTableData.itemAt`): [text] and [value] become
/// `MzColumn.text` and `MzColumn.value`, [validate] `MzColumn.validate`;
/// all of them, with [write] (an edit's value written into the item), go
/// into the column's `MzColumn.data` as [ItemReads], which an
/// [IndexTableData] reads per item (sort, filter, group, search, totals,
/// edits).
MzColumn withItemReads<T>(
  T? Function(int row) itemAt,
  MzColumn column, {
  String Function(T item)? text,
  Object? Function(T item)? value,
  T Function(T item, Object? value)? write,
  Object? Function(T item, Object? value)? validate,
}) => column.copyWith(
  text: text == null
      ? null
      : (row) => switch (itemAt(row)) {
          final item? => text(item),
          null => '',
        },
  value: value == null
      ? null
      : (row) => switch (itemAt(row)) {
          final item? => value(item),
          null => null,
        },
  validate: validate == null
      ? null
      : (row, v) => switch (itemAt(row)) {
          final item? => validate(item, v),
          null => null,
        },
  data: ItemReads<T>(
    text: text,
    value: value,
    write: write,
    validate: validate,
  ),
);

/// The leaf columns of [nodes], in order.
List<MzColumn> mzLeaves(List<MzColumnNode> nodes) => [
  for (final node in nodes)
    if (node case MzColumnGroup(:final children))
      ...mzLeaves(children)
    else if (node case final MzColumn column)
      column,
];

/// [fresh], the same columns as [old] with a new look (a theme or text
/// direction switch), keeping what the user made of [old]: each leaf's
/// resizable width, pin, visibility and strip, each group's fold and the
/// leaves' order. With [keepWidths] false the widths are [fresh]'s.
List<MzColumnNode> restyleColumns(
  List<MzColumnNode> old,
  List<MzColumnNode> fresh, {
  bool keepWidths = true,
}) {
  final leaves = <Object, MzColumn>{};
  final folds = <Object, bool>{};
  void read(List<MzColumnNode> nodes) {
    for (final node in nodes) {
      switch (node) {
        case MzColumnGroup(:final id, :final children):
          folds[id] = node.expanded;
          read(children);
        case final MzColumn column:
          leaves[column.id] = column;
      }
    }
  }

  read(old);
  var next = _mapLeaves(fresh, (column) {
    final was = leaves[column.id];
    if (was == null) return column;
    return column.copyWith(
      width: keepWidths && was.width is MzResizableColumnWidth
          ? was.width
          : column.width,
      pin: was.pin,
      hidden: was.hidden,
      minimized: was.minimized,
    );
  });
  for (final MapEntry(:key, :value) in folds.entries) {
    next = MzColumnFoldChange(key, expanded: value).applyTo(next);
  }
  final order = [...leaves.keys];
  if (order.isEmpty) return next;
  // The order of every leaf, through the reorder event's pure helper.
  return MzColumnReorderEnd(
    columnId: order.first,
    from: 0,
    to: 0,
    pin: leaves[order.first]!.pin,
    order: order,
  ).applyTo(next);
}

/// [nodes] with each leaf replaced by [map] of it; a group whose leaves all
/// stay keeps its object.
List<MzColumnNode> _mapLeaves(
  List<MzColumnNode> nodes,
  MzColumn Function(MzColumn column) map,
) => [
  for (final node in nodes)
    switch (node) {
      final MzColumn column => map(column),
      MzColumnGroup(:final children) => switch (_mapLeaves(children, map)) {
        final mapped when _same(mapped, children) => node,
        final mapped => node.withChildren(mapped),
      },
    },
];

bool _same<E>(List<E> a, List<E> b) {
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}

/// A per-row read of a column ([MzColumn.cellFormat], [MzColumn.richText],
/// [MzColumn.tooltip], [MzColumn.noteOf]) through the item the row shows
/// ([item]); null for a row without one.
R? Function(int row) byItem<T, R>(
  T? Function(int row) item,
  R? Function(T item) read,
) =>
    (row) => switch (item(row)) {
      final T value => read(value),
      null => null,
    };

/// A column's widget cell ([MzColumn.cellBuilder]) for the item its row
/// shows ([item]); empty for a row without one.
MzColumnCellBuilder itemCell<T>(
  T? Function(int row) item,
  Widget Function(BuildContext context, T item) build,
) =>
    (context, cell) => switch (item(cell.row)) {
      final T value => build(context, value),
      null => const SizedBox.shrink(),
    };

/// A delegate over an [IndexTableData]'s rows that names the item of each
/// of its rows ([IndexTableData.itemAt] reads it, and so can a test).
abstract base class ItemRows<T> extends MzTableDelegate {
  /// The item the row at [index] shows; null for a row without one.
  T? itemAt(int index);
}

/// The rows of a plain list of items, as the 1.x table's `MzTable.list`
/// showed them: one data row per item, keyed by [keyOf] (by index without
/// it). A new list (or key) is new rows; the same list is the same rows,
/// as `SliverChildListDelegate` compares its children.
final class ListRows<T> extends ItemRows<T> {
  /// Rows of [items].
  ListRows(this.items, {this.keyOf});

  /// The items, one per row.
  final List<T> items;

  /// The key of an item's row; null keys rows by index.
  final Object Function(T item)? keyOf;

  late final Map<Object, int>? _indexes = switch (keyOf) {
    final key? => {for (final (i, item) in items.indexed) key(item): i},
    null => null,
  };

  @override
  int get rowCount => items.length;

  @override
  T? itemAt(int index) =>
      index >= 0 && index < items.length ? items[index] : null;

  @override
  Object? rowKey(int index) => switch (keyOf) {
    final key? => key(items[index]),
    null => null,
  };

  @override
  int? indexOfRowKey(Object key) => _indexes?[key];
}

/// The rows of an [IndexTableData] at one version of its projection, as
/// the table reads them: like a [SliverChildDelegate] over a live source,
/// a new object for each version, reading the projection as it is now.
final class _DataRows<T> extends ItemRows<T> {
  _DataRows(this._data, this.madeAt)
    : hasSpecialRows = _data.projection.isGrouped || _data.projection.loadMore;

  final IndexTableData<T> _data;

  CollectionProjection<T> get _rows => _data.projection;

  /// The data's version as this delegate was made.
  final Object madeAt;

  /// The data's version as this delegate was made: the table compares it
  /// with the previous delegate's, so it must not read the data as it is
  /// now (two delegates reading through would always compare equal, and
  /// the table would keep row lookups of the old rows).
  @override
  Object get dataVersion => madeAt;

  final bool hasSpecialRows;

  @override
  int get rowCount => _rows.totalSlots;

  @override
  int? get itemRowCount => hasSpecialRows ? null : _rows.totalSlots;

  @override
  T? itemAt(int index) =>
      index >= 0 && index < _rows.totalSlots && rowKindAt(index).isRow
      ? _rows.getItem(index)
      : null;

  int _itemIndexVersion = -1;
  List<int>? _itemIndexes;

  @override
  int itemIndexOf(int index) {
    if (!hasSpecialRows) return index;
    if (index < 0 || index >= _rows.totalSlots) return index;
    var map = _itemIndexes;
    final version = _rows.layoutVersion;
    if (map == null || _itemIndexVersion != version) {
      final count = _rows.totalSlots;
      map = List<int>.filled(count, 0);
      var item = 0;
      for (var i = 0; i < count; i++) {
        map[i] = item;
        if (rowKindAt(i).isRow) item++;
      }
      _itemIndexes = map;
      _itemIndexVersion = version;
    }
    return map[index];
  }

  @override
  MzTableRowKind rowKindAt(int index) {
    if (!hasSpecialRows) return MzTableRowKind.row;
    if (_rows.loadMoreAt(index) != null) return MzTableRowKind.custom;
    if (_rows.isHeader(index)) {
      return MzTableRowKind.group(level: _rows.depthAt(index));
    }
    return MzTableRowKind.row;
  }

  @override
  Widget? buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => switch (_rows.loadMoreAt(index)) {
    final section? => _data.loadMoreBuilder?.call(context, section),
    null => null,
  };

  @override
  Object? rowKey(int index) =>
      rowKindAt(index).isRow ? _rows.slotIdAt(index) : null;

  @override
  int? indexOfRowKey(Object key) {
    if (key is! String) return null;
    final index = _rows.indexOfSlotId(key);
    return index < 0 ? null : index;
  }

  @override
  MzTableGroup? groupAt(int index) {
    final info = _rows.headerAt(index);
    if (info == null) return null;
    final option = info.option?.id;
    return MzTableGroup(
      key: info.groupId,
      columnId: _data._ids[option] ?? option ?? '',
      value: info.value,
      depth: info.depth,
      count: info.totalCount,
      collapsed: info.isCollapsed,
      aggregates: _data._byColumn(_rows.aggregatesAt(index)),
      selected: _data._selectsGroups
          ? _data.groupSelected(info.groupId)
          : false,
    );
  }

  @override
  int? groupRowOf(int index) => switch (_rows.sectionHeaderIndexAt(index)) {
    < 0 => null,
    final row => row,
  };

  List<({bool isLast, List<bool> ancestors})?>? _treeMeta;

  List<({bool isLast, List<bool> ancestors})?> _ensureTreeMeta() {
    if (_treeMeta case final cached?) return cached;
    final count = _rows.totalSlots;
    final meta = List<({bool isLast, List<bool> ancestors})?>.filled(
      count,
      null,
    );
    var hasNext = <bool>[];
    for (var i = count - 1; i >= 0; i--) {
      final node = _rows.treeAt(i);
      if (node == null) {
        hasNext.fillRange(0, hasNext.length, false);
        continue;
      }
      final d = node.depth;
      if (d >= hasNext.length) {
        hasNext = [...hasNext, for (var k = hasNext.length; k <= d; k++) false];
      }
      final isLast = !hasNext[d];
      final ancestors = d <= 1
          ? const <bool>[]
          : List<bool>.generate(d - 1, (level) => hasNext[level + 1]);
      meta[i] = (isLast: isLast, ancestors: ancestors);
      hasNext[d] = true;
      for (var k = d + 1; k < hasNext.length; k++) {
        hasNext[k] = false;
      }
    }
    return _treeMeta = meta;
  }

  @override
  MzTreeNode? treeAt(int index) => switch (_rows.treeAt(index)) {
    final node? => () {
      final meta = _ensureTreeMeta()[index];
      return MzTreeNode(
        depth: node.depth,
        hasChildren: node.isBranch,
        expanded: node.isExpanded,
        isLastSibling: meta?.isLast ?? false,
        ancestorLines: meta == null || meta.ancestors.isEmpty
            ? null
            : meta.ancestors,
      );
    }(),
    null => null,
  };
}

/// [_DataRows] with a footer row after each group
/// ([IndexTableData.groupFooters]) and each group cut to its pages
/// ([IndexTableData.groupPageSize]) with a load-more row: laid out once
/// per version by jumping from group row to group row (O(groups), never
/// O(rows)), each table row mapped to its projection row.
final class _PagedRows<T> extends ItemRows<T> {
  _PagedRows(this._inner, this._pagedVersion) {
    final data = _inner._data;
    final rows = data.projection;
    final size = data._groupPageSize;
    // The open groups: (projection row, table row, depth).
    final open = <(int, int, int)>[];
    var at = 0;
    void close(int depth) {
      while (open.isNotEmpty && open.last.$3 >= depth) {
        final (header, table, _) = open.removeLast();
        if (data.groupFooters) _special(_footer, header, table);
      }
    }

    final end = rows.totalSlots;
    while (at < end) {
      if (!rows.isHeader(at)) {
        // A leaf group's items (or rows outside every group).
        var run = at;
        while (run < end && !rows.isHeader(run)) {
          run++;
        }
        final count = run - at;
        final header = open.isEmpty ? -1 : open.last.$1;
        final key = header < 0 ? null : rows.headerAt(header)?.groupId;
        final shown = size == null || key == null
            ? count
            : math.min(count, size * (data._pages[key] ?? 1));
        _run(at, shown);
        if (shown < count) _special(_loadMore, header, -1);
        at = run;
        continue;
      }
      close(rows.depthAt(at));
      open.add((at, _count, rows.depthAt(at)));
      _run(at, 1);
      at++;
    }
    close(0);
  }

  final _DataRows<T> _inner;
  final int _pagedVersion;

  static const _items = 0;
  static const _footer = 1;
  static const _loadMore = 2;

  // One entry per run of projection rows or per special row, by table
  // start: its kind, its projection row (a run's first, a special row's
  // group row) and, for a footer, its group's table row.
  final _starts = <int>[];
  final _kinds = <int>[];
  final _from = <int>[];
  final _groupRows = <int>[];
  int _count = 0;

  // The runs alone, by projection row.
  final _runFrom = <int>[];
  final _runTable = <int>[];
  final _runCount = <int>[];

  void _run(int from, int count) {
    if (count == 0) return;
    if (_kinds.isNotEmpty &&
        _kinds.last == _items &&
        _from.last + (_count - _starts.last) == from) {
      _count += count;
      _runCount.last += count;
      return;
    }
    _starts.add(_count);
    _kinds.add(_items);
    _from.add(from);
    _groupRows.add(-1);
    _runFrom.add(from);
    _runTable.add(_count);
    _runCount.add(count);
    _count += count;
  }

  void _special(int kind, int header, int table) {
    _starts.add(_count);
    _kinds.add(kind);
    _from.add(header);
    _groupRows.add(table);
    _count++;
  }

  int _entry(int index) {
    var low = 0;
    var high = _starts.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      if (_starts[mid] <= index) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low;
  }

  /// The projection row of table row [index]; -1 for a footer or a
  /// load-more row.
  int _projected(int index) {
    final e = _entry(index);
    return _kinds[e] == _items ? _from[e] + index - _starts[e] : -1;
  }

  /// The table row of projection row [row]; -1 when a page cuts it.
  int _tableRowOf(int row) {
    var low = 0;
    var high = _runFrom.length - 1;
    if (high < 0 || _runFrom[0] > row) return -1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      if (_runFrom[mid] <= row) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    final offset = row - _runFrom[low];
    return offset < _runCount[low] ? _runTable[low] + offset : -1;
  }

  @override
  Object get dataVersion => (_inner.madeAt, _pagedVersion);

  @override
  int get rowCount => _count;

  @override
  T? itemAt(int index) {
    if (index < 0 || index >= _count) return null;
    final row = _projected(index);
    return row < 0 ? null : _inner.itemAt(row);
  }

  List<int>? _itemIndexes;

  @override
  int itemIndexOf(int index) {
    if (index < 0 || index >= _count) return index;
    var map = _itemIndexes;
    if (map == null) {
      map = List<int>.filled(_count, 0);
      var item = 0;
      for (var i = 0; i < _count; i++) {
        map[i] = item;
        if (rowKindAt(i).isRow) item++;
      }
      _itemIndexes = map;
    }
    return map[index];
  }

  @override
  MzTableRowKind rowKindAt(int index) {
    final e = _entry(index);
    return switch (_kinds[e]) {
      _footer => MzTableRowKind.groupFooter(
        level: _inner._rows.depthAt(_from[e]),
      ),
      _loadMore => MzTableRowKind.custom,
      _ => _inner.rowKindAt(_from[e] + index - _starts[e]),
    };
  }

  @override
  Widget? buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) {
    final e = _entry(index);
    if (_kinds[e] == _loadMore) {
      final group = _from[e] < 0 ? null : _inner.groupAt(_from[e]);
      return _inner._data.loadMoreBuilder?.call(context, group?.key ?? '');
    }
    if (_kinds[e] == _items) {
      return _inner.buildSpecialRow(
        context,
        _from[e] + index - _starts[e],
        kind,
      );
    }
    return null;
  }

  @override
  Object? rowKey(int index) {
    final row = _projected(index);
    return row < 0 ? null : _inner.rowKey(row);
  }

  @override
  int? indexOfRowKey(Object key) {
    final row = _inner.indexOfRowKey(key);
    if (row == null) return null;
    final index = _tableRowOf(row);
    return index < 0 ? null : index;
  }

  @override
  MzTableGroup? groupAt(int index) {
    final e = _entry(index);
    final group = switch (_kinds[e]) {
      _items => null,
      _ => _from[e] < 0 ? null : _inner.groupAt(_from[e]),
    };
    return switch (_kinds[e]) {
      _footer => group,
      _loadMore => null,
      _ => _inner.groupAt(_from[e] + index - _starts[e]),
    };
  }

  @override
  int? groupRowOf(int index) {
    final e = _entry(index);
    switch (_kinds[e]) {
      case _footer:
        return _groupRows[e];
      case _loadMore:
        return _from[e] < 0 ? null : _tableRowOf(_from[e]);
    }
    final header = _inner.groupRowOf(_from[e] + index - _starts[e]);
    if (header == null) return null;
    final row = _tableRowOf(header);
    return row < 0 ? null : row;
  }

  @override
  int? groupEndOf(int index) => null;
}

/// A row of the page's own among an [IndexTableData]'s rows (made by
/// [ExtraRows]), as [ExtraRows.builder] gets it.
@immutable
final class ExtraRow<T> {
  const ExtraRow._(this.value, this.index, this.depth, this.group);

  /// What the hook gave for the row; for a data row [ExtraRows.kindOf]
  /// shows as a custom or placeholder row, its item.
  final Object? value;

  /// The row's index among the table's rows.
  final int index;

  /// How many groups are around the row.
  final int depth;

  /// The innermost group around the row (its group row's), or null.
  final MzTableGroup? group;
}

/// Builds an [ExtraRow]; null for the table's own look of its kind (a
/// placeholder's skeleton bars, an empty custom row).
typedef ExtraRowBuilder<T> = Widget? Function(
  BuildContext context,
  ExtraRow<T> row,
);

/// The rows of the page's own an [IndexTableData] shows among its rows
/// ([IndexTableData.rowsWith]), all [MzTableRowKind.custom] rows but the
/// placeholders [kindOf] asks for; presentation only, like the children a
/// [SliverChildBuilderDelegate] adds around a list's items. The table never
/// selects, copies or exports them.
///
/// Each hook gives the values of its rows (each value names its row:
/// values are unique, and a row's key is `('extra', value)`); [builder]
/// builds them. [version] changes whenever a hook would give other rows
/// for the same data rows (a switch the page turned).
@immutable
final class ExtraRows<T> {
  const ExtraRows({
    required this.builder,
    this.leading = const [],
    this.trailing = const [],
    this.afterItem,
    this.underGroup,
    this.endOfGroup,
    this.kindOf,
    this.window,
    this.version,
  });

  /// Builds the rows.
  final ExtraRowBuilder<T> builder;

  /// Rows before the first row (a banner).
  final List<Object> leading;

  /// Rows after the last row (a pager).
  final List<Object> trailing;

  /// Rows right after an item's row (a warning under it).
  final Iterable<Object> Function(T item)? afterItem;

  /// Rows right under a group row, collapsed or not (a sub-total, the drop
  /// zone of an empty group: `group.count == 0`).
  final Iterable<Object> Function(MzTableGroup group)? underGroup;

  /// Rows after a group's last row (an "Add" row).
  final Iterable<Object> Function(MzTableGroup group)? endOfGroup;

  /// The kind an item's row shows as in place of a data row (a custom
  /// notice, or a placeholder until it arrives), or null for a data row.
  /// Read as rows show, so it is cheap.
  final MzTableRowKind? Function(T item)? kindOf;

  /// The data's rows shown: (start, count); null for all (a page of them).
  final (int, int)? window;

  /// A value that changes when the hooks give other rows.
  final Object? version;

  Object get _stamp => (
    version,
    window,
    Object.hashAll(leading),
    Object.hashAll(trailing),
    afterItem != null,
    underGroup != null,
    endOfGroup != null,
    kindOf != null,
  );
}

/// [inner]'s rows with [extras]: laid out once (one pass over the rows
/// shown), each table row mapped to an inner row or an extra row.
final class _ExtraRowsDelegate<T> extends ItemRows<T> {
  _ExtraRowsDelegate(this.inner, this.extras) : stamp = extras._stamp {
    final (start, count) = extras.window ?? (0, inner.rowCount);
    final end = math.min(inner.rowCount, start + count);
    _outer = List<int>.filled(inner.rowCount, -1);
    // The open groups: (table row, level, group).
    final open = <(int, int, MzTableGroup?)>[];
    void extra(Object value) {
      _keys[('extra', value)] = _slots.length;
      _slots.add(-1 - _values.length);
      _values.add(value);
      _groupRows.add(open.isEmpty ? -1 : open.last.$1);
      _depths.add(open.length);
    }

    void close(int level) {
      while (open.isNotEmpty && open.last.$2 >= level) {
        final group = open.last.$3;
        if (group != null) extras.endOfGroup?.call(group).forEach(extra);
        open.removeLast();
      }
    }

    void row(int i) {
      _outer[i] = _slots.length;
      _slots.add(i);
      _groupRows.add(open.isEmpty ? -1 : open.last.$1);
      _depths.add(open.length);
    }

    extras.leading.forEach(extra);
    for (var i = start; i < end; i++) {
      final kind = inner.rowKindAt(i);
      if (kind.isGroup) {
        close(kind.level);
        row(i);
        final group = inner.groupAt(i);
        open.add((_slots.length - 1, kind.level, group));
        if (group != null) extras.underGroup?.call(group).forEach(extra);
      } else if (kind.isGroupFooter) {
        while (open.isNotEmpty && open.last.$2 > kind.level) {
          open.removeLast();
        }
        row(i);
      } else {
        row(i);
        if (kind.isRow && extras.afterItem != null) {
          if (inner.itemAt(i) case final item?) {
            extras.afterItem!(item).forEach(extra);
          }
        }
      }
    }
    close(0);
    extras.trailing.forEach(extra);
  }

  final ItemRows<T> inner;
  ExtraRows<T> extras;

  /// What the layout was made for ([ExtraRows] hooks and switches).
  final Object stamp;

  /// Each row: its inner row, or `-1 - n` for the n-th extra row.
  final _slots = <int>[];
  final _groupRows = <int>[];
  final _depths = <int>[];
  final _values = <Object>[];
  final _keys = <Object, int>{};

  /// Each inner row's table row; -1 when the window cuts it.
  late final List<int> _outer;

  int _innerOf(int index) => _slots[index];

  @override
  int get rowCount => _slots.length;

  @override
  T? itemAt(int index) {
    if (index < 0 || index >= _slots.length) return null;
    final i = _innerOf(index);
    if (i < 0) return null;
    return rowKindAt(index).isRow ? inner.itemAt(i) : null;
  }

  List<int>? _itemIndexes;

  @override
  int itemIndexOf(int index) {
    if (index < 0 || index >= _slots.length) return index;
    var map = _itemIndexes;
    if (map == null) {
      map = List<int>.filled(_slots.length, 0);
      var item = 0;
      for (var i = 0; i < _slots.length; i++) {
        map[i] = item;
        if (rowKindAt(i).isRow) item++;
      }
      _itemIndexes = map;
    }
    return map[index];
  }

  @override
  MzTableRowKind rowKindAt(int index) {
    final i = _innerOf(index);
    if (i < 0) return MzTableRowKind.custom;
    final kind = inner.rowKindAt(i);
    if (!kind.isRow) return kind;
    final item = inner.itemAt(i);
    return (item == null ? null : extras.kindOf?.call(item)) ?? kind;
  }

  @override
  Object? rowKey(int index) {
    final i = _innerOf(index);
    if (i < 0) return ('extra', _values[-1 - i]);
    final key = inner.rowKey(i);
    return switch (rowKindAt(index)) {
      MzTableRowKind(isRow: true) => key,
      MzTableRowKind.placeholder => null,
      final kind when inner.rowKindAt(i).isRow && !kind.isRow => ('extra', key),
      _ => key,
    };
  }

  @override
  int? indexOfRowKey(Object key) {
    if (_keys[key] case final at?) return at;
    final innerKey = switch (key) {
      ('extra', final Object k) => k,
      _ => key,
    };
    final i = inner.indexOfRowKey(innerKey);
    if (i == null || _outer[i] < 0) return null;
    return _outer[i];
  }

  @override
  int? groupRowOf(int index) => switch (_groupRows[index]) {
    < 0 => null,
    final row => row,
  };

  @override
  MzTableGroup? groupAt(int index) {
    final i = _innerOf(index);
    return i < 0 ? null : inner.groupAt(i);
  }

  @override
  MzTreeNode? treeAt(int index) {
    final i = _innerOf(index);
    return i < 0 ? null : inner.treeAt(i);
  }

  MzTableGroup? _groupOf(int index) {
    final row = _groupRows[index];
    return row < 0 ? null : groupAt(row);
  }

  @override
  Widget? buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) {
    final i = _innerOf(index);
    if (i >= 0 && !inner.rowKindAt(i).isRow) {
      return inner.buildSpecialRow(context, i, kind);
    }
    return extras.builder(
      context,
      ExtraRow<T>._(
        i < 0 ? _values[-1 - i] : inner.itemAt(i),
        index,
        _depths[index],
        _groupOf(index),
      ),
    );
  }

  @override
  Object? get dataVersion => (inner.dataVersion, stamp);
}

/// The dirty and refused cells of an [IndexTableData].
final class _DataMarks<T> extends MzCellMarks with ChangeNotifier {
  _DataMarks(this._data);

  final IndexTableData<T> _data;

  void notify() => notifyListeners();

  @override
  Set<Object> get markedColumns => {
    for (final column in _data.leaves)
      if (_data.readsOf(column.id)?.write != null) column.id,
  };

  @override
  bool isDirtyAt(Object rowKey, Object columnId) =>
      _data.edits.isDirtyAt('$rowKey', columnId);

  @override
  MzCellStyle? formatAt(Object rowKey, Object columnId) =>
      (_data._shownErrors['$rowKey']?[columnId]?.isError ?? false)
      ? _data.invalidStyle
      : null;
}
