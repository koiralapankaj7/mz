import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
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
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(Clh35DisposeNotifierFalseNegativesTest);
    defineReflectiveTests(Clh35RemoveListenerFalseNegativesTest);
    defineReflectiveTests(Clh36DisposeNotifierFalsePositivesTest);
    defineReflectiveTests(Clh36RemoveListenerFalsePositivesTest);
    defineReflectiveTests(Clh36DuplicateListenerFalsePositivesTest);
    defineReflectiveTests(Clh37QuickFixesTest);
    defineReflectiveTests(Api15Clh38ControllerListenTest);
  });
}

void _addRealFlutterAndMzStubs(AnalysisRuleTest test) {
  test.newPackage('flutter')
    ..addFile('lib/material.dart', r'''
export 'widgets.dart';
export 'foundation.dart';
export 'animation.dart';
''')
    ..addFile('lib/widgets.dart', r'''
export 'src/framework.dart';
''')
    ..addFile('lib/foundation.dart', r'''
export 'src/change_notifier.dart';
''')
    ..addFile('lib/animation.dart', r'''
export 'src/animation.dart';
''')
    ..addFile('lib/src/change_notifier.dart', r'''
typedef VoidCallback = void Function();

abstract class Listenable {
  const Listenable();
  void addListener(VoidCallback listener);
  void removeListener(VoidCallback listener);
}

mixin class ChangeNotifier implements Listenable {
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
  void dispose() {}
  void notifyListeners() {}
}

class ValueNotifier<T> extends ChangeNotifier {
  ValueNotifier(this.value);
  T value;
}

class TextEditingController extends ChangeNotifier {
  TextEditingController({this.text = ''});
  String text;
}

class ScrollController extends ChangeNotifier {}

class FocusNode extends ChangeNotifier {
  void unfocus() {}
}

class TabController extends ChangeNotifier {
  TabController({required int length, required Object vsync});
}

class PageController extends ChangeNotifier {}
''')
    ..addFile('lib/src/animation.dart', r'''
import 'change_notifier.dart';

enum AnimationStatus { dismissed, forward, reverse, completed }
typedef AnimationStatusListener = void Function(AnimationStatus status);

abstract class Animation<T> extends Listenable {
  const Animation();
  void addStatusListener(AnimationStatusListener listener);
  void removeStatusListener(AnimationStatusListener listener);
}

// Real Flutter: AnimationController extends Animation<double> (NOT ChangeNotifier!)
class AnimationController extends Animation<double> {
  AnimationController({required Object vsync});
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
  @override
  void addStatusListener(AnimationStatusListener listener) {}
  @override
  void removeStatusListener(AnimationStatusListener listener) {}
  void dispose() {}
}
''')
    ..addFile('lib/src/framework.dart', r'''
import 'animation.dart';
import 'change_notifier.dart';

abstract class Widget {
  const Widget({this.key});
  final Object? key;
}

abstract class StatefulWidget extends Widget {
  const StatefulWidget({super.key});
  State createState();
}

abstract class State<T extends StatefulWidget> {
  T get widget => throw UnimplementedError();
  BuildContext get context => throw UnimplementedError();
  void initState() {}
  void didChangeDependencies() {}
  void didUpdateWidget(covariant T oldWidget) {}
  void setState(VoidCallback fn) {}
  void dispose() {}
  Widget build(BuildContext context);
}

mixin SingleTickerProviderStateMixin<T extends StatefulWidget> on State<T> {}

class BuildContext {}

class Color {
  const Color(this.value);
  final int value;
}

class Colors {
  static const red = Color(0xFFFF0000);
  static const blue = Color(0xFF0000FF);
}

class SizedBox extends Widget {
  const SizedBox({super.key});
}

class Text extends Widget {
  const Text(this.data, {super.key});
  final String data;
}

class ColoredBox extends Widget {
  const ColoredBox({super.key, required this.color, this.child});
  final Color color;
  final Widget? child;
}

class Column extends Widget {
  const Column({super.key, this.children = const []});
  final List<Widget> children;
}

class TextField extends Widget {
  const TextField({super.key, this.controller, this.focusNode});
  final TextEditingController? controller;
  final FocusNode? focusNode;
}

class FadeTransition extends Widget {
  const FadeTransition({super.key, required this.opacity});
  final Animation<double> opacity;
}

class ListView extends Widget {
  const ListView({super.key, this.controller, this.children = const []});
  final ScrollController? controller;
  final List<Widget> children;
}

class TabBar extends Widget {
  const TabBar({super.key, this.controller, this.tabs = const []});
  final TabController? controller;
  final List<Widget> tabs;
}

class ElevatedButton extends Widget {
  const ElevatedButton({
    super.key,
    required this.onPressed,
    required this.child,
  });
  final VoidCallback? onPressed;
  final Widget child;
}

class Builder extends Widget {
  const Builder({super.key, required this.builder});
  final Widget Function(BuildContext context) builder;
}

class PrimaryScrollController {
  static ScrollController of(BuildContext context) => ScrollController();
  static ScrollController? maybeOf(BuildContext context) => null;
}

class DefaultTabController {
  static TabController of(BuildContext context) =>
      TabController(length: 2, vsync: Object());
  static TabController? maybeOf(BuildContext context) => null;
}

class ScaffoldMessengerState extends ChangeNotifier {}

class ScaffoldMessenger {
  static ScaffoldMessengerState of(BuildContext context) =>
      ScaffoldMessengerState();
}

class ThemeData {}

class Theme {
  static ThemeData of(BuildContext context) => ThemeData();
}
''');

  test.newPackage('mz_core').addFile('lib/mz_core.dart', r'''
abstract class Listenable {
  void addListener(void Function() listener);
  void removeListener(void Function() listener);
}

mixin class Controller implements Listenable {
  @override
  void addListener(void Function() listener) {}
  @override
  void removeListener(void Function() listener) {}
  void dispose() {}
}
''');

  test.newPackage('mz_collection').addFile('lib/mz_collection.dart', r'''
mixin ChangeListenable {
  void addListener(void Function() listener) {}
  void removeListener(void Function() listener) {}
  void dispose() {}
}

class CollectionController<T> with ChangeListenable {}
''');

  test.newPackage('mz_table').addFile('lib/mz_table.dart', r'''
class MzTableController {
  void dispose() {}
}
''');

  test.newPackage('mz_hierarchy').addFile('lib/mz_hierarchy.dart', r'''
import 'package:flutter/foundation.dart';

class MzHierarchyController extends ChangeNotifier {}
''');

  test.newPackage('collection_view').addFile('lib/collection_view.dart', r'''
import 'package:flutter/widgets.dart';
import 'package:mz_core/mz_core.dart';

class CVController<T> extends Controller {
  static CVController<T> of<T>(BuildContext context, {bool listen = true}) =>
      throw '';
  static CVController<T>? maybeOf<T>(
    BuildContext context, {
    bool listen = true,
  }) => null;
  int count = 0;
  void refresh() {}
}

class ControllerProvider {
  static T of<T extends Controller>(
    BuildContext context, {
    bool listen = true,
  }) => throw '';
  static T? maybeOf<T extends Controller>(
    BuildContext context, {
    bool listen = true,
  }) => null;
}

class CollectionView {
  static CVController<T> of<T>(BuildContext context, {bool listen = true}) =>
      throw '';
  static CVController<T>? maybeOf<T>(
    BuildContext context, {
    bool listen = true,
  }) => null;
}

class CVDefaultController {
  static CVController<T> of<T>(BuildContext context, {bool listen = true}) =>
      throw '';
}

class CVScope<T> {
  static CVScope<T> of<T>(BuildContext context, {bool listen = true}) =>
      throw '';
  int get length => 0;
}

class CVThemeData {}

class CVTheme {
  static CVThemeData of(BuildContext context, {bool listen = true}) =>
      CVThemeData();
  static CVThemeData? maybeOf(BuildContext context, {bool listen = true}) =>
      null;
}
''');
}

