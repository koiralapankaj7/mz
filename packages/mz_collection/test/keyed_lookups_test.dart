// Keyed lookups views read per row: Node.indexOfKey,
// CollectionController.sourceRankOf / sourceIndexOf / sectionIdOf.
import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _T = ({String id, String team});

_T _t(String id, String team) => (id: id, team: team);

CollectionController<_T> _grouped(List<_T> items) {
  final group = GroupManager<_T>(
    options: [GroupOption<_T, String>(id: 'team', valueBuilder: (t) => t.team)],
  );
  final controller = CollectionController<_T>(keyOf: (t) => t.id, group: group)
    ..addAll(items);
  addTearDown(() {
    controller.dispose();
    group.close();
  });
  return controller;
}

void main() {
  group('Node.indexOfKey', () {
    test('positions follow every change', () {
      final node = Node<_T>(id: 'n', keyOf: (t) => t.id)
        ..addAll([_t('a', 'x'), _t('b', 'x'), _t('c', 'x')]);
      expect(node.indexOfKey('a'), 0);
      expect(node.indexOfKey('c'), 2);
      expect(node.indexOfKey('z'), -1);
      node.insert(0, _t('d', 'x'));
      expect(node.indexOfKey('a'), 1);
      expect(node.indexOfKey('d'), 0);
      node.removeByKey('b');
      expect(node.indexOfKey('b'), -1);
      expect(node.indexOfKey('c'), 2);
      node.sort((p, q) => q.id.compareTo(p.id));
      expect([for (final t in node) node.indexOfKey(t.id)], [0, 1, 2]);
      expect(node.indexOfKey('d'), 0);
      expect(node.indexOfKey('a'), 2);
      node.clear();
      expect(node.indexOfKey('a'), -1);
    });

    test('matches indexOf for every item', () {
      final node = Node<_T>(id: 'n', keyOf: (t) => t.id)
        ..addAll([for (var i = 0; i < 50; i++) _t('$i', 'x')]);
      for (final item in node) {
        expect(node.indexOfKey(item.id), node.indexOf(item));
      }
    });
  });

  group('CollectionController keyed lookups', () {
    test('sourceRankOf and sourceIndexOf follow source order', () {
      final controller = CollectionController<_T>(keyOf: (t) => t.id)
        ..addAll([_t('a', 'x'), _t('b', 'x')]);
      addTearDown(controller.dispose);
      expect(
        controller.sourceRankOf('a'),
        lessThan(controller.sourceRankOf('b')!),
      );
      expect(controller.sourceRankOf('z'), isNull);
      expect(controller.sourceIndexOf('b'), 1);
      expect(controller.sourceIndexOf('z'), -1);
      controller.prependAll([_t('p', 'x')]);
      expect(
        controller.sourceRankOf('p'),
        lessThan(controller.sourceRankOf('a')!),
      );
      expect(controller.sourceIndexOf('p'), 0);
      expect(controller.sourceIndexOf('b'), 2);
      controller.remove('a');
      expect(controller.sourceRankOf('a'), isNull);
      expect(controller.sourceIndexOf('b'), 1);
    });

    test("sourceIndexOf finds a nullable T's null item", () {
      final controller = CollectionController<String?>(
        keyOf: (s) => s ?? '<null>',
      )..addAll(['a', null, 'b']);
      addTearDown(controller.dispose);
      expect(controller.sourceIndexOf('<null>'), 1);
      expect(controller.sourceIndexOf('b'), 2);
      expect(controller.sourceIndexOf('z'), -1);
      controller.prependAll(['p']);
      expect(controller.sourceIndexOf('<null>'), 2);
    });

    test('sectionIdOf follows adds, moves, removals and regrouping', () {
      final controller = _grouped([_t('1', 'A'), _t('2', 'B')]);
      expect(controller.sectionIdOf('1'), 'team:A');
      expect(controller.sectionIdOf('2'), 'team:B');
      expect(controller.sectionIdOf('9'), isNull);
      controller.add(_t('3', 'A'));
      expect(controller.sectionIdOf('3'), 'team:A');
      controller.update('1', (_) => _t('1', 'C'));
      expect(controller.sectionIdOf('1'), 'team:C');
      controller.remove('3');
      expect(controller.sectionIdOf('3'), isNull);
      controller.group!.clear();
      expect(controller.sectionIdOf('1'), 'root');
      expect(controller.sectionIdOf('2'), 'root');
    });

    test('sectionIndexOf is the position in the section', () {
      final sort = SortManager<_T>(
        options: [
          ValueSortOption<_T, String>(id: 'id', sortIdentifier: (t) => t.id),
        ],
      );
      final group = GroupManager<_T>(
        options: [
          GroupOption<_T, String>(id: 'team', valueBuilder: (t) => t.team),
        ],
      );
      final controller = CollectionController<_T>(
        keyOf: (t) => t.id,
        group: group,
        sort: sort,
      )..addAll([for (var i = 9; i >= 0; i--) _t('$i', 'T${i % 2}')]);
      addTearDown(() {
        controller.dispose();
        group.close();
        sort.close();
      });
      void check() {
        for (final item in controller.sourceItems) {
          final section = controller.sectionOf(item.id)!;
          expect(
            controller.sectionIndexOf(item.id),
            section.indexOfKey(item.id),
            reason: item.id,
          );
        }
      }

      check();
      controller.remove('4');
      check();
      controller.add(_t('45', 'T1'));
      check();
      expect(controller.sectionIndexOf('missing'), -1);
    });

    test('sectionIdOf agrees with sectionOf', () {
      final controller = _grouped([
        for (var i = 0; i < 40; i++) _t('$i', 'T${i % 3}'),
      ]);
      for (var i = 0; i < 40; i++) {
        expect(controller.sectionIdOf('$i'), controller.sectionOf('$i')?.id);
      }
      controller.replaceAll([
        for (var i = 0; i < 40; i++) _t('$i', 'U${i % 2}'),
      ]);
      for (var i = 0; i < 40; i++) {
        expect(controller.sectionIdOf('$i'), 'team:U${i % 2}');
      }
    });

    test('filtered-out items and a disposed controller have no section', () {
      final filter = FilterManager<_T>(
        filters: [Filter<_T, String>(id: 'team', test: (t, v) => t.team == v)],
      );
      final controller = CollectionController<_T>(
        keyOf: (t) => t.id,
        filter: filter,
      )..addAll([_t('a', 'x'), _t('b', 'y')]);
      expect(controller.sectionIdOf('a'), 'root');
      filter['team']!.add('y');
      expect(controller.sectionIdOf('a'), isNull);
      expect(controller.sectionIdOf('b'), 'root');
      controller.dispose();
      filter.close();
      expect(controller.sectionIdOf('b'), isNull);
    });
  });
}
