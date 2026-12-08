import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

class _LedgerRow {
  _LedgerRow({
    required this.id,
    required this.account,
    required this.region,
    required this.amount,
    required this.verified,
    required this.status,
    required this.posted,
    this.parentId,
    this.depth = 0,
    this.hasChildren = false,
    this.isLastSibling = false,
    this.ancestorLines,
  });

  final String id;
  String account;
  String region;
  int amount;
  bool verified;
  String status;
  DateTime posted;
  String? parentId;
  int depth;
  bool hasChildren;
  bool isLastSibling;
  List<bool>? ancestorLines;
}

List<_LedgerRow> _seedLedger() => [
  _LedgerRow(
    id: 'r0',
    account: 'Revenue Core',
    region: 'EMEA',
    amount: 100,
    verified: true,
    status: 'Open',
    posted: DateTime(2026, 1, 10),
    hasChildren: true,
  ),
  _LedgerRow(
    id: 'r1',
    account: 'Cloud Subscriptions',
    region: 'EMEA',
    amount: 200,
    verified: false,
    status: 'Pending',
    posted: DateTime(2026, 1, 15),
    parentId: 'r0',
    depth: 1,
    hasChildren: true,
    ancestorLines: const [true],
  ),
  _LedgerRow(
    id: 'r2',
    account: 'Enterprise Tier',
    region: 'EMEA',
    amount: 300,
    verified: true,
    status: 'Closed',
    posted: DateTime(2026, 1, 20),
    parentId: 'r1',
    depth: 2,
    isLastSibling: true,
    ancestorLines: const [true, false],
  ),
  _LedgerRow(
    id: 'r3',
    account: 'Support Renewals',
    region: 'EMEA',
    amount: 400,
    verified: false,
    status: 'Open',
    posted: DateTime(2026, 1, 25),
    parentId: 'r0',
    depth: 1,
    isLastSibling: true,
    ancestorLines: const [false],
  ),
  _LedgerRow(
    id: 'r4',
    account: 'Services APAC',
    region: 'APAC',
    amount: 500,
    verified: true,
    status: 'Open',
    posted: DateTime(2026, 2),
    hasChildren: true,
  ),
  _LedgerRow(
    id: 'r5',
    account: 'Consulting North',
    region: 'APAC',
    amount: 600,
    verified: false,
    status: 'Pending',
    posted: DateTime(2026, 2, 4),
    parentId: 'r4',
    depth: 1,
    isLastSibling: true,
    ancestorLines: const [false],
  ),
  _LedgerRow(
    id: 'r6',
    account: 'Hardware LATAM',
    region: 'LATAM',
    amount: 700,
    verified: true,
    status: 'Closed',
    posted: DateTime(2026, 2, 8),
    isLastSibling: true,
  ),
];

/// Real [MzCellMarks] implementation highlighting a live search needle,
/// numeric data bars, and verified icons.
class _LedgerMarks extends MzCellMarks with ChangeNotifier {
  _LedgerMarks({required this.rowsProvider});

  final List<_LedgerRow> Function() rowsProvider;
  String _needle = '';

  String get needle => _needle;

  set needle(String value) {
    if (_needle == value) return;
    _needle = value;
    notifyListeners();
  }

  _LedgerRow? _byKey(Object rowKey) {
    for (final r in rowsProvider()) {
      if (r.id == rowKey) return r;
    }
    return null;
  }

  @override
  Set<Object> get markedColumns => const {'account', 'amount', 'status'};

  @override
  List<MzTextMark>? textMarksAt(Object rowKey, Object columnId) {
    if (_needle.isEmpty || columnId != 'account') return null;
    final row = _byKey(rowKey);
    if (row == null) return null;
    final at = row.account.toLowerCase().indexOf(_needle.toLowerCase());
    if (at < 0) return null;
    return [MzTextMark(at, at + _needle.length, current: true)];
  }

  @override
  MzCellBar? barAt(Object rowKey, Object columnId) {
    if (columnId != 'amount') return null;
    final row = _byKey(rowKey);
    if (row == null) return null;
    return MzCellBar(
      (row.amount / 1000).clamp(0.0, 1.0),
      const Color(0x332563EB),
    );
  }

  @override
  MzCellIcon? iconAt(Object rowKey, Object columnId) {
    if (columnId != 'status') return null;
    final row = _byKey(rowKey);
    if (row == null || !row.verified) return null;
    return const MzCellIcon(Icons.verified, color: Color(0xFF16A34A));
  }
}

/// Real grouped + tree delegate supporting dynamic group headers, footers,
/// tree nodes, and row keys without any mock stubs.
class _GroupedTreeDelegate extends MzTableDelegate {
  _GroupedTreeDelegate({
    required this.rows,
    required this.groupedByRegion,
    required this.collapsedGroups,
    required this.collapsedTreeKeys,
    required this.version,
  }) {
    _rebuildEntries();
  }

  final List<_LedgerRow> rows;
  final bool groupedByRegion;
  final Set<String> collapsedGroups;
  final Set<String> collapsedTreeKeys;
  final int version;

  final List<_Entry> _entries = [];
  final Map<Object, int> _keyToRow = {};

  void _rebuildEntries() {
    _entries.clear();
    _keyToRow.clear();
    if (!groupedByRegion) {
      for (final r in _visibleTreeRows(rows)) {
        final idx = _entries.length;
        _entries.add(_Entry.data(r));
        _keyToRow[r.id] = idx;
      }
      return;
    }
    final byRegion = <String, List<_LedgerRow>>{};
    for (final r in rows) {
      (byRegion[r.region] ??= []).add(r);
    }
    for (final MapEntry(:key, :value) in byRegion.entries) {
      final groupKey = 'group:$key';
      final collapsed = collapsedGroups.contains(groupKey);
      final sum = value.fold<int>(0, (acc, r) => acc + r.amount);
      final group = MzTableGroup(
        key: groupKey,
        columnId: 'region',
        value: key,
        depth: 0,
        count: value.length,
        collapsed: collapsed,
        aggregates: {'amount': sum},
      );
      final hdrRow = _entries.length;
      _entries.add(_Entry.group(group));
      _keyToRow[groupKey] = hdrRow;
      if (!collapsed) {
        for (final r in _visibleTreeRows(value)) {
          final idx = _entries.length;
          _entries.add(_Entry.data(r));
          _keyToRow[r.id] = idx;
        }
        final footerRow = _entries.length;
        _entries.add(_Entry.groupFooter(group));
        _keyToRow['footer:$groupKey'] = footerRow;
      }
    }
  }

