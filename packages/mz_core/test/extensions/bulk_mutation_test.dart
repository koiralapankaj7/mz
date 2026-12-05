import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

Iterable<int> _failingInput(StateError error) sync* {
  yield 1;
  throw error;
}

void main() {
  test('removal supports its own target as input in both modes', () {
    for (final first in [false, true]) {
      final values = [1, 2, 1, 3];
      values.removeAll(values, firstOccurrences: first);
      expect(values, isEmpty);
    }
  });

  test('lazy aliased removal snapshots before changing storage', () {
    for (final first in [false, true]) {
      final values = [1, 2, 3, 2, 4];
      values.removeAll(
        values.where((value) => value.isEven),
        firstOccurrences: first,
      );
      expect(values, [1, 3]);
    }
  });

  test('replacement snapshots a lazy aliased source before appending', () {
    final values = [1, 2];
    values.replaceAll(values.map((value) => value + 1));
    expect(values, [1, 2, 3]);
  });

  test(
    'source traversal failure does not partially apply either operation',
    () {
      for (final remove in [false, true]) {
        final values = [1, 2, 3];
        final error = StateError('input');
        expect(
          () => remove
              ? values.removeAll(_failingInput(error))
              : values.replaceAll(_failingInput(error)),
          throwsA(same(error)),
        );
        expect(values, [1, 2, 3]);
      }
    },
  );

  test('duplicate requests preserve first-occurrence multiplicity', () {
    final values = [1, 2, 1, 3, 1, 4]..removeAll([1, 1]);
    expect(values, [2, 3, 1, 4]);
  });

  test('all-occurrence compaction preserves nullable survivor identity', () {
    final first = Object();
    final last = Object();
    final values = [first, null, last, null]
      ..removeAll([null], firstOccurrences: false);
    expect(values.length, 2);
    expect(values.first, same(first));
    expect(values.last, same(last));
  });

  test('missing all-occurrence removal does not write immutable storage', () {
    final values = List<int>.unmodifiable([1, 2])
      ..removeAll([3], firstOccurrences: false);
    expect(values, [1, 2]);
    expect(
      () => values.removeAll([1], firstOccurrences: false),
      throwsUnsupportedError,
    );
  });

  test('bulk input is traversed exactly once', () {
    for (final remove in [false, true]) {
      var traversals = 0;
      Iterable<int> input() sync* {
        traversals++;
        yield 1;
        yield 4;
      }

      final values = [1, 2, 3];
      if (remove) {
        values.removeAll(input(), firstOccurrences: false);
      } else {
        values.replaceAll(input());
      }
      expect(traversals, 1);
      expect(values, remove ? [2, 3] : [1, 2, 3, 4]);
    }
  });
}
