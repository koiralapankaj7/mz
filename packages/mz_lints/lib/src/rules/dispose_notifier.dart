/// @docImport 'package:mz_lints/src/fixes/dispose_notifier_fix.dart';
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

/// A lint rule that verifies used `ChangeNotifier` fields created in
/// `StatefulWidget` `State` classes are disposed in `dispose()`.
///
/// Reports a warning when all three conditions hold:
///
/// 1. A `ChangeNotifier` subclass is instantiated as a field in a `State`
///    class.
/// 2. That field is referenced elsewhere in the class (excluding `dispose()`).
/// 3. The field is not disposed in `dispose()`.
///
/// Unused notifiers do not trigger a warning because they are eligible for
/// garbage collection without leaking listener registrations. Detects any type
/// extending, mixing in, or implementing Flutter's `ChangeNotifier` (including
/// `TextEditingController`, `ScrollController`, `AnimationController`,
/// `TabController`, `PageController`, `FocusNode`, and `ValueNotifier`).
///
/// **BAD:**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   final _controller = TextEditingController(); // LINT: used but not disposed
///
///   @override
///   Widget build(BuildContext context) => TextField(controller: _controller);
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   final _controller = TextEditingController();
///
///   @override
///   void dispose() {
///     _controller.dispose();
///     super.dispose();
///   }
///
///   @override
///   Widget build(BuildContext context) => TextField(controller: _controller);
/// }
/// ```
///
/// **OK (unused, no warning):**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   final _controller = TextEditingController(); // OK: unused
///
///   @override
///   Widget build(BuildContext context) => const Text('Hello');
/// }
/// ```
///
/// See also:
///
/// * [AddDisposeMethod], which generates a `dispose()` method for this rule.
/// * [AddDisposeCall], which inserts a `.dispose()` call into an existing
///   `dispose()` method.
class DisposeNotifier extends AnalysisRule {
  /// The diagnostic code reported by this rule.
  static const LintCode code = LintCode(
    'dispose_notifier',
    "ChangeNotifier '{0}' is created but never disposed.",
    correctionMessage: "Call '{0}.dispose()' in the State's dispose() method.",
    severity: DiagnosticSeverity.WARNING,
  );

  /// Creates a [DisposeNotifier] analysis rule.
  DisposeNotifier()
    : super(
        name: 'dispose_notifier',
        description:
            'ChangeNotifier subclasses created in StatefulWidget State '
            'classes must be disposed to prevent memory leaks.',
      );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _Visitor(this);
    registry
      ..addClassDeclaration(this, visitor)
      ..addMixinDeclaration(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  final AnalysisRule rule;

  _Visitor(this.rule);

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    if (!_isStateClass(node)) return;
    final classBody = node.body;
    if (classBody is! BlockClassBody) return;
    _analyzeStateDeclaration(
      node,
      classBody,
      node.declaredFragment?.element,
    );
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    if (!_isStateMixin(node)) return;
    _analyzeStateDeclaration(
      node,
      node.body,
      node.declaredFragment?.element,
    );
  }

  void _analyzeStateDeclaration(
    AstNode declaration,
    BlockClassBody classBody,
    InterfaceElement? enclosingElement,
  ) {
    final unit = declaration.root as CompilationUnit;
    final ignoreInfo = IgnoreInfo.fromUnit(unit);
    final ruleName = DisposeNotifier.code.lowerCaseName;

    if (ignoreInfo.isIgnoredForFile(ruleName)) return;

    final notifierFields = <FieldDeclaration, List<VariableDeclaration>>{};

    for (final member in classBody.members) {
      if (member is FieldDeclaration) {
        final notifiers = <VariableDeclaration>[];
        for (final variable in member.fields.variables) {
          if (_isNotifierCreation(variable)) {
            notifiers.add(variable);
          }
        }
        if (notifiers.isNotEmpty) {
          notifierFields[member] = notifiers;
        }
      }
    }

    if (notifierFields.isEmpty) return;

    final disposedNames = _getDisposedNames(classBody);
    final referencedNames = _getReferencedNames(classBody, enclosingElement);

    for (final entry in notifierFields.entries) {
      for (final variable in entry.value) {
        final name = variable.name.lexeme;
        if (referencedNames.contains(name) && !disposedNames.contains(name)) {
          if (!ignoreInfo.isIgnoredAtNode(ruleName, variable, unit)) {
            rule.reportAtNode(variable, arguments: [name]);
          }
        }
      }
    }
  }

