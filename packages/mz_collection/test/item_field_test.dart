import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

class _Id {
  const _Id(this.value);
  final int value;
}

void main() {
  const same = <(Object?, Object?)>[
    (null, null),
    (1, 1.0),
    (0.0, -0.0),
    (double.nan, double.nan),
    ('a', 'a'),
  ];
  const different = <(Object?, Object?)>[
    (null, 0),
    (double.nan, 1.0),
    ('a', 'A'),
    ([1], [2]),
    ([1], [1, 2]),
    (
      [1, 2],
      [2, 1],
    ),
    ([1], {1}),
    ({1}, {2}),
    ({'a': 1}, {'a': 2}),
    ({'a': null}, {'b': null}),
  ];

  test('a field keeps its value when it gets an equal one', () {
    for (final (a, b) in same) {
      expect(ItemField.areSame(a, b), isTrue, reason: '$a and $b');
    }
    for (final (a, b) in different) {
      expect(ItemField.areSame(a, b), isFalse, reason: '$a and $b');
      expect(ItemField.areSame(b, a), isFalse, reason: '$b and $a');
    }
  });

  test('or a list, set or map with the same content', () {
    List<Object?> make() => [
      1,
      double.nan,
      {'b', 'a'},
      {
        'tags': ['x', null],
      },
    ];
    expect(ItemField.areSame(make(), make()), isTrue);
    expect(ItemField.areSame({'a', 'b'}, {'b', 'a'}), isTrue);
    expect(ItemField.areSame(make(), make()..removeLast()), isFalse);
  });

  test('but only the very same object of a class without its own ==', () {
    final id = _Id(int.parse('1'));
    expect(ItemField.areSame(id, id), isTrue);
    expect(ItemField.areSame(id, _Id(id.value)), isFalse);
  });

  test('an edit that puts an equal list into a field is no step', () {
    final field = ItemField<List<List<String>>>(
      id: 'tags',
      read: (row) => row[1],
      write: (row, value) => [row[0], value! as List<String>],
    );
    final rows =
        CollectionController<List<List<String>>>(
          keyOf: (row) => row[0].single,
        )..add([
          ['0'],
          ['x', 'y'],
        ]);
    addTearDown(rows.dispose);
    final edits = CollectionEdits(rows);
    addTearDown(edits.dispose);
    bool set(List<String> tags) =>
        edits.setFields([FieldChange('0', field, tags)]);
    expect(set(['x', 'y']), isFalse);
    expect(set(['x']), isTrue);
    set(['x', 'y']);
    expect(edits.isDirty, isFalse);
  });
}
