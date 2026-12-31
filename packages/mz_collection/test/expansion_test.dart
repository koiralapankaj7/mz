// A collection keeps one record of what is open: a group or branch is as the
// user, the app or a restored state last left it, however its rows come.
import 'dart:async';
import 'dart:convert';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, String? g, String? h, String? parent, int n});

_R _row(String id, {String? g, String? h, String? parent, int n = 0}) =>
    (id: id, g: g, h: h, parent: parent, n: n);

void main() {
  CollectionController<_R> make({
    List<String> groupBy = const ['g'],
    bool tree = false,
    bool? startOpen,
    DataLoader<_R>? loader,
    int? sliceThreshold,
    int? depth,
  }) {
    final group = GroupManager<_R>(
      options: [
        GroupOption<_R, String>(
          id: 'g',
          valueBuilder: (x) => x.g,
          collapsed: startOpen == false,
        )..enabled = groupBy.contains('g'),
        GroupOption<_R, String>(id: 'h', order: 1, valueBuilder: (x) => x.h)
          ..enabled = groupBy.contains('h'),
      ],
    );
    final filter = FilterManager<_R>(
      filters: [Filter<_R, int>(id: 'min', test: (x, v) => x.n >= v)],
    );
    final controller = CollectionController<_R>(
      keyOf: (x) => x.id,
      parentKeyOf: tree ? (x) => x.parent : null,
      treeInGroups: tree,
      initiallyExpanded: startOpen ?? false,
      group: group,
      filter: filter,
      dataLoader: loader,
      sliceThreshold: sliceThreshold,
      initialExpandDepth: depth,
    );
    addTearDown(() {
      controller.dispose();
      group.close();
      filter.close();
    });
    return controller;
  }

  CollectionController<_R> makeTree({bool startOpen = false}) =>
      make(groupBy: [], tree: true, startOpen: startOpen);

  void filterBy(CollectionController<_R> controller, int? min) {
    final filter = controller.filter!.getFilter<int>('min')!..clear();
    if (min != null) filter.add(min);
  }

  /// The headers and rows shown.
  List<String> shown(CollectionController<_R> controller) {
    final p = CollectionProjection<_R>(controller: controller);
    addTearDown(p.dispose);
    return [
      for (var i = 0; i < p.totalSlots; i++)
        if (p.isHeader(i)) '[${p.headerAt(i)!.label}]' else p.getItem(i)!.id,
    ];
  }

  CollectionSnapshot decoded(Map<String, Object?> json) =>
      CollectionSnapshot.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      );

  CollectionSnapshot saved(CollectionController<_R> controller) => decoded(
    CollectionSnapshot(
      collapse: controller.captureState().collapse,
    ).toJson(),
  );

  /// A state of the release whose group ids were the keys alone.
  CollectionSnapshot unversioned(
    List<String> collapsed, [
    List<String>? expanded,
  ]) => decoded({
    'collapse': {'collapsedIds': collapsed, 'expandedIds': ?expanded},
  });

  test('a new initialExpandDepth keeps what was decided', () {
    final rows = [
      _row('a', g: 'x'),
      _row('a1', g: 'x', parent: 'a'),
      _row('a11', g: 'x', parent: 'a1'),
      _row('b', g: 'x'),
      _row('b1', g: 'x', parent: 'b'),
    ];
    for (final groupBy in [
      <String>[],
      ['g'],
    ]) {
      final controller = make(groupBy: groupBy, tree: true, depth: 0)
        ..addAll(rows)
        ..setBranchExpanded('b', expanded: false);
      var heard = 0;
      controller.addChangeListener(() => heard++);
      List<String> items() => [
        for (final row in shown(controller))
          if (!row.startsWith('[')) row,
      ];
      controller.initialExpandDepth = 1;
      expect(items(), ['a', 'a1', 'b']);
      controller.initialExpandDepth = CollapseSnapshot.allLevels;
      expect(items(), ['a', 'a1', 'a11', 'b']);
      expect(controller.initiallyExpanded, isTrue);
      expect(heard, 2);
      controller
        ..setAllExpanded(expanded: false)
        ..initialExpandDepth = 2;
      expect(items(), groupBy.isEmpty ? ['a', 'b'] : isEmpty);
      expect(heard, 3);
      expect(() => controller.initialExpandDepth = -1, throwsArgumentError);
    }
  });

  test('a grouped tree reads each parent a few times, however deep', () {
    const count = 2000;
    var reads = 0;
    final group = GroupManager<int>(
      options: [GroupOption<int, String>(id: 'g', valueBuilder: (_) => 'x')],
    );
    final controller = CollectionController<int>(
      keyOf: (i) => '$i',
      parentKeyOf: (i) {
        reads++;
        return i == 0 ? null : '${i - 1}';
      },
      treeInGroups: true,
      group: group,
    )..addAll(List.generate(count, (i) => i));
    addTearDown(() {
      controller.dispose();
      group.close();
    });
    final projection = CollectionProjection<int>(controller: controller);
    addTearDown(projection.dispose);
    reads = 0;
    controller.collapseToLevel(count + 1);
    expect(projection.totalSlots, count + 1);
    controller.add(count);
    expect(projection.totalSlots, count + 2);
    expect(reads, lessThan(20 * count));
  });

  test('an item in several groups opens where it was closed', () {
    final group = GroupManager<_R>(
      options: [
        GroupOption<_R, String>.multi(
          id: 'g',
          valuesBuilder: (x) => x.g!.split(','),
        ),
      ],
    );
    final controller =
        CollectionController<_R>(
          keyOf: (x) => x.id,
          parentKeyOf: (x) => x.parent,
          treeInGroups: true,
          initialExpandDepth: 1,
          group: group,
        )..addAll([
          _row('x', g: 'a,b', parent: 'p'),
          _row('x1', g: 'a,b', parent: 'x'),
          _row('p', g: 'b'),
        ]);
    addTearDown(() {
      controller.dispose();
      group.close();
    });
    final kept = CollectionProjection<_R>(controller: controller);
    addTearDown(kept.dispose);
    expect(kept.totalSlots, shown(controller).length);
    expect(shown(controller), ['[a]', 'x', 'x1', '[b]', 'p', 'x']);
    var heard = 0;
    controller
      ..addChangeListener(() => heard++)
      ..setBranchExpanded('x', expanded: true);
    expect(heard, 1);
    expect(kept.totalSlots, 7);
    controller.setBranchExpanded('x', expanded: true);
    expect(heard, 1);
  });

  test('a branch that a filter hides opens without a change', () {
    final controller = make(groupBy: ['g'], tree: true)
      ..addAll([_row('a', g: 'x'), _row('a1', g: 'x', parent: 'a')]);
    filterBy(controller, 1);
    var heard = 0;
    controller
      ..addChangeListener(() => heard++)
      ..setBranchExpanded('a', expanded: true);
    expect(heard, 0);
    filterBy(controller, null);
    expect(shown(controller), ['[x]', 'a', 'a1']);
  });

  group('a restored state', () {
    final rows = [_row('a', g: 'x'), _row('b', g: 'y')];
    final branch = [_row('a'), _row('a1', parent: 'a')];

    test('holds for groups that load after it', () {
      final before = make()
        ..addAll(rows)
        ..setExpanded('g:x', expanded: false);
      final after = make()
        ..restoreState(saved(before))
        ..addAll(rows);
      expect(shown(after), ['[x]', '[y]', 'b']);
    });

    for (final startOpen in [false, true]) {
      test('holds for a branch whose rows come one by one, branches start '
          'open: $startOpen', () {
        final before = makeTree(startOpen: startOpen)
          ..addAll(branch)
          ..setExpanded('a', expanded: !startOpen);
        final after = makeTree(startOpen: startOpen)
          ..restoreState(saved(before));
        branch.forEach(after.add);
        expect(after.isExpanded('a'), !startOpen);
      });
    }

    test('holds for a group of the second stream snapshot', () async {
      final source = StreamController<List<_R>>();
      addTearDown(source.close);
      final controller = make()
        ..restoreState(unversioned(['x', 'y']))
        ..bindStream(source.stream);
      source.add([rows.first]);
      await pumpEventQueue();
      source.add(rows);
      await pumpEventQueue();
      expect(shown(controller), ['[x]', '[y]']);
    });

    test('gives way to later choices on any rebuild', () {
      final controller = make()..restoreState(unversioned(['x', 'gone']));
      rows.forEach(controller.add);
      controller
        ..setExpanded('g:x', expanded: true)
        ..setExpanded('g:y', expanded: false);
      filterBy(controller, 0);
      expect(shown(controller), ['[x]', 'a', '[y]']);
    });

    test('gives way to later choices when the next page arrives', () async {
      var page = 0;
      final controller = make(
        loader: (_) async => PageResponse(
          items: [
            _row('a$page', g: 'x'),
            _row('b$page', g: 'y$page'),
          ],
          nextToken: PageToken.offset(++page),
        ),
      )..restoreState(unversioned(['y7']));
      await controller.load();
      controller.setExpanded('g:x', expanded: false);
      await controller.load();
      expect(controller.containsKey('a1'), isTrue);
      expect(shown(controller), ['[x]', '[y0]', 'b0', '[y1]', 'b1']);
    });

    test('replaces what was decided before it', () {
      final controller = make()..addAll(rows);
      final open = saved(controller);
      controller
        ..setAllExpanded(expanded: false)
        ..restoreState(open);
      expect(shown(controller), ['[x]', 'a', '[y]', 'b']);
    });

    test('goes through a query string', () {
      final before = make(tree: true)
        ..collapseToLevel(1)
        ..setExpanded('g:a,b & c', expanded: false)
        ..setExpanded('é/1', expanded: true);
      final snapshot = before.captureState().collapse!;
      expect(
        CollapseSnapshot.fromQueryString(snapshot.toQueryString()),
        snapshot,
      );
      expect(CollapseSnapshot.fromJson(snapshot.toJson()), snapshot);
    });
  });

  group('a state saved with ids without a version', () {
    test('finds groups whose key holds a separator', () {
      final controller = make()
        ..addAll([_row('1', g: 'N/A'), _row('2', g: 'B')])
        ..restoreState(unversioned(['N/A']));
      expect(shown(controller), ['[N/A]', '[B]', '2']);
    });

    test('is kept by the next capture until its groups appear', () {
      final first = make()
        ..restoreState(unversioned(['x', 'y']))
        ..add(_row('a', g: 'x'));
      final second = make()
        ..restoreState(saved(first))
        ..addAll([_row('a', g: 'x'), _row('b', g: 'y')]);
      expect(shown(second), ['[x]', '[y]']);
    });

    test('gives way to a choice made under the id of now', () {
      final controller = make()
        ..restoreState(unversioned(['x']))
        ..setExpanded('g:x', expanded: true)
        ..add(_row('a', g: 'x'));
      expect(shown(controller), ['[x]', 'a']);
    });

    test('opens every node it does not list, unless it lists open ones', () {
      final rows = [_row('a'), _row('a1', parent: 'a')];
      expect(
        shown(
          makeTree()
            ..restoreState(unversioned(['b']))
            ..addAll(rows),
        ),
        ['a', 'a1'],
      );
      expect(
        shown(
          makeTree()
            ..restoreState(unversioned(['b'], ['c']))
            ..addAll(rows),
        ),
        ['a'],
      );
    });
  });

  group('a state saved with everything open opens everything', () {
    final rows = [_row('a', g: 'x'), _row('a1', g: 'x', parent: 'a')];
    final forms = <String, CollapseSnapshot Function(CollapseSnapshot)>{
      'as it is': (s) => s,
      'through JSON': (s) => CollapseSnapshot.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
      ),
      'through a query string': (s) =>
          CollapseSnapshot.fromQueryString(s.toQueryString()),
    };
    for (final tree in [false, true]) {
      CollectionController<_R> closed() =>
          make(groupBy: tree ? [] : ['g'], tree: tree, startOpen: false)
            ..addAll(rows);
      final open = tree ? ['a', 'a1'] : ['[x]', 'a', 'a1'];

      for (final MapEntry(key: name, value: form) in forms.entries) {
        test('tree: $tree, $name', () {
          final none = CollapseSnapshot.fromIds(const {});
          final controller = closed()
            ..restoreState(CollectionSnapshot(collapse: form(none)));
          expect(shown(controller), open);
          expect(form(none), none);
          final captured = (controller..root.expandAll()).root
              .captureCollapseState();
          controller
            ..setAllExpanded(expanded: false)
            ..restoreState(CollectionSnapshot(collapse: form(captured)));
          expect(shown(controller), open);
        });
      }

      test('tree: $tree, in the form of 0.1', () {
        final controller = closed()
          ..restoreState(
            decoded({
              'collapse': {'collapsedIds': <String>[]},
            }),
          );
        expect(shown(controller), open);
      });

      test('tree: $tree, but nothing recorded leaves the defaults', () {
        for (final form in forms.values) {
          const nothing = CollapseSnapshot.empty();
          final controller = closed()
            ..setAllExpanded(expanded: true)
            ..restoreState(CollectionSnapshot(collapse: form(nothing)));
          expect(shown(controller), [open.first]);
          expect(form(nothing), nothing);
        }
        final controller = closed()
          ..setAllExpanded(expanded: true)
          ..restoreState(decoded({}));
        expect(shown(controller), open);
      });
    }
  });

  group('ids without a version name groups of the restored grouping only', () {
    final rows = [
      _row('x', g: 'x', h: 'x'),
      _row('x1', g: 'x', h: 'x', parent: 'x'),
      _row('2', g: 'y', h: 'x'),
      _row('3', g: 'y', h: 'z'),
    ];
    final byG = decoded({
      'group': {
        'activeIds': ['g'],
      },
      'collapse': {
        'collapsedIds': ['x'],
      },
    });

    for (final slice in [null, 1]) {
      for (final (name, groupBy, tree) in [
        ('another grouping', ['h'], false),
        ('a tree with an item of that key', <String>[], true),
      ]) {
        test('while $name is shown, slices: ${slice != null}', () async {
          final controller = make(
            groupBy: groupBy,
            tree: tree,
            startOpen: true,
            sliceThreshold: slice,
          )..addAll(rows);
          await controller.whenSettled();
          controller.restoreState(byG);
          await controller.whenSettled();
          expect(shown(controller), ['[x]', '[y]', '2', '3']);
        });
      }
    }

    test('when a batch turns its options on in any order', () {
      final controller = make(groupBy: [])
        ..addAll([_row('1', g: 'x', h: 'z'), _row('2', g: 'y', h: 'z')])
        ..restoreState(unversioned(['x/z']));
      controller.batch(() {
        controller.group!['h']!.enabled = true;
        controller.group!['g']!.enabled = true;
      });
      expect(shown(controller), ['[x]', '[z]', '[y]', '[z]', '2']);
    });

    test('while a batch is still changing the grouping', () {
      final rows = [_row('1', g: 'x', h: 'z'), _row('2', g: 'y', h: 'x')];
      final controller = make(groupBy: [])
        ..addAll(rows)
        ..restoreState(unversioned(['x']));
      controller.batch(() {
        controller.group!['g']!.enabled = true;
        expect(controller.isExpanded('g:x'), isFalse);
        expect(controller.expandToKey('1'), isTrue);
        expect(controller.isExpanded('g:x'), isTrue);
        controller
          ..restoreState(byG)
          ..group!['g']!.enabled = false
          ..group!['h']!.enabled = true;
        expect(controller.isExpanded('h:x'), isTrue);
        expect(
          controller.captureState().collapse!.toJson(),
          containsPair('idsGroupedBy', ['g']),
        );
      });
      expect(shown(controller), ['[z]', '1', '[x]', '2']);
      controller.batch(() {
        controller.group!['h']!.enabled = false;
        controller.group!['g']!.enabled = true;
      });
      expect(shown(controller), ['[x]', '[y]', '2']);
    });

    test('whatever a batch turned on and off again on the way', () {
      List<String>? groupedBy(CollectionController<Object?> controller) =>
          (controller.captureState().collapse!.toJson()['idsGroupedBy']
                  as List?)
              ?.cast();
      final rows = [_row('1', g: 'x', h: 'z'), _row('2', g: 'y', h: 'x')];

      // Nothing was grouped before it: the grouping at its end counts.
      final late = make(groupBy: [])
        ..addAll(rows)
        ..restoreState(unversioned(['x']))
        ..batch(() {});
      late
        ..batch(() => late.group!['g']!.enabled = true)
        ..batch(() {
          late.group!['g']!.enabled = false;
          late.group!['h']!.enabled = true;
        });
      expect(late.isExpanded('h:x'), isTrue);
      expect(groupedBy(late), ['g']);

      // A level that was added and dropped with the others leaves no trace.
      late
        ..batch(() {
          late.group!['h']!.enabled = false;
          late.group!['g']!.enabled = true;
        })
        ..batch(() {
          late.group!['h']!.enabled = true;
          late.group!['g']!.enabled = false;
        });
      expect(groupedBy(late), ['g']);
    });

    test('also when another one is chosen before the group loads', () {
      final controller = make(groupBy: [])..restoreState(byG);
      controller.group!
        ..['g']!.enabled = false
        ..['h']!.enabled = true;
      controller.addAll(rows);
      expect(shown(controller), ['[x]', 'x', 'x1', '2', '[z]', '3']);
      controller.group!
        ..['h']!.enabled = false
        ..['g']!.enabled = true;
      expect(shown(controller), ['[x]', '[y]', '2', '3']);
    });

    test('which can be chosen after the state is restored', () {
      final controller = make(groupBy: [])..restoreState(unversioned(['x']));
      controller.group!['g']!.enabled = true;
      controller.addAll(rows);
      expect(shown(controller), ['[x]', '[y]', '2', '3']);
    });

    test('whose levels are turned on one after the other', () {
      final controller = make(groupBy: [])
        ..restoreState(unversioned(['x/i']))
        ..addAll([_row('1', g: 'x', h: 'i'), _row('2', g: 'x', h: 'j')]);
      controller.group!['g']!.enabled = true;
      controller.group!['h']!.enabled = true;
      expect(shown(controller), ['[x]', '[i]', '[j]', '2']);
    });

    test('and are kept as they came, also in later states', () {
      final id = List.filled(600, 'k').join('/');
      final controller = make(groupBy: ['g', 'h'])
        ..restoreState(unversioned([id]))
        ..addAll([
          _row('1', g: 'k', h: id.substring(2)),
          _row('2', g: id.substring(0, 1197), h: 'k'),
          _row('3', g: 'k', h: 'k'),
        ]);
      for (final c in [
        controller,
        make(groupBy: ['g', 'h']),
      ]) {
        if (c != controller) {
          c
            ..restoreState(saved(controller))
            ..addAll(controller.sourceItems);
        }
        expect(shown(c).where((row) => !row.startsWith('[')), ['3']);
        final collapse = c.captureState().collapse!;
        expect(collapse.toQueryString().length, lessThan(2 * id.length + 100));
        expect(CollapseSnapshot.fromJson(collapse.toJson()), collapse);
        expect(
          CollapseSnapshot.fromQueryString(collapse.toQueryString()),
          collapse,
        );
      }
    });

    test('and the id a group has now goes before the one it had', () {
      for (final (closed, open, rows) in [
        ('g:x', 'x', ['[x]']),
        ('x', 'g:x', ['[x]', '1']),
      ]) {
        final controller = make()
          ..restoreState(unversioned([closed], [open]))
          ..add(_row('1', g: 'x'));
        expect(shown(controller), rows);
      }
    });

    test('on every level, a separator in a key or not', () {
      final controller = make(groupBy: ['g', 'h'])
        ..restoreState(unversioned(['a/b', 'a/b/c']))
        ..addAll([
          _row('1', g: 'a', h: 'b'),
          _row('2', g: 'a', h: 'c'),
          _row('3', g: 'a/b', h: 'c'),
          _row('4', g: 'a', h: 'b/c'),
          _row('5', g: 'b', h: 'c'),
        ]);
      expect(shown(controller), [
        ...['[a]', '[b]', '[c]', '2', '[b/c]'],
        '[a/b]',
        ...['[b]', '[c]', '5'],
      ]);
    });
  });

  group('a choice lasts', () {
    test('while its group is empty in the middle of a batch', () {
      for (final swap in <void Function(CollectionController<_R>)>[
        (c) => c.batch(() {
          c
            ..update('b', (_) => _row('b', g: 'x'))
            ..update('a', (_) => _row('a', g: 'y'));
        }),
        (c) => c
          ..queueUpdates([_row('b', g: 'x'), _row('a', g: 'y')])
          ..flushUpdates(),
      ]) {
        final controller = make()
          ..addAll([_row('a', g: 'x'), _row('b', g: 'y')])
          ..setExpanded('g:y', expanded: false);
        swap(controller);
        expect(controller.isExpanded('g:y'), isFalse);
      }
    });

    for (final tree in [false, true]) {
      test('when the only row of its group leaves a subgroup, in a tree: '
          '$tree', () {
        final controller = make(groupBy: ['g', 'h'], tree: tree)
          ..addAll([_row('a', g: 'x', h: 'open'), _row('b', g: 'y')])
          ..setExpanded('g:x', expanded: false)
          ..update('a', (_) => _row('a', g: 'x'));
        expect(controller.isExpanded('g:x'), isFalse);
      });
    }

    test('through another grouping, which has its own', () {
      final controller = make()
        ..addAll([_row('a', g: 'x', h: 'x')])
        ..setExpanded('g:x', expanded: false);
      final options = controller.group!;
      options['h']!.enabled = true;
      options['g']!.enabled = false;
      expect(shown(controller), ['[x]', 'a']);
      options['g']!.enabled = true;
      options['h']!.enabled = false;
      expect(shown(controller), ['[x]']);
    });

    test('made while its grouping is off', () {
      final controller = make(groupBy: ['h'], tree: true, startOpen: true)
        ..add(_row('a', g: 'x', h: 'z'))
        ..setExpanded('g:x', expanded: false);
      controller.group!['g']!.enabled = true;
      expect(controller.isExpanded('g:x'), isFalse);
    });
  });

  group('all at once', () {
    test('holds for groups that load later', () {
      final controller = make()
        ..setAllExpanded(expanded: false)
        ..add(_row('a', g: 'x'));
      expect(shown(controller), ['[x]']);
      controller
        ..setAllExpanded(expanded: true)
        ..add(_row('b', g: 'y'));
      expect(shown(controller), ['[x]', 'a', '[y]', 'b']);
    });

    test('collapseToLevel opens the outer levels, also of later groups', () {
      final controller = make(groupBy: ['g', 'h'])
        ..add(_row('a', g: 'x', h: '1'))
        ..setExpanded('g:x', expanded: false)
        ..collapseToLevel(1)
        ..add(_row('b', g: 'y', h: '2'));
      expect(shown(controller), ['[x]', '[1]', '[y]', '[2]']);
      controller.collapseToLevel(2);
      expect(shown(controller), ['[x]', '[1]', 'a', '[y]', '[2]', 'b']);
    });

    test('counts the levels a row is under, in a group or in none', () {
      final controller = make(groupBy: ['g', 'h'], tree: true)
        ..addAll([
          for (final (id, g, h) in [('a', 'x', 'q'), ('b', 'x', null)]) ...[
            _row(id, g: g, h: h),
            _row('${id}1', g: g, h: h, parent: id),
            _row('${id}2', g: g, h: h, parent: '${id}1'),
          ],
          _row('c'),
          _row('c1', parent: 'c'),
          _row('c2', parent: 'c1'),
        ]);
      for (final (level, rows) in [
        (0, ['[x]', 'c']),
        (1, ['[x]', '[q]', 'b', 'c', 'c1']),
        (2, ['[x]', '[q]', 'a', 'b', 'b1', 'c', 'c1', 'c2']),
        (3, ['[x]', '[q]', 'a', 'a1', 'b', 'b1', 'b2', 'c', 'c1', 'c2']),
      ]) {
        controller.collapseToLevel(level);
        expect(shown(controller), rows, reason: 'level $level');
      }
    });

    test('tells listeners only when something shown opens or closes', () {
      for (final (groupBy, tree) in [
        (['g'], false),
        (<String>[], true),
        (['g'], true),
      ]) {
        final controller = make(groupBy: groupBy, tree: tree, startOpen: true)
          ..addAll([
            _row('a', g: 'x'),
            _row('a1', g: 'x', parent: 'a'),
            _row('b', g: 'y'),
          ]);
        final id = tree ? 'a' : 'g:x';
        var heard = 0;
        controller.addChangeListener(() => heard++);
        void expectHeard(int times, void Function() change) {
          heard = 0;
          change();
          expect(heard, times, reason: '$groupBy, tree: $tree');
        }

        expectHeard(0, () => controller.setAllExpanded(expanded: true));
        controller
          ..setExpanded(id, expanded: false)
          ..setExpanded(id, expanded: true);
        expectHeard(0, () => controller.setAllExpanded(expanded: true));
        controller.setExpanded(id, expanded: false);
        expectHeard(1, () => controller.setAllExpanded(expanded: true));
        expectHeard(1, () => controller.setAllExpanded(expanded: false));
        expectHeard(0, () => controller.collapseToLevel(0));
        expectHeard(1, () => controller.collapseToLevel(1));
      }
    });

    test('is the same from the root node', () {
      final controller = make()..root.expandAll();
      final fromRoot = controller.captureState().collapse;
      controller.setAllExpanded(expanded: true);
      expect(fromRoot, controller.captureState().collapse);
    });

    test('collapseToLevel counts the levels a group of a tree shows', () {
      final controller = make(tree: true)
        ..addAll([
          _row('a', g: 'x', parent: 'top'),
          _row('a1', g: 'x', parent: 'a'),
          _row('a11', g: 'x', parent: 'a1'),
        ])
        ..collapseToLevel(2);
      final kept = CollectionProjection<_R>(controller: controller);
      addTearDown(kept.dispose);
      expect(shown(controller), ['[x]', 'a', 'a1']);
      // Its parent is in another group, where it is no level above it.
      controller.add(_row('top', g: 'y'));
      expect(shown(controller), ['[x]', 'a', 'a1', '[y]', 'top']);
      expect(kept.totalSlots, 5);
    });

    test('is one change', () {
      final controller = make()
        ..addAll([for (var i = 0; i < 50; i++) _row('$i', g: '$i')]);
      final heard = <CollectionChange>[];
      controller
        ..addChangeListener(() => heard.addAll(controller.changes))
        ..setAllExpanded(expanded: false);
      expect(
        heard.single,
        isA<CollectionRebuilt>().having(
          (change) => change.cause,
          'cause',
          CollectionRebuildCause.expansion,
        ),
      );
      controller.setAllExpanded(expanded: false);
      expect(heard, hasLength(1));
    });
  });

  group('initialExpandDepth', () {
    final rows = [
      _row('a', g: 'x'),
      _row('a1', g: 'x', parent: 'a'),
      _row('a11', g: 'x', parent: 'a1'),
      _row('a111', g: 'x', parent: 'a11'),
    ];

    test('is how many levels of branches start open, however they load', () {
      for (final groupBy in [
        <String>[],
        ['g'],
      ]) {
        for (var depth = 0; depth < 4; depth++) {
          final controller = make(groupBy: groupBy, tree: true, depth: depth);
          rows.reversed.forEach(controller.add);
          expect(shown(controller), [
            if (groupBy.isNotEmpty) '[x]',
            for (final row in rows.take(depth + 1)) row.id,
          ]);
        }
      }
    });

    test('gives way to every decision', () {
      final controller = make(groupBy: [], tree: true, depth: 1)..addAll(rows);
      controller
        ..setExpanded('a', expanded: false)
        ..setExpanded('a1', expanded: true);
      expect(shown(controller), ['a']);
      controller.setExpanded('a', expanded: true);
      expect(shown(controller), ['a', 'a1', 'a11']);
      controller.setAllExpanded(expanded: true);
      expect(shown(controller), ['a', 'a1', 'a11', 'a111']);
      controller.restoreState(
        const CollectionSnapshot(collapse: CollapseSnapshot.empty()),
      );
      expect(shown(controller), ['a', 'a1']);
    });

    test('goes before initiallyExpanded and is not negative', () {
      final controller = make(
        groupBy: [],
        tree: true,
        depth: 1,
        startOpen: true,
      )..addAll(rows);
      expect(shown(controller), ['a', 'a1']);
      expect(
        () => make(tree: true, depth: -1),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('a filter opens the branches of its matches', () {
    late CollectionController<_R> controller;

    setUp(() {
      controller = makeTree()
        ..addAll([
          _row('a'),
          _row('a1', parent: 'a', n: 5),
          _row('b'),
          _row('b1', parent: 'b', n: 6),
        ]);
      filterBy(controller, 5);
      expect(shown(controller), ['a', 'a1', 'b', 'b1']);
    });

    test('until one is closed, at once', () {
      controller.setExpanded('a', expanded: false);
      expect(shown(controller), ['a', 'b', 'b1']);
    });

    test('until all are closed', () {
      controller.setAllExpanded(expanded: false);
      expect(shown(controller), ['a', 'b']);
    });

    test('and a new filter does so again', () {
      controller.setAllExpanded(expanded: false);
      filterBy(controller, 6);
      expect(shown(controller), ['b', 'b1']);
    });

    test('and leaves the choices as they were', () {
      filterBy(controller, null);
      expect(shown(controller), ['a', 'b']);
      expect(controller.captureState().collapse!.isEmpty, isTrue);
    });

    test('and what is chosen under it stays without it', () {
      controller
        ..setExpanded('a', expanded: false)
        ..setExpanded('a', expanded: true);
      filterBy(controller, null);
      expect(shown(controller), ['a', 'a1', 'b']);
    });
  });

  group('a state restored under the filter it was captured under shows the '
      'same rows', () {
    final rows = [
      _row('a'),
      _row('a1', parent: 'a', n: 5),
      _row('b'),
      _row('b1', parent: 'b', n: 6),
      _row('c'),
      _row('c1', parent: 'c'),
    ];
    final changes = <String, void Function(CollectionController<_R>)>{
      'nothing': (c) {},
      'a branch closed': (c) => c.setExpanded('a', expanded: false),
      'a branch closed and opened': (c) => c
        ..setExpanded('a', expanded: false)
        ..setExpanded('a', expanded: true),
      'all closed': (c) => c.setAllExpanded(expanded: false),
      'all closed and one opened': (c) => c
        ..setAllExpanded(expanded: false)
        ..setExpanded('b', expanded: true),
    };
    for (final startOpen in [false, true]) {
      for (final MapEntry(key: name, value: change) in changes.entries) {
        test('$name, start open: $startOpen', () {
          final controller = makeTree(startOpen: startOpen)..addAll(rows);
          filterBy(controller, 5);
          change(controller);
          final before = shown(controller);
          final state = controller.captureState();
          controller.restoreState(state);
          expect(shown(controller), before, reason: 'at once');
          controller
            ..setAllExpanded(expanded: startOpen)
            ..restoreState(CollectionSnapshot(collapse: state.collapse));
          expect(shown(controller), before, reason: 'the expansion alone');
          filterBy(controller, null);
          controller.restoreState(state);
          expect(shown(controller), before, reason: 'with the filter');

          final collapse = state.collapse!;
          for (final stored in [
            decoded(state.toJson()).collapse!,
            CollapseSnapshot.fromQueryString(collapse.toQueryString()),
          ]) {
            expect(stored, collapse);
            final later = makeTree(startOpen: startOpen);
            filterBy(later, 5);
            later
              ..restoreState(CollectionSnapshot(collapse: stored))
              ..addAll(rows);
            expect(shown(later), before, reason: 'before its rows load');
          }
        });
      }
    }

    test('in slices', () async {
      final controller = make(
        groupBy: [],
        tree: true,
        startOpen: true,
        sliceThreshold: 1,
      )..addAll(rows);
      filterBy(controller, 5);
      await controller.whenSettled();
      controller.setExpanded('a', expanded: false);
      final state = controller.captureState();
      filterBy(controller, null);
      controller.restoreState(state);
      await controller.whenSettled();
      expect(shown(controller), ['a', 'b', 'b1']);
    });

    test('while another filter opens the branches of its matches', () {
      final controller = makeTree()..addAll(rows);
      filterBy(controller, 5);
      controller.setAllExpanded(expanded: false);
      final state = controller.captureState();
      filterBy(controller, null);
      controller.restoreState(state);
      filterBy(controller, 6);
      expect(shown(controller), ['b', 'b1']);
    });
  });

  test('a header is labelled by its group key, a branch by its whole key', () {
    final controller = makeTree()
      ..addAll([
        for (final key in ['PROJ:12', 'a:b/c:d']) ...[
          _row(key),
          _row('$key 1', parent: key),
        ],
      ]);
    final p = CollectionProjection<_R>(controller: controller);
    addTearDown(p.dispose);
    final labels = <String>[];
    p.expandWhere((info) {
      labels.add(info.label);
      return info.label == 'PROJ:12';
    });
    expect(labels, ['PROJ:12', 'a:b/c:d']);
    expect(shown(controller), ['PROJ:12', 'PROJ:12 1', 'a:b/c:d']);
    expect(
      shown(make()..addAll([_row('1', g: 'PROJ:12'), _row('2', g: 'a/b')])),
      ['[PROJ:12]', '1', '[a/b]', '2'],
    );
  });

  group('ids', () {
    test('a group and an item with the same text have their own choice', () {
      final controller = make(tree: true, startOpen: true)
        ..addAll([_row('x', g: 'x'), _row('x1', g: 'x', parent: 'x')])
        ..setExpanded('x', expanded: false);
      expect(shown(controller), ['[x]', 'x']);
      controller
        ..setExpanded('x', expanded: true)
        ..setExpanded('g:x', expanded: false);
      expect(shown(controller), ['[x]']);
      expect(controller.isExpanded('x'), isTrue);
    });

    test('an item whose key reads like a group id is opened as the item', () {
      final controller = make(tree: true)
        ..addAll([
          _row('g:7', g: 'x'),
          _row('c1', g: 'x', parent: 'g:7'),
          _row('h:1', g: 'x'),
          _row('c2', g: 'x', parent: 'h:1'),
        ]);
      expect(shown(controller), ['[x]', 'g:7', 'h:1']);
      for (final (id, open) in [
        ('g:7', ['[x]', 'g:7', 'c1', 'h:1']),
        ('h:1', ['[x]', 'g:7', 'h:1', 'c2']),
      ]) {
        controller.setExpanded(id, expanded: true);
        expect(controller.isExpanded(id), isTrue);
        expect(shown(controller), open);
        controller.setExpanded(id, expanded: false);
        expect(controller.isExpanded(id), isFalse);
      }
      final p = CollectionProjection<_R>(controller: controller);
      addTearDown(p.dispose);
      p.toggleCollapse('g:7');
      expect(shown(controller), ['[x]', 'g:7', 'c1', 'h:1']);
    });

    test('an id that is both names the item while nothing is grouped', () {
      final controller = make(groupBy: [], tree: true)
        ..addAll([_row('h:1'), _row('c', parent: 'h:1'), _row('1', h: '1')]);
      expect(shown(controller), ['h:1', '1']);
      controller.setExpanded('h:1', expanded: true);
      expect(controller.isExpanded('h:1'), isTrue);
      expect(shown(controller), ['h:1', 'c', '1']);
    });

    test('an id that is both names the group, shown or not; the item is '
        'opened by its key', () {
      final controller = make(tree: true)
        ..addAll([
          _row('g:7', g: 'x', n: 5),
          _row('c1', g: 'x', parent: 'g:7', n: 5),
          _row('2', g: '7'),
        ]);
      expect(shown(controller), ['[x]', 'g:7', '[7]', '2']);
      controller.setBranchExpanded('g:7', expanded: true);
      expect(shown(controller), ['[x]', 'g:7', 'c1', '[7]', '2']);
      filterBy(controller, 5);
      controller.setExpanded('g:7', expanded: false);
      expect(controller.isExpanded('g:7'), isFalse);
      expect(controller.isBranchExpanded('g:7'), isTrue);
      filterBy(controller, null);
      expect(shown(controller), ['[x]', 'g:7', 'c1', '[7]']);
    });

    test('an item of a grouped tree can have the key of the root', () {
      final controller = make(tree: true)
        ..addAll([_row('root', g: 'x'), _row('r1', g: 'x', parent: 'root')]);
      expect(controller.isExpanded('root'), isFalse);
      controller.setExpanded('root', expanded: true);
      expect(shown(controller), ['[x]', 'root', 'r1']);
      expect(controller.isExpanded('root'), isTrue);
      final p = CollectionProjection<_R>(controller: controller);
      addTearDown(p.dispose);
      p.toggleCollapse('root');
      expect(shown(controller), ['[x]', 'root']);
    });

    test('groupIdFor names a group before it loads', () {
      final controller = make(groupBy: ['g', 'h']);
      final id = controller.groupIdFor(['N/A', '50%']);
      expect(CollectionController.groupKeysOf(id), ['N/A', '50%']);
      controller
        ..setExpanded(id, expanded: false)
        ..add(_row('a', g: 'N/A', h: '50%'));
      expect(controller.root.children.single.children.single.id, id);
      expect(shown(controller), ['[N/A]', '[50%]']);
    });

    test('groupIdFor needs one value for each level it names', () {
      final controller = make();
      expect(() => controller.groupIdFor([]), throwsArgumentError);
      expect(() => controller.groupIdFor(['x', 'y']), throwsArgumentError);
    });

    test('a key alone names no group', () {
      final controller = make()..add(_row('a', g: 'x'));
      expect(
        () => controller.setExpanded('x', expanded: false),
        throwsArgumentError,
      );
      expect(shown(controller), ['[x]', 'a']);
    });
  });

  group('a branch and a group that a filter hides', () {
    test('are open or closed as they start', () {
      for (final startOpen in [true, false]) {
        final tree = makeTree(startOpen: startOpen)
          ..addAll([_row('a', n: 1), _row('b', parent: 'a', n: 1), _row('c')]);
        final groups = make(startOpen: startOpen)
          ..addAll([_row('a', g: 'x', n: 1), _row('b', g: 'y')]);
        filterBy(tree, 2);
        filterBy(groups, 1);
        expect(tree.isExpanded('a'), startOpen);
        expect(tree.isBranchExpanded('a'), startOpen);
        expect(groups.isExpanded('g:x'), startOpen);
        expect(groups.isExpanded('g:y'), startOpen);
      }
    });

    test('are at the level they have without the filter', () {
      for (final groupBy in [
        ['g'],
        <String>[],
      ]) {
        final controller = make(groupBy: groupBy, tree: true)
          ..addAll([
            _row('1', g: 'x'),
            _row('2', g: 'x', parent: '1'),
            _row('3', g: 'x', parent: '2'),
            _row('4', g: 'x', parent: '3'),
          ])
          ..collapseToLevel(groupBy.length + 2);
        filterBy(controller, 1);
        expect(
          [for (final id in '1234'.split('')) controller.isExpanded(id)],
          [true, true, false, false],
        );
      }
    });
  });

  test('a branch that is not loaded is closed until it is opened', () {
    final tree = makeTree(startOpen: true)..add(_row('a'));
    expect(tree.isExpanded('b'), isFalse);
    tree.setExpanded('b', expanded: true);
    expect(tree.isExpanded('b'), isTrue);
  });

  test('the nodes of a collection write the same record', () {
    final controller = make()..addAll([_row('a', g: 'x'), _row('b', g: 'y')]);
    controller.root.child('g:x')!.toggle();
    expect(controller.isExpanded('g:x'), isFalse);
    controller
      ..remove('a')
      ..add(_row('a', g: 'x'));
    expect(controller.isExpanded('g:x'), isFalse);
    controller.root.expandAll();
    expect(controller.captureState().collapse!.collapsedIds, isEmpty);
    controller.root.collapseToLevel(1);
    controller.add(_row('c', g: 'z'));
    expect(controller.root.children.every((n) => n.isCollapsed), isTrue);
  });
}
