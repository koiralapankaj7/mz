import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

/// Returns whether [node] declares a class extending Flutter's `State`.
bool isStateClass(ClassDeclaration node) {
  final element = node.extendsClause?.superclass.element;
  return element != null && extendsState(element);
}

/// Returns whether [node] declares a mixin constrained on Flutter's `State`.
bool isStateMixin(MixinDeclaration node) {
  final constraints = node.onClause?.superclassConstraints;
  if (constraints == null) return false;
  for (final constraint in constraints) {
    final element = constraint.element;
    if (element != null && extendsState(element)) return true;
  }
  return false;
}

/// Recursively checks whether [element] is or extends Flutter's `State`.
bool extendsState(Element element, [Set<Element>? seen]) {
  if (element is! InterfaceElement) return false;
  final visited = seen ?? <Element>{};
  if (!visited.add(element)) return false;

  if (element.name == 'State') {
    final library = element.library;
    final libraryName = library.name;
    if (libraryName != null && libraryName.startsWith('flutter.')) {
      return true;
    }
    if (library.identifier.contains('flutter')) {
      return true;
    }
  }

  final supertype = element.supertype;
  if (supertype != null && extendsState(supertype.element, visited)) {
    return true;
  }

  return false;
}

const _flutterDisposableTypes = <String>{
  'ChangeNotifier',
  'AnimationController',
  'TextEditingController',
  'ScrollController',
  'FocusNode',
  'FocusScopeNode',
  'TabController',
  'PageController',
  'ValueNotifier',
  'RestorableChangeNotifier',
};

const _packageDisposableTypes = <String, Set<String>>{
  'mz_core': {'Controller'},
  'mz_collection': {'CollectionController', 'ChangeListenable'},
  'mz_table': {'MzTableController', 'MzTimelineController'},
  'mz_hierarchy': {'MzHierarchyController'},
  'collection_view': {
    'CVController',
    'CVTableController',
    'CVTimelineController',
  },
};

/// Returns whether [type] is a disposable Flutter or `mz_*`/`collection_view`
/// notifier/controller type that requires `dispose()`.
bool isDisposableNotifierType(DartType type) {
  if (type is! InterfaceType) return false;
  return _isDisposableInterface(type.element, <InterfaceElement>{});
}

bool _isDisposableInterface(
  InterfaceElement element,
  Set<InterfaceElement> visited,
) {
  if (!visited.add(element)) return false;

  final name = element.name;
  if (name != null) {
    final libraryId = element.library.identifier;
    if (_flutterDisposableTypes.contains(name) &&
        (libraryId.contains('flutter') ||
            libraryId.contains('foundation') ||
            libraryId.contains('animation') ||
            libraryId.contains('widgets') ||
            libraryId.contains('material') ||
            libraryId.contains('cupertino') ||
            libraryId.contains('services'))) {
      return true;
    }

    for (final entry in _packageDisposableTypes.entries) {
      if (libraryId.contains(entry.key) && entry.value.contains(name)) {
        return true;
      }
    }
  }

  final supertype = element.supertype;
  if (supertype != null && _isDisposableInterface(supertype.element, visited)) {
    return true;
  }

  for (final mixin in element.mixins) {
    if (_isDisposableInterface(mixin.element, visited)) return true;
  }

  for (final iface in element.interfaces) {
    if (_isDisposableInterface(iface.element, visited)) return true;
  }

  return false;
}

