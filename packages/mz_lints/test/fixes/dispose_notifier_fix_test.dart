import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/src/lint/registry.dart';
import 'package:analyzer_plugin/protocol/protocol_common.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:mz_lints/src/fixes/dispose_notifier_fix.dart';
import 'package:mz_lints/src/rules/dispose_notifier.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AddDisposeMethodTest);
    defineReflectiveTests(AddDisposeCallTest);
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
  T get widget => throw '';
  void initState() {}
  void dispose() {}
  Widget build(Object context);
}
class SizedBox extends Widget { const SizedBox(); }
''')
    ..addFile('lib/src/change_notifier.dart', r'''
mixin class ChangeNotifier {
  void dispose() {}
}
class TextEditingController extends ChangeNotifier {
  String text = '';
}
class FocusNode extends ChangeNotifier {}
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
class AddDisposeMethodTest extends AnalysisRuleTest {
  @override
  String get analysisRule => DisposeNotifier.code.lowerCaseName;

  @override
  void setUp() {
    _addStubs(this);
    Registry.ruleRegistry.registerLintRule(DisposeNotifier());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(DisposeNotifier());
    await super.tearDown();
  }

  Future<void> test_adds_dispose_method_for_non_nullable_field() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class W extends StatefulWidget {}
class _S extends State<W> {
  final _c = TextEditingController();
  @override
  Widget build(Object context) {
    print(_c.text);
    return const SizedBox();
  }
}
''';
    final idx = code.indexOf('_c = TextEditingController()');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      '_c = TextEditingController()'.length,
      (ctx) => AddDisposeMethod(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('void dispose() {'));
    expect(fixed, contains('_c.dispose();'));
    expect(fixed, contains('super.dispose();'));
    await _assertCompiles(this, fixed!);
  }

  Future<void> test_adds_null_aware_dispose_for_nullable_field() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class W extends StatefulWidget {}
class _S extends State<W> {
  final FocusNode? _f = FocusNode();
  @override
  Widget build(Object context) {
    print(_f);
    return const SizedBox();
  }
}
''';
    final idx = code.indexOf('_f = FocusNode()');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      '_f = FocusNode()'.length,
      (ctx) => AddDisposeMethod(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('_f?.dispose();'));
    await _assertCompiles(this, fixed!);
  }

  Future<void> test_adds_loop_dispose_for_list_of_controllers() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class W extends StatefulWidget {}
class _S extends State<W> {
  final _all = [TextEditingController()];
  @override
  Widget build(Object context) {
    print(_all);
    return const SizedBox();
  }
}
''';
    final idx = code.indexOf('_all = [TextEditingController()]');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      '_all = [TextEditingController()]'.length,
      (ctx) => AddDisposeMethod(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('for (final item in _all)'));
    expect(fixed, contains('item.dispose();'));
    await _assertCompiles(this, fixed!);
  }

  Future<void> test_skips_when_dispose_already_exists() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class W extends StatefulWidget {}
class _S extends State<W> {
  final _c = TextEditingController();
  @override
  void dispose() { super.dispose(); }
  @override
  Widget build(Object context) => const SizedBox();
}
''';
    final idx = code.indexOf('_c = TextEditingController()');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      '_c = TextEditingController()'.length,
      (ctx) => AddDisposeMethod(context: ctx),
    );
    expect(fixed, isNull);
  }

  Future<void> test_leaves_a_field_alone_that_can_hold_a_given_object() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class W extends StatefulWidget {
  const W(this.focus);
  final FocusNode? focus;
}
class _S extends State<W> {
  late final _node = widget.focus ?? FocusNode();
  @override
  Widget build(Object context) {
    _node.toString();
    return const SizedBox();
  }
}
''';
    const field = '_node = widget.focus ?? FocusNode()';
    final fixed = await _applyFix(
      this,
      code,
      code.indexOf(field),
      field.length,
      (ctx) => AddDisposeMethod(context: ctx),
    );
    expect(fixed, isNull);
  }
}

@reflectiveTest
class AddDisposeCallTest extends AnalysisRuleTest {
  @override
  String get analysisRule => DisposeNotifier.code.lowerCaseName;

  @override
  void setUp() {
    _addStubs(this);
    Registry.ruleRegistry.registerLintRule(DisposeNotifier());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(DisposeNotifier());
    await super.tearDown();
  }

  Future<void> test_inserts_before_super_dispose() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class W extends StatefulWidget {}
class _S extends State<W> {
  final _c = TextEditingController();
  @override
  void dispose() {
    super.dispose();
  }
  @override
  Widget build(Object context) {
    print(_c.text);
    return const SizedBox();
  }
}
''';
    final idx = code.indexOf('_c = TextEditingController()');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      '_c = TextEditingController()'.length,
      (ctx) => AddDisposeCall(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('_c.dispose();\n    super.dispose();'));
    await _assertCompiles(this, fixed!);
  }

  Future<void> test_converts_arrow_super_dispose_to_block() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class W extends StatefulWidget {}
class _S extends State<W> {
  final FocusNode? _f = FocusNode();
  @override
  void dispose() => super.dispose();
  @override
  Widget build(Object context) {
    print(_f);
    return const SizedBox();
  }
}
''';
    final idx = code.indexOf('_f = FocusNode()');
    final fixed = await _applyFix(
      this,
      code,
      idx,
      '_f = FocusNode()'.length,
      (ctx) => AddDisposeCall(context: ctx),
    );
    expect(fixed, isNotNull);
    expect(fixed, contains('_f?.dispose();'));
    expect(fixed, contains('super.dispose();'));
    await _assertCompiles(this, fixed!);
  }

  Future<void> test_leaves_a_field_alone_that_can_hold_a_given_object() async {
    const code = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

class W extends StatefulWidget {
  const W(this.focus);
  final FocusNode? focus;
}
class _S extends State<W> {
  late final _node = widget.focus ?? FocusNode();
  @override
  void dispose() {
    super.dispose();
  }
  @override
  Widget build(Object context) {
    _node.toString();
    return const SizedBox();
  }
}
''';
    const field = '_node = widget.focus ?? FocusNode()';
    final fixed = await _applyFix(
      this,
      code,
      code.indexOf(field),
      field.length,
      (ctx) => AddDisposeCall(context: ctx),
    );
    expect(fixed, isNull);
  }
}
