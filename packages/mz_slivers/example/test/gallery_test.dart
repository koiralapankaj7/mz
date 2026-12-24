import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_sliver_example/shell/gallery_app.dart';
import 'package:mz_sliver_example/shell/gallery_catalog.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

import 'support/gallery_harness.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
}

/// Real glyph widths for layout checks: the default test font draws every
/// glyph 1em wide.
Future<void> _loadRoboto() => (FontLoader(
  'Roboto',
)..addFont(rootBundle.load('assets/Roboto-Regular.ttf'))).load();

/// Keys of the switches and chips in the open page's control panel.
List<Key> _controlKeys(WidgetTester tester) => [
  for (final element
      in find
          .descendant(
            of: find.byKey(const ValueKey('control-panel')),
            matching: find.byWidgetPredicate((w) {
              final key = w.key;
              return key is ValueKey<String> &&
                  (key.value.startsWith('switch:') ||
                      key.value.startsWith('choice:'));
            }),
          )
          .evaluate())
    element.widget.key!,
];

void main() {
  test('page ids are unique', () {
    final ids = galleryPages.map((p) => p.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
  });

  testWidgets('the shell opens every page from the navigation list', (
    tester,
  ) async {
    setView(tester, wideView);
    final settings = GallerySettings(sampleCount: 20, stressCount: 500);
    addTearDown(settings.dispose);
    await tester.pumpWidget(GalleryApp(settings: settings));
    await tester.pump();
    for (final page in galleryPages) {
      final entry = find.byKey(ValueKey('nav:${page.id}'));
      await tester.ensureVisible(entry);
      await tester.pump();
      await tester.tap(entry);
      await _settle(tester);
      expect(
        find.byKey(ValueKey('page:${page.id}')),
        findsOneWidget,
        reason: page.id,
      );
      expect(find.byType(MzSliver), findsWidgets, reason: page.id);
      expect(tester.takeException(), isNull, reason: page.id);
    }
  });

  for (final page in galleryPages) {
    testWidgets('${page.id}: every switch and chip works on small data', (
      tester,
    ) async {
      await pumpPage(tester, page.id, sampleCount: 20, stressCount: 500);
      await _settle(tester);
      expect(tester.takeException(), isNull);
      for (final key in _controlKeys(tester)) {
        final control = find.byKey(key);
        if (control.evaluate().isEmpty) continue; // hidden by an earlier one
        await tester.ensureVisible(control);
        await tester.pump();
        await tester.tap(control, warnIfMissed: false);
        await _settle(tester);
        expect(tester.takeException(), isNull, reason: '$key');
      }
      // Scroll the demo through its content.
      final scrollable = find.descendant(
        of: demoArea,
        matching: find.byType(Scrollable),
      );
      if (scrollable.evaluate().isNotEmpty) {
        await tester.drag(scrollable.first, const Offset(0, -3000));
        await _settle(tester);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('pages open with an empty data set', (tester) async {
    for (final page in galleryPages) {
      if (page.id == 'pinned-lab') continue;
      await pumpPage(tester, page.id, sampleCount: 0, stressCount: 0);
      await _settle(tester);
      expect(tester.takeException(), isNull, reason: page.id);
    }
  });

  testWidgets('search narrows the navigation list', (tester) async {
    await pumpPage(tester, 'list', sampleCount: 20);
    await tester.enterText(
      find.byKey(const ValueKey('nav-search')),
      'allowDropInto',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('nav:tree')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav:list')), findsNothing);
  });

  testWidgets('global toggles: dark, RTL, text scale and sample size', (
    tester,
  ) async {
    final settings = await pumpPage(tester, 'pinned-headers', sampleCount: 20);
    await tester.tap(find.byKey(const ValueKey('toolbar:theme')));
    await _settle(tester);
    expect(settings.themeMode, ThemeMode.dark);
    expect(Theme.of(tester.element(demoArea)).brightness, Brightness.dark);
    await tester.tap(find.byKey(const ValueKey('toolbar:direction')));
    await _settle(tester);
    expect(Directionality.of(tester.element(demoArea)), TextDirection.rtl);
    await tester.tap(find.byKey(const ValueKey('toolbar:scale')));
    await _settle(tester);
    await tester.tap(find.text('2.0x text').last);
    await _settle(tester);
    expect(MediaQuery.textScalerOf(tester.element(demoArea)).scale(10), 20);
    await tester.tap(find.byKey(const ValueKey('toolbar:count')));
    await _settle(tester);
    await tester.tap(find.text('200 rows').last);
    await _settle(tester);
    expect(settings.sampleCount, 200);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching theme animates without exceptions', (tester) async {
    final settings = await pumpPage(tester, 'list', sampleCount: 20);
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      await tester.tap(find.byKey(const ValueKey('toolbar:theme')));
      for (var f = 0; f < 30; f++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull, reason: '$mode frame $f');
      }
      expect(settings.themeMode, mode);
    }
  });

  testWidgets('narrow windows push pages from the list', (tester) async {
    setView(tester, const Size(500, 900));
    final settings = GallerySettings(sampleCount: 20, stressCount: 500);
    addTearDown(settings.dispose);
    await tester.pumpWidget(GalleryApp(settings: settings));
    await tester.tap(find.byKey(const ValueKey('nav:grid')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('page:grid')), findsOneWidget);
    await tester.tap(find.text('Controls'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('control-panel')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo app bars in pushed pages show no back button', (
    tester,
  ) async {
    setView(tester, const Size(500, 900));
    final settings = GallerySettings(sampleCount: 20, stressCount: 500);
    addTearDown(settings.dispose);
    await tester.pumpWidget(GalleryApp(settings: settings));
    for (final id in ['list', 'sibling-slivers', 'pinned-lab']) {
      final entry = find.byKey(ValueKey('nav:$id'));
      await tester.scrollUntilVisible(
        entry,
        200,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('nav-list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(entry);
      await tester.pump();
      await tester.tap(entry);
      await _settle(tester);
      // The lab has its own app bar under the gallery's.
      if (id != 'pinned-lab') {
        expect(inDemo(find.byType(SliverAppBar)), findsOneWidget, reason: id);
      }
      expect(find.byType(BackButton), findsOneWidget, reason: id);
      await tester.tap(find.byType(BackButton));
      await _settle(tester);
    }
  });

  group('real glyph widths:', () {
    // Not in a test: the app hears of a new font after the test's last frame.
    setUpAll(_loadRoboto);

    testWidgets('2x text: chip and heavy row labels show in full', (
      tester,
    ) async {
      setView(tester, wideView);
      final settings = GallerySettings(
        sampleCount: 20,
        stressCount: 500,
        textScale: 2,
      );
      addTearDown(settings.dispose);
      await tester.pumpWidget(GalleryApp(settings: settings));
      await tester.pump();
      final clipped = <String>[];
      void check(String page, Finder labels) {
        for (final element in labels.evaluate()) {
          final paragraph = element.renderObject! as RenderParagraph;
          final full = paragraph.getMaxIntrinsicWidth(double.infinity);
          if (full > paragraph.size.width + 0.5) {
            clipped.add('$page: "${paragraph.text.toPlainText()}"');
          }
        }
      }

      for (final page in galleryPages) {
        final entry = find.byKey(ValueKey('nav:${page.id}'));
        await tester.ensureVisible(entry);
        await tester.pump();
        await tester.tap(entry);
        await _settle(tester);
        check(
          page.id,
          find.descendant(
            of: find.byType(ChoiceChip),
            matching: find.byType(RichText),
          ),
        );
        if (page.id == 'heavy-rows') {
          check(page.id, find.textContaining(RegExp(r'^Row \d+$')));
        }
        if (const {'large-data', 'focus'}.contains(page.id)) {
          // Fixed-width id and amount columns must grow with the text.
          check(page.id, find.textContaining(RegExp(r'^[#$]\d')));
          for (final element
              in find
                  .byWidgetPredicate(
                    (w) =>
                        w is Text && RegExp(r'^[#$]\d').hasMatch(w.data ?? ''),
                  )
                  .evaluate()) {
            final box = element.renderObject! as RenderBox;
            if (box.getMaxIntrinsicWidth(double.infinity) >
                box.size.width + 0.5) {
              clipped.add('${page.id}: "${(element.widget as Text).data}"');
            }
          }
        }
      }
      expect(clipped, isEmpty);
    });

    for (final (size, mode) in const [
      (Size(360, 640), ThemeMode.dark),
      (wideView, ThemeMode.light),
    ]) {
      testWidgets('$mode at $size: every tappable node has a label', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        setView(tester, size);
        final settings = GallerySettings(
          sampleCount: 20,
          stressCount: 200,
          themeMode: mode,
        );
        addTearDown(settings.dispose);
        final unlabeled = <String>[];
        for (final page in galleryPages) {
          await tester.pumpWidget(
            GalleryApp(
              key: UniqueKey(),
              settings: settings,
              initialPageId: page.id,
            ),
          );
          await _settle(tester);
          if (size.width < 900) {
            final entry = find.byKey(ValueKey('nav:${page.id}'));
            await tester.scrollUntilVisible(
              entry,
              200,
              scrollable: find.descendant(
                of: find.byKey(const ValueKey('nav-list')),
                matching: find.byType(Scrollable),
              ),
            );
            await tester.tap(entry, warnIfMissed: false);
            await _settle(tester);
          }
          final result = await labeledTapTargetGuideline.evaluate(tester);
          if (!result.passed) unlabeled.add('${page.id}: ${result.reason}');
        }
        expect(unlabeled, isEmpty);
        semantics.dispose();
      });
    }

    for (final (size, scale) in const [
      (Size(360, 640), 1.0),
      (Size(360, 640), 2.0),
      (Size(768, 1024), 2.0),
      (Size(1280, 560), 2.0),
    ]) {
      testWidgets('${scale}x text at $size: pages fit and keep their demo', (
        tester,
      ) async {
        setView(tester, size);
        final settings = GallerySettings(
          sampleCount: 20,
          stressCount: 500,
          textScale: scale,
        );
        addTearDown(settings.dispose);
        for (final page in galleryPages) {
          await tester.pumpWidget(
            GalleryApp(
              key: UniqueKey(),
              settings: settings,
              initialPageId: page.id,
            ),
          );
          await _settle(tester);
          if (size.width < 900) {
            // Narrow windows push the page from the navigation list.
            final entry = find.byKey(ValueKey('nav:${page.id}'));
            await tester.scrollUntilVisible(
              entry,
              200,
              scrollable: find.descendant(
                of: find.byKey(const ValueKey('nav-list')),
                matching: find.byType(Scrollable),
              ),
            );
            await tester.ensureVisible(entry);
            await tester.pump();
            await tester.tap(entry);
            await _settle(tester);
          }
          expect(tester.takeException(), isNull, reason: page.id);
          // The pinned lab lays out its own screen.
          if (page.id != 'pinned-lab') {
            expect(
              tester.getSize(demoArea).height,
              greaterThan(size.height / 4),
              reason: page.id,
            );
          }
        }
      });
    }
  });
}
