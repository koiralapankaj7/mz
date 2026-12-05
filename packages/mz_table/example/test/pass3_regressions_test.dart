import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/workflow_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';

import 'pages/page_test_utils.dart';

void main() {
  group('Pass-3 #1: ShowcasePageBar overflow on crew-hours at 1.5x & 2.0x', () {
    for (final (label, themeMode, direction) in const [
      ('Light+LTR', ThemeMode.light, TextDirection.ltr),
      ('Dark+RTL', ThemeMode.dark, TextDirection.rtl),
    ]) {
      for (final scale in const [1.5, 2.0]) {
        testWidgets(
          'crew-hours ShowcasePageBar has 0 overflows and all action buttons '
          'within bounds at Desktop 1600x1000 @ ${scale}x ($label)',
          (tester) async {
            final settings = await pumpPage(tester, 'crew-hours');
            settings
              ..themeMode = themeMode
              ..direction = direction
              ..textScale = scale;
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);

            final bar = find.byType(ShowcasePageBar);
            expect(bar, findsOneWidget);
            final barRect = tester.getRect(bar);
            expect(barRect.left, greaterThanOrEqualTo(0));
            expect(barRect.right, lessThanOrEqualTo(1600.5));

            final buttons = find.descendant(
              of: bar,
              matching: find.byType(IconButton),
            );
            expect(buttons, findsNWidgets(2));
            for (final element in buttons.evaluate()) {
              final rect = tester.getRect(find.byWidget(element.widget));
              expect(
                rect.left,
                greaterThanOrEqualTo(barRect.left - 0.5),
                reason: 'Button left out of ShowcasePageBar bounds: $rect',
              );
              expect(
                rect.right,
                lessThanOrEqualTo(barRect.right + 0.5),
                reason: 'Button right out of ShowcasePageBar bounds: $rect',
              );
              expect(rect.width, greaterThan(0));
              expect(rect.height, greaterThan(0));
            }

            await unmountPage(tester);
          },
        );
      }
    }
  });

  group('Pass-3 #2: crew-hours _activityHeader vertical overflow at 2.0x', () {
    for (final (label, size) in const [
      ('Desktop 1600x1000', Size(1600, 1000)),
      ('Tablet 768x1024', Size(768, 1024)),
      ('Phone 390x844', Size(390, 844)),
    ]) {
      testWidgets(
        'crew-hours activity headers have 0 overflows at $label @ 2.0x '
        '(including after horizontal scroll)',
        (tester) async {
          final settings = await pumpPage(tester, 'crew-hours', size: size);
          settings.textScale = 2.0;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Scroll the table horizontally so activity header columns enter the
          // viewport (especially on Phone/Tablet where pinned/leading columns
          // fill the initial width).
          await tester.ensureVisible(anyTable);
          await tester.drag(anyTable, const Offset(-300, 0));
          await tester.pumpAndSettle();
          await tester.drag(anyTable, const Offset(-300, 0));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // At least one activity header must be rendered on screen.
          final renderedActivities = [
            for (final a in CrewRow.activities)
              if (find.text(a.name).evaluate().isNotEmpty) a.name,
          ];
          expect(renderedActivities, isNotEmpty);

          await unmountPage(tester);
        },
      );
    }
  });

  group('Pass-3 #3: PlaygroundPage swipe-delete cancels active draft', () {
    testWidgets(
      'swipe-deleting row 0 with an open inline editor cancels the draft, '
      'disables Commit all/Discard all, and Undo restores cleanly without '
      'resurrecting a zombie editor',
      (tester) async {
        await pumpPage(tester, 'playground', rowCount: 10);

        // Enable touch row swiping (which also compacts columns to fit).
        final swipeSwitch = find.byKey(
          const ValueKey('switch-Row swiping (touch)'),
        );
        await tester.ensureVisible(swipeSwitch);
        await tester.tap(swipeSwitch);
        await tester.pumpAndSettle();

        final table = tester.widget<MzTable>(find.byType(MzTable));
        final controller = table.controller!;
        final first = shownItems<Employee>().first;
        final originalName = first.name;
        final key = '${first.id}';

        // Open an inline editor on row 0's Name cell and type a draft without
        // committing.
        await clickCell<Employee>(tester, first, 'Name');
        await press(tester, LogicalKeyboardKey.f2);
        await tester.pump();

        final editor = find.descendant(
          of: find.byType(MzCellTextEditor),
          matching: find.byType(EditableText),
        );
        expect(editor, findsOneWidget);
        await tester.enterText(editor, 'Unsaved Draft Name');
        await tester.pump();

        expect(controller.draft.cell, isNotNull);
        expect(controller.draft.cell!.rowKey, key);

        OutlinedButton button(String label) => tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, label),
        );
        expect(button('Commit all').onPressed, isNotNull);
        expect(button('Discard all').onPressed, isNotNull);

        // Trigger swipe Delete on row 0 while the inline editor draft is still
        // open (as when Delete fires before outside-tap commit or via action
        // callback).
        table.rowSwiping!.end.first.onPressed(0);
        await tester.pumpAndSettle();

        expect(shownItems<Employee>().any((e) => e.id == first.id), isFalse);
        expect(controller.draft.cell, isNull);
        expect(find.byType(MzCellTextEditor), findsNothing);
        expect(button('Commit all').onPressed, isNull);
        expect(button('Discard all').onPressed, isNull);
        expect(button('Undo').onPressed, isNotNull);

        // Undo must restore row 0's original value with no zombie editor.
        await tapButton(tester, 'Undo');
        await tester.pumpAndSettle();

        expect(shownEmployee(first.id).name, originalName);
        expect(controller.draft.cell, isNull);
        expect(find.byType(MzCellTextEditor), findsNothing);
        expect(button('Commit all').onPressed, isNull);
        expect(button('Discard all').onPressed, isNull);

        // Also test real touch swipe drag + tap Delete with an invalid draft
        // (empty Name) that refuses outside-tap auto-commit.
        final restored = shownEmployee(first.id);
        await clickCell<Employee>(tester, restored, 'Name');
        await press(tester, LogicalKeyboardKey.f2);
        await tester.pump();
        await tester.enterText(editor, '');
        await tester.pump();
        expect(controller.draft.cell?.rowKey, key);

        await tester.drag(rowOf<Employee>(restored), const Offset(-260, 0));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();

        expect(shownItems<Employee>().any((e) => e.id == first.id), isFalse);
        expect(controller.draft.cell, isNull);
        expect(find.byType(MzCellTextEditor), findsNothing);
        expect(button('Commit all').onPressed, isNull);
        expect(button('Discard all').onPressed, isNull);

        await tapButton(tester, 'Undo');
        await tester.pumpAndSettle();

        expect(shownEmployee(first.id).name, originalName);
        expect(controller.draft.cell, isNull);
        expect(find.byType(MzCellTextEditor), findsNothing);
        expect(button('Commit all').onPressed, isNull);
        expect(button('Discard all').onPressed, isNull);
        expect(tester.takeException(), isNull);

        await unmountPage(tester);
      },
    );
  });

  group('Pass-3 #4: PlaygroundPage clearing Level is a clean no-op', () {
    testWidgets(
      'Delete, Backspace, and Ctrl+X on Level leave value unchanged with '
      'isDirtyAt == false and Undo disabled',
      (tester) async {
        await pumpPage(tester, 'playground', rowCount: 10);
        final table = tester.widget<MzTable>(find.byType(MzTable));

        // Pick a non-Principal row so Role+Level is unmerged and Level is
        // directly selectable.
        final target = shownItems<Employee>().firstWhere(
          (e) => e.level != Level.principal,
        );
        final originalLevel = target.level;
        final rowKey = '${target.id}';

        OutlinedButton undoButton() => tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Undo'),
        );

        await clickCell<Employee>(tester, target, 'Level');
        await press(tester, LogicalKeyboardKey.delete);
        await tester.pump();

        expect(shownEmployee(target.id).level, originalLevel);
        expect(table.cellMarks!.isDirtyAt(rowKey, 'level'), isFalse);
        expect(undoButton().onPressed, isNull);

        await press(tester, LogicalKeyboardKey.backspace);
        await tester.pump();

        expect(shownEmployee(target.id).level, originalLevel);
        expect(table.cellMarks!.isDirtyAt(rowKey, 'level'), isFalse);
        expect(undoButton().onPressed, isNull);

        await press(tester, LogicalKeyboardKey.keyX, control: true);
        await tester.pump();

        expect(shownEmployee(target.id).level, originalLevel);
        expect(table.cellMarks!.isDirtyAt(rowKey, 'level'), isFalse);
        expect(undoButton().onPressed, isNull);
        expect(tester.takeException(), isNull);

        await unmountPage(tester);
      },
    );
  });
}
