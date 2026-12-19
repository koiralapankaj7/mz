/// @docImport 'package:flutter/rendering.dart';
/// @docImport 'package:mz_slivers/src/layout/mz_sliver_layout.dart';
/// @docImport 'package:mz_slivers/src/widgets/mount_pacing.dart';
/// @docImport 'package:mz_slivers/src/widgets/row_keeper.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';
import 'package:mz_slivers/src/widgets/tree_guides.dart';

/// Supplies items, kinds, declared extents, and section boundaries to an
/// [MzSliver].
///
/// Serves the same role as Flutter's [SliverChildDelegate], while also
/// exposing each item's [MzSliverItemKind], optional declared extent, and
/// enclosing section boundaries before widgets are built.
///
/// An item's identity is the [Key] of the widget returned by [build], or its
/// index when unkeyed. When items move, [findIndexByKey] maps a key to its new
/// index so mounted elements preserve state and measured extents follow the
/// item.
///
/// [MzSliverChildBuilderDelegate] (used by [MzSliver.builder]) suits large or
/// computed lists, [MzSliverChildListDelegate] (used by [MzSliver.list]) suits
/// small declarative widget lists, and custom data sources can extend this
/// class directly.
///
/// See also:
///
/// * [MzSliverChildBuilderDelegate], which builds items lazily via callbacks.
/// * [MzSliverChildListDelegate], which flattens an explicit list of widgets
///   and [MzSliverGroup]s.
/// * [MzSliver], the sliver widget driven by this delegate.
abstract class MzSliverChildDelegate {
  /// Creates an [MzSliverChildDelegate] for const subclasses.
  const MzSliverChildDelegate();

  /// The total number of items supplied by this delegate.
  ///
  /// Mirrors [SliverChildBuilderDelegate.childCount] and is read to size the
  /// scroll extent and locate off-screen pinned headers.
  int get childCount;

  /// Builds the widget for the item at [index].
  ///
  /// Called lazily for items inside and near the viewport. Assigning a stable
  /// [Key] (such as a [ValueKey]) preserves element state when items reorder.
  /// Under [MzSliverItemReuse], a pooled row whose content key changes mounts
  /// new content via [Widget.canUpdate], whereas unkeyed content updates in
  /// place.
  Widget build(BuildContext context, int index);

  /// Returns the [MzSliverItemKind] of the item at [index].
  ///
  /// Defaults to [MzSliverItemKind.item]. Called lazily as items enter view
  /// and while resolving enclosing section starts (see [sectionOf]), so
  /// implementations should be inexpensive.
  MzSliverItemKind kindOf(int index) => MzSliverItemKind.item;

  /// Returns the declared main-axis extent of the item at [index], or `null`
  /// to measure the child dynamically.
  ///
  /// Defaults to `null`. In list and masonry layouts, items, headers, and
  /// footers are laid out at this exact extent (similar to
  /// [SliverVariedExtentList]). In grid layouts, the grid delegate sizes
  /// regular cells while full-width headers and footers honor this extent.
  double? extentOf(int index) => null;

  /// Returns the index of the section header enclosing the item at [index],
  /// `-1` when outside every section, or `null` when unknown.
  ///
  /// For a header, returns the enclosing parent section header; for a footer,
  /// returns the section header it closes. Defaults to `null`.
  ///
  /// When non-null, jumping into the middle of a large section reads only the
  /// visible items and their ancestor headers rather than scanning backward
  /// to the outermost section start. Implementations should answer
  /// consistently for every index or return `null` for all indices.
  int? sectionOf(int index) => null;

  /// Returns the index of the footer closing the section that contains
  /// [index], `-1` when that section has no footer or [index] is outside every
  /// section, or `null` when unknown.
  ///
  /// For a header, returns the footer closing its enclosing parent section;
  /// for a footer, returns its own index. Defaults to `null`.
  ///
  /// Only needed alongside pinned footers (`MzSliverItemKind.footer(pinned:
  /// true)`): supplying both [sectionOf] and [sectionEndOf] avoids an eager
  /// full-list scan to locate pinned footers.
  int? sectionEndOf(int index) => null;

  /// The callback that resolves a child widget's [Key] to its current index,
  /// or `null` if key lookups are unsupported.
  ///
  /// Mirrors [SliverChildBuilderDelegate.findChildIndexCallback]. Defaults to
  /// `null`, in which case items keep their index across updates. Called at
  /// most once per mounted or parked keyed item after a data change so state
  /// and measured extents follow moved items.
  ChildIndexGetter? get findChildIndexCallback => null;

