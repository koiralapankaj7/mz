/// @docImport 'package:mz_slivers/src/layout/mz_sliver_layout.dart';
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';

/// Resolved layout padding along the main (`lead`, `trail`) and cross
/// (`start`, `cross`) axes of one layout pass.
@internal
typedef MzAxisPadding = ({
  double lead,
  double trail,
  double start,
  double cross,
});

typedef _PlaceCallbacks = (
  double Function(int),
  bool Function(int),
  bool Function(int)?,
);

/// The places of the items of an [MzListLayout] or an [MzGridLayout],
/// computed rather than stored ([MzItemExtents.places]), as
/// [RenderSliverFixedExtentList] and [RenderSliverGrid] compute a child's
/// place from its index.
///
/// The items split into pieces: each header or footer (and in a grid each
/// section start) is a piece, so is each measured item of a list's run that
/// declares no extent, each run of items of one extent between them, and
/// each run of a grid's cells. The pieces follow the index's segments and
/// extent runs, the section space and the items measured, not the item
/// count, so a list whose index reads its items as they show
/// ([MzSliverIndex.unread]) lays out new data in the items it shows. An
/// item's place is a binary search over the pieces.
///
/// A piece's top is counted from what comes before it, not stored, in
/// lanes: its fixed part (the headers, footers, list items, space and
/// padding before it), the items not measured yet before it by kind (item,
/// header, footer) times their estimates ([MzItemExtents.estimates]), and
/// the extents of the grid runs before it as the grid's [SliverGridLayout]
/// reports them (`computeMaxScrollOffset`). So a new estimate or new tiles
/// (a window resize) cost no layout: the same pieces take them. A
/// measurement moves the lanes of the pieces after it lazily, as
/// [MzItemExtents] moves items ([mergeMove]).
@internal
final class MzItemPlaces {
  MzItemPlaces(this._store, [Float64List? estimates])
    : _estimates = estimates ?? _store.estimates;

  final MzItemExtents _store;

  // The extent of an item not measured yet, of a header and of a footer,
  // read as the places are.
  final Float64List _estimates;

  MzSliverIndex? _index;
  _PlaceCallbacks? _cb;
  MzSectionSpace? _space;
  int _itemCount = 0;
  bool _rigid = false;
  bool _hasSpanning = false;
  MzAxisPadding _pad = (lead: 0, trail: 0, start: 0, cross: 0);

  // Scratch buffers reused by [applyChanges] and [splice].
  final List<int> _orderBuf = <int>[];
  final List<int> _cutIdx = <int>[];
  final List<int> _cutPiece = <int>[];

  // The cells of a grid ([_grid]), or a list's one column of items of
  // their own extents, [_cellCross] wide at `_pad.start`, with [_mainGap]
  // between them. Headers and footers span [_fullCross].
  SliverGridLayout? _grid;
  double _mainGap = 0;
  double _cellCross = 0;
  double _fullCross = 0;

  // The first item, the lanes of the top ([_lanes] a piece), the extent
  // of its items (unless estimated) and their estimate kind (-1 for none)
  // of each of [_pieces] pieces, whether it is a run of items (else one
  // header or footer), and the extent of the grid runs before it.
  Int32List _starts = Int32List(16);
  Float64List _tops = Float64List(16 * _lanes);
  Float64List _extents = Float64List(16);
  Int8List _kinds = Int8List(16);
  Uint8List _runs = Uint8List(16);
  Float64List _tiles = Float64List(16);
  int _pieces = 0;

  // The lanes of a top: [_kFixedLane] (fixed part), then one lane per
  // estimate kind (`1..4`).
  static const int _kFixedLane = 0;
  static const int _lanes = 5;

  // The lanes of the end of the last piece, and the extent of the grid
  // runs.
  final Float64List _end = Float64List(_lanes);
  double _tilesEnd = 0;

  // The lanes of the pieces from [_movedFrom] on lie [_moved] further
  // than [_tops] says, lane by lane; [_none] for none.
  final Int32List _movedFrom = Int32List(_lanes)..fillRange(0, _lanes, _none);
  final Float64List _moved = Float64List(_lanes);
  static const int _none = MzItemExtents.noShift;

  // The lanes of the place a layout stands at, and a scratch buffer.
  final Float64List _at = Float64List(_lanes);
  final Float64List _scratch = Float64List(_lanes);

