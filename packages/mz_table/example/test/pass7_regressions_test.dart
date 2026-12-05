import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/shell/gallery_app.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

void main() {
  testWidgets(
    'fill-series reparenting across textScale and look while editing passes',
    (tester) async {
      final semantics = tester.ensureSemantics();

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final settings = GallerySettings()
        ..rowCount = 25
        ..textScale = 1.5;
      await tester.pumpWidget(
        GalleryApp(settings: settings, initialPageId: 'fill-series'),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Select seed rows'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select seed rows'));
      await tester.pumpAndSettle();

      final tableRect = tester.getRect(find.byType(MzTable));
      await tester.tapAt(tableRect.center);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(tableRect.center);
      await tester.pumpAndSettle();

      settings
        ..themeMode = ThemeMode.dark
        ..direction = TextDirection.rtl;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      settings
        ..textScale = 2.0
        ..density = MzTableDensity.comfortable
        ..look = GalleryLook.cupertino;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      settings.textScale = 1.0;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      settings
        ..themeMode = ThemeMode.light
        ..direction = TextDirection.ltr
        ..density = MzTableDensity.compact
        ..look = GalleryLook.material;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets('highlight-rules Add rule dialog does not overflow at 1.5x', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final settings = GallerySettings()
      ..rowCount = 25
      ..textScale = 1.5;
    await tester.pumpWidget(
      GalleryApp(settings: settings, initialPageId: 'highlight-rules'),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Add rule…'));
    await tester.tap(find.text('Add rule…'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('PageDown outside table on wide playground does not throw', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final settings = GallerySettings()..rowCount = 25;
    await tester.pumpWidget(
      GalleryApp(settings: settings, initialPageId: 'playground'),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('resizing across 1300px wide/narrow with modal open passes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final settings = GallerySettings()..rowCount = 12;
    await tester.pumpWidget(
      GalleryApp(settings: settings, initialPageId: 'highlight-rules'),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Add rule…'));
    await tester.tap(find.text('Add rule…'));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