/// Returns whether [expression] creates a new owned disposable notifier (or a
/// collection of newly created disposable notifiers).
///
/// Treats constructors (`InstanceCreationExpression`,
/// `DotShorthandConstructorInvocation`), conditional `?:` expressions,
/// collection literals containing creations, and explicit static factory
/// methods (`create*`, `make*`) as owned allocations. Static lookup accessors
/// such as `PrimaryScrollController.of(context)` and `DefaultTabController.of`
/// and instance helper wrappers such as `own(...)` return `false`.
bool isOwnedNotifierCreation(Expression expression) {
  var expr = expression;
  while (true) {
    if (expr is ParenthesizedExpression) {
      expr = expr.expression;
    } else if (expr is CascadeExpression) {
      expr = expr.target;
    } else {
      break;
    }
  }

  if (expr is InstanceCreationExpression) {
    final type = expr.staticType;
    if (type != null && isDisposableNotifierType(type)) return true;

    // Handle `List.generate(n, (_) => TextEditingController())` and
    // `List.filled(n, TextEditingController())`.
    final constructorName = expr.constructorName.name?.name;
    final className = expr.constructorName.type.element?.name;
    if (className == 'List' &&
        (constructorName == 'generate' || constructorName == 'filled')) {
      return _containsOwnedCreation(expr.argumentList);
    }
    return false;
  }

  if (expr is DotShorthandConstructorInvocation) {
    final type = expr.staticType;
    return type != null && isDisposableNotifierType(type);
  }

  if (expr is ConditionalExpression) {
    return isOwnedNotifierCreation(expr.thenExpression) ||
        isOwnedNotifierCreation(expr.elseExpression);
  }

  if (expr is ListLiteral) {
    return expr.elements.any(_collectionElementCreatesNotifier);
  }

  if (expr is SetOrMapLiteral) {
    return expr.elements.any(_collectionElementCreatesNotifier);
  }

  if (expr is MethodInvocation) {
    final type = expr.staticType;
    if (type == null || !isDisposableNotifierType(type)) return false;

    final target = expr.target;
    final isStaticTypeTarget =
        (target is SimpleIdentifier && target.element is InterfaceElement) ||
        (target is PrefixedIdentifier &&
            target.identifier.element is InterfaceElement);
    if (!isStaticTypeTarget) return false;

    final methodName = expr.methodName.name;
    return _isStaticCreationMethodName(methodName);
  }

  if (expr is DotShorthandInvocation) {
    final type = expr.staticType;
    if (type == null || !isDisposableNotifierType(type)) return false;
    return _isStaticCreationMethodName(expr.memberName.name);
  }

  return false;
}

bool _isStaticCreationMethodName(String name) =>
    name == 'create' ||
    name.startsWith('create') ||
    name == 'make' ||
    name.startsWith('make');

bool _collectionElementCreatesNotifier(CollectionElement element) {
  if (element is Expression) return isOwnedNotifierCreation(element);
  if (element is ForElement) {
    return _collectionElementCreatesNotifier(element.body);
  }
  if (element is IfElement) {
    if (_collectionElementCreatesNotifier(element.thenElement)) return true;
    final elseElement = element.elseElement;
    return elseElement != null &&
        _collectionElementCreatesNotifier(elseElement);
  }
  if (element is MapLiteralEntry) {
    return isOwnedNotifierCreation(element.value);
  }
  if (element is SpreadElement) {
    return isOwnedNotifierCreation(element.expression);
  }
  return false;
}

bool _containsOwnedCreation(AstNode node) {
  final finder = _OwnedCreationFinder();
  node.accept(finder);
  return finder.found;
}

class _OwnedCreationFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (found) return;
    if (isOwnedNotifierCreation(node)) {
      found = true;
      return;
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitDotShorthandConstructorInvocation(
    DotShorthandConstructorInvocation node,
  ) {
    if (found) return;
    if (isOwnedNotifierCreation(node)) {
      found = true;
      return;
    }
    super.visitDotShorthandConstructorInvocation(node);
  }
}

/// Information about a disposable field owned by a `State` class.
class OwnedDisposableField {
  /// The field's [VariableDeclaration].
  final VariableDeclaration declaration;

  /// All AST nodes (field declaration and/or assignments) where the owned
  /// instance is created. Used to respect `// ignore:` comments on either line.
  final List<AstNode> creationNodes;

  /// Creates an [OwnedDisposableField].
  OwnedDisposableField(this.declaration, this.creationNodes);

  /// The field name.
  String get name => declaration.name.lexeme;
}