// ============================================================================
// CLH-35: dispose_notifier false negatives
// ============================================================================

@reflectiveTest
class Clh35DisposeNotifierFalseNegativesTest extends AnalysisRuleTest {
  @override
  String get analysisRule => DisposeNotifier.code.lowerCaseName;

  @override
  void setUp() {
    _addRealFlutterAndMzStubs(this);
    Registry.ruleRegistry.registerLintRule(DisposeNotifier());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(DisposeNotifier());
    await super.tearDown();
  }

  Future<void> test_B1_late_AnimationController_assigned_in_initState() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => B1();
}

class B1 extends State<W> with SingleTickerProviderStateMixin {
  late final AnimationController _a;
  @override
  void initState() {
    super.initState();
    _a = AnimationController(vsync: this);
  }
  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _a);
}
''',
      [lint(244, 2)],
    );
  }

  Future<void> test_B2_late_AnimationController_with_initializer() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => B2();
}

class B2 extends State<W> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this);
  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _a);
}
''',
      [lint(224, 37)],
    );
  }

  Future<void> test_B3_list_of_controllers_not_disposed() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => B3();
}

class B3 extends State<W> {
  final _all = [for (var i = 0; i < 3; i++) TextEditingController()];
  @override
  Widget build(BuildContext context) => TextField(controller: _all[0]);
}
''',
      [lint(183, 60)],
    );
  }

  Future<void> test_B7_wrong_receiver_dispose_spoofing() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => B7();
}

class _Holder { final c = ScrollController(); }

class B7 extends State<W> {
  final c = TextEditingController();
  final other = _Holder();
  @override
  void dispose() {
    other.c.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => TextField(controller: c);
}
''',
      [lint(232, 27)],
    );
  }

  Future<void> test_B9_conditional_expression_creation() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.flag});
  final bool flag;
  @override
  State<W> createState() => B9();
}

