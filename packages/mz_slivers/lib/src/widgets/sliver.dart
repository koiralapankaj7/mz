import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart' show MzSliverItemRuns;
import 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
import 'package:mz_slivers/src/layout/mz_sliver_layout.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/reorder/config.dart';
import 'package:mz_slivers/src/reorder/drag_engine.dart';
import 'package:mz_slivers/src/reorder/reorderable_item.dart';
import 'package:mz_slivers/src/reorder/types.dart';
import 'package:mz_slivers/src/widgets/extent_easing.dart';
import 'package:mz_slivers/src/widgets/item_focus.dart';
import 'package:mz_slivers/src/widgets/mount_pacing.dart';
import 'package:mz_slivers/src/widgets/mz_semantics.dart';
import 'package:mz_slivers/src/widgets/mz_sliver_element.dart';
import 'package:mz_slivers/src/widgets/row_keeper.dart';
import 'package:mz_slivers/src/widgets/section_decoration.dart';
import 'package:mz_slivers/src/widgets/sliver_semantics.dart';
import 'package:mz_slivers/src/widgets/tree_guides.dart';

// ============================================================================
// MzSliver — public widget surface
// ============================================================================
//
// Architecture summary:
//   * Strict virtualization for ALL items — pinned and otherwise.
//   * Item heights come from the delegate's `extentOf` when declared, else
//     measured during layout and reconciled via `applyExtentChanges`.
//   * Header / footer pinning is detected when the item index is built
//     (MzSliverIndex flags). Lists with no pinned items, or with only one
//     kind, skip every code path for the unused kind.
//   * Reorder is opt-in via `reorder:` and gates every drag-related code
//     path on a single flag.

/// A virtualized sliver with per-depth top-pinned headers, bottom-pinned
/// footers, swappable layouts, and opt-in drag-and-drop reordering.
///
/// Drops into any [CustomScrollView] and composes with sibling slivers. Items
/// come from [delegate] ([MzSliverChildDelegate]), while geometry comes from a
/// separate [layout] ([MzSliverLayout]). Swapping layouts (such as
/// [MzListLayout] to [MzGridLayout], changing column counts, or adjusting
/// padding) marks only the render object for relayout without rebuilding item
/// widgets.
///
/// ```dart
/// MzSliver.builder(
///   itemCount: items.length,
///   itemBuilder: (context, i) => Tile(key: ValueKey(items[i].id), items[i]),
///   itemKindBuilder: (i) => items[i].isGroup
///       ? const MzSliverItemKind.header(level: 0)
///       : MzSliverItemKind.item,
///   findChildIndexCallback: (key) => indexOf((key as ValueKey).value),
/// )
/// ```
///
/// For a fixed list of widgets organized into sections, [MzSliver.list]
/// accepts [MzSliverGroup], [MzSliverHeader], and [MzSliverFooter] entries:
///
/// ```dart
/// MzSliver.list(
///   children: const [
///     MzSliverGroup(
///       header: MzSliverHeader(child: Text('Fruits')),
///       children: [Text('Apple'), Text('Pear')],
///     ),
///   ],
/// )
/// ```
///
/// See also:
///
///  * [MzSliverState], reached via [MzSliver.of] or a [GlobalKey], which
///    scrolls to items, queries visible ranges, and moves items.
///  * [MzReorderConfig], the drag-and-drop configuration for [reorder].
///  * [SliverList] and [SliverGrid], Flutter's lists and grids without pinned
///    sections.
///  * [SliverReorderableList], Flutter's reorderable sliver list.
class MzSliver extends StatefulWidget {
  /// Creates an [MzSliver] backed by [delegate] and positioned by [layout].
  ///
  /// Supplying [reorder] enables drag-and-drop reordering. The wrapper flags
  /// [addRepaintBoundaries], [addAutomaticKeepAlives], and
  /// [addSemanticIndexes] mirror [SliverChildBuilderDelegate].
  /// [semanticIndexOffset] must be non-negative.
  ///
  /// Do not specify both [skeleton] and `pacing.skeleton`.
  MzSliver({
    super.key,
    required this.delegate,
    this.layout = const MzListLayout(),
    this.addRepaintBoundaries = true,
    this.addAutomaticKeepAlives = true,
    this.addSemanticIndexes = true,
    this.addTickerModes = false,
    this.semanticIndexOffset = 0,
    this.semanticIndexCallback,
    this.focus = const MzSliverFocus(),
    this.pinning = const MzSliverPinning(),
    this.scrollAnchoring = false,
    this.layoutTransition,
    this.sectionDecoration,
    this.sectionSpacing,
    this.skeleton,
    this.reorder,
    this.pacing,
    this.itemReuse,
    this.extentEasing,
    this.treeGuides,
    this.semantics,
    this.semanticsId,
  }) : assert(semanticIndexOffset >= 0, 'semanticIndexOffset must be >= 0'),
       assert(
         skeleton == null || pacing?.skeleton == null,
         'Specify skeleton on MzMountPacing or MzSliver, not both',
       );

