// ignore_for_file: avoid_print, the numbers are the result

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSliver;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart'
    show MzTypedFilterBox;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/clipboard_harness.dart';
import '../support/edit_harness.dart';
import '../support/grouped_rows.dart' show groupStartsOf;
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  group('mz sliver table screen state', () {
    for (final sliver in [false, true]) {
      final form = sliver ? 'sliver' : 'box';

      testWidgets('$form: the cursor on a column the app hides moves on from '
          'between its shown neighbours', (tester) async {
        for (final (key, want) in [
          (LogicalKeyboardKey.arrowRight, 'c'),
          (LogicalKeyboardKey.tab, 'c'),
          (LogicalKeyboardKey.arrowLeft, 'a'),
        ]) {
          final c = MzTableController();
          addTearDown(c.dispose);
          final host = await _pump(
            tester,
            _Host(sliver: sliver, controller: c, key: UniqueKey()),
          );
          await _focusTable(tester);
          c.cursor.focusCell(1, 'b', rowKey: 1);
          host.update(() => host.hidden.add('b'));
          await tester.pump();
          await tester.sendKeyEvent(key);
          await tester.pump();
          expect(c.cursor.value?.column, want, reason: key.keyLabel);
        }
      });

      testWidgets('$form: a range whose first column the app hides copies '
          'the shown columns inside it', (tester) async {
        final clip = TestClipboard()..install(tester);
        final c = MzTableController();
        addTearDown(c.dispose);
        final host = await _pump(tester, _Host(sliver: sliver, controller: c));
        await _focusTable(tester);
        c.range.setRange(const MzCellRange(1, 'a', 2, 'c'));
        host.update(() => host.hidden.add('a'));
        await tester.pump();
        await command(tester, LogicalKeyboardKey.keyC);
        expect(clip.text, 'b1\tc1\nb2\tc2');
        // The address stays: shown again, the whole range copies.
        host.update(host.hidden.clear);
        await tester.pump();
        await command(tester, LogicalKeyboardKey.keyC);
        expect(clip.text, 'a1\tb1\tc1\na2\tb2\tc2');
      });

      testWidgets("$form: the table's own controller drops a draft whose "
          'column the app hides', (tester) async {
        final events = <MzCellEditEvent>[];
        final host = await _pump(tester, _Host(sliver: sliver, events: events));
        await _type(tester, 1, 'b', 'half');
        host.update(() => host.hidden.add('b'));
        await tester.pump();
        expect(editorField, findsNothing);
        host.update(host.hidden.clear);
        await tester.pump();
        await tester.pump();
        expect(editorField, findsNothing, reason: 'the draft was dropped');
        expect(
          events.whereType<MzCellEditEnd>(),
          isEmpty,
          reason: 'the app made the change: nothing is reported',
        );
      });

      testWidgets("$form: the app's controller keeps a draft whose column "
          'the app hides', (tester) async {
        final c = MzTableController();
        addTearDown(c.dispose);
        final events = <MzCellEditEvent>[];
        final host = await _pump(
          tester,
          _Host(sliver: sliver, controller: c, events: events),
        );
        await _type(tester, 1, 'b', 'half');
        host.update(() => host.hidden.add('b'));
        await tester.pump();
        expect(editorField, findsNothing);
        expect(c.draft.text?.text, 'half');
        host.update(host.hidden.clear);
        await tester.pump();
        await tester.pump();
        expect(editorText(tester), 'half', reason: 'the app holds the draft');
      });

      // Ruling 5 on ix1 and the lead's (b): without keys the open edit's
      // draft goes as the row count changes (never written to another row);
      // the cursor stays at its index.
      testWidgets('$form: without row keys the draft goes as the rows change, '
          "even in the app's controller", (tester) async {
        final old = FlutterError.onError;
        final reported = <FlutterErrorDetails>[];
        FlutterError.onError = reported.add;
        addTearDown(() => FlutterError.onError = old);
        final c = MzTableController();
        addTearDown(c.dispose);
        final events = <MzCellEditEvent>[];
        final host = await _pump(
          tester,
          _Host(sliver: sliver, controller: c, keyed: false, events: events),
        );
        await _type(tester, 2, 'a', 'typed');
        // A new delegate of the same count changes nothing.
        host.update(() {});
        await tester.pump();
        expect(editorText(tester), 'typed');
        host.update(() => host.ids = [99, ...host.ids]);
        await tester.pump();
        await tester.pump();
        FlutterError.onError = old;
        expect(editorField, findsNothing);
        expect(c.draft.cell, isNull);
        expect(c.cursor.value?.active, isFalse);
        expect(c.cursor.value?.row, 2, reason: 'the cursor keeps its index');
        expect(events.whereType<MzCellEditEnd>(), isEmpty);
        expect(reported, isNotEmpty, reason: 'debug: the rows need keys');
      });

      testWidgets('$form: a row edit whose column the app hides ends, '
          'reporting nothing; the next edit starts afresh', (tester) async {
        final events = <MzCellEditEvent>[];
        final host = await _pump(
          tester,
          _Host(sliver: sliver, mode: MzEditMode.row, events: events),
        );
        await _type(tester, 1, 'a', 'half');
        final reportedBefore = events.length;
        host.update(() => host.hidden.add('a'));
        await tester.pump();
        host.update(host.hidden.clear);
        await tester.pump();
        await tester.pump();
        expect(editorField, findsNothing, reason: 'the row edit ended');
        expect(events.length, reportedBefore);
        await _type(tester, 1, 'a', 'again');
        expect(events.whereType<MzCellEditStart>(), hasLength(2));
      });

      testWidgets("$form: the table's own controller drops a filter box's "
          'draft with its column', (tester) async {
        final host = await _pump(tester, _Host(sliver: sliver, filters: true));
        await tester.enterText(_box('b'), 'x');
        await tester.pump(const Duration(seconds: 1));
        host.update(() => host.hidden.add('b'));
        await tester.pump();
        host.update(host.hidden.clear);
        await tester.pump();
        expect(_boxText(tester, 'b'), 'x', reason: 'hidden: kept');
        host.update(() => host.columnIds = ['a', 'c', 'd']);
        await tester.pump();
        host.update(() => host.columnIds = ['a', 'b', 'c', 'd']);
        await tester.pump();
        expect(_boxText(tester, 'b'), isEmpty, reason: 'removed: dropped');
      });

      testWidgets("$form: the app's controller keeps a filter box's draft "
          'whose column goes, and the table never disposes it', (tester) async {
        final c = MzTableController();
        addTearDown(c.dispose);
        final host = await _pump(
          tester,
          _Host(sliver: sliver, controller: c, filters: true),
        );
        // The app holds the draft of column b (public API).
        final draft = c.filterDraft('b');
        await tester.enterText(_box('b'), 'x');
        await tester.pump(const Duration(seconds: 1));
        host.update(() => host.columnIds = ['a', 'c', 'd']);
        await tester.pump();
        expect(() => draft.addListener(() {}), returnsNormally);
        expect(draft.text, 'x');
        host.update(() => host.columnIds = ['a', 'b', 'c', 'd']);
        await tester.pump();
        expect(identical(c.filterDraft('b'), draft), isTrue);
        expect(_boxText(tester, 'b'), 'x');
      });

      testWidgets("$form: the table's own controller drops a draft whose "
          'column the app minimizes (L8-3)', (tester) async {
        final events = <MzCellEditEvent>[];
        final host = await _pump(tester, _Host(sliver: sliver, events: events));
        await _type(tester, 1, 'b', 'half');
        host.update(() => host.minimized.add('b'));
        await tester.pump();
        expect(editorField, findsNothing);
        host.update(host.minimized.clear);
        await tester.pump();
        await tester.pump();
        expect(editorField, findsNothing, reason: 'the draft was dropped');
        expect(events.whereType<MzCellEditEnd>(), isEmpty);
      });

      testWidgets('$form: a subclass hears the rows change, and which rows '
          'left', (tester) async {
        for (final keyed in [true, false]) {
          final c = _RowsHeard();
          addTearDown(c.dispose);
          final host = await _pump(
            tester,
            _Host(
              sliver: sliver,
              controller: c,
              keyed: keyed,
              key: UniqueKey(),
            ),
          );
          expect(c.heard, isEmpty, reason: 'nothing built again yet');
          // Every build of the app's hands the subclass the rows to follow
          // (audit 9, A9-2): a keyed row is looked for again each time.
          host.update(() => host.hidden.add('b'));
          await tester.pump();
          expect(c.heard, hasLength(1), reason: 'columns only');
          final kept = MzTableVicinity(
            row: 1,
            column: 'a',
            rowKey: keyed ? 1 : null,
          );
          expect(c.heard.single(kept), isFalse, reason: 'no row left');
          host.update(() => host.ids = [0, 1, 3, 4, 5]);
          await tester.pump();
          expect(c.heard, hasLength(2), reason: 'keyed: $keyed');
          final rowGone = c.heard.last;
          bool gone(int row, int key) => rowGone(
            MzTableVicinity(row: row, column: 'a', rowKey: keyed ? key : null),
          );
          if (keyed) {
            expect(gone(2, 2), isTrue, reason: 'row 2 left');
            expect(gone(1, 1), isFalse);
          } else {
            // Without keys a row is its index, as `ListView` keeps state by
            // index (ruling 5): gone only past the row count.
            expect(gone(1, 1), isFalse);
            expect(gone(2, 2), isFalse, reason: 'index 2 is still a row');
            expect(gone(5, 5), isTrue, reason: 'past the row count');
          }
        }
      });
    }
  });

  group('mz sliver table cursor row stale', () {
    testWidgets('an off-screen reorder: the edit opens on the cursor key', (
      tester,
    ) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      final ends = <MzCellEditEnd>[];
      await tester.pumpWidget(_M1Host(controller: c, ends: ends));
      final host = tester.state<_M1HostState>(find.byType(_M1Host));
      // Focus the table on a visible cell, then put the cursor on key 50
      // (off screen) the way the app may, and read it once (a key press).
      await tapCell(tester, 1, 'a');
      c.cursor.value = const MzCellPosition(row: 50, rowKey: 50, column: 'a');
      await tester.pump();
      await sendKey(tester, LogicalKeyboardKey.shiftLeft);
      // The app swaps records 50 and 51 (rows the screen does not show):
      // same count, no dataVersion, rows 0..10 keep their keys.
      // ignore: invalid_use_of_protected_member
      host.setState(() {
        host.ids = [...host.ids];
        host.ids[50] = 51;
        host.ids[51] = 50;
      });
      await tester.pump();
      await sendKey(tester, LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(editorField, findsOneWidget);
      final shown = editorText(tester);
      await typeInEditor(tester, 'NEW');
      await submitEditor(tester);
      expect(ends, isNotEmpty);
      expect(
        (shown, ends.last.row, ends.last.rowKey, ends.last.oldValue),
        ('a50', 51, 50, 'a50'),
      );
    });

    // Ruling 1 on ix2 (A9-2): a key found gone ends the cursor, as a keyed
    // child's state goes with its key; it moves to the row that takes its
    // place (handsFocusOn), never back to the key when the key returns far
    // away, so the edit never opens on a record the user did not move to.
    testWidgets('a gone key ends the cursor, and its return far away does '
        'not bring it back', (tester) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      final ends = <MzCellEditEnd>[];
      await tester.pumpWidget(_M1Host(controller: c, ends: ends));
      final host = tester.state<_M1HostState>(find.byType(_M1Host));
      await tapCell(tester, 1, 'a');
      c.cursor.value = const MzCellPosition(row: 50, rowKey: 50, column: 'a');
      await tester.pump();
      // ignore: invalid_use_of_protected_member, as the class calls it
      host.setState(() => host.ids = [...host.ids]..remove(50));
      await tester.pump();
      expect(c.cursor.value?.rowKey, 51, reason: 'the row in its place');
      // ignore: invalid_use_of_protected_member, as the class calls it
      host.setState(() => host.ids = [...host.ids]..insert(90, 50));
      await tester.pump();
      expect(c.cursor.value?.rowKey, 51);
      await sendKey(tester, LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(editorText(tester), 'a51');
      await typeInEditor(tester, 'NEW');
      await submitEditor(tester);
      expect((ends.last.row, ends.last.rowKey), (50, 51));
    });
  });

  group('mz sliver table grouped rows oracle', () {
    for (final mode in _Mode.values) {
      for (final MapEntry(key: name, value: change) in _cases.entries) {
        testWidgets('$name ($mode): shows what a fresh table shows', (
          tester,
        ) async {
          final start = _entries();
          final next = _apply(start, change(start));
          var entries = start;
          var version = 0;
          var generation = 0;
          await pumpBigTable(
            tester,
            Host(
              builder: (context, host) => KeyedSubtree(
                key: ValueKey(generation),
                child: MzTable(
                  delegate: _Rows(entries, mode, version),
                  columns: _cols(() => entries),
                  grouping: MzTableGrouping(
                    groupRowBuilder: (context, index, group) =>
                        SizedBox(height: rowH, child: Text('G:${group.key}')),
                  ),
                ),
              ),
            ),
          );
          final host = tester.state<HostState>(find.byType(Host));
          // Read the rows the oracle offsets reach before the change.
          final offsets = <double>[0, 1500, 30000];
          for (final o in offsets.reversed) {
            scrollOf(tester, Axis.vertical).jumpTo(o);
            await tester.pump();
          }
          scrollOf(tester, Axis.vertical).jumpTo(1500);
          await tester.pump();
          host.update(() {
            entries = next;
            version++;
          });
          await tester.pump();
          await tester.pump();
          final edited = <String>[];
          final extents = <double>[];
          Future<void> visit(List<String> into, List<double> ext) async {
            for (final o in [...offsets, double.infinity]) {
              final p = scrollOf(tester, Axis.vertical);
              p.jumpTo(o == double.infinity ? p.maxScrollExtent : o);
              await tester.pump();
              // An estimated extent settles as the end shows.
              if (o == double.infinity) {
                p.jumpTo(p.maxScrollExtent);
                await tester.pump();
              }
              into
                ..add('@$o')
                ..addAll(_snapshot(tester, entries));
            }
            ext.add(scrollOf(tester, Axis.vertical).maxScrollExtent);
          }

          // Every row of the edited table is laid out once.
          final p0 = scrollOf(tester, Axis.vertical);
          for (var o = 0.0; o <= p0.maxScrollExtent; o += 800) {
            p0.jumpTo(o);
            await tester.pump();
          }
          p0.jumpTo(p0.maxScrollExtent);
          await tester.pump();
          await visit(edited, extents);
          // Fresh mount with the same delegate. Its rows need no such pass:
          // the rows of a kind are all as tall as the first one laid out,
          // which is the height a row not laid out yet counts at.
          host.update(() => generation++);
          await tester.pump();
          await tester.pump();
          final fresh = <String>[];
          final freshExtents = <double>[];
          await visit(fresh, freshExtents);
          await unmount(tester);
          if (edited.join(' ') != fresh.join(' ')) {
            final a = edited.join('\n').split('@');
            final b = fresh.join('\n').split('@');
            for (var i = 0; i < a.length && i < b.length; i++) {
              if (a[i] != b[i]) {
                print('EDITED @${a[i].replaceAll('\n', ' ')}');
                print('FRESH  @${b[i].replaceAll('\n', ' ')}');
                break;
              }
            }
          }
          expect(edited, fresh);
          expect(extents.single, closeTo(freshExtents.single, 0.01));
        });
      }
    }
  });

  group('mz sliver table index edits', () {
    late _M3Rows rows;
    late _Counts counts;
    late StateSetter update;

    Future<void> pump(
      WidgetTester tester, {
      MzTableItemExtentBuilder? extents,
      int pinnedRowCount = 0,
      int trailingRowCount = 0,
    }) async {
      counts = _Counts(rows);
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return MzTable(
              delegate: rows.delegate,
              columns: counts.columns,
              itemExtentBuilder: extents,
              pinning: MzTablePinning(
                leadingRowCount: pinnedRowCount,
                trailingRowCount: trailingRowCount,
              ),
            );
          },
        ),
      );
      await tester.pump();
    }

    Future<void> change(WidgetTester tester, VoidCallback edit) async {
      counts.clear();
      rows.lookups = 0;
      update(edit);
      await tester.pump();
    }

    double top(WidgetTester tester, String text) =>
        tester.getTopLeft(find.text(text)).dy;

    testWidgets('a move, an insert and a remove: mounted rows keep their '
        'state and only the rows on screen build', (tester) async {
      rows = _M3Rows([for (var i = 0; i < 200; i++) _person(i)]);
      await pump(tester);

      await change(tester, () => rows.move(5, 0));
      expect(counts.mounts, isEmpty, reason: 'state kept');
      // Every row on screen builds once again (A5), state kept; no row off
      // screen builds.
      expect(counts.builds.keys, containsAll([0, 1, 2, 3, 4, 5]));
      expect(counts.builds.values, everyElement(1));
      expect(counts.builds.length, lessThanOrEqualTo(mountedDataRows().length));
      expect(top(tester, 'p5'), lessThan(top(tester, 'p0')));

      await change(tester, () => rows.insert(2, _person(900)));
      expect(counts.mounts.keys, [900]);
      // Every row on screen builds once (A5), the new one with them.
      expect(counts.builds.keys, containsAll([900]));
      expect(counts.builds.values, everyElement(1));
      expect(counts.builds.length, lessThanOrEqualTo(mountedDataRows().length));
      expect(find.text('p900'), findsOneWidget);
      expect(top(tester, 'p900'), greaterThan(top(tester, 'p0')));
      expect(top(tester, 'p900'), lessThan(top(tester, 'p1')));

      await change(tester, () => rows.remove(1));
      expect(counts.mounts.keys, isNot(contains(5)));
      expect(find.text('p0'), findsNothing);
    });

    testWidgets('several changes between two builds show every row at its '
        'place, a new state only for the new rows', (tester) async {
      rows = _M3Rows([for (var i = 0; i < 100; i++) _person(i)]);
      await pump(tester);
      await change(tester, () {
        rows
          ..move(3, 10)
          ..insert(0, _person(500))
          ..remove(50, 3)
          ..move(500, 7)
          ..insert(rows.rows.length, _person(501))
          ..move(0, rows.rows.length - 1);
      });
      expect(counts.mounts.keys, [500]);
      expect(rows.rows.last.id, 0);
      // The rows show in the list's order.
      final shown = [
        for (final row in rowsOf(tester, role: MzTableRowRole.data)) row.rowKey,
      ];
      expect(shown, rows.rows.take(shown.length).map((p) => p.id));
    });

    testWidgets('with pinned rows, a change between them and one that '
        'reaches a pinned row show the rows at their places', (tester) async {
      rows = _M3Rows([for (var i = 0; i < 50; i++) _person(i)]);
      await pump(tester, pinnedRowCount: 1, trailingRowCount: 1);

      await change(tester, () => rows.move(6, 2));
      expect(counts.mounts, isEmpty, reason: 'state kept');
      expect(top(tester, 'p6'), lessThan(top(tester, 'p2')));
      await change(tester, () {
        rows
          ..insert(1, _person(900))
          ..remove(3)
          ..insert(rows.rows.length - 1, _person(901));
      });
      expect(counts.mounts.keys, contains(900));
      // The pinned rows stay: the first under the header, the last above
      // the bottom.
      expect(find.text('p0'), findsOneWidget);
      expect(find.text('p49'), findsOneWidget);
      expect(top(tester, 'p0'), lessThan(top(tester, 'p900')));

      // Into the leading pinned row: which rows are pinned moves.
      await change(tester, () => rows.move(4, 0));
      expect(top(tester, 'p4'), lessThan(top(tester, 'p0')));
      // Out of the trailing one.
      await change(tester, () => rows.remove(rows.rows.length - 1));
      expect(find.text('p49'), findsNothing);
    });

    group('per-row extents', () {
      var reads = 0;
      // One builder for every build, as a method tear-off is.
      double? extentAt(int index) {
        reads++;
        return rows.rows[index].name == 'tall' ? 50 : 20;
      }

      for (final pinned in [false, true]) {
        testWidgets('a row replaced in place reads each extent once'
            '${pinned ? ', with pinned rows' : ''}', (tester) async {
          rows = _M3Rows([for (var i = 0; i < 5000; i++) _person(i)]);
          await pump(
            tester,
            extents: extentAt,
            pinnedRowCount: pinned ? 2 : 0,
            trailingRowCount: pinned ? 1 : 0,
          );
          reads = 0;
          final below = top(tester, 'p5');
          final before = mountedDataRows().length;
          await change(tester, () => rows.replace(_person(4, name: 'tall')));
          // One pass over the new data, and the rows on screen.
          expect(reads, inInclusiveRange(5000, 5100));
          expect(top(tester, 'p5'), below + 30);
          // Every row on screen builds once (A5), the replaced one with them.
          expect(counts.builds.keys, contains(4));
          expect(counts.builds.values, everyElement(1));
          // The rows on screen as the frame began (the row it pushes out
          // built before it left).
          expect(counts.builds.length, lessThanOrEqualTo(before));

          // A replaced row that keeps its extent moves no row.
          final p6 = top(tester, 'p6');
          await change(tester, () => rows.replace(_person(2, name: 'x')));
          expect(find.text('x'), findsOneWidget);
          expect(top(tester, 'p6'), p6);
        });
      }

      testWidgets('inserted and moved rows take the extent of their final '
          'place, with a row grown in place in the same frame', (tester) async {
        rows = _M3Rows([for (var i = 0; i < 100; i++) _person(i)]);
        await pump(tester, extents: extentAt);
        await change(tester, () {
          rows
            ..replace(_person(4, name: 'tall'))
            ..insert(0, _person(300, name: 'tall'))
            ..move(10, 1)
            ..insert(5, _person(301))
            ..move(4, 0)
            ..remove(3);
        });
        // Every shown row is as tall as its own extent, at its place.
        final shown = rowsOf(tester, role: MzTableRowRole.data);
        for (final row in shown) {
          expect(
            row.size.height,
            rows.rows[row.index].name == 'tall' ? 50 : 20,
            reason: 'row ${row.rowKey}',
          );
          expect(row.rowKey, rows.rows[row.index].id);
        }
      });
    });
  });

  group('mz sliver table mount over frames', () {
    _testWidgets('off: every row on screen mounts in the first frame', (
      tester,
    ) async {
      await pumpTable(tester, _table());
      final shown = dataRowsOnScreen(tester).length;
      expect(shown, greaterThan(MzSliverTable.mountFrames));
      expect(tester.widget<MzSliver>(find.byType(MzSliver)).pacing, isNull);
      await tester.pumpAndSettle();
      expect(dataRowsOnScreen(tester), hasLength(shown));
    });

    _testWidgets('on: the rows on screen mount a share a frame, top first, '
        'and end up as without it', (tester) async {
      await pumpTable(tester, _table());
      final unpaced = _shown(tester);
      await pumpTable(tester, const SizedBox());
      await pumpTable(tester, _table(mountOverFrames: true));
      final perFrame = [dataRowsOnScreen(tester).length];
      expect(perFrame.single, lessThan(unpaced.length));
      expect(
        [for (final row in dataRowsOnScreen(tester)) rowIndexOf(row)]..sort(),
        [for (var i = 0; i < perFrame.single; i++) i],
      );
      for (var f = 1; f < MzSliverTable.mountFrames; f++) {
        await tester.pump();
        perFrame.add(dataRowsOnScreen(tester).length);
      }
      expect(perFrame.last, unpaced.length, reason: '$perFrame');
      await tester.pumpAndSettle();
      expect(_shown(tester), unpaced);
    });

    _testWidgets('a scroll while they mount: the rows it shows mount within '
        'the frames', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpTable(tester, _table(controller: controller));
      controller.jumpTo(3000);
      await tester.pump();
      final unpaced = _shown(tester);
      await pumpTable(tester, const SizedBox());
      await pumpTable(
        tester,
        _table(controller: controller, mountOverFrames: true),
      );
      controller.jumpTo(3000);
      for (var f = 0; f < MzSliverTable.mountFrames; f++) {
        await tester.pump();
      }
      expect(_shown(tester), unpaced);
    });

    _testWidgets('a table removed while its rows mount leaves nothing behind', (
      tester,
    ) async {
      await pumpTable(tester, _table(mountOverFrames: true));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await pumpTable(tester, const SizedBox());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    _testWidgets("on keeps the app's pacing and adds the first frames", (
      tester,
    ) async {
      const budget = Duration(milliseconds: 2);
      await pumpTable(
        tester,
        _table(
          mountOverFrames: true,
          performance: const MzTablePerformance(
            pacing: MzMountPacing(mountTimeBudget: budget),
          ),
        ),
      );
      final pacing = tester.widget<MzSliver>(find.byType(MzSliver)).pacing!;
      expect(pacing.mountTimeBudget, budget);
      expect(pacing.mountBudgetIncludesLayout, isFalse);
      expect(pacing.firstLayoutFrames, MzSliverTable.mountFrames);
      await pumpTable(tester, _table(mountOverFrames: true));
      expect(
        tester.widget<MzSliver>(find.byType(MzSliver)).pacing,
        const MzMountPacing(
          progressiveJumps: true,
          mountBudgetIncludesLayout: true,
          firstLayoutFrames: MzSliverTable.mountFrames,
        ),
      );
      expect(
        tester.widget<MzSliverTable>(find.byType(MzSliverTable)).toString(),
        contains('mounts over frames'),
      );
    });

    _testWidgets('on: rows that arrive after the mount (an empty table, then '
        'the data) mount over the frames too', (tester) async {
      await pumpTable(tester, _table());
      final unpaced = _shown(tester);
      await pumpTable(tester, const SizedBox());
      await pumpTable(tester, _table(mountOverFrames: true, rows: 0));
      await tester.pumpAndSettle();
      await pumpTable(tester, _table(mountOverFrames: true));
      expect(dataRowsOnScreen(tester).length, lessThan(unpaced.length));
      await tester.pumpAndSettle();
      expect(_shown(tester), unpaced);
    });

    testWidgets('on, with a screen reader: every row on screen mounts in the '
        'first frame', (tester) async {
      await pumpTable(tester, _table());
      final unpaced = _shown(tester);
      await pumpTable(tester, const SizedBox());
      await pumpTable(tester, _table(mountOverFrames: true));
      expect(_shown(tester), unpaced);
    });
  });
}

