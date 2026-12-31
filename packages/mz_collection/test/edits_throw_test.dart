// A callback of the app that cannot read an item throws out of the edit that
// brings the item, and the collection is as it was: the same items in the same
// sections, nobody told, and ready for the next edit.

import 'dart:async';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({
  String id,
  String? parent,
  String team,
  List<String> tags,
  int n,
});

_R _row(String id, {String team = 'P1', String? parent, int n = 0}) =>
    (id: id, parent: parent, team: team, tags: [team, 'P9'], n: n);

const _unreadable = 'urgent';

/// The number of a priority, 'P1': what the callbacks under test read.
int _number(String priority) => int.parse(priority.substring(1));

SortOption<String, dynamic> _byNumber() =>
    ValueSortOption<String, int>(id: 'number', sortIdentifier: _number);

GroupOption<_R, String> _team({
  int Function(_R r)? read,
  String? Function(String value)? key,
  SortOption<String, dynamic>? sort,
  int order = 0,
}) => GroupOption<_R, String>(
  id: 'team',
  order: order,
  valueBuilder: (r) {
    read?.call(r);
    return r.team;
  },
  keyBuilder: key,
  sortOption: sort,
);

GroupOption<_R, String> _tags({
  int Function(_R r)? read,
  SortOption<String, dynamic>? sort,
  int order = 0,
}) => GroupOption<_R, String>.multi(
  id: 'tags',
  order: order,
  valuesBuilder: (r) {
    read?.call(r);
    return r.tags;
  },
  sortOption: sort,
);

GroupOption<_R, int> _parity() => GroupOption<_R, int>(
  id: 'parity',
  valueBuilder: (r) => r.n % 2,
);

CollectionController<_R> _collection({
  List<GroupOption<_R, dynamic>> groups = const [],
  SortOption<_R, dynamic>? sort,
  bool Function(_R r)? filter,
  String? Function(_R r)? parent,
}) {
  final group = GroupManager<_R>(options: groups);
  final sorts = SortManager<_R>(options: [?sort]);
  final filters = FilterManager<_R>(
    filters: [
      if (filter != null) Filter<_R, int>(id: 'on', test: (r, _) => filter(r)),
    ],
  );
  if (filter != null) filters['on']!.add(1);
  final controller = CollectionController<_R>(
    keyOf: (r) => r.id,
    parentKeyOf: parent,
    initiallyExpanded: true,
    group: group,
    sort: sorts,
    filter: filters,
  );
  addTearDown(() {
    controller.dispose();
    group.dispose();
    sorts.dispose();
    filters.dispose();
  });
  return controller;
}

int _read(_R r) => _number(r.team);

final _collections = <String, CollectionController<_R> Function()>{
  'a filter': () => _collection(filter: (r) => _read(r) >= 0),
  'a filter of an item tree': () =>
      _collection(filter: (r) => _read(r) >= 0, parent: (r) => r.parent),
  'the parent of an item': () => _collection(
    parent: (r) {
      _read(r);
      return r.parent;
    },
  ),
  'a sort': () => _collection(
    sort: ValueSortOption<_R, int>(id: 'n', sortIdentifier: _read),
  ),
  'a comparator': () => _collection(
    sort: ComparatorSortOption<_R>(
      id: 'n',
      comparator: (a, b) => _read(a) - _read(b),
    ),
  ),
  'a sort of an item tree': () => _collection(
    sort: ValueSortOption<_R, int>(id: 'n', sortIdentifier: _read),
    parent: (r) => r.parent,
  ),
  'a sort in groups': () => _collection(
    groups: [_tags()],
    sort: ValueSortOption<_R, int>(id: 'n', sortIdentifier: _read),
  ),
  'a group value': () => _collection(groups: [_team(read: _read)]),
  'group values': () => _collection(groups: [_tags(read: _read)]),
  'a group key': () => _collection(
    groups: [
      _team(key: (value) => '${_number(value)}'),
    ],
  ),
  'a group sort': () => _collection(groups: [_team(sort: _byNumber())]),
  'a group sort of several values': () =>
      _collection(groups: [_tags(sort: _byNumber())]),
  'a group comparator': () => _collection(
    groups: [
      _team(
        sort: ComparatorSortOption<String>(
          id: 'number',
          comparator: (a, b) => _number(a) - _number(b),
        ),
      ),
    ],
  ),
  'a group sort of the second level': () => _collection(
    groups: [
      _parity(),
      _team(sort: _byNumber(), order: 1),
    ],
  ),
  'a group sort above another level': () => _collection(
    groups: [
      _tags(sort: _byNumber()),
      _team(order: 1),
    ],
  ),
};