  /// Creates an [MzSliver] that builds [itemCount] items on demand via
  /// [itemBuilder], backed by [MzSliverChildBuilderDelegate].
  ///
  /// [itemKindBuilder] classifies each row as an item, header, or footer at a
  /// nesting level ([MzSliverItemKind]). Item keys paired with
  /// [findChildIndexCallback] preserve element state and measured extents when
  /// items move; [revisionBuilder] skips rebuilding unchanged mounted items.
  ///
  /// [itemExtent] declares a uniform extent for non-header, non-footer items,
  /// while [itemExtentBuilder] declares per-item extents; both cannot be
  /// provided together. [itemRuns] give the kinds and extents by runs instead
  /// ([MzSliverChildDelegate.itemRuns]), and [measuredItems] name the items
  /// that measure all the same ([MzSliverChildDelegate.measuredItems]).
  ///
  /// Providing a [dataVersion] that changes only when structural data changes
  /// ensures parent rebuilds with fresh builder closures rebuild only mounted
  /// items rather than re-indexing the entire list (see
  /// [MzSliverChildDelegate.structureChanged]).
  MzSliver.builder({
    super.key,
    required int itemCount,
    required IndexedWidgetBuilder itemBuilder,
    MzItemKindBuilder? itemKindBuilder,
    double? itemExtent,
    MzItemExtentBuilder? itemExtentBuilder,
    MzSliverItemRuns? itemRuns,
    Iterable<int> measuredItems = const [],
    ChildIndexGetter? findChildIndexCallback,
    Object? Function(int index)? revisionBuilder,
    MzTreeItemInfoBuilder? treeInfoBuilder,
    Object? dataVersion,
    this.layout = const MzListLayout(),
    this.addRepaintBoundaries = true,
    this.addAutomaticKeepAlives = true,
    this.addSemanticIndexes = true,
    this.addTickerModes = false,
    this.semanticIndexOffset = 0,
    this.semanticIndexCallback,
    this.focus = const MzSliverFocus(),
    this.pinning = const MzSliverPinning(),
    this.scrollAnchoring = false,
    this.layoutTransition,
    this.sectionDecoration,
    this.sectionSpacing,
    this.skeleton,
    this.reorder,
    this.pacing,
    this.itemReuse,
    this.extentEasing,
    this.treeGuides,
    this.semantics,
    this.semanticsId,
  }) : assert(semanticIndexOffset >= 0, 'semanticIndexOffset must be >= 0'),
       assert(
         skeleton == null || pacing?.skeleton == null,
         'Specify skeleton on MzMountPacing or MzSliver, not both',
       ),
       delegate = MzSliverChildBuilderDelegate(
         childCount: itemCount,
         builder: itemBuilder,
         itemKindBuilder: itemKindBuilder,
         itemExtent: itemExtent,
         itemExtentBuilder: itemExtentBuilder,
         itemRuns: itemRuns,
         measuredItems: measuredItems,
         findChildIndexCallback: findChildIndexCallback,
         revisionBuilder: revisionBuilder,
         treeInfoBuilder: treeInfoBuilder,
         dataVersion: dataVersion,
       );

  /// Creates an [MzSliver] from an explicit list of [children], backed by
  /// [MzSliverChildListDelegate].
  ///
  /// [children] may contain [MzSliverGroup], bare [MzSliverHeader], and
  /// [MzSliverFooter] entries alongside plain widgets. Supplying a new list
  /// instance signals that the children have changed.
  MzSliver.list({
    super.key,
    required List<Widget> children,
    this.layout = const MzListLayout(),
    this.addRepaintBoundaries = true,
    this.addAutomaticKeepAlives = true,
    this.addSemanticIndexes = true,
    this.addTickerModes = false,
    this.semanticIndexOffset = 0,
    this.semanticIndexCallback,
    this.focus = const MzSliverFocus(),
    this.pinning = const MzSliverPinning(),
    this.scrollAnchoring = false,
    this.layoutTransition,
    this.sectionDecoration,
    this.sectionSpacing,
    this.skeleton,
    this.reorder,
    this.pacing,
    this.itemReuse,
    this.extentEasing,
    this.treeGuides,
    this.semantics,
    this.semanticsId,
  }) : assert(semanticIndexOffset >= 0, 'semanticIndexOffset must be >= 0'),
       assert(
         skeleton == null || pacing?.skeleton == null,
         'Specify skeleton on MzMountPacing or MzSliver, not both',
       ),
       delegate = MzSliverChildListDelegate(children);

  /// Delegate supplying item count, widgets, kinds, declared extents, and
  /// optional tree topology.
  ///
  /// Providing a new delegate rebuilds mounted items (except those whose
  /// [MzSliverChildDelegate.revisionOf] is unchanged). The item index is
  /// rebuilt only when [MzSliverChildDelegate.structureChanged] returns
  /// `true`.
  final MzSliverChildDelegate delegate;

  /// Layout strategy controlling how items are sized and positioned.
  ///
  /// Changing between [MzListLayout], [MzGridLayout], [MzMasonryLayout], or
  /// custom [MzSliverLayout] subclasses marks only the render object for
  /// relayout without rebuilding item widgets. Defaults to `const
  /// MzListLayout()`.
  final MzSliverLayout layout;

  /// Whether each item is wrapped in a [RepaintBoundary].
  ///
  /// When combined with [addSemanticIndexes], a single render object provides
  /// both roles. Defaults to `true`.
  final bool addRepaintBoundaries;

  /// Whether each item is wrapped in an [AutomaticKeepAlive].
  ///
  /// Disabling this on read-only lists avoids one `StatefulElement` per
  /// mounted item. Defaults to `true`.
  final bool addAutomaticKeepAlives;

  /// Whether each item is wrapped in an [IndexedSemantics].
  ///
  /// Defaults to `true`.
  final bool addSemanticIndexes;

  /// Whether each item is wrapped in its own [TickerMode] mirroring the
  /// ancestor [TickerMode].
  ///
  /// Isolating tickers per item limits listener fan-out on the ancestor
  /// notifier when each item hosts multiple [AnimationController] instances,
  /// at the cost of one [State] and [ValueNotifier] per item. Toggling this
  /// flag remounts all mounted items. Defaults to `false`.
  final bool addTickerModes;

