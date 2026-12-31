// Tables of more than 10,000 rows under random edits, open details, jumps,
// scrolls and widths, against the plain sum of the extents: after every step
// the offsets, the rows on screen and the end of the scroll range are the
// model's, and an edit moves the rows on screen by what it changes above them.
@TestOn('vm')
library;

// ignore_for_file: invalid_use_of_internal_member, a test of internals

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_table/mz_table.dart';

import '../support/fuzz_seeds.dart';
import '../support/row_runs.dart';
import '../support/table_harness.dart';

const _viewport = 400.0;
const double _cacheExtent = RenderAbstractViewport.defaultCacheExtent;
const _rowHeight = 30.0;
const _headerHeight = 44.0;
const _footerHeight = 26.0;
const _detailHeight = 70.0;

/// A row; one with a `level` is in the group of the level below it, or in none
/// at 0, also after the groups nested there, and one without in the group last
/// opened.
typedef _Row = ({int id, double extent, MzTableRowKind kind, int? level});

/// Which rows declare their extent.
enum _Extents { one, declared, measured, mixed }

void main() {
  for (final extents in _Extents.values) {
    for (final grouped in [false, true]) {
      testWidgets('${extents.name}${grouped ? ' grouped' : ''} rows match the '
          'sum of their extents', (tester) async {
        for (final seed in fuzzSeeds(3)) {
          await _Run(tester, seed, extents, grouped: grouped).run();
        }
      });
    }
  }
}

class _Rows extends MzTableDelegate {
  _Rows(this.run) : rows = run.rows, version = run.version;

  final _Run run;
  final List<_Row> rows;
  final int version;
  late final Map<int, int> _indexOf = {
    for (final (i, row) in rows.indexed) row.id: i,
  };

  @override
  int get rowCount => rows.length;

  @override
  Object? get dataVersion => version;

  @override
  Object rowKey(int index) => rows[index].id;

  @override
  int? indexOfRowKey(Object key) => _indexOf[key];

  @override
  late final MzTableRowRuns? rowRuns = run.byRuns
      ? run.runsOf(rows, version)
      : null;

  @override
  MzTableRowKind rowKindAt(int index) => rows[index].kind;

  @override
  int? groupRowOf(int index) => run.groups[index];

  @override
  Widget buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => LayoutBuilder(
    builder: (_, _) => SizedBox(height: run.laidOut(index)),
  );
}

class _Run {
  _Run(this.tester, this.seed, this.extents, {required this.grouped})
    : random = math.Random(seed) {
    pinnedHeader = random.nextBool();
    footer = random.nextBool();
    lead = random.nextInt(3);
    trail = random.nextInt(2);
  }

  final WidgetTester tester;
  final int seed;
  final _Extents extents;
  final bool grouped;
  final math.Random random;
  late final bool pinnedHeader;
  // The first seeds take pinned groups by runs and row by row, and loose ones.
  late final bool pinnedGroups = seed % 3 < 2;
  late final bool footer;
  late final int lead;
  late final int trail;

  /// Whether the rows hand their kinds over as runs.
  late final bool byRuns = seed.isEven;
  final controller = ScrollController();
  final log = <String>[];

  (int version, MzTableRowRuns runs)? _runs;

  MzTableRowRuns runsOf(List<_Row> rows, int version) {
    if (_runs?.$1 != version) {
      _runs = (
        version,
        rowRunsOf(rows.map((row) => row.kind), rows.map((row) => row.level)),
      );
    }
    return _runs!.$2;
  }

  List<_Row> get rows => _rows;
  List<_Row> _rows = [];
  set rows(List<_Row> value) {
    _rows = value;
    groups = _groupsOf(value);
  }

  /// The group row of each row, or null.
  List<int?> groups = const [];

  static List<int?> _groupsOf(List<_Row> rows) {
    final open = <int>[];
    final groups = <int?>[];
    for (final (i, row) in rows.indexed) {
      final level = row.kind.isGroup ? row.kind.level : row.level;
      if (level != null) {
        open.removeWhere((group) => rows[group].kind.level >= level);
      }
      groups.add(open.lastOrNull);
      if (row.kind.isGroup) open.add(i);
    }
    return groups;
  }