  /// Returns the index of the item whose built widget has [key], or `null` if
  /// not found or if [findChildIndexCallback] is `null`.
  ///
  /// Mirrors [SliverChildDelegate.findIndexByKey]. Subclasses should override
  /// [findChildIndexCallback] rather than this method.
  int? findIndexByKey(Key key) => findChildIndexCallback?.call(key);

  /// Returns the content revision token for the item at [index], or `null`
  /// when revision-based rebuild skipping is disabled.
  ///
  /// Defaults to `null`. When a new delegate replaces the previous one, an
  /// item whose revision is non-`null` and `==` to the revision it last built
  /// with reuses its previous widget subtree without rebuilding (inherited
  /// widget dependencies still trigger rebuilds).
  Object? revisionOf(int index) => null;

  /// Returns optional tree or conversation-thread metadata for the item at
  /// [index] used to paint [MzSliver.treeGuides].
  ///
  /// Defaults to `null`.
  MzTreeItemInfo? treeInfoOf(int index) => null;

  /// An optional token promising that item structure has not changed between
  /// delegates.
  ///
  /// Defaults to `null`. A non-`null` token `==` to the previous delegate's
  /// [dataVersion] promises that item count, kinds, declared extents, and
  /// order remain unchanged so parent rebuilds touch only visible items. See
  /// [structureChanged].
  Object? get dataVersion => null;

  /// Returns whether item structure (count, kinds, declared extents, or order)
  /// may differ from [oldDelegate].
  ///
  /// Combines the roles of [SliverChildDelegate.shouldRebuild] and
  /// [SliverGridDelegate.shouldRelayout]. When `true`, cached kinds and
  /// extents are discarded, mounted keyed items are re-indexed via
  /// [findIndexByKey], and layout runs again. When `false`, only mounted items
  /// (whose [revisionOf] differs) rebuild.
  ///
  /// Evaluated by the first matching rule:
  ///
  /// 1. Identical delegate instance: `false`.
  /// 2. Different [childCount] or [runtimeType]: `true`.
  /// 3. `null` [dataVersion] or a [dataVersion] not `==` to
  ///    `oldDelegate.dataVersion`: `true`.
  /// 4. Otherwise `false` in this base implementation (subclasses may refine).
  bool structureChanged(covariant MzSliverChildDelegate oldDelegate) =>
      !identical(this, oldDelegate) &&
      (childCount != oldDelegate.childCount ||
          runtimeType != oldDelegate.runtimeType ||
          dataVersion == null ||
          dataVersion != oldDelegate.dataVersion);

  /// The uniform declared main-axis extent for every plain item
  /// ([MzSliverItemKind.item]), or `null` when extents vary or are measured.
  ///
  /// Defaults to `null`. Headers and footers continue to measure dynamically
  /// unless [extentOf] declares their extent. Mirrors [ListView.itemExtent].
  double? get itemExtent => null;

  /// Whether every item is a plain item ([MzSliverItemKind.item]) sharing
  /// [itemExtent] (or measured dynamically when [itemExtent] is `null`).
  ///
  /// Defaults to `false`. When `true`, the sliver skips calling [kindOf] and
  /// [extentOf] entirely regardless of [childCount].
  bool get uniformItems => false;

  /// Whether [sectionOf] and [sectionEndOf] provide lazy per-item section
  /// boundaries.
  ///
  /// Defaults to `false`, causing the sliver to scan kinds once upfront when
  /// structure changes. When `true`, section boundaries are read lazily only
  /// for visible items and their ancestor headers.
  bool get tellsSections => false;

  @override
  String toString() =>
      '${describeIdentity(this)}(childCount: $childCount'
      '${dataVersion == null ? '' : ', dataVersion: $dataVersion'})';
}

/// Signature for [MzSliverChildBuilderDelegate.itemKindBuilder], returning the
/// [MzSliverItemKind] of the item at [index].
typedef MzItemKindBuilder = MzSliverItemKind Function(int index);

/// Signature for [MzSliverChildBuilderDelegate.itemExtentBuilder], returning
/// the declared main-axis extent of item [index], or `null` to measure it.
///
/// Unlike Flutter's [ItemExtentBuilder], this callback does not receive
/// [SliverLayoutDimensions] because declared extents are cached when items are
/// indexed rather than recomputed per layout pass.
typedef MzItemExtentBuilder = double? Function(int index);

