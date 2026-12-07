/// @docImport 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
/// @docImport 'package:mz_slivers/src/reorder/handle.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/reorder/types.dart';

/// Default opaque light surface fallback (light surface / white).
const Color _kLightSurface = Color(0xFFFFFFFF);

/// Default opaque dark surface fallback (dark surface).
const Color _kDarkSurface = Color(0xFF141218);

/// Transparent color literal.
const Color _kTransparent = Color(0x00000000);

/// Resolves an opaque background surface color for [context] using only
/// `package:flutter/widgets.dart` primitives: walks up ancestor elements for
/// an opaque [ColoredBox], [PhysicalModel], [PhysicalShape], or [DecoratedBox]
/// (`BoxDecoration.color`), falling back to platform brightness.
@internal
Color mzResolveSurfaceColor(BuildContext context) {
  Color? found;
  context.visitAncestorElements((element) {
    final color = switch (element.widget) {
      ColoredBox(:final color) => color,
      PhysicalModel(:final color) => color,
      PhysicalShape(:final color) => color,
      DecoratedBox(decoration: BoxDecoration(:final color?)) => color,
      _ => null,
    };
    if (color != null && color.a >= 1.0) {
      found = color;
      return false;
    }
    return true;
  });
  if (found != null) return found!;
  return MediaQuery.maybePlatformBrightnessOf(context) == Brightness.dark
      ? _kDarkSurface
      : _kLightSurface;
}

// ============================================================================
// Reorder configuration
// ============================================================================

/// Reorder configuration — pass to `MzSliver(reorder: ...)` to enable
/// drag-and-drop.
///
/// All visual feedback during a drag is renderer-level — gap displacement,
/// source-item paint mode, and drop indicator. The item's `build()` is NOT
/// re-run on pickup, drop, gap shift, or indicator target change.
///
/// A move reports its events with the names [SliverReorderableList]
/// uses: [onReorderStart] with the picked item's index, [onReorderUpdate]
/// each time the drop a drag would make changes, [onReorder] with the
/// committed drop ([MzReorderDrop]), then [onReorderEnd] once with how the
/// move ended ([MzReorderEnd]: dropped, cancelled, or back in place). A
/// move that drops nothing (a cancel, or a drop where it started) is one
/// where [onReorder] is not called. The app decides what a drop
/// means: the list moves nothing itself, and reports one drop for every
/// move, of one item, of several ([dragSetOf]) or of a section
/// ([headerDragMovesSection]).
///
/// Pressing Escape during a pointer drag cancels it, wherever the focus
/// is: the dragged item slides back to where it came from, [onReorder] is
/// not called and [onReorderEnd] fires, cancelled, and the rest of the
/// gesture is ignored until the pointer lifts.
///
/// {@tool snippet}
/// A list whose rows reorder and whose headers stay put:
///
/// ```dart
/// MzSliver(
///   delegate: delegate,
///   reorder: MzReorderConfig(
///     canDrag: (index) => !rows[index].isHeader,
///     onReorder: (drop) => setState(() {
///       rows.insert(drop.toIndex, rows.removeAt(drop.fromIndex));
///     }),
///   ),
/// )
/// ```
/// {@end-tool}
///
/// ## Differences from [ReorderableList]
///
///  * [onReorder] receives an [MzReorderDrop], whose
///    [MzReorderDrop.toIndex] is counted *after* the moved items are
///    removed (Flutter's [ReorderCallback] counts `newIndex` before).
///  * [onReorderEnd] receives how the move ended ([MzReorderEnd]: the
///    moved item's *source* index, the committed drop or a cancel; Flutter's
///    receives the drop index), fires after [onReorder], and also when the
///    move is cancelled (Flutter's does not).
///
/// See also:
///
///  * [MzSliverState], which drives the drag and moves items
///    programmatically.
///  * [MzDragHandle] (and [MzDragHandle.longPress]), which pick an item up from
///    a part of it.
///  * [ReorderableList] and [SliverReorderableList], Flutter's reorderable
///    lists.
///  * [ReorderableDragStartListener] and
///    [ReorderableDelayedDragStartListener], Flutter's drag handles.
@immutable
class MzReorderConfig with Diagnosticable {
  /// Creates a reorder configuration.
  ///
  /// An enabled configuration needs [onReorder]. Every other parameter has
  /// a sensible default.
  const MzReorderConfig({
    this.enabled = true,
    this.onReorder,
    this.onReorderStart,
    this.onReorderUpdate,
    this.onReorderEnd,
    this.canDrag,
    this.canDropTo,
    this.canMoveTo,
    this.allowDropInto = false,
    this.onDropIntoHover,
    this.rangeOf,
    this.dragSetOf,
    this.headerDragMovesSection = true,
    this.longPressEnabled,
    this.proxyDecorator,
    this.dragSourceMode = MzDragSourceMode.hidden,
    this.dragSourceOpacity = 0.4,
    this.dropIndicator,
    this.sectionDropIndicator,
    this.dragBoundaryProvider,
    this.semanticAnnouncementBuilder,
    this.semanticActionsOnChild = false,
    this.motion = const MzReorderMotion(),
  }) : assert(
         !enabled || onReorder != null,
         'MzReorderConfig needs onReorder to report drops.',
       ),
       assert(
         dragSourceOpacity >= 0.0 && dragSourceOpacity <= 1.0,
         'dragSourceOpacity must be between 0.0 and 1.0',
       );

