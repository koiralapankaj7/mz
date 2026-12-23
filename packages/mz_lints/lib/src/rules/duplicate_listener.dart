/// @docImport 'package:mz_lints/src/fixes/duplicate_listener_fix.dart';
library;

import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'package:mz_lints/src/rules/remove_listener.dart';
import 'package:mz_lints/src/utils/ignore_info.dart';

/// A lint rule that warns when the same listener callback is registered
/// multiple times without an intervening removal.
///
/// Tracks registration counts per `(target, callback)` pair while simulating
/// lifecycle and helper method execution:
///
/// * Each `addListener` or `addStatusListener` call increments the count.
/// * Each `removeListener` or `removeStatusListener` call decrements it.
/// * Adding while the count is already `1` or greater triggers a warning.
///
/// **BAD:**
/// ```dart
/// class _MyWidgetState extends State<MyWidget> {
///   @override
///   void initState() {
///     super.initState();
///     _controller.addListener(_onChanged);
///     _controller.addListener(_onChanged); // LINT: count would be 2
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

  // Lifecycle methods in execution order for State classes.
  static const _lifecycleOrder = [
    'initState',
    'didChangeDependencies',
    'didUpdateWidget',
  ];

  _Visitor(this.rule);

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    final classBody = node.body;
    if (classBody is! BlockClassBody) return;
    _analyzeBody(node, classBody);
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    _analyzeBody(node, node.body);
  }

  void _analyzeBody(AstNode declaration, BlockClassBody classBody) {
    final operationsByMethod = <String, List<_ListenerOperation>>{};
    final methodCalls = <String, List<_MethodCallInfo>>{};
    final methodBodies = <String, MethodDeclaration>{};
    final collector = _CombinedCollector(operationsByMethod, methodCalls);

    for (final member in classBody.members) {
      if (member is MethodDeclaration) {
        final methodName = member.name.lexeme;
        methodBodies[methodName] = member;

        if (methodName != 'dispose') {
          collector.currentMethod = methodName;
          member.accept(collector);
        }
      }
    }

    if (operationsByMethod.isEmpty) return;

    final didUpdateWidgetParam = methodBodies['didUpdateWidget']
        ?.parameters
        ?.parameters
        .firstOrNull
        ?.name
        ?.lexeme;

    final allOperations = operationsByMethod.values
        .expand((ops) => ops)
        .toList();

    // Early exit: count adds per normalized registration key when no local
    // helper calls exist (a helper with one add can still be called twice).
    final addCounts = <String, int>{};
    for (final op in allOperations) {
      if (op.isAdd) {
        final key = _normalizeKey(
          op,
          didUpdateWidgetParam: didUpdateWidgetParam,
        );
        addCounts[key] = (addCounts[key] ?? 0) + 1;
      }
    }
    if (methodCalls.isEmpty && addCounts.values.every((count) => count <= 1)) {
      return;
    }

    final unit = declaration.root as CompilationUnit;
    final ignoreInfo = IgnoreInfo.fromUnit(unit);
    final ruleName = DuplicateListener.code.lowerCaseName;

    if (ignoreInfo.isIgnoredForFile(ruleName)) return;

    // Build reverse call graph (who calls whom)
    final calledBy = <String, Set<String>>{};
    for (final entry in methodCalls.entries) {
      for (final call in entry.value) {
        calledBy.putIfAbsent(call.callee, () => <String>{}).add(entry.key);
      }
    }

    final lifecycleEntryPoints = <String>[];
    for (final lifecycle in _lifecycleOrder) {
      if (methodBodies.containsKey(lifecycle)) {
        lifecycleEntryPoints.add(lifecycle);
      }
    }

    final additionalEntryPoints = <String>[];
    if (lifecycleEntryPoints.isNotEmpty) {
      final reachable = <String>{};
      for (final entry in lifecycleEntryPoints) {
        _collectReachableMethods(entry, methodCalls, reachable);
      }

      // Include non-reachable public methods that directly perform operations
      // or call helpers performing operations (skipping dead private methods).
      final candidateMethods = <String>{
        ...operationsByMethod.keys,
        ...methodCalls.keys,
      };
      for (final methodName in candidateMethods) {
        if (reachable.contains(methodName) ||
            lifecycleEntryPoints.contains(methodName)) {
          continue;
        }
        final isCalledAnywhere =
            calledBy.containsKey(methodName) &&
            calledBy[methodName]!.isNotEmpty;
        if (isCalledAnywhere) continue;
        if (methodName.startsWith('_')) continue;
        final subReachable = <String>{};
        _collectReachableMethods(methodName, methodCalls, subReachable);
        if (subReachable.any(operationsByMethod.containsKey)) {
          additionalEntryPoints.add(methodName);
          reachable.addAll(subReachable);
        }
      }
      // Fallback for mutually recursive or non-root methods not yet covered.
      for (final op in allOperations) {
        final methodName = op.methodName;
        if (!reachable.contains(methodName) &&
            !lifecycleEntryPoints.contains(methodName) &&
            !additionalEntryPoints.contains(methodName)) {
          final isPrivate = methodName.startsWith('_');
          final isCalledAnywhere =
              calledBy.containsKey(methodName) &&
              calledBy[methodName]!.isNotEmpty;
          if (isPrivate && !isCalledAnywhere) continue;
          additionalEntryPoints.add(methodName);
        }
      }
    } else {
      // No lifecycle methods - find root callers (not called by any other
      // method) that can reach at least one listener operation.
      final candidateMethods = <String>{
        ...operationsByMethod.keys,
        ...methodCalls.keys,
      };
      for (final methodName in candidateMethods) {
        if (!calledBy.containsKey(methodName) ||
            calledBy[methodName]!.isEmpty) {
          final subReachable = <String>{};
          _collectReachableMethods(methodName, methodCalls, subReachable);
          if (subReachable.any(operationsByMethod.containsKey) &&
              !additionalEntryPoints.contains(methodName)) {
            additionalEntryPoints.add(methodName);
          }
        }
      }
    }

    // Map each MethodInvocation AST node to its collected _ListenerOperation.
    final opByNode = <AstNode, _ListenerOperation>{
      for (final op in allOperations) op.node: op,
    };

    final duplicates = <_ListenerOperation>{};

    if (lifecycleEntryPoints.isNotEmpty) {
      // Simulate State lifecycle methods sequentially in execution order.
      final lifecycleCounts = <String, int>{};
      for (final entryPoint in lifecycleEntryPoints) {
        _simulateMethod(
          entryPoint,
          methodBodies,
          opByNode,
          lifecycleCounts,
          <String>{},
          duplicates,
          const <String, String>{},
          didUpdateWidgetParam,
        );
      }
      // Simulate each additional public method independently starting from
      // the post-lifecycle state so independent public methods don't pollute
      // one another.
      for (final entryPoint in additionalEntryPoints) {
        _simulateMethod(
          entryPoint,
          methodBodies,
          opByNode,
          Map<String, int>.of(lifecycleCounts),
          <String>{},
          duplicates,
          const <String, String>{},
          didUpdateWidgetParam,
        );
      }
    } else {
      // Non-State class: analyze each independent public entry-point method
      // with its own fresh count map (G11).
      for (final entryPoint in additionalEntryPoints) {
        _simulateMethod(
          entryPoint,
          methodBodies,
          opByNode,
          <String, int>{},
          <String>{},
          duplicates,
          const <String, String>{},
          didUpdateWidgetParam,
        );
      }
    }

    for (final op in duplicates) {
      if (!ignoreInfo.isIgnoredAtNode(ruleName, op.node, unit)) {
        rule.reportAtNode(op.node, arguments: [op.callbackName]);
      }
    }
  }

  void _simulateMethod(
    String methodName,
    Map<String, MethodDeclaration> methodBodies,
    Map<AstNode, _ListenerOperation> opByNode,
    Map<String, int> counts,
    Set<String> visited,
    Set<_ListenerOperation> duplicates,
    Map<String, String> paramBindings,
    String? didUpdateWidgetParam,
  ) {
    if (methodName == 'dispose') return;
    final method = methodBodies[methodName];
    if (method == null) return;
    if (!visited.add(methodName)) return;

    final returns = _ReturnExits();
    final simulator = _BranchAwareSimulator(
      methodBodies: methodBodies,
      opByNode: opByNode,
      counts: counts,
      visited: visited,
      duplicates: duplicates,
      returns: returns,
      paramBindings: paramBindings,
      didUpdateWidgetParam: didUpdateWidgetParam,
      simulateMethod: _simulateMethod,
    );
    method.body.accept(simulator);

    if (!simulator.terminated) {
      if (returns.hasReturn) {
        _mergeBranchMax(counts, returns.counts);
      }
    } else if (returns.hasReturn) {
      counts
        ..clear()
        ..addAll(returns.counts);
    }

    visited.remove(methodName);
  }

  void _collectReachableMethods(
    String methodName,
    Map<String, List<_MethodCallInfo>> methodCalls,
    Set<String> reachable,
  ) {
    if (!reachable.add(methodName)) return;

    final calls = methodCalls[methodName] ?? const [];
    for (final call in calls) {
      _collectReachableMethods(call.callee, methodCalls, reachable);
    }
  }
}

