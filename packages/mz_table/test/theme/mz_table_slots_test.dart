// MzTableSlots (theme/mz_table_slots.dart): the looks of the table's built-in
// UI as an inherited widget (D11, the ScrollConfiguration precedent),
// replacing the legacy theme's `slots` (legacy theme/mz_table_slots_test:
// a slot of the app's own wins, merge keeps the outer ones, a new slot
// tells the tables). The slots' own uses are tested where they show:
// columns/mz_column_menu_test, cells/mz_cell_tooltips_test,
// rows/mz_row_swiping_test, editing/mz_cell_editors_date_test. A route a
// table opens carries its slots and its strings (InheritedTheme.capture, as
// the legacy theme and localizations did; legacy
// test/legacy/theme/mz_table_slots_navigator_test.dart's carried looks).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/table_harness.dart';

class _Words extends DefaultMzTableLocalizations {
  const _Words();

  @override
  String get sortAscending => 'Up';
}

class _WordsDelegate extends LocalizationsDelegate<MzTableLocalizations> {
  const _WordsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture(const _Words());

  @override
  bool shouldReload(_WordsDelegate old) => false;
}

Widget _menuA(BuildContext context, MzColumnMenuDetails details) =>
    const SizedBox();
Widget _menuB(BuildContext context, MzColumnMenuDetails details) =>
    const SizedBox();
Widget _tip(BuildContext context, String message) => Text(message);
Future<DateTime?> _date(BuildContext context, MzDatePickerDetails details) =>
    Future.value();

