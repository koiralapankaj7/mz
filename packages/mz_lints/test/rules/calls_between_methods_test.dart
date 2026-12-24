// The method names say what the class does, as the reflective tests need.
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
    defineReflectiveTests(DuplicateListenerBetweenMethodsTest);
    defineReflectiveTests(RemoveListenerBetweenMethodsTest);
    defineReflectiveTests(DisposeNotifierBetweenMethodsTest);
  });
}

/// Methods that add and remove listeners and call the ones after them, and the
/// same class with every call replaced by what it does.
class CallingMethods {
  CallingMethods(int seed) : _random = Random(seed) {
    for (var i = _count - 1; i >= 0; i--) {
      _bodies.insert(0, _statements(i, 2 + _random.nextInt(2), 2));
    }
  }

  static const _count = 5;
  static const _targets = ['_x0', '_x1', 'widget.a'];

  final Random _random;
  final _bodies = <String>[];
  var _marks = 0;

  String _statements(int method, int count, int depth) =>
      [for (var i = 0; i < count; i++) _statement(method, depth)].join(' ');

  String _statement(int method, int depth) {
    final target = _targets[_random.nextInt(_targets.length)];
    final next = method + 1 + _random.nextInt(_count);
    return switch (_random.nextInt(9)) {
      0 || 1 => '<${_marks++}>$target.addListener(_f)<>;',
      2 => '$target.removeListener(_f);',
      3 when depth > 0 =>
        'if (isOn) { ${_statements(method, 2, depth - 1)} } '
            'else { ${_statements(method, 1, depth - 1)} }',
      4 when next < _count => '_x0 = _made(); _m$next();',
      5 when next < _count =>
        '_m$next(); _m$next(); $target.removeListener(_f); '
            '<${_marks++}>$target.addListener(_f)<>;',
      _ when next < _count => '_m$next(); _m$next();',
      _ => 'final l${_marks++} = $target;',
    };
  }

  String _inlined(String body) => body.replaceAllMapped(
    RegExp(r'_m(\d)\(\);'),
    (call) => '{ ${_inlined(_bodies[int.parse(call[1]!)])} }',
  );

  String _members(String initState, List<String> methods) =>
      '''
  bool isOn = true;
  ScrollController _x0 = ScrollController();
  final _x1 = ScrollController();
  ScrollController _made() => ScrollController();
  void initState() { $initState }
  ${[for (final (i, body) in methods.indexed) 'void _m$i() { $body }'].join('\n  ')}
  void dispose() {
    _x0.dispose();
    _x1.dispose();
    widget.a.removeListener(_f);
    super.dispose();
  }
''';

  String get calling => _members('_m0();', _bodies);

  String get inlined => _members(_inlined('_m0();'), const []);

  /// Whether no addition runs more than twice. The rule does not tell three
  /// listeners from two, so then every single report is the same.
  bool get isCounted {
    final runs = <String, int>{};
    for (final mark in RegExp(r'<(\d+)>').allMatches(inlined)) {
      runs.update(mark[1]!, (count) => count + 1, ifAbsent: () => 1);
    }
    return runs.values.every((count) => count <= 2);
  }
}

@reflectiveTest
class DuplicateListenerBetweenMethodsTest extends StateClassTest {
  @override
  void setUp() {
    rule = DuplicateListener();
    super.setUp();
  }

  /// The marks of the additions in [members] that are reported.
  Future<Set<String>> _reported(String members, String file) async {
    final marks = <int, String>{};
    final code = StringBuffer();
    final marked = stateClass(members);
    var end = 0;
    for (final mark in RegExp(r'<(\d*)>').allMatches(marked)) {
      code.write(marked.substring(end, mark.start));
      if (mark[1]!.isNotEmpty) marks[code.length] = mark[1]!;
      end = mark.end;
    }
    code.write(marked.substring(end));
    final path = '$testPackageLibPath/$file.dart';
    newFile(path, code.toString());
    final result = await resolveFile(path);
    return {
      for (final diagnostic in result.diagnostics)
        if (diagnostic.diagnosticCode == DuplicateListener.code)
          marks[diagnostic.offset]!,
    };
  }

  Future<void> test_reports_the_same_as_without_methods() async {
    final failed = <int>[];
    var counted = 0;
    for (final seed in fuzzSeeds(80)) {
      final methods = CallingMethods(seed);
      final expected = await _reported(methods.inlined, 'inlined_$seed');
      final actual = await _reported(methods.calling, 'calling_$seed');
      final isSame = methods.isCounted
          ? actual.length == expected.length
          : actual.isEmpty == expected.isEmpty;
      if (!isSame || !expected.containsAll(actual)) failed.add(seed);
      if (methods.isCounted && expected.isNotEmpty) counted++;
    }
    expect(failed, isEmpty, reason: 'seeds that differ');
    expect(counted, isPositive);
  }

