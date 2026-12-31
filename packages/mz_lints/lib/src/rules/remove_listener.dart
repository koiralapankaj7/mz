/// @docImport 'package:mz_lints/src/fixes/remove_listener_fix.dart';
library;

import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'package:mz_lints/src/utils/class_walk.dart';
import 'package:mz_lints/src/utils/disposable_utils.dart';
import 'package:mz_lints/src/utils/ignore_info.dart';

/// A lint rule that verifies listeners added to `Listenable` objects in
/// `State` classes are removed in `dispose()`.
///
/// Detects `addListener` and `addStatusListener` calls made during
/// `initState`, `didChangeDependencies`, `didUpdateWidget`, or `build`
/// (including transitively through helper methods) and verifies a matching
/// `removeListener` or `removeStatusListener` call exists in `dispose()`.
///
/// No removal is needed from an object that the `State` created and also ends
/// with `dispose()` or `close()`, or from an animation derived from one.
///
/// **BAD:**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   @override
///   void initState() {
///     super.initState();
///     widget.controller.addListener(_onChanged); // LINT: never removed
///   }
///
///   void _onChanged() {}
/// }
/// ```
///
/// **GOOD:**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   @override
///   void initState() {
///     super.initState();
///     widget.controller.addListener(_onChanged);
///   }
///
///   @override
///   void dispose() {
///     widget.controller.removeListener(_onChanged);
///     super.dispose();
///   }
///
///   void _onChanged() {}
/// }
/// ```
///
/// See also:
///
/// * [AddRemoveListenerCall], which adds a matching removal in `dispose()`.
/// * [UseAutoDisposeListener], which replaces manual registration with
///   `addAutoDisposeListener` when defined in scope.
class RemoveListener extends AnalysisRule {
  /// The diagnostic code reported by this rule.
  static const LintCode code = LintCode(
    'remove_listener',
    "Listener '{0}' is added but never removed.",
    correctionMessage:
        "Call 'removeListener({0})' in the dispose() method to prevent memory "
        'leaks.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Creates a [RemoveListener] analysis rule.
  RemoveListener()
    : super(
        name: 'remove_listener',
        description:
            'Listeners added to Listenables must be removed to prevent '
            'memory leaks.',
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
    _analyzeStateDeclaration(node, classBody);
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    if (!isStateMixin(node)) return;
    final classBody = node.body;
    if (classBody is! BlockClassBody) return;
    _analyzeStateDeclaration(node, classBody);
  }

  void _analyzeStateDeclaration(AstNode node, BlockClassBody classBody) {
    final walk = ClassWalk.of(classBody);
    final kept = {
      for (final call in walk.added)
        if (call.isInLifecycle && !_isLetGo(call, walk)) call.node: call,
    };
    if (kept.isEmpty) return;

    final unit = node.root as CompilationUnit;
    final ignoreInfo = IgnoreInfo.fromUnit(unit);
    final ruleName = RemoveListener.code.lowerCaseName;

    if (ignoreInfo.isIgnoredForFile(ruleName)) return;

    for (final MapEntry(key: node, value: call) in kept.entries) {
      if (!ignoreInfo.isIgnoredAtNode(ruleName, node, unit)) {
        rule.reportAtNode(node, arguments: [call.callback]);
      }
    }
  }

  // Each object the listener can be on has to end or lose the listener.
  bool _isLetGo(ListenerCall added, ClassWalk walk) => added.objects.every(
    (object) =>
        walk.isEnded(object) ||
        walk.removedAtEnd.any(
          (removed) =>
              removed.isSameListener(added) &&
              removed.objects.any(
                (o) => o.candidates.any(object.listenedTo.contains),
              ),
        ) ||
        object.handedAs != null &&
            walk.removed.any(
              (removed) =>
                  removed.isSameListener(added) &&
                  removed.objects.any((o) => o.handedAs == object.handedAs),
            ),
  );
}
