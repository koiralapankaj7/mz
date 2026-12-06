// SelectionManager.selectAllExcept: every key selected, also keys not
// loaded yet, except a few (feature map 4.9).

import 'dart:convert';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

void main() {
  late SelectionManager selection;
  setUp(() => selection = SelectionManager());
  tearDown(() => selection.dispose());

  test('selects every key, loaded or not, but the exceptions', () {
    var told = 0;
    selection
      ..addChangeListener(() => told++)
      ..selectAllExcept(except: ['b']);
    expect(told, 1);
    expect(selection.isInverted(), isTrue);
    expect(selection.isSelected('a'), isTrue);
    expect(selection.isSelected('not-loaded-yet'), isTrue);
    expect(selection.isSelected('b'), isFalse);
    expect(selection.excludedKeys(), {'b'});
    expect(selection.selectedCount(total: 100), 99);
    expect(selection.countIn(['a', 'b', 'c']), 2);
    expect(selection.selectedIn(['a', 'b', 'c']), {'a', 'c'});
    expect(selection.stateOf(['a', 'b']), SelectionState.partial);
    expect(selection.stateOf(['a', 'c']), SelectionState.all);
    expect(selection.isEmpty, isFalse);
    // The same exceptions again change nothing.
    selection.selectAllExcept(except: ['b']);
    expect(told, 1);
  });

  test('select and selectAll add and remove exceptions', () {
    selection.selectAllExcept();
    expect(selection.select('a'), isFalse, reason: 'toggled off');
    expect(selection.excludedKeys(), {'a'});
    expect(selection.lastChange?.deselected, ['a']);
    selection.select('a', state: Tristate.yes);
    expect(selection.excludedKeys(), isEmpty);
    expect(selection.isInverted(), isTrue);
    selection.selectAll(['x', 'y'], state: Tristate.no);
    expect(selection.excludedKeys(), {'x', 'y'});
    expect(selection.lastChange?.deselected, ['x', 'y']);
    selection.selectAll(['x']);
    expect(selection.excludedKeys(), {'y'});
    expect(selection.selectedCount(total: 10), 9);
  });

  test('clear ends the inversion; other scopes keep their own mode', () {
    selection
      ..select('k', scope: 'tab')
      ..selectAllExcept(except: ['b']);
    expect(selection.isInverted(scope: 'tab'), isFalse);
    expect(selection.isSelected('k', scope: 'tab'), isTrue);
    expect(selection.scopes, containsAll(<Object?>[null, 'tab']));
    selection.clear();
    expect(selection.isInverted(), isFalse);
    expect(selection.isSelected('a'), isFalse);
    selection
      ..selectAllExcept()
      ..clearAll();
    expect(selection.isEmpty, isTrue);
    expect(selection.isSelected('a'), isFalse);
  });

  test('an inverted scope cannot list its selected keys', () {
    selection.selectAllExcept(except: ['b']);
    expect(selection.selectedKeys, throwsStateError);
    expect(selection.allSelectedIn, throwsStateError);
    expect(selection.countAllIn, throwsStateError);
    expect(() => selection.count, throwsStateError);
    expect(() => selection.allSelected, throwsStateError);
  });

  test('a snapshot keeps the inversion in JSON and the query string', () {
    selection.selectAllExcept(except: ['b', 'c d']);
    final snapshot = selection.captureState();
    expect(snapshot.inverted, isTrue);
    expect(snapshot.contains('a'), isTrue);
    expect(snapshot.contains('b'), isFalse);
    expect(snapshot.isEmpty, isFalse);
    final json = jsonDecode(jsonEncode(snapshot.toJson()));
    expect(json, {
      'inverted': true,
      'excluded': ['b', 'c d'],
    });
    expect(SelectionSnapshot.fromJson(json as Map<String, dynamic>), snapshot);
    expect(
      SelectionSnapshot.fromQueryString(snapshot.toQueryString()),
      snapshot,
    );
    expect(
      SelectionSnapshot.fromQueryString(
        SelectionSnapshot.allExcept(const []).toQueryString(),
      ),
      SelectionSnapshot.allExcept(const []),
    );
    expect(snapshot, isNot(SelectionSnapshot.fromKeys(const {'b', 'c d'})));

    final other = SelectionManager();
    addTearDown(other.dispose);
    other.restoreState(snapshot);
    expect(other.isInverted(), isTrue);
    expect(other.excludedKeys(), {'b', 'c d'});
    other.restoreState(SelectionSnapshot.fromKeys(const {'a'}));
    expect(other.isInverted(), isFalse);
    expect(other.selectedKeys(), ['a']);
  });

  test('a collection snapshot round-trips an inverted selection', () {
    final controller = CollectionController<String>(keyOf: (s) => s)
      ..addAll(['a', 'b', 'c']);
    addTearDown(controller.dispose);
    controller.selection.selectAllExcept(except: ['b']);
    final state = controller.captureState();
    final restored = CollectionSnapshot.fromJson(
      jsonDecode(jsonEncode(state.toJson())) as Map<String, dynamic>,
    );
    controller.selection.clear();
    controller.restoreState(restored);
    expect(controller.selection.isSelected('a'), isTrue);
    expect(controller.selection.isSelected('b'), isFalse);
  });
}