class _Host extends StatefulWidget {
  const _Host({
    required this.sliver,
    super.key,
    this.controller,
    this.keyed = true,
    this.mode = MzEditMode.cell,
    this.events,
    this.filters = false,
  });

  final bool sliver;
  final MzTableController? controller;
  final bool keyed;
  final MzEditMode mode;
  final List<MzCellEditEvent>? events;
  final bool filters;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  List<int> ids = [for (var i = 0; i < 6; i++) i];
  final hidden = <String>{};
  final minimized = <String>{};
  List<String> columnIds = ['a', 'b', 'c', 'd'];

  void update(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) {
    final columns = [
      for (final id in columnIds)
        MzColumn(
          id: id,
          title: id.toUpperCase(),
          width: const MzColumnWidth.fixed(100),
          hidden: hidden.contains(id),
          minimized: minimized.contains(id),
          filterKind: MzFilterInputKind.text,
          text: (i) => '$id${ids[i]}',
          editor: textEditor,
        ),
    ];
    Object? rowKey(int i) => ids[i];
    final events = widget.events;
    final editing = events == null
        ? null
        : MzTableEditing(mode: widget.mode, onEdit: events.add);
    const selection = MzTableSelection.cells();
    const clipboard = MzTableClipboard();
    final filtering = widget.filters
        ? MzTableFiltering(onChanged: (_) {})
        : null;
    final table = widget.sliver
        ? MzSliverTable.builder(
            rowCount: ids.length,
            rowKey: widget.keyed ? rowKey : null,
            controller: widget.controller,
            itemExtent: 30,
            columns: columns,
            selection: selection,
            clipboard: clipboard,
            filtering: filtering,
            editing: editing,
          )
        : MzTable.builder(
            rowCount: ids.length,
            rowKey: widget.keyed ? rowKey : null,
            controller: widget.controller,
            itemExtent: 30,
            columns: columns,
            selection: selection,
            clipboard: clipboard,
            filtering: filtering,
            editing: editing,
          );
    return MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 500,
            height: 400,
            child: widget.sliver ? CustomScrollView(slivers: [table]) : table,
          ),
        ),
      ),
    );
  }
}

