// A nullable T's null item is an item like any other: every keyed
// operation finds it by its key, as it finds a non-null item.
import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

/// The null item's key is `~`; the string `'~'` shares it, so an update can
/// replace the null item by a non-null one (and back).
String _key(String? s) => s ?? '~';

CollectionController<String?> _controller(
  List<String?> items, {
  GroupManager<String?>? group,
  DataLoader<String?>? dataLoader,
}) {
  final controller = CollectionController<String?>(
    keyOf: _key,
    group: group,
    dataLoader: dataLoader,
  )..addAll(items);
  addTearDown(controller.dispose);
  return controller;
}

GroupManager<String?> _byPresence() {
  final group = GroupManager<String?>(
    options: [
      GroupOption<String?, String>(
        id: 'presence',
        valueBuilder: (s) => s == null ? 'none' : 'some',
      ),
    ],
  );
  addTearDown(group.close);
  return group;
}

/// A tree of strings `key>parent` (or `key` for a root); the null item is
/// `~`, a root unless [nullParent] is given. Items starting with `c` are
/// children of the null item.
CollectionController<String?> _tree(
  List<String?> items, {
  String? nullParent,
  FilterManager<String?>? filter,
}) {
  final controller = CollectionController<String?>(
    keyOf: (s) => s == null ? '~' : s.split('>').first,
    parentKeyOf: (s) {
      if (s == null) return nullParent;
      final parts = s.split('>');
      return parts.length > 1 ? parts[1] : null;
    },
    initiallyExpanded: true,
    filter: filter,
  )..addAll(items);
  addTearDown(controller.dispose);
  return controller;
}

/// Visible rows of a tree as `key@depth`.
List<String> _rows(CollectionController<String?> controller) {
  final projection = CollectionProjection<String?>(controller: controller);
  addTearDown(projection.dispose);
  return [
    for (var i = 0; i < projection.totalSlots; i++)
      [
        controller.keyOf(projection.getItem(i)),
        projection.treeAt(i)!.depth,
      ].join('@'),
  ];
}

