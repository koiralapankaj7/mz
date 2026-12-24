/// @docImport 'package:mz_lints/src/rules/remove_listener.dart';
library;

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

import 'package:mz_lints/src/utils/statement_edits.dart';
import 'package:mz_lints/src/utils/target_name.dart';

bool _isAccessibleInDispose(Expression? expr) {
  final unwrapped = unwrapTarget(expr);
  if (unwrapped == null) return false;
  if (unwrapped is ThisExpression) return true;
  if (unwrapped is SimpleIdentifier) {
    final element = unwrapped.element;
    if (element is LocalVariableElement || element is FormalParameterElement) {
      return false;
    }
    return true;
  }
  if (unwrapped is PrefixedIdentifier) {
    return _isAccessibleInDispose(unwrapped.prefix);
  }
  if (unwrapped is PropertyAccess) {
    return _isAccessibleInDispose(unwrapped.target);
  }
  return false;
}

bool _isNullableTarget(Expression? target) {
  final unwrapped = unwrapTarget(target);
  final type = unwrapped?.staticType;
  return type != null && type.nullabilitySuffix == NullabilitySuffix.question;
}

/// A quick fix producer that adds a matching `removeListener` or
/// `removeStatusListener` call to `dispose()`.
///
/// Triggered by [RemoveListener] when an `addListener` or `addStatusListener`
/// call is detected without a matching removal in `dispose()`. Only offered
/// when both the receiver and callback remain in scope inside `dispose()`.
///
/// Before fix:
///
/// ```dart
/// @override
/// void initState() {
///   super.initState();
///   _controller.addListener(_onChanged);
/// }
///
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
/// void initState() {
///   super.initState();
///   _controller.addListener(_onChanged);
/// }
///
/// @override
/// void dispose() {
///   _controller.removeListener(_onChanged);
///   super.dispose();
/// }
/// ```
///
/// See also:
///
/// * [RemoveListener], which reports the diagnostic fixed by this producer.
/// * [UseAutoDisposeListener], which replaces manual registration with
///   `addAutoDisposeListener` when defined in scope.
class AddRemoveListenerCall extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'mz_lints.fix.addRemoveListenerCall',
    50,
    "Add 'removeListener' call to dispose()",
  );

  static const _multiFixKind = FixKind(
    'mz_lints.fix.addRemoveListenerCall.multi',
    50,
    "Add all missing 'removeListener' calls in file",
  );

  /// Creates an [AddRemoveListenerCall] fix producer.
  AddRemoveListenerCall({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _fixKind;

  @override
  FixKind get multiFixKind => _multiFixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = this.node;
    if (node is! MethodInvocation) return;

    final methodName = node.methodName.name;
    if (methodName != 'addListener' && methodName != 'addStatusListener') {
      return;
    }

    final target = node.realTarget;
    final args = node.argumentList.arguments;
    if (args.isEmpty) return;

    final callback = args.first.argumentExpression;
    // Inline closures and local/parameter callbacks cannot be removed in dispose().
    if (callback is FunctionExpression || !_isAccessibleInDispose(callback)) {
      return;
    }

    String? callbackName;
    if (callback is SimpleIdentifier) {
      callbackName = callback.name;
    } else if (callback is PrefixedIdentifier) {
      callbackName = '${callback.prefix.name}.${callback.identifier.name}';
    } else if (callback is PropertyAccess) {
      callbackName = getTargetName(callback);
    }
    if (callbackName == null) return;

    // Only offer when the receiver is actually in scope inside dispose().
    if (!_isAccessibleInDispose(target)) return;

    final targetStr = getTargetName(target);
    if (targetStr == null) return;

    final access = _isNullableTarget(target) ? '?.' : '.';
    final removeMethod = methodName == 'addStatusListener'
        ? 'removeStatusListener'
        : 'removeListener';
    final removeStmt = '$targetStr$access$removeMethod($callbackName);';

    final classBody =
        node.thisOrAncestorOfType<ClassDeclaration>()?.body ??
        node.thisOrAncestorOfType<MixinDeclaration>()?.body;
    if (classBody is! BlockClassBody) return;

    final dispose = disposeOf(classBody);
    await builder.addDartFileEdit(file, (builder) {
      if (dispose == null) {
        builder.addDispose(classBody, [removeStmt]);
      } else {
        builder.addToDispose(dispose, [removeStmt], unitResult.content);
      }
    });
  }
}

