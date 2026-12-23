import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/action_cost_budgets.dart' show ActionKeys;
import '../support/action_table.dart' show MatrixRows;
import '../support/counting_delegate.dart';
import '../support/edit_harness.dart';
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  group('mz sliver table cost', () {
    for (final (:name, :columns, :theme, :bands) in _scenes) {
      for (final sliver in [false, true]) {
        final form = '${sliver ? 'sliver' : 'box'}$name';
        Future<
          ({ScrollController down, ScrollController side, DelegateCalls calls})
        >
        mount(WidgetTester tester) {
          _minimizedReads = 0;
          return _mount(tester, sliver: sliver, columns: columns, theme: theme);
        }

        testWidgets('$form: mount reads only the rows it shows', (
          tester,
        ) async {
          final calls = DelegateCalls();
          final p = await measureFrame(tester, () async {
            final t = await mount(tester);
            calls
              ..rowKindAt = t.calls.rowKindAt
              ..rowKey = t.calls.rowKey;
          }, rows: tableRows);
          final rows = _mounted();
          // 900 / 30 rows on screen plus the cache area: never all 100k.
          expect(rows, lessThan(100));
          expect(calls.rowKindAt, lessThanOrEqualTo(rows));
          expect(calls.rowKey, lessThanOrEqualTo(2 * rows));
          // Each row reads the texts of its window's columns once.
          expect(p.text, lessThanOrEqualTo(rows * 16));
        });

        testWidgets('$form: a 5px scroll builds and lays out no row', (
          tester,
        ) async {
          final t = await mount(tester);
          final p = await measureFrame(
            tester,
            () async => t.down.jumpTo(5),
            rows: tableRows,
          );

          expect(p.rowBuilds, 0);
          expect(p.rowLayouts, 0);
          expect(p.text, 0);
        });

        testWidgets('$form: a 10-row scroll builds only the new rows', (
          tester,
        ) async {
          final t = await mount(tester);
          final p = await measureFrame(
            tester,
            () async => t.down.jumpTo(10 * rowH),
            rows: tableRows,
          );
          expect(p.rowBuilds, lessThanOrEqualTo(10));
          expect(p.rowLayouts, lessThanOrEqualTo(10));
        });

        testWidgets(
          '$form: a jump to the middle reads only the rows it shows',
          (tester) async {
            final t = await mount(tester);
            t.calls.reset();
            final p = await measureFrame(
              tester,
              () async => t.down.jumpTo(rowCountBig / 2 * rowH),
              rows: tableRows,
            );
            final rows = _mounted();
            expect(p.rowBuilds, lessThanOrEqualTo(rows));
            expect(t.calls.rowKindAt, lessThanOrEqualTo(rows));
          },
        );

        // From 10 to 50px no column crosses an edge of the window (the
        // view and the 200px column cache extent, its end from 1685 to
        // 1725): of the 125-wide columns, and of the 44-wide strips' scene
        // (a column starts at 1676).
        testWidgets('$form: a short sideways scroll only paints the rows', (
          tester,
        ) async {
          final t = await mount(tester);
          t.side.jumpTo(10);
          await tester.pump();
          final p = await measureFrame(
            tester,
            () async => t.side.jumpTo(50),
            rows: tableRows,
          );
          expect(p.rowBuilds, 0);
          expect(p.rowLayouts, 0);
          expect(p.text, 0);
          // One repaint per row on screen (the header and footer included).
          expect(p.rowPaints, lessThanOrEqualTo(_mounted() + 2 + bands));
        });

        testWidgets('$form: a long sideways scroll lays each row out once', (
          tester,
        ) async {
          final t = await mount(tester);
          final p = await measureFrame(
            tester,
            () async => t.side.jumpTo(2000),
            rows: tableRows,
          );
          final rows = _mounted() + 1 + bands;
          expect(p.rowBuilds, 0);
          expect(p.rowLayouts, lessThanOrEqualTo(rows));
          // Each row reads the cells of its new window once: at most 17
          // columns of 125 in 1600 plus the cache on both sides.
          expect(p.text, lessThanOrEqualTo(rows * 17));
          // A minimized column shows a strip: its cells read no text.
          expect(_minimizedReads, columns == _minimized ? 0 : greaterThan(0));
        });

        testWidgets('$form: the same inputs again update no row (R12)', (
          tester,
        ) async {
          await mount(tester);
          final widget = tester.widget(find.byType(MaterialApp));
          final p = await measureFrame(
            tester,
            () => tester.pumpWidget(widget),
            rows: tableRows,
          );
          expect(p.rowBuilds, 0);
          expect(p.rowLayouts, 0);
          expect(p.rowPaints, 0);
          expect(p.text, 0);
        });
      }
    }

    // Widget cells: each is a repaint boundary (as a list's children are),
    // so a sideways scroll moves the cells' layers, and builds, lays out and
    // paints only the cells that come into the window.
    for (final sliver in [false, true]) {
      final form = sliver ? 'sliver' : 'box';

      testWidgets('$form: a sideways scroll inside the window paints no '
          'widget cell', (tester) async {
        final t = await _mount(tester, sliver: sliver, columns: _widgetColumns);
        // From 30 to 70px no column crosses either the viewport edge (1505 to
        // 1545, inside c13=[1500, 1625]) or the cache edge (1705 to 1745,
        // inside c14=[1625, 1750]): off-screen cache cells do not paint until
        // they enter view (matching RenderSliverMultiBoxAdaptor), and visible
        // widget cells only move their RepaintBoundary layers.
        t.side.jumpTo(30);
        await tester.pump();
        _WidgetCell.builds = 0;
        final before = _pictures(tester);
        final p = await measureFrame(
          tester,
          () async => t.side.jumpTo(70),
          rows: tableRows,
        );
        final recorded = _pictures(tester).difference(before).length;
        expect(_WidgetCell.builds, 0);
        expect(p.rowBuilds, 0);
        expect(p.layouts, 0);
        expect(p.text, 0);
        // The rows on screen repaint their own drawing (each with its
        // shape, the header included); no widget cell paints, and their
        // layers are only moved.
        expect(p.rowPaints, lessThanOrEqualTo(_mounted() + 2));
        // The cell's semantics tag (its words and tap target too) is its
        // repaint boundary: one render object per cell.
        expect(p.paintTypes['_RenderMzCellSemantics'], isNull);
        expect(p.paintTypes['RenderParagraph'], isNull);
        // A row's own drawing stays in three pictures (under the body's
        // widget cells, between them and the pinned ones, over those), not
        // one per widget cell: the cells' pictures are kept.
        expect(recorded, lessThanOrEqualTo(3 * p.rowPaints));
      });

      testWidgets('$form: a sideways scroll by one column builds and lays out '
          'only the entering cells', (tester) async {
        final t = await _mount(tester, sliver: sliver, columns: _widgetColumns);
        _WidgetCell.builds = 0;
        _formatReads = 0;
        final window = renderRow(tester, dataRow(0)).debugWindow.toSet();
        final p = await measureFrame(
          tester,
          () async => t.side.jumpTo(125),
          rows: tableRows,
        );
        // One column comes into each data row at the end of the column
        // cache: the columns that come in are
        // built and laid out (their semantics tags, which are their repaint
        // boundaries, and texts), and nothing else is, the cells already
        // shown kept as they were.
        final entering = renderRow(
          tester,
          dataRow(0),
        ).debugWindow.toSet().difference(window).length;
        expect(entering, inInclusiveRange(1, 4));
        final rows = _mounted();
        // Every mounted row builds them, a row of the cache band too, as a
        // list's cache-extent children are built rows.
        final shown = dataRowsOnScreen(tester).length;
        expect(shown, lessThan(rows));
        expect(_WidgetCell.builds, rows * entering);
        // Every row reads the style of the entering cells only.
        expect(_formatReads, rows * entering);
        expect(p.rowBuilds, 0);
        expect(p.rowLayouts, rows + 1);
        expect(p.layoutTypes['_RenderMzCellSemantics'], rows * entering);
        expect(p.layoutTypes['RenderParagraph'], rows * entering);
        expect(p.layouts, p.rowLayouts + 2 * rows * entering);
        // Only the entering cells paint (the rows on screen's).
        final painted = p.paintTypes['_RenderMzCellSemantics'];
        expect(painted, lessThanOrEqualTo(shown * entering));
        expect(p.paintTypes['RenderParagraph'], painted);
      });
    }
  });

  group('mz sliver table columns cost', () {
    testWidgets('a parent rebuild with columns written in build updates the '
        'rows on screen alone', (tester) async {
      final calls = DelegateCalls();
      await pumpBigTable(
        tester,
        Host(
          builder: (context, host) => MzTable(
            delegate: CountingDelegate(bigRows, calls),
            columns: bigTableColumns(),
          ),
        ),
      );
      final host = tester.state<HostState>(find.byType(Host));
      calls.reset();
      late Probe p;
      final built = await listBuildsDuring(() async {
        p = await measureFrame(
          tester,
          () async => host.update(),
          rows: tableRows,
        );
      });
      // The data rows held, each of which reads its key once more after
      // the build (contract A1).
      final mounted = mountedDataRows().length;
      await unmount(tester);
      expect(built, lessThanOrEqualTo(mounted + 2));
      // The rows on screen (and the list's cache area) update their render
      // objects, lay out once and read their window's texts once (R13).
      expect(p.rowBuilds, lessThanOrEqualTo(visibleRows + 16));
      expect(p.rowLayouts, lessThanOrEqualTo(visibleRows + 16));
      expect(p.text, lessThanOrEqualTo((visibleRows + 16) * 16));
      // Each mounted row, as the list builds it, reads its key and its kind
      // (A1's bound: O(rows on screen)).
      // The delegate has no dataVersion, so the new object starts the
      // whole-list pass, which finds each mounted row again by its key
      // (`indexOfRowKey`), as `findChildIndexCallback` does.
      expect(
        calls.total - calls.rowKindAt - calls.rowKey - calls.indexOfRowKey,
        0,
        reason: '$calls',
      );
      expect(calls.indexOfRowKey, lessThanOrEqualTo(mounted), reason: '$calls');
      expect(calls.rowKey, lessThanOrEqualTo(mounted), reason: '$calls');
      expect(calls.rowKindAt, lessThanOrEqualTo(mounted), reason: '$calls');
    });

    testWidgets('new callbacks show in the rows', (tester) async {
      var suffix = '';
      final down = ScrollController();
      addTearDown(down.dispose);
      await pumpBigTable(
        tester,
        Host(
          builder: (context, host) => MzTable(
            // The legacy MzTable.list's revision: the row's item.
            delegate: MzTableBuilderDelegate(
              rowCount: rowCountBig,
              rowKey: (i) => bigRows[i].id,
              indexOfRowKey: (key) => key as int,
            ),
            verticalDetails: ScrollableDetails.vertical(controller: down),
            columns: [
              MzColumn(
                id: 'name',
                width: const MzColumnWidth.fixed(200),
                text: (i) => 'row ${bigRows[i].id}$suffix',
              ),
            ],
          ),
        ),
      );
      final host = tester.state<HostState>(find.byType(Host));
      final built = await listBuildsDuring(() async {
        host.update(() => suffix = '!');
        await tester.pump();
      });
      // Every mounted row updates (contract A5), none off screen.
      expect(built, lessThanOrEqualTo(mountedDataRows().length + 2));
      expect(columnTexts(tester, 'name').first, 'row 0!');
      // A row the scroll brings shows the new callback.
      down.jumpTo(rowH * 1000);
      await tester.pump();
      final shown = columnTexts(tester, 'name').contains('row 1000!');
      await unmount(tester);
      expect(shown, isTrue);
    });

    testWidgets('a column whose shape changes lays the rows out', (
      tester,
    ) async {
      var width = 120.0;
      await pumpBigTable(
        tester,
        Host(
          builder: (context, host) => MzTable(
            delegate: CountingDelegate(bigRows, DelegateCalls()),
            columns: [
              MzColumn(
                id: 'c0',
                width: MzColumnWidth.fixed(width),
                text: (r) => bigRows[r].at(0),
              ),
            ],
          ),
        ),
      );
      final host = tester.state<HostState>(find.byType(Host));
      final p = await measureFrame(tester, () async {
        host.update(() => width = 140);
      }, rows: tableRows);
      await unmount(tester);
      expect(p.rowLayouts, greaterThan(0));
    });
  });

  group('mz sliver table frame cost', () {
    final budget = visibleRows * 8;

    for (final semantics in [false, true]) {
      testWidgets('vertical scroll (semantics $semantics): ~1.3 rows built '
          'and read per frame', (tester) async {
        final handle = semantics ? tester.ensureSemantics() : null;
        final calls = DelegateCalls();
        final v = ScrollController();
        addTearDown(v.dispose);
        await pumpBigTable(tester, _table(calls, down: v));
        calls.reset();
        final p = await measureFrames(tester, 20, (i) async {
          v.jumpTo(v.offset + 40);
        }, rows: tableRows);
        await unmount(tester);
        handle?.dispose();
        expect(p.rowBuilds / 20, lessThan(2));
        expect(calls.total / 20, lessThan(8), reason: '$calls');
        // About 15 cells of each new row (the column window).
        expect(p.text / 20, lessThan(32));
      });

      testWidgets('sideways scroll (semantics $semantics): no row built, '
          'nothing read', (tester) async {
        final handle = semantics ? tester.ensureSemantics() : null;
        final calls = DelegateCalls();
        final h = ScrollController();
        addTearDown(h.dispose);
        await pumpBigTable(tester, _table(calls, side: h));
        calls.reset();
        final p = await measureFrames(tester, 20, (i) async {
          h.jumpTo(h.offset + 40);
        }, rows: tableRows);
        await unmount(tester);
        handle?.dispose();
        expect(p.rowBuilds, 0);
        expect(calls.total, 0, reason: '$calls');
      });
    }

    testWidgets('a parent rebuild with the same rows reads only the rows on '
        'screen', (tester) async {
      final calls = DelegateCalls();
      await pumpBigTable(
        tester,
        Host(builder: (context, host) => _table(calls)),
      );
      final host = tester.state<HostState>(find.byType(Host));
      calls.reset();
      final p = await measureFrame(
        tester,
        () async => host.update(),
        rows: tableRows,
      );
      // The data rows held, each of which reads its key once more after
      // the build (contract A1).
      final mounted = mountedDataRows().length;
      await unmount(tester);
      expect(p.rowBuilds, 0);
      // Each mounted row, as the table's build updates it, reads its key
      // and its kind (A1's bound: O(rows on screen)).
      // The delegate has no dataVersion, so the new object starts the
      // whole-list pass, which finds each mounted row again by its key
      // (`indexOfRowKey`), as `findChildIndexCallback` does.
      expect(
        calls.total - calls.rowKindAt - calls.rowKey - calls.indexOfRowKey,
        0,
        reason: '$calls',
      );
      expect(calls.indexOfRowKey, lessThanOrEqualTo(mounted), reason: '$calls');
      expect(calls.rowKey, lessThanOrEqualTo(mounted), reason: '$calls');
      expect(calls.rowKindAt, lessThanOrEqualTo(mounted), reason: '$calls');
    });

    testWidgets('MzTable.builder parent rebuild: the shown rows build again '
        '(no row revision), each read once', (tester) async {
      var reads = 0;
      await pumpBigTable(
        tester,
        Host(
          builder: (context, host) => MzTable.builder(
            rowCount: rowCountBig,
            rowKey: (i) {
              reads++;
              return bigRows[i].id;
            },
            columns: _cols,
          ),
        ),
      );
      final host = tester.state<HostState>(find.byType(Host));
      reads = 0;
      final p = await measureFrame(
        tester,
        () async => host.update(),
        rows: tableRows,
      );
      await unmount(tester);
      expect(p.rowBuilds, lessThanOrEqualTo(visibleRows + 16));
      expect(reads, lessThan(budget));
    });

    testWidgets(
      'a scroll through scrolled-past groups reads O(1) row kinds per '
      'frame',
      (tester) async {
        final calls = DelegateCalls();
        // A group row every 50 rows, within the big rows the cells read.
        final entries = <Object>[
          for (var g = 0; g < rowCountBig ~/ 51; g++) ...[
            MzTableGroup(
              key: 'g$g',
              columnId: 'c0',
              value: 'g$g',
              depth: 0,
              count: 50,
              collapsed: false,
            ),
            ...bigRows.skip(g * 50).take(50),
          ],
        ];
        await pumpBigTable(
          tester,
          MzTable(
            delegate: _KindCount(
              entries,
              calls,
              keys: ActionKeys.keyed,
              index: {
                for (var i = 0; i < entries.length; i++)
                  if (entries[i] case final PRow r) r.id: i,
              },
              starts: [
                for (var i = 0; i < entries.length; i++)
                  if (entries[i] is MzTableGroup) i,
              ],
            ),
            columns: _cols,
            grouping: const MzTableGrouping(),
          ),
        );
        final v = scrollOf(tester, Axis.vertical);
        _KindCount.kinds = 0;
        final p = await measureFrames(tester, 40, (i) async {
          v.jumpTo(v.pixels + 40);
        }, rows: tableRows);
        final kinds = _KindCount.kinds;
        await unmount(tester);
        expect(p.rowBuilds / 40, lessThan(2));
        // The legacy count: rowKindAt alone (the shared delegate also counts
        // its groupAt and groupRowOf as kind reads).
        expect(kinds / 40, lessThan(4), reason: '$kinds');
      },
    );
  });

  group('mz sliver table grouped changes cost', () {
    for (final sliver in [false, true]) {
      for (final grouped in [true, false]) {
        for (final MapEntry(key: name, value: edit) in _edits.entries) {
          if (!grouped && name == 'collapse a group') continue;
          testWidgets('$name in a ${grouped ? 'grouped' : 'flat'} 100k table '
              '(sliver $sliver) reads '
              '${grouped ? 'each row kind once' : 'O(visible) row kinds'}', (
            tester,
          ) async {
            final calls = DelegateCalls();
            var entries = grouped ? _m3Grouped() : List<Object>.of(bigRows);
            final grouping = grouped ? const MzTableGrouping() : null;
            Widget table(MzTableDelegate d) => sliver
                ? CustomScrollView(
                    slivers: [
                      MzSliverTable(
                        delegate: d,
                        columns: _m3Cols,
                        grouping: grouping,
                      ),
                    ],
                  )
                : MzTable(delegate: d, columns: _m3Cols, grouping: grouping);
            await pumpBigTable(
              tester,
              Host(builder: (context, host) => table(_rows(entries, calls))),
            );
            final host = tester.state<HostState>(find.byType(Host));
            final next = edit(entries);
            calls.reset();
            await measureFrame(
              tester,
              () async => host.update(() => entries = next),
              rows: tableRows,
            );
            await unmount(tester);
            // Grouped, the sections and the offsets come from one pass over
            // the new rows.
            expect(
              calls.rowKindAt,
              lessThan(visibleRows * 8 + (grouped ? next.length : 0)),
              reason: '$calls',
            );
          });
        }
      }
    }
  });

  group('mz sliver table key search cost', () {
    testWidgets('after the edited row moved, typing searches no key again', (
      tester,
    ) async {
      var reads = 0;
      await tester.pumpWidget(_Host(onKeyRead: () => reads++));
      final host = tester.state<_HostState>(find.byType(_Host));
      await tapCell(tester, 2, 'a');
      await sendKey(tester, LogicalKeyboardKey.f2);
      expect(editorField, findsOneWidget);
      // ignore: invalid_use_of_protected_member
      host.setState(
        () => host.ids = [for (var i = 0; i < 1000; i++) -1 - i, ...host.ids],
      );
      await tester.pump();
      await tester.pump();
      reads = 0;
      for (final ch in ['x', 'y', 'z']) {
        await tester.sendKeyEvent(
          LogicalKeyboardKey(ch.codeUnitAt(0)),
          character: ch,
        );
        await tester.pump();
      }
      expect(reads, lessThan(100), reason: '$reads key reads for 3 keys');
    });
  });
}

