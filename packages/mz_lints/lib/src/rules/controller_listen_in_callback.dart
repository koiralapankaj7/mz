/// @docImport 'package:mz_lints/src/fixes/controller_listen_fix.dart';
library;

import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

import 'package:mz_lints/src/utils/ignore_info.dart';

/// A lint rule that warns when `Controller.ofType` or `Controller.maybeOfType`
/// is called inside a callback without `listen: false`.
///
/// Accessing a controller from event callbacks (`onPressed`, `onTap`,
/// `onChanged`, and similar non-widget-returning functions) without
/// `listen: false` registers unnecessary inherited-widget rebuild dependencies.
///
/// **BAD:**
/// ```dart
/// ElevatedButton(
///   onPressed: () {
///     final ctrl = Controller.ofType<MyController>(context); // LINT
///     ctrl.submit();
///   },
///   child: const Text('Submit'),
/// )
/// ```
///
/// **GOOD:**
/// ```dart
/// ElevatedButton(
///   onPressed: () {
///     final ctrl = Controller.ofType<MyController>(context, listen: false);
///     ctrl.submit();
///   },
///   child: const Text('Submit'),
/// )
/// ```
///
/// See also:
///
/// * [AddListenFalse], which adds `listen: false` to resolve this diagnostic.
class ControllerListenInCallback extends AnalysisRule {
  /// The diagnostic code reported by this rule.
  static const LintCode code = LintCode(
    'controller_listen_in_callback',
    "Use 'listen: false' when accessing Controller from a callback.",
    correctionMessage:
        "Add 'listen: false' to avoid unnecessary widget rebuilds.",
    severity: DiagnosticSeverity.WARNING,
  );

  /// Creates a [ControllerListenInCallback] analysis rule.
  ControllerListenInCallback()
    : super(
        name: 'controller_listen_in_callback',
        description:
            'Controller.ofType and Controller.maybeOfType should use '
            'listen: false when called from callbacks to avoid unnecessary '
            'widget rebuilds.',
      );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _Visitor(this);
    registry.addMethodInvocation(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  final AnalysisRule rule;

  _Visitor(this.rule);

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Check if this is a call to Controller.ofType or Controller.maybeOfType
    final methodName = node.methodName.name;
    if (methodName != 'ofType' && methodName != 'maybeOfType') return;

    // Check if the target is 'Controller' (unprefixed or prefixed import).
    final target = node.target;
    final isControllerTarget =
        (target is SimpleIdentifier &&
            target.name == 'Controller' &&
            target.element is! LocalVariableElement &&
            target.element is! FormalParameterElement) ||
        (target is PrefixedIdentifier &&
            target.identifier.name == 'Controller');
    if (!isControllerTarget) return;

    // Check if listen: false is already set
    if (_hasListenFalse(node)) return;

    // Check if we're inside a non-Widget-returning function (i.e., a callback)
    if (!_isInsideCallback(node)) return;

    // Check ignore comments before reporting
    final unit = node.root as CompilationUnit;
    final ignoreInfo = IgnoreInfo.fromUnit(unit);
    final ruleName = ControllerListenInCallback.code.lowerCaseName;

    if (ignoreInfo.isIgnoredForFile(ruleName)) return;
    if (ignoreInfo.isIgnoredAtNode(ruleName, node.methodName, unit)) return;

    // Report the lint
    rule.reportAtNode(node.methodName);
  }

  // Returns true if the method call has a `listen: false` argument.
  bool _hasListenFalse(MethodInvocation node) {
    for (final arg in node.argumentList.arguments) {
      if (arg is NamedExpression &&
          arg.name.label.name == 'listen' &&
          arg.expression is BooleanLiteral) {
        final boolLiteral = arg.expression as BooleanLiteral;
        if (!boolLiteral.value) {
          return true; // listen: false is set
        }
      }
    }
    return false;
  }

  // Returns true if node is inside a callback context.
  //
  // A function is considered a callback if it does not return a Widget (or
  // Widget subclass, collection, or record containing a Widget): build methods
  // and widget builders return widgets, whereas callbacks (onPressed, onTap,
  // etc.) return void or other non-widget types.
  bool _isInsideCallback(AstNode node) {
    AstNode? current = node.parent;

    while (current != null) {
      if (current is FunctionExpression) {
        final parent = current.parent;
        if (parent is FunctionDeclaration) {
          current = parent;
          continue;
        }
        final returnType = _getFunctionExpressionReturnType(current);
        return !_isWidgetDartType(returnType);
      }

      if (current is MethodDeclaration) {
        final returnDartType =
            current.returnType?.type ??
            current.declaredFragment?.element.returnType;
        if (_isWidgetDartType(returnDartType) ||
            _isWidgetTypeAnnotation(current.returnType)) {
          return false;
        }
        return true;
      }

      if (current is FunctionDeclaration) {
        final returnDartType =
            current.returnType?.type ??
            current.declaredFragment?.element.returnType;
        if (_isWidgetDartType(returnDartType) ||
            _isWidgetTypeAnnotation(current.returnType)) {
          return false;
        }
        return true;
      }

      current = current.parent;
    }

    return false;
  }

  DartType? _getFunctionExpressionReturnType(FunctionExpression expr) {
    final staticType = expr.staticType;
    if (staticType is FunctionType) {
      return staticType.returnType;
    }
    return expr.declaredFragment?.element.returnType;
  }

  bool _isWidgetDartType(DartType? type) {
    if (type == null) return false;
    if (type is RecordType) {
      for (final field in type.positionalFields) {
        if (_isWidgetDartType(field.type)) return true;
      }
      for (final field in type.namedFields) {
        if (_isWidgetDartType(field.type)) return true;
      }
      return false;
    }
    if (type is InterfaceType) {
      if (_extendsWidget(type.element)) return true;
      if (type.isDartCoreIterable ||
          type.isDartCoreList ||
          type.isDartCoreSet) {
        for (final arg in type.typeArguments) {
          if (_isWidgetDartType(arg)) return true;
        }
      }
    }
    return false;
  }

  bool _extendsWidget(InterfaceElement element, [Set<InterfaceElement>? seen]) {
    if (element.name == 'Widget') return true;
    final visited = seen ?? <InterfaceElement>{};
    if (!visited.add(element)) return false;
    final supertype = element.supertype;
    if (supertype != null && _extendsWidget(supertype.element, visited)) {
      return true;
    }
    for (final iface in element.interfaces) {
      if (_extendsWidget(iface.element, visited)) return true;
    }
    for (final mixin in element.mixins) {
      if (_extendsWidget(mixin.element, visited)) return true;
    }
    return false;
  }

  // Fallback check on AST type annotations when static types are unresolved.
  bool _isWidgetTypeAnnotation(TypeAnnotation? type) {
    if (type == null) return false;
    if (type is RecordTypeAnnotation) {
      for (final field in type.positionalFields) {
        if (_isWidgetTypeAnnotation(field.type)) return true;
      }
      final named = type.namedFields;
      if (named != null) {
        for (final field in named.fields) {
          if (_isWidgetTypeAnnotation(field.type)) return true;
        }
      }
      return false;
    }
    if (type is NamedType) {
      if (type.name.lexeme == 'Widget') return true;
      final typeArgs = type.typeArguments;
      if (typeArgs != null) {
        for (final arg in typeArgs.arguments) {
          if (_isWidgetTypeAnnotation(arg)) return true;
        }
      }
    }
    return false;
  }
}
