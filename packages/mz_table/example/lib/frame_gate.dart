// The release-mode table frame gate host (tool/gate.py runs it in Chrome
// with tool/performance/frame_gate.mjs, like mz_slivers' host).
//
// Build: flutter build web --release --no-web-resources-cdn
//   --target lib/frame_gate.dart --output ../build/frame-gate-js
//
// The page exposes `mzFrameGate(scene, rows, warmup, frames, mounts, mountRows,
// busyMs)`: it mounts one scene `mounts` times (unmounted in between), and
// shows the last of `rows` rows by 30 columns, drives it for `warmup` and then
// `frames` frames, and resolves with the engine's FrameTiming of every measured
// frame as JSON (the same shape as mz_slivers' host, so the same runner judges
// both), with, for each mount, the FrameTiming of every frame from its start
// until the app stops asking for frames (`mount_build_ms`, `mount_raster_ms`: a
// list a mount, each from an empty image cache, as an app's first table), a
// scroll scene's first frames after each mount (`after_mount_build_ms`,
// `after_mount_raster_ms`), and the frames of the jump to the middle where the
// measured frames start (`jump_build_ms`, `jump_raster_ms`). A scene that
// mounts over frames ([TableScene.heavyScrollPaced]) says how many it is set to
// take (`paced_frames`). With `busyMs`, the processor works that long before
// each mount and before the jump ([_work]).

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/gestures.dart'
    show
        Drag,
        GestureBinding,
        PointerAddedEvent,
        PointerDeviceKind,
        PointerDownEvent,
        PointerMoveEvent,
        PointerRemovedEvent,
        PointerUpEvent;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent, ViewportOffset;
import 'package:flutter/scheduler.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/frame_gate_groups.dart';

@JS('mzFrameGate')
external set _frameGate(JSFunction function);
@JS('performance.now')
external double _performanceNow();

int _nowMicros() => (_performanceNow() * 1000).toInt();

/// The scenes of the table gate. Every scene is a 30-column table with
/// two leading pinned columns. Cells are painted text, except in the
/// widget-cell scenes ([widgetTextScroll] and after).
enum TableScene {
  /// Read-only rows scrolled down 40 px per frame (4,800 px/s at 120 Hz).
  scroll,

  /// Read-only rows scrolled sideways 40 px per frame, back and forth.
  sideways,

  /// A finger dragging the rows sideways 40 px per frame for 16 frames,
  /// then lifting; repeated, back and forth (pointer events, as a user's).
  drag,

  /// [sideways] on an MzSliverTable under a pinned SliverAppBar in a
  /// CustomScrollView.
  slivSideways,

  /// A vertical scrollbar thumb drag: 1/200 of the table per frame for 8
  /// frames, then 8 frames to settle; repeated. With mount pacing, opted
  /// into as recommended for tables (`pacing: MzMountPacing(
  /// mountBudgetIncludesLayout: true)`); the table's default is
  /// [jumpUnpaced].
  jump,

  /// [jump] without mount pacing (`pacing: null`, the table's
  /// default): every row the jump shows mounts in the frame it comes.
  jumpUnpaced,

  /// [jumpUnpaced]'s Flutter frame twin: its texts and its thumb drag on the
  /// `ListView` of [mountTwin].
  jumpUnpacedTwin,

  /// [scroll] with a keyboard cell cursor
  /// (`navigation: MzTableNavigation.cells()`).
  navScroll,

  /// [sideways] with a keyboard cell cursor.
  navSideways,

  /// [navSideways] with an editor on every body column
  /// (`editing: MzTableEditing(...)`).
  editSideways,

  /// [scroll] with the app building the table again every frame, as an app
  /// that rebuilds on each tick of its data or each drag update does: a
  /// new `MzTable.builder` each frame, its columns held in a field (as
  /// the README shows).
  parentRebuild,

  /// [scroll] through two levels of pinned groups (MzTableGrouping): a
  /// group of 1,000 rows holding groups of 50, their rows pinned under the
  /// header as their rows scroll.
  grouped,

  /// Rows scrolled down a page per frame for 4 frames (new rows mount),
  /// then sideways 40 px per frame for 4 frames; repeated: the first
  /// sideways frame after rows mount.
  diagonal,

  /// A mouse dragging a column's resize handle (the edge between body
  /// columns 2 and 3) 4 px per frame for 15 frames, then lifting: the
  /// table previews the widths each frame, and the app applies the
  /// resize as it ends (`MzColumnResizeEnd.applyTo`); the next stroke
  /// goes back. Audit 9 M9-3.
  resize,

  /// Row selection with a checkbox column, the app's selection flipped
  /// between every row (`MzSelectedRows.allExcept()`, what its handler
  /// makes of Ctrl+A or the header checkbox) and none on every frame:
  /// every row on screen and the header checkbox change. Audit 9 M9-3.
  selectAll,

  /// Typing in the first filter-row field (as the platform's text input
  /// delivers keys, `updateEditingValue`): a key, then a pause for the
  /// box to report it (it waits 250 ms after the last key), then two
  /// frames scrolled 40 px, each in its own frame; four digits, then four
  /// backspaces, repeated. The app applies each report
  /// (`MzTableFiltering.onChanged`), showing every (n+1)th row for n
  /// characters typed: a new row count and new data in one frame of four,
  /// every cell a text not shown before ([_freshText]). The two scroll
  /// frames bring rows of the cache area into view, which lay out the
  /// report's data then (audit P-8); they are judged with the key frames.
  /// Audit 9 M9-3.
  filterTyping,

  /// [filterTyping]'s Flutter twin (audit 10 M10-8), the reference its
  /// data-change frames are judged against (the runner measures it right
  /// after [filterTyping]; owner ruling 2026-11-27): a
  /// `ListView.builder` of the same 32 px rows, each a `Row`
  /// of `Text`s of the same twelve cells the table lays out (its two pinned
  /// columns and the body columns its window holds), under a header row
  /// and one `TextField` that reports 250 ms after the last key, as a
  /// filter box does; the app applies each report to every row's text.
  filterTypingTwin,

  /// The mount's Flutter twin, the reference the table scenes' mounts are
  /// compared with (`mount_twin`): the same 32 px rows and header under
  /// the same `MaterialApp` and `Scaffold`, a `ListView.builder` of
  /// `Row`s of `Text`s of the twelve cells the table lays out at 1280 px
  /// (its two pinned columns and the body columns its window holds), with
  /// the painted scenes' texts. It only mounts: its frames scroll it as
  /// [scroll] does.
  mountTwin,

  /// [mountTwin] with the heavy cells of [mixedScroll] in its columns 5
  /// and 11, the twin of the mixed scenes' mounts.
  mountTwinMixed,

  /// [mountTwin] with a filter row under its header, a `TextField` in
  /// each of its twelve columns, and [filterTyping]'s texts: the twin of
  /// that scene's mount (the filter row's twelve boxes).
  mountTwinFilter,

  // Worst cases: widget cells instead of painted text. Each set has the
  // same columns (widths, pins, texts) as the painted scenes.

  /// [scroll] with every one of the 30 columns a widget cell: a plain
  /// `Text` of the painted scenes' text.
  widgetTextScroll,

  /// [sideways] with the widget `Text` cells of
  /// [widgetTextScroll].
  widgetTextSideways,

  /// [scroll] with every cell a heavier widget: a `Row` of an `Icon`,
  /// a gap, the ellipsized text and a rounded, padded "chip" with a `Text`
  /// (a status or badge column).
  heavyScroll,

  /// [sideways] with the heavy cells of [heavyScroll].
  heavySideways,

  /// [widgetTextSideways]'s Flutter frame twin: the same cells, columns,
  /// rows and cache extents on Flutter's own scroll views ([_SidewaysTwin]),
  /// scrolled sideways as [sideways] is. The twin of the mounts of both scenes
  /// with these cells, too: a list that scrolls sideways, as the table does.
  widgetTextSidewaysTwin,

  /// [heavySideways]'s Flutter frame twin ([_SidewaysTwin]), and the twin of
  /// the heavy scenes' mounts, as [widgetTextSidewaysTwin] is.
  heavySidewaysTwin,

  /// [heavyScroll] with `mountOverFrames: true` (owner ruling 2026-11-30):
  /// its rows on screen mount over `MzSliverTable.mountFrames` frames, and
  /// the runner judges each frame of the mount against 16.67 ms (the
  /// mount it is given is the dearest of them), not against the Flutter
  /// twin as [heavyScroll]'s.
  heavyScrollPaced,

  /// [scroll] with 25 painted columns and 5 heavy widget columns
  /// (columns 5, 11, 17, 23 and 29), as a typical app's table.
  mixedScroll,

  /// [sideways] with the columns of [mixedScroll].
  mixedSideways,