/// Finds all disposable fields owned by [classBody] (either initialized inline
/// or assigned via `=` / `??=` outside `dispose()`).
Map<String, OwnedDisposableField> findOwnedDisposableFields(
  BlockClassBody classBody,
  InterfaceElement? enclosingElement,
) {
  final fieldsByName = <String, VariableDeclaration>{};
  final owned = <String, OwnedDisposableField>{};

  for (final member in classBody.members) {
    if (member is FieldDeclaration && !member.isStatic) {
      for (final variable in member.fields.variables) {
        final name = variable.name.lexeme;
        fieldsByName[name] = variable;
        final initializer = variable.initializer;
        if (initializer != null && isOwnedNotifierCreation(initializer)) {
          owned[name] = OwnedDisposableField(variable, [variable]);
        }
      }
    }
  }

  if (fieldsByName.isEmpty) return owned;

  final assignmentVisitor = _FieldAssignmentCreationVisitor(
    fieldsByName,
    enclosingElement,
    owned,
  );
  for (final member in classBody.members) {
    if (member is MethodDeclaration && member.name.lexeme == 'dispose') {
      continue;
    }
    if (member is MethodDeclaration || member is ConstructorDeclaration) {
      member.accept(assignmentVisitor);
    }
  }

  return owned;
}

class _FieldAssignmentCreationVisitor extends RecursiveAstVisitor<void> {
  final Map<String, VariableDeclaration> fieldsByName;
  final InterfaceElement? enclosingElement;
  final Map<String, OwnedDisposableField> owned;

  _FieldAssignmentCreationVisitor(
    this.fieldsByName,
    this.enclosingElement,
    this.owned,
  );

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final op = node.operator.lexeme;
    if (op == '=' || op == '??=') {
      final fieldName = extractOwnFieldName(
        node.leftHandSide,
        enclosingElement,
      );
      if (fieldName != null) {
        final decl = fieldsByName[fieldName];
        if (decl != null && isOwnedNotifierCreation(node.rightHandSide)) {
          owned
              .putIfAbsent(fieldName, () => OwnedDisposableField(decl, []))
              .creationNodes
              .add(node);
        }
      }
    }
    super.visitAssignmentExpression(node);
  }
}

/// Extracts the field name when [target] refers directly to a member of the
/// enclosing class (e.g. `_c`, `_c!`, `this._c`, `_all[i]`), returning `null`
/// for local variables, parameters, or fields on other receivers (`other.c`).
String? extractOwnFieldName(
  Expression? target,
  InterfaceElement? enclosingElement,
) {
  var expr = target;
  while (true) {
    if (expr is ParenthesizedExpression) {
      expr = expr.expression;
    } else if (expr is PostfixExpression && expr.operator.lexeme == '!') {
      expr = expr.operand;
    } else {
      break;
    }
  }
  if (expr == null) return null;

  if (expr is SimpleIdentifier) {
    final element = expr.element;
    if (element is LocalVariableElement ||
        element is FormalParameterElement ||
        element is TopLevelVariableElement ||
        element is PrefixElement ||
        element is InterfaceElement) {
      return null;
    }
    if (element != null && enclosingElement != null) {
      final owner = element.enclosingElement;
      if (owner is InterfaceElement &&
          owner != enclosingElement &&
          !_isSupertypeOf(enclosingElement, owner)) {
        return null;
      }
    }
    return expr.name;
  }

  if (expr is PropertyAccess && expr.realTarget is ThisExpression) {
    return expr.propertyName.name;
  }

  if (expr is IndexExpression) {
    return extractOwnFieldName(expr.realTarget, enclosingElement);
  }

  return null;
}

bool _isSupertypeOf(InterfaceElement sub, InterfaceElement sup) {
  for (final supertype in sub.allSupertypes) {
    if (supertype.element == sup) return true;
  }
  return false;
}

