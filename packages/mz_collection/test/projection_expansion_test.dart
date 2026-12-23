// Expansion changes made through one CollectionProjection reach every
// projection of the controller and its other listeners.
import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, String g});

void main() {
  late CollectionController<_R> controller;
  late CollectionProjection<_R> a;
  late CollectionProjection<_R> b;

  setUp(() {
    final group = GroupManager<_R>(
      options: [GroupOption<_R, String>(id: 'g', valueBuilder: (r) => r.g)],
    );
    controller = CollectionController<_R>(keyOf: (r) => r.id, group: group)
      ..addAll([(id: '1', g: 'a'), (id: '2', g: 'a'), (id: '3', g: 'b')]);
    a = CollectionProjection<_R>(controller: controller);
    b = CollectionProjection<_R>(controller: controller);
    addTearDown(() {
      a.dispose();
      b.dispose();
      controller.dispose();
      group.close();
    });
  });

  List<String?> rows(CollectionProjection<_R> p) => [
    for (var i = 0; i < p.totalSlots; i++) p.getItem(i)?.id,
  ];

  test('collapse and expand reach the other projection', () {
    var heard = 0;
    controller.addChangeListener(() => heard++);
    final first = a.headerAt(0)!.groupId;
    a.collapse(first);
    expect(heard, 1);
    expect(b.slotIds(), a.slotIds());
    expect(a.totalSlots, 3);
    expect(a.changes, [const ProjectionRemove(1, 2)]);
    a.toggleCollapse(first);
    expect(b.slotIds(), a.slotIds());
    expect(b.totalSlots, 5);
  });

  test('setAllExpanded reports one change of the whole collection', () {
    final seen = <List<CollectionChange>>[];
    controller.addChangeListener(() => seen.add([...controller.changes]));
    controller.setAllExpanded(expanded: false);
    expect(seen, [
      [const CollectionRebuilt(cause: CollectionRebuildCause.expansion)],
    ]);
    expect(a.totalSlots, 2);
    expect(b.slotIds(), a.slotIds());
    // Nothing to change: no notification.
    controller.setAllExpanded(expanded: false);
    expect(seen, hasLength(1));
    a.toggleCollapse(a.headerAt(0)!.groupId);
    seen.clear();
    controller.setAllExpanded(expanded: false);
    expect(seen, [
      [const CollectionRebuilt(cause: CollectionRebuildCause.expansion)],
    ]);
    expect(a.totalSlots, 2);
    controller.setAllExpanded(expanded: true);
    expect(rows(a), [null, '1', '2', null, '3']);
    expect(b.slotIds(), a.slotIds());
  });

  test('bulk expansion changes reach the other projection', () {
    a.collapseAll();
    expect(b.slotIds(), a.slotIds());
    expect(b.totalSlots, 2);
    // An item added to a collapsed section shows once it is expanded.
    controller.add((id: '4', g: 'b'));
    a.expandAll();
    expect(b.slotIds(), a.slotIds());
    expect(rows(b), [null, '1', '2', null, '3', '4']);
    a.collapseToLevel(0);
    expect(b.totalSlots, 2);
    b.expandWhere((info) => info.label == 'a');
    expect(a.slotIds(), b.slotIds());
    expect(a.totalSlots, 4);
  });

  test('GroupOption.collapsed starts new groups collapsed', () {
    for (final collapsible in [true, false]) {
      final group = GroupManager<_R>(
        options: [
          GroupOption<_R, String>(
            id: 'g',
            valueBuilder: (r) => r.g,
            collapsed: true,
            collapsible: collapsible,
          ),
        ],
      );
      final sort = SortManager<_R>(
        options: [
          ValueSortOption<_R, String>(id: 'id', sortIdentifier: (r) => r.id),
        ],
      );
      final c = CollectionController<_R>(
        keyOf: (r) => r.id,
        group: group,
        sort: sort,
      )..addAll([for (var i = 0; i < 20; i++) (id: '$i', g: 'abc'[i % 3])]);
      addTearDown(() {
        c.dispose();
        group.close();
        sort.close();
      });
      Map<String, bool> collapsed() => {
        for (final node in c.root.children) node.id: node.isCollapsed,
      };
      final reason = 'collapsible: $collapsible';
      expect(collapsed(), {
        'g:a': collapsible,
        'g:b': collapsible,
        'g:c': collapsible,
      }, reason: reason);
      c.setExpanded('g:a', expanded: true);
      // A group added in place, then one added by a rebuild.
      final root = c.root;
      c.add((id: '20', g: 'd'));
      expect(identical(c.root, root), isTrue, reason: 'patched, $reason');
      c.replaceAll([...c.sourceItems, (id: '21', g: 'e')]);
      sort.setSortOrder(SortOrder.descending);
      expect(collapsed(), {
        'g:a': false,
        'g:b': collapsible,
        'g:c': collapsible,
        'g:d': collapsible,
        'g:e': collapsible,
      }, reason: reason);
    }
  });
}
