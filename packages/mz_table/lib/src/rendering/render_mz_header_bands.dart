import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/header/mz_header_cell.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

/// Where the cells of one header row go when column groups stack bands above
/// the leaf header row: per leaf column id, the leaves the cell starting there
/// merges, the rows above it reaches over, and the group it shows.
///
/// A [RenderMzHeaderBands] works the rows out at its width and hands each
/// [RenderMzTableRow] its own ([RenderMzTableRow.band]).
@internal
@immutable
final class MzHeaderBandRow {
  const MzHeaderBandRow._({
    required this.index,
    required this.spanned,
    this.spans = const {},
    this.startOf = const {},
    this.rowsAbove = const {},
    this.groups = const {},
  });

  /// The row's place in the header, from 0 (the top band); the leaf row
  /// is the last.
  final int index;

  /// Whether the bands are [MzBandLayout.spanned]: groups sit on their
  /// children, each group cell has the band line under it.
  final bool spanned;

  /// Leaves merged by the cell starting at a leaf id; ids left out merge
  /// none.
  final Map<Object, int> spans;

  /// The id of the leaf whose cell covers a merged leaf; ids left out
  /// start their own cell.
  final Map<Object, Object> startOf;

  /// Rows above that the cell starting at a leaf reaches over, -1 for a
  /// hollow cell left blank for a cell of a row below; ids left out
  /// reach none.
  final Map<Object, int> rowsAbove;

  /// The group the cell starting at a leaf shows; ids left out show none.
  final Map<Object, MzColumnGroup> groups;
}

/// The band row where column [id]'s line starts in [rows]: the row of the
/// outermost cell that ends at its trailing edge, so it starts under any column
/// groups spanning past it (in both `MzBandLayout.levels` and
/// `MzBandLayout.spanned`).
///
/// [leaves] are the shown columns in the order the row shows them. A pure
/// function of the plan: the resize zones read it with the declared band
/// heights (as in the 1.x table).
@internal
int mzBandEdgeOf(List<MzHeaderBandRow> rows, List<MzColumn> leaves, Object id) {
  if (rows.isEmpty) return 0;
  final leaf = leaves.indexWhere((c) => c.id == id);
  if (leaf < 0) return 0;
  for (var r = 0; r < rows.length; r++) {
    final row = rows[r];
    final start = row.startOf[id] ?? id;
    final above = row.rowsAbove[start] ?? 0;
    if (above < 0) continue;
    final startIdx = start == id
        ? leaf
        : leaves.indexWhere((c) => c.id == start);
    if (startIdx >= 0 && startIdx + (row.spans[start] ?? 1) - 1 == leaf) {
      return math.max(0, r - above);
    }
  }
  return 0;
}

/// The rows of a header of [plan]'s column groups ([MzColumnPlan.bandDepth]
/// bands and the leaf row) at [solution]'s regions, in [layout].
///
/// A group's cell never crosses a region ([MzColumnSolution.regionOf]):
/// pinning part of a group splits it, and each part spans its own leaves.
/// A group whose leaves are apart (a column moved out of it) shows over
/// each run of them.
@internal
List<MzHeaderBandRow> mzHeaderBandRows(
  MzColumnPlan plan,
  MzColumnSolution solution,
  MzBandLayout layout,
) {
  final depth = plan.bandDepth;
  // In the order they show: a group's run is what shows side by side.
  final leaves = plan.displayLeavesAt(solution.viewportWidth);
  final paths = _groupPaths(plan.columns);
  MzColumnGroup? groupAt(int leaf, int level) {
    final path = paths[leaves[leaf].id] ?? const [];
    return level < path.length ? path[level] : null;
  }

  Object regionOf(int leaf) => solution.regionOf(leaves[leaf].id);
  return layout == .spanned
      ? _spanned(leaves, depth, groupAt, regionOf)
      : _levels(leaves, depth, groupAt, regionOf);
}