final _edits = <String, void Function(CollectionController<_R>)>{
  'add': (c) => c.add(_row('x', team: _unreadable)),
  'addAll': (c) => c.addAll([_row('y'), _row('x', team: _unreadable)]),
  'insert': (c) => c.insert(2, _row('x', team: _unreadable)),
  'prependAll': (c) => c.prependAll([_row('x', team: _unreadable), _row('y')]),
  'update': (c) => c.update('i3', (_) => _row('i3', team: _unreadable)),
  'upsert': (c) => c.upsert(_row('i3', team: _unreadable)),
  'upsertAll': (c) => c.upsertAll([
    _row('i4', team: 'P3'),
    _row('i3', team: _unreadable),
    _row('y'),
  ]),
  'replaceAll': (c) => c.replaceAll([
    _row('i3', team: 'P2'),
    _row('x', team: _unreadable),
    _row('y'),
  ]),
  'applyDiff': (c) => c.applyDiff(
    removals: ['i0', 'i5'],
    upserts: [
      _row('i3', team: _unreadable),
      _row('y'),
    ],
  ),
};

/// Everything of [controller] and [projection] that an app can see.
String _describe(
  CollectionController<_R> controller,
  CollectionProjection<_R> projection,
) {
  String describe(Node<_R> node) =>
      '${node.id}[${[for (final r in node) '$r'].join(',')}]'
      '(${node.children.map(describe).join(' ')})';
  return [
    controller.sourceItems,
    describe(controller.root),
    projection.slotIds(),
    controller.selection.selectedKeys(),
    for (final r in controller.sourceItems)
      (controller.sectionIdOf(r.id), controller.sourceIndexOf(r.id)),
  ].join('\n');
}

/// The sections with their items. The order of the branches of an item tree
/// shows nowhere, so they go by id.
String _structure(CollectionController<_R> controller) {
  String describe(Node<_R> node) {
    final children = node.children.map(describe).toList();
    if (controller.isTree) children.sort();
    return '${node.id}[${[for (final r in node) r.id].join(',')}]'
        '(${children.join(' ')})';
  }

  return describe(controller.root);
}