/// Rows that count the table's reads of them.
class _CountedRows extends MzTableDelegate {
  _CountedRows(this.calls);

  final DelegateCalls calls;

  @override
  int get rowCount => rowCountBig;

  @override
  MzTableRowKind rowKindAt(int index) {
    calls.rowKindAt++;
    return MzTableRowKind.row;
  }

  @override
  Object? rowKey(int index) {
    calls.rowKey++;
    return bigRows[index].id;
  }

  @override
  int? indexOfRowKey(Object key) {
    calls.indexOfRowKey++;
    return key as int;
  }
}

/// The reads of a minimized column's text: none is ever wanted.
int _minimizedReads = 0;

String _text(int row, int column) {
  Calls.text++;
  if (column % 4 == 3) _minimizedReads++;
  return bigRows[row].at(column);
}

final _columns = <MzColumnNode>[
  for (var c = 0; c < columnCountBig; c++)
    MzColumn(
      id: 'c$c',
      title: 'Column $c',
      width: const MzColumnWidth.fixed(125),
      pin: c == 0 ? MzColumnPin.leading : MzColumnPin.none,
      text: (row) => _text(row, c),
    ),
];

/// The columns under two levels of groups, uneven so that spanned bands
/// raise cells: after the pinned first column, each block of eight under
/// a group, its first four under a nested one.
final _grouped = <MzColumnNode>[
  _columns.first,
  for (var b = 1; b + 8 <= columnCountBig; b += 8)
    MzColumnGroup(
      id: 'g$b',
      label: 'Group $b',
      children: [
        MzColumnGroup(
          id: 'h$b',
          label: 'Nested $b',
          children: _columns.sublist(b, b + 4),
        ),
        ..._columns.sublist(b + 4, b + 8),
      ],
    ),
  ..._columns.sublist(1 + (columnCountBig - 1) ~/ 8 * 8),
];