  List<_LedgerRow> _visibleTreeRows(List<_LedgerRow> source) {
    final ids = {for (final r in source) r.id};
    final out = <_LedgerRow>[];
    for (final r in source) {
      var hidden = false;
      var parent = r.parentId;
      while (parent != null && ids.contains(parent)) {
        if (collapsedTreeKeys.contains(parent)) {
          hidden = true;
          break;
        }
        parent = source
            .cast<_LedgerRow?>()
            .firstWhere((x) => x?.id == parent, orElse: () => null)
            ?.parentId;
      }
      if (!hidden) out.add(r);
    }
    return out;
  }

  _LedgerRow? dataAt(int index) =>
      index >= 0 && index < _entries.length ? _entries[index].data : null;

  @override
  int get rowCount => _entries.length;

  @override
  Object get dataVersion => (version, _entries.length, groupedByRegion);

  @override
  Object? rowKey(int index) =>
      index >= 0 && index < _entries.length ? _entries[index].key : null;

  @override
  int? indexOfRowKey(Object key) => _keyToRow[key];

  @override
  MzTableRowKind rowKindAt(int index) => index >= 0 && index < _entries.length
      ? _entries[index].kind
      : MzTableRowKind.row;

  @override
  MzTableGroup? groupAt(int index) =>
      index >= 0 && index < _entries.length ? _entries[index].group : null;

  @override
  MzTreeNode? treeAt(int index) {
    final r = dataAt(index);
    if (r == null) return null;
    return MzTreeNode(
      depth: r.depth,
      hasChildren: r.hasChildren,
      expanded: !collapsedTreeKeys.contains(r.id),
      isLastSibling: r.isLastSibling,
      ancestorLines: r.ancestorLines,
    );
  }
}

class _Entry {
  const _Entry._({
    required this.kind,
    required this.key,
    this.data,
    this.group,
  });

  factory _Entry.data(_LedgerRow r) =>
      _Entry._(kind: MzTableRowKind.row, key: r.id, data: r);

  factory _Entry.group(MzTableGroup g) => _Entry._(
    kind: MzTableRowKind.group(level: g.depth),
    key: g.key,
    group: g,
  );

  factory _Entry.groupFooter(MzTableGroup g) => _Entry._(
    kind: MzTableRowKind.groupFooter(level: g.depth),
    key: 'footer:${g.key}',
    group: g,
  );

  final MzTableRowKind kind;
  final Object key;
  final _LedgerRow? data;
  final MzTableGroup? group;
}

