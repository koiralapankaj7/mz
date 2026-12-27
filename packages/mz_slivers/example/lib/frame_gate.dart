// The release-mode frame gate host (tool/gate.py runs it in Chrome).
//
// Build: flutter build web --release --no-web-resources-cdn
//   --target lib/frame_gate.dart --output ../build/frame-gate-web
//
// The page exposes `mzFrameGate(scene, rows, warmup, frames, mounts)`,
// which mounts one scene of `rows` rows `mounts` times (unmounting it in
// between), drives the last for `warmup` and then `frames` frames, and
// resolves with the engine's FrameTiming of every measured frame (build:
// the framework's build, layout and paint; raster: the renderer's work
// for the frame) as JSON. The expand and collapse scenes
// also return each measured frame's data change (`edit_ms`), which runs
// before the frame, as a tap's handler does, so FrameTiming leaves it out.
// The edit waits one event-loop turn after the previous frame: on the web
// that frame's raster ends in a promise, and an edit run while it is
// pending would count as raster time. `edits_in_raster` counts the
// measured edits that still overlapped a frame's raster. Every frame in
// the measured span is returned, the edits' own and any frame between
// them. `mount_build_ms` and `mount_raster_ms` are the FrameTiming of the
// frames that mount the scene, a list a mount (every frame from its start
// until the app stops asking for frames), and `jump_build_ms` and
// `jump_raster_ms` those of the jump to where the measured frames start.
//
// Every scene also runs on Flutter's own slivers as its twin, named with
// an `@flutter` suffix (`jump@flutter`): the same rows and driver on
// SliverFixedExtentList or SliverGrid (the expand scenes: keyed rows and
// findChildIndexCallback on a SliverFixedExtentList, whose extent lookups
// are O(1), audit P-1). The twins of grouped and gridResize pin their
// headers as mz does, with Flutter's PinnedHeaderSliver in a
// SliverMainAxisGroup per group and per section ([_PinnedTwin]); the
// expand twins show their headers as plain rows. A twin tells mz_sliver'
// own frame cost from the rows' and the framework's: its cost must not
// grow with the row count (the runner checks its p95 grows less than 2x
// from 10k to 1M rows).
// An `@light` suffix (`jump@light`, `jump@flutter@light`) shows each row as
// one colored box, no text: the frame is then the list's and the
// framework's own work.

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:mz_sliver_example/frame_gate_sections.dart';
import 'package:mz_slivers/mz_slivers.dart';

@JS('mzFrameGate')
external set _frameGate(JSFunction function);
@JS('performance.now')
external double _performanceNow();

/// Microseconds on the clock FrameTiming uses on the web.
int _nowMicros() => (_performanceNow() * 1000).toInt();

/// The scenes of the gate.
enum GateScene {
  /// A list scrolled 40 px per frame (4,800 px/s at 120 Hz), as a fast
  /// wheel or trackpad scroll does.
  scroll,

  /// A list flung at 12,000 px/s, re-flung whenever it settles.
  fling,

  /// A scrollbar thumb drag: the scroll position is dragged 1/200 of the
  /// list per frame for 8 frames (24,000 px at 100k rows), as the
  /// scrollbar's drag does, then the drag ends and the list settles for 8
  /// frames; repeated. While the drag lasts mz builds only the rows it
  /// shows and leaves its cache area for the frame the scroll ends (both
  /// measured); the twin builds its cache area in every drag frame.
  jump,

  /// Two levels of pinned headers (a header every 1,000 rows, a
  /// subheader every 50) scrolled 40 px per frame.
  grouped,

  /// A four-column grid scrolled 40 px per frame.
  grid,

  /// The [grouped] list at a section near its top (rows 50 to 99): every
  /// frame collapses or expands that section (its 49 rows go or come back:
  /// a new item count and data version). The rows are keyed by item, as
  /// collection_view and mz_table key them: a key, a key lookup
  /// (`findChildIndexCallback`) and a content revision per item, so the
  /// rows below the section move without rebuilding.
  expandTop,

  /// As [expandTop], at a section in the middle of the list.
  expandMid,

  /// The [grid] with the [grouped] headers, its width resized 5 px per
  /// frame between 1,280 and 880 px, as a window edge drag does.
  gridResize,

