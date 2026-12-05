// Each cells page under the pointer and the keys (exercisePage), the
// first test of the folder, then the mz-text page (the table's painted
// text) and the deferred-editor page by their own
// feature; gallery_test opens every page too.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table_example/pages/cells/deferred_editor_page.dart';

import '../page_test_utils.dart';

void main() {
  for (final id in [
    'cell-notes',
    'flashing',
    'conditional-formatting',
    'highlight-rules',
    'rich-text',
  ]) {
    testWidgets(
      '$id takes a click and the arrow keys',
      (tester) => exercisePage(tester, id),
    );
  }

  testWidgets('the text page lays the table text out as paragraphs', (
    tester,
  ) async {
    await pumpPage(tester, 'mz-text');
    Iterable<Object> texts() => tester.allRenderObjects
        .whereType<RenderMzTableRow>()
        .expand((row) => row.debugParagraphs);
    expect(texts(), isNotEmpty);

    // A style and back: the rows still draw.
    await tapButton(tester, 'Bold');
    await tapButton(tester, 'Bold');
    expect(texts(), isNotEmpty);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('the deferred editor page mounts an editor in the focused '
      'cell and keeps its note', (tester) async {
    await pumpPage(tester, 'deferred-editor');
    final editor = find.descendant(
      of: find.byType(NoteEditor),
      matching: find.byType(EditableText),
    );
    expect(editor, findsNothing);
    await tapButton(tester, 'Focus row 0 (external FocusNode)');
    expect(editor, findsOneWidget, reason: 'only the focused cell edits');
    await tester.enterText(editor, 'Call back');
    await press(tester, LogicalKeyboardKey.tab);
    expect(readout('Notes saved'), 'Notes saved: 1');
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });
}
