// The table's text input (editing/mz_table_text_input.dart, mixed into the keys
// State): an IME
// composition typed on a focused cell opens the editor with the composed
// text and keeps its composing range, so the input method's composition
// goes on in the editor (a CJK reading converts, a dead key's accent joins
// its letter). Ported 1:1 from the legacy
// test/legacy/editing/mz_table_editing_ime_test.dart (D7: the editor is an
// EditableText).

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';

import '../support/edit_harness.dart';
import '../support/table_harness.dart';

void main() {
  testWidgets('a composition typed on a cell goes on composing in the '
      'editor it opens', (tester) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 10,
        rowKey: (row) => row,
        columns: editColumns,
        itemExtent: editRowHeight,
        controller: controller,
        navigation: const MzTableNavigation.cells(),
        editing: MzTableEditing(onEdit: (_) {}),
      ),
    );
    await tapCell(tester, 2, 'a');
    expect(tester.testTextInput.hasAnyClients, isTrue);
    // The input method starts composing "n" (pinyin, romaji, a dead key).
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'n',
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange(start: 0, end: 1),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(controller.cursor.value?.active, isTrue);
    final value = tester.widget<EditableText>(editorField).controller.value;
    expect(value.text, 'n');
    expect(
      value.composing,
      const TextRange(start: 0, end: 1),
      reason: 'the composition goes on in the editor',
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('the table holds no text input when it does not edit, or '
      'while an editor has the focus', (tester) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    Widget table({required bool edits}) => MzTable.builder(
      rowCount: 10,
      rowKey: (row) => row,
      columns: editColumns,
      itemExtent: editRowHeight,
      controller: controller,
      navigation: const MzTableNavigation.cells(),
      editing: edits ? MzTableEditing(onEdit: (_) {}) : null,
    );
    await pumpTable(tester, table(edits: false));
    await tapCell(tester, 2, 'c');
    expect(tester.testTextInput.hasAnyClients, isFalse);
    await pumpTable(tester, table(edits: true));
    expect(tester.testTextInput.hasAnyClients, isTrue);
    await sendKey(tester, LogicalKeyboardKey.arrowLeft);
    await sendKey(tester, LogicalKeyboardKey.enter);
    // The editor took the connection over.
    expect(editorField, findsOneWidget);
    expect(tester.testTextInput.editingState?['text'], editorText(tester));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('table IME connection sends Size.zero so the hidden web input '
      'never blankets the table and locks the cursor to text', (tester) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 10,
        rowKey: (row) => row,
        columns: editColumns,
        itemExtent: editRowHeight,
        controller: controller,
        navigation: const MzTableNavigation.cells(),
        editing: MzTableEditing(onEdit: (_) {}),
      ),
    );
    tester.testTextInput.log.clear();
    await tapCell(tester, 2, 'a');
    expect(tester.testTextInput.hasAnyClients, isTrue);
    final geometryCalls = tester.testTextInput.log
        .where((c) => c.method == 'TextInput.setEditableSizeAndTransform')
        .toList();
    expect(geometryCalls, isNotEmpty);
    final args = geometryCalls.last.arguments as Map<dynamic, dynamic>;
    expect(args['width'], 0.0);
    expect(args['height'], 0.0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  group('regressions & coverage', () {
    testWidgets('IME replacement, control chars, focusNode swap, and '
        'TextInputClient protocol methods work safely', (tester) async {
      final controller = MzTableController();
      final f1 = FocusNode(debugLabel: 'f1');
      final f2 = FocusNode(debugLabel: 'f2');
      addTearDown(controller.dispose);
      addTearDown(f1.dispose);
      addTearDown(f2.dispose);
      var active = f1;
      late StateSetter rebuild;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable.builder(
              rowCount: 5,
              rowKey: (row) => row,
              columns: editColumns,
              itemExtent: editRowHeight,
              controller: controller,
              focusNode: active,
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(onEdit: (_) {}),
            );
          },
        ),
      );
      await tapCell(tester, 1, 'a');
      final client = tester.state<MzTableKeysState>(find.byType(MzTableKeys));
      expect(client.currentTextEditingValue, TextEditingValue.empty);
      expect(client.currentAutofillScope, isNull);
      // Control character resets input instead of opening editor.
      client.updateEditingValue(
        const TextEditingValue(
          text: '\x07',
          selection: TextSelection.collapsed(offset: 1),
        ),
      );
      expect(controller.draft.cell, isNull);
      // Replacement during IME composition ("n" -> "な") opens editor and
      // continues composing into open text editor.
      client.updateEditingValue(
        const TextEditingValue(
          text: 'n',
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange(start: 0, end: 1),
        ),
      );
      expect(controller.draft.cell?.row, 1);
      client.updateEditingValue(
        const TextEditingValue(
          text: 'な',
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange(start: 0, end: 1),
        ),
      );
      expect(controller.draft.text?.text, contains('な'));
      // Empty / backspace update with no addition and remaining no-op hooks.
      client
        ..updateEditingValue(TextEditingValue.empty)
        ..performAction(TextInputAction.done)
        ..performPrivateCommand('a', const {})
        ..updateFloatingCursor(
          RawFloatingCursorPoint(state: FloatingCursorDragState.Start),
        )
        ..showAutocorrectionPromptRect(0, 1)
        ..insertTextPlaceholder(Size.zero)
        ..removeTextPlaceholder()
        ..showToolbar()
        ..didChangeInputControl(null, null)
        ..performSelector('noop')
        ..insertContent(
          const KeyboardInsertedContent(mimeType: 'text/plain', uri: ''),
        )
        ..connectionClosed();
      // Swapping focusNode rebinds listener cleanly.
      rebuild(() => active = f2);
      await tester.pump();
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
