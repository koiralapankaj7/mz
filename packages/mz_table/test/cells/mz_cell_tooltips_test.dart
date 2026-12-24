// Consolidated tests for cells/mz_cell_tooltips_test.dart.

import 'package:flutter/foundation.dart'
    show DiagnosticPropertiesBuilder, SynchronousFuture;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/perf_harness.dart';
import '../support/table_harness.dart';

// ---- core (mz_cell_tooltips_test.dart) ----
// Cell tooltips and notes of the table (MzCellTooltips: MzColumn.tooltip,
// MzColumn.overflowTooltip, MzColumn.noteOf, MzColumn.headerTooltip):
// one RawTooltip at a time, in the overlay layer at the cell under the
// mouse or pressed long, for painted and widget cells alike, without a
// widget per cell.
//
// Ported from the legacy mz_cell_tooltips_test, mz_cell_tooltips_table_test
// and mz_cell_marks_note_test: the assertions kept, the setup the index
// API. The tooltip of the cell the keyboard's cursor rests on (and "a tap
// focuses a cell without a tooltip") is the pointer's tip value, driven by
// the cursor. Not here: the validation message line
// (editing/mz_table_editing_validation_test.dart). The bubble slot (MzTableSlots, stage
// 7) is the last case.

const _ids = [1, 2, 3];
const _names = ['ab', 'a very long name', 'cd'];
const List<String?> _notes = ['Check the total', null, ''];

const _marker = Color(0xffff8800);

List<MzColumn> _columns({bool? overflowTooltip = true, bool notes = false}) => [
  MzColumn(
    id: 'painted',
    width: const MzColumnWidth.fixed(120),
    title: 'Painted',
    text: (i) => 'p${_ids[i]}',
    tooltip: (i) => _ids[i] == 3 ? null : 'tip ${_ids[i]}',
    noteOf: notes ? (i) => _notes[i] : null,
  ),
  MzColumn(
    id: 'widget',
    width: const MzColumnWidth.fixed(120),
    title: 'Widget',
    cellBuilder: (_, cell) => Text('w${_ids[cell.row]}'),
    tooltip: (i) => 'widget tip ${_ids[i]}',
  ),
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(80),
    title: 'Name',
    text: (i) => _names[i],
    overflowTooltip: overflowTooltip,
  ),
];

Widget _table({
  List<MzColumnNode>? columns,
  MzCellTooltips? tooltips = const MzCellTooltips(),
  ScrollController? horizontal,
  MzTableGestures? gestures,
  MzTableNavigation? navigation,
}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    width: 600,
    height: 300,
    child: MzTableTheme(
      data: const MzTableThemeData(
        dataRowHeight: 30,
        headerTheme: MzTableRowThemeData(height: 30),
        cellTheme: MzTableCellThemeData(noteMarkerColor: _marker),
      ),
      child: MzTable.builder(
        rowCount: _ids.length,
        rowKey: (i) => _ids[i],
        indexOfRowKey: (key) => _ids.indexOf(key as int),
        columns: columns ?? _columns(),
        itemExtent: 30,
        horizontalDetails: horizontal == null
            ? null
            : ScrollableDetails.horizontal(controller: horizontal),
        tooltips: tooltips,
        gestures: gestures,
        navigation: navigation,
      ),
    ),
  ),
);

/// The sliver form of [_table] with cell navigation.
Widget _sliverTable({MzCellTooltips? tooltips = const MzCellTooltips()}) =>
    CustomScrollView(
      slivers: [
        MzSliverTable.builder(
          rowCount: _ids.length,
          rowKey: (i) => _ids[i],
          columns: _columns(),
          itemExtent: 30,
          tooltips: tooltips,
          navigation: const MzTableNavigation.cells(),
        ),
      ],
    );

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

Future<void> _pump(
  WidgetTester tester,
  Widget table, {
  TextDirection direction = TextDirection.ltr,
}) => pumpApp(tester, table, direction: direction);

RenderMzTableRow _row(WidgetTester tester, int id) => rowsOf(
  tester,
  role: MzTableRowRole.data,
).firstWhere((row) => row.index == _ids.indexOf(id));

/// [dx] into the row of [id], at its middle.
Offset _at(WidgetTester tester, int id, double dx) {
  final row = _row(tester, id);
  return row.localToGlobal(Offset(dx, row.size.height / 2));
}

Future<TestGesture> _mouse(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  addTearDown(mouse.removePointer);
  await mouse.addPointer(location: const Offset(590, 290));
  return mouse;
}

/// Moves [pointer] to [at], and the frame that puts the tooltip anchor
/// over the cell there: the `RawTooltip` wait starts as the mouse tracker
/// enters it, after that frame, as for any `Tooltip` that appears under a
/// resting mouse.
Future<void> _hover(WidgetTester tester, TestGesture pointer, Offset at) async {
  await pointer.moveTo(at);
  await tester.pump();
}

/// A long press at [at], as `WidgetTester.longPressAt`, with the frame
/// after the finger lands: the one that puts the anchor of the pressed
/// cell's tooltip there, for the press's deadline to show it.
Future<void> _longPress(WidgetTester tester, Offset at) async {
  final finger = await tester.startGesture(at);
  await tester.pump();
  await tester.pump(kLongPressTimeout + kPressTimeout);
  await finger.up();
}

