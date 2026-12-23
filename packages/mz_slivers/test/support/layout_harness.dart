// Drives MzSliverLayout implementations directly, without a renderer.

import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';

import 'test_rows.dart';

/// An extent source over fixed tables: [extents] by item (else
/// [defaultExtent]) and [kinds] by item (else plain items).
class FakeItems extends MzItemExtentSource {
  FakeItems({
    this.extents = const {},
    this.kinds = const {},
    this.defaultExtent = 40,
  });

  final Map<int, double> extents;
  final Map<int, TestRowKind> kinds;
  final double defaultExtent;

  /// Every item index [kindOf] was asked about, in order.
  final List<int> kindReads = [];

  @override
  double extentOf(int index) => extents[index] ?? defaultExtent;

  @override
  MzSliverItemKind kindOf(int index) {
    kindReads.add(index);
    return switch (kinds[index] ?? TestRowKind.item) {
      TestRowKind.item => MzSliverItemKind.item,
      TestRowKind.header => const MzSliverItemKind.header(level: 0),
      TestRowKind.footer => const MzSliverItemKind.footer(level: 0),
      TestRowKind.section => const MzSliverItemKind.header(
        level: 0,
        pinned: false,
      ),
    };
  }
}

/// A sink that keeps what a layout writes: the renderer's own.
typedef RecordingSink = MzItemLayoutSink;

/// What a test reads back from a sink.
extension RecordingSinkReads on MzItemLayoutSink {
  /// Each item's rect in a vertical list: (cross offset, main offset,
  /// cross extent, main extent).
  List<(double, double, double, double)> get rects {
    final offsets = naturalOffsets;
    return [
      for (var i = 0; i < offsets.length; i++)
        (crossOffsets[i], offsets[i], crossExtents[i], extents[i]),
    ];
  }

  /// A copy of the geometry, to compare two layouts.
  List<double> get snapshot => snapshotOf(this);
}

/// A copy of the geometry [sink] holds, to compare two layouts.
List<double> snapshotOf(MzItemLayoutSink sink) => [
  ...sink.naturalOffsets,
  ...sink.extents,
  ...sink.crossOffsets,
  ...sink.crossExtents,
  sink.totalExtent,
];

/// Constraints of a sliver scrolling along [axisDirection] at the top of
/// its viewport.
SliverConstraints sliverConstraints({
  AxisDirection axisDirection = AxisDirection.down,
  AxisDirection crossAxisDirection = AxisDirection.right,
  double crossAxisExtent = 400,
}) => SliverConstraints(
  axisDirection: axisDirection,
  growthDirection: GrowthDirection.forward,
  userScrollDirection: ScrollDirection.idle,
  scrollOffset: 0,
  precedingScrollExtent: 0,
  overlap: 0,
  remainingPaintExtent: 600,
  crossAxisExtent: crossAxisExtent,
  crossAxisDirection: crossAxisDirection,
  viewportMainAxisExtent: 600,
  remainingCacheExtent: 600,
  cacheOrigin: 0,
);

/// The section space of [dense] (the space before each item, the last
/// entry after the last item), as the renderer stores it.
MzSectionSpace denseSpace(Float64List dense) {
  final at = <int>[
    for (var i = 0; i < dense.length; i++)
      if (dense[i] != 0) i,
  ];
  return MzSectionSpace(
    Int32List.fromList(at),
    Float64List.fromList([for (final i in at) dense[i]]),
  );
}
