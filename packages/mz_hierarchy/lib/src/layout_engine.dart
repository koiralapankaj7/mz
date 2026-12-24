/// Pure-Dart O(N) hierarchical tree layout engine.
///
/// Implements an iterative Buchheim-Walker (linear-time Reingold-Tilford)
/// algorithm with enterprise org-chart extensions:
///
/// * Multi-root forest layout with automatic cycle breaking and orphan
///   promotion.
/// * `topDown`, `leftRight`, and hybrid `compact` spine orientations.
/// * Staff / assistant nodes branching horizontally off a parent's trunk.
/// * Secondary / matrix reporting edges stored alongside primary edges.
/// * Band-indexed spatial queries in O(visibleBands * log N + K) time.
///
/// This library intentionally has zero Flutter or `dart:ui` imports so it can
/// be tested, benchmarked, or run in background isolates independently of the
/// widget layer.
library;

import 'dart:collection' show UnmodifiableListView, UnmodifiableMapView;
import 'dart:math' as math;
import 'dart:typed_data';

const List<int> _kEmptyIntList = <int>[];

/// Layout direction and packing strategy for a hierarchy.
enum MzHierarchyOrientation {
  /// Roots at the top, descendants expanding downward.
  topDown,

  /// Roots on the start edge, descendants expanding horizontally.
  leftRight,

  /// Hybrid enterprise org-chart layout: upper levels fan horizontally like
  /// [topDown], while leaf report groups of at least `compactThreshold` stack
  /// into a vertical 1- or 2-column spine to prevent wide horizontal ribbons.
  compact,
}

/// Visual and structural kind of a connector edge between two laid-out nodes.
enum MzHierarchyEdgeKind {
  /// Standard parent-to-child reporting line.
  primary,

  /// Staff / assistant elbow branching horizontally off the parent's trunk.
  assistant,

  /// Secondary / dotted-line matrix reporting relationship.
  secondary,

  /// Vertical spine connector from a parent to a compact-stacked direct report.
  compactSpine,
}

/// Immutable configuration for [MzHierarchyLayoutEngine.compute].
final class MzHierarchyLayoutConfig {
  /// Creates a layout configuration with spacing and orientation defaults.
  const MzHierarchyLayoutConfig({
    this.orientation = MzHierarchyOrientation.topDown,
    this.defaultWidth = 200,
    this.defaultHeight = 88,
    this.siblingSpacing = 24,
    this.subtreeSpacing = 40,
    this.levelSpacing = 56,
    this.compactThreshold = 4,
    this.compactColumns = 2,
    this.rtl = false,
  }) : assert(defaultWidth > 0, 'defaultWidth must be positive'),
       assert(defaultHeight > 0, 'defaultHeight must be positive'),
       assert(siblingSpacing >= 0, 'siblingSpacing must be non-negative'),
       assert(subtreeSpacing >= 0, 'subtreeSpacing must be non-negative'),
       assert(levelSpacing >= 0, 'levelSpacing must be non-negative'),
       assert(compactThreshold >= 1, 'compactThreshold must be at least 1'),
       assert(
         compactColumns >= 1 && compactColumns <= 2,
         'compactColumns must be 1 or 2',
       );

  /// Layout direction and packing mode.
  final MzHierarchyOrientation orientation;

  /// Default node width in logical pixels when no per-node size is provided.
  final double defaultWidth;

  /// Default node height in logical pixels when no per-node size is provided.
  final double defaultHeight;

  /// Minimum gap between adjacent siblings sharing the same parent.
  final double siblingSpacing;

  /// Minimum gap between adjacent subtrees belonging to different parents.
  final double subtreeSpacing;

  /// Gap between consecutive hierarchy depth levels.
  final double levelSpacing;

  /// Minimum number of leaf regular children required before
  /// [MzHierarchyOrientation.compact] stacks them in a vertical spine.
  final int compactThreshold;

  /// Number of columns used by a vertical compact spine (`1` or `2`).
  final int compactColumns;

  /// Whether horizontal coordinates are mirrored for right-to-left layouts.
  final bool rtl;

  @override
  // Pure-Dart immutable value class (no package:meta dependency).
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzHierarchyLayoutConfig &&
          other.orientation == orientation &&
          other.defaultWidth == defaultWidth &&
          other.defaultHeight == defaultHeight &&
          other.siblingSpacing == siblingSpacing &&
          other.subtreeSpacing == subtreeSpacing &&
          other.levelSpacing == levelSpacing &&
          other.compactThreshold == compactThreshold &&
          other.compactColumns == compactColumns &&
          other.rtl == rtl);

  @override
  // Pure-Dart immutable value class (no package:meta dependency).
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => Object.hash(
    orientation,
    defaultWidth,
    defaultHeight,
    siblingSpacing,
    subtreeSpacing,
    levelSpacing,
    compactThreshold,
    compactColumns,
    rtl,
  );
}

/// Pure-Dart axis-aligned bounding box for a laid-out hierarchy.
final class MzHierarchyBounds {
  /// Creates bounds spanning `[minX, maxX]` by `[minY, maxY]`.
  const MzHierarchyBounds({
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
  });

  /// Empty bounds at the origin.
  static const MzHierarchyBounds zero = MzHierarchyBounds(
    minX: 0,
    minY: 0,
    maxX: 0,
    maxY: 0,
  );

  /// Leftmost coordinate.
  final double minX;

  /// Topmost coordinate.
  final double minY;

  /// Rightmost coordinate.
  final double maxX;

  /// Bottommost coordinate.
  final double maxY;

  /// Total horizontal span (`maxX - minX`).
  double get width => maxX - minX;

  /// Total vertical span (`maxY - minY`).
  double get height => maxY - minY;

  /// Whether the bounds have zero area.
  bool get isEmpty => width <= 0 || height <= 0;

  @override
  // Pure-Dart immutable value class (no package:meta dependency).
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzHierarchyBounds &&
          other.minX == minX &&
          other.minY == minY &&
          other.maxX == maxX &&
          other.maxY == maxY);

  @override
  // Pure-Dart immutable value class (no package:meta dependency).
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => Object.hash(minX, minY, maxX, maxY);

  @override
  String toString() =>
      'MzHierarchyBounds(minX: $minX, minY: $minY, maxX: $maxX, maxY: $maxY)';
}

/// Laid-out geometry and structural metadata for a single visible node.
final class MzHierarchyLayoutNode {
  /// Creates an immutable laid-out node entry.
  const MzHierarchyLayoutNode({
    required this.key,
    required this.parentKey,
    required this.itemIndex,
    required this.depth,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.isAssistant,
    required this.isCompactChild,
    required this.compactColumn,
    required this.compactSpineX,
    required this.childCount,
    required this.descendantCount,
    required this.isExpanded,
    required this.parentNodeIndex,
    required this.visibleChildIndices,
  });

  /// Unique key returned by `keyOf`.
  final String key;

  /// Resolved parent key in the normalized tree, or `null` for roots.
  final String? parentKey;

  /// Index of the domain item in the caller's source sequence.
  final int itemIndex;

  /// Zero-based depth from the root level.
  final int depth;

  /// Left coordinate in world space.
  final double x;

  /// Top coordinate in world space.
  final double y;

  /// Node width in logical pixels.
  final double width;

  /// Node height in logical pixels.
  final double height;

  /// Whether this node was classified as an assistant / staff report.
  final bool isAssistant;

  /// Whether this node is packed inside a vertical compact spine block.
  final bool isCompactChild;

  /// Zero-based column index inside a compact spine block, or `-1`.
  final int compactColumn;

  /// World X coordinate of the compact spine bus when [isCompactChild], or
  /// `double.nan` otherwise.
  final double compactSpineX;

  /// Total direct child count in the full dataset (including hidden collapsed
  /// children).
  final int childCount;

  /// Total descendant count in the full dataset (including hidden collapsed
  /// subtrees).
  final int descendantCount;

  /// Whether this node is currently expanded.
  final bool isExpanded;

  /// Index of this node's parent inside [MzHierarchyLayoutResult.nodes], or
  /// `-1` for roots.
  final int parentNodeIndex;

  /// Indices of visible children in [MzHierarchyLayoutResult.nodes] ordered
  /// along the visual sibling axis.
  final List<int> visibleChildIndices;

  /// Right coordinate (`x + width`).
  double get right => x + width;

  /// Bottom coordinate (`y + height`).
  double get bottom => y + height;

  /// Horizontal center (`x + width / 2`).
  double get centerX => x + width * 0.5;

  /// Vertical center (`y + height / 2`).
  double get centerY => y + height * 0.5;

  /// Whether this node has any children in the full dataset.
  bool get hasChildren => childCount > 0;
}

/// Directed edge between two visible nodes in [MzHierarchyLayoutResult.nodes].
final class MzHierarchyEdge {
  /// Creates a layout edge from [fromIndex] to [toIndex] of [kind].
  const MzHierarchyEdge({
    required this.fromIndex,
    required this.toIndex,
    required this.kind,
    this.spineX = double.nan,
  });

  /// Parent / source node index in [MzHierarchyLayoutResult.nodes].
  final int fromIndex;

  /// Child / target node index in [MzHierarchyLayoutResult.nodes].
  final int toIndex;

