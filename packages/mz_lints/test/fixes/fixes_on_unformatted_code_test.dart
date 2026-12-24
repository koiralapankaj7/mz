// The method names say what a fix is applied to, as the reflective tests need.
// ignore_for_file: non_constant_identifier_names

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/src/lint/registry.dart';
import 'package:analyzer_plugin/protocol/protocol_common.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:mz_lints/src/fixes/dispose_notifier_fix.dart';
import 'package:mz_lints/src/fixes/duplicate_listener_fix.dart';
import 'package:mz_lints/src/fixes/remove_listener_fix.dart';
import 'package:mz_lints/src/rules/dispose_notifier.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import '../support/state_class.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(FixesOnUnformattedCodeTest);
  });
}

/// Applies the fixes to code the formatter has not been over.
@reflectiveTest
class FixesOnUnformattedCodeTest extends StateClassTest {
  @override
  String get analysisRule => DisposeNotifier.code.lowerCaseName;

  @override
  void setUp() {
    Registry.ruleRegistry.registerLintRule(DisposeNotifier());
    super.setUp();
  }

  @override
  Future<void> tearDown() async {
    Registry.ruleRegistry.unregisterLintRule(DisposeNotifier());
    await super.tearDown();
  }

  /// Applies [fix] to what stands between `[!` and `!]` and expects [fixed],
  /// or no edit at all without it.
  Future<void> _expectFixed(
    ResolvedCorrectionProducer Function({
      required CorrectionProducerContext context,
    })
    fix,
    String marked,
    String? fixed,
  ) async {
    String fileOf(String members) =>
        '''
import 'package:flutter/widgets.dart';
void addAutoDisposeListener(Listenable on, VoidCallback listener) {}
class W extends StatefulWidget {
  const W(this.many);
  final List<ScrollController> many;
}
class S extends State<W> {
$members
  bool isOn = true;
  void _f() {}
}
''';
    final offset = fileOf(marked).indexOf('[!');
    final length = fileOf(marked).indexOf('!]') - offset - 2;
    final code = fileOf(marked).replaceAll(RegExp(r'\[!|!\]'), '');
    final (result, errors) = await _resolve(code);
    expect(errors, isEmpty, reason: 'before the fix');
    final library = await result.session.getResolvedLibraryByElement(
      result.libraryElement,
    );
    final builder = ChangeBuilder(session: result.session);
    await fix(
      context: CorrectionProducerContext.createResolved(
        libraryResult: library as ResolvedLibraryResult,
        unitResult: result,
        selectionOffset: offset,
        selectionLength: length,
      ),
    ).compute(builder);
    final edits = builder.sourceChange.edits;
    if (fixed == null) {
      expect(edits, isEmpty);
      return;
    }
    final after = SourceEdit.applySequence(code, edits.single.edits);
    expect(after, fileOf(fixed));
    expect((await _resolve(after)).$2, isEmpty, reason: 'after the fix');
  }

  Future<(ResolvedUnitResult, List<String>)> _resolve(String code) async {
    testFile.writeAsStringSync(code);
    final result = await resolveFile(testFile.path);
    return (
      result,
      [
        for (final diagnostic in result.diagnostics)
          if (diagnostic.severity == Severity.error) diagnostic.message,
      ],
    );
  }

  Future<void> test_removes_before_an_add_on_the_line_of_its_method() =>
      _expectFixed(
        AddRemoveBeforeAdd.new,
        '''
  final _c = ScrollController();
  void go() { _f(); [!_c.addListener(_f)!]; }''',
        '''
  final _c = ScrollController();
  void go() { _f(); _c.removeListener(_f); _c.addListener(_f); }''',
      );

  Future<void> test_removes_before_an_add_that_is_a_branch_of_its_own() =>
      _expectFixed(
        AddRemoveBeforeAdd.new,
        '''
  final _c = ScrollController();
  void go() {
    if (isOn) [!_c.addListener(_f)!];
  }''',
        '''
  final _c = ScrollController();
  void go() {
    if (isOn) { _c.removeListener(_f); _c.addListener(_f); }
  }''',
      );

  Future<void> test_leaves_an_add_in_the_arrow_of_a_closure() => _expectFixed(
    AddRemoveBeforeAdd.new,
    '''
  void go() {
    widget.many.forEach((c) => [!c.addListener(_f)!]);
  }''',
    null,
  );

  Future<void> test_a_duplicate_that_is_a_branch_leaves_an_empty_one() =>
      _expectFixed(
        RemoveDuplicateListener.new,
        '''
  final _c = ScrollController();
  void go() {
    if (isOn) [!_c.addListener(_f)!];
    _f();
  }''',
        '''
  final _c = ScrollController();
  void go() {
    if (isOn) {}
    _f();
  }''',
      );

  Future<void> test_a_duplicate_in_a_closure_leaves_the_statement_around_it() =>
      _expectFixed(
        RemoveDuplicateListener.new,
        '''
  void go() {
    widget.many.forEach((c) => [!c.addListener(_f)!]);
  }''',
        null,
      );

  Future<void> test_a_duplicate_section_leaves_the_assignment_around_it() =>
      _expectFixed(
        RemoveDuplicateListener.new,
        '''
  ScrollController? _c;
  void go() {
    _c = widget.many.first..[!addListener(_f)!];
  }''',
        '''
  ScrollController? _c;
  void go() {
    _c = widget.many.first;
  }''',
      );

  Future<void> test_auto_dispose_leaves_the_statement_around_a_closure() =>
      _expectFixed(
        UseAutoDisposeListener.new,
        '''
  void go() {
    widget.many.forEach((c) => [!c.addListener(_f)!]);
  }''',
        null,
      );

