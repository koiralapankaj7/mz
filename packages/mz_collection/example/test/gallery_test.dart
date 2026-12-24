import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_collection_example/pagination/pages/pagination_pages.dart';
import 'package:mz_collection_example/shell/feature_catalog.dart';
import 'package:mz_collection_example/shell/gallery_app.dart';

/// Lets fake-server latency and sliced rebuilds run their course without
/// waiting for indeterminate progress indicators to settle.
Future<void> _drain(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

void _useDesktopSize(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(1600, 1100)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Error lines in the visible event log.
final Finder _errorLines = find.textContaining('ERR ', findRichText: true);

void main() {
  test('every catalog page has a unique id and a smoke action', () {
    final ids = featureCatalog.map((entry) => entry.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
    final engineIds = {for (final page in paginationPages) page.id};
    final withoutSmoke = featureCatalog
        .where((e) => e.smokeAction?.isNotEmpty != true)
        .map((e) => e.id);
    expect(withoutSmoke.toSet(), engineIds);
  });

  for (final entry in featureCatalog) {
    final smokeAction = entry.smokeAction;
    if (smokeAction == null) continue;
    testWidgets('${entry.title}: opens and "$smokeAction" runs', (
      tester,
    ) async {
      _useDesktopSize(tester);
      await tester.pumpWidget(GalleryApp(initialPage: entry.id));
      await _drain(tester);
      expect(find.text('mz_collection · ${entry.title}'), findsOneWidget);

      final action = find.text(smokeAction).first;
      await tester.ensureVisible(action);
      await tester.pump();
      await tester.tap(action);
      await _drain(tester);

      expect(tester.takeException(), isNull);
      expect(find.textContaining('ACT ', findRichText: true), findsWidgets);
      expect(_errorLines, findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await _drain(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('navigation search, page switch and theme toggle', (
    tester,
  ) async {
    _useDesktopSize(tester);
    await tester.pumpWidget(const GalleryApp());
    await tester.pump();
    expect(find.text('mz_collection · Playground'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('nav-filter')), 'fuzzy');
    await tester.pump();
    expect(find.byKey(const ValueKey('nav-crud')), findsNothing);
    expect(find.byKey(const ValueKey('nav-search')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-search')));
    await tester.pump();
    expect(find.text('mz_collection · Search & fuzzy search'), findsOneWidget);

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.light);
    await tester.tap(find.byKey(const ValueKey('theme-toggle')));
    await tester.pump();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('narrow layout opens pages from the drawer', (tester) async {
    tester.view
      ..physicalSize = const Size(600, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const GalleryApp());
    await tester.pump();
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('nav-filter')), 'link');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('nav-links')));
    await tester.pumpAndSettle();
    expect(find.text('mz_collection · Links'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('CRUD add and pagination load change the data', (tester) async {
    _useDesktopSize(tester);
    await tester.pumpWidget(const GalleryApp(initialPage: 'crud'));
    await tester.pump();
    expect(find.textContaining('sourceItems 12', findRichText: true), findsOne);
    await tester.tap(find.text('add').first);
    await tester.pump();
    expect(find.textContaining('sourceItems 13', findRichText: true), findsOne);

    await tester.pumpWidget(
      GalleryApp(key: UniqueKey(), initialPage: 'pagination'),
    );
    await tester.pump();
    await tester.tap(find.text('load trailing'));
    await _drain(tester);
    expect(find.textContaining('items 10', findRichText: true), findsOne);
    await tester.tap(find.text('load leading'));
    await _drain(tester);
    expect(find.textContaining('items 20', findRichText: true), findsOne);
    expect(find.textContaining('e0090 / e0109', findRichText: true), findsOne);
    await tester.pumpWidget(const SizedBox.shrink());
    await _drain(tester);
  });
}
