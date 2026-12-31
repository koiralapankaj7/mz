import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/utilities.dart' show parseString;
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/src/lint/registry.dart';
import 'package:analyzer_plugin/protocol/protocol_common.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:mz_lints/src/fixes/controller_listen_fix.dart';
import 'package:mz_lints/src/fixes/dispose_notifier_fix.dart';
import 'package:mz_lints/src/fixes/duplicate_listener_fix.dart';
import 'package:mz_lints/src/fixes/remove_listener_fix.dart';
import 'package:mz_lints/src/rules/controller_listen_in_callback.dart';
import 'package:mz_lints/src/rules/dispose_notifier.dart';
import 'package:mz_lints/src/rules/duplicate_listener.dart';
import 'package:mz_lints/src/rules/remove_listener.dart';
import 'package:mz_lints/src/utils/ignore_info.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

CompilationUnit _parse(String code) => parseString(content: code).unit;

void main() {
  group('ML1: IgnoreInfo adversarial', () {
    test('trailing same-line // ignore: suppresses that line, not next', () {
      final unit = _parse(
        'void main() {\n'
        '  final a = 1; // ignore: dispose_notifier\n'
        '  final b = 2;\n'
        '}\n',
      );
      final info = IgnoreInfo.fromUnit(unit);
      expect(info.isIgnoredAtLine('dispose_notifier', 2), isTrue);
      expect(info.isIgnoredAtLine('dispose_notifier', 3), isFalse);
    });

    test('trailing same-line /* ignore: */ suppresses that line', () {
      final unit = _parse(
        'void main() {\n'
        '  final a = 1; /* ignore: dispose_notifier */\n'
        '  final b = 2;\n'
        '}\n',
      );
      final info = IgnoreInfo.fromUnit(unit);
      expect(info.isIgnoredAtLine('dispose_notifier', 2), isTrue);
      expect(info.isIgnoredAtLine('dispose_notifier', 3), isFalse);
    });

    test('handles case-insensitive names and trailing explanations', () {
      final unit = _parse(
        '// ignore_for_file: REMOVE_LISTENER // intentionally managed\n'
        'void main() {\n'
        '  // ignore: DISPOSE_NOTIFIER // owned by parent\n'
        '  final a = 1;\n'
        '  final b = 2; // ignore: controller_listen_in_callback - ok\n'
        '}\n',
      );
      final info = IgnoreInfo.fromUnit(unit);
      expect(info.isIgnoredForFile('remove_listener'), isTrue);
      expect(info.isIgnoredAtLine('dispose_notifier', 4), isTrue);
      expect(info.isIgnoredAtLine('controller_listen_in_callback', 5), isTrue);
    });
  });

  defineReflectiveSuite(() {
    defineReflectiveTests(DisposeNotifierAdversarialTest);
    defineReflectiveTests(ControllerListenAdversarialTest);
    defineReflectiveTests(RemoveListenerAdversarialTest);
    defineReflectiveTests(DuplicateListenerAdversarialTest);
    defineReflectiveTests(QuickFixExecutionAdversarialTest);
  });
}

