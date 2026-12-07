// A drop as one move per moved item, for tests that keep a list of rows
// and move them one at a time, or log each move.

import 'package:mz_slivers/mz_slivers.dart';

/// An [MzReorderConfig.onReorder] that reports a drop as one
/// [onMove]`(from, to)` per moved item, `to` counted with the item
/// removed, in an order that leaves the items moved: the items after the
/// gap first, nearest first, then the items before it, nearest first. One
/// item is one call with [MzReorderDrop.fromIndex] and
/// [MzReorderDrop.toIndex]. A drop into an item reports nothing.
MzReorderDropCallback itemMoves(void Function(int from, int to) onMove) =>
    (drop) {
      if (drop.isInto) return;
      final indices = drop.indices;
      final to = drop.toIndex;
      final count = indices.length;
      if (count == 1) {
        onMove(drop.fromIndex, to);
        return;
      }
      // The gap, counted before the items are taken out, is [to] plus the
      // moved items that sit before it.
      var before = 0;
      while (before < count && indices[before] - before < to) {
        before++;
      }
      final gap = to + before;
      for (var k = before; k < count; k++) {
        final from = indices[k];
        final target = gap + (k - before);
        if (from != target) onMove(from, target);
      }
      for (var k = before - 1; k >= 0; k--) {
        final from = indices[k];
        final target = gap - 1 - (before - 1 - k);
        if (from != target) onMove(from, target);
      }
    };