  /// Visual connector kind.
  final MzHierarchyEdgeKind kind;

  /// World X coordinate of the compact spine bus for
  /// [MzHierarchyEdgeKind.compactSpine] edges, or `double.nan`.
  final double spineX;
}

/// One spatial band of nodes sorted along the primary axis for binary-search
/// viewport culling.
final class _SpatialBand {
  _SpatialBand({
    required this.crossMin,
    required this.crossMax,
    required this.nodeIndices,
    required this.prefixMaxPrimaryEnd,
  });

  final double crossMin;
  final double crossMax;
  final Int32List nodeIndices;
  final Float64List prefixMaxPrimaryEnd;
}

/// Output of [MzHierarchyLayoutEngine.compute], supporting O(log N) viewport
/// culling and O(1) visual tree navigation.
final class MzHierarchyLayoutResult {
  MzHierarchyLayoutResult._({
    required this.nodes,
    required this.keyToIndex,
    required this.edges,
    required this.rootIndices,
    required this.bounds,
    required this.config,
    required this._raw,
    required this._bands,
    required this._horizontalBands,
  });

  /// Empty layout result for zero items.
  factory MzHierarchyLayoutResult.empty(MzHierarchyLayoutConfig config) =>
      MzHierarchyLayoutResult._(
        nodes: const <MzHierarchyLayoutNode>[],
        keyToIndex: const <String, int>{},
        edges: const <MzHierarchyEdge>[],
        rootIndices: _kEmptyIntList,
        bounds: MzHierarchyBounds.zero,
        config: config,
        raw: _RawNodeData(0),
        bands: const <_SpatialBand>[],
        horizontalBands: config.orientation != MzHierarchyOrientation.leftRight,
      );

  /// All visible laid-out nodes.
  final List<MzHierarchyLayoutNode> nodes;

  /// O(1) lookup from node key to index in [nodes].
  final Map<String, int> keyToIndex;

  /// All visible edges (primary, assistant, compact spine, and secondary).
  final List<MzHierarchyEdge> edges;

  /// Indices of visible root nodes in visual order.
  final List<int> rootIndices;

  /// Tight world-space bounding box of all laid-out [nodes].
  final MzHierarchyBounds bounds;

  /// Configuration that produced this layout.
  final MzHierarchyLayoutConfig config;

  final _RawNodeData _raw;
  final List<_SpatialBand> _bands;
  final bool _horizontalBands;

  /// Number of visible laid-out nodes.
  int get length => nodes.length;

  /// Whether there are no visible nodes.
  bool get isEmpty => nodes.isEmpty;

  /// Returns the [MzHierarchyLayoutNode] for [key], or `null` if hidden or
  /// absent.
  MzHierarchyLayoutNode? nodeForKey(String key) {
    final idx = keyToIndex[key];
    return idx == null ? null : nodes[idx];
  }

  /// Returns indices in [nodes] whose world rects intersect
  /// `[left, top, right, bottom]`.
  ///
  /// Runs in O(visibleBands * log N + K) using binary search over per-band
  /// sorted primary coordinates and prefix max-ends.
  List<int> queryVisibleNodes(
    double left,
    double top,
    double right,
    double bottom,
  ) {
    if (nodes.isEmpty ||
        left.isNaN ||
        top.isNaN ||
        right.isNaN ||
        bottom.isNaN ||
        right < left ||
        bottom < top) {
      return _kEmptyIntList;
    }
    if (left > bounds.maxX ||
        right < bounds.minX ||
        top > bounds.maxY ||
        bottom < bounds.minY) {
      return _kEmptyIntList;
    }

    final result = <int>[];
    final qCrossMin = _horizontalBands ? top : left;
    final qCrossMax = _horizontalBands ? bottom : right;
    final qPrimMin = _horizontalBands ? left : top;
    final qPrimMax = _horizontalBands ? right : bottom;

    for (var b = 0; b < _bands.length; b++) {
      final band = _bands[b];
      if (band.crossMax < qCrossMin || band.crossMin > qCrossMax) continue;

      final indices = band.nodeIndices;
      final prefixMax = band.prefixMaxPrimaryEnd;
      final count = indices.length;
      if (count == 0 || prefixMax[count - 1] < qPrimMin) continue;

      var lo = 0;
      var hi = count - 1;
      while (lo < hi) {
        final mid = (lo + hi) >>> 1;
        if (prefixMax[mid] < qPrimMin) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }

      for (var i = lo; i < count; i++) {
        final nodeIdx = indices[i];
        final node = nodes[nodeIdx];
        final primStart = _horizontalBands ? node.x : node.y;
        if (primStart > qPrimMax) break;
        final primEnd = _horizontalBands ? node.right : node.bottom;
        if (primEnd < qPrimMin) continue;
        final crossStart = _horizontalBands ? node.y : node.x;
        final crossEnd = _horizontalBands ? node.bottom : node.right;
        if (crossEnd < qCrossMin || crossStart > qCrossMax) continue;
        result.add(nodeIdx);
      }
    }
    return result;
  }

  /// Returns the key of [key]'s visible parent, or `null` if [key] is a root
  /// or not visible.
  String? parentOf(String key) {
    final idx = keyToIndex[key];
    if (idx == null) return null;
    final parentIdx = nodes[idx].parentNodeIndex;
    return parentIdx < 0 ? null : nodes[parentIdx].key;
  }

  /// Returns the key of [key]'s first visible child, or `null` if none.
  String? firstChildOf(String key) {
    final idx = keyToIndex[key];
    if (idx == null) return null;
    final children = nodes[idx].visibleChildIndices;
    return children.isEmpty ? null : nodes[children.first].key;
  }

  /// Returns the key of [key]'s previous visual sibling, or `null` if first.
  String? previousSiblingOf(String key) => _adjacentSibling(key, -1);

  /// Returns the key of [key]'s next visual sibling, or `null` if last.
  String? nextSiblingOf(String key) => _adjacentSibling(key, 1);

  String? _adjacentSibling(String key, int delta) {
    final idx = keyToIndex[key];
    if (idx == null) return null;
    final parentIdx = nodes[idx].parentNodeIndex;
    final siblings = parentIdx < 0
        ? rootIndices
        : nodes[parentIdx].visibleChildIndices;
    final pos = siblings.indexOf(idx);
    if (pos < 0) return null;
    final nextPos = pos + delta;
    if (nextPos < 0 || nextPos >= siblings.length) return null;
    return nodes[siblings[nextPos]].key;
  }

  /// Returns `true` if [candidateKey] is equal to [ancestorKey] or is a
  /// descendant of [ancestorKey] in the visible layout tree.
  bool isSameOrDescendant(String ancestorKey, String candidateKey) {
    if (ancestorKey == candidateKey) return true;
    var cur = keyToIndex[candidateKey];
    var guard = nodes.length;
    while (cur != null && cur >= 0 && guard-- > 0) {
      if (nodes[cur].key == ancestorKey) return true;
      final p = nodes[cur].parentNodeIndex;
      if (p < 0) break;
      cur = p;
    }
    return false;
  }
}