  /// 365-column painted table (2 leading + 2 trailing pinned) scrolled
  /// sideways 40 px per frame. Exposes O(C) column-window and row-update
  /// cliffs masked by 30-column tables.
  wideSideways,

  /// [scroll] with active multi-cell range selection
  /// (`MzTableSelection.cells`), fill handle (`MzTableEditing.onFill`), and
  /// [MzCellMarks].
  cellRangeScroll,

  /// [sideways] over 120 columns with active multi-cell range selection,
  /// fill handle, and [MzCellMarks].
  cellRangeSideways,

  /// [sideways] with `leadingScrollArea`, `trailingScrollArea`, a minimized
  /// widget strip, and [MzPinBudget].
  scrollAreasSideways,

  /// [grouped] with [MzGroupDecoration.card], [MzTableFooter.totals], and
  /// row/column borders.
  groupedDecorated,

  /// [resize] on a 2-level nested [MzColumnGroup] header band table.
  headerBandsResize,

  /// [scroll] without `itemExtent` using wrapped multi-line text cells
  /// (variable row heights).
  autoHeightScroll,

  /// [scroll] with row-spanning (`mergesDown`) and column-spanning
  /// (`columnSpan`) [MzMergedCells].
  mergedCellsScroll,

  /// [scroll] over a 3-level tree with rounded zero-widget [MzTreeGuides].
  treeGuides,

  /// [treeGuides] with a gradient shader and active bidirectional
  /// [MzTreeGuideHighlight] glow animating every frame during scroll.
  treeGuidesGlow,
}

/// The decoration level a scene is drawn with: a scene name takes it as
/// a suffix, `<scene>@<look>` (for example `heavyScroll@heavy`); a
/// name without one is [light].
///
/// Selected and hovered rows are left out of every look: the scenes
/// select nothing, and hover needs a mouse pointer over the rows, which
/// these scenes do not move. The themes' state looks
/// (selected, focused, hovered) stay the defaults and paint only in their
/// states.
enum TableLook {
  /// The default theme (`MzTableThemeData.fromTokens` of the neutral
  /// tokens, no `MzTableTheme` above the table): no grid lines, no stripes,
  /// no header line, no row decoration at rest, and a 6 px pin shadow at
  /// 20 % shadow colour that shows once body columns scroll under the
  /// pinned ones (`MzPinShadowVisibility.scrolledUnder`).
  light,

  /// A typical app: 1 px row and column lines, a line at the pinned
  /// columns' edge, a darker line under the header and zebra stripes
  /// (`stripeDecoration`).
  medium,

  /// [medium] plus a 1 px border around every cell (`cellStyle.border`),
  /// a filled, bordered, rounded decoration on every row (the base
  /// `rowDecoration` and the stripe), and an 8 px pin shadow shown always
  /// over a filled pinned region.
  heavy,
}

const int _columnCount = 30;
const int _wideColumnCount = 365;
const int _cellRangeSidewaysColumns = 120;
const int _scrollAreaColumnCount = 40;
const double _step = 40;
const double _rowHeight = 32;

/// How far a resize stroke moves per frame ([TableScene.resize]).
const double _resizeStep = 4;

/// A pause in typing longer than the filter row's wait before it reports
/// the keys (250 ms, [TableScene.filterTyping]).
const Duration _typingPause = Duration(milliseconds: 300);

/// Where a resize stroke grabs the header row, from the top of the table.
const double _headerGrabY = 10;