class B9 extends State<W> {
  late final _a = widget.flag ? TextEditingController(text: 'a') : TextEditingController();
  @override
  Widget build(BuildContext context) => TextField(controller: _a);
}
''',
      [lint(227, 77)],
    );
  }

  Future<void>
  test_M4_late_TextEditingController_assigned_in_initState() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.n});
  final ValueNotifier<int> n;
  @override
  State<W> createState() => M4();
}

class M4 extends State<W> {
  late final TextEditingController _t;
  @override
  void initState() {
    super.initState();
    _t = TextEditingController(text: '${widget.n.value}');
  }
  @override
  Widget build(BuildContext context) => TextField(controller: _t);
}
''',
      [lint(257, 2)],
    );
  }

  Future<void> test_M5_lazy_getter_null_aware_assignment() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => M5();
}

class M5 extends State<W> {
  FocusNode? _f;
  FocusNode get _node => _f ??= FocusNode();
  @override
  Widget build(BuildContext context) => TextField(focusNode: _node);
}
''',
      [lint(188, 2)],
    );
  }

  Future<void> test_M6_field_referenced_in_another_field_initializer() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => M6();
}

class M6 extends State<W> {
  final _s = ScrollController();
  late final Widget _list = ListView(controller: _s);
  @override
  Widget build(BuildContext context) => _list;
}
''',
      [lint(183, 23)],
    );
  }

  Future<void> test_mz_and_cv_controllers_detected() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';
import 'package:mz_core/mz_core.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';
import 'package:collection_view/collection_view.dart';

class MyCtrl extends Controller {}

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => _S();
}

class _S extends State<W> {
  final _c1 = MyCtrl();
  final _c2 = CollectionController<int>();
  final _c3 = MzTableController();
  final _c4 = MzHierarchyController();
  final _c5 = CVController<int>();