  /// The [grouped] list wrapped in padded rounded [MzSectionDecoration] cards
  /// with `followsPin: true` and `borderOnTop: true`, scrolled 40 px per frame.
  sectionDecoration,

  /// The [grouped] list with [MzSectionSpacing] gaps between sections,
  /// scrolled 40 px per frame.
  sectionSpacing,

  /// A four-column [MzMasonryLayout] with varied declared tile extents,
  /// scrolled 40 px per frame.
  masonry,

  /// 10,000 tree rows with zero-widget [MzTreeGuides.solid] lines and
  /// [MzListLayout.spacing] gaps, scrolled 40 px per frame.
  treeGuides,

  /// 10,000 tree rows with active directional branch glow animating purely
  /// on paint while scrolling 40 px per frame.
  treeGuidesGlow,
}

const double _rowExtent = 48;
const double _step = 40;
const int _sectionRows = 50;

/// The width of the [GateScene.gridResize] scene.
final _width = ValueNotifier<double>(1280);

/// Active branch index for [GateScene.treeGuidesGlow]: null during mount so
/// mount-settle measures real mount cost rather than 60 frames of repeating
/// glow, then activated on the first scroll step so every warmup and measured
/// frame animates the directional glow live.
final _glowActiveIndex = ValueNotifier<int?>(null);

/// The data version of the expand and collapse scenes.
final _version = ValueNotifier<int>(0);

/// The header of the section the expand scenes edit, and whether its rows
/// are collapsed (left out of the list).
var _section = 0;
var _collapsed = false;

/// The sections of the scenes that have any, made before the frame that shows
/// them, as an app makes them with its data.
late GateSections _sections;

GateSections _sectionsOf(int rows, {required bool headersDeclare}) =>
    GateSections(
      rows,
      sectionRows: _sectionRows,
      kindOf: _groupedKind,
      itemExtent: _rowExtent,
      headersDeclare: headersDeclare,
      closed: _collapsed ? _section : null,
    );

/// The item (its index in the fully expanded list) at [index].
int _itemAt(int index) =>
    _collapsed && index > _section ? index + _sectionRows - 1 : index;

/// Where [key]'s item is now, or null while it is collapsed.
int? _indexOfKey(Key key) {
  final item = (key as ValueKey<int>).value;
  if (!_collapsed || item <= _section) return item;
  return item < _section + _sectionRows ? null : item - (_sectionRows - 1);
}

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final host = GlobalKey<_HostState>();
  runApp(_Host(key: host));
  await binding.endOfFrame;
  _frameGate =
      ((
            JSString scene,
            JSNumber rows,
            JSNumber warmup,
            JSNumber frames,
            JSNumber mounts,
            JSString mountRows,
          ) => _run(
            host.currentState!,
            scene.toDart,
            rows.toDartInt,
            warmup.toDartInt,
            frames.toDartInt,
            mounts.toDartInt,
            [
              for (final r in mountRows.toDart.split(','))
                if (r.isNotEmpty) int.parse(r),
            ],
          ).then((result) => jsonEncode(result).toJS).toJS)
          .toJS;
}

