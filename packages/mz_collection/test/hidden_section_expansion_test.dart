// A section a filter hides for a while keeps its expansion: when the
// filter lets its items back, it comes back as the user left it.
import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, String dept, int amount});

void main() {
  late FilterManager<_R> filter;
  late GroupManager<_R> group;
  late CollectionController<_R> controller;

  void make({bool startCollapsed = false, int? sliceThreshold}) {
    filter = FilterManager<_R>(
      filters: [
        Filter<_R, String>(id: 'dept', test: (r, v) => r.dept == v),
        Filter<_R, int>(id: 'min', test: (r, v) => r.amount >= v),
      ],
    );
    group = GroupManager<_R>(
      options: [
        GroupOption<_R, String>(
          id: 'dept',
          valueBuilder: (r) => r.dept,
          collapsed: startCollapsed,
        ),
      ],
    );
    controller =
        CollectionController<_R>(
          keyOf: (r) => r.id,
          filter: filter,
          group: group,
          sliceThreshold: sliceThreshold,
          yieldSlice: () async {},
        )..addAll([
          (id: '1', dept: 'Sales', amount: 1),
          (id: '2', dept: 'Sales', amount: 2),
          (id: '3', dept: 'Engineering', amount: 3),
          (id: '4', dept: 'Engineering', amount: 9),
        ]);
    addTearDown(() {
      controller.dispose();
      group.close();
      filter.close();
    });
  }

  Node<_R>? section(String dept) {
    for (final node in controller.root.descendants()) {
      if (node.id.endsWith(dept)) return node;
    }
    return null;
  }

  String idOf(String dept) => section(dept)!.id;

  test('a collapsed section hidden by a filter comes back collapsed', () {
    make();
    final sales = idOf('Sales');
    controller.setExpanded(sales, expanded: false);
    filter['dept']!.add('Engineering');
    expect(section('Sales'), isNull);
    filter['dept']!.clear();
    expect(section('Sales')!.isCollapsed, isTrue);
    expect(section('Engineering')!.isCollapsed, isFalse);
  });

  for (final expanded in [true, false]) {
    test('setAllExpanded(expanded: $expanded) reaches the sections a filter '
        'hides', () {
      make();
      controller.setExpanded(idOf('Sales'), expanded: !expanded);
      filter['dept']!.add('Engineering');
      controller.setAllExpanded(expanded: expanded);
      expect(section('Engineering')!.isCollapsed, !expanded);
      filter['dept']!.clear();
      expect(section('Sales')!.isCollapsed, !expanded);
      expect(section('Engineering')!.isCollapsed, !expanded);
    });
  }

  test('setAllExpanded with every shown section already so still reaches '
      'the hidden ones', () {
    make();
    controller.setExpanded(idOf('Sales'), expanded: false);
    filter['dept']!.add('Engineering');
    var notified = 0;
    controller.addChangeListener(() => notified++);
    controller.setAllExpanded(expanded: true);
    expect(notified, 0, reason: 'no shown section changed');
    filter['dept']!.clear();
    expect(section('Sales')!.isCollapsed, isFalse);
  });

  test('through several filters in a row', () {
    make();
    controller.setExpanded(idOf('Sales'), expanded: false);
    filter['dept']!.add('Engineering');
    filter['min']!.add(5);
    filter['dept']!.clear();
    expect(section('Sales'), isNull);
    filter['min']!.clear();
    expect(section('Sales')!.isCollapsed, isTrue);
  });

  test('a section the user expanded comes back expanded when new ones start '
      'collapsed', () {
    make(startCollapsed: true);
    expect(section('Sales')!.isCollapsed, isTrue);
    controller.setExpanded(idOf('Sales'), expanded: true);
    filter['dept']!.add('Engineering');
    expect(section('Sales'), isNull);
    filter['dept']!.clear();
    expect(section('Sales')!.isCollapsed, isFalse);
    expect(section('Engineering')!.isCollapsed, isTrue);
  });

  test('in a sliced rebuild', () async {
    make(sliceThreshold: 0);
    controller.setExpanded(idOf('Sales'), expanded: false);
    filter['dept']!.add('Engineering');
    await controller.whenSettled();
    expect(section('Sales'), isNull);
    filter['dept']!.clear();
    await controller.whenSettled();
    expect(section('Sales')!.isCollapsed, isTrue);
  });

  test('a section an update moves out of the filter keeps its state', () {
    make();
    controller.setExpanded(idOf('Sales'), expanded: false);
    filter['min']!.add(2);
    expect(section('Sales')!.isCollapsed, isTrue);
    // The last Sales row stops matching: the section goes.
    controller.update('2', (r) => (id: r.id, dept: r.dept, amount: 0));
    expect(section('Sales'), isNull);
    // It matches again: the section comes back collapsed.
    controller.update('2', (r) => (id: r.id, dept: r.dept, amount: 5));
    expect(section('Sales')!.isCollapsed, isTrue);
    controller.update('2', (r) => (id: r.id, dept: r.dept, amount: 0));
    filter['min']!.clear();
    expect(section('Sales')!.isCollapsed, isTrue);
  });

  test('a section removed without a filter starts afresh, as before', () {
    make();
    controller.setExpanded(idOf('Sales'), expanded: false);
    controller.removeAll(['1', '2']);
    expect(section('Sales'), isNull);
    controller.add((id: '5', dept: 'Sales', amount: 1));
    expect(section('Sales')!.isCollapsed, isFalse);
  });

  test('sections the data drops while filtered are forgotten once the '
      'filter clears', () {
    make();
    controller.setExpanded(idOf('Sales'), expanded: false);
    filter['dept']!.add('Engineering');
    controller.removeAll(['1', '2']);
    filter['dept']!.clear();
    expect(section('Sales'), isNull);
    controller.add((id: '5', dept: 'Sales', amount: 1));
    expect(section('Sales')!.isCollapsed, isFalse);
  });
}
