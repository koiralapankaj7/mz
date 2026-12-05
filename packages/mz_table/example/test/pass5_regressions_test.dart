import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table_example/shell/gallery_app.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

void main() {
  testWidgets(
    'detail-rows EmployeeDetailPanel does not overflow on Phone 390x844',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final settings = GallerySettings()..rowCount = 12;
      await tester.pumpWidget(
        GalleryApp(settings: settings, initialPageId: 'detail-rows'),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Options'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('expand first 3'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('expand first 3'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'toggling theme/direction while column panel is open does not throw',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final settings = GallerySettings()..rowCount = 12;
      await tester.pumpWidget(
        GalleryApp(settings: settings, initialPageId: 'playground'),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Open column panel'));
      await tester.tap(find.text('Open column panel'));
      await tester.pumpAndSettle();

      settings.themeMode = ThemeMode.dark;
      await tester.pumpAndSettle();
      settings.direction = TextDirection.rtl;
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'column-panel Open side sheet is disabled when Cupertino omits side sheet',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final settings = GallerySettings()
        ..rowCount = 12
        ..look = GalleryLook.cupertino;
      await tester.pumpWidget(
        GalleryApp(settings: settings, initialPageId: 'column-panel'),
      );
      await tester.pumpAndSettle();

      final btn = tester.widget<OutlinedButton>(
        find.ancestor(
          of: find.text('Open side sheet'),
          matching: find.byType(OutlinedButton),
        ),
      );
      expect(btn.onPressed, isNull);
    },
  );
}
