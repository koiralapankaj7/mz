/// @docImport 'package:mz_lints/src/rules/remove_listener.dart';
library;

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

Expression? _unwrapExpression(Expression? expr) {
  var current = expr;
  while (true) {
    if (current is ParenthesizedExpression) {
      current = current.expression;
    } else if (current is PostfixExpression && current.operator.lexeme == '!') {
      current = current.operand;
    } else {
      break;
    }
  }
  return current;
}

/// Returns whether [expr] only references identifiers that remain in scope
/// inside the class's `dispose()` method (i.e. not local variables or
/// formal parameters of another method).
bool _isAccessibleInDispose(Expression? expr) {
  final unwrapped = _unwrapExpression(expr);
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

String? _buildTargetString(Expression? target) {
  final unwrapped = _unwrapExpression(target);
  if (unwrapped == null) return null;
  if (unwrapped is ThisExpression) return 'this';
  if (unwrapped is SimpleIdentifier) return unwrapped.name;
  if (unwrapped is PrefixedIdentifier) {
    return '${unwrapped.prefix.name}.${unwrapped.identifier.name}';
  }
  if (unwrapped is PropertyAccess) {
    final prefix = _buildTargetString(unwrapped.target);
    if (prefix == null) return null;
    return '$prefix.${unwrapped.propertyName.name}';
  }
  return null;
}

bool _isNullableTarget(Expression? target) {
  final unwrapped = _unwrapExpression(target);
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

    final callback = args.first;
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
      callbackName = _buildTargetString(callback);
    }
    if (callbackName == null) return;

    // Only offer when the receiver is actually in scope inside dispose().
    if (!_isAccessibleInDispose(target)) return;

    final targetStr = _buildTargetString(target);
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

    MethodDeclaration? disposeMethod;
    for (final member in classBody.members) {
      if (member is MethodDeclaration && member.name.lexeme == 'dispose') {
        disposeMethod = member;
        break;
      }
    }

    if (disposeMethod == null) {
      final lastMember = classBody.members.lastOrNull;
      if (lastMember == null) return;

      await builder.addDartFileEdit(file, (builder) {
        builder.addInsertion(lastMember.end, (builder) {
          builder.writeln();
          builder.writeln();
          builder.writeln('  @override');
          builder.writeln('  void dispose() {');
          builder.writeln('    $removeStmt');
          builder.writeln('    super.dispose();');
          builder.write('  }');
        });
      });
    } else {
      final body = disposeMethod.body;
      final disposeOffset = disposeMethod.offset;

      if (body is ExpressionFunctionBody) {
        final methodIndent = _getLineIndent(disposeOffset);
        final stmtIndent = '$methodIndent  ';
        final expr = body.expression;
        final isSuperDispose =
            expr is MethodInvocation &&
            expr.methodName.name == 'dispose' &&
            expr.target is SuperExpression;

        final replacement = isSuperDispose
            ? '{\n$stmtIndent$removeStmt\n${stmtIndent}super.dispose();\n$methodIndent}'
            : '{\n$stmtIndent${expr.toSource()};\n$stmtIndent$removeStmt\n$methodIndent}';

        await builder.addDartFileEdit(file, (builder) {
          builder.addSimpleReplacement(
            SourceRange(body.offset, body.length),
            replacement,
          );
        });
        return;
      }

      if (body is! BlockFunctionBody) return;

      final block = body.block;

      ExpressionStatement? superDisposeStatement;
      for (final statement in block.statements) {
        if (statement is ExpressionStatement) {
          final expr = statement.expression;
          if (expr is MethodInvocation &&
              expr.methodName.name == 'dispose' &&
              expr.target is SuperExpression) {
            superDisposeStatement = statement;
            break;
          }
        }
      }

      await builder.addDartFileEdit(file, (builder) {
        if (superDisposeStatement != null) {
          final lineStart = _getLineStart(superDisposeStatement.offset);
          final indent = unitResult.content.substring(
            lineStart,
            superDisposeStatement.offset,
          );
          builder.addInsertion(superDisposeStatement.offset, (builder) {
            builder.write(removeStmt);
            builder.writeln();
            builder.write(indent);
          });
        } else if (block.statements.isNotEmpty) {
          final lastStatement = block.statements.last;
          final lineStart = _getLineStart(lastStatement.offset);
          final indent = unitResult.content.substring(
            lineStart,
            lastStatement.offset,
          );
          builder.addInsertion(lastStatement.end, (builder) {
            builder.writeln();
            builder.write('$indent$removeStmt');
          });
        } else {
          final methodIndent = _getLineIndent(disposeOffset);
          final stmtIndent = '$methodIndent  ';
          final content = unitResult.content;
          final between = content.substring(
            block.leftBracket.end,
            block.rightBracket.offset,
          );
          if (!between.contains('\n')) {
            builder.addSimpleReplacement(
              SourceRange(
                block.leftBracket.end,
                block.rightBracket.offset - block.leftBracket.end,
              ),
              '\n$stmtIndent$removeStmt\n$methodIndent',
            );
          } else {
            final closeLineStart = _getLineStart(block.rightBracket.offset);
            builder.addInsertion(closeLineStart, (builder) {
              builder.write('$stmtIndent$removeStmt');
              builder.writeln();
            });
          }
        }
      });
    }
  }

  String _getLineIndent(int offset) {
    final content = unitResult.content;
    final lineStart = _getLineStart(offset);
    var end = lineStart;
    while (end < content.length &&
        (content[end] == ' ' || content[end] == '\t')) {
      end++;
    }
    return content.substring(lineStart, end);
  }

  int _getLineStart(int offset) {
    final content = unitResult.content;
    var lineStart = offset;
    while (lineStart > 0 && content[lineStart - 1] != '\n') {
      lineStart--;
    }
    return lineStart;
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
    if (!_hasAddAutoDisposeListener(node)) return;

    // Skip multi-section cascades so we don't replace unrelated chained calls.
    if (node.isCascaded &&
        node.parent is CascadeExpression &&
        (node.parent! as CascadeExpression).cascadeSections.length > 1) {
      return;
    }

    final target = node.realTarget;
    final args = node.argumentList.arguments;
    if (args.isEmpty) return;

    final callback = args.first;
    final targetStr = _buildTargetString(target);
    if (targetStr == null) return;

    final callbackSource = callback.toSource();
    final statement = node.thisOrAncestorOfType<ExpressionStatement>();
    if (statement == null) return;

    await builder.addDartFileEdit(file, (builder) {
      builder.addReplacement(SourceRange(statement.offset, statement.length), (
        builder,
      ) {
        builder.write('addAutoDisposeListener($targetStr, $callbackSource);');
      });
    });
  }

  bool _hasAddAutoDisposeListener(AstNode node) {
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

    if (enclosingElement != null) {
      if (enclosingElement.lookUpMethod(
            name: 'addAutoDisposeListener',
            library: library,
          ) !=
          null) {
        return true;
      }
    }

    if (library.topLevelFunctions.any(
      (f) => f.name == 'addAutoDisposeListener',
    )) {
      return true;
    }

    for (final fragment in library.fragments) {
      for (final imp in fragment.libraryImports) {
        final importedLib = imp.importedLibrary;
        if (importedLib != null &&
            importedLib.exportNamespace.get2('addAutoDisposeListener') !=
                null) {
          return true;
        }
      }
    }

    return false;
  }
}