Future<_HostState> _pump(WidgetTester tester, _Host host) async {
  await tester.pumpWidget(host);
  return tester.state<_HostState>(find.byType(_Host));
}

/// Gives the table the keyboard focus.
Future<void> _focusTable(WidgetTester tester) async {
  tester
      .widget<Focus>(
        find.byWidgetPredicate(
          (w) => w is Focus && w.focusNode?.debugLabel == 'MzTable',
        ),
      )
      .focusNode!
      .requestFocus();
  await tester.pump();
}

/// The text field of column [id]'s filter box.
Finder _box(String id) => find.descendant(
  of: find.byWidgetPredicate(
    (w) => w is MzTypedFilterBox && w.field.column.id == id,
  ),
  matching: find.byType(EditableText),
);

String _boxText(WidgetTester tester, String id) =>
    tester.widget<EditableText>(_box(id)).controller.text;

/// Opens row [row]'s cell of [column] and types [text] into it.
Future<void> _type(
  WidgetTester tester,
  int row,
  String column,
  String text,
) async {
  await tapCell(tester, row, column);
  await sendKey(tester, LogicalKeyboardKey.f2);
  expect(editorField, findsOneWidget, reason: 'the editor opened');
  await typeInEditor(tester, text);
}

/// A controller that records each [didChangeRows] it hears.
class _RowsHeard extends MzTableController {
  final heard = <bool Function(MzTableVicinity cell)>[];

