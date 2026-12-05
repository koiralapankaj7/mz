import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'perf_harness.dart';

/// Counts what the rows of a table cost while [record] runs: row element
/// rebuilds, row render box layouts and paints, by row item, for the rows
/// [rows] tells (either table's).
///
/// Uses the framework's debug hooks ([debugOnRebuildDirtyWidget],
/// [debugPrintLayouts] through [debugPrint], [debugOnProfilePaint]); every
/// hook is restored when the recorded run completes.
class RowCounters {
  RowCounters(this.rows);

  /// Which widgets and render objects are the table's rows.
  final RowTypes rows;

  /// Row element rebuilds, by row item.
  final builds = <Object?, int>{};

  /// Row render box layouts (performLayout runs).
  int layouts = 0;

  /// Row render box paints, by row render box.
  final paints = <RenderObject, int>{};

  /// Total row paints.
  int get paintCount => paints.values.fold(0, (a, b) => a + b);

  /// The row items of the painted rows ([RowTypes.itemOf]; null for a
  /// header row).
  Set<Object?> get paintedItems => {
    for (final row in paints.keys) _itemOf(row),
  };

  Object? _itemOf(RenderObject row) {
    Object? item;
    if (row.debugCreator case DebugCreator(:final element)) {
      // The row's own render object, or one below it.
      if (rows.isRow(element.widget)) return rows.itemOf(element.widget);
      element.visitAncestorElements((ancestor) {
        if (rows.isRow(ancestor.widget)) {
          item = rows.itemOf(ancestor.widget);
          return false;
        }
        return true;
      });
    }
    return item;
  }

  /// Total row rebuilds.
  int get buildCount => builds.values.fold(0, (a, b) => a + b);

  /// Forgets every count.
  void clear() {
    builds.clear();
    layouts = 0;
    paints.clear();
  }

  /// Runs [run] with the hooks installed.
  Future<void> record(Future<void> Function() run) async {
    final print = debugPrint;
    debugOnRebuildDirtyWidget = (element, _) {
      if (rows.isRow(element.widget)) {
        final item = rows.itemOf(element.widget);
        builds[item] = (builds[item] ?? 0) + 1;
      }
    };
    debugPrintLayouts = true;
    debugPrint = (message, {wrapWidth}) {
      if (message != null &&
          message.startsWith('Laying out') &&
          message.contains(rows.rowRenderName)) {
        layouts++;
      }
    };
    // A row is never a repaint boundary, so its parent paints it each
    // time it records (a boundary painted alone would never reach the
    // hook; PaintRecordings counts those by type).
    debugOnProfilePaint = (object) {
      if (rows.isRowRender(object)) {
        assert(!object.isRepaintBoundary, 'a row painted alone goes uncounted');
        paints[object] = (paints[object] ?? 0) + 1;
      }
    };
    try {
      await run();
    } finally {
      debugOnRebuildDirtyWidget = null;
      debugPrintLayouts = false;
      debugPrint = print;
      debugOnProfilePaint = null;
    }
  }
}
