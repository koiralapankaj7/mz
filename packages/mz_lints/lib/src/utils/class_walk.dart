import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

import 'package:mz_lints/src/utils/disposable_utils.dart';
import 'package:mz_lints/src/utils/tracked_object.dart';

/// One `addListener` or `removeListener` call met by a [ClassWalk].
class ListenerCall {
  /// Creates a [ListenerCall].
  ListenerCall({
    required this.node,
    required this.objects,
    required this.callback,
    required this.callbackOf,
    required this.isStatusListener,
    required this.scope,
    required this.isCertain,
    required this.isInLifecycle,
  });

  /// The name reported for a listener written in place.
  static const closure = '<closure>';

  /// The call itself.
  final MethodInvocation node;

  /// What the listener is added to or removed from.
  final TrackedObjects objects;

  /// The name of the listener.
  final String callback;

  /// What the listener is a method of, empty for a method of the class.
  final TrackedObjects callbackOf;

  /// Whether this is an `addStatusListener` or `removeStatusListener`.
  final bool isStatusListener;

  /// The `key` and `predicate` the listener is registered under.
  final String scope;

  /// Whether nothing but a null check of the target can skip this call.
  final bool isCertain;

  /// Whether a lifecycle method leads to this call.
  final bool isInLifecycle;

  /// Whether [other] is this call once more, doing the same.
  bool isRepeatedBy(ListenerCall other) =>
      callback == other.callback &&
      scope == other.scope &&
      isCertain == other.isCertain &&
      isInLifecycle == other.isInLifecycle &&
      _isEqualList(objects, other.objects) &&
      _isEqualList(callbackOf, other.callbackOf);

  /// Whether [other] names the same listener.
  bool isSameListener(ListenerCall other) =>
      callback == other.callback &&
      isStatusListener == other.isStatusListener &&
      (callbackOf.isEmpty && other.callbackOf.isEmpty ||
          callbackOf.any((o) => other.callbackOf.any(o.isMaybe)));
}

/// Follows what the methods of a class do to the objects it works with.
///
/// The walk runs through the fields, the lifecycle methods in the order the
/// framework calls them and what they call, then through the methods nobody
/// calls. Every field, local, parameter and getter is looked up for the object
/// it holds at that point, so rules compare objects and not spellings.
class ClassWalk extends RecursiveAstVisitor<TrackedObjects> {
  /// The walk through [body], which all rules share.
  factory ClassWalk.of(BlockClassBody body) =>
      _walks[body] ??= ClassWalk._(body);

  ClassWalk._(BlockClassBody body) {
    for (final member in body.members) {
      if (member is FieldDeclaration) {
        for (final variable in member.fields.variables) {
          (member.isStatic ? _statics : fields)[variable.name.lexeme] =
              variable;
          _calls.addMember(variable.name.lexeme, variable.initializer);
        }
      } else if (member is ConstructorDeclaration) {
        _constructors.add(member);
      } else if (member is MethodDeclaration) {
        final body = member.body;
        if (body is EmptyFunctionBody || body is NativeFunctionBody) continue;
        (member.isSetter ? _setters : _methods)[member.name.lexeme] = member;
        body.accept(_calls..caller = member.name.lexeme);
        _calls.addMember(member.name.lexeme, body);
      }
    }
    _live();
    _end();
  }

  static final _walks = Expando<ClassWalk>();

  static const _lifecycle = [
    'initState',
    'didChangeDependencies',
    'didUpdateWidget',
    'build',
  ];
  static const _endOfLife = {'dispose', 'disposeSync', 'close'};
  static const _wrappers = {
    'values',
    'entries',
    'reversed',
    'nonNulls',
  };

  /// The instance fields the class declares, by name.
  final fields = <String, VariableDeclaration>{};

  final _statics = <String, VariableDeclaration>{};
  final _constructors = <ConstructorDeclaration>[];
  final _methods = <String, MethodDeclaration>{};
  final _setters = <String, MethodDeclaration>{};
  final _calls = _OwnCalls();

  final _self = TrackedObject();
  final _symbols = <Object, TrackedObject>{};
  final _unnamed = <String, ({int entry, TrackedObject object})>{};
  final _heldBy = <String, Set<TrackedObject>>{};
  final _handedOver = <TrackedObject>[];
  final _listenerCalls = <AstNode, List<ListenerCall>>{};

  _State _state = _State({}, {}, []);
  _Frame _frame = _Frame();
  bool _isTerminated = false;
  final _running = <AstNode>{};
  final _runs = <AstNode, List<_Run>>{};
  final _unfinished = <_Run>[];
  int _changes = 0;
  final _cascades = <TrackedObjects>[];
  final _literalKeys = <TrackedObjects>[];
  // What each enclosing condition says about null, null for any other one.
  final _conditions = <_NullCheck?>[];
  Set<_Unsettled> _unsettled = {};

  int _entry = 0;
  bool _isInLifecycle = false;
  bool _isRepeated = false;
  bool _isUncalled = false;
  bool _isEnding = false;

  /// The listeners added before `dispose()`.
  final added = <ListenerCall>{};

  /// Every `removeListener` call of the class.
  final removed = <ListenerCall>{};

  /// The `removeListener` calls `dispose()` leads to.
  final removedAtEnd = <ListenerCall>{};

  /// The additions of a listener that can still be registered, by call.
  final repeated = <MethodInvocation, ListenerCall>{};

  /// What `dispose()` leads to the end of.
  final ended = <TrackedObject>{};

  /// What `dispose()` leads to the end of only under some condition.
  final endedSometimes = <TrackedObject>{};

  final _endedEarlier = <TrackedObject>{};

  /// What the class makes for each of its fields, with the place it is made at.
  final madeFor = <String, List<({TrackedObject object, AstNode node})>>{};

  /// Whether `dispose()` leads to the end of [object], at least sometimes.
  bool isDisposed(TrackedObject object) =>
      object.isEndedBy({...ended, ...endedSometimes});

  /// Whether [object] no longer needs the class to let go of it.
  bool isEnded(TrackedObject object) {
    if (object.isEndedBy(ended)) return true;
    if (!object.isCreated) return false;
    if (isDisposed(object)) return true;
    return object.holder == null &&
        (object.isEndedBy(_endedEarlier) || object.keepers.any(isDisposed));
  }

  /// Whether [field] can hold something the class did not make.
  bool canBeGiven(String field) =>
      _heldBy[field]?.any(
        (held) => held.withElements.any((o) => !o.isCreated),
      ) ??
      false;

  // Order of events -----------------------------------------------------------

  void _live() {
    _isInLifecycle = true;
    _begin();
    fields.keys.forEach(_member);
    _isInLifecycle = false;
    _constructors.forEach(_enterApart);
    _isInLifecycle = true;
    for (final name in _lifecycle) {
      final method = _methods[name];
      if (method == null) continue;
      _enterLifecycle(method);
      if (name == 'initState') continue;
      _isRepeated = true;
      _apart(() => _enterLifecycle(method));
      _isRepeated = false;
    }
    // A state that moves in the tree leaves its place before it comes back.
    _apart(() {
      for (final name in const ['deactivate', 'activate']) {
        if (_methods[name] case final method?) _enterLifecycle(method);
      }
    });
    _isInLifecycle = false;

    final hasLifecycle = _lifecycle.take(3).any(_methods.containsKey);
    bool isDead(String name) => hasLifecycle && name.startsWith('_');
    for (final asRoot in [true, false]) {
      for (final MapEntry(key: name, value: method) in _methods.entries) {
        if (name == 'dispose' || _frame.entered.contains(name)) continue;
        final isCalled = _calls.callersOf(name).isNotEmpty;
        if (asRoot && (isCalled || isDead(name))) continue;
        _isUncalled = !isCalled && isDead(name);
        _enterApart(method);
        _isUncalled = false;
      }
    }
    _setters.values.forEach(_enterApart);
  }

