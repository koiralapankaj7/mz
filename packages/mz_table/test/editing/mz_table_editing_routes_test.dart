// What an edit leaves in its cell follows from what the user did, not from
// what the editor shows: a cell opened and left keeps its stored value, for
// each kind of column, each way in and each way out.

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_routes.dart';

/// Whether [out] leaves the open editor of [page]: Up and Down stay in a row
/// edit, and outside one Enter toggles a checkbox and opens a picker.
bool _leaves(EditPage page, WayOut out) => switch (out) {
  WayOut.arrowDown => page.mode != MzEditMode.row,
  WayOut.enter => page.mode == MzEditMode.row || page.canType,
  _ => true,
};

/// What [page] did with an edit of row 2 that should have changed nothing.
List<String> _changes(EditPage page) => [
  for (final row in page.rows)
    if (!sameStored(row['x'], page.stored) ||
        row['p'] != 'p${row['id']}' ||
        row['z'] != 'z${row['id']}')
      'wrote $row',
  for (final end in page.ends)
    if (end.columnId == 'x' &&
        !(sameStored(end.value, page.stored) &&
            sameStored(end.oldValue, page.stored)))
      'reported $end',
  for (final end in page.rowEnds)
    if (end.values.isNotEmpty) 'reported $end',
];

void main() {
  for (final (m, mode) in [MzEditMode.cell, MzEditMode.row].indexed) {
    // Each kind goes out every way, in both modes, with the Material slots in
    // one of them. The ways in shift from kind to kind, so that all kinds
    // together take each way in with each way out.
    for (final (index, kind) in editKinds.indexed) {
      final material = (index + m).isOdd;
      testWidgets('${mode.name} mode${material ? ', material' : ''}: a cell '
          'left as it was found keeps its value, ${kind.name}', (tester) async {
        final page = EditPage(
          tester,
          kind.column,
          stored: kind.stored,
          mode: mode,
          material: material,
        );
        await page.pump();
        final wrong = <String>[];
        // The page is gone after the last one.
        for (final (step, out) in WayOut.values.indexed) {
          await page.reset();
          final into = WayIn.values[(index + step) % WayIn.values.length];
          await page.open(into);
          if (!_leaves(page, out)) continue;
          final typed = (step + m).isOdd && page.canType;
          if (typed) {
            final text = page.draft.text!.text;
            await page.type('${text}1');
            await page.type(text);
          }
          await page.leave(out);
          final route = '$into${typed ? ', type and delete back' : ''}, $out';
          wrong.addAll([
            for (final change in _changes(page)) '$route: $change',
            if (out != WayOut.unmount && page.isOpen())
              '$route: still open, ${page.draft.error}',
          ]);
        }
        await page.close();
        expect(wrong, isEmpty, reason: wrong.join('\n'));
      });
    }
  }
}