  @override
  void didChangeRows(bool Function(MzTableVicinity cell) rowGone) {
    super.didChangeRows(rowGone);
    heard.add(rowGone);
  }
}

// --- Helpers from mz_sliver_table_cursor_row_stale_test.dart ---
class _M1Host extends StatefulWidget {
  const _M1Host({required this.controller, required this.ends});
  final MzTableController controller;
  final List<MzCellEditEnd> ends;
  @override
  State<_M1Host> createState() => _M1HostState();
}

class _M1HostState extends State<_M1Host> {
  List<int> ids = [for (var i = 0; i < 100; i++) i];

  late final List<MzColumnNode> columns = [
    MzColumn(
      id: 'a',
      title: 'A',
      width: const MzColumnWidth.fixed(120),
      text: (i) => 'a${ids[i]}',
      editor: textEditor,
    ),
  ];

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          height: 300,
          child: MzTable.builder(
            rowCount: ids.length,
            rowKey: (i) => ids[i],
            itemExtent: 30,
            columns: columns,
            controller: widget.controller,
            editing: MzTableEditing(
              onEdit: (e) {
                if (e is MzCellEditEnd) widget.ends.add(e);
              },
            ),
          ),
        ),
      ),
    ),
  );
}

// --- Helpers from mz_sliver_table_grouped_rows_oracle_test.dart ---
List<MzColumnNode> _cols(List<Object> Function() entries) => [
  for (var c = 0; c < 4; c++)
    MzColumn(
      id: 'c$c',
      title: 'C$c',
      width: const MzColumnWidth.fixed(120),
      text: (i) => switch (entries()[i]) {
        final PRow r => r.at(c),
        _ => '',
      },
    ),
];