/// A delegate that builds items on demand via callbacks, analogous to
/// [SliverChildBuilderDelegate].
///
/// Constructed automatically by [MzSliver.builder].
///
/// ```dart
/// final delegate = MzSliverChildBuilderDelegate(
///   childCount: items.length,
///   itemExtent: 48,
///   dataVersion: items,
///   builder: (context, index) => Text(items[index]),
/// );
/// ```
///
/// See also:
///
/// * [MzSliver.builder], the convenience constructor that creates this
///   delegate.
/// * [MzSliverChildListDelegate], for small explicit widget lists.
class MzSliverChildBuilderDelegate extends MzSliverChildDelegate {
  /// Creates an [MzSliverChildBuilderDelegate] over [childCount] items built
  /// by [builder].
  ///
  /// [childCount] must be non-negative. At most one of [itemExtent] and
  /// [itemExtentBuilder] may be non-`null`, and [itemExtent] (when non-`null`)
  /// must be finite and non-negative.
  const MzSliverChildBuilderDelegate({
    required this.builder,
    required this.childCount,
    this.itemKindBuilder,
    this.itemExtent,
    this.itemExtentBuilder,
    this.itemSectionBuilder,
    this.itemSectionEndBuilder,
    this.findChildIndexCallback,
    this.revisionBuilder,
    this.treeInfoBuilder,
    this.dataVersion,
  }) : assert(childCount >= 0, 'childCount must be >= 0'),
       assert(
         itemExtent == null || itemExtentBuilder == null,
         'Cannot provide both itemExtent and itemExtentBuilder: give one '
         'extent for every item or a builder.',
       ),
       assert(
         itemExtent == null ||
             (itemExtent >= 0 && itemExtent < double.infinity),
         'itemExtent must be null or a finite value >= 0',
       );

  /// The callback that builds the widget for each item index.
  ///
  /// Assigning a stable [Key] to returned widgets preserves state when items
  /// move.
  final IndexedWidgetBuilder builder;

  @override
  final int childCount;

  /// The callback returning the [MzSliverItemKind] for each index, or `null`
  /// when every item is a plain [MzSliverItemKind.item].
  final MzItemKindBuilder? itemKindBuilder;

  @override
  final double? itemExtent;

  /// The callback returning the declared main-axis extent for each index, or
  /// `null` to measure items (or use [itemExtent]).
  ///
  /// Must be `null` when [itemExtent] is non-`null`. Returning a non-`null`
  /// value must yield a finite, non-negative extent.
  final MzItemExtentBuilder? itemExtentBuilder;

  /// The callback returning the enclosing section header index for each item;
  /// see [sectionOf].
  final int? Function(int index)? itemSectionBuilder;

  /// The callback returning the closing section footer index for each item;
  /// see [sectionEndOf].
  final int? Function(int index)? itemSectionEndBuilder;

  @override
  final ChildIndexGetter? findChildIndexCallback;

  /// The callback returning the content revision token for each item; see
  /// [revisionOf].
  final Object? Function(int index)? revisionBuilder;

  /// The callback returning optional tree or conversation-thread metadata for
  /// [MzSliver.treeGuides].
  final MzTreeItemInfoBuilder? treeInfoBuilder;

  @override
  final Object? dataVersion;

  @override
  Widget build(BuildContext context, int index) => builder(context, index);

  @override
  MzSliverItemKind kindOf(int index) =>
      itemKindBuilder?.call(index) ?? MzSliverItemKind.item;

  @override
  double? extentOf(int index) {
    if (itemExtentBuilder case final builder?) {
      final extent = builder(index);
      assert(
        extent == null || (extent >= 0 && extent.isFinite),
        'itemExtentBuilder($index) returned $extent; '
        'must be null, finite, and >= 0',
      );
      return extent;
    }
    return itemExtent != null && kindOf(index).isItem ? itemExtent : null;
  }

  /// Returns the [itemSectionBuilder] result, or `-1` when both
  /// [itemSectionBuilder] and [itemKindBuilder] are `null` (because every item
  /// is a top-level plain item).
  @override
  int? sectionOf(int index) =>
      itemSectionBuilder?.call(index) ?? (itemKindBuilder == null ? -1 : null);

  /// Whether [itemSectionBuilder] is non-`null`.
  @override
  bool get tellsSections => itemSectionBuilder != null;

  /// Returns the [itemSectionEndBuilder] result, or `-1` when both
  /// [itemSectionEndBuilder] and [itemKindBuilder] are `null`.
  @override
  int? sectionEndOf(int index) =>
      itemSectionEndBuilder?.call(index) ??
      (itemKindBuilder == null ? -1 : null);

  /// Whether both [itemKindBuilder] and [itemExtentBuilder] are `null`.
  @override
  bool get uniformItems => itemKindBuilder == null && itemExtentBuilder == null;

  @override
  Object? revisionOf(int index) => revisionBuilder?.call(index);

  @override
  MzTreeItemInfo? treeInfoOf(int index) => treeInfoBuilder?.call(index);

