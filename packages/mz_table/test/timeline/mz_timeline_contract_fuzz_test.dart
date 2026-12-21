// The timeline's differential fuzz test for the contract's keyed pointers
// and its "no did-it-change signal" bar (rulings A9-6, A10-1, A10-3; audit
// 10's H10-2 and H10-3 as a profile, M10-5): a model app holds five tasks
// with keys and dates and three dependencies between them, and drives an
// `MzTable.builder` with a timeline column and `MzTimelineLinks`. Half the
// seeds pass a `dataVersion` the app moves only when the order changes
// (as `MzTableDelegate.dataVersion` allows), half pass none.
//
// Each seed runs random steps: the app sorts its tasks, moves a task's
// dates, rebuilds with nothing changed; the user taps a task's name (the
// cursor goes on it) and moves the cursor's bar a day with Alt+Right or
// Alt+Left, which the app applies by the reported key.
//
// After every step:
//
//  * a key step reports the cursor's task (by key) at the row it is at
//    now, with that task's dates a day on (H10-2);
//  * every dependency line leaves its first bar's end where the model's
//    dates put it, at the row the task is at now (H10-3);
//  * nothing throws.
//
// FUZZ_SEED=<seed> runs one seed, FUZZ_SEEDS=<n> more
// (mz_table/test/support/fuzz_seeds.dart).

import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/fuzz_seeds.dart';

const _steps = 16;
const _rowExtent = 40.0;
final _jan1 = mzDayOf(DateTime(2026));

class _Task {
  const _Task(this.id, this.start, this.end);

  final String id;

  /// The bar's first and last days after 1 Jan 2026.
  final int start;
  final int end;

  _Task moved(int days) => _Task(id, start + days, end + days);

  @override
  String toString() => '$id:$start..$end';
}

class _App extends StatefulWidget {
  const _App({
    required this.timeline,
    required this.versioned,
    required this.tasks,
    required this.links,
    required this.log,
  });

