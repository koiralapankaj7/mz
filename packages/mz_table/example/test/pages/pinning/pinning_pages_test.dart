import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';

import '../page_test_utils.dart';

void main() {
  testWidgets('the scroll areas page scrolls its body on a phone', (
    tester,
  ) async {
    await pumpPage(tester, 'scroll-areas', size: const Size(390, 844));
    final table = tester.widget<MzTable>(find.byType(MzTable));
    // The table's columns solved at its width, as the table plans them.
    final result = MzColumnPlan(
      table.columns,
      pinning: table.pinning,
    ).solve(tester.getSize(find.byType(MzTable)).width);
    // The columns the budget releases (ID, Name) and the rest scroll in
    // the body, so it keeps room.
    expect(
      result.viewportWidth -
          result.leadingPinnedWidth -
          result.trailingPinnedWidth,
      greaterThanOrEqualTo(120),
    );
    expect(result.bodyIds.take(2), ['id', 'name']);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  for (final id in [
    'pin-sides',
    'scrolled-past-pins',
    'pin-budget',
    'width-pins',
    'pinned-rows',
    'scrollbars',
  ]) {
    testWidgets(
      '$id takes a click and the arrow keys',
      (tester) => exercisePage(tester, id),
    );
  }

  testWidgets('the pin sides page unpins every column', (tester) async {
    await pumpPage(tester, 'pin-sides');
    expect(readout('plan.solve'), contains('leading: ID, Name ('));
    expect(readout('plan.solve'), contains('trailing: Status ('));
    await tapButton(tester, 'Unpin all');
    expect(readout('plan.solve'), contains('leading: - (0 px)'));
    expect(readout('plan.solve'), contains('trailing: - (0 px)'));
    await unmountPage(tester);
  });

  testWidgets('the scrolled-past pins page sets and clears them', (
    tester,
  ) async {
    await pumpPage(tester, 'scrolled-past-pins');
    expect(
      readout('plan.solve'),
      contains('leadingWhenScrolledPast: Department, City'),
    );
    await tapButton(tester, 'None scrolled-past');
    expect(readout('plan.solve'), contains('leadingWhenScrolledPast: -'));
    expect(readout('plan.solve'), contains('trailingWhenScrolledPast: -'));
    await unmountPage(tester);
  });

  testWidgets('the pin budget page releases more pins as the table narrows, '
      'in the frame it narrows', (tester) async {
    await pumpPage(tester, 'pin-budget');
    expect(readout('released:'), isNot(contains('Email -> none')));
    tester.view.physicalSize = const Size(700, 900);
    await tester.pump();
    expect(readout('released:'), contains('Email -> none'));
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('the width pins page drops its pins below the threshold', (
    tester,
  ) async {
    await pumpPage(tester, 'width-pins');
    expect(readout('plan.solve'), startsWith('pins ON'));
    expect(readout('plan.solve'), contains('leading: ID, Name ('));
    tester.view.physicalSize = const Size(700, 900);
    await tester.pump();
    expect(readout('plan.solve'), startsWith('pins OFF'));
    expect(readout('plan.solve'), contains('leading: - (0 px)'));
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('the pinned rows page pins a tapped row under the totals', (
    tester,
  ) async {
    await pumpPage(tester, 'pinned-rows');
    final before = shownItems<Employee>();
    expect(before.first.name, 'Total (20)');
    final tapped = before[3];
    await tester.tapAt(
      tester.getCenter(rowOf(tapped)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(kDoubleTapTimeout);
    expect(
      [for (final e in shownItems<Employee>().take(2)) e.id],
      [before.first.id, tapped.id],
    );
    await unmountPage(tester);
  });

  testWidgets('the scrollbars page hides the vertical scrollbar', (
    tester,
  ) async {
    await pumpPage(tester, 'scrollbars');
    // The bars that show: the rebuilt table also mounts an empty (zero
    // width) bar for each pinned side, which a scroll area would use.
    int bars() => find
        .descendant(
          of: anyTable,
          matching: find.byWidgetPredicate((w) => w is RawScrollbar),
        )
        .evaluate()
        .where((e) => !tester.getRect(find.byWidget(e.widget)).isEmpty)
        .length;
    expect(bars(), 2);
    // The first Show switch is the vertical scrollbar's.
    await tester.tap(find.byKey(const ValueKey('switch-Show')).first);
    await tester.pump();
    expect(bars(), 1);
    await unmountPage(tester);
  });

  testWidgets('pinned-rows keeps usable table height at 1440x360', (
    tester,
  ) async {
    await pumpPage(tester, 'pinned-rows', size: const Size(1440, 360));
    expect(
      tester.getSize(find.byType(MzTable)).height,
      greaterThanOrEqualTo(280),
    );
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });
}