  final Set<Object> open = {};
  int version = 0;
  int _nextId = 0;
  double _width = 400;

  _Row _make(MzTableRowKind kind, {int? level}) => (
    id: _nextId++,
    extent: extents == _Extents.one
        ? _rowHeight
        : 20.0 + random.nextInt(kind.isGroup ? 30 : 90),
    kind: kind,
    level: level,
  );

  List<_Row> _makeRows(int count) => [
    for (var i = 0; i < count; i++)
      _make(
        grouped && random.nextInt(20) == 0
            ? MzTableRowKind.group(level: random.nextInt(3))
            : random.nextInt(3) == 0
            ? MzTableRowKind.custom
            : MzTableRowKind.row,
        level: random.nextInt(40) == 0 ? random.nextInt(3) : null,
      ),
  ];

  bool _declares(_Row row) => switch (extents) {
    // A group row that pins is as tall as its content.
    _Extents.one => !(row.kind.isGroup && pinnedGroups),
    _Extents.declared => true,
    _Extents.measured => false,
    _Extents.mixed => row.id % 3 != 0,
  };

  /// Whether the row takes its extent as declared, with no detail area.
  bool _exact(_Row row) => _declares(row) && !_opens(row);

  bool _opens(_Row row) => row.kind.isRow && open.contains(row.id);

  /// The extent the row lays out at.
  double _real(_Row row) =>
      (_declares(row) || !row.kind.isRow ? row.extent : _rowHeight) +
      (_opens(row) ? _detailHeight : 0);

  /// Notes the layout of the row at [index], and returns its extent.
  double laidOut(int index) => _seen[rows[index].id] = _real(rows[index]);

  // The extent each row had when it was last laid out, by id. One that is built
  // again as it leaves the cache area keeps the extent it was measured at.
  final _seen = <int, double>{};

