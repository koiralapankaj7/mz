import 'package:flutter/foundation.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';

/// A saved view of an example table, as JSON: what the user did to the
/// app's columns ([ColumnsView]) and the page's own state the table does
/// not hold: the [query] of its rows ([IndexTableData]: sort,
/// column filters, search, grouping), and, when the page keeps them, the
/// [selection], the [scroll] offset and parts of its own ([parts]).
///
/// The table keeps none of this: an app saves its views where and when it
/// wants (collection_view's CVTable does it over mz_collection's query).
@immutable
class SavedView {
  const SavedView({
    this.layout = const ColumnsView(),
    this.query = const {},
    this.selection,
    this.scroll,
    this.parts = const {},
  });

  /// The view [toJson] wrote; entries it cannot read are left out.
  factory SavedView.fromJson(Map<String, Object?> json) => SavedView(
    layout: switch (json['layout']) {
      final Map<String, Object?> layout => ColumnsView.fromJson(layout),
      _ => const ColumnsView(),
    },
    query: switch (json['query']) {
      final Map<String, Object?> query => query,
      _ => const {},
    },
    selection: switch (json['selection']) {
      {'all': final bool all, 'keys': final List<Object?> keys} =>
        all
            ? MzSelectedRows.allExcept({...keys.whereType<Object>()})
            : MzSelectedRows({...keys.whereType<Object>()}),
      _ => null,
    },
    scroll: switch (json['scroll']) {
      final num y when y.isFinite => y.toDouble(),
      _ => null,
    },
    parts: switch (json['parts']) {
      final Map<String, Object?> parts => parts,
      _ => const {},
    },
  );

  /// The columns as the user left them.
  final ColumnsView layout;

  /// The rows' query ([TableDataQuery.saveQuery]).
  final Map<String, Object?> query;

  /// The selected rows, when the view keeps them.
  final MzSelectedRows? selection;

  /// The vertical scroll offset, when the view keeps it.
  final double? scroll;

  /// The page's own parts, by name (JSON values).
  final Map<String, Object?> parts;

  Map<String, Object?> toJson() => {
    'layout': layout.toJson(),
    if (query.isNotEmpty) 'query': query,
    if (selection case final selection?)
      'selection': {
        'all': selection.all,
        'keys': [...selection.keys],
      },
    if (scroll case final scroll? when scroll.isFinite) 'scroll': scroll,
    if (parts.isNotEmpty) 'parts': parts,
  };
}

/// What the user did to an app's columns, as a value the app keeps
/// between sessions: the leaf [order], the [hidden] and [minimized]
/// columns, the [widths] of resizable columns, their [pins] and the
/// expanded or collapsed column [groups]. [ColumnsView.of] reads it from
/// the columns a page keeps and [applyTo] gives it back to them.
@immutable
class ColumnsView {
  /// A view; the defaults are the declared columns as they are.
  const ColumnsView({
    this.order,
    this.hidden = const {},
    this.minimized = const {},
    this.widths = const {},
    this.pins = const {},
    this.groups = const {},
  });

  /// The view of [columns], as the page keeps them.
  factory ColumnsView.of(List<MzColumnNode> columns) {
    final leaves = mzLeaves(columns);
    final groups = <Object, bool>{};
    void readGroups(List<MzColumnNode> nodes) {
      for (final node in nodes) {
        if (node case MzColumnGroup(:final id, :final children)) {
          if (node.collapsible) groups[id] = node.expanded;
          readGroups(children);
        }
      }
    }

    readGroups(columns);
    return ColumnsView(
      order: [for (final c in leaves) c.id],
      hidden: {
        for (final c in leaves)
          if (c.hidden) c.id,
      },
      minimized: {
        for (final c in leaves)
          if (c.minimized) c.id,
      },
      widths: {
        for (final c in leaves)
          if (c.width case MzResizableColumnWidth(:final initial))
            c.id: initial,
      },
      pins: {for (final c in leaves) c.id: c.pin},
      groups: groups,
    );
  }

