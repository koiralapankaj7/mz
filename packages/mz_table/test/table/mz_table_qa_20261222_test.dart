import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/timeline.dart';

const _boundaryKey = ValueKey('qa_audit_boundary');

Widget _plainHost(
  Widget child, {
  Size size = const Size(600, 400),
  TextDirection direction = TextDirection.ltr,
  MediaQueryData? media,
  Key? key,
  TextStyle style = const TextStyle(fontSize: 14, color: Color(0xFF000000)),
}) => MediaQuery(
  key: key,
  data: media ?? MediaQueryData(size: size),
  child: Directionality(
    textDirection: direction,
    child: DefaultTextStyle(
      style: style,
      child: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: _boundaryKey,
          child: SizedBox.fromSize(size: size, child: child),
        ),
      ),
    ),
  ),
);

Widget _app(Widget child, {bool materialTable = false}) => MaterialApp(
  home: Scaffold(
    body: materialTable ? MzMaterialTableTheme(child: child) : child,
  ),
);

List<RenderMzTableRow> _rowsOf(WidgetTester t) {
  final out = <RenderMzTableRow>[];
  void walk(RenderObject o) {
    if (o is RenderMzTableRow) out.add(o);
    o.visitChildren(walk);
  }

  walk(t.renderObject(find.byKey(_boundaryKey)));
  return out;
}

Future<Uint8List> _shot(WidgetTester t, {double ratio = 1}) async {
  final b = t.renderObject<RenderRepaintBoundary>(find.byKey(_boundaryKey));
  return (await t.runAsync(() async {
    final image = await b.toImage(pixelRatio: ratio);
    final d = await image.toByteData();
    image.dispose();
    return d!.buffer.asUint8List();
  }))!;
}

int _diffPixels(Uint8List a, Uint8List b) {
  if (a.length != b.length) return -1;
  var n = 0;
  for (var i = 0; i < a.length; i += 4) {
    if (a[i] != b[i] ||
        a[i + 1] != b[i + 1] ||
        a[i + 2] != b[i + 2] ||
        a[i + 3] != b[i + 3]) {
      n++;
    }
  }
  return n;
}

Future<void> _loadRoboto() async {
  const base =
      '/Users/Pankaj/fvm/versions/3.47.2/bin/cache/artifacts/material_fonts';
  if (!File('$base/Roboto-Regular.ttf').existsSync()) return;
  Future<ByteData> read(String p) async =>
      ByteData.sublistView(File(p).readAsBytesSync());
  final roboto = FontLoader('Roboto')
    ..addFont(read('$base/Roboto-Regular.ttf'))
    ..addFont(read('$base/Roboto-Bold.ttf'));
  await roboto.load();
}

class _Rows {
  _Rows(int count, [List<String> cols = const ['a', 'b', 'c']])
    : list = [
        for (var i = 0; i < count; i++)
          {'id': i, for (final c in cols) c: '$c$i'},
      ];
  List<Map<String, Object?>> list;

  Map<String, Object?> byId(Object? id) =>
      list.firstWhere((r) => r['id'] == id);

  void edit(MzCellEditEvent e) {
    if (e is MzCellEditEnd && !e.cancelled) {
      byId(e.rowKey)[e.columnId as String] = e.value;
    }
  }
}

List<MzColumn> _textColumns(
  _Rows rows, {
  List<String> ids = const ['a', 'b', 'c'],
  double width = 120,
}) => [
  for (final id in ids)
    MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: MzColumnWidth.fixed(width),
      text: (r) => '${rows.list[r][id] ?? ''}',
      editor: (context, cell, draft) =>
          MzCellTextEditor(cell: cell, draft: draft),
    ),
];

class _Host extends StatefulWidget {
  const _Host(this.builder);
  final Widget Function(BuildContext context, StateSetter setState) builder;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  void refresh([VoidCallback? fn]) => setState(fn ?? () {});
  @override
  Widget build(BuildContext context) => widget.builder(context, setState);
}

_HostState _host(WidgetTester t) => t.state<_HostState>(find.byType(_Host));

Offset _cellAt(MzTableController c, int row, String col) {
  // ignore: invalid_use_of_internal_member
  final rect = c.client!.cellRect(row, col);
  if (rect == null) throw StateError('cell $row/$col not on screen');
  return rect.center;
}

Offset _headerAt(MzTableController c, String col) {
  // ignore: invalid_use_of_internal_member
  final rect = c.client!.cellRect(0, col)!;
  return Offset(rect.center.dx, rect.top - 12);
}

Future<void> _key(
  WidgetTester t,
  LogicalKeyboardKey k, {
  bool shift = false,
  bool cmd = false,
  bool alt = false,
}) async {
  final c = defaultTargetPlatform == TargetPlatform.macOS
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  if (cmd) await t.sendKeyDownEvent(c);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  if (alt) await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await t.sendKeyEvent(k);
  if (alt) await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (cmd) await t.sendKeyUpEvent(c);
  await t.pump();
}

class _FakeClip {
  _FakeClip(WidgetTester t, [this.text]) {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          text = (call.arguments as Map)['text'] as String?;
        }
        if (call.method == 'Clipboard.getData') {
          return text == null ? null : {'text': text};
        }
        if (call.method == 'Clipboard.hasStrings') return {'value': true};
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }
  String? text;
}

Future<MzCellEditEnd?> _tabThrough(WidgetTester t, MzColumnType type) async {
  final c = MzTableController();
  addTearDown(c.dispose);
  final events = <MzCellEditEvent>[];
  await t.pumpWidget(
    _app(
      MzTable.builder(
        controller: c,
        rowCount: 3,
        rowKey: (r) => r,
        itemExtent: 40,
        columns: [
          MzColumn(id: 'x', title: 'X', type: type),
          MzColumn(
            id: 'z',
            title: 'Z',
            text: (r) => 'z',
            editor: (_, cell, d) => MzCellTextEditor(cell: cell, draft: d),
          ),
        ],
        editing: MzTableEditing(onEdit: events.add),
      ),
    ),
  );
  await t.tapAt(_cellAt(c, 1, 'x'));
  await t.pump(const Duration(milliseconds: 400));
  await _key(t, LogicalKeyboardKey.enter);
  await _key(t, LogicalKeyboardKey.tab);
  await t.pump();
  return events.whereType<MzCellEditEnd>().firstOrNull;
}

