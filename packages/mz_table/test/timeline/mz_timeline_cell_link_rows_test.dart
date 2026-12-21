// Audit 8, A8C-7 (ruling R2): a dependency started by keyboard (Alt+L, a
// screen reader's action) is the table's screen state, under the one draft
// rule: its start goes as its row leaves the rows (the row's key gone, or,
// without keys, its index past the row count: an unkeyed row is its index,
// as `ListView` keeps state by index), so finishing on another bar never
// reports a link from a keyed task that went. The app's controller (the
// timeline's, which is the table's) does not keep it: no app reads it.
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

class _Host extends StatefulWidget {
  const _Host({required this.log, required this.keyed, this.controller});

  final List<String> log;
  final bool keyed;
  final MzTimelineController? controller;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  List<int> ids = [0, 1, 2];

  void update(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 800,
        height: 300,
        child: MzTimeline(
          controller: widget.controller,
          start: widget.controller == null ? DateTime(2026) : null,
          end: widget.controller == null ? DateTime(2026, 3, 31) : null,
          today: widget.controller == null ? DateTime(2026) : null,
          initialDate: widget.controller == null ? DateTime(2026) : null,
          child: Builder(
            builder: (context) => MzTable.builder(
              rowCount: ids.length,
              rowKey: widget.keyed ? (i) => ids[i] : null,
              itemExtent: 40,
              // The app's controller, or none: then the one MzTimeline
              // made (MzDefaultTableController).
              controller: widget.controller,
              columns: [
                MzColumn(
                  id: 'name',
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => 'Row ${ids[i]}',
                ),
                MzTimeline.column(
                  controller: MzTimeline.of(context),
                  barOf: (i) => MzTimelineBar(
                    start: DateTime(2026, 1, 5),
                    end: DateTime(2026, 1, 11),
                    label: 'B${ids[i]}',
                  ),
                  editing: MzTimelineEditing(
                    onChanged: (_) {},
                    onLinkCreated: (link) =>
                        widget.log.add('link ${link.from} ${link.to}'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

List<String> _labels(FinderBase<SemanticsNode> finder) => [
  for (final id
      in finder.evaluate().single.getSemanticsData().customSemanticsActionIds ??
          const <int>[])
    CustomSemanticsAction.getAction(id)!.label!,
];

void _perform(FinderBase<SemanticsNode> finder, String label) {
  final node = finder.evaluate().single;
  node.owner!.performAction(
    node.id,
    SemanticsAction.customAction,
    node.getSemanticsData().customSemanticsActionIds!.singleWhere(
      (id) => CustomSemanticsAction.getAction(id)!.label == label,
    ),
  );
}

FinderBase<SemanticsNode> _bar(int id) =>
    find.semantics.byLabel(RegExp('^B$id\\b'));

void main() {
  for (final own in [true, false]) {
    final whose = own
        ? "the timeline's own controller"
        : "the app's controller";
    testWidgets('$whose: a link started on a row that goes is dropped', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final c = own
          ? null
          : MzTimelineController(
              start: DateTime(2026),
              end: DateTime(2026, 3, 31),
              today: DateTime(2026),
              initialDate: DateTime(2026),
            );
      if (c != null) addTearDown(c.dispose);
      final log = <String>[];
      await tester.pumpWidget(_Host(log: log, keyed: true, controller: c));
      final host = tester.state<_HostState>(find.byType(_Host));
      _perform(_bar(0), 'Start dependency');
      await tester.pump();
      expect(_labels(_bar(2)).last, 'Depend on B0');
      host.update(() => host.ids = [1, 2]);
      await tester.pump();
      expect(_labels(_bar(2)).last, 'Start dependency');
      _perform(_bar(2), 'Start dependency');
      await tester.pump();
      expect(log, isEmpty, reason: 'no link from the row that went');
      semantics.dispose();
    });
  }

  testWidgets('a link started on a row that stays survives other row '
      'changes', (tester) async {
    final semantics = tester.ensureSemantics();
    final log = <String>[];
    await tester.pumpWidget(_Host(log: log, keyed: true));
    final host = tester.state<_HostState>(find.byType(_Host));
    _perform(_bar(0), 'Start dependency');
    await tester.pump();
    host.update(() => host.ids = [3, 0, 1, 2]);
    await tester.pump();
    _perform(_bar(2), 'Depend on B0');
    await tester.pump();
    expect(log, ['link 0 2']);
    semantics.dispose();
  });

  // Audit 9 M9-8 (rule A9-2): the start's row is looked for again on
  // every build, so a same-count change that replaces its task while the
  // row is off screen (no row on screen sees a moved key, the rows stamp
  // holds) drops it too.
  testWidgets('a link started on a row replaced off screen is dropped', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final log = <String>[];
    await tester.pumpWidget(_Host(log: log, keyed: true));
    final host = tester.state<_HostState>(find.byType(_Host));
    host.update(() => host.ids = [for (var i = 0; i < 60; i++) i]);
    await tester.pump();
    _perform(_bar(0), 'Start dependency');
    await tester.pump();
    await tester.dragFrom(const Offset(400, 200), const Offset(0, -1600));
    await tester.pumpAndSettle();
    expect(_bar(0).evaluate(), isEmpty, reason: 'row 0 is off screen');
    final shown = int.parse(
      RegExp(r'^B(\d+)')
          .firstMatch(
            find.semantics.byLabel(RegExp(r'^B\d+')).evaluate().last.label,
          )!
          .group(1)!,
    );
    expect(_labels(_bar(shown)).last, 'Depend on B0');
    host.update(() => host.ids = [99, ...host.ids.skip(1)]);
    await tester.pump();
    expect(_labels(_bar(shown)).last, 'Start dependency');
    semantics.dispose();
  });

  // Ruling 5 on ix1: an unkeyed row is its index. The start stays at its
  // index as a row comes in above (a link from index 2; its label is the
  // one the start read), and goes once the index is past the row count.
  testWidgets('without row keys a link start stays at its index, and goes '
      'past the row count', (tester) async {
    final semantics = tester.ensureSemantics();
    final log = <String>[];
    await tester.pumpWidget(_Host(log: log, keyed: false));
    final host = tester.state<_HostState>(find.byType(_Host));
    _perform(_bar(2), 'Start dependency');
    await tester.pump();
    // A row comes in above: index 2 is now task 1, task 0 is at index 1.
    host.update(() => host.ids = [9, 0, 1, 2]);
    await tester.pump();
    _perform(_bar(0), 'Depend on B2');
    await tester.pump();
    expect(log, ['link 2 1']);
    _perform(_bar(2), 'Start dependency');
    await tester.pump();
    // Two rows left: index 3 is past the row count.
    host.update(() => host.ids = [9, 0]);
    await tester.pump();
    expect(_labels(_bar(0)).last, 'Start dependency');
    _perform(_bar(0), 'Start dependency');
    await tester.pump();
    expect(log, ['link 2 1'], reason: 'no link from the index that went');
    semantics.dispose();
  });
}