  /// The view [toJson] wrote. Entries it cannot read are left out.
  factory ColumnsView.fromJson(Map<String, Object?> json) {
    List<Object> ids(Object? raw) => [
      if (raw is List)
        for (final value in raw)
          if (value is String || value is int) value as Object,
    ];
    final widths = <Object, double>{};
    final pins = <Object, MzColumnPin>{};
    for (final column in [
      if (json['columns'] case final List<Object?> list) ...list,
    ]) {
      if (column case {'id': final Object id} when id is String || id is int) {
        if (column['width'] case final num width when width.isFinite) {
          widths[id] = width.toDouble();
        }
        if (_pinNames[column['pin']] case final pin?) pins[id] = pin;
      }
    }
    return ColumnsView(
      order: json['order'] is List ? ids(json['order']) : null,
      hidden: ids(json['hidden']).toSet(),
      minimized: ids(json['minimized']).toSet(),
      widths: widths,
      pins: pins,
      groups: {
        for (final group in [
          if (json['groups'] case final List<Object?> list) ...list,
        ])
          if (group
              case {'id': final Object id, 'expanded': final bool expanded}
              when id is String || id is int)
            id: expanded,
      },
    );
  }

  /// Leaf column ids in display order; null keeps the declared order.
  final List<Object>? order;

  /// Ids of hidden columns.
  final Set<Object> hidden;

  /// Ids of minimized columns.
  final Set<Object> minimized;

  /// Widths of resizable columns by id.
  final Map<Object, double> widths;

  /// Pins by column id.
  final Map<Object, MzColumnPin> pins;

  /// Expanded (true) or collapsed (false) column groups, by group id.
  final Map<Object, bool> groups;

  /// [columns] as this view has them, through the column events' `applyTo`.
  List<MzColumnNode> applyTo(List<MzColumnNode> columns) {
    final ids = [for (final c in mzLeaves(columns)) c.id];
    var next = MzColumnResizeEnd(
      columnId: ids.firstOrNull ?? '',
      widths: widths,
      reason: MzColumnResizeReason.drag,
    ).applyTo(columns);
    next = MzColumnPinChange(pins).applyTo(next);
    next = MzColumnVisibilityChange([
      for (final id in ids)
        if (!hidden.contains(id)) id,
    ], visible: true).applyTo(next);
    next = MzColumnVisibilityChange([...hidden], visible: false).applyTo(next);
    next = MzColumnMinimizeChange([
      for (final id in ids)
        if (!minimized.contains(id)) id,
    ], minimized: false).applyTo(next);
    next = MzColumnMinimizeChange([
      ...minimized,
    ], minimized: true).applyTo(next);
    for (final MapEntry(:key, :value) in groups.entries) {
      next = MzColumnFoldChange(key, expanded: value).applyTo(next);
    }
    if (order case final order? when ids.isNotEmpty) {
      next = MzColumnReorderEnd(
        columnId: ids.first,
        from: 0,
        to: 0,
        pin: mzLeaves(next).firstWhere((c) => c.id == ids.first).pin,
        order: order,
      ).applyTo(next);
    }
    return next;
  }

  /// This view as JSON. Only `String` and `int` ids are written.
  Map<String, Object?> toJson() {
    bool portable(Object? id) => id is String || id is int;
    final ids = {...widths.keys, ...pins.keys}.where(portable);
    String? nameOf(MzColumnPin? pin) => [
      for (final MapEntry(:key, :value) in _pinNames.entries)
        if (value == pin) key,
    ].firstOrNull;
    return {
      if (order case final order?) 'order': [...order.where(portable)],
      if (hidden.any(portable)) 'hidden': [...hidden.where(portable)],
      if (minimized.any(portable)) 'minimized': [...minimized.where(portable)],
      if (groups.keys.any(portable))
        'groups': [
          for (final MapEntry(:key, :value) in groups.entries)
            if (portable(key)) {'id': key, 'expanded': value},
        ],
      if (ids.isNotEmpty)
        'columns': [
          for (final id in ids)
            {
              'id': id,
              if (widths[id] case final width? when width.isFinite)
                'width': width,
              'pin': ?nameOf(pins[id]),
            },
        ],
    };
  }

  static const _pinNames = <String, MzColumnPin>{
    'leading': MzColumnPin.leading,
    'trailing': MzColumnPin.trailing,
    'none': MzColumnPin.none,
    'leadingWhenScrolledPast': MzColumnPin.leadingWhenScrolledPast,
    'trailingWhenScrolledPast': MzColumnPin.trailingWhenScrolledPast,
    'leadingScrollArea': MzColumnPin.leadingScrollArea,
    'trailingScrollArea': MzColumnPin.trailingScrollArea,
  };

