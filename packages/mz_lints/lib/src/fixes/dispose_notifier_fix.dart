/// @docImport 'package:mz_lints/src/rules/dispose_notifier.dart';
library;

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

import 'package:mz_lints/src/utils/class_walk.dart';

/// Builds the disposal code lines for [variable] with the given [indent].
List<String> _buildDisposeLines(VariableDeclaration variable, String indent) {
  final fieldName = variable.name.lexeme;
  final type = _resolveFieldType(variable);
  final isNullable = _isNullableField(variable, type);

  if (type is InterfaceType) {
    if (type.isDartCoreIterable || type.isDartCoreList || type.isDartCoreSet) {
      final iterable = isNullable ? '$fieldName ?? const []' : fieldName;
      return [
        '${indent}for (final item in $iterable) {',
        '$indent  item.dispose();',
        '$indent}',
      ];
    }
    if (type.isDartCoreMap) {
      final values = isNullable
          ? '$fieldName?.values ?? const []'
          : '$fieldName.values';
      return [
        '${indent}for (final item in $values) {',
        '$indent  item.dispose();',
        '$indent}',
      ];
    }
  }

  final access = isNullable ? '?.' : '.';
  return ['$indent$fieldName${access}dispose();'];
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

    final hasDispose = classBody.members.any(
      (m) => m is MethodDeclaration && m.name.lexeme == 'dispose',
    );
    if (hasDispose) return; // Use AddDisposeCall instead

    final lastMember = classBody.members.lastOrNull;
    if (lastMember == null) return;

    final disposeLines = _buildDisposeLines(node, '    ');

    await builder.addDartFileEdit(file, (builder) {
      builder.addInsertion(lastMember.end, (builder) {
        builder.writeln();
        builder.writeln();
        builder.writeln('  @override');
        builder.writeln('  void dispose() {');
        disposeLines.forEach(builder.writeln);
        builder.writeln('    super.dispose();');
        builder.write('  }');
      });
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

    MethodDeclaration? disposeMethod;
    for (final member in classBody.members) {
      if (member is MethodDeclaration && member.name.lexeme == 'dispose') {
        disposeMethod = member;
        break;
      }
    }
    if (disposeMethod == null) return; // Use AddDisposeMethod instead

    final body = disposeMethod.body;
    final disposeOffset = disposeMethod.offset;

    if (body is ExpressionFunctionBody) {
      final methodIndent = _getLineIndent(disposeOffset);
      final stmtIndent = '$methodIndent  ';
      final disposeLines = _buildDisposeLines(node, stmtIndent);
      final expr = body.expression;
      final isSuperDispose =
          expr is MethodInvocation &&
          expr.methodName.name == 'dispose' &&
          expr.target is SuperExpression;

      final buffer = StringBuffer('{\n');
      if (isSuperDispose) {
        disposeLines.forEach(buffer.writeln);
        buffer.writeln('${stmtIndent}super.dispose();');
      } else {
        buffer.writeln('$stmtIndent${expr.toSource()};');
        disposeLines.forEach(buffer.writeln);
      }
      buffer.write('$methodIndent}');

      await builder.addDartFileEdit(file, (builder) {
        builder.addSimpleReplacement(
          SourceRange(body.offset, body.length),
          buffer.toString(),
        );
      });
      return;
    }

    if (body is! BlockFunctionBody) return;

    final block = body.block;

    // Find super.dispose() call to insert before it.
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
        final disposeLines = _buildDisposeLines(node, indent);
        builder.addInsertion(superDisposeStatement.offset, (builder) {
          for (var i = 0; i < disposeLines.length; i++) {
            if (i == 0) {
              builder.write(disposeLines[i].substring(indent.length));
            } else {
              builder.write(disposeLines[i]);
            }
            builder.writeln();
          }
          builder.write(indent);
        });
      } else if (block.statements.isNotEmpty) {
        final lastStatement = block.statements.last;
        final lineStart = _getLineStart(lastStatement.offset);
        final indent = unitResult.content.substring(
          lineStart,
          lastStatement.offset,
        );
        final disposeLines = _buildDisposeLines(node, indent);
        builder.addInsertion(lastStatement.end, (builder) {
          for (final line in disposeLines) {
            builder.writeln();
            builder.write(line);
          }
        });
      } else {
        final methodIndent = _getLineIndent(disposeOffset);
        final stmtIndent = '$methodIndent  ';
        final disposeLines = _buildDisposeLines(node, stmtIndent);
        final joined = disposeLines.join('\n');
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
            '\n$joined\n$methodIndent',
          );
        } else {
          final closeLineStart = _getLineStart(block.rightBracket.offset);
          builder.addInsertion(closeLineStart, (builder) {
            builder.writeln(joined);
          });
        }
      }
    });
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
