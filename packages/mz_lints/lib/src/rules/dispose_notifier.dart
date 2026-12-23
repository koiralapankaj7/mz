/// @docImport 'package:mz_lints/src/fixes/dispose_notifier_fix.dart';
library;

import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

import 'package:mz_lints/src/utils/class_walk.dart';
import 'package:mz_lints/src/utils/disposable_utils.dart';
import 'package:mz_lints/src/utils/ignore_info.dart';
import 'package:mz_lints/src/utils/tracked_object.dart';

/// A lint rule that verifies used disposable notifier and controller fields
/// created in `StatefulWidget` `State` classes are disposed in `dispose()`.
///
/// Reports a warning when all three conditions hold:
///
/// 1. A disposable notifier/controller (such as `ChangeNotifier`,
///    `AnimationController`, `TextEditingController`, `ScrollController`,
///    `TabController`, `PageController`, `FocusNode`, `ValueNotifier`, or
///    `mz_*`/`collection_view` controllers) is instantiated and owned by a
///    `State` class (either via a field initializer, `initState` assignment, or
///    `??=` lazy getter).
/// 2. That field is referenced elsewhere in the class (excluding `dispose()`).
/// 3. The object is not disposed in `dispose()`.
///
/// `dispose()` and `close()` both end an object, called directly, through a
/// helper, getter or loop, or handed as a tear-off to whoever runs it. A field
/// that holds either a given object or one of its own, as in
/// `widget.controller ?? ScrollController()`, needs its own one disposed.
///
/// Unused notifiers do not trigger a warning because they are eligible for
/// garbage collection without leaking listener registrations. Static lookups
/// such as `PrimaryScrollController.of(context)` and
/// `DefaultTabController.of(context)` are not owned allocations and are never
/// reported.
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
            'Disposable notifiers and controllers created in StatefulWidget '
            'State classes must be disposed to prevent memory leaks.',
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
    if (!isStateClass(node)) return;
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
    if (!isStateMixin(node)) return;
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

    final referencedNames = _getReferencedNames(classBody, enclosingElement);
    final walk = ClassWalk.of(classBody);

    for (final MapEntry(key: name, value: made) in walk.madeFor.entries) {
      final undisposed = made.where(
        (m) => _needsDisposal(m.object) && !walk.isDisposed(m.object),
      );
      if (undisposed.isEmpty || !referencedNames.contains(name)) continue;
      final declaration = walk.fields[name]!;
      final isIgnored = [
        declaration,
        for (final object in undisposed) object.node,
      ].any((n) => ignoreInfo.isIgnoredAtNode(ruleName, n, unit));
      if (!isIgnored) rule.reportAtNode(declaration, arguments: [name]);
    }
  }

  bool _needsDisposal(TrackedObject object) {
    final type = object.createdType;
    return type != null && isDisposableNotifierType(type);
  }

  // Returns names of fields referenced in methods, constructors, or other
  // field initializers (excluding dispose).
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

      if (member is FieldDeclaration) {
        for (final variable in member.fields.variables) {
          variable.initializer?.accept(visitor);
        }
      } else if (member is MethodDeclaration) {
        member.body.accept(visitor);
      } else if (member is ConstructorDeclaration) {
        for (final initializer in member.initializers) {
          initializer.accept(visitor);
        }
        member.body.accept(visitor);
      }
    }

    return referenced;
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