/// Every fourth column minimized (c3, c7, ...).
final _minimized = <MzColumnNode>[
  for (final (i, c) in _columns.indexed)
    if (i % 4 == 3) (c as MzColumn).copyWith(minimized: true) else c,
];

/// A widget cell that counts its builds; its text paints in a
/// `RenderParagraph`, so the probe's paints and layouts of that type are
/// the widget cells' (the row paints its own texts itself).
class _WidgetCell extends StatelessWidget {
  const _WidgetCell(this.label);

  final String label;

  static int builds = 0;

  @override
  Widget build(BuildContext context) {
    builds++;
    return Text(label);
  }
}

/// The reads of the widget columns' per-cell format, as the row reads
/// a cell's style.
int _formatReads = 0;

MzCellStyle? _format(int row) {
  _formatReads++;
  return null;
}

/// [_columns]'s widths and pin, every cell a [_WidgetCell].
final _widgetColumns = <MzColumnNode>[
  for (var c = 0; c < columnCountBig; c++)
    MzColumn(
      id: 'c$c',
      title: 'Column $c',
      width: const MzColumnWidth.fixed(125),
      pin: c == 0 ? MzColumnPin.leading : MzColumnPin.none,
      cellFormat: _format,
      cellBuilder: (context, cell) => _WidgetCell('${cell.row}:$c'),
    ),
];

