// What the widgets of an app's cell editor show over the page (a menu, a list
// of suggestions, a toolbar) is part of the editor: what the user picks there
// is what the cell gets, over the rows and beside them.

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTextField;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' as flutter;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';

const _options = ['alpha', 'beta'];

MzCellEditorBuilder _hosting(MzCellEditorHostBuilder builder) =>
    (context, cell, draft) =>
        MzCellEditorHost(cell: cell, draft: draft, builder: builder);

void Function(String option) _picks(
  BuildContext context,
  MzTableVicinity cell,
  MzEditDraft draft,
) => (option) {
  draft.value = option;
  Actions.maybeInvoke(context, MzCommitEditIntent.draft(cell, draft, .enter));
};

/// The editors of an app: each opens its menu at a tap on the cell.
final _editors = <String, MzCellEditorBuilder>{
  'a hosted DropdownMenu': _hosting(
    (context, editor) => DropdownMenu<String>(
      width: 200,
      requestFocusOnTap: true,
      focusNode: editor.focusNode,
      controller: editor.textController,
      onSelected: editor.commit,
      dropdownMenuEntries: [
        for (final option in _options)
          DropdownMenuEntry(value: option, label: option),
      ],
    ),
  ),
  'a hosted Autocomplete': _hosting(
    (context, editor) => Autocomplete<String>(
      focusNode: editor.focusNode,
      textEditingController: editor.textController,
      optionsBuilder: (_) => _options,
      onSelected: editor.commit,
    ),
  ),
  'a hosted MenuAnchor': _hosting(
    (context, editor) => MenuAnchor(
      childFocusNode: editor.focusNode,
      menuChildren: [
        for (final option in _options)
          MenuItemButton(
            onPressed: () => editor.commit(option),
            child: Text(option),
          ),
      ],
      builder: (_, menu, _) => TextButton(
        focusNode: editor.focusNode,
        onPressed: menu.open,
        child: const Text('open'),
      ),
    ),
  ),
  'a MenuAnchor around a text editor': (context, cell, draft) => MenuAnchor(
    menuChildren: [
      for (final option in _options)
        MenuItemButton(
          requestFocusOnHover: false,
          onPressed: () => _picks(context, cell, draft)(option),
          child: Text(option),
        ),
    ],
    builder: (_, menu, child) =>
        Listener(onPointerUp: (_) => menu.open(), child: child),
    child: MzCellTextEditor(cell: cell, draft: draft),
  ),
  'an OverlayPortal around a text editor': (context, cell, draft) =>
      _Suggestions(
        onPicked: _picks(context, cell, draft),
        child: MzCellTextEditor(cell: cell, draft: draft),
      ),
  'an OverlayEntry in the tap region of a text editor':
      (context, cell, draft) => TapRegion(
        groupId: 'suggestions',
        child: Builder(
          builder: (context) => Listener(
            onPointerUp: (_) {
              final box = context.findRenderObject()! as RenderBox;
              final at = box.localToGlobal(Offset(0, box.size.height));
              late final OverlayEntry entry;
              entry = OverlayEntry(
                builder: (_) => Positioned(
                  left: at.dx,
                  top: at.dy,
                  width: 150,
                  child: TapRegion(
                    groupId: 'suggestions',
                    child: _OptionList(
                      onPicked: (option) {
                        entry
                          ..remove()
                          ..dispose();
                        _picks(context, cell, draft)(option);
                      },
                    ),
                  ),
                ),
              );
              Overlay.of(context).insert(entry);
            },
            child: MzCellTextEditor(cell: cell, draft: draft),
          ),
        ),
      ),
};

/// The [_options] in a list, which hear of a tap last as it may scroll.
class _OptionList extends StatelessWidget {
  const _OptionList({required this.onPicked});

  final ValueChanged<String> onPicked;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 90,
    child: Material(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          for (final option in _options)
            InkWell(
              onTap: () => onPicked(option),
              child: SizedBox(height: 40, child: Text(option)),
            ),
        ],
      ),
    ),
  );
}