  void _end() {
    _isEnding = true;
    _begin();
    for (final MapEntry(key: name, value: objects) in _heldBy.entries) {
      _state.places[name] = {
        ...objects,
        ?_symbols[name],
      }.toList();
    }
    for (final object in _handedOver) {
      final run = object.invoke;
      run == null ? _endAll([object]) : run(_noArguments);
    }
    for (final name in const ['deactivate', 'dispose']) {
      final method = _methods[name];
      if (method != null) _run(method.body, method.parameters, _noArguments);
    }
  }

  void _enterLifecycle(MethodDeclaration method) {
    var arguments = _noArguments;
    if (method.name.lexeme == 'didUpdateWidget') {
      final old = _member('widget');
      _state.places['widget'] = [
        TrackedObject()..predecessors.addAll(old),
      ];
      arguments = (positional: [old], named: const {});
    }
    _enter(method.body, method.parameters, arguments);
    _frame.entered.add(method.name.lexeme);
  }

  void _enterApart(Declaration member) {
    _apart(() {
      switch (member) {
        case MethodDeclaration():
          _enter(member.body, member.parameters, _noArguments);
        case ConstructorDeclaration():
          for (final initializer in member.initializers) {
            initializer.accept(this);
          }
          _enter(member.body, member.parameters, _noArguments);
      }
    });
  }

  void _enter(
    FunctionBody body,
    FormalParameterList? parameters,
    TrackedArguments arguments,
  ) {
    _begin();
    _run(body, parameters, arguments);
    _settle();
  }

  void _begin() {
    _entry++;
    _runs.clear();
  }

  /// Runs [action] without a trace in what follows it.
  void _apart(void Function() action) {
    final (state, isTerminated, unsettled) = (
      _state,
      _isTerminated,
      _unsettled,
    );
    _state = state.copy();
    _unsettled = {};
    _isTerminated = false;
    action();
    _settle();
    _state = state;
    _unsettled = unsettled;
    _isTerminated = isTerminated;
  }

  // Functions -----------------------------------------------------------------

  static const TrackedArguments _noArguments = (positional: [], named: {});

  /// Runs [body] from the present state and returns what it returns.
  TrackedObjects? _run(
    FunctionBody body,
    FormalParameterList? parameters,
    TrackedArguments arguments,
  ) {
    if (!_running.add(body)) {
      _unfinished.lastOrNull?.addCut(body, arguments);
      return null;
    }
    final outer = _frame;
    final depth = _conditions.length;
    _conditions.addAll(outer.earlyReturns);
    _frame = _Frame(entered: outer.entered, depth: _conditions.length);
    _bind(parameters, arguments);

    body.accept(this);

    final ends = [..._frame.exits, if (!_isTerminated) _state];
    if (ends.isNotEmpty) _state = _State.merged(ends);
    _isTerminated = false;
    final result = _frame.result;
    _conditions.length = depth;
    _frame = outer;
    _running.remove(body);
    return result;
  }

  void _bind(FormalParameterList? parameters, TrackedArguments arguments) {
    var index = 0;
    for (final parameter in parameters?.parameters ?? const []) {
      final formal = parameter as FormalParameter;
      final element = formal.declaredFragment?.element;
      final value = formal.isNamed
          ? arguments.named[formal.name?.lexeme]
          : arguments.positional.elementAtOrNull(index++);
      if (element == null) continue;
      if (value == null) {
        _state.locals.remove(element);
      } else {
        _state.locals[element] = value;
      }
    }
  }

  /// Runs [method] of the class.
  ///
  /// A run that starts from what an earlier one started from does the same
  /// again, so the walk goes on from where that one ended.
  TrackedObjects? _call(MethodDeclaration method, TrackedArguments arguments) {
    _frame.entered.add(method.name.lexeme);
    final reached = _calls.reachedFrom(method.name.lexeme);
    final run = _Run(
      before: _state.copy(),
      arguments: arguments,
      conditions: _pathConditions,
      running: {
        for (final node in _running)
          if (reached.contains(_calls.memberOf(node))) node,
      },
      start: TrackedObject.count,
    );
    final known = _runs[method.body]?.where((r) => _isRepeat(r, run));
    if (known?.firstOrNull case final earlier?) {
      _state.become(earlier.after);
      _unsettled.addAll(earlier.unsettled);
      _unfinished.lastOrNull?.addCuts(earlier);
      return earlier.value;
    }

    final changes = _changes;
    final unsettled = {..._unsettled};
    _unfinished.add(run);
    final value = _run(method.body, method.parameters, arguments);
    _unfinished.removeLast();
    run
      ..value = value
      ..after = _state.copy()
      ..unsettled = _unsettled.difference(unsettled)
      ..isIdle = changes == _changes;
    _unfinished.lastOrNull?.addCuts(run);
    if (!run.isStale) (_runs[method.body] ??= []).add(run);
    return value;
  }

  bool _isRepeat(_Run earlier, _Run run) =>
      earlier.isFromSame(run) &&
      (_isEqualSet(earlier.running, run.running) ||
          earlier.isIdle && _isIdleStill(earlier, {}));

  /// Whether [run], which changed nothing, had nothing to change either where
  /// it met a function that was still running then.
  bool _isIdleStill(_Run run, Set<_Run> seen) =>
      !seen.add(run) ||
      run.cuts.every(
        (cut) =>
            _running.contains(cut.body) ||
            (_runs[cut.body] ?? const []).any(
              (other) =>
                  other.isIdle &&
                  _isSameArguments(other.arguments, cut.arguments) &&
                  _isEqualList(other.conditions, run.conditions) &&
                  other.before.isSameAs(run.before) &&
                  _isIdleStill(other, seen),
            ),
      );

  /// Notes that [object] is no longer what the runs since it was made have
  /// seen.
  void _touch(TrackedObject object) {
    _changes++;
    bool isOutdated(_Run run) => run.start >= object.birth;
    for (final runs in _runs.values) {
      runs.removeWhere(isOutdated);
    }
    for (final run in _unfinished) {
      run.isStale |= isOutdated(run);
    }
  }

  void _put(String member, TrackedObjects value) {
    final before = _state.places[member];
    if (before == null || !_isEqualList(before, value)) _changes++;
    _state.places[member] = value;
  }

  void _addPart(TrackedObject object, String name, TrackedObjects value) {
    if (object.addPart(name, value)) _touch(object);
  }

  TrackedObjects? _invoke(
    Iterable<TrackedObject> functions,
    TrackedArguments arguments,
  ) {
    TrackedObjects? result;
    for (final function in functions) {
      final value = function.invoke?.call(arguments);
      if (value != null) result = [...?result, ...value];
    }
    return result;
  }

  TrackedObject _closure(FunctionExpression node) {
    final captured = _state.locals;
    return TrackedObject(
      invoke: (arguments) {
        for (final MapEntry(:key, :value) in captured.entries) {
          _state.locals.putIfAbsent(key, () => value);
        }
        return _run(node.body, node.parameters, arguments);
      },
    );
  }

  ({TrackedArguments values, List<FunctionExpression> closures}) _arguments(
    ArgumentList list,
  ) {
    final positional = <TrackedObjects?>[];
    final named = <String, TrackedObjects?>{};
    final closures = <FunctionExpression>[];
    TrackedObjects? evaluate(Expression argument) {
      if (argument is FunctionExpression) {
        closures.add(argument);
        return [_closure(argument)];
      }
      return argument.accept(this);
    }

    for (final argument in list.arguments) {
      final value = evaluate(argument.argumentExpression);
      if (argument is NamedArgument) {
        named[argument.name.lexeme] = value;
      } else {
        positional.add(value);
      }
    }
    return (
      values: (positional: positional, named: named),
      closures: closures,
    );
  }

  void _runLater(Iterable<FunctionExpression> closures) =>
      closures.forEach(visitFunctionExpression);

  @override
  TrackedObjects? visitFunctionExpression(FunctionExpression node) {
    _conditions.add(null);
    _apart(() => _run(node.body, node.parameters, _noArguments));
    _conditions.removeLast();
    return [_closure(node)];
  }