/// Where a resize stroke grabs the leaf header row under 2 band levels
/// (3 rows x 32 px: band 0 = 0..32, band 1 = 32..64, leaf = 64..96).
const double _headerBandsGrabY = 80;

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
            JSString mountRows, [
            JSNumber? busyMs,
          ]) => _run(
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
            Duration(milliseconds: busyMs?.toDartInt ?? 0),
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
  Duration busy,
) async {
  // `scene` or `scene@look`: a TableScene and a TableLook (light when
  // left out), for example `heavySideways@medium`.
  final [sceneName, ...lookName] = name.split('@');
  final scene = TableScene.values.byName(sceneName);
  final look = lookName.isEmpty
      ? TableLook.light
      : TableLook.values.byName(lookName.single);
  final binding = SchedulerBinding.instance;
  final vertical = ScrollController();
  final horizontal = ScrollController();
  final controller = MzTableController();
  final timings = <FrameTiming>[];
  // Each run starts from the app's first state.
  _selected.value = MzSelectedRows.none;
  _glowActiveIndex.value = null;
  _resizeColumns.value = _resizableColumns;
  _resizeBandColumns.value = _resizableBandColumns;
  _filter.value = (const {}, 1);
  _reports = 0;
  _dataChanges.clear();
  void collect(List<FrameTiming> batch) => timings.addAll(batch);
  binding.addTimingsCallback(collect);
  // The mounted table's vertical position, set as each mount shows.
  late ScrollPosition position;
  double horizontalOffset() => horizontal.position.pixels;
  double horizontalMax() => horizontal.position.maxScrollExtent;
  // Where a finger drags: the middle of the table, over the body columns.
  final size =
      binding.platformDispatcher.implicitView!.physicalSize /
      binding.platformDispatcher.implicitView!.devicePixelRatio;
  final finger = Offset(size.width * 0.6, size.height * 0.6);
  var fingerAt = finger;
  var fingerDown = false;
  const pointer = 7;
  var frame = 0;
  var direction = 1.0;
  Drag? drag;
  // The resize handle's x ([TableScene.resize]): the trailing edge of
  // body column 2, after the two pinned columns.
  var resizeEdge = 120.0 + 160 + 120;
  // The first filter-row field ([TableScene.filterTyping]), found once
  // the scene has mounted.
  EditableTextState? filterField;

  Future<void> step() async {
    switch (scene) {
      case TableScene.parentRebuild:
        position.jumpTo(position.pixels + _step);
        _parentBuilds.value++;
      case TableScene.scroll ||
          TableScene.navScroll ||
          TableScene.grouped ||
          TableScene.groupedDecorated ||
          TableScene.cellRangeScroll ||
          TableScene.autoHeightScroll ||
          TableScene.mergedCellsScroll ||
          TableScene.treeGuides ||
          TableScene.treeGuidesGlow ||
          TableScene.mountTwin ||
          TableScene.mountTwinMixed ||
          TableScene.mountTwinFilter ||
          TableScene.widgetTextScroll ||
          TableScene.heavyScroll ||
          TableScene.heavyScrollPaced ||
          TableScene.mixedScroll:
        position.jumpTo(position.pixels + _step);
      case TableScene.sideways ||
          TableScene.slivSideways ||
          TableScene.navSideways ||
          TableScene.editSideways ||
          TableScene.wideSideways ||
          TableScene.cellRangeSideways ||
          TableScene.scrollAreasSideways ||
          TableScene.widgetTextSideways ||
          TableScene.heavySideways ||
          TableScene.widgetTextSidewaysTwin ||
          TableScene.heavySidewaysTwin ||
          TableScene.mixedSideways:
        var to = horizontalOffset() + direction * _step;
        if (to < 0 || to > horizontalMax()) {
          direction = -direction;
          to = horizontalOffset() + direction * _step;
        }
        horizontal.jumpTo(to);
      case TableScene.drag:
        final events = GestureBinding.instance;
        if (frame % 17 == 16) {
          events.handlePointerEvent(
            PointerUpEvent(pointer: pointer, position: fingerAt),
          );
          fingerDown = false;
        } else {
          if (!fingerDown) {
            // The next stroke goes the other way when this one would run
            // past an end.
            final room = direction < 0
                ? horizontalMax() - horizontalOffset()
                : horizontalOffset();
            if (room < 16 * _step) direction = -direction;
            fingerAt = finger;
            events.handlePointerEvent(
              PointerDownEvent(pointer: pointer, position: fingerAt),
            );
            fingerDown = true;
          }
          final delta = Offset(direction * _step, 0);
          fingerAt += delta;
          events.handlePointerEvent(
            PointerMoveEvent(
              pointer: pointer,
              position: fingerAt,
              delta: delta,
            ),
          );
        }
      case TableScene.diagonal:
        if (frame % 8 < 4) {
          var to = position.pixels + position.viewportDimension;
          if (to > position.maxScrollExtent) to = 0;
          position.jumpTo(to);
        } else {
          var to = horizontalOffset() + direction * _step;
          if (to < 0 || to > horizontalMax()) {
            direction = -direction;
            to = horizontalOffset() + direction * _step;
          }
          horizontal.jumpTo(to);
        }
      case TableScene.resize || TableScene.headerBandsResize:
        final events = GestureBinding.instance;
        final grabY = scene == TableScene.headerBandsResize
            ? _headerBandsGrabY
            : _headerGrabY;
        if (frame % 16 == 15) {
          events.handlePointerEvent(
            PointerUpEvent(
              pointer: pointer,
              kind: PointerDeviceKind.mouse,
              position: fingerAt,
            ),
          );
          fingerDown = false;
          // The app applied the resize: the edge is where the stroke left it.
          resizeEdge = fingerAt.dx;
          direction = -direction;
        } else {
          if (!fingerDown) {
            fingerAt = Offset(resizeEdge, grabY);
            events.handlePointerEvent(
              PointerDownEvent(
                pointer: pointer,
                kind: PointerDeviceKind.mouse,
                position: fingerAt,
              ),
            );
            fingerDown = true;
          }
          final delta = Offset(direction * _resizeStep, 0);
          fingerAt += delta;
          events.handlePointerEvent(
            PointerMoveEvent(
              pointer: pointer,
              kind: PointerDeviceKind.mouse,
              position: fingerAt,
              delta: delta,
            ),
          );
        }
      case TableScene.selectAll:
        _selected.value = _selected.value.all
            ? MzSelectedRows.none
            : const MzSelectedRows.allExcept();
      case TableScene.filterTyping || TableScene.filterTypingTwin
          when frame % 4 == 0:
        // A key: 1, 12, 123, 1234, 123, 12, 1, (empty); repeated.
        final at = frame ~/ 4 % 8;
        final typed = '1234'.substring(0, at < 4 ? at + 1 : 7 - at);
        filterField!.updateEditingValue(
          TextEditingValue(
            text: typed,
            selection: TextSelection.collapsed(offset: typed.length),
          ),
        );
      case TableScene.filterTyping || TableScene.filterTypingTwin
          when frame % 4 == 1:
        // The pause after it: the box reports the key once the user stops
        // typing (250 ms), and the app applies it in this step's frame.
        await Future<void>.delayed(_typingPause);
      case TableScene.filterTyping || TableScene.filterTypingTwin:
        // Two frames scrolled after the report, back and forth.
        var to = position.pixels + direction * _step;
        if (to < 0 || to > position.maxScrollExtent) {
          direction = -direction;
          to = position.pixels + direction * _step;
        }
        position.jumpTo(to);
      case TableScene.jump ||
          TableScene.jumpUnpaced ||
          TableScene.jumpUnpacedTwin:
        if (frame % 16 < 8) {
          drag ??= position.drag(DragStartDetails(), () {});
          // From the middle the end is no whole number of steps away, so the
          // drags back rest at other rows than those on the way there.
          var delta = direction * position.maxScrollExtent / 203;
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
          drag?.end(DragEndDetails(primaryVelocity: 0));
          drag = null;
        }
    }
    frame++;
    binding.scheduleFrame();
    await binding.endOfFrame;
  }

  // The scene mounts [mounts] times, unmounted in between: each mount
  // starts from an empty image cache, as an app's first table. The last
  // mount stays. A mount is every frame from its start until the app stops
  // asking for frames ([_settle]), so work put off to a later frame is
  // still the mount's. A scroll scene (a mount twin too) then drives
  // [_afterMountFrames] frames from where the mount showed, before it is
  // unmounted: the first frames after the mount, where the rows of the
  // cache area build, each judged on its own.
  final mountSpans = <(int, int)>[];
  final afterSpans = <(int, int)>[];
  // With [mountRows], mount m shows mountRows[m] rows (the runner pairs
  // row counts in one page to compare their mounts; [rows] is the last).
  final sizes = mountRows.isEmpty ? List.filled(mounts, rows) : mountRows;
  for (var m = 0; m < sizes.length; m++) {
    if (m > 0) await host.present(_nothing);
    await _work(busy);
    final start = _nowMicros();
    await host.present(
      _scene(scene, look, sizes[m], vertical, horizontal, controller),
    );
    mountSpans.add((start, await _settle()));
    position = vertical.position;
    if (_scrollsAfterMount.contains(scene) || _mountTwins.contains(scene)) {
      final start = _nowMicros();
      for (var i = 0; i < _afterMountFrames; i++) {
        await step();
      }
      afterSpans.add((start, await _settle()));
    }
  }
  if (_resizes(scene)) {
    final grabY = scene == TableScene.headerBandsResize
        ? _headerBandsGrabY
        : _headerGrabY;
    GestureBinding.instance.handlePointerEvent(
      PointerAddedEvent(
        pointer: pointer,
        kind: PointerDeviceKind.mouse,
        position: Offset(resizeEdge, grabY),
      ),
    );
  }
  if (_typing(scene)) {
    filterField = _firstEditable(WidgetsBinding.instance.rootElement!);
  }
  // Start in the middle, far from both ends: a far jump, whose frames
  // are judged each on its own too.
  await _work(busy);
  final jumpStart = _nowMicros();
  position.jumpTo(position.maxScrollExtent / 2);
  if (_navigates(scene)) {
    // Put the cursor on a body cell of a shown row, as a click would.
    final row = (position.pixels / _rowHeight).floor() + 5;
    controller.cursor.value = MzCellPosition(
      row: row,
      rowKey: _editable(scene) || _hasCellRange(scene) ? row : null,
      column: 4,
      byKeyboard: true,
    );
    if (_hasCellRange(scene)) {
      final lastRow = scene == TableScene.cellRangeScroll
          ? (row + 2000).clamp(0, rows - 1)
          : (row + 20).clamp(0, rows - 1);
      controller.range.setRange(
        MzCellRange(
          row,
          1,
          lastRow,
          scene == TableScene.cellRangeSideways ? 18 : 8,
        ),
      );
    }
  }
  await binding.endOfFrame;
  final jumpSpan = (jumpStart, await _settle());
  if (scene == TableScene.treeGuidesGlow && rows > 0) {
    _glowActiveIndex.value = rows > 5005 ? 5005 : rows - 1;
  }
  for (var i = 0; i < warmup; i++) {
    await step();
  }
  final start = _nowMicros();
  for (var i = 0; i < frames; i++) {
    await step();
  }
  final end = _nowMicros();
  if ((_resizes(scene) && _reports < frames ~/ 2) ||
      (_typing(scene) && _reports < frames ~/ 4 - 1)) {
    throw StateError('$name: the table reported $_reports of $frames inputs');
  }
  drag?.end(DragEndDetails(primaryVelocity: 0));
  final kind = _resizes(scene)
      ? PointerDeviceKind.mouse
      : PointerDeviceKind.touch;
  if (fingerDown) {
    GestureBinding.instance.handlePointerEvent(
      PointerUpEvent(pointer: pointer, kind: kind, position: fingerAt),
    );
  }
  if (_resizes(scene)) {
    GestureBinding.instance.handlePointerEvent(
      PointerRemovedEvent(pointer: pointer, kind: kind, position: fingerAt),
    );
  }
  // The engine reports FrameTimings in batches: draw on until the one with
  // the last measured frame is in.
  while (timings.isEmpty ||
      timings.last.timestampInMicroseconds(FramePhase.vsyncStart) < end) {
    binding.scheduleFrame();
    await binding.endOfFrame;
  }
  binding.removeTimingsCallback(collect);
  await host.present(_nothing);
  vertical.dispose();
  horizontal.dispose();
  controller.dispose();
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
    // A scene that mounts over frames: how many it is set to take.
    if (scene == TableScene.heavyScrollPaced)
      'paced_frames': MzSliverTable.mountFrames,
    ..._spanTimes('mount_', timings, mountSpans),
    ..._times('after_mount_', [
      for (final span in afterSpans) ..._framesIn(timings, span),
    ]),
    ..._times('jump_', _framesIn(timings, jumpSpan)),
    'wall_ms': (end - start) / 1000,
    ..._times('', measured),
    'edit_ms': const <double>[],
    'edits_in_raster': 0,
    if (_typing(scene)) ...{
      // The frames that show a filter report's new data: the runner judges
      // them against the same frames of the Flutter twin, the other
      // frames against the budget.
      'data_frames': _dataFrames(measured),
      if (scene == TableScene.filterTyping) 'twin': 'filterTypingTwin',
    },
    // The sideways widget scenes and the scene that jumps in every frame: the
    // runner runs their Flutter frame twin interleaved with them and judges
    // their frames against its frames (within the budget, or no slower than
    // the twin), as mz_slivers' text-row scenes are judged against Flutter's
    // own list.
    if (scene == TableScene.jumpUnpaced)
      'twin': TableScene.jumpUnpacedTwin.name
    else if (scene == TableScene.heavySideways)
      'twin': TableScene.heavySidewaysTwin.name
    else if (scene == TableScene.widgetTextSideways)
      'twin': TableScene.widgetTextSidewaysTwin.name,
    // The scenes that mount a table: the runner mounts the Flutter twin
    // of their cells as often, to compare their mounts.
    if (scene == TableScene.filterTyping)
      'mount_twin': TableScene.mountTwinFilter.name
    else if (!_typing(scene) &&
        !_mountTwins.contains(scene) &&
        !_frameTwins.contains(scene))
      'mount_twin': switch (_setOf(scene)) {
        _ColumnSet.widgetText => TableScene.widgetTextSidewaysTwin,
        _ColumnSet.heavy => TableScene.heavySidewaysTwin,
        _ColumnSet.mixed => TableScene.mountTwinMixed,
        _ => TableScene.mountTwin,
      }.name,
  };
}