// Each leaf's groups, outermost first.
Map<Object, List<MzColumnGroup>> _groupPaths(List<MzColumnNode> nodes) {
  final out = <Object, List<MzColumnGroup>>{};
  void walk(List<MzColumnNode> nodes, List<MzColumnGroup> path) {
    for (final node in nodes) {
      switch (node) {
        case MzColumn(:final id):
          out[id] = path;
        case MzColumnGroup(:final children):
          walk(children, [...path, node]);
      }
    }
  }

  walk(nodes, const []);
  return out;
}

// One band per group level ([MzBandLayout.levels]): a group's cell in the
// band of its depth over each run of its leaves in one region; the leaf
// row below takes no group.
List<MzHeaderBandRow> _levels(
  List<MzColumn> leaves,
  int depth,
  MzColumnGroup? Function(int leaf, int level) groupAt,
  Object Function(int leaf) regionOf,
) {
  final out = <MzHeaderBandRow>[];
  for (var band = 0; band < depth; band++) {
    final (spans, startOf, groups) = (
      <Object, int>{},
      <Object, Object>{},
      <Object, MzColumnGroup>{},
    );
    for (var i = 0; i < leaves.length;) {
      final group = groupAt(i, band);
      var j = i + 1;
      if (group != null) {
        final startId = leaves[i].id;
        groups[startId] = group;
        while (j < leaves.length &&
            identical(groupAt(j, band), group) &&
            regionOf(j) == regionOf(i)) {
          startOf[leaves[j++].id] = startId;
        }
        if (j - i > 1) spans[startId] = j - i;
      }
      i = j;
    }
    out.add(
      MzHeaderBandRow._(
        index: band,
        spanned: false,
        spans: spans,
        startOf: startOf,
        groups: groups,
      ),
    );
  }
  out.add(MzHeaderBandRow._(index: depth, spanned: false));
  return out;
}

// One header cell of the spanned layout: a group (or a leaf when [group]
// is null) over the leaves `[start, end)`, in the header rows
// `[top, bottom]`.
final class _MzBandNode {
  _MzBandNode(this.group, this.start, this.end);

  final MzColumnGroup? group;
  final int start;
  final int end;
  final List<_MzBandNode> children = [];

  /// Header rows the node's subtree needs: 1 for a leaf, one more than its
  /// tallest child for a group.
  int height = 1;
  int top = 0;
  int bottom = 0;
}