  Future<void> test_removes_in_a_dispose_on_one_line() => _expectFixed(
    AddRemoveListenerCall.new,
    '''
  final _c = ScrollController();
  void initState() { super.initState(); [!_c.addListener(_f)!]; }
  void dispose() { _f(); super.dispose(); }''',
    '''
  final _c = ScrollController();
  void initState() { super.initState(); _c.addListener(_f); }
  void dispose() { _f(); _c.removeListener(_f); super.dispose(); }''',
  );

  Future<void> test_removes_in_a_dispose_on_one_line_without_super() =>
      _expectFixed(
        AddRemoveListenerCall.new,
        '''
  final _c = ScrollController();
  void go() => [!_c.addListener(_f)!];
  void dispose() { _f(); }''',
        '''
  final _c = ScrollController();
  void go() => _c.addListener(_f);
  void dispose() { _f(); _c.removeListener(_f); }''',
      );

  Future<void> test_keeps_the_comment_of_an_empty_dispose() => _expectFixed(
    AddRemoveListenerCall.new,
    '''
  final _c = ScrollController();
  void go() => [!_c.addListener(_f)!];
  void dispose() { /* why */ }''',
    '''
  final _c = ScrollController();
  void go() => _c.addListener(_f);
  void dispose() { /* why */ _c.removeListener(_f); }''',
  );

  Future<void> test_keeps_a_dispose_with_an_arrow_async() => _expectFixed(
    AddRemoveListenerCall.new,
    '''
  final _c = ScrollController();
  void go() => [!_c.addListener(_f)!];
  void dispose() async => await null;''',
    '''
  final _c = ScrollController();
  void go() => _c.addListener(_f);
  void dispose() async {
    await null;
    _c.removeListener(_f);
  }''',
  );

  Future<void> test_removes_before_the_return_that_ends_a_dispose() =>
      _expectFixed(
        AddRemoveListenerCall.new,
        '''
  final _c = ScrollController();
  void go() => [!_c.addListener(_f)!];
  void dispose() {
    _f();
    return;
  }''',
        '''
  final _c = ScrollController();
  void go() => _c.addListener(_f);
  void dispose() {
    _f();
    _c.removeListener(_f);
    return;
  }''',
      );

  Future<void> test_removes_before_the_throw_that_ends_a_dispose() =>
      _expectFixed(
        AddRemoveListenerCall.new,
        '''
  final _c = ScrollController();
  void go() => [!_c.addListener(_f)!];
  void dispose() { _f(); throw ''; }''',
        '''
  final _c = ScrollController();
  void go() => _c.addListener(_f);
  void dispose() { _f(); _c.removeListener(_f); throw ''; }''',
      );

  Future<void> test_a_dispose_with_an_arrow_still_returns_its_value() =>
      _expectFixed(
        AddRemoveListenerCall.new,
        '''
  final _c = ScrollController();
  void go() => [!_c.addListener(_f)!];
  Future<void> dispose() => Future.value();''',
        '''
  final _c = ScrollController();
  void go() => _c.addListener(_f);
  Future<void> dispose() {
    _c.removeListener(_f);
    return Future.value();
  }''',
      );

  Future<void> test_a_dispose_with_an_arrow_async_still_waits() => _expectFixed(
    AddRemoveListenerCall.new,
    '''
  final _c = ScrollController();
  void go() => [!_c.addListener(_f)!];
  Future<void> dispose() async => Future.value();''',
    '''
  final _c = ScrollController();
  void go() => _c.addListener(_f);
  Future<void> dispose() async {
    _c.removeListener(_f);
    return Future.value();
  }''',
  );

  Future<void> test_auto_dispose_leaves_a_target_that_can_be_null() =>
      _expectFixed(
        UseAutoDisposeListener.new,
        '''
  ScrollController? _c;
  void go() {
    [!_c?.addListener(_f)!];
  }''',
        null,
      );

  Future<void> test_auto_dispose_takes_a_target_that_can_be_null() =>
      _expectFixed(
        UseAutoDisposeListener.new,
        '''
  ScrollController? _c;
  void addAutoDisposeListener(Listenable? on, [VoidCallback? listener]) {}
  void go() {
    [!_c?.addListener(_f)!];
  }''',
        '''
  ScrollController? _c;
  void addAutoDisposeListener(Listenable? on, [VoidCallback? listener]) {}
  void go() {
    addAutoDisposeListener(_c, _f);
  }''',
      );

  Future<void> test_auto_dispose_keeps_the_null_assertion_of_a_target() =>
      _expectFixed(
        UseAutoDisposeListener.new,
        '''
  ScrollController? _c;
  void go() {
    [!_c!.addListener(_f)!];
  }''',
        '''
  ScrollController? _c;
  void go() {
    addAutoDisposeListener(_c!, _f);
  }''',
      );

  Future<void> test_disposes_in_a_dispose_on_one_line() => _expectFixed(
    AddDisposeCall.new,
    '''
  final [!_c = ScrollController()!];
  void dispose() { _f(); super.dispose(); }''',
    '''
  final _c = ScrollController();
  void dispose() { _f(); _c.dispose(); super.dispose(); }''',
  );

  Future<void> test_disposes_every_element_in_a_dispose_on_one_line() =>
      _expectFixed(
        AddDisposeCall.new,
        '''
  final [!_c = [ScrollController()]!];
  void dispose() { _f(); }''',
        '''
  final _c = [ScrollController()];
  void dispose() { _f(); for (final item in _c) { item.dispose(); } }''',
      );
}
