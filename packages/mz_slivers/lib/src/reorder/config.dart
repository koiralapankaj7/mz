/// @docImport 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
/// @docImport 'package:mz_slivers/src/reorder/handle.dart';
/// @docImport 'package:mz_slivers/src/reorder/reorderable_item.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/reorder/types.dart';
import 'package:mz_slivers/src/sentinel.dart';

// Default opaque light surface fallback (light surface / white).
const Color _kLightSurface = Color(0xFFFFFFFF);

// Default opaque dark surface fallback (dark surface).
const Color _kDarkSurface = Color(0xFF141218);

// Transparent color literal.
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

/// Configuration for drag-and-drop reordering on an [MzSliver], supplied to
/// [MzSliver.reorder].
///
/// Visual feedback during a drag (gap displacement, source-item paint mode,
/// and drop indicator) runs at the render-object layer so item `build` methods
/// do not rerun on pickup, drop, gap shifts, or indicator target changes.
///
/// Lifecycle callbacks follow [SliverReorderableList] naming: [onReorderStart]
/// reports the picked item index, [onReorderUpdate] fires whenever the pending
/// drop changes, [onReorder] commits an [MzReorderDrop], and [onReorderEnd]
/// reports how the move ended ([MzReorderEnd]). A canceled drag or a drop back
/// at the source position omits [onReorder]. The sliver does not mutate caller
/// data itself and reports one drop per move, whether moving a single item, a
/// multi-item set ([dragSetOf]), or an entire section
/// ([headerDragMovesSection]).
///
/// Pressing Escape during a pointer drag cancels it regardless of focus: the
/// proxy slides back to its origin, [onReorder] is skipped, [onReorderEnd]
/// fires with `cancelled: true`, and subsequent pointer movement is ignored
/// until pointer release.
///
/// A list whose rows reorder while headers remain fixed:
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
///
/// ## Differences from [ReorderableList]
///
///  * [onReorder] receives an [MzReorderDrop] whose [MzReorderDrop.toIndex] is
///    indexed *after* removing the moved items (whereas Flutter's legacy
///    [ReorderCallback] passes `newIndex` before removal).
///  * [onReorderEnd] receives an [MzReorderEnd] (carrying the source index,
///    optional committed drop, and cancellation status), fires after
///    [onReorder], and fires on cancellation as well.
///
/// See also:
///
///  * [MzSliverState], which drives drags and moves items programmatically.
///  * [MzDragHandle] and [MzDragHandle.longPress], which initiate drags from a
///    subtree inside an item.
///  * [ReorderableList] and [SliverReorderableList], Flutter's reorderable
///    lists.
///  * [ReorderableDragStartListener] and
///    [ReorderableDelayedDragStartListener], Flutter's drag handles.
@immutable
class MzReorderConfig with Diagnosticable {
  /// Creates an [MzReorderConfig].
  ///
  /// When [enabled] is `true`, [onReorder] must be non-null.
  /// [dragSourceOpacity] must be within `0.0..1.0`.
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

  /// Returns default English screen-reader announcements for each
  /// [MzReorderSemanticEvent], suitable for [semanticAnnouncementBuilder].
  ///
  /// Positions are 1-based and count every row in the sliver, including
  /// headers and footers. Custom [semanticAnnouncementBuilder] implementations
  /// can provide localization or alternative numbering.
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

  /// Whether items can currently be dragged and reordered.
  ///
  /// When `false`, items keep their reorder wrappers in an inert state so
  /// toggling reordering preserves mounted item state (unlike toggling
  /// [MzSliver.reorder] between `null` and non-null, which remounts items). A
  /// disabled configuration does not require [onReorder]. Defaults to `true`.
  final bool enabled;

  /// Callback called when a drag or programmatic move commits a drop.
  ///
  /// Receives an [MzReorderDrop] describing the moved items
  /// ([MzReorderDrop.indices]), gap neighbors, target section, and whether the
  /// drop targets an item ([allowDropInto]). Single items, multi-item sets
  /// ([dragSetOf]), and whole sections ([headerDragMovesSection]) each emit
  /// one drop. The sliver does not mutate backing collections.
  ///
  /// [MzReorderDrop.toIndex] is counted *after* removing the moved items,
  /// matching [ReorderableList.onReorderItem], so a single-item move applies
  /// directly via `list.insert(drop.toIndex, list.removeAt(drop.fromIndex))`
  /// without subtracting `1`. Multiple items move as a contiguous block:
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

