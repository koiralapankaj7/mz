// CellSearch: the matching of mz_table's MzTableFind
// (mz_table_find_options_test, mz_table_find_large_test), with the cell
// texts kept between searches and the matches following a collection's
// changes item by item (review M5).
// ignore_for_file: avoid_print

import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, String name, String city, int qty});

final _rows = <_Row>[
  (id: 'r0', name: 'Toronto office', city: 'Toronto', qty: 10),
  (id: 'r1', name: 'Tor depot', city: 'Ottawa', qty: 120),
  (id: 'r2', name: 'Store_tor', city: 'Montreal', qty: 7),
  (id: 'r3', name: 'TOR tor Tor', city: 'Toronto', qty: 1200),
  (id: 'r4', name: 'élan', city: 'Québec', qty: 3),
];

const _fields = ['name', 'city', 'qty'];

/// Counts reads of the name field's text.
int _nameReads = 0;

String? _textOf(_Row row, Object field) => switch (field) {
  'name' => (_nameReads++, row.name).$2,
  'city' => row.city,
  'qty' => '${row.qty}',
  _ => null,
};

CellSearch<_Row> _find([List<_Row>? rows]) {
  final find = CellSearch<_Row>(
    rows: () => rows ?? _rows,
    keyOf: (r) => r.id,
    textOf: _textOf,
  );
  addTearDown(find.dispose);
  return find;
}

List<String> _cells(CellSearch<Object?> find) => [
  for (final m in find.matches) '${m.key}/${m.field}',
];