/// Pure-Dart O(N) Buchheim-Walker layout engine with compact spine and
/// assistant support.
abstract final class MzHierarchyLayoutEngine {
  /// Computes world-space positions and edges for [itemCount] domain items
  /// accessed via [itemAt].
  ///
  /// * Duplicate keys keep the first item encountered.
  /// * Orphan `parentKey` references and self-parent links are promoted to
  ///   roots.
  /// * Cycles are broken deterministically in O(N) time so every unique item
  ///   belongs to a valid rooted tree.
  /// * When [expandedKeys] is non-null, only nodes whose keys appear in
  ///   [expandedKeys] reveal their children.
  /// * Otherwise, when [collapsedKeys] is non-null, all nodes except those in
  ///   [collapsedKeys] reveal their children (deny-list expand-all mode).
  /// * When both [expandedKeys] and [collapsedKeys] are `null`, all nodes are
  ///   expanded. In all cases [MzHierarchyLayoutNode.childCount] and
  ///   [MzHierarchyLayoutNode.descendantCount] reflect the full dataset.
  /// * When [previous] is given, the callbacks are asked first, and [previous]
  ///   itself is returned if every answer is the one it was laid out from.
  ///   [keyOf] is asked only for items that [previous] did not hold.
  static MzHierarchyLayoutResult compute<T>({
    required int itemCount,
    required T Function(int index) itemAt,
    required String Function(T item) keyOf,
    required String? Function(T item) parentKeyOf,
    MzHierarchyLayoutConfig config = const MzHierarchyLayoutConfig(),
    Set<String>? expandedKeys,
    Set<String>? collapsedKeys,
    bool Function(T item)? isAssistant,
    Iterable<String> Function(T item)? secondaryParentKeysOf,
    (double width, double height) Function(T item)? sizeOf,
    MzHierarchyLayoutResult? previous,
  }) {
    bool isExpanded(String key) =>
        expandedKeys?.contains(key) ?? !(collapsedKeys?.contains(key) ?? false);

    if (previous != null &&
        previous.config == config &&
        _hasSameItems<T>(
          previous._raw,
          itemCount: itemCount,
          itemAt: itemAt,
          keyOf: keyOf,
          parentKeyOf: parentKeyOf,
          config: config,
          isAssistant: isAssistant,
          sizeOf: sizeOf,
        ) &&
        previous.nodes.every((n) => n.isExpanded == isExpanded(n.key)) &&
        _hasSameSecondaryEdges<T>(previous, itemAt, secondaryParentKeysOf)) {
      return previous;
    }
    if (itemCount <= 0) return MzHierarchyLayoutResult.empty(config);

    // 1. Deduplicate items and extract sizes/flags into flat typed arrays.
    final keyToRaw = <String, int>{};
    final raw = _extractRawNodes<T>(
      keyToRaw: keyToRaw,
      itemCount: itemCount,
      itemAt: itemAt,
      keyOf: keyOf,
      parentKeyOf: parentKeyOf,
      config: config,
      isAssistant: isAssistant,
      sizeOf: sizeOf,
    );

    // 2 & 3. Build linked-list adjacency, break cycles, and count descendants.
    final tree = _buildAdjacencyAndCounts(raw, keyToRaw);

    // 4. Filter visible nodes according to expandedKeys / collapsedKeys.
    final visible = _collectVisibleTree(
      raw: raw,
      tree: tree,
      config: config,
      isExpanded: isExpanded,
    );

    // 5. Compute depth bands and build Buchheim-Walker structural arrays.
    final bw = _buildBuchheimWalkerTree(
      raw: raw,
      tree: tree,
      visible: visible,
      config: config,
    );

    // 6. Iterative Buchheim-Walker O(M) layout (zero recursion).
    final bwPrimCenter = _runBuchheimWalker(bw, config);

    // 7. Convert BW coordinates into world (x, y) for visible nodes.
    final coords = _resolveWorldCoordinates(
      raw: raw,
      visible: visible,
      bw: bw,
      bwPrimCenter: bwPrimCenter,
      config: config,
    );

    // 8. Normalize origin to (0, 0) and apply RTL mirroring if requested.
    final bounds = _normalizeAndMirrorCoordinates(
      raw: raw,
      visible: visible,
      coords: coords,
      config: config,
    );

    // 9. Build final immutable nodes, visual sibling lists, and edges.
    final output = _buildNodesAndEdges<T>(
      keyToRaw: keyToRaw,
      raw: raw,
      tree: tree,
      visible: visible,
      coords: coords,
      config: config,
      itemAt: itemAt,
      secondaryParentKeysOf: secondaryParentKeysOf,
    );

    // 10. Build spatial bands sorted by primary coordinate for O(log N)
    //     queries.
    final horizontalBands =
        config.orientation != MzHierarchyOrientation.leftRight;
    final bands = _buildSpatialBands(
      raw: raw,
      visible: visible,
      coords: coords,
      horizontalBands: horizontalBands,
    );

    return MzHierarchyLayoutResult._(
      nodes: UnmodifiableListView<MzHierarchyLayoutNode>(output.nodes),
      keyToIndex: UnmodifiableMapView<String, int>(output.keyToIndex),
      edges: UnmodifiableListView<MzHierarchyEdge>(output.edges),
      rootIndices: UnmodifiableListView<int>(output.rootIndices),
      bounds: bounds,
      config: config,
      raw: raw,
      bands: bands,
      horizontalBands: horizontalBands,
    );
  }
}

/// What the callbacks answered for every item.
///
/// Items are addressed by their index in the caller's sequence, nodes (the
/// first item of every key) by their position in [itemIndices].
final class _RawNodeData {
  _RawNodeData(int itemCount, {bool withAssistants = false})
    : items = List<Object?>.filled(itemCount, null),
      itemKeys = List<String>.filled(itemCount, ''),
      parentKeys = List<String?>.filled(itemCount, null),
      itemIndices = Int32List(itemCount),
      widths = Float64List(itemCount),
      heights = Float64List(itemCount),
      assistantFlags = withAssistants ? Uint8List(itemCount) : null;

  final List<Object?> items;
  final List<String> itemKeys;
  final List<String?> parentKeys;
  final Int32List itemIndices;
  final Float64List widths;
  final Float64List heights;
  final Uint8List? assistantFlags;

  /// Number of nodes.
  int count = 0;

  String keyAt(int rawIdx) => itemKeys[itemIndices[rawIdx]];
}

final class _RawTreeData {
  _RawTreeData({
    required this.rawParent,
    required this.rawFirstChild,
    required this.rawNextSibling,
    required this.rawChildCount,
    required this.rawRoots,
    required this.descendantCount,
  });

  final Int32List rawParent;
  final Int32List rawFirstChild;
  final Int32List rawNextSibling;
  final Int32List rawChildCount;
  final List<int> rawRoots;
  final Int32List descendantCount;
}

final class _VisibleTreeData {
  _VisibleTreeData({
    required this.visCount,
    required this.maxRegularDepth,
    required this.anyCompactBlockPlaced,
    required this.anyAssistantPlaced,
    required this.rawToOut,
    required this.outToRaw,
    required this.outDepth,
    required this.outExpanded,
    required this.outIsAssistant,
    required this.outAssistants,
    required this.outRegularKids,
    required this.outCompactLeaves,
    required this.isPlacedAsAssistant,
    required this.isPlacedAsCompact,
  });

  final int visCount;
  final int maxRegularDepth;
  final bool anyCompactBlockPlaced;
  final bool anyAssistantPlaced;
  final Int32List rawToOut;
  final Int32List outToRaw;
  final Int32List outDepth;
  final Uint8List outExpanded;
  final Uint8List outIsAssistant;
  final List<List<int>>? outAssistants;
  final List<List<int>> outRegularKids;
  final List<List<int>>? outCompactLeaves;
  final Uint8List? isPlacedAsAssistant;
  final Uint8List? isPlacedAsCompact;
}

final class _BwTreeData {
  _BwTreeData({
    required this.nodeCount,
    required this.bwChildren,
    required this.bwParent,
    required this.bwSiblingNum,
    required this.bwPrimaryExtent,
    required this.bwCompactOwnerOut,
    required this.outToBw,
    required this.levelCrossStart,
    required this.compactBlockWidth,
    required this.compactSpineOffsetInBlock,
    required this.assistantTrunkGap,
    required this.assistantGap,
    required this.compactRowGap,
  });

  final int nodeCount;
  final List<List<int>> bwChildren;
  final Int32List bwParent;
  final Int32List bwSiblingNum;
  final Float64List bwPrimaryExtent;
  final Int32List bwCompactOwnerOut;
  final Int32List outToBw;
  final Float64List levelCrossStart;
  final Float64List? compactBlockWidth;
  final Float64List? compactSpineOffsetInBlock;
  final double assistantTrunkGap;
  final double assistantGap;
  final double compactRowGap;
}

final class _WorldCoords {
  _WorldCoords({
    required this.outX,
    required this.outY,
    required this.outCompactCol,
    required this.outCompactSpineX,
  });

  final Float64List outX;
  final Float64List outY;
  final Int32List? outCompactCol;
  final Float64List? outCompactSpineX;
}

final class _BuiltGraphOutput {
  _BuiltGraphOutput({
    required this.nodes,
    required this.keyToIndex,
    required this.edges,
    required this.rootIndices,
  });

  final List<MzHierarchyLayoutNode> nodes;
  final Map<String, int> keyToIndex;
  final List<MzHierarchyEdge> edges;
  final List<int> rootIndices;
}

(double, double) _resolvedSize<T>(
  T item,
  (double width, double height) Function(T item)? sizeOf,
  MzHierarchyLayoutConfig config,
) {
  if (sizeOf == null) return (config.defaultWidth, config.defaultHeight);
  final (w, h) = sizeOf(item);
  return (
    w.isFinite && w > 0 ? w : config.defaultWidth,
    h.isFinite && h > 0 ? h : config.defaultHeight,
  );
}

_RawNodeData _extractRawNodes<T>({
  required Map<String, int> keyToRaw,
  required int itemCount,
  required T Function(int index) itemAt,
  required String Function(T item) keyOf,
  required String? Function(T item) parentKeyOf,
  required MzHierarchyLayoutConfig config,
  required bool Function(T item)? isAssistant,
  required (double width, double height) Function(T item)? sizeOf,
}) {
  final raw = _RawNodeData(itemCount, withAssistants: isAssistant != null);
  for (var i = 0; i < itemCount; i++) {
    final item = itemAt(i);
    final key = keyOf(item);
    raw.items[i] = item;
    raw.itemKeys[i] = key;
    if (keyToRaw.containsKey(key)) continue;
    final rawIdx = raw.count++;
    keyToRaw[key] = rawIdx;
    raw.itemIndices[rawIdx] = i;
    raw.parentKeys[rawIdx] = parentKeyOf(item);
    final (w, h) = _resolvedSize(item, sizeOf, config);
    raw.widths[rawIdx] = w;
    raw.heights[rawIdx] = h;
    if (isAssistant != null && isAssistant(item)) {
      raw.assistantFlags![rawIdx] = 1;
    }
  }
  return raw;
}