void main() {
  group('CollectionController<String?> finds its null item by key', () {
    test('remove removes it', () {
      final controller = _controller(['a', null, 'b']);
      controller.remove('~');
      expect(controller.containsKey('~'), isFalse);
      expect(controller.sourceItems, ['a', 'b']);
      expect(controller.length, 2);
    });

    test('update replaces it, and an item by it', () {
      final controller = _controller(['a', null, 'b'])..update('~', (_) => '~');
      expect(controller.sourceItems, ['a', '~', 'b']);
      controller.update('~', (_) => null);
      expect(controller.sourceItems, ['a', null, 'b']);
      expect(controller.containsKey('~'), isTrue);
    });

    test('upsert updates it instead of adding it again', () {
      final controller = _controller(['a', null, 'b']);
      expect(controller.upsert(null), isFalse);
      expect(controller.sourceItems, ['a', null, 'b']);
      expect(controller.upsert('~'), isFalse);
      expect(controller.sourceItems, ['a', '~', 'b']);
    });

    test('upsertAll updates it instead of adding it again', () {
      final controller = _controller(['a', null, 'b']);
      expect(controller.upsertAll([null, 'c']), 1);
      expect(controller.sourceItems, ['a', null, 'b', 'c']);
      expect(controller.upsertAll(['~']), 0);
      expect(controller.sourceItems, ['a', '~', 'b', 'c']);
    });

    test('applyDiff updates it in place and in a rebuild', () {
      final controller = _controller(['a', null, 'b', 'c', 'd'])
        ..applyDiff(upserts: ['~']);
      expect(controller.sourceItems, ['a', '~', 'b', 'c', 'd']);
      // One stored item: too many updates to patch, so a rebuild.
      final single = _controller(['~'])..applyDiff(upserts: [null]);
      expect(single.sourceItems, [null]);
    });

    test('sectionOf, sectionIdOf and sectionIndexOf find it', () {
      final controller = _controller(['a', null, 'b']);
      expect(controller.sectionOf('~'), same(controller.root));
      expect(controller.sectionIdOf('~'), controller.root.id);
      expect(controller.sectionIndexOf('~'), 1);
      final grouped = _controller(['a', null, 'b'], group: _byPresence());
      expect(grouped.sectionOf('~')?.id, 'presence:none');
      expect(grouped.sectionIdOf('~'), 'presence:none');
      expect(grouped.sectionIndexOf('~'), 0);
    });

    test('getAll returns it', () {
      final controller = _controller(['a', null, 'b']);
      expect(controller.getAll(['a', '~', 'z']), ['a', null]);
    });

    test('flushUpdates applies a queued update of it', () {
      final controller = _controller(['a', null, 'b'])..queueUpdate('~');
      expect(controller.flushUpdates(), 1);
      expect(controller.sourceItems, ['a', '~', 'b']);
    });

    test('a page of children replaces it by its key', () async {
      final controller = _controller(
        ['~', 'a'],
        dataLoader: (request) async =>
            const PageResponse<String?>(items: [null]),
      );
      controller.pagination.setHint('root', hasMore: true);
      await controller.loadChildren('root');
      expect(controller.sourceItems, [null, 'a']);
    });
  });

  group('an item tree with a null item', () {
    test('a child added under it lands in its branch', () {
      final controller = _tree([null, 'x'])..add('c1>~');
      expect(controller.childKeysOf('~'), ['c1']);
      expect(_rows(controller), ['~@0', 'c1@1', 'x@0']);
    });

    test('a filter keeps it as the ancestor of a match', () {
      final filter = FilterManager<String?>(
        filters: [
          Filter<String?, String>(id: 'q', test: (s, v) => s == v)..add('c1>~'),
        ],
      );
      addTearDown(filter.close);
      final controller = _tree([null, 'x', 'c1>~'], filter: filter);
      expect(_rows(controller), ['~@0', 'c1@1']);
    });

    test('an update making a parent cycle through it throws', () {
      final controller = _tree(['p', null], nullParent: 'p');
      expect(
        () => controller.update('p', (_) => 'p>~'),
        throwsArgumentError,
      );
      expect(controller.sourceItems, ['p', null]);
      expect(controller.childKeysOf('p'), ['~']);
    });

    test('a parent cycle through it is reported whole', () {
      expect(
        () => _tree(['p>~', null], nullParent: 'p'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('p -> ~ -> p'),
          ),
        ),
      );
    });
  });

  group('Node<String?> finds its null item by key', () {
    test('remove and removeByKey remove it', () {
      final node = Node<String?>(id: 'n', keyOf: _key)..addAll(['a', null]);
      node.removeByKey('~');
      expect(node.containsKey('~'), isFalse);
      expect(node.toList(), ['a']);
      node.add(null);
      node.remove(null);
      expect(node.containsKey('~'), isFalse);
      expect(node.toList(), ['a']);
    });

    test('anyItem finds it', () {
      final node = Node<String?>(id: 'n', keyOf: _key)..addAll(['a', null]);
      expect(node.anyItem((s) => s == null), isTrue);
    });
  });

  group('CollectionEdits<String?> edits its null item', () {
    test('setField writes it', () {
      final controller = _controller(['a', null]);
      final edits = CollectionEdits<String?>(controller);
      addTearDown(edits.dispose);
      final written = edits.setField(
        '~',
        'value',
        '~',
        read: (s) => s,
        write: (_, v) => v as String?,
      );
      expect(written, isTrue);
      expect(controller.sourceItems, ['a', '~']);
      expect(edits.isDirtyAt('~', 'value'), isTrue);
    });

    test('remove records it, and undo restores it clean', () async {
      final controller = _controller(['a', null, 'b']);
      final edits = CollectionEdits<String?>(controller);
      addTearDown(edits.dispose);
      edits.remove('~');
      expect(controller.sourceItems, ['a', 'b']);
      expect(edits.removedKeys, {'~'});
      expect(edits.canUndo, isTrue);
      await edits.undo();
      expect(controller.sourceItems, ['a', null, 'b']);
      expect(edits.removedKeys, isEmpty);
      expect(edits.dirtyKeys, isEmpty);
    });
  });

  group('CollectionProjection<String?>', () {
    test("a section's value reads its null first item", () {
      final group = GroupManager<String?>(
        options: [
          GroupOption<String?, int>(
            id: 'length',
            valueBuilder: (s) => s?.length ?? 0,
          ),
        ],
      );
      addTearDown(group.close);
      final controller = _controller([null, 'ab'], group: group);
      final projection = CollectionProjection<String?>(controller: controller);
      addTearDown(projection.dispose);
      expect(projection.headerAt(0)!.value, 0);
    });

    test('indexOfKey finds it through its section, without a scan', () {
      var keyReads = 0;
      final controller = CollectionController<String?>(
        keyOf: (s) {
          keyReads++;
          return _key(s);
        },
        group: _byPresence(),
      )..addAll([null, 'a', 'b', 'c', 'd', 'e', 'f']);
      addTearDown(controller.dispose);
      final projection = CollectionProjection<String?>(controller: controller);
      addTearDown(projection.dispose);
      expect(projection.totalSlots, 9);
      keyReads = 0;
      final index = projection.indexOfKey('~');
      expect(controller.keyOf(projection.getItem(index)), '~');
      // Its section (one item), not every row.
      expect(keyReads, lessThanOrEqualTo(2));
    });

    test('the neighbor reads stop at it, as at any item', () {
      // a, ~, b: the null item is a's and b's neighbor (b and a before,
      // which read its null as a header and went past it).
      final controller = _controller(['a', null, 'b']);
      final projection = CollectionProjection<String?>(controller: controller);
      addTearDown(projection.dispose);
      expect(projection.nextItemAfter(0), isNull);
      expect(projection.prevItemBefore(2), isNull);
      expect(projection.adjacentItem('a'), isNull);
      expect(projection.adjacentItem('b'), isNull);
      expect(projection.adjacentItem('~'), 'b');
    });

    test('the neighbor reads skip headers', () {
      final controller = _controller(['a', null, 'b'], group: _byPresence());
      final projection = CollectionProjection<String?>(controller: controller);
      addTearDown(projection.dispose);
      final slots = projection.totalSlots;
      expect(slots, 5);
      String? item(int i) => projection.getItem(i);
      bool header(int i) => projection.isHeader(i);
      for (var i = 0; i < slots; i++) {
        final next = [
          for (var j = i + 1; j < slots; j++) j,
        ].where((j) => !header(j)).firstOrNull;
        final prev = [
          for (var j = i - 1; j >= 0; j--) j,
        ].where((j) => !header(j)).firstOrNull;
        expect(projection.nextItemAfter(i), next == null ? null : item(next));
        expect(projection.prevItemBefore(i), prev == null ? null : item(prev));
      }
      // The null item is alone in its section: its neighbor is in the
      // other one, past a header.
      final other = projection.indexOfKey('~') == 1 ? 'a' : 'b';
      expect(projection.adjacentItem('~'), other);
    });
  });
}