  @override
  Widget build(BuildContext context) {
    print([_c1, _c2, _c3, _c4, _c5]);
    return const SizedBox();
  }
}
''',
      [
        lint(454, 14),
        lint(478, 33),
        lint(521, 25),
        lint(556, 29),
        lint(595, 25),
      ],
    );
  }
}

// ============================================================================
// CLH-35: remove_listener false negatives
// ============================================================================

@reflectiveTest
class Clh35RemoveListenerFalseNegativesTest extends AnalysisRuleTest {
  @override
  String get analysisRule => RemoveListener.code.lowerCaseName;

  @override
  void setUp() {
    _addRealFlutterAndMzStubs(this);
    Registry.ruleRegistry.registerLintRule(RemoveListener());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(RemoveListener());
    await super.tearDown();
  }

  Future<void> test_B4_closure_listener_on_widget_notifier() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.c});
  final ScrollController c;
  @override
  State<W> createState() => B4();
}

class B4 extends State<W> {
  @override
  void initState() {
    super.initState();
    widget.c.addListener(() => setState(() {}));
  }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''',
      [lint(280, 43)],
    );
  }

  Future<void> test_B5_wrong_target_removed() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.c});
  final ScrollController c;
  @override
  State<W> createState() => B5();
}

class _Holder { final c = ScrollController(); }

class B5 extends State<W> {
  final other = _Holder();
  void _on() {}
  @override
  void initState() {
    super.initState();
    widget.c.addListener(_on);
  }
  @override
  void dispose() {
    other.c.removeListener(_on);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''',
      [lint(372, 25)],
    );
  }

  Future<void> test_B10_addListener_in_build() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.c});
  final ScrollController c;
  @override
  State<W> createState() => B10();
}

class B10 extends State<W> {
  void _on() {}
  @override
  Widget build(BuildContext context) {
    widget.c.addListener(_on);
    return const SizedBox();
  }
}
''',
      [lint(293, 25)],
    );
  }
}

// ============================================================================
// CLH-36: False positives on correct Flutter code
// ============================================================================

@reflectiveTest
class Clh36DisposeNotifierFalsePositivesTest extends AnalysisRuleTest {
  @override
  String get analysisRule => DisposeNotifier.code.lowerCaseName;

  @override
  void setUp() {
    _addRealFlutterAndMzStubs(this);
    Registry.ruleRegistry.registerLintRule(DisposeNotifier());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(DisposeNotifier());
    await super.tearDown();
  }

  Future<void> test_G1_for_loop_over_list_literal_dispose() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => G1();
}

class G1 extends State<W> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  @override
  Widget build(BuildContext context) =>
      Column(children: [TextField(controller: _a), TextField(controller: _b)]);
  @override
  void dispose() {
    for (final c in [_a, _b]) {
      c.dispose();
    }
    super.dispose();
  }
}
''');
  }

  Future<void> test_G2_base_class_own_helper() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => G2();
}

abstract class AutoDisposeState<T extends StatefulWidget> extends State<T> {
  final _all = <ChangeNotifier>[];
  N own<N extends ChangeNotifier>(N n) {
    _all.add(n);
    return n;
  }
  @override
  void dispose() {
    for (final n in _all) {
      n.dispose();
    }
    super.dispose();
  }
}

class G2 extends AutoDisposeState<W> {
  late final _a = own(TextEditingController());
  @override
  Widget build(BuildContext context) => TextField(controller: _a);
}
''');
  }

  Future<void> test_G3_static_of_lookups_not_owned() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => G3();
}

class G3 extends State<W> {
  late final ScrollController _primary = PrimaryScrollController.of(context);
  late final TabController _tab = DefaultTabController.of(context);
  late final ScaffoldMessengerState _messenger = ScaffoldMessenger.of(context);
  @override
  Widget build(BuildContext context) {
    print(_messenger);
    return ListView(
      controller: _primary,
      children: [TabBar(controller: _tab, tabs: const [])],
    );
  }
}
''');
  }

  Future<void> test_G10_disposed_by_tearoff_list() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => G10();
}

class G10 extends State<W> {
  final _a = TextEditingController();
  final _cleanup = <VoidCallback>[];
  @override
  void initState() {
    super.initState();
    _cleanup.add(_a.dispose);
  }
  @override
  void dispose() {
    for (final c in _cleanup) {
      c();
    }
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => TextField(controller: _a);
}
''');
  }

  Future<void> test_M3_ignore_with_and_without_plugin_prefix() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => M3();
}