/// Keeps the processor busy for [time]. Between cheap frames it rests and
/// slows down, so the next dear frame takes longer than after dear ones. A
/// scene and its Flutter twin start a mount and a jump alike after this. The
/// last frame is drawn first: a frame lasts until its drawing ends, and would
/// count this work as its own.
Future<void> _work(Duration time) async {
  if (time == Duration.zero) return;
  await Future<void>.delayed(const Duration(milliseconds: 20));
  final watch = Stopwatch()..start();
  while (watch.elapsed < time) {}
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

/// The indexes in [measured] of the first frame after each data change.
List<int> _dataFrames(List<FrameTiming> measured) {
  final frames = <int>{};
  for (final at in _dataChanges) {
    final i = measured.indexWhere(
      (t) => t.timestampInMicroseconds(FramePhase.vsyncStart) >= at,
    );
    if (i >= 0) frames.add(i);
  }
  return frames.toList()..sort();
}

/// The cell text of column [column] for row [row]: a mix of ids, names,
/// amounts and dates, as a business table shows.
String _text(int row, int column) => switch (column % 5) {
  0 => 'R-${row.toString().padLeft(6, '0')}',
  1 => _names[(row + column) % _names.length],
  2 => '\$${(row * 37 + column * 101) % 100000}.${(row + column) % 100}',
  3 => '2026-${1 + (row + column) % 12}-${1 + (row * 7 + column) % 28}',
  _ => _words[(row * 3 + column) % _words.length],
};

/// [_text] of [record], a text no other cell shows: the names, dates and
/// words of [_text] come from a few hundred values, so they and the amounts
/// take the record's number too (audit P-9), and an id, the same in each
/// fifth column, takes its column's. The filtered scene and its twin show
/// these, so every report brings text neither has laid out.
String _freshText(int record, int column) => switch (column) {
  0 => _text(record, column),
  _ when column % 5 == 0 => '${_text(record, column)}/$column',
  _ => '${_text(record, column)} $record',
};

const _names = [
  'Avery Johnson',
  'Blake Chen',
  'Casey Müller',
  'Devon Patel',
  'Emery Okafor',
  'Finley García',
  'Harper Novak',
  'Jordan Silva',
];

const _words = [
  'Approved',
  'Pending review',
  'Submitted',
  'Rejected',
  'On hold',
  'Closed',
];

/// The cells of a column set: painted text, a widget `Text`, or the heavy
/// widget of [_heavyCell].
enum _CellKind { painted, widgetText, heavy }

/// The cell kind of column [column] in [set]: the mixed set's columns 5,
/// 11, 17, 23 and 29 are heavy, the rest painted.
_CellKind _kindOf(_ColumnSet set, int column) => switch (set) {
  _ColumnSet.painted => _CellKind.painted,
  _ColumnSet.widgetText => _CellKind.widgetText,
  _ColumnSet.heavy => _CellKind.heavy,
  _ColumnSet.mixed => column % 6 == 5 ? _CellKind.heavy : _CellKind.painted,
};

/// The column sets of the scenes.
enum _ColumnSet { painted, widgetText, heavy, mixed }

/// The column set of [scene].
_ColumnSet _setOf(TableScene scene) => switch (scene) {
  TableScene.widgetTextScroll ||
  TableScene.widgetTextSideways ||
  TableScene.widgetTextSidewaysTwin => _ColumnSet.widgetText,
  TableScene.heavyScroll ||
  TableScene.heavySideways ||
  TableScene.heavySidewaysTwin ||
  TableScene.heavyScrollPaced => _ColumnSet.heavy,
  TableScene.mixedScroll || TableScene.mixedSideways => _ColumnSet.mixed,
  _ => _ColumnSet.painted,
};

/// How a widget cell sits in its cell: the painted text's 8 px side
/// padding, centered vertically at the start. With [TableLook.heavy] they
/// also take its cell border ([_cellBox]), as a column's own style
/// replaces the theme's `cellStyle`.
MzCellStyle _widgetCellStyle(TableLook look) => MzCellStyle(
  padding: const EdgeInsets.symmetric(horizontal: 8),
  alignment: AlignmentDirectional.centerStart,
  border: look == TableLook.heavy ? _cellBox : null,
);

/// The widget of a [_CellKind.widgetText] cell.
Widget _textCell(int row, int column) => Text(_text(row, column));

/// The widget of a [_CellKind.heavy] cell: an icon, the ellipsized text
/// and a rounded, padded chip, as a status or badge column shows.
Widget _heavyCell(int row, int column) {
  final status = (row + column) % _chips.length;
  final color = _chipColors[status];
  return Row(
    children: [
      Icon(_icons[status], size: 16, color: color),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          _text(row, column),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      const SizedBox(width: 4),
      DecoratedBox(
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          border: Border.all(color: color),
          borderRadius: const BorderRadius.all(Radius.circular(8)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          child: Text(
            _chips[status],
            style: TextStyle(fontSize: 11, color: color),
          ),
        ),
      ),
    ],
  );
}

const _chips = ['OK', 'New', 'Hold', 'Late'];

const _chipColors = [
  Color(0xFF2E7D32),
  Color(0xFF1565C0),
  Color(0xFFEF6C00),
  Color(0xFFC62828),
];

const List<IconData> _icons = [
  Icons.check_circle,
  Icons.fiber_new,
  Icons.pause_circle,
  Icons.error,
];

/// The columns of [set]: [_columns]'s widths, pins and texts, with
/// widget cells where [_kindOf] says.
List<MzColumnNode> _columnSet(_ColumnSet set, TableLook look) => [
  for (var c = 0; c < _columnCount; c++)
    switch (_kindOf(set, c)) {
      _CellKind.painted => _columns[c],
      final kind => MzColumn(
        id: c,
        title: 'Column $c',
        width: MzColumnWidth.fixed(c % 5 == 1 ? 160 : 120),
        pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
        cellStyle: _widgetCellStyle(look),
        drivesHeight: false,
        // The build's define, true unless it says otherwise.
        // ignore: avoid_redundant_argument_values
        addRepaintBoundaries: _cellBoundaries,
        cellBuilder: kind == _CellKind.heavy
            ? (context, cell) => _heavyCell(cell.row, c)
            : (context, cell) => _textCell(cell.row, c),
      ),
    },
];

final _sets = <(_ColumnSet, TableLook), List<MzColumnNode>>{};

/// The columns of [scene] in [look].
List<MzColumnNode> _columnsOf(TableScene scene, TableLook look) =>
    _sets[(_setOf(scene), look)] ??= _columnSet(_setOf(scene), look);

// The looks' colours and lines.
const _line = BorderSide(color: Color(0xFFE0E0E0));
const _headerLine = BorderSide(color: Color(0xFF9E9E9E));
const _stripe = Color(0xFFF6F7F9);
const _rowFill = Color(0xFFFBFCFF);
const _rowStripeFill = Color(0xFFF1F4F9);
const _rowBorder = Border.fromBorderSide(BorderSide(color: Color(0xFFCFD6E1)));
const _rowRadius = BorderRadius.all(Radius.circular(6));
const _cellBox = WidgetStatePropertyAll<BoxBorder?>(
  Border.fromBorderSide(BorderSide(color: Color(0xFFE6E6E6))),
);
const _pinFill = Color(0xFFF3F4F6);

/// The table's theme of [look] (null for [TableLook.light]), merged over
/// the default one.
MzTableThemeData? _theme(TableLook look) => switch (look) {
  TableLook.light => null,
  TableLook.medium => const MzTableThemeData(
    border: MzTableBorder(
      column: _line,
      row: _line,
      header: _headerLine,
      pinned: _line,
    ),
    stripeDecoration: MzRowDecoration(color: _stripe),
  ),
  TableLook.heavy => const MzTableThemeData(
    border: MzTableBorder(
      column: _line,
      row: _line,
      header: _headerLine,
      pinned: _line,
    ),
    rowDecoration: WidgetStatePropertyAll(
      MzRowDecoration(
        color: _rowFill,
        border: _rowBorder,
        borderRadius: _rowRadius,
      ),
    ),
    stripeDecoration: MzRowDecoration(
      color: _rowStripeFill,
      border: _rowBorder,
      borderRadius: _rowRadius,
    ),
    cellStyle: MzCellStyle(border: _cellBox),
    pinTheme: MzTablePinThemeData(
      shadow: MzPinShadow(
        color: Color(0x40000000),
        width: 8,
        visibility: MzPinShadowVisibility.always,
      ),
      fill: _pinFill,
    ),
  ),
};

/// Whether [scene] types into a filter field.
bool _typing(TableScene scene) =>
    scene == TableScene.filterTyping || scene == TableScene.filterTypingTwin;

/// Whether [scene] drives a mouse column-resize drag.
bool _resizes(TableScene scene) =>
    scene == TableScene.resize || scene == TableScene.headerBandsResize;

/// Whether [scene] has an active multi-cell range selection.
bool _hasCellRange(TableScene scene) =>
    scene == TableScene.cellRangeScroll ||
    scene == TableScene.cellRangeSideways;

/// Whether [scene] has a keyboard cell cursor.
bool _navigates(TableScene scene) =>
    scene == TableScene.navScroll ||
    scene == TableScene.navSideways ||
    scene == TableScene.editSideways ||
    _hasCellRange(scene);

/// Whether the table of [scene] has editors (and row keys).
bool _editable(TableScene scene) => scene == TableScene.editSideways;

/// The table of [scene]: 30 columns, the first two pinned, as a
/// box, or as a sliver under a pinned app bar.
Widget _scene(
  TableScene scene,
  TableLook look,
  int rows,
  ScrollController vertical,
  ScrollController horizontal,
  MzTableController controller,
) {
  final body = _table(
    scene,
    look,
    rows,
    vertical,
    ScrollableDetails.horizontal(controller: horizontal),
    controller,
  );
  return _app(look, body);
}

/// [body] in [look]'s theme, in an app of its own.
Widget _app(TableLook look, Widget body) => MaterialApp(
  debugShowCheckedModeBanner: false,
  home: Scaffold(
    body: switch (_theme(look)) {
      final data? => MzTableTheme.merge(data: data, child: body),
      null => body,
    },
  ),
);

/// Whether the scenes' widget cells have repaint boundaries of their own
/// (`MzColumn.addRepaintBoundaries`, on by default): the build defines
/// mz_frame_gate.cell_boundaries as false for the mounts without them.
const _cellBoundaries = bool.fromEnvironment(
  'mz_frame_gate.cell_boundaries',
  defaultValue: true,
);

/// The vertical cache extent of the scroll and sideways table scenes and
/// of the sideways twins (`ScrollView.cacheExtent`): the build's define
/// mz_frame_gate.cache_extent in pixels, or the default (250) without it.
final double? _cacheExtent = switch (const String.fromEnvironment(
  'mz_frame_gate.cache_extent',
)) {
  '' => null,
  final pixels => double.parse(pixels),
};

/// The painted columns: their widths, pins and texts.
final _columns = <MzColumnNode>[
  for (var c = 0; c < _columnCount; c++)
    MzColumn(
      id: c,
      title: 'Column $c',
      width: MzColumnWidth.fixed(c % 5 == 1 ? 160 : 120),
      pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
      text: (row) => _text(row, c),
    ),
];

/// The painted columns with unique per-row strings ([_freshText]) for jump
/// scenes ([TableScene.jump], [TableScene.jumpUnpaced]) so scrollbar thumb
/// jumps exercise real text layout rather than cache hits on small pools.
final _freshColumns = <MzColumnNode>[
  for (var c = 0; c < _columnCount; c++)
    MzColumn(
      id: c,
      title: 'Column $c',
      width: MzColumnWidth.fixed(c % 5 == 1 ? 160 : 120),
      pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
      text: (row) => _freshText(row, c),
    ),
];

/// The columns of [TableScene.editSideways]:
/// [_columns] with a text editor on every body column.
final _editableColumns = <MzColumnNode>[
  for (var c = 0; c < _columnCount; c++)
    MzColumn(
      id: c,
      title: 'Column $c',
      width: MzColumnWidth.fixed(c % 5 == 1 ? 160 : 120),
      pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
      text: (row) => _text(row, c),
      editor: c >= 2 ? _textEditor : null,
    ),
];

Widget _textEditor(
  BuildContext context,
  MzTableVicinity cell,
  MzEditDraft draft,
) => MzCellTextEditor(cell: cell, draft: draft);

/// The tables' performance: the table's defaults, with the scene's pacing.
MzTablePerformance _performance({MzMountPacing? pacing}) =>
    MzTablePerformance(pacing: pacing);

/// The app's builds of [TableScene.parentRebuild]: one more each frame.
final _parentBuilds = ValueNotifier<int>(0);

/// The table of [scene].
Widget _table(
  TableScene scene,
  TableLook look,
  int rows,
  ScrollController vertical,
  ScrollableDetails horizontalDetails,
  MzTableController controller,
) => switch (scene) {
  TableScene.slivSideways => CustomScrollView(
    controller: vertical,
    slivers: [
      const SliverAppBar(pinned: true, title: Text('Orders')),
      MzSliverTable.builder(
        rowCount: rows,
        columns: _columns,
        itemExtent: _rowHeight,
        performance: _performance(),
        horizontalDetails: horizontalDetails,
      ),
    ],
  ),
  TableScene.scroll ||
  TableScene.sideways ||
  TableScene.drag ||
  TableScene.widgetTextScroll ||
  TableScene.widgetTextSideways ||
  TableScene.heavyScroll ||
  TableScene.heavySideways ||
  TableScene.heavyScrollPaced ||
  TableScene.mixedScroll ||
  TableScene.mixedSideways => MzTable.builder(
    rowCount: rows,
    columns: _columnsOf(scene, look),
    itemExtent: _rowHeight,
    cacheExtent: _cacheExtent,
    performance: _performance(),
    mountOverFrames: scene == TableScene.heavyScrollPaced,
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
    horizontalDetails: horizontalDetails,
  ),
  TableScene.parentRebuild => ValueListenableBuilder(
    valueListenable: _parentBuilds,
    builder: (context, _, _) => MzTable.builder(
      rowCount: rows,
      columns: _columns,
      itemExtent: _rowHeight,
      performance: _performance(),
      verticalDetails: ScrollableDetails.vertical(controller: vertical),
      horizontalDetails: horizontalDetails,
    ),
  ),
  TableScene.jump || TableScene.jumpUnpaced => MzTable.builder(
    rowCount: rows,
    columns: _freshColumns,
    itemExtent: _rowHeight,
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
    horizontalDetails: horizontalDetails,
    performance: _performance(
      pacing: scene == TableScene.jumpUnpaced
          ? null
          : const MzMountPacing(mountBudgetIncludesLayout: true),
    ),
  ),
  TableScene.diagonal => MzTable.builder(
    rowCount: rows,
    columns: _columns,
    itemExtent: _rowHeight,
    performance: _performance(),
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
    horizontalDetails: horizontalDetails,
  ),
  TableScene.navScroll ||
  TableScene.navSideways ||
  TableScene.editSideways => MzTable.builder(
    rowCount: rows,
    // An editable table's rows have keys: each row is its number.
    rowKey: _editable(scene) ? _identity : null,
    indexOfRowKey: _editable(scene) ? _indexOfKey : null,
    columns: _editable(scene) ? _editableColumns : _columns,
    controller: controller,
    navigation: const MzTableNavigation.cells(),
    editing: _editable(scene) ? const MzTableEditing() : null,
    itemExtent: _rowHeight,
    performance: _performance(),
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
    horizontalDetails: horizontalDetails,
  ),
  TableScene.grouped => MzTable(
    delegate: _groupedDelegate(rows),
    columns: _columns,
    controller: controller,
    itemExtent: _rowHeight,
    performance: _performance(),
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
    horizontalDetails: horizontalDetails,
    grouping: const MzTableGrouping(),
  ),
  TableScene.resize => ValueListenableBuilder(
    valueListenable: _resizeColumns,
    builder: (context, columns, _) => MzTable.builder(
      rowCount: rows,
      columns: columns,
      columnResizing: MzColumnResizing(
        onResize: (event) {
          if (event is MzColumnResizeUpdate) _reports++;
          if (event is MzColumnResizeEnd) {
            _resizeColumns.value = event.applyTo(_resizeColumns.value);
          }
        },
      ),
      itemExtent: _rowHeight,
      performance: _performance(),
      verticalDetails: ScrollableDetails.vertical(controller: vertical),
      horizontalDetails: horizontalDetails,
    ),
  ),
  TableScene.selectAll => ValueListenableBuilder(
    valueListenable: _selected,
    builder: (context, selected, _) => MzTable.builder(
      rowCount: rows,
      rowKey: _identity,
      indexOfRowKey: _indexOfKey,
      columns: _columns,
      selection: MzTableSelection.rows(
        selected: selected,
        onChanged: (change) =>
            _selected.value = change.applyTo(_selected.value),
        checkboxColumn: const MzCheckboxColumn(),
      ),
      itemExtent: _rowHeight,
      performance: _performance(),
      verticalDetails: ScrollableDetails.vertical(controller: vertical),
      horizontalDetails: horizontalDetails,
    ),
  ),
  TableScene.filterTyping => ValueListenableBuilder(
    valueListenable: _filter,
    builder: (context, filter, _) => MzTable.builder(
      rowCount: (rows / filter.$2).ceil(),
      dataVersion: _reports,
      columns: _filteredColumns,
      filtering: MzTableFiltering(
        inputs: filter.$1,
        onChanged: (change) {
          _dataChanged();
          _filter.value = (
            change.applyTo(_filter.value.$1),
            1 + (change.input.text?.length ?? 0),
          );
        },
      ),
      itemExtent: _rowHeight,
      performance: _performance(),
      verticalDetails: ScrollableDetails.vertical(controller: vertical),
      horizontalDetails: horizontalDetails,
    ),
  ),
  TableScene.filterTypingTwin => _FilterTwin(rows: rows, vertical: vertical),
  TableScene.wideSideways => MzTable.builder(
    rowCount: rows,
    columns: _wideColumns,
    itemExtent: _rowHeight,
    cacheExtent: _cacheExtent,
    performance: _performance(),
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
    horizontalDetails: horizontalDetails,
  ),
  TableScene.cellRangeScroll || TableScene.cellRangeSideways => MzTable.builder(
    rowCount: rows,
    rowKey: _identity,
    indexOfRowKey: _indexOfKey,
    columns: scene == TableScene.cellRangeSideways
        ? _cellRangeWideColumns
        : _columns,
    controller: controller,
    navigation: const MzTableNavigation.cells(),
    selection: const MzTableSelection.cells(columns: true),
    editing: MzTableEditing(onFill: (_) {}),
    cellMarks: _frameGateMarks,
    itemExtent: _rowHeight,
    performance: _performance(),
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
    horizontalDetails: horizontalDetails,
  ),
  TableScene.scrollAreasSideways => MzTable.builder(
    rowCount: rows,
    columns: _scrollAreaColumns,
    itemExtent: _rowHeight,
    performance: _performance(),
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
    horizontalDetails: horizontalDetails,
    pinning: const MzTablePinning(
      leadingExtent: MzPinExtent.pixels(220),
      trailingExtent: MzPinExtent.pixels(180),
      budget: MzPinBudget(
        minBody: MzPinExtent.pixels(260),
        minimizeFirst: true,
      ),
    ),
  ),
  TableScene.groupedDecorated => MzTableTheme.merge(
    data: const MzTableThemeData(
      border: MzTableBorder(
        column: _line,
        row: _line,
        header: _headerLine,
        footer: _headerLine,
        pinned: _line,
      ),
    ),
    child: MzTable(
      delegate: _groupedDelegate(rows),
      columns: _columns,
      controller: controller,
      itemExtent: _rowHeight,
      performance: _performance(),
      verticalDetails: ScrollableDetails.vertical(controller: vertical),
      horizontalDetails: horizontalDetails,
      grouping: MzTableGrouping(
        decoration: (group) =>
            MzGroupDecoration.card(color: _rowFill, side: _line),
      ),
      footer: const MzTableFooter.totals(
        totals: {2: 123456.78, 7: 98765.43},
        label: 'Total',
        labelColumn: 0,
      ),
    ),
  ),
  TableScene.headerBandsResize => MzTableTheme.merge(
    data: const MzTableThemeData(
      headerTheme: MzTableRowThemeData(height: _rowHeight),
    ),
    child: ValueListenableBuilder(
      valueListenable: _resizeBandColumns,
      builder: (context, columns, _) => MzTable.builder(
        rowCount: rows,
        columns: columns,
        columnResizing: MzColumnResizing(
          onResize: (event) {
            if (event is MzColumnResizeUpdate) _reports++;
            if (event is MzColumnResizeEnd) {
              _resizeBandColumns.value = event.applyTo(
                _resizeBandColumns.value,
              );
            }
          },
        ),
        itemExtent: _rowHeight,
        performance: _performance(),
        verticalDetails: ScrollableDetails.vertical(controller: vertical),
        horizontalDetails: horizontalDetails,
      ),
    ),
  ),
  TableScene.autoHeightScroll => MzTable.builder(
    rowCount: rows,
    columns: _autoHeightColumns,
    cacheExtent: _cacheExtent,
    performance: _performance(),
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
    horizontalDetails: horizontalDetails,
  ),
  TableScene.mergedCellsScroll => MzTable.builder(
    rowCount: rows,
    columns: _columns,
    itemExtent: _rowHeight,
    cacheExtent: _cacheExtent,
    performance: _performance(),
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
    horizontalDetails: horizontalDetails,
    mergedCells: MzMergedCells(
      columnSpan: (row, col) => col.id == 3 && row % 3 == 0 ? 2 : 1,
      mergesDown: (row, col) => col.id == 2 && row % 4 < 2,
    ),
  ),
  TableScene.treeGuides => MzTable.builder(
    rowCount: rows,
    columns: _columns,
    itemExtent: _rowHeight,
    cacheExtent: _cacheExtent,
    performance: _performance(),
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
    horizontalDetails: horizontalDetails,
    treeAt: _gateTreeNodeAt,
    tree: const MzTableTree(
      guides: MzTreeGuides.rounded(color: Color(0xff94a3b8)),
    ),
  ),
  TableScene.treeGuidesGlow => ValueListenableBuilder<int?>(
    valueListenable: _glowActiveIndex,
    builder: (context, activeIndex, _) => MzTable.builder(
      rowCount: rows,
      columns: _columns,
      itemExtent: _rowHeight,
      cacheExtent: _cacheExtent,
      performance: _performance(),
      verticalDetails: ScrollableDetails.vertical(controller: vertical),
      horizontalDetails: horizontalDetails,
      treeAt: _gateTreeNodeAt,
      tree: MzTableTree(
        guides: MzTreeGuides.rounded(
          color: const Color(0xff94a3b8),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xff38bdf8), Color(0xff818cf8)],
          ),
          activeColor: const Color(0xff38bdf8),
          activeStrokeWidth: 2.2,
          activeIndex: activeIndex,
          highlight: const MzTreeGuideHighlight(
            direction: MzTreeGlowDirection.bidirectional,
            glowColor: Color(0xFFFFFFFF),
            repeat: true,
            traceOnHover: false,
          ),
        ),
      ),
    ),
  ),
  TableScene.widgetTextSidewaysTwin ||
  TableScene.heavySidewaysTwin => _SidewaysTwin(
    rows: rows,
    vertical: vertical,
    horizontal: horizontalDetails.controller!,
    set: _setOf(scene),
  ),
  TableScene.jumpUnpacedTwin ||
  TableScene.mountTwin ||
  TableScene.mountTwinMixed ||
  TableScene.mountTwinFilter => _MountTwin(
    rows: rows,
    vertical: vertical,
    filters: scene == TableScene.mountTwinFilter,
    text: switch (scene) {
      TableScene.jumpUnpacedTwin => _freshText,
      TableScene.mountTwinFilter => (row, c) => _freshText(
        _filteredRow(row, 1),
        c,
      ),
      _ => _text,
    },
    set: switch (scene) {
      TableScene.mountTwinMixed => _ColumnSet.mixed,
      _ => _ColumnSet.painted,
    },
  ),
};