/// Whether the callbacks still answer what [raw] holds.
bool _hasSameItems<T>(
  _RawNodeData raw, {
  required int itemCount,
  required T Function(int index) itemAt,
  required String Function(T item) keyOf,
  required String? Function(T item) parentKeyOf,
  required MzHierarchyLayoutConfig config,
  required bool Function(T item)? isAssistant,
  required (double width, double height) Function(T item)? sizeOf,
}) {
  if (itemCount != raw.items.length) return false;
  var rawIdx = 0;
  for (var i = 0; i < itemCount; i++) {
    final item = itemAt(i);
    if (!identical(item, raw.items[i])) {
      if (keyOf(item) != raw.itemKeys[i]) return false;
      raw.items[i] = item;
    }
    if (rawIdx == raw.count || raw.itemIndices[rawIdx] != i) continue;
    final (w, h) = _resolvedSize(item, sizeOf, config);
    final wasAssistant = (raw.assistantFlags?[rawIdx] ?? 0) != 0;
    if (parentKeyOf(item) != raw.parentKeys[rawIdx] ||
        w != raw.widths[rawIdx] ||
        h != raw.heights[rawIdx] ||
        (isAssistant?.call(item) ?? false) != wasAssistant) {
      return false;
    }
    rawIdx++;
  }
  return true;
}

/// The links that [secondaryParentKeysOf] asks for between visible [nodes].
Iterable<MzHierarchyEdge> _secondaryEdges<T>(
  List<MzHierarchyLayoutNode> nodes,
  Map<String, int> keyToIndex,
  T Function(int index) itemAt,
  Iterable<String> Function(T item)? secondaryParentKeysOf,
) sync* {
  if (secondaryParentKeysOf == null) return;
  for (var o = 0; o < nodes.length; o++) {
    final node = nodes[o];
    for (final key in secondaryParentKeysOf(itemAt(node.itemIndex))) {
      if (key == node.key || key == node.parentKey) continue;
      final from = keyToIndex[key];
      if (from == null) continue;
      yield MzHierarchyEdge(
        fromIndex: from,
        toIndex: o,
        kind: MzHierarchyEdgeKind.secondary,
      );
    }
  }
}

bool _hasSameSecondaryEdges<T>(
  MzHierarchyLayoutResult layout,
  T Function(int index) itemAt,
  Iterable<String> Function(T item)? secondaryParentKeysOf,
) {
  final drawn = layout.edges
      .where((e) => e.kind == MzHierarchyEdgeKind.secondary)
      .iterator;
  final asked = _secondaryEdges(
    layout.nodes,
    layout.keyToIndex,
    itemAt,
    secondaryParentKeysOf,
  );
  for (final edge in asked) {
    if (!drawn.moveNext() ||
        drawn.current.fromIndex != edge.fromIndex ||
        drawn.current.toIndex != edge.toIndex) {
      return false;
    }
  }
  return !drawn.moveNext();
}

_RawTreeData _buildAdjacencyAndCounts(
  _RawNodeData raw,
  Map<String, int> keyToRaw,
) {
  final n = raw.count;

  final rawParent = Int32List(n);
  final rawFirstChild = Int32List(n)..fillRange(0, n, -1);
  final rawLastChild = Int32List(n)..fillRange(0, n, -1);
  final rawNextSibling = Int32List(n)..fillRange(0, n, -1);
  final rawChildCount = Int32List(n);
  final rawRoots = <int>[];

  for (var i = 0; i < n; i++) {
    final pk = raw.parentKeys[i];
    var p = -1;
    if (pk != null && pk != raw.keyAt(i)) {
      p = keyToRaw[pk] ?? -1;
    }
    rawParent[i] = p;
    if (p < 0) {
      rawRoots.add(i);
    } else {
      final last = rawLastChild[p];
      if (last < 0) {
        rawFirstChild[p] = i;
      } else {
        rawNextSibling[last] = i;
      }
      rawLastChild[p] = i;
      rawChildCount[p]++;
    }
  }

  final visited = Uint8List(n);
  final scratchQueue = Int32List(n);
  var visitedCount = 0;

  void markSubtreeVisited(int root) {
    var head = 0;
    var tail = 0;
    scratchQueue[tail++] = root;
    visited[root] = 1;
    visitedCount++;
    while (head < tail) {
      final u = scratchQueue[head++];
      var c = rawFirstChild[u];
      while (c >= 0) {
        if (visited[c] == 0) {
          visited[c] = 1;
          visitedCount++;
          scratchQueue[tail++] = c;
        }
        c = rawNextSibling[c];
      }
    }
  }

  for (var i = 0; i < rawRoots.length; i++) {
    markSubtreeVisited(rawRoots[i]);
  }

  // Only scan for cycles if any node remained unvisited (O(1) skip).
  if (visitedCount < n) {
    final stamp = Int32List(n);
    var currentStamp = 0;
    for (var i = 0; i < n; i++) {
      if (visited[i] != 0) continue;
      currentStamp++;
      var cur = i;
      while (cur >= 0 && visited[cur] == 0 && stamp[cur] != currentStamp) {
        stamp[cur] = currentStamp;
        cur = rawParent[cur];
      }
      if (cur >= 0 && visited[cur] == 0) {
        final oldParent = rawParent[cur];
        if (oldParent >= 0) {
          var prev = -1;
          var iter = rawFirstChild[oldParent];
          while (iter >= 0) {
            if (iter == cur) {
              final next = rawNextSibling[iter];
              if (prev < 0) {
                rawFirstChild[oldParent] = next;
              } else {
                rawNextSibling[prev] = next;
              }
              if (rawLastChild[oldParent] == iter) {
                rawLastChild[oldParent] = prev;
              }
              rawNextSibling[iter] = -1;
              rawChildCount[oldParent]--;
              break;
            }
            prev = iter;
            iter = rawNextSibling[iter];
          }
        }
        rawParent[cur] = -1;
        rawRoots.add(cur);
        markSubtreeVisited(cur);
      }
    }
  }

  // Compute full descendantCount iteratively (post-order).
  final fullOrder = Int32List(n);
  var orderLen = 0;
  var sp = 0;
  for (var i = rawRoots.length - 1; i >= 0; i--) {
    scratchQueue[sp++] = rawRoots[i];
  }
  while (sp > 0) {
    final u = scratchQueue[--sp];
    fullOrder[orderLen++] = u;
    var c = rawFirstChild[u];
    while (c >= 0) {
      scratchQueue[sp++] = c;
      c = rawNextSibling[c];
    }
  }

  final descendantCount = Int32List(n);
  for (var i = orderLen - 1; i >= 0; i--) {
    final u = fullOrder[i];
    var sum = 0;
    var c = rawFirstChild[u];
    while (c >= 0) {
      sum += 1 + descendantCount[c];
      c = rawNextSibling[c];
    }
    descendantCount[u] = sum;
  }

  return _RawTreeData(
    rawParent: rawParent,
    rawFirstChild: rawFirstChild,
    rawNextSibling: rawNextSibling,
    rawChildCount: rawChildCount,
    rawRoots: rawRoots,
    descendantCount: descendantCount,
  );
}

