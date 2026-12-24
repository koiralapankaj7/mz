import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_dart.dart';

/// The statement [call] is part of, null when that is the arrow of a function.
ExpressionStatement? statementOf(MethodInvocation call) {
  final parent = call.thisOrAncestorMatching(
    (node) => node is ExpressionStatement || node is FunctionBody,
  );
  return parent is ExpressionStatement ? parent : null;
}

/// Writes statements into the code of a file, given as lines that are indented
/// relative to each other.
///
/// A statement that starts its line gets lines beside it, any other one is
/// joined on the line it is on.
extension StatementEdits on DartFileEditBuilder {
  /// Writes [lines] before [statement].
  void addBefore(Statement statement, List<String> lines, String content) {
    final isListed =
        statement.parent is Block || statement.parent is SwitchMember;
    if (!isListed) {
      // The only statement of a branch, which needs braces to hold more.
      addSimpleInsertion(statement.offset, '{ ${_onOneLine(lines)} ');
      addSimpleInsertion(statement.end, ' }');
      return;
    }
    final indent = _indentBefore(statement.offset, content);
    addSimpleInsertion(
      statement.offset,
      indent == null
          ? '${_onOneLine(lines)} '
          : '${lines.join('\n$indent')}\n$indent',
    );
  }

  /// Writes [lines] into [dispose], before it calls `super` or returns.
  void addToDispose(
    MethodDeclaration dispose,
    List<String> lines,
    String content,
  ) {
    final methodIndent = RegExp(
      '[ \t]*',
    ).matchAsPrefix(content, _lineStart(dispose.offset, content))![0]!;
    final indent = '$methodIndent  ';
    final body = dispose.body;
    if (body is ExpressionFunctionBody) {
      final expression = body.expression;
      final source = '${expression.toSource()};';
      final all = dispose.declaredFragment?.element.returnType is! VoidType
          ? [...lines, 'return $source']
          : _isSuperDispose(expression)
          ? [...lines, source]
          : [source, ...lines];
      final start = body.functionDefinition.offset;
      addSimpleReplacement(
        SourceRange(start, body.end - start),
        '{\n$indent${all.join('\n$indent')}\n$methodIndent}',
      );
      return;
    }
    if (body is! BlockFunctionBody) return;

    final block = body.block;
    for (final statement in block.statements) {
      final isEnd = switch (statement) {
        ReturnStatement() => true,
        ExpressionStatement(:final expression) =>
          expression is ThrowExpression || _isSuperDispose(expression),
        _ => false,
      };
      if (isEnd) {
        addBefore(statement, lines, content);
        return;
      }
    }
    if (block.statements.lastOrNull case final last?) {
      final indent = _indentBefore(last.offset, content);
      addSimpleInsertion(
        last.end,
        indent == null
            ? ' ${_onOneLine(lines)}'
            : '\n$indent${lines.join('\n$indent')}',
      );
      return;
    }
    final inside = SourceRange(
      block.leftBracket.end,
      block.rightBracket.offset - block.leftBracket.end,
    );
    final written = '$indent${lines.join('\n$indent')}\n';
    if (content.substring(inside.offset, inside.end).trim().isEmpty) {
      addSimpleReplacement(inside, '\n$written$methodIndent');
    } else if (_indentBefore(inside.end, content) != null) {
      addSimpleInsertion(_lineStart(inside.end, content), written);
    } else {
      addSimpleInsertion(inside.end, '${_onOneLine(lines)} ');
    }
  }

  /// Writes a `dispose()` with [lines] at the end of [body].
  void addDispose(BlockClassBody body, List<String> lines) =>
      addSimpleInsertion(body.members.last.end, '''


  @override
  void dispose() {
    ${lines.join('\n    ')}
    super.dispose();
  }''');
}

/// The `dispose()` of the class with [body], if it declares one.
MethodDeclaration? disposeOf(BlockClassBody body) => body.members
    .whereType<MethodDeclaration>()
    .where((method) => method.name.lexeme == 'dispose')
    .firstOrNull;

bool _isSuperDispose(Expression expression) =>
    expression is MethodInvocation &&
    expression.methodName.name == 'dispose' &&
    expression.target is SuperExpression;

String _onOneLine(List<String> lines) =>
    lines.map((line) => line.trim()).join(' ');

int _lineStart(int offset, String content) =>
    offset == 0 ? 0 : content.lastIndexOf('\n', offset - 1) + 1;

/// The whitespace before [offset], null when other code is on that line.
String? _indentBefore(int offset, String content) {
  final before = content.substring(_lineStart(offset, content), offset);
  return before.trim().isEmpty ? before : null;
}