final class _Footer {
  const _Footer(this.key, this.level);
  final String key;
  final int level;
}

MzTableGroup _g(String key, {int depth = 0, bool collapsed = false}) =>
    MzTableGroup(
      key: key,
      columnId: 'c0',
      value: key,
      depth: depth,
      count: 0,
      collapsed: collapsed,
    );

enum _Mode { versioned, unversioned, keyed }

class _Rows extends MzTableDelegate {
  _Rows(this.entries, this.mode, this.version);
  final List<Object> entries;
  final _Mode mode;
  final int version;

  @override
  int get rowCount => entries.length;
  @override
  MzTableRowKind rowKindAt(int index) => _kindOf(entries[index]);

  static MzTableRowKind _kindOf(Object entry) => switch (entry) {
    final MzTableGroup g => MzTableRowKind.group(level: g.depth),
    final _Footer f => MzTableRowKind.groupFooter(level: f.level),
    _ => MzTableRowKind.row,
  };
  @override
  MzTableGroup? groupAt(int index) => switch (entries[index]) {
    final MzTableGroup g => g,
    _ => null,
  };
  @override
  Object? rowKey(int index) => switch (entries[index]) {
    final PRow r => r.id,
    final MzTableGroup g => g.key,
    final _Footer f => 'f:${f.key}',
    _ => null,
  };
  @override
  int? indexOfRowKey(Object key) => mode == _Mode.keyed ? _keys[key] : null;
  late final Map<Object, int> _keys = {
    for (var i = 0; i < entries.length; i++) rowKey(i)!: i,
  };
  late final List<int> _starts = groupStartsOf(
    entries.length,
    (i) => _kindOf(entries[i]),
  );
  @override
  int? groupRowOf(int index) => switch (_starts[index]) {
    -1 => null,
    final start => start,
  };