  @override
  TrackedObjects? visitFunctionDeclaration(FunctionDeclaration node) {
    final value = visitFunctionExpression(node.functionExpression);
    final element = node.declaredFragment?.element;
    if (element != null && value != null) _state.locals[element] = value;
    return null;
  }

  @override
  TrackedObjects? visitFunctionExpressionInvocation(
    FunctionExpressionInvocation node,
  ) {
    final function = node.function;
    final functions = switch (_unwrap(function)) {
      final FunctionExpression closure => [_closure(closure)],
      _ => function.accept(this),
    };
    final arguments = _arguments(node.argumentList);
    _runLater(arguments.closures);
    return _invoke(functions ?? const [], arguments.values);
  }

  @override
  TrackedObjects? visitExpressionFunctionBody(ExpressionFunctionBody node) {
    _frame.result = _value(node.expression);
    return null;
  }

  // Statements ----------------------------------------------------------------

  @override
  TrackedObjects? visitBlock(Block node) {
    for (final statement in node.statements) {
      if (_isTerminated) break;
      statement.accept(this);
    }
    return null;
  }

  @override
  TrackedObjects? visitReturnStatement(ReturnStatement node) {
    final expression = node.expression;
    if (expression != null) {
      _frame.result = [...?_frame.result, ..._value(expression)];
    }
    final conditions = _conditions.length - _frame.depth;
    if (conditions > 0) {
      final check = conditions == 1 ? _conditions.last : null;
      _frame.earlyReturns.add(check == null ? null : _opposite(check));
    }
    _frame.exits.add(_state);
    _isTerminated = true;
    return null;
  }

  @override
  TrackedObjects? visitThrowExpression(ThrowExpression node) {
    node.expression.accept(this);
    _isTerminated = true;
    return null;
  }

  @override
  TrackedObjects? visitRethrowExpression(RethrowExpression node) {
    _isTerminated = true;
    return null;
  }

  /// Runs each of [branches] from here and goes on from where any can end.
  ///
  /// A `check` tells which objects the condition compares with null, and
  /// whether they are null in that branch.
  TrackedObjects _either(
    List<({_NullCheck? check, TrackedObjects? Function() run})> branches,
  ) {
    final start = _state;
    final ends = <_State>[];
    final values = <TrackedObject>{};
    for (final (:check, :run) in branches) {
      _state = start.copy();
      _isTerminated = false;
      _conditions.add(check);
      if (check != null && check.isNull) _forgetAbsent(check.objects);
      values.addAll(run() ?? const []);
      _conditions.removeLast();
      if (!_isTerminated) ends.add(_state);
    }
    _isTerminated = ends.isEmpty;
    _state = ends.isEmpty ? start : _State.merged(ends);
    return values.toList();
  }

  // Nothing is registered on what is null.
  void _forgetAbsent(Set<TrackedObject> absent) {
    _unregister((r) => r.objects.any(absent.contains));
  }

  _NullCheck? _nullCheck(Expression condition) {
    final expression = _unwrap(condition);
    if (expression is PrefixExpression && expression.operator.lexeme == '!') {
      final check = _nullCheck(expression.operand);
      return check == null ? null : _opposite(check);
    }
    if (expression is BinaryExpression) {
      final operator = expression.operator.lexeme;
      final left = expression.leftOperand;
      final right = expression.rightOperand;
      if (operator == '==' || operator == '!=') {
        final Expression operand;
        if (right is NullLiteral) {
          operand = left;
        } else if (left is NullLiteral) {
          operand = right;
        } else {
          return null;
        }
        return (objects: _path(_value(operand)), isNull: operator == '==');
      }
    }
    if (expression is SimpleIdentifier) {
      final body = _getter(expression.name)?.body;
      if (body is ExpressionFunctionBody && _running.add(body)) {
        final check = _nullCheck(body.expression);
        _running.remove(body);
        return check;
      }
    }
    return null;
  }

  _NullCheck _opposite(_NullCheck check) =>
      (objects: check.objects, isNull: !check.isNull);

  Set<TrackedObject> _path(TrackedObjects objects) => {
    for (final object in objects)
      for (TrackedObject? o = object; o != null; o = o.owner) o,
  };

  ({_NullCheck? whenTrue, _NullCheck? whenFalse}) _condition(
    Expression expression,
    CaseClause? caseClause,
  ) {
    if (caseClause != null) {
      final value = _value(expression);
      final pattern = caseClause.guardedPattern.pattern;
      _bindPattern(pattern, value);
      caseClause.guardedPattern.whenClause?.accept(this);
      if (pattern is! NullCheckPattern) return _unchecked;
      return _checked((objects: _path(value), isNull: false));
    }
    final check = _nullCheck(expression);
    if (check != null) return _checked(check);
    expression.accept(this);
    return _unchecked;
  }

  static const ({_NullCheck? whenTrue, _NullCheck? whenFalse}) _unchecked = (
    whenTrue: null,
    whenFalse: null,
  );

  ({_NullCheck? whenTrue, _NullCheck? whenFalse}) _checked(_NullCheck check) =>
      (
        whenTrue: check,
        whenFalse: _opposite(check),
      );

  bool _isAlwaysMatched(DartPattern pattern) => switch (pattern) {
    DeclaredVariablePattern(:final type) => type == null,
    WildcardPattern(:final type) => type == null,
    ParenthesizedPattern(:final pattern) => _isAlwaysMatched(pattern),
    LogicalAndPattern(:final leftOperand, :final rightOperand) =>
      _isAlwaysMatched(leftOperand) && _isAlwaysMatched(rightOperand),
    LogicalOrPattern(:final leftOperand, :final rightOperand) =>
      _isAlwaysMatched(leftOperand) || _isAlwaysMatched(rightOperand),
    _ => false,
  };

  bool _alwaysMatches(CaseClause? clause) =>
      clause != null &&
      clause.guardedPattern.whenClause == null &&
      _isAlwaysMatched(clause.guardedPattern.pattern);

  @override
  TrackedObjects? visitIfStatement(IfStatement node) {
    final condition = _condition(node.expression, node.caseClause);
    if (_alwaysMatches(node.caseClause)) {
      node.thenStatement.accept(this);
      return null;
    }
    _either([
      (
        check: condition.whenTrue,
        run: () => node.thenStatement.accept(this),
      ),
      (
        check: condition.whenFalse,
        run: () => node.elseStatement?.accept(this),
      ),
    ]);
    return null;
  }

  @override
  TrackedObjects? visitIfElement(IfElement node) {
    final condition = _condition(node.expression, node.caseClause);
    if (_alwaysMatches(node.caseClause)) {
      return node.thenElement.accept(this);
    }
    return _either([
      (
        check: condition.whenTrue,
        run: () => node.thenElement.accept(this),
      ),
      (
        check: condition.whenFalse,
        run: () => node.elseElement?.accept(this),
      ),
    ]);
  }

  @override
  TrackedObjects? visitConditionalExpression(ConditionalExpression node) {
    final condition = _condition(node.condition, null);
    return _either([
      (check: condition.whenTrue, run: () => _value(node.thenExpression)),
      (check: condition.whenFalse, run: () => _value(node.elseExpression)),
    ]);
  }

  @override
  TrackedObjects? visitSwitchStatement(SwitchStatement node) {
    final value = _value(node.expression);
    var isExhaustive = false;
    final branches = <({_NullCheck? check, TrackedObjects? Function() run})>[];
    for (final member in node.members) {
      GuardedPattern? guarded;
      if (member is SwitchPatternCase) guarded = member.guardedPattern;
      final pattern = guarded?.pattern;
      isExhaustive |=
          member is SwitchDefault ||
          (pattern != null &&
              guarded?.whenClause == null &&
              _isAlwaysMatched(pattern));
      if (member.statements.isEmpty) continue;
      branches.add((
        check: null,
        run: () {
          if (pattern != null) _bindPattern(pattern, value);
          for (final statement in member.statements) {
            if (!_isTerminated) statement.accept(this);
          }
          return null;
        },
      ));
    }
    if (!isExhaustive) branches.add((check: null, run: () => null));
    _either(branches);
    return null;
  }

