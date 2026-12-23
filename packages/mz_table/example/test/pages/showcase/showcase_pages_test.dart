// Each real-world screen page under the pointer and the keys
// (exercisePage), the first test of the folder; gallery_test opens every
// page too.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/workflow_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';

import '../page_test_utils.dart';

final _search = find.descendant(
  of: find.byType(ShowcaseSearchBar),
  matching: find.byType(TextField),
);

/// The group keys of the empty groups' drop zones on the page.
List<Object?> _dropZones<T>(WidgetTester tester) {
  final rows = tester.widget<MzTable>(find.byType(MzTable)).delegate;
  return [
    for (var i = 0; i < rows.rowCount; i++)
      if (rows.rowKey(i) case ('extra', ('empty', final key))) key,
  ];
}

/// The values of the group rows of the [MzTable] of [T] on the page.
List<Object?> _groups<T>(WidgetTester tester) {
  final rows = tester.widget<MzTable>(find.byType(MzTable)).delegate;
  return [
    for (var i = 0; i < rows.rowCount; i++)
      if (rows.rowKindAt(i).isGroup) rows.groupAt(i)!.value,
  ];
}

void main() {
  for (final id in [
    'punch-lists',
    'checklists',
    'forecasting',
    'advanced-log',
    'requisitions',
    'timesheet-approval',
    'crew-hours',
    'meeting-agenda',
  ]) {
    testWidgets(
      '$id takes a click and the arrow keys',
      (tester) => exercisePage(tester, id),
    );
  }

  // The documents page's first row is a folder, which a click opens: the
  // smoke test clicks a file, then the folder test opens one and goes back.
  testWidgets('documents takes a click and the arrow keys', (tester) async {
    await pumpPage(tester, 'documents');
    final file = shownItems<DocNode>().firstWhere((d) => !d.isFolder);
    await clickCell(tester, file, 'Name');
    for (final key in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowDown,
    ]) {
      await press(tester, key);
    }
    expect(tester.takeException(), isNull);
    expect(shownItems<DocNode>(), isNotEmpty);
    await unmountPage(tester);
  });

  testWidgets('documents opens a folder by a click and goes back home', (
    tester,
  ) async {
    await pumpPage(tester, 'documents');
    final home = shownItems<DocNode>();
    final archive = home.firstWhere((d) => d.name == 'Archive');
    await clickCell(tester, archive, 'Name');
    await tester.pump(kDoubleTapTimeout);
    expect(find.text('This folder is currently empty'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tapButton(tester, 'Home');
    expect(shownItems<DocNode>(), home);
    await unmountPage(tester);
  });

  testWidgets('the meeting agenda shows its empty topic; a search keeps the '
      'topics it matches', (tester) async {
    await pumpPage(tester, 'meeting-agenda');
    expect(_groups<AgendaItem>(tester), [0, 1, 2, 3, 4]);
    expect(_dropZones<AgendaItem>(tester), ['topic:3'], reason: 'Procurement');
    await tester.enterText(_search, 'safety');
    await tester.pump();
    expect(_groups<AgendaItem>(tester), [0], reason: 'its name matches');
    await tester.enterText(_search, '');
    await tester.pump();
    expect(_groups<AgendaItem>(tester), [0, 1, 2, 3, 4]);
    await tapButton(tester, 'Move last topic first');
    expect(_groups<AgendaItem>(tester), [4, 0, 1, 2, 3]);
    await unmountPage(tester);
  });

  testWidgets('the requisitions page shows its empty PO as a drop zone', (
    tester,
  ) async {
    await pumpPage(tester, 'requisitions');
    expect(_groups<ReqLine>(tester), [0, 1, 2, 3]);
    expect(_dropZones<ReqLine>(tester), ['po:2']);
    await tapButton(tester, 'Select first PO');
    expect(find.textContaining('4'), findsWidgets);
    await unmountPage(tester);
  });

  testWidgets('timesheet-approval leaves room for Status at 1440x900', (
    tester,
  ) async {
    await pumpPage(tester, 'timesheet-approval', size: const Size(1440, 900));
    final table = tester.widget<MzTable>(find.byType(MzTable));
    final width = tester.getSize(find.byType(MzTable)).width;
    final layout = MzColumnPlan(
      table.columns,
      pinning: table.pinning,
    ).solve(width);
    final scrollableBody =
        layout.viewportWidth -
        layout.leadingPinnedWidth -
        layout.trailingPinnedWidth;
    expect(scrollableBody, greaterThanOrEqualTo(152));
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('punch-lists, forecasting and advanced-log do not overflow at '
      '390x844 @ 1.5x', (tester) async {
    for (final id in ['punch-lists', 'forecasting', 'advanced-log']) {
      final settings = await pumpPage(tester, id, size: const Size(390, 844));
      settings.textScale = 1.5;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: id);
      await unmountPage(tester);
    }
  });

  testWidgets(
    'meeting-agenda disables Move last topic first when <= 1 topic and does '
    'not throw RangeError when empty',
    (tester) async {
      await pumpPage(tester, 'meeting-agenda');
      // Remove every topic using its "Remove topic" button.
      while (find.byTooltip('Remove topic').evaluate().isNotEmpty) {
        await tester.tap(find.byTooltip('Remove topic').first);
        await tester.pump();
      }
      expect(_groups<AgendaItem>(tester), isEmpty);

      OutlinedButton moveButton() => tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Move last topic first'),
      );
      expect(moveButton().onPressed, isNull);
      await tester.tap(find.text('Move last topic first'), warnIfMissed: false);
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Adding 1 topic still keeps it disabled; adding a 2nd enables it.
      await tapButton(tester, 'Add New Topic');
      expect(moveButton().onPressed, isNull);
      await tapButton(tester, 'Add New Topic');
      expect(moveButton().onPressed, isNotNull);
      await tapButton(tester, 'Move last topic first');
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    },
  );

  testWidgets(
    'requisitions header Select-All shows ShowcaseSelectionBar with true count',
    (tester) async {
      await pumpPage(tester, 'requisitions');
      final table = tester.widget<MzTable>(find.byType(MzTable));
      final totalRows = [
        for (var i = 0; i < table.delegate.rowCount; i++)
          if (table.delegate.rowKindAt(i).isRow) i,
      ].length;
      expect(totalRows, greaterThan(0));

      table.selection!.onChanged!(const MzRowSelectionChange(allExcept: {}));
      await tester.pump();
      expect(find.byType(ShowcaseSelectionBar), findsOneWidget);
      expect(find.text('$totalRows Selected'), findsOneWidget);

      // Excluding one row updates the count accurately.
      final firstKey = table.delegate.rowKey(
        [
          for (var i = 0; i < table.delegate.rowCount; i++)
            if (table.delegate.rowKindAt(i).isRow) i,
        ].first,
      )!;
      table.selection!.onChanged!(MzRowSelectionChange(deselected: [firstKey]));
      await tester.pump();
      expect(find.text('${totalRows - 1} Selected'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    },
  );

  testWidgets('documents header Select-All updates readout selected count', (
    tester,
  ) async {
    await pumpPage(tester, 'documents');
    final table = tester.widget<MzTable>(find.byType(MzTable));
    final total = table.delegate.rowCount;
    expect(total, greaterThan(0));
    table.selection!.onChanged!(const MzRowSelectionChange(allExcept: {}));
    await tester.pump();
    expect(readout('selected:'), contains('selected: $total'));
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets(
    'crew-hours banner date range fits without left clipping at 390x844',
    (tester) async {
      final settings = await pumpPage(
        tester,
        'crew-hours',
        size: const Size(390, 844),
      );
      final titleFinder = find.text('Skyline Towers ◦ Delta Crew (Evening)');
      final dateFinder = find.text('Jul 7, 2023 - Jul 13, 2023');
      expect(titleFinder, findsOneWidget);
      expect(dateFinder, findsOneWidget);

      final titleRect = tester.getRect(titleFinder);
      final dateRect = tester.getRect(dateFinder);
      expect(dateRect.left, greaterThanOrEqualTo(0));
      expect(dateRect.right, lessThanOrEqualTo(390));
      expect(dateRect.top, greaterThanOrEqualTo(titleRect.bottom));
      expect(tester.takeException(), isNull);

      settings.textScale = 1.5;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await unmountPage(tester);
    },
  );
}