  /// Callback called with the picked item's index when a pointer drag,
  /// keyboard move, screen-reader action, [MzSliverState.moveItem], or
  /// [MzSliverState.moveSection] begins, matching
  /// [ReorderableList.onReorderStart].
  final ValueChanged<int>? onReorderStart;

  /// Callback called whenever a pointer drag's pending [MzReorderDrop] changes
  /// to a new gap or drop-into target.
  ///
  /// Not called for keyboard, screen-reader, or programmatic moves.
  final MzReorderDropCallback? onReorderUpdate;

  /// Callback called once after a move reported by [onReorderStart] finishes,
  /// following any [onReorder] call.
  ///
  /// Receives an [MzReorderEnd] carrying the moved item's *source* index, the
  /// committed drop (`null` if unchanged), and cancellation status (Escape,
  /// canceled pointer, or [MzSliverState.cancelReorder]). Configuration-driven
  /// cancellations (disabling reorder, removing the sliver, or shrinking data
  /// past the dragged item) do not fire this callback.
  ///
  /// Unlike [ReorderableList.onReorderEnd], this callback receives the source
  /// index inside [MzReorderEnd] and fires on cancellation as well.
  final MzReorderEndCallback? onReorderEnd;

  /// Predicate determining whether an item at an index may be picked up.
  ///
  /// Defaults to `null`, allowing unpinned items and headers to be dragged
  /// while keeping pinned footers fixed. Called on pointer down and when
  /// building semantics actions while assistive technology is active; it
  /// should remain lightweight and consistent with the current configuration.
  final MzReorderDragPredicate? canDrag;

  /// Predicate determining whether a move may land at the target described by
  /// [MzReorderDrop].
  ///
  /// When `null` (the default), every drop permitted by the sliver's built-in
  /// rules is accepted, and a header dragged alone lands only at section
  /// boundaries. Built-in constraints (pin-group separation, [rangeOf] bounds,
  /// and section-boundary placement when [headerDragMovesSection] is `true`)
  /// always apply alongside this predicate.
  ///
  /// Evaluated as the drag explores candidate gaps or drop-into targets, and
  /// per item while semantics is enabled; keeping it `O(1)` or `O(log n)`
  /// avoids frame drops.
  final MzReorderDropPredicate? canDropTo;

  /// Predicate determining whether a keyboard or screen-reader move may take
  /// the item at `fromIndex` to `toIndex`.
  ///
  /// When `null` (the default), keyboard and screen-reader moves consult
  /// [canDropTo] instead. Providing [canMoveTo] lets trees or structured lists
  /// allow discrete moves over expanded subtrees that pointer drags reject.
  /// [rangeOf] still applies. Evaluated per built item when semantics is
  /// active, so keeping it `O(1)` or `O(log n)` is recommended.
  final MzReorderMovePredicate? canMoveTo;

  /// Whether items can be dropped *into* another item (such as tree
  /// reparenting or moving into a folder or header) in single-axis lists.
  ///
  /// While the pointer hovers over the middle half of an item for which
  /// [canDropTo] accepts [MzReorderDrop.isInto], the target highlights with
  /// [MzDropEdge.onto] instead of opening a gap, and releasing emits a
  /// drop-into payload to [onReorder]. Defaults to `false`.
  final bool allowDropInto;

  /// Callback called once with the target index when a pointer drag with
  /// [allowDropInto] hovers over an accepted drop-into target for
  /// [MzReorderMotion.dropIntoHoverDuration].
  ///
  /// Enables spring-loaded expansion of collapsed sections or tree folders
  /// mid-drag; [MzSliver] tracks the live drag across newly mounted items by
  /// key. Automatically canceled if the pointer leaves the target, drops
  /// early, or cancels the drag.
  final ValueChanged<int>? onDropIntoHover;

  /// Callback returning the inclusive-start, exclusive-end `(start, end)`
  /// index range within which an item may move, or `null` for the full list.
  ///
  /// Items whose range holds fewer than two indices cannot be picked up.
  /// Drags remain clamped inside the range, and "Move to start" / "Move to
  /// end" semantic actions target the range's first and last draggable items.
  /// [canDrag] and [canDropTo] still apply. Evaluated on pickup and per built
  /// item when semantics is enabled.
  final MzReorderRangeResolver? rangeOf;