void _addFlutterStub(AnalysisRuleTest test) {
  test.newPackage('flutter')
    ..addFile('lib/widgets.dart', "export 'src/framework.dart';\n")
    ..addFile('lib/foundation.dart', "export 'src/change_notifier.dart';\n")
    ..addFile('lib/src/framework.dart', r'''
abstract class Widget {
  const Widget();
}
abstract class StatefulWidget extends Widget {
  const StatefulWidget();
}
abstract class State<T extends StatefulWidget> {
  T get widget => throw UnimplementedError();
  void initState() {}
  void didChangeDependencies() {}
  void didUpdateWidget(T oldWidget) {}
  void dispose() {}
  Widget build(BuildContext context);
}
class BuildContext {}
class SizedBox extends Widget {
  const SizedBox();
}
class Text extends Widget {
  const Text(this.data);
  final String data;
}
class Builder extends Widget {
  const Builder({required this.builder});
  final Widget Function(BuildContext context) builder;
}
class ListView extends Widget {
  static Widget builder({
    required Widget Function(BuildContext context, int index) itemBuilder,
  }) => const SizedBox();
}
void showDialog({
  required BuildContext context,
  required Widget Function(BuildContext context) builder,
}) {}
''')
    ..addFile('lib/src/change_notifier.dart', r'''
abstract class Listenable {
  const Listenable();
  void addListener(void Function() listener);
  void removeListener(void Function() listener);
}
abstract class Animation<T> extends Listenable {
  const Animation();
  void addStatusListener(void Function(Object status) listener);
  void removeStatusListener(void Function(Object status) listener);
}
mixin class ChangeNotifier implements Listenable {
  @override
  void addListener(void Function() listener) {}
  @override
  void removeListener(void Function() listener) {}
  void dispose() {}
  void notifyListeners() {}
}
class TextEditingController extends ChangeNotifier {
  TextEditingController();
  factory TextEditingController.fromValue(Object? v) => TextEditingController();
  String text = '';
}
class AnimationController extends Animation<double> {
  @override
  void addListener(void Function() listener) {}
  @override
  void removeListener(void Function() listener) {}
  @override
  void addStatusListener(void Function(Object status) listener) {}
  @override
  void removeStatusListener(void Function(Object status) listener) {}
  void dispose() {}
}
class DisposalScope {
  void add(void Function() cleanup) {}
  Future<void> dispose() async {}
  void disposeSync() {}
}
''');
}

@reflectiveTest
class DisposeNotifierAdversarialTest extends AnalysisRuleTest {
  @override
  String get analysisRule => DisposeNotifier.code.lowerCaseName;

  @override
  void setUp() {
    _addFlutterStub(this);
    Registry.ruleRegistry.registerLintRule(DisposeNotifier());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(DisposeNotifier());
    await super.tearDown();
  }

  Future<void> test_cascade_creation_undisposed_reports_lint() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _c = TextEditingController()..text = 'hi';

  @override
  Widget build(BuildContext context) => Text(_c.text);
}
''',
      [lint(167, 41)],
    );
  }

  Future<void> test_dot_shorthand_creation_undisposed_reports_lint() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final TextEditingController _c = .new();

  @override
  Widget build(BuildContext context) => Text(_c.text);
}
''',
      [lint(189, 11)],
    );
  }

  Future<void> test_cascade_dispose_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _c = TextEditingController();

  void _onChange() {}

  @override
  void dispose() {
    _c
      ..removeListener(_onChange)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(_c.text);
}
''');
  }

  Future<void> test_expression_body_dispose_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _c = TextEditingController();

  @override
  void dispose() => _c.dispose();

  @override
  Widget build(BuildContext context) => Text(_c.text);
}
''');
  }

  Future<void> test_helper_method_dispose_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _c = TextEditingController();

  void _cleanup() {
    _c.dispose();
  }

  @override
  void dispose() {
    _cleanup();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(_c.text);
}
''');
  }

  Future<void> test_disposal_scope_dispose_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _scope = DisposalScope();
  final _c = TextEditingController();

  @override
  void initState() {
    super.initState();
    _scope.add(_c.dispose);
  }

  @override
  void dispose() {
    _scope.disposeSync();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(_c.text);
}
''');
  }

  Future<void> test_named_arg_and_shadowed_local_do_not_count_as_ref() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class Other {
  const Other({Object? controller});
}

class Holder {
  String controller = '';
}

class _S extends State<MyWidget> {
  final controller = TextEditingController();

  void _helper(Holder h) {
    final controller = 'local';
    print(controller);
    print(h.controller);
  }