  /// Returns whether structure changed under rules 1–3 of
  /// [MzSliverChildDelegate.structureChanged] or because [itemExtent],
  /// [itemKindBuilder] presence, or [itemExtentBuilder] presence changed.
  ///
  /// New builder closures created during `build` under an unchanged
  /// [dataVersion] do not trigger a structural rebuild; bumping [dataVersion]
  /// signals a structural change. A new [itemExtentBuilder] that reports a
  /// different extent for any mounted item is still detected automatically.
  @override
  bool structureChanged(covariant MzSliverChildDelegate oldDelegate) {
    if (super.structureChanged(oldDelegate)) return true;
    if (identical(this, oldDelegate) ||
        oldDelegate is! MzSliverChildBuilderDelegate) {
      return false;
    }
    return itemExtent != oldDelegate.itemExtent ||
        (itemKindBuilder == null) != (oldDelegate.itemKindBuilder == null) ||
        (itemExtentBuilder == null) !=
            (oldDelegate.itemExtentBuilder == null) ||
        (itemSectionBuilder == null) !=
            (oldDelegate.itemSectionBuilder == null) ||
        (itemSectionEndBuilder == null) !=
            (oldDelegate.itemSectionEndBuilder == null);
  }
}

/// A delegate backed by an explicit list of widgets, analogous to
/// [SliverChildListDelegate].
///
/// Constructed automatically by [MzSliver.list]. [children] may include
/// [MzSliverHeader], [MzSliverFooter], and nested [MzSliverGroup] widgets
/// alongside plain items; groups are flattened once during construction into
/// indexed rows with their corresponding [MzSliverItemKind] levels.
///
/// See also:
///
/// * [MzSliver.list], the convenience constructor that creates this delegate.
/// * [MzSliverGroup], [MzSliverHeader], and [MzSliverFooter], the declarative
///   section widgets flattened by this delegate.
class MzSliverChildListDelegate extends MzSliverChildDelegate {
  /// Creates an [MzSliverChildListDelegate] flattening [children].
  ///
  /// Mutating [children] in place is unsupported; supplying a new list instance
  /// notifies the sliver of structural updates (matching
  /// [SliverChildListDelegate]).
  MzSliverChildListDelegate(this.children) {
    _flatten(children, 0);
  }

  /// The unflattened input widget list passed to this delegate.
  final List<Widget> children;

  final List<Widget> _rows = <Widget>[];
  final List<MzSliverItemKind> _kinds = <MzSliverItemKind>[];
  Map<Key, int>? _keyToIndex;

  void _flatten(List<Widget> widgets, int depth) {
    var afterGroup = false;
    for (final widget in widgets) {
      switch (widget) {
        case MzSliverGroup(:final header, :final footer, :final children):
          _add(
            header,
            MzSliverItemKind.header(level: depth, pinned: header.pinned),
          );
          _flatten(children, depth + 1);
          if (footer != null) {
            _add(
              footer,
              MzSliverItemKind.footer(level: depth, pinned: footer.pinned),
            );
          }
          afterGroup = true;
        case MzSliverHeader(:final pinned):
          _add(widget, MzSliverItemKind.header(level: depth, pinned: pinned));
          afterGroup = false;
        case MzSliverFooter(:final pinned):
          _add(widget, MzSliverItemKind.footer(level: depth, pinned: pinned));
        default:
          // A child after a nested group belongs to this group again.
          _add(
            widget,
            afterGroup ? MzSliverItemKind.itemAt(depth) : MzSliverItemKind.item,
          );
      }
    }
  }

  void _add(Widget widget, MzSliverItemKind kind) {
    _rows.add(widget);
    _kinds.add(kind);
  }

  // Compiled section boundaries and section footers, initialized lazily.
  late final MzSliverIndex _sections = MzSliverIndex.compileKinds(
    itemCount: _kinds.length,
    kindAt: kindOf,
  );
  late final Map<int, int> _footerOf = {
    for (var i = 0; i < _kinds.length; i++)
      if (_kinds[i].isFooter && sectionOf(i) >= 0) sectionOf(i): i,
  };

  @override
  int get childCount => _rows.length;

  @override
  Widget build(BuildContext context, int index) => _rows[index];

  @override
  MzSliverItemKind kindOf(int index) => _kinds[index];

  @override
  int sectionOf(int index) => _sections.sectionParentAt(index);

  @override
  int sectionEndOf(int index) =>
      _kinds[index].isFooter ? index : (_footerOf[sectionOf(index)] ?? -1);

  @override
  ChildIndexGetter get findChildIndexCallback => _indexOfKey;

  // Lazy key-to-index map matching SliverChildListDelegate's lookup.
  int? _indexOfKey(Key key) {
    final map = _keyToIndex ??= {
      for (var i = 0; i < _rows.length; i++)
        if (_rows[i].key case final rowKey?) rowKey: i,
    };
    return map[key];
  }

  @override
  Object? get dataVersion => children;
}
