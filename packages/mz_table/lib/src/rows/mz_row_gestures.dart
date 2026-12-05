import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';

/// Where and how a row of a table was tapped, pressed or right-clicked.
///
/// Follows `TapUpDetails` (gestures/tap.dart) and `SerialTapUpDetails`
/// (gestures/multitap.dart): the pointer's [globalPosition],
/// [localPosition] (in the row) and [kind], with the tap [count] of the
/// series, plus the row ([index], [rowKey]) and the [column] under the
/// pointer.
@immutable
class MzRowTapDetails {
  /// The details of a tap on the row at [index].
  const MzRowTapDetails({
    required this.index,
    this.rowKey,
    this.column,
    this.globalPosition = Offset.zero,
    this.localPosition = Offset.zero,
    this.kind,
    this.count = 1,
  });

  /// The row's index in the delegate.
  final int index;

  /// The row's key (`MzTableDelegate.rowKey`), or null.
  final Object? rowKey;

  /// The id of the column under the pointer; null between or past cells.
  final Object? column;

  /// Where the pointer was, in global coordinates. For the menu key: the
  /// focused cell's start (the row's with row focus), 8 in and vertically
  /// centred; the table's top-start corner for a row the key scrolls in.
  final Offset globalPosition;

  /// Where the pointer was, in the row.
  final Offset localPosition;

  /// The pointer's kind; null when the keyboard asked (the menu key).
  final PointerDeviceKind? kind;

  /// The number of the tap in a series of quick taps: 1 for a single tap,
  /// 2 for the second tap of a double tap (`SerialTapUpDetails.count`).
  final int count;

  /// The cell under the pointer, or null between or past cells.
  MzTableVicinity? get cell => switch (column) {
    final Object column => MzTableVicinity(
      row: index,
      column: column,
      rowKey: rowKey,
    ),
    null => null,
  };

  Object get _fields =>
      (index, rowKey, column, globalPosition, localPosition, kind, count);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzRowTapDetails && other._fields == _fields);

  @override
  int get hashCode => _fields.hashCode;

  @override
  String toString() =>
      'MzRowTapDetails(row: $index, key: $rowKey, column: $column, '
      'count: $count, kind: $kind)';
}

/// What the rows of a table call back on taps, presses and hover, as
/// `GestureDetector`'s callbacks (widgets/gesture_detector.dart) for every
/// row of a table: give it as `MzSliverTable.gestures`.
///
/// Taps are counted by one `SerialTapGestureRecognizer` per row
/// (gestures/multitap.dart), so a single tap acts at once and the second
/// tap of a double tap is the same series ([MzRowTapDetails.count] 2):
/// [onRowTap] hears every tap, [onRowDoubleTap] the second.
///
/// The callbacks are read when the user acts, not compared: a new
/// `MzTableGestures` with new closures for the same callbacks builds no
/// row. Every callback is optional; with none, rows carry no recognizer
/// beyond the sideways scroll.
@immutable
class MzTableGestures with Diagnosticable {
  /// Row and cell callbacks.
  const MzTableGestures({
    this.onRowTap,
    this.onRowDoubleTap,
    this.onRowSecondaryTap,
    this.onRowLongPress,
    this.onCellTap,
    this.onCellHover,
  });

  /// Called at once on every tap of a data row.
  final ValueChanged<MzRowTapDetails>? onRowTap;

  /// Called on the second tap of a double tap ([MzRowTapDetails.count] 2),
  /// after [onRowTap].
  final ValueChanged<MzRowTapDetails>? onRowDoubleTap;

  /// Called when a data row is tapped with the secondary button (a right
  /// click), at the pointer.
  final ValueChanged<MzRowTapDetails>? onRowSecondaryTap;

  /// Called when a data row is long pressed.
  final ValueChanged<MzRowTapDetails>? onRowLongPress;

  /// Called on every tap of a data cell (the tap's column is not null),
  /// before [onRowTap]: the cell hears it first, then its row.
  final ValueChanged<MzRowTapDetails>? onCellTap;

  /// Called when the mouse moves onto a data cell; null when it leaves the
  /// rows.
  final ValueChanged<MzTableVicinity?>? onCellHover;

  /// Whether a tap callback is given.
  bool get taps =>
      onRowTap != null || onRowDoubleTap != null || onCellTap != null;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    for (final (n, f) in [
      ('onRowTap', onRowTap),
      ('onRowDoubleTap', onRowDoubleTap),
      ('onRowSecondaryTap', onRowSecondaryTap),
      ('onRowLongPress', onRowLongPress),
      ('onCellTap', onCellTap),
      ('onCellHover', onCellHover),
    ]) {
      properties.add(ObjectFlagProperty<Function>.has(n, f));
    }
  }
}
