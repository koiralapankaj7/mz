import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/fuzz_seeds.dart';
import '../support/item_moves.dart';
import '../support/test_rows.dart';

// ---- model based list ----

// Seeded, randomized model-based tests: random structural edits, resizes,
// scroll jumps and reveals on an MzSliver with nested pinned sections,
// checked after every step against a plain Dart model of the list.
//
// A failure names the seed and the steps so far; rerun one seed with
// `--plain-name 'seed <n>'`.

/// Main- and cross-axis size of the viewport; the round-7 config fuzz and
/// the small views of the footers resize it, every other test keeps the
/// defaults.
double _mbViewport = 400;
double _width = 300;

// ---------------------------------------------------------------------------
// Model
// ---------------------------------------------------------------------------

sealed class _Node {
  _Node(this.id, this.h);
  final String id;
  double h;
}

class _Item extends _Node {
  _Item(super.id, super.h);
}

/// A section: header, items, then subsections, then an optional footer.
/// Items before subsections keep each section contiguous, which the pin
/// oracle relies on.
class _Section extends _Node {
  _Section(super.id, super.h, {this.footer});
  final List<_Item> items = [];
  final List<_Section> sections = [];
  double? footer;
}

typedef _MbEntry = ({String id, TestRowKind kind, String? parent, double h});

class _MbModel {
  _MbModel(this.random, {required this.footers});

  final math.Random random;
  final bool footers;
  final List<_Item> topItems = [];
  final List<_Section> topSections = [];
  int _next = 0;

  String _id(String prefix) => '$prefix${_next++}';

  double _itemHeight() => const [24.0, 40.0, 56.0, 90.0][random.nextInt(4)];

  _Section _newSection(int depth) {
    final section = _Section(
      _id('H'),
      const [20.0, 30.0, 40.0][random.nextInt(3)],
      footer: footers && random.nextBool() ? 16 : null,
    );
    for (var k = random.nextInt(8); k > 0; k--) {
      section.items.add(_Item(_id('i'), _itemHeight()));
    }
    if (depth < 2) {
      for (var k = random.nextInt(3); k > 0; k--) {
        section.sections.add(_newSection(depth + 1));
      }
    }
    return section;
  }

  void seed() {
    for (var k = random.nextInt(4); k > 0; k--) {
      topItems.add(_Item(_id('i'), _itemHeight()));
    }
    for (var k = 1 + random.nextInt(4); k > 0; k--) {
      topSections.add(_newSection(0));
    }
  }

  /// Every section with its depth, in order.
  List<(_Section, int)> get allSections {
    final out = <(_Section, int)>[];
    void visit(List<_Section> sections, int depth) {
      for (final s in sections) {
        out.add((s, depth));
        visit(s.sections, depth + 1);
      }
    }

    visit(topSections, 0);
    return out;
  }

  /// Item containers: the top level and every section.
  List<List<_Item>> get itemLists => [
    topItems,
    for (final (s, _) in allSections) s.items,
  ];

  List<_Item> get allItems => [for (final list in itemLists) ...list];

  List<_MbEntry> flatten() {
    final out = <_MbEntry>[];
    void section(_Section s, String? parent) {
      out.add((id: s.id, kind: TestRowKind.header, parent: parent, h: s.h));
      for (final item in s.items) {
        out.add((id: item.id, kind: TestRowKind.item, parent: s.id, h: item.h));
      }
      for (final sub in s.sections) {
        section(sub, s.id);
      }
      if (s.footer case final f?) {
        out.add((
          id: '${s.id}/f',
          kind: TestRowKind.footer,
          parent: s.id,
          h: f,
        ));
      }
    }

    for (final item in topItems) {
      out.add((id: item.id, kind: TestRowKind.item, parent: null, h: item.h));
    }
    for (final s in topSections) {
      section(s, null);
    }
    return out;
  }

  // ---- Edits; each returns a description for the failure log ----

  String insertItem() {
    final lists = itemLists;
    final list = lists[random.nextInt(lists.length)];
    final at = random.nextInt(list.length + 1);
    final item = _Item(_id('i'), _itemHeight());
    list.insert(at, item);
    return 'insert ${item.id} at $at';
  }

  String? removeItem() {
    final items = allItems;
    if (items.isEmpty) return null;
    final item = items[random.nextInt(items.length)];
    for (final list in itemLists) {
      list.remove(item);
    }
    return 'remove ${item.id}';
  }

  String? moveItem() {
    final items = allItems;
    if (items.isEmpty) return null;
    final item = items[random.nextInt(items.length)];
    for (final list in itemLists) {
      list.remove(item);
    }
    final lists = itemLists;
    final list = lists[random.nextInt(lists.length)];
    final at = random.nextInt(list.length + 1);
    list.insert(at, item);
    return 'move ${item.id} to $at';
  }

  String? resizeItem() {
    final items = allItems;
    if (items.isEmpty) return null;
    final item = items[random.nextInt(items.length)]..h = _itemHeight();
    return 'resize ${item.id} to ${item.h}';
  }

  String addSection() {
    final sections = allSections.where((e) => e.$2 < 2).toList();
    final parentPick = random.nextInt(sections.length + 1);
    final list = parentPick == sections.length
        ? topSections
        : sections[parentPick].$1.sections;
    final depth = parentPick == sections.length
        ? 0
        : sections[parentPick].$2 + 1;
    final section = _newSection(depth);
    list.insert(random.nextInt(list.length + 1), section);
    return 'add section ${section.id}';
  }

  String? removeSection() {
    final sections = allSections;
    if (sections.length <= 1) return null;
    final (victim, _) = sections[random.nextInt(sections.length)];
    topSections.remove(victim);
    for (final (s, _) in sections) {
      s.sections.remove(victim);
    }
    return 'remove section ${victim.id}';
  }
}

// ---------------------------------------------------------------------------
// Pin oracle
// ---------------------------------------------------------------------------

/// Natural offsets and the total extent.
(List<double>, double) _offsets(List<_MbEntry> entries) {
  final offsets = <double>[];
  var y = 0.0;
  for (final entry in entries) {
    offsets.add(y);
    y += entry.h;
  }
  return (offsets, y);
}

/// Expected pinned headers (id → top) at [scroll]: a header pins once it
/// reaches the chain of shallower pinned headers, and the next header at
/// its depth or shallower pushes it up (as in
/// widgets/sliver_matrix_test). A header that leaves nothing of the
/// viewport ([_mbViewport]) below it scrolls with its rows, and so do the
/// deeper ones.
Map<String, double> _expectedChain(
  List<_MbEntry> entries,
  List<double> offsets,
  double total,
  double scroll,
) {
  final index = {for (var i = 0; i < entries.length; i++) entries[i].id: i};
  final depth = <int, int>{};
  final headers = <int>[];
  for (var i = 0; i < entries.length; i++) {
    if (entries[i].kind != TestRowKind.header) continue;
    final parent = entries[i].parent;
    depth[i] = parent == null ? 0 : depth[index[parent]!]! + 1;
    headers.add(i);
  }
  final secEnd = <int, int>{};
  final nextHdr = <int, int>{};
  final pushAt = <int, double>{};
  for (final h in headers) {
    var nextH = entries.length;
    for (final k in headers) {
      if (k > h && depth[k]! <= depth[h]!) {
        nextH = k;
        break;
      }
    }
    nextHdr[h] = nextH;
    // Section ends at its last item/footer belonging to h or its descendants
    // (before any enclosing ancestor's footer).
    final descendants = <String>{entries[h].id};
    var sEnd = h + 1;
    while (sEnd < nextH) {
      final e = entries[sEnd];
      if (e.kind == TestRowKind.header) {
        if (descendants.contains(e.parent)) descendants.add(e.id);
        sEnd++;
      } else if (e.kind == TestRowKind.footer) {
        if (!descendants.contains(e.parent)) break;
        sEnd++;
      } else {
        sEnd++;
      }
    }
    secEnd[h] = sEnd;
    final hasOwnFooter =
        sEnd - 1 > h &&
        entries[sEnd - 1].kind == TestRowKind.footer &&
        entries[sEnd - 1].parent == entries[h].id;
    pushAt[h] = hasOwnFooter
        ? offsets[sEnd - 1]
        : (sEnd < entries.length ? offsets[sEnd] : total);
  }
  final active = <int>[];
  for (final i in headers) {
    final d = depth[i]!;
    // A nested header pins only below its own (pinned) parent.
    if (d > active.length ||
        (d > 0 && entries[active[d - 1]].id != entries[i].parent)) {
      continue;
    }
    var stacked = 0.0;
    for (var k = 0; k < d; k++) {
      stacked += entries[active[k]].h;
    }
    if (offsets[i] <= scroll + stacked) {
      active
        ..length = d
        ..add(i);
    }
  }
  var fits = 0.0;
  var coveredBottom = 0.0;
  for (var d = 0; d < active.length; d++) {
    final i = active[d];
    final endIdx = secEnd[i]!;
    final closedEarly = endIdx < entries.length && endIdx != nextHdr[i]!;
    if ((closedEarly && offsets[endIdx] - scroll <= coveredBottom) ||
        fits + entries[i].h >= _mbViewport - 1e-10) {
      active.length = d;
      break;
    }
    final bottom = math.min(fits + entries[i].h, pushAt[i]! - scroll);
    coveredBottom = math.max(coveredBottom, bottom);
    fits += entries[i].h;
  }
  final tops = <String, double>{};
  var stacked = 0.0;
  for (final i in active) {
    final pushed = pushAt[i]! - scroll - entries[i].h;
    tops[entries[i].id] = pushed < stacked ? pushed : stacked;
    stacked += entries[i].h;
  }
  return tops;
}

// ---------------------------------------------------------------------------
// Widget under test
// ---------------------------------------------------------------------------

const _noOverscroll = _NoOverscroll();

