// The Excel-style value filter's values and rules
// (filtering/mz_value_checklist.dart): a column's values from the app's
// counts (`MzTableFiltering.countsFor`), in the app's order, with
// "(Blanks)" for null and blank text, the search box's narrowing, select
// all, the values a checklist keeps and the input it reports, and the
// "contains" box past maxValues.
//
// Ported from the legacy test/legacy/filtering/mz_value_checklist_test.dart.
// Contract change (D7, blueprint 7 stage 7): the checklist dialog, its
// layout at text scales and screen sizes and its Tab order are the
// Material slot opened from the column menu (stage 7); here the rules the
// dialog applies are checked on their own, case by case.

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/filtering/mz_value_checklist.dart'
    show mzIsBlankFilterValue;

const List<String?> _cities = ['Oslo', 'Oslo', 'Rome', 'Paris', null, ''];

/// The rows' cities, counted as an app counts them.
Map<Object?, int> _counts(Iterable<Object?> values) {
  final counts = <Object?, int>{};
  for (final value in values) {
    counts[value] = (counts[value] ?? 0) + 1;
  }
  return counts;
}

final _city = MzColumn(id: 'city', title: 'City', text: (i) => '${_cities[i]}');

MzColumnFilterDetails _details({
  MzColumnFilterInput? input,
  Map<Object?, int>? counts,
  MzValueChecklist checklist = const MzValueChecklist(),
  List<MzColumnFilterInput>? reports,
}) => MzColumnFilterDetails.of(
  MzColumnFilterField(
    column: _city,
    kind: MzFilterInputKind.set,
    input: input,
    onChanged: (input) => reports?.add(input),
    values: () => null,
    label: 'Filter City',
  ),
  title: 'Filter City',
  checklist: checklist,
  counts: counts ?? _counts(_cities),
);