/// Returns names of fields owned by [classBody] that are disposed in
/// `dispose()` — directly, via cascades, helper methods, `for`/`forEach` loops,
/// `DisposalScope`, or tear-off cleanup lists.
Set<String> collectDisposedFieldNames(
  BlockClassBody classBody,
  InterfaceElement? enclosingElement,
) {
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
    final visitor = _DisposeVisitor(
      disposed,
      disposedScopes,
      enclosingElement,
    );
    method.body.accept(visitor);
    visitor.calledHelpers.forEach(visitMethod);
  }

  if (methodsByName.containsKey('dispose')) {
    visitMethod('dispose');
  }

  if (disposedScopes.isNotEmpty) {
    final scopeVisitor = _ScopeRegistrationVisitor(
      disposedScopes,
      disposed,
      enclosingElement,
    );
    for (final member in classBody.members) {
      member.accept(scopeVisitor);
    }
  }

  return disposed;
}

class _DisposeVisitor extends RecursiveAstVisitor<void> {
  final Set<String> disposedNames;
  final Set<String> disposedScopes;
  final InterfaceElement? enclosingElement;
  final Set<String> calledHelpers = <String>{};

  _DisposeVisitor(
    this.disposedNames,
    this.disposedScopes,
    this.enclosingElement,
  );

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final methodName = node.methodName.name;
    final realTarget = node.realTarget;

    if (methodName == 'dispose' || methodName == 'disposeSync') {
      final targetName = extractOwnFieldName(realTarget, enclosingElement);
      if (targetName != null) {
        disposedNames.add(targetName);
        disposedScopes.add(targetName);
      }
    }

    // Handle `[_a, _b].forEach((c) => c.dispose())`, `_all.forEach(...)`,
    // and `_cleanup.forEach((fn) => fn())`.
    if (methodName == 'forEach' && node.argumentList.arguments.isNotEmpty) {
      final callback = node.argumentList.arguments.first;
      if (callback is FunctionExpression) {
        final paramName =
            callback.parameters?.parameters.firstOrNull?.name?.lexeme;
        if (paramName != null && realTarget != null) {
          final usage = _LoopVarUsageVisitor(paramName);
          callback.body.accept(usage);
          _recordIterableDisposal(realTarget, usage);
        }
      }
    }

    if (realTarget == null || realTarget is ThisExpression) {
      calledHelpers.add(methodName);
    }

    super.visitMethodInvocation(node);
  }

  @override
  void visitForStatement(ForStatement node) {
    final parts = node.forLoopParts;
    if (parts is ForEachParts) {
      String? loopVarName;
      if (parts is ForEachPartsWithDeclaration) {
        loopVarName = parts.loopVariable.name.lexeme;
      } else if (parts is ForEachPartsWithIdentifier) {
        loopVarName = parts.identifier.name;
      }

      if (loopVarName != null) {
        final usage = _LoopVarUsageVisitor(loopVarName);
        node.body.accept(usage);
        _recordIterableDisposal(parts.iterable, usage);
      }
    }
    super.visitForStatement(node);
  }

  void _recordIterableDisposal(
    Expression iterableExpr,
    _LoopVarUsageVisitor usage,
  ) {
    var iterable = iterableExpr;
    while (iterable is ParenthesizedExpression) {
      iterable = iterable.expression;
    }

    if (usage.calledDispose) {
      if (iterable is ListLiteral) {
        for (final element in iterable.elements) {
          if (element is Expression) {
            final name = extractOwnFieldName(element, enclosingElement);
            if (name != null) disposedNames.add(name);
          }
        }
      } else if (iterable is SetOrMapLiteral) {
        for (final element in iterable.elements) {
          if (element is Expression) {
            final name = extractOwnFieldName(element, enclosingElement);
            if (name != null) disposedNames.add(name);
          } else if (element is MapLiteralEntry) {
            final name = extractOwnFieldName(element.value, enclosingElement);
            if (name != null) disposedNames.add(name);
          }
        }
      } else {
        final target = _unwrapIterableField(iterable);
        final name = extractOwnFieldName(target, enclosingElement);
        if (name != null) disposedNames.add(name);
      }
    }

    if (usage.calledInvoke) {
      if (iterable is ListLiteral) {
        for (final element in iterable.elements) {
          if (element is Expression) {
            _collectTearOffDisposal(element, disposedNames, enclosingElement);
          }
        }
      } else {
        final target = _unwrapIterableField(iterable);
        final name = extractOwnFieldName(target, enclosingElement);
        if (name != null) disposedScopes.add(name);
      }
    }
  }

  Expression _unwrapIterableField(Expression expr) {
    if (expr is PrefixedIdentifier &&
        (expr.identifier.name == 'values' || expr.identifier.name == 'keys')) {
      return expr.prefix;
    }
    if (expr is PropertyAccess &&
        (expr.propertyName.name == 'values' ||
            expr.propertyName.name == 'keys') &&
        expr.target != null) {
      return expr.target!;
    }
    return expr;
  }
}

