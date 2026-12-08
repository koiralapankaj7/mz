import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';

import '../support/edit_harness.dart';
import '../support/table_harness.dart';

class _App {
  bool canActivate(MzTableVicinity cell) => true;
  MzCellEditorBuilder? editorFor(MzColumn column) => null;
}

class _S1Host extends StatefulWidget {
  const _S1Host({this.keptSettings = false});

  final bool keptSettings;

  @override
  State<_S1Host> createState() => _S1HostState();
}

class _S1HostState extends State<_S1Host> {
  final ids = [for (var i = 0; i < 4; i++) i];
  // One map for the app's life, changed in place.
  final Map<Object, Map<Object, Object?>> pending = {};

  late final columns = <MzColumnNode>[
    for (final id in ['a', 'b'])
      MzColumn(
        id: id,
        title: id.toUpperCase(),
        width: const MzColumnWidth.fixed(100),
        text: (i) => '$id${ids[i]}',
        editor: textEditor,
      ),
  ];

  void _onEdit(MzCellEditEvent e) {
    if (e is MzCellEditEnd && !e.cancelled) {
      setState(
        () => pending.putIfAbsent(e.rowId, () => {})[e.columnId] = e.value,
      );
    }
  }

  late final MzTableEditing _kept = _editing();

  // Kept: the same style object every build.
  late final _style = MzTableStyle(row: (i) => null);

