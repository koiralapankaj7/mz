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

/// A lint rule that warns when inherited-widget controller lookups accepting
/// `bool listen` (such as `ControllerProvider.of`, `CVController.of`,
/// `CollectionView.of`, `CVDefaultController.of`, `CVScope.of`, or
/// `Controller.ofType` / `maybeOf*` variants) are called inside callbacks
/// without `listen: false`.
///
/// Accessing a controller from event callbacks (`onPressed`, `onTap`,
/// `onChanged`), `initState`, `dispose`, or async handlers without
/// `listen: false` registers unnecessary inherited-widget rebuild dependencies
/// or throws in Flutter. Lookups in `build`, `didChangeDependencies`, getters,
/// build helpers, and synchronous collection transforms like `.map(...)` inside
/// `build` are intentionally allowed because they require reactive rebuilds.
///
/// **BAD:**
/// ```dart
/// ElevatedButton(
///   onPressed: () {
///     final ctrl = ControllerProvider.of<MyController>(context); // LINT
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
///     final ctrl = ControllerProvider.of<MyController>(context, listen: false);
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
            'Inherited controller lookups with a listen parameter should use '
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

  static const _syncCollectionMethods = <String>{
    'map',
    'where',
    'expand',
    'fold',
    'reduce',
    'any',
    'every',
    'firstWhere',
    'lastWhere',
    'singleWhere',
    'indexWhere',
    'lastIndexWhere',
    'forEach',
    'sort',
    'retainWhere',
    'removeWhere',
    'skipWhile',
    'takeWhile',
    'putIfAbsent',
    'update',
    'generate',
    'fromIterable',
  };

  static final _eventParamPattern = RegExp(
    r'^(on[A-Z]|callback|listener|handler|action|validator)',
  );

  _Visitor(this.rule);

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final methodName = node.methodName.name;
    final isOfMethod = methodName == 'of' || methodName == 'maybeOf';
    final isOfTypeMethod =
        methodName == 'ofType' || methodName == 'maybeOfType';
    if (!isOfMethod && !isOfTypeMethod) return;

    if (!_isSupportedLookupCall(node, isOfTypeMethod: isOfTypeMethod)) return;

    // Check if listen: false is already set.
    if (_hasListenFalse(node)) return;

    // Only flag calls inside actual callbacks / non-listening lifecycle hooks.
    if (!_isInsideCallback(node)) return;

    // Check ignore comments before reporting.
    final unit = node.root as CompilationUnit;
    final ignoreInfo = IgnoreInfo.fromUnit(unit);
    final ruleName = ControllerListenInCallback.code.lowerCaseName;

    if (ignoreInfo.isIgnoredForFile(ruleName)) return;
    if (ignoreInfo.isIgnoredAtNode(ruleName, node.methodName, unit)) return;

    rule.reportAtNode(node.methodName);
  }

  bool _isSupportedLookupCall(
    MethodInvocation node, {
    required bool isOfTypeMethod,
  }) {
    final target = node.target;
    String? className;
    if (target is SimpleIdentifier && target.element is InterfaceElement) {
      className = target.name;
    } else if (target is PrefixedIdentifier &&
        target.identifier.element is InterfaceElement) {
      className = target.identifier.name;
    } else {
      return false;
    }

    // Preserve legacy restriction for `ofType` / `maybeOfType` to
    // Controller / Provider / Scope lookup types.
    if (isOfTypeMethod &&
        !className.contains('Controller') &&
        !className.contains('Provider') &&
        !className.contains('Scope')) {
      return false;
    }

    // Verify the resolved static method actually declares a `bool listen`
    // named parameter (defaulting to true or required) so `listen: false` is
    // valid and meaningful.
    final element = node.methodName.element;
    if (element is! MethodElement || !element.isStatic) return false;

    for (final param in element.formalParameters) {
      if (param.isNamed &&
          param.name == 'listen' &&
          param.type.isDartCoreBool) {
        if (param.defaultValueCode == 'false') return false;
        return true;
      }
    }

    return false;
  }

  // Returns true if the method call has a `listen: false` argument.
  bool _hasListenFalse(MethodInvocation node) {
    for (final arg in node.argumentList.arguments) {
      if (arg is NamedExpression &&
          arg.name.label.name == 'listen' &&
          arg.expression is BooleanLiteral) {
        final boolLiteral = arg.expression as BooleanLiteral;
        if (!boolLiteral.value) {
          return true;
        }
      }
    }
    return false;
  }

  // Returns true only when `node` is inside an event/async callback or
  // non-listening lifecycle method (such as `initState`, `dispose`, `onPressed`
  // closures, `async` functions, or `void` handler methods).
  //
  // Explicitly allows `build`, `didChangeDependencies`, getters, non-void
  // synchronous helpers (e.g. `Color _color(context)`, `static My of(context)`),
  // widget-returning builders, and synchronous collection transforms like
  // `.map(...)` inside `build`.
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
        if (_isWidgetDartType(returnType)) {
          return false;
        }

        // Async closures are always callbacks.
        if (current.body.isAsynchronous || _isFutureType(returnType)) {
          return true;
        }

        // Synchronous collection transforms (e.g. `[1, 2].map((i) => ...)`):
        // defer to the enclosing function/method so `.map()` inside `build()`
        // is allowed while `.map()` inside `onPressed` is still flagged.
        if (_isSyncCollectionTransformClosure(current)) {
          current = current.parent;
          continue;
        }

        // Closure passed to an event/handler named parameter (e.g. onPressed).
        if (parent is NamedExpression &&
            _eventParamPattern.hasMatch(parent.name.label.name)) {
          return true;
        }

        // Closure returning void (e.g. `runCallback(() { ... })`).
        if (returnType is VoidType) {
          return true;
        }

        // Other synchronous value-producing closures defer to enclosing scope.
        current = current.parent;
        continue;
      }

      if (current is MethodDeclaration) {
        if (current.isGetter) return false;

        final name = current.name.lexeme;
        if (name == 'build' || name == 'didChangeDependencies') {
          return false;
        }
        if (name == 'initState' || name == 'dispose' || name == 'deactivate') {
          return true;
        }
        if (current.isStatic &&
            (name == 'of' ||
                name == 'maybeOf' ||
                name == 'ofType' ||
                name == 'maybeOfType')) {
          return false;
        }

        final returnDartType =
            current.returnType?.type ??
            current.declaredFragment?.element.returnType;
        if (_isWidgetDartType(returnDartType) ||
            _isWidgetTypeAnnotation(current.returnType)) {
          return false;
        }

        if (current.body.isAsynchronous || _isFutureType(returnDartType)) {
          return true;
        }

        return _isVoidType(returnDartType, current.returnType);
      }

      if (current is FunctionDeclaration) {
        if (current.isGetter) return false;

        final returnDartType =
            current.returnType?.type ??
            current.declaredFragment?.element.returnType;
        if (_isWidgetDartType(returnDartType) ||
            _isWidgetTypeAnnotation(current.returnType)) {
          return false;
        }

        if (current.functionExpression.body.isAsynchronous ||
            _isFutureType(returnDartType)) {
          return true;
        }

        return _isVoidType(returnDartType, current.returnType);
      }

      current = current.parent;
    }

    return false;
  }

  bool _isSyncCollectionTransformClosure(FunctionExpression expr) {
    final parent = expr.parent;
    if (parent is ArgumentList) {
      final grandParent = parent.parent;
      if (grandParent is MethodInvocation) {
        return _syncCollectionMethods.contains(grandParent.methodName.name);
      }
      if (grandParent is InstanceCreationExpression) {
        final ctorName = grandParent.constructorName.name?.name;
        return ctorName != null && _syncCollectionMethods.contains(ctorName);
      }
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

  bool _isVoidType(DartType? type, TypeAnnotation? annotation) {
    if (type is VoidType) return true;
    if (annotation is NamedType && annotation.name.lexeme == 'void') {
      return true;
    }
    return false;
  }

  bool _isFutureType(DartType? type) {
    if (type is InterfaceType) {
      return type.isDartAsyncFuture || type.isDartAsyncFutureOr;
    }
    return false;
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