void main() {
  setUpAll(_loadRoboto);

  group('Critical & High editing / interaction findings', () {
    testWidgets('TIN-1: leaving date cell unchanged preserves time and UTC', (
      t,
    ) async {
      final at = DateTime.utc(2026, 3, 4, 15, 30);
      final end = await _tabThrough(
        t,
        MzColumnType.date(value: (r) => at, editable: true),
      );
      expect(end, isNotNull);
      expect(end!.value, at);
      expect((end.value! as DateTime).isUtc, isTrue);
    });

    testWidgets('TIN-2: leaving duplicate-label choice cell keeps option 2', (
      t,
    ) async {
      final end = await _tabThrough(
        t,
        MzColumnType.choice<int>(
          value: (r) => 2,
          options: const [1, 2, 3],
          labelOf: (id) => id == 3 ? 'Ann Lee' : 'John Smith',
          editable: true,
        ),
      );
      expect(end, isNotNull);
      expect(end!.value, 2);
    });

    testWidgets('TIN-3: leaving out-of-options choice cell keeps value', (
      t,
    ) async {
      final end = await _tabThrough(
        t,
        MzColumnType.choice<String>(
          value: (r) => 'archived',
          options: const ['open', 'closed'],
          editable: true,
        ),
      );
      expect(end, isNotNull);
      expect(end!.value, 'archived');
    });

    testWidgets('TIN-3: leaving null boolean cell unchanged keeps null', (
      t,
    ) async {
      final end = await _tabThrough(
        t,
        MzColumnType.boolean(value: (r) => null, editable: true),
      );
      expect(end, isNotNull);
      expect(end!.value, isNull);
    });

    testWidgets('TIN-5: Tab leaves an unchanged NaN or Infinity number cell', (
      t,
    ) async {
      final nanEnd = await _tabThrough(
        t,
        MzColumnType.number(value: (r) => double.nan, editable: true),
      );
      expect(nanEnd, isNotNull);
      expect((nanEnd!.value! as num).isNaN, isTrue);

      final infEnd = await _tabThrough(
        t,
        MzColumnType.number(value: (r) => double.infinity, editable: true),
      );
      expect(infEnd, isNotNull);
      expect(infEnd!.value, double.infinity);
    });

    testWidgets('TIN-4: refused edit does not steal focus on parent rebuild', (
      t,
    ) async {
      final rows = _Rows(5);
      final c = MzTableController();
      addTearDown(c.dispose);
      const outside = Key('outside');
      await t.pumpWidget(
        _app(
          _Host(
            (context, set) => Column(
              children: [
                TextField(key: outside, onChanged: (_) => set(() {})),
                Expanded(
                  child: MzTable.builder(
                    controller: c,
                    rowCount: 5,
                    rowKey: (r) => rows.list[r]['id'],
                    columns: _textColumns(rows),
                    itemExtent: 40,
                    editing: MzTableEditing(
                      onEdit: (e) => set(() => rows.edit(e)),
                      validate: (r, col, v) =>
                          v == 'bad' ? 'Not allowed' : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await t.tapAt(_cellAt(c, 1, 'a'));
      await t.pump(const Duration(milliseconds: 400));
      await _key(t, LogicalKeyboardKey.enter);
      await t.enterText(
        find.descendant(
          of: find.byType(MzCellTextEditor),
          matching: find.byType(EditableText),
        ),
        'bad',
      );
      await t.pump();
      await t.tap(find.byKey(outside));
      await t.pump();
      final field = t.state<EditableTextState>(
        find.descendant(
          of: find.byKey(outside),
          matching: find.byType(EditableText),
        ),
      );
      expect(field.widget.focusNode.hasFocus, isTrue);
      t.testTextInput.enterText('h');
      await t.pump();
      await t.pump();
      t.testTextInput.enterText('he');
      await t.pump();
      expect((field.widget.controller.text, c.draft.text?.text), ('he', 'bad'));
    });

    for (final how in ['click', 'F2']) {
      testWidgets('TIN-6: typed date survives $how and Enter commits it', (
        t,
      ) async {
        final c = MzTableController();
        addTearDown(c.dispose);
        final events = <MzCellEditEvent>[];
        await t.pumpWidget(
          _app(
            materialTable: true,
            MzTable.builder(
              controller: c,
              rowCount: 3,
              rowKey: (r) => r,
              itemExtent: 40,
              columns: [
                MzColumn(
                  id: 'd',
                  title: 'D',
                  type: MzColumnType.date(
                    value: (r) => DateTime(2026, 1, 2),
                    editable: true,
                  ),
                ),
              ],
              editing: MzTableEditing(onEdit: events.add),
            ),
          ),
        );
        await t.tapAt(_cellAt(c, 0, 'd'));
        await t.pump(const Duration(milliseconds: 400));
        await _key(t, LogicalKeyboardKey.digit2);
        final text = find.descendant(
          of: find.byType(MzCellTextEditor),
          matching: find.byType(EditableText),
        );
        await t.enterText(text, '2027-03-04');
        if (how == 'F2') {
          await _key(t, LogicalKeyboardKey.f2);
        } else {
          await t.tapAt(_cellAt(c, 0, 'd'));
        }
        await t.pumpAndSettle();
        expect(text, findsOneWidget);
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
        expect(events.whereType<MzCellEditEnd>().length, 1);
      });
    }

    testWidgets('TIN-22: validateRow receives every column value of the row', (
      t,
    ) async {
      final rows = _Rows(5);
      final c = MzTableController();
      addTearDown(c.dispose);
      final seen = <Map<Object, Object?>>[];
      await t.pumpWidget(
        _app(
          MzTable.builder(
            controller: c,
            rowCount: 5,
            rowKey: (r) => r,
            itemExtent: 40,
            columns: _textColumns(rows),
            editing: MzTableEditing(
              validateRow: (row, values) {
                seen.add(values);
                return null;
              },
              onEdit: rows.edit,
            ),
          ),
        ),
      );
      await t.tapAt(_cellAt(c, 1, 'b'));
      await t.pump(const Duration(milliseconds: 400));
      await _key(t, LogicalKeyboardKey.f2);
      await t.enterText(find.byType(EditableText).last, 'new');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump(const Duration(milliseconds: 100));
      expect(seen, isNotEmpty);
      expect(seen.last, {'a': 'a1', 'b': 'new', 'c': 'c1'});
    });

    testWidgets('TIN-25: choice editor virtualizes large option lists', (
      t,
    ) async {
      final built = <int>[];
      for (final n in [100, 1000]) {
        final c = MzTableController();
        addTearDown(c.dispose);
        await t.pumpWidget(
          _app(
            materialTable: true,
            MzTable.builder(
              key: ValueKey(n),
              controller: c,
              rowCount: 5,
              rowKey: (r) => r,
              itemExtent: 40,
              editing: MzTableEditing(onEdit: (_) {}),
              columns: [
                MzColumn(
                  id: 'a',
                  title: 'A',
                  type: MzColumnType.choice<int>(
                    value: (r) => 1,
                    editable: true,
                    options: List.generate(n, (i) => i),
                  ),
                ),
              ],
            ),
          ),
        );
        await t.tapAt(_cellAt(c, 1, 'a'));
        await t.pump(const Duration(milliseconds: 400));
        await _key(t, LogicalKeyboardKey.f2);
        await t.pumpAndSettle();
        built.add(t.allWidgets.length);
        await _key(t, LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
      }
      expect(built[1], lessThan(built[0] * 2));
    });
  });

  group('Selection & Clipboard findings (TIN-7..TIN-17)', () {
    Future<
      ({
        MzTableController c,
        _FakeClip clip,
        List<MzCellClear> clears,
        List<MzCellPaste> pastes,
      })
    >
    pumpClip(
      WidgetTester t, {
      int count = 6,
      List<String> Function()? ids,
      MzTableSelection? selection,
      bool Function(int)? enabled,
      String? clip,
    }) async {
      final rows = _Rows(count, ['a', 'b', 'c', 'd', 'e']);
      final c = MzTableController();
      addTearDown(c.dispose);
      final fakeClip = _FakeClip(t, clip);
      final clears = <MzCellClear>[];
      final pastes = <MzCellPaste>[];
      await t.pumpWidget(
        _app(
          _Host(
            (_, _) => MzTable.builder(
              controller: c,
              rowCount: count,
              rowKey: (r) => r,
              itemExtent: 40,
              columns: _textColumns(
                rows,
                ids: ids?.call() ?? const ['a', 'b', 'c'],
              ),
              selection:
                  selection ?? const MzTableSelection.cells(columns: true),
              isRowEnabled: enabled,
              clipboard: MzTableClipboard(
                onClear: clears.add,
                onPaste: pastes.add,
              ),
            ),
          ),
        ),
      );
      return (c: c, clip: fakeClip, clears: clears, pastes: pastes);
    }

    testWidgets('TIN-7 & TIN-13: header tap & Ctrl+Space column selection', (
      t,
    ) async {
      final b = await pumpClip(t);
      // TIN-13: tapping header without prior focus focuses table for Ctrl+C.
      await t.tapAt(_headerAt(b.c, 'b'));
      await t.pump(const Duration(milliseconds: 400));
      expect(b.c.range.columns, {'b'});
      await _key(t, LogicalKeyboardKey.keyC, cmd: true);
      expect(b.clip.text, 'b0\nb1\nb2\nb3\nb4\nb5');

      // TIN-7: clicking a cell drops column selection.
      await t.tapAt(_cellAt(b.c, 2, 'c'));
      await t.pump(const Duration(milliseconds: 400));
      expect(b.c.range.columns, isEmpty);

      // TIN-7: tapping header after cell click acts on column, not stale cell.
      await t.tapAt(_headerAt(b.c, 'b'));
      await t.pump(const Duration(milliseconds: 400));
      await _key(t, LogicalKeyboardKey.delete);
      expect(b.clears.single.ranges, const [MzCellRange(0, 'b', 5, 'b')]);

      // TIN-7: Ctrl+Space selects column and clears stale cell range.
      b.clears.clear();
      await t.tapAt(_cellAt(b.c, 0, 'a'));
      await t.pump(const Duration(milliseconds: 400));
      await _key(t, LogicalKeyboardKey.space, cmd: true);
      expect(b.c.range.columns, {'a'});
      await _key(t, LogicalKeyboardKey.delete);
      expect(b.clears.single.ranges, const [MzCellRange(0, 'a', 5, 'a')]);
    });

    testWidgets('TIN-8: Delete clears every Ctrl-selected range', (t) async {
      final b = await pumpClip(t);
      await t.tapAt(_cellAt(b.c, 0, 'a'));
      await t.pump(const Duration(milliseconds: 400));
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.tapAt(_cellAt(b.c, 2, 'c'));
      await t.pump(const Duration(milliseconds: 400));
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(b.c.range.ranges.length, 2);
      await _key(t, LogicalKeyboardKey.delete);
      expect(b.clears.single.ranges.length, 2);
    });

    testWidgets('TIN-9: pasting 1 value into 100001 cells fills all 100001', (
      t,
    ) async {
      final b = await pumpClip(t, count: 100001, clip: 'x');
      await t.tapAt(_cellAt(b.c, 0, 'b'));
      await t.pump(const Duration(milliseconds: 400));
      b.c.range.setRange(const MzCellRange(0, 'b', 100000, 'b'));
      await _key(t, LogicalKeyboardKey.keyV, cmd: true);
      await t.pump();
      expect(b.pastes.single.values.length, 100001);
      expect(b.pastes.single.values[100000], ['x']);
    });

    testWidgets('TIN-10: copy/paste skips disabled and group rows accurately', (
      t,
    ) async {
      final b = await pumpClip(t, enabled: (r) => r != 1);
      await t.tapAt(_cellAt(b.c, 0, 'a'));
      await t.pump(const Duration(milliseconds: 400));
      b.c.range.setRange(const MzCellRange(0, 'a', 2, 'a'));
      await _key(t, LogicalKeyboardKey.keyC, cmd: true);
      await _key(t, LogicalKeyboardKey.keyV, cmd: true);
      await t.pump();
      final p = b.pastes.single;
      expect(p.targetRows, [0, 2]);
      final written = {
        for (final (i, line) in p.values.indexed) p.targetRows![i]: line.single,
      };
      expect(written, {0: 'a0', 2: 'a2'});

      // Grouped table test.
      final rows = <Object>['g0', 0, 1, 'g1', 2, 3];
      final c = MzTableController();
      addTearDown(c.dispose);
      _FakeClip(t);
      final pastes = <MzCellPaste>[];
      await t.pumpWidget(
        _app(
          MzTable(
            controller: c,
            itemExtent: 40,
            delegate: MzTableBuilderDelegate(
              rowCount: rows.length,
              rowKey: (i) => rows[i],
              rowKindAt: (i) => rows[i] is String
                  ? const MzTableRowKind.group(level: 0)
                  : MzTableRowKind.row,
              groupRowOf: (i) => rows[i] is String ? null : (i < 3 ? 0 : 3),
              groupAt: (i) => rows[i] is String
                  ? MzTableGroup(
                      key: rows[i],
                      columnId: 'a',
                      value: rows[i],
                      depth: 0,
                      count: 2,
                      collapsed: false,
                    )
                  : null,
            ),
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                text: (i) => rows[i] is int ? 'a${rows[i]}' : '',
              ),
            ],
            grouping: const MzTableGrouping(),
            selection: const MzTableSelection.cells(),
            clipboard: MzTableClipboard(onPaste: pastes.add),
          ),
        ),
      );
      await t.tapAt(_cellAt(c, 1, 'a'));
      await t.pump(const Duration(milliseconds: 400));
      c.range.setRange(const MzCellRange(1, 'a', 5, 'a'));
      await _key(t, LogicalKeyboardKey.keyC, cmd: true);
      await _key(t, LogicalKeyboardKey.keyV, cmd: true);
      await t.pump();
      final gp = pastes.single;
      expect(gp.targetRows, [1, 2, 4, 5]);
      final groupWritten = {
        for (final (i, line) in gp.values.indexed)
          rows[gp.targetRows![i]]: line.single,
      };
      expect(groupWritten, {0: 'a0', 1: 'a1', 2: 'a2', 3: 'a3'});
    });

    testWidgets('TIN-11: selectCell 2x2 grid copies as 2D TSV block', (
      t,
    ) async {
      final b = await pumpClip(t);
      await t.tapAt(_cellAt(b.c, 3, 'a'));
      await t.pump(const Duration(milliseconds: 400));
      b.c.range
        ..clear()
        ..selectCell(0, 'a')
        ..selectCell(0, 'b')
        ..selectCell(1, 'a')
        ..selectCell(1, 'b');
      await t.pump();
      await _key(t, LogicalKeyboardKey.keyC, cmd: true);
      expect(b.clip.text, 'a0\tb0\na1\tb1');
    });

    testWidgets('TIN-12: moving column out of range does not expand range', (
      t,
    ) async {
      var ids = ['a', 'b', 'c', 'd', 'e'];
      final b = await pumpClip(t, ids: () => ids);
      await t.tapAt(_cellAt(b.c, 0, 'a'));
      await t.pump(const Duration(milliseconds: 400));
      await _key(t, LogicalKeyboardKey.arrowRight, shift: true);
      await _key(t, LogicalKeyboardKey.keyC, cmd: true);
      expect(b.clip.text, 'a0\tb0');
      ids = ['a', 'c', 'd', 'e', 'b'];
      _host(t).refresh();
      await t.pump();
      await _key(t, LogicalKeyboardKey.keyC, cmd: true);
      expect(b.clip.text, isNot(contains('d0')));
    });

    testWidgets('TIN-14: Ctrl+C copies rows ticked last over older cell tap', (
      t,
    ) async {
      final rows = _Rows(6);
      final c = MzTableController();
      addTearDown(c.dispose);
      final clip = _FakeClip(t);
      var selected = MzSelectedRows.none;
      await t.pumpWidget(
        _app(
          _Host(
            (_, set) => MzTable.builder(
              controller: c,
              rowCount: 6,
              rowKey: (r) => r,
              itemExtent: 40,
              columns: _textColumns(rows),
              selection: MzTableSelection.rows(
                selected: selected,
                onChanged: (e) => set(() => selected = e.applyTo(selected)),
                selectOnTap: null,
                checkboxColumn: const MzCheckboxColumn(),
                cells: const MzTableSelection.cells(),
              ),
              clipboard: const MzTableClipboard(),
            ),
          ),
        ),
      );
      await t.tapAt(_cellAt(c, 4, 'a'));
      await t.pump(const Duration(milliseconds: 400));
      for (final row in [1, 2]) {
        await t.tapAt(_cellAt(c, row, 'select'));
        await t.pump(const Duration(milliseconds: 400));
      }
      expect(selected.keys, {1, 2});
      await _key(t, LogicalKeyboardKey.keyC, cmd: true);
      expect(clip.text, 'a1\tb1\tc1\na2\tb2\tc2');
    });

    testWidgets(
      'TIN-16: header select-all above 1000 rows ignores stale keys',
      (t) async {
        const n = 1500;
        final rows = _Rows(n);
        final c = MzTableController();
        addTearDown(c.dispose);
        var selected = MzSelectedRows({for (var i = 0; i < n; i++) i});
        await t.pumpWidget(
          _app(
            _Host(
              (_, set) => MzTable.builder(
                controller: c,
                rowCount: rows.list.length,
                rowKey: (r) => rows.list[r]['id'],
                dataVersion: rows.list,
                itemExtent: 40,
                columns: _textColumns(rows),
                selection: MzTableSelection.rows(
                  selected: selected,
                  onChanged: (e) => set(
                    () => selected = e.applyTo(
                      selected,
                      keys: [for (final r in rows.list) r['id']!],
                    ),
                  ),
                  checkboxColumn: const MzCheckboxColumn(),
                ),
              ),
            ),
          ),
        );
        rows.list = [
          for (var i = 0; i < n; i++)
            {'id': 'new$i', 'a': 'x', 'b': 'x', 'c': 'x'},
        ];
        _host(t).refresh();
        await t.pump();
        await t.tapAt(_headerAt(c, 'select'));
        await t.pump(const Duration(milliseconds: 400));
        expect(selected.contains('new0'), isTrue);
      },
    );

    testWidgets('TIN-17: Shift+click after sort works without indexOfRowKey', (
      t,
    ) async {
      final rows = _Rows(8);
      for (final r in rows.list) {
        r['id'] = 'k${r['id']}';
      }
      final c = MzTableController();
      addTearDown(c.dispose);
      var selected = MzSelectedRows.none;
      await t.pumpWidget(
        _app(
          _Host(
            (_, set) => MzTable.builder(
              controller: c,
              rowCount: rows.list.length,
              rowKey: (r) => rows.list[r]['id'],
              dataVersion: rows.list,
              itemExtent: 40,
              columns: _textColumns(rows),
              selection: MzTableSelection.rows(
                selected: selected,
                onChanged: (e) => set(() => selected = e.applyTo(selected)),
              ),
            ),
          ),
        ),
      );
      await t.tapAt(_cellAt(c, 1, 'a'));
      await t.pump(const Duration(milliseconds: 400));
      rows.list = rows.list.reversed.toList();
      _host(t).refresh();
      await t.pump();
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.tapAt(_cellAt(c, 3, 'a'));
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump(const Duration(milliseconds: 400));
      expect(selected.keys, {'k1', 'k2', 'k3', 'k4'});
    });
  });

  group('Filtering, Drag, Keyboard, Semantics & OLD findings', () {
    testWidgets('TIN-18: hidden filter row does not show unapplied draft', (
      t,
    ) async {
      final rows = _Rows(20);
      final c = MzTableController();
      addTearDown(c.dispose);
      var inputs = <Object, MzColumnFilterInput>{};
      var shown = true;
      await t.pumpWidget(
        _app(
          _Host(
            (_, set) => MzTable.builder(
              controller: c,
              rowCount: 20,
              rowKey: (r) => r,
              itemExtent: 40,
              columns: _textColumns(rows),
              filtering: MzTableFiltering(
                filterRow: shown,
                inputs: inputs,
                onChanged: (f) => set(() => inputs = f.applyTo(inputs)),
              ),
            ),
          ),
        ),
      );
      await t.enterText(find.byType(EditableText).first, 'abc');
      await t.pump(const Duration(milliseconds: 100));
      shown = false;
      _host(t).refresh();
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      shown = true;
      _host(t).refresh();
      await t.pump(const Duration(seconds: 1));
      final box = t.widget<EditableText>(find.byType(EditableText).first);
      expect(inputs['a']?.text ?? '', box.controller.text);
    });

    testWidgets('TIN-19: row drag invalidated by data change emits End', (
      t,
    ) async {
      final rows = _Rows(20);
      final c = MzTableController();
      addTearDown(c.dispose);
      final events = <MzRowReorderEvent>[];
      await t.pumpWidget(
        _app(
          _Host(
            (_, _) => MzTable.builder(
              controller: c,
              rowCount: rows.list.length,
              rowKey: (r) => rows.list[r]['id'],
              dataVersion: rows.list,
              itemExtent: 40,
              columns: _textColumns(rows),
              rowReordering: MzRowReordering(
                pickup: MzRowPickup.drag,
                onReorder: events.add,
              ),
            ),
          ),
        ),
      );
      final g = await t.startGesture(
        _cellAt(c, 2, 'a'),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(0, 30));
      await t.pump();
      await g.moveBy(const Offset(0, 60));
      await t.pump(const Duration(milliseconds: 300));
      expect(events.whereType<MzRowReorderStart>().length, 1);
      rows.list = [
        {'id': 99, 'a': 'n', 'b': 'n', 'c': 'n'},
        ...rows.list,
      ];
      _host(t).refresh();
      await t.pump();
      await g.up();
      await t.pumpAndSettle();
      final ends = events.whereType<MzRowReorderEnd>().toList();
      expect(ends.length, 1);
      expect(ends.single.move, isNull);
      expect(ends.single.cancelled, isTrue);
    });

    testWidgets('TIN-20: keyboard reaches filter box when 0 rows match', (
      t,
    ) async {
      final rows = _Rows(0);
      await t.pumpWidget(
        _app(
          Column(
            children: [
              TextButton(onPressed: () {}, child: const Text('before')),
              Expanded(
                child: MzTable.builder(
                  rowCount: 0,
                  rowKey: (r) => r,
                  itemExtent: 40,
                  columns: _textColumns(rows),
                  sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
                  filtering: MzTableFiltering(
                    inputs: const {
                      'a': MzColumnFilterInput(columnId: 'a', text: 'zz'),
                    },
                    onChanged: (_) {},
                  ),
                  selection: const MzTableSelection.cells(),
                ),
              ),
              TextButton(onPressed: () {}, child: const Text('after')),
            ],
          ),
        ),
      );
      final reached = <String>{};
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump();
      for (var i = 0; i < 6; i++) {
        await _key(t, LogicalKeyboardKey.tab);
        reached.add('${FocusManager.instance.primaryFocus?.debugLabel}');
        if (FocusManager.instance.primaryFocus?.debugLabel == 'MzTable') break;
      }
      await _key(t, LogicalKeyboardKey.arrowUp);
      reached.add('${FocusManager.instance.primaryFocus?.debugLabel}');
      expect(reached, contains('MzTable filter box'));
    });

    testWidgets('TIN-21: movable column header has no unlabelled action node', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      final rows = _Rows(3);
      await t.pumpWidget(
        _app(
          MzTable.builder(
            rowCount: 3,
            rowKey: (r) => r,
            itemExtent: 40,
            columns: _textColumns(rows),
            columnReordering: MzColumnReordering(onReorder: (_) {}),
          ),
        ),
      );
      final blank = <String>[];
      void visit(SemanticsNode node, {required bool inHeader}) {
        final data = node.getSemanticsData();
        final header = inHeader || data.role == SemanticsRole.columnHeader;
        if (header &&
            data.actions != 0 &&
            '${data.label}${data.value}${data.hint}'.isEmpty) {
          blank.add(
            [
              for (final id in data.customSemanticsActionIds ?? const <int>[])
                CustomSemanticsAction.getAction(id)?.label,
            ].join(', '),
          );
        }
        node.visitChildren((child) {
          visit(child, inHeader: header);
          return true;
        });
      }

      visit(
        t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
        inHeader: false,
      );
      handle.dispose();
      expect(blank, isEmpty);
    });

    testWidgets('TIN-23: reorderable table with trailing group & semantics', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      final rows = <Object>[for (var i = 0; i < 43; i++) i, 'group'];
      await t.pumpWidget(
        _app(
          MzTable(
            itemExtent: 40,
            delegate: MzTableBuilderDelegate(
              rowCount: rows.length,
              rowKey: (i) => rows[i],
              rowKindAt: (i) => rows[i] is String
                  ? const MzTableRowKind.group(level: 0)
                  : MzTableRowKind.row,
              groupAt: (i) => rows[i] is String
                  ? MzTableGroup(
                      key: rows[i],
                      columnId: 'a',
                      value: rows[i],
                      depth: 0,
                      count: 1,
                      collapsed: false,
                    )
                  : null,
              groupRowOf: (i) => null,
            ),
            columns: [MzColumn(id: 'a', title: 'A', text: (i) => '$i')],
            rowReordering: MzRowReordering(onReorder: (_) {}),
            grouping: const MzTableGrouping(),
          ),
        ),
      );
      handle.dispose();
      expect(t.takeException(), isNull);
    });

    testWidgets('TIN-24: boundary arrow does not scan all 100k rows twice', (
      t,
    ) async {
      final counts = <int>[];
      for (final n in [10000, 100000]) {
        final c = MzTableController();
        addTearDown(c.dispose);
        var asked = 0;
        await t.pumpWidget(
          _app(
            MzTable.builder(
              key: ValueKey(n),
              controller: c,
              rowCount: n,
              rowKey: (r) => r,
              itemExtent: 40,
              columns: [MzColumn(id: 'a', title: 'A', text: (r) => '$r')],
              navigation: MzTableNavigation.cells(
                canActivate: (cell) {
                  asked++;
                  return cell.row < 5;
                },
              ),
            ),
          ),
        );
        await t.tapAt(_cellAt(c, 4, 'a'));
        await t.pump(const Duration(milliseconds: 400));
        asked = 0;
        await _key(t, LogicalKeyboardKey.arrowDown);
        counts.add(asked);
      }
      expect(counts[1], lessThan(counts[0] * 2 + 100));
    });

    testWidgets('OLD-u: Alt+ArrowRight resizes column without navigation', (
      t,
    ) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      final events = <MzColumnResizeEvent>[];
      await t.pumpWidget(
        _app(
          MzTable.builder(
            controller: c,
            rowCount: 5,
            rowKey: (r) => r,
            itemExtent: 40,
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                width: const MzColumnWidth.resizable(150),
                text: (r) => 'a$r',
              ),
              MzColumn(
                id: 'b',
                title: 'B',
                width: const MzColumnWidth.resizable(150),
                text: (r) => 'b$r',
              ),
            ],
            columnResizing: MzColumnResizing(onResize: events.add),
          ),
        ),
      );
      await t.tapAt(_headerAt(c, 'a'));
      await t.pump(const Duration(milliseconds: 400));
      await _key(t, LogicalKeyboardKey.arrowRight, alt: true);
      expect(events, isNotEmpty);
    });

    testWidgets('OLD-h: fit column updates width after fontsChange', (t) async {
      const fontPath =
          '/Users/Pankaj/fvm/versions/3.47.2/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf';
      if (!File(fontPath).existsSync()) return;
      const family = 'LateAuditFont';
      final c = MzTableController();
      addTearDown(c.dispose);
      Widget table({Key? k}) => _app(
        MzTable.builder(
          key: k,
          controller: c,
          rowCount: 5,
          rowKey: (r) => r,
          itemExtent: 40,
          header: const MzTableHeader(height: 40),
          columns: [
            MzColumn(
              id: 'a',
              title: 'A',
              width: const MzColumnWidth.fit(),
              cellStyle: const MzCellStyle(
                textStyle: WidgetStatePropertyAll(
                  TextStyle(fontFamily: family, fontSize: 14),
                ),
              ),
              text: (r) => 'illi mmmm $r wide content',
            ),
          ],
        ),
      );
      await t.pumpWidget(table());
      await t.pumpAndSettle();
      // ignore: invalid_use_of_internal_member
      double widthOf() => c.client!.cellRect(0, 'a')!.width;
      final before = widthOf();
      await t.runAsync(() async {
        final f = File(fontPath).readAsBytesSync();
        await (FontLoader(
          family,
        )..addFont(Future.value(f.buffer.asByteData()))).load();
      });
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/system',
        const JSONMessageCodec().encodeMessage({'type': 'fontsChange'}),
        (_) {},
      );
      await t.pumpAndSettle();
      final after = widthOf();
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(table(k: UniqueKey()));
      await t.pumpAndSettle();
      final fresh = widthOf();
      expect(before, isNot(fresh));
      expect(after, fresh);
    });

    testWidgets(
      'OLD-v: MzTable with itemExtentBuilder reads each extent once on '
      'append, and none on a rebuild with the same rows',
      (t) async {
        var n = 20000;
        var reads = 0;
        final c = MzTableController();
        addTearDown(c.dispose);
        await t.pumpWidget(
          _app(
            _Host(
              (_, _) => MzTable.builder(
                controller: c,
                rowCount: n,
                rowKey: (r) => r,
                dataVersion: n,
                itemExtentBuilder: (r) {
                  reads++;
                  return 30.0 + r % 5;
                },
                columns: [MzColumn(id: 'a', title: 'A', text: (r) => 'r$r')],
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        reads = 0;
        n++;
        _host(t).refresh();
        await t.pumpAndSettle();
        expect(reads, inInclusiveRange(n, n + 200));
        reads = 0;
        _host(t).refresh();
        await t.pumpAndSettle();
        expect(reads, lessThan(200));
      },
    );
  });

  group('Table engine findings (TEN-1..TEN-14)', () {
    testWidgets('TEN-1: painted cells respect boldText and spacing overrides', (
      t,
    ) async {
      const style = TextStyle(
        fontSize: 14,
        fontFamily: 'Roboto',
        color: Color(0xFF000000),
      );
      const size = Size(600, 400);
      final cases = <String, MediaQueryData>{
        'boldText': const MediaQueryData(size: size, boldText: true),
        'letterSpacing': const MediaQueryData(
          size: size,
          letterSpacingOverride: 3,
        ),
        'wordSpacing': const MediaQueryData(
          size: size,
          wordSpacingOverride: 12,
        ),
      };
      for (final MapEntry(:key, :value) in cases.entries) {
        await t.pumpWidget(
          _plainHost(
            key: ValueKey(key),
            MzTable.builder(
              rowCount: 1,
              header: null,
              columns: [
                MzColumn(
                  id: 'painted',
                  text: (_) => 'mmm mmm mmm mmm',
                  width: const MzColumnWidth.fixed(300),
                ),
                MzColumn(
                  id: 'widget',
                  cellBuilder: (_, _) => const Text('mmm mmm mmm mmm'),
                  width: const MzColumnWidth.fixed(300),
                ),
              ],
            ),
            media: value,
            style: style,
          ),
        );
        final painted = _rowsOf(t).first.debugTextRects['painted']!.width;
        final text = t
            .renderObject<RenderParagraph>(find.byType(RichText).first)
            .getMaxIntrinsicWidth(double.infinity);
        expect(painted, moreOrLessEquals(text, epsilon: 1.01), reason: key);
      }
    });

    testWidgets('TEN-2: pinned flex columns redistribute at min and max', (
      t,
    ) async {
      for (final (aWidth, expectA, expectB) in [
        (const MzColumnWidth.flex(minExtent: 400), 400.0, 100.0),
        (const MzColumnWidth.flex(maxExtent: 50), 50.0, 450.0),
      ]) {
        await t.pumpWidget(
          _plainHost(
            key: UniqueKey(),
            MzTable.builder(
              rowCount: 1,
              header: null,
              columns: [
                MzColumn(
                  id: 'a',
                  width: aWidth,
                  pin: MzColumnPin.leading,
                  text: (_) => 'a',
                ),
                MzColumn(
                  id: 'b',
                  width: const MzColumnWidth.flex(),
                  pin: MzColumnPin.leading,
                  text: (_) => 'b',
                ),
              ],
            ),
            size: const Size(500, 200),
          ),
        );
        final rects = _rowsOf(t).first.debugCellRects;
        expect(rects['a']!.width, expectA);
        expect(rects['b']!.width, expectB);
      }
    });

    testWidgets('TEN-3: columnSpan + mergesDown caches startsOf per row', (
      t,
    ) async {
      var calls = 0;
      final h = ScrollController();
      addTearDown(h.dispose);
      await t.pumpWidget(
        _plainHost(
          MzTable.builder(
            rowCount: 1000,
            horizontalDetails: ScrollableDetails.horizontal(controller: h),
            mergedCells: MzMergedCells(
              columnSpan: (row, column) {
                calls++;
                return 1;
              },
              mergesDown: (row, column) => column.id == 0 && row % 4 != 3,
            ),
            columns: [
              for (var i = 0; i < 80; i++)
                MzColumn(
                  id: i,
                  width: const MzColumnWidth.fixed(60),
                  text: (r) => '$r.$i',
                ),
            ],
          ),
        ),
      );
      var most = 0;
      for (var i = 1; i <= 6; i++) {
        calls = 0;
        h.jumpTo(60.0 * i + 1);
        await t.pump();
        if (calls > most) most = calls;
      }
      final rows = _rowsOf(t).length;
      expect(most, lessThanOrEqualTo(rows * 80 * 4));
    });

    testWidgets('TEN-4: bandTheme textStyle and cellStyle affect band pixels', (
      t,
    ) async {
      const red = Color(0xFFFF0000);
      final base = MzTableThemeData.fromTokens(MzTableTokens.fallback);
      Future<Uint8List> shoot(MzTableThemeData theme) async {
        await t.pumpWidget(
          _plainHost(
            key: UniqueKey(),
            MzTableTheme(
              data: theme,
              child: MzTable.builder(
                rowCount: 3,
                columns: [
                  MzColumnGroup(
                    id: 'g',
                    label: 'Group',
                    children: [
                      MzColumn(
                        id: 'a',
                        title: 'Alpha',
                        width: const MzColumnWidth.fixed(200),
                        text: (r) => '$r',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
        return _shot(t);
      }

      final before = await shoot(base);
      for (final band in [
        const MzTableRowThemeData(textStyle: TextStyle(color: red)),
        const MzTableRowThemeData(
          cellStyle: MzCellStyle(
            textStyle: WidgetStatePropertyAll(TextStyle(color: red)),
          ),
        ),
        const MzTableRowThemeData(
          cellStyle: MzCellStyle(background: WidgetStatePropertyAll(red)),
        ),
      ]) {
        final after = await shoot(base.copyWith(bandTheme: band));
        expect(_diffPixels(before, after), greaterThan(0));
      }
    });

    testWidgets('TEN-5: unpinned header preserves exact fixed scroll extent', (
      t,
    ) async {
      final v = ScrollController();
      addTearDown(v.dispose);
      await t.pumpWidget(
        _plainHost(
          MzTable.builder(
            rowCount: 10000,
            itemExtent: 36,
            header: const MzTableHeader(pinned: false),
            verticalDetails: ScrollableDetails.vertical(controller: v),
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                width: const MzColumnWidth.fixed(200),
                text: (i) => '$i',
              ),
            ],
          ),
          size: const Size(500, 300),
        ),
      );
      expect(
        v.position.maxScrollExtent,
        moreOrLessEquals(48 + 10000 * 36.0 - 300, epsilon: 1),
      );
      v.jumpTo(48 + 100 * 36.0);
      await t.pump();
      final boundary = t.getTopLeft(find.byKey(_boundaryKey));
      final top = _rowsOf(
        t,
      ).firstWhere((r) => r.localToGlobal(Offset.zero).dy >= boundary.dy - 0.5);
      expect(top.debugCellTexts['a'], '100');
    });

    testWidgets('TEN-6: pinned footer that fits renders on first frame', (
      t,
    ) async {
      final v = ScrollController();
      addTearDown(v.dispose);
      await t.pumpWidget(
        _plainHost(
          MzTable.builder(
            rowCount: 30,
            itemExtent: 36,
            footer: const MzTableFooter.totals(totals: {'b': 'Total'}),
            verticalDetails: ScrollableDetails.vertical(controller: v),
            columns: [
              MzColumnGroup(
                id: 'g',
                label: 'Group',
                children: [
                  MzColumn(
                    id: 'b',
                    title: 'B',
                    width: const MzColumnWidth.fixed(200),
                    text: (i) => '$i',
                  ),
                ],
              ),
            ],
          ),
          size: const Size(500, 190),
        ),
      );
      final shows = _rowsOf(t).any((r) {
        final y = r.localToGlobal(Offset.zero).dy;
        return r.debugCellTexts['b'] == 'Total' &&
            y >= 0 &&
            y + r.size.height <= 190;
      });
      expect(shows, isTrue);
    });

    testWidgets('TEN-7: initialScrollOffset does not shift with rowPin', (
      t,
    ) async {
      final started = ScrollController(initialScrollOffset: 339);
      addTearDown(started.dispose);
      await t.pumpWidget(
        _plainHost(
          MzTable.builder(
            rowCount: 200,
            rowKey: (i) => i,
            itemExtent: 36,
            pinning: MzTablePinning(
              leadingRowCount: 2,
              rowPin: (i) => i == 4 ? const MzRowPin.leading() : null,
            ),
            verticalDetails: ScrollableDetails.vertical(controller: started),
            columns: [
              MzColumn(
                id: 'b',
                title: 'B',
                width: const MzColumnWidth.fixed(200),
                text: (i) => '$i',
              ),
            ],
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(started.offset, 339);
    });

    testWidgets('TEN-8: fit column width is stable across unrelated rebuilds', (
      t,
    ) async {
      Widget build(ScrollController v) => _plainHost(
        MzTable.builder(
          rowCount: 300,
          rowKey: (i) => i,
          itemExtent: 36,
          verticalDetails: ScrollableDetails.vertical(controller: v),
          columns: [
            MzColumn(
              id: 'n',
              title: 'N',
              width: const MzColumnWidth.fit(),
              text: (i) => i < 100 ? '$i' : 'invoice number $i',
            ),
            MzColumn(
              id: 'z',
              title: 'Z',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'z',
            ),
          ],
        ),
      );
      final v1 = ScrollController();
      addTearDown(v1.dispose);
      await t.pumpWidget(build(v1));
      v1.jumpTo(7000);
      await t.pumpAndSettle();
      final scrolled = _rowsOf(t).first.debugCellRects['n']!.width;
      await t.pumpWidget(build(v1));
      await t.pumpAndSettle();
      final rebuilt = _rowsOf(t).first.debugCellRects['n']!.width;
      expect(scrolled, rebuilt);

      final v2 = ScrollController(initialScrollOffset: 7000);
      addTearDown(v2.dispose);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(build(v2));
      await t.pumpAndSettle();
      final started = _rowsOf(t).first.debugCellRects['n']!.width;
      await t.pumpWidget(build(v2));
      await t.pumpAndSettle();
      final startedRebuilt = _rowsOf(t).first.debugCellRects['n']!.width;
      expect(started, startedRebuilt);
      expect(started, scrolled);
    });

    testWidgets('TEN-9: MzColumn.richText with WidgetSpan names richText', (
      t,
    ) async {
      await t.pumpWidget(
        _plainHost(
          MzTable.builder(
            rowCount: 1,
            header: null,
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(300),
                text: (_) => 'status ok',
                richText: (_) => const TextSpan(
                  text: 'status ',
                  children: [
                    WidgetSpan(child: SizedBox(width: 10, height: 10)),
                    TextSpan(text: ' ok'),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      final error = t.takeException();
      expect('$error', contains('richText'));
      expect('$error', contains('WidgetSpan'));
    });

    testWidgets('TEN-10: end-aligned painted numbers align at one right edge', (
      t,
    ) async {
      const style = TextStyle(
        fontSize: 14,
        fontFamily: 'Roboto',
        color: Color(0xFF000000),
      );
      const texts = ['i 0', 'W 0', 'll 0', 'fa 0', 'Ab 0', '-1,0', 'm 0'];
      Future<List<int>> rightInk() async {
        const ratio = 3;
        final px = await _shot(t, ratio: ratio * 1.0);
        const w = 120 * ratio;
        return [
          for (var row = 0; row < texts.length; row++)
            () {
              for (var x = w - 1; x >= 0; x--) {
                for (
                  var y = row * 40 * ratio;
                  y < (row + 1) * 40 * ratio;
                  y++
                ) {
                  if (px[(y * w + x) * 4 + 3] > 127) return x;
                }
              }
              return -1;
            }(),
        ];
      }

      await t.pumpWidget(
        _plainHost(
          key: UniqueKey(),
          Column(
            children: [
              for (final s in texts)
                Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  alignment: Alignment.centerRight,
                  child: Text(s, textAlign: TextAlign.right),
                ),
            ],
          ),
          style: style,
          size: const Size(120, 280),
        ),
      );
      final flutterInk = await rightInk();
      await t.pumpWidget(
        _plainHost(
          key: UniqueKey(),
          MzTable.builder(
            rowCount: texts.length,
            header: null,
            itemExtent: 40,
            columns: [
              MzColumn(
                id: 'a',
                numeric: true,
                width: const MzColumnWidth.fixed(120),
                text: (i) => texts[i],
              ),
            ],
          ),
          style: style,
          size: const Size(120, 280),
        ),
      );
      final paintedInk = await rightInk();
      int spread(List<int> v) =>
          v.reduce((a, b) => a > b ? a : b) - v.reduce((a, b) => a < b ? a : b);
      expect(spread(paintedInk), lessThanOrEqualTo(spread(flutterInk)));
    });

    testWidgets(
      'TEN-11: narrow end-aligned number never reads as tail digits',
      (t) async {
        const style = TextStyle(
          fontSize: 14,
          fontFamily: 'Roboto',
          color: Color(0xFF000000),
        );
        Future<Uint8List> cell(String text, double width) async {
          await t.pumpWidget(
            _plainHost(
              key: UniqueKey(),
              MzTable.builder(
                rowCount: 1,
                header: null,
                itemExtent: 60,
                columns: [
                  MzColumn(
                    id: 'amount',
                    numeric: true,
                    width: MzColumnWidth.fixed(width),
                    text: (_) => text,
                  ),
                ],
              ),
              style: style,
              size: Size(width, 60),
            ),
          );
          return _shot(t);
        }

        final cut = await cell('1234 567', 30);
        for (final whole in ['567', '67', '7']) {
          final other = await cell(whole, 30);
          expect(_diffPixels(cut, other), greaterThan(0));
        }
      },
    );

    testWidgets(
      'TEN-12: timeline links above viewport render when rows < est',
      (t) async {
        DateTime day(int d) => DateTime(2026, 1, 1 + d);
        final timeline = MzTimelineController(
          today: day(0),
          initialDate: day(0),
        );
        final vertical = ScrollController();
        addTearDown(timeline.dispose);
        addTearDown(vertical.dispose);
        await t.pumpWidget(
          _plainHost(
            MzTimelineTheme(
              data: const MzTimelineThemeData(
                linkColor: Color(0xFFFF0000),
                linkConflictColor: Color(0xFFFF0000),
              ),
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: 300,
                  itemExtentBuilder: (_) => 30,
                  verticalDetails: ScrollableDetails.vertical(
                    controller: vertical,
                  ),
                  columns: [
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (i) =>
                          MzTimelineBar(start: day(i % 5), end: day(i % 5 + 2)),
                    ),
                  ],
                  foregroundBuilder: (_) => const MzTimelineLinks(
                    links: [MzTimelineLink(from: 0, to: 60)],
                    rowExtent: 40,
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pump();
        vertical.jumpTo(60 * 30.0 - 100);
        await t.pump();
        await t.pump();
        final px = await _shot(t);
        var red = 0;
        for (var i = 0; i < px.length; i += 4) {
          if (px[i] > 200 && px[i + 1] < 60 && px[i + 2] < 60) red++;
        }
        expect(red, greaterThan(0));
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'TEN-13: timeline table remounted in same frame does not assert',
      (t) async {
        final c = MzTimelineController(
          today: DateTime(2026),
          initialDate: DateTime(2026),
        );
        addTearDown(c.dispose);
        Widget build({required bool second}) => _plainHost(
          MzTimeline(
            controller: c,
            child: MzTable.builder(
              key: ValueKey(second),
              controller: c,
              rowCount: 20,
              itemExtent: 40,
              columns: [
                MzTimeline.column(
                  controller: c,
                  barOf: (i) => MzTimelineBar(
                    start: DateTime(2026, 1, 1 + i),
                    end: DateTime(2026, 1, 3 + i),
                  ),
                ),
              ],
            ),
          ),
        );
        await t.pumpWidget(build(second: false));
        await t.pump();
        await t.pumpWidget(build(second: true));
        await t.pump();
        expect(t.takeException(), isNull);
        expect(_rowsOf(t), isNotEmpty);
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets('TEN-14: itemExtentBuilder gives the exact scroll extent', (
      t,
    ) async {
      double extent(int i) => 40.0 + i % 3 * 8;
      final v = ScrollController();
      addTearDown(v.dispose);
      await t.pumpWidget(
        _plainHost(
          MzTable.builder(
            rowCount: 60,
            header: null,
            itemExtentBuilder: extent,
            verticalDetails: ScrollableDetails.vertical(controller: v),
            columns: [MzColumn(id: 'a', title: 'A', text: (i) => '$i')],
          ),
          size: const Size(400, 400),
        ),
      );
      await t.pump();
      // 60 rows of 40, 48 and 56: 2880, less the view.
      expect(v.position.maxScrollExtent, 2480);
    });
  });
}