/// The picture layers [tester]'s tree draws.
Set<PictureLayer> _pictures(WidgetTester tester) =>
    tester.layers.whereType<PictureLayer>().toSet();

/// A scene of the guards: its columns, its theme and the band rows it
/// adds above the header.
typedef _Scene = ({
  String name,
  List<MzColumnNode> columns,
  MzTableThemeData? theme,
  int bands,
});

final _scenes = <_Scene>[
  (name: '', columns: _columns, theme: null, bands: 0),
  for (final layout in MzBandLayout.values)
    (
      name: ' (${layout.name} bands)',
      columns: _grouped,
      theme: MzTableThemeData(
        headerCellTheme: MzTableHeaderCellThemeData(bandLayout: layout),
      ),
      bands: 2,
    ),
  (
    name: ' (minimized columns)',
    columns: _minimized,
    theme: const MzTableThemeData(
      pinTheme: MzTablePinThemeData(minimizedFill: Color(0xFFDDE3EA)),
    ),
    bands: 0,
  ),
];

Future<({ScrollController down, ScrollController side, DelegateCalls calls})>
_mount(
  WidgetTester tester, {
  bool sliver = false,
  List<MzColumnNode>? columns,
  MzTableThemeData? theme,
}) async {
  columns ??= _columns;
  final calls = DelegateCalls();
  final delegate = _CountedRows(calls);
  final down = ScrollController();
  final side = ScrollController();
  addTearDown(down.dispose);
  addTearDown(side.dispose);
  final horizontal = ScrollableDetails.horizontal(controller: side);
  final table = sliver
      ? CustomScrollView(
          controller: down,
          slivers: [
            MzSliverTable(
              delegate: delegate,
              columns: columns,
              itemExtent: rowH,
              horizontalDetails: horizontal,
            ),
          ],
        )
      : MzTable(
          delegate: delegate,
          columns: columns,
          itemExtent: rowH,
          horizontalDetails: horizontal,
          verticalDetails: ScrollableDetails.vertical(controller: down),
        );
  await pumpApp(
    tester,
    theme == null ? table : MzTableTheme(data: theme, child: table),
    size: viewSize,
  );
  return (down: down, side: side, calls: calls);
}

