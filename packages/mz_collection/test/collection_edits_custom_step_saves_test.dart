// A custom step between two edits of a field that are being saved.

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, int a});

final _a = ItemField<_Row>(
  id: 'a',
  read: (row) => row.a,
  write: (row, value) => (id: row.id, a: value! as int),
);

void main() {
  for (final writes in [false, true]) {
    test('undo passes the refused edit below a custom step that '
        '${writes ? 'writes the field' : 'leaves the field'}', () async {
      final rows = CollectionController<_Row>(keyOf: (row) => row.id)
        ..add((id: '0', a: 0));
      final sent = <FieldChange<_Row>>[];
      void set(int value) => rows.update('0', (row) => _a.write(row, value));
      final edits = CollectionEdits(
        rows,
        write: (changes) {
          sent.addAll(changes);
          set(changes.single.value! as int);
        },
      );
      addTearDown(rows.dispose);
      addTearDown(edits.dispose);
      edits.setFields([FieldChange('0', _a, 1)]);
      if (writes) set(5);
      edits
        ..record(
          undo: () => writes ? set(1) : null,
          redo: () => writes ? set(5) : null,
        )
        ..setFields([FieldChange('0', _a, 7)])
        ..forget([sent[0]], restore: () {})
        ..settle([sent[1]], isStored: true);
      expect(rows['0']!.a, 7);
      await edits.undo();
      expect(rows['0']!.a, writes ? 5 : 0);
    });
  }
}
