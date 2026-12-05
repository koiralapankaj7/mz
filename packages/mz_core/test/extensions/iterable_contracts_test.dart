import 'dart:collection';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class SinglePass<T> extends IterableBase<T> {
  SinglePass(this.values);
  final List<T> values;
  int traversals = 0;
  @override
  Iterator<T> get iterator {
    if (++traversals != 1) throw StateError('Source traversed again');
    return values.iterator;
  }
}

void main() {
  test('indexed mapping traverses once and calls each index once', () {
    final source = SinglePass([10, 20, 30]);
    final calls = <int>[];
    final result = source.toIndexedMap((index) {
      calls.add(index);
      return index * 2;
    });
    expect(result, {0: 0, 1: 2, 2: 4});
    expect(calls, [0, 1, 2]);
    expect(source.traversals, 1);
  });

  test('empty indexed mapping never invokes the callback', () {
    expect(SinglePass<int>([]).toIndexedMap((_) => fail('callback')), isEmpty);
  });

  test('separator generation snapshots once and retains callback order', () {
    final input = [1, 2, 3, 4];
    final source = SinglePass(input);
    final calls = <int>[];
    final result = withSeparators(source, (index) {
      calls.add(index);
      input.clear();
      return -index - 1;
    });
    expect(result, [1, -1, 2, -2, 3, -3, 4]);
    expect(calls, [2, 1, 0]);
    expect(source.traversals, 1);
    result.add(5);
    expect(result.last, 5);
  });

  test('empty/single and nullable separator results remain growable', () {
    final empty = withSeparators<int>([], (_) => fail('callback'))..add(1);
    expect(empty, [1]);
    final single = withSeparators([1], (_) => fail('callback'))..add(2);
    expect(single, [1, 2]);
    expect(withSeparators<int?>([null, 1], (_) => null), [null, null, 1]);
  });

  test('separator failure preserves independently owned source storage', () {
    final input = [1, 2, 3];
    final error = StateError('separator');
    expect(
      () => withSeparators(input, (_) => throw error),
      throwsA(same(error)),
    );
    expect(input, [1, 2, 3]);
  });

  test('nullable set removal removes a stored null', () {
    final values = <int?>{null, 1};
    expect(values.removeAndReturn(null), isNull);
    expect(values, {1});
  });
}
