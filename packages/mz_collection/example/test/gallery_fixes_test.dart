// Gallery defects found by playtesting the web build, one test each.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/event_log.dart';
import 'package:mz_collection_example/shell/feature_catalog.dart';
import 'package:mz_collection_example/shell/gallery_app.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

void _useSize(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _drain(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('LabeledDropdown can choose a null value', (tester) async {
    Object? chosen = 'review';
    await tester.pumpWidget(
      _host(
        LabeledDropdown<String?>(
          label: 'scope',
          value: 'review',
          values: const [null, 'review'],
          describe: (s) => s ?? 'default',
          onChanged: (s) => chosen = s,
        ),
      ),
    );
    await tester.tap(find.text('review'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('default').last);
    await tester.pumpAndSettle();
    expect(chosen, isNull);
  });

  testWidgets('LabeledDropdown fits a narrow panel', (tester) async {
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 160,
          child: LabeledDropdown<int>(
            label: 'expression',
            value: 0,
            values: const [0],
            describe: (_) => '(department | tags) & ~role',
            onChanged: (_) {},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(LabeledDropdown<int>)).width, 160);
  });

  testWidgets('CRUD status follows the typed key', (tester) async {
    _useSize(tester, const Size(1600, 1100));
    await tester.pumpWidget(const GalleryApp(initialPage: 'crud'));
    await tester.pump();
    expect(
      find.textContaining('target present true', findRichText: true),
      findsOne,
    );
    await tester.enterText(find.widgetWithText(TextField, 'key'), 'nope');
    await tester.pump();
    expect(
      find.textContaining('target present false', findRichText: true),
      findsOne,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('nested group headers indent from the start in RTL', (
    tester,
  ) async {
    GroupHeaderRow<String> header(String id, int depth) => GroupHeaderRow(
      info: GroupInfo<String>(
        node: Node<String>(id: id, keyOf: (s) => s),
        depth: depth,
        itemCount: 0,
        totalCount: 0,
      ),
      onToggle: () {},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Material(
            child: Column(children: [header('outer', 0), header('inner', 1)]),
          ),
        ),
      ),
    );
    // Chevrons sit at the start (right in RTL); a nested one sits further in.
    final chevrons = find.byIcon(Icons.expand_more);
    final outer = tester.getTopRight(chevrons.first);
    final inner = tester.getTopRight(chevrons.last);
    expect(inner.dx, lessThan(outer.dx));
  });

  testWidgets('search highlights SearchFilter matches case-insensitively', (
    tester,
  ) async {
    _useSize(tester, const Size(1600, 1100));
    await tester.pumpWidget(const GalleryApp(initialPage: 'search'));
    await tester.pump();
    await tester.tap(find.text('fuzzy'));
    await tester.pump();
    await tester.tap(find.text('caseSensitive'));
    await tester.pump();
    await tester.tap(find.text('fuzzy'));
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextField, 'search query'),
      'eng',
    );
    await tester.pump();
    final highlighted = tester.widgetList<RichText>(find.byType(RichText)).any((
      text,
    ) {
      var found = false;
      text.text.visitChildren((span) {
        if (span is TextSpan &&
            span.style?.backgroundColor != null &&
            span.text?.toLowerCase() == 'eng') {
          found = true;
        }
        return !found;
      });
      return found;
    });
    expect(highlighted, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('node page survives detaching the selected node', (tester) async {
    _useSize(tester, const Size(1600, 1100));
    await tester.pumpWidget(const GalleryApp(initialPage: 'node'));
    await tester.pump();
    await tester.tap(find.text('detach'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('selected root', findRichText: true), findsOne);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('snapshot JSON goes under the lists on a narrow page', (
    tester,
  ) async {
    _useSize(tester, const Size(600, 1000));
    await tester.pumpWidget(const GalleryApp(initialPage: 'snapshots'));
    await tester.pump();
    await tester.tap(find.text('capture'));
    await tester.pump();
    final json = tester.getRect(find.byType(SelectableText));
    final restored = tester.getRect(
      find.textContaining('Restored ·', findRichText: true),
    );
    expect(json.top, greaterThan(restored.bottom));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await _drain(tester);
  });

  testWidgets('the navigation search keeps its text across the breakpoint', (
    tester,
  ) async {
    _useSize(tester, const Size(1600, 1100));
    await tester.pumpWidget(const GalleryApp(initialPage: 'crud'));
    await _drain(tester);
    await tester.enterText(find.byKey(const ValueKey('nav-filter')), 'link');
    await tester.pump();

    String fieldText() => tester
        .widget<EditableText>(
          find.descendant(
            of: find.byKey(const ValueKey('nav-filter')),
            matching: find.byType(EditableText),
          ),
        )
        .controller
        .text;

    // Narrow: the drawer's field shows the query that filters its list.
    _useSize(tester, const Size(700, 1100));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(fieldText(), 'link');
    expect(find.byKey(const ValueKey('nav-sorting')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('nav-filter')), '');
    await tester.pump();
    expect(find.byKey(const ValueKey('nav-sorting')), findsOneWidget);

    // Wide again: the cleared query shows the whole list and an empty field.
    _useSize(tester, const Size(1600, 1100));
    await tester.pumpAndSettle();
    expect(fieldText(), '');
    expect(find.byKey(const ValueKey('nav-sorting')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await _drain(tester);
  });

  testWidgets('Tab walks the navigation, then the page, then the log', (
    tester,
  ) async {
    _useSize(tester, const Size(1600, 1100));
    await tester.pumpWidget(const GalleryApp(initialPage: 'crud'));
    await _drain(tester);
    await tester.tap(find.byKey(const ValueKey('nav-filter')));
    await tester.pump();
    String? area() {
      final context = FocusManager.instance.primaryFocus?.context;
      if (context == null) return null;
      String? found;
      context.visitAncestorElements((element) {
        final key = element.widget.key;
        if (key is ValueKey<String> && key.value.startsWith('nav-')) {
          found = 'nav';
        } else if (element.widget is EventLogView) {
          found = 'log';
        } else if (element.widget is ProjectionList<Object?>) {
          found = 'data';
        } else if (key is ValueKey<String> && key.value.startsWith('page-')) {
          found ??= 'page';
        }
        return found == null || found == 'page';
      });
      return found;
    }

    final visited = <String>[];
    for (var i = 0; i < 80; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final now = area();
      if (now != null && (visited.isEmpty || visited.last != now)) {
        visited.add(now);
      }
      if (visited.contains('log')) break;
    }
    expect(visited.take(4), ['nav', 'page', 'data', 'log']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('row checkboxes and expand buttons have accessible names', (
    tester,
  ) async {
    _useSize(tester, const Size(1600, 1100));
    final semantics = tester.ensureSemantics();
    for (final (page, label) in const [
      ('selection', 'Select all in'),
      ('tree', 'Select Docs and its contents'),
    ]) {
      await tester.pumpWidget(GalleryApp(key: UniqueKey(), initialPage: page));
      await _drain(tester);
      expect(
        find.bySemanticsLabel(RegExp('^${RegExp.escape(label)}')),
        findsWidgets,
        reason: page,
      );
    }
    await tester.pumpWidget(const GalleryApp(initialPage: 'lazy-tree'));
    await _drain(tester);
    expect(find.byTooltip('Expand'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    await _drain(tester);
    semantics.dispose();
  });

  testWidgets('snapshot page: empty() keeps, an empty query resets', (
    tester,
  ) async {
    _useSize(tester, const Size(1600, 1100));
    await tester.pumpWidget(const GalleryApp(initialPage: 'snapshots'));
    await tester.pump();
    Finder restored(String text) =>
        find.textContaining('Restored · $text', findRichText: true);
    await tester.tap(find.text('department Sales'));
    await tester.pump();
    await tester.tap(find.text('capture'));
    await tester.pump();
    await tester.tap(find.text('restore → right'));
    await tester.pump();
    expect(restored('6 visible'), findsOne);
    await tester.tap(find.text('restore empty()'));
    await tester.pump();
    expect(restored('6 visible'), findsOne);
    expect(
      find.textContaining('nothing changed', findRichText: true),
      findsOne,
    );
    await tester.tap(find.text("restore fromQueryString('')"));
    await tester.pump();
    expect(restored('30 visible'), findsOne);
    await tester.pumpWidget(const SizedBox.shrink());
    await _drain(tester);
  });

  for (final (device, size) in const [
    ('phone', Size(360, 800)),
    ('laptop', Size(1280, 800)),
  ]) {
    for (final entry in featureCatalog) {
      testWidgets('${entry.id} lays out on a $device with text scale 2', (
        tester,
      ) async {
        _useSize(tester, size);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(GalleryApp(initialPage: entry.id));
        await _drain(tester);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await _drain(tester);
      });
    }
  }
}
