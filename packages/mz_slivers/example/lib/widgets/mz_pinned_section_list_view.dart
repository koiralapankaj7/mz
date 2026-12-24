// ignore_for_file: public_member_api_docs, names of the test alone

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:mz_slivers/mz_slivers.dart';

// ============================================================================
// Convenience widget — drops MzSliver into a CustomScrollView with the
// recommended FocusTraversalGroup policy.
// ============================================================================

/// Convenience wrapper that hosts a [MzSliver] inside a
/// [CustomScrollView] with [FocusTraversalGroup] /
/// [OrderedTraversalPolicy] pre-configured for correct Tab/Shift-Tab
/// order through the items.
///
/// Lives in the demo because it's a "drop-in scrollable" for the lab —
/// real consumers typically place [MzSliver] inside their own
/// `CustomScrollView` so they can compose it with other slivers
/// (app bars, padding, persistent headers, etc.).
class MzPinnedSectionListView extends StatelessWidget {
  const MzPinnedSectionListView({
    super.key,
    required this.delegate,
    this.controller,
    this.cacheExtent,
    this.addRepaintBoundaries = true,
    this.addAutomaticKeepAlives = true,
    this.addSemanticIndexes = true,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.gridDelegate,
    this.spacing = 0,
    this.padding = EdgeInsets.zero,
    this.pinChainSlidesIntoSibling = false,
    this.arrowKeysTraverseFocus = false,
    this.reorder,
    this.reorderController,
    this.masonryColumns,
    this.layoutTransitionDuration,
  });

  /// When non-null, items flow into this many staggered columns
  /// ([MzMasonryLayout]); takes precedence over [gridDelegate].
  final int? masonryColumns;

  /// Forwarded as the duration of [MzSliver.layoutTransition].
  final Duration? layoutTransitionDuration;

  /// Forwarded to [MzSliver.addSemanticIndexes].
  final bool addSemanticIndexes;

  /// Forwarded as [MzSliverPinning.release] ([MzPinRelease.slide] when true).
  final bool pinChainSlidesIntoSibling;

  /// Forwarded as [MzSliverFocus.arrowKeyTraversal].
  final bool arrowKeysTraverseFocus;

  /// Forwarded to [MzSliver.addRepaintBoundaries]. Default true.
  final bool addRepaintBoundaries;

  /// Forwarded to [MzSliver.addAutomaticKeepAlives]. Default true.
  final bool addAutomaticKeepAlives;

  /// The rows, with their kinds and keys.
  final MzSliverChildDelegate delegate;
  final ScrollController? controller;
  final double? cacheExtent;

  /// When non-null, items pack into a grid defined by this Flutter
  /// [SliverGridDelegate]; pinned items (headers/footers) stay
  /// full-width as section dividers. When null (default), the
  /// sliver uses list layout — one item per row.
  final SliverGridDelegate? gridDelegate;

  /// Main-axis gap between consecutive items in *list* mode. Ignored
  /// in grid mode (the gridDelegate's own `mainAxisSpacing` /
  /// `crossAxisSpacing` apply there). Default `0`.
  final double spacing;

  /// Padding inset around each *section* — top/bottom add main-axis
  /// gaps between sections and at the start/end of the list;
  /// left/right inset every item in the section (including pinned
  /// headers/footers). Default `EdgeInsets.zero`.
  final EdgeInsets padding;

  /// Optional drag-and-drop reorder support — forwarded to
  /// [MzSliver]. See [MzReorderConfig]; [reorderController] drives it
  /// from code.
  final MzReorderConfig? reorder;

  /// The [MzSliver]'s key: its [MzSliverState] drives the reorder from
  /// code.
  final GlobalKey<MzSliverState>? reorderController;

  /// Forwarded to [CustomScrollView.scrollDirection].
  final Axis scrollDirection;

  /// Forwarded to [CustomScrollView.reverse].
  final bool reverse;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      controller: controller,
      scrollCacheExtent: cacheExtent == null
          ? null
          : rendering.ScrollCacheExtent.pixels(cacheExtent!),
      scrollDirection: scrollDirection,
      reverse: reverse,
      slivers: [
        MzSliver(
          addRepaintBoundaries: addRepaintBoundaries,
          addAutomaticKeepAlives: addAutomaticKeepAlives,
          addSemanticIndexes: addSemanticIndexes,
          pinning: MzSliverPinning(
            release: pinChainSlidesIntoSibling
                ? MzPinRelease.slide
                : MzPinRelease.atEnd,
          ),
          focus: MzSliverFocus(arrowKeyTraversal: arrowKeysTraverseFocus),
          reorder: reorder,
          key: reorderController,
          layoutTransition: AnimationStyle(duration: layoutTransitionDuration),
          delegate: delegate,
          layout: masonryColumns != null
              ? MzMasonryLayout(
                  gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: masonryColumns!,
                  ),
                  mainAxisSpacing: spacing > 0 ? 12 : 4,
                  crossAxisSpacing: spacing > 0 ? 12 : 4,
                  padding: padding,
                )
              : gridDelegate != null
              ? MzGridLayout(gridDelegate: gridDelegate!, padding: padding)
              : MzListLayout(spacing: spacing, padding: padding),
        ),
      ],
    );
  }
}
