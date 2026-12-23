// Test rows: the tests describe their lists as rows with an id, a role and
// the id of the group they belong to, and these helpers turn them into an
// `MzSliverChildBuilderDelegate`:
//
//   * each row's widget is keyed `ValueKey(id)` (a `KeyedSubtree` unless the
//     built widget has that key already), and the delegate finds a row again
//     by it (`findChildIndexCallback`); `keyed: false` leaves rows unkeyed
//     (their index is their identity);
//   * the group ids become levels (spec D.3): a header or section start is
//     one level below its group's header, a row joins its group at that
//     level, and a footer closes its group. A row with no group joins the
//     nearest open group (`MzSliverItemKind.item`).

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

/// Whether [context] is in an item its list parked (or in a list in one):
/// the list's own check. What the item's content sees is its
/// [TickerMode], muted while parked.
bool isParked(BuildContext context) {
  final renderObject = context.findRenderObject();
  return renderObject != null && RenderMzSliver.inParkedItem(renderObject);
}

/// The role of a [TestRow].
enum TestRowKind {
  /// A plain row.
  item,

  /// A pinned header: opens a group.
  header,

  /// A pinned footer: closes its group.
  footer,

  /// A header that does not pin.
  section,
}

/// A row of a test list.
@immutable
class TestRow {
  /// A plain row.
  const TestRow.item({
    required this.id,
    required this.builder,
    this.parent,
    this.extent,
  }) : kind = TestRowKind.item;

  const TestRow._({
    required this.id,
    required this.kind,
    required this.builder,
    this.parent,
    this.extent,
  });

  /// A pinned header.
  const TestRow.header({
    required this.id,
    required this.builder,
    this.parent,
    this.extent,
  }) : kind = TestRowKind.header;

  /// A pinned footer closing [parent] (else the last pinned header).
  const TestRow.footer({
    required this.id,
    required this.builder,
    this.parent,
    this.extent,
  }) : kind = TestRowKind.footer;

  /// A header that does not pin.
  const TestRow.section({
    required this.id,
    required this.builder,
    this.parent,
    this.extent,
  }) : kind = TestRowKind.section;

  /// The row's id: the value of its widget's key.
  final String id;

  /// The row's role.
  final TestRowKind kind;

  /// The id of the header (or section start) the row belongs to.
  final String? parent;

  /// The row's declared extent, or null to measure it.
  final double? extent;

  /// Builds the row.
  final WidgetBuilder builder;

  /// Builds the row.
  Widget build(BuildContext context) => builder(context);

  /// Whether the row is a header, pinned or not.
  bool get isHeader => kind == TestRowKind.header;

  /// Whether the row is a footer.
  bool get isFooter => kind == TestRowKind.footer;

  @override
  String toString() => 'TestRow.${kind.name}($id)';
}

/// The kinds of [count] rows described by [describe] (role and group id),
/// with levels from the group ids.
List<MzSliverItemKind> testKinds(
  int count,
  (String, TestRowKind, String?) Function(int index) describe,
) {
  final levels = <String, int>{};
  final kinds = List<MzSliverItemKind>.filled(count, MzSliverItemKind.item);
  int? pinnedLevel;
  for (var i = 0; i < count; i++) {
    final (id, kind, section) = describe(i);
    final parent = section == null ? null : levels[section];
    assert(
      section == null || parent != null,
      'row "$id" at $i names group "$section", which no header before it '
      'opens',
    );
    final level = parent == null ? 0 : parent + 1;
    kinds[i] = switch (kind) {
      TestRowKind.item when parent == null => MzSliverItemKind.item,
      TestRowKind.item => MzSliverItemKind.itemAt(level),
      TestRowKind.header => MzSliverItemKind.header(level: level),
      TestRowKind.section => MzSliverItemKind.header(
        level: level,
        pinned: false,
      ),
      TestRowKind.footer => MzSliverItemKind.footer(
        level: parent ?? pinnedLevel ?? 32767,
      ),
    };
    if (kind == TestRowKind.header) pinnedLevel = level;
    if (kind == TestRowKind.header || kind == TestRowKind.section) {
      levels[id] = level;
    }
  }
  return kinds;
}

/// The widget [built] keyed `ValueKey(id)`.
Widget _keyed(String id, Widget built) {
  final key = ValueKey<String>(id);
  return built.key == key ? built : KeyedSubtree(key: key, child: built);
}

/// A delegate over [rows].
TestRowsDelegate testRows(
  List<TestRow> rows, {
  Object? dataVersion,
  IndexedWidgetBuilder? itemBuilder,
  Object? Function(int index)? revisionAt,
}) => testRowsAt(
  itemCount: rows.length,
  itemAt: (i) => rows[i],
  dataVersion: dataVersion ?? rows,
  itemBuilder: itemBuilder,
  revisionAt: revisionAt,
);