  // Returns true if this class extends State<T>.
  bool _isStateClass(ClassDeclaration node) {
    final extendsClause = node.extendsClause;
    final superclass = extendsClause?.superclass;
    final element = superclass?.element;
    return element != null && _extendsState(element);
  }

  // Returns true if this mixin constrains on State<T>.
  bool _isStateMixin(MixinDeclaration node) {
    final constraints = node.onClause?.superclassConstraints;
    if (constraints == null) return false;
    for (final constraint in constraints) {
      final element = constraint.element;
      if (element != null && _extendsState(element)) return true;
    }
    return false;
  }

  // Recursively checks if the element extends Flutter's State class.
  bool _extendsState(Element element) {
    if (element is! InterfaceElement) return false;

    if (element.name == 'State') {
      final library = element.library;
      final libraryName = library.name;
      if (libraryName != null && libraryName.startsWith('flutter.')) {
        return true;
      }
      final libraryId = library.identifier;
      if (libraryId.contains('flutter')) {
        return true;
      }
    }

    final supertype = element.supertype;
    if (supertype != null) {
      final superElement = supertype.element;
      if (_extendsState(superElement)) return true;
    }

    return false;
  }

  // Checks if the variable is initialized with a ChangeNotifier creation.
  bool _isNotifierCreation(VariableDeclaration variable) {
    final initializer = variable.initializer;
    if (initializer == null) return false;

    var expr = initializer;
    while (true) {
      if (expr is ParenthesizedExpression) {
        expr = expr.expression;
      } else if (expr is CascadeExpression) {
        expr = expr.target;
      } else {
        break;
      }
    }

    DartType? type;
    if (expr is InstanceCreationExpression ||
        expr is MethodInvocation ||
        expr is DotShorthandConstructorInvocation ||
        expr is DotShorthandInvocation) {
      type = expr.staticType;
    }
    return type != null && _isChangeNotifierType(type);
  }

  // Checks if the type extends ChangeNotifier (covering Flutter controllers
  // and notifiers such as TextEditingController and ValueNotifier).
  bool _isChangeNotifierType(DartType type) {
    if (type is! InterfaceType) return false;
    return _extendsChangeNotifier(type.element);
  }

  // Recursively checks if the element extends ChangeNotifier.
  bool _extendsChangeNotifier(InterfaceElement element) {
    final name = element.name;

    if (name == 'ChangeNotifier') {
      final library = element.library;
      final libraryId = library.identifier;
      if (libraryId.contains('flutter') || libraryId.contains('foundation')) {
        return true;
      }
    }

    final supertype = element.supertype;
    if (supertype != null) {
      if (_extendsChangeNotifier(supertype.element)) return true;
    }

    for (final mixin in element.mixins) {
      if (_extendsChangeNotifier(mixin.element)) return true;
    }

    for (final interface in element.interfaces) {
      if (_extendsChangeNotifier(interface.element)) return true;
    }

    return false;
  }

  // Returns names of notifiers disposed in dispose() (directly, via cascades,
  // expression bodies, helper methods, or DisposalScope).
  Set<String> _getDisposedNames(BlockClassBody classBody) {
    final methodsByName = <String, MethodDeclaration>{};
    for (final member in classBody.members) {
      if (member is MethodDeclaration) {
        methodsByName[member.name.lexeme] = member;
      }
    }

    final disposed = <String>{};
    final disposedScopes = <String>{};
    final visitedMethods = <String>{};

    void visitMethod(String name) {
      if (!visitedMethods.add(name)) return;
      final method = methodsByName[name];
      if (method == null) return;
      final visitor = _DisposeVisitor(disposed, disposedScopes);
      method.body.accept(visitor);
      visitor.calledHelpers.forEach(visitMethod);
    }

    if (methodsByName.containsKey('dispose')) {
      visitMethod('dispose');
    }

    // If any DisposalScope field is disposed in dispose(), collect targets
    // registered with it across all members (e.g. `_scope.add(_c.dispose)`).
    if (disposedScopes.isNotEmpty) {
      final scopeVisitor = _ScopeRegistrationVisitor(disposedScopes, disposed);
      for (final member in classBody.members) {
        member.accept(scopeVisitor);
      }
    }

    return disposed;
  }