  MzTableEditing _editing() =>
      MzTableEditing(mode: MzEditMode.batch, onEdit: _onEdit, pending: pending);

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 300,
          child: MzTable.builder(
            rowCount: ids.length,
            rowKey: (i) => ids[i],
            itemExtent: 30,
            columns: columns,
            editing: widget.keptSettings ? _kept : _editing(),
            style: _style,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('mz_table_edit_scope_test', () {
    group('the scope', () {
      test("a new editing with the same object's method tear-offs tells no "
          'row', () {
        final draft = MzEditDraft();
        addTearDown(draft.dispose);
        final app = _App();
        // Each build makes a new MzTableEditing and new tear-offs of the
        // app's methods: equal, not identical.
        MzTableEditScope scope() => MzTableEditScope(
          draft: draft,
          editing: MzTableEditing(editorFor: app.editorFor),
          open: null,
          canActivate: app.canActivate,
          child: const SizedBox(),
        );
        final a = scope();
        final b = scope();
        expect(b.updateShouldNotifyDependent(a, {'k1'}), isFalse);
      });

      // Audit 8 L8-2: the scope compares no function; the rows read their
      // edits again after each build of the table (contract A1), so another
      // function takes effect on the next build.
      testWidgets('a new canActivate takes effect on the next build', (
        tester,
      ) async {
        bool first(MzTableVicinity cell) => true;
        bool second(MzTableVicinity cell) => false;
        Widget table(bool Function(MzTableVicinity) canActivate) =>
            MzTable.builder(
              rowCount: 3,
              rowKey: (i) => i,
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => 'a$i',
                  editor: textEditor,
                ),
              ],
              editing: const MzTableEditing(),
              navigation: MzTableNavigation.cells(canActivate: canActivate),
            );
        await pumpApp(tester, table(first));
        expect(renderRow(tester, dataRow(0)).edits!.canActivate, same(first));
        await pumpApp(tester, table(second));
        expect(renderRow(tester, dataRow(0)).edits!.canActivate, same(second));
      });

      test('notifies the rows of the old and the new open cell only', () {
        final draft = MzEditDraft();
        addTearDown(draft.dispose);
        MzTableEditScope scope(MzTableVicinity? open) => MzTableEditScope(
          draft: draft,
          editing: null,
          open: open,
          child: const SizedBox(),
        );
        final a = scope(
          const MzTableVicinity(row: 1, column: 'a', rowKey: 'k1'),
        );
        final b = scope(
          const MzTableVicinity(row: 5, column: 'a', rowKey: 'k5'),
        );
        expect(b.updateShouldNotify(a), isTrue);
        expect(b.updateShouldNotifyDependent(a, {'k1'}), isTrue);
        expect(b.updateShouldNotifyDependent(a, {'k5'}), isTrue);
        expect(b.updateShouldNotifyDependent(a, {'k2', 3}), isFalse);
        // The same row at another index (a sort): nothing to tell.
        final moved = scope(
          const MzTableVicinity(row: 9, column: 'a', rowKey: 'k5'),
        );
        expect(moved.updateShouldNotify(b), isFalse);
        // Rows without keys are their indexes.
        final keyless = scope(const MzTableVicinity(row: 4, column: 'b'));
        expect(keyless.updateShouldNotifyDependent(scope(null), {4}), isTrue);
        expect(scope(null).updateShouldNotify(scope(null)), isFalse);
        // Another controller's draft: every editor reads it.
        final other = MzEditDraft();
        addTearDown(other.dispose);
        final swapped = MzTableEditScope(
          draft: other,
          editing: null,
          open: null,
          child: const SizedBox(),
        );
        expect(swapped.updateShouldNotify(scope(null)), isTrue);
        expect(
          swapped.updateShouldNotifyDependent(scope(null), {'k9'}),
          isTrue,
        );
      });
    });

    group('an open editor', () {
      late MzTableController controller;
      late EditApp app;
      setUp(() {
        controller = MzTableController();
        app = EditApp();
      });
      tearDown(() {
        controller.dispose();
        app.dispose();
      });

      Widget table({
        List<int>? order,
        int rows = 100,
        List<MzColumnNode>? columns,
        ScrollController? vertical,
        ScrollController? sideways,
        bool selection = false,
        MzTableStyle? style,
      }) {
        final ids = order ?? List.generate(rows, (i) => i);
        return MzTable.builder(
          rowCount: ids.length,
          // The app's order: a new one is new rows (the rows stamp).
          dataVersion: order,
          rowKey: (row) => ids[row],
          indexOfRowKey: (key) {
            final at = ids.indexOf(key as int);
            return at < 0 ? null : at;
          },
          columns:
              columns ??
              [
                for (final id in ['a', 'b', 'c'])
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(editColumnWidth),
                    text: (row) => '$id${ids[row]}',
                    editor: textEditor,
                  ),
              ],
          itemExtent: editRowHeight,
          controller: controller,
          verticalDetails: ScrollableDetails.vertical(controller: vertical),
          horizontalDetails: ScrollableDetails.horizontal(controller: sideways),
          navigation: const MzTableNavigation.cells(),
          selection: selection ? const MzTableSelection.cells() : null,
          style: style,
          editing: MzTableEditing(onEdit: app.onEdit),
        );
      }

      Future<State> open(WidgetTester tester, int row, Object column) async {
        await tapCell(tester, row, column);
        await sendKey(tester, LogicalKeyboardKey.enter);
        expect(editorField, findsOneWidget);
        await typeInEditor(tester, 'kept');
        return tester.state(editorField);
      }

      testWidgets('survives scrolling it away and back', (tester) async {
        final down = ScrollController();
        addTearDown(down.dispose);
        await pumpTable(tester, table(vertical: down));
        final state = await open(tester, 2, 'a');
        down.jumpTo(2000);
        await tester.pump();
        // Kept alive while it has the focus, as a focused field in a list.
        expect(find.byType(EditableText, skipOffstage: false), findsOneWidget);
        expect(controller.draft.text?.text, 'kept');
        down.jumpTo(0);
        await tester.pump();
        expect(tester.state(editorField), same(state));
        expect(editorText(tester), 'kept');
        expect(app.ends, isEmpty);
      });

      testWidgets('survives a sideways scroll that takes its column out of '
          'the window', (tester) async {
        final columns = [
          for (var c = 0; c < 12; c++)
            MzColumn(
              id: 'c$c',
              width: const MzColumnWidth.fixed(editColumnWidth),
              text: (row) => 'c$c-$row',
              editor: textEditor,
            ),
        ];
        final body = ScrollController();
        addTearDown(body.dispose);
        await pumpTable(tester, table(columns: columns, sideways: body));
        final state = await open(tester, 1, 'c0');
        body.jumpTo(body.position.maxScrollExtent);
        await tester.pump();
        expect(find.byType(EditableText, skipOffstage: false), findsOneWidget);
        expect(
          tester.state(find.byType(EditableText, skipOffstage: false)),
          same(state),
        );
        body.jumpTo(0);
        await tester.pump();
        expect(tester.state(editorField), same(state));
        expect(editorText(tester), 'kept');
        expect(app.ends, isEmpty);
      });

      testWidgets('survives a sort: it moves with its row', (tester) async {
        final down = ScrollController();
        addTearDown(down.dispose);
        await pumpTable(tester, table(vertical: down));
        final state = await open(tester, 3, 'b');
        // The app sorts its rows in reverse: row key 3 is at index 96.
        final reversed = List.generate(100, (i) => 99 - i);
        await pumpTable(tester, table(order: reversed, vertical: down));
        expect(controller.cursor.value?.rowKey, 3);
        expect(find.byType(EditableText, skipOffstage: false), findsOneWidget);
        // Shown again where the row now is.
        down.jumpTo(down.position.maxScrollExtent);
        await tester.pump();
        // The last rows' window shows row key 3 (index 96), editor and all.
        expect(
          cellRect(tester, dataRow(96), 'b')!.center,
          tester.getCenter(editorField),
        );
        expect(controller.draft.text?.text, 'kept');
        expect(tester.state(editorField), same(state));
        expect(app.ends, isEmpty);
      });

      testWidgets('survives new data under the same keys', (tester) async {
        await pumpTable(tester, table());
        final state = await open(tester, 3, 'b');
        // A row inserted at the top: the edited row moves down one.
        await pumpTable(
          tester,
          table(order: [1000, ...List.generate(100, (i) => i)]),
        );
        expect(tester.state(editorField), same(state));
        expect(editorText(tester), 'kept');
        expect(app.ends, isEmpty);
      });

      testWidgets('survives a window switch: the focus comes back to it', (
        tester,
      ) async {
        await pumpTable(tester, table());
        final state = await open(tester, 3, 'b');
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(tester.state(editorField), same(state));
        expect(editorText(tester), 'kept');
        expect(app.ends, isEmpty);
        // It still commits.
        await submitEditor(tester);
        expect(app.ends.single.value, 'kept');
      });

      testWidgets('keeps its State as other features go on and off', (
        tester,
      ) async {
        await pumpTable(tester, table());
        final state = await open(tester, 3, 'b');
        for (final on in [true, false, true]) {
          await pumpTable(
            tester,
            table(
              selection: on,
              style: on ? MzTableStyle(row: (row) => null) : null,
            ),
          );
          expect(tester.state(editorField), same(state));
        }
        expect(editorText(tester), 'kept');
      });

      testWidgets('never saves into a cell the table no longer shows', (
        tester,
      ) async {
        await pumpTable(tester, table());
        await open(tester, 3, 'b');
        // The app hides column b: the editor goes, its text kept.
        final hidden = [
          for (final id in ['a', 'b', 'c'])
            MzColumn(
              id: id,
              hidden: id == 'b',
              width: const MzColumnWidth.fixed(editColumnWidth),
              text: (row) => '$id$row',
              editor: textEditor,
            ),
        ];
        await pumpTable(tester, table(columns: hidden));
        expect(editorField, findsNothing);
        expect(controller.draft.text?.text, 'kept');
        // A press elsewhere, Enter and Tab commit nothing into it.
        await tapCell(tester, 5, 'a');
        await sendKey(tester, LogicalKeyboardKey.tab);
        expect(app.ends, isEmpty);
        // Its row disabled: the same.
        await pumpTable(tester, table());
        controller.cursor.value = const MzCellPosition(
          row: 3,
          rowKey: 3,
          column: 'b',
          active: true,
        );
        await tester.pump();
        expect(editorField, findsOneWidget);
        await pumpTable(
          tester,
          table(
            style: MzTableStyle(
              row: (row) => row == 3 ? const MzRowStyle(enabled: false) : null,
            ),
          ),
        );
        expect(editorField, findsNothing);
        await tapCell(tester, 6, 'a');
        expect(app.ends, isEmpty);
      });

      testWidgets('opens from code with the cell value, reporting nothing', (
        tester,
      ) async {
        await pumpTable(tester, table());
        controller.cursor.value = const MzCellPosition(
          row: 4,
          rowKey: 4,
          column: 'a',
          active: true,
        );
        await tester.pump();
        expect(editorText(tester), 'a4');
        expect(app.events, isEmpty);
        // Code that ends it reports nothing either.
        controller.cursor.value = controller.cursor.value!.copyWith(
          active: false,
        );
        await tester.pump();
        expect(editorField, findsNothing);
        expect(app.events, isEmpty);
      });
    });