Future<Map<String, Object?>> _run(
  _HostState host,
  String name,
  int rows,
  int warmup,
  int frames,
  int mounts,
  List<int> mountRows,
) async {
  final [sceneName, ...twin] = name.split('@');
  final scene = GateScene.values.byName(sceneName);
  final flutter = twin.contains('flutter');
  _light = twin.contains('light');
  final binding = SchedulerBinding.instance;
  final controller = ScrollController();
  _collapsed = false;
  _glowActiveIndex.value = null;
  final timings = <FrameTiming>[];
  void collect(List<FrameTiming> batch) => timings.addAll(batch);
  binding.addTimingsCallback(collect);
  // The scene mounts [mounts] times, unmounted in between, and the last
  // mount stays: each mount is one sample of the mount's cost, every frame
  // from its start until the app stops asking for frames ([_settle]), so
  // work put off to a later frame is still the mount's.
  final mountSpans = <(int, int)>[];
  // With [mountRows], mount m shows mountRows[m] rows (the runner pairs
  // row counts in one page to compare their mounts; [rows] is the last).
  final sizes = mountRows.isEmpty ? List.filled(mounts, rows) : mountRows;
  for (var m = 0; m < sizes.length; m++) {
    if (m > 0) await host.present(_nothing);
    final start = _nowMicros();
    // The edited section: its header and then its rows.
    _section = scene == GateScene.expandTop
        ? _sectionRows
        : sizes[m] ~/ 2 + _sectionRows;
    await host.present(_scene(scene, sizes[m], controller, flutter: flutter));
    mountSpans.add((start, await _settle()));
  }
  final position = controller.position;
  // The jump to where the scene runs: its frames are judged each on its
  // own.
  final jumpStart = _nowMicros();
  final random = math.Random(7);
  if (scene == GateScene.expandTop || scene == GateScene.expandMid) {
    // The section's header three rows below the top of the view.
    position.jumpTo((_section - 3) * _rowExtent);
  } else {
    // Scenes start in the middle of the list, far from offset 0.
    position.jumpTo(position.maxScrollExtent / 2);
  }
  await binding.endOfFrame;
  final jumpSpan = (jumpStart, await _settle());
  var frame = 0;
  var direction = 1.0;
  Drag? drag;
  final editMs = <double>[];
  // Each measured edit's start and end, on the FrameTiming clock.
  final editSpans = <(int, int)>[];

  Future<void> step() async {
    switch (scene) {
      case GateScene.scroll ||
          GateScene.grouped ||
          GateScene.grid ||
          GateScene.sectionDecoration ||
          GateScene.sectionSpacing ||
          GateScene.masonry ||
          GateScene.treeGuides:
        position.jumpTo(position.pixels + _step);
      case GateScene.treeGuidesGlow:
        if (_glowActiveIndex.value == null && rows > 0) {
          _glowActiveIndex.value = math.min(5002, rows - 1);
        }
        position.jumpTo(position.pixels + _step);
      case GateScene.jump:
        if (frame % 16 < 8) {
          drag ??= position.drag(DragStartDetails(), () {});
          var delta = direction * position.maxScrollExtent / 200;
          final to = position.pixels + delta;
          if (to < 0 || to > position.maxScrollExtent) {
            direction = -direction;
            delta = -delta;
          }
          drag!.update(
            DragUpdateDetails(
              globalPosition: Offset.zero,
              delta: Offset(0, -delta),
              primaryDelta: -delta,
            ),
          );
        } else {
          // Settling: no scroll; the frames fill in the deferred rows.
          drag?.end(DragEndDetails(primaryVelocity: 0));
          drag = null;
        }
      case GateScene.fling:
        if (!position.isScrollingNotifier.value) {
          (position as ScrollPositionWithSingleContext).goBallistic(
            random.nextBool() ? 12000 : -12000,
          );
        }
      case GateScene.expandTop || GateScene.expandMid:
        // After the previous frame's raster (its promise resolves first),
        // not inside it; `edits_in_raster` checks that.
        await Future<void>.delayed(Duration.zero);
        final editStart = _nowMicros();
        final watch = Stopwatch()..start();
        _collapsed = !_collapsed;
        _sections = _sectionsOf(rows, headersDeclare: true);
        _version.value++;
        editMs.add(watch.elapsedMicroseconds / 1000);
        editSpans.add((editStart, _nowMicros()));
      case GateScene.gridResize:
        final k = frame % 160;
        _width.value = 1280 - (k < 80 ? k : 160 - k) * 5.0;
    }
    frame++;
    binding.scheduleFrame();
    await binding.endOfFrame;
  }

  for (var i = 0; i < warmup; i++) {
    await step();
  }
  editMs.clear();
  editSpans.clear();
  final start = _nowMicros();
  for (var i = 0; i < frames; i++) {
    await step();
  }
  final end = _nowMicros();
  drag?.end(DragEndDetails(primaryVelocity: 0));
  // The engine reports FrameTimings in batches: draw on until the one with
  // the last measured frame is in.
  while (timings.isEmpty ||
      timings.last.timestampInMicroseconds(FramePhase.vsyncStart) < end) {
    binding.scheduleFrame();
    await binding.endOfFrame;
  }
  binding.removeTimingsCallback(collect);
  await host.present(_nothing);
  controller.dispose();
  _version.value = 0;
  _collapsed = false;
  final measured = [
    for (final timing in timings)
      if (timing.timestampInMicroseconds(FramePhase.vsyncStart) >= start &&
          timing.timestampInMicroseconds(FramePhase.vsyncStart) <= end)
        timing,
  ];
  return {
    'scene': name,
    'rows': rows,
    'mount_rows': sizes,
    ..._spanTimes('mount_', timings, mountSpans),
    ..._times('jump_', _framesIn(timings, jumpSpan)),
    'wall_ms': (end - start) / 1000,
    ..._times('', measured),
    'edit_ms': editMs,
    'edits_in_raster': _overlapping(editSpans, measured),
    // The gate judges the text-row scenes against their Flutter twin.
    if (!flutter && !_light) 'twin': '$sceneName@flutter',
  };
}

