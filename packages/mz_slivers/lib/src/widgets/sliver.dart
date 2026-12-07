import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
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
import 'package:mz_slivers/src/widgets/mz_sliver_element.dart';
import 'package:mz_slivers/src/widgets/row_keeper.dart';
import 'package:mz_slivers/src/widgets/section_decoration.dart';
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

/// A sliver list with per-depth top-pinned headers, bottom-pinned footers,
/// and an opt-in drag-and-drop reorder pipeline. Drops into any
/// [CustomScrollView]; composes with sibling slivers.
///
/// The items come from a [delegate] ([MzSliverChildDelegate]), like
/// [SliverList.delegate], and the layout from a separate [layout]
/// ([MzSliverLayout]). Toggling between layout strategies (list ↔ grid,
/// responsive column counts, padding) **does not** rebuild items: only the
/// renderer lays out again.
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
/// Or, for a short list of widgets with groups:
///
/// ```dart
/// MzSliver.list(children: [
///   MzSliverGroup(
///     header: const MzSliverHeader(child: Text('Fruits')),
///     children: const [Text('Apple'), Text('Pear')],
///   ),
/// ])
/// ```
///
/// See also:
///
///  * [MzSliverState], reached with [MzSliver.of] or a [GlobalKey], which
///    scrolls the list to an item and moves items.
///  * [MzReorderConfig], the drag-and-drop configuration of [reorder].
///  * [SliverList] and [SliverGrid], Flutter's lists and grids without
///    pinned sections.
///  * [SliverReorderableList], Flutter's reorderable list.
class MzSliver extends StatefulWidget {
  /// Creates a sliver list of the items of [delegate], laid out by [layout].
  ///
  /// The three constructors repeat their parameters and asserts, as
  /// [ListView.new], [ListView.builder] and [ListView.custom] do.
  ///
  /// Pass [reorder] to enable drag-and-drop. The opt-in flags
  /// [addRepaintBoundaries], [addAutomaticKeepAlives], and
  /// [addSemanticIndexes] mirror [SliverChildBuilderDelegate].
  const MzSliver({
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
  }) : assert(semanticIndexOffset >= 0, 'semanticIndexOffset must be >= 0');

  /// Creates a sliver list of [itemCount] items built on demand by
  /// [itemBuilder], like [ListView.builder]
  /// ([MzSliverChildBuilderDelegate]).
  ///
  /// [itemKindBuilder] gives each item's kind: a plain item (the default), a
  /// header or a footer, at a group level ([MzSliverItemKind]). Give the
  /// items keys and a [findChildIndexCallback] when they can move: a moved
  /// item then keeps its element, its state and its measured height. Pass
  /// [revisionBuilder] to let unchanged mounted items keep their built widget
  /// across rebuilds.
  /// [itemExtent] declares the extent of every item (headers and
  /// footers measure), or [itemExtentBuilder] each item's; not both.
  /// [itemSectionBuilder] (with [itemKindBuilder]) tells each item's
  /// section start, so the list reads only the items it shows (and the
  /// section starts above them), not every item up front;
  /// [itemSectionEndBuilder] tells the footer of each item's section, for
  /// footers that pin ([MzSliverChildDelegate.sectionOf],
  /// [MzSliverChildDelegate.sectionEndOf]).
  ///
  /// As with [ListView.builder], a rebuild with new builder closures and
  /// the same [itemCount] and the same non-null [dataVersion] rebuilds only
  /// the items on screen: the kinds and declared extents are read again
  /// when there is no [dataVersion], when it changes, when [itemCount] or
  /// [itemExtent] changes, or when a row on screen gets another declared
  /// extent (a density switch); see
  /// [MzSliverChildDelegate.structureChanged]. Give a [dataVersion] that
  /// moves with the data so that a parent rebuild of a long list reads only
  /// the rows on screen.
  MzSliver.builder({
    super.key,
    required int itemCount,
    required IndexedWidgetBuilder itemBuilder,
    MzItemKindBuilder? itemKindBuilder,
    double? itemExtent,
    MzItemExtentBuilder? itemExtentBuilder,
    int? Function(int index)? itemSectionBuilder,
    int? Function(int index)? itemSectionEndBuilder,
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
  }) : assert(semanticIndexOffset >= 0, 'semanticIndexOffset must be >= 0'),
       delegate = MzSliverChildBuilderDelegate(
         childCount: itemCount,
         builder: itemBuilder,
         itemKindBuilder: itemKindBuilder,
         itemExtent: itemExtent,
         itemExtentBuilder: itemExtentBuilder,
         itemSectionBuilder: itemSectionBuilder,
         itemSectionEndBuilder: itemSectionEndBuilder,
         findChildIndexCallback: findChildIndexCallback,
         revisionBuilder: revisionBuilder,
         treeInfoBuilder: treeInfoBuilder,
         dataVersion: dataVersion,
       );