  /// Offset added to each item's semantic index, matching
  /// [SliverChildBuilderDelegate.semanticIndexOffset].
  ///
  /// Must be non-negative. Defaults to `0`.
  final int semanticIndexOffset;

  /// Callback returning the semantic index for an item's built widget,
  /// matching [SliverChildBuilderDelegate.semanticIndexCallback].
  ///
  /// Returning `null` omits the semantic index for that item. When this
  /// callback itself is `null` (the default), the item's data index is used.
  /// Ignored when [addSemanticIndexes] is `false`. Toggling between `null`
  /// and non-null remounts mounted items; passing a stable function reference
  /// avoids unnecessary item rebuilds.
  final SemanticIndexCallback? semanticIndexCallback;

  /// Keyboard focus traversal configuration for this sliver.
  ///
  /// Defaults to `const MzSliverFocus()`, which moves focus to a neighbor when
  /// a focused item is removed, keeps every focusable item as a Tab stop, and
  /// adds no traversal-order wrappers.
  final MzSliverFocus focus;

  /// Pinning release and clipping configuration for headers and footers.
  ///
  /// Defaults to `const MzSliverPinning()`, holding the pin chain until the
  /// sliver's content scrolls out and clipping scrolling rows at pinned edges.
  final MzSliverPinning pinning;

  /// Whether visible content stays anchored on screen when items are inserted
  /// or removed above the viewport.
  ///
  /// After a data change, the first visible non-pinned item retains its visual
  /// offset (similar to CSS scroll anchoring), useful for live feeds, chat
  /// history prepending, or collapsing sections above the viewport. Skipped
  /// when scrolled to the start so newly prepended items remain visible.
  /// Defaults to `false`.
  final bool scrollAnchoring;

  /// Animation style for sliding items to their new positions when [layout]
  /// changes.
  ///
  /// Visible items animate from their previous painted positions while laid
  /// out once at their target size; incoming items slide in from their old
  /// layout positions and departing items stay mounted until they exit.
  /// Pinned items do not animate. [AnimationStyle.duration] controls length
  /// and [AnimationStyle.curve] defaults to [Curves.easeInOut]; reverse fields
  /// are unused. Items switch at once while [MediaQueryData.disableAnimations]
  /// is true. Defaults to `null` (instant switch).
  final AnimationStyle? layoutTransition;

  /// Decoration painted behind sections in this sliver, or `null` for none.
  ///
  /// Painted directly onto the sliver canvas using one cached painter per
  /// section beneath rows, with nested sections painting over their parents
  /// and pinned headers painting above decorations. Both pinned and
  /// non-pinning sections are decorated. Returning equal instances from
  /// [MzSectionDecoration.builder] enables painter reuse.
  final MzSectionDecoration? sectionDecoration;

  /// Main-axis layout spacing around each section, or `null` for none.
  ///
  /// Unlike [MzSectionDecoration.margin], section spacing shifts items and
  /// contributes to total scroll extent. Space excluded by [sectionDecoration]
  /// remains unpainted.
  final MzSectionSpacing? sectionSpacing;

  /// Style for zero-widget placeholder bars painted inside visible items whose
  /// content is deferred by [pacing] when [MzMountPacing.placeholderBuilder]
  /// is `null`.
  ///
  /// Defaults to `null`, painting nothing for deferred items.
  final MzSliverSkeleton? skeleton;

  /// Drag-and-drop reorder configuration, or `null` to disable reordering.
  ///
  /// Toggling between `null` and non-null remounts mounted items because each
  /// item gains or loses its reorder wrapper. Toggling
  /// [MzReorderConfig.enabled] while retaining a non-null config preserves
  /// mounted item state. Defaults to `null`.
  final MzReorderConfig? reorder;

  /// Mount-pacing configuration that spreads row mounting and unmounting
  /// across frames.
  ///
  /// Parked rows waiting to unmount or pooled by [itemReuse] are offstage:
  /// they do not paint, receive pointer events, or emit semantics, focus
  /// leaves them, and their [TickerMode] is disabled. Toggling between `null`
  /// and non-null remounts mounted items. Defaults to `null`.
  final MzMountPacing? pacing;

  /// Row-reuse configuration that pools off-screen rows for incoming items
  /// instead of unmounting and remounting them.
  ///
  /// Pooled rows are grouped by [MzSliverItemReuse.reuseKeyOf] and keep their
  /// [State] when keys match. Toggling between `null` and non-null remounts
  /// mounted items. Defaults to `null`.
  final MzSliverItemReuse? itemReuse;

  /// Extent-easing configuration that smooths reported scroll-extent updates
  /// for self-measuring rows and lays out from the end when scrolled to the
  /// end.
  ///
  /// Defaults to `null`.
  final MzExtentEasing? extentEasing;

  /// Paint-only configuration for tree and conversation-thread connector
  /// guides rendered directly onto the sliver canvas.
  ///
  /// Defaults to `null`: no guides.
  final MzTreeGuides? treeGuides;

  /// Returns the data index of the item in the nearest enclosing [MzSliver]
  /// containing [context], or `null` if unavailable.
  ///
  /// Reflects the index as last placed by layout; returns `null` when
  /// [context] has no render object yet, is outside any sliver item, or sits
  /// inside a parked row.
  static int? indexOf(BuildContext context) {
    final renderObject = context.findRenderObject();
    if (renderObject == null) return null;
    return RenderMzSliver.itemAncestor(renderObject)?.itemIndex ??
        MzDragProxyScope.itemInfoOf(context)?.index;
  }