/// The data rows mounted (on screen and in the list's cache area).
int _mounted() => find
    .byWidgetPredicate((w) => w is RawMzTableRow && w.role.name == 'data')
    .evaluate()
    .length;

// --- Helpers from mz_sliver_table_frame_cost_test.dart ---
final _cols = bigTableColumns();

Widget _table(
  DelegateCalls calls, {
  ScrollController? down,
  ScrollController? side,
}) => MzTable(
  delegate: CountingDelegate(bigRows, calls),
  columns: _cols,
  verticalDetails: ScrollableDetails.vertical(controller: down),
  horizontalDetails: ScrollableDetails.horizontal(controller: side),
);

/// [MatrixRows] counting its rowKindAt calls alone, as the legacy
/// grouped delegate counted them.
class _KindCount extends MatrixRows {
  _KindCount(
    super.entries,
    super.calls, {
    required super.keys,
    required super.index,
    required super.starts,
  });

  static int kinds = 0;

  @override
  MzTableRowKind rowKindAt(int index) {
    kinds++;
    return super.rowKindAt(index);
  }
}

// --- Helpers from mz_sliver_table_grouped_changes_cost_test.dart ---
final _m3Cols = bigTableColumns();

MzTableGroup _group(int g, {required bool collapsed}) => MzTableGroup(
  key: 'g$g',
  columnId: 'c0',
  value: 'g$g',
  depth: 0,
  count: 100,
  collapsed: collapsed,
);

