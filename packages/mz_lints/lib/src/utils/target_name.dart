import 'package:analyzer/dart/ast/ast.dart';

/// Returns [target] without the parentheses and null assertions around it.
Expression? unwrapTarget(Expression? target) => switch (target) {
  ParenthesizedExpression(:final expression) => unwrapTarget(expression),
  PostfixExpression(:final operand, :final operator)
      when operator.lexeme == '!' =>
    unwrapTarget(operand),
  _ => target,
};

/// Returns the dotted source of a receiver such as `widget.controller`.
///
/// Parentheses and null assertions are left out. A property of something that
/// has no such name, like the result of a call, is named by itself. Returns
/// `null` for any other expression.
String? getTargetName(Expression? target) {
  switch (unwrapTarget(target)) {
    case ThisExpression():
      return 'this';
    case SimpleIdentifier(:final name):
      return name;
    case PrefixedIdentifier(:final prefix, :final identifier):
      return '${prefix.name}.${identifier.name}';
    case PropertyAccess(:final target, :final propertyName):
      final owner = getTargetName(target);
      return owner == null ? propertyName.name : '$owner.${propertyName.name}';
    default:
      return null;
  }
}
