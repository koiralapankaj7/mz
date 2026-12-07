// MzTablePager (material/mz_table_pager.dart), ported from the legacy
// material/mz_table_pager_test unchanged: the range, the page buttons, the
// focus kept in the pager, its live region and page size.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';

import '../support/semantics.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('MzTablePager', () {
    testWidgets('shows the range and moves between pages', (tester) async {
      final pages = <int>[];
      final sizes = <int>[];
      await tester.pumpWidget(
        _host(
          MzTablePager(
            page: 1,
            pageSize: 25,
            totalRows: 60,
            pageSizes: const [25, 50],
            onPageChanged: pages.add,
            onPageSizeChanged: sizes.add,
          ),
        ),
      );
      expect(find.text('26–50 of 60'), findsOneWidget);
      expect(find.text('Rows per page'), findsOneWidget);
      await tester.tap(find.byTooltip('Next page'));
      await tester.tap(find.byTooltip('Last page'));
      await tester.tap(find.byTooltip('Previous page'));
      await tester.tap(find.byTooltip('First page'));
      expect(pages, [2, 2, 0, 0]);
      await tester.tap(find.text('25'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('50').last);
      await tester.pumpAndSettle();
      expect(sizes, [50]);
    });

    testWidgets('disables buttons at the ends', (tester) async {
      final pages = <int>[];
      await tester.pumpWidget(
        _host(
          MzTablePager(
            page: 0,
            pageSize: 10,
            totalRows: 5,
            onPageChanged: pages.add,
          ),
        ),
      );
      expect(find.text('1–5 of 5'), findsOneWidget);
      for (final tip in ['First page', 'Previous page', 'Next page']) {
        await tester.tap(find.byTooltip(tip));
      }
      expect(pages, isEmpty);
    });

    testWidgets('paging to the last page keeps the focus in the pager', (
      tester,
    ) async {
      var page = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Column(
                children: [
                  MzTablePager(
                    page: page,
                    pageSize: 10,
                    totalRows: 30,
                    onPageChanged: (p) => setState(() => page = p),
                  ),
                  const TextField(),
                ],
              ),
            ),
          ),
        ),
      );
      final next = find.byTooltip('Next page');
      expect(next, findsOneWidget);
      bool within(Finder of) {
        final focused = FocusManager.instance.primaryFocus;
        return focused?.context != null &&
            find
                .ancestor(
                  of: find.byElementPredicate(
                    (e) => identical(e, focused!.context),
                  ),
                  matching: of,
                )
                .evaluate()
                .isNotEmpty;
      }

      for (var i = 0; i < 10 && !within(next); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(within(next), isTrue);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(page, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(page, 2);
      final focused = FocusManager.instance.primaryFocus;
      final inPager = within(find.byType(MzTablePager));
      expect(
        inPager,
        isTrue,
        reason: 'focus after reaching the last page: $focused',
      );
    });

    testWidgets('the range is a live region; the page size reads with its '
        'label', (tester) async {
      await withSemantics(tester, () async {
        await tester.pumpWidget(
          _host(
            MzTablePager(
              page: 0,
              pageSize: 10,
              totalRows: 30,
              pageSizes: const [10, 20],
              onPageChanged: (_) {},
              onPageSizeChanged: (_) {},
            ),
          ),
        );
        expect(
          tester.getSemantics(find.text('1–10 of 30')),
          isSemantics(label: '1–10 of 30', isLiveRegion: true),
        );
        expect(
          tester.getSemantics(find.text('Rows per page')).label,
          contains('Rows per page'),
        );
        expect(
          tester.getSemantics(find.text('Rows per page')).label,
          contains('10'),
        );
      });
    });

    // A page past the end is the app's error (its rows shrank and it kept
    // its page), as a ListView's controller past its extent: it asserts,
    // where it showed the last page's range while the app showed another
    // page.
    test('asserts that the page is below the page count', () {
      MzTablePager pager(int page, int total) => MzTablePager(
        page: page,
        pageSize: 5,
        totalRows: total,
        onPageChanged: (_) {},
      );
      expect(pager(2, 15).pageCount, 3);
      expect(pager(0, 0).pageCount, 1);
      expect(() => pager(3, 15), throwsAssertionError);
      expect(() => pager(1, 0), throwsAssertionError);
      expect(() => pager(2, 10), throwsAssertionError);
    });

    testWidgets('the last page shows its own range', (tester) async {
      await tester.pumpWidget(
        _host(
          MzTablePager(
            page: 2,
            pageSize: 5,
            totalRows: 13,
            onPageChanged: (_) {},
          ),
        ),
      );
      expect(find.text('11–13 of 13'), findsOneWidget);
    });

    testWidgets('dims disabled page icons compared to enabled icons', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          MzTablePager(
            page: 0,
            pageSize: 10,
            totalRows: 30,
            onPageChanged: (_) {},
          ),
        ),
      );
      final prevIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byTooltip('Previous page'),
          matching: find.byType(Icon),
        ),
      );
      final nextIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byTooltip('Next page'),
          matching: find.byType(Icon),
        ),
      );
      expect(prevIcon.color, isNotNull);
      expect(prevIcon.color!.a, closeTo(0.38, 0.02));
      expect(nextIcon.color, isNotNull);
      expect(nextIcon.color!.a, closeTo(1.0, 0.02));
    });

    testWidgets('diagnostics, duplicate/non-positive pageSizes, and ignored '
        'onPageChanged keep focus cleanly (#59)', (tester) async {
      final pager = MzTablePager(
        page: 0,
        pageSize: 10,
        totalRows: 100,
        pageSizes: const [0, -5, 10, 10, 25],
        onPageChanged: (_) {},
      );
      final diag = pager.toDiagnosticsNode().toStringDeep();
      expect(diag, contains('page: 0'));
      expect(diag, contains('totalRows: 100'));

      var page = 1;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTablePager(
                  page: page,
                  pageSize: 10,
                  totalRows: 30,
                  pageSizes: const [0, -1, 10, 10, 20],
                  onPageChanged: (_) {},
                  onPageSizeChanged: (_) {},
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Tap Next page (ignored by app -> stays on page 1 without crash),
      // then jump directly to page 2 (last page).
      await tester.tap(find.byTooltip('Next page'));
      await tester.pump();
      rebuild(() => page = 2);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'activating Previous page to reach page 0 moves focus to Next page',
      (tester) async {
        var page = 1;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => MzTablePager(
                  page: page,
                  pageSize: 10,
                  totalRows: 20,
                  onPageChanged: (next) => setState(() => page = next),
                ),
              ),
            ),
          ),
        );
        final prevButton = find.ancestor(
          of: find.byTooltip('Previous page'),
          matching: find.byType(IconButton),
        );
        final prevFocus = tester.widget<IconButton>(prevButton).focusNode!
          ..requestFocus();
        await tester.pump();
        expect(prevFocus.hasFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(page, 0);
        final nextButton = find.ancestor(
          of: find.byTooltip('Next page'),
          matching: find.byType(IconButton),
        );
        expect(
          tester.widget<IconButton>(nextButton).focusNode!.hasFocus,
          isTrue,
        );
      },
    );
  });
  // 'MzTableStatusBar counts rows, selection and range numbers' is pinned
  // by test/footer/mz_table_status_bar_test.dart ('counts rows, selection
  // and range numbers', same assertions over an MzTableListDelegate).
}