void main() {
  test('lists values with counts, blanks and select all', () {
    final details = _details();
    final entries = details.entries('(Blanks)');
    expect(
      {for (final e in entries) e.label: e.count},
      {'(Blanks)': 2, 'Oslo': 2, 'Rome': 1, 'Paris': 1},
    );
    // null and the empty text are one "(Blanks)" entry, listed first.
    expect(entries.first.values, [null, '']);
    // Every value checked: no filter.
    for (final entry in entries) {
      expect(entry.isChecked(details.checked), isTrue, reason: entry.label);
    }
    expect(MzColumnFilterDetails.kept(entries, entries, details.checked), null);
  });

  test('lists the values in the order the app gives them', () {
    final entries = _details(counts: {'Rome': 1, 'Oslo': 2, 'Paris': 1})
        .entries('(Blanks)');
    expect([for (final e in entries) e.label], ['Rome', 'Oslo', 'Paris']);
  });

  test('counts follow the other filters, not the column own', () {
    // The app counts Dev's rows (Oslo, null and ''): Rome and Paris are
    // not among them; the column's own filter keeps Oslo.
    final details = _details(
      input: const MzColumnFilterInput(columnId: 'city', values: {'Oslo'}),
      counts: _counts(['Oslo', null, '']),
    );
    final entries = details.entries('(Blanks)');
    expect(
      {for (final e in entries) e.label: e.count},
      {'(Blanks)': 2, 'Oslo': 1},
    );
    expect(entries[1].isChecked(details.checked), isTrue);
    // Unchecked by the city filter, but still listed with its count.
    expect(entries[0].isChecked(details.checked), isFalse);
  });

  test('the search box narrows the list and the applied values', () {
    final details = _details();
    final entries = details.entries('(Blanks)');
    final shown = [
      for (final e in entries)
        if (e.matches(' O ')) e,
    ];
    expect([for (final e in shown) e.label], ['Oslo', 'Rome']);
    // Like Excel: applying a search keeps the checked values it shows.
    expect(MzColumnFilterDetails.kept(entries, shown, details.checked), {
      'Oslo',
      'Rome',
    });
  });

  test('select all clears and checks the shown values', () {
    final details = _details();
    final entries = details.entries('(Blanks)');
    final checked = {...details.checked}
      ..removeAll([for (final e in entries) ...e.values]);
    expect(entries[1].isChecked(checked), isFalse);
    checked.add('Paris');
    expect(MzColumnFilterDetails.kept(entries, entries, checked), {'Paris'});
  });

  test('unchecking (Blanks) drops null and empty values', () {
    final details = _details();
    final entries = details.entries('(Blanks)');
    final checked = {...details.checked}..removeAll(entries.first.values);
    expect(MzColumnFilterDetails.kept(entries, entries, checked), {
      'Oslo',
      'Rome',
      'Paris',
    });
    // Every value checked again removes the filter.
    checked.addAll(entries.first.values);
    expect(MzColumnFilterDetails.kept(entries, entries, checked), isNull);
  });

  test('the input it reports: text, else the kept values, else none', () {
    final details = _details();
    expect(
      details.inputOf(' Ro ', {}),
      const MzColumnFilterInput(columnId: 'city', text: 'Ro'),
    );
    expect(
      details.inputOf('', {'Oslo'}),
      const MzColumnFilterInput(columnId: 'city', values: {'Oslo'}),
    );
    expect(details.inputOf('', {...details.checked}).isEmpty, isTrue);
  });

  test('more values than maxValues: the contains field', () {
    final details = _details(checklist: const MzValueChecklist(maxValues: 2));
    expect(details.values, isNull);
    expect(details.entries('(Blanks)'), isEmpty);
  });

  test('without a checklist nothing is listed', () {
    final details = MzColumnFilterDetails.of(
      MzColumnFilterField(
        column: _city,
        kind: MzFilterInputKind.text,
        input: const MzColumnFilterInput(columnId: 'city', text: 'Os'),
        onChanged: (_) {},
        values: () => null,
        label: 'Filter City',
      ),
      title: 'Filter City',
    );
    expect(details.values, isNull);
    expect(details.query, 'Os');
  });

  test('blank values are null and blank text', () {
    expect(mzIsBlankFilterValue(null), isTrue);
    expect(mzIsBlankFilterValue(' '), isTrue);
    expect(mzIsBlankFilterValue('a'), isFalse);
    expect(mzIsBlankFilterValue(0), isFalse);
  });

  test('MzValueChecklist compares by value', () {
    expect(
      const MzValueChecklist(maxValues: 3),
      const MzValueChecklist(maxValues: 3),
    );
    expect(() => MzValueChecklist(maxValues: 0), throwsAssertionError);
  });

  test('NaN is one value, however many keys the counts have for it', () {
    final counts = _counts([1.0, double.nan, 2.0, double.nan, double.nan]);
    expect(counts, hasLength(5));
    final details = _details(
      counts: counts,
      checklist: const MzValueChecklist(maxValues: 3),
    );
    final entries = details.entries('(Blanks)');
    expect(
      [for (final e in entries) (e.label, e.count)],
      [('1', 1), ('NaN', 3), ('2', 1)],
    );
    expect(MzColumnFilterDetails.kept(entries, entries, details.checked), null);
  });

  group('regressions & coverage', () {
    test(
      'MzValueChecklist hashCode, debugFillProperties, and NaN matching',
      () {
        const a = MzValueChecklist(maxValues: 5);
        const b = MzValueChecklist(maxValues: 5);
        expect(a.hashCode, b.hashCode);
        expect(a.toString(), contains('maxValues: 5'));

        final numCol = MzColumn(id: 'n', text: (_) => '');
        final details = MzColumnFilterDetails.of(
          MzColumnFilterField(
            column: numCol,
            kind: MzFilterInputKind.set,
            input: null,
            onChanged: (_) {},
            values: () => null,
            label: 'Filter n',
          ),
          title: 'Filter n',
          checklist: const MzValueChecklist(),
          counts: {double.nan: 1, 2.0: 3},
        );
        // All values checked (including NaN) yields empty input (no filter).
        expect(details.inputOf('', {double.nan, 2.0}).isEmpty, isTrue);
        // Unchecking NaN keeps only 2.0.
        expect(details.inputOf('', {2.0}).values, {2.0});
      },
    );
  });
}
