// A press outside the open editor: an option list ends as a text editor does,
// with one end told, and what was pressed has its press. What the app opens
// from its own list belongs to the list.

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/edit_routes.dart';

final _editors = <String, EditColumn>{
  'an option list': (read) => typedColumn(
    MzColumnType.choice<String>(
      value: (r) => read(r) as String?,
      options: const ['open', 'closed', 'held'],
      editable: true,
    ),
  ),
  'a text editor': (read) => MzColumn(
    id: 'x',
    title: 'X',
    width: const MzColumnWidth.fixed(150),
    text: (r) => '${read(r)}',
    editor: textEditor,
  ),
  'a hosted text field': (read) => MzColumn(
    id: 'x',
    title: 'X',
    width: const MzColumnWidth.fixed(150),
    text: (r) => '${read(r)}',
    editor: (context, cell, draft) => MzCellEditorHost(
      cell: cell,
      draft: draft,
      builder: (context, editor) => TextField(
        focusNode: editor.focusNode,
        controller: editor.textController,
      ),
    ),
  ),
};

const _groups = {'a tap region': 'group', 'a text field': EditableText};

/// Two tables side by side, under a bar with two text fields (one takes no
/// focus), two buttons (one opens a dialog), and a member of each of the
/// [_groups], and over one with another button.
class _Page {
  _Page(
    this.tester, {
    this.mode = MzEditMode.cell,
    this.editor = 'an option list',
    this.rowCount = 60,
    this.list,
    this.around,
  });

  final WidgetTester tester;
  final MzEditMode mode;
  final String editor;
  final int rowCount;

  /// The app's own option list.
  final MzChoicePickerBuilder? list;

  /// What the app puts around the first table.
  final Widget Function(Widget table)? around;

  final table = MzTableController();
  final other = MzTableController();
  final focusNode = FocusNode();
  final field = FocusNode();

  /// What the app heard, in order.
  final log = <String>[];

  bool get listOpen => tester
      .widgetList<RawMenuAnchor>(find.byType(RawMenuAnchor))
      .any((menu) => menu.controller.isOpen);

  bool get isOpen => table.draft.cell?.column == 'x';

  Offset cell(MzTableController controller, int row, Object column) =>
      // The table's client gives the cell's rect: only used to aim.
      // ignore: invalid_use_of_internal_member
      controller.client!.cellRect(row, column)!.center;

  MzColumn _text(String id) => MzColumn(
    id: id,
    title: id.toUpperCase(),
    width: const MzColumnWidth.fixed(60),
    text: (r) => '$id$r',
    editor: textEditor,
  );

  MzTableEditing _editing(String name) => MzTableEditing(
    mode: mode,
    trigger: MzEditTrigger.tap,
    onEdit: (event) => log.add(switch (event) {
      MzCellEditStart() => '$name starts ${event.columnId}',
      MzCellEditEnd() => '$name ends ${event.columnId} ${event.reason.name}',
      MzRowEditEnd() => '$name ends its row ${event.reason.name}',
      _ => '$name ${event.runtimeType}',
    }),
  );

  MzTableSorting _sorting(String name) =>
      MzTableSorting(sortKeys: const [], onSort: (_) => log.add('$name sorts'));

  /// Shows the page and opens the editor of row 2.
  Future<void> open({bool nested = false}) async {
    await show(nested: nested);
    await edit();
  }