  /// English announcements for every [MzReorderSemanticEvent], for
  /// [semanticAnnouncementBuilder]: "Picked up item at position 2",
  /// "Moving to position 5" (once the target holds still), "Moved item to
  /// position 5", and "Reorder cancelled, item returned to position 2".
  ///
  /// Positions count from one and, like the indices they come from, count
  /// every item, headers and footers included. Use a builder of your own
  /// for other languages or numbering.
  static String? englishAnnouncements(
    MzReorderSemanticEvent event,
    int sourceIndex,
    int? destinationIndex,
  ) => switch (event) {
    .pickup => 'Picked up item at position ${sourceIndex + 1}',
    .move =>
      destinationIndex != null
          ? 'Moving to position ${destinationIndex + 1}'
          : null,
    .drop =>
      destinationIndex != null
          ? 'Moved item to position ${destinationIndex + 1}'
          : null,
    .cancel =>
      'Reorder cancelled, item returned to position ${sourceIndex + 1}',
  };

  /// Whether the items can be dragged now.
  ///
  /// A list given a disabled configuration keeps its rows' reorder
  /// wrappers, inert: no item picks up and no move actions reach a screen
  /// reader. Turning it on or off keeps the mounted rows and their state,
  /// where giving or removing the whole configuration remounts them. A
  /// disabled configuration needs no [onReorder].
  ///
  /// Defaults to true.
  final bool enabled;

  /// Called with every committed drop: the moved items
  /// ([MzReorderDrop.indices]), the gap, its neighbours and its section,
  /// between items or into one ([allowDropInto]). A move of one item, of the
  /// items of [dragSetOf] and of a whole section a header moves
  /// ([headerDragMovesSection]) each report one drop, as
  /// [SliverReorderableList.onReorderItem] reports one move. The list moves
  /// nothing itself: the app moves its items.
  ///
  /// [MzReorderDrop.toIndex] is where the first moved item lands, counted
  /// *after* the moved items are removed, matching
  /// [ReorderableList.onReorderItem], so one item moves with
  /// `list.insert(drop.toIndex, list.removeAt(drop.fromIndex))` as it is.
  /// (Unlike the legacy `ReorderableList.onReorder`, do not apply an
  /// `if (oldIndex < newIndex) newIndex -= 1` adjustment here.) Several items
  /// move as a block:
  ///
  /// ```dart
  /// onReorder: (drop) => setState(() {
  ///   final moved = [for (final i in drop.indices) rows[i]];
  ///   for (final i in drop.indices.reversed) {
  ///     rows.removeAt(i);
  ///   }
  ///   rows.insertAll(drop.toIndex, moved);
  /// }),
  /// ```
  final MzReorderDropCallback? onReorder;

  /// Called with the item's index when a drag picks the item up, or when
  /// [MzSliverState.moveItem] or [MzSliverState.moveSection] (the keys and
  /// a screen reader's move actions) starts a move. Like
  /// [ReorderableList.onReorderStart].
  final ValueChanged<int>? onReorderStart;

  /// Called with the drop a pointer drag would make now, each time the
  /// pointer takes it to a new gap or onto a new item. A move by the keys,
  /// a screen reader or [MzSliverState.moveItem] has no updates.
  final MzReorderDropCallback? onReorderUpdate;

