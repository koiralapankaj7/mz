import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/src/lint/registry.dart';
import 'package:analyzer_plugin/protocol/protocol_common.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:mz_lints/src/fixes/remove_listener_fix.dart';
import 'package:mz_lints/src/rules/remove_listener.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AddRemoveListenerCallTest);
    defineReflectiveTests(UseAutoDisposeListenerTest);
  });
}

void _addStubs(AnalysisRuleTest test) {
  test.newPackage('flutter')
    ..addFile('lib/widgets.dart', "export 'src/framework.dart';\n")
    ..addFile('lib/foundation.dart', "export 'src/change_notifier.dart';\n")
    ..addFile('lib/src/framework.dart', r'''
abstract class Widget { const Widget(); }
abstract class StatefulWidget extends Widget { const StatefulWidget(); }
abstract class State<T extends StatefulWidget> {
  T get widget => throw UnimplementedError();
  void initState() {}
  void didChangeDependencies() {}
  void dispose() {}
  Widget build(Object context);
}
class SizedBox extends Widget { const SizedBox(); }
''')
    ..addFile('lib/src/change_notifier.dart', r'''
abstract class Listenable {
  void addListener(void Function() listener);
  void removeListener(void Function() listener);
}
mixin class ChangeNotifier implements Listenable {
  @override void addListener(void Function() listener) {}
  @override void removeListener(void Function() listener) {}
  void dispose() {}
}
class ScrollController extends ChangeNotifier {}
''');
}

Future<String?> _applyFix(
  AnalysisRuleTest test,
  String code,
  int offset,
  int length,
  ResolvedCorrectionProducer Function(CorrectionProducerContext) createFix,
) async {
  test.testFile.writeAsStringSync(code);
  final result = await test.resolveFile(test.testFile.path);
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

Future<void> _assertCompiles(AnalysisRuleTest test, String code) async {
  test.testFile.writeAsStringSync(code);
  final resolved = await test.resolveFile(test.testFile.path);
  final errors = resolved.diagnostics
      .where((d) => d.severity == Severity.error)
      .toList();
  expect(
    errors,
    isEmpty,
    reason: 'Expected no compile errors, got: ${errors.map((e) => e.message)}',
  );
}

@reflectiveTest
class AddRemoveListenerCallTest extends AnalysisRuleTest {
  @override
  String get analysisRule => RemoveListener.code.lowerCaseName;

  @override
  void setUp() {
    _addStubs(this);
    Registry.ruleRegistry.registerLintRule(RemoveListener());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(RemoveListener());
    await super.tearDown();
  }

  Future<void> test_adds_dispose_method_for_widget_target() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class W extends StatefulWidget {
  final c = ScrollController();
}
class _S extends State<W> {
  void _on() {}
  @override
  void initState() {
    super.initState();
    widget.c.addListener(_on);
  }
  @override
  Widget build(Object context) => const SizedBox();
}
''';
    final idx = code.indexOf('widget.c.addListener(_on)');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      'widget.c.addListener(_on)'.length,
      (ctx) => AddRemoveListenerCall(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('widget.c.removeListener(_on);'));
    await _assertCompiles(this, fixed!);
  }

  Future<void> test_handles_nullable_field_with_bang_assertion() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class W extends StatefulWidget {
  final c = ScrollController();
}
class _S extends State<W> {
  ScrollController? _s;
  void _on() {}
  @override
  void initState() {
    super.initState();
    _s = widget.c;
    _s!.addListener(_on);
  }
  @override
  void dispose() => super.dispose();
  @override
  Widget build(Object context) => const SizedBox();
}
''';
    final idx = code.indexOf('_s!.addListener(_on)');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      '_s!.addListener(_on)'.length,
      (ctx) => AddRemoveListenerCall(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('_s?.removeListener(_on);'));
    await _assertCompiles(this, fixed!);
  }

  Future<void> test_skips_local_variable_and_closure() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class W extends StatefulWidget {
  final c = ScrollController();
}
class _S extends State<W> {
  void _on() {}
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ctrl = widget.c;
    ctrl.addListener(_on);
    widget.c.addListener(() {});
  }
  @override
  Widget build(Object context) => const SizedBox();
}
''';
    final localIdx = code.indexOf('ctrl.addListener(_on)');
    final localFix = await _applyFix(
      this,
      code,
      localIdx,
      'ctrl.addListener(_on)'.length,
      (ctx) => AddRemoveListenerCall(context: ctx),
    );
    expect(localFix, isNull);

    final closureIdx = code.indexOf('widget.c.addListener(() {})');
    final closureFix = await _applyFix(
      this,
      code,
      closureIdx,
      'widget.c.addListener(() {})'.length,
      (ctx) => AddRemoveListenerCall(context: ctx),
    );
    expect(closureFix, isNull);
  }
}

@reflectiveTest
class UseAutoDisposeListenerTest extends AnalysisRuleTest {
  @override
  String get analysisRule => RemoveListener.code.lowerCaseName;

  @override
  void setUp() {
    _addStubs(this);
    Registry.ruleRegistry.registerLintRule(RemoveListener());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(RemoveListener());
    await super.tearDown();
  }

  Future<void> test_not_offered_when_helper_is_undefined() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class W extends StatefulWidget {
  final c = ScrollController();
}
class _S extends State<W> {
  void _on() {}
  @override
  void initState() {
    super.initState();
    widget.c.addListener(_on);
  }
  @override
  Widget build(Object context) => const SizedBox();
}
''';
    final idx = code.indexOf('widget.c.addListener(_on)');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      'widget.c.addListener(_on)'.length,
      (ctx) => UseAutoDisposeListener(context: ctx),
    );
    expect(fixed, isNull);
  }

  Future<void>
  test_offered_and_compiles_when_helper_is_defined_in_mixin() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

mixin AutoDisposeMixin<T extends StatefulWidget> on State<T> {
  void addAutoDisposeListener(Listenable l, void Function() fn) {}
}

class W extends StatefulWidget {
  final c = ScrollController();
}
class _S extends State<W> with AutoDisposeMixin<W> {
  void _on() {}
  @override
  void initState() {
    super.initState();
    widget.c.addListener(_on);
  }
  @override
  Widget build(Object context) => const SizedBox();
}
''';
    final idx = code.indexOf('widget.c.addListener(_on)');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      'widget.c.addListener(_on)'.length,
      (ctx) => UseAutoDisposeListener(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('addAutoDisposeListener(widget.c, _on);'));
    await _assertCompiles(this, fixed!);
  }
}