/// How many frames after the mount a scroll scene records
/// (`after_mount_build_ms`).
const _afterMountFrames = 3;

/// The scenes that scroll from where they mounted for
/// [_afterMountFrames] frames before they start in the middle: those whose
/// step is a scroll down or sideways (the mount twins too).
const Set<TableScene> _scrollsAfterMount = {
  TableScene.scroll,
  TableScene.sideways,
  TableScene.slivSideways,
  TableScene.grouped,
  TableScene.groupedDecorated,
  TableScene.parentRebuild,
  TableScene.wideSideways,
  TableScene.cellRangeScroll,
  TableScene.cellRangeSideways,
  TableScene.scrollAreasSideways,
  TableScene.autoHeightScroll,
  TableScene.mergedCellsScroll,
  TableScene.treeGuides,
  TableScene.treeGuidesGlow,
  TableScene.widgetTextScroll,
  TableScene.widgetTextSideways,
  TableScene.heavyScroll,
  TableScene.heavySideways,
  TableScene.heavyScrollPaced,
  TableScene.mixedScroll,
  TableScene.mixedSideways,
  TableScene.widgetTextSidewaysTwin,
  TableScene.heavySidewaysTwin,
};

/// The Flutter frame twins of table scenes.
const Set<TableScene> _frameTwins = {
  TableScene.jumpUnpacedTwin,
  TableScene.widgetTextSidewaysTwin,
  TableScene.heavySidewaysTwin,
};