// Groups sitting on their children ([MzBandLayout.spanned]): a cell
// whose subtree is shallower than its neighbours' grows upward into the
// rows they leave free, a leaf without groups spans the whole header.
List<MzHeaderBandRow> _spanned(
  List<MzColumn> leaves,
  int depth,
  MzColumnGroup? Function(int leaf, int level) groupAt,
  Object Function(int leaf) regionOf,
) {
  final rows = depth + 1;
  List<_MzBandNode> build(int start, int end, int level) {
    final nodes = <_MzBandNode>[];
    var i = start;
    while (i < end) {
      final group = groupAt(i, level);
      if (group == null) {
        nodes.add(_MzBandNode(null, i, i + 1));
        i++;
        continue;
      }
      var j = i + 1;
      while (j < end &&
          identical(groupAt(j, level), group) &&
          regionOf(j) == regionOf(i)) {
        j++;
      }
      final node = _MzBandNode(group, i, j);
      for (final child in build(i, j, level + 1)) {
        node.children.add(child);
        node.height = math.max(node.height, child.height + 1);
      }
      nodes.add(node);
      i = j;
    }
    return nodes;
  }

  final owners = [
    for (var r = 0; r < rows; r++)
      List<_MzBandNode?>.filled(leaves.length, null),
  ];
  void place(_MzBandNode node, int top) {
    node.top = top;
    if (node.group == null) {
      node.bottom = rows - 1;
    } else {
      var tallest = 0;
      for (final child in node.children) {
        tallest = math.max(tallest, child.height);
      }
      final childTop = rows - tallest;
      node.bottom = childTop - 1;
      for (final child in node.children) {
        place(child, childTop);
      }
    }
    for (var r = node.top; r <= node.bottom; r++) {
      for (var i = node.start; i < node.end; i++) {
        owners[r][i] = node;
      }
    }
  }

  for (final node in build(0, leaves.length, 0)) {
    place(node, 0);
  }

  final out = <MzHeaderBandRow>[];
  for (var r = 0; r < rows; r++) {
    final spans = <Object, int>{};
    final startOf = <Object, Object>{};
    final rowsAbove = <Object, int>{};
    final groups = <Object, MzColumnGroup>{};
    final row = owners[r];
    for (var i = 0; i < leaves.length;) {
      final owner = row[i];
      final id = leaves[i].id;
      var j = i + 1;
      while (j < leaves.length && identical(row[j], owner)) {
        startOf[leaves[j++].id] = id;
      }
      if (j - i > 1) spans[id] = j - i;
      // A cell ending in a lower row leaves this one hollow.
      if (owner == null || owner.bottom > r) {
        rowsAbove[id] = -1;
      } else {
        if (r > owner.top) rowsAbove[id] = r - owner.top;
        if (owner.group case final group?) groups[id] = group;
      }
      i = j;
    }
    out.add(
      MzHeaderBandRow._(
        index: r,
        spanned: true,
        spans: spans,
        startOf: startOf,
        rowsAbove: rowsAbove,
        groups: groups,
      ),
    );
  }
  return out;
}

/// The header rows of a table with column groups: the bands, then the
/// leaf row ([children], `RawMzTableRow`s), stacked top to bottom.
///
/// Follows `Column`/`RenderFlex` (rendering/flex.dart), which stacks its
/// children and sets their offsets in their parent data as it lays them
/// out; and `RenderTable` (rendering/table.dart), which works out its
/// cells' places from its columns and the heights of the rows above. The
/// band tops are a render property of each row ([RenderMzTableRow.band],
/// [RenderMzTableRow.bandTops], FL-37 of the design), set before it lays
/// out.
@internal
class MzHeaderBands extends MultiChildRenderObjectWidget {
  /// Creates an [MzHeaderBands] representing the header rows [children], the
  /// leaf row last.
  const MzHeaderBands({required super.children, super.key});

  @override
  RenderMzHeaderBands createRenderObject(BuildContext context) {
    final s = MzTableScope.of(context);
    return RenderMzHeaderBands(
      plan: s.plan,
      bandLayout: s.theme.headerCellTheme.bandLayout ?? .levels,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMzHeaderBands renderObject,
  ) {
    final s = MzTableScope.of(context);
    renderObject.update(s.plan, s.theme.headerCellTheme.bandLayout ?? .levels);
  }
}

/// Parent data of a header row in a [RenderMzHeaderBands]: its offset.
class MzHeaderBandsParentData extends ContainerBoxParentData<RenderBox> {}

/// The render object of [MzHeaderBands].
///
/// Before it lays out each row it gives the row its cells
/// ([mzHeaderBandRows] at the width) and the tops of the rows above
/// ([RenderMzTableRow.bandTops]), so a cell rising over them knows its
/// height, as a measured band grows. These are set inside
/// [invokeLayoutCallback]: they depend on the heights the rows above
/// computed, as `LayoutBuilder` changes its subtree from the constraints its
/// layout got. A pointer over a rising cell reaches it: the rows below
/// the pointer are hit first.
class RenderMzHeaderBands extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, MzHeaderBandsParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, MzHeaderBandsParentData> {
  /// Creates a [RenderMzHeaderBands] representing the header rows of [_plan]'s
  /// groups in [bandLayout].
  RenderMzHeaderBands({required this._plan, required MzBandLayout bandLayout})
    : _layout = bandLayout;

  MzColumnPlan _plan;
  MzBandLayout _layout;

