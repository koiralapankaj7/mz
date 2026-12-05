import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/shell/catalog.dart';
import 'package:mz_table_example/shell/gallery_app.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';
import 'package:mz_table_example/shell/source_code.dart';

/// The 2.0 table's state (the stateless MzTable keeps it in its sliver
/// table).
final _tableState = find.descendant(
  of: find.byWidgetPredicate((w) => w is MzTable),
  matching: find.byWidgetPredicate((w) => w is MzSliverTable),
);

/// The controller of the quick start page's (rebuilt) table.
MzTableController? _controllerOf(WidgetTester tester) =>
    tester.widget<MzTable>(find.byType(MzTable)).controller;

Future<void> _pump(WidgetTester tester, String page) async {
  tester.view
    ..physicalSize = const Size(1600, 1000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final settings = GallerySettings(rowCount: 20);
  addTearDown(settings.dispose);
  await tester.pumpWidget(GalleryApp(settings: settings, initialPageId: page));
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  group('page sources', () {
    test('every page names the file that defines it', () {
      for (final entry in galleryEntries) {
        final file = File(entry.source);
        expect(file.existsSync(), isTrue, reason: entry.id);
        expect(
          file.readAsStringSync(),
          contains('GalleryPage('),
          reason: '${entry.id}: ${entry.source}',
        );
      }
    });

    test('every example folder a page can import is a bundled asset', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final folders = [
        'lib/data',
        for (final dir in Directory(
          'lib/pages',
        ).listSync(recursive: true).whereType<Directory>())
          dir.path,
      ];
      for (final folder in folders) {
        expect(pubspec, contains('    - $folder/\n'), reason: folder);
      }
    });

    test('foldControls drops the option panel and keeps the table', () {
      const page = r'''
GalleryPage(
  title: 'T',
  table: MzTable(rows: [1, 2]),
  controls: [
    SwitchControl(label: 'a (${x ? ')' : ']'})', value: true),
    // a ] in a comment
    Text(r'raw \\'),
  ],
  below: const Text('end'),
)''';
      final folded = foldControls(page);
      expect(folded, contains('table: MzTable(rows: [1, 2]),'));
      expect(folded, contains("controls: const [/* the demo's options"));
      expect(folded, contains("below: const Text('end'),"));
      expect(folded, isNot(contains('SwitchControl')));
    });

    test('foldControls leaves a page without controls unchanged', () {
      const page = "GalleryPage(title: 'T', table: const SizedBox())";
      expect(foldControls(page), page);
    });

    test('localImports skips the shell', () {
      const source = '''
import 'package:material_ui/material_ui.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
''';
      expect(localImports(source), [
        'lib/data/employee.dart',
        'lib/pages/showcase/showcase_widgets.dart',
      ]);
    });
  });

  testWidgets('the code button shows the page and the files it uses', (
    tester,
  ) async {
    await _pump(tester, 'quick-start');
    await tester.tap(find.byKey(const ValueKey('gallery-source')));
    // Asset loading and highlighting run outside the fake clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('source-tab-Table code')), findsOne);
    expect(find.byKey(const ValueKey('source-tab-Full file')), findsOne);
    expect(find.byKey(const ValueKey('source-tab-employee.dart')), findsOne);
    final code = tester.widget<SelectableText>(
      find.byKey(const ValueKey('source-code')),
    );
    final text = code.textSpan!.toPlainText();
    expect(text, contains('MzTable('));
    expect(text, isNot(contains("label: 'Footer totals'")));

    await tester.tap(find.byKey(const ValueKey('source-tab-Full file')));
    await tester.pumpAndSettle();
    final full = tester
        .widget<SelectableText>(find.byKey(const ValueKey('source-code')))
        .textSpan!
        .toPlainText();
    expect(full, contains("label: 'Footer totals'"));

    await tester.tap(find.byKey(const ValueKey('source-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('source-code')), findsNothing);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('full screen hides the chrome and keeps the table state', (
    tester,
  ) async {
    await _pump(tester, 'quick-start');
    final controller = _controllerOf(tester);
    final table = tester.state(_tableState);
    expect(find.byType(AppBar), findsOne);
    expect(find.byKey(const ValueKey('gallery-search')), findsOne);

    await tester.tap(find.byKey(const ValueKey('gallery-fullscreen')));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(find.byKey(const ValueKey('gallery-search')), findsNothing);
    expect(find.byKey(const ValueKey('gallery-controls')), findsNothing);
    // Same table, not a rebuilt one.
    expect(tester.state(_tableState), same(table));
    expect(_controllerOf(tester), same(controller));

    await tester.tap(find.byKey(const ValueKey('gallery-fullscreen-controls')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('gallery-controls')), findsOne);

    // Esc leaves full screen.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOne);
    expect(find.byKey(const ValueKey('gallery-search')), findsOne);
    expect(tester.state(_tableState), same(table));
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });
}