class _NoOverscroll extends MaterialScrollBehavior {
  const _NoOverscroll();
  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

class _Row extends StatelessWidget {
  _Row(this.entry) : horizontal = _isHorizontal;
  final _MbEntry entry;
  final bool horizontal;
  @override
  Widget build(BuildContext context) => horizontal
      ? SizedBox(width: entry.h, child: Text(entry.id))
      : SizedBox(height: entry.h, child: Text(entry.id));
}

/// Layout and scroll direction of the round-6 groups; every other group
/// runs a plain vertical list. Round 9 added a horizontal list in a
/// right-to-left app ([rtl], laid out from the right edge), a shrink-wrapped
/// list, a grid and a masonry in a right-to-left app (columns from the
/// right), and a list before its scroll view's center ([beforeCenter]: it
/// grows up from the bottom edge, as the older messages of a chat do).
enum _Shape {
  list,
  horizontal,
  reverse,
  grid,
  masonry,
  rtl,
  shrinkWrap,
  rtlGrid,
  rtlMasonry,
  beforeCenter,
}

bool get _isHorizontal => _shape == _Shape.horizontal || _shape == _Shape.rtl;

/// The shape the running test builds; set at the start of each test.
_Shape _shape = _Shape.list;

bool get _isGrid => switch (_shape) {
  _Shape.grid || _Shape.masonry || _Shape.rtlGrid || _Shape.rtlMasonry => true,
  _ => false,
};

MzSliverLayout _layoutFor(_Shape shape) => switch (shape) {
  _Shape.grid || _Shape.rtlGrid => const MzGridLayout(
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
      mainAxisExtent: 50,
    ),
  ),
  _Shape.masonry || _Shape.rtlMasonry => const MzMasonryLayout(
    gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
    ),
    mainAxisSpacing: 4,
    crossAxisSpacing: 4,
  ),
  _ => const MzListLayout(),
};

/// Maps a global rect into the list's frame: main axis down from the
/// leading edge, cross axis across.
Rect _toListFrame(Rect r) => switch (_shape) {
  _Shape.horizontal => Rect.fromLTRB(r.top, r.left, r.bottom, r.right),
  _Shape.rtl => Rect.fromLTRB(
    r.top,
    _mbViewport - r.right,
    r.bottom,
    _mbViewport - r.left,
  ),
  _Shape.reverse || _Shape.beforeCenter => Rect.fromLTRB(
    r.left,
    _mbViewport - r.bottom,
    r.right,
    _mbViewport - r.top,
  ),
  _ => r,
};

/// Inverse of [_toListFrame] for a point.
Offset _toGlobal(Offset p) => switch (_shape) {
  _Shape.horizontal => Offset(p.dy, p.dx),
  _Shape.rtl => Offset(_mbViewport - p.dy, p.dx),
  _Shape.reverse || _Shape.beforeCenter => Offset(p.dx, _mbViewport - p.dy),
  _ => p,
};

Widget _mbHost(
  List<_MbEntry> entries, {
  required ScrollController controller,
  required GlobalKey<MzSliverState> listKey,
  required bool declared,
  required int version,
}) => MaterialApp(
  // Android's stretch overscroll leaves a decaying scale on the whole view
  // after a reveal or auto-scroll hits an end (round 5's 0.0034 px "gap");
  // the oracle measures the list, not that effect.
  scrollBehavior: _noOverscroll,
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: _width,
      height: _mbViewport,
      child: CustomScrollView(
        controller: controller,
        slivers: [
          MzSliver(
            key: listKey,
            delegate: testIndexed(
              itemCount: entries.length,
              idAt: (i) => entries[i].id,
              kindAt: (i) => entries[i].kind,
              sectionIdAt: (i) => entries[i].parent,
              // Measured mode measures items; headers and footers declare.
              extentAt: (i) => declared || entries[i].kind != TestRowKind.item
                  ? entries[i].h
                  : null,
              itemBuilder: (_, i) => _Row(entries[i]),
              dataVersion: version,
            ),
          ),
        ],
      ),
    ),
  ),
);

/// Rendered (onstage) entry rects by id, relative to the viewport.
Map<String, Rect> _mbRendered(WidgetTester tester) {
  final out = <String, Rect>{};
  for (final element in find.byType(_Row).evaluate()) {
    final row = element.widget as _Row;
    final box = element.renderObject! as RenderBox;
    if (!box.attached || !box.hasSize) continue;
    final rect = _toListFrame(box.localToGlobal(Offset.zero) & box.size);
    expect(
      out.containsKey(row.entry.id),
      isFalse,
      reason: '${row.entry.id} twice',
    );
    out[row.entry.id] = rect;
  }
  return out;
}

// ---------------------------------------------------------------------------
// Invariants
// ---------------------------------------------------------------------------

void _checkInvariants(
  WidgetTester tester,
  List<_MbEntry> entries,
  ScrollController controller, {
  required bool declared,
  required String when,
}) {
  if (_isGrid) {
    _checkGridInvariants(tester, entries, controller, when: when);
    return;
  }
  final position = controller.position;
  final scroll = _listScroll(position);
  expect(scroll, greaterThanOrEqualTo(_listMin(position) - 0.01), reason: when);
  expect(scroll, lessThanOrEqualTo(_listMax(position) + 0.01), reason: when);
  final (offsets, total) = _offsets(entries);
  if (declared) {
    expect(
      _listMax(position),
      moreOrLessEquals(math.max(0, total - _mbViewport)),
      reason: 'scroll range $when',
    );
  }
  final rendered = _mbRendered(tester);
  final byId = {for (var i = 0; i < entries.length; i++) entries[i].id: i};
  for (final id in rendered.keys) {
    expect(byId.containsKey(id), isTrue, reason: 'stale row $id $when');
  }
  // Rows take their model height.
  for (final MapEntry(key: id, value: rect) in rendered.entries) {
    expect(
      rect.height,
      moreOrLessEquals(entries[byId[id]!].h),
      reason: '$id height $when',
    );
  }

  final items = [
    for (var i = 0; i < entries.length; i++)
      if (entries[i].kind == TestRowKind.item) i,
  ];
  if (declared) {
    // Every item in view is mounted at its natural position.
    for (final i in items) {
      final top = offsets[i] - scroll;
      final visible = top < _mbViewport && top + entries[i].h > 0;
      final rect = rendered[entries[i].id];
      if (visible) {
        expect(rect, isNotNull, reason: '${entries[i].id} missing $when');
      }
      if (rect != null) {
        expect(
          rect.top,
          moreOrLessEquals(top),
          reason: '${entries[i].id} top $when',
        );
      }
    }
  } else {
    // Rendered items are contiguous with the next entry when both are items
    // and in index order down the screen.
    for (var k = 0; k + 1 < entries.length; k++) {
      final a = rendered[entries[k].id];
      final b = rendered[entries[k + 1].id];
      if (a == null || b == null) continue;
      if (entries[k].kind != TestRowKind.item ||
          entries[k + 1].kind != TestRowKind.item) {
        continue;
      }
      expect(
        b.top,
        moreOrLessEquals(a.bottom),
        reason: '${entries[k].id}→${entries[k + 1].id} gap $when',
      );
    }
    // The visible band is covered: no blank gap between rendered entries.
    final rects = [
      for (final i in items)
        if (rendered[entries[i].id] case final r?)
          if (r.bottom > 0 && r.top < _mbViewport) r,
    ];
    final allRects = [
      for (final id in rendered.keys)
        if (rendered[id]!.bottom > 0 && rendered[id]!.top < _mbViewport)
          rendered[id]!,
    ]..sort((a, b) => a.top.compareTo(b.top));
    var covered = 0.0;
    for (final r in allRects) {
      if (r.top > covered + 0.5) break;
      covered = math.max(covered, r.bottom);
    }
    if (rects.isNotEmpty && scroll < _listMax(position) - 0.5) {
      expect(
        covered,
        greaterThanOrEqualTo(_mbViewport - 0.5),
        reason:
            'blank band from $covered at $scroll / ${_listMax(position)} ${[for (final e in rendered.entries) '${e.key}:${e.value.top.toStringAsFixed(1)}-${e.value.bottom.toStringAsFixed(1)}']}\nitems ${[for (final s in entries) '${s.id}<${s.parent}>${s.h}']}\n$when',
      );
    }
    return;
  }

  // Pinned headers.
  final chain = _expectedChain(entries, offsets, total, scroll);
  var chainBottom = 0.0;
  for (final MapEntry(key: id, value: top) in chain.entries) {
    final h = entries[byId[id]!].h;
    if (top + h <= 0.5) continue;
    final rect = rendered[id];
    expect(rect, isNotNull, reason: 'pinned $id missing $when');
    expect(
      rect!.top,
      moreOrLessEquals(top),
      reason: 'pinned $id top $when chain $chain',
    );
    chainBottom = math.max(chainBottom, top + h);
  }
  for (final MapEntry(key: id, value: rect) in rendered.entries) {
    final i = byId[id]!;
    if (entries[i].kind != TestRowKind.header || chain.containsKey(id)) {
      continue;
    }
    // A header that is not pinned sits at its natural position.
    expect(
      rect.top,
      moreOrLessEquals(offsets[i] - scroll),
      reason: 'unpinned $id top $when chain $chain',
    );
  }

  // Pinned footers.
  final viewport = _shape == _Shape.shrinkWrap
      ? math.min(_mbViewport, total)
      : _mbViewport;
  final atEdge = <String>{};
  final footers = _expectedFooters(
    entries,
    offsets,
    scroll,
    viewport,
    chain.keys,
    atEdge,
  );
  for (final MapEntry(key: id, value: rect) in rendered.entries) {
    final i = byId[id]!;
    if (entries[i].kind != TestRowKind.footer) continue;
    final natural = offsets[i] - scroll;
    final top = footers[id] ?? natural;
    final header = byId[entries[i].parent];
    expect(
      rect.top,
      atEdge.contains(id)
          ? anyOf(
              moreOrLessEquals(natural),
              moreOrLessEquals(offsets[header!] + entries[header].h - scroll),
            )
          : moreOrLessEquals(top),
      reason:
          '${footers.containsKey(id) ? 'pinned' : 'unpinned'} footer $id '
          'top $when footers $footers',
    );
  }
  for (final MapEntry(key: id, value: top) in footers.entries) {
    if (top >= viewport - 0.5) continue;
    expect(rendered[id], isNotNull, reason: 'pinned footer $id missing $when');
  }

  // Whatever pins leaves some of the viewport for rows, if there are any.
  if (entries.every((entry) => entry.kind != TestRowKind.item)) return;
  final pinnedEnd = chain.keys.fold<double>(
    0,
    (end, id) => math.max(end, rendered[id]?.bottom ?? 0),
  );
  final pinnedStart = footers.keys.fold(
    _mbViewport,
    (start, id) => math.min(start, rendered[id]?.top ?? _mbViewport),
  );
  expect(
    pinnedStart - pinnedEnd,
    greaterThan(0),
    reason: 'no room for rows $when chain $chain footers $footers',
  );
}