  /// The number of pieces.
  int get pieces => _pieces;

  /// The number of items laid out.
  int get itemCount => _itemCount;

  /// Whether these are a list's places (one column).
  bool get isList => _grid == null;

  /// Whether this is a grid whose inner cross-axis extent collapsed to `<= 0`.
  bool get isEmptyCrossGrid => _grid != null && _cellCross == 0;

  /// Whether any laid-out piece spans the full cross axis (header/footer).
  bool get hasSpanningPieces => _hasSpanning;

  /// A list's cross-axis placement: its items' offset and extent, and its
  /// headers' and footers' extent; null in a grid.
  (double, double, double)? get listCrossAxis =>
      isList ? (_pad.start, _cellCross, _fullCross) : null;

  // [tiles] plus the lanes of piece [p] (of the end from [_pieces] on)
  // weighed by the estimates. Read for every offset: a plain loop.
  double _sum(double tiles, int p) {
    final end = p >= _pieces;
    var sum = tiles + (end ? _end[_kFixedLane] : _lane(p, _kFixedLane));
    for (var l = _kFixedLane + 1; l < _lanes; l++) {
      final lane = end ? _end[l] : _lane(p, l);
      if (lane != 0) sum += lane * _estimates[l - 1];
    }
    return sum;
  }

  /// The total extent.
  double get totalExtent => _sum(_tilesEnd, _pieces);

  /// Lays out items from `_store.index` (null: item by item) as [MzListLayout]
  /// does, or given a [grid] as [MzGridLayout] does: [extentOf] gives their
  /// extents, [spansAt] tells the full-width ones (headers and footers, in a
  /// grid section starts too), [pad] supplies leading/trailing main-axis
  /// padding around each run of items and cross start offset, and section
  /// [space] goes before the items it is for.
  ///
  /// A grid's items fill the cells of [grid] inside [crossExtent]; a list's are
  /// [cellCross] wide at `pad.start`. A list puts [spacing] between items;
  /// [rigid] says its items take the layout's extent (a list's `itemExtent`),
  /// and measured items are read from `_store.measuredItems()`. With a [start]
  /// above zero, the items from [start] on lay out after [top], [start] at the
  /// start of a run, and those before it have no place (a reorder preview's).
  ///
  /// Pieces the store kept ([clear] not called since the last layout: the
  /// same items of the same extents, only the constraints are new) take
  /// the new cells without being laid out again.
  void layOut(
    double Function(int index) extentOf,
    bool Function(int index) spansAt, {
    required MzAxisPadding pad,
    required double crossExtent,
    double cellCross = 0,
    bool rigid = true,
    double spacing = 0,
    SliverGridLayout? grid,
    MzSectionSpace? space,
    bool Function(int index)? sectionBreaksAt,
    int start = 0,
    double top = 0,
  }) {
    final wasList = isList;
    final itemCount = _store.length;
    _grid = grid;
    _fullCross = crossExtent;
    _cellCross = cellCross;
    if (_pieces > 0 && isList == wasList) {
      assert(
        itemCount == _itemCount &&
            (pad.lead, pad.trail, spacing, rigid) ==
                (_pad.lead, _pad.trail, _mainGap, _rigid),
        'pieces kept over other items or padding',
      );
      _pad = pad;
      _retile();
      return;
    }
    _pieces = 0;
    _hasSpanning = false;
    _index = _store.index;
    _itemCount = itemCount;
    _cb = (extentOf, spansAt, sectionBreaksAt);
    _pad = pad;
    _space = space ?? _store.spaceForLayout;
    _rigid = rigid;
    _mainGap = spacing;
    _movedFrom.fillRange(0, _lanes, _none);
    _at
      ..fillRange(0, _lanes, 0)
      ..[0] = top;
    final measured = isList && !rigid ? _store.measuredItems() : const <int>[];
    if (_flow(start, _itemCount, false, measured)) _at[0] += _pad.trail;
    _at[0] += _space?[_itemCount] ?? 0;
    _end.setAll(0, _at);
    if (_starts.length > 256 && _pieces * 4 < _starts.length) {
      _resize(math.max(64, _pieces * 2));
    }
    _retile();
  }