  @override
  Widget build(BuildContext context) {
    const Other(controller: null);
    return const SizedBox();
  }
}
''');
  }

  Future<void> test_state_mixin_undisposed_reports_lint() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

mixin MyStateMixin<T extends StatefulWidget> on State<T> {
  final _c = TextEditingController();

  String get currentText => _c.text;
}
''',
      [lint(149, 28)],
    );
  }

  Future<void> test_cascaded_this_helper_dispose_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _c = TextEditingController();

  void _cleanup() => _c.dispose();

  @override
  void dispose() {
    this.._cleanup();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(_c.text);
}
''');
  }
}

@reflectiveTest
class ControllerListenAdversarialTest extends AnalysisRuleTest {
  @override
  String get analysisRule => ControllerListenInCallback.code.lowerCaseName;

  @override
  void setUp() {
    _addFlutterStub(this);
    newPackage('mz_core').addFile('lib/mz_core.dart', r'''
class Controller {
  static T ofType<T>(Object context, {bool listen = true}) => throw '';
  static T? maybeOfType<T>(Object context, {bool listen = true}) => null;
}
''');
    Registry.ruleRegistry.registerLintRule(ControllerListenInCallback());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(ControllerListenInCallback());
    await super.tearDown();
  }

  Future<void> test_builder_closure_returning_widget_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:mz_core/mz_core.dart';

class MyWidget {
  Widget build(BuildContext context) {
    return Builder(
      builder: (ctx) {
        final ctrl = Controller.ofType<Controller>(ctx);
        return Text('$ctrl');
      },
    );
  }
}
''');
  }

  Future<void> test_showDialog_builder_inside_onPressed_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:mz_core/mz_core.dart';

class MyWidget {
  void _onPressed(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) {
        final ctrl = Controller.ofType<Controller>(ctx);
        return Text('$ctrl');
      },
    );
  }
}
''');
  }

  Future<void> test_widget_subclass_and_record_return_types_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:mz_core/mz_core.dart';

class MyWidget {
  Text buildTitle(BuildContext context) {
    final ctrl = Controller.ofType<Controller>(context);
    return Text('$ctrl');
  }

  List<Text> buildItems(BuildContext context) {
    final ctrl = Controller.ofType<Controller>(context);
    return [Text('$ctrl')];
  }

  (Widget, Widget) buildPair(BuildContext context) {
    final ctrl = Controller.ofType<Controller>(context);
    return (Text('$ctrl'), const SizedBox());
  }
}
''');
  }

  Future<void> test_prefixed_import_controller_reports_lint() async {
    await assertDiagnostics(
      r'''
import 'package:mz_core/mz_core.dart' as mz;

class MyWidget {
  void _onPressed(Object context) {
    final ctrl = mz.Controller.ofType<mz.Controller>(context);
  }
}
''',
      [lint(130, 6)],
    );
  }

  Future<void> test_same_line_ignore_suppresses_lint() async {
    await assertNoDiagnostics(r'''
import 'package:mz_core/mz_core.dart';

class MyWidget {
  void _onPressed(Object context) {
    final ctrl = Controller.ofType<Controller>(context); // ignore: controller_listen_in_callback
  }
}
''');
  }
}

@reflectiveTest
class RemoveListenerAdversarialTest extends AnalysisRuleTest {
  @override
  String get analysisRule => RemoveListener.code.lowerCaseName;

  @override
  void setUp() {
    _addFlutterStub(this);
    Registry.ruleRegistry.registerLintRule(RemoveListener());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(RemoveListener());
    await super.tearDown();
  }

  Future<void> test_cascade_addListener_unremoved_reports_lint() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _c = TextEditingController();

  void _onChange() {}