  /// Callback returning all item indices that move together when an item is
  /// picked up (for multi-selection drags).
  ///
  /// Returning an empty list or only the picked index drags a single item.
  /// Returned indices are sorted, deduplicated, filtered to valid bounds, and
  /// always include the picked item. The picked item follows the pointer while
  /// the remaining items stay in place at [dragSourceOpacity] (unless
  /// [dragSourceMode] is [MzDragSourceMode.original]) and commit together in
  /// [MzReorderDrop.indices]. Ignored when [headerDragMovesSection] moves a
  /// section.
  final MzReorderDragSetResolver? dragSetOf;

  /// Whether dragging a section header moves its entire section (header, body
  /// rows, nested sections, and footer) as one unit.
  ///
  /// When `true` (the default), gaps open only at section boundaries outside
  /// the dragged section, [onReorder] receives all section indices in
  /// [MzReorderDrop.indices], and screen-reader actions move the entire
  /// section across adjacent sections. When `false`, a dragged header moves
  /// alone.
  final bool headerDragMovesSection;

  /// Whether long-pressing anywhere on a draggable item starts a drag.
  ///
  /// Defaults to `null`, following [defaultTargetPlatform] (enabled on touch
  /// platforms iOS, Android, and Fuchsia; disabled on desktop). Explicit
  /// `true` or `false` overrides the platform default.
  final bool? longPressEnabled;

  /// Decorator wrapping the floating drag proxy widget.
  ///
  /// Defaults to `null`, which uses [MzProxyDecorators.elevated]. Matches
  /// Flutter's [ReorderItemProxyDecorator] signature, with `animation` running
  /// from `0.0` to `1.0` on pickup and reversing on drop, and builds with the
  /// dragged item's captured inherited themes.
  final ReorderItemProxyDecorator? proxyDecorator;

  /// Visual mode controlling how the source item paints during a drag.
  ///
  /// All modes run at the render-object layer without rebuilding item widgets.
  /// Defaults to [MzDragSourceMode.hidden].
  final MzDragSourceMode dragSourceMode;

  /// Opacity applied to the source item when [dragSourceMode] is
  /// [MzDragSourceMode.ghost], and to non-primary items in a multi-item drag
  /// ([dragSetOf]) unless [dragSourceMode] is [MzDragSourceMode.original].
  ///
  /// Must be in `0.0..1.0`. Defaults to `0.4`.
  final double dragSourceOpacity;

  /// Drop indicator painted at the pending drop target.
  ///
  /// Defaults to `null`, using [MzLineDropIndicator] for single-axis layouts
  /// and [MzHighlightDropIndicator] for grids (suppressed when
  /// [MzReorderMotion.displaceDuringDrag] is `true`).
  final MzDropIndicator? dropIndicator;

  /// Callback returning an indicator painted over the target section
  /// ([MzReorderDrop.sectionIndex]) while a drag hovers over it, or `null` for
  /// none.
  ///
  /// Painted above scrolling rows and beneath pinned headers (for example,
  /// using [MzSectionDropIndicator]).
  final MzSectionDropIndicatorResolver? sectionDropIndicator;

  /// Optional drag-boundary provider matching
  /// [ReorderableList.dragBoundaryProvider].
  ///
  /// Called with the dragged item's [BuildContext] at drag start to constrain
  /// the floating proxy within the returned delegate's rectangle (for example,
  /// `DragBoundary.forRectMaybeOf` for the nearest [DragBoundary]).
  final ReorderDragBoundaryProvider? dragBoundaryProvider;

  /// Callback building screen-reader announcements for drag lifecycle events,
  /// or `null` to disable announcements.
  ///
  /// Called only while assistive technology is active. See
  /// [MzReorderSemanticEvent] and [englishAnnouncements].
  final MzReorderSemanticAnnouncer? semanticAnnouncementBuilder;

  /// Whether each item delegates screen-reader move actions to its child via
  /// [MzReorderSemanticActions] instead of attaching them to its own semantics
  /// node.
  ///
  /// Useful for widgets that establish their own semantics node (such as table
  /// rows containing cell nodes). Defaults to `false`, wrapping the child in a
  /// semantics node that carries the actions and merges child labels.
  final bool semanticActionsOnChild;

  /// Animation timing, displacement, and edge auto-scroll settings for drags.
  ///
  /// Defaults to `const MzReorderMotion()`.
  final MzReorderMotion motion;