  /// Called once when a move [onReorderStart] reported ends, after
  /// [onReorder] reported its drop, with how it ended ([MzReorderEnd]):
  /// the moved item's *source* index, the committed drop (null when
  /// nothing moved) and whether it was cancelled (Escape, a cancelled
  /// pointer, [MzSliverState.cancelReorder]). Like
  /// [ReorderableList.onReorderEnd], which pairs with
  /// [ReorderableList.onReorderStart].
  ///
  /// A drag the list's own configuration ends (reorder turned off, the
  /// list removed or its data shrunk past the dragged item) is not
  /// reported: the app made that change, as `SliverReorderableList`
  /// reports none for a drag its new item count cancels. Read
  /// [MzSliverState.isDragging] as you build.
  ///
  /// This differs from [ReorderableList.onReorderEnd], which receives the
  /// *destination* index and is not called when the drag is cancelled.
  final MzReorderEndCallback? onReorderEnd;

  /// Whether the item may be picked up. Defaults to unpinned items and
  /// headers being draggable (pinned footers stay put).
  ///
  /// Called when a pointer goes down on the item, and, while a screen
  /// reader is on, when the item builds its move actions. It should be
  /// cheap and must not depend on state that changes without a new config.
  ///
  /// Common: `(index) => rows.isItem(index)`: items reorder, headers
  /// stay. Like the `canDrag` of Flutter's `Draggable` rows, this is the
  /// only question asked before a drag starts; where the item may land is
  /// [canDropTo]'s.
  final MzReorderDragPredicate? canDrag;

  /// Whether a move may land where [MzReorderDrop] describes: between two
  /// items ([MzReorderDrop.beforeIndex] and [MzReorderDrop.afterIndex], in
  /// [MzReorderDrop.sectionIndex]), or into an item
  /// ([MzReorderDrop.intoIndex], with [allowDropInto]). Null accepts every
  /// drop the list's own rules allow.
  ///
  /// Asked for every place a pointer drag could land, as its gap moves to
  /// a new place (a rejected place keeps the last accepted one, and the
  /// gap at the picked item's own place, no move, is never asked about),
  /// and for each item it could drop into; and for each keyboard and
  /// screen-reader move, unless [canMoveTo] is given. A drag keeps each
  /// answer for that drag only, as [SliverReorderableList] keeps its
  /// drag's geometry; a new callback during a drag asks again. While
  /// semantics is on it is also asked when an item builds its move
  /// actions, so keep it O(1) or O(log n).
  ///
  /// The list's own rules hold whatever this answers: a dragged item that
  /// does not pin lands only next to items that do not pin, and a pinned
  /// one (a header that moves its section) next to pinned ones; a drag
  /// stays inside its [rangeOf]; and a section a header moves
  /// ([headerDragMovesSection]) lands only between sections, where the
  /// screen-reader actions move it. Give section rules here, with what the
  /// app knows of its rows: for example `(drop) => drop.sectionIndex ==
  /// rows.sectionStartOf(drop.fromIndex)` keeps a row in its own section,
  /// and `(drop) => !drop.isInto || rows[drop.intoIndex!].isFolder` takes
  /// drops into folders only.
  ///
  /// When null, a header dragged alone (without its section) also lands
  /// only at a section boundary: before a header at its depth or
  /// shallower, before an enclosing section's footer, or at the end, never
  /// between a header and its first row, which would take that section's
  /// rows. With a [canDropTo], that place is the app's to judge.
  final MzReorderDropPredicate? canDropTo;

  /// Whether a keyboard or screen-reader move may take the item at
  /// `fromIndex` to `toIndex` ([MzSliverState.moveItem]'s `to`, or
  /// [MzSliverState.moveSection]'s for a header that moves its section),
  /// for lists whose key moves follow another rule than where a drag may
  /// land. Asked for "Move up", "Move down", "Move to the start" and "Move
  /// to the end" and their keys (Alt+Arrow, Alt+Home, Alt+End). Null asks
  /// [canDropTo] about the drop each move makes.
  ///
  /// Each way of moving asks one predicate: a pointer drag and a drop into
  /// an item ask [canDropTo]; a key or screen-reader move asks this when
  /// it is given. A tree uses it to move a row next to a sibling past the
  /// sibling's expanded rows (its `onReorder` moves the row past them),
  /// while its [canDropTo] keeps a drag from showing the row among them:
  /// one predicate cannot accept that place for a key move and refuse it
  /// for a drag. [rangeOf] still applies on top.
  ///
  /// Asked while semantics is enabled, per built item, so keep it O(1) or
  /// O(log n).
  final MzReorderMovePredicate? canMoveTo;