  @override
  void initState() {
    super.initState();
    _c..addListener(_onChange);
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
''',
      [lint(283, 24)],
    );
  }

  Future<void> test_cascade_removeListener_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _c = TextEditingController();

  void _onChange() {}

  @override
  void initState() {
    super.initState();
    _c..addListener(_onChange);
  }

  @override
  void dispose() {
    _c
      ..removeListener(_onChange)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
''');
  }

  Future<void> test_status_listener_mismatched_removal_reports_lint() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _anim = AnimationController();

  void _onStatus(Object s) {}
  void _onTick() {}

  @override
  void initState() {
    super.initState();
    _anim.addStatusListener(_onStatus);
  }

  @override
  void dispose() {
    _anim.removeListener(_onTick);
    _anim.removeListener(() {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
''',
      [lint(310, 34)],
    );
  }

  Future<void>
  test_addStatusListener_removed_by_removeListener_same_name_reports_lint() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _anim = AnimationController();

  void _onEvent([Object? s]) {}

  @override
  void initState() {
    super.initState();
    _anim.addStatusListener(_onEvent);
  }

  @override
  void dispose() {
    _anim.removeListener(_onEvent);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
''',
      [lint(292, 33)],
    );
  }

  Future<void> test_disposal_scope_removes_listener_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _scope = DisposalScope();
  final _c = TextEditingController();

  void _onChange() {}

  @override
  void initState() {
    super.initState();
    _c.addListener(_onChange);
    _scope.add(() => _c.removeListener(_onChange));
  }

  @override
  void dispose() {
    _scope.disposeSync();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
''');
  }

  Future<void> test_state_mixin_unremoved_listener_reports_lint() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

mixin MyMixin<T extends StatefulWidget> on State<T> {
  final _c = TextEditingController();

  void _onChange() {}

  @override
  void initState() {
    super.initState();
    _c.addListener(_onChange);
  }
}
''',
      [lint(258, 25)],
    );
  }

  Future<void> test_cascaded_this_helper_removeListener_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _c = TextEditingController();
  void _onChange() {}
  void _detach() => _c.removeListener(_onChange);

  @override
  void initState() {
    super.initState();
    _c.addListener(_onChange);
  }

  @override
  void dispose() {
    this.._detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
''');
  }
}

@reflectiveTest
class DuplicateListenerAdversarialTest extends AnalysisRuleTest {
  @override
  String get analysisRule => DuplicateListener.code.lowerCaseName;

  @override
  void setUp() {
    _addFlutterStub(this);
    newPackage('mz_core').addFile('lib/mz_core.dart', r'''
class Controller {
  void addListener(
    void Function() listener, {
    Object? key,
    bool Function(Object? key, Object? value)? predicate,
  }) {}
  void removeListener(void Function() listener, {Object? key}) {}
}
''');
    Registry.ruleRegistry.registerLintRule(DuplicateListener());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(DuplicateListener());
    await super.tearDown();
  }

  Future<void> test_mz_core_distinct_keys_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:mz_core/mz_core.dart';

class MyClass {
  final _c = Controller();
  void _onChange() {}

  void setup() {
    _c.addListener(_onChange, key: 'a');
    _c.addListener(_onChange, key: 'b');
  }
}
''');
  }

  Future<void> test_mz_core_same_key_reports_lint() async {
    await assertDiagnostics(
      r'''
import 'package:mz_core/mz_core.dart';

class MyClass {
  final _c = Controller();
  void _onChange() {}

  void setup() {
    _c.addListener(_onChange, key: 'a');
    _c.addListener(_onChange, key: 'a');
  }
}
''',
      [lint(168, 35)],
    );
  }

  Future<void> test_addListener_and_addStatusListener_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/foundation.dart';

class MyClass {
  final _anim = AnimationController();
  void _onEvent([Object? s]) {}

  void setup() {
    _anim.addListener(_onEvent);
    _anim.addStatusListener(_onEvent);
  }
}
''');
  }

  Future<void> test_mutually_exclusive_if_else_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/foundation.dart';

class MyClass {
  final _c = TextEditingController();
  void _onChange() {}

  void setup(bool flag) {
    if (flag) {
      _c.addListener(_onChange);
    } else {
      _c.addListener(_onChange);
    }
  }
}
''');
  }

  Future<void> test_mutually_exclusive_switch_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/foundation.dart';

class MyClass {
  final _c = TextEditingController();
  void _onChange() {}

  void setup(int mode) {
    switch (mode) {
      case 0:
        _c.addListener(_onChange);
      case 1:
        _c.addListener(_onChange);
    }
  }
}
''');
  }

  Future<void> test_cascade_duplicate_addListener_reports_lint() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/foundation.dart';

class MyClass {
  final _c = TextEditingController();
  void _onChange() {}

  void setup() {
    _c
      ..addListener(_onChange)
      ..addListener(_onChange);
  }
}
''',
      [lint(181, 24)],
    );
  }

  Future<void> test_guard_clause_early_return_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/foundation.dart';