class M3 extends State<W> {
  // ignore: mz_lints/dispose_notifier
  final _t = TextEditingController();
  // ignore: dispose_notifier
  final _u = TextEditingController();
  @override
  Widget build(BuildContext context) =>
      Column(children: [TextField(controller: _t), TextField(controller: _u)]);
}
''');
  }

  Future<void> test_G9_nullable_field_null_aware_cascade_dispose() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => G9();
}

class G9 extends State<W> {
  final FocusNode? _f = FocusNode();
  @override
  void dispose() {
    _f
      ?..unfocus()
      ..dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => TextField(focusNode: _f);
}
''');
  }

  Future<void> test_list_of_controllers_disposed_in_for_loop() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => _S();
}

class _S extends State<W> {
  final _all = [for (var i = 0; i < 3; i++) TextEditingController()];
  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => TextField(controller: _all[0]);
}
''');
  }
}

@reflectiveTest
class Clh36RemoveListenerFalsePositivesTest extends AnalysisRuleTest {
  @override
  String get analysisRule => RemoveListener.code.lowerCaseName;

  @override
  void setUp() {
    _addRealFlutterAndMzStubs(this);
    Registry.ruleRegistry.registerLintRule(RemoveListener());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(RemoveListener());
    await super.tearDown();
  }

  Future<void> test_G5_cached_dependency_in_didChangeDependencies() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => G5();
}

class G5 extends State<W> {
  Listenable? _dep;
  void _on() {}
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = PrimaryScrollController.of(context);
    if (next != _dep) {
      _dep?.removeListener(_on);
      _dep = next;
      next.addListener(_on);
    }
  }
  @override
  void dispose() {
    _dep?.removeListener(_on);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''');
  }

  Future<void> test_G6_owned_and_disposed_notifiers_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => G6();
}

class G6 extends State<W> with SingleTickerProviderStateMixin {
  late final AnimationController _a;
  final _t = TextEditingController();
  void _on() {}
  @override
  void initState() {
    super.initState();
    _a = AnimationController(vsync: this)..addListener(_on)..addStatusListener((_) {});
    _t.addListener(_on);
  }
  @override
  void dispose() {
    _a.dispose();
    _t.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => TextField(controller: _t);
}
''');
  }

  Future<void> test_G7_helper_with_listenable_parameter() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.c, required this.n});
  final ScrollController c;
  final ValueNotifier<int> n;
  @override
  State<W> createState() => G7();
}

class G7 extends State<W> {
  void _on() {}
  void _attach(Listenable l) => l.addListener(_on);
  @override
  void initState() {
    super.initState();
    _attach(widget.c);
    _attach(widget.n);
  }
  @override
  void dispose() {
    widget.c.removeListener(_on);
    widget.n.removeListener(_on);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''');
  }

  Future<void> test_M2_owned_field_disposed_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => M2();
}

class M2 extends State<W> {
  final _t = TextEditingController();
  void _on() {}
  @override
  void initState() { super.initState(); _t.addListener(_on); }
  @override
  void dispose() { _t.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => TextField(controller: _t);
}
''');
  }

  Future<void> test_M7_null_assert_add_and_null_aware_remove() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.c});
  final ScrollController c;
  @override
  State<W> createState() => M7();
}

class M7 extends State<W> {
  ScrollController? _s;
  void _on() {}
  @override
  void initState() { super.initState(); _s = widget.c; _s!.addListener(_on); }
  @override
  void dispose() { _s?.removeListener(_on); super.dispose(); }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''');
  }
}

@reflectiveTest
class Clh36DuplicateListenerFalsePositivesTest extends AnalysisRuleTest {
  @override
  String get analysisRule => DuplicateListener.code.lowerCaseName;

  @override
  void setUp() {
    _addRealFlutterAndMzStubs(this);
    Registry.ruleRegistry.registerLintRule(DuplicateListener());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(DuplicateListener());
    await super.tearDown();
  }

  Future<void> test_G4_didUpdateWidget_custom_param_name() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.c});
  final ScrollController c;
  @override
  State<W> createState() => G4();
}