/// A menu with a button beside its field, which hands the keyboard to a part of
/// the menu that the table knows nothing of.
MzCellEditorBuilder _withArrow({required bool? takesFocus}) => _hosting(
  (context, editor) => DropdownMenu<String>(
    width: 200,
    requestFocusOnTap: takesFocus,
    focusNode: editor.focusNode,
    controller: editor.textController,
    onSelected: editor.commit,
    dropdownMenuEntries: [
      for (final option in _options)
        DropdownMenuEntry(value: option, label: option),
    ],
  ),
);

/// The same of `package:flutter/material.dart`.
MzCellEditorBuilder _withFlutterArrow({required bool? takesFocus}) => _hosting(
  (context, editor) => flutter.DropdownMenu<String>(
    width: 200,
    requestFocusOnTap: takesFocus,
    focusNode: editor.focusNode,
    controller: editor.textController,
    onSelected: editor.commit,
    dropdownMenuEntries: [
      for (final option in _options)
        flutter.DropdownMenuEntry(value: option, label: option),
    ],
  ),
);

/// Shows the [_options] under its [child], and says nothing of it to the table.
class _Suggestions extends StatefulWidget {
  const _Suggestions({required this.onPicked, required this.child});

  final ValueChanged<String> onPicked;
  final Widget child;

  @override
  State<_Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends State<_Suggestions> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: (_) => Positioned(
      width: 150,
      child: CompositedTransformFollower(
        link: _link,
        offset: const Offset(0, 40),
        child: _OptionList(onPicked: widget.onPicked),
      ),
    ),
    child: CompositedTransformTarget(
      link: _link,
      child: Listener(onPointerUp: (_) => _portal.show(), child: widget.child),
    ),
  );
}