  @override
  Widget buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => SizedBox(
    height: rowH,
    child: Text(switch (entries[index]) {
      final _Footer f => 'F:${f.key}',
      _ => '?',
    }),
  );
  @override
  Object? get dataVersion => mode == _Mode.unversioned ? null : version;
}

/// Groups of [size] rows, every `footers`th group with a footer, every
/// `nested`th group holding two inner groups.
List<Object> _entries({int groups = 200, int size = 10}) {
  var id = 0;
  return [
    for (var g = 0; g < groups; g++) ...[
      _g('g$g'),
      if (g % 7 == 3) ...[
        _g('g$g.a', depth: 1),
        for (var i = 0; i < size ~/ 2; i++) PRow(id++),
        _g('g$g.b', depth: 1),
        for (var i = 0; i < size ~/ 2; i++) PRow(id++),
      ] else
        for (var i = 0; i < size; i++) PRow(id++),
      if (g % 5 == 2) _Footer('g$g', 0),
    ],
  ];
}

/// A change of the rows: [count] rows removed at [index], or [items]
/// inserted there.
final class _Op {
  const _Op.remove(this.index, this.count) : items = const [];
  const _Op.insert(this.index, this.items) : count = 0;
  final int index;
  final int count;
  final List<Object> items;
}

