import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/clipboard_harness.dart';
import '../support/counting_delegate.dart';
import '../support/edit_harness.dart';
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

// 2 columns of 100 px, rows of 40 px under a 40 px header.
Offset _s2Cell(int row, int column) =>
    Offset(column * 100 + 50, 40 + row * 40 + 20);

/// Records what the clipboard channel is given.
List<String?> _s2MockClipboard(WidgetTester tester) {
  final copied = <String?>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String?);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return copied;
}

/// [CountingDelegate] under one group row (index 0): data row i is at
/// index i + 1.
class _S2Grouped extends CountingDelegate {
  _S2Grouped(super.rows, super.calls);

  @override
  int get rowCount => rows.length + 1;

  @override
  MzTableRowKind rowKindAt(int index) {
    calls.rowKindAt++;
    return index == 0
        ? const MzTableRowKind.group(level: 0)
        : MzTableRowKind.row;
  }

  @override
  Object? rowKey(int index) {
    calls.rowKey++;
    return index == 0 ? 'g' : rows[index - 1].id;
  }

  @override
  int? indexOfRowKey(Object key) {
    calls.indexOfRowKey++;
    return key is int && key >= 0 && key < rows.length ? key + 1 : null;
  }

  @override
  int? groupRowOf(int index) => index == 0 ? null : 0;

  @override
  MzTableGroup? groupAt(int index) => index == 0
      ? MzTableGroup(
          key: 'g',
          columnId: 'c0',
          value: 'g',
          depth: 0,
          count: rows.length,
          collapsed: false,
        )
      : null;
}

final _s3Linux = TargetPlatformVariant.only(TargetPlatform.linux);

Future<void> _s3Key(WidgetTester tester, LogicalKeyboardKey k) async {
  await tester.sendKeyEvent(k);
  await tester.pump();
  await tester.pump();
}

Future<void> _s3Command(WidgetTester tester, LogicalKeyboardKey k) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await _s3Key(tester, k);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}

/// Taps the cell of column [id] in data row [row].
Future<void> _s3TapCell(WidgetTester tester, int row, Object id) async {
  await tester.tapAt(cellRect(tester, dataRow(row), id)!.center);
  await tester.pump(kDoubleTapTimeout);
}

/// Records what the clipboard channel is given; [answer] holds its reply.
String? _s3MockClipboard(
  WidgetTester tester, {
  Future<void> Function()? answer,
}) {
  String? copied;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
        await answer?.call();
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return copied;
}

/// The feature columns, by name: each adds one leading column.
enum _S5Feature { checkbox, rowNumber, handle }

const _s5RowHeight = 30.0;

final _s5Columns = <MzColumnNode>[
  for (var c = 0; c < 3; c++)
    MzColumn(
      id: c,
      title: 'C$c',
      width: const MzColumnWidth.fixed(100),
      text: (r) => 'r$r c$c',
    ),
];

final _s6Columns = <MzColumnNode>[
  for (var c = 0; c < 3; c++)
    MzColumn(
      id: c,
      title: 'C$c',
      width: const MzColumnWidth.fixed(100),
      text: (r) => 'r$r c$c',
    ),
];

