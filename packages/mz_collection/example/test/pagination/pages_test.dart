import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_collection_example/pagination/pages/common/ticket_list.dart';
import 'package:mz_collection_example/pagination/pages/paginator/application_page.dart';
import 'package:mz_collection_example/pagination/pages/paginator/errors_page.dart';
import 'package:mz_collection_example/pagination/pages/paginator/generations_page.dart';
import 'package:mz_collection_example/pagination/pages/paginator/infinite_paginator_page.dart';
import 'package:mz_collection_example/pagination/pages/paginator/lifecycle_page.dart';
import 'package:mz_collection_example/pagination/pages/requests/edges_page.dart';
import 'package:mz_collection_example/pagination/pages/requests/requests_page.dart';
import 'package:mz_collection_example/pagination/pages/start/ticket_feed_page.dart';
import 'package:mz_collection_example/pagination/pages/storage/page_store_page.dart';
import 'package:mz_collection_example/pagination/pages/triggers/lazy_tree_page.dart';
import 'package:mz_collection_example/pagination/pages/triggers/pagination_state_page.dart';

void main() {
  Future<void> pumpDemo(
    WidgetTester tester,
    Widget demo, {
    Size size = const Size(1400, 1100),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: demo)));
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).first;
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await tester.pump();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
  }

  testWidgets('feed loads, fails and recovers with PageError.onRetry', (
    tester,
  ) async {
    await pumpDemo(tester, const TicketFeedDemo());
    expect(find.text('Loading…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Invoice sync #0'), findsOneWidget);

    await tester.tap(find.text('Fail the next request'));
    await tester.pump();
    await tap(tester, 'Load more');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('HTTP 503'), findsWidgets);

    await tap(tester, 'Retry');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Retry'), findsNothing);
    expect(find.textContaining('next OffsetToken(20, total: 50)'), findsOne);
    await finish(tester);
  });

  testWidgets('crossing the narrow breakpoint keeps the demo scrolled', (
    tester,
  ) async {
    await pumpDemo(tester, const TicketFeedDemo(), size: const Size(1400, 600));
    await tester.pump(const Duration(milliseconds: 600));
    ScrollPosition demoList() =>
        Scrollable.of(tester.element(find.byType(TicketTile).first)).position;
    demoList().jumpTo(100);
    await tester.pump();

    tester.view.physicalSize = const Size(800, 600);
    await tester.pump();
    expect(demoList().pixels, 100);

    tester.view.physicalSize = const Size(1400, 600);
    await tester.pump();
    expect(demoList().pixels, 100);
    await finish(tester);
  });

  testWidgets('the footer keeps keyboard focus through a load and a retry', (
    tester,
  ) async {
    // Short: every page fills more than the visible rows.
    await pumpDemo(tester, const TicketFeedDemo(), size: const Size(1400, 500));
    await tester.pump(const Duration(milliseconds: 600));
    // The footer may sit below the visible rows after a page arrives.
    final footer = find.byType(PageFooter, skipOffstage: false);
    bool footerFocused() {
      final focus = FocusManager.instance.primaryFocus;
      final context = focus?.context;
      return context != null &&
          focus!.debugLabel != 'FocusKeeper' &&
          find
              .descendant(
                of: footer,
                matching: find.byWidget(context.widget, skipOffstage: false),
                skipOffstage: false,
              )
              .evaluate()
              .isNotEmpty;
    }

    final loadMore = find.descendant(
      of: footer,
      matching: find.byType(FilledButton, skipOffstage: false),
      skipOffstage: false,
    );
    Focus.of(
      tester.element(
        find.descendant(
          of: loadMore,
          matching: find.byType(Text, skipOffstage: false),
          skipOffstage: false,
        ),
      ),
    ).requestFocus();
    await tester.pump();
    expect(footerFocused(), isTrue);

    await tap(tester, 'Fail the next request');
    Focus.of(
      tester.element(
        find.descendant(
          of: loadMore,
          matching: find.byType(Text, skipOffstage: false),
          skipOffstage: false,
        ),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Loading…', skipOffstage: false), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Retry', skipOffstage: false), findsOneWidget);
    expect(footerFocused(), isTrue, reason: 'Retry takes the focus');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Retry', skipOffstage: false), findsNothing);
    expect(footerFocused(), isTrue, reason: 'Load more takes it back');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(TicketTile, skipOffstage: false), findsWidgets);
    expect(footerFocused(), isTrue, reason: 'kept as rows arrive above it');
    await finish(tester);
  });

  testWidgets('a slow result overtaken by a newer request is dropped', (
    tester,
  ) async {
    await pumpDemo(tester, const GenerationsDemo());
    await tap(tester, 'Slow trailing (3 s)');
    await tap(tester, 'Fast trailing');
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('applied'), findsOneWidget);
    expect(find.text('dropped'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('disposal leaves an injected store intact', (tester) async {
    await pumpDemo(tester, const LifecycleDemo());
    await tester.tap(find.text('Inject store (caller-owned)'));
    await tester.pump();
    await tap(tester, 'Create paginator');
    await tap(tester, 'Load 5');
    await tester.pump(const Duration(milliseconds: 300));
    await tap(tester, 'dispose()');
    expect(find.textContaining('shared store keeps 5 items'), findsOneWidget);
    await tap(tester, 'onStart() probe');
    expect(find.textContaining('onStart after dispose → null'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('folders load children through trigger state', (tester) async {
    await pumpDemo(tester, const LazyTreeDemo());
    await tap(tester, 'Inbox');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Inbox / '), findsNWidgets(4));
    await tap(tester, 'Empty');
    expect(find.textContaining('canLoad(Empty) false'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a folder keeps keyboard focus on its next "Load more"', (
    tester,
  ) async {
    await pumpDemo(tester, const LazyTreeDemo());
    await tap(tester, 'Inbox');
    await tester.pump(const Duration(milliseconds: 600));
    final loadMore = find.widgetWithText(TextButton, 'Load more');
    Focus.of(
      tester.element(
        find.descendant(of: loadMore, matching: find.byType(Text)),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Inbox / '), findsNWidgets(8));
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      find.descendant(of: loadMore, matching: find.byWidget(focused.widget)),
      findsOneWidget,
    );
    await finish(tester);
  });

  testWidgets('an emptied feed loads its first page again', (tester) async {
    await pumpDemo(tester, const TicketFeedDemo());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Return empty pages'));
    await tap(tester, 'Reset');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('No items'), findsOneWidget);

    await tester.tap(find.text('Return empty pages'));
    await tap(tester, 'Load first page');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Invoice sync #0'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('loading past the end does not request an EndToken', (
    tester,
  ) async {
    await pumpDemo(tester, const ErrorsDemo());
    await tap(tester, 'Fail next');
    for (var page = 0; page < 8; page++) {
      await tap(tester, 'Load');
      await tester.pump(const Duration(milliseconds: 600));
    }
    expect(find.textContaining('nothing to load'), findsWidgets);
    expect(find.textContaining('EndToken has nothing'), findsNothing);
    await finish(tester);
  });

  testWidgets(
    'with caller-handled failure a superseded failure keeps the newer load',
    (tester) async {
      await pumpDemo(tester, const ErrorsDemo());
      await tap(tester, 'Caller handles failures (skip onError)');
      // The first request fails (the page starts with "fail next" on) after
      // a second one has replaced it.
      await tap(tester, 'Load');
      await tester.pump(const Duration(milliseconds: 100));
      await tap(tester, 'Load');
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.textContaining('manual error: handled'), findsOneWidget);
      expect(find.text('Loading…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Loading…'), findsNothing);
      expect(find.byType(TicketTile), findsWidgets);
      await finish(tester);
    },
  );

  testWidgets('each edge continues from its own offset on generations', (
    tester,
  ) async {
    await pumpDemo(tester, const GenerationsDemo());
    List<int> ids() => [
      for (final e in find.byType(TicketTile).evaluate())
        (e.widget as TicketTile).ticket.id,
    ];
    await tap(tester, 'Slow leading (3 s)');
    await tester.pump(const Duration(milliseconds: 3100));
    await tap(tester, 'Fast trailing');
    await tester.pump(const Duration(milliseconds: 500));
    await tap(tester, 'Slow leading (3 s)');
    await tester.pump(const Duration(milliseconds: 3100));
    await tap(tester, 'Fast trailing');
    await tester.pump(const Duration(milliseconds: 500));
    expect(ids(), [-6, -5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5]);
    await finish(tester);
  });

  testWidgets('a footer without "Load more" does not claim the end', (
    tester,
  ) async {
    await pumpDemo(tester, const GenerationsDemo());
    await tap(tester, 'Fast trailing');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('More available'), findsOneWidget);
    expect(find.text('End of data'), findsNothing);
    await finish(tester);
  });

  testWidgets('retrying the leading edge keeps the visible rows still', (
    tester,
  ) async {
    await pumpDemo(
      tester,
      const InfinitePaginatorDemo(),
      size: const Size(1400, 1600),
    );
    // The first page and the pages that fill the viewport.
    for (var page = 0; page < 3; page++) {
      await tester.pump(const Duration(milliseconds: 600));
    }
    double top() => tester.getTopLeft(find.text('Invoice sync #0')).dy;
    final before = top();

    await tester.tap(find.text('Fail the next request'));
    await tap(tester, 'Load older');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('HTTP 503'), findsWidgets);
    expect(top(), before);

    await tap(tester, 'Retry leading');
    await tester.pump(const Duration(milliseconds: 600));
    // Built just above the visible rows, which stay where they were.
    expect(find.textContaining('#-1', skipOffstage: false), findsOneWidget);
    expect(top(), before);
    await finish(tester);
  });

  testWidgets('the numbered pager stops at its bounds and fits a phone', (
    tester,
  ) async {
    await pumpDemo(tester, const ApplicationDemo(), size: const Size(360, 900));
    await tester.pump(const Duration(milliseconds: 600));
    IconButton button(String tooltip) => tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(IconButton),
      ),
    );
    expect(button('Previous page').onPressed, isNull);
    expect(button('Next page').onPressed, isNotNull);

    await tester.tap(find.byTooltip('Last page'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Page 6 of 6'), findsOneWidget);
    expect(button('Next page').onPressed, isNull);
    expect(button('Last page').onPressed, isNull);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('the onStart probe waits for dispose and resets are visible', (
    tester,
  ) async {
    await pumpDemo(tester, const LifecycleDemo());
    await tester.tap(find.text('Inject triggers (caller-owned)'));
    await tester.pump();
    await tap(tester, 'Create paginator');
    final probe = find.ancestor(
      of: find.text('onStart() probe'),
      matching: find.byType(OutlinedButton),
    );
    expect(tester.widget<OutlinedButton>(probe).onPressed, isNull);
    expect(find.textContaining('group-a: idle OffsetToken(5)'), findsWidgets);

    await tap(tester, 'reset()');
    expect(find.textContaining('group-a: idle OffsetToken(5)'), findsWidgets);
    await tap(tester, 'reset(triggerIds: [group-a])');
    expect(find.textContaining('group-a: idle EmptyToken'), findsWidgets);

    await tap(tester, 'dispose()');
    expect(tester.widget<OutlinedButton>(probe).onPressed, isNotNull);
    await finish(tester);
  });

  testWidgets('a quiet append redraws only after notifyListeners', (
    tester,
  ) async {
    await pumpDemo(tester, const PageStoreDemo());
    await tap(tester, 'Append page');
    expect(find.text('Report export #3'), findsNothing);
    await tap(tester, 'Append quietly');
    expect(find.text('Report export #3'), findsNothing);
    await tap(tester, 'notifyListeners()');
    expect(find.text('Report export #3'), findsOneWidget);

    await tap(tester, 'New store');
    await tap(tester, 'Append page');
    expect(find.text('Invoice sync #0'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('collapsing a loading folder drops its late page', (
    tester,
  ) async {
    await pumpDemo(tester, const LazyTreeDemo());
    await tap(tester, 'Inbox');
    await tester.pump(const Duration(milliseconds: 100));
    await tap(tester, 'Inbox');
    await tester.pump(const Duration(milliseconds: 100));
    await tap(tester, 'Inbox');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Inbox / '), findsNWidgets(4));
    expect(find.textContaining('result dropped'), findsOneWidget);
    await finish(tester);
  });

  Future<void> pumpInfinite(WidgetTester tester) async {
    await pumpDemo(
      tester,
      const InfinitePaginatorDemo(),
      size: const Size(1400, 1600),
    );
    // The first page and the pages that fill the viewport.
    for (var page = 0; page < 3; page++) {
      await tester.pump(const Duration(milliseconds: 600));
    }
  }

  testWidgets('a failed edge shows an inline error row with retry', (
    tester,
  ) async {
    await pumpInfinite(tester);
    await tester.tap(find.text('Fail the next request'));
    await tap(tester, 'Load newer');
    await tester.pump(const Duration(milliseconds: 600));
    final list = find
        .ancestor(
          of: find.text('Invoice sync #0'),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    final row = find.byKey(const ValueKey('edge-error-trailing'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.textContaining('HTTP 503')),
      findsOneWidget,
    );

    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(find.descendant(of: row, matching: find.text('Retry')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(row, findsNothing);
    expect(find.textContaining(' #30', skipOffstage: false), findsOneWidget);
    await finish(tester);
  });

  testWidgets('edge buttons ignore presses while a page is loading', (
    tester,
  ) async {
    await pumpInfinite(tester);
    expect(find.textContaining('Requests: 3 '), findsOneWidget);
    await tap(tester, 'Load newer');
    await tap(tester, 'Load newer');
    await tap(tester, 'Load older');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Requests: 4 '), findsOneWidget);
    expect(find.textContaining('dropped'), findsNothing);
    await finish(tester);
  });

  testWidgets('scrolling down from the top never loads older tickets', (
    tester,
  ) async {
    await pumpInfinite(tester);
    final list = find
        .ancestor(
          of: find.text('Invoice sync #0'),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(list).position;
    expect(position.pixels, position.minScrollExtent);
    await tester.drag(list, const Offset(0, -40));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('onStart(leading'), findsNothing);

    // Scrolling back up near the top does load them.
    await tester.drag(list, const Offset(0, 30));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('onStart(leading'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a leading page landing mid-drag keeps following the finger', (
    tester,
  ) async {
    await pumpInfinite(tester);
    final list = find
        .ancestor(
          of: find.text('Invoice sync #0'),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(list).position;
    final center = tester.getCenter(list);
    position.jumpTo(100);
    await tester.pump(const Duration(milliseconds: 600));
    final gesture = await tester.startGesture(center);
    // Drag up the list (towards older tickets) past the drag slop.
    for (var i = 0; i < 5; i++) {
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.textContaining('onStart(leading'), findsOneWidget);
    // The older page arrives while the finger is still down.
    await tester.pump(const Duration(milliseconds: 600));
    final afterPrepend = position.pixels;
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 16));
    expect(position.pixels, closeTo(afterPrepend - 80, 1));
    await gesture.up();
    await finish(tester);
  });

  testWidgets('a failed leading page does not end the leading edge', (
    tester,
  ) async {
    await pumpInfinite(tester);
    await tester.tap(find.text('Fail the next request'));
    await tap(tester, 'Load older');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('edge-error-leading')), findsOneWidget);
    expect(find.textContaining('leading edge ended'), findsNothing);
    await finish(tester);
  });

  testWidgets('retry waits while the other edge is loading', (tester) async {
    await pumpInfinite(tester);
    await tester.tap(find.text('Fail the next request'));
    await tap(tester, 'Load newer');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Requests: 4 '), findsOneWidget);

    await tap(tester, 'Load older');
    await tap(tester, 'Retry trailing');
    expect(find.textContaining('Requests: 5 '), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    await tap(tester, 'Retry trailing');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Requests: 6 '), findsOneWidget);
    await finish(tester);
  });

  testWidgets('"complete (more)" advances each id from its own token', (
    tester,
  ) async {
    await pumpDemo(
      tester,
      const PaginationStateDemo(),
      size: const Size(1400, 4000),
    );
    final idField = find.byType(TextField);
    Future<void> loadPage(String id) async {
      await tester.enterText(idField, id);
      await tap(tester, 'startLoading');
      await tap(tester, 'complete (more)');
    }

    // The getToken(id) row of the query table.
    final getToken = find.text('OffsetToken(10)');

    await loadPage('folder_1');
    await loadPage('folder_1');
    expect(find.text('OffsetToken(20)'), findsOneWidget);
    await loadPage('trailing');
    expect(getToken, findsOneWidget);

    await tap(tester, 'New state');
    await loadPage('folder_1');
    expect(getToken, findsOneWidget);
    await finish(tester);
  });

  testWidgets('"Last PageResponse" never shows a dropped response', (
    tester,
  ) async {
    await pumpDemo(tester, const RequestsDemo(), size: const Size(1400, 4000));
    // Starts a query for any priority (40 tickets in total)...
    await tester.tap(find.text('Use typed TicketQuery'));
    await tester.pump(const Duration(milliseconds: 200));
    // ...and replaces it with a query for high priority before it answers.
    await tap(tester, 'high');
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.textContaining('dropped'), findsOneWidget);
    expect(find.text('40'), findsNothing);

    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('13'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('an applied empty page is not reported as dropped', (
    tester,
  ) async {
    await pumpDemo(tester, const GenerationsDemo());
    // Ten pages of 3 load all 30 older tickets; the eleventh is empty.
    for (var page = 0; page < 11; page++) {
      await tap(tester, 'Slow leading (3 s)');
      await tester.pump(const Duration(milliseconds: 3100));
    }
    expect(find.textContaining('applyResponse(leading): 0 items'), findsOne);
    expect(find.text('dropped'), findsNothing);
    await finish(tester);
  });

  testWidgets('the numbered pager follows a server that shrank', (
    tester,
  ) async {
    await pumpDemo(tester, const ApplicationDemo());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.byTooltip('Last page'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Page 6 of 6'), findsOneWidget);

    // "Items on the server" is the last slider: 43 → 10 tickets.
    tester.widget<Slider>(find.byType(Slider).last).onChanged!(10);
    await tester.tap(find.byTooltip('Previous page'));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 600));
    }
    expect(find.text('Page 2 of 2'), findsOneWidget);
    expect(find.textContaining(' #8'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a failed numbered page shows its error with retry', (
    tester,
  ) async {
    await pumpDemo(tester, const ApplicationDemo());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Fail the next request'));
    await tester.tap(find.byTooltip('Next page'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Page 1 of 6'), findsOneWidget);
    final row = find.byKey(const ValueKey('page-error'));
    expect(
      find.descendant(of: row, matching: find.textContaining('HTTP 503')),
      findsOneWidget,
    );

    await tester.tap(find.descendant(of: row, matching: find.text('Retry')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(row, findsNothing);
    expect(find.text('Page 2 of 6'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('folder children indent from the start edge in RTL', (
    tester,
  ) async {
    await pumpDemo(
      tester,
      const Directionality(
        textDirection: TextDirection.rtl,
        child: LazyTreeDemo(),
      ),
    );
    await tap(tester, 'Inbox');
    await tester.pump(const Duration(milliseconds: 600));
    final folder = tester.getRect(find.text('Inbox').first);
    final child = tester.getRect(find.textContaining('Inbox / ').first);
    final loadMore = tester.getRect(find.text('Load more'));
    // Children line up with the folder name, inside its leading icon.
    expect(child.right, lessThanOrEqualTo(folder.right));
    expect(child.right, greaterThan(folder.center.dx));
    expect(loadMore.right, greaterThan(folder.center.dx));
    await finish(tester);
  });

  testWidgets('infinite rows grow with the text size', (tester) async {
    await pumpDemo(
      tester,
      MediaQuery.withClampedTextScaling(
        minScaleFactor: 2,
        maxScaleFactor: 2,
        child: const InfinitePaginatorDemo(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    final firstRowBottom = tester.getRect(find.text('id 0 · low')).bottom;
    final secondRowTop = tester.getRect(find.text('Shipment delay #1')).top;
    expect(firstRowBottom, lessThanOrEqualTo(secondRowTop));
    await finish(tester);
  });

  bool focusedInside(Finder region) {
    final focus = FocusManager.instance.primaryFocus;
    final context = focus?.context;
    return context != null &&
        focus!.debugLabel != 'FocusKeeper' &&
        find
            .descendant(of: region, matching: find.byWidget(context.widget))
            .evaluate()
            .isNotEmpty;
  }

  bool keeperFocused() =>
      FocusManager.instance.primaryFocus?.debugLabel == 'FocusKeeper';

  testWidgets('the numbered pager keeps keyboard focus at its bounds', (
    tester,
  ) async {
    await pumpDemo(tester, const ApplicationDemo());
    await tester.pump(const Duration(milliseconds: 600));
    final pager = find.ancestor(
      of: find.byTooltip('Last page'),
      matching: find.byType(Row),
    );
    Focus.of(tester.element(find.byIcon(Icons.last_page))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Page 6 of 6'), findsOneWidget);
    expect(focusedInside(pager.first), isTrue);

    Focus.of(tester.element(find.byIcon(Icons.first_page))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Page 1 of 6'), findsOneWidget);
    expect(focusedInside(pager.first), isTrue);
    await finish(tester);
  });

  testWidgets('a failed numbered page keeps keyboard focus through retry', (
    tester,
  ) async {
    await pumpDemo(tester, const ApplicationDemo());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Fail the next request'));
    await tester.tap(find.byTooltip('Next page'));
    await tester.pump(const Duration(milliseconds: 600));
    final row = find.byKey(const ValueKey('page-error'));
    Focus.of(
      tester.element(find.descendant(of: row, matching: find.text('Retry'))),
    ).requestFocus();
    await tester.pump();

    await tester.tap(find.text('Fail the next request'));
    await tester.pump();
    Focus.of(
      tester.element(find.descendant(of: row, matching: find.text('Retry'))),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 100));
    expect(row, findsNothing);
    expect(keeperFocused(), isTrue, reason: 'held while the page loads');
    await tester.pump(const Duration(milliseconds: 500));
    expect(focusedInside(row), isTrue, reason: 'Retry takes the focus back');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Page 2 of 6'), findsOneWidget);
    expect(keeperFocused(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      focusedInside(find.byTooltip('First page')),
      isTrue,
      reason: 'Tab continues into the pager',
    );
    await finish(tester);
  });

  testWidgets('a mouse wheel at an end of the infinite list loads that edge', (
    tester,
  ) async {
    await pumpInfinite(tester);
    final list = find
        .ancestor(
          of: find.text('Invoice sync #0'),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(list).position;
    expect(position.pixels, position.minScrollExtent);
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    final center = tester.getCenter(list);
    await tester.sendEventToBinding(mouse.hover(center));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
    await tester.pump();
    expect(find.textContaining('onStart(leading'), findsOneWidget);

    // A trailing page could not start while the older one loaded; at rest
    // at the bottom, the wheel loads it.
    position.jumpTo(position.maxScrollExtent);
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      find.textContaining('onStart(trailing, OffsetToken(30'),
      findsNothing,
    );
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
    await tester.pump();
    expect(find.textContaining('onStart(trailing, OffsetToken(30'), findsOne);
    await finish(tester);
  });

  /// The id, label and value of each semantics ancestor of [finder]'s node.
  List<String> semanticsAncestors(WidgetTester tester, Finder finder) => [
    for (
      var node = tester.getSemantics(finder).parent;
      node != null;
      node = node.parent
    )
      '${node.id} ${node.label} ${node.value}',
  ];

  testWidgets('loading bars leave the semantics above the buttons alone', (
    tester,
  ) async {
    // On the web, a container that gains the progress label is rebuilt
    // and the focused button inside it loses keyboard focus.
    final semantics = tester.ensureSemantics();
    await pumpDemo(tester, const ApplicationDemo());
    await tester.pump(const Duration(milliseconds: 600));
    final next = find.byTooltip('Next page');
    final idle = semanticsAncestors(tester, next);
    await tester.tap(next);
    await tester.pump();
    expect(find.bySemanticsLabel('Loading page'), findsOneWidget);
    expect(semanticsAncestors(tester, next), idle);
    await finish(tester);

    await pumpDemo(tester, const EdgesDemo());
    final loadMore = find.text('Load more').first;
    final edgeIdle = semanticsAncestors(tester, loadMore);
    await tester.tap(loadMore);
    await tester.pump();
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    expect(semanticsAncestors(tester, loadMore), edgeIdle);
    await finish(tester);
    semantics.dispose();
  });

  testWidgets('the numbered pager logs only what it applied', (tester) async {
    await pumpDemo(tester, const ApplicationDemo());
    await tester.pump(const Duration(milliseconds: 600));
    // Both clicks ask for page 2; the first answer is stale.
    await tap(tester, 'Next (quiet)');
    await tap(tester, 'Next (quiet)');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('page 2 dropped'), findsOneWidget);
    expect(find.textContaining('Applied quietly'), findsOneWidget);

    // A stale failure is dropped too, not reported as the page's error.
    await tester.tap(find.text('Fail the next request'));
    await tester.tap(find.byTooltip('Next page'));
    await tester.tap(find.byTooltip('Next page'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('page 3 failed'), findsNothing);
    expect(find.textContaining('page 3 dropped'), findsOneWidget);
    expect(find.byKey(const ValueKey('page-error')), findsNothing);
    await finish(tester);
  });

  testWidgets('an edge banner keeps keyboard focus after its page lands', (
    tester,
  ) async {
    await pumpInfinite(tester);
    for (final edge in ['leading', 'trailing']) {
      await tester.tap(find.text('Fail the next request'));
      await tap(tester, edge == 'leading' ? 'Load older' : 'Load newer');
      await tester.pump(const Duration(milliseconds: 600));
      final banner = find.byKey(ValueKey('banner-$edge'));
      final retry = find.descendant(of: banner, matching: find.text('Retry'));
      await tester.ensureVisible(retry);
      await tester.pump();
      Focus.of(tester.element(retry)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(banner, findsOneWidget, reason: '$edge banner still built');
      final focus = FocusManager.instance.primaryFocus!;
      expect(
        focus.debugLabel == 'FocusKeeper' &&
            find
                .descendant(
                  of: banner,
                  matching: find.byWidget(focus.context!.widget),
                )
                .evaluate()
                .isNotEmpty,
        isTrue,
        reason: 'the $edge banner keeps the focus',
      );
    }
    await finish(tester);
  });

  testWidgets('an edge column keeps its focused button through an error', (
    tester,
  ) async {
    // On the web a focused button that is replaced, or that grows a line
    // and moves among its semantics siblings, loses keyboard focus.
    await pumpDemo(tester, const EdgesDemo(), size: const Size(1400, 2000));
    await tester.tap(find.text('Fail the next request'));
    await tester.pump();
    final button = find.ancestor(
      of: find.text('Load more').first,
      matching: find.byWidgetPredicate((w) => w is TextButton),
    );
    final idleSize = tester.getSize(button);
    final focusNode = Focus.of(tester.element(find.text('Load more').first))
      ..requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 600));
    final retry = find.textContaining('Retry: HTTP 503');
    expect(retry, findsOneWidget);
    expect(FocusManager.instance.primaryFocus, same(focusNode));
    expect(
      tester.getSize(
        find.ancestor(
          of: retry,
          matching: find.byWidgetPredicate((w) => w is TextButton),
        ),
      ),
      idleSize,
    );
    await finish(tester);
  });
}