/// A group row every 100 rows.
List<Object> _m3Grouped() => [
  for (var g = 0; g < rowCountBig ~/ 100; g++) ...[
    _group(g, collapsed: false),
    ...bigRows.skip(g * 100).take(100),
  ],
];

final Map<String, List<Object> Function(List<Object>)> _edits = {
  'remove 45 rows': (e) => [...e]..removeRange(5, 50),
  // Group 1 sits at entry 101 (group 0: entry 0, its rows 1..100).
  'collapse a group': (e) => [...e]
    ..removeRange(101, 202)
    ..insert(101, _group(1, collapsed: true)),
  'append a row': (e) => [...e, PRow(rowCountBig)],
  'insert a row at the top': (e) => [...e]..insert(1, PRow(rowCountBig + 1)),
};

/// [entries]'s delegate, keyed with a key index (the data layer's own,
/// as its group starts, made outside the counts), counting into [calls].
MatrixRows _rows(List<Object> entries, DelegateCalls calls) => MatrixRows(
  entries,
  calls,
  keys: ActionKeys.keyed,
  index: {
    for (var i = 0; i < entries.length; i++)
      if (entries[i] case final PRow r) r.id: i,
  },
  starts: [
    for (var i = 0; i < entries.length; i++)
      if (entries[i] is MzTableGroup) i,
  ],
);

// --- Helpers from mz_sliver_table_key_search_cost_test.dart ---
class _Host extends StatefulWidget {
  const _Host({required this.onKeyRead});

  final VoidCallback onKeyRead;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  List<int> ids = [for (var i = 0; i < 2000; i++) i];

  late final List<MzColumnNode> columns = [
    for (final id in ['a', 'b', 'c'])
      MzColumn(
        id: id,
        title: id.toUpperCase(),
        width: const MzColumnWidth.fixed(100),
        text: (i) => '$id${ids[i]}',
        editor: textEditor,
      ),
  ];

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 500,
          height: 400,
          child: MzTable.builder(
            rowCount: ids.length,
            rowKey: (i) {
              widget.onKeyRead();
              return ids[i];
            },
            dataVersion: ids,
            itemExtent: 30,
            columns: columns,
            editing: MzTableEditing(onEdit: (_) {}),
          ),
        ),
      ),
    ),
  );
}