/// Expected pinned footers (id → top) at [scroll] in a viewport [viewport]
/// long: at each depth, shallowest first, the footer of the last section
/// whose header starts above the bottom edge pins at that edge (above the
/// shallower footers pinned there) while its own place is below it, but
/// never above its header's bottom. One that would leave nothing beside the
/// headers that pin in its own section, whole, scrolls with its rows, and so do
/// the deeper ones. Those headers are the pinned [chain] if its own is one of
/// it, and its own with the ones around it otherwise.
///
/// Whether a header starts above an edge that it lies on is a matter of
/// rounding. Its footer, below the edge either way, goes in [atEdge]: it is
/// under its header or in its own place.
Map<String, double> _expectedFooters(
  List<_MbEntry> entries,
  List<double> offsets,
  double scroll,
  double viewport,
  Iterable<String> chain,
  Set<String> atEdge,
) {
  final index = {for (var i = 0; i < entries.length; i++) entries[i].id: i};
  double heightOf(String id) => entries[index[id]!].h;
  double headersOver(String header) {
    if (chain.contains(header)) {
      return chain.fold(0, (extent, id) => extent + heightOf(id));
    }
    final around = [
      for (String? id = header; id != null; id = entries[index[id]!].parent) id,
    ];
    var extent = 0.0;
    for (final id in around.reversed) {
      if (extent + heightOf(id) >= _mbViewport - 1e-10) break;
      extent += heightOf(id);
    }
    return extent;
  }

  final depthOf = <int, int>{};
  final byDepth = <int, List<int>>{};
  for (var i = 0; i < entries.length; i++) {
    final parent = entries[i].parent;
    if (entries[i].kind == TestRowKind.header) {
      depthOf[i] = parent == null ? 0 : depthOf[index[parent]!]! + 1;
    } else if (entries[i].kind == TestRowKind.footer) {
      (byDepth[depthOf[index[parent]!]!] ??= []).add(i);
    }
  }
  final tops = <String, double>{};
  var stackedBottom = 0.0;
  for (final depth in byDepth.keys.toList()..sort()) {
    final bottom = viewport - stackedBottom;
    int? candidate;
    for (final f in byDepth[depth]!) {
      final start = offsets[index[entries[f].parent]!] - scroll;
      if ((start - bottom).abs() <= 1e-10) atEdge.add(entries[f].id);
      if (start < bottom) candidate = f;
    }
    if (candidate == null) continue;
    final h = entries[candidate].h;
    final natural = offsets[candidate] - scroll;
    if (natural < bottom - h) continue;
    final parent = entries[candidate].parent!;
    if (headersOver(parent) + stackedBottom + h >= _mbViewport - 1e-10) break;
    final header = index[parent]!;
    final headerBottom = offsets[header] + entries[header].h - scroll;
    final top = math.max(bottom - h, headerBottom);
    tops[entries[candidate].id] = top;
    stackedBottom += (bottom - top).clamp(0.0, h);
  }
  return tops;
}

/// Grids and masonry place cells in columns; check what holds for any
/// arrangement: in range, nothing stale, cells of a section never overlap
/// and never go back up the screen in index order (in a masonry, within a
/// column: rows measured above the view settle in their column, so the
/// shown tiles do not move), and the visible band is not empty while there
/// are items.
void _checkGridInvariants(
  WidgetTester tester,
  List<_MbEntry> entries,
  ScrollController controller, {
  required String when,
}) {
  final position = controller.position;
  expect(
    position.pixels,
    inInclusiveRange(
      position.minScrollExtent - 0.01,
      position.maxScrollExtent + 0.01,
    ),
    reason: when,
  );
  final rendered = _mbRendered(tester);
  final ids = {for (final s in entries) s.id};
  for (final id in rendered.keys) {
    expect(ids.contains(id), isTrue, reason: 'stale $id $when');
  }
  final masonry = _shape == _Shape.masonry || _shape == _Shape.rtlMasonry;
  final prevs = <double, Rect>{};
  final cells = <Rect>[];
  for (final s in entries) {
    if (s.kind != TestRowKind.item) {
      prevs.clear();
      cells.clear();
      continue;
    }
    final r = rendered[s.id];
    if (r == null) continue;
    final column = masonry ? r.left.roundToDouble() : 0.0;
    final prev = prevs[column];
    if (prev != null) {
      expect(
        r.top,
        greaterThanOrEqualTo(prev.top - 0.5),
        reason: '${s.id} order $when',
      );
    }
    for (final c in cells) {
      final overlap = c.intersect(r);
      expect(
        overlap.width > 0.5 && overlap.height > 0.5,
        isFalse,
        reason: '${s.id} $r overlaps $c $when',
      );
    }
    cells.add(r);
    prevs[column] = r;
  }
  if (entries.any((s) => s.kind == TestRowKind.item)) {
    expect(
      rendered.values.any((r) => r.bottom > 0 && r.top < _mbViewport),
      isTrue,
      reason: 'nothing in view $when',
    );
  }
}

// ---------------------------------------------------------------------------
// Driver
// ---------------------------------------------------------------------------