void main() {
  late MzTableController table;
  late List<String> ends;

  Future<void> open(
    WidgetTester tester,
    MzCellEditorBuilder editor, {
    required int rowCount,
    Widget Function(Widget table)? around,
    Widget Function(Widget table)? app,
  }) async {
    table = MzTableController();
    ends = [];
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      table.dispose();
    });
    final built = MzTable.builder(
      controller: table,
      primary: false,
      rowCount: rowCount,
      rowKey: (r) => r,
      itemExtent: 50,
      columns: [
        MzColumn(
          id: 'x',
          title: 'x',
          width: const MzColumnWidth.fixed(250),
          text: (r) => 'x$r',
          editor: editor,
        ),
      ],
      navigation: const MzTableNavigation.cells(),
      editing: MzTableEditing(
        onEdit: onCommit((end) => ends.add('${end.reason.name} ${end.value}')),
      ),
    );
    await tester.pumpWidget(
      app?.call(built) ??
          MaterialApp(home: Material(child: around?.call(built) ?? built)),
    );
    table.cursor.value = const MzCellPosition(
      row: 1,
      rowKey: 1,
      column: 'x',
      active: true,
    );
    await tester.pumpAndSettle();
  }

  for (final MapEntry(key: name, value: editor) in _editors.entries) {
    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
      for (final (rowCount, where) in [(40, 'the rows'), (2, 'no row')]) {
        testWidgets('$name: the option pressed over $where is saved '
            '(${kind.name})', (tester) async {
          await open(tester, editor, rowCount: rowCount);
          // Suggestions may open with the editor.
          if (find.text('beta').hitTestable().evaluate().isEmpty) {
            await tester.tapAt(
              // Only used to aim.
              // ignore: invalid_use_of_internal_member
              table.client!.cellRect(1, 'x')!.center,
              kind: kind,
            );
            await tester.pumpAndSettle();
          }
          expect(ends, isEmpty);
          await tester.tap(find.text('beta').hitTestable().last, kind: kind);
          await tester.pumpAndSettle();
          expect(ends, ['enter beta']);
        });
      }
    }
  }

  for (final (name, editor, app, button) in [
    ('the plain table', _withArrow, null, IconButton),
    (
      'the Material table',
      _withFlutterArrow,
      (Widget table) => flutter.MaterialApp(
        home: flutter.Material(child: MzMaterialTableTheme(child: table)),
      ),
      flutter.IconButton,
    ),
  ]) {
    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
      for (final takesFocus in [null, true, false]) {
        testWidgets('the arrow button of a DropdownMenu in $name opens its '
            'menu (${kind.name}, takes focus: $takesFocus)', (tester) async {
          await open(
            tester,
            editor(takesFocus: takesFocus),
            rowCount: 40,
            app: app,
          );
          await tester.tap(find.byType(button).hitTestable(), kind: kind);
          await tester.pumpAndSettle();
          expect(ends, isEmpty);
          await tester.tap(find.text('beta').hitTestable().last, kind: kind);
          await tester.pumpAndSettle();
          expect(ends, ['enter beta']);
        });
      }
    }
  }

  testWidgets('an edit goes on while the keyboard is on any part of its cell, '
      'and ends as it leaves from there', (tester) async {
    final part = FocusNode();
    final page = FocusNode();
    addTearDown(part.dispose);
    addTearDown(page.dispose);
    await open(
      tester,
      _hosting(
        (context, editor) => Row(
          children: [
            Expanded(
              child: TextField(
                focusNode: editor.focusNode,
                controller: editor.textController,
              ),
            ),
            IconButton(
              focusNode: part,
              onPressed: () {},
              icon: const Icon(Icons.clear),
            ),
          ],
        ),
      ),
      rowCount: 40,
      around: (table) => Column(
        children: [
          TextField(focusNode: page),
          Expanded(child: table),
        ],
      ),
    );
    part.requestFocus();
    await tester.pumpAndSettle();
    expect(ends, isEmpty);
    expect(part.hasPrimaryFocus, isTrue);
    page.requestFocus();
    await tester.pumpAndSettle();
    expect(ends, ['focusLeft x1']);
    expect(page.hasPrimaryFocus, isTrue);
  });

  for (final how in [PointerDeviceKind.mouse, PointerDeviceKind.touch, null]) {
    for (final nested in [false, true]) {
      testWidgets('an edit goes on while the user is in a dialog that a button '
          'of its cell opened (${how?.name ?? 'keyboard'}, page of '
          '${nested ? 'a nested' : 'the root'} navigator)', (tester) async {
        final button = FocusNode();
        addTearDown(button.dispose);
        Future<void> pick(
          BuildContext context,
          MzCellEditorController editor,
        ) async {
          final option = await showDialog<String>(
            context: context,
            builder: (context) => AlertDialog(
              content: const TextField(autofocus: true),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, 'beta'),
                  child: const Text('beta'),
                ),
              ],
            ),
          );
          if (option != null) editor.commit(option);
        }

        await open(
          tester,
          _hosting(
            (context, editor) => Row(
              children: [
                Expanded(
                  child: TextField(
                    focusNode: editor.focusNode,
                    controller: editor.textController,
                  ),
                ),
                IconButton(
                  focusNode: button,
                  onPressed: () => unawaited(pick(context, editor)),
                  icon: const Icon(Icons.more),
                ),
              ],
            ),
          ),
          rowCount: 40,
          around: !nested
              ? null
              : (table) => Navigator(
                  onGenerateRoute: (_) =>
                      MaterialPageRoute<void>(builder: (_) => table),
                ),
        );
        Future<void> press(Finder at, {FocusNode? focus}) async {
          if (how == null && focus != null) {
            focus.requestFocus();
            await tester.pump();
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          } else {
            await tester.tap(at, kind: how ?? PointerDeviceKind.touch);
          }
          await tester.pumpAndSettle();
        }

        await press(find.byType(IconButton), focus: button);
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.byType(TextField).last);
        await tester.pumpAndSettle();
        expect(ends, isEmpty);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(ends, isEmpty);
        expect(table.draft.cell?.row, 1);

        await press(find.byType(IconButton), focus: button);
        await press(find.text('beta'));
        expect(ends, ['enter beta']);
      });
    }
  }

  for (final (name, field)
      in <
        (String, Widget Function(FocusNode node, TextEditingController text))
      >[
        (
          'a TextField',
          (node, _) =>
              TextField(focusNode: node, canRequestFocus: node.canRequestFocus),
        ),
        (
          'a CupertinoTextField',
          (node, _) => CupertinoTextField(
            focusNode: node,
            enabled: node.canRequestFocus,
          ),
        ),
        (
          'an EditableText',
          (node, text) => EditableText(
            controller: text,
            focusNode: node,
            style: const TextStyle(),
            cursorColor: const Color(0xFF000000),
            backgroundCursorColor: const Color(0xFF000000),
          ),
        ),
      ]) {
    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
      for (final takesFocus in [true, false]) {
        testWidgets('an edit goes on at a button of a TextFieldTapRegion with '
            '$name in it, and ends at that field (${kind.name}, takes focus: '
            '$takesFocus)', (tester) async {
          final node = FocusNode(canRequestFocus: takesFocus);
          final text = TextEditingController();
          addTearDown(node.dispose);
          addTearDown(text.dispose);
          var presses = 0;
          await open(
            tester,
            _hosting(
              (context, editor) => TextField(
                focusNode: editor.focusNode,
                controller: editor.textController,
              ),
            ),
            rowCount: 40,
            around: (table) => Column(
              children: [
                TextFieldTapRegion(
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => presses++,
                        child: const Text('Bold'),
                      ),
                      SizedBox(width: 100, child: field(node, text)),
                    ],
                  ),
                ),
                Expanded(child: table),
              ],
            ),
          );
          await tester.tap(find.text('Bold'), kind: kind);
          await tester.pumpAndSettle();
          expect(presses, 1);
          expect(ends, isEmpty);
          expect(table.draft.editorFocus!.hasPrimaryFocus, isTrue);
          await tester.tap(find.byType(EditableText).first, kind: kind);
          await tester.pumpAndSettle();
          expect(ends, ['focusLeft x1']);
          expect(node.hasPrimaryFocus, takesFocus);
        });
      }
    }
  }

  for (final (rowCount, where) in [(40, 'the rows'), (2, 'no row')]) {
    testWidgets('the toolbar of a hosted text field over $where goes on with '
        'the edit', (tester) async {
      await open(
        tester,
        _hosting(
          (context, editor) => TextField(
            focusNode: editor.focusNode,
            controller: editor.textController,
          ),
        ),
        rowCount: rowCount,
      );
      final field = find.byType(TextField);
      await tester.enterText(field, 'some');
      await tester.longPressAt(tester.getTopLeft(field) + const Offset(8, 20));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cut'));
      await tester.pumpAndSettle();
      expect(ends, isEmpty);
      expect(table.draft.text!.text, isNot('some'));
    });
  }

  testWidgets('a menu that the table is in is not the editor of its cell', (
    tester,
  ) async {
    final menu = MenuController();
    await open(
      tester,
      _editors['a hosted MenuAnchor']!,
      rowCount: 40,
      around: (table) => MenuAnchor(
        controller: menu,
        menuChildren: [
          const Text('Beside'),
          SizedBox(width: 400, height: 300, child: table),
        ],
        child: const Text('Menu'),
      ),
    );
    menu.open();
    await tester.pumpAndSettle();
    table.cursor.value = null;
    await tester.pumpAndSettle();
    table.cursor.value = const MzCellPosition(
      row: 1,
      rowKey: 1,
      column: 'x',
      active: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    await tester.tap(find.text('Beside'));
    await tester.pumpAndSettle();
    expect(ends, ['focusLeft x1']);
  });
}
