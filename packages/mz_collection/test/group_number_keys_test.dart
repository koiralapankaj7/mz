import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, num? value});

GroupOption<_Row, num> _byValue() =>
    GroupOption<_Row, num>(id: 'value', valueBuilder: (row) => row.value);

void main() {
  test('equal numbers have one key, and others have their own', () {
    final option = _byValue();
    addTearDown(option.close);
    for (final seed in fuzzSeeds(500)) {
      final random = Random(seed);
      num number() {
        final whole = random.nextInt(4) * pow(10, random.nextInt(18)).toInt();
        final value = random.nextBool() ? whole : -whole;
        return switch (random.nextInt(4)) {
          0 => value,
          1 => value + random.nextInt(4) / 4,
          _ => value.toDouble(),
        };
      }

      final a = number();
      final b = random.nextInt(4) == 0 ? number() : a.toDouble();
      final keys = (option.groupKeyForValue(a), option.groupKeyForValue(b));
      expect(keys.$1 == keys.$2, a == b, reason: 'seed $seed: $a, $b, $keys');
      expect(num.parse(keys.$1!), a, reason: 'seed $seed');
    }
  });

  test('numbers that are not finite have a key each', () {
    final option = _byValue();
    addTearDown(option.close);
    expect(
      [
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ].map(option.groupKeyForValue),
      ['NaN', 'Infinity', '-Infinity'],
    );
  });

  test('a section declared as 1 holds the rows with 1.0', () {
    final group = GroupManager<_Row>(options: [_byValue()]);
    final collection =
        CollectionController<_Row>(keyOf: (row) => row.id, group: group)
          ..declareSection([1], totalCount: 2)
          ..addAll([
            (id: 'a', value: 1.0),
            (id: 'b', value: 1),
            (id: 'c', value: 0.0),
            (id: 'd', value: -0.0),
          ]);
    addTearDown(() {
      collection.dispose();
      group.close();
    });
    expect(
      [
        for (final section in collection.root.children)
          [for (final row in section) row.id],
      ],
      [
        ['a', 'b'],
        ['c', 'd'],
      ],
    );
  });

  test('each value of an item with many has the key of its number', () {
    final option = GroupOption<_Row, num>.multi(
      id: 'value',
      valuesBuilder: (_) => [1, 1.0, 2.5],
    );
    addTearDown(option.close);
    const row = (id: 'a', value: null);
    expect(option.groupKeysFor(row), ['1', '2.5']);
    expect(option.groupEntriesFor(row), [('1', 1), ('2.5', 2.5)]);
  });
}