/// Pumps [frames] frames, then lets an out-of-range scroll position spring
/// back: measured rows that come out shorter than estimated can shrink the
/// scroll range under the current offset.
Future<void> _mbSettle(
  WidgetTester tester,
  ScrollController controller, [
  int frames = 8,
]) async {
  await tester.pump();
  for (var f = 0; f < frames; f++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  for (var f = 0; f < 120 && controller.position.outOfRange; f++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _run(
  WidgetTester tester,
  int seed, {
  required bool declared,
  required bool footers,
  bool smallView = false,
}) async {
  final random = math.Random(seed);
  if (smallView) {
    addTearDown(() => _mbViewport = 400);
    _mbViewport = 50.0 + random.nextInt(90);
  }
  final model = _MbModel(random, footers: footers)..seed();
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final listKey = GlobalKey<MzSliverState>();
  var version = 0;
  var entries = model.flatten();
  final log = <String>[
    'seed $seed declared=$declared footers=$footers view=$_mbViewport',
  ];

  Future<void> rebuild() async {
    entries = model.flatten();
    await tester.pumpWidget(
      _mbHost(
        entries,
        controller: controller,
        listKey: listKey,
        declared: declared,
        version: ++version,
      ),
    );
    await _mbSettle(tester, controller);
  }

  await rebuild();
  for (var step = 0; step < 50; step++) {
    final op = random.nextInt(9);
    String? what;
    switch (op) {
      case 0:
        what = model.insertItem();
      case 1:
        what = model.removeItem();
      case 2:
        what = model.moveItem();
      case 3:
        what = model.resizeItem();
      case 4:
        what = model.addSection();
      case 5:
        what = model.removeSection();
      case 6:
      case 7:
        final max = controller.position.maxScrollExtent;
        final to = random.nextDouble() * max;
        controller.jumpTo(to);
        what = 'jump ${to.toStringAsFixed(1)}';
        await _mbSettle(tester, controller);
      case 8:
        if (entries.isEmpty) break;
        final target = random.nextInt(entries.length);
        final alignment = const <double?>[null, 0, 0.5, 1][random.nextInt(4)];
        what = 'reveal ${entries[target].id} alignment $alignment';
        log.add(what);
        unawaited(
          listKey.currentState!.revealIndex(target, alignment: alignment),
        );
        await _mbSettle(tester, controller, 30);
        _checkReveal(
          tester,
          entries,
          target,
          alignment,
          controller,
          declared: declared,
          footers: footers,
          when: log.join('\n'),
        );
        what = null;
    }
    if (what == null) continue;
    log.add(what);
    if (op <= 5) await rebuild();
    _checkInvariants(
      tester,
      entries,
      controller,
      declared: declared,
      when: log.join('\n'),
    );
    expect(tester.takeException(), isNull, reason: log.join('\n'));
  }
}

void _checkReveal(
  WidgetTester tester,
  List<_MbEntry> entries,
  int target,
  double? alignment,
  ScrollController controller, {
  required bool declared,
  required bool footers,
  required String when,
}) {
  final rendered = _mbRendered(tester);
  final entry = entries[target];
  final rect = rendered[entry.id];
  expect(rect, isNotNull, reason: 'revealed ${entry.id} missing\n$when');
  if (entry.kind != TestRowKind.item || footers) return;
  // The band below the pinned headers, above the viewport's end.
  var chainBottom = 0.0;
  for (final MapEntry(key: id, value: r) in rendered.entries) {
    final i = entries.indexWhere((s) => s.id == id);
    if (entries[i].kind == TestRowKind.header &&
        r.top <= 0.5 + chainBottom &&
        r.bottom > chainBottom) {
      chainBottom = r.bottom;
    }
  }
  final position = controller.position;
  final atStart = _listScroll(position) <= _listMin(position) + 0.5;
  final atEnd = _listScroll(position) >= _listMax(position) - 0.5;
  if (alignment == null || alignment == 0) {
    if (!atEnd) {
      expect(
        rect!.top,
        greaterThanOrEqualTo(chainBottom - 0.5),
        reason: 'revealed ${entry.id} under the headers ($chainBottom)\n$when',
      );
    }
  }
  if (alignment == 0 && !atEnd) {
    expect(
      rect!.top,
      moreOrLessEquals(chainBottom, epsilon: 0.5),
      reason: 'alignment 0 ${entry.id}\n$when',
    );
  }
  if ((alignment == null || alignment == 1) && !atStart) {
    expect(
      rect!.bottom,
      lessThanOrEqualTo(_mbViewport + 0.5),
      reason: 'revealed ${entry.id} past the end\n$when',
    );
  }
}

// ---------------------------------------------------------------------------
// Round 5: extent modes, drags (items and headers), anchoring and changes
// made while a reveal or a drop animation is still running.
// ---------------------------------------------------------------------------

/// Which entries declare their extent; the rest are measured.
enum _Extents { declared, items, all, mixed }

extension on _MbModel {
  /// Rebuilds the tree from a flat list whose sections are contiguous.
  /// Items that land after a subsection join the end of their section's
  /// own items (the app normalizes the drop).
  void rebuildFrom(List<_MbEntry> entries) {
    topItems.clear();
    topSections.clear();
    final stack = <_Section>[];
    void popTo(String? id) {
      while (stack.isNotEmpty && stack.last.id != id) {
        stack.removeLast();
      }
    }

    for (final entry in entries) {
      switch (entry.kind) {
        case TestRowKind.header || TestRowKind.section:
          popTo(entry.parent);
          final section = _Section(entry.id, entry.h);
          (stack.isEmpty ? topSections : stack.last.sections).add(section);
          stack.add(section);
        case TestRowKind.item:
          popTo(entry.parent);
          (stack.isEmpty ? topItems : stack.last.items).add(
            _Item(entry.id, entry.h),
          );
        case TestRowKind.footer:
          popTo(entry.parent);
          stack.removeLast().footer = entry.h;
      }
    }
  }
}

/// The section an entry inserted at [at] of [entries] joins.
String? _parentAt(List<_MbEntry> entries, int at) {
  if (at == 0) return null;
  final before = entries[at - 1];
  return switch (before.kind) {
    TestRowKind.header || TestRowKind.section => before.id,
    TestRowKind.item => before.parent,
    TestRowKind.footer =>
      entries.firstWhere((s) => s.id == before.parent).parent,
  };
}

/// One past the last entry of the section headed by `entries[h]`.
int _blockEnd(List<_MbEntry> entries, int h) {
  final inside = {entries[h].id};
  var end = h + 1;
  while (end < entries.length && inside.contains(entries[end].parent)) {
    if (entries[end].kind == TestRowKind.header) inside.add(entries[end].id);
    end++;
  }
  return end;
}

bool _declares(_Extents extents, _MbEntry entry) => switch (extents) {
  _Extents.declared => true,
  _Extents.items => entry.kind != TestRowKind.item,
  _Extents.all => false,
  _Extents.mixed => entry.id.hashCode.isEven,
};

Widget _opsHost(
  List<_MbEntry> entries, {
  required ScrollController controller,
  required GlobalKey<MzSliverState> listKey,
  required _Extents extents,
  required int version,
  required bool anchoring,
  MzReorderConfig? reorder,
  GlobalKey<MzSliverState>? reorderController,
}) => MaterialApp(
  // Android's stretch overscroll leaves a decaying scale on the whole view
  // after a reveal or auto-scroll hits an end (round 5's 0.0034 px "gap");
  // the oracle measures the list, not that effect.
  scrollBehavior: _noOverscroll,
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: _isHorizontal ? _mbViewport : _width,
      height: _isHorizontal ? _width : _mbViewport,
      child: _shapedScrollView(
        controller: controller,
        slivers: [
          MzSliver(
            key: reorderController ?? listKey,
            layout: _layoutFor(_shape),
            scrollAnchoring: anchoring,
            reorder: reorder,

            delegate: testIndexed(
              itemCount: entries.length,
              idAt: (i) => entries[i].id,
              kindAt: (i) => entries[i].kind,
              sectionIdAt: (i) => entries[i].parent,
              extentAt: (i) =>
                  _declares(extents, entries[i]) ? entries[i].h : null,
              itemBuilder: (_, i) => _Row(entries[i]),
              dataVersion: version,
            ),
          ),
        ],
      ),
    ),
  ),
);

/// The list's own scroll offset at [p]: before the center, the list grows
/// against the scroll offset ([_Shape.beforeCenter]).
double _listScroll(ScrollPosition p) =>
    _shape == _Shape.beforeCenter ? -p.pixels : p.pixels;

/// The largest and smallest [_listScroll].
double _listMax(ScrollPosition p) =>
    _shape == _Shape.beforeCenter ? -p.minScrollExtent : p.maxScrollExtent;
double _listMin(ScrollPosition p) =>
    _shape == _Shape.beforeCenter ? -p.maxScrollExtent : p.minScrollExtent;

/// Jumps to list scroll offset [to] (see [_listScroll]).
void _jumpList(ScrollController controller, double to) =>
    controller.jumpTo(_shape == _Shape.beforeCenter ? -to : to);

final Key _centerKey = UniqueKey();

/// The scroll view of [_shape]: its direction, right-to-left text for
/// [_Shape.rtl], shrink-wrapping for [_Shape.shrinkWrap].
Widget _shapedScrollView({
  required ScrollController controller,
  required List<Widget> slivers,
}) {
  final beforeCenter = _shape == _Shape.beforeCenter;
  final view = CustomScrollView(
    controller: controller,
    scrollDirection: _isHorizontal ? Axis.horizontal : Axis.vertical,
    reverse: _shape == _Shape.reverse,
    shrinkWrap: _shape == _Shape.shrinkWrap,
    // Scroll offset zero at the bottom edge, the list above it.
    anchor: beforeCenter ? 1 : 0,
    center: beforeCenter ? _centerKey : null,
    slivers: [
      ...slivers,
      if (beforeCenter) SliverToBoxAdapter(key: _centerKey),
    ],
  );
  return _shape == _Shape.rtl ||
          _shape == _Shape.rtlGrid ||
          _shape == _Shape.rtlMasonry
      ? Directionality(textDirection: TextDirection.rtl, child: view)
      : view;
}

/// Flutter leaves a position idle past the end when the content shrinks
/// under a running `animateTo` (a reveal, the drag auto-scroller); a plain
/// `ListView` does the same. Brings it back as the next user scroll would;
/// returns whether it had to.
bool _clampIdleOverscroll(ScrollController controller) {
  final position = controller.position;
  if (!position.outOfRange || position.activity is! IdleScrollActivity) {
    return false;
  }
  controller.jumpTo(
    position.pixels.clamp(position.minScrollExtent, position.maxScrollExtent),
  );
  return true;
}

Future<void> _runOps(
  WidgetTester tester,
  int seed, {
  required _Extents extents,
  required bool anchoring,
  int steps = 30,
}) async {
  final random = math.Random(seed);
  final model = _MbModel(random, footers: true)..seed();
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final reorderController = GlobalKey<MzSliverState>();
  final listKey = reorderController;
  var version = 0;
  var entries = model.flatten();
  var mode = extents;
  final log = <String>[
    'ops seed $seed extents=$extents anchoring=$anchoring shape=$_shape',
  ];
  var reorders = 0;
  var ends = 0;
  var starts = 0;

  // Like setState in onReorder: the next frame builds the new data. The
  // old list stays untouched for the widget that still holds it.
  void applyReorder(int from, int to) {
    entries = [...entries];
    final moved = entries[from];
    log.add('  onReorder ${moved.id} $from → $to');
    if (moved.kind == TestRowKind.header) {
      final end = _blockEnd(entries, from);
      final block = entries.sublist(from, end);
      // `to` indexes the list without the dragged header.
      final rest = [...entries]..removeAt(from);
      final anchor = to < rest.length ? rest[to].id : null;
      entries.removeRange(from, end);
      var at = anchor == null
          ? entries.length
          : entries.indexWhere((s) => s.id == anchor);
      // Dropped inside its own section: put it back.
      if (at < 0) at = from.clamp(0, entries.length);
      block[0] = (
        id: moved.id,
        kind: moved.kind,
        parent: _parentAt(entries, at),
        h: moved.h,
      );
      entries.insertAll(at, block);
    } else {
      entries.removeAt(from);
      final at = to.clamp(0, entries.length);
      entries.insert(at, (
        id: moved.id,
        kind: moved.kind,
        parent: _parentAt(entries, at),
        h: moved.h,
      ));
    }
    model.rebuildFrom(entries);
    entries = model.flatten();
  }

  // A dragged header moves its section: `to` indexes the list without it.
  void applySectionMove(int from, int count, int to) {
    entries = [...entries];
    final moved = entries[from];
    log.add('  section drop ${moved.id} $from +$count → $to');
    expect(from + count, _blockEnd(entries, from), reason: log.join('\n'));
    final block = entries.sublist(from, from + count);
    entries.removeRange(from, from + count);
    final at = to.clamp(0, entries.length);
    block[0] = (
      id: moved.id,
      kind: moved.kind,
      parent: _parentAt(entries, at),
      h: moved.h,
    );
    entries.insertAll(at, block);
    model.rebuildFrom(entries);
    entries = model.flatten();
  }

  final config = MzReorderConfig(
    canDrag: (index) => entries[index].kind != TestRowKind.footer,
    onReorderStart: (_) => starts++,
    onReorder: (drop) {
      reorders++;
      if (entries[drop.fromIndex].kind == TestRowKind.header) {
        applySectionMove(drop.indices.first, drop.count, drop.toIndex);
      } else {
        applyReorder(drop.fromIndex, drop.toIndex);
      }
    },
    onReorderEnd: (_) => ends++,
  );

  Widget build() {
    expect(
      {for (final s in entries) s.id}.length,
      entries.length,
      reason: 'model ids unique\n${log.join('\n')}',
    );
    return _opsHost(
      entries,
      controller: controller,
      listKey: listKey,
      extents: mode,
      version: ++version,
      anchoring: anchoring,
      reorder: config,
      reorderController: reorderController,
    );
  }

  String? resizePinned() {
    final sections = model.allSections;
    if (sections.isEmpty) return null;
    final (section, _) = sections[random.nextInt(sections.length)];
    if (random.nextBool()) {
      section.h = const [20.0, 30.0, 44.0][random.nextInt(3)];
      return 'resize header ${section.id} to ${section.h}';
    }
    section.footer = section.footer == null ? 24 : null;
    return 'footer ${section.id} ${section.footer}';
  }

  /// A random structural edit, or null.
  String? edit() {
    final what = switch (random.nextInt(7)) {
      0 => model.insertItem(),
      1 => model.removeItem(),
      2 => model.moveItem(),
      3 => model.resizeItem(),
      4 => model.addSection(),
      5 => model.removeSection(),
      _ => resizePinned(),
    };
    entries = model.flatten();
    return what;
  }

  await tester.pumpWidget(build());
  await _mbSettle(tester, controller);

  for (var step = 0; step < steps; step++) {
    switch (random.nextInt(8)) {
      case 0:
      case 1:
        final what = edit();
        if (what == null) continue;
        log.add(what);
        await tester.pumpWidget(build());
        await _mbSettle(tester, controller);
      case 2:
        final to = random.nextDouble() * _listMax(controller.position);
        _jumpList(controller, to);
        log.add('jump ${to.toStringAsFixed(1)}');
        await _mbSettle(tester, controller);
      case 3:
        // Change data or config while an animated reveal is running.
        if (entries.isEmpty) continue;
        final target = random.nextInt(entries.length);
        log.add('animated reveal ${entries[target].id}');
        unawaited(
          listKey.currentState!.revealIndex(
            target,
            duration: const Duration(milliseconds: 300),
            alignment: const <double?>[null, 0, 1][random.nextInt(3)],
          ),
        );
        await tester.pump();
        await tester.pump(Duration(milliseconds: 20 + random.nextInt(200)));
        switch (random.nextInt(4)) {
          case 0:
            mode = _Extents.values[random.nextInt(_Extents.values.length)];
            log.add('  mid-reveal extents → $mode');
          case 1:
            final to = random.nextDouble() * _listMax(controller.position);
            _jumpList(controller, to);
            log.add('  mid-reveal jump ${to.toStringAsFixed(1)}');
          default:
            log.add('  mid-reveal ${edit()}');
        }
        await tester.pumpWidget(build());
        for (var f = 0; f < 30; f++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await _mbSettle(tester, controller);
      default:
        // Drag an item or a header; sometimes change data while the drop
        // settles.
        final rendered = _mbRendered(tester);
        final candidates = [
          for (final entry in entries)
            if (entry.kind != TestRowKind.footer)
              if (rendered[entry.id] case final r?)
                if (r.top >= 0 && r.bottom <= _mbViewport) entry.id,
        ];
        if (candidates.isEmpty) continue;
        final id = candidates[random.nextInt(candidates.length)];
        final from = rendered[id]!.center;
        final kind = random.nextInt(4); // drop, escape, auto-scroll, mid-edit
        final cross = _isGrid ? random.nextDouble() * _width : from.dx;
        final start = _toGlobal(from);
        final target = _toGlobal(
          kind == 2
              ? Offset(cross, _mbViewport - 4)
              : Offset(cross, random.nextDouble() * _mbViewport),
        );
        log.add(
          'drag $id from $start to $target kind $kind at ${controller.offset}',
        );
        final before = [for (final s in entries) s.id];
        final reordersBefore = reorders;
        final endsBefore = ends;
        final gesture = await tester.startGesture(start);
        await tester.pump(const Duration(milliseconds: 600));
        if (!reorderController.currentState!.isDragging) {
          await gesture.up();
          await _mbSettle(tester, controller);
          log.add('  no pickup');
          continue;
        }
        for (var k = 1; k <= 6; k++) {
          await gesture.moveTo(Offset.lerp(start, target, k / 6)!);
          await tester.pump(const Duration(milliseconds: 50));
        }
        if (kind == 2) {
          for (var f = 0; f < 20; f++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
        }
        expect(tester.takeException(), isNull, reason: log.join('\n'));
        if (kind == 1) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump();
        }
        await gesture.up();
        await tester.pumpWidget(build());
        if (kind == 3) {
          await tester.pump(const Duration(milliseconds: 60));
          log.add('  mid-settle ${edit()}');
          await tester.pumpWidget(build());
        }
        await tester.pumpAndSettle();
        // onReorder runs once the drop settles; rebuild like setState.
        await tester.pumpWidget(build());
        await _mbSettle(tester, controller);
        expect(
          reorderController.currentState!.isDragging,
          isFalse,
          reason: log.join('\n'),
        );
        // One end, or none when the list's new data ended the drag (its
        // count changed mid-drag): configured state, reported to no one,
        // and nothing moved.
        expect(
          ends - endsBefore,
          inInclusiveRange(0, 1),
          reason: 'one end\n${log.join('\n')}',
        );
        if (ends == endsBefore) {
          expect(reorders, reordersBefore, reason: log.join('\n'));
        }
        expect(
          reorders - reordersBefore,
          lessThanOrEqualTo(1),
          reason: log.join('\n'),
        );
        if (kind == 1) {
          expect(reorders, reordersBefore, reason: log.join('\n'));
          expect(
            [for (final s in entries) s.id],
            before,
            reason: log.join('\n'),
          );
        }
    }
    expect(tester.takeException(), isNull, reason: log.join('\n'));
    if (_clampIdleOverscroll(controller)) {
      log.add('  (clamped an idle overscroll)');
      await _mbSettle(tester, controller);
    }
    _checkInvariants(
      tester,
      entries,
      controller,
      declared: mode == _Extents.declared,
      when: log.join('\n'),
    );
  }
  // Drags the list's data ended mid-drag report no end.
  expect(starts, greaterThanOrEqualTo(ends), reason: log.join('\n'));
}

/// Item edits strictly above or below the rows on screen of a nested,
/// footed list with scrollAnchoring keep those rows in place.
Future<void> _runNestedAnchoring(
  WidgetTester tester,
  int seed, {
  required _Extents extents,
}) async {
  final random = math.Random(seed);
  final model = _MbModel(random, footers: true)..seed();
  for (var k = 0; k < 2; k++) {
    model.addSection();
  }
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final listKey = GlobalKey<MzSliverState>();
  var version = 0;
  var entries = model.flatten();
  final log = ['nested anchoring seed $seed extents=$extents shape=$_shape'];
  Future<void> rebuild() async {
    entries = model.flatten();
    await tester.pumpWidget(
      _opsHost(
        entries,
        controller: controller,
        listKey: listKey,
        extents: extents,
        version: ++version,
        anchoring: true,
      ),
    );
    await tester.pump();
  }

  await rebuild();
  await _mbSettle(tester, controller);
  for (var step = 0; step < 25; step++) {
    _jumpList(controller, random.nextDouble() * _listMax(controller.position));
    await _mbSettle(tester, controller);
    final rendered = _mbRendered(tester);
    // Pinned entries move by design; compare items only.
    final onScreen = [
      for (var i = 0; i < entries.length; i++)
        if (entries[i].kind == TestRowKind.item)
          if (rendered[entries[i].id] case final r?)
            if (r.top >= 0 && r.bottom <= _mbViewport) i,
    ];
    if (onScreen.isEmpty) continue;
    var first = entries.length;
    for (var i = 0; i < entries.length; i++) {
      final r = rendered[entries[i].id];
      if (entries[i].kind == TestRowKind.item && r != null && r.bottom > 0) {
        first = i;
        break;
      }
    }
    final last = onScreen.last;
    final before = {
      for (final i in onScreen) entries[i].id: rendered[entries[i].id]!.top,
    };
    final above = random.nextBool();
    final candidates = [
      for (var i = 0; i < entries.length; i++)
        if (entries[i].kind == TestRowKind.item &&
            (above ? i < first : i > last + 1))
          entries[i].id,
    ];
    if (candidates.isEmpty) continue;
    final id = candidates[random.nextInt(candidates.length)];
    final item = model.allItems.firstWhere((it) => it.id == id);
    final list = model.itemLists.firstWhere((l) => l.contains(item));
    final String what;
    switch (random.nextInt(3)) {
      case 0:
        final fresh = _Item(model._id('i'), model._itemHeight());
        list.insert(list.indexOf(item), fresh);
        what = 'insert ${fresh.id} before $id';
      case 1:
        list.remove(item);
        what = 'remove $id';
      default:
        item.h += 30;
        what = 'grow $id';
    }
    log.add('${above ? 'above' : 'below'} $what at ${controller.offset}');
    await rebuild();
    for (var f = 0; f < 4; f++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.takeException(), isNull, reason: log.join('\n'));
    final position = controller.position;
    if (_listScroll(position) >= _listMax(position) - 0.5 ||
        _listScroll(position) <= _listMin(position) + 0.5) {
      continue; // Clamped at an edge: nothing can hold still.
    }
    final after = _mbRendered(tester);
    for (final MapEntry(key: id, value: top) in before.entries) {
      expect(
        after[id]?.top,
        moreOrLessEquals(top, epsilon: 0.5),
        reason: '$id moved\n${log.join('\n')}',
      );
    }
  }
}

// ---------------------------------------------------------------------------
// Round 7: config changes mid-scroll and mid-animation
// ---------------------------------------------------------------------------

/// Entries with every header and footer turned into a plain top-level item:
/// the same rows with pinning off.
List<_MbEntry> _unpinned(List<_MbEntry> entries) => [
  for (final s in entries)
    (id: s.id, kind: TestRowKind.item, parent: null, h: s.h),
];

Widget _configHost(
  List<_MbEntry> entries, {
  required ScrollController controller,
  required GlobalKey<MzSliverState> listKey,
  required _Extents extents,
  required int version,
  required bool anchoring,
  required Duration? transition,
}) => MaterialApp(
  scrollBehavior: _noOverscroll,
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: _isHorizontal ? _mbViewport : _width,
      height: _isHorizontal ? _width : _mbViewport,
      child: _shapedScrollView(
        controller: controller,
        slivers: [
          MzSliver(
            key: listKey,
            layout: _layoutFor(_shape),
            scrollAnchoring: anchoring,
            layoutTransition: AnimationStyle(duration: transition),
            delegate: testIndexed(
              itemCount: entries.length,
              idAt: (i) => entries[i].id,
              kindAt: (i) => entries[i].kind,
              sectionIdAt: (i) => entries[i].parent,
              extentAt: (i) =>
                  _declares(extents, entries[i]) ? entries[i].h : null,
              itemBuilder: (_, i) => _Row(entries[i]),
              dataVersion: version,
            ),
          ),
        ],
      ),
    ),
  ),
);