  /// Returns the [MzSliverState] of the nearest enclosing [MzSliver], throwing
  /// a [FlutterError] if none exists.
  ///
  /// Does not register an inherited dependency, so callers do not rebuild when
  /// the sliver updates; suitable for event handlers and callbacks. Ancestors
  /// above the sliver can access state via a `GlobalKey<MzSliverState>`.
  ///
  /// See also:
  ///
  ///  * [maybeOf], which returns `null` instead of throwing.
  ///  * [SliverReorderableList.of], the analogous lookup in Flutter.
  static MzSliverState of(BuildContext context) {
    final state = maybeOf(context);
    if (state != null) return state;
    throw FlutterError.fromParts(<DiagnosticsNode>[
      ErrorSummary(
        'MzSliver.of() called with a context that does not contain '
        'an MzSliver.',
      ),
      ErrorDescription(
        'No MzSliver ancestor could be found starting from the '
        'context that was passed to MzSliver.of(). This can happen '
        'when the context comes from a widget above the list.',
      ),
      ErrorHint(
        'Give the list a GlobalKey<MzSliverState> and use its '
        'currentState instead.',
      ),
      context.describeElement('The context used was'),
    ]);
  }

  /// Returns the [MzSliverState] of the nearest enclosing [MzSliver], or
  /// `null` if none exists.
  ///
  /// Does not register an inherited dependency.
  ///
  /// See also:
  ///
  ///  * [of], which throws a [FlutterError] when no enclosing sliver exists.
  static MzSliverState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<MzSliverState>() ??
      MzDragProxyScope.hostOf(context);

  /// Optional widget-level semantics resolver layered over any enclosing
  /// [MzSliverSemantics] via [MzSemanticsResolver.merge].
  ///
  /// Pass [MzSemanticsResolver.disabled] to opt this sliver and its
  /// descendants out of inherited resolvers. Defaults to `null`.
  final MzSliverSemanticsResolver? semantics;

  /// Optional scope identifier forwarded to [MzSliverSemanticTarget.scopeId]
  /// for this sliver and its descendant drag handles.
  ///
  /// When `null`, inherits [MzSliverSemantics.scopeId] from an enclosing
  /// [MzSliverSemantics], if any.
  final String? semanticsId;

  @override
  State<MzSliver> createState() => MzSliverState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<MzSliverChildDelegate>('delegate', delegate))
      ..add(DiagnosticsProperty<MzSliverLayout>('layout', layout))
      ..add(
        FlagProperty(
          'addRepaintBoundaries',
          value: addRepaintBoundaries,
          ifFalse: 'no repaint boundaries',
          defaultValue: true,
        ),
      )
      ..add(
        FlagProperty(
          'addAutomaticKeepAlives',
          value: addAutomaticKeepAlives,
          ifFalse: 'no automatic keep-alives',
          defaultValue: true,
        ),
      )
      ..add(
        FlagProperty(
          'addSemanticIndexes',
          value: addSemanticIndexes,
          ifFalse: 'no semantic indexes',
          defaultValue: true,
        ),
      )
      ..add(
        FlagProperty(
          'addTickerModes',
          value: addTickerModes,
          ifTrue: 'ticker modes',
        ),
      )
      ..add(
        IntProperty(
          'semanticIndexOffset',
          semanticIndexOffset,
          defaultValue: 0,
        ),
      )
      ..add(
        ObjectFlagProperty<SemanticIndexCallback>.has(
          'semanticIndexCallback',
          semanticIndexCallback,
        ),
      )
      ..add(
        DiagnosticsProperty<MzSliverFocus>(
          'focus',
          focus,
          defaultValue: const MzSliverFocus(),
        ),
      )
      ..add(
        DiagnosticsProperty<MzSliverPinning>(
          'pinning',
          pinning,
          defaultValue: const MzSliverPinning(),
        ),
      )
      ..add(
        FlagProperty(
          'scrollAnchoring',
          value: scrollAnchoring,
          ifTrue: 'scroll anchoring',
        ),
      )
      ..add(debugSetting('layoutTransition', layoutTransition))
      ..add(debugSetting('sectionDecoration', sectionDecoration))
      ..add(debugSetting('sectionSpacing', sectionSpacing))
      ..add(debugSetting('skeleton', skeleton))
      ..add(debugSetting('reorder', reorder))
      ..add(debugSetting('pacing', pacing))
      ..add(debugSetting('itemReuse', itemReuse))
      ..add(debugSetting('extentEasing', extentEasing))
      ..add(debugSetting('treeGuides', treeGuides))
      ..add(debugSetting('semantics', semantics))
      ..add(StringProperty('semanticsId', semanticsId, defaultValue: null));
  }
}

