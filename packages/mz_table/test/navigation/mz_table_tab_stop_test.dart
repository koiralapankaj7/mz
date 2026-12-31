import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/navigation/mz_table_tab_stop.dart';

import '../support/keys_table.dart';
import '../support/table_harness.dart';

String _text(int row) => '$row';

ScrollPosition _s1Position(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(MzTable),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

double _s1Pixels(WidgetTester tester) => _s1Position(tester).pixels;

void main() {
  group('mz_table_tab_stop_test', () {
    testWidgets('Tab enters at the table node and leaves past it', (
      tester,
    ) async {
      final before = FocusNode(debugLabel: 'before');
      final after = FocusNode(debugLabel: 'after');
      final table = FocusNode(debugLabel: 'table');
      addTearDown(before.dispose);
      addTearDown(after.dispose);
      addTearDown(table.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              Focus(focusNode: before, child: const SizedBox(height: 10)),
              Expanded(
                child: MzTable.builder(
                  rowCount: 3,
                  columns: const [MzColumn(id: 'a', text: _text)],
                  focusNode: table,
                  navigation: const MzTableNavigation.rows(),
                ),
              ),
              Focus(focusNode: after, child: const SizedBox(height: 10)),
            ],
          ),
        ),
      );
      before.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        table.hasPrimaryFocus,
        isTrue,
        reason: '${FocusManager.instance.primaryFocus}',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        after.hasPrimaryFocus,
        isTrue,
        reason: '${FocusManager.instance.primaryFocus}',
      );
    });

    test('oneStop keeps the member that holds the focus, else the stop', () {
      final policy = MzTableTraversalPolicy();
      final a = FocusNode();
      final b = FocusNode();
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      expect(policy.oneStop([a, b], null), [a, b], reason: 'no stop yet');
    });
  });
  group('mz_table_tab_stop_entry_test', () {
    for (final shift in [false, true]) {
      testWidgets('${shift ? 'Shift+' : ''}Tab into a table keeps its scroll', (
        tester,
      ) async {
        final c = MzTableController();
        addTearDown(c.dispose);
        await pumpApp(
          tester,
          Column(
            children: [
              const TextField(key: ValueKey('above')),
              SizedBox(
                width: 350,
                height: 300,
                child: MzTable.builder(
                  rowCount: 200,
                  rowKey: (i) => i,
                  controller: c,
                  columns: keyColumns(['a', 'b']),
                  navigation: const MzTableNavigation.cells(),
                ),
              ),
              const TextField(key: ValueKey('below')),
            ],
          ),
        );
        await tester.tap(find.byKey(ValueKey(shift ? 'below' : 'above')));
        await tester.pump();
        expect(_s1Pixels(tester), 0);
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await key(tester, LogicalKeyboardKey.tab);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(c.cursor.value, isNull);
        expect(_s1Pixels(tester), 0);
        await key(tester, LogicalKeyboardKey.arrowDown);
        expect(c.cursor.value!.rowKey, 0);
        expect(_s1Pixels(tester), 0);
      });
    }
  });

  for (final shift in [false, true]) {
    for (final focusOnEntry in [false, true]) {
      testWidgets('${shift ? 'Shift+' : ''}Tab into a table that is scrolled '
          'keeps its scroll (focusOnEntry: $focusOnEntry)', (tester) async {
        final (before, after) = (FocusNode(), FocusNode());
        addTearDown(before.dispose);
        addTearDown(after.dispose);
        await pumpApp(
          tester,
          Column(
            children: [
              Focus(focusNode: before, child: const SizedBox(height: 10)),
              SizedBox(
                height: 300,
                child: MzTable.builder(
                  rowCount: 200,
                  columns: keyColumns(['a', 'b']),
                  navigation: MzTableNavigation.cells(
                    focusOnEntry: focusOnEntry,
                  ),
                ),
              ),
              Focus(focusNode: after, child: const SizedBox(height: 10)),
            ],
          ),
        );
        _s1Position(tester).jumpTo(500);
        (shift ? after : before).requestFocus();
        await tester.pump();
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await key(tester, LogicalKeyboardKey.tab);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
        expect(before.hasFocus || after.hasFocus, isFalse);
        expect(_s1Pixels(tester), 500);
      });
    }
  }

  group('regressions & coverage', () {
    testWidgets('MzTableTraversalPolicy.of finds scope and oneStop clears '
        'unmounted stop anchor', (tester) async {
      final policy = MzTableTraversalPolicy();
      final detached = FocusNode(debugLabel: 'detached');
      final member = FocusNode(debugLabel: 'member');
      final child = FocusNode(debugLabel: 'child');
      addTearDown(detached.dispose);
      addTearDown(member.dispose);
      addTearDown(child.dispose);
      policy.stop = detached;
      // Detached stop node is cleared so no stale FocusNode is retained.
      expect(policy.oneStop([member], null), [member]);
      expect(policy.stop, isNull);

      MzTableTraversalPolicy? found;
      await pumpApp(
        tester,
        MzTableTabStop(
          policy: policy,
          child: Focus(
            focusNode: member,
            canRequestFocus: false,
            skipTraversal: true,
            child: Focus(
              focusNode: child,
              child: Builder(
                builder: (context) {
                  found = MzTableTraversalPolicy.of(context);
                  return const SizedBox(width: 50, height: 50);
                },
              ),
            ),
          ),
        ),
      );
      expect(found, same(policy));
      // entry() inspects traversalDescendants when container skips traversal.
      expect(policy.entry([member]), same(member));
    });
  });
}