  Future<void> test_follows_getters_that_read_the_next_one_twice() => expectIn(
    '''
  bool _isOn = true;
  ScrollController get _g0 => widget.a;
  ${[for (var i = 1; i < 60; i++) 'ScrollController get _g$i => _isOn ? _g${i - 1} : _g${i - 1};'].join('\n  ')}
  void initState() {
    _isOn = false;
    _g59.addListener(_f);
    [!widget.a.addListener(_f)!];
  }
''',
  );

  Future<void> test_follows_methods_that_call_the_next_one_twice() => expectIn(
    '''
  void _m0() => [!widget.a.addListener(_f)!];
  ${[for (var i = 1; i < 60; i++) 'void _m$i() { _m${i - 1}(); _m${i - 1}(); }'].join('\n  ')}
  void initState() => _m59();
''',
  );

  Future<void> test_follows_methods_that_all_call_each_other() => expectIn(
    '''
  int _last = 0;
  ${[
      for (var i = 0; i < 30; i++) 'void _m$i() { _last = $i; ${[for (var j = 0; j < 30; j++)
          if (j != i) '_m$j();'].join(' ')} ${i == 29 ? 'widget.a.removeListener(_f); widget.a.addListener(_f);' : ''} }',
    ].join('\n  ')}
  void initState() {
    _m0();
    [!widget.a.addListener(_f)!];
  }
''',
  );

  Future<void> test_follows_methods_with_branches_of_their_own() => expectIn(
    '''
  bool _isOn = true;
  void _m0() {
    if (_isOn) {
      [!widget.a.addListener(_f)!];
    } else {
      [!widget.b.addListener(_f)!];
    }
  }
  ${[for (var i = 1; i < 60; i++) 'void _m$i() { _m${i - 1}(); _m${i - 1}(); }'].join('\n  ')}
  void initState() => _m59();
''',
  );

  Future<void> test_a_listener_is_still_on_when_one_of_two_is_removed() =>
      expectIn('''
  bool _isOn = true;
  void _on() {
    if (_isOn) [!widget.a.addListener(_f)!];
  }
  void initState() {
    _on();
    _on();
    widget.a.removeListener(_f);
    [!widget.a.addListener(_f)!];
  }
''');

  Future<void> test_a_method_that_leaves_before_it_joins_joins_once() =>
      expectIn('''
  void _again() {
    widget.a.removeListener(_f);
    widget.a.addListener(_f);
  }
  void initState() {
    _again();
    _again();
    _again();
  }
''');

  Future<void> test_joins_either_of_two_objects_each_time() => expectIn('''
  bool _isFirst = true;
  late ScrollController _on;
  late ScrollController _other;
  void didChangeDependencies() {
    super.didChangeDependencies();
    _on = widget.c ?? widget.a;
    [!_on.addListener(_f)!];
  }
  void didUpdateWidget(W old) {
    super.didUpdateWidget(old);
    _other = _isFirst ? widget.a : widget.b;
    [!_other.addListener(_f)!];
  }
''');

  Future<void> test_joins_either_of_two_objects_and_leaves_the_last() =>
      expectIn('''
  ScrollController? _on;
  void _join() {
    final last = _on;
    final next = _on = widget.c ?? widget.a;
    next.addListener(_f);
    last?.removeListener(_f);
  }
  void initState() {
    super.initState();
    _join();
    _join();
  }
''');

  Future<void> test_a_getter_that_reads_itself_ends() => expectIn('''
  bool get _isOn => _isOff;
  bool get _isOff => _isOn;
  void initState() {
    if (_isOn) widget.a.addListener(_f);
  }
''');

  Future<void> test_a_method_makes_another_object_each_time() => expectIn('''
  ScrollController _made() => ScrollController();
  void initState() {
    final a = _made();
    final b = _made();
    a.addListener(_f);
    b.addListener(_f);
  }
''');
}

@reflectiveTest
class RemoveListenerBetweenMethodsTest extends StateClassTest {
  @override
  void setUp() {
    rule = RemoveListener();
    super.setUp();
  }

  Future<void> test_follows_each_argument_of_a_method() => expectIn('''
  void _on(ScrollController c) => c.addListener(_f);
  void _off(ScrollController c) => c.removeListener(_f);
  void initState() {
    _on(widget.a);
    _on(widget.b);
  }
  void dispose() {
    _off(widget.b);
    _off(widget.a);
    super.dispose();
  }
''');
}

@reflectiveTest
class DisposeNotifierBetweenMethodsTest extends StateClassTest {
  @override
  void setUp() {
    rule = DisposeNotifier();
    super.setUp();
  }

  Future<void> test_a_method_makes_another_object_each_time() => expectIn('''
  late final ScrollController _a;
  late final ScrollController [!_b!];
  ScrollController _made() => ScrollController();
  void initState() {
    final a = _made();
    final b = _made();
    _a = a;
    _b = b;
  }
  void dispose() {
    _a.dispose();
    super.dispose();
  }
  Widget build(BuildContext context) => Text([_a, _b]);
''');
}