  /// Returns a copy of this configuration with the given fields replaced.
  ///
  /// Pass `null` explicitly for nullable fields to clear them; omit them to
  /// preserve the existing values.
  MzReorderConfig copyWith({
    bool? enabled,
    Object? onReorder = mzUnset,
    Object? onReorderStart = mzUnset,
    Object? onReorderUpdate = mzUnset,
    Object? onReorderEnd = mzUnset,
    Object? canDrag = mzUnset,
    Object? canDropTo = mzUnset,
    Object? canMoveTo = mzUnset,
    bool? allowDropInto,
    Object? onDropIntoHover = mzUnset,
    Object? rangeOf = mzUnset,
    Object? dragSetOf = mzUnset,
    bool? headerDragMovesSection,
    Object? longPressEnabled = mzUnset,
    Object? proxyDecorator = mzUnset,
    MzDragSourceMode? dragSourceMode,
    double? dragSourceOpacity,
    Object? dropIndicator = mzUnset,
    Object? sectionDropIndicator = mzUnset,
    Object? dragBoundaryProvider = mzUnset,
    Object? semanticAnnouncementBuilder = mzUnset,
    bool? semanticActionsOnChild,
    MzReorderMotion? motion,
  }) => MzReorderConfig(
    enabled: enabled ?? this.enabled,
    onReorder: mzOpt(onReorder, this.onReorder),
    onReorderStart: mzOpt(onReorderStart, this.onReorderStart),
    onReorderUpdate: mzOpt(onReorderUpdate, this.onReorderUpdate),
    onReorderEnd: mzOpt(onReorderEnd, this.onReorderEnd),
    canDrag: mzOpt(canDrag, this.canDrag),
    canDropTo: mzOpt(canDropTo, this.canDropTo),
    canMoveTo: mzOpt(canMoveTo, this.canMoveTo),
    allowDropInto: allowDropInto ?? this.allowDropInto,
    onDropIntoHover: mzOpt(onDropIntoHover, this.onDropIntoHover),
    rangeOf: mzOpt(rangeOf, this.rangeOf),
    dragSetOf: mzOpt(dragSetOf, this.dragSetOf),
    headerDragMovesSection:
        headerDragMovesSection ?? this.headerDragMovesSection,
    longPressEnabled: mzOpt(longPressEnabled, this.longPressEnabled),
    proxyDecorator: mzOpt(proxyDecorator, this.proxyDecorator),
    dragSourceMode: dragSourceMode ?? this.dragSourceMode,
    dragSourceOpacity: dragSourceOpacity ?? this.dragSourceOpacity,
    dropIndicator: mzOpt(dropIndicator, this.dropIndicator),
    sectionDropIndicator: mzOpt(
      sectionDropIndicator,
      this.sectionDropIndicator,
    ),
    dragBoundaryProvider: mzOpt(
      dragBoundaryProvider,
      this.dragBoundaryProvider,
    ),
    semanticAnnouncementBuilder: mzOpt(
      semanticAnnouncementBuilder,
      this.semanticAnnouncementBuilder,
    ),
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

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzReorderConfig &&
          other.runtimeType == runtimeType &&
          other.enabled == enabled &&
          other.onReorder == onReorder &&
          other.onReorderStart == onReorderStart &&
          other.onReorderUpdate == onReorderUpdate &&
          other.onReorderEnd == onReorderEnd &&
          other.canDrag == canDrag &&
          other.canDropTo == canDropTo &&
          other.canMoveTo == canMoveTo &&
          other.allowDropInto == allowDropInto &&
          other.onDropIntoHover == onDropIntoHover &&
          other.rangeOf == rangeOf &&
          other.dragSetOf == dragSetOf &&
          other.headerDragMovesSection == headerDragMovesSection &&
          other.longPressEnabled == longPressEnabled &&
          other.proxyDecorator == proxyDecorator &&
          other.dragSourceMode == dragSourceMode &&
          other.dragSourceOpacity == dragSourceOpacity &&
          other.dropIndicator == dropIndicator &&
          other.sectionDropIndicator == sectionDropIndicator &&
          other.dragBoundaryProvider == dragBoundaryProvider &&
          other.semanticAnnouncementBuilder == semanticAnnouncementBuilder &&
          other.semanticActionsOnChild == semanticActionsOnChild &&
          other.motion == motion);

