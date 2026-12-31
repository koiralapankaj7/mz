// Lists and grids of more than 10,000 rows under random edits, jumps, scrolls
// and widths, against the plain sum of the extents: after every step the
// offsets, the rows on screen and the end of the scroll range are the
// model's, and an edit moves the rows on screen by what it changes above
// them, or by nothing with `scrollAnchoring`. The rows come one by one or as
// runs, and some that declare an extent open to a height of their own.
@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

const _viewport = 600.0;
const _columns = 4;
const _cell = 50.0;

enum _Kind { item, header, footer }

typedef _Row = ({int id, double extent, _Kind kind});

/// Which rows declare their extent.
enum _Extents { declared, measured, mixed }

void main() {
  for (final extents in _Extents.values) {
    for (final grouped in [false, true]) {
      for (final grid in [false, true]) {
        testWidgets('${extents.name}${grouped ? ' grouped' : ''} '
            '${grid ? 'grid' : 'list'} matches the sum of its extents', (
          tester,
        ) async {
          for (final seed in fuzzSeeds(2)) {
            await _Run(
              tester,
              seed,
              extents,
              grouped: grouped,
              grid: grid,
            ).run();
          }
        });
      }
    }
  }
}

class _Run {
  _Run(
    this.tester,
    this.seed,
    this.extents, {
    required this.grouped,
    required this.grid,
  }) : random = math.Random(seed) {
    anchoring = random.nextBool();
    byRuns = random.nextBool();
  }

  final WidgetTester tester;
  final int seed;
  final _Extents extents;
  final bool grouped;
  final bool grid;
  final math.Random random;
  late final bool anchoring;

  /// Whether the rows come as runs, not one by one.
  late final bool byRuns;

  /// The rows that measure although they declare an extent, by id.
  final _open = <int>{};
  final controller = ScrollController();
  final log = <String>[];

  List<_Row> rows = [];
  int _nextId = 0;
  int _version = 0;
  double _width = 400;

  _Row _make(_Kind kind) => (
    id: _nextId++,
    extent: 20.0 + random.nextInt(kind == _Kind.item ? 120 : 30),
    kind: kind,
  );

  /// [count] rows, in groups of up to 40 with a header and a footer each.
  List<_Row> _group(int count) {
    if (!grouped) return [for (var i = 0; i < count; i++) _make(_Kind.item)];
    final rows = <_Row>[];
    while (rows.length < count) {
      rows
        ..add(_make(_Kind.header))
        ..addAll([
          for (var i = random.nextInt(40); i >= 0; i--) _make(_Kind.item),
        ])
        ..add(_make(_Kind.footer));
    }
    return rows;
  }

