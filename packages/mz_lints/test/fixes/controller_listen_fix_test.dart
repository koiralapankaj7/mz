import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/src/lint/registry.dart';
import 'package:analyzer_plugin/protocol/protocol_common.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:mz_lints/src/fixes/controller_listen_fix.dart';
import 'package:mz_lints/src/rules/controller_listen_in_callback.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AddListenFalseTest);
  });
}

@reflectiveTest
class AddListenFalseTest extends AnalysisRuleTest {
  @override
  String get analysisRule => ControllerListenInCallback.code.lowerCaseName;

  @override
  void setUp() {
    Registry.ruleRegistry.registerLintRule(ControllerListenInCallback());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(ControllerListenInCallback());
    await super.tearDown();
  }

  Future<String?> _applyFix(String code, int offset, int length) async {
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
    final producer = AddListenFalse(context: context);
    final builder = ChangeBuilder(session: result.session);
    await producer.compute(builder);
    final edits = builder.sourceChange.edits;
    if (edits.isEmpty) return null;
    return SourceEdit.applySequence(code, edits.first.edits);
  }

  Future<void> _assertCompiles(String code) async {
    testFile.writeAsStringSync(code);
    final resolved = await resolveFile(testFile.path);
    final errors = resolved.diagnostics
        .where((d) => d.severity == Severity.error)
        .toList();
    expect(
      errors,
      isEmpty,
      reason:
          'Expected no compile errors, got: ${errors.map((e) => e.message)}',
    );
  }

  Future<void> test_adds_listen_false_to_of_lookup() async {
    const code = r'''
class ControllerProvider {
  static T of<T>(Object context, {bool listen = true}) => throw '';
}

class MyWidget {
  void _onButtonPressed(Object context) {
    final ctrl = ControllerProvider.of<ControllerProvider>(context);
    print(ctrl);
  }
}
''';
    final idx = code.indexOf('of<ControllerProvider>');
    final fixed = await _applyFix(code, idx, 'of'.length);
    expect(fixed, isNotNull);
    expect(
      fixed,
      contains(
        'ControllerProvider.of<ControllerProvider>(context, listen: false)',
      ),
    );
    await _assertCompiles(fixed!);
  }

  Future<void> test_adds_listen_false_to_maybeOfType() async {
    const code = r'''
class Controller {
  static T? maybeOfType<T>(Object context, {bool listen = true}) => null;
}

class MyWidget {
  void _onTap(Object context) {
    final ctrl = Controller.maybeOfType<Controller>(context);
    print(ctrl);
  }
}
''';
    final idx = code.indexOf('maybeOfType<Controller>');
    final fixed = await _applyFix(code, idx, 'maybeOfType'.length);
    expect(fixed, isNotNull);
    expect(
      fixed,
      contains('Controller.maybeOfType<Controller>(context, listen: false)'),
    );
    await _assertCompiles(fixed!);
  }

  Future<void> test_replaces_listen_true_with_false() async {
    const code = r'''
class Controller {
  static T ofType<T>(Object context, {bool listen = true}) => throw '';
}

class MyWidget {
  void _onSubmit(Object context) {
    final ctrl = Controller.ofType<Controller>(context, listen: true);
    print(ctrl);
  }
}
''';
    final idx = code.indexOf('ofType<Controller>');
    final fixed = await _applyFix(code, idx, 'ofType'.length);
    expect(fixed, isNotNull);
    expect(
      fixed,
      contains('Controller.ofType<Controller>(context, listen: false)'),
    );
    expect(fixed, isNot(contains('listen: true')));
    await _assertCompiles(fixed!);
  }
}