  // Returns names of fields referenced in methods/constructors (excluding dispose).
  Set<String> _getReferencedNames(
    BlockClassBody classBody,
    InterfaceElement? enclosingElement,
  ) {
    final referenced = <String>{};
    final visitor = _ReferenceVisitor(referenced, enclosingElement);

    for (final member in classBody.members) {
      if (member is MethodDeclaration && member.name.lexeme == 'dispose') {
        continue;
      }

      if (member is MethodDeclaration) {
        member.body.accept(visitor);
      }

      if (member is ConstructorDeclaration) {
        for (final initializer in member.initializers) {
          initializer.accept(visitor);
        }
        member.body.accept(visitor);
      }
    }

    return referenced;
  }
}

String? _extractReceiverFieldName(Expression? target) {
  if (target is SimpleIdentifier) return target.name;
  if (target is PrefixedIdentifier) return target.identifier.name;
  if (target is PropertyAccess) return target.propertyName.name;
  return null;
}

// Visitor that finds dispose() / disposeSync() calls and local helper calls.
class _DisposeVisitor extends RecursiveAstVisitor<void> {
  final Set<String> disposedNames;
  final Set<String> disposedScopes;
  final Set<String> calledHelpers = <String>{};

  _DisposeVisitor(this.disposedNames, this.disposedScopes);

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final methodName = node.methodName.name;
    if (methodName == 'dispose' || methodName == 'disposeSync') {
      final targetName = _extractReceiverFieldName(node.realTarget);
      if (targetName != null) {
        disposedNames.add(targetName);
        disposedScopes.add(targetName);
      }
    }
    if ((!node.isCascaded && node.target == null) ||
        node.target is ThisExpression) {
      calledHelpers.add(methodName);
    }
    super.visitMethodInvocation(node);
  }
}

// Visitor that finds fields whose disposal is registered on a disposed scope
// (e.g. `_scope.add(_c.dispose)`, `_scope.add(() => _c.dispose())`).
class _ScopeRegistrationVisitor extends RecursiveAstVisitor<void> {
  final Set<String> disposedScopes;
  final Set<String> disposedNames;

  _ScopeRegistrationVisitor(this.disposedScopes, this.disposedNames);

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final methodName = node.methodName.name;
    final receiverName = _extractReceiverFieldName(node.realTarget);

    if (methodName == 'add' &&
        receiverName != null &&
        disposedScopes.contains(receiverName)) {
      final args = node.argumentList.arguments;
      if (args.isNotEmpty) {
        final cleanup = args.first;
        // Tear-off: _scope.add(_c.dispose) or _scope.add(this._c.dispose)
        if (cleanup is PrefixedIdentifier &&
            (cleanup.identifier.name == 'dispose' ||
                cleanup.identifier.name == 'disposeSync')) {
          disposedNames.add(cleanup.prefix.name);
        } else if (cleanup is PropertyAccess &&
            (cleanup.propertyName.name == 'dispose' ||
                cleanup.propertyName.name == 'disposeSync')) {
          final name = _extractReceiverFieldName(cleanup.realTarget);
          if (name != null) disposedNames.add(name);
        } else {
          // Closure: _scope.add(() => _c.dispose())
          cleanup.accept(_DisposeVisitor(disposedNames, <String>{}));
        }
      }
    }

    super.visitMethodInvocation(node);
  }
}

// Visitor that finds identifier references belonging to the enclosing class.
class _ReferenceVisitor extends RecursiveAstVisitor<void> {
  final Set<String> referencedNames;
  final InterfaceElement? enclosingElement;

  _ReferenceVisitor(this.referencedNames, this.enclosingElement);

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.inDeclarationContext()) return;
    final parent = node.parent;
    // Skip named argument labels (e.g. Other(controller: null)).
    if (parent is Label) return;
    // Skip property access on non-`this` receivers (e.g. other.controller).
    if (parent is PrefixedIdentifier && identical(parent.identifier, node)) {
      return;
    }
    if (parent is PropertyAccess &&
        identical(parent.propertyName, node) &&
        parent.realTarget is! ThisExpression) {
      return;
    }
    // Skip method names called on other receivers (e.g. other.controller()).
    if (parent is MethodInvocation &&
        identical(parent.methodName, node) &&
        parent.realTarget != null &&
        parent.realTarget is! ThisExpression) {
      return;
    }

    final element = node.element;
    if (element != null && enclosingElement != null) {
      if (element is LocalVariableElement ||
          element is FormalParameterElement ||
          element is TopLevelVariableElement) {
        return;
      }
      final owner = element.enclosingElement;
      if (owner is InterfaceElement && owner != enclosingElement) {
        return;
      }
    }

    referencedNames.add(node.name);
    super.visitSimpleIdentifier(node);
  }
}
