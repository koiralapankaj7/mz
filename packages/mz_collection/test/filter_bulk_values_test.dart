import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

void main() {
  test('the bulk methods take values of the type of the filter only', () {
    final filter = Filter<int, String>(id: 'f', test: (_, _) => true);
    addTearDown(filter.dispose);
    expect(filter.setAll, isNot(isA<void Function(Iterable<Object?>)>()));
    expect(filter.addAll, isNot(isA<bool Function(Iterable<Object?>)>()));
    expect(filter.removeAll, isNot(isA<bool Function(Iterable<Object?>)>()));
    expect(filter.replaceAll, isNot(isA<bool Function(Iterable<Object?>)>()));
  });

  group('a filter read from a manager', () {
    late FilterManager<int> manager;
    setUp(() {
      manager = FilterManager<int>(
        filters: [
          Filter<int, String>(
            id: 'f',
            test: (_, _) => true,
            values: const ['a'],
          ),
        ],
      );
      addTearDown(manager.dispose);
    });

    test('takes values without a type', () {
      final filter = manager['f']!..addAll(['b']);
      expect(filter.values, {'a', 'b'});
      expect(filter.removeAll(['a']), isTrue);
      expect(filter.replaceAll(['c']), isTrue);
      filter.setAll(['d', 'e']);
      expect(filter.values, {'d', 'e'});
    });

    test('keeps its values when one of the new ones has another type', () {
      final filter = manager['f']!;
      expect(() => filter.setAll(['b', 1]), throwsA(isA<TypeError>()));
      expect(() => filter.addAll(['b', 1]), throwsA(isA<TypeError>()));
      expect(() => filter.replaceAll(['b', 1]), throwsA(isA<TypeError>()));
      expect(filter.values, {'a'});
    });
  });

  // A release build for the web leaves out the checks of parameters.
  test('one value of another type changes no filter of a manager', () {
    for (final singleSelect in [true, false]) {
      final filter = Filter<int, String>(
        id: 'f',
        test: (_, _) => true,
        values: const ['a'],
        singleSelect: singleSelect,
      );
      final manager = FilterManager<int>(filters: [filter]);
      addTearDown(manager.dispose);
      final Object? value = 1;
      expect(() => manager['f']!.add(value), throwsA(isA<TypeError>()));
      expect(() => manager['f']!.toggle(value), throwsA(isA<TypeError>()));
      expect(filter.values, {'a'});
    }
  });

  test('random bulk changes select and tell what a plain set does', () {
    for (final seed in fuzzSeeds(100)) {
      final random = math.Random(seed);
      final single = random.nextBool();
      final filter = Filter<int, int>(
        id: 'f',
        test: (_, _) => true,
        singleSelect: single,
      );
      var told = 0;
      filter.addChangeListener(() => told++);
      var model = <int>[];
      for (var step = 0; step < 30; step++) {
        final values = [
          for (var i = random.nextInt(4); i > 0; i--) random.nextInt(5),
        ];
        final kept = values.isEmpty ? values : [values.last];
        final before = {...model};
        final method = random.nextInt(4);
        told = 0;
        final changed = switch (method) {
          0 => filter.addAll(values),
          1 => filter.removeAll(values),
          2 => filter.replaceAll(values),
          _ => () {
            filter.setAll(values);
            return null;
          }(),
        };
        model = switch (method) {
          0 when single => kept.isEmpty ? model : kept,
          0 => {...model, ...values}.toList(),
          1 => [
            for (final value in model)
              if (!values.contains(value)) value,
          ],
          _ => single ? kept : {...values}.toList(),
        };
        final differs =
            before.length != model.length || !before.containsAll(model);
        if (method == 2 && !differs) model = [...before];
        final reason = 'seed $seed, step $step';
        expect(filter.values.toList(), model, reason: reason);
        expect(changed, method == 3 ? null : differs, reason: reason);
        expect(told, method == 3 || differs ? 1 : 0, reason: reason);
      }
      filter.dispose();
    }
  });
}