class G4 extends State<W> {
  void _on() {}
  @override
  void initState() {
    super.initState();
    widget.c.addListener(_on);
  }
  @override
  void didUpdateWidget(W old) {
    super.didUpdateWidget(old);
    if (old.c != widget.c) {
      old.c.removeListener(_on);
      widget.c.addListener(_on);
    }
  }
  @override
  void dispose() {
    widget.c.removeListener(_on);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''');
  }

  Future<void> test_G7_helper_with_different_arguments() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.c, required this.n});
  final ScrollController c;
  final ValueNotifier<int> n;
  @override
  State<W> createState() => G7();
}

class G7 extends State<W> {
  void _on() {}
  void _attach(Listenable l) => l.addListener(_on);
  @override
  void initState() {
    super.initState();
    _attach(widget.c);
    _attach(widget.n);
  }
  @override
  void dispose() {
    widget.c.removeListener(_on);
    widget.n.removeListener(_on);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''');
  }

  Future<void> test_G11_non_state_independent_public_methods() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class G11 {
  G11(this.a);
  final ScrollController a;
  void _on() {}
  void attach() => a.addListener(_on);
  void reattach(ScrollController old) {
    old.removeListener(_on);
    a.addListener(_on);
  }
}
''');
  }
}

// ============================================================================
// CLH-37: Quick fixes must produce compilable code
// ============================================================================

@reflectiveTest
class Clh37QuickFixesTest extends AnalysisRuleTest {
  @override
  String get analysisRule => DisposeNotifier.code.lowerCaseName;

  @override
  void setUp() {
    _addRealFlutterAndMzStubs(this);
    Registry.ruleRegistry.registerLintRule(DisposeNotifier());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(DisposeNotifier());
    await super.tearDown();
  }

  Future<String?> _applyFix(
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
    if (edits.isEmpty) return null;
    return SourceEdit.applySequence(code, edits.first.edits);
  }

  Future<void> _assertCompiles(String code) async {
    testFile.writeAsStringSync(code);
    final resolved = await resolveFile(testFile.path);
    final compileErrors = resolved.diagnostics
        .where((d) => d.severity == Severity.error)
        .toList();
    expect(
      compileErrors,
      isEmpty,
      reason:
          'Fixed code must compile without errors:\n$code\n'
          'Errors: ${compileErrors.map((e) => e.message).join(', ')}',
    );
  }

  Future<void> test_F2_addDisposeCall_handles_arrow_dispose() async {
    const code = r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => F2();
}

class F2 extends State<W> {
  final _a = TextEditingController();
  @override
  void dispose() => super.dispose();
  @override
  Widget build(BuildContext context) => TextField(controller: _a);
}
''';
    final idx = code.indexOf('_a = TextEditingController()');
    final fixed = await _applyFix(
      code,
      idx,
      '_a = TextEditingController()'.length,
      (ctx) => AddDisposeCall(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('_a.dispose();'));
    expect(fixed, contains('super.dispose();'));
    await _assertCompiles(fixed!);
  }

  Future<void> test_F2_addRemoveListenerCall_handles_arrow_dispose() async {
    const code = r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.c});
  final ScrollController c;
  @override
  State<W> createState() => _F2Remove();
}

class _F2Remove extends State<W> {
  void _on() {}
  @override
  void initState() {
    super.initState();
    widget.c.addListener(_on);
  }
  @override
  void dispose() => super.dispose();
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''';
    final idx = code.indexOf('widget.c.addListener(_on)');
    final fixed = await _applyFix(
      code,
      idx,
      'widget.c.addListener(_on)'.length,
      (ctx) => AddRemoveListenerCall(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('widget.c.removeListener(_on);'));
    expect(fixed, contains('super.dispose();'));
    await _assertCompiles(fixed!);
  }

  Future<void> test_F3_addRemoveListenerCall_skips_local_variable() async {
    const code = r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => F3();
}

class F3 extends State<W> {
  void _on() {}
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ctrl = PrimaryScrollController.of(context);
    ctrl.addListener(_on);
  }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''';
    final idx = code.indexOf('ctrl.addListener(_on)');
    final fixed = await _applyFix(
      code,
      idx,
      'ctrl.addListener(_on)'.length,
      (ctx) => AddRemoveListenerCall(context: ctx),
    );
    expect(
      fixed,
      isNull,
      reason: 'Must not emit undefined local variable ctrl inside dispose()',
    );
  }

  Future<void> test_F3_useAutoDisposeListener_skips_when_undefined() async {
    const code = r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.c});
  final ScrollController c;
  @override
  State<W> createState() => F3();
}