/// A delegate over [itemCount] rows read from [itemAt].
TestRowsDelegate testRowsAt({
  required int itemCount,
  required TestRow Function(int index) itemAt,
  Object? dataVersion,
  IndexedWidgetBuilder? itemBuilder,
  Object? Function(int index)? revisionAt,
  double? itemExtent,
}) => testIndexed(
  itemCount: itemCount,
  idAt: (i) => itemAt(i).id,
  kindAt: (i) => itemAt(i).kind,
  sectionIdAt: (i) => itemAt(i).parent,
  // [itemExtent]: the extent of the plain rows that declare none.
  extentAt: (i) =>
      itemAt(i).extent ??
      (itemAt(i).kind == TestRowKind.item ? itemExtent : null),
  itemBuilder: itemBuilder ?? (context, i) => itemAt(i).build(context),
  revisionAt: revisionAt,
  dataVersion: dataVersion,
);

/// A delegate over [itemCount] rows whose ids, roles, groups and extents
/// the callbacks give.
TestRowsDelegate testIndexed({
  required int itemCount,
  required String Function(int index) idAt,
  required IndexedWidgetBuilder itemBuilder,
  TestRowKind Function(int index)? kindAt,
  String? Function(int index)? sectionIdAt,
  double? Function(int index)? extentAt,
  Object? Function(int index)? revisionAt,
  int? Function(String id)? indexOfId,
  Object? dataVersion,
  bool keyed = true,
}) {
  List<MzSliverItemKind>? kinds;
  Map<String, int>? positions;
  final grouped = kindAt != null || sectionIdAt != null;
  return TestRowsDelegate._(
    itemAt: (i) => TestRow._(
      id: idAt(i),
      kind: kindAt?.call(i) ?? TestRowKind.item,
      parent: sectionIdAt?.call(i),
      extent: extentAt?.call(i),
      builder: (context) => itemBuilder(context, i),
    ),
    childCount: itemCount,
    builder: keyed
        ? (context, i) => _keyed(idAt(i), itemBuilder(context, i))
        : itemBuilder,
    itemKindBuilder: grouped
        ? (i) => (kinds ??= testKinds(
            itemCount,
            (j) => (
              idAt(j),
              kindAt?.call(j) ?? TestRowKind.item,
              sectionIdAt?.call(j),
            ),
          ))[i]
        : null,
    itemExtentBuilder: extentAt,
    findChildIndexCallback: (key) {
      if (key is! ValueKey<String>) return null;
      if (indexOfId != null) return indexOfId(key.value);
      return (positions ??= {
        for (var i = 0; i < itemCount; i++) idAt(i): i,
      })[key.value];
    },
    revisionBuilder: revisionAt,
    dataVersion: dataVersion,
  );
}

/// The delegate of the test rows; [itemAt] describes each row.
class TestRowsDelegate extends MzSliverChildBuilderDelegate {
  const TestRowsDelegate._({
    required TestRow Function(int index) itemAt,
    required super.childCount,
    required super.builder,
    super.itemKindBuilder,
    super.itemExtentBuilder,
    super.findChildIndexCallback,
    super.revisionBuilder,
    super.dataVersion,
  }) : _itemAt = itemAt;

  final TestRow Function(int index) _itemAt;

  /// The row at [index]: its id, role, group and extent.
  TestRow itemAt(int index) => _itemAt(index);

  /// The number of rows.
  int get itemCount => childCount;
}

/// The index of [itemCount] rows read from [itemAt], compiled from their
/// kinds (with levels from the group ids) and extents.
MzSliverIndex testCompile({
  required int itemCount,
  required TestRow Function(int index) itemAt,
}) {
  final kinds = testKinds(itemCount, (i) {
    final row = itemAt(i);
    return (row.id, row.kind, row.parent);
  });
  return testIndex(
    itemCount: itemCount,
    kindAt: (i) => kinds[i],
    extentAt: (i) => itemAt(i).extent,
  );
}

/// The repaint boundary of the row that holds [of]: the one a list adds to
/// each row with `addRepaintBoundaries` (in one render object with the
/// row's semantic index).
Finder rowBoundary(Finder of) => find
    .ancestor(
      of: of,
      matching: find.byElementPredicate(
        (element) =>
            element is RenderObjectElement &&
            element.renderObject is RenderRepaintBoundary,
      ),
    )
    .first;

/// [pacing] with [placeholderBuilder], or [pacing] itself without one.
MzMountPacing? pacedWith(
  MzMountPacing? pacing,
  IndexedWidgetBuilder? placeholderBuilder,
) => pacing == null || placeholderBuilder == null
    ? pacing
    : MzMountPacing(
        chunkedMountBudget: pacing.chunkedMountBudget,
        mountTimeBudget: pacing.mountTimeBudget,
        progressiveMounting: pacing.progressiveMounting,
        progressiveJumps: pacing.progressiveJumps,
        mountBudgetIncludesLayout: pacing.mountBudgetIncludesLayout,
        placeholderBuilder: placeholderBuilder,
      );

/// The index the list reads from items of these kinds and declared extents.
MzSliverIndex testIndex({
  required int itemCount,
  MzSliverItemKind Function(int index)? kindAt,
  double? Function(int index)? extentAt,
}) => MzSliverIndex.of(
  MzSliverChildBuilderDelegate(
    childCount: itemCount,
    itemKindBuilder: kindAt,
    itemExtentBuilder: extentAt,
    builder: (_, _) => const SizedBox.shrink(),
  ),
);
