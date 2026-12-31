// Cost tests for MzTimelineLinks: O(visible) lazy routing on initial paint,
// zoom, parent rebuilds (with held dataVersion), and single-bar drag drops,
// plus accurate off-screen lazy refresh when scrolled into view.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

const _links = 5000;
const int _rows = _links + 1;

class _Host extends StatefulWidget {
  const _Host({
    required this.timeline,
    required this.asked,
    required this.read,
    this.versioned = true,
    this.vertical,
  });

  final MzTimelineController timeline;
  final Map<Object, int> asked;
  final Map<int, int> read;
  final bool versioned;
  final ScrollController? vertical;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  /// The first day of each row's bar after 1 Jan 2026.
  final List<int> starts = [for (var i = 0; i < _rows; i++) i % 20];

  final List<MzTimelineLink> links = [
    for (var i = 0; i < _links; i++) MzTimelineLink(from: i, to: i + 1),
  ];

  void update(VoidCallback change) => setState(change);

  DateTime _day(int day) => DateTime(2026, 1, 1 + day);

  @override
  Widget build(BuildContext context) => MzTimeline(
    controller: widget.timeline,
    child: Builder(
      builder: (context) => MzTable.builder(
        rowCount: _rows,
        rowKey: (i) => i,
        dataVersion: widget.versioned ? 'order-1' : null,
        itemExtent: 40,
        controller: widget.timeline,
        verticalDetails: widget.vertical == null
            ? const ScrollableDetails.vertical()
            : ScrollableDetails.vertical(controller: widget.vertical),
        foregroundBuilder: (context) => MzTimelineLinks(
          links: links,
          rowExtent: 40,
          rowOf: (key) {
            widget.asked.update(key, (n) => n + 1, ifAbsent: () => 1);
            final i = key as int;
            return (index: i, start: _day(starts[i]), end: _day(starts[i] + 4));
          },
        ),
        columns: [
          MzColumn(
            id: 'name',
            width: const MzColumnWidth.fixed(100),
            pin: MzColumnPin.leading,
            text: (i) => 'Row $i',
          ),
          MzTimeline.column(
            controller: MzTimeline.of(context),
            barOf: (i) {
              widget.read.update(i, (n) => n + 1, ifAbsent: () => 1);
              return MzTimelineBar(
                start: _day(starts[i]),
                end: _day(starts[i] + 4),
              );
            },
          ),
        ],
      ),
    ),
  );
}

int _routesOf(WidgetTester tester) =>
    tester
            .renderObject(find.byType(MzTimelineLinks))
            .toDiagnosticsNode()
            .getProperties()
            .firstWhere((p) => p.name == 'routes')
            .value!
        as int;

void main() {
  testWidgets(
    'initial paint, zoom, and single-bar rebuild route only O(visible) links '
    'with 5,000 links',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      final vertical = ScrollController();
      addTearDown(vertical.dispose);
      final asked = <Object, int>{};
      final read = <int, int>{};
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 300,
              child: _Host(
                timeline: timeline,
                asked: asked,
                read: read,
                vertical: vertical,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final host = tester.state<_HostState>(find.byType(_Host));

      // Initial paint only routes visible-bucket links, not all 5,000.
      final initialRoutes = _routesOf(tester);
      expect(initialRoutes, greaterThan(0));
      expect(
        initialRoutes,
        lessThan(60),
        reason: 'initial paint must route O(visible), not O(all links)',
      );
      expect(
        read.length,
        lessThan(60),
        reason: 'barOf is only read for visible rows, not 5,000',
      );

      // Zooming with 5,000 links routes ONLY O(visible) and reads 0 rows/bars
      // via cached day coordinates when no rebuild occurred, or O(visible)
      // when MzTimeline.of triggers a rebuild.
      asked.clear();
      read.clear();
      final beforeZoom = _routesOf(tester);
      timeline.zoomBy(1.15);
      await tester.pump();
      final zoomDelta = _routesOf(tester) - beforeZoom;
      expect(zoomDelta, greaterThan(0));
      expect(
        zoomDelta,
        lessThan(60),
        reason: 'zoom must re-route O(visible), not 5,000 links',
      );
      expect(asked.length, lessThan(60));
      expect(read.length, lessThan(60));

      // No-op parent rebuild with held dataVersion: O(visible) reads and 0
      // routes!
      asked.clear();
      read.clear();
      final beforeRebuild = _routesOf(tester);
      host.update(() {});
      await tester.pump();
      expect(asked.length, lessThan(60));
      expect(asked.values.where((n) => n > 1), isEmpty);
      expect(read.length, lessThan(60));
      expect(
        _routesOf(tester),
        beforeRebuild,
        reason: 'no bar moved: zero routes',
      );

      // Single visible bar edit (simulating bar-drag drop commit): only its
      // two incident links re-route, and off-screen rows are not read.
      asked.clear();
      read.clear();
      host.update(() => host.starts[2] += 2);
      await tester.pump();
      expect(asked.length, lessThan(60));
      expect(read.length, lessThan(60));
      expect(
        _routesOf(tester) - beforeRebuild,
        2,
        reason: 'only row 2 incident links re-route',
      );

      // Off-screen bar edit (row 3000): 0 routes until scrolled into view.
      final beforeOffscreen = _routesOf(tester);
      host.update(() => host.starts[3000] += 3);
      await tester.pump();
      expect(_routesOf(tester), beforeOffscreen);

      // Scrolling to row 3000 lazily routes only that visible window.
      vertical.jumpTo(3000 * 40.0);
      await tester.pump();
      final afterScroll = _routesOf(tester) - beforeOffscreen;
      expect(afterScroll, greaterThan(0));
      expect(afterScroll, lessThan(60));
    },
  );

  testWidgets(
    'unversioned parent rebuild still avoids routing unchanged or off-screen '
    'links',
    (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      final asked = <Object, int>{};
      final read = <int, int>{};
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 300,
              child: _Host(
                timeline: timeline,
                asked: asked,
                read: read,
                versioned: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final host = tester.state<_HostState>(find.byType(_Host));
      final before = _routesOf(tester);
      expect(before, lessThan(60));

      asked.clear();
      read.clear();
      host.update(() {});
      await tester.pump();
      // barOf is still only called for visible rows, and 0 lines re-route.
      expect(read.length, lessThan(60));
      expect(_routesOf(tester), before);

      // Moving a visible bar routes only its two lines.
      host.update(() => host.starts[1] += 2);
      await tester.pump();
      expect(_routesOf(tester), before + 2);
    },
  );
}