  /// Whether an item can be dropped *into* another one (tree reparenting,
  /// moving into a folder or group header) in one-axis lists.
  ///
  /// While the pointer is over the middle half of an item [canDropTo]
  /// accepts a drop into ([MzReorderDrop.isInto]), the target is
  /// highlighted ([MzDropEdge.onto]) instead of opening a gap, and
  /// releasing reports a drop into it through [onReorder]. Reject the
  /// dragged node's descendants in trees.
  ///
  /// Defaults to false: drags only land between items.
  final bool allowDropInto;

  /// Called once with the target's index when a pointer drag with
  /// [allowDropInto] enabled stays hovered over an accepted drop-into target
  /// for [MzReorderMotion.dropIntoHoverDuration] without moving off it.
  ///
  /// Use this for spring-loaded expansion of collapsed sections or tree
  /// folders mid-drag: the app expands the target in its backing state,
  /// `MzSliver` follows the live drag across the newly mounted items by key,
  /// and the user can immediately drop into a specific slot inside the
  /// expanded section. Cancelled automatically if the pointer moves off the
  /// target, drops early, or cancels the drag.
  final ValueChanged<int>? onDropIntoHover;

  /// The items the item at an index may move among, as `(start, end)`
  /// (end exclusive), for drags kept inside a range (a group's rows, a tree
  /// row's siblings). An item whose range holds fewer than two items
  /// cannot be picked up; a drag drops only inside its range; and a screen
  /// reader's "Move to the start" and "Move to the end" move it to the
  /// range's first and last draggable item. [canDrag] and [canDropTo]
  /// still apply on top.
  ///
  /// An item whose range is null (or every item, when this is null) moves
  /// in the whole list: those moves go to the list's first and last
  /// draggable item, or, when [canDropTo] rejects those (rows kept in their
  /// section), to its own section's first and last draggable item.
  ///
  /// Asked once per drag, as the item is picked up (the drag keeps the
  /// range until it ends, or until a new configuration or new data moves
  /// the item), and, while semantics is enabled, per built item and per
  /// move, so keep it O(1) or O(log n).
  final MzReorderRangeResolver? rangeOf;

  /// The items that move together when the item at an index is picked up,
  /// for dragging several rows at once (for example every selected row).
  /// Null, or a result with only the picked item, drags one item.
  ///
  /// The result is sorted, duplicates and indices outside the list are
  /// dropped, and the picked item is added when missing. The picked item
  /// is the one that follows the pointer; the others stay where they are,
  /// painted at [dragSourceOpacity] (unchanged with
  /// [MzDragSourceMode.original]), and the gap opens for the picked item
  /// alone. On drop they all move, in order, into the gap: [onReorder]
  /// receives them in [MzReorderDrop.indices].
  ///
  /// Not used for a header that moves its section
  /// ([headerDragMovesSection]).
  final MzReorderDragSetResolver? dragSetOf;

  /// When `true` (default), dragging a header moves its whole section: the
  /// header, its rows, nested sections and its footer. While dragged, the
  /// header behaves like a dragged row: its own rows stay in place and the
  /// items it crosses slide aside by its extent with the usual
  /// displacement animation. The gap opens only at section boundaries
  /// outside the section. The drop reports the section's items through
  /// [onReorder] ([MzReorderDrop.indices], from the header on).
  ///
  /// Screen-reader move actions on a draggable header move its section
  /// before the previous section or after the next one.
  ///
  /// When `false`, a dragged header moves alone and its old rows join the
  /// section above.
  final bool headerDragMovesSection;

  /// Whether long-press anywhere on a draggable item picks it up.
  ///
  /// Defaults to null, which follows [defaultTargetPlatform]: enabled on
  /// touch platforms (iOS, Android, Fuchsia), disabled on desktop. `true`
  /// or `false` override the platform default. (`ThemeData.platform` is not
  /// consulted; set [debugDefaultTargetPlatformOverride] to test another
  /// platform.)
  final bool? longPressEnabled;

