import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

import 'pages/page_test_utils.dart';

Future<void> _openOptions(WidgetTester tester) async {
  final options = find.text('Options');
  if (options.evaluate().isEmpty) return;
  await tester.ensureVisible(options.first);
  await tester.tap(options.first);
  await tester.pumpAndSettle();
}

Future<void> _toggleSwitch(WidgetTester tester, String label) async {
  final sw = find.byKey(ValueKey('switch-$label'));
  await tester.ensureVisible(sw.first);
  await tester.tap(sw.first);
  await tester.pumpAndSettle();
}

void main() {
  group('Pass-4 #1: scroll-areas disables action buttons when area is uncapped '
      'or disabled and never throws', () {
    testWidgets('toggling off Cap the width and trailing scroll area disables '
        'Start / +100 px / End buttons and tapping them never throws', (
      tester,
    ) async {
      await pumpPage(tester, 'scroll-areas');
      await tester.pumpAndSettle();

      OutlinedButton leadingStart() => tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Start').first,
      );
      OutlinedButton leadingNudge() => tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '+100 px'),
      );
      OutlinedButton leadingEnd() => tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'End').first,
      );
      OutlinedButton trailingStart() => tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Start').last,
      );
      OutlinedButton trailingEnd() => tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'End').last,
      );

      // Initially both scroll areas are capped and attached.
      expect(leadingStart().onPressed, isNotNull);
      expect(leadingNudge().onPressed, isNotNull);
      expect(leadingEnd().onPressed, isNotNull);
      expect(trailingStart().onPressed, isNotNull);
      expect(trailingEnd().onPressed, isNotNull);

      // Toggle OFF leading "Cap the width".
      final leadingCapSwitch = find
          .byKey(const ValueKey('switch-Cap the width'))
          .first;
      await tester.ensureVisible(leadingCapSwitch);
      await tester.tap(leadingCapSwitch);
      await tester.pumpAndSettle();

      expect(leadingStart().onPressed, isNull);
      expect(leadingNudge().onPressed, isNull);
      expect(leadingEnd().onPressed, isNull);
      expect(trailingStart().onPressed, isNotNull);
      expect(trailingEnd().onPressed, isNotNull);

      // Tapping disabled leading buttons must never throw.
      for (final finder in [
        find.widgetWithText(OutlinedButton, 'Start').first,
        find.widgetWithText(OutlinedButton, '+100 px'),
        find.widgetWithText(OutlinedButton, 'End').first,
      ]) {
        await tester.ensureVisible(finder);
        await tester.tap(finder, warnIfMissed: false);
        await tester.pump();
      }
      expect(tester.takeException(), isNull);

      // Toggle OFF trailing scroll area.
      final trailingAreaSwitch = find.byKey(
        const ValueKey(
          'switch-Salary, Active, Remote in a trailing scroll area',
        ),
      );
      await tester.ensureVisible(trailingAreaSwitch);
      await tester.tap(trailingAreaSwitch);
      await tester.pumpAndSettle();

      expect(trailingStart().onPressed, isNull);
      expect(trailingEnd().onPressed, isNull);

      for (final finder in [
        find.widgetWithText(OutlinedButton, 'Start').last,
        find.widgetWithText(OutlinedButton, 'End').last,
      ]) {
        await tester.ensureVisible(finder);
        await tester.tap(finder, warnIfMissed: false);
        await tester.pump();
      }
      expect(tester.takeException(), isNull);

      // Turn trailing scroll area back ON, then toggle OFF trailing
      // "Cap the width".
      await tester.ensureVisible(trailingAreaSwitch);
      await tester.tap(trailingAreaSwitch);
      await tester.pumpAndSettle();
      expect(trailingStart().onPressed, isNotNull);
      expect(trailingEnd().onPressed, isNotNull);

      final trailingCapSwitch = find
          .byKey(const ValueKey('switch-Cap the width'))
          .last;
      await tester.ensureVisible(trailingCapSwitch);
      await tester.tap(trailingCapSwitch);
      await tester.pumpAndSettle();

      expect(trailingStart().onPressed, isNull);
      expect(trailingEnd().onPressed, isNull);
      await tester.tap(
        find.widgetWithText(OutlinedButton, 'End').last,
        warnIfMissed: false,
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Re-enabling both caps restores enabled buttons that scroll cleanly.
      await tester.ensureVisible(leadingCapSwitch);
      await tester.tap(leadingCapSwitch);
      await tester.pumpAndSettle();
      await tester.ensureVisible(trailingCapSwitch);
      await tester.tap(trailingCapSwitch);
      await tester.pumpAndSettle();

      expect(leadingStart().onPressed, isNotNull);
      expect(leadingNudge().onPressed, isNotNull);
      expect(leadingEnd().onPressed, isNotNull);
      expect(trailingStart().onPressed, isNotNull);
      expect(trailingEnd().onPressed, isNotNull);

      await tester.ensureVisible(
        find.widgetWithText(OutlinedButton, '+100 px'),
      );
      await tester.tap(find.widgetWithText(OutlinedButton, '+100 px'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await unmountPage(tester);
    });
  });

  group(
    'Pass-4 #2: PlaygroundPage Open column panel disabled in Cupertino look',
    () {
      testWidgets(
        'Open column panel is disabled when showSideSheet slot is absent '
        '(Cupertino look) and enabled in Material look',
        (tester) async {
          final settings = await pumpPage(tester, 'playground', rowCount: 10);

          OutlinedButton panelButton() => tester.widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Open column panel'),
          );

          // Material look supplies MzTableSlots.showSideSheet.
          expect(panelButton().onPressed, isNotNull);

          // Cupertino look has no side-sheet slot: button must be disabled.
          settings.look = GalleryLook.cupertino;
          await tester.pumpAndSettle();
          expect(panelButton().onPressed, isNull);

          await tester.ensureVisible(
            find.widgetWithText(OutlinedButton, 'Open column panel'),
          );
          await tester.tap(
            find.widgetWithText(OutlinedButton, 'Open column panel'),
            warnIfMissed: false,
          );
          await tester.pumpAndSettle();
          expect(find.byType(MzColumnPanel), findsNothing);
          expect(tester.takeException(), isNull);

          // Switching back to Material re-enables and opens the column panel.
          settings.look = GalleryLook.material;
          await tester.pumpAndSettle();
          expect(panelButton().onPressed, isNotNull);

          await tapButton(tester, 'Open column panel');
          await tester.pumpAndSettle();
          expect(find.byType(MzColumnPanel), findsOneWidget);
          expect(tester.takeException(), isNull);

          await unmountPage(tester);
        },
      );
    },
  );

  group(
    'Pass-4 #3: advanced-log _TabletGroupLabel overflow at narrow widths',
    () {
      for (final (label, themeMode, direction) in const [
        ('Light+LTR', ThemeMode.light, TextDirection.ltr),
        ('Dark+RTL', ThemeMode.dark, TextDirection.rtl),
      ]) {
        testWidgets(
          'advanced-log Tablet layout (gutter) has 0 overflows on Phone '
          '390x844 @ 2.0x ($label)',
          (tester) async {
            final settings = await pumpPage(
              tester,
              'advanced-log',
              size: const Size(390, 844),
            );
            settings
              ..themeMode = themeMode
              ..direction = direction
              ..textScale = 2.0;
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            await _openOptions(tester);
            await _toggleSwitch(tester, 'Tablet layout (gutter)');
            await _openOptions(tester);

            await tester.ensureVisible(anyTable);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            final expandIcons = find.descendant(
              of: anyTable,
              matching: find.byIcon(Icons.expand_more),
            );
            expect(expandIcons, findsWidgets);

            await unmountPage(tester);
          },
        );

        testWidgets(
          'advanced-log Tablet layout (gutter) + Freeze ID only has 0 '
          'overflows on Tablet 768x1024 @ 2.0x ($label)',
          (tester) async {
            final settings = await pumpPage(
              tester,
              'advanced-log',
              size: const Size(768, 1024),
            );
            settings
              ..themeMode = themeMode
              ..direction = direction
              ..textScale = 2.0;
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            await _openOptions(tester);
            await _toggleSwitch(tester, 'Tablet layout (gutter)');
            await tapButton(tester, 'Freeze ID only');
            await tester.pumpAndSettle();
            await _openOptions(tester);

            await tester.ensureVisible(anyTable);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            final expandIcons = find.descendant(
              of: anyTable,
              matching: find.byIcon(Icons.expand_more),
            );
            expect(expandIcons, findsWidgets);

            await unmountPage(tester);
          },
        );
      }
    },
  );

  group('Pass-4 #4: requisitions _groupRow & _PoHeader overflow on Phone '
      '@ 2.0x', () {
    for (final (label, themeMode, direction) in const [
      ('Light+LTR', ThemeMode.light, TextDirection.ltr),
      ('Dark+RTL', ThemeMode.dark, TextDirection.rtl),
    ]) {
      testWidgets(
        'requisitions with Checkbox on PO rows and PO totals enabled has 0 '
        'overflows and unobstructed Link Blanket on Phone 390x844 @ 2.0x '
        '($label)',
        (tester) async {
          final settings = await pumpPage(
            tester,
            'requisitions',
            size: const Size(390, 844),
          );
          settings
            ..themeMode = themeMode
            ..direction = direction
            ..textScale = 2.0;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await _openOptions(tester);
          await _toggleSwitch(tester, 'Checkbox on PO rows');
          await _toggleSwitch(tester, 'PO totals');
          await _openOptions(tester);

          await tester.ensureVisible(anyTable);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final linkButton = find
              .widgetWithText(TextButton, 'Link Blanket')
              .first;
          expect(linkButton, findsOneWidget);
          await tester.ensureVisible(linkButton);
          await tester.pumpAndSettle();

          final linkRect = tester.getRect(linkButton);
          expect(linkRect.left, greaterThanOrEqualTo(-0.5));
          expect(linkRect.right, lessThanOrEqualTo(390.5));
          expect(linkRect.width, greaterThan(0));
          expect(linkRect.height, greaterThan(0));

          // Verify PO total text (formatted via showcaseMoney, e.g. 12,345.00)
          // renders and does not overlap Link Blanket.
          final moneyPattern = RegExp(r'^\d[\d,]*\.\d{2}$');
          final totalFinder = find.descendant(
            of: anyTable,
            matching: find.byWidgetPredicate(
              (w) => w is Text && moneyPattern.hasMatch(w.data ?? ''),
            ),
          );
          expect(totalFinder, findsWidgets);
          for (final element in totalFinder.evaluate()) {
            final totalRect = tester.getRect(find.byWidget(element.widget));
            if (totalRect.overlaps(linkRect)) {
              fail('PO total ($totalRect) overlaps Link Blanket ($linkRect)');
            }
          }

          // Link Blanket must be tappable and toggle to Unlink Blanket.
          await tester.tap(linkButton);
          await tester.pumpAndSettle();
          expect(
            find.widgetWithText(TextButton, 'Unlink Blanket'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          await unmountPage(tester);
        },
      );
    }
  });
}
