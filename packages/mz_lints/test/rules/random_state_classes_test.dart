// The method names say what the rule has to know, as the reflective tests need.
// ignore_for_file: non_constant_identifier_names

import 'dart:math';

import 'package:mz_lints/src/rules/dispose_notifier.dart';
import 'package:mz_lints/src/rules/duplicate_listener.dart';
import 'package:mz_lints/src/rules/remove_listener.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import '../support/fuzz_seeds.dart';
import '../support/state_class.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(RandomDisposeNotifierTest);
    defineReflectiveTests(RandomRemoveListenerTest);
    defineReflectiveTests(RandomDuplicateListenerTest);
  });
}

/// A `State` class that reaches its controllers under many names, with a record
/// of what each statement does to which controller.
class RandomState {
  RandomState(int seed) : _random = Random(seed) {
    for (var i = 0; i < 2 + _random.nextInt(4); i++) {
      final wasAdded = added.isNotEmpty && _random.nextInt(3) == 0;
      final (on, listener) = wasAdded
          ? added[_random.nextInt(added.length)]
          : (_random.nextInt(_names.length), _random.nextInt(2));
      if (wasAdded && _random.nextBool()) {
        _registered.remove((on, listener));
        _start.add(_statement(on, 'removeListener', listener));
        continue;
      }
      added.add((on, listener));
      isRepeated.add(_registered.contains((on, listener)));
      _registered.add((on, listener));
      _start.add(_statement(on, 'addListener', listener));
    }
    for (final (on, listener) in added.toSet()) {
      if (_random.nextInt(3) == 0) continue;
      removed.add((on, listener));
      _end.add(_statement(on, 'removeListener', listener));
    }
    for (var on = 0; on < _own; on++) {
      if (_random.nextInt(3) == 0) continue;
      disposed.add(on);
      _end.add(_statement(on, 'dispose', null));
    }
  }

  static const _own = 3;
  static const _names = ['_x0', '_x1', '_x2', 'widget.a', 'widget.b'];

  final Random _random;
  final _start = <String>[];
  final _end = <String>[];

  // One entry for each time a listener is on, as removeListener takes off one.
  final _registered = <(int, int)>[];
  final added = <(int, int)>[];
  final isRepeated = <bool>[];
  final removed = <(int, int)>{};
  final disposed = <int>{};

  String _statement(int on, String method, int? listener) {
    final name = _names[on];
    final local = 'l${_start.length + _end.length}';
    final isAdded = method == 'addListener';
    final argument = listener == null ? '' : '_f$listener';
    String call(String on) =>
        isAdded ? '[+$on.$method($argument)+]' : '$on.$method($argument)';
    return switch (_random.nextInt(8)) {
      0 => '(${call('_g$on')});',
      1 => 'final $local = $name; ${call(local)};',
      2 => 'for (final $local in [$name]) { ${call(local)}; }',
      3 => '[$name].forEach(($local) { ${call(local)}; });',
      4 when !isAdded && listener != null => '_leave($name, $argument);',
      4 when !isAdded => '_kill($name);',
      5 when on < _own => '${call('this.$name')};',
      6 when on >= _own => 'if ($name case final $local) ${call(local)};',
      _ => '${call(name)};',
    };
  }

  /// The members of the class, with [isReported] calls marked.
  String members({
    Set<int> undisposed = const {},
    bool Function(int call)? isReported,
  }) {
    var call = 0;
    final start = _start
        .join('\n    ')
        .replaceAllMapped(
          RegExp(r'\[\+(.*?)\+\]'),
          (match) =>
              isReported?.call(call++) ?? false ? '[!${match[1]}!]' : match[1]!,
        );
    String field(int i) => undisposed.contains(i)
        ? '[!_x$i = ScrollController()!]'
        : '_x$i = ScrollController()';
    return '''
  ${[for (var i = 0; i < _own; i++) 'final ${field(i)};'].join('\n  ')}
  ${[for (final (i, name) in _names.indexed) 'ScrollController get _g$i => $name;'].join('\n  ')}
  @override
  void initState() {
    super.initState();
    $start
  }
  @override
  void dispose() {
    ${_end.join('\n    ')}
    super.dispose();
  }
  void _leave(Listenable from, VoidCallback listener) =>
      from.removeListener(listener);
  void _kill(ChangeNotifier notifier) => notifier.dispose();
  void _f0() {}
  void _f1() {}
  Widget build(BuildContext context) => Text([_g0, _g1, _g2, _g3, _g4]);
''';
  }
}

abstract class RandomStateClassTest extends StateClassTest {
  String membersOf(RandomState state);

  Future<void> test_reports_what_is_left() async {
    final failed = <int>[];
    Object? first;
    for (final seed in fuzzSeeds(40)) {
      try {
        await expectIn(membersOf(RandomState(seed)), file: 'seed_$seed');
      } on TestFailure catch (failure) {
        failed.add(seed);
        first ??= failure.message;
      }
    }
    expect(failed, isEmpty, reason: 'Seeds $failed\n$first');
  }
}

@reflectiveTest
class RandomDisposeNotifierTest extends RandomStateClassTest {
  @override
  void setUp() {
    rule = DisposeNotifier();
    super.setUp();
  }

  @override
  String membersOf(RandomState state) => state.members(
    undisposed: {0, 1, 2}.difference(state.disposed),
  );
}

@reflectiveTest
class RandomRemoveListenerTest extends RandomStateClassTest {
  @override
  void setUp() {
    rule = RemoveListener();
    super.setUp();
  }

  @override
  String membersOf(RandomState state) => state.members(
    isReported: (call) {
      final added = state.added[call];
      return !state.removed.contains(added) &&
          !state.disposed.contains(added.$1);
    },
  );
}

@reflectiveTest
class RandomDuplicateListenerTest extends RandomStateClassTest {
  @override
  void setUp() {
    rule = DuplicateListener();
    super.setUp();
  }

  @override
  String membersOf(RandomState state) =>
      state.members(isReported: (call) => state.isRepeated[call]);
}