  @override
  TrackedObjects? visitSwitchExpression(SwitchExpression node) {
    final value = _value(node.expression);
    return _either([
      for (final branch in node.cases)
        (
          check: null,
          run: () {
            _bindPattern(branch.guardedPattern.pattern, value);
            return _value(branch.expression);
          },
        ),
    ]);
  }

  @override
  TrackedObjects? visitTryStatement(TryStatement node) {
    _either([
      (check: null, run: () => node.body.accept(this)),
      for (final clause in node.catchClauses)
        (check: null, run: () => clause.body.accept(this)),
    ]);
    final isTerminated = _isTerminated;
    _isTerminated = false;
    node.finallyBlock?.accept(this);
    _isTerminated |= isTerminated;
    return null;
  }

  @override
  TrackedObjects? visitForStatement(ForStatement node) {
    _loop(node.forLoopParts, () => node.body.accept(this));
    return null;
  }

  @override
  TrackedObjects? visitForElement(ForElement node) =>
      _loop(node.forLoopParts, () => node.body.accept(this));

  @override
  TrackedObjects? visitWhileStatement(WhileStatement node) {
    node.condition.accept(this);
    _repeat(() => node.body.accept(this));
    return null;
  }

  @override
  TrackedObjects? visitDoStatement(DoStatement node) {
    _repeat(() => node.body.accept(this));
    node.condition.accept(this);
    return null;
  }

  TrackedObjects? _loop(ForLoopParts parts, TrackedObjects? Function() body) {
    if (parts is ForEachParts) {
      final elements = _elementsOf(_value(parts.iterable));
      switch (parts) {
        case ForEachPartsWithDeclaration():
          final element = parts.loopVariable.declaredFragment?.element;
          if (element != null) _state.locals[element] = elements;
        case ForEachPartsWithIdentifier():
          _assign(parts.identifier, elements, parts);
        case ForEachPartsWithPattern():
          _bindPattern(parts.pattern, elements);
      }
    } else {
      parts.accept(this);
    }
    return _repeat(body);
  }

  // A loop is there to treat every element alike, so its body counts once and
  // for all of them.
  TrackedObjects? _repeat(TrackedObjects? Function() body) {
    final start = _state.copy();
    final value = body();
    if (_isTerminated) _state = start;
    _isTerminated = false;
    return value;
  }

  // Places --------------------------------------------------------------------

  @override
  TrackedObjects? visitVariableDeclaration(VariableDeclaration node) {
    final initializer = node.initializer;
    final value = initializer == null ? null : _value(initializer);
    final element = node.declaredFragment?.element;
    if (element != null) _state.locals[element] = value ?? const [];
    return null;
  }

  @override
  TrackedObjects? visitPatternVariableDeclaration(
    PatternVariableDeclaration node,
  ) {
    _bindPattern(node.pattern, _value(node.expression));
    return null;
  }

  void _bindPattern(DartPattern pattern, TrackedObjects value) {
    switch (pattern) {
      case DeclaredVariablePattern():
        final element = pattern.declaredFragment?.element;
        if (element != null) _state.locals[element] = value;
      case NullCheckPattern(:final pattern):
        _bindPattern(pattern, value);
      case NullAssertPattern(:final pattern):
        _bindPattern(pattern, value);
      case CastPattern(:final pattern):
        _bindPattern(pattern, value);
      case ParenthesizedPattern(:final pattern):
        _bindPattern(pattern, value);
      case LogicalAndPattern(:final leftOperand, :final rightOperand):
        _bindPattern(leftOperand, value);
        _bindPattern(rightOperand, value);
      case ObjectPattern(:final fields):
        for (final field in fields) {
          final name = field.effectiveName;
          if (name != null) _bindPattern(field.pattern, _partOf(value, name));
        }
      case ListPattern(:final elements):
        for (final element in elements.whereType<DartPattern>()) {
          _bindPattern(element, _elementsOf(value));
        }
      default:
    }
  }

  @override
  TrackedObjects? visitAssignmentExpression(AssignmentExpression node) {
    final left = node.leftHandSide;
    switch (node.operator.lexeme) {
      case '=':
        final value = _value(node.rightHandSide);
        _assign(left, value, node);
        return value;
      case '??=':
        final before = _assigned(left);
        final value = before.isEmpty
            ? _value(node.rightHandSide)
            : _either([
                (check: null, run: () => null),
                (check: null, run: () => _value(node.rightHandSide)),
              ]);
        _assign(left, before.isEmpty ? value : before, node);
        final name = _memberName(left);
        if (name != null) _hold(name, value, node);
        return before.isEmpty ? value : before;
      default:
        node.rightHandSide.accept(this);
        return null;
    }
  }

  /// What the walk has seen put into [place], which is nothing before the
  /// first assignment.
  TrackedObjects _assigned(Expression place) {
    final name = _memberName(place);
    if (name != null) return _state.places[name] ?? const [];
    return place.accept(this) ?? const [];
  }

  void _assign(Expression place, TrackedObjects value, AstNode node) {
    final left = _unwrap(place);
    final name = _memberName(left);
    if (name != null) {
      final setter = _setters[name];
      if (setter != null) {
        _call(setter, (positional: [value], named: const {}));
        return;
      }
      if (_isPlain(fields[name]?.declaredFragment?.element.type)) return;
      for (final object in value) {
        if (object.isCreated) continue;
        final known = object.predecessors.length;
        object.predecessors
          ..addAll(_state.places[name] ?? const [])
          ..remove(object);
        if (object.predecessors.length != known) _touch(object);
      }
      _put(name, value);
      _hold(name, value, node);
    } else if (left is SimpleIdentifier) {
      final element = left.element;
      if (element != null) _state.locals[element] = value;
    } else if (left is IndexExpression) {
      final key = left.index.accept(this);
      final target = _targetOf(left, left.target);
      if (_isMap(left.realTarget.staticType)) _addKeys(target, key);
      _addElements(target, value, node);
    } else if (left is PropertyAccess) {
      for (final object in _targetOf(left, left.target)) {
        _addPart(object, left.propertyName.name, value);
      }
    } else if (left is PrefixedIdentifier) {
      for (final object in left.prefix.accept(this) ?? const <Never>[]) {
        _addPart(object, left.identifier.name, value);
      }
    }
  }

  void _hold(String name, TrackedObjects value, AstNode node) {
    if (_isEnding || !fields.containsKey(name)) return;
    (_heldBy[name] ??= {}).addAll(value);
    for (final object in value) {
      for (final part in object.withElements) {
        _make(name, part, node);
      }
    }
  }

  void _make(String field, TrackedObject object, AstNode node) {
    if (!object.isCreated) return;
    if (object.holder == null) {
      object.holder = field;
      _touch(object);
    }
    if (object.holder != field) return;
    (madeFor[field] ??= []).add((object: object, node: node));
  }

  void _addElements(
    TrackedObjects containers,
    TrackedObjects elements,
    AstNode node,
  ) {
    for (final container in containers) {
      _addPart(container, TrackedObject.elementsPart, elements);
      if (container.isInherited && !_isEnding) _handedOver.addAll(elements);
      final field = container.holder;
      if (field == null) continue;
      for (final element in elements) {
        for (final part in element.withElements) {
          _make(field, part, node);
        }
      }
    }
  }

  void _addKeys(TrackedObjects maps, TrackedObjects? keys) {
    if (keys == null || keys.isEmpty) return;
    for (final map in maps) {
      for (final part in map.part(TrackedObject.keysPart)) {
        _addPart(part, TrackedObject.elementsPart, keys);
      }
      if (map.isInherited && !_isEnding) _handedOver.addAll(keys);
    }
  }

  /// The name of the member [expression] stands for, null for anything else.
  String? _memberName(Expression expression) {
    final place = _unwrap(expression);
    if (place is PropertyAccess && place.realTarget is ThisExpression) {
      return place.propertyName.name;
    }
    if (place is! SimpleIdentifier) return null;
    return switch (place.element) {
      LocalVariableElement() ||
      FormalParameterElement() ||
      LocalFunctionElement() ||
      TopLevelVariableElement() ||
      TopLevelFunctionElement() ||
      InterfaceElement() ||
      PrefixElement() => null,
      PropertyAccessorElement(:final variable)
          when variable is TopLevelVariableElement =>
        null,
      _ => place.name,
    };
  }

