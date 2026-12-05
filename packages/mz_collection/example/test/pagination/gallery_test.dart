import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_collection_example/pagination/pages/pagination_pages.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/demo_layout.dart';
import 'package:mz_collection_example/pagination/shell/event_log.dart';
import 'package:mz_collection_example/shell/gallery_app.dart';

void main() {
  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.platformDispatcher.views.first
      ..physicalSize = const Size(1600, 1000)
      ..devicePixelRatio = 1;
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.first
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });

  Future<void> pumpGallery(WidgetTester tester) async {
    await tester.pumpWidget(GalleryApp(initialPage: paginationPages.first.id));
    await tester.pump();
  }

  Future<void> openPage(WidgetTester tester, String id) async {
    final entry = find.byKey(ValueKey('nav-$id'));
    await tester.scrollUntilVisible(
      entry,
      120,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('nav-list')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(entry);
    await tester.pump();
    await tester.tap(entry);
    await tester.pump();
  }

  Future<void> tearDownGallery(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    // Let fake-server latency timers of unmounted pages run out.
    await tester.pump(const Duration(seconds: 10));
    expect(tester.takeException(), isNull);
  }

  test('page ids are unique', () {
    final ids = paginationPages.map((page) => page.id).toList();
    expect(ids.toSet().length, ids.length);
  });

  testWidgets('DemoLayout keeps the demo out of a lazy list when narrow', (
    tester,
  ) async {
    // The demo and log move between layouts by GlobalKey. Moved out of a
    // lazy ListView's sliver, they left stale nodes in the web engine's
    // semantics map ("Semantics node map was inconsistent after update").
    final log = EventLog();
    addTearDown(log.dispose);
    final view = tester.view..devicePixelRatio = 1;
    addTearDown(view.reset);
    Future<void> pumpAt(double width) async {
      view.physicalSize = Size(width, 900);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DemoLayout(
              demo: const TextField(key: ValueKey('demo')),
              controls: const [Text('controls')],
              log: log,
            ),
          ),
        ),
      );
    }

    await pumpAt(400);
    await tester.enterText(find.byKey(const ValueKey('demo')), 'kept');
    for (final finder in [
      find.byKey(const ValueKey('demo')),
      find.byType(EventLogView),
    ]) {
      expect(
        find.ancestor(of: finder, matching: find.byType(SliverList)),
        findsNothing,
      );
    }
    expect(find.byType(EventLogView), findsOneWidget);
    await pumpAt(1400);
    expect(find.text('kept'), findsOneWidget);
  });

  testWidgets('every page opens, settles and closes without exceptions', (
    tester,
  ) async {
    await pumpGallery(tester);
    for (final page in paginationPages) {
      await openPage(tester, page.id);
      expect(find.byKey(ValueKey('page-${page.id}')), findsOneWidget);
      // Run the page's initial requests to completion.
      await tester.pump(const Duration(seconds: 4));
      expect(tester.takeException(), isNull, reason: page.id);
    }
    await tearDownGallery(tester);
  });

  testWidgets('sliders and progress indicators are labelled for readers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpGallery(tester);
    for (final page in paginationPages) {
      await openPage(tester, page.id);
      // Mid-request, so the loading indicators are on screen.
      await tester.pump(const Duration(milliseconds: 100));
      for (final element in find.byType(LabeledSlider).evaluate()) {
        final slider = element.widget as LabeledSlider;
        final node = tester
            .getSemantics(
              find.descendant(
                of: find.byWidget(slider),
                matching: find.byType(Slider),
              ),
            )
            .getSemanticsData();
        expect(
          node.label,
          contains(slider.label),
          reason: '${page.id}: slider "${slider.label}"',
        );
        expect(
          node.value,
          slider.format?.call(slider.value) ?? slider.value.toStringAsFixed(0),
          reason: '${page.id}: slider "${slider.label}" value',
        );
      }
      for (final element
          in find.byWidgetPredicate((w) => w is ProgressIndicator).evaluate()) {
        final indicator = element.widget as ProgressIndicator;
        expect(
          indicator.semanticsLabel,
          isNotNull,
          reason: '${page.id}: unlabelled ${indicator.runtimeType}',
        );
      }
      await tester.pump(const Duration(seconds: 4));
    }
    await tearDownGallery(tester);
    semantics.dispose();
  });

  testWidgets('every page renders in the dark theme', (tester) async {
    await pumpGallery(tester);
    await tester.tap(find.byKey(const ValueKey('theme-toggle')));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
      Brightness.dark,
    );
    for (final page in paginationPages) {
      await openPage(tester, page.id);
      await tester.pump(const Duration(seconds: 4));
      expect(tester.takeException(), isNull, reason: page.id);
    }
    await tearDownGallery(tester);
  });

  testWidgets('search filters the navigation by API name', (tester) async {
    await pumpGallery(tester);
    await tester.enterText(
      find.byKey(const ValueKey('nav-filter')),
      'zzz-no-such-api',
    );
    await tester.pump();
    expect(find.text('No feature matches'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('nav-filter')), 'onStart');
    await tester.pump();
    expect(find.byKey(const ValueKey('nav-ticket-feed')), findsOneWidget);
    await tearDownGallery(tester);
  });

  Future<void> useRtlAtDoubleText(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('direction-toggle')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('text-scale')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('text-scale-2.0')).last);
    await tester.pumpAndSettle();
  }

  testWidgets('toolbar switches reading direction and text size', (
    tester,
  ) async {
    await pumpGallery(tester);
    BuildContext pageContext() => tester.element(find.byType(Scaffold).first);
    expect(Directionality.of(pageContext()), TextDirection.ltr);
    await useRtlAtDoubleText(tester);
    expect(Directionality.of(pageContext()), TextDirection.rtl);
    expect(MediaQuery.textScalerOf(pageContext()).scale(10), 20);
    await tearDownGallery(tester);
  });

  for (final size in const [Size(400, 800), Size(768, 1024), Size(1280, 720)]) {
    testWidgets('every page lays out in RTL at 2x text at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      await pumpGallery(tester);
      await useRtlAtDoubleText(tester);
      final drawer = size.width < 1100;
      for (final page in paginationPages) {
        if (drawer) {
          await tester.tap(find.byTooltip('Open navigation menu'));
          await tester.pumpAndSettle();
        }
        await openPage(tester, page.id);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 4));
        expect(find.byKey(ValueKey('page-${page.id}')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: page.id);
      }
      await tearDownGallery(tester);
    });
  }

  testWidgets('narrow windows use a drawer', (tester) async {
    tester.view.physicalSize = const Size(600, 1000);
    await pumpGallery(tester);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    final last = paginationPages.last;
    await openPage(tester, last.id);
    await tester.pump(const Duration(seconds: 4));
    expect(find.byKey(ValueKey('page-${last.id}')), findsOneWidget);
    await tearDownGallery(tester);
  });

  testWidgets('resizing across the drawer breakpoint keeps the page state', (
    tester,
  ) async {
    await pumpGallery(tester);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Load more').first);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Requests: 2 '), findsOneWidget);

    tester.view.physicalSize = const Size(800, 1000);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Requests: 2 '), findsOneWidget);
    tester.view.physicalSize = const Size(1600, 1000);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Requests: 2 '), findsOneWidget);
    await tearDownGallery(tester);
  });

  testWidgets('Tab finishes the navigation before entering the page', (
    tester,
  ) async {
    await pumpGallery(tester);
    await tester.pump(const Duration(seconds: 1));
    bool inside(String key) {
      final context = FocusManager.instance.primaryFocus?.context;
      var found = false;
      context?.visitAncestorElements((element) {
        found = element.widget.key == ValueKey(key);
        return !found;
      });
      return found;
    }

    final regions = <String>[];
    for (var i = 0; i < 120; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final region = inside('nav-list')
          ? 'nav'
          : inside('page-${paginationPages.first.id}')
          ? 'page'
          : 'other';
      if (regions.isEmpty || regions.last != region) regions.add(region);
    }
    // Toolbar and search, navigation, page, then around again.
    expect(regions.take(5), ['other', 'nav', 'page', 'other', 'nav']);
    await tearDownGallery(tester);
  });

  testWidgets('the drawer is a labelled route on every platform', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(600, 1000);
    await pumpGallery(tester);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.byType(Drawer)),
      matchesSemantics(
        label: 'Navigation',
        scopesRoute: true,
        namesRoute: true,
      ),
    );
    semantics.dispose();
    await tearDownGallery(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  test('no page prints runtimeType, which release builds minify', () {
    final offenders = [
      for (final file in Directory('lib/pagination').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final (index, line) in file.readAsLinesSync().indexed)
            if (line.contains('runtimeType') &&
                !line.trimLeft().startsWith('//'))
              '${file.path}:${index + 1}',
    ];
    expect(offenders, isEmpty);
  });

  testWidgets('FocusKeeper lets Tab move on after its controls are gone', (
    tester,
  ) async {
    final showButton = ValueNotifier(true);
    addTearDown(showButton.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              FocusKeeper(
                child: ValueListenableBuilder(
                  valueListenable: showButton,
                  builder: (context, show, _) => show
                      ? TextButton(onPressed: () {}, child: const Text('Act'))
                      : const SizedBox.shrink(),
                ),
              ),
              TextButton(onPressed: () {}, child: const Text('Next')),
            ],
          ),
        ),
      ),
    );
    String? focused() {
      final primary = FocusManager.instance.primaryFocus!;
      if (primary.debugLabel == 'FocusKeeper') return 'keeper';
      return primary.context!
          .findAncestorWidgetOfExactType<TextButton>()
          ?.child
          .toString();
    }

    // Swap the control twice: the second time focus falls back straight to
    // the keeper, which must forget the removed control.
    for (var round = 0; round < 2; round++) {
      Focus.of(tester.element(find.text('Act'))).requestFocus();
      await tester.pump();
      showButton.value = false;
      await tester.pump();
      await tester.pump();
      expect(focused(), 'keeper');
      showButton.value = true;
      await tester.pump();
      await tester.pump();
    }
    showButton.value = false;
    await tester.pump();
    await tester.pump();
    expect(focused(), 'keeper');

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(focused(), contains('Next'));
  });
}