class F3 extends State<W> {
  void _on() {}
  @override
  void initState() {
    super.initState();
    widget.c.addListener(_on);
  }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''';
    final idx = code.indexOf('widget.c.addListener(_on)');
    final fixed = await _applyFix(
      code,
      idx,
      'widget.c.addListener(_on)'.length,
      (ctx) => UseAutoDisposeListener(context: ctx),
    );
    expect(
      fixed,
      isNull,
      reason:
          'Must not offer addAutoDisposeListener when it is not defined in scope',
    );
  }

  Future<void> test_F4_addRemoveBeforeAdd_in_initState_keeps_widget() async {
    const code = r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.c});
  final ScrollController c;
  @override
  State<W> createState() => F4();
}

class F4 extends State<W> {
  void _on() {}
  @override
  void initState() {
    super.initState();
    widget.c.addListener(_on);
    widget.c.addListener(_on);
  }
  @override
  void dispose() {
    widget.c.removeListener(_on);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''';
    final idx = code.lastIndexOf('widget.c.addListener(_on)');
    final fixed = await _applyFix(
      code,
      idx,
      'widget.c.addListener(_on)'.length,
      (ctx) => AddRemoveBeforeAdd(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, isNot(contains('oldWidget.')));
    expect(fixed, contains('widget.c.removeListener(_on);'));
    await _assertCompiles(fixed!);
  }

  Future<void>
  test_F4_addRemoveBeforeAdd_in_didUpdateWidget_uses_param_name() async {
    const code = r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key, required this.c});
  final ScrollController c;
  @override
  State<W> createState() => _F4Custom();
}

class _F4Custom extends State<W> {
  void _on() {}
  @override
  void initState() {
    super.initState();
    widget.c.addListener(_on);
  }
  @override
  void didUpdateWidget(W previous) {
    super.didUpdateWidget(previous);
    widget.c.addListener(_on);
  }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''';
    final idx = code.lastIndexOf('widget.c.addListener(_on)');
    final fixed = await _applyFix(
      code,
      idx,
      'widget.c.addListener(_on)'.length,
      (ctx) => AddRemoveBeforeAdd(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('previous.c.removeListener(_on);'));
    expect(fixed, isNot(contains('oldWidget.')));
    await _assertCompiles(fixed!);
  }

  Future<void> test_F5_addDisposeMethod_nullable_field_uses_null_aware() async {
    const code = r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => F5();
}

class F5 extends State<W> {
  final FocusNode? _f = FocusNode();
  @override
  Widget build(BuildContext context) => TextField(focusNode: _f);
}
''';
    final idx = code.indexOf('_f = FocusNode()');
    final fixed = await _applyFix(
      code,
      idx,
      '_f = FocusNode()'.length,
      (ctx) => AddDisposeMethod(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('_f?.dispose();'));
    await _assertCompiles(fixed!);
  }