String _normalizeKey(
  _ListenerOperation op, {
  String? didUpdateWidgetParam,
  Map<String, String> paramBindings = const <String, String>{},
}) {
  var normalizedTarget =
      substituteTargetBindings(op.targetName, paramBindings) ?? '';
  if (didUpdateWidgetParam != null &&
      didUpdateWidgetParam.isNotEmpty &&
      normalizedTarget.startsWith('$didUpdateWidgetParam.')) {
    normalizedTarget =
        'widget.${normalizedTarget.substring(didUpdateWidgetParam.length + 1)}';
  } else if (normalizedTarget.startsWith('oldWidget.')) {
    normalizedTarget = 'widget.${normalizedTarget.substring(10)}';
  }
  final kind = op.isStatusListener ? 'status' : 'listener';
  final keySuffix = op.scopeKey != null ? '|key:${op.scopeKey}' : '';
  final predSuffix = op.predicateKey != null ? '|pred:${op.predicateKey}' : '';
  return '$kind:$normalizedTarget.${op.callbackName}$keySuffix$predSuffix';
}

void _mergeBranchMax(Map<String, int> target, Map<String, int> branch) {
  for (final entry in branch.entries) {
    final existing = target[entry.key] ?? 0;
    if (entry.value > existing) {
      target[entry.key] = entry.value;
    }
  }
}