  /// Drops the pieces and external references: the next [layOut] lays the
  /// items out again.
  void clear() {
    _pieces = 0;
    _tilesEnd = 0;
    _hasSpanning = false;
    _index = null;
    _cb = null;
    _space = null;
    _grid = null;
  }

  // Sums the extents of the grid runs before each piece again, for new
  // cells: O(pieces), reading no item.
  void _retile() {
    var total = 0.0;
    for (var p = 0; p < _pieces; p++) {
      _tiles[p] = total;
      if (_runs[p] != 0 && _grid != null) {
        final count =
            (p + 1 < _pieces ? _starts[p + 1] : _itemCount) - _starts[p];
        total += _grid!.computeMaxScrollOffset(count);
      }
    }
    _tilesEnd = total;
  }

  /// A copy, which later layouts leave as it is (a layout transition's
  /// old places), at the estimates of now.
  MzItemPlaces copy() => MzItemPlaces(_store, Float64List.fromList(_estimates))
    .._itemCount = _itemCount
    .._grid = _grid
    .._mainGap = _mainGap
    .._cellCross = _cellCross
    .._pad = _pad
    .._fullCross = _fullCross
    .._starts = _starts.sublist(0, _pieces)
    .._tops = _tops.sublist(0, _pieces * _lanes)
    .._extents = _extents.sublist(0, _pieces)
    .._kinds = _kinds.sublist(0, _pieces)
    .._runs = _runs.sublist(0, _pieces)
    .._tiles = _tiles.sublist(0, _pieces)
    .._pieces = _pieces
    .._tilesEnd = _tilesEnd
    .._end.setAll(0, _end)
    .._movedFrom.setAll(0, _movedFrom)
    .._moved.setAll(0, _moved);

  /// Lays a list's items `[start, end)` out again from [index], which read them
  /// ([MzSliverIndex.readItems]); the items after them move with them rigidly.
  ///
  /// Not for section space, which any edit can move.
  void splice(MzSliverIndex index, int start, int end, List<int> measured) {
    _index = index;
    bool spansAt(int i) => index.flagsAt(i) != 0;
    _cb = (_cb!.$1, spansAt, null);
    _at.fillRange(0, _lanes, 0);
    if (start > 0) _laneAt(start - 1, _at, after: true);
    final run = start > 0 && !spansAt(start - 1);
    _cutIdx.clear();
    _cutPiece.clear();
    _queueCut(start);
    if (end > start) _queueCut(end);
    if (_cutIdx.isNotEmpty) _applyCuts();
    final first = start >= _itemCount ? _pieces : _pieceOf(start);
    final last = end >= _itemCount ? _pieces : _pieceOf(end);
    final count = _pieces - last;
    final kStarts = _starts.sublist(last, _pieces);
    final kExtents = _extents.sublist(last, _pieces);
    final kKinds = _kinds.sublist(last, _pieces);
    final kRuns = _runs.sublist(last, _pieces);
    final kTops = Float64List(count * _lanes);
    for (var i = 0; i < count; i++) {
      for (var l = 0; l < _lanes; l++) {
        kTops[i * _lanes + l] = _lane(last + i, l);
      }
    }
    _pieces = first;
    for (var l = 0; l < _lanes; l++) {
      if (_movedFrom[l] >= first) _movedFrom[l] = _none;
    }
    final after = _flow(start, end, run, measured);
    if (count == 0) {
      if (after) _at[0] += _pad.trail;
      _end.setAll(0, _at);
      return;
    }
    _at[0] += spansAt(end)
        ? (after ? _pad.trail : 0)
        : (after ? _mainGap : _pad.lead);
    final moved = _pieces;
    for (var i = 0; i < count; i++) {
      _scratch.setRange(0, _lanes, kTops, i * _lanes);
      _append(kStarts[i], _scratch, kExtents[i], kKinds[i], kRuns[i]);
    }
    for (var l = 0; l < _lanes; l++) {
      _scratch[l] = _at[l] - kTops[l];
    }
    _moveFrom(moved, _scratch);
  }