  /// Wraps the floating proxy. Default: [MzProxyDecorators.elevated].
  ///
  /// The signature is Flutter's [ReorderItemProxyDecorator], so a decorator
  /// written for a [ReorderableList] can be passed as it is. Its
  /// `animation` runs 0 to 1 over the pickup and reverses on drop; the
  /// `index` is the dragged item's.
  ///
  /// The decorator builds in the overlay with the themes of the dragged
  /// item, so `Theme.of` reads the theme the item sees.
  final ReorderItemProxyDecorator? proxyDecorator;

  /// How the source item paints during a drag. All three modes are
  /// renderer-level — no item rebuilds on pickup/drop.
  final MzDragSourceMode dragSourceMode;

  /// Opacity of the source when [dragSourceMode] is
  /// [MzDragSourceMode.ghost], and of the items that stay behind in a drag
  /// of several ([dragSetOf]) unless the mode is
  /// [MzDragSourceMode.original]. Range 0..1.
  final double dragSourceOpacity;

  /// Drop indicator. `null` → [MzLineDropIndicator] for 1-D layouts,
  /// [MzHighlightDropIndicator] for grids; both turn off when
  /// [MzReorderMotion.displaceDuringDrag] is true (the shift is its own
  /// cue).
  final MzDropIndicator? dropIndicator;

  /// The indicator painted over the section a drag would land in
  /// ([MzReorderDrop.sectionIndex]) while it hovers, for example an
  /// [MzSectionDropIndicator]. Called with the section start's index when
  /// the target section changes; return null to paint nothing for that
  /// section. Painted over the section's scrolling rows and under pinned
  /// headers.
  final MzSectionDropIndicatorResolver? sectionDropIndicator;

  /// Optional drag boundary, like [ReorderableList.dragBoundaryProvider]:
  /// called with the dragged item's context when a drag starts, and the
  /// proxy is kept inside the returned delegate's rect. Use
  /// `DragBoundary.forRectMaybeOf` for the nearest enclosing
  /// [DragBoundary].
  final ReorderDragBoundaryProvider? dragBoundaryProvider;

  /// Accessibility announcer. `null` = no announcements. Called only while
  /// assistive technology is on; see [MzReorderSemanticEvent] for when
  /// each event is announced, and [englishAnnouncements] for a ready-made
  /// one.
  final MzReorderSemanticAnnouncer? semanticAnnouncementBuilder;

  /// Whether each item hands its screen-reader move actions to its child
  /// (`MzReorderSemanticActions`) instead of carrying them on a semantics
  /// node of its own.
  ///
  /// For a child that makes its own semantics node, such as a table row
  /// that holds its cells' nodes: the child puts the actions on that node,
  /// so a screen reader on the row is offered them, with no blank node
  /// above it. False (the default) wraps the child in a node that carries
  /// them and merges the child's labels, as a list row needs.
  final bool semanticActionsOnChild;

  /// How a drag moves: whether the items shift aside, its pickup and gap
  /// animations and its auto-scroll speed. The defaults are Flutter's
  /// reorderable lists'.
  final MzReorderMotion motion;