void main() {
  group('mz_table_clipboard_test', () {
    test('a cut is reported with onCut or onClear, else it only copies', () {
      expect(const MzTableClipboard().reportsCut, isFalse);
      expect(MzTableClipboard(onCut: (_) {}).reportsCut, isTrue);
      expect(MzTableClipboard(onClear: (_) {}).reportsCut, isTrue);
    });

    test('settings are compared by identity, not by their fields', () {
      // Blueprint §1: a different object means "recompute", never "equal
      // content, so skip" (no operator ==, as SliverChildBuilderDelegate).
      void paste(MzCellPaste _) {}
      final clipboard = MzTableClipboard(onPaste: paste, copyHeaders: true);
      expect(clipboard, clipboard);
      expect(
        MzTableClipboard(onPaste: paste, copyHeaders: true),
        isNot(MzTableClipboard(onPaste: paste, copyHeaders: true)),
      );
    });

    test('the reports say what they hold', () {
      const range = MzCellRange(0, 'a', 1, 'b');
      expect(
        const MzCellPaste(
          row: 2,
          column: 'a',
          values: [
            ['x'],
          ],
        ).toString(),
        'MzCellPaste(2, a, 1 lines)',
      );
      expect(
        const MzCellCut(
          [range],
          [
            ['a'],
          ],
        ).toString(),
        'MzCellCut(1 ranges)',
      );
      expect(const MzCellClear([range]).ranges.single, range);
      expect(const MzCellClear([range]).toString(), 'MzCellClear(1 ranges)');
    });

    test('debugFillProperties reports callbacks and copyHeaders', () {
      final clip = MzTableClipboard(
        onPaste: (_) {},
        onCut: (_) {},
        onClear: (_) {},
        copyHeaders: true,
      );
      expect(clip.toString(), contains('has onPaste'));
      expect(clip.toString(), contains('has onCut'));
      expect(clip.toString(), contains('has onClear'));
      expect(clip.toString(), contains('copyHeaders: true'));
    });
  });
  group('mz_table_clipboard_tsv_test', () {
    group('mzParseTsv', () {
      test('tabs split cells, newlines (LF or CRLF) split rows', () {
        expect(mzParseTsv('a\tb\nc\td'), [
          ['a', 'b'],
          ['c', 'd'],
        ]);
        expect(mzParseTsv('a\tb\r\nc\td\r\n'), [
          ['a', 'b'],
          ['c', 'd'],
        ]);
      });

      test('a quoted cell holds tabs, newlines and doubled quotes', () {
        expect(mzParseTsv('"a\tb"\t"c\nd"\t"say ""hi"""'), [
          ['a\tb', 'c\nd', 'say "hi"'],
        ]);
      });

      test('a quote never closed is text', () {
        expect(mzParseTsv('"open\tx\ny'), [
          ['"open', 'x'],
          ['y'],
        ]);
      });
    });

    group('mzToTsv', () {
      test('quotes cells with tabs, newlines or quotes, and reads back', () {
        final rows = [
          ['plain', 'a\tb'],
          ['line\nbreak', 'q"uote'],
        ];
        final text = mzToTsv(rows);
        expect(text, 'plain\t"a\tb"\n"line\nbreak"\t"q""uote"');
        expect(mzParseTsv(text), rows);
      });

      test('a last row of one blank cell ends in a newline', () {
        final rows = [
          ['a'],
          [''],
        ];
        expect(mzParseTsv(mzToTsv(rows)), rows);
      });
    });

    group('mzFillRange', () {
      test('one value fills the range', () {
        expect(
          mzFillRange(
            [
              ['x'],
            ],
            height: 2,
            width: 3,
          ),
          [
            ['x', 'x', 'x'],
            ['x', 'x', 'x'],
          ],
        );
      });

      test('a block repeats over an exact multiple of it', () {
        expect(
          mzFillRange(
            [
              ['a', 'b'],
            ],
            height: 2,
            width: 4,
          ),
          [
            ['a', 'b', 'a', 'b'],
            ['a', 'b', 'a', 'b'],
          ],
        );
      });

      test('otherwise it pastes once', () {
        final block = [
          ['a', 'b'],
          ['c', 'd'],
        ];
        expect(mzFillRange(block, height: 3, width: 2), same(block));
        expect(mzFillRange(block, height: 1, width: 1), same(block));
      });
    });
  });
  group('mz_table_clipboard_events_test', () {
    group('events', () {
      late List<MzCellCut> cuts;
      late List<MzCellClear> clears;
      late MzTableController controller;
      setUp(() {
        cuts = [];
        clears = [];
        controller = MzTableController();
      });
      tearDown(() => controller.dispose());

      Future<void> pump(WidgetTester tester) async {
        _s2MockClipboard(tester);
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 400,
                child: MzTableTheme.merge(
                  data: const MzTableThemeData(dataRowHeight: 40),
                  child: MzTable.builder(
                    rowCount: 6,
                    rowKey: (i) => i,
                    itemExtent: 40,
                    controller: controller,
                    navigation: const MzTableNavigation.cells(),
                    columns: [
                      for (final id in ['a', 'b'])
                        MzColumn(
                          id: id,
                          width: const MzColumnWidth.fixed(100),
                          text: (i) => '$id$i',
                        ),
                    ],
                    clipboard: MzTableClipboard(
                      onCut: cuts.add,
                      onClear: clears.add,
                    ),
                    selection: const MzTableSelection.cells(),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      Future<void> select(WidgetTester tester) async {
        final gesture = await tester.startGesture(
          _s2Cell(1, 0),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await gesture.moveTo(_s2Cell(2, 1));
        await tester.pump();
        await gesture.up();
        await tester.pump();
      }

      testWidgets('Delete reports one clear of the range', (tester) async {
        await pump(tester);
        await select(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.delete);
        await tester.pump();
        expect(clears.single.ranges, const [MzCellRange(1, 'a', 2, 'b')]);
        expect(cuts, isEmpty);
      });

      testWidgets('Ctrl+X reports one cut with the copied cells', (
        tester,
      ) async {
        await pump(tester);
        await select(tester);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        final cut = cuts.single;
        expect(cut.ranges, const [MzCellRange(1, 'a', 2, 'b')]);
        expect(cut.grid, [
          ['a1', 'b1'],
          ['a2', 'b2'],
        ]);
        expect(clears, isEmpty);
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      testWidgets('a range the app sets reports nothing', (tester) async {
        await pump(tester);
        controller.range.setRange(const MzCellRange(0, 'a', 1, 'b'));
        await tester.pump();
        expect(cuts, isEmpty);
        expect(clears, isEmpty);
      });
    });

    // Grouped with and without grouping settings: without them the group
    // row builds nothing, which once made the first build read every row.
    for (final (grouped, settings) in [
      (false, false),
      (true, true),
      (true, false),
    ]) {
      for (final (name, key) in [
        ('Ctrl+C', LogicalKeyboardKey.keyC),
        ('Ctrl+X', LogicalKeyboardKey.keyX),
        ('Delete', LogicalKeyboardKey.delete),
      ]) {
        testWidgets(
          '$name on 2 selected rows of 100k reads O(selected) rows'
          '${grouped ? ' (grouped${settings ? '' : ', no settings'})' : ''}',
          (tester) async {
            final copied = _s2MockClipboard(tester);
            final calls = DelegateCalls();
            final delegate = grouped
                ? _S2Grouped(bigRows, calls)
                : CountingDelegate(bigRows, calls);
            final at = grouped ? 1 : 0;
            final reported = <MzCellRange>[];
            await pumpBigTable(
              tester,
              MzTable(
                delegate: delegate,
                columns: [
                  for (var c = 0; c < columnCountBig; c++)
                    MzColumn(
                      id: 'c$c',
                      width: const MzColumnWidth.fixed(120),
                      text: (r) => r < at ? '' : bigRows[r - at].at(c),
                    ),
                ],
                grouping: settings
                    ? const MzTableGrouping(pinned: false)
                    : null,
                navigation: const MzTableNavigation.cells(),
                clipboard: MzTableClipboard(
                  onCut: (event) => reported.addAll(event.ranges),
                  onClear: (event) => reported.addAll(event.ranges),
                ),
                selection: MzTableSelection.rows(
                  selected: const MzSelectedRows({3, 5}),
                  onChanged: (_) {},
                  selectOnTap: null,
                ),
              ),
            );
            // The first build reads the kinds of a grouped table's rows once,
            // for its sections, and else the rows in view.
            expect(
              calls.total,
              lessThan(1000 + (settings ? delegate.rowCount : 0)),
              reason: '$calls',
            );
            await tester.tapAt(cellRect(tester, dataRow(1 + at), 'c1')!.center);
            await tester.pump();
            calls.reset();
            final command = key != LogicalKeyboardKey.delete;
            if (command) {
              await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
            }
            await tester.sendKeyEvent(key);
            if (command) {
              await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
            }
            await tester.pump();
            final reads = calls.rowAt + calls.rowKindAt + calls.rowKey;
            await unmount(tester);
            // A few reads per selected row and per column of their text.
            expect(reads, lessThan(100), reason: '$calls');
            if (command) {
              expect(copied.single, contains('r3 c0'));
              expect(copied.single, contains('r5 c0'));
            }
            if (key != LogicalKeyboardKey.keyC) {
              // By row index: one group row comes first when grouped.
              expect(reported, [
                MzCellRange(3 + at, 'c0', 3 + at, 'c31'),
                MzCellRange(5 + at, 'c0', 5 + at, 'c31'),
              ]);
            }
          },
          variant: TargetPlatformVariant.only(TargetPlatform.linux),
        );
      }
    }
  });
  group('mz_table_clipboard_clear_test', () {
    late List<MzCellEditEnd> edits;
    late List<MzCellRange> cleared;
    late MzTableController controller;
    setUp(() {
      edits = [];
      cleared = [];
      controller = MzTableController();
    });
    tearDown(() => controller.dispose());

    Widget table({
      MzTableSelection? selection,
      MzTableStyle? style,
      bool reported = true,
    }) => MzTable.builder(
      rowCount: 10,
      rowKey: (row) => row,
      indexOfRowKey: (key) => key as int,
      columns: editColumns,
      itemExtent: 30,
      controller: controller,
      navigation: const MzTableNavigation.cells(),
      selection: selection,
      style: style,
      clipboard: MzTableClipboard(
        onClear: reported ? (event) => cleared.addAll(event.ranges) : null,
      ),
      editing: MzTableEditing(onEdit: onCommit(edits.add)),
    );

    testWidgets('Delete on an editable cell is reported as a clear of it', (
      tester,
    ) async {
      await pumpTable(tester, table());
      await _s3TapCell(tester, 2, 'a');
      await _s3Key(tester, LogicalKeyboardKey.delete);
      expect(cleared, [const MzCellRange(2, 'a', 2, 'a')]);
      expect(edits, isEmpty, reason: 'the app clears; the table writes none');
    }, variant: _s3Linux);

    for (final cut in [false, true]) {
      testWidgets('${cut ? 'Ctrl+X' : 'Backspace'} on a range clears its '
          'cells: a clear of the range', (tester) async {
        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        await pumpTable(
          tester,
          table(selection: const MzTableSelection.cells()),
        );
        await _s3TapCell(tester, 2, 'a');
        controller.range.setRange(const MzCellRange(2, 'a', 3, 'b'));
        await tester.pump();
        if (cut) {
          await _s3Command(tester, LogicalKeyboardKey.keyX);
        } else {
          await _s3Key(tester, LogicalKeyboardKey.backspace);
        }
        expect(cleared, [const MzCellRange(2, 'a', 3, 'b')]);
        expect(edits, isEmpty);
        expect(copied, cut ? 'a2\tb2\na3\tb3' : isNull);
      }, variant: _s3Linux);
    }

    MzTableSelection checkboxSelection(Set<Object> checked) =>
        MzTableSelection.rows(
          selected: MzSelectedRows(checked),
          onChanged: (_) {},
          selectOnTap: null,
          checkboxColumn: const MzCheckboxColumn(),
        );

    testWidgets('Delete on a checkbox cell clears nothing', (tester) async {
      await pumpTable(tester, table(selection: checkboxSelection(const {})));
      await _s3TapCell(tester, 2, 'a');
      expect(controller.cursor.value?.isRow(2, 2), isTrue);
      expect(controller.cursor.value?.column, 'a');
      await _s3Key(tester, LogicalKeyboardKey.arrowLeft);
      expect(controller.cursor.value?.column, isNot('a'));
      await _s3Key(tester, LogicalKeyboardKey.delete);
      expect(cleared, isEmpty, reason: 'column a beside it keeps its value');
    }, variant: _s3Linux);

    testWidgets("Delete with checked rows reports the checked rows' cells", (
      tester,
    ) async {
      await pumpTable(tester, table(selection: checkboxSelection({5, 6})));
      await _s3TapCell(tester, 2, 'a');
      expect(controller.cursor.value?.column, 'a');
      await _s3Key(tester, LogicalKeyboardKey.delete);
      expect(cleared, [const MzCellRange(5, 'a', 6, 'c')]);
    }, variant: _s3Linux);

    for (final fails in [true, false]) {
      testWidgets(
        'a cut clears ${fails ? 'nothing when the clipboard refuses '
                  'the text' : 'once the clipboard holds the text'}',
        (tester) async {
          final written = Completer<void>();
          _s3MockClipboard(
            tester,
            answer: () async {
              await written.future;
              if (fails) throw PlatformException(code: 'denied');
            },
          );
          await pumpTable(tester, table());
          await _s3TapCell(tester, 2, 'a');
          await _s3Command(tester, LogicalKeyboardKey.keyX);
          expect(
            cleared,
            isEmpty,
            reason: 'the clipboard has not answered yet',
          );
          written.complete();
          await tester.pump();
          await tester.pump();
          expect(
            cleared,
            fails ? isEmpty : [const MzCellRange(2, 'a', 2, 'a')],
          );
          expect(edits, isEmpty);
        },
        variant: _s3Linux,
      );
    }

    // A disabled row (MzRowStyle.enabled false): the clear reports the
    // range whole, read in O(1) (select all and Delete read no row), and
    // the app skips the rows it does not clear as it applies it (legacy
    // reported the range broken around the row; a contract change, raised
    // in st9b.md). Without a report nothing is cleared.
    for (final reported in [true, false]) {
      testWidgets('Delete over a range with a disabled row '
          '${reported ? 'reports the rows around it' : 'without a report '
                    'clears nothing'}', (tester) async {
        await pumpTable(
          tester,
          table(
            reported: reported,
            selection: const MzTableSelection.cells(),
            style: MzTableStyle(
              row: (index) =>
                  index == 3 ? const MzRowStyle(enabled: false) : null,
            ),
          ),
        );
        await _s3TapCell(tester, 2, 'a');
        controller.range.setRange(const MzCellRange(2, 'a', 4, 'a'));
        await tester.pump();
        await _s3Key(tester, LogicalKeyboardKey.delete);
        expect(
          cleared,
          reported ? const [MzCellRange(2, 'a', 4, 'a')] : isEmpty,
        );
        expect(edits, isEmpty);
      }, variant: _s3Linux);
    }
  });
  group('mz_table_clipboard_order_test', () {
    testWidgets('copied rows put their cells in the order they show', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied =
                (call.arguments as Map<Object?, Object?>)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 2,
          rowKey: (i) => i,
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(80),
              text: (i) => 'a$i',
            ),
            MzColumn(
              id: 'c',
              width: const MzColumnWidth.fixed(80),
              pin: MzColumnPin.trailing,
              text: (i) => 'c$i',
            ),
            MzColumn(
              id: 'b',
              width: const MzColumnWidth.fixed(80),
              text: (i) => 'b$i',
            ),
          ],
          navigation: const MzTableNavigation.cells(),
          selection: MzTableSelection.rows(
            selected: const MzSelectedRows({0, 1}),
            onChanged: (_) {},
            selectOnTap: null,
          ),
          clipboard: const MzTableClipboard(),
        ),
        size: const Size(400, 300),
      );
      await tester.tapAt(
        cellRect(tester, dataRow(0), 'a')!.center,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(copied, 'a0\tb0\tc0\na1\tb1\tc1');
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });
  group('mz_table_clipboard_feature_columns_test', () {
    String? clipboard;
    late List<MzCellPaste> pastes;
    late List<MzSortChange> sorts;
    setUp(() {
      clipboard = null;
      pastes = [];
      sorts = [];
    });

    void mockClipboard(WidgetTester tester) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String?;
          }
          if (call.method == 'Clipboard.getData') return {'text': 'x\ty'};
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
    }

    Future<void> keys(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    /// A table of 3 rows and 3 data columns, with [feature]'s column first.
    Widget table(
      _S5Feature? feature, {
      MzTableController? controller,
      bool rows = false,
    }) => MzTable.builder(
      controller: controller,
      rowCount: 3,
      rowKey: (i) => i,
      columns: [
        if (feature == _S5Feature.rowNumber) MzColumn.rowNumber(),
        ..._s5Columns,
      ],
      itemExtent: _s5RowHeight,
      navigation: const MzTableNavigation.cells(),
      // A checkbox column comes with rows; cells beside the others.
      selection: feature == _S5Feature.checkbox || rows
          ? MzTableSelection.rows(
              selected: const MzSelectedRows({2}),
              onChanged: (_) {},
              selectOnTap: null,
              checkboxColumn: feature == _S5Feature.checkbox
                  ? const MzCheckboxColumn()
                  : null,
            )
          : const MzTableSelection.cells(),
      rowReordering: feature == _S5Feature.handle
          ? MzRowReordering(onReorder: (_) {}, pickup: MzRowPickup.handle)
          : null,
      sorting: MzTableSorting(sortKeys: const [], onSort: sorts.add),
      clipboard: MzTableClipboard(copyHeaders: true, onPaste: pastes.add),
    );

    final linux = TargetPlatformVariant.only(TargetPlatform.linux);

    for (final feature in [null, ..._S5Feature.values]) {
      // The first data cell of [row]: past the feature column, when one.
      Offset dataCell(WidgetTester tester, int row) =>
          tester.getRect(dataRow(row)).centerLeft +
          Offset(feature == null ? 50 : 100, 0);
      Offset featureCell(WidgetTester tester, int row) =>
          tester.getRect(dataRow(row)).centerLeft + const Offset(10, 0);

      // With a checkbox column the rows select, not the cells.
      if (feature != _S5Feature.checkbox) {
        testWidgets('a copy of the selected row is its data cells '
            '(${feature?.name ?? 'no feature column'})', (tester) async {
          final clipboard = TestClipboard()..install(tester);
          await pumpTable(tester, table(feature, rows: true));
          await tester.tapAt(dataCell(tester, 0));
          await tester.pump();
          await keys(tester, LogicalKeyboardKey.keyC);
          expect(clipboard.text, 'C0\tC1\tC2\nr2 c0\tr2 c1\tr2 c2');
        }, variant: linux);

        testWidgets('Ctrl+A then a copy takes every data cell '
            '(${feature?.name ?? 'no feature column'})', (tester) async {
          mockClipboard(tester);
          await pumpTable(tester, table(feature));
          await tester.tapAt(dataCell(tester, 0));
          await tester.pump();
          await keys(tester, LogicalKeyboardKey.keyA);
          await keys(tester, LogicalKeyboardKey.keyC);
          expect(
            clipboard,
            'C0\tC1\tC2\n'
            'r0 c0\tr0 c1\tr0 c2\n'
            'r1 c0\tr1 c1\tr1 c2\n'
            'r2 c0\tr2 c1\tr2 c2',
          );
        }, variant: linux);
      }

      if (feature == null) continue;

      if (feature != _S5Feature.checkbox) {
        testWidgets('a paste on a ${feature.name} cell pastes nothing there', (
          tester,
        ) async {
          mockClipboard(tester);
          await pumpTable(tester, table(feature));
          // Control: a data cell takes the paste at its column.
          await tester.tapAt(dataCell(tester, 1));
          await tester.pump();
          await keys(tester, LogicalKeyboardKey.keyV);
          await tester.pump();
          expect(pastes.map((p) => (p.row, p.column)), [(1, 0)]);
          pastes.clear();
          // The keys bring the focus to the feature cell beside it.
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await tester.pump();
          await keys(tester, LogicalKeyboardKey.keyV);
          await tester.pump();
          for (final paste in pastes) {
            expect(paste.column, isNot(MzRowReordering.handleColumnId));
            expect(paste.column, isNot(MzColumn.rowNumberId));
          }
        }, variant: linux);
      }

      testWidgets('a tap on the ${feature.name} column header sorts nothing', (
        tester,
      ) async {
        await pumpTable(tester, table(feature));
        // Control: a data column's header sorts.
        await tester.tapAt(
          Offset(
            headerLeft(tester, 'C0') + 10,
            tester.getCenter(headerRow()).dy,
          ),
        );
        await tester.pump();
        expect(sorts.map((s) => s.columnId), [0]);
        await tester.tapAt(
          featureCell(tester, 0) - const Offset(0, _s5RowHeight),
        );
        await tester.pump();
        expect(sorts.map((s) => s.columnId), [0]);
      }, variant: linux);

      if (feature != _S5Feature.checkbox) {
        testWidgets(
          'a press or drag on the ${feature.name} column puts it in no range',
          (tester) async {
            final controller = MzTableController();
            addTearDown(controller.dispose);
            await pumpTable(tester, table(feature, controller: controller));
            await tester.tapAt(featureCell(tester, 1));
            await tester.pump();
            // A drag from a data cell over the feature column keeps its
            // column.
            final drag = await tester.startGesture(
              dataCell(tester, 0),
              kind: PointerDeviceKind.mouse,
            );
            await drag.moveTo(featureCell(tester, 2));
            await tester.pump();
            await drag.up();
            await tester.pump();
            expect(controller.range.ranges, isNotEmpty);
            for (final range in controller.range.ranges) {
              expect({
                range.anchorColumn,
                range.focusColumn,
              }, everyElement(isIn([0, 1, 2])));
            }
          },
          variant: linux,
        );
      }
    }
  });
  group('mz_table_clipboard_handle_column_test', () {
    String? clipboard;

    void mockClipboard(WidgetTester tester) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
    }

    Future<void> chord(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    Widget table({required bool handle}) => MzTable.builder(
      rowCount: 2,
      rowKey: (i) => i,
      columns: _s6Columns,
      itemExtent: 30,
      navigation: const MzTableNavigation.cells(),
      selection: const MzTableSelection.cells(columns: true),
      rowReordering: handle
          ? MzRowReordering(onReorder: (_) {}, pickup: MzRowPickup.handle)
          : null,
      clipboard: const MzTableClipboard(copyHeaders: true),
    );

    for (final handle in [false, true]) {
      testWidgets('a copy of every cell is the data cells '
          '(${handle ? 'with' : 'without'} the handle column)', (tester) async {
        mockClipboard(tester);
        await pumpTable(tester, table(handle: handle));
        // A data cell (past the 32 px handle, when there is one).
        await tester.tapAt(
          tester.getRect(dataRow(0)).centerLeft + const Offset(80, 0),
        );
        await tester.pump();
        await chord(tester, LogicalKeyboardKey.keyA);
        await chord(tester, LogicalKeyboardKey.keyC);
        expect(
          clipboard,
          'C0\tC1\tC2\nr0 c0\tr0 c1\tr0 c2\nr1 c0\tr1 c1\tr1 c2',
        );
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
    }

    testWidgets('a tap on the handle column header asks for no sort', (
      tester,
    ) async {
      final sorts = <MzSortChange>[];
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 10,
          rowKey: (i) => i,
          columns: _s6Columns,
          itemExtent: 30,
          sorting: MzTableSorting(sortKeys: const [], onSort: sorts.add),
          rowReordering: MzRowReordering(
            onReorder: (_) {},
            pickup: MzRowPickup.handle,
          ),
        ),
      );
      // Control: a data column's header sorts.
      await tester.tapAt(
        Offset(headerLeft(tester, 'C0') + 10, tester.getCenter(headerRow()).dy),
      );
      await tester.pump();
      expect(sorts.map((s) => s.columnId), [0]);
      // The handle column is the first 32 px; its header is above row 0.
      final header = tester.getRect(dataRow(0)).topLeft + const Offset(16, -10);
      await tester.tapAt(header);
      await tester.pump();
      expect(sorts.map((s) => s.columnId), [0], reason: 'the handle sorted');
    });
  });

  group('regressions & coverage', () {
    test('mzFillRange with non-positive height or width returns grid', () {
      final grid = [
        ['x'],
      ];
      expect(mzFillRange(grid, height: 0, width: 2), grid);
      expect(mzFillRange(grid, height: -1, width: 2), grid);
      expect(mzFillRange(grid, height: 2, width: 0), grid);
      expect(mzFillRange(grid, height: 2, width: -3), grid);
    });
  });
}