  // Adds the pieces of items `[start, end)` after the place [_at] holds
  // ([afterItem]: an item ends there), moving [_at] to where the last one
  // ends (in a grid, to the top of the open run of cells), and returns
  // whether that is an item. Sums as [MzListLayout] and [MzGridLayout]
  // sum, to the same values.
  bool _flow(int start, int end, bool afterItem, List<int> measured) {
    final index = _index;
    final space = _space;
    final (extentOf, spansAt, breaksAt) = _cb!;
    var run = afterItem;
    var k = mzLowerBound(measured, start);
    for (var i = start; i < end;) {
      final stretchEnd = math.min(end, index?.stretchEndAfter(i) ?? i + 1);
      if (!isList &&
          run &&
          ((i > 0 &&
                  (index != null
                      ? index.sectionParentAt(i) != index.sectionParentAt(i - 1)
                      : (breaksAt?.call(i) ?? false))) ||
              (space != null && space[i] != 0))) {
        _at[0] += _pad.trail;
        run = false;
      }
      if (space != null) _at[0] += space[i];
      if (spansAt(i)) {
        _hasSpanning = true;
        for (; i < stretchEnd; i++) {
          if (run) _at[0] += _pad.trail;
          run = false;
          final kind = index != null && _store.estimatedAt(i)
              ? _store.estimateKindAt(i)
              : -1;
          final extent = kind < 0 ? extentOf(i) : 0.0;
          _add(i, extent, kind, run: false);
          _step(1, extent, kind);
        }
        continue;
      }
      if (!isList) {
        if (!run) {
          _at[0] += _pad.lead;
          _add(i, 0, -1, run: true);
        }
        run = true;
        i = stretchEnd;
        continue;
      }
      final open = !_rigid && (index?.declaredAt(i).isNaN ?? true);
      while (k < measured.length && measured[k] < i) {
        k++;
      }
      while (i < stretchEnd) {
        var next = stretchEnd;
        var kind = open && index != null ? _store.estimateKindAt(i) : -1;
        if (open && k < measured.length && measured[k] < stretchEnd) {
          if (measured[k] == i) {
            next = i + 1;
            k++;
            kind = -1;
          } else {
            next = measured[k];
          }
        }
        final extent = kind < 0 ? extentOf(i) : 0.0;
        _at[0] += run ? _mainGap : _pad.lead;
        if (!_continues(i, extent, kind)) _add(i, extent, kind, run: true);
        _step(next - i, extent, kind);
        _at[0] += (next - i - 1) * _mainGap;
        run = true;
        i = next;
      }
    }
    return run;
  }

  // Moves [_at] past [count] items of [extent], or of estimate [kind].
  void _step(int count, double extent, int kind) =>
      kind < 0 ? _at[0] += count * extent : _at[kind + 1] += count;

  // Whether the last piece, a run of items of [extent] (estimate
  // [kind]), places item [i] at [_at].
  bool _continues(int i, double extent, int kind) {
    final p = _pieces - 1;
    if (p < 0 || _runs[p] == 0 || _kinds[p] != kind) return false;
    if (kind < 0 && _extents[p] != extent) return false;
    _laneAt(i, _scratch, piece: p);
    for (var l = 0; l < _lanes; l++) {
      if (_scratch[l] != _at[l]) return false;
    }
    return true;
  }

  // Adds a piece at [_at] after the last one.
  void _add(int start, double extent, int kind, {required bool run}) =>
      _append(start, _at, extent, kind, run ? 1 : 0);

  void _resize(int capacity) {
    final n = _pieces;
    _starts = Int32List(capacity)..setRange(0, n, _starts);
    _tops = Float64List(capacity * _lanes)..setRange(0, n * _lanes, _tops);
    _extents = Float64List(capacity)..setRange(0, n, _extents);
    _kinds = Int8List(capacity)..setRange(0, n, _kinds);
    _runs = Uint8List(capacity)..setRange(0, n, _runs);
    _tiles = Float64List(capacity)..setRange(0, n, _tiles);
  }

  void _ensureCapacity(int needed) {
    if (needed <= _starts.length) return;
    var grown = math.max(16, _starts.length * 2);
    while (grown < needed) {
      grown *= 2;
    }
    _resize(grown);
  }

  void _shiftRange(int s, int e, int dst) {
    final d = dst + e - s;
    _starts.setRange(dst, d, _starts, s);
    _tops.setRange(dst * _lanes, d * _lanes, _tops, s * _lanes);
    _extents.setRange(dst, d, _extents, s);
    _kinds.setRange(dst, d, _kinds, s);
    _runs.setRange(dst, d, _runs, s);
    _tiles.setRange(dst, d, _tiles, s);
  }

