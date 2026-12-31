// The 1:1 port of test/legacy/timeline/mz_timeline_bar_test.dart (the values are the same
// in the new tree, lib/src/timeline/).

// MzTimelineBar and MzTimelineLane, the data a timeline draws, as values:
// copyWith and equality, a milestone, spans and lanes.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/timeline.dart';

import '../support/value_semantics.dart';

const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);

void main() {
  group('MzTimelineBar', () {
    final bar = MzTimelineBar(
      start: DateTime(2026, 3),
      end: DateTime(2026, 3, 5),
      label: 'Build',
      color: _blue,
      progress: 0.5,
      baselineStart: DateTime(2026, 3),
      baselineEnd: DateTime(2026, 3, 4),
    );

    test('copyWith replaces one field and compares by value', () {
      expectValueSemantics(
        bar,
        bar.copyWith(),
        changed: {
          'start': bar.copyWith(start: DateTime(2026, 3, 2)),
          'end': bar.copyWith(end: DateTime(2026, 3, 6)),
          'label': bar.copyWith(label: 'Test'),
          'color': bar.copyWith(color: _red),
          'progress': bar.copyWith(progress: 0.75),
          'milestone': bar.copyWith(milestone: true),
          'striped': bar.copyWith(striped: true),
          'baselineStart': bar.copyWith(baselineStart: DateTime(2026, 2)),
          'baselineEnd': bar.copyWith(baselineEnd: DateTime(2026, 3, 5)),
        },
      );
    });

    test('a milestone is one day without progress or baseline', () {
      final milestone = MzTimelineBar.milestone(
        DateTime(2026, 4, 2),
        label: 'Ship',
      );
      expect(milestone.milestone, isTrue);
      expect(milestone.start, milestone.end);
      expect(milestone.progress, isNull);
      expect(milestone.baselineStart, isNull);
      expect(
        milestone,
        MzTimelineBar(
          start: DateTime(2026, 4, 2),
          end: DateTime(2026, 4, 2),
          label: 'Ship',
          milestone: true,
        ),
      );
      expect(
        milestone.toDiagnosticsNode().toStringDeep(),
        contains('milestone'),
      );
    });

    test('baselineEnd before baselineStart asserts; same day succeeds', () {
      expect(
        () => MzTimelineBar(
          start: DateTime(2026, 3),
          end: DateTime(2026, 3, 5),
          baselineStart: DateTime(2026, 3, 4),
          baselineEnd: DateTime(2026, 3, 2),
        ),
        throwsAssertionError,
      );
      final sameDay = MzTimelineBar(
        start: DateTime(2026, 3),
        end: DateTime(2026, 3, 5),
        baselineStart: DateTime(2026, 3, 4, 18),
        baselineEnd: DateTime(2026, 3, 4, 9),
      );
      expect(sameDay.baselineStart, DateTime(2026, 3, 4, 18));
    });
  });

  group('MzTimelineLane', () {
    MzTimelineSpan span(String label, {Color? color}) => MzTimelineSpan(
      start: DateTime(2026, 5),
      end: DateTime(2026, 5, 3),
      label: label,
      color: color,
    );

    test('spans and lanes compare by value', () {
      expectValueSemantics(
        span('Sprint'),
        span('Sprint'),
        changed: {
          'label': span('Review'),
          'color': span('Sprint', color: _red),
          'start': MzTimelineSpan(
            start: DateTime(2026, 5, 2),
            end: DateTime(2026, 5, 3),
            label: 'Sprint',
          ),
        },
      );
      expectValueSemantics(
        MzTimelineLane(label: 'Team', spans: [span('a'), span('b')]),
        MzTimelineLane(label: 'Team', spans: [span('a'), span('b')]),
        changed: {
          'label': MzTimelineLane(label: 'Ops', spans: [span('a'), span('b')]),
          'spans': MzTimelineLane(label: 'Team', spans: [span('a')]),
          'span order': MzTimelineLane(
            label: 'Team',
            spans: [span('b'), span('a')],
          ),
        },
      );
      expect(
        span('Sprint').toDiagnosticsNode().toStringDeep(),
        contains('Sprint'),
      );
      expect(
        MzTimelineLane(
          label: 'Team',
          spans: [span('a')],
        ).toDiagnosticsNode().toStringDeep(),
        contains('Team'),
      );
    });

    test('nullable-clearing copyWith and immutable lane spans', () {
      final full = MzTimelineBar(
        start: DateTime(2026, 3),
        end: DateTime(2026, 3, 5),
        label: 'Build',
        color: _blue,
        progress: 0.5,
        baselineStart: DateTime(2026, 3),
        baselineEnd: DateTime(2026, 3, 4),
      );
      final cleared = full.copyWith(
        label: null,
        color: null,
        progress: null,
        baselineStart: null,
        baselineEnd: null,
      );
      expect(cleared.label, isNull);
      expect(cleared.color, isNull);
      expect(cleared.progress, isNull);
      expect(cleared.baselineStart, isNull);
      expect(cleared.baselineEnd, isNull);

      final s = span('Sprint', color: _red);
      expect(s.copyWith(color: null).color, isNull);
      expect(s.copyWith(label: 'Renamed').label, 'Renamed');
      expect(
        () => MzTimelineSpan(
          start: DateTime(2026, 5, 5),
          end: DateTime(2026, 5),
          label: 'Bad',
        ),
        throwsAssertionError,
      );

      final mutable = [s];
      final lane = MzTimelineLane(label: 'Team', spans: mutable);
      mutable.clear();
      expect(lane.spans, hasLength(1));
      expect(() => lane.spans.add(s), throwsUnsupportedError);
      expect(lane.copyWith(label: 'Ops').label, 'Ops');
    });
  });
}