/// Random scrolls, viewport resizes, data edits and config switches
/// (pinning, extents, layout, direction, anchoring, layout transitions),
/// often while a scroll animation, a reveal or a layout transition runs.
Future<void> _runConfig(WidgetTester tester, int seed, {int steps = 30}) async {
  addTearDown(() {
    _mbViewport = 400;
    _width = 300;
  });
  final random = math.Random(seed);
  final model = _MbModel(random, footers: true)..seed();
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final listKey = GlobalKey<MzSliverState>();
  var version = 0;
  var pinning = true;
  var extents = _Extents.values[random.nextInt(_Extents.values.length)];
  var anchoring = random.nextBool();
  Duration? transition;
  _shape = _Shape.values[random.nextInt(_Shape.values.length)];
  var entries = model.flatten();
  final log = <String>['config seed $seed shape=$_shape extents=$extents'];

  List<_MbEntry> shown() => pinning ? entries : _unpinned(entries);

  Widget build() => _configHost(
    shown(),
    controller: controller,
    listKey: listKey,
    extents: extents,
    version: ++version,
    anchoring: anchoring,
    transition: transition,
  );

  /// A random config or data change; returns its description.
  String change() {
    switch (random.nextInt(9)) {
      case 0:
        _shape = _Shape.values[random.nextInt(_Shape.values.length)];
        return 'shape → $_shape';
      case 1:
        pinning = !pinning;
        return 'pinning → $pinning';
      case 2:
        extents = _Extents.values[random.nextInt(_Extents.values.length)];
        return 'extents → $extents';
      case 3:
        anchoring = !anchoring;
        return 'anchoring → $anchoring';
      case 4:
        transition = transition == null
            ? Duration(milliseconds: 100 + random.nextInt(300))
            : null;
        return 'transition → $transition';
      case 5:
        _mbViewport = const [120.0, 250.0, 400.0, 560.0][random.nextInt(4)];
        _width = const [180.0, 300.0, 520.0][random.nextInt(3)];
        return 'viewport → $_mbViewport x $_width';
      default:
        final what = switch (random.nextInt(6)) {
          0 => model.insertItem(),
          1 => model.removeItem(),
          2 => model.moveItem(),
          3 => model.resizeItem(),
          4 => model.addSection(),
          _ => model.removeSection(),
        };
        entries = model.flatten();
        return '$what';
    }
  }

  Future<void> settle() async {
    // Long enough for any layout transition to finish.
    for (var f = 0; f < 40; f++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await _mbSettle(tester, controller);
    if (_clampIdleOverscroll(controller)) {
      log.add('  (clamped an idle overscroll)');
      await _mbSettle(tester, controller);
    }
  }

  await tester.pumpWidget(build());
  await settle();

  for (var step = 0; step < steps; step++) {
    final max = _listMax(controller.position);
    switch (random.nextInt(5)) {
      case 0:
        log.add(change());
        await tester.pumpWidget(build());
      case 1:
        final to = random.nextDouble() * max;
        _jumpList(controller, to);
        log.add('jump ${to.toStringAsFixed(1)}; ${change()}');
        await tester.pumpWidget(build());
      case 2:
        final to = random.nextDouble() * max;

        controller.animateTo(
          _shape == _Shape.beforeCenter ? -to : to,
          duration: const Duration(milliseconds: 300),
          curve: Curves.linear,
        );
        await tester.pump();
        await tester.pump(Duration(milliseconds: random.nextInt(250)));
        log.add('animateTo ${to.toStringAsFixed(1)}; mid: ${change()}');
        await tester.pumpWidget(build());
        await tester.pump(Duration(milliseconds: random.nextInt(100)));
        log.add('  mid: ${change()}');
        await tester.pumpWidget(build());
      case 3:
        final count = shown().length;
        if (count == 0) continue;
        final target = random.nextInt(count);
        log.add('reveal ${shown()[target].id}');
        unawaited(
          listKey.currentState!.revealIndex(
            target,
            duration: const Duration(milliseconds: 300),
            alignment: const <double?>[null, 0, 1][random.nextInt(3)],
          ),
        );
        await tester.pump();
        await tester.pump(Duration(milliseconds: random.nextInt(250)));
        log.add('  mid: ${change()}');
        await tester.pumpWidget(build());
      default:
        // A layout switch, then more changes while its transition runs.
        transition ??= Duration(milliseconds: 100 + random.nextInt(300));
        _shape = _Shape.values[random.nextInt(_Shape.values.length)];
        log.add('transition $transition to $_shape');
        await tester.pumpWidget(build());
        await tester.pump(Duration(milliseconds: random.nextInt(150)));
        log.add('  mid: ${change()}');
        await tester.pumpWidget(build());
        if (random.nextBool()) {
          final to = random.nextDouble() * _listMax(controller.position);
          _jumpList(controller, to);
          log.add('  mid jump ${to.toStringAsFixed(1)}');
        }
    }
    expect(tester.takeException(), isNull, reason: log.join('\n'));
    await settle();
    expect(tester.takeException(), isNull, reason: log.join('\n'));
    _checkInvariants(
      tester,
      shown(),
      controller,
      declared: extents == _Extents.declared,
      when: log.join('\n'),
    );
  }
}

/// Round 7 groups; called from [main].
void _round7() {
  // Seeds the round-7 deep fuzz found: a header first measured while the
  // list recovers its pinned chain moved the anchored rows.
  group('nested anchoring regressions', () {
    for (final seed in [6068, 6087]) {
      testWidgets(
        'seed $seed',
        (tester) => _runNestedAnchoring(tester, seed, extents: _Extents.all),
      );
    }
  });
  group('config fuzz', () {
    tearDown(() => _shape = _Shape.list);
    // Seeds 7, 12, 24 and 25 shrink the viewport under a chain that then
    // gives way.
    for (final seed in fuzzSeeds(30, first: 1)) {
      testWidgets('seed $seed', (tester) => _runConfig(tester, seed));
    }
  });
}

// ---- model based layouts ----

// Seeded, randomized model-based tests for the layouts and directions that
// widgets/sliver_model_based_test.dart does not cover: grids, masonry,
// horizontal and reversed lists, sibling slivers around a pinned list, and
// random reorder drags (dropped, cancelled with Escape, across sections,
// auto-scrolling).
//
// A failure names the seed and the steps so far; rerun one seed with
// `--plain-name 'seed <n>'`.

const double _mlViewport = 400;
const double _cross = 300;

typedef _MlEntry = ({String id, bool header, String? parent, double h});

/// Flat model: optional loose items, then sections of items.
class _MlModel {
  _MlModel(this.random);

  final math.Random random;
  final List<_MlEntry> entries = [];
  int _next = 0;

  double _h() => const [24.0, 40.0, 56.0, 90.0][random.nextInt(4)];

  _MlEntry _item(String? parent) =>
      (id: 'i${_next++}', header: false, parent: parent, h: _h());

  void seed() {
    for (var k = random.nextInt(3); k > 0; k--) {
      entries.add(_item(null));
    }
    for (var s = 1 + random.nextInt(4); s > 0; s--) {
      addSection(at: entries.length);
    }
  }

  void addSection({int? at}) {
    final id = 'H${_next++}';
    final block = <_MlEntry>[
      (id: id, header: true, parent: null, h: 30),
      for (var k = random.nextInt(9); k > 0; k--) _item(id),
    ];
    final starts = [
      for (var i = 0; i < entries.length; i++)
        if (entries[i].header) i,
      entries.length,
    ];
    entries.insertAll(at ?? starts[random.nextInt(starts.length)], block);
  }

  String? edit() {
    final items = [
      for (var i = 0; i < entries.length; i++)
        if (!entries[i].header) i,
    ];
    switch (random.nextInt(5)) {
      case 0:
        // Insert after any entry (inherits that entry's section) or at 0.
        final at = random.nextInt(entries.length + 1);
        final parent = at == 0
            ? null
            : (entries[at - 1].header
                  ? entries[at - 1].id
                  : entries[at - 1].parent);
        final item = _item(parent);
        entries.insert(at, item);
        return 'insert ${item.id} at $at';
      case 1:
        if (items.isEmpty) return null;
        final i = items[random.nextInt(items.length)];
        return 'remove ${entries.removeAt(i).id}';
      case 2:
        if (items.isEmpty) return null;
        final i = items[random.nextInt(items.length)];
        final s = entries[i];
        entries[i] = (id: s.id, header: false, parent: s.parent, h: _h());
        return 'resize ${s.id}';
      case 3:
        addSection();
        return 'add section';
      default:
        final heads = [
          for (var i = 0; i < entries.length; i++)
            if (entries[i].header) i,
        ];
        if (heads.length <= 1) return null;
        final h = heads[random.nextInt(heads.length)];
        final id = entries[h].id;
        entries.removeWhere((s) => s.id == id || s.parent == id);
        return 'remove section $id';
    }
  }
}

/// [rtl] is a horizontal list in a right-to-left app (laid out from the
/// right edge), [rtlGrid] a grid there (columns from the right).
enum _Mode { horizontal, reverse, grid, masonry, siblings, rtl, rtlGrid }

bool _horizontal(_Mode mode) => mode == _Mode.horizontal || mode == _Mode.rtl;

class _Cell extends StatelessWidget {
  const _Cell(this.entry, this.axis);
  final _MlEntry entry;
  final Axis axis;
  @override
  Widget build(BuildContext context) => axis == Axis.vertical
      ? SizedBox(height: entry.h, child: Text(entry.id))
      : SizedBox(width: entry.h, child: Text(entry.id));
}

MzSliverLayout _layout(_Mode mode) => switch (mode) {
  _Mode.grid || _Mode.rtlGrid => const MzGridLayout(
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
      mainAxisExtent: 50,
    ),
  ),
  _Mode.masonry => const MzMasonryLayout(
    gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
    ),
    mainAxisSpacing: 4,
    crossAxisSpacing: 4,
  ),
  _ => const MzListLayout(),
};