  void _setMeta(int p, int start, double extent, int kind, int run) {
    _starts[p] = start;
    _extents[p] = extent;
    _kinds[p] = kind;
    _runs[p] = run;
    _tiles[p] = 0;
  }

  // Appends a piece at the end, at the lanes [top].
  void _append(int start, Float64List top, double extent, int kind, int run) {
    final p = _pieces;
    _ensureCapacity(p + 1);
    for (var l = 0; l < _lanes; l++) {
      _tops[p * _lanes + l] = p > _movedFrom[l] ? top[l] - _moved[l] : top[l];
    }
    _setMeta(p, start, extent, kind, run);
    _pieces = p + 1;
  }

  void _queueCut(int c) {
    if (c >= _itemCount) return;
    final p = _pieceOf(c);
    if (_starts[p] == c) return;
    _cutIdx.add(c);
    _cutPiece.add(p);
  }

  // Moves the pieces from [p] on, and the end, by [delta], lane by lane,
  // with the pending moves.
  void _moveFrom(int p, Float64List delta) {
    for (var l = 0; l < _lanes; l++) {
      final (mf, mv) = mergeMove(
        _pieces,
        (_movedFrom[l], _moved[l]),
        p,
        delta[l],
        (from, to, d) {
          for (var q = from; q < to; q++) {
            _tops[q * _lanes + l] += d;
          }
          _store.noteMoved(to - from);
        },
      );
      _movedFrom[l] = mf;
      _moved[l] = mv;
      _end[l] += delta[l];
    }
  }

  // Lane [l] of the top of piece [p].
  double _lane(int p, int l) =>
      _tops[p * _lanes + l] + (p < _movedFrom[l] ? 0 : _moved[l]);

  double _top(int p) => _sum(isList ? 0 : _tiles[p], p);

  // Writes the lanes of the top of list item [index] (of [piece], else
  // its own), or of its end ([after]), into [out]; [stored]: as [_tops]
  // holds them.
  void _laneAt(
    int index,
    Float64List out, {
    int? piece,
    bool after = false,
    bool stored = false,
  }) {
    final p = piece ?? _pieceOf(index);
    final kind = _kinds[p];
    final n = index - _starts[p] + (after ? 1 : 0);
    for (var l = 0; l < _lanes; l++) {
      out[l] = stored ? _tops[p * _lanes + l] : _lane(p, l);
    }
    out[0] += n * ((kind < 0 ? _extents[p] : 0) + _mainGap);
    if (after) out[0] -= _mainGap;
    if (kind >= 0) out[kind + 1] += n;
  }

  // The piece holding item [index].
  int _pieceOf(int index) => mzLowerBound(_starts, index + 1, 0, _pieces) - 1;

  // The cell of item [index] of the grid run [p], or null outside one.
  SliverGridGeometry? _cell(int p, int index) => _runs[p] != 0 && _grid != null
      ? _grid!.getGeometryForChildIndex(index - _starts[p])
      : null;

  /// The offset of item [index].
  double offsetOf(int index) {
    final p = _pieceOf(index);
    if (_cell(p, index) case final cell?) return _top(p) + cell.scrollOffset;
    return _top(p) + (index - _starts[p]) * (_extentIn(p) + _mainGap);
  }

  // The main-axis extent of the items of piece [p] outside a grid run.
  double _extentIn(int p) =>
      _kinds[p] >= 0 ? _estimates[_kinds[p]] : _extents[p];

  /// The main-axis extent of item [i].
  double extentAt(int i) {
    final p = _pieceOf(i);
    return _cell(p, i)?.mainAxisExtent ?? _extentIn(p);
  }

  /// The cross-axis offset of item [i].
  double crossOffsetOf(int i) {
    final p = _pieceOf(i);
    return _runs[p] == 0 ? 0 : _pad.start + (_cell(p, i)?.crossAxisOffset ?? 0);
  }

  /// The cross-axis extent of item [i].
  double crossExtentOf(int i) {
    final p = _pieceOf(i);
    return _runs[p] == 0
        ? _fullCross
        : (_cell(p, i)?.crossAxisExtent ?? _cellCross);
  }