  MethodDeclaration? _getter(String name) {
    final method = _methods[name];
    return method != null && method.isGetter ? method : null;
  }

  TrackedObjects _member(String name) {
    final getter = _getter(name);
    if (getter != null) {
      return _call(getter, _noArguments) ?? [_symbol(name)];
    }
    final method = _methods[name];
    if (method != null) {
      return [
        TrackedObject(method: name, invoke: (a) => _call(method, a)),
      ];
    }
    final known = _state.places[name];
    if (known != null) return known;
    final field = fields[name];
    final initializer = field?.initializer;
    if (initializer != null) {
      if (_running.add(field!)) {
        final value = _value(initializer);
        _running.remove(field);
        _put(name, value);
        _hold(name, value, field);
        return value;
      }
      _unfinished.lastOrNull?.addCut(field, _noArguments);
    }
    return [_symbol(name)];
  }

  TrackedObject _symbol(Object place) => _symbols[place] ??= TrackedObject(
    isInherited:
        place is String &&
        !fields.containsKey(place) &&
        !_statics.containsKey(place) &&
        place != 'widget' &&
        place != 'context',
    holder: fields.containsKey(place) ? place as String : null,
    handedAs: place is FormalParameterElement
        ? place.type.getDisplayString()
        : null,
  );

  // Expressions ---------------------------------------------------------------

  Expression _unwrap(Expression expression) => switch (expression) {
    ParenthesizedExpression(:final expression) => _unwrap(expression),
    AsExpression(:final expression) => _unwrap(expression),
    PostfixExpression(:final operand, :final operator)
        when operator.lexeme == '!' =>
      _unwrap(operand),
    _ => expression,
  };

  /// What [expression] stands for; one the walk cannot follow is known by its
  /// text.
  TrackedObjects _value(Expression expression) =>
      expression.accept(this) ?? [_unknown(_unwrap(expression))];

  TrackedObject _unknown(Expression expression) {
    final text = expression.toSource();
    final known = _unnamed[text];
    if (known != null && known.entry == _entry) return known.object;
    final object = TrackedObject();
    if (known != null) object.predecessors.add(known.object);
    _unnamed[text] = (entry: _entry, object: object);
    return object;
  }

  TrackedObjects _partOf(TrackedObjects objects, String name) => [
    for (final object in objects) ...object.part(name),
  ];

  TrackedObjects _elementsOf(TrackedObjects objects) =>
      _partOf(objects, TrackedObject.elementsPart);

  static bool _isMap(DartType? type) => isNamed(type, 'Map');

  /// The keys the walk has seen put into [maps], null when there are none.
  TrackedObjects? _keysOf(TrackedObjects maps) {
    final keys = _elementsOf(_partOf(maps, TrackedObject.keysPart));
    return keys.isEmpty ? null : keys;
  }

  TrackedObjects _targetOf(Expression node, Expression? target) =>
      target == null ? _cascades.last : _value(target);

  @override
  TrackedObjects? visitParenthesizedExpression(ParenthesizedExpression node) =>
      node.expression.accept(this);

  @override
  TrackedObjects? visitAsExpression(AsExpression node) =>
      node.expression.accept(this);

  @override
  TrackedObjects? visitAwaitExpression(AwaitExpression node) =>
      node.expression.accept(this);

  @override
  TrackedObjects? visitPostfixExpression(PostfixExpression node) {
    final value = node.operand.accept(this);
    return node.operator.lexeme == '!' ? value : null;
  }

  @override
  TrackedObjects? visitNullLiteral(NullLiteral node) => const [];

  @override
  TrackedObjects? visitThisExpression(ThisExpression node) => [_self];

  @override
  TrackedObjects? visitSuperExpression(SuperExpression node) => [_self];

  @override
  TrackedObjects? visitCascadeExpression(CascadeExpression node) {
    final value = _value(node.target);
    _cascades.add(value);
    for (final section in node.cascadeSections) {
      section.accept(this);
    }
    _cascades.removeLast();
    return value;
  }

  @override
  TrackedObjects? visitBinaryExpression(BinaryExpression node) {
    final operator = node.operator.lexeme;
    final left = node.leftOperand.accept(this);
    TrackedObjects? right() => operator == '??'
        ? _value(node.rightOperand)
        : node.rightOperand.accept(this);
    if (operator != '??') {
      if (operator != '&&' && operator != '||') {
        right();
      } else {
        _either([(check: null, run: () => null), (check: null, run: right)]);
      }
      return null;
    }
    if (left != null && left.isEmpty) return right();
    final other = _either([
      (check: null, run: () => null),
      (check: null, run: right),
    ]);
    return {
      ...left ?? [_unknown(_unwrap(node.leftOperand))],
      ...other,
    }.toList();
  }

  @override
  TrackedObjects? visitSimpleIdentifier(SimpleIdentifier node) {
    final name = _memberName(node);
    if (name != null) return _member(name);
    final element = node.element;
    if (element is LocalVariableElement ||
        element is FormalParameterElement ||
        element is LocalFunctionElement) {
      return _state.locals[element!] ?? [_symbol(element)];
    }
    return null;
  }

  @override
  TrackedObjects? visitPrefixedIdentifier(PrefixedIdentifier node) => _read(
    node.prefix.accept(this),
    node.identifier.name,
    node,
    node.prefix.staticType,
  );

  @override
  TrackedObjects? visitPropertyAccess(PropertyAccess node) {
    final target = node.realTarget;
    final name = node.propertyName.name;
    if (target is ThisExpression || target is SuperExpression) {
      return _member(name);
    }
    final objects = node.isCascaded ? _cascades.last : target.accept(this);
    return _read(objects, name, node, target.staticType);
  }

  TrackedObjects? _read(
    TrackedObjects? objects,
    String name,
    Expression node,
    DartType? type,
  ) {
    if (objects == null) return null;
    if (_endOfLife.contains(name) && node.staticType is FunctionType) {
      return [
        TrackedObject(
          endsLife: true,
          invoke: (_) {
            _endAll(objects);
            return null;
          },
        ),
      ];
    }
    if (isCollection(type)) {
      if (_wrappers.contains(name)) return objects;
      if (name == 'keys') return _partOf(objects, TrackedObject.keysPart);
      return node.staticType is InterfaceType ? _elementsOf(objects) : null;
    }
    if (isNamed(type, 'MapEntry')) {
      if (name == 'value') return objects;
      if (name == 'key') return _keysOf(_mapsWith(objects));
    }
    return _partOf(objects, name);
  }

  /// The maps that any of [values] is in.
  TrackedObjects _mapsWith(TrackedObjects values) => {
    for (final value in values) ...[...value.keepers, ?value.owner],
  }.toList();

  @override
  TrackedObjects? visitIndexExpression(IndexExpression node) {
    node.index.accept(this);
    final objects = _targetOf(node, node.isCascaded ? null : node.target);
    if (node.index is! Literal) return _elementsOf(objects);
    final index = node.index.toSource();
    return [for (final object in objects) ...object.elementAt(index)];
  }

  @override
  TrackedObjects? visitListLiteral(ListLiteral node) =>
      _collection(node, node.elements);

  @override
  TrackedObjects? visitSetOrMapLiteral(SetOrMapLiteral node) =>
      _collection(node, node.elements);

  TrackedObjects _collection(
    Expression node,
    List<CollectionElement> elements,
  ) {
    final keys = <TrackedObject>[];
    _literalKeys.add(keys);
    final collection = [
      _created(
        node.staticType,
        elements: [for (final element in elements) ...?element.accept(this)],
      ),
    ];
    _literalKeys.removeLast();
    _addKeys(collection, keys);
    return collection;
  }

