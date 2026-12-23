// Test fixture mirroring the demo's `MzPinnedSectionListView` —
// a CustomScrollView + MzSliver convenience wrapper. Lives in the
// test tree (not the package) because real consumers should compose
// MzSliver into their own CustomScrollView; the lab + tests are
// the only places that benefit from the all-in-one wrapper.
//
// The public class name stays `MzPinnedSectionListView` so existing
// test code reads identically — it just imports this file instead of
// the package's old part file.

// ignore_for_file: public_member_api_docs

import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import 'test_rows.dart';

class MzPinnedSectionListView extends StatelessWidget {
  const MzPinnedSectionListView({
    required this.items,
    this.controller,
    this.cacheExtent,
    this.itemExtent,
    this.addRepaintBoundaries = true,
    this.addAutomaticKeepAlives = true,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.gridDelegate,
    this.spacing = 0,
    this.padding = EdgeInsets.zero,
    this.reorder,
    this.reorderController,
    super.key,
  });

  final bool addRepaintBoundaries;
  final bool addAutomaticKeepAlives;
  final List<TestRow> items;
  final ScrollController? controller;
  final double? cacheExtent;
  final SliverGridDelegate? gridDelegate;
  final double spacing;
  final EdgeInsets padding;
  final MzReorderConfig? reorder;
  final GlobalKey<MzSliverState>? reorderController;
  final Axis scrollDirection;
  final bool reverse;

  /// The extent of the plain rows that declare none.
  final double? itemExtent;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      controller: controller,
      // MOD-005: the replacement is unavailable on the minimum SDK.
      // ignore: deprecated_member_use
      cacheExtent: cacheExtent,
      scrollDirection: scrollDirection,
      reverse: reverse,
      slivers: [
        MzSliver(
          addRepaintBoundaries: addRepaintBoundaries,
          addAutomaticKeepAlives: addAutomaticKeepAlives,
          reorder: reorder,
          key: reorderController,
          // Rows carry their item id as their key, as the list's rows did
          // before keys came from the widgets: tests find a row's outer
          // box by it.
          delegate: testRowsAt(
            itemCount: items.length,
            itemAt: (i) => items[i],
            dataVersion: items,
            itemExtent: itemExtent,
            itemBuilder: (context, i) => KeyedSubtree(
              key: ValueKey(items[i].id),
              child: items[i].build(context),
            ),
          ),
          layout: gridDelegate != null
              ? MzGridLayout(gridDelegate: gridDelegate!, padding: padding)
              : MzListLayout(spacing: spacing, padding: padding),
        ),
      ],
    );
  }
}
