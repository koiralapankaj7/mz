// What a search over a collection finds after items were changed in place:
// `CollectionController.update` with an updater that returns the same object.

import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

class _Person {
  _Person(this.id, this.name, this.team);

  final String id;
  String name;
  String team;
}

class _Bench {
  _Bench({bool grouped = false}) {
    team.enabled = grouped;
    people
      ..addAll([
        for (final (i, name) in ['Ann', 'Bob', 'Cid', 'Dan', 'Eve'].indexed)
          _Person('$i', name, i.isEven ? 'A' : 'B'),
      ])
      ..addChangeListener(() => reads = 0);
    search = CellSearch<_Person>.collection(
      people,
      textOf: (person, field) {
        reads++;
        return field == 'name' ? person.name : person.team;
      },
    );
  }

  final team = GroupOption<_Person, String>(
    id: 'team',
    valueBuilder: (person) => person.team,
  );
  final inTeam = Filter<_Person, String>(
    id: 'team',
    test: (person, team) => person.team == team,
  );
  late final sort = SortManager<_Person>(
    options: [
      ValueSortOption<_Person, String>(
        id: 'name',
        sortIdentifier: (person) => person.name,
      ),
    ],
  )..clearSorts();
  late final people = CollectionController<_Person>(
    keyOf: (person) => person.id,
    sort: sort,
    filter: FilterManager<_Person>(filters: [inTeam]),
    group: GroupManager<_Person>(options: [team]),
  );
  late final CellSearch<_Person> search;

  /// The texts read since the last change.
  int reads = 0;

  List<String> find(String query, {int limit = 100}) {
    search.search(query, fields: ['name', 'team'], limit: limit);
    return cellsOf(search);
  }

  static List<String> cellsOf(CellSearch<_Person> search) => [
    for (final match in search.matches)
      '${match.index} ${match.key} ${match.field}',
  ];

  void rename(String key, String name, {String? team}) =>
      people.update(key, (person) {
        return person
          ..name = name
          ..team = team ?? person.team;
      });

  void dispose() {
    search.dispose();
    people.dispose();
  }
}

void main() {
  late _Bench bench;

  void start({bool grouped = false}) {
    bench = _Bench(grouped: grouped);
    addTearDown(bench.dispose);
  }

  test('a renamed item is found by its new name only', () {
    start();
    expect(bench.find('ann'), ['0 0 name']);
    bench.rename('0', 'Zoe');
    expect(bench.search.count, 0);
    expect(bench.find('zoe'), ['0 0 name']);
  });

  test('also when nothing was searched meanwhile', () {
    start();
    expect(bench.find('ann'), ['0 0 name']);
    expect(bench.find(''), isEmpty);
    bench.rename('0', 'Zoe');
    expect(bench.find('ann'), isEmpty);
    expect(bench.find('zoe'), ['0 0 name']);
  });

  test('also when it goes to another group', () {
    start(grouped: true);
    expect(bench.find('zoe'), isEmpty);
    bench.rename('0', 'Zoe', team: 'B');
    expect(bench.search.count, 1);
  });

  test('also in one batch with a sort, which reads that item alone', () {
    start();
    expect(bench.find('zoe'), isEmpty);
    bench.people.batch(() {
      bench.rename('0', 'Zoe');
      bench.sort.setCurrentById('name');
    });
    expect(bench.reads, 2, reason: 'one item with two fields');
    expect(bench.search.count, 1);
  });

  test('a search is no longer cut short once the hit over the limit goes', () {
    start();
    expect(bench.find('n', limit: 1), ['0 0 name']);
    expect(bench.search.truncated, isTrue, reason: 'Ann, then Dan');
    bench.rename('3', 'Bob');
    expect(bench.search.truncated, isFalse);
    expect(bench.search.count, 1);
  });

  test('random changes in place: as a new search finds it', () {
    const names = ['ann', 'anna', 'bob', 'nan', 'zoe'];
    for (final seed in fuzzSeeds(300)) {
      final random = Random(seed);
      start(grouped: random.nextBool());
      String any(List<String> of) => of[random.nextInt(of.length)];
      var query = '';
      var limit = 100;
      void change() {
        switch (random.nextInt(5)) {
          case 0:
            bench.sort.setCurrentById('name');
          case 1:
            bench.inTeam.toggle(any(['A', 'B']));
          default:
            bench.rename(
              '${random.nextInt(5)}',
              any(names),
              team: any(['A', 'B', 'C']),
            );
        }
      }

      for (var step = 0; step < 12; step++) {
        switch (random.nextInt(4)) {
          case 0:
            query = any(['', 'a', 'an', 'b', 'nn']);
            limit = 1 + random.nextInt(4);
            bench.find(query, limit: limit);
          case 1:
            bench.people.batch(() {
              change();
              change();
            });
          default:
            change();
        }
        if (random.nextInt(3) == 0) continue;
        final fresh = CellSearch<_Person>(
          rows: () => bench.people.items,
          keyOf: (person) => person.id,
          textOf: (person, field) =>
              field == 'name' ? person.name : person.team,
        )..search(query, fields: ['name', 'team'], limit: limit);
        final reason = 'seed $seed, step $step, "$query" up to $limit';
        expect(
          _Bench.cellsOf(bench.search),
          _Bench.cellsOf(fresh),
          reason: reason,
        );
        expect(bench.search.truncated, fresh.truncated, reason: reason);
        fresh.dispose();
      }
    }
  });
}