  // Inserts all sorted cut points in [_cutIdx]/[_cutPiece] in a single
  // right-to-left pass so untouched spans shift once instead of once per cut.
  void _applyCuts() {
    assert(isList, 'a grid run is cut');
    final k = _cutIdx.length;
    var readEnd = _pieces;
    var writeEnd = _pieces + k;
    _ensureCapacity(writeEnd);
    for (var l = 0; l < _lanes; l++) {
      final mf = _movedFrom[l];
      if (mf < readEnd) _movedFrom[l] = mf + mzLowerBound(_cutPiece, mf);
    }
    _pieces = writeEnd;
    for (var c = k - 1; c >= 0;) {
      final src = _cutPiece[c];
      final tail = readEnd - src - 1;
      if (tail > 0) _shiftRange(src + 1, readEnd, writeEnd -= tail);
      while (c >= 0 && _cutPiece[c] == src) {
        final idx = _cutIdx[c--];
        _laneAt(idx, _scratch, piece: src, stored: true);
        final w = --writeEnd;
        _tops.setRange(w * _lanes, (w + 1) * _lanes, _scratch);
        _setMeta(w, idx, _extents[src], _kinds[src], _runs[src]);
      }
      if (--writeEnd != src) _shiftRange(src, src + 1, writeEnd);
      readEnd = src;
    }
  }

  /// Sets measured [changes], each changed item then a piece of its own,
  /// and moves the pieces after each; returns false, changing nothing,
  /// when a cell of a grid changed, whose extent the cells fix.
  bool applyChanges(Map<int, double> changes) {
    if (changes.isEmpty) return true;
    if (!isList && changes.keys.any((i) => _runs[_pieceOf(i)] != 0)) {
      return false;
    }
    final order = _orderBuf
      ..clear()
      ..addAll(changes.keys)
      ..sort();
    // Collect needed boundaries in ascending order and insert in one pass.
    _cutIdx.clear();
    _cutPiece.clear();
    var lastCut = -1;
    for (final i in order) {
      if (i != lastCut) _queueCut(i);
      _queueCut(i + 1);
      lastCut = i + 1;
    }
    if (_cutIdx.isNotEmpty) _applyCuts();
    // The pieces between two changes move by the changes before them, now;
    // those after the last one by all of them, as one pending move.
    final delta = _scratch..fillRange(0, _lanes, 0);
    var from = _pieceOf(order.first);
    for (final i in order) {
      final p = from < _pieces && _starts[from] == i ? from : _pieceOf(i);
      for (var l = 0; l < _lanes; l++) {
        if (delta[l] == 0) continue;
        for (var q = from; q <= p; q++) {
          _tops[q * _lanes + l] += delta[l];
        }
      }
      _store.noteMoved(p - from);
      final kind = _kinds[p];
      delta[0] += changes[i]! - (kind < 0 ? _extents[p] : 0);
      if (kind >= 0) delta[kind + 1] -= 1;
      _extents[p] = changes[i]!;
      _kinds[p] = -1;
      from = p + 1;
    }
    _moveFrom(from, delta);
    return true;
  }

  /// Writes every item's place into the arrays (the cross-axis ones when
  /// they hold the items).
  void writeAll(Float64List o, Float64List e, Float64List co, Float64List ce) {
    final cross = co.length >= _itemCount;
    for (var i = 0; i < _itemCount; i++) {
      o[i] = offsetOf(i);
      e[i] = extentAt(i);
      if (cross) {
        co[i] = crossOffsetOf(i);
        ce[i] = crossExtentOf(i);
      }
    }
  }
}

/// Merges a move of the entries from [p] of [n] by [delta] into a pending
/// [move] of those from its first by its distance (a first of [n] or more:
/// none), and returns the pending move left.
///
/// [add] moves now the entries between the two moves or, when fewer, those
/// after the later one: the work follows the distance between the two, not [n].
@internal
(int, double) mergeMove(
  int n,
  (int, double) move,
  int p,
  double delta,
  void Function(int from, int to, double delta) add,
) {
  final (from, moved) = move;
  if (delta == 0 || p >= n) return move;
  if (from >= n) return (p, delta);
  if (from >= p) {
    final keep = from - p <= n - from;
    add(keep ? p : from, keep ? from : n, keep ? -moved : moved);
    return (p, keep ? moved + delta : delta);
  }
  if (p - from <= n - p) {
    add(from, p, moved);
    return (p, moved + delta);
  }
  add(p, n, delta);
  return move;
}