/// Waits until the app stops asking for frames, at most [_settleFrames]
/// frames, and returns when that was: the frames from a mount's start to
/// then are the mount's, so work it puts off to a later frame counts.
Future<int> _settle() async {
  final binding = SchedulerBinding.instance;
  for (var i = 0; i < _settleFrames && binding.hasScheduledFrame; i++) {
    await binding.endOfFrame;
  }
  return _nowMicros();
}

/// The most frames [_settle] waits (an app that never stops asking).
const _settleFrames = 60;

/// The frames of [timings] that started to build in [span].
List<FrameTiming> _framesIn(List<FrameTiming> timings, (int, int) span) => [
  for (final t in timings)
    if (t.timestampInMicroseconds(FramePhase.buildStart) >= span.$1 &&
        t.timestampInMicroseconds(FramePhase.buildStart) < span.$2)
      t,
];

/// The build and raster times of [frames], in ms, as `<name>build_ms` and
/// `<name>raster_ms`.
Map<String, List<double>> _times(String name, List<FrameTiming> frames) => {
  '${name}build_ms': [
    for (final t in frames) t.buildDuration.inMicroseconds / 1000,
  ],
  '${name}raster_ms': [
    for (final t in frames) t.rasterDuration.inMicroseconds / 1000,
  ],
};

/// [_times] of the frames of each of [spans]: one list a span.
Map<String, List<List<double>>> _spanTimes(
  String name,
  List<FrameTiming> timings,
  List<(int, int)> spans,
) {
  final each = [for (final span in spans) _times('', _framesIn(timings, span))];
  return {
    for (final kind in ['build_ms', 'raster_ms'])
      '$name$kind': [for (final times in each) times[kind]!],
  };
}