void main() {
  group('mz_table real-world stateful scenarios & chaos fuzzer', () {
    testWidgets(
      'Scenario 1: active cell & row editing + fill series + clipboard '
      'under dynamic row insert/delete/reorder and column hide/pin/reorder',
      (tester) async {
        final rows = _seedLedger();
        var dataVersion = 0;
        var editingEnabled = true;
        var editMode = MzEditMode.cell;
        var rowEditors = MzRowEditors.active;
        final pending = <Object, Map<Object, Object?>>{};
        final errors = <Object, Map<Object, MzValidation>>{};
        final editEvents = <MzCellEditEvent>[];
        final fillEvents = <MzCellFill>[];
        final pasteEvents = <MzCellPaste>[];
        final clearEvents = <MzCellClear>[];

        var columnOrder = <String>[
          'account',
          'amount',
          'verified',
          'status',
          'posted',
        ];
        final hiddenColumns = <String>{};
        final minimizedColumns = <String>{};
        final pins = <String, MzColumnPin>{'account': MzColumnPin.leading};
        final widths = <String, double>{
          'account': 200,
          'amount': 110,
          'verified': 90,
          'status': 120,
          'posted': 130,
        };

        final controller = MzTableController();
        addTearDown(controller.dispose);

        List<MzColumnNode> buildColumns() {
          MzColumn colFor(String id) => switch (id) {
            'account' => MzColumn(
              id: 'account',
              title: 'Account',
              pin: pins['account'] ?? MzColumnPin.none,
              minimized: minimizedColumns.contains('account'),
              width: MzColumnWidth.resizable(widths['account']!),
              text: (i) => rows[i].account,
              value: (i) => rows[i].account,
              validate: (_, v) =>
                  (v is! String || v.trim().isEmpty) ? 'Required' : null,
              editor: (context, cell, draft) =>
                  MzCellTextEditor(cell: cell, draft: draft),
            ),
            'amount' => MzColumn(
              id: 'amount',
              title: 'Amount',
              pin: pins['amount'] ?? MzColumnPin.none,
              minimized: minimizedColumns.contains('amount'),
              width: MzColumnWidth.resizable(widths['amount']!),
              value: (i) => rows[i].amount,
              format: (v) => '$v',
              parse: (s) {
                final parsed = int.tryParse(s.trim());
                if (parsed == null) throw const FormatException('Integer only');
                return parsed;
              },
              validate: (_, v) => (v is! int || v < 0) ? 'Must be >= 0' : null,
              editor: (context, cell, draft) =>
                  MzCellTextEditor(cell: cell, draft: draft),
            ),
            'verified' => MzColumn(
              id: 'verified',
              title: 'Verified',
              pin: pins['verified'] ?? MzColumnPin.none,
              minimized: minimizedColumns.contains('verified'),
              width: MzColumnWidth.fixed(widths['verified']!),
              type: MzColumnType.boolean(
                value: (i) => rows[i].verified,
                editable: true,
              ),
            ),
            'status' => MzColumn(
              id: 'status',
              title: 'Status',
              pin: pins['status'] ?? MzColumnPin.none,
              minimized: minimizedColumns.contains('status'),
              width: MzColumnWidth.resizable(widths['status']!),
              type: MzColumnType.choice<String>(
                value: (i) => rows[i].status,
                options: const ['Open', 'Pending', 'Closed'],
                labelOf: (v) => v,
                editable: true,
              ),
            ),
            _ => MzColumn(
              id: 'posted',
              title: 'Posted',
              pin: pins['posted'] ?? MzColumnPin.none,
              minimized: minimizedColumns.contains('posted'),
              width: MzColumnWidth.resizable(widths['posted']!),
              type: MzColumnType.date(
                value: (i) => rows[i].posted,
                firstDate: DateTime(2020),
                lastDate: DateTime(2030),
                editable: true,
              ),
            ),
          };
          return [
            for (final id in columnOrder)
              if (!hiddenColumns.contains(id)) colFor(id),
          ];
        }

        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 900,
                  height: 520,
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      rebuild = setState;
                      return MzTableTheme(
                        data: const MzTableThemeData(
                          headerTheme: MzTableRowThemeData(height: 40),
                          dataRowHeight: 40,
                        ),
                        child: MzTable.builder(
                          controller: controller,
                          rowCount: rows.length,
                          rowKey: (i) => rows[i].id,
                          indexOfRowKey: (k) {
                            final idx = rows.indexWhere((r) => r.id == k);
                            return idx < 0 ? null : idx;
                          },
                          dataVersion: dataVersion,
                          itemExtent: 40,
                          columns: buildColumns(),
                          selection: const MzTableSelection.cells(),
                          navigation: const MzTableNavigation.cells(),
                          clipboard: MzTableClipboard(
                            onPaste: pasteEvents.add,
                            onClear: clearEvents.add,
                          ),
                          columnResizing: MzColumnResizing(
                            onResize: (e) {
                              if (e is MzColumnResizeEnd) {
                                rebuild(() {
                                  for (final entry in e.widths.entries) {
                                    widths['${entry.key}'] = entry.value;
                                  }
                                });
                              }
                            },
                          ),
                          columnReordering: MzColumnReordering(
                            onReorder: (e) {
                              if (e is MzColumnReorderEnd) {
                                rebuild(() {
                                  columnOrder = [
                                    for (final id in e.order) '$id',
                                  ];
                                });
                              }
                            },
                          ),
                          columnHiding: MzColumnHiding(
                            onChanged: (e) {
                              if (e is MzColumnVisibilityChange) {
                                rebuild(() {
                                  for (final id in e.columnIds) {
                                    e.visible
                                        ? hiddenColumns.remove('$id')
                                        : hiddenColumns.add('$id');
                                  }
                                });
                              } else if (e is MzColumnMinimizeChange) {
                                rebuild(() {
                                  for (final id in e.columnIds) {
                                    e.minimized
                                        ? minimizedColumns.add('$id')
                                        : minimizedColumns.remove('$id');
                                  }
                                });
                              }
                            },
                          ),
                          editing: !editingEnabled
                              ? null
                              : MzTableEditing(
                                  mode: editMode,
                                  rowEditors: rowEditors,
                                  pending: pending,
                                  errors: errors,
                                  validateRow: (row, values) {
                                    final amt = values['amount'];
                                    if (amt is int && amt > 50000) {
                                      return 'Exceeds approval limit';
                                    }
                                    return null;
                                  },
                                  onEdit: (event) {
                                    editEvents.add(event);
                                    if (event is MzCellEditEnd &&
                                        event.reason !=
                                            MzCellEditEndReason.escape) {
                                      rebuild(() {
                                        final idx = rows.indexWhere(
                                          (r) => r.id == event.rowKey,
                                        );
                                        if (idx >= 0) {
                                          final r = rows[idx];
                                          switch (event.columnId) {
                                            case 'account':
                                              r.account = '${event.value}';
                                            case 'amount':
                                              if (event.value is int) {
                                                r.amount = event.value! as int;
                                              }
                                            case 'verified':
                                              if (event.value is bool) {
                                                r.verified =
                                                    event.value! as bool;
                                              }
                                            case 'status':
                                              r.status = '${event.value}';
                                          }
                                          dataVersion++;
                                        }
                                      });
                                    }
                                  },
                                  onFill: (fill) {
                                    fillEvents.add(fill);
                                    rebuild(() {
                                      final srcAmt =
                                          rows[fill.source.rows.$1].amount;
                                      for (
                                        var r = fill.target.rows.$1;
                                        r <= fill.target.rows.$2;
                                        r++
                                      ) {
                                        if (r >= 0 && r < rows.length) {
                                          rows[r].amount = srcAmt;
                                        }
                                      }
                                      dataVersion++;
                                    });
                                  },
                                ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        void openEdit(int rowIdx, String columnId) {
          controller.cursor.value = MzCellPosition(
            row: rowIdx,
            rowKey: rows[rowIdx].id,
            column: columnId,
            active: true,
          );
        }

        // 1. Open inline editor on row 1 ('r1') 'amount' column via double-tap
        //    (x = 200 + 55 = 255, y = hdr(40) + row1(40) + 20 = 100).
        const amountR1 = Offset(255, 100);
        await tester.tapAt(amountR1);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(amountR1);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsOneWidget);

        // Enter invalid text ('abc') -> validation refuses commit, stays open!
        await tester.enterText(find.byType(EditableText), 'abc');
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(find.byType(EditableText), findsOneWidget);
        expect(controller.draft.error, 'Integer only');

        // Enter valid text ('275'), then BEFORE committing:
        //  (a) insert a brand-new row ABOVE r1 -> r1 shifts from index 1 -> 2!
        //  (b) reorder columns ('status' before 'verified') and unpin 'account'
        //  (c) hide unrelated column 'posted'
        await tester.enterText(find.byType(EditableText), '275');
        await tester.pump();
        rebuild(() {
          rows.insert(
            0,
            _LedgerRow(
              id: 'r-pre',
              account: 'Prepended',
              region: 'US',
              amount: 50,
              verified: false,
              status: 'Open',
              posted: DateTime(2026),
            ),
          );
          columnOrder = ['account', 'amount', 'status', 'verified', 'posted'];
          pins.clear();
          hiddenColumns.add('posted');
          dataVersion++;
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // Editor MUST still follow keyed row 'r1' after row index shift!
        expect(find.byType(EditableText), findsOneWidget);

        // Commit via done -> updates keyed row 'r1' (now at index 2), NOT r0!
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsNothing);
        expect(rows.firstWhere((r) => r.id == 'r1').amount, 275);
        expect(rows.firstWhere((r) => r.id == 'r0').amount, 100);

        // 2. Open editor on 'r2' 'account', then HIDE 'account' mid-edit ->
        //    editor must disappear with 0 crashes!
        openEdit(rows.indexWhere((r) => r.id == 'r2'), 'account');
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsOneWidget);

        rebuild(() => hiddenColumns.add('account'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(EditableText), findsNothing);

        // Unhide 'account', open editor on 'r3', then DELETE 'r3' mid-edit!
        rebuild(() => hiddenColumns.remove('account'));
        await tester.pumpAndSettle();
        openEdit(rows.indexWhere((r) => r.id == 'r3'), 'account');
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsOneWidget);

        rebuild(() {
          rows.removeWhere((r) => r.id == 'r3');
          dataVersion++;
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(EditableText), findsNothing);

        // 3. Toggle editing -> null mid-edit on an app-owned controller:
        //    no editor shows while off, and explicit endEdit cancels cleanly.
        openEdit(0, 'account');
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsOneWidget);

        rebuild(() => editingEnabled = false);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsNothing);
        controller.endEdit(cancel: true);

        rebuild(() => editingEnabled = true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(EditableText), findsNothing);

        // 4. Switch to MzEditMode.row + MzRowEditors.all -> open row 0, Tab
        //    from 'account' to 'amount', then Escape cancel cleanly!
        rebuild(() {
          editMode = MzEditMode.row;
          rowEditors = MzRowEditors.all;
        });
        await tester.pumpAndSettle();
        openEdit(0, 'account');
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsWidgets);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(EditableText), findsNothing);

        // Switch back to cell mode for fill-handle drag torture!
        rebuild(() {
          editMode = MzEditMode.cell;
          rowEditors = MzRowEditors.active;
        });
        await tester.pumpAndSettle();

        // 5. Real fill-handle drag on 'amount' row 0 -> row 2, PLUS mid-drag
        //    row shrink + source-column hide!
        //    Fill handle sits at bottom-right corner of 'amount' cell:
        //    x = 200 + 110 - 2 = 308, y = 40 + 40 - 2 = 78.
        controller.cursor.value = MzCellPosition(
          row: 0,
          rowKey: rows[0].id,
          column: 'amount',
        );
        controller.range.setRange(const MzCellRange.cell(0, 'amount'));
        await tester.pumpAndSettle();

        const fillStart = Offset(308, 78);
        final drag1 = await tester.startGesture(fillStart);
        await drag1.moveTo(const Offset(308, 160));
        await tester.pump();
        await drag1.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(fillEvents, isNotEmpty);

        // Start a second fill drag and SHRINK rows + HIDE 'amount' mid-drag!
        final drag2 = await tester.startGesture(fillStart);
        await drag2.moveTo(const Offset(308, 160));
        await tester.pump();
        rebuild(() {
          rows.removeRange(2, rows.length);
          hiddenColumns.add('amount');
          dataVersion++;
        });
        await tester.pump();
        await drag2.moveTo(const Offset(308, 200));
        await drag2.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Restore 'amount' and verify clipboard Delete + mzFillRange!
        rebuild(() => hiddenColumns.remove('amount'));
        await tester.pumpAndSettle();
        controller.cursor.value = MzCellPosition(
          row: 0,
          rowKey: rows[0].id,
          column: 'account',
        );
        controller.range.setRange(const MzCellRange.cell(0, 'account'));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.delete);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(clearEvents, isNotEmpty);

        expect(
          mzFillRange(
            [
              ['10', '20'],
            ],
            height: 3,
            width: 4,
          ),
          [
            ['10', '20', '10', '20'],
            ['10', '20', '10', '20'],
            ['10', '20', '10', '20'],
          ],
        );

        // Unmount cleanly (zero leaks checked by flutter_test_config.dart).
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Scenario 2: full combined enterprise stack (pinned cols/rows + '
      'scroll + Tree guides/glow + RowDetails + RowSwiping + MergedCells + '
      'Selection modes + Marks + Grouping + AnimatedTheme + RTL + resizes)',
      (tester) async {
        final rows = _seedLedger();
        var version = 0;
        var grouped = false;
        final collapsedGroups = <String>{};
        final collapsedTreeKeys = <String>{};
        final expandedDetails = <Object>{};
        final selectedRowKeys = <Object>{'r0'};
        var selectionMode = 'rows';
        var sortKeys = <MzSortKey>[];
        var darkTheme = false;
        var textDirection = TextDirection.ltr;
        var viewportSize = const Size(1200, 620);
        var wideColumns = true;
        final guideTaps = <(int, int)>[];
        final guideHovers = <(int?, int?)>[];
        final swipedRows = <int>[];

        final controller = MzTableController();
        final verticalScroll = ScrollController();
        final horizontalScroll = ScrollController();
        final marks = _LedgerMarks(rowsProvider: () => rows);
        addTearDown(() {
          marks.dispose();
          controller.dispose();
          verticalScroll.dispose();
          horizontalScroll.dispose();
        });

        _GroupedTreeDelegate currentDelegate() => _GroupedTreeDelegate(
          rows: rows,
          groupedByRegion: grouped,
          collapsedGroups: collapsedGroups,
          collapsedTreeKeys: collapsedTreeKeys,
          version: version,
        );

        late StateSetter rebuild;

        MzTableThemeData buildTheme() => darkTheme
            ? MzTableThemeData.fromTokens(
                MzTableTokens.fallbackDark.copyWith(
                  spacing: 6,
                  density: MzTableDensity.comfortable,
                ),
              ).copyWith(
                headerTheme: const MzTableRowThemeData(height: 44),
                dataRowHeight: 44,
              )
            : MzTableThemeData.fromTokens(
                MzTableTokens.fallback.copyWith(
                  spacing: 0,
                  radii: const MzTableRadii(small: 0, medium: 0, large: 0),
                  motion: MzTableMotion.none,
                ),
              ).copyWith(
                headerTheme: const MzTableRowThemeData(height: 40),
                dataRowHeight: 40,
              );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  final delegate = currentDelegate();
                  final columns = <MzColumnNode>[
                    MzColumn(
                      id: 'account',
                      title: 'Account',
                      pin: wideColumns ? MzColumnPin.leading : MzColumnPin.none,
                      width: MzColumnWidth.resizable(wideColumns ? 240 : 180),
                      text: (i) => delegate.dataAt(i)?.account ?? '',
                      value: (i) => delegate.dataAt(i)?.account,
                    ),
                    MzColumnGroup(
                      id: 'financials',
                      label: 'Financials',
                      collapsible: true,
                      children: [
                        MzColumn(
                          id: 'region',
                          title: 'Region',
                          spanRows: true,
                          width: MzColumnWidth.resizable(
                            wideColumns ? 160 : 110,
                          ),
                          text: (i) => delegate.dataAt(i)?.region ?? '',
                          value: (i) => delegate.dataAt(i)?.region,
                        ),
                        MzColumn(
                          id: 'amount',
                          title: 'Amount',
                          width: MzColumnWidth.resizable(
                            wideColumns ? 180 : 110,
                          ),
                          text: (i) => '${delegate.dataAt(i)?.amount ?? 0}',
                          value: (i) => delegate.dataAt(i)?.amount,
                        ),
                        MzColumn(
                          id: 'status',
                          title: 'Status',
                          width: MzColumnWidth.resizable(
                            wideColumns ? 180 : 100,
                          ),
                          text: (i) => delegate.dataAt(i)?.status ?? '',
                          value: (i) => delegate.dataAt(i)?.status,
                        ),
                      ],
                    ),
                    MzColumn(
                      id: 'notes',
                      title: 'Notes',
                      width: MzColumnWidth.resizable(wideColumns ? 260 : 120),
                      text: (i) => 'Standard ${delegate.dataAt(i)?.id ?? ''}',
                    ),
                    MzColumn(
                      id: 'actions',
                      title: 'Actions',
                      actions: const {MzColumnAction.minimize},
                      pin: wideColumns
                          ? MzColumnPin.trailing
                          : MzColumnPin.none,
                      width: MzColumnWidth.fixed(wideColumns ? 140 : 80),
                      text: (i) => 'Act $i',
                    ),
                  ];

                  final grouping = MzTableGrouping(
                    groupedColumns: grouped ? const ['region'] : const [],
                    pinFooters: true,
                    groupRowBuilder: (context, index, group) =>
                        Text('Group ${group.value} (${group.count})'),
                    footerBuilder: (context, index, group) => Text(
                      'End ${group?.value}: ${group?.aggregates['amount']}',
                    ),
                    onExpansionChanged: (change) {
                      rebuild(() {
                        final k = '${change.key}';
                        change.expanded
                            ? collapsedGroups.remove(k)
                            : collapsedGroups.add(k);
                        version++;
                      });
                    },
                    onGroupingChanged: (change) {
                      rebuild(() {
                        grouped = change.columnIds.isNotEmpty;
                        version++;
                      });
                    },
                  );

                  final selection = switch (selectionMode) {
                    'cells' => const MzTableSelection.cells(columns: true),
                    'columns' => const MzTableSelection.columns(),
                    _ => MzTableSelection.rows(
                      selected: MzSelectedRows(selectedRowKeys),
                      checkboxColumn: const MzCheckboxColumn(),
                      checkboxShiftRange: true,
                      onChanged: (change) {
                        rebuild(() {
                          if (change.allExcept case final except?) {
                            selectedRowKeys
                              ..clear()
                              ..addAll(
                                rows
                                    .map((r) => r.id)
                                    .where((id) => !except.contains(id)),
                              );
                          } else {
                            if (change.only) selectedRowKeys.clear();
                            selectedRowKeys
                              ..addAll(change.selected)
                              ..removeAll(change.deselected);
                          }
                        });
                      },
                    ),
                  };

                  return Directionality(
                    textDirection: textDirection,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: viewportSize.width,
                        height: viewportSize.height,
                        child: MzAnimatedTableTheme(
                          data: buildTheme(),
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeInBack,
                          child: Column(
                            children: [
                              MzTableGroupPanel(
                                columns: columns,
                                grouping: grouping,
                              ),
                              Expanded(
                                child: CustomScrollView(
                                  controller: verticalScroll,
                                  slivers: [
                                    MzSliverTable(
                                      controller: controller,
                                      delegate: delegate,
                                      columns: columns,
                                      horizontalDetails:
                                          ScrollableDetails.horizontal(
                                            controller: horizontalScroll,
                                          ),
                                      pinning: wideColumns
                                          ? const MzTablePinning(
                                              leadingRowCount: 1,
                                              trailingRowCount: 1,
                                              budget: MzPinBudget(
                                                minBody: MzPinExtent.fraction(
                                                  0.35,
                                                ),
                                                minimizeFirst: true,
                                              ),
                                            )
                                          : null,
                                      navigation:
                                          const MzTableNavigation.cells(),
                                      selection: selection,
                                      sorting: MzTableSorting(
                                        sortKeys: sortKeys,
                                        onSort: (change) {
                                          rebuild(() {
                                            sortKeys = change.keys;
                                            version++;
                                          });
                                        },
                                      ),
                                      filtering: MzTableFiltering(
                                        onChanged: (change) {
                                          marks.needle =
                                              change.input.text ?? '';
                                        },
                                      ),
                                      grouping: grouping,
                                      tree: MzTableTree(
                                        column: 'account',
                                        indent: 22,
                                        guides: MzTreeGuides.rounded(
                                          indent: 22,
                                          highlight: MzTreeGuideHighlight(
                                            alwaysGlowWhen: (index, item) =>
                                                index == 1,
                                          ),
                                          onGuideTap: (index, level) =>
                                              guideTaps.add((index, level)),
                                          onGuideHover: (index, level) =>
                                              guideHovers.add((index, level)),
                                        ),
                                        onExpansionChanged: (change) {
                                          rebuild(() {
                                            final k = '${change.key}';
                                            change.expanded
                                                ? collapsedTreeKeys.remove(k)
                                                : collapsedTreeKeys.add(k);
                                            version++;
                                          });
                                        },
                                      ),
                                      mergedCells: MzMergedCells(
                                        columnSpan: (row, col) =>
                                            col.id == 'status' && row == 6
                                            ? 2
                                            : 1,
                                      ),
                                      rowDetails: MzRowDetails(
                                        expanded: expandedDetails,
                                        onExpansionChanged: (change) {
                                          rebuild(() {
                                            change.expanded
                                                ? expandedDetails.add(
                                                    change.key,
                                                  )
                                                : expandedDetails.remove(
                                                    change.key,
                                                  );
                                          });
                                        },
                                        builder: (context, row) => Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: Text(
                                            'Details for '
                                            '${delegate.dataAt(row)?.id}',
                                          ),
                                        ),
                                      ),
                                      rowSwiping: MzRowSwiping(
                                        start: [
                                          MzSwipeAction(
                                            label: 'Pin',
                                            onPressed: swipedRows.add,
                                          ),
                                        ],
                                        end: [
                                          MzSwipeAction(
                                            label: 'Archive',
                                            destructive: true,
                                            onPressed: (idx) {
                                              swipedRows.add(idx);
                                              rebuild(() {
                                                final item = delegate.dataAt(
                                                  idx,
                                                );
                                                if (item != null) {
                                                  rows.removeWhere(
                                                    (r) => r.id == item.id,
                                                  );
                                                  version++;
                                                }
                                              });
                                            },
                                          ),
                                        ],
                                      ),
                                      cellMarks: marks,
                                      footer: MzTableFooter.totals(
                                        totals: {
                                          'amount': rows.fold<int>(
                                            0,
                                            (s, r) => s + r.amount,
                                          ),
                                        },
                                        labelColumn: 'account',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              MzTableStatusBar(
                                controller: controller,
                                delegate: delegate,
                                selectedRowCount: selectedRowKeys.length,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        // Pump frames (continuous alwaysGlowWhen animation never settles).
        Future<void> pumpFrames([int count = 3]) async {
          for (var i = 0; i < count; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
        }

        await pumpFrames();
        expect(tester.takeException(), isNull);

        // 1. Horizontal & vertical scroll with pinned columns + pinned rows +
        //    merged cells + glowing tree guides!
        if (horizontalScroll.hasClients &&
            horizontalScroll.position.maxScrollExtent > 0) {
          horizontalScroll.jumpTo(horizontalScroll.position.maxScrollExtent);
          await tester.pump();
          horizontalScroll.jumpTo(0);
          await tester.pump();
        }
        if (verticalScroll.hasClients &&
            verticalScroll.position.maxScrollExtent > 0) {
          verticalScroll.jumpTo(verticalScroll.position.maxScrollExtent);
          await tester.pump();
          verticalScroll.jumpTo(0);
          await tester.pump();
        }
        expect(tester.takeException(), isNull);

        // 2. Expand RowDetails on a row participating in spanRows ('r1'),
        //    collapse & expand tree branch 'r1', toggle grouping on & off!
        rebuild(() => expandedDetails.add('r1'));
        await pumpFrames();
        expect(find.text('Details for r1'), findsOneWidget);

        rebuild(() {
          collapsedTreeKeys.add('r1');
          version++;
        });
        await pumpFrames();
        expect(tester.takeException(), isNull);
        rebuild(() {
          collapsedTreeKeys.remove('r1');
          version++;
        });
        await pumpFrames();

        rebuild(() {
          grouped = true;
          version++;
        });
        await pumpFrames();
        expect(find.textContaining('Group EMEA'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Collapse EMEA group while grouped + tree + details + pinned cols!
        rebuild(() {
          collapsedGroups.add('group:EMEA');
          version++;
        });
        await pumpFrames();
        expect(tester.takeException(), isNull);

        rebuild(() {
          collapsedGroups.clear();
          grouped = false;
          version++;
        });
        await pumpFrames();

        // 3. Switch selection modes (.rows -> .cells -> .columns -> .rows)
        //    and drive live marks needle notifications!
        for (final mode in const ['cells', 'columns', 'rows']) {
          marks.needle = mode == 'cells' ? 'Cloud' : '';
          rebuild(() => selectionMode = mode);
          await pumpFrames();
          expect(tester.takeException(), isNull);
        }

        // 4. Touch row-swiping when columns fit viewport: drag row 2 left
        //    (reveal end action 'Archive'), then delete swiped row while open
        //    and flip RTL!
        rebuild(() {
          wideColumns = false;
          viewportSize = const Size(900, 620);
        });
        await pumpFrames();
        final tableTopLeft = tester.getTopLeft(find.byType(CustomScrollView));
        final row2Center = tableTopLeft + const Offset(220, 220);
        final swipe1 = await tester.startGesture(row2Center);
        await swipe1.moveBy(const Offset(-90, 0));
        await tester.pump();
        await swipe1.up();
        await pumpFrames(6);
        expect(tester.takeException(), isNull);

        rebuild(() {
          rows.removeWhere((r) => r.id == 'r2');
          textDirection = TextDirection.rtl;
          version++;
        });
        await pumpFrames();
        expect(tester.takeException(), isNull);

        // 5. Mid-flight MzAnimatedTableTheme Light <-> Dark interruptions
        //    with Curves.easeInBack (overshoots t < 0!) + verify interpolated
        //    tokens never produce negative spacing, radii, or motion durations!
        rebuild(() {
          wideColumns = true;
          darkTheme = true;
          viewportSize = const Size(320, 480);
        });
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.takeException(), isNull);
        final midTokens = MzTableTheme.of(
          tester.element(find.byType(MzSliverTable)),
        ).tokens!;
        expect(midTokens.spacing, greaterThanOrEqualTo(0));
        expect(midTokens.radii.small, greaterThanOrEqualTo(0));
        expect(midTokens.radii.medium, greaterThanOrEqualTo(0));
        expect(midTokens.radii.large, greaterThanOrEqualTo(0));
        expect(midTokens.motion.short, greaterThanOrEqualTo(Duration.zero));
        expect(midTokens.motion.medium, greaterThanOrEqualTo(Duration.zero));
        expect(midTokens.motion.long, greaterThanOrEqualTo(Duration.zero));

        // Interrupt mid-animation at t=0.25 -> flip back to Light + 180px!
        rebuild(() {
          darkTheme = false;
          viewportSize = const Size(180, 400);
          textDirection = TextDirection.ltr;
        });
        await tester.pump(const Duration(milliseconds: 90));
        expect(tester.takeException(), isNull);

        // Interrupt again at t=0.37 -> Dark + 1440px + RTL, then unmount
        // mid-animation!
        rebuild(() {
          darkTheme = true;
          viewportSize = const Size(1440, 700);
          textDirection = TextDirection.rtl;
        });
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Scenario 3: 120-step seeded stateful chaos-monkey fuzzer across '
      'live MzTable mutations, layout/pin/edit/select/theme/RTL/scroll',
      (tester) async {
        final rng = math.Random(20261208);
        var rows = _seedLedger();
        var nextId = 100;
        var version = 0;
        var grouped = false;
        final collapsedGroups = <String>{};
        final collapsedTree = <String>{};
        final expandedDetails = <Object>{};
        final selectedKeys = <Object>{};
        var selectionIdx = 0;
        var editModeIdx = 0;
        var dark = false;
        var rtl = false;
        var viewport = const Size(960, 560);
        var colOrder = ['account', 'region', 'amount', 'status', 'actions'];
        final hiddenCols = <String>{};
        final minimizedCols = <String>{};
        var pinLead = true;
        var pinTrail = true;
        var showFooter = true;
        var showFilterRow = true;
        var rowReorderEnabled = false;

        final controller = MzTableController();
        final vScroll = ScrollController();
        final hScroll = ScrollController();
        final marks = _LedgerMarks(rowsProvider: () => rows);
        addTearDown(() {
          marks.dispose();
          controller.dispose();
          vScroll.dispose();
          hScroll.dispose();
        });

        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  final delegate = _GroupedTreeDelegate(
                    rows: rows,
                    groupedByRegion: grouped,
                    collapsedGroups: collapsedGroups,
                    collapsedTreeKeys: collapsedTree,
                    version: version,
                  );

                  MzColumn buildCol(String id) => switch (id) {
                    'account' => MzColumn(
                      id: 'account',
                      title: 'Account',
                      pin: pinLead ? MzColumnPin.leading : MzColumnPin.none,
                      minimized: minimizedCols.contains('account'),
                      width: const MzColumnWidth.resizable(180),
                      text: (i) => delegate.dataAt(i)?.account ?? '',
                      value: (i) => delegate.dataAt(i)?.account,
                      editor: (c, cell, draft) =>
                          MzCellTextEditor(cell: cell, draft: draft),
                    ),
                    'region' => MzColumn(
                      id: 'region',
                      title: 'Region',
                      spanRows: true,
                      minimized: minimizedCols.contains('region'),
                      width: const MzColumnWidth.resizable(120),
                      text: (i) => delegate.dataAt(i)?.region ?? '',
                      value: (i) => delegate.dataAt(i)?.region,
                    ),
                    'amount' => MzColumn(
                      id: 'amount',
                      title: 'Amount',
                      minimized: minimizedCols.contains('amount'),
                      width: const MzColumnWidth.resizable(120),
                      text: (i) => '${delegate.dataAt(i)?.amount ?? 0}',
                      value: (i) => delegate.dataAt(i)?.amount,
                      parse: (s) => int.tryParse(s) ?? 0,
                      editor: (c, cell, draft) =>
                          MzCellTextEditor(cell: cell, draft: draft),
                    ),
                    'status' => MzColumn(
                      id: 'status',
                      title: 'Status',
                      minimized: minimizedCols.contains('status'),
                      width: const MzColumnWidth.resizable(120),
                      type: MzColumnType.choice<String>(
                        value: (i) => delegate.dataAt(i)?.status ?? 'Open',
                        options: const ['Open', 'Pending', 'Closed'],
                        labelOf: (v) => v,
                        editable: true,
                      ),
                    ),
                    _ => MzColumn(
                      id: 'actions',
                      title: 'Actions',
                      actions: const {MzColumnAction.minimize},
                      pin: pinTrail ? MzColumnPin.trailing : MzColumnPin.none,
                      minimized: minimizedCols.contains('actions'),
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'Do $i',
                    ),
                  };

                  final activeCols = <MzColumnNode>[
                    for (final id in colOrder)
                      if (!hiddenCols.contains(id)) buildCol(id),
                  ];
                  if (activeCols.isEmpty) {
                    activeCols.add(buildCol('account'));
                  }

                  final selection = switch (selectionIdx) {
                    1 => const MzTableSelection.cells(columns: true),
                    2 => const MzTableSelection.columns(),
                    _ => MzTableSelection.rows(
                      selected: MzSelectedRows(selectedKeys),
                      checkboxColumn: const MzCheckboxColumn(),
                      onChanged: (c) => rebuild(() {
                        if (c.only) selectedKeys.clear();
                        selectedKeys
                          ..addAll(c.selected)
                          ..removeAll(c.deselected);
                      }),
                    ),
                  };

                  final editing = switch (editModeIdx) {
                    2 => null,
                    1 => MzTableEditing(
                      mode: MzEditMode.row,
                      rowEditors: MzRowEditors.all,
                      onEdit: (e) {
                        if (e is MzCellEditEnd &&
                            e.reason != MzCellEditEndReason.escape) {
                          rebuild(() {
                            final hit = rows.cast<_LedgerRow?>().firstWhere(
                              (r) => r?.id == e.rowKey,
                              orElse: () => null,
                            );
                            if (hit != null && e.columnId == 'account') {
                              hit.account = '${e.value}';
                              version++;
                            }
                          });
                        }
                      },
                    ),
                    _ => MzTableEditing(
                      onEdit: (e) {
                        if (e is MzCellEditEnd &&
                            e.reason != MzCellEditEndReason.escape) {
                          rebuild(() {
                            final hit = rows.cast<_LedgerRow?>().firstWhere(
                              (r) => r?.id == e.rowKey,
                              orElse: () => null,
                            );
                            if (hit != null && e.columnId == 'account') {
                              hit.account = '${e.value}';
                              version++;
                            }
                          });
                        }
                      },
                    ),
                  };

                  return Directionality(
                    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: viewport.width,
                        height: viewport.height,
                        child: MzAnimatedTableTheme(
                          data: MzTableThemeData.fromTokens(
                            dark
                                ? MzTableTokens.fallbackDark
                                : MzTableTokens.fallback,
                          ),
                          duration: const Duration(milliseconds: 120),
                          curve: Curves.easeOutBack,
                          child: MzTable(
                            controller: controller,
                            delegate: delegate,
                            columns: activeCols,
                            verticalDetails: ScrollableDetails.vertical(
                              controller: vScroll,
                            ),
                            horizontalDetails: ScrollableDetails.horizontal(
                              controller: hScroll,
                            ),
                            navigation: const MzTableNavigation.cells(),
                            selection: selection,
                            editing: editing,
                            filtering: MzTableFiltering(
                              filterRow: showFilterRow,
                              onChanged: (c) =>
                                  marks.needle = c.input.text ?? '',
                            ),
                            grouping: MzTableGrouping(
                              groupedColumns: grouped
                                  ? const ['region']
                                  : const [],
                              pinFooters: true,
                              onExpansionChanged: (c) => rebuild(() {
                                final k = '${c.key}';
                                c.expanded
                                    ? collapsedGroups.remove(k)
                                    : collapsedGroups.add(k);
                                version++;
                              }),
                            ),
                            tree: MzTableTree(
                              column: 'account',
                              guides: MzTreeGuides.rounded(
                                highlight: MzTreeGuideHighlight(
                                  alwaysGlowWhen: (i, _) => i.isEven,
                                ),
                                onGuideTap: (_, _) {},
                              ),
                              onExpansionChanged: (c) => rebuild(() {
                                final k = '${c.key}';
                                c.expanded
                                    ? collapsedTree.remove(k)
                                    : collapsedTree.add(k);
                                version++;
                              }),
                            ),
                            mergedCells: MzMergedCells(
                              columnSpan: (r, col) =>
                                  col.id == 'status' && r == 0 ? 2 : 1,
                            ),
                            rowDetails: MzRowDetails(
                              expanded: expandedDetails,
                              onExpansionChanged: (c) => rebuild(() {
                                c.expanded
                                    ? expandedDetails.add(c.key)
                                    : expandedDetails.remove(c.key);
                              }),
                              builder: (_, r) => Text('Detail $r'),
                            ),
                            rowSwiping: MzRowSwiping(
                              end: [
                                MzSwipeAction(
                                  label: 'Del',
                                  destructive: true,
                                  onPressed: (_) {},
                                ),
                              ],
                            ),
                            rowReordering: rowReorderEnabled
                                ? MzRowReordering(
                                    onReorder: (e) {
                                      if (e is MzRowReorderEnd &&
                                          e.from < rows.length &&
                                          e.to < rows.length) {
                                        rebuild(() {
                                          final moved = rows.removeAt(e.from);
                                          rows.insert(e.to, moved);
                                          version++;
                                        });
                                      }
                                    },
                                  )
                                : null,
                            pinning: MzTablePinning(
                              leadingRowCount: rows.length >= 4 && !grouped
                                  ? 1
                                  : 0,
                              budget: const MzPinBudget(
                                minBody: MzPinExtent.fraction(0.3),
                                minimizeFirst: true,
                              ),
                            ),
                            cellMarks: marks,
                            footer: showFooter
                                ? MzTableFooter.totals(
                                    totals: {
                                      'amount': rows.fold<int>(
                                        0,
                                        (s, r) => s + r.amount,
                                      ),
                                    },
                                  )
                                : null,
                            emptyBuilder: (_) =>
                                const Center(child: Text('No ledger rows')),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));

        const viewports = [
          Size(1280, 640),
          Size(960, 560),
          Size(480, 420),
          Size(320, 480),
          Size(220, 360),
        ];

        for (var step = 0; step < 120; step++) {
          final action = rng.nextInt(18);
          switch (action) {
            case 0:
              rebuild(() {
                final id = 'chaos-${nextId++}';
                final at = rows.isEmpty ? 0 : rng.nextInt(rows.length + 1);
                rows.insert(
                  at,
                  _LedgerRow(
                    id: id,
                    account: 'Acct $id',
                    region: const ['EMEA', 'APAC', 'LATAM'][rng.nextInt(3)],
                    amount: rng.nextInt(900) + 10,
                    verified: rng.nextBool(),
                    status: const ['Open', 'Pending', 'Closed'][rng.nextInt(3)],
                    posted: DateTime(2026, 1 + rng.nextInt(11)),
                  ),
                );
                version++;
              });
            case 1:
              if (rows.isNotEmpty) {
                rebuild(() {
                  rows.removeAt(rng.nextInt(rows.length));
                  version++;
                });
              }
            case 2:
              if (rows.length > 1) {
                rebuild(() {
                  rows.shuffle(rng);
                  version++;
                });
              }
            case 3:
              rebuild(() {
                rows = rows.isEmpty ? _seedLedger() : [];
                version++;
              });
            case 4:
              rebuild(() {
                grouped = !grouped;
                if (grouped && rng.nextBool()) {
                  collapsedGroups.add('group:EMEA');
                } else {
                  collapsedGroups.clear();
                }
                version++;
              });
            case 5:
              rebuild(() {
                const key = 'r0';
                collapsedTree.contains(key)
                    ? collapsedTree.remove(key)
                    : collapsedTree.add(key);
                version++;
              });
            case 6:
              if (rows.isNotEmpty) {
                rebuild(() {
                  final id = rows[rng.nextInt(rows.length)].id;
                  expandedDetails.contains(id)
                      ? expandedDetails.remove(id)
                      : expandedDetails.add(id);
                });
              }
            case 7:
              rebuild(() => selectionIdx = rng.nextInt(3));
            case 8:
              rebuild(() => editModeIdx = rng.nextInt(3));
              await tester.pump();
              if (editModeIdx != 2 &&
                  rows.isNotEmpty &&
                  !grouped &&
                  !hiddenCols.contains('account') &&
                  !minimizedCols.contains('account')) {
                controller.cursor.value = MzCellPosition(
                  row: 0,
                  rowKey: rows[0].id,
                  column: 'account',
                  active: true,
                );
              } else {
                controller.endEdit();
              }
            case 9:
              rebuild(() {
                colOrder = List<String>.of(colOrder)..shuffle(rng);
                final pick = colOrder[rng.nextInt(colOrder.length)];
                if (rng.nextBool()) {
                  hiddenCols.contains(pick)
                      ? hiddenCols.remove(pick)
                      : hiddenCols.add(pick);
                } else {
                  minimizedCols.contains(pick)
                      ? minimizedCols.remove(pick)
                      : minimizedCols.add(pick);
                }
              });
            case 10:
              rebuild(() {
                pinLead = rng.nextBool();
                pinTrail = rng.nextBool();
                showFooter = rng.nextBool();
                showFilterRow = rng.nextBool();
                rowReorderEnabled = rng.nextBool();
              });
            case 11:
              rebuild(() {
                dark = !dark;
                rtl = !rtl;
              });
            case 12:
              rebuild(
                () => viewport = viewports[rng.nextInt(viewports.length)],
              );
            case 13:
              if (vScroll.hasClients && vScroll.position.maxScrollExtent > 0) {
                vScroll.jumpTo(
                  rng.nextDouble() * vScroll.position.maxScrollExtent,
                );
              }
              if (hScroll.hasClients && hScroll.position.maxScrollExtent > 0) {
                hScroll.jumpTo(
                  rng.nextDouble() * hScroll.position.maxScrollExtent,
                );
              }
            case 14:
              const keys = [
                LogicalKeyboardKey.arrowDown,
                LogicalKeyboardKey.arrowUp,
                LogicalKeyboardKey.arrowRight,
                LogicalKeyboardKey.arrowLeft,
                LogicalKeyboardKey.tab,
                LogicalKeyboardKey.escape,
                LogicalKeyboardKey.enter,
              ];
              await tester.sendKeyEvent(keys[rng.nextInt(keys.length)]);
            case 15:
              const needles = ['', 'Cloud', 'Acct', 'Rev'];
              marks.needle = needles[rng.nextInt(needles.length)];
            case 16:
              final x = 16.0 + rng.nextDouble() * (viewport.width - 32);
              final y = 16.0 + rng.nextDouble() * (viewport.height - 32);
              await tester.tapAt(Offset(x, y));
            case 17:
              if (rows.isNotEmpty) {
                rebuild(() {
                  final id = rows[rng.nextInt(rows.length)].id;
                  selectedKeys.contains(id)
                      ? selectedKeys.remove(id)
                      : selectedKeys.add(id);
                });
              }
          }
          // Pump partial animation frame to catch mid-flight lerp/layout bugs!
          await tester.pump(const Duration(milliseconds: 35));
          expect(
            tester.takeException(),
            isNull,
            reason: 'Exception at chaos step #$step (action=$action)',
          );
        }

        // Pump remaining frames & cleanly unmount -> 0 leaks, 0 pending timers!
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Scenario 4: table-owned controller clears open edit when editing is '
      'disabled or column loses its editor (no zombie editor resurrection)',
      (tester) async {
        final rows = _seedLedger();
        var editingEnabled = true;
        var columnEditable = true;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 600,
                  height: 400,
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      rebuild = setState;
                      return MzTableTheme(
                        data: const MzTableThemeData(
                          headerTheme: MzTableRowThemeData(height: 40),
                          dataRowHeight: 40,
                        ),
                        child: MzTable.builder(
                          rowCount: rows.length,
                          rowKey: (i) => rows[i].id,
                          itemExtent: 40,
                          navigation: const MzTableNavigation.cells(),
                          editing: editingEnabled
                              ? const MzTableEditing()
                              : null,
                          columns: [
                            MzColumn(
                              id: 'account',
                              title: 'Account',
                              width: const MzColumnWidth.fixed(220),
                              text: (i) => rows[i].account,
                              editor: columnEditable
                                  ? (c, cell, draft) => MzCellTextEditor(
                                      cell: cell,
                                      draft: draft,
                                    )
                                  : null,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Double-tap row 0 'account' to open inline editor on table's own ctrl.
        const r0 = Offset(100, 60);
        await tester.tapAt(r0);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(r0);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsOneWidget);

        // Disable editing (read-only mode), then re-enable editing ->
        // editor MUST NOT resurrect!
        rebuild(() => editingEnabled = false);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsNothing);

        rebuild(() => editingEnabled = true);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsNothing);

        // Re-open editor, remove column's editor (read-only column), then
        // restore column's editor -> editor MUST NOT resurrect!
        await tester.tapAt(r0);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(r0);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsOneWidget);

        rebuild(() => columnEditable = false);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsNothing);

        rebuild(() => columnEditable = true);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
