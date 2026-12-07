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

/// Supplies the items of an `MzSliver`, like Flutter's
/// [SliverChildDelegate]: how many there are, what each builds, and each
/// item's [MzSliverItemKind], declared extent and section start, read as
/// the list shows the item (before it builds it), never for every item.
///
/// An item's identity is the key of the widget [build] returns, or its index
/// when it has none (Flutter's rule). When items move, [findIndexByKey]
/// says where a key went, so a mounted item keeps its element and state and
/// a measured item keeps its height.
///
/// Use [MzSliverChildBuilderDelegate] (`MzSliver.builder`) for big or
/// computed lists and [MzSliverChildListDelegate] (`MzSliver.list`)
/// for a short list of widgets. Subclass this for a data source of your
/// own.
abstract class MzSliverChildDelegate {
  /// Abstract const constructor, so subclasses can be const.
  const MzSliverChildDelegate();

  /// The number of items (Flutter's `SliverChildBuilderDelegate.childCount`).
  /// The list reads it to size the scroll extent and to find pinned headers
  /// far off screen.
  int get childCount;

  /// Builds the item at [index]. Called lazily, for the items in and near
  /// the viewport.
  ///
  /// Give the returned widget a key (`ValueKey(item.id)`) when items can
  /// move: the key is the item's identity. With item reuse
  /// ([MzSliverItemReuse]), a pooled row given content of another key
  /// mounts that content anew ([Widget.canUpdate]); content without a key
  /// updates in place.
  Widget build(BuildContext context, int index);

  /// The kind of the item at [index]: a plain item (the default), a header or a
  /// footer, at a group level. Read as the list shows the item (and for
  /// the section starts above it, see [sectionOf]), so it must be cheap.
  MzSliverItemKind kindOf(int index) => MzSliverItemKind.item;

  /// The declared main-axis extent of the item at [index], or null to
  /// measure it. Items, headers and footers (pinned or not) are laid out
  /// at exactly this extent, as in a `SliverVariedExtentList`. In a grid
  /// the grid delegate sizes the cells, as in a `SliverGrid`, and only
  /// the full-width items (headers, footers) take it; a masonry's tiles
  /// take it.
  double? extentOf(int index) => null;

  /// The section start (a header, pinned or not) that the item at [index]
  /// lives under (for a header, the section around it; for a footer, the
  /// section it closes), -1 for an item outside every section, or null
  /// (the default) when the delegate does not say.
  ///
  /// The list reads its items as it shows them. With this, it reads an
  /// item and the section starts around it (so that their headers pin),
  /// not every item back to them, so a jump into the middle of a big
  /// section reads the items it shows. Without it (null), the list reads
  /// back from an item to the start of its outermost section. Answer for
  /// every item, or for none.
  int? sectionOf(int index) => null;

  /// The footer that closes the section the item at [index] lives under
  /// (the section [sectionOf] names: for a header, the section around it;
  /// for a footer, the section it closes, so the footer itself), -1 when
  /// that section has no footer or the item is outside every section, or
  /// null (the default) when the delegate does not say.
  ///
  /// The mirror of [sectionOf], needed only with footers that pin
  /// (`MzSliverItemKind.footer(pinned: true)`): with both, the list reads
  /// the footers of the sections it shows, and they pin while their
  /// sections show. A footer that pins, met without them, makes the list
  /// read every item once (the kinds and extents of all of them), so that
  /// it knows where each footer is.
  int? sectionEndOf(int index) => null;

  /// Finds the index of the item whose built widget has a key, or null
  /// when no item has it any more: Flutter's
  /// `SliverChildBuilderDelegate.findChildIndexCallback`. Null (the
  /// default) when the delegate cannot look keys up: an item then keeps
  /// its index when the items change, whatever its key (Flutter's rule),
  /// and an item whose key changed builds its content again.
  ///
  /// Called after a data change, at most once per mounted or parked item
  /// with a key (its measured extent follows the same answer), as
  /// `SliverMultiBoxAdaptorElement.performRebuild` calls it.
  ChildIndexGetter? get findChildIndexCallback => null;

  /// The index of the item whose built widget has [key], or null when no
  /// item has it (or [findChildIndexCallback] is null), as Flutter's
  /// `SliverChildDelegate.findIndexByKey`. Override
  /// [findChildIndexCallback], not this.
  int? findIndexByKey(Key key) => findChildIndexCallback?.call(key);

  /// The content revision of the item at [index], or null when it does not
  /// opt into widget reuse.
  ///
  /// When a new delegate replaces this one, every mounted item rebuilds,
  /// because its builder may produce different content. An item whose
  /// revision is non-null and `==` to the one it last built with keeps its
  /// built widget instead, so Flutter skips its subtree. Change the
  /// revision whenever anything the item's widget depends on changes,
  /// except inherited widgets, whose changes still rebuild it.
  /// Returns the content revision of item [index], or `null` when untracked.
  Object? revisionOf(int index) => null;

  /// Returns optional tree or conversation-thread metadata for item [index]
  /// used to paint [MzSliver.treeGuides]. Returns `null` by default.
  MzTreeItemInfo? treeInfoOf(int index) => null;