/// Applies [ops] in order.
List<Object> _apply(List<Object> from, List<_Op> ops) {
  final out = [...from];
  for (final op in ops) {
    out
      ..removeRange(op.index, op.index + op.count)
      ..insertAll(op.index, op.items);
  }
  return out;
}

int _at(List<Object> e, String key) =>
    e.indexWhere((x) => x is MzTableGroup && x.key == key);

final Map<String, List<_Op> Function(List<Object>)> _cases = {
  'insert an empty group mid-table': (e) => [
    _Op.insert(_at(e, 'g50'), [_g('empty')]),
  ],
  'insert an empty group at the very top': (e) => [
    _Op.insert(0, [_g('empty')]),
  ],
  'append an empty group at the end': (e) => [
    _Op.insert(e.length, [_g('empty')]),
  ],
  'remove the first group whole': (e) => [_Op.remove(0, _at(e, 'g1'))],
  'remove the last group whole': (e) => [
    _Op.remove(_at(e, 'g199'), e.length - _at(e, 'g199')),
  ],
  'collapse a group with a footer': (e) => [
    // g2: group row, 10 rows, footer
    _Op.remove(_at(e, 'g2'), _at(e, 'g3') - _at(e, 'g2')),
    _Op.insert(_at(e, 'g2'), [_g('g2', collapsed: true)]),
  ],
  'collapse an inner group': (e) => [
    _Op.remove(_at(e, 'g10.a'), _at(e, 'g10.b') - _at(e, 'g10.a')),
    _Op.insert(_at(e, 'g10.a'), [_g('g10.a', depth: 1, collapsed: true)]),
  ],
  'collapse the last group': (e) => [
    _Op.remove(_at(e, 'g199'), e.length - _at(e, 'g199')),
    _Op.insert(_at(e, 'g199'), [_g('g199', collapsed: true)]),
  ],
  'a group loses all its rows (stays, empty)': (e) => [
    _Op.remove(_at(e, 'g20') + 1, 10),
  ],
  'insert a row before the first group row': (e) => [
    _Op.insert(0, [PRow(900000)]),
  ],
  'remove the row after a group row, insert a group there': (e) => [
    _Op.remove(_at(e, 'g30') + 1, 1),
    _Op.insert(_at(e, 'g30') + 1, [_g('inner', depth: 1)]),
  ],
  'more changes than the edit budget (300 scattered removes)': (e) => [
    for (var i = 0; i < 300; i++) _Op.remove(1 + i * 5, 1),
  ],
  // Same row count, other kinds: the group row of g1 moves up one row.
  'same row count, a group row moves': (e) => [
    _Op.remove(_at(e, 'g1'), 1),
    _Op.insert(_at(e, 'g1') - 1, [_g('g1')]),
  ],
  // Same row count: g3 collapses (its 10 rows go) while 10 rows come
  // into g0, as a filter change that keeps the count.
  'same row count, rows go from one group to another': (e) => [
    _Op.remove(_at(e, 'g3') + 1, 10),
    _Op.insert(1, [for (var i = 0; i < 10; i++) PRow(800000 + i)]),
  ],
  'remove every row, then one group back': (e) => [
    _Op.remove(0, e.length),
    _Op.insert(0, [_g('g0'), PRow(0)]),
  ],
};

