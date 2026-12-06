import 'package:meta/meta.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

void main() {
  test(
    'terminal controller retires callbacks root and pagination state',
    () async {
      final controller = CollectionController<String>(
        keyOf: (item) => item,
        dataLoader: (_) async => const PageResponse<String>.empty(),
      );
      await controller.load();
      controller.add('a');
      controller.dispose();
      expect(controller.dataLoader, isNull);
      expect(() => controller.keyOf, throwsStateError);
      expect(controller.root.isDisposed, isTrue);
      expect(controller.root.isEmpty, isTrue);
      expect(controller.pagination.count, 0);
      expect(() => controller.root.add('b'), throwsStateError);
    },
  );

  test('canonical disposal rejects new listener registrations', () {
    final controller = CollectionController<String>(keyOf: (item) => item);
    final projection = CollectionProjection<String>(controller: controller);
    projection.dispose();
    expect(projection.isDisposed, isTrue);
    expect(() => projection.addChangeListener(() {}), throwsStateError);
    controller.dispose();
    expect(controller.isDisposed, isTrue);
    expect(() => controller.addChangeListener(() {}), throwsStateError);
  });

  test(
    'independent Node removes the keyed entity rather than an equal neighbor',
    () {
      const first = _Equal('a');
      const second = _Equal('b');
      final node = Node<_Equal>(
        id: 'node',
        keyOf: (item) => item.id,
        items: [first, second],
      );
      addTearDown(node.dispose);
      node.removeByKey('b');
      expect(identical(node.single, first), isTrue);
      expect(identical(node['a'], first), isTrue);
    },
  );
  test('Node replacing identity rejects collisions atomically', () {
    final node = Node<String>(
      id: 'node',
      keyOf: (item) => item,
      items: ['a', 'b'],
    );
    addTearDown(node.dispose);
    expect(() => node.replaceByKey('a', 'b'), throwsArgumentError);
    expect(node.toList(), ['a', 'b']);
  });
  test(
    'large sorting extracts keys once and preserves direct entities/ties',
    () {
      var reads = 0;
      final values = List.generate(
        2000,
        (index) => (id: index, rank: index % 3),
      );
      final manager = SortManager<({int id, int rank})>(
        options: [
          ValueSortOption<({int id, int rank}), int>(
            id: 'rank',
            sortIdentifier: (item) {
              reads++;
              return item.rank;
            },
          ),
        ],
      );
      addTearDown(manager.dispose);
      final sorted = manager.sort(values);
      expect(reads, 2000);
      expect(sorted.take(3).map((item) => item.id), [0, 3, 6]);
      expect(identical(sorted.first, values.first), isTrue);
      expect(values.first.id, 0);
    },
  );
  test(
    'legacy dispose allows explicit reuse while close permanently detaches',
    () {
      final manager = SelectionManager()..select('first');
      var deliveries = 0;
      manager.dispose();
      manager.addChangeListener(() => deliveries++);
      manager.select('second');
      expect(deliveries, 1);
      expect(manager.allSelected, {'second'});
      manager.close();
      expect(manager.allSelected, isEmpty);
      expect(manager.hasListeners, isFalse);
      expect(() => manager.addChangeListener(() {}), throwsStateError);
      manager.close();
      expect(deliveries, 1);
    },
  );
  test(
    'independent managers reject registrations and mutations after '
    'terminal close',
    () {
      final selection = SelectionManager()..close();
      expect(() => selection.select('late'), throwsStateError);
      expect(selection.allSelected, isEmpty);
      expect(() => selection.addChangeListener(() {}), throwsStateError);
      final aggregate = AggregationManager<String>()..close();
      expect(
        () => aggregate.add(Aggregation.count<String>(id: 'count')),
        throwsStateError,
      );
      expect(aggregate.isEmpty, isTrue);
      final links = LinkManager()..close();
      expect(
        () => links.add(
          const NodeLink(
            id: 'late',
            sourceId: 'a',
            targetId: 'b',
            type: 'edge',
          ),
        ),
        throwsStateError,
      );
      expect(links.isEmpty, isTrue);
      final filter = Filter<String, String>(
        id: 'text',
        test: (item, value) => item == value,
      )..close();
      expect(() => filter.add('late'), throwsStateError);
      expect(filter.values, isEmpty);
    },
  );
}

// Equal domain objects deliberately model value equality distinct from
// identity.
@immutable
class _Equal {
  const _Equal(this.id);
  final String id;
  @override
  bool operator ==(Object other) => other is _Equal;
  @override
  int get hashCode => 0;
}