class _ReturnExits {
  final Map<String, int> counts = <String, int>{};
  bool hasReturn = false;

  void record(Map<String, int> branchCounts) {
    hasReturn = true;
    _mergeBranchMax(counts, branchCounts);
  }
}

bool _isDefaultSwitchMember(SwitchMember member) {
  if (member is SwitchDefault) return true;
  if (member is SwitchPatternCase) {
    final guarded = member.guardedPattern;
    if (guarded.whenClause != null) return false;
    final pattern = guarded.pattern;
    return pattern is WildcardPattern && pattern.type == null;
  }
  return false;
}

class _BranchAwareSimulator extends RecursiveAstVisitor<void> {
  final Map<String, MethodDeclaration> methodBodies;
  final Map<AstNode, _ListenerOperation> opByNode;
  final Map<String, int> counts;
  final Set<String> visited;
  final Set<_ListenerOperation> duplicates;
  final _ReturnExits returns;
  final Map<String, String> paramBindings;
  final String? didUpdateWidgetParam;
  final void Function(
    String methodName,
    Map<String, MethodDeclaration> methodBodies,
    Map<AstNode, _ListenerOperation> opByNode,
    Map<String, int> counts,
    Set<String> visited,
    Set<_ListenerOperation> duplicates,
    Map<String, String> paramBindings,
    String? didUpdateWidgetParam,
  )
  simulateMethod;
  bool terminated = false;

  _BranchAwareSimulator({
    required this.methodBodies,
    required this.opByNode,
    required this.counts,
    required this.visited,
    required this.duplicates,
    required this.returns,
    required this.paramBindings,
    required this.didUpdateWidgetParam,
    required this.simulateMethod,
  });

  _BranchAwareSimulator _fork(Map<String, int> branchCounts) =>
      _BranchAwareSimulator(
        methodBodies: methodBodies,
        opByNode: opByNode,
        counts: branchCounts,
        visited: visited,
        duplicates: duplicates,
        returns: returns,
        paramBindings: paramBindings,
        didUpdateWidgetParam: didUpdateWidgetParam,
        simulateMethod: simulateMethod,
      );

  @override
  void visitBlock(Block node) {
    for (final stmt in node.statements) {
      if (terminated) break;
      stmt.accept(this);
    }
  }

  @override
  void visitReturnStatement(ReturnStatement node) {
    node.expression?.accept(this);
    if (!terminated) {
      returns.record(counts);
      terminated = true;
    }
  }

  @override
  void visitThrowExpression(ThrowExpression node) {
    node.expression.accept(this);
    terminated = true;
  }