Widget _mlHost(
  _Mode mode,
  List<_MlEntry> entries, {
  required ScrollController controller,
  required GlobalKey<MzSliverState> listKey,
  required int version,
  MzReorderConfig? reorder,
  GlobalKey<MzSliverState>? reorderController,
}) {
  final axis = _horizontal(mode) ? Axis.horizontal : Axis.vertical;
  final list = MzSliver(
    key: reorderController ?? listKey,
    layout: _layout(mode),
    reorder: reorder,

    delegate: testIndexed(
      itemCount: entries.length,
      idAt: (i) => entries[i].id,
      kindAt: (i) => entries[i].header ? TestRowKind.header : TestRowKind.item,
      sectionIdAt: (i) => entries[i].parent,
      // Masonry measures its cells; everything else declares.
      extentAt: (i) =>
          mode == _Mode.masonry && !entries[i].header ? null : entries[i].h,
      itemBuilder: (_, i) => _Cell(entries[i], axis),
      dataVersion: version,
    ),
  );
  return MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: axis == Axis.vertical ? _cross : _mlViewport,
        height: axis == Axis.vertical ? _mlViewport : _cross,
        child: Directionality(
          textDirection: mode == _Mode.rtl || mode == _Mode.rtlGrid
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: CustomScrollView(
            controller: controller,
            scrollDirection: axis,
            reverse: mode == _Mode.reverse,
            slivers: [
              if (mode == _Mode.siblings)
                const SliverToBoxAdapter(child: SizedBox(height: 120)),
              list,
              if (mode == _Mode.siblings)
                const SliverToBoxAdapter(child: SizedBox(height: 150)),
            ],
          ),
        ),
      ),
    ),
  );
}