void main() {
  _collections.forEach((callback, make) {
    _edits.forEach((name, edit) {
      test('$callback that throws in $name changes nothing', () {
        final controller = make()
          ..addAll([
            for (var i = 0; i < 24; i++)
              _row(
                'i$i',
                team: 'P${i % 3 + 1}',
                parent: i < 6 ? null : 'i${i ~/ 6}',
                n: i,
              ),
          ])
          ..selection.selectAll(['i0', 'i3']);
        final projection = CollectionProjection<_R>(controller: controller);
        addTearDown(projection.dispose);
        final before = _describe(controller, projection);
        var told = 0;
        controller.addChangeListener(() => told++);

        expect(() => edit(controller), throwsFormatException);
        expect(_describe(controller, projection), before);
        expect(told, 0);

        controller
          ..add(_row('z', team: 'P0'))
          ..update('i3', (_) => _row('i3', team: 'P2'))
          ..remove('i5')
          ..insert(1, _row('x', team: 'P4'))
          ..applyDiff(
            removals: ['i0'],
            upserts: [_row('i6', team: 'P5')],
          );
        final fresh = make()..addAll(controller.sourceItems);
        expect(_structure(controller), _structure(fresh));
      });
    });
  });

  group('a group sort that cannot read the next item of a group', () {
    // Both are the group 'P'; the group sort reads the first one only.
    CollectionController<_R> make() =>
        _collection(
            groups: [
              _team(
                key: (value) => value == 'Q2' ? value : 'P',
                sort: _byNumber(),
              ),
            ],
          )
          ..addAll([
            _row('first', team: 'P3', n: 1),
            _row('next', team: _unreadable, n: 2),
            _row('other', team: 'Q2', n: 3),
            for (var i = 0; i < 9; i++) _row('i$i', team: 'P1', n: 10 + i),
          ])
          ..selection.selectAll(['first', 'i3']);

    for (final (name, edit)
        in <(String, void Function(CollectionController<_R>))>[
          ('remove', (c) => c.remove('first')),
          ('removeAll', (c) => c.removeAll(['first', 'i3'])),
          ('removeWhere', (c) => c.removeWhere((r) => r.n < 2)),
          ('applyDiff', (c) => c.applyDiff(removals: ['first', 'i3'])),
          (
            'update',
            (c) => c.update('first', (_) => _row('first', team: 'Q2')),
          ),
          ('move', (c) => c.move(0, 5)),
          ('move of the next', (c) => c.move(1, 0)),
        ]) {
      test('$name changes nothing', () {
        final controller = make();
        final projection = CollectionProjection<_R>(controller: controller);
        addTearDown(projection.dispose);
        final before = _describe(controller, projection);
        var told = 0;
        controller.addChangeListener(() => told++);

        expect(() => edit(controller), throwsFormatException);
        expect(_describe(controller, projection), before);
        expect(told, 0);

        controller
          ..move(2, 0)
          ..remove('i3')
          ..move(9, 3)
          ..insert(4, _row('new', team: 'P1'));
        final fresh = make()..replaceAll(controller.sourceItems);
        expect(_structure(controller), _structure(fresh));
      });
    }

    test('a new sort changes no section', () {
      final controller = make();
      final before = _structure(controller);
      final errors = <Object>[];
      runZonedGuarded(
        () => controller.sort!.add(
          ValueSortOption<_R, int>(
            id: 'n',
            sortIdentifier: (r) => r.id == 'next' ? 0 : r.n,
          ),
        ),
        (error, _) => errors.add(error),
      );
      expect(errors, [isFormatException]);
      expect(_structure(controller), before);
    });
  });

  group('after a query that cannot read an item, edits rebuild:', () {
    final queries = <String, void Function(CollectionController<_R>)>{
      'a sort': (c) => c.sort!.add(
        ValueSortOption<_R, int>(id: 'n', sortIdentifier: _read),
      ),
      'a filter': (c) => c.filter!['one']!.add(1),
      'a group': (c) => c.group!.add(
        GroupOption<_R, int>(id: 'read', order: 2, valueBuilder: _read),
      ),
    };
    for (final grouped in [false, true]) {
      for (final MapEntry(key: name, value: apply) in queries.entries) {
        for (final sliced in [false, true]) {
          test('$name, grouped: $grouped, in slices: $sliced', () async {
            final group = GroupManager<_R>(options: [if (grouped) _parity()]);
            final sort = SortManager<_R>();
            final filter = FilterManager<_R>(
              filters: [
                Filter<_R, int>(id: 'one', test: (r, v) => _read(r) != v),
              ],
            );
            CollectionController<_R> make() {
              final controller = CollectionController<_R>(
                keyOf: (r) => r.id,
                group: group,
                sort: sort,
                filter: filter,
                sliceThreshold: sliced ? 5 : null,
              );
              addTearDown(controller.dispose);
              return controller;
            }

            addTearDown(() {
              group.dispose();
              sort.dispose();
              filter.dispose();
            });
            final controller = make()
              ..addAll([
                _row('bad', team: _unreadable),
                for (var i = 0; i < 12; i++)
                  _row('i$i', team: 'P${i % 3}', n: i),
              ]);
            final before = _structure(controller);
            final errors = <Object>[];
            await runZonedGuarded(() async {
              apply(controller);
              if (sliced) {
                await controller.whenSettled().onError<FormatException>(
                  (error, _) => errors.add(error),
                );
              }
            }, (error, _) => errors.add(error));
            expect(errors, [isFormatException]);
            expect(_structure(controller), before);

            controller
              ..remove('bad')
              ..add(_row('new', team: 'P0', n: 1));
            final fresh = make()..addAll(controller.sourceItems);
            expect(_structure(controller), _structure(fresh));
          });
        }
      }
    }
  });

  group('after a setting that cannot read an item, edits rebuild:', () {
    void expectRebuilds(
      CollectionController<_R> controller,
      void Function() change, {
      required CollectionController<_R> Function() make,
    }) {
      final before = _structure(controller);
      expect(change, throwsFormatException);
      expect(_structure(controller), before);
      controller
        ..remove('bad')
        ..add(_row('new', parent: 'i1', n: 4));
      final fresh = make()..addAll(controller.sourceItems);
      expect(_structure(controller), _structure(fresh));
    }

    final rows = [
      _row('bad', team: _unreadable),
      for (var i = 0; i < 12; i++)
        _row('i$i', parent: i < 2 ? null : 'i${i ~/ 2}', n: i),
    ];

    for (final (name, before) in <(String, String? Function(_R)?)>[
      ('a list', null),
      ('another tree', (r) => r.n > 6 ? r.parent : null),
    ]) {
      test('a tree in place of $name', () {
        String? parent(_R r) => _read(r) == 1 ? r.parent : null;
        final controller = _collection(parent: before)..addAll(rows);
        expectRebuilds(
          controller,
          () => controller.setTree(parent),
          make: () => _collection(parent: parent),
        );
      });
    }

    test('closures that come with other items', () {
      var reads = (_R r) => r.n;
      CollectionController<_R> make() => _collection(
        sort: ValueSortOption<_R, int>(
          id: 'n',
          sortIdentifier: (r) => reads(r),
        ),
      );
      final controller = make()..addAll(rows);
      controller.onReplacing = () {
        reads = (r) => _read(r) - r.n;
        return true;
      };
      expectRebuilds(
        controller,
        () => controller.replaceAll([...rows, _row('last')]),
        make: make,
      );
    });
  });

  test('a group that is alone is not sorted: it may be unreadable', () {
    final controller = _collection(groups: [_team(sort: _byNumber())])
      ..add(_row('a', team: _unreadable))
      ..add(_row('b', team: _unreadable));
    final before = _structure(controller);

    expect(() => controller.add(_row('c')), throwsFormatException);
    expect(_structure(controller), before);
    expect([for (final r in controller.sourceItems) r.id], ['a', 'b']);

    controller
      ..remove('a')
      ..update('b', (_) => _row('b', team: 'P2'))
      ..update('b', (_) => _row('b', team: _unreadable))
      ..update('b', (_) => _row('b', team: 'P2'))
      ..add(_row('c'));
    expect(_structure(controller), 'root[](team:P1[c]() team:P2[b]())');
  });

  group('an aggregate that cannot read an item', () {
    final sum = Aggregation.sum<_R>(id: 'sum', valueGetter: _read);
    for (final (name, edit)
        in <(String, void Function(CollectionController<_R>))>[
          ('added', (c) => c.add(_row('x', team: _unreadable))),
          (
            'updated',
            (c) => c.update('i1', (_) => _row('i1', team: _unreadable)),
          ),
        ]) {
      test('that is $name throws when it is read, not in the edit', () {
        final aggregations = AggregationManager<_R>(aggregations: [sum]);
        final controller = _collection(groups: [_parity()])
          ..addAll([for (var i = 0; i < 12; i++) _row('i$i', n: i)]);
        CollectionProjection<_R> project() {
          final projection = CollectionProjection<_R>(
            controller: controller,
            aggregations: aggregations,
          );
          addTearDown(projection.dispose);
          return projection;
        }

        List<Object?> read(CollectionProjection<_R> projection) => [
          projection.totalAggregates!['sum'],
          for (var i = 0; i < projection.totalSlots; i++)
            projection.aggregatesAt(i)?['sum'],
        ];

        addTearDown(aggregations.dispose);
        final projection = project();
        expect(read(projection), read(project()));
        var told = 0;
        projection.addChangeListener(() => told++);

        edit(controller);
        expect(told, 1);
        expect(projection.slotIds(), project().slotIds());
        expect(() => read(projection), throwsFormatException);

        controller.removeWhere((r) => r.team == _unreadable);
        expect(told, 2);
        expect(read(projection), read(project()));
      });
    }
  });
}