_VisibleTreeData _collectVisibleTree({
  required _RawNodeData raw,
  required _RawTreeData tree,
  required MzHierarchyLayoutConfig config,
  required bool Function(String key) isExpanded,
}) {
  final n = raw.count;
  final assistantFlags = raw.assistantFlags;
  final rawParent = tree.rawParent;
  final rawFirstChild = tree.rawFirstChild;
  final rawNextSibling = tree.rawNextSibling;
  final rawRoots = tree.rawRoots;

  final isCompactMode = config.orientation == MzHierarchyOrientation.compact;
  final hasAnyAssistants = assistantFlags != null;

  final rawToOut = Int32List(n)..fillRange(0, n, -1);
  final outToRaw = Int32List(n);
  final outDepth = Int32List(n);
  final outExpanded = Uint8List(n);
  final outIsAssistant = Uint8List(n);
  final outAssistants = hasAnyAssistants
      ? List<List<int>>.filled(n, _kEmptyIntList)
      : null;
  final outRegularKids = List<List<int>>.filled(n, _kEmptyIntList);
  final outCompactLeaves = isCompactMode
      ? List<List<int>>.filled(n, _kEmptyIntList)
      : null;
  final isPlacedAsAssistant = hasAnyAssistants ? Uint8List(n) : null;
  final isPlacedAsCompact = isCompactMode ? Uint8List(n) : null;

  bool isNodeExpanded(int rawIdx) => isExpanded(raw.keyAt(rawIdx));

  final visStackRaw = Int32List(n);
  final visStackDepth = Int32List(n);
  var visSp = 0;
  for (var i = rawRoots.length - 1; i >= 0; i--) {
    visStackRaw[visSp] = rawRoots[i];
    visStackDepth[visSp] = 0;
    visSp++;
  }

  var visCount = 0;
  var maxRegularDepth = 0;
  var anyCompactBlockPlaced = false;
  var anyAssistantPlaced = false;

  while (visSp > 0) {
    visSp--;
    final rawIdx = visStackRaw[visSp];
    final depth = visStackDepth[visSp];
    final outIdx = visCount++;
    rawToOut[rawIdx] = outIdx;
    outToRaw[outIdx] = rawIdx;
    outDepth[outIdx] = depth;
    if (depth > maxRegularDepth) maxRegularDepth = depth;

    final expanded = isNodeExpanded(rawIdx);
    if (expanded) outExpanded[outIdx] = 1;
    if (hasAnyAssistants &&
        assistantFlags[rawIdx] != 0 &&
        rawParent[rawIdx] >= 0) {
      outIsAssistant[outIdx] = 1;
    }

    if (!expanded || rawFirstChild[rawIdx] < 0) continue;

    List<int>? assistants;
    List<int>? regulars;
    List<int>? compactLeaves;

    var c = rawFirstChild[rawIdx];
    while (c >= 0) {
      final childHasVisibleKids = rawFirstChild[c] >= 0 && isNodeExpanded(c);
      if (hasAnyAssistants && assistantFlags[c] != 0 && !childHasVisibleKids) {
        (assistants ??= <int>[]).add(c);
      } else {
        (regulars ??= <int>[]).add(c);
      }
      c = rawNextSibling[c];
    }

    if (isCompactMode &&
        regulars != null &&
        regulars.length >= config.compactThreshold) {
      List<int>? leafCandidates;
      List<int>? nonLeaves;
      for (var j = 0; j < regulars.length; j++) {
        final rc = regulars[j];
        final hasVisibleGrandkids =
            rawFirstChild[rc] >= 0 && isNodeExpanded(rc);
        if (hasVisibleGrandkids) {
          (nonLeaves ??= <int>[]).add(rc);
        } else {
          (leafCandidates ??= <int>[]).add(rc);
        }
      }
      if (leafCandidates != null &&
          leafCandidates.length >= config.compactThreshold) {
        regulars = nonLeaves;
        compactLeaves = leafCandidates;
        anyCompactBlockPlaced = true;
      }
    }

    if (assistants != null) {
      outAssistants![outIdx] = assistants;
      anyAssistantPlaced = true;
    }
    if (regulars != null) outRegularKids[outIdx] = regulars;
    if (compactLeaves != null) outCompactLeaves![outIdx] = compactLeaves;

    final nextDepth = depth + 1;
    if (compactLeaves != null) {
      for (var j = compactLeaves.length - 1; j >= 0; j--) {
        visStackRaw[visSp] = compactLeaves[j];
        visStackDepth[visSp] = nextDepth;
        visSp++;
      }
    }
    if (regulars != null) {
      for (var j = regulars.length - 1; j >= 0; j--) {
        visStackRaw[visSp] = regulars[j];
        visStackDepth[visSp] = nextDepth;
        visSp++;
      }
    }
    if (assistants != null) {
      for (var j = assistants.length - 1; j >= 0; j--) {
        visStackRaw[visSp] = assistants[j];
        visStackDepth[visSp] = nextDepth;
        visSp++;
      }
    }
  }

  if (anyAssistantPlaced) {
    for (var o = 0; o < visCount; o++) {
      final assistants = outAssistants![o];
      for (var j = 0; j < assistants.length; j++) {
        isPlacedAsAssistant![rawToOut[assistants[j]]] = 1;
      }
    }
  }
  if (anyCompactBlockPlaced) {
    for (var o = 0; o < visCount; o++) {
      final leaves = outCompactLeaves![o];
      for (var j = 0; j < leaves.length; j++) {
        isPlacedAsCompact![rawToOut[leaves[j]]] = 1;
      }
    }
  }

  return _VisibleTreeData(
    visCount: visCount,
    maxRegularDepth: maxRegularDepth,
    anyCompactBlockPlaced: anyCompactBlockPlaced,
    anyAssistantPlaced: anyAssistantPlaced,
    rawToOut: rawToOut,
    outToRaw: outToRaw,
    outDepth: outDepth,
    outExpanded: outExpanded,
    outIsAssistant: outIsAssistant,
    outAssistants: outAssistants,
    outRegularKids: outRegularKids,
    outCompactLeaves: outCompactLeaves,
    isPlacedAsAssistant: isPlacedAsAssistant,
    isPlacedAsCompact: isPlacedAsCompact,
  );
}

_BwTreeData _buildBuchheimWalkerTree({
  required _RawNodeData raw,
  required _RawTreeData tree,
  required _VisibleTreeData visible,
  required MzHierarchyLayoutConfig config,
}) {
  final isHorizontal = config.orientation == MzHierarchyOrientation.leftRight;
  final effectiveCompactCols = config.compactColumns.clamp(1, 2);
  final visCount = visible.visCount;
  final maxRegularDepth = visible.maxRegularDepth;
  final anyAssistantPlaced = visible.anyAssistantPlaced;
  final anyCompactBlockPlaced = visible.anyCompactBlockPlaced;
  final widths = raw.widths;
  final heights = raw.heights;
  final outToRaw = visible.outToRaw;
  final rawToOut = visible.rawToOut;
  final outDepth = visible.outDepth;
  final outAssistants = visible.outAssistants;
  final outRegularKids = visible.outRegularKids;
  final outCompactLeaves = visible.outCompactLeaves;
  final isPlacedAsAssistant = visible.isPlacedAsAssistant;
  final isPlacedAsCompact = visible.isPlacedAsCompact;

  final assistantTrunkGap = config.siblingSpacing * 0.75;
  final assistantGap = config.levelSpacing * 0.45;
  final compactRowGap = math.max<double>(12, config.siblingSpacing * 0.65);

  final levelMaxCross = Float64List(maxRegularDepth + 2);
  for (var o = 0; o < visCount; o++) {
    if ((isPlacedAsAssistant != null && isPlacedAsAssistant[o] != 0) ||
        (isPlacedAsCompact != null && isPlacedAsCompact[o] != 0)) {
      continue;
    }
    final rawIdx = outToRaw[o];
    final nodeCross = isHorizontal ? widths[rawIdx] : heights[rawIdx];
    var assistCross = 0.0;
    if (anyAssistantPlaced) {
      final assistants = outAssistants![o];
      if (assistants.isNotEmpty) {
        final rows = (assistants.length + 1) ~/ 2;
        var totalH = assistantGap;
        for (var r = 0; r < rows; r++) {
          final a0 = assistants[r * 2];
          var rowCross = isHorizontal ? widths[a0] : heights[a0];
          if (r * 2 + 1 < assistants.length) {
            final a1 = assistants[r * 2 + 1];
            final c1 = isHorizontal ? widths[a1] : heights[a1];
            if (c1 > rowCross) rowCross = c1;
          }
          totalH += rowCross + (r < rows - 1 ? compactRowGap : 0);
        }
        assistCross = totalH;
      }
    }
    final d = outDepth[o];
    final total = nodeCross + assistCross;
    if (total > levelMaxCross[d]) levelMaxCross[d] = total;
  }

  final defaultCross = isHorizontal
      ? config.defaultWidth
      : config.defaultHeight;
  final levelCrossStart = Float64List(maxRegularDepth + 2);
  for (var d = 1; d <= maxRegularDepth + 1; d++) {
    final prevCross = levelMaxCross[d - 1] > 0
        ? levelMaxCross[d - 1]
        : defaultCross;
    levelCrossStart[d] =
        levelCrossStart[d - 1] + prevCross + config.levelSpacing;
  }

  final compactBlockWidth = anyCompactBlockPlaced
      ? Float64List(visCount)
      : null;
  final compactBlockHeight = anyCompactBlockPlaced
      ? Float64List(visCount)
      : null;
  final compactSpineOffsetInBlock = anyCompactBlockPlaced
      ? Float64List(visCount)
      : null;

  var bwCap = visCount + 2;
  var bwChildren = List<List<int>>.filled(bwCap, _kEmptyIntList);
  bwChildren[0] = <int>[];
  var bwParent = Int32List(bwCap)..[0] = -1;
  var bwSiblingNum = Int32List(bwCap);
  var bwPrimaryExtent = Float64List(bwCap);
  var bwCompactOwnerOut = Int32List(bwCap)..fillRange(0, bwCap, -1);
  var m = 1;

  int addBwNode({
    required int parentBw,
    required double primaryExtent,
    int compactOwnerOut = -1,
  }) {
    if (m >= bwCap) {
      final nextCap = bwCap * 2;
      bwChildren = List<List<int>>.filled(nextCap, _kEmptyIntList)
        ..setRange(0, bwCap, bwChildren);
      bwParent = Int32List(nextCap)..setRange(0, bwCap, bwParent);
      bwSiblingNum = Int32List(nextCap)..setRange(0, bwCap, bwSiblingNum);
      bwPrimaryExtent = Float64List(nextCap)
        ..setRange(0, bwCap, bwPrimaryExtent);
      bwCompactOwnerOut = Int32List(nextCap)
        ..fillRange(bwCap, nextCap, -1)
        ..setRange(0, bwCap, bwCompactOwnerOut);
      bwCap = nextCap;
    }
    final id = m++;
    var siblings = bwChildren[parentBw];
    if (identical(siblings, _kEmptyIntList)) {
      siblings = <int>[];
      bwChildren[parentBw] = siblings;
    }
    bwSiblingNum[id] = siblings.length;
    siblings.add(id);
    bwParent[id] = parentBw;
    bwPrimaryExtent[id] = primaryExtent;
    bwCompactOwnerOut[id] = compactOwnerOut;
    return id;
  }

  final outToBw = Int32List(visCount)..fillRange(0, visCount, -1);
  final buildTag = Int32List(visCount * 2 + 2);
  final buildParent = Int32List(visCount * 2 + 2);
  var bSp = 0;
  for (var i = tree.rawRoots.length - 1; i >= 0; i--) {
    buildTag[bSp] = rawToOut[tree.rawRoots[i]];
    buildParent[bSp] = 0;
    bSp++;
  }

  while (bSp > 0) {
    bSp--;
    final tag = buildTag[bSp];
    final parentBw = buildParent[bSp];
    if (tag < 0) {
      final ownerOut = -tag - 1;
      final blockW = compactBlockWidth![ownerOut];
      final blockH = compactBlockHeight![ownerOut];
      final blockBw = addBwNode(
        parentBw: parentBw,
        primaryExtent: blockW,
        compactOwnerOut: ownerOut,
      );
      final ownerDepth = outDepth[ownerOut];
      final blockTop = levelCrossStart[ownerDepth + 1];
      final blockBottom = blockTop + blockH;
      var guardDepth = ownerDepth + 2;
      var guardParent = blockBw;
      while (guardDepth <= maxRegularDepth) {
        if (levelCrossStart[guardDepth] >= blockBottom) break;
        guardParent = addBwNode(parentBw: guardParent, primaryExtent: blockW);
        guardDepth++;
      }
      continue;
    }

    final o = tag;
    final rawIdx = outToRaw[o];
    var primExtent = isHorizontal ? heights[rawIdx] : widths[rawIdx];

    if (anyAssistantPlaced) {
      final assistants = outAssistants![o];
      if (assistants.isNotEmpty) {
        var maxSide = 0.0;
        for (var j = 0; j < assistants.length; j++) {
          final aRaw = assistants[j];
          final aPrim = isHorizontal ? heights[aRaw] : widths[aRaw];
          if (aPrim > maxSide) maxSide = aPrim;
        }
        final needed = 2 * (assistantTrunkGap + maxSide);
        if (needed > primExtent) primExtent = needed;
      }
    }

    final bwId = addBwNode(parentBw: parentBw, primaryExtent: primExtent);
    outToBw[o] = bwId;

    if (anyCompactBlockPlaced) {
      final compactLeaves = outCompactLeaves![o];
      if (compactLeaves.isNotEmpty) {
        final cols = math.min(effectiveCompactCols, compactLeaves.length);
        final rows = (compactLeaves.length + cols - 1) ~/ cols;
        var col0W = 0.0;
        var col1W = 0.0;
        var totalHeight = 0.0;
        for (var r = 0; r < rows; r++) {
          final idx0 = r * cols;
          final leaf0 = compactLeaves[idx0];
          if (widths[leaf0] > col0W) col0W = widths[leaf0];
          var rowH = heights[leaf0];
          if (cols == 2 && idx0 + 1 < compactLeaves.length) {
            final leaf1 = compactLeaves[idx0 + 1];
            if (widths[leaf1] > col1W) col1W = widths[leaf1];
            if (heights[leaf1] > rowH) rowH = heights[leaf1];
          }
          totalHeight += rowH + (r < rows - 1 ? compactRowGap : 0);
        }

        final double blockW;
        final double spineOffset;
        if (cols == 1) {
          final stub = math.max<double>(18, config.siblingSpacing * 0.75);
          blockW = stub + col0W;
          spineOffset = 0;
        } else {
          blockW = col0W + config.siblingSpacing + col1W;
          spineOffset = col0W + config.siblingSpacing * 0.5;
        }

        compactBlockWidth![o] = blockW;
        compactBlockHeight![o] = totalHeight;
        compactSpineOffsetInBlock![o] = spineOffset;

        buildTag[bSp] = -1 - o;
        buildParent[bSp] = bwId;
        bSp++;
      }
    }

    final regulars = outRegularKids[o];
    for (var j = regulars.length - 1; j >= 0; j--) {
      buildTag[bSp] = rawToOut[regulars[j]];
      buildParent[bSp] = bwId;
      bSp++;
    }
  }

  return _BwTreeData(
    nodeCount: m,
    bwChildren: bwChildren,
    bwParent: bwParent,
    bwSiblingNum: bwSiblingNum,
    bwPrimaryExtent: bwPrimaryExtent,
    bwCompactOwnerOut: bwCompactOwnerOut,
    outToBw: outToBw,
    levelCrossStart: levelCrossStart,
    compactBlockWidth: compactBlockWidth,
    compactSpineOffsetInBlock: compactSpineOffsetInBlock,
    assistantTrunkGap: assistantTrunkGap,
    assistantGap: assistantGap,
    compactRowGap: compactRowGap,
  );
}

