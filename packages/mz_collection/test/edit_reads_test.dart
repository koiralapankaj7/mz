import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, String? parent, String team});

int _reads = 0;

CollectionController<_Row> _controller({
  bool isTree = false,
  bool isGrouped = false,
}) => CollectionController<_Row>(
  keyOf: (row) {
    _reads++;
    return row.id;
  },
  parentKeyOf: isTree
      ? (row) {
          _reads++;
          return row.parent;
        }
      : null,
  treeInGroups: isGrouped,
  initiallyExpanded: true,
  group: GroupManager<_Row>(
    options: [
      if (isGrouped)
        GroupOption<_Row, String>(id: 'team', valueBuilder: (row) => row.team),
    ],
  ),
);

_Row _row(int i, {String? parent}) =>
    (id: '$i', parent: parent, team: 't${i ~/ 100}');

/// What [edit] reads of [count] rows, once the first edit is done.
int _readsOf(
  CollectionController<_Row> Function() make,
  int count,
  void Function(CollectionController<_Row> controller, int middle, String id)
  edit, {
  String? Function(int i)? parentOf,
}) {
  final controller = make()
    ..addAll([
      for (var i = 0; i < count; i++) _row(i, parent: parentOf?.call(i)),
    ]);
  final projection = CollectionProjection<_Row>(controller: controller);
  addTearDown(projection.dispose);
  addTearDown(controller.dispose);
  final middle = count ~/ 2;
  edit(controller, middle, 'first');
  expect(projection.totalSlots, isPositive);
  _reads = 0;
  edit(controller, middle, 'second');
  expect(projection.totalSlots, isPositive);
  final reads = _reads;
  expect(projection.indexOfKey('second'), isNonNegative);
  return reads;
}

/// Expects [edit] to read about as much of 16,000 rows as of 1,000.
void _expectSteady(
  CollectionController<_Row> Function() make,
  void Function(CollectionController<_Row> controller, int middle, String id)
  edit, {
  String? Function(int i)? parentOf,
}) {
  final few = _readsOf(make, 1000, edit, parentOf: parentOf);
  final many = _readsOf(make, 16000, edit, parentOf: parentOf);
  // A search reads a few rows more for each time the rows double.
  expect(many, lessThan(few + 100), reason: '$few reads of 1,000 rows');
}

void main() {
  test('an item put between others of a list loaded at once', () {
    _expectSteady(
      _controller,
      (c, middle, id) => c.insert(middle, (id: id, parent: null, team: 't0')),
    );
  });

  test('an item added to a tree with many roots', () {
    _expectSteady(
      () => _controller(isTree: true),
      (c, middle, id) => c.add((id: id, parent: null, team: 't0')),
    );
  });

  test('an item added to a section of a grouped tree', () {
    _expectSteady(
      () => _controller(isTree: true, isGrouped: true),
      (c, middle, id) => c.add((id: id, parent: '7', team: 't0')),
    );
  });

  test('a leaf put between branches of a tree', () {
    _expectSteady(
      () => _controller(isTree: true),
      (c, middle, id) => c.insert(
        id == 'first' ? 0 : middle,
        (id: id, parent: null, team: 't0'),
      ),
      parentOf: (i) => i % 10 == 0 ? null : '${i - i % 10}',
    );
  });
}