/// A quick fix producer that replaces `addListener` with
/// `addAutoDisposeListener`.
///
/// Only offered when `addAutoDisposeListener` is actually defined on the
/// enclosing class/mixins or in the enclosing library's scope so that applying
/// the fix always produces compilable code.
///
/// Before fix:
///
/// ```dart
/// _controller.addListener(_onChanged);
/// ```
///
/// After fix:
///
/// ```dart
/// addAutoDisposeListener(_controller, _onChanged);
/// ```
///
/// See also:
///
/// * [RemoveListener], which reports the diagnostic fixed by this producer.
/// * [AddRemoveListenerCall], which adds a manual `removeListener` call in
///   `dispose()`.
class UseAutoDisposeListener extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'mz_lints.fix.useAutoDisposeListener',
    49,
    "Use 'addAutoDisposeListener' instead",
  );

  static const _multiFixKind = FixKind(
    'mz_lints.fix.useAutoDisposeListener.multi',
    49,
    "Use 'addAutoDisposeListener' everywhere in file",
  );

  /// Creates a [UseAutoDisposeListener] fix producer.
  UseAutoDisposeListener({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _fixKind;

  @override
  FixKind get multiFixKind => _multiFixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final node = this.node;
    if (node is! MethodInvocation) return;

    final methodName = node.methodName.name;
    if (methodName != 'addListener') return;

    // Only offer when `addAutoDisposeListener` resolves in scope.
    final helper = _autoDisposeListenerOf(node);
    if (helper == null) return;

    // Skip multi-section cascades so we don't replace unrelated chained calls.
    if (node.isCascaded &&
        node.parent is CascadeExpression &&
        (node.parent! as CascadeExpression).cascadeSections.length > 1) {
      return;
    }

    final target = node.realTarget;
    final args = node.argumentList.arguments;
    if (args.isEmpty) return;

    final callback = args.first.argumentExpression;
    final name = getTargetName(target);
    if (name == null) return;
    final mustExist =
        _isNullableTarget(target) &&
        helper.formalParameters.firstOrNull?.type.nullabilitySuffix !=
            NullabilitySuffix.question;
    if (mustExist && node.isNullAware) return;
    final targetStr = mustExist ? '$name!' : name;

    final callbackSource = callback.toSource();
    final statement = statementOf(node);
    if (statement == null) return;

    await builder.addDartFileEdit(file, (builder) {
      builder.addReplacement(SourceRange(statement.offset, statement.length), (
        builder,
      ) {
        builder.write('addAutoDisposeListener($targetStr, $callbackSource);');
      });
    });
  }

  ExecutableElement? _autoDisposeListenerOf(AstNode node) {
    const name = 'addAutoDisposeListener';
    final library = unitResult.libraryElement;
    final enclosingElement =
        node
            .thisOrAncestorOfType<ClassDeclaration>()
            ?.declaredFragment
            ?.element ??
        node
            .thisOrAncestorOfType<MixinDeclaration>()
            ?.declaredFragment
            ?.element;

    final declared =
        enclosingElement?.lookUpMethod(name: name, library: library) ??
        library.topLevelFunctions.where((f) => f.name == name).firstOrNull;
    if (declared != null) return declared;

    for (final fragment in library.fragments) {
      for (final imp in fragment.libraryImports) {
        final imported = imp.importedLibrary?.exportNamespace.get2(name);
        if (imported is ExecutableElement) return imported;
      }
    }

    return null;
  }
}