Float64List _runBuchheimWalker(_BwTreeData bw, MzHierarchyLayoutConfig config) {
  final m = bw.nodeCount;
  final bwChildren = bw.bwChildren;
  final bwParent = bw.bwParent;
  final bwSiblingNum = bw.bwSiblingNum;
  final bwPrimaryExtent = bw.bwPrimaryExtent;

  final prelim = Float64List(m);
  final mod = Float64List(m);
  final shift = Float64List(m);
  final change = Float64List(m);
  final thread = Int32List(m)..fillRange(0, m, -1);
  final ancestor = Int32List(m);
  for (var i = 0; i < m; i++) {
    ancestor[i] = i;
  }

  final bwOrder = Int32List(m);
  var bwOrderLen = 0;
  final stack = Int32List(m);
  var sp = 0;
  stack[sp++] = 0;
  while (sp > 0) {
    final u = stack[--sp];
    bwOrder[bwOrderLen++] = u;
    final kids = bwChildren[u];
    for (var j = kids.length - 1; j >= 0; j--) {
      stack[sp++] = kids[j];
    }
  }

  final sibSpacing = config.siblingSpacing;
  final subSpacing = config.subtreeSpacing;

  int leftSibling(int v) {
    final p = bwParent[v];
    if (p < 0) return -1;
    final num = bwSiblingNum[v];
    return num > 0 ? bwChildren[p][num - 1] : -1;
  }

  int nextLeft(int v) {
    final kids = bwChildren[v];
    return kids.isNotEmpty ? kids[0] : thread[v];
  }

  int nextRight(int v) {
    final kids = bwChildren[v];
    return kids.isNotEmpty ? kids[kids.length - 1] : thread[v];
  }

  double distanceBetween(int leftNode, int rightNode) {
    final sep = bwParent[leftNode] == bwParent[rightNode]
        ? sibSpacing
        : subSpacing;
    return 0.5 * (bwPrimaryExtent[leftNode] + bwPrimaryExtent[rightNode]) + sep;
  }

  void moveSubtree(int wl, int wr, double shiftAmt) {
    final subtrees = bwSiblingNum[wr] - bwSiblingNum[wl];
    if (subtrees <= 0) return;
    final ratio = shiftAmt / subtrees;
    change[wr] -= ratio;
    shift[wr] += shiftAmt;
    change[wl] += ratio;
    prelim[wr] += shiftAmt;
    mod[wr] += shiftAmt;
  }

  void executeShifts(int v) {
    var shiftAcc = 0.0;
    var changeAcc = 0.0;
    final kids = bwChildren[v];
    for (var j = kids.length - 1; j >= 0; j--) {
      final w = kids[j];
      prelim[w] += shiftAcc;
      mod[w] += shiftAcc;
      changeAcc += change[w];
      shiftAcc += shift[w] + changeAcc;
    }
  }

  int apportion(int v, int defaultAncestor) {
    final w = leftSibling(v);
    if (w < 0) return defaultAncestor;

    var vir = v;
    var vor = v;
    var vil = w;
    var vol = bwChildren[bwParent[v]][0];
    var sir = mod[vir];
    var sor = mod[vor];
    var sil = mod[vil];
    var sol = mod[vol];

    while (nextRight(vil) >= 0 && nextLeft(vir) >= 0) {
      vil = nextRight(vil);
      vir = nextLeft(vir);
      vol = nextLeft(vol);
      vor = nextRight(vor);
      ancestor[vor] = v;

      final shiftAmt =
          (prelim[vil] + sil) - (prelim[vir] + sir) + distanceBetween(vil, vir);
      if (shiftAmt > 0) {
        final anc = ancestor[vil];
        final wl = bwParent[anc] == bwParent[v] ? anc : defaultAncestor;
        moveSubtree(wl, v, shiftAmt);
        sir += shiftAmt;
        sor += shiftAmt;
      }
      sil += mod[vil];
      sir += mod[vir];
      sol += mod[vol];
      sor += mod[vor];
    }

    if (nextRight(vil) >= 0 && nextRight(vor) < 0) {
      thread[vor] = nextRight(vil);
      mod[vor] += sil - sor;
    }
    if (nextLeft(vir) >= 0 && nextLeft(vol) < 0) {
      thread[vol] = nextLeft(vir);
      mod[vol] += sir - sol;
      return v;
    }
    return defaultAncestor;
  }

  // Iterative firstWalk (post-order).
  for (var i = bwOrderLen - 1; i >= 0; i--) {
    final v = bwOrder[i];
    final kids = bwChildren[v];
    if (kids.isEmpty) continue;

    var defaultAncestor = kids[0];
    for (var j = 0; j < kids.length; j++) {
      final w = kids[j];
      if (j > 0) {
        final prev = kids[j - 1];
        if (bwChildren[w].isEmpty) {
          prelim[w] = prelim[prev] + distanceBetween(prev, w);
        } else {
          final midpoint = prelim[w];
          prelim[w] = prelim[prev] + distanceBetween(prev, w);
          mod[w] = prelim[w] - midpoint;
        }
        defaultAncestor = apportion(w, defaultAncestor);
      }
    }

    executeShifts(v);
    prelim[v] = 0.5 * (prelim[kids[0]] + prelim[kids[kids.length - 1]]);
  }

  // Iterative secondWalk (pre-order): compute final primary centers.
  final bwPrimCenter = Float64List(m);
  final bwModSum = Float64List(m);
  for (var i = 0; i < bwOrderLen; i++) {
    final v = bwOrder[i];
    final p = bwParent[v];
    final inheritedMod = p < 0 ? 0.0 : bwModSum[p];
    bwPrimCenter[v] = prelim[v] + inheritedMod;
    bwModSum[v] = inheritedMod + mod[v];
  }

  return bwPrimCenter;
}