  @override
  void visitRethrowExpression(RethrowExpression node) {
    terminated = true;
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Isolate nested closures so return/throw inside them never terminates the
    // enclosing method or pollutes its _ReturnExits.
    final nestedCounts = Map<String, int>.of(counts);
    final nestedSim = _BranchAwareSimulator(
      methodBodies: methodBodies,
      opByNode: opByNode,
      counts: nestedCounts,
      visited: visited,
      duplicates: duplicates,
      returns: _ReturnExits(),
      paramBindings: paramBindings,
      didUpdateWidgetParam: didUpdateWidgetParam,
      simulateMethod: simulateMethod,
    );
    node.body.accept(nestedSim);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    visitFunctionExpression(node.functionExpression);
  }

  @override
  void visitTryStatement(TryStatement node) {
    final beforeCounts = Map<String, int>.of(counts);
    final tryCounts = Map<String, int>.of(counts);
    final trySim = _fork(tryCounts);
    node.body.accept(trySim);

    final merged = <String, int>{};
    var hasAnyNonTerminating = false;
    if (!trySim.terminated) {
      hasAnyNonTerminating = true;
      _mergeBranchMax(merged, tryCounts);
    }

    for (final clause in node.catchClauses) {
      final catchCounts = Map<String, int>.of(beforeCounts);
      final catchSim = _fork(catchCounts);
      clause.body.accept(catchSim);
      if (!catchSim.terminated) {
        hasAnyNonTerminating = true;
        _mergeBranchMax(merged, catchCounts);
      }
    }

    final finallyBlock = node.finallyBlock;
    if (finallyBlock != null) {
      if (hasAnyNonTerminating) {
        final finallySim = _fork(merged);
        finallyBlock.accept(finallySim);
        if (finallySim.terminated) {
          hasAnyNonTerminating = false;
        }
      } else {
        // Still inspect finally for duplicates even when try/catch terminated.
        final finallyCounts = Map<String, int>.of(beforeCounts);
        finallyBlock.accept(_fork(finallyCounts));
      }
    }

    if (!hasAnyNonTerminating) {
      terminated = true;
      return;
    }

    counts
      ..clear()
      ..addAll(merged);
  }

  @override
  void visitForStatement(ForStatement node) {
    node.forLoopParts.accept(this);
    if (terminated) return;
    final bodyCounts = Map<String, int>.of(counts);
    final bodySim = _fork(bodyCounts);
    node.body.accept(bodySim);
    if (!bodySim.terminated) {
      _mergeBranchMax(counts, bodyCounts);
    }
  }

  @override
  void visitWhileStatement(WhileStatement node) {
    node.condition.accept(this);
    if (terminated) return;
    final bodyCounts = Map<String, int>.of(counts);
    final bodySim = _fork(bodyCounts);
    node.body.accept(bodySim);
    if (!bodySim.terminated) {
      _mergeBranchMax(counts, bodyCounts);
    }
  }

  @override
  void visitDoStatement(DoStatement node) {
    final bodyCounts = Map<String, int>.of(counts);
    final bodySim = _fork(bodyCounts);
    node.body.accept(bodySim);
    if (!bodySim.terminated) {
      node.condition.accept(bodySim);
      if (!bodySim.terminated) {
        _mergeBranchMax(counts, bodyCounts);
      }
    }
  }

  @override
  void visitIfElement(IfElement node) {
    node.expression.accept(this);
    if (terminated) return;

    final thenCounts = Map<String, int>.of(counts);
    final thenSim = _fork(thenCounts);
    node.thenElement.accept(thenSim);

    final elseCounts = Map<String, int>.of(counts);
    final elseSim = _fork(elseCounts);
    node.elseElement?.accept(elseSim);

    if (thenSim.terminated && elseSim.terminated) {
      terminated = true;
      return;
    }
    counts.clear();
    if (!thenSim.terminated) _mergeBranchMax(counts, thenCounts);
    if (!elseSim.terminated) _mergeBranchMax(counts, elseCounts);
  }

