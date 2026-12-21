// An editable timeline under one seeded run of zooms (presets, zoomBy,
// the Ctrl wheel), scrolls (to a date, by pages, by pixels), bar drags
// (by the middle and by either end, held at an edge so the timeline
// scrolls under them, cancelled with Escape, and with the data, the
// zoom or the direction changing under them), new bars drawn or
// clicked, live data changes (which move a range that fits the bars),
// today and the range set from code, and switches of direction.
//
// The app applies what the timeline reports to its rows, and the test
// keeps the same rows as a model. After every step:
//
// - nothing throws;
// - each mounted row's bar is on screen where the model's dates are;
// - a bar drag reports the dates that were under the pointer: the bar
//   moves (or its end does) by the days between the day under the press
//   and the day under the release, whatever moved under the pointer
//   meanwhile; a cancelled drag reports nothing;
// - a zoom keeps the day under its anchor, a scroll to a date centers
//   it, and data changes, today, the range and the direction keep the
//   dates on screen where they were (unless the scroll hits an end).
//
// One fixed-range seed in three has no app controller: MzTimeline makes
// it (from its start, end, today and initialZoom) and gives it to the
// table as the table's own (MzDefaultTableController); the test reaches it
// with MzTimeline.of, as an app reaches DefaultTabController's.
//
// The suite runs 60 seeds (1 to 300 passed); tool/fuzz/run.py runs others
// (fuzz_seeds.dart), FUZZ_STEPS (--dart-define) sets their length, and
// FUZZ_LOG prints each seed's steps.
//
// Port of test/legacy/timeline/mz_timeline_fuzz_test.dart on the new core:
// rows by index, the edits reported with the cell, the sideways position
// the table's ScrollController; a range that fits the bars is the app's
// MzTimelineController.fit, called as the app changes its rows (the
// table owns no data); the bars on screen are read from the row cells'
// render objects (no cell registry).

import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/timeline/mz_timeline_cell.dart'
    show RenderMzTimelineRowCell;
import 'package:mz_table/timeline.dart';

import '../support/fuzz_seeds.dart';

@immutable
class _Row {
  const _Row(this.id, this.start, this.end);

  final int id;

  /// The bar's first and last days ([mzDayOf]), or null for no bar.
  final int? start;
  final int? end;

  @override
  String toString() => start == null ? '$id:-' : '$id:$start..$end';
}

MzTimelineBar? _barOfRow(_Row row) => row.start == null
    ? null
    : MzTimelineBar(
        start: mzDateOfDay(row.start!),
        end: mzDateOfDay(row.end!),
        label: 'B${row.id}',
      );

const _width = 800.0;
const _rowCount = 5;
const _rowExtent = 40.0;
final int _jan1 = mzDayOf(DateTime(2026));

/// The y of row [i]'s middle (the header is 72 high).
double _y(int i) => 72 + _rowExtent * i + _rowExtent / 2;

class _Fuzz {
  _Fuzz(this.seed) : random = Random(seed);

  final int seed;
  final Random random;
  final log = <String>[];

  /// What the timeline reported, not yet applied.
  final reports = <String>[];

  late final bool fit = random.nextBool();

  /// Whether MzTimeline makes the controller (no app controller): from
  /// the seed, so the other seeds draw what they drew before.
  late final bool own = !fit && seed % 3 == 0;

  String get reason =>
      'seed $seed (${fit ? 'fit' : 'fixed'}${own ? ', own' : ''}): '
      '${log.join('; ')}';

  int day() => _jan1 + random.nextInt(365);
}

