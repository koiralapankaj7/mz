/// @docImport 'package:mz_lints/src/fixes/duplicate_listener_fix.dart';
library;

import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'package:mz_lints/src/utils/class_walk.dart';
import 'package:mz_lints/src/utils/ignore_info.dart';

/// A lint rule that warns when the same listener callback is registered
/// multiple times without an intervening removal.
///
/// Follows the lifecycle methods and the helpers they call in the order in
/// which the framework runs them, and knows which object each name stands for:
///
/// * Adding a listener to an object that still has it triggers a warning, also
///   when the object goes by another name.
/// * Moving a listener from the old object to the new one is fine in either
///   order.
/// * `didChangeDependencies`, `didUpdateWidget` and `build` run again and again,
///   so a listener they add each time triggers a warning.
///
/// **BAD:**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   @override
///   void initState() {
///     super.initState();
///     _controller.addListener(_onChanged);
///     _controller.addListener(_onChanged); // LINT: already added
///   }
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
///   void didUpdateWidget(MyWidget old) {
///     super.didUpdateWidget(old);
///     if (old.controller != widget.controller) {
///       old.controller.removeListener(_onChanged);
///       widget.controller.addListener(_onChanged);
///     }
///   }
/// }
/// ```
///
/// See also:
///
/// * [RemoveDuplicateListener], which removes redundant `addListener` calls.
/// * [AddRemoveBeforeAdd], which inserts a removal before re-adding.
class DuplicateListener extends AnalysisRule {
  /// The diagnostic code reported by this rule.
  static const LintCode code = LintCode(
    'duplicate_listener',
    "Listener '{0}' may be added multiple times without removal.",
    correctionMessage:
        "Call 'removeListener({0})' before adding the listener again, or "
        'ensure the listener is only added once.',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Creates a [DuplicateListener] analysis rule.
  DuplicateListener()
    : super(
        name: 'duplicate_listener',
        description:
            'Listeners should not be added multiple times without removing '
            'the previous listener first.',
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
    final classBody = node.body;
    if (classBody is! BlockClassBody) return;
    _analyzeBody(node, classBody);
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    final classBody = node.body;
    if (classBody is! BlockClassBody) return;
    _analyzeBody(node, classBody);
  }

  void _analyzeBody(AstNode declaration, BlockClassBody classBody) {
    final repeated = ClassWalk.of(classBody).repeated;
    if (repeated.isEmpty) return;

    final unit = declaration.root as CompilationUnit;
    final ignoreInfo = IgnoreInfo.fromUnit(unit);
    final ruleName = DuplicateListener.code.lowerCaseName;

    if (ignoreInfo.isIgnoredForFile(ruleName)) return;

    for (final MapEntry(key: node, value: call) in repeated.entries) {
      if (!ignoreInfo.isIgnoredAtNode(ruleName, node, unit)) {
        rule.reportAtNode(node, arguments: [call.callback]);
      }
    }
  }
}