/// State for an [MzSliver], providing programmatic scroll reveal, visibility
/// queries, keyboard/semantic moves, and live drag inspection.
///
/// Reached from descendants via [MzSliver.of] or from ancestors via a
/// [GlobalKey]:
///
/// ```dart
/// final listKey = GlobalKey<MzSliverState>();
///
/// // In build:
/// CustomScrollView(
///   slivers: [MzSliver(key: listKey, delegate: data)],
/// );
///
/// // Later:
/// listKey.currentState?.revealIndex(120, alignment: 0);
/// ```
///
/// Owns the sliver's reorder engine only while [MzSliver.reorder] is non-null.
/// Screen-reader move actions and keyboard shortcuts (`Alt+Arrow`,
/// `Alt+Home`, `Alt+End` — `Option` on macOS) route through [moveItem] or
/// [moveSection] for headers.
class MzSliverState extends State<MzSliver>
    with TickerProviderStateMixin<MzSliver> {
  /// Creates the mutable state for an [MzSliver].
  MzSliverState();

  // Pin-aware focus traversal for the list's items. Held for the life of
  // the state so FocusTraversalGroup retains directional history.
  late final MzPinAwareTraversalPolicy _traversalPolicy =
      MzPinAwareTraversalPolicy(focusOf: () => mounted ? widget.focus : null);

  RenderMzSliver? get _renderSliver {
    if (!mounted) return null;
    final renderObject = context.findRenderObject();
    return renderObject is RenderMzSliver ? renderObject : null;
  }

  // The list's reorder engine: created with MzSliver.reorder, disposed
  // when removed. Null for a list that does not reorder.
  MzReorderEngine? _engine;

  // _engine while the list's reorder is enabled.
  MzReorderEngine? get _activeEngine =>
      _engine?.isAttached ?? false ? _engine : null;

  /// Scrolls so item [index] lands within the unobstructed band between pinned
  /// headers and footers, whether or not the item is currently built.
  ///
  /// When [alignment] is `null`, scrolls the minimum distance needed to bring
  /// the item into view. Otherwise positions the item at that fraction along
  /// the unobstructed band: `0.0` immediately below pinned headers, `0.5`
  /// centered, `1.0` at the trailing edge (clamped to scroll bounds). Values
  /// outside `0.0..1.0` extrapolate like [ScrollPosition.ensureVisible].
  /// [alignment] must be finite when non-null.
  ///
  /// For items without declared extents whose neighbors have not been measured
  /// yet, the initial jump targets estimated offsets and refines over
  /// subsequent layout frames once real measurements arrive. Enclosing scroll
  /// views also scroll as needed, matching [RenderObject.showOnScreen], while
  /// respecting preceding pinned slivers (such as a pinned `SliverAppBar` or
  /// [SliverOverlapInjector]).
  ///
  /// When [duration] is non-zero and [maxAnimatedViewports] is provided, a long
  /// jump whose distance exceeds `maxAnimatedViewports` viewports silently
  /// teleports to `maxAnimatedViewports` viewports before the target via
  /// [ViewportOffset.correctBy] and animates only that final stretch. This
  /// lets an animated jump across a large list (such as to a message in a
  /// 10,000-row chat) mount none of the rows it skips. When non-null,
  /// [maxAnimatedViewports] must be finite and greater than zero (for example
  /// `3.0`).
  ///
  /// The list jumps, whatever the [duration], while
  /// [MediaQueryData.disableAnimations] is true.
  ///
  /// The returned [Future] completes once the final correction settles (after
  /// [duration] when non-zero), or immediately if interrupted by a newer
  /// reveal, an external scroll, item removal, disposal, or an invalid
  /// [index].
  Future<void> revealIndex(
    int index, {
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
    double? alignment,
    double? maxAnimatedViewports,
  }) {
    assert(
      duration >= Duration.zero,
      'revealIndex duration must not be negative, got $duration.',
    );
    assert(
      alignment == null || alignment.isFinite,
      'revealIndex alignment must be finite, got $alignment.',
    );
    assert(
      maxAnimatedViewports == null ||
          (maxAnimatedViewports.isFinite && maxAnimatedViewports > 0),
      'revealIndex maxAnimatedViewports must be finite and positive, '
      'got $maxAnimatedViewports.',
    );
    final sliver = _renderSliver;
    if (sliver == null || !sliver.canReveal || index < 0) return Future.value();
    return sliver.revealItem(
      index,
      duration: duration,
      curve: curve,
      alignment: alignment,
      maxAnimatedViewports: maxAnimatedViewports,
    );
  }

  /// Scrolls one page on from item [index], as Page Down does, or one page back
  /// unless [forward], as Page Up does, and returns the items that show there
  /// beyond item [index], in the order in which the focus should try them.
  ///
  /// The next page starts where the item ends, and the page before ends where
  /// it starts, so that paging shows every item, whatever their extents. An
  /// item cut off at the edge of the view is shown whole, and one larger than
  /// the view goes on where it was cut off. From an item that does not show,
  /// the page follows what does. Pinned headers and footers are no part of a
  /// page.
  ///
  /// Items that show whole come before those that are cut off, then those that
  /// share the column of the item before the others, and then the farthest
  /// first. There are none while an item larger than the view still fills it.
  ///
  /// Returns `null` when nothing lies that way or [index] is no item of the
  /// list as last laid out.
  Future<List<int>>? revealPage(int index, {required bool forward}) =>
      _renderSliver?.revealPage(index, forward: forward);

  /// Scrolls so the item in this sliver containing [context] lands within the
  /// unobstructed band between pinned headers and footers.
  ///
  /// Pin-aware analog of [Scrollable.ensureVisible], using [alignment],
  /// [duration], [curve], and [maxAnimatedViewports] with the same semantics
  /// as [revealIndex]. Tab traversal, caret reveal, click-to-focus, and
  /// [RenderObject.showOnScreen] already perform pin-aware reveal
  /// automatically; this method covers manual [FocusNode.requestFocus] calls
  /// into off-screen items.
  ///
  /// The returned [Future] completes immediately when [context] is not inside
  /// an item of this sliver.
  Future<void> ensureVisible(
    BuildContext context, {
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
    double? alignment,
    double? maxAnimatedViewports,
  }) {
    assert(
      duration >= Duration.zero,
      'ensureVisible duration must not be negative, got $duration.',
    );
    assert(
      alignment == null || alignment.isFinite,
      'ensureVisible alignment must be finite, got $alignment.',
    );
    assert(
      maxAnimatedViewports == null ||
          (maxAnimatedViewports.isFinite && maxAnimatedViewports > 0),
      'ensureVisible maxAnimatedViewports must be finite and positive, '
      'got $maxAnimatedViewports.',
    );
    final sliver = _renderSliver;
    if (sliver == null) return Future.value();
    return revealInEnclosingMzSliver(
          context,
          duration: duration,
          curve: curve,
          alignment: alignment,
          maxAnimatedViewports: maxAnimatedViewports,
          sliver: sliver,
        ) ??
        Future.value();
  }

  /// Returns the inclusive `first` and `last` indices of items visible between
  /// pinned headers and footers as last laid out, or `null` if empty or not
  /// yet laid out.
  ///
  /// Runs in `O(log n)` via two binary searches. When [whole] is `true`,
  /// `first` skips items partially clipped by the leading edge or pinned
  /// headers if a subsequent item is visible. When [underPinned] is `true`,
  /// `first` starts at the viewport's leading edge beneath pinned headers.
  ({int first, int last})? visibleRange({
    bool whole = false,
    bool underPinned = false,
  }) => _renderSliver?.visibleRange(whole: whole, underPinned: underPinned);

  /// Returns where item [index] starts and ends from the leading edge of the
  /// part of this list the viewport shows, as last laid out, or `null` if the
  /// list has no such item or is not yet laid out.
  ///
  /// A pinned item is where it is pinned and any other where it scrolled to,
  /// also outside the part that shows. Runs in `O(log n)`.
  ({double start, double end})? itemSpan(int index) =>
      _renderSliver?.itemSpan(index);

  /// Active reorder configuration ([MzSliver.reorder] while enabled), or
  /// `null` when reordering is disabled or unconfigured.
  MzReorderConfig? get reorderConfig => _engine?.config;

  /// Whether a reorder drag is currently in flight.
  ///
  /// Lifecycle notifications are delivered via
  /// [MzReorderConfig.onReorderStart], [MzReorderConfig.onReorderUpdate],
  /// [MzReorderConfig.onReorderEnd], and [MzReorderConfig.onReorder].
  bool get isDragging => _engine?.isDragging ?? false;

  /// Keeps a drag on its items when they go on under other keys: [newKeyOf]
  /// returns the key an item has from now on for the one it had.
  ///
  /// Call it before the list builds with the new keys. To a list that is not
  /// told, an item with another key is another item, and a drag of the one
  /// before ends.
  void rekeyItems(Key Function(Key key) newKeyOf) =>
      _engine?.session?.rekey(newKeyOf);

  /// Index of the item currently being dragged, or `null` when idle.
  int? get sourceIndex => _engine?.session?.index;

  /// Target insertion index before post-removal adjustment if dropped now, or
  /// `null` when no drag is in flight.
  ///
  /// Equal to [sourceIndex] while hovering over the source item itself.
  int? get insertIndex => _engine?.insertIndex;

  /// Measured size of the source item at drag start, or `null` when idle.
  Size? get sourceItemSize => _engine?.session?.itemSize;

  /// Top-left corner of the dragged proxy in global coordinates, or `null`
  /// when idle.
  Offset? get proxyOrigin => _engine?.session?.proxyOrigin;

  /// Scroll axis of the sliver during an active drag, or `null` when idle.
  Axis? get scrollDirection => _engine?.session?.scrollDirection;

  /// Whether the scrollable's axis direction is reversed during an active
  /// drag, or `null` when idle.
  bool? get reverse => _engine?.session?.reverse;

  /// Unmodifiable ascending list of item indices moved by the active drag, or
  /// `null` when idle.
  ///
  /// Reflects [MzReorderConfig.dragSetOf] and
  /// [MzReorderConfig.headerDragMovesSection].
  List<int>? get dragIndices => _engine?.session?.dragSet;

  /// Drop payload that a release at the current position would commit, or
  /// `null` when idle or when dropping would be a no-op.
  MzReorderDrop? get currentDrop => _engine?.currentDrop;

  /// Current drop-indicator geometry target, or `null` when idle or hovering
  /// over the source item.
  MzReorderTarget? get currentTarget => _engine?.currentTarget;

  /// Starts tracking [event] with [recognizer] to pick up the item at [index]
  /// once the gesture wins the arena, matching
  /// [SliverReorderableListState.startItemDragReorder].
  ///
  /// Called by built-in drag handles, item long-press handlers, and custom
  /// `Listener.onPointerDown` handles. [index] must refer to a mounted item in
  /// a sliver with reordering enabled. Ownership of [recognizer] transfers to
  /// the sliver, which disposes it automatically.
  ///
  /// Requests from nested handlers on the same pointer-down event are
  /// deduplicated so the first request wins.
  void startDragRequest({
    required int index,
    required PointerDownEvent event,
    required MultiDragGestureRecognizer recognizer,
  }) {
    final engine = _engine;
    if (engine == null) return recognizer.dispose();
    engine.startDragRequest(index: index, event: event, recognizer: recognizer);
  }

  /// Programmatically moves the single item at [from] to post-removal index
  /// [to], reporting callbacks in standard drop order.
  ///
  /// Fires [MzReorderConfig.onReorderStart], [MzReorderConfig.onReorder], and
  /// [MzReorderConfig.onReorderEnd] in order, and announces
  /// [MzReorderSemanticEvent.drop] when
  /// [MzReorderConfig.semanticAnnouncementBuilder] is configured. Both indices
  /// must be valid for the current item count with reordering enabled; the
  /// source item need not be on screen.
  ///
  /// Bypasses [MzReorderConfig.canDrag], [MzReorderConfig.canDropTo],
  /// [MzReorderConfig.canMoveTo], and [MzReorderConfig.rangeOf], and moves a
  /// header without its body rows (see [moveSection]). Must not be called
  /// while a drag is in flight (cancel first via [cancelReorder]).
  void moveItem(int from, int to) => _engine?.moveItem(from, to);

  /// Programmatically moves the entire section headed by [header] to
  /// post-removal index [to], reporting callbacks in the same order as
  /// [moveItem].
  ///
  /// Used by screen-reader actions and keyboard shortcuts on headers (see
  /// [MzReorderConfig.headerDragMovesSection]). Must not be called while a
  /// drag is in flight.
  void moveSection(int header, int to) => _engine?.moveSection(header, to);

  /// Immediately cancels any in-flight reorder drag without a settle
  /// animation.
  ///
  /// Omits [MzReorderConfig.onReorder] and fires
  /// [MzReorderConfig.onReorderEnd] with `cancelled: true`. Configuration-
  /// driven cancellations (disabling reorder, removing the sliver, or
  /// shrinking data past the dragged item) end silently without firing
  /// [MzReorderConfig.onReorderEnd].
  void cancelReorder() => _engine?.cancelReorder();

  @override
  void initState() {
    super.initState();
    _updateReorder();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_engine != null &&
        !TickerMode.valuesOf(context).enabled &&
        _engine!.isDragging) {
      _engine!.endDragForConfiguration();
    }
  }

  @override
  void didUpdateWidget(MzSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new delegate or layout instance alone does not cancel a drag:
    // consumers commonly build fresh ones every build although the rows
    // did not change, and canceling would tear in-flight drags whenever
    // the parent rebuilds for unrelated reasons (theme, animation tick,
    // ...). Changed rows, at the same count or not, show as another
    // compiled index (`!identical`): the engine follows the drag's rows
    // into it by their identity, and ends the drag when they are gone
    // (see `MzReorderEngine._onIndexReplaced`). The engine refreshes the
    // mounted items a new configuration changes: at once over the same
    // data, as the list places them when new data may still move them.
    _updateReorder(sameData: identical(widget.delegate, oldWidget.delegate));
  }

  // Creates, updates, or disposes the list's reorder engine for
  // MzSliver.reorder.
  void _updateReorder({bool sameData = true}) {
    final reorder = widget.reorder;
    if (reorder == null) {
      _engine?.dispose();
      _engine = null;
    } else {
      final engine = _engine ??= MzReorderEngine(this);
      if (reorder.enabled) {
        engine.attach(reorder, sameData: sameData);
      } else {
        engine.detach(sameData: sameData);
      }
    }
  }

  @override
  void dispose() {
    _traversalPolicy.dispose();
    _engine?.dispose();
    _engine = null;
    super.dispose();
  }

  // Handles keyboard reorder shortcuts and optional arrow-key focus traversal.
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final reorder = mzReorderKey(_activeEngine, event);
    if (reorder != .ignored) return reorder;
    return widget.focus.arrowKeyTraversal
        ? mzArrowFocusKey(
            event,
            pendingToken: () => _traversalPolicy.pendingToken,
          )
        : .ignored;
  }

  @override
  Widget build(BuildContext context) {
    final parentSemantics = MzSliverSemantics.maybeOf(context);
    final effectiveSemantics = MzSliverSemanticsResolver.merge(
      parentSemantics,
      widget.semantics,
    );
    final effectiveScopeId =
        widget.semanticsId ?? MzSliverSemantics.scopeIdOf(context);
    final raw = RawMzSliver(
      list: widget,
      vsync: this,
      reorderEngine: _engine,
      semantics: effectiveSemantics == null || effectiveSemantics.isDisabled
          ? null
          : effectiveSemantics,
      semanticsId: effectiveScopeId,
    );
    // Keep MzSliverSemantics fixed in the tree so toggling semantics never
    // remounts RawMzSliver or its stateful items.
    final Widget sliver = effectiveSemantics != null || effectiveScopeId != null
        ? MzSliverSemantics(
            resolver: effectiveSemantics ?? MzSliverSemanticsResolver.disabled,
            scopeId: effectiveScopeId,
            child: raw,
          )
        : MzSliverSemantics.empty(child: raw);
    // The keys' focus and the scope stay fixed whether reorder or arrow-key
    // traversal is on or off, so toggling them never remounts the sliver.
    return FocusTraversalGroup(
      policy: _traversalPolicy,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: _onKeyEvent,
        child: MzReorderScope(engine: _activeEngine, child: sliver),
      ),
    );
  }
}