  @override
  int get hashCode => Object.hashAll([
    enabled,
    onReorder,
    onReorderStart,
    onReorderUpdate,
    onReorderEnd,
    canDrag,
    canDropTo,
    canMoveTo,
    allowDropInto,
    onDropIntoHover,
    rangeOf,
    dragSetOf,
    headerDragMovesSection,
    longPressEnabled,
    proxyDecorator,
    dragSourceMode,
    dragSourceOpacity,
    dropIndicator,
    sectionDropIndicator,
    dragBoundaryProvider,
    semanticAnnouncementBuilder,
    semanticActionsOnChild,
    motion,
  ]);
}

/// Motion and animation settings for reorder drags, used by
/// [MzReorderConfig.motion].
///
/// Controls item displacement, pickup and displacement animation durations,
/// drop-into hover delay, and edge auto-scrolling speed. Defaults match
/// Flutter's reorderable lists. A drag that starts while
/// [MediaQueryData.disableAnimations] is true takes no time for either
/// animation.
@immutable
class MzReorderMotion with Diagnosticable {
  /// Creates an [MzReorderMotion] configuration.
  ///
  /// Durations must be non-negative (validated at runtime when attached), and
  /// [autoScrollerVelocityScalar] must be finite and positive.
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

  /// Whether items between the source and target shift aside during a drag to
  /// open a gap.
  ///
  /// Defaults to `true`.
  final bool displaceDuringDrag;

  /// Duration of the proxy's pickup-forward and drop-reverse animation.
  ///
  /// Must be non-negative. Defaults to `250 ms`.
  final Duration pickupAnimationDuration;

  /// Duration of the gap-displacement animation.
  ///
  /// Mid-drag changes are deferred until the next drag. Must be non-negative.
  /// Defaults to `200 ms`.
  final Duration displaceAnimationDuration;

  /// Hover duration over an accepted drop-into target before
  /// [MzReorderConfig.onDropIntoHover] fires.
  ///
  /// Must be non-negative. Defaults to `500 ms`.
  final Duration dropIntoHoverDuration;

  /// Velocity scalar passed to [EdgeDraggingAutoScroller].
  ///
  /// Must be finite and greater than zero. Defaults to `50.0`.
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

/// Visual rendering mode for the source item while it is being dragged.
enum MzDragSourceMode {
  /// Skips painting the source while preserving its layout extent (default).
  ///
  /// The floating proxy in the overlay carries the visual representation.
  hidden,

  /// Paints the source at [MzReorderConfig.dragSourceOpacity] over an opaque
  /// fill of the surrounding surface color.
  ///
  /// When [MzReorderMotion.displaceDuringDrag] is `true`, the ghost moves with
  /// the gap to preview the drop slot.
  ghost,

  /// Paints the source unchanged, suitable for copy-style drag semantics.
  ///
  /// When [MzReorderMotion.displaceDuringDrag] is `true`, moves with the gap
  /// like [ghost].
  original,
}

/// Built-in [ReorderItemProxyDecorator] implementations for
/// [MzReorderConfig.proxyDecorator].
abstract final class MzProxyDecorators {
  static final ReorderItemProxyDecorator _elevated = elevatedWith();
  static final ReorderItemProxyDecorator _original = elevatedWith(elevation: 0);

  /// Decorates [child] with a [PhysicalModel] animating elevation from `0` to
  /// `6`, filled with the surrounding surface color.
  ///
  /// Used as the default proxy decorator when [MzReorderConfig.proxyDecorator]
  /// is `null`.
  static Widget elevated(
    Widget child,
    int index,
    Animation<double> animation,
  ) => _elevated(child, index, animation);

  /// Decorates [child] with an opaque surface fill and zero elevation so the
  /// proxy matches the resting item on the list background.
  static Widget original(
    Widget child,
    int index,
    Animation<double> animation,
  ) => _original(child, index, animation);

  /// Returns [child] unmodified with no background fill and no elevation
  /// shadow.
  ///
  /// Suits rounded tiles, cards, or custom-shaped items that paint their own
  /// opaque surface.
  static Widget transparent(
    Widget child,
    int index,
    Animation<double> animation,
  ) => child;

  /// Returns a [ReorderItemProxyDecorator] that animates elevation from `0` to
  /// [elevation] with optional [borderRadius] or [shape].
  ///
  /// When [borderRadius] or [shape] is set and [color] is `null`, the fill
  /// defaults to transparent so rounded cards keep their own background with a
  /// matching shadow. When neither is set and [color] is `null`, the fill
  /// resolves from the enclosing section surface or surrounding background.
  /// [elevation] must be finite and non-negative, and [borderRadius] and
  /// [shape] cannot both be specified.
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
