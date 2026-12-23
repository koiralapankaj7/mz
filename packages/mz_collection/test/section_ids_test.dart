// Section ids are group keys joined by `/`, and the root's id is 'root':
// a group keyed 'root' (a file owner, say) is a section like any other,
// and a key with a `/` that spells a nested section's id does not mix the
// two up when items change.
import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _F = ({String id, String? owner, String? kind});

CollectionController<_F> _controller({bool byKind = false}) =>
    CollectionController<_F>(
      keyOf: (f) => f.id,
      group: GroupManager<_F>(
        options: [
          GroupOption<_F, String?>(id: 'owner', valueBuilder: (f) => f.owner),
          if (byKind)
            GroupOption<_F, String?>(
              id: 'kind',
              valueBuilder: (f) => f.kind,
              order: 1,
            ),
        ],
      ),
    );

List<String> _slots(CollectionProjection<_F> p) => [
  for (var i = 0; i < p.totalSlots; i++)
    if (p.isHeader(i)) 'H:${p.headerAt(i)!.groupId}' else p.getItem(i)!.id,
];

void main() {
  group("a group keyed 'root'", () {
    test('collapses as a section, not the root', () {
      final controller = _controller()
        ..addAll([
          (id: '1', owner: 'root', kind: null),
          (id: '2', owner: 'alice', kind: null),
        ]);
      addTearDown(controller.dispose);
      final projection = CollectionProjection<_F>(controller: controller);
      addTearDown(projection.dispose);
      controller.setExpanded('owner:root', expanded: false);
      expect(controller.root.isCollapsed, isFalse);
      expect(_slots(projection), ['H:owner:root', 'H:owner:alice', '2']);
      projection.toggleCollapse('owner:root');
      expect(_slots(projection), ['H:owner:root', '1', 'H:owner:alice', '2']);
    });

    test('has sections under it whose ids start with its own', () {
      final controller = _controller(byKind: true)
        ..addAll([
          (id: '1', owner: 'root', kind: 'log'),
          (id: '2', owner: 'log', kind: 'log'),
        ]);
      addTearDown(controller.dispose);
      final projection = CollectionProjection<_F>(controller: controller);
      addTearDown(projection.dispose);
      expect(_slots(projection), [
        'H:owner:root',
        'H:owner:root/kind:log',
        '1',
        'H:owner:log',
        'H:owner:log/kind:log',
        '2',
      ]);
      expect(controller.groupPathOf((id: '3', owner: 'root', kind: 'log')), [
        'owner:root',
        'owner:root/kind:log',
      ]);
    });

    test('takes an added item in its own rows', () {
      // An item without an owner is a row of the root itself.
      final controller = _controller()
        ..addAll([
          (id: '1', owner: 'root', kind: null),
          (id: '2', owner: null, kind: null),
        ]);
      addTearDown(controller.dispose);
      final projection = CollectionProjection<_F>(controller: controller);
      addTearDown(projection.dispose);
      expect(_slots(projection), ['H:owner:root', '1', '2']);
      controller.add((id: '3', owner: 'root', kind: null));
      expect(_slots(projection), ['H:owner:root', '1', '3', '2']);
      controller.remove('1');
      expect(_slots(projection), ['H:owner:root', '3', '2']);
    });
  });

  test('a key with a / keeps its rows apart from the nested section it '
      'spells', () {
    const items = <_F>[
      (id: '1', owner: 'a', kind: 'b'),
      (id: '2', owner: 'a/b', kind: null),
      (id: '3', owner: 'a', kind: 'b'),
    ];
    final controller = _controller(byKind: true)..addAll(items);
    addTearDown(controller.dispose);
    final projection = CollectionProjection<_F>(controller: controller);
    addTearDown(projection.dispose);
    expect(_slots(projection), [
      'H:owner:a',
      'H:owner:a/kind:b',
      '1',
      '3',
      'H:owner:a%2Fb',
      '2',
    ]);
    controller.add((id: '4', owner: 'a/b', kind: null));
    expect(_slots(projection), [
      'H:owner:a',
      'H:owner:a/kind:b',
      '1',
      '3',
      'H:owner:a%2Fb',
      '2',
      '4',
    ]);
    controller.add((id: '5', owner: 'a', kind: 'b'));
    expect(_slots(projection), [
      'H:owner:a',
      'H:owner:a/kind:b',
      '1',
      '3',
      '5',
      'H:owner:a%2Fb',
      '2',
      '4',
    ]);
  });
}