/// Active branch index for [TableScene.treeGuidesGlow]: null during mount so
/// mount-settle measures real mount cost, then activated on the first scroll
/// step so every warmup and measured scroll frame animates the glow live.
final _glowActiveIndex = ValueNotifier<int?>(null);

/// Synthetic 3-level tree node for [TableScene.treeGuides] and
/// [TableScene.treeGuidesGlow] (12-row repeating subtrees, O(1) per row).
MzTreeNode _gateTreeNodeAt(int index) {
  final slot = index % 12;
  return switch (slot) {
    0 => const MzTreeNode(
      depth: 0,
      hasChildren: true,
      expanded: true,
      isLastSibling: true,
    ),
    1 => const MzTreeNode(depth: 1, hasChildren: true, expanded: true),
    2 || 3 => const MzTreeNode(
      depth: 2,
      hasChildren: false,
      expanded: false,
      ancestorLines: [true],
    ),
    4 => const MzTreeNode(
      depth: 2,
      hasChildren: false,
      expanded: false,
      isLastSibling: true,
      ancestorLines: [true],
    ),
    5 => const MzTreeNode(
      depth: 1,
      hasChildren: true,
      expanded: true,
      isLastSibling: true,
    ),
    11 => const MzTreeNode(
      depth: 2,
      hasChildren: false,
      expanded: false,
      isLastSibling: true,
      ancestorLines: [false],
    ),
    _ => const MzTreeNode(
      depth: 2,
      hasChildren: false,
      expanded: false,
      ancestorLines: [false],
    ),
  };
}