  /// A token that promises the item structure did not change: a non-null
  /// version `==` to the previous delegate's says the kinds, the declared
  /// extents and the order of the items are the ones the list read. Any
  /// other new delegate (null, the default, included) may have changed
  /// them, so the list reads its items again, as a [SliverList] lays out
  /// again for a new [SliverChildDelegate]. See [structureChanged].
  ///
  /// A version only saves work: pass the list the items come from when a
  /// new list replaces it on each change, or a counter the data bumps, so
  /// that a parent rebuild of a long list reads only the rows on screen.
  Object? get dataVersion => null;

  /// Whether the item structure (count, kinds, declared extents, order) may
  /// differ from [oldDelegate]'s, so the list must forget what it read of
  /// its items (and read [kindOf] and [extentOf] again as they show), move
  /// its mounted items to their new indexes and lay out again: the role of
  /// Flutter's `SliverChildDelegate.shouldRebuild` together with
  /// `SliverGridDelegate.shouldRelayout`.
  ///
  /// A delegate that is new but the same in structure costs what a new
  /// [SliverChildBuilderDelegate] costs a [SliverList]: the mounted items
  /// rebuild (except those whose [revisionOf] opts out), and nothing else
  /// is read. A `setState` above a list of a million items touches only
  /// the items on screen.
  ///
  /// The first rule that applies decides:
  ///
  ///   1. The same instance: `false`.
  ///   2. A different [childCount] or another type of delegate: `true`.
  ///   3. No [dataVersion] (null), or one that is not `==` to the old
  ///      delegate's: `true`.
  ///   4. Otherwise the subclass decides; this base answers `false`.
  ///
  /// So a list is right by default: without a [dataVersion] every new
  /// delegate reads its items again. A held version is the app's promise
  /// that the kinds and declared extents did not change, as
  /// [SliverChildBuilderDelegate] users keep `childCount` right: move it
  /// when they do, such as an item moving from one group to another. Debug
  /// builds check the rows on screen and report a change of theirs that a
  /// held version hid.
  ///
  /// Items that move are a new structure: with a [findChildIndexCallback],
  /// as in a [SliverList], each mounted item then moves to where
  /// [findIndexByKey] finds its key now (one lookup per mounted item).
  /// Measured heights of items that are not mounted then stay at their
  /// index as estimates. A new [dataVersion] keeps
  /// the measured heights of mounted items only, as a [RenderSliverList]
  /// keeps only the sizes of its children: the others take estimates until
  /// they lay out.
  bool structureChanged(covariant MzSliverChildDelegate oldDelegate) =>
      !identical(this, oldDelegate) &&
      (childCount != oldDelegate.childCount ||
          runtimeType != oldDelegate.runtimeType ||
          dataVersion == null ||
          dataVersion != oldDelegate.dataVersion);

  /// The declared extent of every plain item ([MzSliverItemKind.item]),
  /// or null (the default). With one, headers and footers measure (their
  /// [extentOf] is null) and the list reads no extent at all, as
  /// [ListView.itemExtent] spares a [SliverList] its children's sizes.
  double? get itemExtent => null;

  /// Whether every item is a plain item ([MzSliverItemKind.item]) of the
  /// extent [itemExtent] (null: measured). The list then reads no item's
  /// kind or extent at all, whatever the [childCount]. False by default.
  ///
  /// How the list reads its items follows from these public answers:
  /// uniform items are read with no call, items of a delegate that
  /// [tellsSections] as they show, and other items once each, all at once.
  bool get uniformItems => false;

  /// Whether [sectionOf] and [sectionEndOf] tell the items' sections, so
  /// that the list reads its items as it shows them: a change of a long
  /// list then costs the items shown, not every item. False (the default)
  /// reads every item once, all at once, when the items change: without
  /// section starts, the list would read back from each item it shows to
  /// its outermost section. A short list of widgets in memory is read
  /// best that way.
  bool get tellsSections => false;

  @override
  String toString() =>
      '${describeIdentity(this)}(childCount: $childCount'
      '${dataVersion == null ? '' : ', dataVersion: $dataVersion'})';
}

/// Signature of [MzSliverChildBuilderDelegate.itemKindBuilder].
typedef MzItemKindBuilder = MzSliverItemKind Function(int index);

/// Signature of [MzSliverChildBuilderDelegate.itemExtentBuilder]: the
/// declared extent of item [index], or null to measure it.
///
/// Unlike Flutter's `ItemExtentBuilder` it gets no `SliverLayoutDimensions`:
/// the list reads a declared extent when it indexes the item, not in each
/// layout, so an extent cannot follow the viewport. A new builder that
/// declares another extent for a row on screen is read again for every
/// row, as `SliverVariedExtentList` reads a new one.
typedef MzItemExtentBuilder = double? Function(int index);