Future<void> _run(WidgetTester tester, int seed, int steps) async {
  final fuzz = _Fuzz(seed);
  final random = fuzz.random;
  final rows = <_Row>[
    for (var i = 0; i < _rowCount; i++)
      if (random.nextInt(4) == 0)
        _Row(i, null, null)
      else
        () {
          final start = fuzz.day();
          return _Row(i, start, start + random.nextInt(30));
        }(),
  ];
  final direction = ValueNotifier(
    random.nextInt(3) == 0 ? TextDirection.rtl : TextDirection.ltr,
  );
  addTearDown(direction.dispose);
  final version = ValueNotifier(0);
  addTearDown(version.dispose);
  final zoom = MzTimeZoom.values[random.nextInt(MzTimeZoom.values.length)];
  // The app's controller, or none: then MzTimeline makes it.
  final app = fuzz.own
      ? null
      : MzTimelineController(
          start: fuzz.fit ? null : DateTime(2026),
          end: fuzz.fit ? null : DateTime(2026, 12, 31),
          today: DateTime(2026, 3, 10),
          zoom: zoom,
        );
  if (app != null) addTearDown(app.dispose);
  // The app's, or the one MzTimeline made (read once it is built; fit is
  // only for an app controller, which a fit seed has).
  late final MzTimelineController timeline;
  if (app != null) timeline = app;

  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  MzTimelineBar? barOf(int i) => _barOfRow(rows[i]);
  // The app fits a range with open ends to its rows as it changes them.
  void fitRows() {
    if (fuzz.fit) timeline.fit(rows.length, barOf);
  }

  fitRows();
  final editing = MzTimelineEditing(
    newBarDays: 7,
    onChanged: (bar) => fuzz.reports.add(
      'changed ${bar.cell.rowKey} ${mzDayOf(bar.start)}..${mzDayOf(bar.end)}',
    ),
    onCreated: (bar) => fuzz.reports.add(
      'created ${bar.cell.rowKey} ${mzDayOf(bar.start)}..${mzDayOf(bar.end)}',
    ),
  );
  // The app's columns, built again with the rows and the timeline (the
  // column is as wide as the timeline at its zoom).
  List<MzColumnNode> columns(BuildContext context) => [
    MzColumn(
      id: 'name',
      width: const MzColumnWidth.fixed(100),
      pin: MzColumnPin.leading,
      text: (i) => 'Row ${rows[i].id}',
    ),
    MzTimeline.column(
      controller: MzTimeline.of(context),
      barOf: barOf,
      editing: editing,
    ),
  ];

  await tester.pumpWidget(
    MaterialApp(
      home: ValueListenableBuilder(
        valueListenable: direction,
        builder: (context, direction, child) =>
            Directionality(textDirection: direction, child: child!),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: _width,
            height: 300,
            child: MzTimeline(
              controller: app,
              start: app == null ? DateTime(2026) : null,
              end: app == null ? DateTime(2026, 12, 31) : null,
              today: app == null ? DateTime(2026, 3, 10) : null,
              initialZoom: app == null ? zoom : MzTimeZoom.weeks,
              child: MzTimelineWheelZoom(
                child: ValueListenableBuilder(
                  valueListenable: version,
                  builder: (context, _, _) => MzTable.builder(
                    controller: app,
                    rowCount: rows.length,
                    rowKey: (i) => rows[i].id,
                    itemExtent: _rowExtent,
                    horizontalDetails: ScrollableDetails.horizontal(
                      controller: scroll,
                    ),
                    columns: columns(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  if (app == null) {
    timeline = MzTimeline.of(tester.element(find.byType(MzSliverTable)));
    expect(
      MzSliverTable.maybeControllerOf(
        tester.element(find.byType(MzTimelineHeader)),
      ),
      same(timeline),
      reason: "the one MzTimeline made is the table's",
    );
  }

  /// The visible part's first day (with a fraction).
  double visibleDay() => timeline.dayAtX(timeline.visibleExtent!.start);

  /// Whether the scroll sits at either end (so it could not keep a date).
  bool atEnd() {
    final position = scroll.position;
    return position.pixels <= position.minScrollExtent + 0.5 ||
        position.pixels >= position.maxScrollExtent - 0.5;
  }

  /// The screen x of [day] (fractions allowed).
  double xOf(num day) =>
      timeline.bodyStart + timeline.xOfDay(day) - timeline.visibleExtent!.start;

  /// The day (with a fraction) at screen x [x].
  double dayAt(double x) =>
      timeline.dayAtX(x - timeline.bodyStart + timeline.visibleExtent!.start);

  double bodyLeft() => timeline.bodyStart;
  double bodyRight() => timeline.bodyEnd;

  /// Applies what the timeline reported to the rows.
  Future<void> apply() async {
    for (final report in fuzz.reports) {
      final [what, id, range] = report.split(' ');
      final [start, end] = range.split('..').map(int.parse).toList();
      final i = rows.indexWhere((r) => r.id == int.parse(id));
      expect(
        what == 'created' ? rows[i].start == null : rows[i].start != null,
        isTrue,
        reason: '$report on ${rows[i]}; ${fuzz.reason}',
      );
      rows[i] = _Row(rows[i].id, start, end);
    }
    fuzz.reports.clear();
    fitRows();
    version.value++;
    await tester.pump();
  }

  /// Keeps the dates on screen through [change] (unless the scroll hits
  /// an end).
  Future<void> keepsDates(String what, Future<void> Function() change) async {
    final before = visibleDay();
    await change();
    await tester.pump();
    if (atEnd()) return;
    expect(
      visibleDay(),
      closeTo(before, 0.01),
      reason: '$what moved the dates on screen; ${fuzz.reason}',
    );
  }

  /// A drag of a bar ([zone] body, start or end) or across an empty row,
  /// from screen x [from] to [to] in row [i], with [during] run in the
  /// middle of it; checks what the timeline reports against the
  /// days under the press and the release.
  Future<void> drag(
    int i,
    String zone,
    double from,
    double to, {
    Future<void> Function()? during,
    bool edge = false,
    bool cancel = false,
  }) async {
    final row = rows[i];
    final y = _y(i);
    final pressDay = dayAt(from);
    final gesture = await tester.startGesture(
      Offset(from, y),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(Offset(to > from ? 4 : -4, 0));
    await tester.pump();
    if (during != null) await during();
    if (edge) {
      // Held at the edge, the timeline scrolls under the bar.
      final x = to > from ? bodyRight() - 10 : bodyLeft() + 10;
      await gesture.moveTo(Offset(x, y));
      await tester.pump();
      for (var f = 0; f < 3 + random.nextInt(10); f++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }
    await gesture.moveTo(Offset(to, y));
    await tester.pump();
    if (cancel) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    }
    final releaseDay = dayAt(to);
    await gesture.up();
    await tester.pump();
    await gesture.removePointer();
    await tester.pump(const Duration(milliseconds: 400));
    final String? expected;
    if (cancel) {
      expected = null;
    } else if (zone == 'empty') {
      final a = pressDay.floor();
      final b = releaseDay.floor();
      expected = 'created ${row.id} ${min(a, b)}..${max(a, b)}';
    } else {
      final days = (releaseDay - pressDay).round();
      final start = row.start!;
      final end = row.end!;
      final (s, e) = switch (zone) {
        'start' => (min(start + days, end), end),
        'end' => (start, max(end + days, start)),
        _ => (start + days, end + days),
      };
      expected = s == start && e == end ? null : 'changed ${row.id} $s..$e';
    }
    expect(
      fuzz.reports,
      [?expected],
      reason:
          'drag $zone of $row from ${pressDay.toStringAsFixed(2)} to '
          '${releaseDay.toStringAsFixed(2)}; ${fuzz.reason}',
    );
  }

  /// A live change of a row other than [not], from the app.
  void liveChange({int? not}) {
    final others = [
      for (final r in rows)
        if (r.id != not) r,
    ];
    if (others.isEmpty) return;
    final row = others[random.nextInt(others.length)];
    final i = rows.indexOf(row);
    final _Row changed;
    switch (random.nextInt(4)) {
      case 0:
        changed = _Row(row.id, null, null);
      case 1:
        // Far out: a range that fits the bars grows.
        final start = _jan1 + (random.nextBool() ? -200 : 500);
        changed = _Row(row.id, start, start + 10);
      default:
        final start = fuzz.day();
        changed = _Row(row.id, start, start + random.nextInt(20));
    }
    rows[i] = changed;
    fuzz.log.add('live $changed');
    fitRows();
    version.value++;
  }

  for (var step = 0; step < steps; step++) {
    final op = random.nextInt(16);
    switch (op) {
      case 0:
        final zoom = MzTimeZoom.values[random.nextInt(5)];
        fuzz.log.add('zoom ${zoom.name}');
        final day = dayAt((bodyLeft() + bodyRight()) / 2);
        timeline.zoom = zoom;
        await tester.pump();
        if (!atEnd()) {
          expect(
            dayAt((bodyLeft() + bodyRight()) / 2),
            closeTo(day, 0.05),
            reason: 'zoom moved the middle day; ${fuzz.reason}',
          );
        }
      case 1:
        final factor = [0.5, 0.8, 1.25, 2.0, 3.0][random.nextInt(5)];
        final anchor = random.nextDouble();
        fuzz.log.add('zoomBy $factor at ${anchor.toStringAsFixed(2)}');
        final x = bodyLeft() + (bodyRight() - bodyLeft()) * anchor;
        final day = dayAt(x);
        timeline.zoomBy(factor, anchor: anchor);
        await tester.pump();
        if (!atEnd()) {
          expect(
            dayAt(x),
            closeTo(day, 0.05),
            reason: 'zoomBy moved the anchor day; ${fuzz.reason}',
          );
        }
      case 2:
        // The Ctrl wheel (a pinch signal) over the timeline.
        final x = bodyLeft() + 5 + random.nextDouble() * 680;
        final scale = random.nextBool() ? 1.6 : 0.6;
        fuzz.log.add('pinch $scale at ${x.round()}');
        final day = dayAt(x);
        tester.binding.handlePointerEvent(
          PointerScaleEvent(position: Offset(x, 150), scale: scale),
        );
        await tester.pump();
        if (!atEnd()) {
          expect(
            dayAt(x),
            closeTo(day, 0.05),
            reason: 'pinch moved the day under it; ${fuzz.reason}',
          );
        }
      case 3:
        final day = _jan1 - 30 + random.nextInt(420);
        fuzz.log.add('scrollToDay $day');
        await timeline.scrollToDay(day);
        await tester.pump();
        if (!atEnd()) {
          expect(
            mzDayOf(timeline.centerDate!),
            day,
            reason: 'scrollToDay; ${fuzz.reason}',
          );
        }
      case 4:
        final pages = random.nextBool() ? 1 : -1;
        fuzz.log.add('page $pages');
        final before = visibleDay();
        final viewport = timeline.bodyEnd - timeline.bodyStart;
        await timeline.page(pages, duration: null);
        await tester.pump();
        if (!atEnd()) {
          expect(
            visibleDay(),
            closeTo(before + pages * viewport * 0.8 / timeline.dayExtent, 0.01),
            reason: 'page; ${fuzz.reason}',
          );
        }
      case 5:
        final pixels = random.nextInt(600) - 300.0;
        fuzz.log.add('scrollBy $pixels');
        final before = visibleDay();
        final moved = timeline.scrollBy(pixels);
        await tester.pump();
        expect(
          visibleDay(),
          closeTo(before + moved / timeline.dayExtent, 0.01),
          reason: 'scrollBy; ${fuzz.reason}',
        );
      case 6 || 7 || 8 || 9:
        // A drag of a bar on screen, by its middle or an end.
        final candidates = [
          for (final (i, row) in rows.indexed)
            if (row.start != null &&
                xOf(row.start!) > bodyLeft() + 50 &&
                xOf(row.end! + 1) < bodyRight() - 50 &&
                xOf(row.end! + 1) - xOf(row.start!) > 30)
              i,
        ];
        if (candidates.isEmpty) break;
        final i = candidates[random.nextInt(candidates.length)];
        final row = rows[i];
        final zone = const ['body', 'start', 'end'][random.nextInt(3)];
        final from = switch (zone) {
          'start' => xOf(row.start!) + 1,
          'end' => xOf(row.end! + 1) - 1,
          _ => (xOf(row.start!) + xOf(row.end! + 1)) / 2,
        };
        final to = (from + random.nextInt(400) - 200.0).clamp(
          bodyLeft() + 45,
          bodyRight() - 45,
        );
        final how = random.nextInt(8);
        final edge = how == 1;
        final cancel = how == 2;
        Future<void> Function()? during;
        if (how == 3 || how == 4) {
          during = () async {
            liveChange(not: row.id);
            await tester.pump();
          };
        } else if (how == 5) {
          during = () async {
            final flip = direction.value == TextDirection.ltr
                ? TextDirection.rtl
                : TextDirection.ltr;
            fuzz.log.add('(direction ${flip.name})');
            direction.value = flip;
            await tester.pump();
          };
        } else if (how == 6) {
          during = () async {
            final today = fuzz.day() + (random.nextBool() ? 0 : 400);
            fuzz.log.add('(today $today)');
            timeline.today = mzDateOfDay(today);
            await tester.pump();
          };
        }
        fuzz.log.add(
          'drag $zone of $row ${from.round()}->${to.round()}'
          '${edge ? ' edge' : ''}${cancel ? ' cancel' : ''}'
          '${during != null ? ' with change' : ''}',
        );
        if (how == 5) {
          // The direction flips the screen under the pointer: the pointer
          // stays, the dates under it move; release where the pressed day
          // is now.
          final y = _y(i);
          final pressDay = dayAt(from);
          final gesture = await tester.startGesture(
            Offset(from, y),
            kind: PointerDeviceKind.mouse,
          );
          await gesture.moveBy(const Offset(4, 0));
          await tester.pump();
          await during!();
          final x = xOf(pressDay);
          final shift = random.nextInt(5) - 2;
          final release = x + shift * timeline.dayExtent;
          if (release < bodyLeft() + 45 || release > bodyRight() - 45) {
            fuzz.log.add('(off screen)');
            await gesture.cancel();
            await gesture.removePointer();
            await tester.pump(const Duration(milliseconds: 400));
            fuzz.reports.clear();
            break;
          }
          await gesture.moveTo(Offset(release, y));
          await tester.pump();
          await gesture.up();
          await tester.pump();
          await gesture.removePointer();
          await tester.pump(const Duration(milliseconds: 400));
          final start = row.start!;
          final end = row.end!;
          final (s, e) = switch (zone) {
            'start' => (min(start + shift, end), end),
            'end' => (start, max(end + shift, start)),
            _ => (start + shift, end + shift),
          };
          expect(fuzz.reports, [
            if (s != start || e != end) 'changed ${row.id} $s..$e',
          ], reason: 'drag over a direction switch; ${fuzz.reason}');
        } else {
          await drag(
            i,
            zone,
            from,
            to,
            during: during,
            edge: edge,
            cancel: cancel,
          );
        }
        await apply();
      case 10:
        // A new bar drawn across an empty row.
        final empty = [
          for (final (i, row) in rows.indexed)
            if (row.start == null) i,
        ];
        if (empty.isEmpty) break;
        final i = empty[random.nextInt(empty.length)];
        final from = bodyLeft() + 50 + random.nextDouble() * 600;
        final to = (from + random.nextInt(300) - 150.0).clamp(
          bodyLeft() + 45,
          bodyRight() - 45,
        );
        if ((to - from).abs() < 8) break;
        fuzz.log.add('draw in ${rows[i]} ${from.round()}->${to.round()}');
        await drag(i, 'empty', from, to);
        await apply();
      case 11:
        // A click in an empty row.
        final empty = [
          for (final (i, row) in rows.indexed)
            if (row.start == null) i,
        ];
        if (empty.isEmpty) break;
        final i = empty[random.nextInt(empty.length)];
        final x = bodyLeft() + 50 + random.nextDouble() * 600;
        final day = dayAt(x).floor();
        fuzz.log.add('click in ${rows[i]} at ${x.round()}');
        await tester.tapAt(Offset(x, _y(i)), kind: PointerDeviceKind.mouse);
        await tester.pump(const Duration(milliseconds: 400));
        expect(fuzz.reports, [
          'created ${rows[i].id} $day..${day + 6}',
        ], reason: 'click; ${fuzz.reason}');
        await apply();
      case 12:
        await keepsDates('a live change', () async => liveChange());
      case 13:
        final flip = direction.value == TextDirection.ltr
            ? TextDirection.rtl
            : TextDirection.ltr;
        fuzz.log.add('direction ${flip.name}');
        await keepsDates('a direction switch', () async {
          direction.value = flip;
        });
      case 14:
        final today = fuzz.day() + (random.nextBool() ? 0 : 400);
        fuzz.log.add('today $today');
        await keepsDates('today', () async {
          timeline.today = mzDateOfDay(today);
        });
      case 15:
        if (random.nextBool()) {
          fuzz.log.add('fit range');
          await keepsDates('setRange', () async {
            timeline.setRange(null, null);
            fitRows();
          });
        } else {
          final start = _jan1 - random.nextInt(200);
          final end = _jan1 + 200 + random.nextInt(300);
          fuzz.log.add('range $start..$end');
          await keepsDates('setRange', () async {
            timeline.setRange(mzDateOfDay(start), mzDateOfDay(end));
          });
        }
    }
    await tester.pump();
    expect(tester.takeException(), isNull, reason: fuzz.reason);
    expect(fuzz.reports, isEmpty, reason: 'unexpected ${fuzz.reason}');
    _check(tester, timeline, rows, fuzz, xOf);
  }
  if (const bool.fromEnvironment('FUZZ_LOG')) debugPrint(fuzz.reason);
}

void _check(
  WidgetTester tester,
  MzTimelineController timeline,
  List<_Row> rows,
  _Fuzz fuzz,
  double Function(num day) xOf,
) {
  final visible = timeline.visibleExtent!;
  expect(visible.start, greaterThanOrEqualTo(-0.5), reason: fuzz.reason);
  expect(
    visible.end,
    lessThanOrEqualTo(timeline.contentWidth + 0.5),
    reason: fuzz.reason,
  );
  // Each mounted row's bar is where its dates are.
  final cells = {
    for (final cell
        in tester.allRenderObjects.whereType<RenderMzTimelineRowCell>())
      if (cell.attached) cell.cell.rowKey: cell,
  };
  for (final row in rows) {
    final cell = cells[row.id];
    final local = cell?.barRect;
    final rect = local == null
        ? null
        : MatrixUtils.transformRect(cell!.getTransformTo(null), local);
    if (row.start == null) {
      expect(rect, isNull, reason: 'bar of $row; ${fuzz.reason}');
      continue;
    }
    if (rect == null) continue;
    expect(
      rect.left,
      closeTo(xOf(row.start!), 0.5),
      reason: 'bar of $row starts at ${rect.left}; ${fuzz.reason}',
    );
    expect(
      rect.right,
      closeTo(xOf(row.end! + 1), 0.5),
      reason: 'bar of $row ends at ${rect.right}; ${fuzz.reason}',
    );
  }
}

void main() {
  const steps = int.fromEnvironment('FUZZ_STEPS', defaultValue: 40);
  for (final seed in fuzzSeeds(60, first: 1)) {
    testWidgets('zooms, scrolls, drags and data changes agree (seed $seed)', (
      tester,
    ) async {
      await _run(tester, seed, steps);
    });
  }
}