/// The mount twins ([TableScene.mountTwin]).
const Set<TableScene> _mountTwins = {
  TableScene.mountTwin,
  TableScene.mountTwinMixed,
  TableScene.mountTwinFilter,
};

/// The columns a twin lays out: the table's two pinned columns and the
/// ten body columns its window holds at 1280 px.
const _twinCells = 12;

/// A twin's cell: its column's width, the painted text's 8 px side
/// padding; the row centres it vertically.
Widget _twinCell(int column, Widget child) => SizedBox(
  width: column % 5 == 1 ? 160 : 120,
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: child,
  ),
);

/// A twin's row of [_twinCells] cells: [widget] of a column, or where it
/// gives none, one line of [text] of it, as a painted cell shows it.
Widget _twinRow(
  String Function(int column) text, {
  Widget? Function(int column)? widget,
}) => Row(
  children: [
    for (var c = 0; c < _twinCells; c++)
      _twinCell(
        c,
        widget?.call(c) ??
            Text(
              text(c),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.clip,
            ),
      ),
  ],
);

/// [TableScene.mountTwin]: Flutter's own widgets showing what a painted
/// table scene shows at its mount, with no table.
class _MountTwin extends StatelessWidget {
  const _MountTwin({
    required this.rows,
    required this.vertical,
    required this.set,
    required this.filters,
    required this.text,
  });

  final int rows;
  final ScrollController vertical;

  /// The table scenes' column set whose cells it shows: painted ones as
  /// one-line `Text`s, widget ones as the same widgets ([_textCell],
  /// [_heavyCell]).
  final _ColumnSet set;

  /// Whether it shows [TableScene.filterTyping]'s filter row.
  final bool filters;

  /// The text of a row's cell in a column.
  final String Function(int row, int column) text;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(height: _rowHeight, child: _twinRow((c) => 'Column $c')),
      if (filters)
        SizedBox(
          height: _rowHeight,
          child: _twinRow(
            (c) => '',
            widget: (c) => const TextField(
              decoration: InputDecoration.collapsed(hintText: null),
            ),
          ),
        ),
      Expanded(
        child: ListView.builder(
          controller: vertical,
          itemExtent: _rowHeight,
          itemCount: rows,
          itemBuilder: (context, row) => _twinRow(
            (c) => text(row, c),
            widget: (c) => switch (_kindOf(set, c)) {
              _CellKind.painted => null,
              _CellKind.widgetText => _textCell(row, c),
              _CellKind.heavy => _heavyCell(row, c),
            },
          ),
        ),
      ),
    ],
  );
}

/// The sideways twins' column widths, as the table's.
double _twinWidth(int column) => column % 5 == 1 ? 160 : 120;

/// [TableScene.heavySidewaysTwin] and [TableScene.widgetTextSidewaysTwin]:
/// Flutter's own scroll views showing a sideways scene's cells, with the
/// table's build rule. A vertical `ListView.builder` of 32 px rows (the
/// table's vertical cache extent) under a header row; in each row the two
/// pinned columns, then a horizontal `Viewport` of the body columns, a
/// `SliverVariedExtentList` that builds the columns within the table's
/// column cache extent (`MzTablePerformance.columnCacheExtent`, 200 px) of
/// the view, every row on the one horizontal position. A cell is its
/// widget, the table's 8 px side padding, centred vertically at the start.
class _SidewaysTwin extends StatelessWidget {
  const _SidewaysTwin({
    required this.rows,
    required this.vertical,
    required this.horizontal,
    required this.set,
  });

  final int rows;
  final ScrollController vertical;
  final ScrollController horizontal;
  final _ColumnSet set;

  static Widget _cell(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Align(alignment: AlignmentDirectional.centerStart, child: child),
  );