  @override
  TrackedObjects? visitMapLiteralEntry(MapLiteralEntry node) {
    _literalKeys.last.addAll(node.key.accept(this) ?? const []);
    return node.value.accept(this);
  }

  @override
  TrackedObjects? visitSpreadElement(SpreadElement node) {
    final spread = _value(node.expression);
    if (_isMap(node.expression.staticType)) {
      _literalKeys.last.addAll(_keysOf(spread) ?? const []);
    }
    return _elementsOf(spread);
  }

  @override
  TrackedObjects? visitNullAwareElement(NullAwareElement node) =>
      node.value.accept(this);

  TrackedObject _created(
    DartType? type, {
    TrackedObjects sources = const [],
    TrackedObjects elements = const [],
  }) {
    final object = TrackedObject(
      isCreated: true,
      createdType: type,
      sources: sources,
    )..addPart(TrackedObject.elementsPart, elements);
    if (_isOneOfItsKind(object)) {
      _state.lastMade = object;
      _changes++;
    }
    return object;
  }

  /// Whether it matters that [object] is not the next one made at its place,
  /// as it can be listened to, ended or filled.
  bool _isOneOfItsKind(TrackedObject object) {
    final type = object.createdType;
    if (type is! InterfaceType || isListenable(type)) return true;
    if (isCollection(type)) return object.elements.isEmpty;
    final element = type.element;
    return _endOfLife.any(
      (name) =>
          element.lookUpMethod(name: name, library: element.library) != null,
    );
  }

  /// Whether a value of [type] is nothing the walk follows.
  static bool _isPlain(DartType? type) =>
      type is InterfaceType &&
      (type.element is EnumElement ||
          type.isDartCoreBool ||
          type.isDartCoreInt ||
          type.isDartCoreDouble ||
          type.isDartCoreNum ||
          type.isDartCoreString);

  @override
  TrackedObjects? visitInstanceCreationExpression(
    InstanceCreationExpression node,
  ) => _create(node, node.argumentList);

  @override
  TrackedObjects? visitDotShorthandConstructorInvocation(
    DotShorthandConstructorInvocation node,
  ) => _create(node, node.argumentList);

  @override
  TrackedObjects? visitConstructorReference(ConstructorReference node) {
    final type = node.staticType;
    return [
      TrackedObject(
        invoke: (_) => [
          _created(type is FunctionType ? type.returnType : null),
        ],
      ),
    ];
  }

  TrackedObjects _create(Expression node, ArgumentList list) {
    final arguments = _arguments(list);
    final type = node.staticType;
    final sources = _sourcesOf(type, list, arguments);
    final object = _created(type, sources: sources);
    if (isCollection(type)) {
      for (final (index, value) in arguments.values.positional.indexed) {
        // Copied by `List.of`, made by `List.generate`.
        final isCopied = isCollection(
          list.arguments[index].argumentExpression.staticType,
        );
        final elements = isCopied
            ? _elementsOf(value ?? const [])
            : _invoke(value ?? const [], _noArguments) ?? value;
        object.addPart(TrackedObject.elementsPart, elements ?? const []);
        if (isCopied && _isMap(type)) _addKeys([object], _keysOf(value ?? []));
      }
      return [object];
    }
    _runLater(arguments.closures);
    var index = 0;
    for (final argument in list.arguments) {
      final name = argument.correspondingParameter?.name;
      final value = argument is NamedArgument
          ? arguments.values.named[argument.name.lexeme]
          : arguments.values.positional[index++];
      if (name != null && value != null) object.addPart(name, value);
    }
    return [object];
  }

  /// The listenables a new animation, or a merged listenable, listens to.
  TrackedObjects _sourcesOf(
    DartType? type,
    ArgumentList list,
    ({TrackedArguments values, List<FunctionExpression> closures}) arguments, [
    TrackedObjects receiver = const [],
  ]) {
    final isMerged = type is InterfaceType && type.element.name == 'Listenable';
    if (!isMerged && !isAnimation(type)) return const [];
    final values = [
      ...arguments.values.positional,
      ...arguments.values.named.values,
    ];
    final written = [
      for (final argument in list.arguments)
        if (argument is! NamedArgument) argument.argumentExpression,
      for (final argument in list.arguments)
        if (argument is NamedArgument) argument.argumentExpression,
    ];
    return [
      ...receiver,
      for (final (index, argument) in written.indexed)
        if (isListenable(argument.staticType))
          ...values[index] ?? [_unknown(argument)]
        else if (isCollection(argument.staticType))
          ..._elementsOf(values[index] ?? const []),
    ];
  }

  // Calls ---------------------------------------------------------------------

  @override
  TrackedObjects? visitDotShorthandInvocation(DotShorthandInvocation node) {
    _runLater(_arguments(node.argumentList).closures);
    return _factory(node, node.memberName.name);
  }

  TrackedObjects? _factory(Expression node, String name) {
    final type = node.staticType;
    if (type == null || !isDisposableNotifierType(type)) return null;
    final isFactory = name.startsWith('create') || name.startsWith('make');
    return isFactory ? [_created(type)] : null;
  }

  @override
  TrackedObjects? visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    final target = node.realTarget;
    final isOnSelf = target == null || target is ThisExpression;
    final receiver = node.isCascaded
        ? _cascades.last
        : isOnSelf
        ? [_self]
        : target.accept(this);
    final arguments = _arguments(node.argumentList);
    final values = arguments.values;

    final function = node.methodName.element;
    if (function is LocalFunctionElement) {
      _runLater(arguments.closures);
      return _invoke(_state.locals[function] ?? const [], values);
    }
    if (target is SuperExpression) {
      _runLater(arguments.closures);
      return null;
    }

    switch (name) {
      case 'addListener' ||
          'addStatusListener' ||
          'removeListener' ||
          'removeStatusListener':
        _runLater(arguments.closures);
        _listen(node, receiver ?? [_unknown(_unwrap(target!))]);
      case 'call':
        _runLater(arguments.closures);
        return _invoke(receiver ?? const [], values);
      case 'setState' when isOnSelf:
        _invoke(values.positional.firstOrNull ?? const [], _noArguments);
        return null;
      case _ when _endOfLife.contains(name) && !isOnSelf:
        _endAll(receiver ?? [_unknown(_unwrap(target))]);
    }

    final own = isOnSelf ? _methods[name] : null;
    if (own != null) {
      _runLater(arguments.closures);
      if (name == 'dispose' && !_isEnding) return null;
      return _call(own, values);
    }
    final type = target?.staticType;
    if (receiver != null && isCollection(type)) {
      return _useCollection(node, receiver, values);
    }