/// What the viewport shows: each data row and group or footer row, by
/// its top.
List<String> _snapshot(WidgetTester tester, List<Object> entries) {
  final out = <String>[];
  for (final e in find.byType(RawMzTableRow).evaluate()) {
    final row = e.widget as RawMzTableRow;
    if (row.role != MzTableRowRole.data) continue;
    final box = e.renderObject! as RenderBox;
    if (!box.attached || !box.hasSize) continue;
    final y = box.localToGlobal(Offset.zero).dy.roundToDouble();
    if (y <= -rowH || y >= viewSize.height) continue;
    out.add('${y.round()}:R${(entries[row.index] as PRow).id}');
  }
  for (final e in find.byType(Text).evaluate()) {
    final data = (e.widget as Text).data ?? '';
    if (!data.startsWith('G:') && !data.startsWith('F:')) continue;
    final box = e.renderObject! as RenderBox;
    if (!box.attached || !box.hasSize) continue;
    final y = box.localToGlobal(Offset.zero).dy.roundToDouble();
    if (y <= -rowH || y >= viewSize.height) continue;
    out.add('${y.round()}:$data');
  }
  return out..sort();
}

// --- Helpers from mz_sliver_table_index_edits_test.dart ---
/// A person row of the app's list.
@immutable
final class _Person {
  const _Person(this.id, this.name);
  final int id;
  final String name;
}

/// The app's rows, and the key lookups the table makes.
final class _M3Rows {
  _M3Rows(Iterable<_Person> rows) : rows = [...rows];

  List<_Person> rows;
  int lookups = 0;

  int indexOf(Object key) => rows.indexWhere((row) => row.id == key);

  void move(int key, int to) {
    final row = rows.removeAt(indexOf(key));
    rows = [...rows]..insert(to, row);
  }

  void insert(int at, _Person row) => rows = [...rows]..insert(at, row);

  void remove(int at, [int count = 1]) =>
      rows = [...rows]..removeRange(at, at + count);

  void replace(_Person row) => rows = [...rows]..[indexOf(row.id)] = row;

  MzTableDelegate get delegate {
    final list = rows;
    return MzTableBuilderDelegate(
      rowCount: list.length,
      rowKey: (i) => list[i].id,
      indexOfRowKey: (key) {
        lookups++;
        final at = list.indexWhere((row) => row.id == key);
        return at < 0 ? null : at;
      },
      dataVersion: list,
    );
  }
}

/// Counts each person row's builds and mounts (its widget cell's state).
final class _Counts {
  _Counts(this.rows);
  final _M3Rows rows;
  final builds = <int, int>{};
  final mounts = <int, int>{};

  late final List<MzColumnNode> columns = [
    MzColumn(
      id: 'name',
      title: 'Name',
      width: const MzColumnWidth.fixed(120),
      cellBuilder: (context, cell) {
        final person = rows.rows[cell.row];
        builds[person.id] = (builds[person.id] ?? 0) + 1;
        return _Mounted(person, mounts);
      },
    ),
  ];

  void clear() {
    builds.clear();
    mounts.clear();
  }
}

class _Mounted extends StatefulWidget {
  const _Mounted(this.person, this.mounts);

  final _Person person;
  final Map<int, int> mounts;

  @override
  State<_Mounted> createState() => _MountedState();
}

class _MountedState extends State<_Mounted> {
  @override
  void initState() {
    super.initState();
    widget.mounts[widget.person.id] =
        (widget.mounts[widget.person.id] ?? 0) + 1;
  }

  @override
  Widget build(BuildContext context) => Text(widget.person.name);
}

_Person _person(int id, {String? name}) => _Person(id, name ?? 'p$id');

// --- Helpers from mz_sliver_table_mount_over_frames_test.dart ---
final _columns = <MzColumnNode>[
  const MzColumn(
    id: 'name',
    title: 'Name',
    width: MzColumnWidth.fixed(150),
    text: nameOf,
  ),
  MzColumn(
    id: 'widget',
    title: 'Widget',
    width: const MzColumnWidth.fixed(150),
    cellBuilder: (context, cell) => Text('w${cell.row}'),
  ),
];

Widget _table({
  bool mountOverFrames = false,
  int rows = 1000,
  ScrollController? controller,
  MzTablePerformance performance = const MzTablePerformance(),
}) => MzTable.builder(
  rowCount: rows,
  columns: _columns,
  itemExtent: 30,
  verticalDetails: ScrollableDetails.vertical(controller: controller),
  performance: performance,
  mountOverFrames: mountOverFrames,
);

/// The rows on screen: their index (from their widget cell), with their
/// place and size.
Map<int, Rect> _shown(WidgetTester tester) => {
  for (final row in dataRowsOnScreen(tester))
    rowIndexOf(row): row.localToGlobal(Offset.zero) & row.size,
};

/// The index of a data row on screen, read from its widget cell.
int rowIndexOf(RenderObject row) {
  int? index;
  void visit(RenderObject child) {
    if (child is RenderParagraph) {
      index ??= int.tryParse(child.text.toPlainText().substring(1));
    }
    child.visitChildren(visit);
  }

  row.visitChildren(visit);
  return index!;
}

/// Mount pacing over frames is off while a screen reader is on (the rows
/// on screen and the cache area mount at once), so
/// these tests run without one.
void _testWidgets(String description, WidgetTesterCallback callback) =>
    testWidgets(description, semanticsEnabled: false, callback);