/// Hovers [at] and waits past the tooltip delay.
Future<void> _rest(WidgetTester tester, TestGesture mouse, Offset at) async {
  await _hover(tester, mouse, at);
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

class _NoteWords extends DefaultMzTableLocalizations {
  const _NoteWords();

  @override
  String cellNote(String note) => 'Notiz: $note';
}

class _NoteWordsDelegate extends LocalizationsDelegate<MzTableLocalizations> {
  const _NoteWordsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture(const _NoteWords());

  @override
  bool shouldReload(_NoteWordsDelegate old) => false;
}

// ---- rowsMove (mz_cell_tooltips_rows_move_test.dart) ----
// A shown cell tooltip holds its cell by row key and column id only (final
// audit T-C2, contract A7): what it says (the column's tooltip, a note, the
// screen reader's tooltip) is read again on every table build, so a live
// update under the resting mouse shows the new words, and rows that move
// take the bubble with its record (it hides as the pointer leaves it; the
// record that comes under the mouse shows its own).
// Flutter: a `Tooltip(message:)` in a ListView item rebuilds with the item
// (`RawTooltip`'s overlay builds from its current widget).

Finder _tipPortal() => find.descendant(
  of: find.byType(MzTipSlot),
  matching: find.byType(OverlayPortal),
);

void main() {
  group('core', () {
    testWidgets('painted cells show their tooltip on hover, without a '
        'widget per cell', (tester) async {
      await _pump(tester, _table());
      expect(_tipPortal(), findsNothing);
      expect(find.bySubtype<RawTooltip>(), findsNothing);
      // Painted: no Text widget for the cell.
      expect(find.text('p1'), findsNothing);
      final mouse = await _mouse(tester);
      // Default waitDuration is 200 ms hover-intent: sweeping across cells does
      // not mount a tooltip; pausing past 200 ms shows it.
      await _hover(tester, mouse, _at(tester, 1, 60));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('tip 1'), findsNothing);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(find.text('tip 1'), findsOneWidget);

      // Next row: its own tooltip; a row whose tooltip is null shows none.
      // At the cell's end: the bubble below the cell above (centred on it)
      // keeps its tooltip while hovered, as a `Tooltip`'s does.
      await _hover(tester, mouse, _at(tester, 2, 115));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.text('tip 1'), findsNothing);
      expect(find.text('tip 2'), findsOneWidget);
      await _hover(tester, mouse, _at(tester, 3, 115));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.text('tip 2'), findsNothing);
      expect(_tipPortal(), findsNothing);
    });

    testWidgets('the bubble is hoverable: the pointer on it keeps the '
        'tooltip (WCAG 1.4.13, as a Tooltip)', (tester) async {
      await _pump(tester, _table());
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, _at(tester, 1, 60));
      // The bubble's own box (its BoxDecoration), not the table surface's
      // DecoratedBoxes around the overlay.
      final bubble = tester.getRect(
        find.ancestor(
          of: find.text('tip 1'),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox && widget.decoration is BoxDecoration,
          ),
        ),
      );
      // Below the cell, clear of it.
      expect(bubble.top, _row(tester, 1).localToGlobal(Offset.zero).dy + 30);
      await _hover(tester, mouse, bubble.center);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('tip 1'), findsOneWidget);
      await _hover(tester, mouse, _at(tester, 3, 115));
      await tester.pumpAndSettle();
      expect(find.text('tip 1'), findsNothing);
    });

    testWidgets('the anchor follows its cell as the columns scroll', (
      tester,
    ) async {
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await _pump(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 200, child: _table(horizontal: horizontal)),
        ),
      );
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, _at(tester, 1, 150));
      expect(find.text('widget tip 1'), findsOneWidget);
      horizontal.jumpTo(40);
      await tester.pump();
      final cell = _row(tester, 1).localToGlobal(const Offset(80, 0));
      expect(
        tester.getRect(find.bySubtype<RawTooltip>()),
        cell & const Size(120, 30),
      );
    });

    testWidgets('one RawTooltip, in the overlay layer at the cell', (
      tester,
    ) async {
      await _pump(tester, _table());
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, _at(tester, 2, 60));
      expect(find.bySubtype<RawTooltip>(), findsOneWidget);
      expect(
        find.ancestor(
          of: find.bySubtype<RawTooltip>(),
          matching: find.byType(MzTableNode),
        ),
        findsOneWidget,
      );
      // The anchor covers the painted cell of row 2.
      final cell =
          _row(tester, 2).localToGlobal(Offset.zero) & const Size(120, 30);
      expect(tester.getRect(find.bySubtype<RawTooltip>()), cell);
    });

    testWidgets('without the settings no cell shows a tooltip', (tester) async {
      await _pump(tester, _table(tooltips: null));
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, _at(tester, 1, 60));
      expect(find.text('tip 1'), findsNothing);
    });

    testWidgets('widget cells show the column tooltip too', (tester) async {
      await _pump(tester, _table());
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, tester.getCenter(find.text('w2')));
      expect(find.text('widget tip 2'), findsOneWidget);
    });

    for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.stylus]) {
      final shows = kind == PointerDeviceKind.stylus;
      testWidgets('a ${kind.name} hover shows ${shows ? 'a' : 'no'} tooltip', (
        tester,
      ) async {
        await _pump(tester, _table());
        // The web engine sends hovers of kind touch around a tap or a drag.
        final pointer = await tester.createGesture(kind: kind);
        addTearDown(pointer.removePointer);
        await pointer.addPointer(location: const Offset(590, 290));
        await _rest(tester, pointer, tester.getCenter(find.text('w1')));
        expect(
          find.text('widget tip 1'),
          shows ? findsOneWidget : findsNothing,
        );
        // Painted cells too, and after a tap.
        await pointer.down(_at(tester, 2, 60));
        await pointer.up();
        await _hover(tester, pointer, _at(tester, 2, 60) - const Offset(0, 3));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('tip 2'), shows ? findsOneWidget : findsNothing);
        await tester.pump(kDoubleTapTimeout);
      });
    }

    testWidgets('overflowTooltip shows only text that does not fit', (
      tester,
    ) async {
      await _pump(tester, _table());
      final mouse = await _mouse(tester);
      // 'ab' fits the 80px column.
      await _hover(tester, mouse, _at(tester, 1, 280));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(_tipPortal(), findsNothing);
      await _hover(tester, mouse, _at(tester, 2, 280));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.text('a very long name'), findsOneWidget);
    });

    testWidgets('cut-off text shows no tooltip by default (opt-in)', (
      tester,
    ) async {
      await _pump(tester, _table(columns: _columns(overflowTooltip: null)));
      final mouse = await _mouse(tester);
      await _hover(tester, mouse, _at(tester, 2, 280));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.text('a very long name'), findsNothing);
    });

    testWidgets('the settings opt in to overflow tooltips', (tester) async {
      await _pump(
        tester,
        _table(
          columns: _columns(overflowTooltip: null),
          tooltips: const MzCellTooltips(overflow: true),
        ),
      );
      final mouse = await _mouse(tester);
      await _hover(tester, mouse, _at(tester, 2, 280));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.text('a very long name'), findsOneWidget);
    });

    testWidgets('cut-off text tooltips stay off without overflow', (
      tester,
    ) async {
      await _pump(
        tester,
        _table(
          columns: _columns(overflowTooltip: false),
          tooltips: const MzCellTooltips(overflow: true),
        ),
      );
      final mouse = await _mouse(tester);
      await _hover(tester, mouse, _at(tester, 2, 280));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.text('a very long name'), findsNothing);
    });

    testWidgets('the settings set the wait', (tester) async {
      await _pump(
        tester,
        _table(
          tooltips: const MzCellTooltips(
            waitDuration: Duration(milliseconds: 100),
          ),
        ),
      );
      final mouse = await _mouse(tester);
      await _hover(tester, mouse, _at(tester, 1, 60));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(find.text('tip 1'), findsOneWidget);
    });

    testWidgets('leaving the table or pressing hides the tooltip', (
      tester,
    ) async {
      await _pump(tester, _table());
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, tester.getCenter(find.text('w1')));
      expect(find.text('widget tip 1'), findsOneWidget);
      await _hover(tester, mouse, const Offset(700, 500));
      await tester.pumpAndSettle();
      expect(find.text('widget tip 1'), findsNothing);

      await _rest(tester, mouse, tester.getCenter(find.text('w1')));
      expect(find.text('widget tip 1'), findsOneWidget);
      await mouse.down(tester.getCenter(find.text('w1')));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.text('widget tip 1'), findsNothing);
    });

    testWidgets('a cell shows its tip again after its bubble hid and a '
        'column change', (tester) async {
      late StateSetter rebuild;
      var columns = _columns();
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return _table(columns: columns);
          },
        ),
      );
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, tester.getCenter(find.text('w1')));
      expect(find.text('widget tip 1'), findsOneWidget);
      await _hover(tester, mouse, const Offset(700, 500));
      await tester.pumpAndSettle();
      expect(find.text('widget tip 1'), findsNothing);
      // The widget column moves first, then back.
      rebuild(() => columns = _columns().sublist(1));
      await tester.pumpAndSettle();
      rebuild(() => columns = _columns());
      await tester.pumpAndSettle();
      await _rest(tester, mouse, tester.getCenter(find.text('w1')));
      expect(find.text('widget tip 1'), findsOneWidget);
    });

    testWidgets('a shown bubble follows its cell across a column change', (
      tester,
    ) async {
      late StateSetter rebuild;
      var columns = _columns();
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return _table(columns: columns);
          },
        ),
      );
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, tester.getCenter(find.text('w1')));
      expect(find.text('widget tip 1'), findsOneWidget);
      // The widget column moves first: its cell moves under the bubble.
      rebuild(() => columns = [columns[1], columns[0], columns[2]]);
      await tester.pump();
      final cell =
          _row(tester, 1).localToGlobal(Offset.zero) & const Size(120, 30);
      expect(tester.getRect(find.bySubtype<RawTooltip>()), cell);
      // The bubble is over the cell's middle (its edge kept on screen).
      final bubble = tester.getRect(find.text('widget tip 1'));
      expect(bubble.left, lessThan(cell.center.dx));
      expect(bubble.right, greaterThan(cell.center.dx));
    });

    testWidgets('an overflow tooltip goes when the app shortens the text '
        'under the resting mouse', (tester) async {
      late StateSetter rebuild;
      var text = 'a very very long text that is cut off in 80 px';
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            final shown = text;
            return _table(
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(80),
                  text: (i) => i == 1 ? shown : 'r$i',
                ),
              ],
              tooltips: const MzCellTooltips(
                waitDuration: Duration.zero,
                overflow: true,
              ),
            );
          },
        ),
      );
      final mouse = await _mouse(tester);
      await _hover(tester, mouse, _at(tester, 2, 40));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text(text), findsOneWidget, reason: 'the cut text shows');
      rebuild(() => text = 'ok');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(_row(tester, 2).isCutAt('a'), isFalse, reason: 'the text fits');
      // Only the cell paints 'ok': a bubble would be a Text.
      expect(find.text('ok'), findsNothing);
    });

    testWidgets('a cell is waited for without a build: no anchor until the '
        'mouse rests, none after it leaves or the table goes', (tester) async {
      await _pump(
        tester,
        _table(
          tooltips: const MzCellTooltips(
            waitDuration: Duration(milliseconds: 500),
          ),
        ),
      );
      final mouse = await _mouse(tester);
      await _hover(tester, mouse, _at(tester, 1, 60));
      await _hover(tester, mouse, _at(tester, 2, 60));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.bySubtype<RawTooltip>(), findsNothing);
      // Off the table before the wait ends: no tooltip comes.
      await _hover(tester, mouse, const Offset(700, 500));
      await tester.pump(const Duration(seconds: 1));
      expect(find.bySubtype<RawTooltip>(), findsNothing);
      // The table goes while a cell waits: its wait goes with it.
      await _hover(tester, mouse, _at(tester, 1, 60));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(find.bySubtype<RawTooltip>(), findsNothing);
    });

    testWidgets('a tap on the tooltip cell still reaches the row', (
      tester,
    ) async {
      final taps = <(int, Object?)>[];
      await _pump(
        tester,
        _table(
          gestures: MzTableGestures(
            onRowTap: (d) {
              taps.add((d.index, d.column));
              return .forwarded;
            },
          ),
        ),
      );
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, _at(tester, 2, 60));
      expect(find.bySubtype<RawTooltip>(), findsOneWidget);
      await mouse.down(_at(tester, 2, 60));
      await mouse.up();
      await tester.pump(kDoubleTapTimeout);
      expect(taps, [(1, 'painted')]);
    });

    // What shows on hover shows on keyboard focus and on a long press too
    // (WCAG 1.4.13), and stays until the focus moves, the next touch or
    // Escape; MzTable and MzSliverTable alike.
    for (final (name, table) in [
      (
        'MzTable',
        _table(
          navigation: const MzTableNavigation.cells(),
          tooltips: const MzCellTooltips(
            waitDuration: Duration(milliseconds: 500),
          ),
        ),
      ),
      (
        'MzSliverTable',
        _sliverTable(
          tooltips: const MzCellTooltips(
            waitDuration: Duration(milliseconds: 500),
          ),
        ),
      ),
    ]) {
      testWidgets('$name: the cell the keyboard focus rests on shows its '
          'tooltip; a move shows the next one, Escape hides it', (
        tester,
      ) async {
        await _pump(tester, table);
        // Tab into the table, Down to the first row's first cell.
        await _key(tester, LogicalKeyboardKey.tab);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('tip 1'), findsNothing, reason: 'it waits');
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('tip 1'), findsOneWidget);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(find.text('tip 1'), findsNothing);
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('tip 2'), findsOneWidget);
        await _key(tester, LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('tip 2'), findsNothing);
        expect(find.text('widget tip 2'), findsOneWidget);
        await _key(tester, LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('widget tip 2'), findsNothing);
        // Leaving the table hides it too.
        await _key(tester, LogicalKeyboardKey.arrowLeft);
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('tip 2'), findsOneWidget);
        FocusManager.instance.primaryFocus!.unfocus();
        await tester.pumpAndSettle();
        expect(find.text('tip 2'), findsNothing);
      });
    }

    // With no wait the key's tip shows in the frame of the key: its tooltip
    // shows as it mounts, with no turn or frame waited for.
    testWidgets('with no wait the key shows the tip in its own frame', (
      tester,
    ) async {
      await _pump(
        tester,
        _table(
          navigation: const MzTableNavigation.cells(),
          tooltips: const MzCellTooltips(waitDuration: Duration.zero),
        ),
      );
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(find.text('tip 1'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(find.text('tip 1'), findsNothing);
      expect(find.text('tip 2'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    // A5-A11Y-4 (test/legacy/core/mz_table_semantics_access_test.dart): content
    // shown on hover also shows on focus (WCAG 1.4.13 and 2.1.1): a column's
    // tooltip, after the mouse's control.
    testWidgets('A5-A11Y-4: a focused cell shows its tooltip', (tester) async {
      await _pump(tester, _table(navigation: const MzTableNavigation.cells()));
      // control: the mouse shows it.
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, _at(tester, 1, 60));
      expect(find.text('tip 1'), findsOneWidget, reason: 'control: hover');
      await _hover(tester, mouse, const Offset(700, 500));
      await tester.pumpAndSettle();
      expect(find.text('tip 1'), findsNothing);
      // The keyboard: Tab into the table, Down to a cell of the column.
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.textContaining(RegExp(r'^tip [12]$')),
        findsOneWidget,
        reason: 'the focused cell tells what hovering it tells',
      );
    });

    // A6-A11Y-4 (test/legacy/core/mz_table_semantics_access_more_test.dart): the
    // keyboard shows a note in row focus too (the row's cell of its focus
    // column), not only in cell focus.
    for (final cells in [true, false]) {
      testWidgets('A6-A11Y-4: ${cells ? 'control: cell' : 'row'} navigation: '
          'the keyboard shows a note', (tester) async {
        await _pump(
          tester,
          _table(
            columns: _columns(notes: true),
            navigation: cells
                ? const MzTableNavigation.cells()
                : const MzTableNavigation.rows(),
          ),
        );
        await _key(tester, LogicalKeyboardKey.tab);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('Check the total'), findsOneWidget);
      });
    }

    testWidgets('a tap focuses a cell without a tooltip (the focus does not '
        'show)', (tester) async {
      await _pump(tester, _table(navigation: const MzTableNavigation.cells()));
      await tester.tapAt(_at(tester, 1, 60));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('tip 1'), findsNothing);
    });

    testWidgets("row focus: the focused row shows its first cell's tooltip", (
      tester,
    ) async {
      await _pump(tester, _table(navigation: const MzTableNavigation.rows()));
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining(RegExp(r'^tip [12]$')), findsOneWidget);
    });

    testWidgets("a hover after a key wins: the mouse shows its cell's tip", (
      tester,
    ) async {
      await _pump(tester, _table(navigation: const MzTableNavigation.cells()));
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining(RegExp(r'^tip [12]$')), findsOneWidget);
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, tester.getCenter(find.text('w3')));
      expect(find.text('widget tip 3'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^tip [12]$')), findsNothing);
    });

    testWidgets('without the settings a key shows no tooltip', (tester) async {
      await _pump(
        tester,
        _table(tooltips: null, navigation: const MzTableNavigation.cells()),
      );
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(seconds: 1));
      expect(find.bySubtype<RawTooltip>(), findsNothing);
    });

    testWidgets('a long press shows the tooltip until the next touch; a tap '
        'or a moving finger shows none', (tester) async {
      await _pump(tester, _table());
      await tester.tapAt(_at(tester, 1, 60));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('tip 1'), findsNothing, reason: 'a tap');

      final finger = await tester.startGesture(_at(tester, 2, 60));
      await tester.pump(const Duration(milliseconds: 100));
      await finger.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(seconds: 1));
      await finger.up();
      await tester.pump();
      expect(find.textContaining('tip'), findsNothing, reason: 'it moved');

      await _longPress(tester, _at(tester, 2, 60));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('tip 2'), findsOneWidget);
      await _longPress(tester, tester.getCenter(find.text('w1')));
      await tester.pump();
      expect(find.text('tip 2'), findsNothing);
      expect(find.text('widget tip 1'), findsOneWidget);
      await tester.tapAt(_at(tester, 3, 60));
      await tester.pumpAndSettle();
      expect(find.textContaining('tip'), findsNothing);
    });

    testWidgets("the app's long press wins: no tooltip on a long press", (
      tester,
    ) async {
      final pressed = <int>[];
      await _pump(
        tester,
        _table(
          gestures: MzTableGestures(
            onRowLongPress: (d) {
              pressed.add(d.index);
              return .forwarded;
            },
          ),
        ),
      );
      await _longPress(tester, _at(tester, 2, 60));
      await tester.pump(const Duration(seconds: 1));
      expect(pressed, [1]);
      expect(find.text('tip 2'), findsNothing);
    });

    testWidgets('cut-off text shows only once the pointer rests the full '
        'delay; moving inside the cell keeps the wait, another cell restarts '
        'it', (tester) async {
      await _pump(
        tester,
        _table(
          columns: _columns(overflowTooltip: null),
          tooltips: const MzCellTooltips(
            waitDuration: Duration(milliseconds: 500),
            overflow: true,
          ),
        ),
      );
      final mouse = await _mouse(tester);
      // Row 2's name is cut off.
      await _hover(tester, mouse, _at(tester, 2, 260));
      await tester.pump(const Duration(milliseconds: 300));
      await _hover(tester, mouse, _at(tester, 2, 300) - const Offset(0, 5));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('a very long name'), findsNothing);
      // 500ms after entering the cell, despite the move inside it.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(find.text('a very long name'), findsOneWidget);

      // Into a cell whose text fits, and back: the wait starts over.
      await _hover(tester, mouse, _at(tester, 1, 280));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(_tipPortal(), findsNothing);
      await _hover(tester, mouse, _at(tester, 2, 280));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('a very long name'), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('a very long name'), findsOneWidget);
    });

    testWidgets('a hover between a data change and the next frame', (
      tester,
    ) async {
      // The app's rows: a new list per change, as the legacy test's new
      // delegate (a list changed in place before the build is the app's
      // bug, as for `ListView.builder`).
      final data = ValueNotifier([..._ids]);
      addTearDown(data.dispose);
      await _pump(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 600,
            height: 300,
            child: ValueListenableBuilder<List<int>>(
              valueListenable: data,
              builder: (context, rows, _) => MzTable.builder(
                rowCount: rows.length,
                columns: [
                  MzColumn(
                    id: 'painted',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'p${rows[i]}',
                    tooltip: (i) => 'tip ${rows[i]}',
                  ),
                ],
                itemExtent: 30,
                tooltips: const MzCellTooltips(waitDuration: Duration.zero),
              ),
            ),
          ),
        ),
      );
      final mouse = await _mouse(tester);
      final next = _at(tester, 3, 60);
      await _hover(tester, mouse, _at(tester, 2, 60));
      await tester.pump(const Duration(milliseconds: 100));
      // Every row gone; the pointer moves to another row before the table
      // relays out.
      data.value = const [];
      await mouse.moveTo(next);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.takeException(), isNull);
    });

    testWidgets("the table's sliver in the caller's scroll view shows "
        'tooltips', (tester) async {
      await _pump(
        tester,
        CustomScrollView(
          slivers: [
            MzSliverTable.builder(
              rowCount: _ids.length,
              columns: _columns(),
              itemExtent: 30,
              tooltips: const MzCellTooltips(waitDuration: Duration.zero),
            ),
          ],
        ),
      );
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, tester.getCenter(find.text('w3')));
      expect(find.text('widget tip 3'), findsOneWidget);
    });

    testWidgets('rows carry no hit-test marker', (tester) async {
      await _pump(tester, _table());
      expect(
        find.ancestor(
          of: find.byType(RawMzTableRow),
          matching: find.byType(MetaData),
        ),
        findsNothing,
      );
    });

    testWidgets('cost: a hover onto a cell with a tooltip builds no row', (
      tester,
    ) async {
      await _pump(tester, _table());
      final mouse = await _mouse(tester);
      await _hover(tester, mouse, _at(tester, 1, 60));
      await tester.pump();
      final p = await measureFrame(
        tester,
        () => mouse.moveTo(_at(tester, 2, 60)),
        rows: tableRows,
      );
      expect(p.rowBuilds, 0);
      expect(p.rowLayouts, 0);
      // Let the instant tooltip fade-in finish, then moving inside the cell
      // builds and paints nothing at all.
      await tester.pumpAndSettle();
      final q = await measureFrame(
        tester,
        () => mouse.moveTo(_at(tester, 2, 70)),
        rows: tableRows,
      );
      expect(q.builds, 0);
      expect(q.paints, 0);
      await tester.pump(const Duration(seconds: 1));
    });

    group('scrolled and pinned columns', () {
      List<MzColumn> wideColumns() => [
        for (var i = 0; i < 12; i++)
          MzColumn(
            id: 'c$i',
            width: const MzColumnWidth.fixed(100),
            pin: i == 0 ? MzColumnPin.leading : MzColumnPin.none,
            text: (row) => 'c$i-${_ids[row]}',
            tooltip: (row) => 'tip c$i-${_ids[row]}',
          ),
      ];

      late ScrollController horizontal;

      Future<void> pump(
        WidgetTester tester, {
        TextDirection direction = TextDirection.ltr,
      }) async {
        horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await _pump(
          tester,
          _table(columns: wideColumns(), horizontal: horizontal),
          direction: direction,
        );
        await tester.pumpAndSettle();
      }

      Future<void> scroll(WidgetTester tester, double to) async {
        horizontal.jumpTo(to);
        await tester.pumpAndSettle();
      }

      testWidgets('ltr: the pinned column and a scrolled column', (
        tester,
      ) async {
        await pump(tester);
        await scroll(tester, 250);
        final mouse = await _mouse(tester);
        await _rest(tester, mouse, _at(tester, 1, 50));
        expect(find.text('tip c0-1'), findsOneWidget);
        // 100 past the pin, scrolled 250: content x 320 is c4 (300-400).
        await _rest(tester, mouse, _at(tester, 2, 170));
        expect(find.text('tip c0-1'), findsNothing);
        expect(find.text('tip c4-2'), findsOneWidget);
      });

      testWidgets('rtl: the pinned column sits right, scrolling runs left', (
        tester,
      ) async {
        await pump(tester, direction: TextDirection.rtl);
        final mouse = await _mouse(tester);
        await _rest(tester, mouse, _at(tester, 1, 550));
        expect(find.text('tip c0-1'), findsOneWidget);
        await _rest(tester, mouse, _at(tester, 1, 450));
        expect(find.text('tip c1-1'), findsOneWidget);
        await scroll(tester, 250);
        // c4 spans x = 350..450 in RTL at scroll = 250; hover x = 370 (clear
        // of c3-1's hoverable bubble under row 1).
        await _rest(tester, mouse, _at(tester, 2, 370));
        expect(find.text('tip c4-2'), findsOneWidget);
      });

      testWidgets('the header shows no cell tooltip', (tester) async {
        await pump(tester);
        final mouse = await _mouse(tester);
        await _rest(tester, mouse, const Offset(150, 15));
        expect(_tipPortal(), findsNothing);
      });
    });

    group('notes', () {
      test('the marker colour derives from the warning token', () {
        const tokens = MzTableTokens.fallback;
        expect(
          MzTableThemeData.fromTokens(tokens).cellTheme.noteMarkerColor,
          tokens.colors.warning,
        );
        const base = MzTableThemeData(
          cellTheme: MzTableCellThemeData(noteMarkerColor: _marker),
        );
        expect(
          base.merge(const MzTableThemeData()).cellTheme.noteMarkerColor,
          _marker,
        );
        expect(
          base
              .copyWith(
                cellTheme: base.cellTheme.copyWith(
                  noteMarkerColor: const Color(0xffff0000),
                ),
              )
              .cellTheme
              .noteMarkerColor,
          const Color(0xffff0000),
        );
      });

      testWidgets('cells with a note paint the theme marker', (tester) async {
        await _pump(tester, _table(columns: _columns(notes: true)));
        expect(_row(tester, 1), paints..path(color: _marker));
        expect(_row(tester, 2), isNot(paints..path(color: _marker)));
        expect(
          _row(tester, 3),
          isNot(paints..path(color: _marker)),
          reason: 'empty',
        );
      });

      testWidgets('no marker without the settings', (tester) async {
        await _pump(
          tester,
          _table(columns: _columns(notes: true), tooltips: null),
        );
        expect(_row(tester, 1), isNot(paints..path(color: _marker)));
      });

      testWidgets('hovering a noted cell shows the note', (tester) async {
        await _pump(
          tester,
          _table(
            columns: [
              MzColumn(
                id: 'id',
                width: const MzColumnWidth.fixed(100),
                text: (i) => 'r${_ids[i]}',
                noteOf: (i) => _notes[i],
              ),
            ],
          ),
        );
        final mouse = await _mouse(tester);
        await _rest(tester, mouse, _at(tester, 1, 50));
        expect(find.text('Check the total'), findsOneWidget);
      });

      testWidgets('the note follows the cell tooltip', (tester) async {
        await _pump(tester, _table(columns: _columns(notes: true)));
        final mouse = await _mouse(tester);
        // Row 2 first: the bubble below row 1 would cover row 2 (it keeps
        // its tooltip while hovered, as a `Tooltip`'s).
        await _rest(tester, mouse, _at(tester, 2, 60));
        expect(find.text('tip 2'), findsOneWidget);
        await _rest(tester, mouse, _at(tester, 1, 60));
        expect(find.text('tip 1\nCheck the total'), findsOneWidget);
      });

      testWidgets('screen readers hear the note, then the tooltip', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, _table(columns: _columns(notes: true)));
        // The note is in the cell's hint, after its place; the label is the
        // text.
        final p1 = find.semantics.byLabel('p1').evaluate().single;
        expect(
          p1.getSemanticsData().hint,
          'Painted, row 1 of 3, column 1 of 3, Note: Check the total, tip 1',
        );
        expect(
          find.semantics
              .byLabel('p2')
              .evaluate()
              .single
              .getSemanticsData()
              .hint,
          isNot(contains('Note:')),
        );
        handle.dispose();
      });
    });

    testWidgets('headerTooltip shows over the header cell, with or '
        'without the settings', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        _table(
          tooltips: null,
          columns: const [
            MzColumn(
              id: 'qty',
              width: MzColumnWidth.fixed(100),
              title: 'Qty',
              headerTooltip: 'Quantity on hand',
            ),
          ],
        ),
      );
      final header = find.semantics.byLabel('Qty').evaluate().single;
      expect(header.getSemanticsData().tooltip, 'Quantity on hand');
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, const Offset(50, 15));
      expect(find.text('Quantity on hand'), findsOneWidget);
      // Off the column: it goes.
      await _hover(tester, mouse, const Offset(300, 15));
      await tester.pumpAndSettle();
      expect(find.text('Quantity on hand'), findsNothing);
      handle.dispose();
    });

    // Review list 52 (ruled 2026-11-26): the keyboard's cursor on a header
    // cell shows its headerTooltip, as on a data cell (WCAG 1.4.13).
    testWidgets(
      'the keyboard cursor on a header cell shows its headerTooltip',
      (tester) async {
        await _pump(
          tester,
          _table(
            tooltips: null,
            navigation: const MzTableNavigation.cells(),
            columns: const [
              MzColumn(
                id: 'qty',
                width: MzColumnWidth.fixed(100),
                title: 'Qty',
                headerTooltip: 'Quantity on hand',
              ),
              MzColumn(id: 'b', width: MzColumnWidth.fixed(100), title: 'B'),
            ],
          ),
        );
        await _key(tester, LogicalKeyboardKey.tab);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        // Up from the first row reaches the header.
        // Without the cell tooltips' settings there is no wait, as for the
        // mouse.
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(find.text('Quantity on hand'), findsOneWidget);
        // To a header cell with no tooltip: it goes.
        await _key(tester, LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('Quantity on hand'), findsNothing);
        await _key(tester, LogicalKeyboardKey.arrowLeft);
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('Quantity on hand'), findsOneWidget);
        // Down into the rows drops it.
        await _key(tester, LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(find.text('Quantity on hand'), findsNothing);
      },
    );

    testWidgets('the slots in scope build the bubble', (tester) async {
      await _pump(
        tester,
        MzTableSlots(
          tooltipBuilder: (context, message) => Text('own $message'),
          child: _table(),
        ),
      );
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, _at(tester, 1, 60));
      expect(find.text('own tip 1'), findsOneWidget);
      expect(find.text('tip 1'), findsNothing);
    });

    testWidgets("a note reads in the table's strings", (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        Builder(
          builder: (context) => Localizations.override(
            context: context,
            delegates: const [_NoteWordsDelegate()],
            child: _table(columns: _columns(notes: true)),
          ),
        ),
      );
      expect(
        find.semantics.byPredicate(
          (node) => node.hint.contains('Notiz: Check the total'),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('hovering a column group band does not trigger leaf header '
        'tooltip', (tester) async {
      await _pump(
        tester,
        _table(
          columns: const [
            MzColumnGroup(
              id: 'g',
              label: 'Group',
              children: [
                MzColumn(
                  id: 'a',
                  title: 'A',
                  width: MzColumnWidth.fixed(120),
                  headerTooltip: 'Leaf tip A',
                ),
                MzColumn(id: 'b', title: 'B', width: MzColumnWidth.fixed(120)),
              ],
            ),
          ],
        ),
      );
      final band = rowsOf(tester)
          .firstWhere((r) => r.role == MzTableRowRole.band);
      final mouse = await _mouse(tester);
      await _rest(tester, mouse, band.localToGlobal(const Offset(40, 12)));
      expect(find.text('Leaf tip A'), findsNothing);
      // Moving onto the leaf header row shows the leaf tooltip.
      final leaf = rowsOf(tester)
          .firstWhere((r) => r.role == MzTableRowRole.header);
      await _rest(tester, mouse, leaf.localToGlobal(const Offset(40, 12)));
      expect(find.text('Leaf tip A'), findsOneWidget);
    });

    testWidgets(
      'horizontally scrolling a cell behind a pinned column hides its '
      'tooltip instead of moving it to (0, 0)',
      (tester) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await _pump(
          tester,
          SizedBox(
            width: 240,
            height: 200,
            child: MzTable.builder(
              rowCount: 3,
              itemExtent: 30,
              horizontalDetails: ScrollableDetails.horizontal(
                controller: horizontal,
              ),
              columns: [
                const MzColumn(
                  id: 'p',
                  title: 'Pin',
                  pin: MzColumnPin.leading,
                  width: MzColumnWidth.fixed(100),
                ),
                MzColumn(
                  id: 'a',
                  title: 'A',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'a$i',
                  tooltip: (i) => 'tip a$i',
                ),
                const MzColumn(
                  id: 'b',
                  title: 'B',
                  width: MzColumnWidth.fixed(200),
                ),
              ],
              tooltips: const MzCellTooltips(waitDuration: Duration.zero),
            ),
          ),
        );
        final mouse = await _mouse(tester);
        final row0 = rowsOf(tester, role: MzTableRowRole.data).first;
        await _rest(tester, mouse, row0.localToGlobal(const Offset(140, 15)));
        expect(find.text('tip a0'), findsOneWidget);
        // Scroll column 'a' completely behind the leading pinned column.
        horizontal.jumpTo(140);
        await tester.pump();
        expect(find.text('tip a0'), findsNothing);
      },
    );
  });
  group('rowsMove', () {
    for (final moves in [false, true]) {
      testWidgets('a shown cell tooltip follows the app data '
          '(${moves ? 'a record inserted at the top' : 'the value changed'})', (
        tester,
      ) async {
        late StateSetter rebuild;
        var ids = [1, 2, 3, 4];
        final status = {1: 'open', 2: 'open', 3: 'open', 4: 'open', 9: 'new'};
        await pumpApp(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  final list = ids;
                  return MzTable.builder(
                    rowCount: list.length,
                    rowKey: (i) => list[i],
                    indexOfRowKey: (key) => list.indexOf(key as int),
                    columns: [
                      MzColumn(
                        id: 'a',
                        width: const MzColumnWidth.fixed(120),
                        text: (i) => 'r${list[i]}',
                        tooltip: (i) => 'record ${list[i]} ${status[list[i]]}',
                      ),
                    ],
                    itemExtent: 30,
                    tooltips: const MzCellTooltips(waitDuration: Duration.zero),
                  );
                },
              ),
            ),
          ),
        );
        final row = rowsOf(
          tester,
          role: MzTableRowRole.data,
        ).firstWhere((r) => r.index == 1);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(390, 290));
        await mouse.moveTo(row.localToGlobal(Offset(60, row.size.height / 2)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        expect(find.text('record 2 open'), findsOneWidget);
        // A live update while the mouse rests on the cell.
        rebuild(() {
          if (moves) {
            ids = [9, ...ids];
          } else {
            status[2] = 'closed';
          }
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        // The cell under the mouse is index 1: record 9's row after the
        // insert (record 2 moved down), record 2 closed otherwise.
        final now = moves ? 'record 1 open' : 'record 2 closed';
        const stale = 'record 2 open';
        expect(
          find.text(stale),
          findsNothing,
          reason: 'the bubble says what the cell under the mouse no longer is',
        );
        // After a value change the bubble says the new words; after an insert
        // the old bubble went with its record from under the mouse, and the
        // record now under it shows its own.
        expect(find.text(now), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp('record 2 open')),
          findsNothing,
          reason: "the screen reader's tooltip follows too",
        );
      });
    }

    test('MzCellTooltips equality, hashCode, and debugFillProperties', () {
      const a = MzCellTooltips(
        waitDuration: Duration(milliseconds: 350),
        overflow: true,
      );
      const b = MzCellTooltips(
        waitDuration: Duration(milliseconds: 350),
        overflow: true,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      final props = DiagnosticPropertiesBuilder();
      a.debugFillProperties(props);
      expect(
        props.properties.map((p) => p.name),
        containsAll(['waitDuration', 'overflow']),
      );
    });

    testWidgets(
      'negative waitDuration shows immediately and shrinking rowCount '
      'drops stale tip cleanly',
      (tester) async {
        var count = 3;
        late StateSetter rebuild;
        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: count,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'row $i',
                    tooltip: (i) => 'tip $i',
                  ),
                ],
                tooltips: const MzCellTooltips(
                  waitDuration: Duration(milliseconds: -50),
                ),
              );
            },
          ),
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer();
        final rows = rowsOf(tester, role: MzTableRowRole.data);
        await mouse.moveTo(rows[2].localToGlobal(const Offset(40, 15)));
        await tester.pump();
        // Shrink row count while pointer hovers row 2 -> no RangeError.
        rebuild(() => count = 1);
        await tester.pump();
        final r0 = rowsOf(tester, role: MzTableRowRole.data).first;
        await mouse.moveTo(r0.localToGlobal(const Offset(40, 15)));
        await tester.pump();
        await tester.pump();
        expect(find.text('tip 0'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'minimized column, pending edit, and validation error tooltips show',
      (tester) async {
        final wait = Duration(milliseconds: [10].single);
        await pumpApp(
          tester,
          SizedBox(
            width: 400,
            height: 200,
            child: MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              tooltips: MzCellTooltips(waitDuration: wait),
              editing: const MzTableEditing(
                pending: {
                  0: {'val': 'Edited long pending value'},
                },
                errors: {
                  0: {'err': MzValidation.error('Invalid number')},
                },
              ),
              columns: [
                MzColumn(
                  id: 'min',
                  title: 'Min',
                  width: const MzColumnWidth.fixed(100),
                  minimized: true,
                  text: (i) => 'm$i',
                ),
                MzColumn(
                  id: 'err',
                  title: 'Err',
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => 'e$i',
                ),
                MzColumn(
                  id: 'val',
                  title: 'Val',
                  width: const MzColumnWidth.fixed(50),
                  overflowTooltip: true,
                  text: (i) => 'v$i',
                ),
              ],
            ),
          ),
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer();
        final header = rowsOf(tester, role: MzTableRowRole.header).single;
        final r0 = rowsOf(tester, role: MzTableRowRole.data).first;
        // Hover minimized column header strip -> Restore column tip.
        await mouse.moveTo(header.localToGlobal(const Offset(20, 15)));
        await tester.pump(const Duration(milliseconds: 20));
        await tester.pump();
        expect(find.text('Restore column'), findsOneWidget);
        // Hover validation error cell -> error message tip.
        await mouse.moveTo(r0.localToGlobal(r0.cellRectOf('err')!.center));
        await tester.pump(const Duration(milliseconds: 20));
        await tester.pump();
        expect(find.textContaining('Invalid number'), findsOneWidget);
        // Hover pending edited overflowing cell -> staged pending text tip.
        await mouse.moveTo(r0.localToGlobal(r0.cellRectOf('val')!.center));
        await tester.pump(const Duration(milliseconds: 20));
        await tester.pump();
        expect(find.text('Edited long pending value'), findsOneWidget);
        // Move off table to stop waiting timer cleanly.
        await mouse.moveTo(const Offset(399, 199));
        await tester.pump(const Duration(milliseconds: 20));
        await tester.pump();
      },
    );

    testWidgets('hovering a group row cancels any pending cell tooltip', (
      tester,
    ) async {
      await pumpApp(
        tester,
        SizedBox(
          width: 300,
          height: 200,
          child: MzTable(
            delegate: MzTableBuilderDelegate(
              rowCount: 2,
              rowKey: (i) => i,
              rowKindAt: (i) => i == 0
                  ? const MzTableRowKind.group(level: 0)
                  : MzTableRowKind.row,
              groupAt: (i) => i == 0
                  ? const MzTableGroup(
                      key: 'g',
                      columnId: 'a',
                      value: 'Group',
                      depth: 0,
                      collapsed: false,
                      count: 1,
                    )
                  : null,
            ),
            grouping: const MzTableGrouping(pinned: false),
            tooltips: const MzCellTooltips(waitDuration: Duration.zero),
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(150),
                text: (i) => 'r$i',
                tooltip: (i) => 'tip $i',
              ),
            ],
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer();
      final r1 = rowsOf(tester, role: MzTableRowRole.data).single;
      final g0 = rowsOf(tester, role: MzTableRowRole.group).single;
      await mouse.moveTo(r1.localToGlobal(const Offset(40, 15)));
      await tester.pump(const Duration(milliseconds: 100));
      // Moving onto the group row stops the pending tooltip timer cleanly.
      await mouse.moveTo(g0.localToGlobal(const Offset(40, 15)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('tip 1'), findsNothing);

      // If delegate rowCount shrinks before a scheduled tooltip fires,
      // showTip clears the tooltip cleanly without indexing out of range.
      final shrinking = _ShrinkingDelegate(3);
      await pumpApp(
        tester,
        SizedBox(
          width: 300,
          height: 200,
          child: MzTable(
            delegate: shrinking,
            tooltips: const MzCellTooltips(),
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(150),
                text: (i) => 'r$i',
                tooltip: (i) => 'tip $i',
              ),
            ],
          ),
        ),
      );
      final rows = rowsOf(tester, role: MzTableRowRole.data);
      await mouse.moveTo(rows[2].localToGlobal(const Offset(40, 15)));
      await tester.pump(const Duration(milliseconds: 50));
      shrinking.count = 1;
      // Moving within the stale row invokes showTip with index >= rowCount.
      await mouse.moveTo(rows[2].localToGlobal(const Offset(48, 15)));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('tip 2'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    group('interactive popovers, custom builder & saving status (0.3.0)', () {
      test(
        'MzCellTooltipDetails and MzCellTooltips equality & diagnostics',
        () {
          void dismissA() {}
          void dismissB() {}
          final d1 = MzCellTooltipDetails(
            row: 1,
            rowKey: 'k1',
            columnId: 'c1',
            message: 'msg',
            validation: const MzValidation.error('err'),
            isSaving: true,
            isDirty: true,
            isCut: true,
            dismiss: dismissA,
          );
          final d2 = MzCellTooltipDetails(
            row: 1,
            rowKey: 'k1',
            columnId: 'c1',
            message: 'msg',
            validation: const MzValidation.error('err'),
            isSaving: true,
            isDirty: true,
            isCut: true,
            dismiss: dismissB,
          );
          expect(d1, d2);
          expect(d1.hashCode, d2.hashCode);
          expect(
            d1,
            isNot(
              MzCellTooltipDetails(
                row: 2,
                rowKey: 'k1',
                columnId: 'c1',
                message: 'msg',
                validation: const MzValidation.error('err'),
                isSaving: true,
                isDirty: true,
                isCut: true,
                dismiss: dismissA,
              ),
            ),
          );
          final dDesc = d1.toString();
          expect(dDesc, contains('row: 1'));
          expect(dDesc, contains('rowKey: k1'));
          expect(dDesc, contains('columnId: c1'));
          expect(dDesc, contains('message: "msg"'));
          expect(dDesc, contains('saving'));
          expect(dDesc, contains('dirty'));
          expect(dDesc, contains('cut'));

          Widget? builder(BuildContext _, MzCellTooltipDetails _) =>
              const SizedBox.shrink();
          final t1 = MzCellTooltips(
            waitDuration: const Duration(milliseconds: 100),
            overflow: true,
            builder: builder,
            interactive: true,
            exitDuration: const Duration(milliseconds: 250),
          );
          final t2 = MzCellTooltips(
            waitDuration: const Duration(milliseconds: 100),
            overflow: true,
            builder: builder,
            interactive: true,
            exitDuration: const Duration(milliseconds: 250),
          );
          expect(t1, t2);
          expect(t1.hashCode, t2.hashCode);
          expect(t1, isNot(const MzCellTooltips()));
          final tDesc = t1.toString();
          expect(tDesc, contains('has builder'));
          expect(tDesc, contains('interactive'));
          expect(tDesc, contains('exitDuration'));
        },
      );

      testWidgets('auto-surfaces savingCell status from editing.saving and '
          'cellMarks.isSavingAt, and supports custom non-interactive builder '
          '(including null suppression)', (tester) async {
        final marks = _TooltipTestMarks();
        addTearDown(marks.dispose);
        MzCellTooltipDetails? lastDetails;
        var suppress = false;
        late StateSetter rebuild;

        await _pump(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 480,
                  height: 240,
                  child: MzTable.builder(
                    rowCount: 3,
                    rowKey: (i) => i,
                    itemExtent: 30,
                    cellMarks: marks,
                    editing: MzTableEditing(
                      saving: const {
                        0: {'a'},
                      },
                      pending: const {
                        1: {'a': 'edited'},
                      },
                      errors: const {
                        1: {'a': MzValidation.error('Must be positive')},
                      },
                      onEdit: (_) {},
                    ),
                    tooltips: MzCellTooltips(
                      waitDuration: Duration.zero,
                      builder: (context, details) {
                        lastDetails = details;
                        if (suppress) return null;
                        return Text(
                          'custom:${details.message}:'
                          's=${details.isSaving}:d=${details.isDirty}',
                        );
                      },
                    ),
                    columns: [
                      MzColumn(
                        id: 'a',
                        width: const MzColumnWidth.fixed(160),
                        title: 'A',
                        text: (i) => 'r$i',
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );

        final mouse = await _mouse(tester);
        Offset rowCenter(int index) => rowsOf(
          tester,
          role: MzTableRowRole.data,
        )[index].localToGlobal(const Offset(60, 15));

        // Row 0 is in editing.saving: auto surfaces 'saving' + isSaving.
        await _rest(tester, mouse, rowCenter(0));
        expect(lastDetails?.isSaving, isTrue);
        expect(lastDetails?.isDirty, isFalse);
        expect(lastDetails?.message, contains('saving'));
        expect(find.textContaining('custom:saving'), findsOneWidget);
        expect(find.bySubtype<RawTooltip>(), findsOneWidget);

        // Row 1 has pending + error -> isDirty & validation populated.
        lastDetails!.dismiss();
        await tester.pump();
        await _rest(tester, mouse, rowCenter(1));
        expect(lastDetails?.isSaving, isFalse);
        expect(lastDetails?.isDirty, isTrue);
        expect(lastDetails?.validation?.message, 'Must be positive');

        // Row 2 marked saving + dirty via MzCellMarks.
        marks
          ..saving = const {(2, 'a')}
          ..dirty = const {(2, 'a')}
          ..notify();
        lastDetails!.dismiss();
        await tester.pump();
        await _rest(tester, mouse, rowCenter(2));
        expect(lastDetails?.isSaving, isTrue);
        expect(lastDetails?.isDirty, isTrue);

        // Returning null from builder suppresses the tooltip cleanly.
        rebuild(() => suppress = true);
        await tester.pump();
        expect(find.textContaining('custom:'), findsNothing);
      });

      testWidgets('interactive popover bridges pointer, runs actions + '
          'dismiss(), auto-dismisses on exit, and closes on edit start', (
        tester,
      ) async {
        var retries = 0;
        var exitDuration = const Duration(milliseconds: 180);

        await _pump(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 480,
              height: 260,
              child: MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                itemExtent: 36,
                navigation: const MzTableNavigation.cells(),
                editing: MzTableEditing(
                  trigger: MzEditTrigger.tap,
                  errors: const {
                    0: {'a': MzValidation.error('Save failed')},
                    1: {'a': MzValidation.error('Offline')},
                  },
                  onEdit: (_) {},
                ),
                tooltips: MzCellTooltips(
                  waitDuration: Duration.zero,
                  interactive: true,
                  exitDuration: exitDuration,
                  builder: (context, details) => Container(
                    color: const Color(0xff222222),
                    padding: const EdgeInsets.all(6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(details.message ?? ''),
                        GestureDetector(
                          key: const Key('retry-btn'),
                          onTap: () {
                            retries++;
                            details.dismiss();
                          },
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6),
                            child: Text('Retry'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(180),
                    title: 'A',
                    text: (i) => 'row$i',
                    editor: (_, cell, draft) =>
                        MzCellTextEditor(cell: cell, draft: draft),
                  ),
                ],
              ),
            ),
          ),
        );

        final mouse = await _mouse(tester);
        final cell0 = _at(tester, 1, 60);
        await _rest(tester, mouse, cell0);
        expect(find.byKey(const Key('retry-btn')), findsOneWidget);

        // Move pointer off cell onto the popover within exitDuration:
        // hover bridge keeps popover alive!
        final retryCenter = tester.getCenter(
          find.byKey(const Key('retry-btn')),
        );
        await mouse.moveTo(retryCenter);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const Key('retry-btn')), findsOneWidget);

        // Clicking Retry invokes action and details.dismiss() closes it.
        await tester.tapAt(retryCenter);
        await tester.pump();
        expect(retries, 1);
        expect(find.byKey(const Key('retry-btn')), findsNothing);

        // Hover row 1, then move pointer away to empty space: stays alive
        // during exitDuration, auto-dismisses after exitDuration.
        final cell1 = _at(tester, 2, 60);
        await _rest(tester, mouse, cell1);
        expect(find.text('Offline'), findsOneWidget);
        await mouse.moveTo(const Offset(450, 240));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Offline'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('Offline'), findsNothing);

        // Hover row 0, then click to start editing -> dismisses immediately.
        await _rest(tester, mouse, cell0);
        expect(find.byKey(const Key('retry-btn')), findsOneWidget);
        await tester.tapAt(cell0);
        await tester.pump();
        expect(find.byKey(const Key('retry-btn')), findsNothing);

        // Hover row 0, enter popover, scroll slightly (updates layout &
        // shouldRelayout), then scroll offscreen (visible: false -> hide)
        // and back (visible: true -> show), then leave popover to hit onExit!
        final vScroll = ScrollController();
        addTearDown(vScroll.dispose);
        var useBuilder = true;
        late StateSetter rebuild2;
        await _pump(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild2 = setState;
              return Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 480,
                  height: 180,
                  child: MzTable.builder(
                    rowCount: 30,
                    rowKey: (i) => i,
                    itemExtent: 36,
                    verticalDetails: ScrollableDetails.vertical(
                      controller: vScroll,
                    ),
                    editing: MzTableEditing(
                      errors: const {
                        0: {'a': MzValidation.error('Err0')},
                      },
                      onEdit: (_) {},
                    ),
                    tooltips: MzCellTooltips(
                      waitDuration: Duration.zero,
                      interactive: true,
                      exitDuration: exitDuration,
                      builder: useBuilder
                          ? (context, details) => details.message == null
                                ? null
                                : Container(
                                    color: const Color(0xff222222),
                                    padding: const EdgeInsets.all(6),
                                    child: Text(
                                      details.message!,
                                      key: const Key('pop-text'),
                                    ),
                                  )
                          : null,
                    ),
                    columns: [
                      MzColumn(
                        id: 'a',
                        width: const MzColumnWidth.fixed(180),
                        title: 'A',
                        text: (i) => 'row$i',
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
        final cell0b = rowsOf(
          tester,
          role: MzTableRowRole.data,
        ).first.localToGlobal(const Offset(60, 18));
        await _rest(tester, mouse, cell0b);
        expect(find.byKey(const Key('pop-text')), findsOneWidget);

        // Move pointer onto popover (entered: true), then scroll slightly so
        // _MzInteractiveCellTip updates and shouldRelayout runs.
        await mouse.moveTo(tester.getCenter(find.byKey(const Key('pop-text'))));
        await tester.pump();
        vScroll.jumpTo(10);
        await tester.pump();
        // Move pointer off the column (within 180ms exit grace) and scroll
        // row 0 offscreen (info.visible == false -> hides) and back (shows).
        await mouse.moveTo(const Offset(450, 100));
        vScroll.jumpTo(500);
        await tester.pump();
        await tester.pump();
        expect(find.byKey(const Key('pop-text')), findsNothing);
        vScroll.jumpTo(0);
        await tester.pump();
        await tester.pump();
        expect(find.byKey(const Key('pop-text')), findsOneWidget);

        // Move pointer onto popover, then leave popover -> onExit(false) ->
        // scheduleTipExit -> dismisses after exitDuration!
        await mouse.moveTo(tester.getCenter(find.byKey(const Key('pop-text'))));
        await tester.pump();
        await mouse.moveTo(const Offset(460, 170));
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.byKey(const Key('pop-text')), findsNothing);

        // Interactive without custom builder: hover row 0 (error), then move
        // onto row 1 (no tooltip -> data == null) schedules exit grace!
        rebuild2(() => useBuilder = false);
        await tester.pump();
        await _rest(tester, mouse, cell0b);
        expect(find.text('Err0'), findsOneWidget);
        final row1b = rowsOf(
          tester,
          role: MzTableRowRole.data,
        )[1].localToGlobal(const Offset(160, 18));
        await mouse.moveTo(row1b);
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.text('Err0'), findsNothing);

        // Hover row 0, enter popover, switch exitDuration to Duration.zero,
        // then leave popover -> immediate dismiss!
        rebuild2(() {
          useBuilder = true;
          exitDuration = const Duration(milliseconds: 180);
        });
        await tester.pump();
        await _rest(tester, mouse, cell0b);
        await mouse.moveTo(tester.getCenter(find.byKey(const Key('pop-text'))));
        await tester.pump();
        rebuild2(() => exitDuration = Duration.zero);
        await tester.pump();
        await mouse.moveTo(const Offset(460, 170));
        await tester.pump();
        expect(find.byKey(const Key('pop-text')), findsNothing);
      });
    });
  });
}

final class _TooltipTestMarks extends ChangeNotifier implements MzCellMarks {
  Set<(Object, Object)> saving = const {};
  Set<(Object, Object)> dirty = const {};

  @override
  Iterable<Object>? get changedRowKeys => null;

  @override
  Set<Object> get markedColumns => const {'a'};

  @override
  bool isSavingAt(Object rowKey, Object columnId) =>
      saving.contains((rowKey, columnId));

  @override
  bool isDirtyAt(Object rowKey, Object columnId) =>
      dirty.contains((rowKey, columnId));

  @override
  MzCellStyle? formatAt(Object rowKey, Object columnId) => null;

  @override
  List<MzTextMark>? textMarksAt(Object rowKey, Object columnId) => null;

  @override
  bool flashesAt(Object rowKey, Object columnId) => false;

  @override
  MzCellIcon? iconAt(Object rowKey, Object columnId) => null;

  @override
  MzCellBar? barAt(Object rowKey, Object columnId) => null;

  @override
  TextStyle get matchStyle => MzCellMarks.defaultMatchStyle;

  @override
  TextStyle get currentMatchStyle => MzCellMarks.defaultCurrentMatchStyle;

  @override
  TextSpan spanOf(String text, List<MzTextMark> marks) => TextSpan(text: text);

  void notify() => notifyListeners();
}

class _ShrinkingDelegate extends MzTableDelegate {
  _ShrinkingDelegate(this.count);

  int count;

  @override
  int get rowCount => count;

  @override
  Object? rowKey(int row) => row;
}