/// Internal sliver render-object widget: the sliver of [list], whose
/// settings its element and render object read.
@internal
class RawMzSliver extends SliverWithKeepAliveWidget {
  const RawMzSliver({
    super.key,
    required this.list,
    required this.vsync,
    required this.reorderEngine,
    this.semantics,
    this.semanticsId,
  });

  /// The list this sliver lays out.
  final MzSliver list;

  /// The list's [State], whose tickers follow the [TickerMode] at the
  /// list: the layout transition's (as [AnimatedSize] passes its State to
  /// [RenderAnimatedSize.vsync]) and the one that runs mount pacing's
  /// work at the start of the frames after the one that deferred it.
  final TickerProvider vsync;

  /// Effective resolved semantics resolver, or `null` when none or disabled.
  final MzSliverSemanticsResolver? semantics;

  /// Effective semantics scope identifier for this sliver.
  final String? semanticsId;

  MzSliverChildDelegate get data => list.delegate;
  MzSliverLayout get layout => list.layout;
  SemanticIndexCallback? get semanticIndexCallback =>
      list.semanticIndexCallback;

  /// The list's reorder engine, which its rows register with: made with
  /// [MzSliver.reorder], null for a list that does not reorder.
  ///
  /// Its configuration is null while the list's reorder is off.
  final MzReorderEngine? reorderEngine;