Map<String, Rect> _mlRendered(WidgetTester tester) {
  final out = <String, Rect>{};
  for (final element in find.byType(_Cell).evaluate()) {
    final cell = element.widget as _Cell;
    final box = element.renderObject! as RenderBox;
    if (!box.attached || !box.hasSize) continue;
    // Drag proxies live in the overlay, outside the scroll view.
    if (element.findAncestorWidgetOfExactType<CustomScrollView>() == null) {
      continue;
    }
    final rect = box.localToGlobal(Offset.zero) & box.size;
    expect(
      out.containsKey(cell.entry.id),
      isFalse,
      reason: '${cell.entry.id} twice',
    );
    out[cell.entry.id] = rect;
  }
  return out;
}

/// Leading main-axis offset of [r] inside the viewport.
double _lead(_Mode mode, Rect r) => switch (mode) {
  _Mode.horizontal => r.left,
  _Mode.rtl => _mlViewport - r.right,
  _Mode.reverse => _mlViewport - r.bottom,
  _ => r.top,
};

void _check(
  WidgetTester tester,
  _Mode mode,
  List<_MlEntry> entries,
  ScrollController controller,
  String when,
) {
  final position = controller.position;
  expect(
    position.pixels,
    greaterThanOrEqualTo(position.minScrollExtent - 0.01),
    reason: when,
  );
  expect(
    position.pixels,
    lessThanOrEqualTo(position.maxScrollExtent + 0.01),
    reason: when,
  );
  final rendered = _mlRendered(tester);
  final byId = {for (var i = 0; i < entries.length; i++) entries[i].id: i};
  for (final id in rendered.keys) {
    expect(byId.containsKey(id), isTrue, reason: 'stale $id\n$when');
  }
  final scroll = position.pixels;
  final lead = mode == _Mode.siblings ? 120.0 : 0.0;

  if (_horizontal(mode) || mode == _Mode.reverse) {
    // Declared list: every visible item sits at its natural offset.
    var y = 0.0;
    for (final s in entries) {
      final top = y - scroll;
      final r = rendered[s.id];
      if (!s.header) {
        if (top < _mlViewport && top + s.h > 0) {
          expect(r, isNotNull, reason: '${s.id} missing\n$when');
        }
        if (r != null) {
          expect(
            _lead(mode, r),
            moreOrLessEquals(top),
            reason: '${s.id} at\n$when',
          );
        }
      } else if (r != null) {
        // A header is at its natural place or pinned at/above the leading edge.
        final at = _lead(mode, r);
        expect(
          at.abs() < 0.5 || (at - top).abs() < 0.5 || at < 0.5,
          isTrue,
          reason: '${s.id} header at $at, natural $top\n$when',
        );
      }
      y += s.h;
    }
    return;
  }

  if (mode == _Mode.siblings) {
    var y = lead;
    for (final s in entries) {
      final top = y - scroll;
      final r = rendered[s.id];
      if (!s.header && r != null) {
        expect(r.top, moreOrLessEquals(top), reason: '${s.id} at\n$when');
      }
      if (!s.header && top < _mlViewport && top + s.h > 0) {
        expect(r, isNotNull, reason: '${s.id} missing\n$when');
      }
      if (s.header && r != null) {
        // Pinned headers never reach above the list's own start.
        expect(
          r.top,
          greaterThanOrEqualTo(math.min(0, top) - 0.5),
          reason: when,
        );
      }
      y += s.h;
    }
    return;
  }

  // Grid / masonry: within a section, cells do not overlap and their
  // leading edges never go backwards in index order. In a masonry that holds
  // within a column: rows measured above the view settle in their column, so
  // the shown tiles do not move.
  final prevs = <double, Rect>{};
  final cells = <Rect>[];
  for (final s in entries) {
    if (s.header) {
      prevs.clear();
      cells.clear();
      continue;
    }
    final r = rendered[s.id];
    if (r == null) continue;
    final column = mode == _Mode.masonry ? r.left.roundToDouble() : 0.0;
    if (prevs[column] case final prev?) {
      expect(
        r.top,
        greaterThanOrEqualTo(prev.top - 0.5),
        reason: '${s.id} order\n$when',
      );
    }
    for (final c in cells) {
      expect(
        c.intersect(r).width > 0.5 && c.intersect(r).height > 0.5,
        isFalse,
        reason: '${s.id} overlaps $c\n$when',
      );
    }
    cells.add(r);
    prevs[column] = r;
  }
  final visibleItems = entries.where((s) => !s.header).isNotEmpty;
  if (visibleItems) {
    expect(rendered, isNotEmpty, reason: 'nothing rendered\n$when');
  }
}

