import 'package:flutter_test/flutter_test.dart';
// The rebuilt table's rows, as mz_table's own tests read them.
// ignore: implementation_imports
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table_example/data/employee.dart';

import '../page_test_utils.dart';

void main() {
  testWidgets('row spans: rows start sorted by department and city; group '
      'rows come with a grouping', (tester) async {
    await pumpPage(tester, 'row-spans');
    final shown = shownItems<Employee>();
    for (var i = 1; i < shown.length; i++) {
      final a = shown[i - 1];
      final b = shown[i];
      final c = a.department.compareTo(b.department);
      expect(c < 0 || (c == 0 && a.city.compareTo(b.city) <= 0), isTrue);
    }
    await choose(tester, 'None', 'Level');
    expect(groupRows, findsWidgets);
    expect(find.textContaining('Level'), findsWidgets);
    await unmountPage(tester);
  });

  testWidgets('column spans: note rows and a total row', (tester) async {
    await pumpPage(tester, 'column-spans', rowCount: 12);
    final shown = shownItems<Employee>();
    expect(shown, hasLength(13));
    expect(shown.last.id, -1);
    final notes = shown.where((e) => e.note.isNotEmpty).length;
    expect(notes, greaterThan(0));
    expect(find.textContaining('Note on '), findsNWidgets(notes));
    await tester.tap(find.text('Full-width note rows'));
    await tester.pump();
    expect(find.textContaining('Note on '), findsNothing);
    await unmountPage(tester);
  });

  testWidgets('column spans: merged City and Country, the total label over '
      'ID and Name, and the band over the header', (tester) async {
    await pumpPage(tester, 'column-spans', rowCount: 12);
    final rows = [
      for (final e
          in find
              .byElementPredicate((e) => e.renderObject is RenderMzTableRow)
              .evaluate())
        e.renderObject! as RenderMzTableRow,
    ];
    RenderMzTableRow only(MzTableRowRole role) =>
        rows.singleWhere((r) => r.role == role);
    final header = only(MzTableRowRole.header).debugCellRects;
    double width(String id) => header[id]!.width;
    // The band's spans sum the widths of the columns under them.
    final band = only(MzTableRowRole.footer).debugCellRects;
    expect(band['place']!.width, width('city') + width('country'));
    expect(band['person']!.width, width('id') + width('name'));

    final shown = shownItems<Employee>();
    final data = [
      for (final r in rows)
        if (r.role == MzTableRowRole.data) r,
    ];
    final remote = shown.where((e) => e.remote).toList();
    expect(remote, isNotEmpty);
    var totals = 0;
    for (final r in data) {
      final texts = r.debugCellTexts;
      final city = texts['city'];
      if (texts['id'] case final id? when id.startsWith('Total salary')) {
        totals++;
        expect(id, 'Total salary of 12 employees');
        expect(r.debugCellRects['id']!.width, width('id') + width('name'));
      } else if (city != null && city.contains(', ')) {
        // A remote employee: City spans Country.
        expect(
          r.debugCellRects['city']!.width,
          width('city') + width('country'),
        );
        expect(r.debugCellRects['country'], isNull);
      }
    }
    expect(totals, 1);
    expect(
      data.where((r) => r.debugCellTexts['city']?.contains(', ') ?? false),
      hasLength(remote.length),
    );
    await unmountPage(tester);
  });
}