/// How many of the [edits] (start and end) overlap the raster of one of
/// the [frames].
int _overlapping(List<(int, int)> edits, List<FrameTiming> frames) {
  final rasters = [
    for (final t in frames)
      (
        t.timestampInMicroseconds(FramePhase.rasterStart),
        t.timestampInMicroseconds(FramePhase.rasterFinish),
      ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  var count = 0;
  for (final (start, end) in edits) {
    for (final (rasterStart, rasterFinish) in rasters) {
      if (rasterStart >= end) break;
      if (rasterFinish > start) {
        count++;
        break;
      }
    }
  }
  return count;
}

Widget _scene(
  GateScene scene,
  int rows,
  ScrollController controller, {
  required bool flutter,
}) {
  final Widget list;
  final expand = scene == GateScene.expandTop || scene == GateScene.expandMid;
  final grouped =
      scene == GateScene.grouped ||
      scene == GateScene.gridResize ||
      scene == GateScene.sectionDecoration ||
      scene == GateScene.sectionSpacing ||
      expand;
  final grid = scene == GateScene.grid || scene == GateScene.gridResize;
  final masonry = scene == GateScene.masonry;
  final hasTreeGuides =
      scene == GateScene.treeGuides || scene == GateScene.treeGuidesGlow;
  if (!flutter && grouped) {
    _sections = _sectionsOf(rows, headersDeclare: expand);
  }
  if (flutter && expand) {
    list = ValueListenableBuilder<int>(
      valueListenable: _version,
      builder: (context, version, _) => SliverFixedExtentList(
        itemExtent: _rowExtent,
        delegate: SliverChildBuilderDelegate(
          childCount: _collapsed ? rows - (_sectionRows - 1) : rows,
          findChildIndexCallback: _indexOfKey,
          (context, i) {
            final item = _itemAt(i);
            return _GateRow(
              key: ValueKey(item),
              index: item,
              kind: _groupedKind(item),
            );
          },
        ),
      ),
    );
  } else if (flutter && grouped) {
    list = _PinnedTwin(rows: rows, controller: controller, grid: grid);
  } else if (flutter) {
    list = _items(0, rows, grid: grid || masonry);
  } else if (expand) {
    list = ValueListenableBuilder<int>(
      valueListenable: _version,
      builder: (context, version, _) => MzSliver(
        delegate: _sections.delegate(
          dataVersion: version,
          findChildIndexCallback: _indexOfKey,
          revisionBuilder: _itemAt,
          builder: (context, i) {
            final item = _itemAt(i);
            return _GateRow(
              key: ValueKey(item),
              index: item,
              kind: _groupedKind(item),
            );
          },
        ),
      ),
    );
  } else {
    Widget row(BuildContext context, int index) => _GateRow(
      index: index,
      kind: grouped ? _groupedKind(index) : MzSliverItemKind.item,
      height: masonry ? _masonryExtent(index) : _rowExtent,
    );
    // The scene's rows never change: a rebuild reads only those shown.
    final version = (scene, rows);
    Widget buildSliver(int? glowActiveIndex) => MzSliver(
      delegate: grouped
          ? _sections.delegate(dataVersion: version, builder: row)
          : MzSliverChildBuilderDelegate(
              childCount: rows,
              itemExtent: masonry ? null : _rowExtent,
              itemExtentBuilder: masonry ? _masonryExtent : null,
              treeInfoBuilder: hasTreeGuides ? _treeGuideInfoOf : null,
              dataVersion: version,
              builder: row,
            ),
      layout: grid
          ? const MzGridLayout(gridDelegate: _gridDelegate)
          : masonry
          ? const MzMasonryLayout(
              gridDelegate: _masonryDelegate,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              estimatedItemExtent: _rowExtent * 2,
            )
          : MzListLayout(spacing: hasTreeGuides ? 4 : 0),
      treeGuides: switch (scene) {
        GateScene.treeGuides => const MzTreeGuides.solid(
          color: Color(0xFF94A3B8),
          indent: 20,
        ),
        GateScene.treeGuidesGlow => MzTreeGuides.solid(
          color: const Color(0xFF94A3B8),
          activeColor: const Color(0xFF2563EB),
          indent: 20,
          activeIndex: glowActiveIndex,
          highlight: const MzTreeGuideHighlight(
            direction: MzTreeGlowDirection.bidirectional,
            color: Color(0xFF2563EB),
            glowColor: Color(0xFFFFFFFF),
            repeat: true,
            traceOnHover: false,
          ),
        ),
        _ => null,
      },
      sectionDecoration: scene == GateScene.sectionDecoration
          ? const MzSectionDecoration.builder(_sectionCardDecoration)
          : null,
      sectionSpacing: scene == GateScene.sectionSpacing
          ? const MzSectionSpacing.builder(_sectionGapSpacing)
          : null,
    );
    list = scene == GateScene.treeGuidesGlow
        ? ValueListenableBuilder<int?>(
            valueListenable: _glowActiveIndex,
            builder: (context, activeIndex, _) => buildSliver(activeIndex),
          )
        : buildSliver(null);
  }
  Widget body = CustomScrollView(controller: controller, slivers: [list]);
  if (scene == GateScene.gridResize) {
    _width.value = 1280;
    body = ValueListenableBuilder<double>(
      valueListenable: _width,
      builder: (context, width, child) => Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, child: child),
      ),
      child: body,
    );
  }
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(body: body),
  );
}

const _gridDelegate = SliverGridDelegateWithFixedCrossAxisCount(
  crossAxisCount: 4,
  mainAxisExtent: _rowExtent * 2,
);