  /// Returns a copy of this configuration with the given fields replaced.
  MzReorderConfig copyWith({
    bool? enabled,
    MzReorderDropCallback? onReorder,
    ValueChanged<int>? onReorderStart,
    MzReorderDropCallback? onReorderUpdate,
    MzReorderEndCallback? onReorderEnd,
    MzReorderDragPredicate? canDrag,
    MzReorderDropPredicate? canDropTo,
    MzReorderMovePredicate? canMoveTo,
    bool? allowDropInto,
    ValueChanged<int>? onDropIntoHover,
    MzReorderRangeResolver? rangeOf,
    MzReorderDragSetResolver? dragSetOf,
    bool? headerDragMovesSection,
    bool? longPressEnabled,
    ReorderItemProxyDecorator? proxyDecorator,
    MzDragSourceMode? dragSourceMode,
    double? dragSourceOpacity,
    MzDropIndicator? dropIndicator,
    MzSectionDropIndicatorResolver? sectionDropIndicator,
    ReorderDragBoundaryProvider? dragBoundaryProvider,
    MzReorderSemanticAnnouncer? semanticAnnouncementBuilder,
    bool? semanticActionsOnChild,
    MzReorderMotion? motion,
  }) => MzReorderConfig(
    enabled: enabled ?? this.enabled,
    onReorder: onReorder ?? this.onReorder,
    onReorderStart: onReorderStart ?? this.onReorderStart,
    onReorderUpdate: onReorderUpdate ?? this.onReorderUpdate,
    onReorderEnd: onReorderEnd ?? this.onReorderEnd,
    canDrag: canDrag ?? this.canDrag,
    canDropTo: canDropTo ?? this.canDropTo,
    canMoveTo: canMoveTo ?? this.canMoveTo,
    allowDropInto: allowDropInto ?? this.allowDropInto,
    onDropIntoHover: onDropIntoHover ?? this.onDropIntoHover,
    rangeOf: rangeOf ?? this.rangeOf,
    dragSetOf: dragSetOf ?? this.dragSetOf,
    headerDragMovesSection:
        headerDragMovesSection ?? this.headerDragMovesSection,
    longPressEnabled: longPressEnabled ?? this.longPressEnabled,
    proxyDecorator: proxyDecorator ?? this.proxyDecorator,
    dragSourceMode: dragSourceMode ?? this.dragSourceMode,
    dragSourceOpacity: dragSourceOpacity ?? this.dragSourceOpacity,
    dropIndicator: dropIndicator ?? this.dropIndicator,
    sectionDropIndicator: sectionDropIndicator ?? this.sectionDropIndicator,
    dragBoundaryProvider: dragBoundaryProvider ?? this.dragBoundaryProvider,
    semanticAnnouncementBuilder:
        semanticAnnouncementBuilder ?? this.semanticAnnouncementBuilder,
    semanticActionsOnChild:
        semanticActionsOnChild ?? this.semanticActionsOnChild,
    motion: motion ?? this.motion,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    void flag(String n, {required bool? v, String? t, String? f}) =>
        properties.add(FlagProperty(n, value: v, ifTrue: t, ifFalse: f));
    void val(String n, Object? v, [Object? d]) =>
        properties.add(DiagnosticsProperty(n, v, defaultValue: d));
    flag('enabled', v: enabled, f: 'disabled');
    properties.add(
      FlagsSummary<Function>('callbacks', <String, Function?>{
        'onReorder': onReorder,
        'onReorderStart': onReorderStart,
        'onReorderUpdate': onReorderUpdate,
        'onReorderEnd': onReorderEnd,
        'onDropIntoHover': onDropIntoHover,
        'canDrag': canDrag,
        'canDropTo': canDropTo,
        'canMoveTo': canMoveTo,
        'rangeOf': rangeOf,
        'dragSetOf': dragSetOf,
        'proxyDecorator': proxyDecorator,
        'sectionDropIndicator': sectionDropIndicator,
        'dragBoundaryProvider': dragBoundaryProvider,
        'semanticAnnouncementBuilder': semanticAnnouncementBuilder,
      }, ifEmpty: '<none>'),
    );
    flag('allowDropInto', v: allowDropInto, t: 'drops into items');
    flag(
      'headerDragMovesSection',
      v: headerDragMovesSection,
      f: 'header moves alone',
    );
    flag(
      'longPressEnabled',
      v: longPressEnabled,
      t: 'long press',
      f: 'no long press',
    );
    flag(
      'semanticActionsOnChild',
      v: semanticActionsOnChild,
      t: 'semantic actions on child',
    );
    properties
      ..add(
        EnumProperty(
          'dragSourceMode',
          dragSourceMode,
          defaultValue: MzDragSourceMode.hidden,
        ),
      )
      ..add(
        DoubleProperty(
          'dragSourceOpacity',
          dragSourceOpacity,
          defaultValue: 0.4,
        ),
      );
    val('dropIndicator', dropIndicator);
    val('motion', motion, const MzReorderMotion());
  }
}

/// How a reorder drag moves: [MzReorderConfig.motion].
///
/// The knobs few lists change, apart from the configuration's: whether the
/// rows shift aside to open the gap, the animations of the lifted row and
/// of the gap, and how fast the list scrolls under a drag near its edge.
@immutable
class MzReorderMotion with Diagnosticable {
  /// Creates a reorder drag's motion; the defaults are Flutter's
  /// reorderable lists'.
  ///
  /// The durations must not be negative; a list given a configuration
  /// with one asserts (a [Duration] does not compare in a constant
  /// expression, so this constant constructor cannot).
  const MzReorderMotion({
    this.displaceDuringDrag = true,
    this.pickupAnimationDuration = const Duration(milliseconds: 250),
    this.displaceAnimationDuration = const Duration(milliseconds: 200),
    this.dropIntoHoverDuration = const Duration(milliseconds: 500),
    this.autoScrollerVelocityScalar = 50,
  }) : assert(
         autoScrollerVelocityScalar > 0 &&
             autoScrollerVelocityScalar < double.infinity,
         'autoScrollerVelocityScalar must be finite and greater than zero',
       );