    _runLater(arguments.closures);
    _handOver(isOnSelf ? null : receiver, values);
    if (receiver == null) {
      final made = _factory(node, name);
      if (made != null) return made;
    }
    final result = node.staticType;
    final sources = _sourcesOf(
      result,
      node.argumentList,
      arguments,
      isAnimation(type) ? receiver ?? const [] : const [],
    );
    return sources.isEmpty ? null : [_created(null, sources: sources)];
  }

  TrackedObjects? _useCollection(
    MethodInvocation node,
    TrackedObjects receiver,
    TrackedArguments arguments,
  ) {
    final given = [
      for (final value in arguments.positional) ...?value,
    ];
    final functions = given.where((o) => o.invoke != null);
    final elements = _elementsOf(receiver);
    final isMap = _isMap(node.realTarget?.staticType);
    switch (node.methodName.name) {
      case 'add' || 'addFirst' || 'addLast' || 'insert':
        _addElements(receiver, given, node);
        return null;
      case 'addAll' || 'insertAll' || 'addEntries':
        if (isMap) _addKeys(receiver, _keysOf(given));
        _addElements(receiver, _elementsOf(given), node);
        return null;
      case 'putIfAbsent' || 'update':
        _addKeys(receiver, arguments.positional.firstOrNull);
        final made = _invoke(functions, (
          positional: [elements],
          named: const {},
        ));
        _addElements(receiver, made ?? const [], node);
        return _elementsOf(receiver);
    }
    final made = _invoke(functions, (
      positional: [if (isMap) _keysOf(receiver), elements],
      named: const {},
    ));
    if (node.methodName.name == 'map' || node.methodName.name == 'expand') {
      final parts = node.methodName.name == 'map' ? made : null;
      return [
        _created(
          node.staticType,
          elements: parts ?? _elementsOf(made ?? const []),
        ),
      ];
    }
    final result = node.staticType;
    if (isCollection(result)) return receiver;
    return result is InterfaceType ? elements : null;
  }

  // A function given to an object the class owns runs when that object ends.
  // Whoever else takes a `dispose` tear-off, or whatever a supertype offers to
  // keep functions in, is trusted to run it. A list of a supertype is trusted
  // in the same way to end what is added to it.
  void _handOver(TrackedObjects? receiver, TrackedArguments arguments) {
    final functions = [
      for (final value in [
        ...arguments.positional,
        ...arguments.named.values,
      ].nonNulls)
        for (final object in value)
          ...object.withElements.where((o) => o.invoke != null),
    ];
    if (functions.isEmpty || _isEnding) return;
    final owners = receiver?.where((o) => o.isOwn) ?? const [];
    for (final owner in owners) {
      owner.handedOver.addAll(functions);
      _touch(owner);
    }
    if (owners.isNotEmpty) return;
    final isKept = receiver?.any((o) => o.isInherited) ?? false;
    _handedOver.addAll(functions.where((o) => o.endsLife || isKept));
  }

  // Listeners and ends --------------------------------------------------------

  /// The objects that are checked for null on the way here, null when that way
  /// also depends on something else.
  List<Set<TrackedObject>>? get _pathConditions {
    final objects = <Set<TrackedObject>>[];
    for (final check in [..._conditions, ..._frame.earlyReturns]) {
      if (check == null || check.isNull) return null;
      objects.add(check.objects);
    }
    return objects;
  }

  bool _isCertain(TrackedObjects objects) =>
      _pathConditions?.every((checked) => objects.any(checked.contains)) ??
      false;

  void _endAll(TrackedObjects objects) {
    if (_isEnding) {
      final isCertain = _isCertain(objects);
      for (final object in objects) {
        (isCertain ? ended : endedSometimes).add(object);
        endedSometimes.addAll(object.oneOf);
      }
      for (final object in objects) {
        final functions = object.handedOver.toList();
        if (functions.isEmpty) continue;
        object.handedOver.clear();
        _touch(object);
        _invoke(functions, _noArguments);
      }
      return;
    }
    _endedEarlier.addAll(objects);
    final over = objects.toSet();
    _unregister((r) => r.objects.any((o) => o.isEndedBy(over)));
  }

  void _unregister(bool Function(_Registration registration) isOver) {
    final before = _state.registrations.length;
    _state.registrations.removeWhere(isOver);
    if (_state.registrations.length != before) _changes++;
  }

  void _listen(MethodInvocation node, TrackedObjects objects) {
    final listener =
        node.argumentList.arguments.firstOrNull?.argumentExpression;
    final name = node.methodName.name;
    final isAdded = name.startsWith('add');
    final (callback, owners) = _nameOf(listener);
    if (callback == null || !isAdded && callback == ListenerCall.closure) {
      return;
    }
    final call = _known(
      ListenerCall(
        node: node,
        objects: objects,
        callback: callback,
        callbackOf: owners,
        isStatusListener: name.endsWith('StatusListener'),
        scope: [
          for (final argument in node.argumentList.arguments)
            if (argument is NamedArgument &&
                const {'key', 'predicate'}.contains(argument.name.lexeme))
              argument.toSource(),
        ].join(),
        isCertain: _isCertain(objects),
        isInLifecycle: _isInLifecycle,
      ),
    );
    if (!isAdded) {
      removed.add(call);
      if (_isEnding) removedAtEnd.add(call);
      if (_state.unregister(call)) _changes++;
    } else if (!_isEnding) {
      if (!_isRepeated) added.add(call);
      if (callback != ListenerCall.closure) _register(call);
    }
  }

  /// The call that was the same as [call] before, or [call] itself.
  ListenerCall _known(ListenerCall call) {
    final calls = _listenerCalls[call.node] ??= [];
    for (final known in calls) {
      if (known.isRepeatedBy(call)) return known;
    }
    calls.add(call);
    return call;
  }

  /// The name of [listener] and what it is a method of.
  (String?, TrackedObjects) _nameOf(Expression? listener) {
    switch (listener) {
      case FunctionExpression():
        return (ListenerCall.closure, const []);
      case SimpleIdentifier(:final name, :final element):
        // A helper can be given the listener.
        final isGiven = element is FormalParameterElement;
        final given = isGiven ? _state.locals[element] : null;
        return (given?.singleOrNull?.method ?? name, const []);
      case PrefixedIdentifier(:final prefix, :final identifier):
        return (identifier.name, _value(prefix));
      case PropertyAccess(:final realTarget, :final propertyName):
        final isOwn = realTarget is ThisExpression;
        return (propertyName.name, isOwn ? const [] : _value(realTarget));
      default:
        return (null, const []);
    }
  }

  void _register(ListenerCall call) {
    for (final earlier in _state.registrations) {
      if (!earlier.isSameListener(call)) continue;
      switch (earlier.compareWith(call)) {
        case _Relation.none:
          break;
        case _Relation.same:
          _report(call);
        case _Relation.successor:
          _unsettled.add((added: call, earlier: earlier));
      }
    }
    if (_state.register(call)) _changes++;
  }

  // Leaving the old object may come after listening to the new one, so only
  // what is left when the method is done counts.
  void _settle() {
    for (final (:added, :earlier) in _unsettled) {
      final left = _state.registrations.where(
        (r) => r.calls.contains(added) || r.calls.any(earlier.calls.contains),
      );
      if (left.length > 1 && left.any((r) => r.calls.contains(added))) {
        _report(added);
      }
    }
    _unsettled = {};
  }

  void _report(ListenerCall call) {
    if (_isUncalled || (_isRepeated && !call.isCertain)) return;
    repeated[call.node] = call;
  }

  // Names the default traversal must not take for members.

  @override
  TrackedObjects? visitLabel(Label node) => null;

  @override
  TrackedObjects? visitNamedType(NamedType node) => null;

  @override
  TrackedObjects? visitConstructorFieldInitializer(
    ConstructorFieldInitializer node,
  ) {
    _assign(node.fieldName, _value(node.expression), node);
    return null;
  }
}

typedef _NullCheck = ({Set<TrackedObject> objects, bool isNull});

/// One run of a function.
class _Frame {
  _Frame({Set<String>? entered, this.depth = 0}) : entered = entered ?? {};

  /// Every method of the class the walk has been to.
  final Set<String> entered;

  /// How many conditions the call itself is under.
  final int depth;

  /// The conditions a `return` was found under.
  final List<_NullCheck?> earlyReturns = [];
  final List<_State> exits = [];
  TrackedObjects? result;
}

/// One run of a method of the class: what it started from and what it did.
class _Run {
  _Run({
    required this.before,
    required this.arguments,
    required this.conditions,
    required this.running,
    required this.start,
  });

  final _State before;
  final TrackedArguments arguments;
  final List<Set<TrackedObject>>? conditions;

  /// The functions the method leads to that were running, which the walk does
  /// not enter again.
  final Set<AstNode> running;

  /// How many objects there were.
  final int start;

  /// The calls of [running] functions that were met.
  final cuts = <({AstNode body, TrackedArguments arguments})>[];

  late final _State after;
  late final TrackedObjects? value;
  late final Set<_Unsettled> unsettled;

  /// Whether nothing changed at any time of the run.
  late final bool isIdle;

  /// Whether an object the run may have read has changed since it began.
  bool isStale = false;

  bool isFromSame(_Run other) =>
      _isSameArguments(arguments, other.arguments) &&
      _isEqualList(conditions, other.conditions) &&
      before.isSameAs(other.before);