  /// Creates a sliver list of [children], like [ListView.new]
  /// ([MzSliverChildListDelegate]).
  ///
  /// [children] may hold [MzSliverGroup]s (a header, items and an optional
  /// footer, nested at will) and bare [MzSliverHeader]s and
  /// [MzSliverFooter]s besides plain widgets. Pass a new list when the
  /// items change.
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
  }) : assert(semanticIndexOffset >= 0, 'semanticIndexOffset must be >= 0'),
       delegate = MzSliverChildListDelegate(children);

  /// The items: how many, what each builds, and each item's kind and declared
  /// extent.
  ///
  /// A new delegate rebuilds the mounted items (except those whose
  /// [MzSliverChildDelegate.revisionOf] says they did not change); the items
  /// are indexed again only when
  /// [MzSliverChildDelegate.structureChanged] says so: a new count, or no
  /// held [MzSliverChildDelegate.dataVersion].
  final MzSliverChildDelegate delegate;

  /// The layout strategy.
  ///
  /// Swap freely — [MzListLayout] ↔ [MzGridLayout] ↔ custom subclasses
  /// of [MzSliverLayout]. Layout swaps mark the renderer for layout
  /// only; they do **not** trigger a widget rebuild cascade.
  final MzSliverLayout layout;

  /// Gives each item a repaint boundary of its own, as a
  /// [RepaintBoundary] would (with [addSemanticIndexes], one render object
  /// is both). Defaults to true.
  final bool addRepaintBoundaries;

  /// Wraps each item's build in an [AutomaticKeepAlive]. Defaults to true.
  /// Set false for pure read-only display lists to save one StatefulElement
  /// per item.
  final bool addAutomaticKeepAlives;

  /// Wraps each item's build in [IndexedSemantics]. Defaults to true.
  final bool addSemanticIndexes;

  /// Wraps each item's build in a [TickerMode] of its own, which follows
  /// the [TickerMode] above the list.
  ///
  /// The tickers of an item ([AnimationController]s of its
  /// [TickerProviderStateMixin] states: checkboxes, switches, progress
  /// indicators) then listen to the item's own ticker mode rather than to
  /// one notifier above the list, which keeps that notifier's listeners
  /// to one per item when items hold several tickers each. It costs every
  /// item a [State] and a [ValueNotifier]. Changing it remounts every
  /// mounted item, as changing [addRepaintBoundaries] does.
  ///
  /// Defaults to false: items' tickers follow the [TickerMode] above the
  /// list directly, as in a [SliverList].
  final bool addTickerModes;

  /// Added to each item's semantic index, as
  /// [SliverChildBuilderDelegate.semanticIndexOffset]. Defaults to 0.
  final int semanticIndexOffset;

  /// The semantic index of an item's widget, as
  /// [SliverChildBuilderDelegate.semanticIndexCallback]: return null to
  /// give the item no index. Null (the default) uses the item index.
  ///
  /// The callback is given the widget the item's builder built (the
  /// [MzSliverChildDelegate] item, header or footer builder, or the placeholder
  /// while the item shows one) and the item index, as
  /// [SliverChildBuilderDelegate] gives it the child it built. It runs
  /// whenever the item's content builds.
  ///
  /// Only used with [addSemanticIndexes]. Setting it or clearing it
  /// remounts every mounted item, as changing [addSemanticIndexes] does.
  /// A new callback rebuilds the mounted items (their content too, unless
  /// [MzSliverChildDelegate.revisionOf] keeps it), as a new
  /// [SliverChildBuilderDelegate] rebuilds a [SliverList]'s children: keep
  /// it the same function (a method tear-off or a top-level function)
  /// across rebuilds.
  final SemanticIndexCallback? semanticIndexCallback;

  /// How the list takes part in focus traversal: [FocusTraversalOrder]
  /// wrappers, moving the focus of a removed item, one Tab stop, and arrow
  /// keys; see [MzSliverFocus].
  ///
  /// Defaults to `const MzSliverFocus()`: the focus of a removed item moves
  /// to a neighbour, every focusable node of the items is a Tab stop, and no
  /// item is wrapped.
  final MzSliverFocus focus;

  /// How the pinned headers and footers hold and let go: when the leading
  /// pin chain releases, and whether items are clipped at the pinned edges;
  /// see [MzSliverPinning].
  ///
  /// Defaults to `const MzSliverPinning()`: the chain holds until the list's
  /// content has scrolled out, and scrolling items clip at the pinned edges.
  final MzSliverPinning pinning;

  /// Keeps visible content still when items are inserted or removed above
  /// it: after a data change, the first visible non-pinned item keeps its
  /// position on screen (like CSS scroll anchoring). Use for live feeds,
  /// chat history loading above, or collapsing sections above the viewport.
  ///
  /// Skipped while the list is scrolled to its start, so new items there
  /// stay visible. The anchor is a mounted row, followed by its key.
  ///
  /// Defaults to false.
  final bool scrollAnchoring;

  /// Animates items to their new places when [layout] changes (list ↔ grid
  /// ↔ masonry, column count, spacing): each visible item slides from where
  /// it was painted, while laid out once at its final size. Frames only
  /// repaint the sliver. Items that come into view slide in from where the
  /// old layout placed them, and items that leave stay mounted until they
  /// have slid out, so the visible set moves together; pinned items do not
  /// move.
  ///
  /// The style's [AnimationStyle.duration] is how long the slide takes, and
  /// its [AnimationStyle.curve] (default [Curves.easeInOut]) how it eases.
  /// Its reverse duration and curve are not used: a change back is a new
  /// transition. A style without a duration (or [AnimationStyle.noAnimation])
  /// switches at once.
  ///
  /// Defaults to null, which switches at once.
  final AnimationStyle? layoutTransition;

  /// Decoration painted behind every section; null for none. A
  /// [MzSectionDecoration] carries any [Decoration] (a color, rounded
  /// corners, borders, gradients, shadows, images), margins around the
  /// decorated area, and whether the header and footer are covered.
  /// Painted by the sliver with one cached painter per section, under every
  /// item; nested sections paint over their parents. Items keep their layout
  /// and pinned headers paint over the decoration as it scrolls.
  ///
  /// Both pinned and non-pinning
  /// section starts are decorated, and only sections in view are painted.
  /// A section ends at its last item: trailing items before the next
  /// section start that name an outer section are left out.
  ///
  /// One decoration for every section (`MzSectionDecoration(...)`), or
  /// one per section ([MzSectionDecoration.builder], resolved for the
  /// sections in view as they paint), as Flutter's
  /// `WidgetStateProperty.all` and `WidgetStateProperty.resolveWith`.
  /// Return equal decorations from a builder (const, or cached) so
  /// painters are reused.
  final MzSectionDecoration? sectionDecoration;

  /// Empty space laid out around the parts of each section; null (the
  /// default) for none. Unlike a decoration's margin, [MzSectionSpacing]
  /// moves the items: a card can sit apart from its header or from the next
  /// section. Space a section decoration leaves out stays unpainted.
  ///
  /// One spacing for every section (`MzSectionSpacing(...)`), or one per
  /// section ([MzSectionSpacing.builder]), as [sectionDecoration]. Each
  /// section is resolved as its start is read; new spacing on a rebuild is
  /// asked for each section as it lays out (see
  /// [MzSectionSpacing.builder]).
  final MzSectionSpacing? sectionSpacing;

  /// Bars painted in visible items whose content is not built yet, when
  /// [pacing] has no [MzMountPacing.placeholderBuilder]: with [pacing],
  /// during a scrollbar thumb drag or a fast fling, items are paced and would
  /// otherwise be blank until they fill in. Painted by the sliver from item
  /// extents (no widgets), so it costs about as much as blank.
  ///
  /// Defaults to null, which paints nothing there.
  final MzSliverSkeleton? skeleton;

  /// Reorder configuration. When non-null, items become draggable per the
  /// config's hooks.
  ///
  /// Each item then sits in a reorder wrapper that takes the drag, so giving
  /// or removing a configuration remounts the mounted items, as changing
  /// [addRepaintBoundaries] does. To turn dragging off and on while the
  /// items keep their state, keep a configuration and set its
  /// [MzReorderConfig.enabled].
  ///
  /// Defaults to null: the list does not reorder, its items carry no reorder
  /// wrapper, and no reorder code paths run.
  final MzReorderConfig? reorder;

  /// Spreads the mounting of items over frames; see [MzMountPacing].
  ///
  /// The items a paced list drops may be kept a few frames before they
  /// unmount (parked), and the items [itemReuse] keeps for other items
  /// are parked too. A parked item is as if unmounted: it does not paint,
  /// take pointer events or report semantics, the list moves the focus out
  /// of it, and the arrow keys never move the focus into it. Its content
  /// sits under a [TickerMode] that is disabled, as under an [Offstage]:
  /// a widget in it that would request the focus on its own asks
  /// `TickerMode.getValuesNotifier(context).value.enabled` first, and a
  /// reveal of the item ([MzSliverState.revealIndex]) brings it back
  /// built again.
  ///
  /// Defaults to null: like a [SliverList], the list mounts the items that
  /// come into its cache area in the frame they come, unmounts the items
  /// that leave at once, and its items carry no mount timer. Giving or
  /// removing pacing remounts the mounted items.
  final MzMountPacing? pacing;

  /// Gives the items that leave the list to the items that come into view,
  /// instead of unmounting the ones and mounting the others; see
  /// [MzSliverItemReuse].
  ///
  /// A far jump or a fling then updates items with new data rather than
  /// building new ones. Which items may take each other's widgets is
  /// [MzSliverItemReuse.reuseKeyOf] (by default every unpinned item).
  /// Reused items keep their [State]s: use it for items whose state follows
  /// their widget.
  ///
  /// Turning it on or off remounts the mounted items, as changing
  /// [addRepaintBoundaries] does.
  ///
  /// Defaults to null: items mount and unmount as they come and go, and no
  /// reuse code runs.
  final MzSliverItemReuse? itemReuse;

  /// Corrects the estimated extent of items not measured yet gently, so the
  /// scrollbar thumb does not jump while the user scrolls over items that
  /// measure their own extent, and lays the list out from its end when the
  /// scroll offset is at the end; see [MzExtentEasing].
  ///
  /// Items always sit where layout puts them: only the scroll extent the
  /// list reports eases.
  ///
  /// Defaults to null: the list reports its estimated extent as it
  /// changes, and no easing code runs.
  final MzExtentEasing? extentEasing;

  /// Paint-only configuration for tree and conversation-thread connector
  /// lines rendered directly onto the sliver canvas; see [MzTreeGuides].
  ///
  /// Defaults to null (zero widgets, zero overhead).
  final MzTreeGuides? treeGuides;

  /// The index of the item of the nearest [MzSliver] that holds
  /// [context], as the list last placed it: after a data update and before
  /// the list builds again, the item's index in the data before the
  /// update. Null when [context] has no render object yet, is in no item,
  /// or is in a parked one (its [TickerMode] is muted).
  ///
  /// For a hand-off by place (the item now in a place that showed one the
  /// update hid). A static, not a method of [MzSliverState]: it
  /// reads the item [context] is in, which the list does not know.
  static int? indexOf(BuildContext context) {
    final renderObject = context.findRenderObject();
    if (renderObject == null) return null;
    return RenderMzSliver.itemAncestor(renderObject)?.itemIndex ??
        MzDragProxyScope.itemInfoOf(context)?.index;
  }

  /// The state of the nearest [MzSliver] that encloses [context], like
  /// [SliverReorderableList.of]: it scrolls the list to an item
  /// ([MzSliverState.revealIndex], [MzSliverState.ensureVisible]), tells
  /// which items show and moves items ([MzSliverState.moveItem]).
  ///
  /// Use it from a descendant of the list (an item, say). From above the
  /// list, give the list a [GlobalKey] of [MzSliverState] and use its
  /// [GlobalKey.currentState], as with a [SliverReorderableList].
  ///
  /// This method does not create a dependency: the caller is not rebuilt
  /// when the list changes. Call it from callbacks, not to build with.
  ///
  /// Throws a [FlutterError] when there is no enclosing [MzSliver].
  ///
  /// See also:
  ///
  ///  * [maybeOf], which returns null instead of throwing.
  ///  * [SliverReorderableList.of], which reaches its state the same way.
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

  /// The state of the nearest [MzSliver] that encloses [context], or null
  /// when there is none.
  ///
  /// Like [of], this does not make the caller depend on the list.
  ///
  /// See also:
  ///
  ///  * [of], which throws when there is no enclosing list.
  static MzSliverState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<MzSliverState>() ??
      MzDragProxyScope.hostOf(context);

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
      ..add(
        DiagnosticsProperty<AnimationStyle>(
          'layoutTransition',
          layoutTransition,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzSectionDecoration>(
          'sectionDecoration',
          sectionDecoration,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzSectionSpacing>(
          'sectionSpacing',
          sectionSpacing,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzSliverSkeleton>(
          'skeleton',
          skeleton,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzReorderConfig>(
          'reorder',
          reorder,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzMountPacing>(
          'pacing',
          pacing,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzSliverItemReuse>(
          'itemReuse',
          itemReuse,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzExtentEasing>(
          'extentEasing',
          extentEasing,
          defaultValue: null,
        ),
      );
  }
}

/// The state of an [MzSliver], which [MzSliver.of] returns: it scrolls the
/// list to an item, tells which items show, moves items without a drag and
/// reports the drag in flight, as [SliverReorderableListState] does for a
/// [SliverReorderableList].
///
/// It owns the list's reorder engine, made only while the list has a
/// [MzSliver.reorder], as [SliverReorderableListState] holds its drag.
///
/// From above the list, reach it with a [GlobalKey]:
///
/// {@tool snippet}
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
/// {@end-tool}
///
/// Items move without a pointer too: from a screen reader's move actions
/// and, for the item that holds the keyboard focus, with Alt+Arrow keys
/// (Option+Arrow on macOS) toward the previous or the next item, and
/// Alt+Home and Alt+End to the start and the end, as the WAI-ARIA
/// rearrangeable listbox does. Both go through [moveItem] (or
/// [moveSection] for a header that moves its section).
class MzSliverState extends State<MzSliver>
    with TickerProviderStateMixin<MzSliver> {
  /// Pin-aware focus traversal for the list's items. Held for the life of
  /// the state: a new policy on every build would make the enclosing
  /// [FocusTraversalGroup] drop its directional history.
  late final MzPinAwareTraversalPolicy _traversalPolicy =
      MzPinAwareTraversalPolicy(
        tabStopOf: () => mounted ? widget.focus.tabStop : null,
      );

  RenderMzSliver? get _renderSliver {
    if (!mounted) return null;
    final renderObject = context.findRenderObject();
    return renderObject is RenderMzSliver ? renderObject : null;
  }

  /// The list's reorder engine: made with [MzSliver.reorder], disposed
  /// when the list loses it. Null for a list that does not reorder.
  MzReorderEngine? _engine;

  /// [_engine] while the list's reorder is on ([MzReorderConfig.enabled]).
  MzReorderEngine? get _activeEngine =>
      _engine?.isAttached ?? false ? _engine : null;

  /// Scrolls so item [index] lands between the pin chains, whether or not
  /// the item is built. Use it to bring an item into view before focusing
  /// something inside it.
  ///
  /// With [alignment] null the list scrolls the least distance that shows
  /// the item. Otherwise the item is placed that fraction of the way down
  /// the unobstructed band: 0 just below the pinned headers, 0.5 centered,
  /// 1 at the bottom (clamped to the scroll range). Like
  /// [ScrollPosition.ensureVisible], values outside 0..1 extrapolate past
  /// the band's edges by that fraction of the band's free space: -0.1 puts
  /// the item partly under the pinned headers, 1.1 partly over the pinned
  /// footers or off screen. [alignment] must be finite.
  ///
  /// The first move may target estimated offsets (items without a declared
  /// extent that were never measured). Once the layout at the new position
  /// has measured the item and its neighbours, the list corrects the scroll
  /// position over the next frames (after the animation when [duration] is
  /// non-zero) so the item lands where requested.
  ///
  /// Once the list's own scroll view shows the item (or can scroll no
  /// further, as a shrink-wrapped list cannot), the enclosing scroll views
  /// scroll the least distance that shows it, as with
  /// [RenderObject.showOnScreen]: a shrink-wrapped list in a page that
  /// scrolls as a whole scrolls the page. Slivers pinned before the list in
  /// its scroll view (a pinned `SliverAppBar`, a [NestedScrollView] header
  /// through its [SliverOverlapInjector]) keep the item clear of them, as
  /// in [RenderViewportBase.getOffsetToReveal].
  ///
  /// Asked while the frame builds or lays out (a widget's build, a
  /// `LayoutBuilder`'s builder above the list), before the list lays out in
  /// that frame, it starts no scroll there: the list's layout places the
  /// item in that frame (an animation starts with it), and the enclosing
  /// scroll views follow after the frame, as [EditableText] shows its
  /// caret on screen.
  ///
  /// The returned future completes when the item has landed, as
  /// [Scrollable.ensureVisible]'s does: once the last correction placed it
  /// (after the animation when [duration] is non-zero). It also completes
  /// when the reveal stops early: a newer reveal of this list replaced it,
  /// a scroll it did not start (the user's drag, another animation) took
  /// over, the item went away, or the list left the tree.
  ///
  /// When there is nothing to scroll, the future completes at once and
  /// nothing moves: the list is not laid out in a scroll view yet, or
  /// [index] is not an item of the data the list last laid out (as with
  /// new data the list has not built yet). Asked as the tree builds, with
  /// the data that brings the item (a parent that builds the list with new
  /// items reveals one of them), the list's layout in that frame still
  /// reveals it; asked between frames, the index is revealed by asking
  /// again after the build that makes it valid, or from a layout callback
  /// above the list.
  ///
  /// The reveal moves nothing where it is asked: the list's next layout,
  /// which it marks, makes its first move (a scroll offset correction, as
  /// [RenderSliverList] corrects an estimate, or the start of the
  /// animation), so it shows in the frame it would show in had it scrolled
  /// at once. A list in another scroll view shows in that one a frame
  /// later: a layout moves only its own viewport.
  Future<void> revealIndex(
    int index, {
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
    double? alignment,
  }) {
    assert(
      alignment == null || alignment.isFinite,
      'revealIndex alignment must be finite, got $alignment.',
    );
    final sliver = _renderSliver;
    if (sliver == null || !sliver.canReveal || index < 0) return Future.value();
    return sliver.revealItem(
      index,
      duration: duration,
      curve: curve,
      alignment: alignment,
    );
  }

  /// Pin-aware analogue of [Scrollable.ensureVisible]: scrolls so the item
  /// of this list that holds [context] lands in the unobstructed band
  /// between the pin chains, placed by [alignment] as in [revealIndex]
  /// (null scrolls the least distance that shows it).
  ///
  /// You rarely need to call this: the list already handles Tab traversal,
  /// caret reveal, click-to-focus and [RenderObject.showOnScreen]. Use it
  /// after a raw [FocusNode.requestFocus] into an off-screen item, which
  /// bypasses all of those: `MzSliver.of(context).ensureVisible(context)`
  /// from an item.
  ///
  /// The returned future completes as [revealIndex]'s does; at once when
  /// [context] is not inside an item of this list.
  Future<void> ensureVisible(
    BuildContext context, {
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
    double? alignment,
  }) {
    assert(
      alignment == null || alignment.isFinite,
      'ensureVisible alignment must be finite, got $alignment.',
    );
    final sliver = _renderSliver;
    if (sliver == null) return Future.value();
    return revealInEnclosingMzSliver(
          context,
          duration: duration,
          curve: curve,
          alignment: alignment,
          sliver: sliver,
        ) ??
        Future.value();
  }

  /// The indices of the first and the last item of this list that show
  /// between its pinned items, as the list last laid out: after a data
  /// update and before the list lays out again, indices of the data before
  /// the update. Null when the list has no items or has not laid out.
  ///
  /// For a hand-off by the place the user sees (the item now at the top of
  /// the view). Two binary searches over the items' offsets. With [whole],
  /// the first item is the first whose start shows: the items the view's
  /// leading edge (or the pinned items) cuts are left out while a later
  /// item shows, so focusing it scrolls nothing. With [underPinned], the
  /// first item is the one at the view's leading edge, under the pinned
  /// items there (the section whose headers stick at the top).
  ({int first, int last})? visibleRange({
    bool whole = false,
    bool underPinned = false,
  }) => _renderSliver?.visibleRange(whole: whole, underPinned: underPinned);

  /// The list's active reorder configuration ([MzSliver.reorder] while it
  /// is enabled), or `null` when the list does not reorder.
  MzReorderConfig? get reorderConfig => _engine?.config;

  /// Whether a drag is in flight (between pickup and drop / cancel).
  ///
  /// The list tells nothing as it changes: follow a drag with
  /// [MzReorderConfig.onReorderStart], [MzReorderConfig.onReorderUpdate],
  /// [MzReorderConfig.onReorderEnd] and [MzReorderConfig.onReorder].
  bool get isDragging => _engine?.isDragging ?? false;

  /// Index of the item currently being dragged, or `null`.
  int? get sourceIndex => _engine?.session?.index;

  /// Index where the dragged item *would land if dropped now*, before
  /// post-removal adjustment.
  ///
  /// `null` when no drag is in flight. Equal to [sourceIndex] when the
  /// proxy is over the source itself.
  int? get insertIndex => _engine?.insertIndex;

  /// The source item's measured size at drag start, or `null` when no
  /// drag is in flight.
  Size? get sourceItemSize => _engine?.session?.itemSize;

  /// The dragged proxy's top-left in **global** coordinates, or `null`.
  Offset? get proxyOrigin => _engine?.session?.proxyOrigin;

  /// The scroll axis of the list, or `null` when no drag is in flight.
  Axis? get scrollDirection => _engine?.session?.scrollDirection;

  /// `true` when the scrollable's axis direction is reversed, or `null`
  /// when no drag is in flight.
  bool? get reverse => _engine?.session?.reverse;

  /// Every item the drag in flight moves, in ascending order (see
  /// [MzReorderConfig.dragSetOf] and
  /// [MzReorderConfig.headerDragMovesSection]), or `null` when no drag is
  /// in flight. The list is unmodifiable.
  List<int>? get dragIndices => _engine?.session?.dragSet;

  /// The drop a release now would commit, with its neighbours and section
  /// ([MzReorderDrop]), or `null` when no drag is in flight or the drop
  /// would not move anything.
  MzReorderDrop? get currentDrop => _engine?.currentDrop;

  /// Where the indicator currently renders. `null` if no drag in flight
  /// or if the proxy is over the source's own item (drop would no-op).
  MzReorderTarget? get currentTarget => _engine?.currentTarget;

  /// Starts tracking [event] with [recognizer] to pick up the item at
  /// [index] once the recognizer accepts the gesture, like
  /// [SliverReorderableListState.startItemDragReorder].
  ///
  /// The drag handles and the item's long press call this; call it from a
  /// custom handle's `Listener.onPointerDown`. [index] must be an item that
  /// is on screen of a list whose reorder is on. The list owns
  /// [recognizer] from here on and disposes it.
  ///
  /// Dedupes by press: when a handle and the item body both fire for one
  /// pointer down (handle inside body), the first request wins. A later
  /// press replaces a pickup that never started, even with the same
  /// pointer id (a mouse may reuse it): a tap that another recognizer won
  /// leaves its pickup behind without telling the list.
  void startDragRequest({
    required int index,
    required PointerDownEvent event,
    required MultiDragGestureRecognizer recognizer,
  }) {
    final engine = _engine;
    if (engine == null) return recognizer.dispose();
    engine.startDragRequest(index: index, event: event, recognizer: recognizer);
  }

  /// Moves the item at [from] to [to], bypassing the drag UI, and reports
  /// it as a drop would: [MzReorderConfig.onReorderStart], then
  /// [MzReorderConfig.onReorder] and [MzReorderConfig.onReorderEnd].
  /// Wired by the screen-reader move
  /// actions and the keyboard moves. With a
  /// [MzReorderConfig.semanticAnnouncementBuilder], it announces the
  /// [MzReorderSemanticEvent.drop] only, as there is no pickup to narrate.
  ///
  /// [to] is counted after the item is removed, as
  /// [MzReorderDrop.toIndex] is. Both indices must be indices of this
  /// list, whose reorder must be on (`0 <= index < itemCount`); the item
  /// at [from] need not be on screen.
  ///
  /// The move does not consult [MzReorderConfig.canDrag],
  /// [MzReorderConfig.canDropTo], [MzReorderConfig.canMoveTo] or
  /// [MzReorderConfig.rangeOf], and moves a header alone: use
  /// [moveSection] to move a section. Must not be called while a drag is
  /// in flight; call [cancelReorder] first.
  void moveItem(int from, int to) => _engine?.moveItem(from, to);

  /// Moves the section headed by the header at [header] (see
  /// [MzReorderConfig.headerDragMovesSection]), bypassing the drag UI.
  /// [to] is the header's index after the move, counted with the section
  /// removed, as [MzReorderDrop.toIndex] is. Wired by the screen-reader
  /// move actions and the keyboard moves on headers.
  ///
  /// Reports the move as a drop would, in the same order as [moveItem].
  /// Must not be called while a drag is in flight.
  void moveSection(int header, int to) => _engine?.moveSection(header, to);

  /// Cancels any in-flight drag at once, without the slide back. No
  /// [MzReorderConfig.onReorder] fires; [MzReorderConfig.onReorderEnd]
  /// fires, cancelled. Call it from an event (a key, a
  /// button, a timer), as a drag's own end comes.
  ///
  /// A drag the list's configuration cancels (reorder turned off, the
  /// list removed or its data shrunk past the dragged item, mid-drag) the
  /// list ends itself, as configured state: no
  /// [MzReorderConfig.onReorderEnd] and no announcement, as
  /// `SliverReorderableList` ends a drag its new item count or its
  /// disposal cancels. Read [isDragging] as you build.
  void cancelReorder() => _engine?.cancelReorder();

  @override
  void initState() {
    super.initState();
    _updateReorder();
  }

  @override
  void didUpdateWidget(MzSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new delegate or layout instance alone does not cancel a drag:
    // consumers commonly build fresh ones every build although the rows
    // did not change, and cancelling would tear in-flight drags whenever
    // the parent rebuilds for unrelated reasons (theme, animation tick,
    // ...). Changed rows, at the same count or not, show as another
    // compiled index (`!identical`): the engine follows the drag's rows
    // into it by their identity, and ends the drag when they are gone
    // (see `MzReorderEngine._onIndexReplaced`). The engine refreshes the
    // mounted items a new configuration changes: at once over the same
    // data, as the list places them when new data may still move them.
    _updateReorder(sameData: identical(widget.delegate, oldWidget.delegate));
  }

  /// Makes, configures or ends the list's reorder engine for
  /// [MzSliver.reorder]: made with a configuration, attached while it is
  /// enabled, detached while it is not, disposed without one.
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

  /// The reorder keys ([mzReorderKey]) and optional arrow focus keys
  /// ([mzArrowFocusKey]) of this list's rows.
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final reorder = mzReorderKey(_activeEngine, event);
    if (reorder != .ignored) return reorder;
    return widget.focus.arrowKeyTraversal ? mzArrowFocusKey(event) : .ignored;
  }

  @override
  Widget build(BuildContext context) {
    // The keys' focus and the scope stay fixed whether reorder or arrow-key
    // traversal is on or off, so toggling them never remounts the sliver.
    return FocusTraversalGroup(
      policy: _traversalPolicy,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: _onKeyEvent,
        child: MzReorderScope(
          engine: _activeEngine,
          child: RawMzSliver(list: widget, vsync: this, reorderEngine: _engine),
        ),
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
  });

  /// The list this sliver lays out.
  final MzSliver list;

  /// The list's [State], whose tickers follow the [TickerMode] at the
  /// list: the layout transition's (as [AnimatedSize] passes its State to
  /// [RenderAnimatedSize.vsync]) and the one that runs mount pacing's
  /// work at the start of the frames after the one that deferred it.
  final TickerProvider vsync;

  MzSliverChildDelegate get data => list.delegate;
  MzSliverLayout get layout => list.layout;
  SemanticIndexCallback? get semanticIndexCallback =>
      list.semanticIndexCallback;

  /// The list's reorder engine, which its rows register with: made with
  /// [MzSliver.reorder], null for a list that does not reorder. Its
  /// configuration is null while the list's reorder is off.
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
  ) => renderObject.updateFrom(this, Directionality.maybeOf(context) ?? .ltr);
}

/// Item-local info for code running inside an item's content: the item's
/// index and kind in the enclosing reorderable [MzSliver], found from
/// the item's reorder wrapper above the content. The list's state is
/// [MzSliver.of].
@immutable
class MzReorderableItemInfo {
  /// Creates item info.
  const MzReorderableItemInfo({required this.index, required this.kind});

  /// Index of the item this context is descended from.
  final int index;

  /// The item's kind: a plain item, a header or a footer, and its level.
  final MzSliverItemKind kind;

  /// Resolves item info, or `null` if [context] isn't inside an item of a
  /// reorderable list (or reorder is currently disabled).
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

  /// Like [maybeOf], but throws a [FlutterError] when [context] is not
  /// inside an item of a reorderable list.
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

/// A group header row of `MzSliver.list`: it opens a group, and, when
/// [pinned], sticks to the leading edge of the viewport while its group
/// scrolls through.
class MzSliverHeader extends StatelessWidget {
  /// Creates a header row showing [child].
  const MzSliverHeader({super.key, this.pinned = true, required this.child});

  /// Whether the header sticks to the leading edge.
  final bool pinned;

  /// The header's content.
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// A group footer row of `MzSliver.list`: it closes the group of the
/// [MzSliverGroup] (or bare [MzSliverHeader]) it belongs to and, when
/// [pinned], sticks to the trailing edge of the viewport while that group
/// is in view.
class MzSliverFooter extends StatelessWidget {
  /// Creates a footer row showing [child].
  const MzSliverFooter({super.key, this.pinned = true, required this.child});

  /// Whether the footer sticks to the trailing edge.
  final bool pinned;

  /// The footer's content.
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// A group of `MzSliver.list`: a [header], its [children] (which may
/// hold nested groups) and an optional [footer]. The list flattens it into
/// rows once; the group widget itself is never built.
class MzSliverGroup extends StatelessWidget {
  /// Creates a group.
  const MzSliverGroup({
    super.key,
    required this.header,
    this.footer,
    required this.children,
  });

  /// The row that opens the group.
  final MzSliverHeader header;

  /// The row that closes the group, if any.
  final MzSliverFooter? footer;

  /// The group's rows, nested groups included.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => throw FlutterError(
    'MzSliverGroup is a row group of MzSliver.list, not a widget to '
    'build: pass it in MzSliver.list(children: ...).',
  );
}
