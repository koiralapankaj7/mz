// Grouped rows for the new table's grouping, tree and details tests: a
// delegate over a list of entries (group rows, footers, load-more, custom
// and data rows), read by index, as the legacy MzGroupedRows; the finders
// of its group rows; the legacy row harness's 400 x 400 table.

import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

/// A group footer row in [GroupedRows] entries, ending the group of
/// [level].
final class GroupEnd {
  const GroupEnd(this.level, [this.group]);
  final int level;
  final MzTableGroup? group;
}

/// A custom row in [GroupedRows] entries.
final class Custom {
  const Custom(this.label);
  final String label;
}

/// The group row of each of [count] rows of [kindAt], as
/// `MzTableDelegate.groupRowOf` tells it: for a group row, the group
/// around it; for a group footer, the group it ends; -1 outside every
/// group. One pass, made by the data layer as it lays its rows out.
List<int> groupStartsOf(int count, MzTableRowKind Function(int index) kindAt) {
  final starts = List<int>.filled(count, -1);
  // The open groups, outermost first: (row, level).
  final open = <(int, int)>[];
  for (var i = 0; i < count; i++) {
    final kind = kindAt(i);
    if (kind.isGroup) {
      while (open.isNotEmpty && open.last.$2 >= kind.level) {
        open.removeLast();
      }
      starts[i] = open.isEmpty ? -1 : open.last.$1;
      open.add((i, kind.level));
    } else if (kind.isGroupFooter) {
      while (open.isNotEmpty && open.last.$2 > kind.level) {
        open.removeLast();
      }
      starts[i] = open.isEmpty ? -1 : open.last.$1;
      if (open.isNotEmpty && open.last.$2 == kind.level) open.removeLast();
    } else {
      starts[i] = open.isEmpty ? -1 : open.last.$1;
    }
  }
  return starts;
}

/// Rows of [entries]: [MzTableGroup]s are group rows (level = depth),
/// [GroupEnd]s footers, [Custom]s custom rows,
/// anything else a data row (its key [keyOf], its place in a tree
/// [tree]).
class GroupedRows extends MzTableDelegate {
  GroupedRows(this.entries, {this.keyOf, this.tree, this.version});

  final List<Object?> entries;
  final Object? Function(Object? entry)? keyOf;
  final MzTreeNode? Function(Object? entry)? tree;
  final Object? version;

  @override
  int get rowCount => entries.length;

  @override
  Object? get dataVersion => version;

  @override
  MzTableRowKind rowKindAt(int index) => kindOf(entries[index]);

  static MzTableRowKind kindOf(Object? entry) => switch (entry) {
    final MzTableGroup group => MzTableRowKind.group(level: group.depth),
    final GroupEnd end => MzTableRowKind.groupFooter(level: end.level),
    Custom() => MzTableRowKind.custom,
    _ => MzTableRowKind.row,
  };

  @override
  MzTableGroup? groupAt(int index) => switch (entries[index]) {
    final MzTableGroup group => group,
    final GroupEnd end => end.group,
    _ => null,
  };

  /// Where each row's group starts, laid out once, as a data layer does.
  late final List<int> _groupStarts = groupStartsOf(
    entries.length,
    (i) => kindOf(entries[i]),
  );

  @override
  int? groupRowOf(int index) => switch (_groupStarts[index]) {
    -1 => null,
    final start => start,
  };

  /// The footers of the groups, by the group row they end.
  late final Map<int, int> _ends = {
    for (var i = 0; i < entries.length; i++)
      if (entries[i] is GroupEnd && _groupStarts[i] >= 0) _groupStarts[i]: i,
  };

  @override
  int? groupEndOf(int index) => switch (_groupStarts[index]) {
    -1 => null,
    final start => _ends[start],
  };

  @override
  MzTreeNode? treeAt(int index) =>
      rowKindAt(index).isRow ? tree?.call(entries[index]) : null;

  /// Each data row's place among the data rows, laid out once.
  late final List<int> _itemIndexes = () {
    var n = 0;
    return [
      for (final e in entries)
        if (kindOf(e).isRow) n++ else n,
    ];
  }();

  @override
  int itemIndexOf(int index) => _itemIndexes[index];

  /// A data row's key is [keyOf]'s; a group row's its group's key, so
  /// the cursor follows it as the group folds.
  @override
  Object? rowKey(int index) => switch (keyOf) {
    final key? when rowKindAt(index).isRow => key(entries[index]),
    _? when entries[index] is MzTableGroup =>
      (entries[index]! as MzTableGroup).key,
    _ => null,
  };

  @override
  int? indexOfRowKey(Object key) {
    for (var i = 0; i < entries.length; i++) {
      if (rowKey(i) == key) return i;
    }
    return null;
  }

  @override
  Widget buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => switch (entries[index]) {
    final Custom custom => SizedBox(height: 30, child: Text(custom.label)),
    _ => const SizedBox(height: 30),
  };
}

/// A group of [key] by [columnId] at [depth].
MzTableGroup tableGroup(
  Object key, {
  Object columnId = 'region',
  int depth = 0,
  int count = 1,
  bool collapsed = false,
  Map<Object, Object?> aggregates = const {},
}) => MzTableGroup(
  key: key,
  columnId: columnId,
  value: key,
  depth: depth,
  count: count,
  collapsed: collapsed,
  aggregates: aggregates,
);

/// The default group row of the group whose label starts with [value].
Finder groupRow(Object value) => find.byWidgetPredicate(
  (w) =>
      w is RawMzTableRow &&
      w.role == MzTableRowRole.group &&
      (w.label?.startsWith('$value (') ?? false),
);

/// The render object of the group row of [value].
RenderMzTableRow groupRowRender(WidgetTester tester, Object value) =>
    tester.renderObject<RenderMzTableRow>(groupRow(value));

/// Pumps [table] in a [width] x [height] box at the top left, rows
/// [rowHeight] high (the legacy row harness's `pumpTable`).
Future<void> pumpGrouped(
  WidgetTester tester,
  Widget table, {
  double width = 400,
  double height = 400,
  double rowHeight = 40,
  TextDirection direction = TextDirection.ltr,
  MzTableThemeData? theme,
}) {
  tester.view
    ..physicalSize = const Size(800, 600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: height,
              child: MzTableTheme.merge(
                data:
                    theme ??
                    MzTableThemeData(
                      dataRowHeight: rowHeight,
                      headerTheme: MzTableRowThemeData(height: rowHeight),
                    ),
                child: table,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The semantics node labelled [label] whose row says it is expanded or
/// collapsed ([expanded]).
FinderBase<SemanticsNode> findToggleLabel(
  String label, {
  required bool expanded,
}) => find.semantics.byPredicate(
  (node) => node.label == label && expandedOf(node) == expanded,
  describeMatch: (_) =>
      'node labelled "$label" in a row ${expanded ? 'expanded' : 'collapsed'}',
);

/// Whether [node] or the nearest node above it that has an expanded state
/// says it is expanded; null when none has one.
bool? expandedOf(SemanticsNode node) {
  for (SemanticsNode? n = node; n != null; n = n.parent) {
    final state = n.getSemanticsData().flagsCollection.isExpanded;
    if (state.toBoolOrNull() case final expanded?) return expanded;
  }
  return null;
}