  /// Shows the page, in a navigator of its own when [nested].
  Future<void> show({bool nested = false}) async {
    tester.view
      ..physicalSize = const Size(900, 440)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      table.dispose();
      other.dispose();
      focusNode.dispose();
      field.dispose();
    });
    final first = MzTableTheme(
      data: const MzTableThemeData(
        scrollbars: MzTableScrollbars(thumbVisibility: true, thickness: 12),
      ),
      child: MzTableSlots(
        choicePickerBuilder: list,
        child: MzTable.builder(
          controller: table,
          focusNode: focusNode,
          primary: false,
          rowCount: rowCount,
          rowKey: (r) => r,
          itemExtent: 30,
          columns: [_text('p'), _editors[editor]!((_) => 'open'), _text('z')],
          sorting: _sorting('table'),
          navigation: const MzTableNavigation.cells(),
          rowReordering: MzRowReordering(
            onReorder: (_) {},
            pickup: MzRowPickup.handle,
          ),
          editing: _editing('table'),
        ),
      ),
    );
    final page = Material(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 40,
            child: Row(
              children: [
                SizedBox(width: 200, child: TextField(focusNode: field)),
                TextButton(
                  onPressed: () => log.add('button'),
                  child: const Text('Go'),
                ),
                Builder(
                  builder: (context) => TextButton(
                    onPressed: () => unawaited(
                      showDialog<void>(
                        context: context,
                        builder: (_) => const Dialog(child: Text('Sure?')),
                      ),
                    ),
                    child: const Text('Ask'),
                  ),
                ),
                for (final MapEntry(key: name, value: group) in _groups.entries)
                  TapRegion(groupId: group, child: Text(name)),
                const SizedBox(
                  width: 150,
                  child: TextField(
                    canRequestFocus: false,
                    decoration: InputDecoration(prefixText: 'Total'),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                SizedBox(
                  width: 500,
                  child: Stack(
                    children: [
                      around?.call(first) ?? first,
                      Positioned(
                        left: 300,
                        top: 270,
                        child: ColoredBox(
                          color: const Color(0xFFFFFFFF),
                          child: TextButton(
                            onPressed: () => log.add('button'),
                            child: const Text('Over'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 300,
                  child: MzTable.builder(
                    controller: other,
                    primary: false,
                    rowCount: 20,
                    rowKey: (r) => r,
                    itemExtent: 30,
                    columns: [_text('q'), _text('s')],
                    sorting: _sorting('other'),
                    navigation: const MzTableNavigation.cells(),
                    editing: _editing('other'),
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              TextButton(
                onPressed: () => log.add('button'),
                child: const Text('Save'),
              ),
              Builder(
                builder: (context) => Listener(
                  onPointerDown: (_) => unawaited(
                    showDialog<void>(
                      context: context,
                      builder: (_) => const Dialog(child: Text('Sure?')),
                    ),
                  ),
                  child: const Text('Now'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: !nested
            ? page
            : Navigator(
                onGenerateRoute: (_) =>
                    MaterialPageRoute<void>(builder: (_) => page),
              ),
      ),
    );
  }

  /// Opens the editor of row 2.
  Future<void> edit() async {
    table.cursor.value = const MzCellPosition(
      row: 2,
      rowKey: 2,
      column: 'x',
      active: true,
    );
    await tester.pumpAndSettle();
    expect(isOpen, isTrue);
    expect(listOpen, editor == 'an option list');
  }

  Future<void> press(Offset at, PointerDeviceKind kind) async {
    await tester.tapAt(at, kind: kind);
    await tester.pumpAndSettle();
  }

  Future<void> pressText(String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }
}

/// A place to press: where it is, what the app hears of the first table's cell,
/// row and of what else, and what has the focus then.
typedef _Place = ({
  Offset Function(_Page page) at,
  List<String> Function({required bool row}) hears,
  bool Function(_Page page) done,
});

List<String> _ends(String reason, {required bool row}) => [
  'table ends x $reason',
  if (row) 'table ends its row $reason',
];

/// Shows the upper part of [table], and a button in the room of the rest.
Widget _clipped(Widget table) => Column(
  children: [
    ClipRect(
      child: SizedBox(
        height: 200,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minHeight: 340,
          maxHeight: 340,
          child: table,
        ),
      ),
    ),
    TextButton(onPressed: () {}, child: const Text('Beside')),
  ],
);

final _outside = <String, _Place>{
  'a text field': (
    at: (page) => page.tester.getCenter(find.byType(TextField).first),
    hears: ({required row}) => _ends('focusLeft', row: row),
    done: (page) => page.field.hasPrimaryFocus,
  ),
  'a text field that takes no focus': (
    at: (page) => page.tester.getCenter(find.byType(TextField).at(1)),
    hears: ({required row}) => _ends('focusLeft', row: row),
    done: (page) => !page.focusNode.hasFocus,
  ),
  'the decoration of a text field that takes no focus': (
    at: (page) => page.tester.getCenter(find.text('Total')),
    hears: ({required row}) => _ends('focusLeft', row: row),
    done: (page) => !page.focusNode.hasFocus,
  ),
  'a button': (
    at: (page) => page.tester.getCenter(find.text('Go')),
    hears: ({required row}) => [..._ends('focusLeft', row: row), 'button'],
    done: (page) => !page.focusNode.hasFocus,
  ),
  'a button that opens a dialog': (
    at: (page) => page.tester.getCenter(find.text('Ask')),
    hears: ({required row}) => _ends('focusLeft', row: row),
    done: (page) =>
        !page.focusNode.hasFocus && find.text('Sure?').evaluate().isNotEmpty,
  ),
  // There the table has laid out rows that it does not show.
  'a button under the table': (
    at: (page) => page.tester.getCenter(find.text('Save')),
    hears: ({required row}) => [..._ends('focusLeft', row: row), 'button'],
    done: (page) => !page.focusNode.hasFocus,
  ),
  'a button that opens a dialog as the pointer goes down': (
    at: (page) => page.tester.getCenter(find.text('Now')),
    hears: ({required row}) => _ends('focusLeft', row: row),
    done: (page) =>
        !page.focusNode.hasFocus && find.text('Sure?').evaluate().isNotEmpty,
  ),
  // Both are where the first table has a row: the one under them, and the one
  // that would be there but for the clip.
  'a button over the table': (
    at: (page) => page.tester.getCenter(find.text('Over')),
    hears: ({required row}) => [..._ends('focusLeft', row: row), 'button'],
    done: (page) => !page.focusNode.hasFocus,
  ),
  'a button beside the part shown of the table': (
    at: (page) => page.tester.getCenter(find.text('Beside')),
    hears: ({required row}) => _ends('focusLeft', row: row),
    done: (page) => !page.focusNode.hasFocus,
  ),
  'the page': (
    at: (_) => const Offset(890, 20),
    hears: ({required row}) => _ends('focusLeft', row: row),
    done: (page) => !page.focusNode.hasFocus,
  ),
  'the room below the rows': (
    at: (_) => const Offset(200, 370),
    hears: ({required row}) => _ends('focusLeft', row: row),
    done: (page) => !page.focusNode.hasFocus,
  ),
  'a cell of another table': (
    at: (page) => page.cell(page.other, 3, 'q'),
    hears: ({required row}) => [
      ..._ends('focusLeft', row: row),
      'other starts q',
    ],
    done: (page) => page.other.draft.editorFocus!.hasPrimaryFocus,
  ),
  'the header of another table': (
    at: (page) => page.cell(page.other, 0, 's') - const Offset(0, 30),
    hears: ({required row}) => [..._ends('focusLeft', row: row), 'other sorts'],
    done: (page) => !page.focusNode.hasFocus,
  ),
};

final _inside = <String, _Place>{
  'its own cell': (
    at: (page) => page.cell(page.table, 2, 'x'),
    hears: ({required row}) => [],
    done: (page) => page.isOpen,
  ),
  "the scrollbar's thumb": (
    at: (page) => Offset(494, page.cell(page.table, 0, 'x').dy),
    hears: ({required row}) => [],
    done: (page) => page.isOpen,
  ),
  'a cell of another row': (
    at: (page) => page.cell(page.table, 6, 'z'),
    hears: ({required row}) => [..._ends('tap', row: row), 'table starts z'],
    done: (page) => page.table.draft.editorFocus!.hasPrimaryFocus,
  ),
  'a cell of its row': (
    at: (page) => page.cell(page.table, 2, 'z'),
    hears: ({required row}) => ['table ends x tap', 'table starts z'],
    done: (page) => page.table.draft.editorFocus!.hasPrimaryFocus,
  ),
  'a header': (
    at: (page) => page.cell(page.table, 0, 'z') - const Offset(10, 30),
    hears: ({required row}) => [..._ends('tap', row: row), 'table sorts'],
    done: (page) => page.focusNode.hasPrimaryFocus,
  ),
  'a row handle': (
    at: (page) => page.cell(page.table, 6, MzRowReordering.handleColumnId),
    hears: ({required row}) => _ends('tap', row: row),
    done: (page) => page.focusNode.hasPrimaryFocus,
  ),
};

/// What an app can open from its own list, and how the user goes on there.
final _opened =
    <String, (MzChoicePickerBuilder, Future<void> Function(_Page page))>{
      'a dialog': (
        (context, _) => TextButton(
          onPressed: () => unawaited(
            showDialog<void>(
              context: context,
              builder: (_) => const Dialog(child: TextField(autofocus: true)),
            ),
          ),
          child: const Text('More'),
        ),
        (page) async {
          await page.pressText('More');
          await page.tester.tap(find.byType(TextField).last);
          await page.tester.pumpAndSettle();
          await page.press(const Offset(5, 430), PointerDeviceKind.touch);
          expect(find.byType(Dialog), findsNothing);
        },
      ),
      'a popup menu': (
        (_, _) => PopupMenuButton<int>(
          itemBuilder: (_) => const [PopupMenuItem(child: Text('first'))],
          child: const Text('More'),
        ),
        (page) async {
          await page.pressText('More');
          await page.pressText('first');
        },
      ),
      'a menu beside it': (
        (_, _) => MenuAnchor(
          menuChildren: [
            MenuItemButton(onPressed: () {}, child: const Text('first')),
          ],
          builder: (_, menu, _) =>
              TextButton(onPressed: menu.open, child: const Text('More')),
        ),
        (page) async {
          await page.pressText('More');
          await page.pressText('first');
        },
      ),
      'an overlay in its tap region': (
        (context, _) {
          final popup = OverlayPortalController();
          return OverlayPortal(
            controller: popup,
            overlayChildBuilder: (_) => Positioned(
              left: 550,
              top: 200,
              child: TapRegion(
                groupId: MenuController.maybeOf(context),
                child: const Text('first'),
              ),
            ),
            child: TextButton(onPressed: popup.show, child: const Text('More')),
          );
        },
        (page) async {
          await page.pressText('More');
          await page.pressText('first');
        },
      ),
      'suggestions': (
        (_, _) => SizedBox(
          width: 200,
          child: Autocomplete<String>(optionsBuilder: (_) => const ['first']),
        ),
        (page) async {
          await page.tester.tap(find.byType(TextField).last);
          await page.tester.pumpAndSettle();
          await page.pressText('first');
        },
      ),
      'the toolbar of a text field': (
        (_, _) => const SizedBox(width: 200, child: TextField(autofocus: true)),
        (page) async {
          final field = find.byType(EditableText).last;
          await page.tester.enterText(field, 'some');
          await page.tester.pump();
          await page.tester.longPressAt(
            page.tester.getTopLeft(field) + const Offset(8, 8),
          );
          await page.tester.pumpAndSettle();
          await page.pressText('Cut');
        },
      ),
    };

void main() {
  for (final editor in _editors.keys) {
    for (final mode in [MzEditMode.cell, MzEditMode.row]) {
      for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
        final how = '${kind.name}, ${mode.name} mode';
        for (final MapEntry(key: name, value: place) in {
          ..._outside,
          ..._inside,
        }.entries) {
          testWidgets('$editor hears of a press on $name ($how)', (
            tester,
          ) async {
            final page = _Page(
              tester,
              mode: mode,
              editor: editor,
              rowCount: name == 'the room below the rows' ? 5 : 60,
              around: name.contains('part shown') ? _clipped : null,
            );
            await page.open();
            await page.press(place.at(page), kind);
            expect(
              page.log,
              unorderedEquals(place.hears(row: mode == MzEditMode.row)),
            );
            // Flutter's text field drops its focus as a mouse goes down, and a
            // header leaves it there.
            if (editor != 'a hosted text field' || name != 'a header') {
              expect(place.done(page), isTrue);
            }
            expect(page.listOpen, page.isOpen && editor == 'an option list');
          });
        }
      }

      testWidgets('$editor hears of a press beside the last header '
          '(${mode.name} mode)', (tester) async {
        final page = _Page(tester, mode: mode, editor: editor);
        await page.open();
        await page.press(
          Offset(450, page.cell(page.table, 0, 'x').dy - 30),
          PointerDeviceKind.mouse,
        );
        final hears = _ends('tap', row: mode == MzEditMode.row);
        expect(page.log, hears);
        expect(page.focusNode.hasPrimaryFocus, isTrue);
      });

      testWidgets('$editor ends as the app gives the focus to a field '
          '(${mode.name} mode)', (tester) async {
        final page = _Page(tester, mode: mode, editor: editor);
        await page.open();
        page.field.requestFocus();
        await tester.pumpAndSettle();
        expect(page.log, _ends('focusLeft', row: mode == MzEditMode.row));
        expect(page.listOpen, isFalse);
        expect(page.field.hasPrimaryFocus, isTrue);
      });

      for (final MapEntry(key: name, value: group) in _groups.entries) {
        testWidgets('$editor in the group of $name ends at a press on another '
            'member (${mode.name} mode)', (tester) async {
          final page = _Page(
            tester,
            mode: mode,
            editor: editor,
            around: (table) => TapRegion(groupId: group, child: table),
          );
          await page.open();
          await page.pressText(name);
          // Any text field takes a press on its group for its own.
          final stays = editor != 'an option list' && group == EditableText;
          expect(
            page.log,
            stays ? isEmpty : _ends('focusLeft', row: mode == MzEditMode.row),
          );
        });
      }
    }
  }

  for (final nested in [false, true]) {
    final where = nested ? 'a nested' : 'the root';
    for (final MapEntry(key: name, value: (list, use)) in _opened.entries) {
      testWidgets('the list stays open as the user goes on in $name it opened '
          '(page of $where navigator)', (tester) async {
        late MzChoicePickerDetails details;
        // Over no row: a press on one is the row's.
        final page = _Page(
          tester,
          rowCount: 3,
          list: (context, given) {
            details = given;
            return Material(child: list(context, given));
          },
        );
        await page.open(nested: nested);
        await use(page);
        expect(page.log, isEmpty);
        expect(page.listOpen, isTrue);
        details.onPicked(1);
        await tester.pumpAndSettle();
        expect(page.log, ['table ends x enter']);
      });
    }
  }

  for (final (what, around, by) in [
    ('its table', null, const Offset(0, -15)),
    (
      'its columns',
      (Widget table) => SizedBox(width: 200, child: table),
      const Offset(-15, 0),
    ),
    (
      'the page',
      (Widget table) => SingleChildScrollView(
        primary: false,
        child: Column(
          children: [
            SizedBox(height: 300, child: table),
            const SizedBox(height: 600),
          ],
        ),
      ),
      const Offset(0, -15),
    ),
  ]) {
    testWidgets('a text edit goes on as one finger scrolls $what and another '
        'taps a row', (tester) async {
      final page = _Page(
        tester,
        editor: 'a text editor',
        // The page scrolls where the table has no more rows to show.
        rowCount: what == 'the page' ? 8 : 60,
        around: around,
      );
      await page.open();
      final row = page.cell(page.table, 4, 'p');
      final first = await tester.startGesture(page.cell(page.table, 7, 'x'));
      for (var i = 0; i < 4; i++) {
        await first.moveBy(by);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.tapAt(row, pointer: 2);
      await tester.pump();
      await first.up();
      await tester.pumpAndSettle();
      expect(page.log, isEmpty);
      expect(page.isOpen, isTrue);
      await page.pressText('Go');
      expect(
        page.log,
        unorderedEquals([..._ends('focusLeft', row: false), 'button']),
      );
    });
  }

  testWidgets('a menu around the table stays open at a press on the list, and '
      'at one beside the table, which ends the edit', (tester) async {
    final menu = MenuController();
    final page = _Page(
      tester,
      around: (table) => Align(
        alignment: Alignment.topLeft,
        child: MenuAnchor(
          controller: menu,
          menuChildren: [
            const Text('Beside'),
            SizedBox(width: 400, height: 300, child: table),
          ],
          child: const Text('Menu'),
        ),
      ),
    );
    await page.show();
    menu.open();
    await tester.pumpAndSettle();
    await page.edit();
    await page.pressText('closed');
    expect(page.log, ['table ends x enter']);
    expect(menu.isOpen, isTrue);
    page.log.clear();
    await page.edit();
    await page.pressText('Beside');
    expect(page.log, ['table ends x focusLeft']);
    expect(menu.isOpen, isTrue);
  });
}
