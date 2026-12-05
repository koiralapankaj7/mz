import 'package:flutter/rendering.dart';

/// Parent data of a widget cell in a `RenderMzTableRow`: the column it
/// shows, as `TableCellParentData` holds a cell's place in a
/// `RenderTable` (rendering/table.dart).
///
/// [offset] is the child's place inside its cell (its cell style's
/// padding and alignment), as `RenderPadding` places its child. The
/// cell's own place is not stored: the row places its cells where the
/// sideways offsets show them as it paints and hit-tests, so a sideways
/// scroll moves them with no layout.
class MzCellParentData extends ContainerBoxParentData<RenderBox> {
  /// The id of the column this cell shows.
  Object? columnId;

  @override
  String toString() => '${super.toString()}; column=$columnId';
}