  Future<void> test_F5_addDisposeCall_nullable_field_uses_null_aware() async {
    const code = r'''
import 'package:flutter/material.dart';

class W extends StatefulWidget {
  const W({super.key});
  @override
  State<W> createState() => F5();
}

class F5 extends State<W> {
  final FocusNode? _f = FocusNode();
  @override
  void dispose() {
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => TextField(focusNode: _f);
}
''';
    final idx = code.indexOf('_f = FocusNode()');
    final fixed = await _applyFix(
      code,
      idx,
      '_f = FocusNode()'.length,
      (ctx) => AddDisposeCall(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('_f?.dispose();'));
    await _assertCompiles(fixed!);
  }

  Future<void> test_addListenFalse_on_CVController_of_compiles() async {
    const code = r'''
import 'package:flutter/material.dart';
import 'package:collection_view/collection_view.dart';

class MyWidget extends StatefulWidget {
  const MyWidget({super.key});
  @override
  State<MyWidget> createState() => _MyWidgetState();
}

class _MyWidgetState extends State<MyWidget> {
  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: () {
        CVController.of<int>(context).refresh();
      },
      child: const Text('Go'),
    );
  }
}
''';
    final idx = code.indexOf('of<int>');
    final fixed = await _applyFix(
      code,
      idx,
      'of'.length,
      (ctx) => AddListenFalse(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('CVController.of<int>(context, listen: false)'));
    await _assertCompiles(fixed!);
  }
}

// ============================================================================
// API-15 / CLH-38: controller_listen_in_callback
// ============================================================================

@reflectiveTest
class Api15Clh38ControllerListenTest extends AnalysisRuleTest {
  @override
  String get analysisRule => ControllerListenInCallback.code.lowerCaseName;

  @override
  void setUp() {
    _addRealFlutterAndMzStubs(this);
    Registry.ruleRegistry.registerLintRule(ControllerListenInCallback());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(ControllerListenInCallback());
    await super.tearDown();
  }

  Future<void>
  test_CLH38_ctl_dart_listening_lookups_no_false_positives() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

abstract class Controller extends ChangeNotifier {
  static T ofType<T extends Controller>(BuildContext c, {bool listen = true}) =>
      throw '';
}

class My extends Controller {
  int v = 0;
}

class A extends StatefulWidget {
  const A({super.key});
  @override
  State<A> createState() => _A();
}

class _A extends State<A> {
  late My m;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    m = Controller.ofType<My>(context);
  }
  My get _my => Controller.ofType<My>(context);
  Color _color(BuildContext context) =>
      Controller.ofType<My>(context).v > 0 ? Colors.red : Colors.blue;
  static My of(BuildContext context) => Controller.ofType<My>(context);
  @override
  Widget build(BuildContext context) {
    final label =
        [1, 2].map((i) => Controller.ofType<My>(context).v + i).toList();
    return ColoredBox(
      color: _color(context),
      child: Text('$label ${_my.v} ${of(context).v}'),
    );
  }
}
''');
  }

  Future<void>
  test_API15_current_of_and_maybeOf_apis_flagged_in_callbacks() async {
    await assertDiagnostics(
      r'''
import 'package:flutter/material.dart';
import 'package:mz_core/mz_core.dart';
import 'package:collection_view/collection_view.dart';

class MyCtrl extends Controller {}

class MyWidget extends StatefulWidget {
  const MyWidget({super.key});
  @override
  State<MyWidget> createState() => _MyWidgetState();
}

class _MyWidgetState extends State<MyWidget> {
  @override
  void initState() {
    super.initState();
    CVController.of<int>(context);
  }

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: () {
        CVController.maybeOf<int>(context);
        CollectionView.of<int>(context);
        CollectionView.maybeOf<int>(context);
        ControllerProvider.of<MyCtrl>(context);
        CVDefaultController.of<int>(context);
        CVScope.of<int>(context);
      },
      child: const Text('Go'),
    );
  }
}
''',
      [
        lint(430, 2),
        lint(574, 7),
        lint(620, 2),
        lint(661, 7),
        lint(711, 2),
        lint(760, 2),
        lint(794, 2),
      ],
    );
  }

  Future<void> test_API15_current_of_without_listen_param_not_flagged() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';

class MyWidget extends StatefulWidget {
  const MyWidget({super.key});
  @override
  State<MyWidget> createState() => _MyWidgetState();
}

class _MyWidgetState extends State<MyWidget> {
  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: () {
        Theme.of(context);
        PrimaryScrollController.of(context);
      },
      child: const Text('Go'),
    );
  }
}
''');
  }

  Future<void> test_API15_current_of_with_listen_false_no_lint() async {
    await assertNoDiagnostics(r'''
import 'package:flutter/material.dart';
import 'package:collection_view/collection_view.dart';

class MyWidget extends StatefulWidget {
  const MyWidget({super.key});
  @override
  State<MyWidget> createState() => _MyWidgetState();
}

class _MyWidgetState extends State<MyWidget> {
  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: () {
        CVController.of<int>(context, listen: false);
        CollectionView.maybeOf<int>(context, listen: false);
      },
      child: const Text('Go'),
    );
  }
}
''');
  }
}
