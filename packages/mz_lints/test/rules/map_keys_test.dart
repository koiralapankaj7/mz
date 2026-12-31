// The method names say what the class does, as the reflective tests need.
// ignore_for_file: non_constant_identifier_names

import 'package:mz_lints/src/rules/dispose_notifier.dart';
import 'package:mz_lints/src/rules/remove_listener.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import '../support/state_class.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(ListenersOnMapKeysTest);
    defineReflectiveTests(DisposedMapKeysTest);
  });
}

/// A class that keeps what it listens to as the keys of a map.
@reflectiveTest
class ListenersOnMapKeysTest extends StateClassTest {
  @override
  void setUp() {
    rule = RemoveListener();
    super.setUp();
  }

  Future<void> _expectRemoved({
    String keep = '_on[c] = 0;',
    String leave = 'for (final c in _on.keys) { c.removeListener(_f); }',
    String others = '',
  }) => expectIn('''
  final Map<ScrollController, double> _on = {};
  void _watch(ScrollController? c) {
    if (c == null || _on.containsKey(c)) return;
    $keep
    c.addListener(_f);
  }
  void _stop() {
    $leave
  }
  void initState() {
    super.initState();
    _watch(widget.a);
    _watch(widget.c);
  }
  $others
  void dispose() {
    _stop();
    super.dispose();
  }
''');

  Future<void> test_assigned() => _expectRemoved();

  Future<void> test_with_a_value_read_from_the_key() =>
      _expectRemoved(keep: '_on[c] = c.hashCode.toDouble();');

  Future<void> test_put_if_absent() =>
      _expectRemoved(keep: '_on.putIfAbsent(c, () => 0);');

  Future<void> test_added_with_another_map() =>
      _expectRemoved(keep: '_on.addAll({c: 0});');

  Future<void> test_added_with_a_spread_map() =>
      _expectRemoved(keep: 'final one = {c: 0.0}; _on.addAll({...one});');

  Future<void> test_added_with_a_copy() =>
      _expectRemoved(keep: '_on.addAll(Map.of({c: 0}));');

  Future<void> test_left_over_a_copy_of_the_keys() => _expectRemoved(
    leave: '_on.keys.toList().forEach((c) => c.removeListener(_f));',
  );

  Future<void> test_left_with_for_each() =>
      _expectRemoved(leave: '_on.forEach((c, _) => c.removeListener(_f));');

  Future<void> test_left_over_the_entries() => _expectRemoved(
    leave: 'for (final e in _on.entries) { e.key.removeListener(_f); }',
  );

  Future<void> test_left_and_joined_again_as_the_state_moves() =>
      _expectRemoved(
        others: '''
  void deactivate() {
    _stop();
    super.deactivate();
  }
  void activate() {
    super.activate();
    _watch(widget.a);
  }
''',
      );

  Future<void> test_only_the_values_are_left() => expectIn('''
  final Map<ScrollController, ScrollController> _on = {};
  void initState() {
    super.initState();
    _on[widget.a] = widget.b;
    [!widget.a.addListener(_f)!];
  }
  void dispose() {
    for (final c in _on.values) {
      c.removeListener(_f);
    }
    super.dispose();
  }
''');
}

@reflectiveTest
class DisposedMapKeysTest extends StateClassTest {
  @override
  void setUp() {
    rule = DisposeNotifier();
    super.setUp();
  }

  Future<void> test_disposing_the_values_does_not_need_the_keys() =>
      expectIn('''
  final Map<String, ScrollController> _byName = {};
  void initState() {
    super.initState();
    _byName['a'] = ScrollController();
  }
  void dispose() {
    for (final name in _byName.keys) {
      _byName[name]!.dispose();
    }
    super.dispose();
  }
''');
}