class MyClass {
  final _c = TextEditingController();
  void _onChange() {}

  void setup(bool cond) {
    if (cond) {
      _c.addListener(_onChange);
      return;
    }
    _c.addListener(_onChange);
  }
}
''');
  }

  Future<void> test_didUpdateWidget_else_return_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {
  const MyWidget(this.c);
  final TextEditingController c;
}

class _S extends State<MyWidget> {
  void _onChange() {}

  @override
  void initState() {
    super.initState();
    widget.c.addListener(_onChange);
  }

  @override
  void didUpdateWidget(MyWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.c != widget.c) {
      oldWidget.c.removeListener(_onChange);
    } else {
      return;
    }
    widget.c.addListener(_onChange);
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
''');
  }

  Future<void>
  test_switch_terminating_cases_and_wildcard_default_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/foundation.dart';

class ReturnSwitchClass {
  final _c = TextEditingController();
  void _onChange() {}

  void setupWithReturn(int mode) {
    switch (mode) {
      case 0:
        _c.addListener(_onChange);
        return;
      case 1:
        _c.addListener(_onChange);
        throw 'stop';
    }
    _c.addListener(_onChange);
  }
}

class WildcardSwitchClass {
  final _c = TextEditingController();
  void _onChange() {}

  void reattachExhaustiveWildcard(int mode) {
    _c.addListener(_onChange);
    switch (mode) {
      case 0:
        _c.removeListener(_onChange);
      case _:
        _c.removeListener(_onChange);
    }
    _c.addListener(_onChange);
  }
}

class DeadCodeAfterTerminatingBranches {
  final _c = TextEditingController();
  void _onChange() {}

  void setup(bool flag) {
    if (flag) {
      _c.addListener(_onChange);
      return;
    } else {
      _c.addListener(_onChange);
      throw 'stop';
    }
    // ignore: dead_code
    _c.addListener(_onChange);
  }
}
''');
  }

  Future<void> test_cascaded_this_helper_duplicate_reports_lint() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/foundation.dart';

class MyClass {
  final _c = TextEditingController();
  void _onChange() {}
  void _attach() => _c.addListener(_onChange);

  void setup() {
    this
      .._attach()
      .._attach();
  }
}
''',
      [lint(139, 25)],
    );
  }

  Future<void>
  test_nested_closure_and_local_fn_return_still_catches_duplicate() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _c = TextEditingController();
  void _onChanged() {}

  @override
  void initState() {
    super.initState();
    final f = () {
      return 1;
    };
    int localFn() {
      return 2;
    }
    f();
    localFn();
    _c.addListener(_onChanged);
    _c.addListener(_onChanged);
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
''',
      [lint(421, 26)],
    );
  }

  Future<void> test_try_catch_throw_still_catches_subsequent_duplicate() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _c = TextEditingController();
  void _onChanged() {}

  @override
  void initState() {
    super.initState();
    try {
      throw 'boom';
    } catch (_) {}
    _c.addListener(_onChanged);
    _c.addListener(_onChanged);
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
''',
      [lint(362, 26)],
    );
  }

  Future<void>
  test_loop_early_return_still_catches_subsequent_duplicate() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/foundation.dart';

class MyClass {
  final _c = TextEditingController();
  void _onChanged() {}

  void setup(List<int> items) {
    for (final _ in items) {
      return;
    }
    _c.addListener(_onChanged);
    _c.addListener(_onChanged);
  }
}
''',
      [lint(238, 26)],
    );
  }
}

@reflectiveTest
class QuickFixExecutionAdversarialTest extends AnalysisRuleTest {
  @override
  String get analysisRule => ControllerListenInCallback.code.lowerCaseName;

  @override
  void setUp() {
    _addFlutterStub(this);
    newPackage('mz_core').addFile('lib/mz_core.dart', r'''
