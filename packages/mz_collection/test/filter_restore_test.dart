// Restoring typed filters from untyped JSON and query-string snapshots.
import 'dart:convert';
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String status, int priority, double score, bool done});

void main() {
  late FilterManager<_R> manager;

  setUp(() {
    manager = FilterManager<_R>(
      filters: [
        Filter<_R, String>(id: 'status', test: (r, v) => r.status == v),
        Filter<_R, int>(id: 'priority', test: (r, v) => r.priority == v),
        Filter<_R, double>(id: 'score', test: (r, v) => r.score >= v),
        Filter<_R, bool>(id: 'done', test: (r, v) => r.done == v),
        Filter<_R, DateTime>(id: 'due', test: (r, v) => true),
      ],
    );
    addTearDown(manager.close);
  });

  void select() {
    manager['status']!.add('7');
    manager['status']!.add('open');
    manager['priority']!.add(2);
    manager['score']!.add(3.5);
    manager['done']!.add(true);
  }

  void expectRestored() {
    expect(manager.getFilter<String>('status')!.values, {'7', 'open'});
    expect(manager.getFilter<int>('priority')!.values, {2});
    expect(manager.getFilter<double>('score')!.values, {3.5});
    expect(manager.getFilter<bool>('done')!.values, {true});
  }

  test('from a query string', () {
    select();
    final query = manager.captureState().toQueryString();
    manager.clear();
    manager.restoreState(FilterSnapshot.fromQueryString(query));
    expectRestored();
  });

  test('from JSON', () {
    select();
    final json = jsonEncode(manager.captureState().toJson());
    manager.clear();
    manager.restoreState(
      FilterSnapshot.fromJson(jsonDecode(json) as Map<String, dynamic>),
    );
    expectRestored();
  });

  test('keeps text that reads like a number or a boolean as written', () {
    const texts = ['007', '1.50', 'True', '0x1F', '1e3', ' 7', '-0', '+1'];
    manager['status']!.addAll(texts);
    final query = manager.captureState().toQueryString();
    manager.clear();
    manager.restoreState(FilterSnapshot.fromQueryString(query));
    expect(manager.getFilter<String>('status')!.values, texts);
  });

  test('gives back any text that looks like a number', () {
    const parts = ['0', '1', '3', '.', '.0', '-', 'e', '+', ' ', 'x', ','];
    for (final seed in fuzzSeeds(300)) {
      final random = Random(seed);
      final texts = {
        '${random.nextInt(20)}.0',
        for (var i = random.nextInt(4); i > 0; i--)
          [
            for (var j = random.nextInt(5); j >= 0; j--)
              parts[random.nextInt(parts.length)],
          ].join(),
      };
      final status = manager['status']!..setAll(texts);
      var saved = manager.captureState();
      // A snapshot that was read can be written again.
      for (var i = 0; i < 2; i++) {
        saved = FilterSnapshot.fromQueryString(saved.toQueryString());
      }
      status.clear();
      manager.restoreState(saved);
      expect(status.values, texts, reason: 'seed $seed');
    }
  });

  test('keeps numbers that JSON does not have', () {
    const scores = [double.infinity, double.negativeInfinity, double.nan, 1.5];
    manager['score']!.setAll(scores);
    final saved = manager.captureState();
    for (final read in [
      FilterSnapshot.fromJson(
        jsonDecode(jsonEncode(saved.toJson())) as Map<String, dynamic>,
      ),
      FilterSnapshot.fromQueryString(saved.toQueryString()),
    ]) {
      manager
        ..clear()
        ..restoreState(read);
      expect('${manager['score']!.values.toList()}', '$scores');
    }
  });

  test('reads typed values from text a URL spells another way', () {
    manager.restoreState(
      FilterSnapshot.fromQueryString(
        'filter.priority=007&filter.score=1.50&filter.done=TRUE',
      ),
    );
    expect(manager.getFilter<int>('priority')!.values, {7});
    expect(manager.getFilter<double>('score')!.values, {1.5});
    expect(manager.getFilter<bool>('done')!.values, {true});
  });

  test('converts numbers to the filter type', () {
    manager.restoreState(
      FilterSnapshot.fromValues(const {
        'score': [2],
        'status': [7, false],
      }),
    );
    expect(manager.getFilter<double>('score')!.values, {2.0});
    expect(manager.getFilter<String>('status')!.values, {'7', 'false'});
  });

  test('skips values that do not fit the filter type', () {
    manager['due']!.add(DateTime(2026));
    manager.restoreState(
      FilterSnapshot.fromValues(const {
        'due': ['tomorrow'],
        'priority': ['high', 1],
      }),
    );
    expect(manager['due']!.values, isEmpty);
    expect(manager.getFilter<int>('priority')!.values, {1});
  });

  test('through CollectionController.restoreState', () {
    final controller =
        CollectionController<_R>(
          keyOf: (r) => r.status,
          filter: manager,
        )..addAll([
          (status: 'open', priority: 1, score: 1, done: false),
          (status: '7', priority: 2, score: 5, done: true),
        ]);
    addTearDown(controller.dispose);
    controller.restoreState(
      CollectionSnapshot.fromQueryString('filter.status=7'),
    );
    expect(controller.items.map((r) => r.status), ['7']);
  });

  group('valueFromJson', () {
    final orders = {for (final order in SortOrder.values) '$order': order};
    const saved = FilterSnapshot.fromJson;

    test('reads values that are not plain JSON', () {
      final filter = Filter<_R, SortOrder>(
        id: 'order',
        test: (_, _) => true,
        valueFromJson: (value) => orders[value],
      );
      final manager = FilterManager<_R>(filters: [filter]);
      addTearDown(manager.close);
      manager.restoreState(
        saved({
          'order': ['SortOrder.descending', 'SortOrder.removedSince'],
        }),
      );
      expect(filter.values, {SortOrder.descending});
    });

    test('is kept by copyWith', () {
      final filter = Filter<_R, SortOrder>(
        id: 'order',
        test: (_, _) => true,
        valueFromJson: (value) => orders[value],
      ).copyWith(label: 'Order');
      final manager = FilterManager<_R>(filters: [filter]);
      addTearDown(manager.close);
      manager.restoreState(
        saved({
          'order': ['SortOrder.ascending'],
        }),
      );
      expect(filter.values, {SortOrder.ascending});
    });

    test('reads every value a store wrote, also one that has the type', () {
      final names = {'1': 'one', '2': 'two'};
      final filter = Filter<_R, String>(
        id: 'name',
        test: (_, _) => true,
        valueFromJson: (value) => names['$value'],
      );
      final order = Filter<_R, Object>(
        id: 'order',
        test: (_, _) => true,
        valueFromJson: (value) => orders[value],
      );
      final manager = FilterManager<_R>(filters: [filter, order]);
      addTearDown(manager.close);
      manager.restoreState(
        saved({
          'name': ['1', '3'],
          'order': ['SortOrder.descending'],
        }),
      );
      expect(filter.values, {'one'});
      expect(order.values, {SortOrder.descending});
      manager.restoreState(FilterSnapshot.fromQueryString('filter.name=2'));
      expect(filter.values, {'two'});

      final captured = manager.captureState();
      manager
        ..clearAll()
        ..restoreState(captured);
      expect(filter.values, {'two'}, reason: 'never written, so not read');
    });

    test('is not asked about null, which a nullable filter can hold', () {
      final filter = Filter<_R, SortOrder?>(
        id: 'order',
        test: (_, _) => true,
        valueFromJson: (value) => orders[value],
      )..addAll([null, SortOrder.descending]);
      final manager = FilterManager<_R>(filters: [filter]);
      addTearDown(manager.close);
      final json = manager.captureState().toJson();
      filter.clear();
      manager.restoreState(saved(json));
      expect(filter.values, {null, SortOrder.descending});
    });

    test('is asked for when it is missing, and all else is restored', () {
      final order = Filter<_R, SortOrder?>(id: 'order', test: (_, _) => true)
        ..add(SortOrder.ascending);
      final status = Filter<_R, String>(id: 'status', test: (_, _) => true)
        ..add('old');
      final manager = FilterManager<_R>(filters: [order, status]);
      addTearDown(manager.close);
      expect(
        () => manager.restoreState(
          saved({
            'status': ['new'],
            'order': ['SortOrder.descending'],
          }),
        ),
        throwsA(
          isStateError.having(
            (error) => error.message,
            'message',
            contains('valueFromJson'),
          ),
        ),
      );
      expect(status.values, {'new'});
      expect(order.values, isEmpty);
    });

    test('when missing costs a collection no more than that filter', () {
      final controller =
          CollectionController<_R>(
            keyOf: (r) => r.status,
            filter: FilterManager<_R>(
              filters: [
                Filter<_R, SortOrder>(id: 'order', test: (_, _) => true),
              ],
            ),
            sort: SortManager<_R>(
              options: [
                ValueSortOption<_R, int>(
                  id: 'priority',
                  sortIdentifier: (r) => r.priority,
                ),
              ],
            ),
          )..addAll([
            (status: 'open', priority: 2, score: 1, done: false),
            (status: 'done', priority: 1, score: 5, done: true),
          ]);
      addTearDown(controller.dispose);
      controller.sort!
        ..setCurrentById('priority')
        ..setSortOrder(SortOrder.descending);
      controller.selection.select('open');
      final json = controller.captureState().toJson()
        ..['filter'] = {
          'order': ['SortOrder.descending'],
        };
      controller.sort!.setSortOrder(SortOrder.ascending);
      controller.selection.clear();
      expect(
        () => controller.restoreState(CollectionSnapshot.fromJson(json)),
        throwsStateError,
      );
      expect(controller.items.map((r) => r.status), ['open', 'done']);
      expect(controller.selection.allSelected, {'open'});
    });
  });

  test('a nullable filter reads text as its type, never as null', () {
    final priority = Filter<_R, int?>(id: 'priority', test: (_, _) => true);
    final done = Filter<_R, bool?>(id: 'done', test: (_, _) => true);
    final due = Filter<_R, DateTime?>(id: 'due', test: (_, _) => true);
    final manager = FilterManager<_R>(filters: [priority, done, due]);
    addTearDown(manager.close);
    manager.restoreState(
      FilterSnapshot.fromJson(const {
        'priority': ['007', 'x', null],
        'done': ['TRUE', 'x'],
        'due': ['2026-12-22', 'x'],
      }),
    );
    expect(priority.values, {7, null});
    expect(done.values, {true});
    expect(due.values, {DateTime(2026, 12, 22)});
  });

  test('a URL keeps the null of a nullable filter', () {
    final random = Random(11);
    Filter<_R, V> filter<V>(String id) =>
        Filter<_R, V>(id: id, test: (_, _) => true);
    FilterManager<_R> manager() => FilterManager<_R>(
      filters: [
        filter<String?>('text'),
        filter<int?>('count'),
        filter<bool?>('done'),
        filter<DateTime?>('due'),
      ],
    );
    const texts = ['', 'null', r'$null', '%24null', ',', '1', 'true', r'$'];
    for (var i = 0; i < 300; i++) {
      final saved = manager();
      final values = <String, Object? Function()>{
        'text': () => texts[random.nextInt(texts.length)],
        'count': () => random.nextInt(3),
        'done': random.nextBool,
        'due': () => DateTime(2026, 12, 1 + random.nextInt(3)),
      };
      for (final MapEntry(key: id, value: make) in values.entries) {
        for (var j = random.nextInt(3); j > 0; j--) {
          saved[id]!.add(random.nextInt(3) == 0 ? null : make());
        }
      }
      final query = saved.captureState().toQueryString();
      // As a router hands it over, one that writes it again as well.
      final uri = Uri.parse(Uri(path: '/', query: query).toString());
      final read = random.nextBool()
          ? uri.query
          : uri.replace(queryParameters: uri.queryParameters).query;
      final restored = manager()
        ..restoreState(FilterSnapshot.fromQueryString(read));
      for (final id in values.keys) {
        expect(
          restored[id]!.values.toList(),
          saved[id]!.values.toList(),
          reason: '$id of $query',
        );
      }
      saved.dispose();
      restored.dispose();
    }
  });

  test('query parameters return any text as it was', () {
    final random = Random(7);
    const parts = [
      'é', '東', '😀', 'a', ',', '%', ' ', '\t', '\u00a0', '2C', '%null', //
      '&', '=', '%25', '+', '%FF', '%C3%A9', '\n',
    ];
    for (var i = 0; i < 5000; i++) {
      final values = <Object?>{
        for (var j = 0; j <= random.nextInt(3); j++)
          if (random.nextInt(9) == 0)
            null
          else
            [
              for (var k = random.nextInt(5); k > 0; k--)
                parts[random.nextInt(parts.length)],
            ].join(),
      };
      final params = FilterCriteria(id: 'x', values: values).toQueryParams();
      expect(FilterCriteria.fromQueryParams(params).single.values, values);
    }
  });

  test('query parameters with escapes that are not text stay as written', () {
    final read = FilterCriteria.fromQueryParams(const {
      'filter[x]': '%FF,50%,Caf%C3%A9,é%2C',
    });
    expect(read.single.values, {'%FF', '50%', 'Café', 'é,'});
  });
}