/// A delegate that builds items on demand, like Flutter's
/// [SliverChildBuilderDelegate]; `MzSliver.builder` makes one.
class MzSliverChildBuilderDelegate extends MzSliverChildDelegate {
  /// Creates a delegate over [childCount] items built by [builder], the
  /// names of Flutter's [SliverChildBuilderDelegate].
  ///
  /// [itemKindBuilder] gives each item's kind (headers, footers and their
  /// levels); without it every item is a plain item. [itemExtent] declares the
  /// extent of every item (headers and footers measure), or
  /// [itemExtentBuilder] the extent of each item (null to measure); not
  /// both. [itemSectionBuilder] tells each item's section start
  /// ([sectionOf]), and [itemSectionEndBuilder] the footer of its section
  /// ([sectionEndOf], only for footers that pin). [findChildIndexCallback]
  /// finds the index of an item's key after the data changed.
  /// A held [dataVersion] promises the same kinds, extents and order of
  /// the items, so a new delegate reads only the rows on screen (see
  /// [structureChanged]).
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

  /// Builds the item at an index; give it a key when items can move.
  final IndexedWidgetBuilder builder;

  @override
  final int childCount;

  /// The kind of each item; null when every item is a plain item.
  final MzItemKindBuilder? itemKindBuilder;

  /// The declared extent of every item.
  @override
  final double? itemExtent;

  /// The declared extent of each item, or null to measure it.
  final MzItemExtentBuilder? itemExtentBuilder;

  /// The section start of each item; see [sectionOf].
  final int? Function(int index)? itemSectionBuilder;

  /// The footer of each item's section; see [sectionEndOf].
  final int? Function(int index)? itemSectionEndBuilder;

  @override
  final ChildIndexGetter? findChildIndexCallback;

  /// The content revision of each item; see [revisionOf].
  final Object? Function(int index)? revisionBuilder;

  /// Optional per-index tree/thread metadata for [MzSliver.treeGuides].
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

  /// The [itemSectionBuilder]'s answer; without one, -1 (outside every
  /// section) when there is no [itemKindBuilder], as every item is then a
  /// plain item.
  @override
  int? sectionOf(int index) =>
      itemSectionBuilder?.call(index) ?? (itemKindBuilder == null ? -1 : null);

  /// Whether there is an [itemSectionBuilder].
  @override
  bool get tellsSections => itemSectionBuilder != null;

  /// The [itemSectionEndBuilder]'s answer; without one, -1 (no footer)
  /// when there is no [itemKindBuilder].
  @override
  int? sectionEndOf(int index) =>
      itemSectionEndBuilder?.call(index) ??
      (itemKindBuilder == null ? -1 : null);

  /// Whether there is neither an [itemKindBuilder] nor an
  /// [itemExtentBuilder]: every item is then a plain item of [itemExtent].
  @override
  bool get uniformItems => itemKindBuilder == null && itemExtentBuilder == null;

  @override
  Object? revisionOf(int index) => revisionBuilder?.call(index);

  @override
  MzTreeItemInfo? treeInfoOf(int index) => treeInfoBuilder?.call(index);

  /// Rules 1 to 3 of [MzSliverChildDelegate.structureChanged], then rule 4:
  /// whether the kinds or extents are given another way. That is another
  /// [itemExtent], or an [itemKindBuilder] or [itemExtentBuilder] where
  /// the old delegate had none, or none where it had one. New builder
  /// closures alone (written in `build()`) under a held [dataVersion] are
  /// not a change of kinds: move the version for one. A new
  /// [itemExtentBuilder] that
  /// declares another extent for a row on screen (a density switch) is
  /// read again without one, as `SliverVariedExtentList` lays out again
  /// for a new builder (the renderer checks the rows it shows).
  @override
  bool structureChanged(covariant MzSliverChildDelegate oldDelegate) {
    if (super.structureChanged(oldDelegate)) return true;
    if (identical(this, oldDelegate) ||
        oldDelegate is! MzSliverChildBuilderDelegate) {
      return false;
    }
    return itemExtent != oldDelegate.itemExtent ||
        (itemKindBuilder == null) != (oldDelegate.itemKindBuilder == null) ||
        (itemExtentBuilder == null) != (oldDelegate.itemExtentBuilder == null);
  }
}

/// A delegate over an explicit list of widgets, like Flutter's
/// [SliverChildListDelegate]; `MzSliver.list` makes one.
///
/// [children] may hold [MzSliverHeader]s, [MzSliverFooter]s and
/// [MzSliverGroup]s besides plain widgets: the delegate flattens the groups
/// once, as it is made, into items with their kinds and levels.
class MzSliverChildListDelegate extends MzSliverChildDelegate {
  /// Creates a delegate over [children].
  ///
  /// Do not change [children] in place: pass a new list when the items
  /// change, as with [SliverChildListDelegate].
  MzSliverChildListDelegate(this.children) {
    _flatten(children, 0);
  }

  /// The widgets as given, groups not flattened.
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

  /// The sections of the items, placed by their kinds as the list places
  /// them, and each section start's footer: made on first use.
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
  int sectionEndOf(int index) => _footerOf[sectionOf(index)] ?? -1;

  @override
  ChildIndexGetter get findChildIndexCallback => _indexOfKey;

  /// Like [SliverChildListDelegate]'s lookup: a map of the children's keys,
  /// made on first use.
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