class Controller {
  static T ofType<T>(Object context, {bool listen = true}) => throw '';
}
''');
    Registry.ruleRegistry.registerLintRule(ControllerListenInCallback());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(ControllerListenInCallback());
    await super.tearDown();
  }

  Future<String> _applyFix(
    String code,
    int offset,
    int length,
    ResolvedCorrectionProducer Function(CorrectionProducerContext) createFix,
  ) async {
    testFile.writeAsStringSync(code);
    result = await resolveFile(testFile.path);
    final libResult = await result.session.getResolvedLibraryByElement(
      result.libraryElement,
    );
    final context = CorrectionProducerContext.createResolved(
      libraryResult: libResult as ResolvedLibraryResult,
      unitResult: result,
      selectionOffset: offset,
      selectionLength: length,
    );
    final producer = createFix(context);
    final builder = ChangeBuilder(session: result.session);
    await producer.compute(builder);
    final edits = builder.sourceChange.edits;
    if (edits.isEmpty) return code;
    return SourceEdit.applySequence(code, edits.first.edits);
  }

  Future<void> test_addListenFalse_replaces_existing_listen_true() async {
    const code = r'''
import 'package:mz_core/mz_core.dart';

class MyWidget {
  void _onSubmit(Object context) {
    final ctrl = Controller.ofType<Controller>(context, listen: true);
  }
}
''';
    final idx = code.indexOf('ofType');
    final fixed = await _applyFix(
      code,
      idx,
      'ofType'.length,
      (ctx) => AddListenFalse(context: ctx),
    );
    expect(
      fixed,
      contains('Controller.ofType<Controller>(context, listen: false)'),
    );
    expect(fixed, isNot(contains('listen: true')));
  }

  Future<void>
  test_removeDuplicateListener_does_not_merge_adjacent_lines() async {
    const code = r'''
import 'package:flutter/foundation.dart';

class MyClass {
  final _c = TextEditingController();
  void _onChange() {}

  void setup() {
    _c.addListener(_onChange);
    _c.addListener(_onChange);
    print('after');
  }
}
''';
    final secondIdx = code.lastIndexOf('_c.addListener(_onChange)');
    final fixed = await _applyFix(
      code,
      secondIdx,
      '_c.addListener(_onChange)'.length,
      (ctx) => RemoveDuplicateListener(context: ctx),
    );
    expect(
      fixed,
      contains("    _c.addListener(_onChange);\n    print('after');"),
    );
  }

  Future<void> test_addDisposeCall_handles_single_line_empty_dispose() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _c = TextEditingController();

  @override
  void dispose() {}

  @override
  Widget build(BuildContext context) => Text(_c.text);
}
''';
    final idx = code.indexOf('_c = TextEditingController()');
    final fixed = await _applyFix(
      code,
      idx,
      '_c = TextEditingController()'.length,
      (ctx) => AddDisposeCall(context: ctx),
    );
    expect(fixed, contains('  void dispose() {\n    _c.dispose();\n  }'));
    expect(fixed, isNot(contains('void dispose() {  void dispose()')));
  }

  Future<void>
  test_addRemoveListenerCall_handles_single_line_empty_dispose() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class MyWidget extends StatefulWidget {}

class _S extends State<MyWidget> {
  final _c = TextEditingController();
  void _onChange() {}

  @override
  void initState() {
    super.initState();
    _c.addListener(_onChange);
  }

  @override
  void dispose() {}

  @override
  Widget build(BuildContext context) => const SizedBox();
}
''';
    final idx = code.indexOf('_c.addListener(_onChange)');
    final fixed = await _applyFix(
      code,
      idx,
      '_c.addListener(_onChange)'.length,
      (ctx) => AddRemoveListenerCall(context: ctx),
    );
    expect(
      fixed,
      contains('  void dispose() {\n    _c.removeListener(_onChange);\n  }'),
    );
    expect(fixed, isNot(contains('void dispose() {  void dispose()')));
  }
}