  Widget _row(ViewportOffset offset, Widget Function(int column) cell) =>
      SizedBox(
        height: _rowHeight,
        child: Row(
          children: [
            for (var c = 0; c < 2; c++)
              SizedBox(width: _twinWidth(c), child: _cell(cell(c))),
            Expanded(
              child: Viewport(
                axisDirection: AxisDirection.right,
                offset: offset,
                scrollCacheExtent: const ScrollCacheExtent.pixels(200),
                slivers: [
                  SliverVariedExtentList.builder(
                    itemCount: _columnCount - 2,
                    itemExtentBuilder: (i, _) => _twinWidth(i + 2),
                    itemBuilder: (context, i) => _cell(cell(i + 2)),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Scrollable(
    controller: horizontal,
    axisDirection: AxisDirection.right,
    viewportBuilder: (context, offset) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _row(offset, (c) => Text('Column $c')),
        Expanded(
          child: ListView.builder(
            controller: vertical,
            itemExtent: _rowHeight,
            itemCount: rows,
            scrollCacheExtent: switch (_cacheExtent) {
              final pixels? => ScrollCacheExtent.pixels(pixels),
              null => null,
            },
            itemBuilder: (context, row) => _row(
              offset,
              (c) => set == _ColumnSet.heavy
                  ? _heavyCell(row, c)
                  : _textCell(row, c),
            ),
          ),
        ),
      ],
    ),
  );
}

/// [TableScene.filterTypingTwin]: Flutter's own widgets doing what
/// [TableScene.filterTyping] does, with no table.
class _FilterTwin extends StatefulWidget {
  const _FilterTwin({required this.rows, required this.vertical});

  final int rows;
  final ScrollController vertical;

  @override
  State<_FilterTwin> createState() => _FilterTwinState();
}

class _FilterTwinState extends State<_FilterTwin> {
  /// The stride of the rows shown, as [_filter]'s.
  var _stride = 1;
  Timer? _wait;

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _typed(String text) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 250), () {
      _dataChanged();
      setState(() => _stride = 1 + text.length);
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(height: _rowHeight, child: _twinRow((c) => 'Column $c')),
      SizedBox(width: 120, child: TextField(onChanged: _typed)),
      Expanded(
        child: ListView.builder(
          controller: widget.vertical,
          itemExtent: _rowHeight,
          itemCount: (widget.rows / _stride).ceil(),
          itemBuilder: (context, row) =>
              _twinRow((c) => _freshText(_filteredRow(row, _stride), c)),
        ),
      ),
    ],
  );
}

int? _indexOfKey(Object key) => key is int ? key : null;

/// The first text field under [root] (depth first), as the platform's text
/// input reaches it.
EditableTextState? _firstEditable(Element root) {
  EditableTextState? found;
  void visit(Element element) {
    if (found != null) return;
    if (element case StatefulElement(:final EditableTextState state)) {
      found = state;
      return;
    }
    element.visitChildren(visit);
  }

  visit(root);
  return found;
}

/// The app's columns of [TableScene.resize]: [_columns] with resizable
/// widths; the app applies each resize as it ends.
final _resizableColumns = <MzColumnNode>[
  for (var c = 0; c < _columnCount; c++)
    MzColumn(
      id: c,
      title: 'Column $c',
      width: MzColumnWidth.resizable(c % 5 == 1 ? 160 : 120),
      pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
      text: (row) => _text(row, c),
    ),
];

/// The app's columns of [TableScene.resize], as the last resize left them.
final _resizeColumns = ValueNotifier<List<MzColumnNode>>(_resizableColumns);

/// 365-column painted table for [TableScene.wideSideways] (2 leading + 2
/// trailing pinned, 361 body columns).
final _wideColumns = <MzColumnNode>[
  for (var c = 0; c < _wideColumnCount; c++)
    MzColumn(
      id: c,
      title: 'Column $c',
      width: MzColumnWidth.fixed(c % 5 == 1 ? 160 : 112),
      pin: c < 2
          ? MzColumnPin.leading
          : c >= _wideColumnCount - 2
          ? MzColumnPin.trailing
          : MzColumnPin.none,
      text: (row) => _text(row, c),
    ),
];

/// 120-column painted table for [TableScene.cellRangeSideways].
final _cellRangeWideColumns = <MzColumnNode>[
  for (var c = 0; c < _cellRangeSidewaysColumns; c++)
    MzColumn(
      id: c,
      title: 'Column $c',
      width: MzColumnWidth.fixed(c % 5 == 1 ? 160 : 120),
      pin: c < 2
          ? MzColumnPin.leading
          : c >= _cellRangeSidewaysColumns - 2
          ? MzColumnPin.trailing
          : MzColumnPin.none,
      text: (row) => _text(row, c),
    ),
];

/// Columns for [TableScene.scrollAreasSideways]: leading & trailing scroll
/// areas plus a minimized widget strip column.
final _scrollAreaColumns = <MzColumnNode>[
  for (var c = 0; c < _scrollAreaColumnCount; c++)
    MzColumn(
      id: c,
      title: 'Column $c',
      width: MzColumnWidth.fixed(c % 5 == 1 ? 150 : 120),
      minimized: c == 1,
      actions: const {...MzColumnAction.defaults, MzColumnAction.minimize},
      pin: c < 4
          ? MzColumnPin.leadingScrollArea
          : c >= _scrollAreaColumnCount - 4
          ? MzColumnPin.trailingScrollArea
          : MzColumnPin.none,
      text: c == 1 ? null : (row) => _text(row, c),
      drivesHeight: false,
      cellBuilder: c == 1
          ? (context, cell) => Text(_text(cell.row, c), maxLines: 1)
          : null,
    ),
];

/// 2-level nested column group bands for [TableScene.headerBandsResize]
/// (30 resizable columns; col 0-1 pinned, col 2-29 in 2-level bands).
final _resizableBandColumns = <MzColumnNode>[
  for (var c = 0; c < 2; c++)
    MzColumn(
      id: c,
      title: 'Column $c',
      width: MzColumnWidth.resizable(c == 1 ? 160 : 120),
      pin: MzColumnPin.leading,
      text: (row) => _text(row, c),
    ),
  for (var g = 0; g < 4; g++)
    MzColumnGroup(
      id: 'band-$g',
      label: 'Group $g',
      children: [
        for (var s = 0; s < 2; s++)
          MzColumnGroup(
            id: 'sub-$g-$s',
            label: 'Sub $g.$s',
            children: [
              for (var k = 0; k < (s == 0 ? 4 : 3); k++)
                () {
                  final c = 2 + g * 7 + (s == 0 ? k : 4 + k);
                  return MzColumn(
                    id: c,
                    title: 'Column $c',
                    width: MzColumnWidth.resizable(c % 5 == 1 ? 160 : 120),
                    text: (row) => _text(row, c),
                  );
                }(),
            ],
          ),
      ],
    ),
];

final _resizeBandColumns = ValueNotifier<List<MzColumnNode>>(
  _resizableBandColumns,
);

/// Variable-height wrapped text columns for [TableScene.autoHeightScroll].
final _autoHeightColumns = <MzColumnNode>[
  for (var c = 0; c < _columnCount; c++)
    MzColumn(
      id: c,
      title: 'Column $c',
      width: MzColumnWidth.fixed(c % 5 == 1 ? 160 : 120),
      pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
      maxLines: c == 1 || c == 4 ? 3 : 1,
      text: (row) => switch ((c, row % 3)) {
        (1 || 4, 1) => '${_text(row, c)} — wrapped line two for auto height',
        (1 || 4, 2) =>
          '${_text(row, c)} — extended description spanning three lines in '
              'auto-height mode',
        _ => _text(row, c),
      },
    ),
];

/// Static cell marks for [TableScene.cellRangeScroll] &
/// [TableScene.cellRangeSideways].
final _frameGateMarks = _FrameGateMarks();

final class _FrameGateMarks extends ChangeNotifier implements MzCellMarks {
  @override
  Set<Object> get markedColumns => const {2, 3, 4, 5};

  @override
  MzCellStyle? formatAt(Object rowKey, Object columnId) => null;

  @override
  List<MzTextMark>? textMarksAt(Object rowKey, Object columnId) => null;

  @override
  bool flashesAt(Object rowKey, Object columnId) => false;

  @override
  bool isDirtyAt(Object rowKey, Object columnId) =>
      columnId == 2 && rowKey is int && rowKey.isEven;

  @override
  bool isSavingAt(Object rowKey, Object columnId) => false;

  @override
  MzCellIcon? iconAt(Object rowKey, Object columnId) =>
      columnId == 3 && rowKey is int && rowKey % 5 == 0
      ? const MzCellIcon(Icons.trending_up, color: Color(0xFF2E7D32))
      : null;

  @override
  MzCellBar? barAt(Object rowKey, Object columnId) =>
      columnId == 4 && rowKey is int
      ? MzCellBar(((rowKey % 10) + 1) / 10, const Color(0x331565C0))
      : null;

  @override
  Iterable<Object>? get changedRowKeys => null;

  @override
  TextStyle get matchStyle => MzCellMarks.defaultMatchStyle;

  @override
  TextStyle get currentMatchStyle => MzCellMarks.defaultCurrentMatchStyle;

  @override
  TextSpan spanOf(String text, List<MzTextMark> marks) => TextSpan(text: text);
}

/// What the table reported to the app in a run of [TableScene.resize]
/// (resize steps) or [TableScene.filterTyping] (filter changes): a run
/// whose user input reached nothing fails, so the gate never passes a
/// scene that did nothing.
var _reports = 0;

/// When the app applied each filter report of the run ([_nowMicros]): the
/// first frame after each is a data-change frame ([TableScene.filterTyping]).
final _dataChanges = <int>[];

/// The app applies a filter report: counted, and its time kept.
void _dataChanged() {
  _reports++;
  _dataChanges.add(_nowMicros());
}

/// The app's selected rows of [TableScene.selectAll].
final _selected = ValueNotifier<MzSelectedRows>(MzSelectedRows.none);

/// The app's filter of [TableScene.filterTyping]: the filter row's inputs,
/// and the stride of the rows shown (every row with no text, every
/// (n+1)th row for n characters typed).
final _filter = ValueNotifier<(Map<Object, MzColumnFilterInput>, int)>((
  const {},
  1,
));

/// The record a filtered table shows at [row], every [stride]th: each
/// report shows other records ([_reports]), as a real filter brings texts
/// the table has not laid out yet (audit 11, H11-1: five repeating
/// strides showed only cached texts after the first few reports).
int _filteredRow(int row, int stride) => row * stride + _reports * 100003;

/// The columns of [TableScene.filterTyping]: [_columns]' texts of the rows
/// [_filter] shows.
final _filteredColumns = <MzColumnNode>[
  for (var c = 0; c < _columnCount; c++)
    MzColumn(
      id: c,
      title: 'Column $c',
      width: MzColumnWidth.fixed(c % 5 == 1 ? 160 : 120),
      pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
      text: (row) => _freshText(_filteredRow(row, _filter.value.$2), c),
    ),
];

int _identity(int index) => index;

/// [rows] rows in groups of 1,000 (level 0) holding groups of 50 (level 1),
/// each group row before its rows ([gateGroups]).
MzTableDelegate _groupedDelegate(int rows) {
  const inner = 50;
  const perOuter = 20;
  const innerSpan = inner + 1;
  const outerSpan = 1 + perOuter * innerSpan;
  return gateGroups(
    outers: (rows / (inner * perOuter)).ceil(),
    inners: perOuter,
    rows: inner,
    groupAt: (index) {
      final (outer, at) = (index ~/ outerSpan, index % outerSpan);
      final group = (at - 1) ~/ innerSpan;
      return switch (at) {
        0 => MzTableGroup(
          key: 'r$outer',
          columnId: 0,
          value: 'Region $outer',
          depth: 0,
          count: inner * perOuter,
          collapsed: false,
        ),
        _ when (at - 1) % innerSpan == 0 => MzTableGroup(
          key: 'r$outer/$group',
          columnId: 1,
          value: 'Store $group',
          depth: 1,
          count: inner,
          collapsed: false,
        ),
        _ => null,
      };
    },
  );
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
