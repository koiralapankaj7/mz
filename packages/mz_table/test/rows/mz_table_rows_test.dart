import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rows/mz_table_rows.dart';

import '../support/action_cost_budgets.dart';
import '../support/action_table.dart';
import '../support/table_harness.dart';

void main() {
  group('mz table rows', () {
    group('the rows stamp', () {
      final a = _Rows(5);
      test('the same object: the same rows', () {
        expect(mzTableRowsChanged(a, a), isFalse);
      });
      // Contract A5: the stamp chooses only the whole-list pass (re-index,
      // kinds, heights); the rows on screen update on every build whatever
      // it says. Without a version another object may hold other rows, so
      // the table reads the list again (correct without a version); a held
      // version spares the pass.
      test('another object: without a version, a whole-list pass', () {
        expect(mzTableRowsChanged(a, _Rows(5)), isTrue);
        expect(
          mzTableRowsChanged(_Rows(5, version: 1), _Rows(5, version: 1)),
          isFalse,
        );
      });
      test('another type: changed', () {
        expect(
          mzTableRowsChanged(a, const MzTableBuilderDelegate(rowCount: 5)),
          isTrue,
        );
      });
      test('a new data version: changed', () {
        final v1 = _Rows(5, version: 1);
        expect(mzTableRowsChanged(v1, _Rows(5, version: 1)), isFalse);
        expect(mzTableRowsChanged(v1, _Rows(5, version: 2)), isTrue);
      });
      test('without a version, a new row count: changed', () {
        expect(mzTableRowsChanged(_Rows(5), _Rows(6)), isTrue);
      });
      test('with a version, a new row count: changed too', () {
        final v = _Rows(5, version: 1);
        expect(mzTableRowsChanged(v, _Rows(6, version: 1)), isTrue);
      });

      // The legacy "one generation per change", rewritten to contract A5:
      // every table build reads the rows it shows again and compares (A1),
      // at most one read per painted cell, whatever the delegate is.
      testWidgets('one generation per change: the rows shown are read again', (
        tester,
      ) async {
        var reads = 0;
        final columns = [
          MzColumn(
            id: 'a',
            width: const MzColumnWidth.fixed(100),
            text: (i) {
              reads++;
              return '$i';
            },
          ),
        ];
        Widget table(MzTableDelegate delegate) => Directionality(
          textDirection: TextDirection.ltr,
          child: MzTable(delegate: delegate, columns: columns),
        );
        await tester.pumpWidget(table(a));
        expect(reads, greaterThan(0));
        reads = 0;
        await tester.pumpWidget(table(_Rows(5)));
        expect(reads, lessThanOrEqualTo(mountedPaintedCells()));
        reads = 0;
        await tester.pumpWidget(table(_Rows(5, version: 2)));
        expect(reads, 5);
      });
    });

    // Hygiene: the rows stamp is the one decider. No other part of the new
    // tree asks a delegate whether it rebuilds.
    test('lib has no other rows decider', () {
      final banned = <String, RegExp>{
        'shouldRebuild call': RegExp(r'\.shouldRebuild\('),
        'MzRowsStamp': RegExp(r'\bMzRowsStamp\b'),
        'showsSame': RegExp(r'\bshowsSame\b'),
        'rowKeyOf': RegExp(r'\browKeyOf\b'),
      };
      final found = <String>[];
      for (final file in Directory('lib').listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        final path = file.path.replaceAll(r'\', '/');
        if (path.endsWith('rows/mz_table_rows.dart')) continue;
        final lines = file.readAsLinesSync();
        for (final (i, line) in lines.indexed) {
          if (line.trimLeft().startsWith('//')) continue;
          for (final MapEntry(:key, :value) in banned.entries) {
            if (value.hasMatch(line)) found.add('${file.path}:${i + 1} $key');
          }
        }
      }
      expect(found, isEmpty);
    });
  });

  group('follow cost', () {
    actionCostTests([
      MatrixAction(
        'insert a row at the top, then arrow down',
        fires: ActionEvent.cursor,
        newRows: true,
        setUp: (tester, table) async {
          await click(tester);
          await tester.pump();
        },
        run: (tester, table) async {
          table.host.update(() => table.entries = table.inserted());
          await tester.pump();
          await key(tester, LogicalKeyboardKey.arrowDown);
        },
        // Audit 8's cost in the dearest case plus about 15% (L3).
        budget: const ActionBudget(layouts: 4, paints: 7.5),
      ),
    ], target: matrixTarget);
  });

  group('keys', () {
    testWidgets('row selection without keys: debug report? event identity?', (
      tester,
    ) async {
      final changes = <MzRowSelectionChange>[];
      final reported = await _pumpCollecting(
        tester,
        MzTable.builder(
          rowCount: 5,
          columns: _columns,
          itemExtent: 30,
          selection: MzTableSelection.rows(
            selected: MzSelectedRows.none,
            onChanged: changes.add,
          ),
        ),
      );
      await tester.tapAt(const Offset(50, 30.0 * 2 + 15 + 40));
      await tester.pump();
      expect(reported, isNotEmpty, reason: 'contract: asserted in debug');
      expect(
        '${reported.first.exception}',
        contains('A table with row selection needs a key on every row.'),
      );
    });

    testWidgets('row details without keys: debug report?', (tester) async {
      final reported = await _pumpCollecting(
        tester,
        MzTable.builder(
          rowCount: 5,
          columns: _columns,
          itemExtent: 30,
          rowDetails: MzRowDetails(
            expanded: const {1},
            onExpansionChanged: (_) {},
            builder: (context, index) => const SizedBox(height: 20),
          ),
        ),
      );
      expect(reported, isNotEmpty, reason: 'contract: asserted in debug');
    });

    testWidgets('row reordering without keys: debug report?', (tester) async {
      final reported = await _pumpCollecting(
        tester,
        MzTable.builder(
          rowCount: 5,
          columns: _columns,
          itemExtent: 30,
          rowReordering: MzRowReordering(onReorder: (_) {}),
        ),
      );
      expect(reported, isNotEmpty, reason: 'contract: asserted in debug');
    });

    testWidgets('editing without keys: debug report? (control)', (
      tester,
    ) async {
      final reported = await _pumpCollecting(
        tester,
        MzTable.builder(
          rowCount: 5,
          columns: _columns,
          itemExtent: 30,
          navigation: const MzTableNavigation.cells(),
          editing: MzTableEditing(onEdit: (_) {}),
        ),
      );
      expect(reported, isNotEmpty, reason: 'contract: asserted in debug');
    });

    testWidgets('editing, rows without keys loaded after the first build '
        '(a notifying delegate that starts empty): debug report', (
      tester,
    ) async {
      final rows = _LoadingRows();
      addTearDown(rows.dispose);
      final table = MzTable(
        delegate: rows,
        columns: _columns,
        itemExtent: 30,
        navigation: const MzTableNavigation.cells(),
        editing: MzTableEditing(onEdit: (_) {}),
      );
      expect(await _pumpCollecting(tester, table), isEmpty);
      final old = FlutterError.onError;
      final reported = <FlutterErrorDetails>[];
      FlutterError.onError = reported.add;
      try {
        rows.load(5);
        await tester.pump();
      } finally {
        FlutterError.onError = old;
      }
      expect(reported, hasLength(1), reason: 'checked as the rows come');
      expect(
        '${reported.single.exception}',
        contains('An editable table needs a key on every row.'),
      );
    });
  });

  group('stale index', () {
    testWidgets('a moved custom row: its builder is never asked for a data '
        'row', (tester) async {
      await tester.pumpWidget(const _Host());
      final host = tester.state<_HostState>(find.byType(_Host));
      host.asked.clear();
      host.badText.clear();
      // ignore: invalid_use_of_protected_member
      host.setState(() => host.entries = ['a', 'b', 'c', 0, 'd']);
      await tester.pump();
      expect(tester.takeException(), isNull);
      // A data row whose key moved reads its cells at its old index, which
      // now holds the custom row (RenderMzTableRow._tableBuilt reads on
      // after calling keys()).
      expect(
        host.badText,
        isEmpty,
        reason:
            'column.text asked for custom '
            'rows ${host.badText}',
      );
      expect(
        host.asked.where((a) => a.endsWith('String')),
        isEmpty,
        reason: 'asked: ${host.asked}',
      );
      expect(find.text('banner 0'), findsOneWidget);
    });

    testWidgets(
      'rowPin trailing + unpinned header/footer & header(pinned: false) with '
      'leadingRowCount > 0 (#77, #84)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 240,
                child: MzTable.builder(
                  rowCount: 10,
                  rowKey: (i) => i,
                  header: const MzTableHeader(pinned: false),
                  footer: MzTableFooter(
                    cellBuilder: (_, _) => const Text('Foot'),
                  ),
                  pinning: MzTablePinning(
                    leadingRowCount: 2,
                    trailingRowCount: 1,
                    rowPin: (row) => row == 5
                        ? const MzRowPin.trailing(level: 1)
                        : row == 4
                        ? const MzRowPin.leading()
                        : null,
                  ),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'ColA',
                      width: const MzColumnWidth.fixed(160),
                      text: (i) => 'r$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(renderRow(tester, headerRow()).debugCellTexts['a'], 'ColA');
      },
    );

    testWidgets(
      'pinned group footers resolve trailing pin levels and default groupEndOf',
      (tester) async {
        // Default MzTableDelegate.groupEndOf returns null.
        expect(_Rows(2).groupEndOf(0), isNull);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTable(
                  delegate: MzTableBuilderDelegate(
                    rowCount: 4,
                    rowKey: (i) => i,
                    rowKindAt: (i) => switch (i) {
                      0 => const MzTableRowKind.group(level: 0),
                      3 => const MzTableRowKind.groupFooter(level: 0),
                      _ => MzTableRowKind.row,
                    },
                    groupRowOf: (i) => i == 0 ? null : 0,
                    groupEndOf: (i) => null,
                    groupAt: (i) => i == 0 || i == 3
                        ? const MzTableGroup(
                            key: 'g0',
                            columnId: 'a',
                            value: 'G0',
                            depth: 0,
                            count: 2,
                            collapsed: false,
                          )
                        : null,
                    specialRowBuilder: (context, index, kind) =>
                        SizedBox(height: 30, child: Text('gf-$index')),
                  ),
                  grouping: const MzTableGrouping(pinFooters: true),
                  pinning: MzTablePinning(
                    rowPin: (row) =>
                        row == 3 ? const MzRowPin.trailing(level: 1) : null,
                  ),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'ColA',
                      width: const MzColumnWidth.fixed(160),
                      text: (i) => 'r$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('gf-3'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Grouped table with pinFooters: true whose groupEndOf returns null
        // treats the group as unbounded (-1) without crashing.
        final scrollCtrl = ScrollController();
        addTearDown(scrollCtrl.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 150,
                child: MzTable(
                  verticalDetails: ScrollableDetails.vertical(
                    controller: scrollCtrl,
                  ),
                  delegate: MzTableBuilderDelegate(
                    rowCount: 20,
                    rowKey: (i) => 'u$i',
                    rowKindAt: (i) => i == 0
                        ? const MzTableRowKind.group(level: 0)
                        : MzTableRowKind.row,
                    groupAt: (i) => i == 0
                        ? const MzTableGroup(
                            key: 'g0',
                            columnId: 'a',
                            value: 'G0',
                            depth: 0,
                            count: 19,
                            collapsed: false,
                          )
                        : null,
                    groupEndOf: (_) => null,
                  ),
                  grouping: const MzTableGrouping(pinFooters: true),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'ColA',
                      width: const MzColumnWidth.fixed(160),
                      text: (i) => 'r$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        scrollCtrl.jumpTo(80);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}

/// [count] rows.
class _Rows extends MzTableDelegate {
  _Rows(this.count, {this.version});

  final int count;
  final Object? version;

  @override
  int get rowCount => count;

  @override
  Object? get dataVersion => version;
}

// --- Helpers from mz_table_rows_keys_test.dart ---
Widget _app(Widget table) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 300, child: table),
    ),
  ),
);

final _columns = <MzColumnNode>[
  MzColumn(id: 'a', width: const MzColumnWidth.fixed(150), text: (i) => 'a$i'),
];

/// Pumps [table], returns the FlutterErrors reported meanwhile.
Future<List<FlutterErrorDetails>> _pumpCollecting(
  WidgetTester tester,
  Widget table,
) async {
  final old = FlutterError.onError;
  final reported = <FlutterErrorDetails>[];
  FlutterError.onError = reported.add;
  try {
    await tester.pumpWidget(_app(table));
    await tester.pump();
  } finally {
    FlutterError.onError = old;
  }
  return reported;
}

/// Rows that load later: no rows until [load], then it notifies
/// (an editable table loading its first page, audit 8 L8-6).
class _LoadingRows extends MzTableDelegate with ChangeNotifier {
  int _count = 0;

  @override
  int get rowCount => _count;

  void load(int count) {
    _count = count;
    notifyListeners();
  }
}

// --- Helpers from mz_table_rows_stale_index_test.dart ---
class _Host extends StatefulWidget {
  const _Host();
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  // A String is a data row, an int a custom (banner) row.
  List<Object> entries = ['a', 'b', 0, 'c', 'd'];
  final List<String> asked = [];
  final List<int> badText = [];

  late final List<MzColumnNode> columns = [
    MzColumn(
      id: 'name',
      title: 'Name',
      width: const MzColumnWidth.fixed(120),
      text: (i) {
        if (entries[i] is! String) badText.add(i);
        return '${entries[i]}';
      },
    ),
  ];

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: SizedBox(
        width: 300,
        height: 300,
        child: MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: entries.length,
            rowKey: (i) => entries[i] is String ? entries[i] : null,
            rowKindAt: (i) =>
                entries[i] is int ? MzTableRowKind.custom : MzTableRowKind.row,
            specialRowBuilder: (context, i, kind) {
              asked.add('$i:${entries[i].runtimeType}');
              return Text('banner ${entries[i]}');
            },
          ),
          itemExtent: 30,
          columns: columns,
        ),
      ),
    ),
  );
}
