// Restoring typed filters from untyped JSON and query-string snapshots.
import 'dart:convert';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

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
}