Future<void> _mlSettle(WidgetTester tester, ScrollController c) async {
  await tester.pump();
  for (var f = 0; f < 8; f++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  for (var f = 0; f < 120 && c.position.outOfRange; f++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _runEdits(WidgetTester tester, _Mode mode, int seed) async {
  final random = math.Random(seed);
  final model = _MlModel(random)..seed();
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final listKey = GlobalKey<MzSliverState>();
  var version = 0;
  final log = ['seed $seed $mode'];
  Future<void> rebuild() async {
    await tester.pumpWidget(
      _mlHost(
        mode,
        [...model.entries],
        controller: controller,
        listKey: listKey,
        version: ++version,
      ),
    );
    await _mlSettle(tester, controller);
  }

  await rebuild();
  for (var step = 0; step < 40; step++) {
    final op = random.nextInt(4);
    String? what;
    if (op < 2) {
      what = model.edit();
      if (what != null) await rebuild();
    } else if (op == 2) {
      final to = random.nextDouble() * controller.position.maxScrollExtent;
      controller.jumpTo(to);
      what = 'jump ${to.toStringAsFixed(1)}';
      await _mlSettle(tester, controller);
    } else if (model.entries.isNotEmpty) {
      final target = random.nextInt(model.entries.length);
      what = 'reveal ${model.entries[target].id}';
      unawaited(listKey.currentState!.revealIndex(target));
      await _mlSettle(tester, controller);
      for (var f = 0; f < 30; f++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final r = _mlRendered(tester)[model.entries[target].id];
      expect(r, isNotNull, reason: '$what\n${log.join('\n')}');
    }
    if (what == null) continue;
    log.add(what);
    expect(tester.takeException(), isNull, reason: log.join('\n'));
    _check(tester, mode, model.entries, controller, log.join('\n'));
  }
}

// ---------------------------------------------------------------------------
// Random reorder drags
// ---------------------------------------------------------------------------

Future<void> _runDrags(WidgetTester tester, _Mode mode, int seed) async {
  final random = math.Random(seed);
  final model = _MlModel(random)..seed();
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final reorderController = GlobalKey<MzSliverState>();
  final listKey = reorderController;
  var version = 0;
  final log = ['seed $seed $mode'];
  final entries = [...model.entries];
  var reorders = 0;
  var ends = 0;

  late void Function() rebuildSync;
  final config = MzReorderConfig(
    // Items reorder; headers stay.
    canDrag: (i) => !entries[i].header,
    onReorder: itemMoves((from, to) {
      reorders++;
      log.add('onReorder $from → $to');
      expect(entries[from].header, isFalse, reason: log.join('\n'));
      final moved = entries.removeAt(from);
      entries.insert(to, moved);
      // The moved item joins the section it landed in.
      final parent = to == 0
          ? null
          : (entries[to - 1].header
                ? entries[to - 1].id
                : entries[to - 1].parent);
      entries[to] = (id: moved.id, header: false, parent: parent, h: moved.h);
      rebuildSync();
    }),
    onReorderEnd: (_) => ends++,
  );

  Widget build() => _mlHost(
    mode,
    [...entries],
    controller: controller,
    listKey: listKey,
    version: ++version,
    reorder: config,
    reorderController: reorderController,
  );
  var dirty = false;
  rebuildSync = () => dirty = true;

  await tester.pumpWidget(build());
  await _mlSettle(tester, controller);

  for (var step = 0; step < 12; step++) {
    if (dirty) {
      dirty = false;
      await tester.pumpWidget(build());
      await _mlSettle(tester, controller);
    }
    final rendered = _mlRendered(tester);
    final view = _horizontal(mode)
        ? const Rect.fromLTWH(0, 0, _mlViewport, _cross)
        : const Rect.fromLTWH(0, 0, _cross, _mlViewport);
    final candidates = [
      for (final s in entries)
        if (!s.header)
          if (rendered[s.id] case final r?)
            if (view.contains(r.topLeft) &&
                view.contains(r.bottomRight - const Offset(0.5, 0.5)))
              s.id,
    ];
    if (candidates.isEmpty) {
      controller.jumpTo(
        random.nextDouble() * controller.position.maxScrollExtent,
      );
      await _mlSettle(tester, controller);
      continue;
    }
    final id = candidates[random.nextInt(candidates.length)];
    final before = [for (final s in entries) s.id];
    final start = rendered[id]!.center;
    final kind = random.nextInt(4); // 0 drop, 1 escape, 2 auto-scroll, 3 far
    final horizontal = _horizontal(mode);
    Offset target;
    if (kind == 2) {
      // Hold at the trailing edge so the auto-scroller runs.
      target = horizontal
          ? Offset(mode == _Mode.rtl ? 4 : _mlViewport - 4, start.dy)
          : Offset(start.dx, mode == _Mode.reverse ? 4 : _mlViewport - 4);
    } else {
      target = horizontal
          ? Offset(random.nextDouble() * _mlViewport, start.dy)
          : Offset(
              random.nextDouble() * _cross,
              random.nextDouble() * _mlViewport,
            );
    }
    log.add('drag $id from $start to $target kind $kind');
    final reordersBefore = reorders;
    final endsBefore = ends;
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 600));
    if (!reorderController.currentState!.isDragging) {
      await gesture.up();
      await tester.pumpAndSettle();
      log.add('no pickup');
      continue;
    }
    for (var k = 1; k <= 6; k++) {
      await gesture.moveTo(Offset.lerp(start, target, k / 6)!);
      await tester.pump(const Duration(milliseconds: 50));
    }
    if (kind == 2) {
      for (var f = 0; f < 20; f++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }
    expect(tester.takeException(), isNull, reason: log.join('\n'));
    if (kind == 1) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: log.join('\n'));
    expect(
      reorderController.currentState!.isDragging,
      isFalse,
      reason: log.join('\n'),
    );
    expect(
      ends,
      endsBefore + 1,
      reason: 'onReorderEnd once\n${log.join('\n')}',
    );
    if (kind == 1) {
      expect(
        reorders,
        reordersBefore,
        reason: 'escape reordered\n${log.join('\n')}',
      );
      expect([for (final s in entries) s.id], before, reason: log.join('\n'));
    }
    expect(
      reorders - reordersBefore,
      lessThanOrEqualTo(1),
      reason: log.join('\n'),
    );
    // Same ids, headers keep their relative order.
    expect(
      [for (final s in entries) s.id]..sort(),
      [...before]..sort(),
      reason: log.join('\n'),
    );
    expect(
      [
        for (final s in entries)
          if (s.header) s.id,
      ],
      [
        for (final id in before)
          if (id.startsWith('H')) id,
      ],
      reason: log.join('\n'),
    );
    if (dirty) {
      dirty = false;
      await tester.pumpWidget(build());
      await _mlSettle(tester, controller);
    }
    expect(tester.takeException(), isNull, reason: log.join('\n'));
    _check(tester, mode, entries, controller, log.join('\n'));
  }
}

// ---------------------------------------------------------------------------
// Scroll anchoring
// ---------------------------------------------------------------------------

/// Random item edits fully above or below the viewport of a list with
/// scrollAnchoring: every row on screen before and after keeps its place.
Future<void> _runAnchoring(
  WidgetTester tester,
  int seed, {
  required bool declared,
}) async {
  final random = math.Random(seed);
  final model = _MlModel(random)..seed();
  for (var k = 0; k < 30; k++) {
    final last = model.entries.last;
    model.entries.add(model._item(last.header ? last.id : last.parent));
  }
  final controller = ScrollController();
  addTearDown(controller.dispose);
  var version = 0;
  final log = ['anchoring seed $seed declared=$declared'];
  Future<void> rebuild() async {
    final entries = [...model.entries];
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: _cross,
            height: _mlViewport,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  scrollAnchoring: true,
                  delegate: testIndexed(
                    itemCount: entries.length,
                    idAt: (i) => entries[i].id,
                    kindAt: (i) => entries[i].header
                        ? TestRowKind.header
                        : TestRowKind.item,
                    sectionIdAt: (i) => entries[i].parent,
                    extentAt: (i) =>
                        declared || entries[i].header ? entries[i].h : null,
                    itemBuilder: (_, i) => _Cell(entries[i], Axis.vertical),
                    dataVersion: ++version,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  await rebuild();
  await _mlSettle(tester, controller);
  for (var step = 0; step < 30; step++) {
    controller.jumpTo(
      random.nextDouble() * controller.position.maxScrollExtent,
    );
    await _mlSettle(tester, controller);
    final rendered = _mlRendered(tester);
    final onScreen = [
      for (var i = 0; i < model.entries.length; i++)
        if (!model.entries[i].header)
          if (rendered[model.entries[i].id] case final r?)
            if (r.top >= 0 && r.bottom <= _mlViewport) i,
    ];
    if (onScreen.isEmpty) continue;
    // The anchor: the first non-pinned entry reaching into the viewport,
    // even when only its tail shows (or it hides under a pinned header).
    var first = model.entries.length;
    for (var i = 0; i < model.entries.length; i++) {
      final r = rendered[model.entries[i].id];
      if (!model.entries[i].header && r != null && r.bottom > 0) {
        first = i;
        break;
      }
    }
    final last = onScreen.last;
    final before = {
      for (final i in onScreen)
        model.entries[i].id: rendered[model.entries[i].id]!.top,
    };
    // An item edit strictly above the first or below the last row shown.
    final above = random.nextBool();
    final candidates = [
      for (var i = 0; i < model.entries.length; i++)
        if (!model.entries[i].header && (above ? i < first : i > last + 1)) i,
    ];
    final String what;
    switch (random.nextInt(3)) {
      case 0:
        final at = above
            ? random.nextInt(first + 1)
            : math.min(
                last + 2 + random.nextInt(model.entries.length - last),
                model.entries.length,
              );
        final parent = at == 0
            ? null
            : (model.entries[at - 1].header
                  ? model.entries[at - 1].id
                  : model.entries[at - 1].parent);
        final item = model._item(parent);
        model.entries.insert(at, item);
        what = 'insert ${item.id} at $at';
      case 1:
        if (candidates.isEmpty) continue;
        final i = candidates[random.nextInt(candidates.length)];
        what = 'remove ${model.entries.removeAt(i).id}';
      default:
        if (candidates.isEmpty) continue;
        final i = candidates[random.nextInt(candidates.length)];
        final s = model.entries[i];
        model.entries[i] = (
          id: s.id,
          header: false,
          parent: s.parent,
          h: s.h + 30,
        );
        what = 'grow ${s.id}';
    }
    log.add('${above ? 'above' : 'below'} $what at ${controller.offset}');
    await rebuild();
    for (var f = 0; f < 4; f++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.takeException(), isNull, reason: log.join('\n'));
    final position = controller.position;
    if (position.pixels >= position.maxScrollExtent - 0.5 ||
        position.pixels <= position.minScrollExtent + 0.5) {
      continue; // Clamped at an edge: nothing can hold still.
    }
    final after = _mlRendered(tester);
    for (final MapEntry(key: id, value: top) in before.entries) {
      expect(
        after[id]?.top,
        moreOrLessEquals(top, epsilon: 0.5),
        reason:
            '$id moved; now ${controller.offset} of '
            '${controller.position.maxScrollExtent}; '
            '${[for (final s in model.entries) '${s.id}:${s.h}']}\n'
            '${log.join('\n')}',
      );
    }
  }
}

void main() {
  group('model based list', () {
    setUp(() => _shape = _Shape.list);
    for (final (declared, footers) in [
      (true, false),
      (false, false),
      (true, true),
      (false, true),
    ]) {
      group('declared: $declared, footers: $footers', () {
        for (final seed in fuzzSeeds(30, first: 1)) {
          testWidgets('seed $seed', (tester) async {
            await _run(tester, seed, declared: declared, footers: footers);
          });
        }
      });
    }
    // Where the pinned rows are short of room, which of them give way shows.
    group('declared: true, footers in a small view', () {
      for (final seed in fuzzSeeds(30, first: 1)) {
        testWidgets(
          'seed $seed',
          (tester) => _run(
            tester,
            seed,
            declared: true,
            footers: true,
            smallView: true,
          ),
        );
      }
    });
    for (final extents in _Extents.values) {
      for (final anchoring in [false, true]) {
        group('ops extents: $extents, anchoring: $anchoring', () {
          for (final seed in fuzzSeeds(4, first: 1)) {
            testWidgets(
              'seed $seed',
              (tester) =>
                  _runOps(tester, seed, extents: extents, anchoring: anchoring),
            );
          }
        });
      }
      group('nested anchoring extents: $extents', () {
        for (final seed in fuzzSeeds(4, first: 1)) {
          testWidgets(
            'seed $seed',
            (tester) => _runNestedAnchoring(tester, seed, extents: extents),
          );
        }
      });
    }
    _round7();
    // Round 6: the same ops and anchoring on other layouts and directions.
    for (final shape in _Shape.values.skip(1)) {
      for (final extents in _Extents.values) {
        group('$shape ops extents: $extents', () {
          setUp(() => _shape = shape);
          for (final seed in fuzzSeeds(2, first: 1)) {
            testWidgets(
              'seed $seed',
              (tester) => _runOps(
                tester,
                seed,
                extents: extents,
                anchoring: seed.isEven,
              ),
            );
          }
        });
        // Grids reflow cells across rows on an edit above; anchoring keeps
        // rows, not cells, so only lists can hold every row still.
        if (shape
            case _Shape.grid ||
                _Shape.masonry ||
                _Shape.rtlGrid ||
                _Shape.rtlMasonry) {
          continue;
        }
        group('$shape nested anchoring extents: $extents', () {
          setUp(() => _shape = shape);
          for (final seed in fuzzSeeds(2, first: 1)) {
            testWidgets(
              'seed $seed',
              (tester) => _runNestedAnchoring(tester, seed, extents: extents),
            );
          }
        });
      }
    }

    // Seeds the round-6 grid fuzz found: rows dropped mid-drag stayed in the
    // reorder engine while inactive, and the gap math read their render
    // objects as the rows after them registered under new indices.
    group('grid drag regressions', () {
      setUp(() => _shape = _Shape.grid);
      for (final seed in [93, 94]) {
        testWidgets(
          'seed $seed',
          (tester) => _runOps(
            tester,
            seed,
            extents: _Extents.declared,
            anchoring: seed.isEven,
          ),
        );
      }
    });
  });

  group('model based layouts', () {
    for (final declared in [true, false]) {
      group('anchoring declared: $declared', () {
        for (final seed in fuzzSeeds(30, first: 1)) {
          testWidgets(
            'seed $seed',
            (tester) => _runAnchoring(tester, seed, declared: declared),
          );
        }
      });
    }
    for (final mode in _Mode.values) {
      group('edits $mode', () {
        for (final seed in fuzzSeeds(15, first: 1)) {
          testWidgets('seed $seed', (tester) => _runEdits(tester, mode, seed));
        }
      });
      group('drags $mode', () {
        for (final seed in fuzzSeeds(10, first: 1)) {
          testWidgets('seed $seed', (tester) => _runDrags(tester, mode, seed));
        }
      });
    }
  });
}