  void addCut(AstNode body, TrackedArguments arguments) {
    final isKnown = cuts.any(
      (cut) => cut.body == body && _isSameArguments(cut.arguments, arguments),
    );
    if (!isKnown) cuts.add((body: body, arguments: arguments));
  }

  /// Adds the [cuts] of [inner] that are not of a function it ran itself.
  void addCuts(_Run inner) {
    for (final cut in inner.cuts) {
      if (inner.running.contains(cut.body)) addCut(cut.body, cut.arguments);
    }
  }
}

typedef _Unsettled = ({ListenerCall added, _Registration earlier});

bool _isEqualList(List<Object?>? a, List<Object?>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _isEqualSet(Set<Object> a, Set<Object> b) =>
    identical(a, b) || a.length == b.length && a.containsAll(b);

bool _isSameArguments(TrackedArguments a, TrackedArguments b) =>
    identical(a, b) ||
    a.positional.length == b.positional.length &&
        a.positional.indexed.every(
          (value) => _isEqualList(value.$2, b.positional[value.$1]),
        ) &&
        _isEqualSet(a.named.keys.toSet(), b.named.keys.toSet()) &&
        a.named.entries.every(
          (value) => _isEqualList(value.value, b.named[value.key]),
        );

/// What the places of a class hold and which listeners are registered.
class _State {
  _State(this.places, this.locals, this.registrations, [this.lastMade]);

  /// The state after any one of [states].
  factory _State.merged(List<_State> states) {
    if (states.length == 1) return states.single;
    final made = {for (final state in states) state.lastMade};
    return _State(
      _mergePlaces([for (final state in states) state.places]),
      _mergePlaces([for (final state in states) state.locals]),
      states.map((s) => s.registrations).reduce(_mergeRegistrations),
      made.reduce((a, b) => (a?.birth ?? 0) > (b?.birth ?? 0) ? a : b),
    );
  }

  /// What the members of the class hold.
  Map<String, TrackedObjects> places;

  /// What locals and parameters hold.
  final Map<Element, TrackedObjects> locals;

  List<_Registration> registrations;

  /// The object made last, as two of a kind are not the same one.
  TrackedObject? lastMade;

  _State copy() =>
      _State({...places}, {...locals}, [...registrations], lastMade);

  /// Takes what a method called from here has left.
  void become(_State after) {
    places = {...after.places};
    registrations = [...after.registrations];
    lastMade = after.lastMade;
  }

  /// Whether a method finds the same here as in [other].
  bool isSameAs(_State other) =>
      lastMade == other.lastMade &&
      registrations.length == other.registrations.length &&
      registrations.every(
        (r) =>
            registrations.where(r.isSameAs).length ==
            other.registrations.where(r.isSameAs).length,
      ) &&
      places.length == other.places.length &&
      places.entries.every(
        (place) => _isEqualList(place.value, other.places[place.key]),
      );

  /// Puts on the listener [call] adds and returns whether that is news.
  bool register(ListenerCall call) =>
      _add(registrations, _Registration({call}, call.objects.toSet()));

  // A listener is on once or more than once: a third time is no news, however
  // often its call runs.
  static bool _add(List<_Registration> all, _Registration registration) {
    if (all.where(registration.isSameAs).length > 1) return false;
    all.add(registration);
    return true;
  }

  /// Takes off the listener [call] removes and returns whether there was one.
  bool unregister(ListenerCall call) {
    final same = registrations.where((r) => r.isSameListener(call)).toList();
    bool isOn(Set<TrackedObject> objects, _Registration registration) =>
        registration.objects.any(
          (o) => objects.contains(o) || o.oneOf.any(objects.contains),
        );
    final exact = call.objects.toSet();
    final registration =
        same.where((r) => isOn(exact, r)).firstOrNull ??
        same.where((r) {
          return r.objects.any(
            (o) => call.objects.any(
              (c) => o.listenedTo.any(c.candidates.contains),
            ),
          );
        }).firstOrNull;
    return registrations.remove(registration);
  }

  static Map<K, TrackedObjects> _mergePlaces<K>(
    List<Map<K, TrackedObjects>> all,
  ) {
    final merged = <K, TrackedObjects>{};
    for (final key in {for (final places in all) ...places.keys}) {
      final held = [for (final places in all) places[key]];
      final first = held.first;
      merged[key] = held.every((objects) => identical(objects, first))
          ? first!
          : {for (final objects in held) ...?objects}.toList();
    }
    return merged;
  }

  // Of two registrations that exclude each other, one remains: on the object
  // of either.
  static List<_Registration> _mergeRegistrations(
    List<_Registration> a,
    List<_Registration> b,
  ) {
    final others = [
      for (final registration in b)
        if (!a.contains(registration)) registration,
    ];
    final merged = <_Registration>[];
    for (final registration in a) {
      final same = b.contains(registration)
          ? const <_Registration>[]
          : others.where((o) => o.isSameListener(registration.calls.first));
      final other =
          same
              .where((o) => o.objects.any(registration.objects.contains))
              .firstOrNull ??
          same.firstOrNull;
      others.remove(other);
      _add(merged, other == null ? registration : registration.or(other));
    }
    for (final registration in others) {
      _add(merged, registration);
    }
    return merged;
  }
}

enum _Relation { none, same, successor }

/// A listener on one of [objects], put there by one of [calls].
class _Registration {
  _Registration(this.calls, this.objects);

  final Set<ListenerCall> calls;
  final Set<TrackedObject> objects;

  _Registration or(_Registration other) => _Registration(
    {...calls, ...other.calls},
    {...objects, ...other.objects},
  );

  bool isSameAs(_Registration other) =>
      identical(this, other) ||
      _isEqualSet(calls, other.calls) && _isEqualSet(objects, other.objects);

  bool isSameListener(ListenerCall call) =>
      calls.first.isSameListener(call) && calls.first.scope == call.scope;

  /// How what [call] adds the listener to relates to what already has it.
  _Relation compareWith(ListenerCall call) {
    var on = objects;
    var target = call.objects.toSet();
    // An animation made anew at the same place reaches the one it is made from.
    if (calls.any((c) => c.node == call.node)) {
      on = {for (final object in on) ...object.listenedTo};
      target = {for (final object in target) ...object.listenedTo};
    }
    if (target.any((o) => o.history.skip(1).any(on.contains))) {
      return _Relation.successor;
    }
    return target.any(on.contains) ? _Relation.same : _Relation.none;
  }
}

/// Which methods of a class call which others on `this`, and what every member
/// leads to.
class _OwnCalls extends RecursiveAstVisitor<void> {
  final _callers = <String, Set<String>>{};
  final _named = <String, _Names>{};
  final _reached = <String, Set<String>>{};
  final _members = <AstNode, String?>{};
  String caller = '';

  Set<String> callersOf(String method) => _callers[method] ?? const {};

  void addMember(String name, AstNode? body) =>
      body?.accept(_named[name] ??= _Names());

  /// The members that [member] can lead to, itself included.
  Set<String> reachedFrom(String member) => _reached[member] ??= () {
    final reached = <String>{};
    final pending = [member];
    while (pending.isNotEmpty) {
      final name = pending.removeLast();
      final named = _named[name];
      if (named != null && reached.add(name)) pending.addAll(named.names);
    }
    return reached;
  }();

  /// The member of the class that [node] is in, null for a constructor.
  String? memberOf(AstNode node) => _members.putIfAbsent(node, () {
    final member = node.thisOrAncestorMatching(
      (n) =>
          n is MethodDeclaration ||
          n is VariableDeclaration && n.parent?.parent is FieldDeclaration,
    );
    return switch (member) {
      MethodDeclaration(:final name) => name.lexeme,
      VariableDeclaration(:final name) => name.lexeme,
      _ => null,
    };
  });

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.realTarget;
    if (target == null || target is ThisExpression) {
      (_callers[node.methodName.name] ??= {}).add(caller);
    }
    super.visitMethodInvocation(node);
  }
}

/// Every name some code uses.
class _Names extends RecursiveAstVisitor<void> {
  final names = <String>{};

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) => names.add(node.name);
}
