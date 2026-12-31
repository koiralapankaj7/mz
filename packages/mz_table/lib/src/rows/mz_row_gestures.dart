/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_table/src/navigation/mz_cell_cursor.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';

/// Details describing a tap, secondary tap, or long press on a table row.
///
/// Mirrors [TapUpDetails] and [SerialTapUpDetails] by providing the pointer's
/// [globalPosition], row-relative [localPosition], device [kind], and tap
/// series [count], along with the row ([index] and [rowKey]) and [column] hit
/// by the gesture.
///
/// See also:
///
///  * [MzTableGestures], which delivers this object to row and cell gesture
///    callbacks.
///  * [MzTableVicinity], which identifies a single cell when [column] is
///    non-null.
@immutable
class MzRowTapDetails {
  /// Creates an [MzRowTapDetails] for an interaction on the row at [index].
  const MzRowTapDetails({
    required this.index,
    this.rowKey,
    this.column,
    this.globalPosition = Offset.zero,
    this.localPosition = Offset.zero,
    this.kind,
    this.count = 1,
  });

  /// The zero-based index of the row in the table's [MzTableDelegate].
  final int index;

  /// The row's key from [MzTableDelegate.rowKey], or `null` if the delegate
  /// does not assign row keys.
  final Object? rowKey;

  /// The identifier of the column under the pointer, or `null` if the gesture
  /// occurred between or past cells.
  final Object? column;

  /// The global coordinate where the gesture occurred.
  ///
  /// Defaults to [Offset.zero]. When triggered from the keyboard context-menu
  /// key, this is anchored 8 logical pixels inward and vertically centered on
  /// the focused cell (or row in [MzCellFocusMode.row]), or at the table's
  /// top-start corner if the row had to be scrolled into view.
  final Offset globalPosition;

  /// The coordinate of the gesture relative to the row's local origin.
  ///
  /// Defaults to [Offset.zero].
  final Offset localPosition;

  /// The kind of pointer device that produced the gesture, or `null` when
  /// triggered from the keyboard (such as the context-menu key).
  final PointerDeviceKind? kind;

  /// The position of this tap within a consecutive tap series.
  ///
  /// Defaults to `1` for a single tap and is `2` on the second tap of a double
  /// tap, matching [SerialTapUpDetails.count].
  final int count;

  /// The [MzTableVicinity] of the cell under the pointer, or `null` when
  /// [column] is `null`.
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

/// Outcome returned by a pointer gesture callback on [MzTableGestures] to
/// control whether the table runs its built-in default behavior for the event.
enum MzGestureResult {
  /// The callback observed the event and wants the table's default behavior
  /// (such as row selection or opening the context menu) to run.
  forwarded,

  /// The callback handled the event completely; suppress the table's built-in
  /// default behavior for this event.
  handled,
}

/// Signature for a pure pointer gesture callback on [MzTableGestures].
///
/// Runs before any built-in table side effects (selection or context menu).
/// Return [MzGestureResult.forwarded] to proceed with default handling or
/// [MzGestureResult.handled] to suppress it.
typedef MzRowGestureCallback = MzGestureResult Function(
  MzRowTapDetails details,
);

/// Pointer and hover callbacks for data rows and cells of an [MzTable] or
/// [MzSliverTable].
///
/// Taps are tracked by a single [SerialTapGestureRecognizer] per row so a
/// single tap fires immediately without waiting for a double-tap timeout, and
/// the second tap of a double tap increments [MzRowTapDetails.count] to `2`.
/// When a cell is tapped, [onCellTap] fires before [onRowTap], and on a double
/// tap [onRowDoubleTap] fires after [onRowTap].
///
/// Callbacks are read when the user interacts and are not compared for widget
/// diffing, so constructing a new [MzTableGestures] with fresh closures does
/// not rebuild rows. Every callback is optional; when all callbacks are `null`,
/// rows attach no gesture recognizers beyond horizontal scrolling.
///
/// ```dart
/// MzTable.builder(
///   rowCount: orders.length,
///   columns: columns,
///   gestures: MzTableGestures(
///     onRowTap: (details) => openOrder(orders[details.index]),
///     onCellHover: (cell) => setState(() => hoveredCell = cell),
///   ),
/// );
/// ```
///
/// See also:
///
///  * [MzRowTapDetails], the event payload delivered to tap and press
///    callbacks.
///  * [MzSliverTable.gestures], the table property that accepts this
///    configuration.
@immutable
class MzTableGestures with Diagnosticable {
  /// Creates an [MzTableGestures] configuration with the given row and cell
  /// callbacks.
  const MzTableGestures({
    this.onRowTap,
    this.onRowDoubleTap,
    this.onRowSecondaryTap,
    this.onRowLongPress,
    this.onCellTap,
    this.onRowHover,
    this.onCellHover,
  });

  /// Callback called immediately on every primary tap on a data row, before
  /// default row selection runs.
  ///
  /// Called after [onCellTap] when the tap lands inside a cell, and before
  /// [onRowDoubleTap] on the second tap of a double tap. Returning
  /// [MzGestureResult.handled] suppresses default row selection and
  /// [onRowDoubleTap].
  final MzRowGestureCallback? onRowTap;

  /// Callback called on the second tap of a double tap on a data row.
  ///
  /// Fires after [onRowTap] with [MzRowTapDetails.count] equal to `2`.
  final MzRowGestureCallback? onRowDoubleTap;

  /// Callback called when a data row is tapped with the secondary button, such
  /// as a right click, before opening any context menu.
  ///
  /// Returning [MzGestureResult.handled] suppresses opening the context menu
  /// and moving selection/cursor for the menu.
  final MzRowGestureCallback? onRowSecondaryTap;

  /// Callback called when a data row is long-pressed, before opening any
  /// touch context menu.
  ///
  /// Returning [MzGestureResult.handled] suppresses opening the context menu
  /// and moving selection/cursor for the menu.
  final MzRowGestureCallback? onRowLongPress;

  /// Callback called on every primary tap inside a data cell, before
  /// [onRowTap] and default row selection.
  ///
  /// Only fires when [MzRowTapDetails.column] is non-null. Returning
  /// [MzGestureResult.handled] suppresses [onRowTap], [onRowDoubleTap], and
  /// default row selection.
  final MzRowGestureCallback? onCellTap;

  /// Callback called when a mouse pointer enters a different data row or
  /// leaves the table rows.
  ///
  /// Receives the hovered row's delegate index, or `null` when the pointer
  /// leaves the rows.
  final ValueChanged<int?>? onRowHover;

  /// Callback called when a mouse pointer enters a data cell or leaves the
  /// table rows.
  ///
  /// Receives the hovered cell's [MzTableVicinity], or `null` when the pointer
  /// leaves the rows.
  final ValueChanged<MzTableVicinity?>? onCellHover;

  /// Whether at least one tap callback ([onRowTap], [onRowDoubleTap], or
  /// [onCellTap]) is configured.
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
      ('onRowHover', onRowHover),
      ('onCellHover', onCellHover),
    ]) {
      properties.add(ObjectFlagProperty<Function>.has(n, f));
    }
  }
}