void main() {
  testWidgets('maybeOf finds the nearest slots, null without', (tester) async {
    MzTableSlots? found;
    final probe = Builder(
      builder: (context) {
        found = MzTableSlots.maybeOf(context);
        return const SizedBox();
      },
    );
    await tester.pumpWidget(probe);
    expect(found, isNull);
    await tester.pumpWidget(
      MzTableSlots(
        tooltipBuilder: _tip,
        child: MzTableSlots(columnMenuBuilder: _menuA, child: probe),
      ),
    );
    expect(found?.columnMenuBuilder, _menuA);
    expect(found?.tooltipBuilder, isNull, reason: 'the nearest wins');
  });

  testWidgets('merge keeps the outer slots it does not set', (tester) async {
    MzTableSlots? found;
    await tester.pumpWidget(
      MzTableSlots(
        tooltipBuilder: _tip,
        showDatePicker: _date,
        columnMenuBuilder: _menuA,
        child: MzTableSlots.merge(
          columnMenuBuilder: _menuB,
          child: Builder(
            builder: (context) {
              found = MzTableSlots.maybeOf(context);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(found?.columnMenuBuilder, _menuB);
    expect(found?.tooltipBuilder, _tip);
    expect(found?.showDatePicker, _date);
    expect(found?.swipeActionsBuilder, isNull);
  });

  testWidgets('a dependent rebuilds only when a slot changes', (tester) async {
    var builds = 0;
    final probe = Builder(
      builder: (context) {
        MzTableSlots.maybeOf(context);
        builds++;
        return const SizedBox();
      },
    );
    Widget slots(MzColumnMenuWidgetBuilder menu) =>
        MzTableSlots(columnMenuBuilder: menu, child: probe);
    await tester.pumpWidget(slots(_menuA));
    await tester.pumpWidget(slots(_menuA));
    expect(builds, 1);
    await tester.pumpWidget(slots(_menuB));
    expect(builds, 2);
  });

  // The dialogs', the panels' and the choice list's slots (stage 7).
  testWidgets('merge keeps and a change tells the dialog and panel slots', (
    tester,
  ) async {
    Future<void> filter(BuildContext c, MzColumnFilterDetails d) async {}
    Future<void> box(BuildContext c, MzColumnFilterField f) async {}
    Widget look(BuildContext c, MzFilterBoxDetails d) => d.child;
    Widget chooser(BuildContext c, MzColumnPanelDetails d) => const SizedBox();
    Widget panel(BuildContext c, MzColumnPanelDetails d) => const SizedBox();
    Future<void> sheet(BuildContext c, MzSideSheetDetails d) async {}
    Widget choices(BuildContext c, MzChoicePickerDetails d) => const SizedBox();
    Widget chip(BuildContext c, MzGroupChipDetails d) => const SizedBox();
    MzTableSlots? found;
    var builds = 0;
    final probe = Builder(
      builder: (context) {
        found = MzTableSlots.maybeOf(context);
        builds++;
        return const SizedBox();
      },
    );
    Widget slots({MzGroupChipBuilder? groupChip}) => MzTableSlots(
      showFilterDialog: filter,
      showFilterBox: box,
      filterBoxBuilder: look,
      columnChooserBuilder: chooser,
      columnPanelBuilder: panel,
      showSideSheet: sheet,
      choicePickerBuilder: choices,
      groupChipBuilder: groupChip ?? chip,
      child: MzTableSlots.merge(tooltipBuilder: _tip, child: probe),
    );
    await tester.pumpWidget(slots());
    expect(found?.showFilterDialog, filter);
    expect(found?.showFilterBox, box);
    expect(found?.filterBoxBuilder, look);
    expect(found?.columnChooserBuilder, chooser);
    expect(found?.columnPanelBuilder, panel);
    expect(found?.showSideSheet, sheet);
    expect(found?.choicePickerBuilder, choices);
    expect(found?.groupChipBuilder, chip);
    expect(found?.tooltipBuilder, _tip);
    final before = builds;
    Widget otherChip(BuildContext c, MzGroupChipDetails d) => const Text('');
    await tester.pumpWidget(slots(groupChip: otherChip));
    expect(builds, before + 1);
    expect(found?.groupChipBuilder, otherChip);
  });

  test('the date picker details are a value', () {
    expect(
      MzDatePickerDetails(
        initialDate: DateTime(2024, 2),
        firstDate: DateTime(2024),
        lastDate: DateTime(2025),
      ),
      MzDatePickerDetails(
        initialDate: DateTime(2024, 2),
        firstDate: DateTime(2024),
        lastDate: DateTime(2025),
      ),
    );
  });

  testWidgets('a dialog opened from a table carries its slots and strings', (
    tester,
  ) async {
    late BuildContext cell;
    await pumpTable(
      tester,
      Builder(
        builder: (context) => Localizations.override(
          context: context,
          delegates: const [_WordsDelegate()],
          child: MzTableSlots(
            tooltipBuilder: _tip,
            child: MzTable.builder(
              rowCount: 1,
              columns: [
                MzColumn(
                  id: 'a',
                  cellBuilder: (context, _) {
                    cell = context;
                    return const SizedBox.expand();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    late BuildContext inDialog;
    unawaited(
      showDialog<void>(
        context: cell,
        builder: (context) {
          inDialog = context;
          return const SizedBox();
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(MzTableSlots.maybeOf(inDialog)?.tooltipBuilder, same(_tip));
    expect(MzTableLocalizations.of(inDialog).sortAscending, 'Up');
  });

  test('slot detail value classes construct, compare, and hash cleanly', () {
    final field = MzColumnFilterField(
      column: const MzColumn(id: 'a', title: 'A'),
      kind: MzFilterInputKind.text,
      input: null,
      onChanged: (_) {},
      values: () => const [],
      label: 'Filter A',
    );
    final filter = MzFilterBoxDetails(
      field: field,
      hint: 'Search',
      empty: true,
      child: const SizedBox(),
    );
    expect((filter.hint, filter.empty), ('Search', true));
    final editor = MzCellEditorBoxDetails(
      kind: MzCellEditorKind.text,
      focused: [true].single,
      child: const SizedBox(),
    );
    expect((editor.kind, editor.focused), (MzCellEditorKind.text, true));
    final d1 = MzDatePickerDetails(
      initialDate: DateTime(2026),
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    final d2 = MzDatePickerDetails(
      initialDate: DateTime(2026),
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    expect(d1, d2);
    expect(d1.hashCode, d2.hashCode);
    expect(d1.valueOn(DateTime(2026, 5, 9)), DateTime(2026, 5, 9));
    final choice = MzChoicePickerDetails(
      labels: const ['X', 'Y'],
      current: 0,
      onPicked: (_) {},
    );
    expect(choice.labels, ['X', 'Y']);
    expect(choice.current, 0);
  });
}