void main() {
  setUp(() => _nameReads = 0);

  test('whole word matches only whole words', () {
    final find = _find()..search('tor', fields: _fields, wholeWord: true);
    expect(find.wholeWord, isTrue);
    expect(_cells(find), ['r1/name', 'r3/name']);
    expect(find.rangesIn('Tor depot'), [(start: 0, end: 3)]);
    expect(find.rangesIn('Store_tor'), isEmpty, reason: '_ is a word part');
    expect(find.rangesIn('a-tor.'), [(start: 2, end: 5)]);
    // Letters beyond ASCII are word parts too.
    find.search('lan', fields: _fields, wholeWord: true);
    expect(find.matches, isEmpty);
  });

  test('case sensitivity and every range in a cell', () {
    final find = _find()..search('tor', fields: _fields);
    expect(_cells(find), [
      'r0/name',
      'r0/city',
      'r1/name',
      'r2/name',
      'r3/name',
      'r3/city',
    ]);
    expect(find.rangesIn('TOR tor Tor'), [
      (start: 0, end: 3),
      (start: 4, end: 7),
      (start: 8, end: 11),
    ]);
    find.search('Tor', fields: _fields, caseSensitive: true);
    expect(find.caseSensitive, isTrue);
    expect(_cells(find), [
      'r0/name',
      'r0/city',
      'r1/name',
      'r3/name',
      'r3/city',
    ]);
    expect(find.rangesIn('TOR tor Tor'), [(start: 8, end: 11)]);
  });

  test('a regular expression, and an invalid one', () {
    final find = _find()..search(r'^\d{3,}$', fields: _fields, regex: true);
    expect(find.regex, isTrue);
    expect(find.patternError, isNull);
    expect(_cells(find), ['r1/qty', 'r3/qty']);
    expect(find.rangesIn('1200'), [(start: 0, end: 4)]);
    find.search('t.r', fields: _fields, regex: true, wholeWord: true);
    expect(_cells(find), ['r1/name', 'r3/name']);
    // Empty matches find nothing.
    find.search('x*', fields: _fields, regex: true);
    expect(find.matches, isEmpty);
    find.search('(unclosed', fields: _fields, regex: true);
    expect(find.matches, isEmpty);
    expect(find.patternError, isA<FormatException>());
    expect(find.rangesIn('(unclosed'), isEmpty);
  });

  test('ordinary patterns with nested repeats find their text', () {
    for (final (pattern, name) in [
      (r'(\d{1,3}\.){3}\d{1,3}', '10.0.0.1'),
      (r'(\w+\s)+end', 'at the end'),
      (r'(\d+,)*\d+', '1,234'),
      ('([A-Z][a-z]+ ?)+', 'New York'),
      (r'(?<=\$)(\d+,)*\d+', r'$1,234'),
    ]) {
      final find = _find([(id: 'r', name: name, city: '', qty: 0)])
        ..search(pattern, fields: const ['name'], regex: true);
      expect((find.patternError, find.count), (null, 1), reason: pattern);
    }
  });

  test('only the fields given are searched and read', () {
    final find = _find()..search('tor', fields: const ['city']);
    expect(find.fields, ['city']);
    expect(_cells(find), ['r0/city', 'r3/city']);
    expect(_nameReads, 0, reason: 'fields out of scope are not read');
    find.search('tor', fields: _fields);
    expect(find.matches, hasLength(6));
  });

  test('texts are read once: other queries read nothing (review M5)', () {
    final find = _find()..search('t', fields: _fields);
    expect(_nameReads, _rows.length);
    _nameReads = 0;
    for (final query in ['to', 'toro', 'Tor', 'xyz', 'e']) {
      find.search(query, fields: _fields);
    }
    find.search('tor', fields: _fields, wholeWord: true);
    find.search('t.r', fields: _fields, regex: true, wholeWord: true);
    expect(_nameReads, 0);
    expect(_cells(find), ['r1/name', 'r3/name']);
    // A new item object is read again; one changed in place once
    // invalidated.
    final rows = [..._rows];
    final find2 = _find(rows)..search('x', fields: _fields);
    _nameReads = 0;
    rows[1] = (id: 'r1', name: 'Tor X', city: 'Ottawa', qty: 120);
    find2.refresh();
    expect(_nameReads, 1);
    expect(_cells(find2), ['r1/name']);
    find2
      ..invalidate(['r0'])
      ..refresh();
    expect(_nameReads, 2);
  });

  test('a limit cuts the matches short', () {
    final find = _find()..search('t', fields: _fields, limit: 2);
    expect(find.truncated, isTrue);
    expect(find.count, 2);
    expect(_cells(find), ['r0/name', 'r0/city']);
    find.search('t', fields: _fields);
    expect(find.truncated, isFalse);
  });

  test('next and previous wrap; the current match follows its cell', () {
    final rows = [..._rows];
    final find = _find(rows)..search('tor', fields: _fields);
    var notified = 0;
    find.addChangeListener(() => notified++);
    expect(find.current, isNull);
    expect(find.previous()?.key, 'r3');
    expect(find.next()?.key, 'r0');
    find
      ..next() // r0/city
      ..next(); // r1/name
    expect(notified, 4);
    expect(find.current, const CellMatch(index: 1, key: 'r1', field: 'name'));
    expect(find.isCurrent('r1', 'name'), isTrue);
    expect(find.isMatch('r1', 'city'), isFalse);
    // r0 no longer matches: r1/name moves up but stays current.
    rows[0] = (id: 'r0', name: 'Head office', city: 'Ottawa', qty: 10);
    find.refresh();
    expect(find.current?.key, 'r1');
    expect(find.currentIndex, 0);
    // The current cell gone: no current match.
    rows.removeAt(1);
    find.refresh();
    expect(find.currentIndex, -1);
    // The same query starts over.
    find
      ..next()
      ..search('tor', fields: _fields);
    expect(find.currentIndex, -1);
    find.clear();
    expect(find.matches, isEmpty);
    expect(find.query, '');
  });

  group('over a collection', () {
    late CollectionController<_Row> collection;
    late CellSearch<_Row> find;

    setUp(() {
      collection = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll(_rows);
      find = CellSearch<_Row>.collection(collection, textOf: _textOf)
        ..search('tor', fields: _fields);
      _nameReads = 0;
    });

    tearDown(() {
      find.dispose();
      collection.dispose();
    });

    test('inserts, removals and updates re-test that item alone', () {
      var notified = 0;
      find.addChangeListener(() => notified++);
      collection.add((id: 'r9', name: 'Tory', city: 'Lima', qty: 1));
      expect(_nameReads, 1);
      expect(notified, 1);
      expect(find.count, 7);
      expect(_cells(find).last, 'r9/name');
      collection.update(
        'r2',
        (r) => (id: 'r2', name: 'Shop', city: 'Montreal', qty: 7),
      );
      expect(_nameReads, 2);
      expect(find.isMatch('r2', 'name'), isFalse);
      collection.remove('r0');
      expect(_nameReads, 2);
      expect(_cells(find), ['r1/name', 'r3/name', 'r3/city', 'r9/name']);
      expect(find.matches.first.index, 0, reason: 'indexes follow the rows');
      // An update that does not change the matches tells nobody.
      notified = 0;
      collection.update(
        'r4',
        (r) => (id: 'r4', name: 'elan', city: 'Québec', qty: 3),
      );
      expect(notified, 0);
    });

    test('a sort reorders the matches and reads nothing', () {
      final sort = SortManager<_Row>(
        options: [
          ValueSortOption<_Row, String>(
            id: 'name',
            sortIdentifier: (r) => r.name.toLowerCase(),
          ),
        ],
      );
      addTearDown(sort.dispose);
      collection.attachSort(sort);
      expect(_nameReads, 0);
      expect(_cells(find), [
        'r2/name',
        'r1/name',
        'r3/name',
        'r3/city',
        'r0/name',
        'r0/city',
      ]);
    });

    test('a filter tests every shown item from the text cache', () {
      final city = FieldFilter<_Row>(id: 'city', valueOf: (r) => r.city);
      final filters = FilterManager<_Row>(filters: [city]);
      addTearDown(filters.dispose);
      collection.attachFilter(filters);
      city.add(ValueFilter.contains('Toronto'));
      expect(_cells(find), ['r0/name', 'r0/city', 'r3/name', 'r3/city']);
      city.clear();
      expect(find.count, 6);
      expect(_nameReads, 0);
    });
  });

  group('typing on over a list', () {
    test('narrows the last matches while the rows are the same', () {
      final rows = [..._rows];
      final find = _find(rows)..search('t', fields: _fields);
      final first = find.matches;
      find.search('to', fields: _fields);
      expect(_cells(find), [
        'r0/name',
        'r0/city',
        'r1/name',
        'r2/name',
        'r3/name',
        'r3/city',
      ]);
      expect(first, hasLength(8), reason: 'an earlier list stays as it was');
      // A row replaced without refresh: the rows are not the same, so the
      // search tests every row.
      rows[4] = (id: 'r4', name: 'Torino', city: 'Turin', qty: 3);
      find.search('tor', fields: _fields);
      expect(_cells(find).last, 'r4/name');
      // Changed in place and invalidated: tested again too.
      final mutable = [
        for (final r in _rows) {'id': r.id, 'name': r.name},
      ];
      final inPlace = CellSearch<Map<String, String>>(
        rows: () => mutable,
        keyOf: (r) => r['id']!,
        textOf: (r, field) => r[field],
      );
      addTearDown(inPlace.dispose);
      inPlace.search('t', fields: const ['name']);
      mutable[4]['name'] = 'tor';
      inPlace
        ..invalidate(['r4'])
        ..search('to', fields: const ['name']);
      expect(inPlace.isMatch('r4', 'name'), isTrue);
    });

    test('a narrowed search keeps the limit', () {
      final find = _find()..search('t', fields: _fields);
      find.search('tor', fields: _fields, limit: 2);
      expect(find.truncated, isTrue);
      expect(_cells(find), ['r0/name', 'r0/city']);
      expect(find.isMatch('r1', 'name'), isFalse);
      find.search('tor', fields: _fields);
      expect(find.count, 6);
    });
  });

  test('letters beyond ASCII ignore case as lowercase does', () {
    final rows = <_Row>[
      (id: 'a', name: 'ÉLAN vital', city: 'Québec', qty: 1),
      (id: 'b', name: 'İstanbul', city: 'Kelvin', qty: 2),
      (id: 'c', name: 'Elan', city: 'Quebec', qty: 3),
    ];
    final find = _find(rows)..search('élan', fields: _fields);
    expect(_cells(find), ['a/name']);
    find.search('QUÉ', fields: _fields);
    expect(_cells(find), ['a/city']);
    // The Kelvin sign lowercases to k; dotted I as lowercase has it.
    find.search('k', fields: _fields);
    expect(_cells(find), ['b/city']);
    find.search('İSTAN', fields: _fields);
    expect(_cells(find), ['b/name']);
    find.search('elan', fields: _fields, wholeWord: true);
    expect(_cells(find), ['c/name']);
  });

  test('matches what a plain scan finds, through changes', () {
    // A reference: lowercase every text for every query.
    List<String> expected(
      List<_Row> rows,
      String query, {
      required bool wholeWord,
      required bool caseSensitive,
    }) {
      String fold(String text) => caseSensitive ? text : text.toLowerCase();
      final needle = fold(query);
      final word = RegExp(
        '(?<![A-Za-z0-9_])${RegExp.escape(needle)}'
        '(?![A-Za-z0-9_])',
      );
      return [
        for (final row in rows)
          for (final field in _fields)
            if (fold(_textOf(row, field)!) case final text
                when wholeWord ? word.hasMatch(text) : text.contains(needle))
              '${row.id}/$field',
      ];
    }

    final rows = [
      for (var i = 0; i < 60; i++)
        (
          id: 'k$i',
          name: '${['Tor', 'toro', 'Toronto', 'Atoll', 'élan'][i % 5]} $i',
          city: ['Ottawa', 'TORONTO', 'Montréal'][i % 3],
          qty: i * 7,
        ),
    ];
    final list = _find(rows);
    final collection = CollectionController<_Row>(keyOf: (r) => r.id)
      ..addAll(rows);
    addTearDown(collection.dispose);
    final followed = CellSearch<_Row>.collection(collection, textOf: _textOf);
    addTearDown(followed.dispose);
    const steps = [
      't', 'to', 'tor', 'toro', 'toronto', 'o', 'on', '1', '14', 'T', 'To', //
      'TOR', 'élan', 'É',
    ];
    for (var round = 0; round < 3; round++) {
      for (final (wholeWord, caseSensitive) in [
        (false, false),
        (true, false),
        (false, true),
      ]) {
        for (final query in steps) {
          for (final find in [list, followed]) {
            find.search(
              query,
              fields: _fields,
              wholeWord: wholeWord,
              caseSensitive: caseSensitive,
            );
            final want = expected(
              rows,
              query,
              wholeWord: wholeWord,
              caseSensitive: caseSensitive,
            );
            final reason = '$round "$query" $wholeWord $caseSensitive';
            expect(_cells(find), want, reason: reason);
            expect(find.count, want.length, reason: reason);
          }
        }
      }
      // Change the rows between rounds.
      final changed = (id: 'k${round * 3}', name: 'Tory', city: 'x', qty: 0);
      rows[round * 3] = changed;
      collection.update(changed.id, (_) => changed);
      final removed = rows.removeAt(round + 10);
      collection.remove(removed.id);
      list.refresh();
    }
  });

  test('searching 100k rows, and typing on (review M5)', () {
    const count = 100000;
    var reads = 0;
    final people = [
      for (var i = 0; i < count; i++)
        (
          id: '$i',
          name: '${_first[i % _first.length]} ${_last[i % _last.length]}',
          email: 'user$i@example.com',
          city: _cities[i % _cities.length],
          role: _roles[(i ~/ 7) % _roles.length],
          note: 'Row $i of the job cost report',
        ),
    ];
    String? textOf(_Person p, Object field) {
      reads++;
      return switch (field) {
        'name' => p.name,
        'email' => p.email,
        'city' => p.city,
        'role' => p.role,
        _ => p.note,
      };
    }

    const fields = ['name', 'email', 'city', 'role', 'note'];
    final lines = <String>[];
    void run(
      CellSearch<_Person> find,
      String label,
      String query, {
      bool wholeWord = false,
    }) {
      reads = 0;
      final watch = Stopwatch()..start();
      find.search(query, fields: fields, wholeWord: wholeWord, limit: 1 << 30);
      lines.add(
        '$label: ${watch.elapsedMicroseconds / 1000} ms, '
        '${find.count} matches, $reads cells read',
      );
    }

    final list = CellSearch<_Person>(
      rows: () => people,
      keyOf: (p) => p.id,
      textOf: textOf,
    );
    addTearDown(list.dispose);
    run(list, 'list: first "t"', 't');
    expect(reads, count * fields.length);
    for (final query in ['to', 'tor', 'toronto', '2019']) {
      run(list, 'list: then "$query"', query);
      expect(reads, 0);
    }
    run(list, 'list: whole word "ada"', 'ada', wholeWord: true);
    expect(reads, 0);

    final collection = CollectionController<_Person>(keyOf: (p) => p.id)
      ..addAll(people);
    addTearDown(collection.dispose);
    final find = CellSearch<_Person>.collection(collection, textOf: textOf);
    addTearDown(find.dispose);
    run(find, 'collection: first "t"', 't');
    for (final query in ['to', 'tor', 'toro', 'toronto']) {
      run(find, 'collection: typing on "$query"', query);
      expect(reads, 0);
    }
    reads = 0;
    final watch = Stopwatch()..start();
    collection.update(
      '7',
      (p) => (
        id: p.id,
        name: p.name,
        email: p.email,
        city: 'Toronto',
        role: p.role,
        note: p.note,
      ),
    );
    expect(find.count, 20001);
    lines.add(
      'collection: one update: ${watch.elapsedMicroseconds / 1000} ms, '
      '$reads cells read',
    );
    expect(reads, fields.length);
    print(lines.join('\n'));
  });

  test('a cut-short search equals a fresh one after every update', () {
    final random = Random(5);
    String word() => random.nextBool() ? 'tor' : 'no';
    _Row row(int i) => (id: '$i', name: word(), city: word(), qty: i);
    for (var round = 0; round < 60; round++) {
      final limit = 1 + random.nextInt(25);
      final collection = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll([for (var i = 0; i < 30; i++) row(i)]);
      final live = CellSearch<_Row>.collection(collection, textOf: _textOf)
        ..search('tor', fields: _fields, limit: limit);
      for (var step = 0; step < 40; step++) {
        final before = live.next();
        final key = random.nextInt(30);
        collection.update('$key', (_) => row(key));
        final fresh = CellSearch<_Row>.collection(collection, textOf: _textOf)
          ..search('tor', fields: _fields, limit: limit);
        expect(live.matches, fresh.matches);
        expect(live.count, fresh.count);
        expect(live.truncated, fresh.truncated);
        if (before != null && fresh.matches.contains(before)) {
          expect(live.current, before);
        }
        fresh.dispose();
      }
      live.dispose();
      collection.dispose();
    }
  });

  test('a hit that moves to another field keeps the other matches', () {
    final collection = CollectionController<_Row>(keyOf: (r) => r.id)
      ..addAll([
        for (var i = 0; i < 12000; i++)
          (id: '$i', name: 'tor', city: 'no', qty: i),
      ]);
    final find = CellSearch<_Row>.collection(collection, textOf: _textOf)
      ..search('tor', fields: _fields);
    addTearDown(() {
      find.dispose();
      collection.dispose();
    });
    for (var i = 0; i < 20; i++) {
      find.next();
    }
    collection.update(
      '7',
      (_) => (id: '7', name: 'no', city: 'tor', qty: 7),
    );
    expect((find.count, find.truncated), (10000, true));
    expect(find.next()?.key, '20');
  });

  group('Round-10 Blocker: earlier listener reading CellSearch '
      'before _catchUp', () {
    for (final readerName in [
      'count',
      'matches',
      'isMatch',
      'current',
      'truncated',
    ]) {
      test(
        'earlier listener reading $readerName during add, update, and remove '
        'still fires CellSearch listener on match changes and stays silent on '
        'non-matching edits',
        () {
          final controller = CollectionController<_Row>(keyOf: (r) => r.id)
            ..addAll(_rows);
          late CellSearch<_Row> find;
          var earlierCalls = 0;
          Object? lastRead;

          // Register listener BEFORE CellSearch.collection!
          controller.addChangeListener(() {
            earlierCalls++;
            lastRead = switch (readerName) {
              'count' => find.count,
              'matches' => find.matches.length,
              'isMatch' => find.isMatch('r9', 'name'),
              'current' => find.current,
              'truncated' => find.truncated,
              _ => null,
            };
          });

          find = CellSearch<_Row>.collection(controller, textOf: _textOf)
            ..search(
              'tor',
              fields: _fields,
              limit: readerName == 'truncated' ? 6 : 10000,
            );
          addTearDown(() {
            find.dispose();
            controller.dispose();
          });

          // Activate a current match so reading `current` exercises
          // _catchUpIfBehind().
          if (readerName == 'current') {
            expect(find.next()?.key, 'r0');
          }

          var findNotified = 0;
          find.addChangeListener(() => findNotified++);

          // 1. Matching add -> earlier listener catches up; CellSearch MUST
          // still notify.
          controller.add((id: 'r9', name: 'Tory', city: 'Lima', qty: 1));
          expect(earlierCalls, 1);
          expect(findNotified, 1);
          switch (readerName) {
            case 'count':
              expect(lastRead, 7);
            case 'matches':
              expect(lastRead, 7);
            case 'isMatch':
              expect(lastRead, isTrue);
            case 'current':
              expect((lastRead as CellMatch?)?.key, 'r0');
            case 'truncated':
              expect(lastRead, isTrue);
          }

          // 2. Non-matching add (appended at end) -> CellSearch MUST NOT fire.
          controller.add((id: 'r10', name: 'Paris', city: 'France', qty: 2));
          expect(earlierCalls, 2);
          expect(findNotified, 1);

          // 3. Matching update (turns non-matching r10 into a match, or updates
          // a tracked item when truncated) -> CellSearch MUST notify.
          if (readerName == 'truncated') {
            controller.update(
              'r0',
              (r) => (id: 'r0', name: 'Head office', city: 'Ottawa', qty: 10),
            );
            expect(earlierCalls, 3);
            expect(findNotified, 2);
            expect(lastRead, isFalse);
          } else {
            controller.update(
              'r10',
              (r) => (id: 'r10', name: 'Torino', city: 'Italy', qty: 2),
            );
            expect(earlierCalls, 3);
            expect(findNotified, 2);
          }

          // 4. Non-matching update -> CellSearch MUST NOT fire.
          controller.update(
            'r4',
            (r) => (id: 'r4', name: 'elan', city: 'Québec', qty: 3),
          );
          expect(earlierCalls, 4);
          expect(findNotified, 2);

          // 5. Removing a matching item -> CellSearch MUST notify.
          controller.remove('r9');
          expect(earlierCalls, 5);
          expect(findNotified, 3);
          if (readerName == 'isMatch') {
            expect(lastRead, isFalse);
          }

          // 6. Removing current match when reader is `current` -> earlier
          // listener sees null and CellSearch still notifies.
          if (readerName == 'current') {
            controller.remove('r0');
            expect(earlierCalls, 6);
            expect(lastRead, isNull);
            expect(findNotified, 4);
          }
        },
      );
    }

    test('earlier listener calling find.next() when all matches are removed '
        'preserves pending notification so CellSearch still fires', () {
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll([
          (id: 'r0', name: 'Toronto', city: 'Ottawa', qty: 1),
          (id: 'r1', name: 'Paris', city: 'France', qty: 2),
        ]);
      late CellSearch<_Row> find;
      var earlierCalls = 0;
      CellMatch? seenMove;
      var callPrevious = false;

      controller.addChangeListener(() {
        earlierCalls++;
        seenMove = callPrevious ? find.previous() : find.next();
      });

      find = CellSearch<_Row>.collection(controller, textOf: _textOf)
        ..search('tor', fields: _fields);
      addTearDown(() {
        find.dispose();
        controller.dispose();
      });

      expect(find.next()?.key, 'r0');

      var findNotified = 0;
      find.addChangeListener(() => findNotified++);

      // Removing the sole matching row leaves all.isEmpty == true, so
      // find.next() inside the earlier listener returns null without notifying.
      // _catchUp() MUST still fire CellSearch's listener once.
      controller.remove('r0');
      expect(earlierCalls, 1);
      expect(seenMove, isNull);
      expect(find.count, 0);
      expect(find.matches, isEmpty);
      expect(find.current, isNull);
      expect(findNotified, 1);

      // Re-add a match: earlier listener calls find.previous() when matches are
      // non-empty -> _move notifies once and _catchUp() must not double-notify.
      callPrevious = true;
      controller.add((id: 'r0', name: 'Toronto', city: 'Ottawa', qty: 1));
      expect(earlierCalls, 2);
      expect(seenMove?.key, 'r0');
      expect(findNotified, 2);

      // Removing it again with find.previous() preserves pending notification.
      controller.remove('r0');
      expect(earlierCalls, 3);
      expect(seenMove, isNull);
      expect(find.count, 0);
      expect(findNotified, 3);
    });

    test('earlier listener reading count then calling search(), refresh(), or '
        'clear() does not double-notify when _catchUp runs', () {
      for (final action in ['search', 'refresh', 'clear']) {
        final controller = CollectionController<_Row>(keyOf: (r) => r.id)
          ..addAll(_rows);
        late CellSearch<_Row> find;

        controller.addChangeListener(() {
          find.count;
          switch (action) {
            case 'search':
              find.search('tor', fields: _fields);
            case 'refresh':
              find.refresh();
            case 'clear':
              find.clear();
          }
        });

        find = CellSearch<_Row>.collection(controller, textOf: _textOf)
          ..search('tor', fields: _fields);
        addTearDown(() {
          find.dispose();
          controller.dispose();
        });

        var findNotified = 0;
        find.addChangeListener(() => findNotified++);

        controller.add((id: 'r9', name: 'Tory', city: 'Lima', qty: 1));
        expect(findNotified, 1, reason: 'action=$action');
      }
    });

    test('find.refresh() after controller.configure(...) resyncs _serial, '
        'notifies once, and does not replay silently configured edits', () {
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll(_rows);
      final find = CellSearch<_Row>.collection(controller, textOf: _textOf)
        ..search('tor', fields: _fields);
      addTearDown(() {
        find.dispose();
        controller.dispose();
      });

      var findNotified = 0;
      find.addChangeListener(() => findNotified++);

      // Silent configure advances controller.changeSerial without calling
      // CellSearch._catchUp.
      controller.configure(() {
        controller.add((id: 'r9', name: 'Tory', city: 'Lima', qty: 1));
      });
      expect(findNotified, 0);

      // refresh() scans the new state, resyncs _serial, and notifies once.
      find.refresh();
      expect(findNotified, 1);
      expect(find.count, 7);
      expect(find.isMatch('r9', 'name'), isTrue);

      // A subsequent non-matching update must NOT replay the earlier
      // configure() insertion or trigger a spurious notification.
      _nameReads = 0;
      controller.update(
        'r4',
        (r) => (id: 'r4', name: 'elan', city: 'Québec', qty: 3),
      );
      expect(findNotified, 1);
      expect(_nameReads, 1);

      // A subsequent non-matching append also stays silent.
      _nameReads = 0;
      controller.add((id: 'r10', name: 'Paris', city: 'France', qty: 2));
      expect(findNotified, 1);
      expect(_nameReads, 1);
    });

    test('find.refresh() after controller.configure(...) with in-place '
        'mutation re-reads mutated item and resyncs _serial', () {
      final items = [
        _MutableCellRow('m0', 'Alpha'),
        _MutableCellRow('m1', 'Beta'),
      ];
      final controller = CollectionController<_MutableCellRow>(
        keyOf: (r) => r.id,
      )..addAll(items);
      final find = CellSearch<_MutableCellRow>.collection(
        controller,
        textOf: (r, field) => field == 'name' ? r.name : null,
      )..search('tor', fields: const ['name']);
      addTearDown(() {
        find.dispose();
        controller.dispose();
      });

      var findNotified = 0;
      find.addChangeListener(() => findNotified++);
      expect(find.count, 0);

      controller.configure(() {
        items[0].name = 'Toronto';
        controller.update('m0', (r) => r);
      });
      expect(findNotified, 0);

      find.refresh();
      expect(findNotified, 1);
      expect(find.count, 1);
      expect(find.isMatch('m0', 'name'), isTrue);

      // Subsequent non-matching update does not replay or re-notify.
      controller.update('m1', (r) => _MutableCellRow('m1', 'Gamma'));
      expect(findNotified, 1);
    });

    test('inserting a non-matching item before existing matches still notifies '
        'because match row indices shift', () {
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll(_rows);
      late CellSearch<_Row> find;
      int? seenFirstIndex;

      controller.addChangeListener(() {
        seenFirstIndex = find.matches.first.index;
      });

      find = CellSearch<_Row>.collection(controller, textOf: _textOf)
        ..search('tor', fields: _fields);
      addTearDown(() {
        find.dispose();
        controller.dispose();
      });

      var findNotified = 0;
      find.addChangeListener(() => findNotified++);

      controller.insert(0, (id: 'r99', name: 'Paris', city: 'France', qty: 1));
      expect(seenFirstIndex, 1);
      expect(findNotified, 1);
      expect(find.matches.first.index, 1);
    });
  });
}

class _MutableCellRow {
  _MutableCellRow(this.id, this.name);

  final String id;
  String name;
}

typedef _Person = ({
  String id,
  String name,
  String email,
  String city,
  String role,
  String note,
});

const _first = ['Ada', 'Grace', 'Alan', 'Edsger', 'Barbara', 'Donald', 'Ken'];
const _last = ['Lovelace', 'Hopper', 'Turing', 'Dijkstra', 'Liskov', 'Knuth'];
const _cities = ['Toronto', 'Ottawa', 'Montreal', 'Calgary', 'Vancouver'];
const _roles = ['Engineer', 'Manager', 'Estimator', 'Foreman', 'Clerk'];
