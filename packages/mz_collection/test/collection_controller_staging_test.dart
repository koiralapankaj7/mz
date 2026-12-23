import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

void main() {
  test('bulk staging preserves first admission and live source ownership', () {
    final controller = CollectionController<String>(keyOf: (item) => item);
    final source = controller.sourceItems;
    final input = ['a', 'b', 'a'];
    expect(controller.addAll(input), 2);
    input.clear();
    expect(source, ['a', 'b']);
    controller.root.add('node-only');
    expect(controller.containsKey('node-only'), isFalse);
    controller.applyDiff(removals: ['a'], upserts: ['c']);
    expect(source, ['b', 'c']);
    expect(controller.root.toList(), ['b', 'c']);
    controller.upsertAll(['d', 'b']);
    expect(source, ['b', 'c', 'd']);
    controller.replaceAll(['x', 'y', 'x']);
    expect(source, ['x', 'y']);
    controller.close();
  });

  for (final operation in ['admission', 'diff', 'replacement', 'upsert']) {
    test(
      '$operation preserves changed validation keys without extra callbacks',
      () {
        var reads = 0;
        var changedAt = -1;
        final controller = CollectionController<String>(
          keyOf: (item) => reads++ == changedAt ? 'changed' : item,
        );
        if (operation == 'diff' || operation == 'upsert') {
          controller.addAll(['a', 'b']);
        }
        reads = 0;
        changedAt = switch (operation) {
          'diff' || 'upsert' => 2,
          _ => 4,
        };
        switch (operation) {
          case 'admission':
            controller.addAll(['a', 'b', 'c']);
          case 'diff':
            controller.applyDiff(upserts: ['c']);
          case 'replacement':
            controller.replaceAll(['a', 'b', 'c']);
          case 'upsert':
            controller.upsertAll(['c']);
        }
        expect(controller['changed'], 'b');
        expect(controller.containsKey('b'), isFalse);
        expect(controller.sourceItems, ['a', 'b', 'c']);
        // Section key indexes are built lazily, so the structure build reads
        // no keys.
        expect(reads, (operation == 'upsert' || operation == 'diff') ? 4 : 6);
        controller.close();
      },
    );
  }

  test('validation collision retains committed source, selection and root', () {
    var reads = 0;
    var collideAt = -1;
    final controller = CollectionController<String>(
      keyOf: (item) => reads++ == collideAt ? 'a' : item,
    );
    controller.addAll(['old']);
    controller.selection.select('old');
    final previous = controller.root;
    reads = 0;
    collideAt = 4;
    expect(() => controller.replaceAll(['a', 'b', 'c']), throwsArgumentError);
    expect(controller.sourceItems, ['old']);
    expect(controller['old'], 'old');
    expect(identical(controller.root, previous), isTrue);
    expect(controller.selection.isSelected('old'), isTrue);
    expect(reads, 5);
    controller.close();
  });

  test('validation failure and reentry cannot publish a staged index', () {
    var reads = 0;
    var failAt = -1;
    var reenterAt = -1;
    late CollectionController<String> controller;
    controller = CollectionController<String>(
      keyOf: (item) {
        final read = reads++;
        if (read == failAt) throw StateError('identity failure');
        if (read == reenterAt) controller.add('nested');
        return item;
      },
    );
    controller.addAll(['old']);
    reads = 0;
    failAt = 5;
    expect(() => controller.replaceAll(['a', 'b', 'c']), throwsStateError);
    expect(controller.sourceItems, ['old']);
    failAt = -1;
    reads = 0;
    reenterAt = 4;
    expect(() => controller.replaceAll(['a', 'b', 'c']), throwsStateError);
    expect(controller.sourceItems, ['old', 'nested']);
    expect(controller.containsKey('a'), isFalse);
    controller.close();
  });

  test(
    'nullable staged entities keep occupied identities and source order',
    () {
      final controller = CollectionController<String?>(
        keyOf: (item) => item ?? 'null',
      );
      expect(controller.addAll([null, 'a', null]), 2);
      expect(controller.containsKey('null'), isTrue);
      controller.applyDiff(removals: ['a'], upserts: ['b', null]);
      expect(controller.sourceItems, [null, 'b']);
      expect(controller.root.toList(), [null, 'b']);
      controller.close();
    },
  );
}
