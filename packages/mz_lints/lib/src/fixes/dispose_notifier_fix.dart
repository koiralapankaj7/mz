/// @docImport 'package:mz_lints/src/rules/dispose_notifier.dart';
library;

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

import 'package:mz_lints/src/utils/class_walk.dart';
import 'package:mz_lints/src/utils/statement_edits.dart';

/// The lines that dispose what [variable] holds.
List<String> _disposeLines(VariableDeclaration variable) {
  final fieldName = variable.name.lexeme;
  final type = _resolveFieldType(variable);
  final isNullable = _isNullableField(variable, type);

  if (type is InterfaceType) {
    if (type.isDartCoreIterable || type.isDartCoreList || type.isDartCoreSet) {
      final iterable = isNullable ? '$fieldName ?? const []' : fieldName;
      return [
        'for (final item in $iterable) {',
        '  item.dispose();',
        '}',
      ];
    }
    if (type.isDartCoreMap) {
      final values = isNullable
          ? '$fieldName?.values ?? const []'
          : '$fieldName.values';
      return [
        'for (final item in $values) {',
        '  item.dispose();',
        '}',
      ];
    }
  }

  final access = isNullable ? '?.' : '.';
  return ['$fieldName${access}dispose();'];
}

/// Whether [variable] can hold what somebody else gave the class and may still
/// use, which `dispose()` must leave alone.
bool _canBeGiven(VariableDeclaration variable, BlockClassBody classBody) =>
    ClassWalk.of(classBody).canBeGiven(variable.name.lexeme);

DartType? _resolveFieldType(VariableDeclaration variable) {
  final element = variable.declaredFragment?.element;
  if (element is VariableElement) return element.type;
  return variable.initializer?.staticType;
}

bool _isNullableField(VariableDeclaration variable, DartType? type) {
  if (type != null) {
    return type.nullabilitySuffix == NullabilitySuffix.question;
  }
  final parent = variable.parent;
  if (parent is VariableDeclarationList && parent.type != null) {
    return parent.type!.question != null;
  }
  return false;
}

/// A quick fix producer that adds a `dispose()` method disposing a
/// `ChangeNotifier` or controller field.
///
/// Triggered by [DisposeNotifier] when a used disposable field belongs
/// to a `State` class that does not yet declare a `dispose()` method.
///
/// Before fix:
///
/// ```dart
/// class _MyState extends State<MyWidget> {
///   final _controller = TextEditingController();
///
///   @override
///   Widget build(BuildContext context) => TextField(controller: _controller);
/// }
/// ```
///
/// After fix:
///
/// ```dart
/// class _MyState extends State<MyWidget> {
///   final _controller = TextEditingController();
///
///   @override
///   Widget build(BuildContext context) => TextField(controller: _controller);
///
///   @override
///   void dispose() {
///     _controller.dispose();
///     super.dispose();
///   }
/// }
/// ```
///
/// See also:
///
/// * [DisposeNotifier], which reports the diagnostic fixed by this producer.
/// * [AddDisposeCall], which inserts into an existing `dispose()` method.
class AddDisposeMethod extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'mz_lints.fix.addDisposeMethod',
    50,
    'Add dispose() method',
  );

  /// Creates an [AddDisposeMethod] fix producer.
  AddDisposeMethod({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = this.node;
    if (node is! VariableDeclaration) return;

    final classBody =
        node.thisOrAncestorOfType<ClassDeclaration>()?.body ??
        node.thisOrAncestorOfType<MixinDeclaration>()?.body;
    if (classBody is! BlockClassBody || _canBeGiven(node, classBody)) return;

    if (disposeOf(classBody) != null) return; // Use AddDisposeCall instead

    await builder.addDartFileEdit(file, (builder) {
      builder.addDispose(classBody, _disposeLines(node));
    });
  }
}

/// A quick fix producer that inserts a `.dispose()` call into an existing
/// `dispose()` method.
///
/// Triggered by [DisposeNotifier] when a used disposable field is not
/// disposed inside a `State` class that already defines `dispose()`.
/// Supports block-body and arrow-body (`void dispose() => super.dispose();`)
/// methods, as well as nullable (`_f?.dispose();`) and collection fields.
///
/// Before fix:
///
/// ```dart
/// @override
/// void dispose() {
///   super.dispose();
/// }
/// ```
///
/// After fix:
///
/// ```dart
/// @override
/// void dispose() {
///   _controller.dispose();
///   super.dispose();
/// }
/// ```
///
/// See also:
///
/// * [DisposeNotifier], which reports the diagnostic fixed by this producer.
/// * [AddDisposeMethod], which generates a new `dispose()` method when none
///   exists.
class AddDisposeCall extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'mz_lints.fix.addDisposeCall',
    51,
    "Add '{0}.dispose()' to dispose method",
  );

  static const _multiFixKind = FixKind(
    'mz_lints.fix.addDisposeCall.multi',
    51,
    'Add all missing dispose() calls in file',
  );

  String? _fieldName;

  /// Creates an [AddDisposeCall] fix producer.
  AddDisposeCall({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _fixKind;

  @override
  FixKind get multiFixKind => _multiFixKind;

  @override
  List<String> get fixArguments => [_fieldName ?? ''];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = this.node;
    if (node is! VariableDeclaration) return;

    _fieldName = node.name.lexeme;

    final classBody =
        node.thisOrAncestorOfType<ClassDeclaration>()?.body ??
        node.thisOrAncestorOfType<MixinDeclaration>()?.body;
    if (classBody is! BlockClassBody || _canBeGiven(node, classBody)) return;

    final dispose = disposeOf(classBody);
    if (dispose == null) return; // Use AddDisposeMethod instead

    await builder.addDartFileEdit(file, (builder) {
      builder.addToDispose(dispose, _disposeLines(node), unitResult.content);
    });
  }
}