const _masonryDelegate = MzMasonryGridDelegateWithFixedCrossAxisCount(
  crossAxisCount: 4,
);

double _masonryExtent(int index) => _rowExtent + (index % 5) * 16.0;

const _outerCardDecoration = MzSectionDecoration(
  decoration: BoxDecoration(
    color: Color(0xFFF3F6FB),
    borderRadius: BorderRadius.all(Radius.circular(12)),
    border: Border.fromBorderSide(BorderSide(color: Color(0xFFD0D8E4))),
  ),
  margin: EdgeInsets.symmetric(horizontal: 12),
  followsPin: true,
);

const _innerCardDecoration = MzSectionDecoration(
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.all(Radius.circular(10)),
    border: Border.fromBorderSide(BorderSide(color: Color(0xFFE2E8F0))),
  ),
  margin: EdgeInsets.symmetric(horizontal: 20),
  followsPin: true,
);

MzSectionDecoration _sectionCardDecoration(MzSectionInfo section) =>
    section.depth == 0 ? _outerCardDecoration : _innerCardDecoration;

const _outerSectionGap = MzSectionSpacing(before: 16, after: 16);
const _innerSectionGap = MzSectionSpacing(before: 8, after: 8);

MzSectionSpacing _sectionGapSpacing(MzSectionInfo section) =>
    section.depth == 0 ? _outerSectionGap : _innerSectionGap;

/// The rows [from] to [to] (not included) as items, on Flutter's
/// SliverFixedExtentList or, with [grid], its SliverGrid.
Widget _items(int from, int to, {required bool grid}) {
  final delegate = SliverChildBuilderDelegate(
    (context, i) => _GateRow(index: from + i, kind: MzSliverItemKind.item),
    childCount: to - from,
  );
  return grid
      ? SliverGrid(delegate: delegate, gridDelegate: _gridDelegate)
      : SliverFixedExtentList(delegate: delegate, itemExtent: _rowExtent);
}

/// The twin of [GateScene.grouped] and [GateScene.gridResize]: mz's header
/// shape on Flutter's own slivers. Each group of 1,000 rows is a
/// SliverMainAxisGroup under its pinned header (PinnedHeaderSliver), and
/// each section of 50 in it a SliverMainAxisGroup under its own pinned
/// header, its rows (or grid tiles) a SliverFixedExtentList (SliverGrid).
/// A SliverMainAxisGroup lays out every child in every frame, so only the
/// groups next to the scroll offset are slivers and padding stands for the
/// others, as an app showing many groups would write it: the twin's cost
/// does not grow with the row count.
class _PinnedTwin extends StatefulWidget {
  const _PinnedTwin({
    required this.rows,
    required this.controller,
    required this.grid,
  });

  final int rows;
  final ScrollController controller;
  final bool grid;

  @override
  State<_PinnedTwin> createState() => _PinnedTwinState();
}

class _PinnedTwinState extends State<_PinnedTwin> {
  static const _groupRows = 1000;

  /// The group at the scroll offset.
  var _group = 0;

  int get _groups => (widget.rows / _groupRows).ceil();

  /// The scroll extent of [items] rows: a row, or a grid row of four.
  double _extentOf(int items) =>
      widget.grid ? (items / 4).ceil() * _rowExtent * 2 : items * _rowExtent;