_WorldCoords _resolveWorldCoordinates({
  required _RawNodeData raw,
  required _VisibleTreeData visible,
  required _BwTreeData bw,
  required Float64List bwPrimCenter,
  required MzHierarchyLayoutConfig config,
}) {
  final isHorizontal = config.orientation == MzHierarchyOrientation.leftRight;
  final effectiveCompactCols = config.compactColumns.clamp(1, 2);
  final visCount = visible.visCount;
  final outToRaw = visible.outToRaw;
  final rawToOut = visible.rawToOut;
  final outDepth = visible.outDepth;
  final widths = raw.widths;
  final heights = raw.heights;
  final outToBw = bw.outToBw;
  final levelCrossStart = bw.levelCrossStart;

  final outX = Float64List(visCount);
  final outY = Float64List(visCount);
  final outCompactCol = visible.anyCompactBlockPlaced
      ? (Int32List(visCount)..fillRange(0, visCount, -1))
      : null;
  final outCompactSpineX = visible.anyCompactBlockPlaced
      ? (Float64List(visCount)..fillRange(0, visCount, double.nan))
      : null;

  for (var o = 0; o < visCount; o++) {
    final bwId = outToBw[o];
    if (bwId < 0) continue;
    final rawIdx = outToRaw[o];
    final primCenter = bwPrimCenter[bwId];
    final crossPos = levelCrossStart[outDepth[o]];
    if (isHorizontal) {
      outX[o] = crossPos;
      outY[o] = primCenter - heights[rawIdx] * 0.5;
    } else {
      outX[o] = primCenter - widths[rawIdx] * 0.5;
      outY[o] = crossPos;
    }
  }

  if (visible.anyAssistantPlaced) {
    final outAssistants = visible.outAssistants!;
    for (var o = 0; o < visCount; o++) {
      final assistants = outAssistants[o];
      if (assistants.isEmpty) continue;
      final pRaw = outToRaw[o];
      final pCenterX = outX[o] + widths[pRaw] * 0.5;
      final pCenterY = outY[o] + heights[pRaw] * 0.5;
      var cursorCross = isHorizontal
          ? outX[o] + widths[pRaw] + bw.assistantGap
          : outY[o] + heights[pRaw] + bw.assistantGap;

      final rows = (assistants.length + 1) ~/ 2;
      for (var r = 0; r < rows; r++) {
        final a0Raw = assistants[r * 2];
        final a0Out = rawToOut[a0Raw];
        var rowCross = isHorizontal ? widths[a0Raw] : heights[a0Raw];

        if (isHorizontal) {
          outX[a0Out] = cursorCross;
          outY[a0Out] = pCenterY + bw.assistantTrunkGap;
        } else {
          outX[a0Out] = pCenterX + bw.assistantTrunkGap;
          outY[a0Out] = cursorCross;
        }

        if (r * 2 + 1 < assistants.length) {
          final a1Raw = assistants[r * 2 + 1];
          final a1Out = rawToOut[a1Raw];
          final c1 = isHorizontal ? widths[a1Raw] : heights[a1Raw];
          if (c1 > rowCross) rowCross = c1;

          if (isHorizontal) {
            outX[a1Out] = cursorCross;
            outY[a1Out] = pCenterY - bw.assistantTrunkGap - heights[a1Raw];
          } else {
            outX[a1Out] = pCenterX - bw.assistantTrunkGap - widths[a1Raw];
            outY[a1Out] = cursorCross;
          }
        }
        cursorCross += rowCross + bw.compactRowGap;
      }
    }
  }

  if (visible.anyCompactBlockPlaced) {
    final compactBlockCenter = Float64List(visCount)
      ..fillRange(0, visCount, double.nan);
    for (var b = 1; b < bw.nodeCount; b++) {
      final ownerOut = bw.bwCompactOwnerOut[b];
      if (ownerOut >= 0) {
        compactBlockCenter[ownerOut] = bwPrimCenter[b];
      }
    }

    final sibSpacing = config.siblingSpacing;
    final outCompactLeaves = visible.outCompactLeaves!;
    for (var o = 0; o < visCount; o++) {
      final leaves = outCompactLeaves[o];
      if (leaves.isEmpty) continue;
      final blockCenter = compactBlockCenter[o];
      final blockW = bw.compactBlockWidth![o];
      final blockLeft = blockCenter - blockW * 0.5;
      final spineX = blockLeft + bw.compactSpineOffsetInBlock![o];
      final cols = math.min(effectiveCompactCols, leaves.length);
      final rows = (leaves.length + cols - 1) ~/ cols;

      var curY = levelCrossStart[outDepth[o] + 1];
      for (var r = 0; r < rows; r++) {
        if (cols == 1) {
          final stub = math.max<double>(18, sibSpacing * 0.75);
          final leafRaw = leaves[r];
          final leafOut = rawToOut[leafRaw];
          outX[leafOut] = spineX + stub;
          outY[leafOut] = curY;
          outCompactCol![leafOut] = 0;
          outCompactSpineX![leafOut] = spineX;
          curY += heights[leafRaw] + bw.compactRowGap;
        } else {
          final leftIdx = r * 2;
          final leftRaw = leaves[leftIdx];
          final leftOut = rawToOut[leftRaw];
          var rowH = heights[leftRaw];
          final hasRight = leftIdx + 1 < leaves.length;
          if (hasRight) {
            final rH = heights[leaves[leftIdx + 1]];
            if (rH > rowH) rowH = rH;
          }
          outX[leftOut] = spineX - sibSpacing * 0.5 - widths[leftRaw];
          outY[leftOut] = curY + (rowH - heights[leftRaw]) * 0.5;
          outCompactCol![leftOut] = 0;
          outCompactSpineX![leftOut] = spineX;

          if (hasRight) {
            final rightRaw = leaves[leftIdx + 1];
            final rightOut = rawToOut[rightRaw];
            outX[rightOut] = spineX + sibSpacing * 0.5;
            outY[rightOut] = curY + (rowH - heights[rightRaw]) * 0.5;
            outCompactCol[rightOut] = 1;
            outCompactSpineX[rightOut] = spineX;
          }
          curY += rowH + bw.compactRowGap;
        }
      }
    }
  }

  return _WorldCoords(
    outX: outX,
    outY: outY,
    outCompactCol: outCompactCol,
    outCompactSpineX: outCompactSpineX,
  );
}

MzHierarchyBounds _normalizeAndMirrorCoordinates({
  required _RawNodeData raw,
  required _VisibleTreeData visible,
  required _WorldCoords coords,
  required MzHierarchyLayoutConfig config,
}) {
  final visCount = visible.visCount;
  final outToRaw = visible.outToRaw;
  final widths = raw.widths;
  final heights = raw.heights;
  final outX = coords.outX;
  final outY = coords.outY;
  final outCompactSpineX = coords.outCompactSpineX;

  var minX = double.infinity;
  var minY = double.infinity;
  var maxX = double.negativeInfinity;
  var maxY = double.negativeInfinity;
  for (var o = 0; o < visCount; o++) {
    final rawIdx = outToRaw[o];
    final x0 = outX[o];
    final y0 = outY[o];
    final x1 = x0 + widths[rawIdx];
    final y1 = y0 + heights[rawIdx];
    if (x0 < minX) minX = x0;
    if (y0 < minY) minY = y0;
    if (x1 > maxX) maxX = x1;
    if (y1 > maxY) maxY = y1;
  }

  final totalW = maxX - minX;
  if (config.rtl) {
    for (var o = 0; o < visCount; o++) {
      final rawIdx = outToRaw[o];
      final shiftedX = outX[o] - minX;
      outX[o] = totalW - (shiftedX + widths[rawIdx]);
      outY[o] -= minY;
      if (outCompactSpineX != null && !outCompactSpineX[o].isNaN) {
        outCompactSpineX[o] = totalW - (outCompactSpineX[o] - minX);
      }
    }
  } else if (minX != 0 || minY != 0) {
    for (var o = 0; o < visCount; o++) {
      outX[o] -= minX;
      outY[o] -= minY;
      if (outCompactSpineX != null && !outCompactSpineX[o].isNaN) {
        outCompactSpineX[o] -= minX;
      }
    }
  }

  return MzHierarchyBounds(minX: 0, minY: 0, maxX: totalW, maxY: maxY - minY);
}