  Future<void> run() async {
    rows = _makeRows(10000 + random.nextInt(4000));
    await _show('mount');
    for (var step = 0; step < 24; step++) {
      final at = random.nextBool()
          ? random.nextInt(rows.length)
          : (_firstShown + random.nextInt(40) - 20).clamp(0, rows.length - 1);
      switch (random.nextInt(9)) {
        case 0:
          controller.jumpTo(
            random.nextDouble() * controller.position.maxScrollExtent,
          );
          await _show('jump to ${controller.offset}', edits: false);
        case 1 || 2:
          for (var k = 0; k < 4; k++) {
            controller.jumpTo(
              (controller.offset + random.nextInt(600) - 300).clamp(
                0,
                controller.position.maxScrollExtent,
              ),
            );
            await _show('scroll to ${controller.offset}', edits: false);
          }
        case 3:
          rows = [...rows]..insertAll(at, _makeRows(1 + random.nextInt(20)));
          await _show('insert at $at');
        case 4:
          final end = math.min(rows.length, at + 1 + random.nextInt(5));
          rows = [...rows]..removeRange(at, end);
          await _show('remove $at to $end');
        case 5:
          final moved = [...rows]..removeAt(at);
          rows = moved..insert(random.nextInt(rows.length), rows[at]);
          await _show('move $at');
        case 6:
          await _show('equal rows');
        case 7:
          if (!open.remove(rows[at].id)) open.add(rows[at].id);
          final newData = random.nextBool();
          await _show('toggle $at, new data $newData', newData: newData);
        case 8:
          _width = 300.0 + random.nextInt(4) * 40;
          await _show('width $_width', edits: false);
      }
    }
    // A fresh view estimates the rows that declare no extent.
    if (rows.every(_declares)) {
      open.clear();
      await _show('close all');
      await _checkFresh();
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  Widget _host(ScrollController at, {Key? key}) => MzTable(
    key: key,
    delegate: _Rows(this),
    itemExtent: extents == _Extents.one ? _rowHeight : null,
    itemExtentBuilder: extents == _Extents.one
        ? null
        : (i) => _declares(rows[i]) ? rows[i].extent : null,
    header: MzTableHeader(height: _headerHeight, pinned: pinnedHeader),
    footer: footer
        ? const MzTableFooter.totals(height: _footerHeight, totals: {'a': 'T'})
        : null,
    pinning: MzTablePinning(leadingRowCount: lead, trailingRowCount: trail),
    grouping: grouped ? MzTableGrouping(pinned: pinnedGroups) : null,
    rowDetails: MzRowDetails(
      expanded: open,
      builder: (_, _) => const SizedBox(height: _detailHeight),
    ),
    style: MzTableStyle(
      row: (i) {
        // A row asks for its style as it is built, and in its layout.
        if (RenderObject.debugActiveLayout is RenderBox) laidOut(i);
        return null;
      },
    ),
    verticalDetails: ScrollableDetails.vertical(controller: at),
    columns: [MzColumn(id: 'a', title: 'A', text: (i) => '${rows[i].id}')],
  );

  RenderMzSliver get _render => tester.renderObject(find.byType(MzSliver));

  int get _firstShown =>
      (_render.firstItemIntersecting(controller.offset) - _top + lead).clamp(
        0,
        rows.length - 1,
      );

  bool get _split => !pinnedHeader && lead > 0;

  /// The slots before the body rows.
  int get _top => _split ? 2 : 1;

  /// The slot of row [row] in the body.
  int _slotOf(int row) => row - lead + _top;

  /// The offset of each body row, at its row, and the end of the last slot at
  /// the last place, with the row extents [extentOf] gives.
  List<double> _offsets(double Function(int row) extentOf, {double? topOf}) {
    final offsets = List.filled(rows.length + 1, double.nan);
    var top = topOf ?? _topExtent;
    final end = rows.length - trail;
    for (var row = lead; row < end; row++) {
      offsets[row] = top;
      top += extentOf(row);
    }
    final hasEnd = footer || trail > 0;
    offsets[rows.length] = !hasEnd
        ? top
        : top +
              _pinnedExtent(
                _slotOf(end),
                end,
                rows.length,
                footer ? _footerHeight : 0,
              );
    return offsets;
  }

  /// The extent of the header and the leading rows.
  double get _topExtent => _split
      ? _headerHeight + _pinnedExtent(1, 0, lead, 0)
      : _pinnedExtent(0, 0, lead, _headerHeight);

  /// The extent of the pinned rows from [from] to [to] and the bar of extent
  /// [bar] in [slot]: measured as one when a row of them declares none.
  double _pinnedExtent(int slot, int from, int to, double bar) {
    final pinned = rows.getRange(from, to);
    final items = _render.items;
    if (!pinned.every(_exact) && items.estimatedAt(slot)) {
      return items.estimates[items.estimateKindAt(slot)];
    }
    return pinned.fold(
      bar,
      (sum, row) => sum + (_exact(row) ? _real(row) : _seen[row.id]!),
    );
  }

  bool _inBody(int row) => row >= lead && row < rows.length - trail;

  Future<void> _show(
    String step, {
    bool edits = true,
    bool newData = true,
  }) async {
    log.add(step);
    final mounted = version > 0;
    final before = _shownBefore;
    final scrolled = mounted ? controller.offset : 0.0;
    final estimates = mounted ? [..._render.items.estimates] : null;
    final there = _there;
    if (edits && newData) version++;
    await pumpTable(tester, _host(controller), size: Size(_width, _viewport));
    final render = _render;
    final items = render.items;
    if (edits && mounted) {
      double knownOf(int row) => _exact(rows[row]) || !_inBody(row)
          ? _real(rows[row])
          : _measured[rows[row].id] ??
                estimates![items.estimateKindAt(_slotOf(row))];
      // Rows that pin on screen are laid out again above the row that holds:
      // only what they declare moves it.
      final topExtent = rows.take(lead).every(_exact) ? _topExtent : _topBefore;
      final known = _offsets(knownOf, topOf: topExtent);
      // The first row on screen that was there before holds: the ones after
      // it are laid out below it, at their real extents. A row after a new one
      // that is not measured holds nothing, as only an estimate says where it
      // is now. The last row before the new one does, if it is near enough for
      // all rows after it to be laid out, and the new one moves the rows after
      // it by its extent, as in SliverList.
      bool isKnown(int row) =>
          _exact(rows[row]) || _measured.containsKey(rows[row].id);
      var held = lead;
      int? above;
      for (; held < rows.length - trail; held++) {
        final end = known[held] + knownOf(held);
        if (above != null && !isKnown(held)) {
          held = above;
          break;
        }
        if (!there.contains(rows[held].id) || end <= scrolled - _cacheExtent) {
          continue;
        }
        above = held;
        if (end > scrolled) break;
      }
      _checkEdit(
        before,
        scrolled,
        _offsets(
          (row) =>
              _inBody(row) && row >= held && !items.estimatedAt(_slotOf(row))
              ? _seen[rows[row].id] ?? _real(rows[row])
              : knownOf(row),
          topOf: topExtent,
        ),
      );
    }
    _checkSums();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: _reason);
    final offsets = _checkSums();
    _offsetsBefore = {for (final (i, row) in rows.indexed) row.id: offsets[i]};
    _measured = {
      for (var row = lead; row < rows.length - trail; row++)
        if (render.itemChildren.containsKey(_slotOf(row)) ||
            !items.estimatedAt(_slotOf(row)) && !_exact(rows[row]))
          rows[row].id: _seen[rows[row].id]!,
    };
    _shownBefore = _shown();
    _topBefore = _topExtent;
    _there = {
      for (final MapEntry(key: slot, value: box) in render.itemChildren.entries)
        if (_rowAt(slot) case final row?
            when !(box.parentData! as MzSliverParentData).isHeldByPin)
          rows[row].id,
    };
  }

  int? _rowAt(int slot) {
    final row = slot - _top + lead;
    return slot >= _top && _inBody(row) ? row : null;
  }

  // The rows mounted in their places and those on screen, the offsets of all
  // and the extents measured, before an edit.
  Set<int> _there = const {};
  Map<int, double> _shownBefore = const {};
  double _topBefore = 0;
  Map<int, double> _offsetsBefore = const {};
  Map<int, double> _measured = const {};

  String get _reason =>
      'seed $seed, ${extents.name}, header pinned $pinnedHeader, groups '
      'pinned $pinnedGroups, by runs $byRuns, footer $footer, $lead leading, '
      '$trail trailing, width $_width, ${log.join('; ')}';

  /// The top of each body row on screen that does not pin, by id.
  Map<int, double> _shown() {
    final render = _render;
    return {
      for (final MapEntry(key: slot, value: box) in render.itemChildren.entries)
        if (_rowAt(slot) case final row?
            when render.compiledIndex.flagsAt(slot) == 0 && box.hasSize)
          if (box.localToGlobal(Offset.zero).dy case final top
              when top + box.size.height > 0 && top < _viewport)
            rows[row].id: top,
    };
  }

  void _checkEdit(
    Map<int, double> before,
    double scrolled,
    List<double> offsets,
  ) {
    // At the ends of the range the view cannot follow its rows.
    final position = controller.position;
    if (scrolled <= _viewport ||
        position.pixels > position.maxScrollExtent - _viewport) {
      return;
    }
    final after = _shown();
    final indexOf = {for (final (i, row) in rows.indexed) row.id: i};
    final kept = [
      for (final id in before.keys)
        if (after.containsKey(id)) id,
    ]..sort((a, b) => indexOf[a]!.compareTo(indexOf[b]!));
    if (kept.isEmpty) return;
    final id = kept.first;
    expect(
      after[id]! - before[id]!,
      closeTo(offsets[indexOf[id]!] - _offsetsBefore[id]!, 1e-3),
      reason: '$_reason: row $id moved by more than the edit',
    );
  }

  /// Checks the offsets, the rows on screen and the end of the range against
  /// the sum of the extents, and returns the offsets.
  List<double> _checkSums() {
    final items = _render.items;
    double extentOf(int row) => _exact(rows[row]) || !_inBody(row)
        ? _real(rows[row])
        : items.estimatedAt(_slotOf(row))
        ? items.estimates[items.estimateKindAt(_slotOf(row))]
        : _seen[rows[row].id]!;
    final offsets = _offsets(extentOf);
    expect(
      items.totalExtent,
      closeTo(offsets.last, 1e-3),
      reason: '$_reason: the end',
    );
    for (var k = 0; k < 20; k++) {
      final row = lead + random.nextInt(rows.length - lead - trail);
      expect(
        items.offsetAt(_slotOf(row)),
        closeTo(offsets[row], 1e-3),
        reason: '$_reason: the offset of row $row',
      );
      if (!grouped) continue;
      final group = groups[row];
      expect(
        _render.compiledIndex.sectionParentAt(_slotOf(row)),
        group != null && group >= lead
            ? _slotOf(group)
            : pinnedHeader || _split
            ? _top - 1
            : -1,
        reason: '$_reason: the group of row $row',
      );
    }
    final indexOf = {for (final (i, row) in rows.indexed) row.id: i};
    final shown = _shown();
    for (final MapEntry(key: id, value: top) in shown.entries) {
      expect(
        top,
        closeTo(offsets[indexOf[id]!] - controller.offset, 1e-3),
        reason: '$_reason: row $id on screen',
      );
    }
    if (grouped && pinnedGroups) _checkPinned(offsets, extentOf);
    for (var row = lead; row < rows.length - trail; row++) {
      if (!rows[row].kind.isGroup &&
          offsets[row] < controller.offset + _viewport - 1 &&
          offsets[row] + extentOf(row) > controller.offset + 1) {
        expect(shown, contains(rows[row].id), reason: '$_reason: a hole');
      }
    }
    return offsets;
  }

  /// Checks that the group rows held at the top are those of the groups the
  /// first row under them is in, each until its group ends.
  void _checkPinned(List<double> offsets, double Function(int row) extentOf) {
    final scroll = controller.offset;
    final end = rows.length - trail;
    var line = _split
        ? math.max<double>(0, _headerHeight - scroll) +
              _topExtent -
              _headerHeight
        : pinnedHeader
        ? _topExtent
        : math.max<double>(0, _topExtent - scroll);
    final held = <int, double>{};
    int? inside;
    while (true) {
      // The group right in [inside] that covers the line.
      int? next;
      var bottom = 0.0;
      for (var row = inside ?? lead; row < end; row++) {
        if (offsets[row] - scroll > line) break;
        if (!rows[row].kind.isGroup || row == inside) continue;
        final around = groups[row];
        if ((around == null || around < lead ? null : around) != inside) {
          continue;
        }
        var last = row + 1;
        while (last < end && _isIn(last, row)) {
          last++;
        }
        bottom = last == end
            ? offsets[end - 1] + extentOf(end - 1) - scroll
            : offsets[last] - scroll;
        if (bottom > line) next = row;
        row = last - 1;
      }
      if (next == null) break;
      final top = math.min(line, bottom - extentOf(next));
      held[next] = top;
      line = top + extentOf(next);
      inside = next;
    }
    final shown = {
      for (final MapEntry(key: slot, value: box)
          in _render.itemChildren.entries)
        if (_rowAt(slot) case final row? when rows[row].kind.isGroup)
          if (box.localToGlobal(Offset.zero).dy case final top
              when (top - offsets[row] + scroll).abs() > 1e-3)
            row: top,
    };
    for (final MapEntry(key: row, value: top) in held.entries) {
      if ((top - offsets[row] + scroll).abs() <= 1e-3) continue;
      expect(shown.remove(row), closeTo(top, 1e-3), reason: '$_reason: held');
    }
    // A nested group row that its group's end pushed under the ones before it.
    shown.removeWhere((row, top) => top + extentOf(row) <= line + 1e-3);
    expect(shown, isEmpty, reason: '$_reason: held after their groups');
  }

  bool _isIn(int row, int group) {
    var around = groups[row];
    while (around != null && around > group) {
      around = groups[around];
    }
    return around == group;
  }

  Future<void> _checkFresh() async {
    final before = _shown();
    final fresh = ScrollController(initialScrollOffset: controller.offset);
    addTearDown(fresh.dispose);
    await tester.pumpWidget(const SizedBox());
    await pumpTable(
      tester,
      _host(fresh, key: UniqueKey()),
      size: Size(_width, _viewport),
    );
    expect(_shown(), before, reason: '$_reason: a fresh view');
  }
}