  @override
  bool operator ==(Object other) =>
      other is ColumnsView &&
      listEquals(other.order, order) &&
      setEquals(other.hidden, hidden) &&
      setEquals(other.minimized, minimized) &&
      mapEquals(other.widths, widths) &&
      mapEquals(other.pins, pins) &&
      mapEquals(other.groups, groups);

  @override
  int get hashCode => Object.hash(
    order == null ? null : Object.hashAll(order!),
    Object.hashAllUnordered(hidden),
    Object.hashAllUnordered(minimized),
    Object.hashAllUnordered(widths.entries.map((e) => (e.key, e.value))),
    Object.hashAllUnordered(pins.entries.map((e) => (e.key, e.value))),
    Object.hashAllUnordered(groups.entries.map((e) => (e.key, e.value))),
  );
}

/// A string store for [SavedView]s, as an app keeps them (shared
/// preferences, a file, a server).
class SavedViewStore {
  SavedViewStore({required this.read, required this.write, this.delete});

  final Future<String?> Function(String key) read;
  final Future<void> Function(String key, String json) write;
  final Future<void> Function(String key)? delete;
}

/// The query of [IndexTableData] as JSON, for a [SavedView].
extension TableDataQuery<T> on IndexTableData<T> {
  static Object? _encode(Object? value) => switch (value) {
    final DateTime d => {'date': d.toIso8601String()},
    final Enum e => e.name,
    _ => value,
  };

  Object? _decode(Object? value, MzColumn? column) => switch (value) {
    {'date': final String iso} => DateTime.tryParse(iso),
    final String name when column != null => valuesOf(column).firstWhere(
      (v) => v is Enum ? v.name == name : v == name,
      orElse: () => name,
    ),
    _ => value,
  };

  /// The sort, column filters, search and grouping; [collapsed] adds the
  /// collapsed groups.
  Map<String, Object?> saveQuery({bool collapsed = false}) => {
    if (sortKeys.isNotEmpty)
      'sort': [
        for (final key in sortKeys) [key.columnId, key.order.name],
      ],
    if (filters.isNotEmpty)
      'filters': [
        for (final input in filters.values)
          {
            'column': input.columnId,
            'text': ?input.text,
            if (input.values case final values?)
              'values': [for (final v in values) _encode(v)],
            'min': ?_encode(input.min),
            'max': ?_encode(input.max),
          },
      ],
    if (search.isNotEmpty) 'search': search,
    if (groupBy.isNotEmpty) 'grouping': [...groupBy],
    if (collapsed && this.collapsed.isNotEmpty)
      'collapsed': [...this.collapsed],
  };

  /// Applies a query [saveQuery] wrote; what it leaves out is cleared
  /// (the collapsed groups only with [collapsed]).
  void restoreQuery(Map<String, Object?> json, {bool collapsed = false}) {
    MzColumnFilterInput input(Map<Object?, Object?> f) {
      final id = f['column']! as String;
      return MzColumnFilterInput(
        columnId: id,
        text: f['text'] as String?,
        values: switch (f['values']) {
          final List<Object?> values => {
            for (final v in values) _decode(v, column(id)),
          },
          _ => null,
        },
        min: _decode(f['min'], null),
        max: _decode(f['max'], null),
      );
    }

    sortKeys = [
      for (final key in json['sort'] as List<Object?>? ?? const [])
        if (key case [final String id, final String order])
          MzSortKey(id, MzSortOrder.values.byName(order)),
    ];
    filters = {
      for (final f in json['filters'] as List<Object?>? ?? const [])
        if (f case final Map<Object?, Object?> f when f['column'] is String)
          f['column']! as String: input(f),
    };
    search = json['search'] as String? ?? '';
    groupBy = [
      ...(json['grouping'] as List<Object?>? ?? const []).whereType<Object>(),
    ];
    if (collapsed) {
      this.collapsed = {
        ...(json['collapsed'] as List<Object?>? ?? const [])
            .whereType<Object>(),
      };
    }
  }
}