  @override
  MzSliverElement createElement() => MzSliverElement(this);

  @override
  RenderMzSliver createRenderObject(covariant MzSliverElement context) {
    final renderObject = RenderMzSliver(
      data: data,
      layout: layout,
      pinChainSlidesIntoSibling: list.pinning.release == .slide,
      childManager: context,
      vsync: vsync,
    );
    updateRenderObject(context, renderObject);
    return renderObject;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderMzSliver renderObject,
  ) => renderObject.updateFrom(
    this,
    Directionality.maybeOf(context) ?? .ltr,
    animates: !(MediaQuery.maybeDisableAnimationsOf(context) ?? false),
  );
}

/// Item-local metadata for widgets inside a reorderable [MzSliver] row,
/// providing the enclosing item's [index] and [kind].
///
/// See also:
///
///  * [MzSliver.of], which looks up the enclosing [MzSliverState].
@immutable
class MzReorderableItemInfo {
  /// Creates an [MzReorderableItemInfo] for an item at [index] of [kind].
  const MzReorderableItemInfo({required this.index, required this.kind});

  /// Data index of the enclosing item.
  final int index;

  /// Classification of the enclosing item (plain item, header, or footer).
  final MzSliverItemKind kind;

  /// Returns the [MzReorderableItemInfo] for the enclosing reorderable item,
  /// or `null` if [context] is not inside a reorderable [MzSliver] or
  /// reordering is currently disabled.
  static MzReorderableItemInfo? maybeOf(BuildContext context) {
    if (MzReorderableItemState.maybeOf(context) case final state?) {
      return state.engine.isAttached
          ? MzReorderableItemInfo(index: state.index, kind: state.widget.kind)
          : null;
    }
    if (MzDragProxyScope.itemInfoOf(context) case final info?) {
      return MzReorderableItemInfo(index: info.index, kind: info.kind);
    }
    return null;
  }