  /// When `true`, items between source and target shift to make room.
  /// Default `true`.
  final bool displaceDuringDrag;

  /// Duration of the proxy's pickup-forward / drop-reverse animation.
  /// Default 250 ms. Must not be negative.
  final Duration pickupAnimationDuration;

  /// Duration of the gap-shift animation. Mid-drag changes are deferred —
  /// `AnimationController.duration` mutation mid-tween is undefined.
  /// Default 200 ms. Must not be negative.
  final Duration displaceAnimationDuration;

  /// How long a pointer drag must hover over an accepted drop-into target
  /// before [MzReorderConfig.onDropIntoHover] fires (spring-loaded expand).
  /// Default 500 ms. Must not be negative.
  final Duration dropIntoHoverDuration;

  /// `EdgeDraggingAutoScroller.velocityScalar`. Default 50 (matches
  /// stock `ReorderableListView`). Must be greater than zero.
  final double autoScrollerVelocityScalar;

  /// Returns a copy of this motion with the given fields replaced.
  MzReorderMotion copyWith({
    bool? displaceDuringDrag,
    Duration? pickupAnimationDuration,
    Duration? displaceAnimationDuration,
    Duration? dropIntoHoverDuration,
    double? autoScrollerVelocityScalar,
  }) => MzReorderMotion(
    displaceDuringDrag: displaceDuringDrag ?? this.displaceDuringDrag,
    pickupAnimationDuration:
        pickupAnimationDuration ?? this.pickupAnimationDuration,
    displaceAnimationDuration:
        displaceAnimationDuration ?? this.displaceAnimationDuration,
    dropIntoHoverDuration: dropIntoHoverDuration ?? this.dropIntoHoverDuration,
    autoScrollerVelocityScalar:
        autoScrollerVelocityScalar ?? this.autoScrollerVelocityScalar,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    const d = MzReorderMotion();
    void val(String n, Object v, Object def) =>
        properties.add(DiagnosticsProperty(n, v, defaultValue: def));
    properties.add(
      FlagProperty(
        'displaceDuringDrag',
        value: displaceDuringDrag,
        ifFalse: 'no displacement',
      ),
    );
    val(
      'pickupAnimationDuration',
      pickupAnimationDuration,
      d.pickupAnimationDuration,
    );
    val(
      'displaceAnimationDuration',
      displaceAnimationDuration,
      d.displaceAnimationDuration,
    );
    val(
      'dropIntoHoverDuration',
      dropIntoHoverDuration,
      d.dropIntoHoverDuration,
    );
    properties.add(
      DoubleProperty(
        'autoScrollerVelocityScalar',
        autoScrollerVelocityScalar,
        defaultValue: d.autoScrollerVelocityScalar,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzReorderMotion &&
          other.displaceDuringDrag == displaceDuringDrag &&
          other.pickupAnimationDuration == pickupAnimationDuration &&
          other.displaceAnimationDuration == displaceAnimationDuration &&
          other.dropIntoHoverDuration == dropIntoHoverDuration &&
          other.autoScrollerVelocityScalar == autoScrollerVelocityScalar;

  @override
  int get hashCode => Object.hash(
    displaceDuringDrag,
    pickupAnimationDuration,
    displaceAnimationDuration,
    dropIntoHoverDuration,
    autoScrollerVelocityScalar,
  );
}

/// How the source item paints while it's being dragged.
enum MzDragSourceMode {
  /// Paint skipped, size preserved (default). Proxy in the overlay carries
  /// the visual.
  hidden,

  /// Painted at [MzReorderConfig.dragSourceOpacity] over an opaque fill of
  /// the surrounding surface color. With
  /// [MzReorderMotion.displaceDuringDrag] it moves to the gap, showing
  /// where the drop lands.
  ghost,

  /// Painted unchanged — useful for copy semantics. With
  /// [MzReorderMotion.displaceDuringDrag] it moves to the gap like [ghost].
  original,
}

/// Built-in proxy decorators.
abstract final class MzProxyDecorators {
  static final ReorderItemProxyDecorator _elevated = elevatedWith();
  static final ReorderItemProxyDecorator _original = elevatedWith(elevation: 0);

  /// Default — [PhysicalModel] with elevation animated 0 → 6, filled with the
  /// surrounding surface color so whatever the proxy passes over does
  /// not show through a row without a background of its own.
  static Widget elevated(
    Widget child,
    int index,
    Animation<double> animation,
  ) => _elevated(child, index, animation);

  /// Pass-through — proxy looks like the original item on the list's
  /// background: an opaque surface fill with no elevation.
  static Widget original(
    Widget child,
    int index,
    Animation<double> animation,
  ) => _original(child, index, animation);

  /// Transparent pass-through — drags [child] as it is, with no background
  /// fill and no elevation shadow. Ideal for rounded tiles, cards or
  /// custom-shaped items that already paint their own surface.
  static Widget transparent(
    Widget child,
    int index,
    Animation<double> animation,
  ) => child;

  /// Configurable elevated proxy decorator: animates [PhysicalModel.elevation]
  /// (or [PhysicalShape.elevation] when [shape] is set) from `0` to
  /// [elevation], shaped to [borderRadius] or [shape].
  ///
  /// When [borderRadius] or [shape] is given and [color] is null, the
  /// background fill is transparent (`Color(0x00000000)`) so rounded tiles or
  /// cards keep their own background with a matching shaped shadow and no
  /// rectangular surface peeking behind the corners. When neither
  /// [borderRadius] nor [shape] is given and [color] is null, falls back to
  /// the surrounding surface color (or enclosing section fill).
  static ReorderItemProxyDecorator elevatedWith({
    double elevation = 6,
    BorderRadiusGeometry? borderRadius,
    ShapeBorder? shape,
    Color? color,
    Color shadowColor = const Color(0x8A000000),
    Clip clipBehavior = Clip.none,
  }) {
    assert(
      elevation >= 0 && elevation < double.infinity,
      'elevation must be finite and not negative',
    );
    assert(
      borderRadius == null || shape == null,
      'Provide either borderRadius or shape, not both.',
    );
    return (child, index, animation) => AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final sectionSurface =
            color == null && borderRadius == null && shape == null
            ? MzDragProxySurface.maybeOf(context)
            : null;
        final surface = mzResolveSurfaceColor(context);
        final fill =
            color ??
            (borderRadius != null || shape != null
                ? _kTransparent
                : sectionSurface?.color != null
                ? Color.alphaBlend(sectionSurface!.color!, surface)
                : surface);
        final currentElevation = lerpDouble(
          0,
          elevation,
          Curves.easeInOut.transform(animation.value),
        )!;
        final content =
            sectionSurface?.color == null && sectionSurface?.gradient != null
            ? DecoratedBox(
                decoration: BoxDecoration(gradient: sectionSurface!.gradient),
                child: child,
              )
            : child;
        final dir = Directionality.maybeOf(context);
        if (shape != null) {
          return PhysicalShape(
            clipper: ShapeBorderClipper(shape: shape, textDirection: dir),
            elevation: currentElevation,
            color: fill,
            shadowColor: shadowColor,
            clipBehavior: clipBehavior,
            child: content,
          );
        }
        return PhysicalModel(
          color: fill,
          elevation: currentElevation,
          shadowColor: shadowColor,
          borderRadius: borderRadius?.resolve(dir),
          clipBehavior: clipBehavior,
          child: content,
        );
      },
      child: child,
    );
  }
}

/// Ambient section surface (background fill color or gradient) passed from
/// `MzDragProxy` so built-in [MzProxyDecorators] match the dragged item's
/// enclosing `MzSectionDecoration` when no explicit color is supplied.
@internal
class MzDragProxySurface extends InheritedWidget {
  const MzDragProxySurface({
    super.key,
    required super.child,
    this.color,
    this.gradient,
  });

  final Color? color;
  final Gradient? gradient;

  static MzDragProxySurface? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MzDragProxySurface>();

  @override
  bool updateShouldNotify(MzDragProxySurface oldWidget) =>
      color != oldWidget.color || gradient != oldWidget.gradient;
}