  /// The scroll extent of group [g]: per section (the group's header and
  /// its first 49 rows, then each section's header and rows), the header
  /// and its rows.
  double _extentOfGroup(int g) {
    final rows = math.min(_groupRows, widget.rows - g * _groupRows);
    var extent = 0.0;
    for (var s = 0; s < rows; s += _sectionRows) {
      extent += _rowExtent + _extentOf(math.min(_sectionRows, rows - s) - 1);
    }
    return extent;
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_scrolled);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_scrolled);
    super.dispose();
  }

  void _scrolled() {
    final offset = widget.controller.offset;
    final group = math.min(_groups - 1, offset ~/ _extentOfGroup(0));
    if (group != _group) setState(() => _group = group);
  }

  /// The slivers of group [g]: its pinned header and first section's rows,
  /// then a SliverMainAxisGroup per section.
  Widget _groupSliver(int g) {
    final start = g * _groupRows;
    final end = math.min(widget.rows, start + _groupRows);
    Widget header(int index) => PinnedHeaderSliver(
      child: _GateRow(index: index, kind: _groupedKind(index)),
    );
    Widget rows(int header) => _items(
      header + 1,
      math.min(end, header + _sectionRows),
      grid: widget.grid,
    );
    return SliverMainAxisGroup(
      key: ValueKey(g),
      slivers: [
        header(start),
        rows(start),
        for (var s = start + _sectionRows; s < end; s += _sectionRows)
          SliverMainAxisGroup(slivers: [header(s), rows(s)]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final first = math.max(0, _group - 1);
    final last = math.min(_groups - 1, _group + 1);
    // Every group but the last is full.
    final full = _extentOfGroup(0);
    return SliverPadding(
      padding: EdgeInsets.only(
        top: first * full,
        bottom: last >= _groups - 1
            ? 0
            : (_groups - 2 - last) * full + _extentOfGroup(_groups - 1),
      ),
      sliver: SliverMainAxisGroup(
        slivers: [for (var g = first; g <= last; g++) _groupSliver(g)],
      ),
    );
  }
}

MzSliverItemKind _groupedKind(int index) => index % 1000 == 0
    ? const MzSliverItemKind.header(level: 0)
    : index % _sectionRows == 0
    ? const MzSliverItemKind.header(level: 1)
    : MzSliverItemKind.item;

MzTreeItemInfo _treeGuideInfoOf(int index) {
  final mod = index % 6;
  return switch (mod) {
    0 => const MzTreeItemInfo(hasChildren: true, expanded: true),
    1 => const MzTreeItemInfo(
      depth: 1,
      hasChildren: true,
      expanded: true,
      ancestorLines: [true],
    ),
    2 => const MzTreeItemInfo(depth: 2, ancestorLines: [true, true]),
    3 => const MzTreeItemInfo(
      depth: 2,
      isLastSibling: true,
      ancestorLines: [true, false],
    ),
    4 => const MzTreeItemInfo(depth: 1, ancestorLines: [true]),
    _ => const MzTreeItemInfo(depth: 1, isLastSibling: true),
  };
}

/// Whether the rows are one colored box each (an `@light` scene).
var _light = false;

/// A realistic row: a status dot, a title, a description and an amount.
class _GateRow extends StatelessWidget {
  const _GateRow({
    required this.index,
    required this.kind,
    this.height = _rowExtent,
    super.key,
  });

  final int index;
  final MzSliverItemKind kind;
  final double height;

  static const List<MaterialColor> _colors = [
    Colors.teal,
    Colors.orange,
    Colors.indigo,
  ];

  @override
  Widget build(BuildContext context) {
    // Headers measure their own extent: the declared row extent.
    if (_light) {
      return SizedBox(
        height: height,
        child: ColoredBox(color: _colors[index % 3]),
      );
    }
    if (!kind.isItem) {
      return Container(
        height: _rowExtent,
        color: kind.level == 0 ? Colors.blueGrey.shade200 : Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.centerLeft,
        child: Text(
          kind.level == 0 ? 'Group ${index ~/ 1000}' : 'Section $index',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: _colors[index % 3],
                shape: BoxShape.circle,
              ),
              child: const SizedBox.square(dimension: 10),
            ),
            const SizedBox(width: 12),
            SizedBox(width: 110, child: Text('Row $index', maxLines: 1)),
            Expanded(
              child: Text(
                'Description of item $index',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text('\$${(index * 37) % 10000}.00'),
          ],
        ),
      ),
    );
  }
}

class _Host extends StatefulWidget {
  const _Host({super.key});
  @override
  State<_Host> createState() => _HostState();
}

/// What the host shows without a scene. It is drawn, as the runner lets a frame
/// begin once the last one is on the screen.
const Widget _nothing = ColoredBox(color: Color(0xFFFFFFFF));

class _HostState extends State<_Host> {
  Widget _child = _nothing;

  Future<void> present(Widget child) async {
    setState(() => _child = child);
    await WidgetsBinding.instance.endOfFrame;
  }

  @override
  Widget build(BuildContext context) => _child;
}
