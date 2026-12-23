import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/src/lint/registry.dart';
import 'package:analyzer_plugin/protocol/protocol_common.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:mz_lints/src/fixes/duplicate_listener_fix.dart';
import 'package:mz_lints/src/rules/duplicate_listener.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(RemoveDuplicateListenerTest);
    defineReflectiveTests(AddRemoveBeforeAddTest);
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
  void didUpdateWidget(covariant T oldWidget) {}
  void dispose() {}
  Widget build(Object context);
}
class SizedBox extends Widget { const SizedBox(); }
''')
    ..addFile('lib/src/change_notifier.dart', r'''
mixin class ChangeNotifier {
  void addListener(void Function() listener) {}
  void removeListener(void Function() listener) {}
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
class RemoveDuplicateListenerTest extends AnalysisRuleTest {
  @override
  String get analysisRule => DuplicateListener.code.lowerCaseName;

  @override
  void setUp() {
    _addStubs(this);
    Registry.ruleRegistry.registerLintRule(DuplicateListener());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(DuplicateListener());
    await super.tearDown();
  }

  Future<void> test_removes_duplicate_statement_cleanly() async {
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
    widget.c.addListener(_on);
  }
  @override
  Widget build(Object context) => const SizedBox();
}
''';
    final idx = code.lastIndexOf('widget.c.addListener(_on)');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      'widget.c.addListener(_on)'.length,
      (ctx) => RemoveDuplicateListener(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(
      'widget.c.addListener(_on)'.allMatches(fixed!).length,
      equals(1),
    );
    await _assertCompiles(this, fixed);
  }
}

@reflectiveTest
class AddRemoveBeforeAddTest extends AnalysisRuleTest {
  @override
  String get analysisRule => DuplicateListener.code.lowerCaseName;

  @override
  void setUp() {
    _addStubs(this);
    Registry.ruleRegistry.registerLintRule(DuplicateListener());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(DuplicateListener());
    await super.tearDown();
  }

  Future<void> test_initState_keeps_widget_target() async {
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
    widget.c.addListener(_on);
  }
  @override
  Widget build(Object context) => const SizedBox();
}
''';
    final idx = code.lastIndexOf('widget.c.addListener(_on)');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      'widget.c.addListener(_on)'.length,
      (ctx) => AddRemoveBeforeAdd(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('widget.c.removeListener(_on);'));
    expect(fixed, isNot(contains('oldWidget.')));
    await _assertCompiles(this, fixed!);
  }

  Future<void> test_didUpdateWidget_uses_actual_param_name() async {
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
  void didUpdateWidget(W old) {
    super.didUpdateWidget(old);
    widget.c.addListener(_on);
  }
  @override
  Widget build(Object context) => const SizedBox();
}
''';
    final idx = code.lastIndexOf('widget.c.addListener(_on)');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      'widget.c.addListener(_on)'.length,
      (ctx) => AddRemoveBeforeAdd(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('old.c.removeListener(_on);'));
    await _assertCompiles(this, fixed!);
  }
}