  final MzTimelineController timeline;
  final bool versioned;
  final List<_Task> tasks;
  final List<MzTimelineLink> links;
  final List<String> log;

  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> {
  late List<_Task> tasks = widget.tasks;
  int order = 0;

  void update(VoidCallback change) => setState(change);

  int indexOf(Object key) => tasks.indexWhere((t) => t.id == key);

  @override
  Widget build(BuildContext context) => MzTimeline(
    controller: widget.timeline,
    child: Builder(
      builder: (context) => MzTable.builder(
        rowCount: tasks.length,
        rowKey: (i) => tasks[i].id,
        dataVersion: widget.versioned ? 'order-$order' : null,
        itemExtent: _rowExtent,
        controller: widget.timeline,
        navigation: const MzTableNavigation.rows(),
        foregroundBuilder: (context) => MzTimelineLinks(
          links: widget.links,
          rowExtent: _rowExtent,
          rowOf: (key) => switch (indexOf(key)) {
            -1 => null,
            final i => (
              index: i,
              start: mzDateOfDay(_jan1 + tasks[i].start),
              end: mzDateOfDay(_jan1 + tasks[i].end),
            ),
          },
          onLinkTap: (_, _) {},
        ),
        columns: [
          MzColumn(
            id: 'name',
            width: const MzColumnWidth.fixed(100),
            pin: MzColumnPin.leading,
            text: (i) => tasks[i].id,
          ),
          MzTimeline.column(
            controller: MzTimeline.of(context),
            barOf: (i) => MzTimelineBar(
              start: mzDateOfDay(_jan1 + tasks[i].start),
              end: mzDateOfDay(_jan1 + tasks[i].end),
              label: tasks[i].id,
            ),
            editing: MzTimelineEditing(
              onChanged: (change) {
                final key = change.cell.rowKey;
                widget.log.add(
                  '${change.cell.rowKey} row ${change.cell.row} '
                  '${mzDayOf(change.start) - _jan1}..'
                  '${mzDayOf(change.end) - _jan1}',
                );
                // Applied by key, as an app with keys does.
                setState(() {
                  tasks = [
                    for (final t in tasks)
                      if (t.id == key)
                        _Task(
                          t.id,
                          mzDayOf(change.start) - _jan1,
                          mzDayOf(change.end) - _jan1,
                        )
                      else
                        t,
                  ];
                });
              },
            ),
          ),
        ],
      ),
    ),
  );
}

void main() {
  bool onLine(WidgetTester tester, Offset position) {
    final result = HitTestResult();
    tester.binding.hitTestInView(result, position, tester.view.viewId);
    final links = tester.renderObject(find.byType(MzTimelineLinks));
    return result.path.any((entry) => entry.target == links);
  }

  for (final seed in fuzzSeeds(40, first: 1)) {
    testWidgets('seed $seed', (tester) async {
      final random = Random(seed);
      final versioned = seed.isEven;
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      var model = [
        for (var i = 0; i < 5; i++)
          () {
            final start = 2 + random.nextInt(12);
            return _Task('T$i', start, start + random.nextInt(4));
          }(),
      ];
      final links = <MzTimelineLink>[];
      while (links.length < 3) {
        final from = 'T${random.nextInt(5)}';
        final to = 'T${random.nextInt(5)}';
        final link = MzTimelineLink(from: from, to: to);
        if (from != to && !links.contains(link)) links.add(link);
      }
      final log = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 300,
              child: _App(
                timeline: timeline,
                versioned: versioned,
                tasks: model,
                links: links,
                log: log,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final app = tester.state<_AppState>(find.byType(_App));
      final done = <String>['versioned: $versioned', 'links: $links'];
      String? cursor;
      final expected = <String>[];

      for (var step = 0; step < _steps; step++) {
        switch (random.nextInt(5)) {
          case 0:
            model = [...model]..shuffle(random);
            done.add('sort $model');
            app.update(() {
              app.tasks = model;
              app.order++;
            });
          case 1:
            final i = random.nextInt(model.length);
            final t = model[i];
            final days = (random.nextInt(7) - 3).clamp(1 - t.start, 18 - t.end);
            model = [...model]..[i] = t.moved(days);
            done.add('move ${t.id} by $days');
            app.update(() => app.tasks = model);
          case 2:
            final row = random.nextInt(model.length);
            cursor = model[row].id;
            done.add('tap $cursor');
            await tester.tapAt(Offset(50, 92 + _rowExtent * row));
          case 3:
            final i = model.indexWhere((t) => t.id == cursor);
            var days = random.nextBool() ? 1 : -1;
            // The bars stay between 1 and 18 Jan days, on screen.
            if (i >= 0 &&
                (model[i].start + days < 1 || model[i].end + days > 18)) {
              days = -days;
            }
            done.add('alt ${days > 0 ? 'right' : 'left'}');
            if (i >= 0) {
              final t = model[i].moved(days);
              expected.add('${t.id} row $i ${t.start}..${t.end}');
              model = [...model]..[i] = t;
            }
            await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
            await tester.sendKeyEvent(
              days > 0
                  ? LogicalKeyboardKey.arrowRight
                  : LogicalKeyboardKey.arrowLeft,
            );
            await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
          default:
            done.add('rebuild');
            app.update(() {});
        }
        await tester.pump();
        await tester.pump(kDoubleTapTimeout);
        final reason = 'seed $seed: ${done.join(', ')}';
        expect(log, expected, reason: reason);
        expect(app.tasks.toString(), model.toString(), reason: reason);
        for (final link in links) {
          final a = model.indexWhere((t) => t.id == link.from);
          final b = model.indexWhere((t) => t.id == link.to);
          // The line leaves the first bar's end and turns 8 pixels on,
          // toward the second bar's row.
          final x = 100 + (model[a].end + 1) * 28.0 + 8;
          final y = 92 + _rowExtent * a + (b > a ? 15 : -15);
          expect(onLine(tester, Offset(x, y)), isTrue, reason: '$link $reason');
        }
      }
    });
  }
}