class _LoopVarUsageVisitor extends RecursiveAstVisitor<void> {
  final String varName;
  bool calledDispose = false;
  bool calledInvoke = false;

  _LoopVarUsageVisitor(this.varName);

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = _unwrapNullAssert(node.realTarget);
    if (target is SimpleIdentifier && target.name == varName) {
      final name = node.methodName.name;
      if (name == 'dispose' || name == 'disposeSync') {
        calledDispose = true;
      } else if (name == 'call') {
        calledInvoke = true;
      }
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    final fn = _unwrapNullAssert(node.function);
    if (fn is SimpleIdentifier && fn.name == varName) {
      calledInvoke = true;
    }
    super.visitFunctionExpressionInvocation(node);
  }

  Expression? _unwrapNullAssert(Expression? expr) {
    var current = expr;
    while (true) {
      if (current is ParenthesizedExpression) {
        current = current.expression;
      } else if (current is PostfixExpression &&
          current.operator.lexeme == '!') {
        current = current.operand;
      } else {
        break;
      }
    }
    return current;
  }
}

void _collectTearOffDisposal(
  Expression cleanup,
  Set<String> disposedNames,
  InterfaceElement? enclosingElement,
) {
  if (cleanup is PrefixedIdentifier &&
      (cleanup.identifier.name == 'dispose' ||
          cleanup.identifier.name == 'disposeSync')) {
    final name = extractOwnFieldName(cleanup.prefix, enclosingElement);
    if (name != null) disposedNames.add(name);
  } else if (cleanup is PropertyAccess &&
      (cleanup.propertyName.name == 'dispose' ||
          cleanup.propertyName.name == 'disposeSync')) {
    final name = extractOwnFieldName(cleanup.realTarget, enclosingElement);
    if (name != null) disposedNames.add(name);
  } else {
    cleanup.accept(
      _DisposeVisitor(disposedNames, <String>{}, enclosingElement),
    );
  }
}

class _ScopeRegistrationVisitor extends RecursiveAstVisitor<void> {
  final Set<String> disposedScopes;
  final Set<String> disposedNames;
  final InterfaceElement? enclosingElement;

  _ScopeRegistrationVisitor(
    this.disposedScopes,
    this.disposedNames,
    this.enclosingElement,
  );

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final methodName = node.methodName.name;
    final receiverName = extractOwnFieldName(node.realTarget, enclosingElement);

    if (receiverName != null && disposedScopes.contains(receiverName)) {
      final args = node.argumentList.arguments;
      if (methodName == 'add' && args.isNotEmpty) {
        _collectTearOffDisposal(args.first, disposedNames, enclosingElement);
      } else if (methodName == 'addAll' && args.isNotEmpty) {
        final arg = args.first;
        if (arg is ListLiteral) {
          for (final element in arg.elements) {
            if (element is Expression) {
              _collectTearOffDisposal(element, disposedNames, enclosingElement);
            }
          }
        }
      }
    }

    super.visitMethodInvocation(node);
  }
}