_BuiltGraphOutput _buildNodesAndEdges<T>({
  required Map<String, int> keyToRaw,
  required _RawNodeData raw,
  required _RawTreeData tree,
  required _VisibleTreeData visible,
  required _WorldCoords coords,
  required MzHierarchyLayoutConfig config,
  required T Function(int index) itemAt,
  required Iterable<String> Function(T item)? secondaryParentKeysOf,
}) {
  final isHorizontal = config.orientation == MzHierarchyOrientation.leftRight;
  final visCount = visible.visCount;
  final rawToOut = visible.rawToOut;
  final outToRaw = visible.outToRaw;
  final outX = coords.outX;
  final outY = coords.outY;
  final outCompactCol = coords.outCompactCol;
  final outCompactSpineX = coords.outCompactSpineX;

  final visibleChildrenOf = List<List<int>>.filled(visCount, _kEmptyIntList);
  final rootIndices = <int>[];
  for (var i = 0; i < tree.rawRoots.length; i++) {
    final outIdx = rawToOut[tree.rawRoots[i]];
    if (outIdx >= 0) rootIndices.add(outIdx);
  }

  int compareVisual(int a, int b) {
    if (isHorizontal) {
      final dy = outY[a].compareTo(outY[b]);
      return dy != 0 ? dy : outX[a].compareTo(outX[b]);
    }
    final dx = outX[a].compareTo(outX[b]);
    return dx != 0 ? dx : outY[a].compareTo(outY[b]);
  }

  if (rootIndices.length > 1) {
    rootIndices.sort(compareVisual);
  }

  final edges = <MzHierarchyEdge>[];
  for (var o = 0; o < visCount; o++) {
    final assistants = visible.anyAssistantPlaced
        ? visible.outAssistants![o]
        : _kEmptyIntList;
    final regulars = visible.outRegularKids[o];
    final leaves = visible.anyCompactBlockPlaced
        ? visible.outCompactLeaves![o]
        : _kEmptyIntList;
    final totalKids = assistants.length + regulars.length + leaves.length;
    if (totalKids == 0) continue;

    final kids = Int32List(totalKids);
    var k = 0;
    for (var j = 0; j < assistants.length; j++) {
      final aOut = rawToOut[assistants[j]];
      kids[k++] = aOut;
      edges.add(
        MzHierarchyEdge(
          fromIndex: o,
          toIndex: aOut,
          kind: MzHierarchyEdgeKind.assistant,
        ),
      );
    }
    for (var j = 0; j < regulars.length; j++) {
      final rOut = rawToOut[regulars[j]];
      kids[k++] = rOut;
      edges.add(
        MzHierarchyEdge(
          fromIndex: o,
          toIndex: rOut,
          kind: MzHierarchyEdgeKind.primary,
        ),
      );
    }
    for (var j = 0; j < leaves.length; j++) {
      final cOut = rawToOut[leaves[j]];
      kids[k++] = cOut;
      edges.add(
        MzHierarchyEdge(
          fromIndex: o,
          toIndex: cOut,
          kind: MzHierarchyEdgeKind.compactSpine,
          spineX: outCompactSpineX![cOut],
        ),
      );
    }

    if (totalKids > 1) {
      var sorted = true;
      for (var j = 1; j < totalKids; j++) {
        if (compareVisual(kids[j - 1], kids[j]) > 0) {
          sorted = false;
          break;
        }
      }
      if (!sorted) kids.sort(compareVisual);
    }
    visibleChildrenOf[o] = UnmodifiableListView<int>(kids);
  }

  final keyToIndex = visCount == raw.count ? keyToRaw : <String, int>{};

  final nodes = List<MzHierarchyLayoutNode>.generate(visCount, (o) {
    final rawIdx = outToRaw[o];
    final key = raw.keyAt(rawIdx);
    keyToIndex[key] = o;
    final pRaw = tree.rawParent[rawIdx];
    final pOut = pRaw < 0 ? -1 : rawToOut[pRaw];
    return MzHierarchyLayoutNode(
      key: key,
      parentKey: pRaw < 0 ? null : raw.keyAt(pRaw),
      itemIndex: raw.itemIndices[rawIdx],
      depth: visible.outDepth[o],
      x: outX[o],
      y: outY[o],
      width: raw.widths[rawIdx],
      height: raw.heights[rawIdx],
      isAssistant: visible.outIsAssistant[o] != 0,
      isCompactChild:
          visible.isPlacedAsCompact != null &&
          visible.isPlacedAsCompact![o] != 0,
      compactColumn: outCompactCol != null ? outCompactCol[o] : -1,
      compactSpineX: outCompactSpineX != null
          ? outCompactSpineX[o]
          : double.nan,
      childCount: tree.rawChildCount[rawIdx],
      descendantCount: tree.descendantCount[rawIdx],
      isExpanded: visible.outExpanded[o] != 0,
      parentNodeIndex: pOut,
      visibleChildIndices: visibleChildrenOf[o],
    );
  }, growable: false);

  edges.addAll(
    _secondaryEdges(nodes, keyToIndex, itemAt, secondaryParentKeysOf),
  );

  return _BuiltGraphOutput(
    nodes: nodes,
    keyToIndex: keyToIndex,
    edges: edges,
    rootIndices: rootIndices,
  );
}

List<_SpatialBand> _buildSpatialBands({
  required _RawNodeData raw,
  required _VisibleTreeData visible,
  required _WorldCoords coords,
  required bool horizontalBands,
}) {
  final visCount = visible.visCount;
  final outToRaw = visible.outToRaw;
  final outX = coords.outX;
  final outY = coords.outY;
  final widths = raw.widths;
  final heights = raw.heights;

  _SpatialBand finalizeBand(Int32List indices) {
    final len = indices.length;
    if (len > 1) {
      var sorted = true;
      var prevP = horizontalBands ? outX[indices[0]] : outY[indices[0]];
      for (var i = 1; i < len; i++) {
        final curP = horizontalBands ? outX[indices[i]] : outY[indices[i]];
        if (curP < prevP) {
          sorted = false;
          break;
        }
        prevP = curP;
      }
      if (!sorted) {
        indices.sort((a, idxB) {
          final pa = horizontalBands ? outX[a] : outY[a];
          final pb = horizontalBands ? outX[idxB] : outY[idxB];
          return pa.compareTo(pb);
        });
      }
    }

    final prefixMax = Float64List(len);
    var crossMin = double.infinity;
    var crossMax = double.negativeInfinity;
    var runningMaxEnd = double.negativeInfinity;
    for (var i = 0; i < len; i++) {
      final nodeIdx = indices[i];
      final rawIdx = outToRaw[nodeIdx];
      final cStart = horizontalBands ? outY[nodeIdx] : outX[nodeIdx];
      final cExtent = horizontalBands ? heights[rawIdx] : widths[rawIdx];
      final cEnd = cStart + cExtent;
      if (cStart < crossMin) crossMin = cStart;
      if (cEnd > crossMax) crossMax = cEnd;
      final pEnd = horizontalBands
          ? outX[nodeIdx] + widths[rawIdx]
          : outY[nodeIdx] + heights[rawIdx];
      if (pEnd > runningMaxEnd) runningMaxEnd = pEnd;
      prefixMax[i] = runningMaxEnd;
    }
    return _SpatialBand(
      crossMin: crossMin,
      crossMax: crossMax,
      nodeIndices: indices,
      prefixMaxPrimaryEnd: prefixMax,
    );
  }

  final bands = <_SpatialBand>[];
  if (!visible.anyAssistantPlaced && !visible.anyCompactBlockPlaced) {
    final bandCount = visible.maxRegularDepth + 1;
    final counts = Int32List(bandCount);
    for (var o = 0; o < visCount; o++) {
      counts[visible.outDepth[o]]++;
    }
    final bucketIndices = List<Int32List>.generate(
      bandCount,
      (d) => Int32List(counts[d]),
      growable: false,
    );
    final writeCursor = Int32List(bandCount);
    for (var o = 0; o < visCount; o++) {
      final d = visible.outDepth[o];
      bucketIndices[d][writeCursor[d]++] = o;
    }
    for (var d = 0; d < bandCount; d++) {
      if (bucketIndices[d].isEmpty) continue;
      bands.add(finalizeBand(bucketIndices[d]));
    }
    return bands;
  }

  final bandMap = <int, List<int>>{};
  for (var o = 0; o < visCount; o++) {
    final cross = horizontalBands ? outY[o] : outX[o];
    final bucket = (cross * 4).round();
    (bandMap[bucket] ??= <int>[]).add(o);
  }
  final sortedBuckets = bandMap.keys.toList()..sort();
  for (var b = 0; b < sortedBuckets.length; b++) {
    final list = bandMap[sortedBuckets[b]]!;
    final indices = Int32List(list.length);
    for (var i = 0; i < list.length; i++) {
      indices[i] = list[i];
    }
    bands.add(finalizeBand(indices));
  }
  return bands;
}