  /// Updates the box's column plan and band layout.
  void update(MzColumnPlan plan, MzBandLayout bandLayout) {
    final planChanged = !identical(plan, _plan);
    if (planChanged) {
      if (attached) _plan.preview?.removeListener(markNeedsLayout);
      _plan = plan;
      if (attached) _plan.preview?.addListener(markNeedsLayout);
    }
    if (planChanged || bandLayout != _layout) {
      _layout = bandLayout;
      markNeedsLayout();
    }
  }

  // A drag's preview moves and resizes the bands' groups.
  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _plan.preview?.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _plan.preview?.removeListener(markNeedsLayout);
    super.detach();
  }

  // The rows of the last layout, and the solution they were worked out
  // at, kept until the next one as `RenderTable` keeps its column widths.
  MzColumnSolution? _solution;
  MzBandLayout? _rowsLayout;
  List<MzHeaderBandRow> _rows = const [];

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! MzHeaderBandsParentData) {
      child.parentData = MzHeaderBandsParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final solution = _plan.solve(width);
    if (!identical(solution, _solution) || _rowsLayout != _layout) {
      _solution = solution;
      _rowsLayout = _layout;
      _rows = mzHeaderBandRows(_plan, solution, _layout);
    }
    final rows = _rows;
    final tops = Float64List(childCount);
    var y = 0.0;
    var index = 0;
    var child = firstChild;
    while (child != null) {
      tops[index] = y;
      if (child case final RenderMzTableRow row) {
        final band = index < rows.length ? rows[index] : null;
        final above = Float64List.sublistView(tops, 0, index + 1);
        invokeLayoutCallback<BoxConstraints>((_) {
          row
            ..band = band
            ..bandTops = above;
        });
      }
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      final data = child.parentData! as MzHeaderBandsParentData
        ..offset = Offset(0, y);
      y += child.size.height;
      child = data.nextSibling;
      index++;
    }
    size = constraints.constrain(Size(width, y));
  }

  double _sumHeight(double Function(RenderBox) heightOf) {
    var height = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      height += heightOf(child);
    }
    return height;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _sumHeight((c) => c.getMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _sumHeight((c) => c.getMaxIntrinsicHeight(width));

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final inner = BoxConstraints.tightFor(width: constraints.maxWidth);
    return constraints.constrain(
      Size(
        constraints.maxWidth,
        _sumHeight((c) => c.getDryLayout(inner).height),
      ),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  /// Returns whether [position] (local) is over the bands of column groups,
  /// above the header row (and not on a grown leaf header that rises into the
  /// bands under `MzBandLayout.spanned`): a tap there is on a group, not on a
  /// leaf column.
  bool isOverBands(Offset position) {
    final row = lastChild;
    if (row == null) return false;
    final top = (row.parentData! as MzHeaderBandsParentData).offset.dy;
    if (position.dy >= top) return false;
    if (row is RenderMzTableRow && row.maxRise > 0) {
      final rise = row.cellRiseAtX(position.dx);
      if (rise > 0 && position.dy >= top - rise) return false;
    }
    return true;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (var child = lastChild; child != null;) {
      final data = child.parentData! as MzHeaderBandsParentData;
      final row = child;
      if (position.dy >= data.offset.dy) {
        return result.addWithPaintOffset(
          offset: data.offset,
          position: position,
          hitTest: (r, p) => row.hitTest(r, position: p),
        );
      }
      if (row is RenderMzTableRow &&
          row.maxRise > 0 &&
          position.dy >= data.offset.dy - row.maxRise &&
          result.addWithPaintOffset(
            offset: data.offset,
            position: position,
            hitTest: (r, p) => row.hitTestChildren(r, position: p),
          )) {
        return true;
      }
      child = data.previousSibling;
    }
    return false;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(EnumProperty('layout', _layout))
      ..add(IntProperty('bands', _plan.bandDepth));
  }
}