  Future<void> run() async {
    rows = _group(10000 + random.nextInt(4000));
    await _show('mount');
    for (var step = 0; step < 24; step++) {
      final first = _firstShown;
      final at = random.nextBool()
          ? random.nextInt(rows.length)
          : (first + random.nextInt(60) - 30).clamp(0, rows.length - 1);
      switch (random.nextInt(10)) {
        case 0:
          controller.jumpTo(
            random.nextDouble() * controller.position.maxScrollExtent,
          );
          await _show('jump to ${controller.offset}', edits: false);
        case 1 || 2:
          for (var k = 0; k < 4; k++) {
            controller.jumpTo(
              (controller.offset + random.nextInt(900) - 450).clamp(
                0,
                controller.position.maxScrollExtent,
              ),
            );
            await _show('scroll to ${controller.offset}', edits: false);
          }
        case 3:
          rows = [...rows]..insertAll(_groupEnd(at), _group(1));
          await _show('insert at $at');
        case 4:
          final end = math.min(rows.length, at + 1 + random.nextInt(5));
          rows = [...rows]..removeRange(at, end);
          await _show('remove $at to $end');
        case 5:
          rows = [...rows];
          rows.insert(random.nextInt(rows.length), rows.removeAt(at));
          await _show('move $at');
        case 6:
          rows = [...rows]
            ..[at] = (
              id: rows[at].id,
              extent: rows[at].extent + 13,
              kind: rows[at].kind,
            );
          await _show('resize $at');
        case 7:
          rows = [...rows];
          await _show('equal data');
        case 8:
          _width = 300.0 + random.nextInt(4) * 40;
          await _show('width $_width', edits: false);
        case 9:
          await _toggle(rows[at]);
      }
    }
    if (extents == _Extents.declared) {
      _open.clear();
      await _show('close all', newVersion: false);
      await _checkFresh();
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  /// Opens or closes [row] with the same data version.
  Future<void> _toggle(_Row row) async {
    if (!_runDeclares(row)) return;
    if (!_open.remove(row.id)) {
      // It lies at its declared extent until it measures.
      if (_render.itemChildren.containsKey(rows.indexOf(row))) {
        _measured[row.id] = row.extent;
      }
      _open.add(row.id);
    }
    await _show('toggle ${rows.indexOf(row)}', newVersion: false);
  }

  /// The height [row] lays out at when it measures.
  double _heightOf(_Row row) => row.extent + (_open.contains(row.id) ? 100 : 0);

  // Where rows can go in without splitting the group at [at].
  int _groupEnd(int at) {
    if (!grouped) return at;
    final header = rows.indexWhere((row) => row.kind == _Kind.header, at);
    return header < 0 ? rows.length : header;
  }

  bool _declares(_Row row) => _runDeclares(row) && !_open.contains(row.id);

  bool _runDeclares(_Row row) =>
      !(grid && row.kind == _Kind.item) &&
      switch (extents) {
        _Extents.declared => true,
        _Extents.measured => false,
        _Extents.mixed => row.id % 3 != 0,
      };

  static MzSliverItemKind _kindOf(_Row row) => switch (row.kind) {
    _Kind.item => MzSliverItemKind.item,
    _Kind.header => const MzSliverItemKind.header(level: 0),
    _Kind.footer => const MzSliverItemKind.footer(level: 0),
  };

  double? _extentOf(_Row row) => _runDeclares(row) ? row.extent : null;

  MzSliverItemRuns get _runs {
    if (_runsAt != _version) {
      _runsAt = _version;
      _lastRuns = MzSliverItemRuns.build((add) {
        for (final row in rows) {
          add(1, kind: _kindOf(row), extent: _extentOf(row));
        }
      });
    }
    return _lastRuns;
  }

  late MzSliverItemRuns _lastRuns;
  int _runsAt = -1;

  Widget _host({Key? key, ScrollController? at}) {
    final shown = rows;
    final indexOf = {for (final (i, row) in shown.indexed) row.id: i};
    return testHost(
      [
        MzSliver.builder(
          key: key,
          itemCount: shown.length,
          dataVersion: _version,
          scrollAnchoring: anchoring,
          itemRuns: byRuns ? _runs : null,
          measuredItems: [
            for (final (i, row) in shown.indexed)
              if (_open.contains(row.id)) i,
          ],
          layout: grid
              ? MzGridLayout.count(
                  crossAxisCount: _columns,
                  mainAxisExtent: _cell,
                )
              : const MzListLayout(),
          itemKindBuilder: grouped && !byRuns ? (i) => _kindOf(shown[i]) : null,
          itemExtentBuilder: extents == _Extents.measured || byRuns
              ? null
              : (i) => _extentOf(shown[i]),
          findChildIndexCallback: (key) =>
              indexOf[(key as ValueKey<int>).value],
          itemBuilder: (_, i) {
            final id = shown[i].id;
            final height = _heightOf(shown[i]);
            return SizedBox(
              key: ValueKey(id),
              height: height,
              child: _OnLayout(() => _seen[id] = height, child: Text('$id')),
            );
          },
        ),
      ],
      controller: at ?? controller,
      width: _width,
      height: _viewport,
    );
  }

  RenderMzSliver get _render => tester.renderObject(find.byType(MzSliver));

  int get _firstShown => _render.firstItemIntersecting(controller.offset);

  /// The offset of each of [rows], and their end, with the row extents
  /// [extentOf] gives.
  List<double> _offsets(double Function(int i, _Row row) extentOf) {
    final offsets = <double>[];
    var top = 0.0;
    var column = 0;
    for (final (i, row) in rows.indexed) {
      if (grid && row.kind == _Kind.item) {
        if (column == 0) top += _cell;
        offsets.add(top - _cell);
        column = (column + 1) % _columns;
        continue;
      }
      column = 0;
      offsets.add(top);
      top += extentOf(i, row);
    }
    return offsets..add(top);
  }

  Future<void> _show(
    String step, {
    bool edits = true,
    bool newVersion = true,
  }) async {
    log.add(step);
    final mounted = _version > 0;
    final before = mounted ? _shown() : const <int, double>{};
    final scrolled = mounted ? controller.offset : 0.0;
    final estimates = mounted ? [..._render.items.estimates] : null;
    if (edits && newVersion) _version++;
    final there = {
      if (mounted)
        for (final MapEntry(key: i, value: child)
            in _render.itemChildren.entries)
          if (!(child.parentData! as MzSliverParentData).isHeldByPin)
            _rowsBefore[i].id,
    };
    _rowsBefore = rows;
    await tester.pumpWidget(_host());
    if (edits && mounted) {
      double knownOf(int i, _Row row) => _declares(row)
          ? row.extent
          : _measured[row.id] ?? estimates![row.kind.index];
      final known = _offsets(knownOf);
      double bottomOf(int i) =>
          known[i] +
          (grid && rows[i].kind == _Kind.item ? _cell : knownOf(i, rows[i]));
      // The first kept row on screen holds, up to the last kept row in the
      // cache area before the first unmeasured row between kept rows
      // (`_standing` in RenderMzSliver._keepRows): rows after it lay out at
      // their real extents.
      final cacheStart = math.max(
        0,
        scrolled - RenderAbstractViewport.defaultCacheExtent,
      );
      final cacheEnd =
          scrolled + _viewport + RenderAbstractViewport.defaultCacheExtent;
      bool isUnmeasured(int i) =>
          !(grid && rows[i].kind == _Kind.item) &&
          !_declares(rows[i]) &&
          !_measured.containsKey(rows[i].id);
      var above = -1;
      var standing = -1;
      var held = -1;
      for (var i = 0; i < rows.length; i++) {
        if (!there.contains(rows[i].id)) continue;
        if (known[i] >= cacheEnd || bottomOf(i) <= cacheStart) continue;
        if (standing < 0 && above >= 0) {
          for (var k = above + 1; k < i; k++) {
            if (isUnmeasured(k)) {
              standing = above;
              break;
            }
          }
        }
        if (held < 0 &&
            (standing < 0 || i <= standing) &&
            bottomOf(i) > scrolled) {
          held = i;
        }
        above = i;
      }
      if (held < 0) held = standing >= 0 ? standing : rows.length;
      final items = _render.items;
      final offsets = _offsets(
        (i, row) => i >= held && !items.estimatedAt(i)
            ? _seen[row.id] ?? _heightOf(row)
            : knownOf(i, row),
      );
      _checkEdit(before, scrolled, offsets);
    }
    _checkSums();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: _reason);
    final offsets = _checkSums();
    _offsetsBefore = {for (final (i, row) in rows.indexed) row.id: offsets[i]};
    final items = _render.items;
    _measured = {
      for (final (i, row) in rows.indexed)
        if (!items.estimatedAt(i) && !_declares(row)) row.id: _seen[row.id]!,
    };
  }

  // The rows, their offsets before an edit and the extents measured, by id.
  List<_Row> _rowsBefore = const [];
  Map<int, double> _offsetsBefore = const {};
  Map<int, double> _measured = const {};

  // The extent each row had when it was last laid out, by id: a row built for
  // new data and dropped before it lays out keeps the one measured before.
  final _seen = <int, double>{};

  String get _reason =>
      'seed $seed, ${extents.name}, anchoring $anchoring, runs $byRuns, '
      'width $_width, '
      '${log.join('; ')}';

  /// Each unpinned row on screen, by id, and its top.
  Map<int, double> _shown() {
    final kindOf = {
      for (final child in _render.itemChildren.entries)
        child.value: _render.compiledIndex.flagsAt(child.key),
    };
    return {
      for (final element in find.byType(Text).evaluate())
        if (element.renderObject! as RenderBox case final box)
          if (box.localToGlobal(Offset.zero).dy case final top
              when top + box.size.height > 0 && top < _viewport)
            if (_flagsOf(box, kindOf) == 0)
              int.parse((element.widget as Text).data!): top,
    };
  }

  int? _flagsOf(RenderObject box, Map<RenderBox, int> kindOf) {
    for (RenderObject? node = box; node != null; node = node.parent) {
      if (kindOf[node] case final flags?) return flags;
    }
    return null;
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
    if (kept.isEmpty || anchoring) return;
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
    final offsets = _offsets(
      (i, row) => _declares(row)
          ? row.extent
          : items.estimatedAt(i)
          ? items.estimates[row.kind.index]
          : _seen[row.id]!,
    );
    expect(
      items.totalExtent,
      closeTo(offsets.last, 1e-3),
      reason: '$_reason: the end',
    );
    for (var k = 0; k < 20; k++) {
      final i = random.nextInt(rows.length);
      expect(
        items.offsetAt(i),
        closeTo(offsets[i], 1e-3),
        reason: '$_reason: the offset of row $i',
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
    final covered = [
      for (var i = 0; i < rows.length; i++)
        if (rows[i].kind == _Kind.item &&
            offsets[i] < controller.offset + _viewport - 1 &&
            offsets[i] + (grid ? _cell : _heightOf(rows[i])) >
                controller.offset + 1)
          rows[i].id,
    ];
    if (!grouped) {
      expect(shown.keys, containsAll(covered), reason: '$_reason: a hole');
    }
    return offsets;
  }

  Future<void> _checkFresh() async {
    final before = _shown();
    final fresh = ScrollController(initialScrollOffset: controller.offset);
    addTearDown(fresh.dispose);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_host(key: UniqueKey(), at: fresh));
    expect(_shown(), before, reason: '$_reason: a fresh view');
  }
}

class _OnLayout extends SingleChildRenderObjectWidget {
  const _OnLayout(this.onLayout, {super.child});

  final VoidCallback onLayout;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderOnLayout(onLayout);

  @override
  void updateRenderObject(BuildContext context, _RenderOnLayout render) {
    render.onLayout = onLayout;
  }
}

class _RenderOnLayout extends RenderProxyBox {
  _RenderOnLayout(this.onLayout);

  VoidCallback onLayout;

  @override
  void performLayout() {
    super.performLayout();
    onLayout();
  }
}
