// A timeline's range is read where it is used: a range given to the
// widget shows as the table builds, and a range code sets shows the same;
// in the box and the sliver form. Moved from mz_table's
// mz_table_configure_test (ported there from the legacy
// test/legacy/core/mz_table_controller_configure_test.dart): the range is
// `MzTimeline`'s (`start`, `end`), legacy's column settings; code sets it
// with `MzTimelineController.setRange`.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/table_harness.dart';

const _rowCount = 3;
const _width = 400.0;

MzColumn _name() => MzColumn(
  id: 'name',
  title: 'Name',
  width: const MzColumnWidth.fixed(120),
  text: (i) => 'row $i',
);

Widget _app(Widget child) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: _width, height: 300, child: child),
    ),
  ),
);

Widget _table({
  required bool sliver,
  required MzTableController? controller,
  required List<MzColumnNode> columns,
}) => sliver
    ? CustomScrollView(
        slivers: [
          MzSliverTable.builder(
            controller: controller,
            rowCount: _rowCount,
            rowKey: (i) => i,
            columns: columns,
          ),
        ],
      )
    : MzTable.builder(
        controller: controller,
        rowCount: _rowCount,
        rowKey: (i) => i,
        columns: columns,
      );

void main() {
  for (final sliver in [false, true]) {
    final form = sliver ? 'MzSliverTable' : 'MzTable';
    testWidgets('$form: a timeline range given to the timeline and one code '
        'sets show alike', (tester) async {
      Future<MzTimelineController> pumpTimeline({
        DateTime? start,
        DateTime? end,
      }) async {
        late MzTimelineController timeline;
        await tester.pumpWidget(
          _app(
            MzTimeline(
              start: start,
              end: end,
              today: DateTime(2026, 2),
              initialDate: DateTime(2026),
              child: Builder(
                builder: (context) {
                  timeline = MzTimeline.of(context);
                  return _table(
                    sliver: sliver,
                    // None: the one MzTimeline made is the table's own.
                    controller: null,
                    columns: [
                      _name(),
                      MzTimeline.column(
                        controller: timeline,
                        barOf: (i) => MzTimelineBar(
                          start: DateTime(2026, 1, 1 + i),
                          end: DateTime(2026, 1, 3 + i),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        return timeline;
      }

      final byWidget = await pumpTimeline(
        start: DateTime(2025, 6),
        end: DateTime(2026, 6),
      );
      final given = (
        byWidget.startDay,
        byWidget.endDay,
        byWidget.contentWidth,
        planOf(tester).solve(_width).widthById[MzTimeline.columnId],
      );
      // A new table and timeline, whose range code sets.
      await tester.pumpWidget(const SizedBox());
      final byCode = await pumpTimeline(
        start: DateTime(2026),
        end: DateTime(2026, 3, 31),
      );
      var told = 0;
      void count() => told++;
      byCode.addListener(count);
      addTearDown(() => byCode.removeListener(count));
      byCode.setRange(DateTime(2025, 6), DateTime(2026, 6));
      expect(told, 1);
      await tester.pump();
      expect((
        byCode.startDay,
        byCode.endDay,
        byCode.contentWidth,
        planOf(tester).solve(_width).widthById[MzTimeline.columnId],
      ), given);
      expect(tester.takeException(), isNull);
    });
  }
}