  @override
  void visitForElement(ForElement node) {
    node.forLoopParts.accept(this);
    if (terminated) return;
    final bodyCounts = Map<String, int>.of(counts);
    final bodySim = _fork(bodyCounts);
    node.body.accept(bodySim);
    if (!bodySim.terminated) {
      _mergeBranchMax(counts, bodyCounts);
    }
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final op = node.operator.lexeme;
    if (op == '??' || op == '&&' || op == '||') {
      node.leftOperand.accept(this);
      if (terminated) return;
      final rightCounts = Map<String, int>.of(counts);
      final rightSim = _fork(rightCounts);
      node.rightOperand.accept(rightSim);
      if (!rightSim.terminated) {
        _mergeBranchMax(counts, rightCounts);
      }
      return;
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    node.expression.accept(this);
    if (terminated) return;

    final thenCounts = Map<String, int>.of(counts);
    final thenSim = _fork(thenCounts);
    node.thenStatement.accept(thenSim);

    final elseCounts = Map<String, int>.of(counts);
    final elseSim = _fork(elseCounts);
    final elseStmt = node.elseStatement;
    if (elseStmt != null) {
      elseStmt.accept(elseSim);
    }

    if (thenSim.terminated && elseSim.terminated) {
      terminated = true;
      return;
    }
    counts.clear();
    if (!thenSim.terminated) _mergeBranchMax(counts, thenCounts);
    if (!elseSim.terminated) _mergeBranchMax(counts, elseCounts);
  }

  @override
  void visitConditionalExpression(ConditionalExpression node) {
    node.condition.accept(this);
    if (terminated) return;

    final thenCounts = Map<String, int>.of(counts);
    final thenSim = _fork(thenCounts);
    node.thenExpression.accept(thenSim);

    final elseCounts = Map<String, int>.of(counts);
    final elseSim = _fork(elseCounts);
    node.elseExpression.accept(elseSim);

    if (thenSim.terminated && elseSim.terminated) {
      terminated = true;
      return;
    }
    counts.clear();
    if (!thenSim.terminated) _mergeBranchMax(counts, thenCounts);
    if (!elseSim.terminated) _mergeBranchMax(counts, elseCounts);
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    node.expression.accept(this);
    if (terminated) return;

    final baseCounts = Map<String, int>.of(counts);
    final merged = <String, int>{};
    var hasDefault = false;
    var hasAnyNonTerminating = false;

    for (final member in node.members) {
      if (_isDefaultSwitchMember(member)) hasDefault = true;
      if (member.statements.isEmpty) continue;
      final branchCounts = Map<String, int>.of(baseCounts);
      final branchSim = _fork(branchCounts);
      for (final stmt in member.statements) {
        if (branchSim.terminated) break;
        stmt.accept(branchSim);
      }
      if (!branchSim.terminated) {
        hasAnyNonTerminating = true;
        _mergeBranchMax(merged, branchCounts);
      }
    }

    if (!hasDefault) {
      hasAnyNonTerminating = true;
      _mergeBranchMax(merged, baseCounts);
    }

    if (!hasAnyNonTerminating) {
      terminated = true;
      return;
    }

    counts
      ..clear()
      ..addAll(merged);
  }

  @override
  void visitSwitchExpression(SwitchExpression node) {
    node.expression.accept(this);
    if (terminated) return;

    final baseCounts = Map<String, int>.of(counts);
    final merged = <String, int>{};
    var hasAnyNonTerminating = false;

    for (final c in node.cases) {
      final branchCounts = Map<String, int>.of(baseCounts);
      final branchSim = _fork(branchCounts);
      c.expression.accept(branchSim);
      if (!branchSim.terminated) {
        hasAnyNonTerminating = true;
        _mergeBranchMax(merged, branchCounts);
      }
    }

    if (node.cases.isEmpty) {
      hasAnyNonTerminating = true;
      _mergeBranchMax(merged, baseCounts);
    }

    if (!hasAnyNonTerminating) {
      terminated = true;
      return;
    }

    counts
      ..clear()
      ..addAll(merged);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (terminated) return;
    // Visit target and arguments before applying this invocation's effect.
    node.target?.accept(this);
    if (terminated) return;
    node.argumentList.accept(this);
    if (terminated) return;

    final op = opByNode[node];
    if (op != null) {
      final key = _normalizeKey(
        op,
        didUpdateWidgetParam: didUpdateWidgetParam,
        paramBindings: paramBindings,
      );
      if (op.isAdd) {
        final currentCount = counts[key] ?? 0;
        if (currentCount > 0) {
          duplicates.add(op);
        }
        counts[key] = currentCount + 1;
      } else {
        final currentCount = counts[key] ?? 0;
        if (currentCount > 0) {
          counts[key] = currentCount - 1;
        }
      }
    }

    final realTarget = node.realTarget;
    if (realTarget == null || realTarget is ThisExpression) {
      final calleeName = node.methodName.name;
      final calleeBindings = _buildCalleeBindings(calleeName, node);
      simulateMethod(
        calleeName,
        methodBodies,
        opByNode,
        counts,
        visited,
        duplicates,
        calleeBindings,
        didUpdateWidgetParam,
      );
    }
  }

  Map<String, String> _buildCalleeBindings(
    String calleeName,
    MethodInvocation call,
  ) {
    final callee = methodBodies[calleeName];
    final params = callee?.parameters?.parameters;
    if (params == null || params.isEmpty) return const <String, String>{};

    final args = call.argumentList.arguments;
    if (args.isEmpty) return const <String, String>{};

    final bindings = <String, String>{};
    var positionalIdx = 0;
    for (final arg in args) {
      if (arg is NamedExpression) {
        final bound = substituteTargetBindings(
          getTargetName(arg.expression),
          paramBindings,
        );
        if (bound != null) {
          bindings[arg.name.label.name] = bound;
        }
      } else {
        if (positionalIdx < params.length) {
          final paramName = params[positionalIdx].name?.lexeme;
          final bound = substituteTargetBindings(
            getTargetName(arg),
            paramBindings,
          );
          if (paramName != null && bound != null) {
            bindings[paramName] = bound;
          }
        }
        positionalIdx++;
      }
    }
    return bindings;
  }
}

// Represents an add or remove listener operation.
class _ListenerOperation {
  final String? targetName;
  final String callbackName;
  final bool isStatusListener;
  final String? scopeKey;
  final String? predicateKey;
  final String methodName;
  final int offset;
  final AstNode node;
  final bool isAdd;