  /// How the press that begins with [event] picks up the item around
  /// [context], or `null` when it does not.
  ///
  /// A long press recognizer inside the item wins over the pickup by a long
  /// press. One that leaves the press to it asks this as the pointer goes
  /// down.
  static MzItemPickup? pickupOf(BuildContext context, PointerDownEvent event) {
    final item = MzReorderableItemState.maybeOf(context);
    return item?.engine.pickupOf(item, event);
  }

  /// Returns the [MzReorderableItemInfo] for the enclosing reorderable item,
  /// throwing a [FlutterError] when none exists.
  ///
  /// See also:
  ///
  ///  * [maybeOf], which returns `null` instead of throwing.
  static MzReorderableItemInfo of(BuildContext context) =>
      maybeOf(context) ??
      (throw FlutterError.fromParts(<DiagnosticsNode>[
        ErrorSummary(
          'MzReorderableItemInfo.of() called with a context that is '
          'not inside an item of a reorderable MzSliver.',
        ),
        context.describeElement('The context used was'),
      ]));

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzReorderableItemInfo &&
          other.runtimeType == runtimeType &&
          other.index == index &&
          other.kind == kind);

  @override
  int get hashCode => Object.hash(index, kind);

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzReorderableItemInfo')}'
      '(index: $index, kind: $kind)';
}

/// A section header row for [MzSliver.list] that opens a group and optionally
/// sticks to the leading viewport edge while its group scrolls through.
///
/// See also:
///
///  * [MzSliverGroup], which pairs a header, children, and optional footer.
///  * [MzSliverFooter], the trailing counterpart to a header.
class MzSliverHeader extends StatelessWidget {
  /// Creates an [MzSliverHeader] displaying [child].
  const MzSliverHeader({super.key, this.pinned = true, required this.child});

  /// Whether the header pins to the leading edge while its section is visible.
  ///
  /// Defaults to `true`.
  final bool pinned;

  /// Widget rendered as the header content.
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// A section footer row for [MzSliver.list] that closes its group and
/// optionally sticks to the trailing viewport edge while that group is in
/// view.
///
/// See also:
///
///  * [MzSliverGroup], which pairs a header, children, and optional footer.
///  * [MzSliverHeader], the leading counterpart to a footer.
class MzSliverFooter extends StatelessWidget {
  /// Creates an [MzSliverFooter] displaying [child].
  const MzSliverFooter({super.key, this.pinned = true, required this.child});

  /// Whether the footer pins to the trailing edge while its section is visible.
  ///
  /// Defaults to `true`.
  final bool pinned;

  /// Widget rendered as the footer content.
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Declarative section container for [MzSliver.list] pairing a [header],
/// [children] (including nested groups), and an optional [footer].
///
/// [MzSliver.list] flattens groups into indexed rows during construction; an
/// [MzSliverGroup] must not be placed directly in a widget tree outside
/// [MzSliver.list].
///
/// See also:
///
///  * [MzSliver.list], which consumes [MzSliverGroup] entries.
///  * [MzSliverHeader] and [MzSliverFooter], the boundary widgets of a group.
class MzSliverGroup extends StatelessWidget {
  /// Creates an [MzSliverGroup] with [header], [children], and an optional
  /// [footer].
  const MzSliverGroup({
    super.key,
    required this.header,
    this.footer,
    required this.children,
  });

  /// Header row opening this group.
  final MzSliverHeader header;

  /// Optional footer row closing this group.
  final MzSliverFooter? footer;

  /// Rows belonging to this group, which may include nested [MzSliverGroup]
  /// entries.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => throw FlutterError(
    'MzSliverGroup is a row group of MzSliver.list, not a widget to '
    'build: pass it in MzSliver.list(children: ...).',
  );
}