    group("a row's edits", () {
      testWidgets('ask canActivate only with the index the row has now', (
        tester,
      ) async {
        // A removed row moves the rows after it: the table remaps them at
        // layout. Another canActivate tells every row in the same frame;
        // a row that read the app's rows by its old index would read past
        // them (the keys fuzz test's seeds 9, 10, 33, ...).
        Widget table(List<int> ids, {required bool restrict}) =>
            MzTable.builder(
              rowCount: ids.length,
              rowKey: (row) => ids[row],
              indexOfRowKey: (key) {
                final at = ids.indexOf(key as int);
                return at < 0 ? null : at;
              },
              columns: [
                for (final id in ['a', 'b'])
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(editColumnWidth),
                    text: (row) => '$id${ids[row]}',
                    editor: textEditor,
                  ),
              ],
              itemExtent: editRowHeight,
              navigation: MzTableNavigation.cells(
                // Reads the app's row: a stale index throws.
                canActivate: (cell) => ids[cell.row].isEven || restrict,
              ),
              editing: const MzTableEditing(),
            );
        final ids = List.generate(5, (i) => i);
        await pumpTable(tester, table(ids, restrict: false));
        ids.removeAt(0);
        await pumpTable(tester, table(ids, restrict: true));
        expect(tester.takeException(), isNull);
        expect(columnTexts(tester, 'a'), ['a1', 'a2', 'a3', 'a4']);
      });
    });
  });
  group('mz_table_edit_scope_in_place_test', () {
    for (final kept in [false, true]) {
      final settings = kept ? 'kept settings' : 'settings made in build';
      testWidgets('a value staged in place as an edit ends shows ($settings)', (
        tester,
      ) async {
        await tester.pumpWidget(_S1Host(keptSettings: kept));
        await tapCell(tester, 1, 'a');
        await sendKey(tester, LogicalKeyboardKey.f2);
        await typeInEditor(tester, 'STAGED');
        await submitEditor(tester);
        await tester.pump();
        final host = tester.state<_S1HostState>(find.byType(_S1Host));
        expect(host.pending[1]?['a'], 'STAGED');
        expect(editorField, findsNothing);
        expect(columnTexts(tester, 'a')[1], 'STAGED');
      });

      testWidgets('a value the app stages in place, no edit open, shows '
          '($settings)', (tester) async {
        await tester.pumpWidget(_S1Host(keptSettings: kept));
        final host = tester.state<_S1HostState>(find.byType(_S1Host));
        // ignore: invalid_use_of_protected_member
        host.setState(() => host.pending.putIfAbsent(2, () => {})['a'] = 'APP');
        await tester.pump();
        expect(columnTexts(tester, 'a')[2], 'APP');
        // Changed again in the same map.
        // ignore: invalid_use_of_protected_member
        host.setState(() => host.pending[2]!['a'] = 'AGAIN');
        await tester.pump();
        expect(columnTexts(tester, 'a')[2], 'AGAIN');
        // And dropped.
        // ignore: invalid_use_of_protected_member
        host.setState(() => host.pending.remove(2));
        await tester.pump();
        expect(columnTexts(tester, 'a')[2], 'a2');
      });
    }
  });

  group('regressions & coverage', () {
    testWidgets('rowEditsOf caches editable column set per (editing, leaves) '
        'and MzTableEditScope / MzEditDraft report diagnostics', (
      tester,
    ) async {
      final draft = MzEditDraft();
      addTearDown(draft.dispose);
      final leaves = [
        MzColumn(id: 'a', text: (_) => '', editor: textEditor),
        MzColumn(id: 'b', text: (_) => ''),
      ];
      const editing = MzTableEditing();
      final cached = MzTableEditScope.editableColumnsOf(editing, leaves);
      MzRowEdits? row0;
      MzRowEdits? row1;
      MzRowEdits? uncached;
      late MzTableEditScope scope;
      await pumpApp(
        tester,
        scope = MzTableEditScope(
          draft: draft,
          editing: editing,
          open: const MzTableVicinity(row: 0, column: 'a', rowKey: 0),
          editors: cached,
          editorsLeaves: leaves,
          child: Builder(
            builder: (context) {
              row0 = MzTableEditScope.rowEditsOf(
                context,
                row: 0,
                rowKey: 0,
                leaves: leaves,
              );
              row1 = MzTableEditScope.rowEditsOf(
                context,
                row: 1,
                rowKey: 1,
                leaves: leaves,
              );
              uncached = MzTableEditScope.rowEditsOf(
                context,
                row: 2,
                rowKey: 2,
                leaves: [...leaves],
              );
              return const SizedBox();
            },
          ),
        ),
      );
      expect(row0, isNotNull);
      expect(row1, isNotNull);
      expect(identical(row0!.editors, cached), isTrue);
      expect(identical(row0!.editors, row1!.editors), isTrue);
      expect(row0!.hashCode, row1!.hashCode);
      expect(uncached!.editors, {'a'});
      // valueOf returns null when parse throws FormatException.
      final badParseCol = MzColumn(
        id: 'n',
        text: (_) => 'nope',
        parse: (_) => throw const FormatException('bad'),
      );
      expect(MzTableEditScope.valueOf(badParseCol, 0), isNull);
      expect(scope.toString(), contains('open:'));
      expect(
        scope.isOpen(const MzTableVicinity(row: 0, column: 'a', rowKey: 0)),
        isTrue,
      );
      expect(
        scope.isOpen(const MzTableVicinity(row: 1, column: 'a', rowKey: 1)),
        isFalse,
      );
      expect(draft.toString(), contains('MzEditDraft('));
      // Turning editing on/off notifies every dependent row.
      final p1 = MzTableEditScope(
        draft: draft,
        editing: null,
        open: null,
        child: const SizedBox(),
      );
      final p2 = MzTableEditScope(
        draft: draft,
        editing: const MzTableEditing(),
        open: null,
        child: const SizedBox(),
      );
      expect(p2.updateShouldNotify(p1), isTrue);
      expect(p2.updateShouldNotifyDependent(p1, {0}), isTrue);
      expect(p2.updateShouldNotifyDependent(p1, {9}), isTrue);

      // Inside a real MzTable with navigation.canActivate, rowAt reads
      // table.navigation?.canActivate.
      MzRowEdits? seenRow;
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 2,
          rowKey: (i) => i,
          navigation: MzTableNavigation.cells(canActivate: (_) => true),
          editing: MzTableEditing(onEdit: (_) {}),
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(120),
              cellBuilder: (ctx, cell) {
                seenRow = MzTableEditScope.rowEditsOf(
                  ctx,
                  row: cell.row,
                  rowKey: cell.rowKey,
                  leaves: MzSliverTable.planOf(ctx).leaves,
                  table: ctx.findAncestorWidgetOfExactType<MzSliverTable>(),
                );
                return Text('r${cell.row}');
              },
              editor: (ctx, cell, draft) =>
                  MzCellTextEditor(cell: cell, draft: draft),
            ),
          ],
        ),
      );
      expect(seenRow?.canActivate, isNotNull);
    });

    test('MzRowEdits equality and hashCode include saving fields', () {
      void painterA(Canvas c, Rect r, double p, Color col, TextDirection dir) {}
      void painterB(Canvas c, Rect r, double p, Color col, TextDirection dir) {}
      const l10n = DefaultMzTableLocalizations();
      final a = MzRowEdits(
        localizations: l10n,
        editors: const {'a'},
        saving: const {'a'},
        savingStyle: MzCellSavingStyle.dot,
        savingPainter: painterA,
      );
      final sameA = MzRowEdits(
        localizations: l10n,
        editors: const {'a'},
        saving: const {'a'},
        savingStyle: MzCellSavingStyle.dot,
        savingPainter: painterA,
      );
      final diffSaving = MzRowEdits(
        localizations: l10n,
        editors: const {'a'},
        saving: const {'b'},
        savingStyle: MzCellSavingStyle.dot,
        savingPainter: painterA,
      );
      final diffStyle = MzRowEdits(
        localizations: l10n,
        editors: const {'a'},
        saving: const {'a'},
        savingStyle: MzCellSavingStyle.spinner,
        savingPainter: painterA,
      );
      final diffPainter = MzRowEdits(
        localizations: l10n,
        editors: const {'a'},
        saving: const {'a'},
        savingStyle: MzCellSavingStyle.dot,
        savingPainter: painterB,
      );
      const noSaving = MzRowEdits(localizations: l10n, editors: {'a'});

      expect(a, sameA);
      expect(a.hashCode, sameA.hashCode);
      expect(a, isNot(diffSaving));
      expect(a, isNot(diffStyle));
      expect(a, isNot(diffPainter));
      expect(a, isNot(noSaving));
      expect(noSaving.hashCode, isNotNull);
    });
  });
}