  _ListenerOperation({
    required this.targetName,
    required this.callbackName,
    required this.isStatusListener,
    required this.scopeKey,
    required this.predicateKey,
    required this.methodName,
    required this.offset,
    required this.node,
    required this.isAdd,
  });
}

// Information about a method call.
class _MethodCallInfo {
  final String callee;
  final int offset;

  _MethodCallInfo(this.callee, this.offset);
}

// Combined visitor to collect both listener operations and method calls in one
// pass.
class _CombinedCollector extends RecursiveAstVisitor<void> {
  final Map<String, List<_ListenerOperation>> operationsByMethod;
  final Map<String, List<_MethodCallInfo>> methodCalls;
  String currentMethod = '';

  _CombinedCollector(this.operationsByMethod, this.methodCalls);

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final invocationName = node.methodName.name;
    final realTarget = node.realTarget;

    final isAdd =
        invocationName == 'addListener' ||
        invocationName == 'addStatusListener';
    final isRemove =
        invocationName == 'removeListener' ||
        invocationName == 'removeStatusListener';

    if (isAdd || isRemove) {
      final args = node.argumentList.arguments;
      if (args.isNotEmpty) {
        final callback = args.first;
        String? callbackName;

        if (callback is SimpleIdentifier) {
          callbackName = callback.name;
        } else if (callback is PrefixedIdentifier) {
          callbackName = callback.identifier.name;
        } else if (callback is PropertyAccess) {
          callbackName = callback.propertyName.name;
        }

        String? scopeKey;
        String? predicateKey;
        for (var i = 1; i < args.length; i++) {
          final arg = args[i];
          if (arg is NamedExpression) {
            final name = arg.name.label.name;
            if (name == 'key') {
              scopeKey = arg.expression.toSource().replaceAll(
                RegExp(r'\s+'),
                '',
              );
            } else if (name == 'predicate') {
              predicateKey = arg.expression.toSource().replaceAll(
                RegExp(r'\s+'),
                '',
              );
            }
          }
        }

        if (callbackName != null) {
          operationsByMethod
              .putIfAbsent(currentMethod, () => <_ListenerOperation>[])
              .add(
                _ListenerOperation(
                  targetName: resolveInvocationTargetName(node),
                  callbackName: callbackName,
                  isStatusListener:
                      invocationName == 'addStatusListener' ||
                      invocationName == 'removeStatusListener',
                  scopeKey: scopeKey,
                  predicateKey: predicateKey,
                  methodName: currentMethod,
                  offset: node.offset,
                  node: node,
                  isAdd: isAdd,
                ),
              );
        }
      }
    }

    if (realTarget == null || realTarget is ThisExpression) {
      methodCalls
          .putIfAbsent(currentMethod, () => <_MethodCallInfo>[])
          .add(_MethodCallInfo(invocationName, node.offset));
    }

    super.visitMethodInvocation(node);
  }
}
