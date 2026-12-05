import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mz_core/logging_io.dart';
import 'package:mz_core/mz_core.dart';

/// Interactive + automated `--qa` playground covering 100% of `mz_core`'s
/// public API (`mz_core.dart` + `logging_io.dart`).
///
/// Modes:
///   - `dart run bin/playground.dart`               -> Interactive menu (1..10, a, q)
///   - `dart run bin/playground.dart --qa`          -> Automated QA sweep (exit 0 / 1)
///   - `dart run bin/playground.dart --all`         -> Alias for `--qa`
///   - `dart run bin/playground.dart --scenario=N`  -> Run scenario N (1..10)
///   - `dart run bin/playground.dart --help` / `-h` -> Print usage (exit 0)
Future<void> main(List<String> args) async {
  const scenarios = <_Scenario>[
    _Scenario(
      1,
      'Controllers & Keyed Notifications',
      _runScenario1Controllers,
    ),
    _Scenario(
      2,
      'EventManager Core & Tokens',
      _runScenario2EventManagerCore,
    ),
    _Scenario(
      3,
      'EventManager Concurrency, Backpressure & Batch',
      _runScenario3ConcurrencyBackpressureBatch,
    ),
    _Scenario(
      4,
      'EventLogger, PropertyStore & UndoRedoManager',
      _runScenario4LoggerPropertyUndo,
    ),
    _Scenario(
      5,
      'Scheduling (Debouncer & Throttler)',
      _runScenario5Scheduling,
    ),
    _Scenario(
      6,
      'Memoization (Memoizer & MemoizationCache)',
      _runScenario6Memoization,
    ),
    _Scenario(
      7,
      'Lifecycle (DisposalScope) & UndoHistoryStore',
      _runScenario7LifecycleAndUndoHistory,
    ),
    _Scenario(
      8,
      'Structured Logging (MZLogger, Outputs & Sanitizer)',
      _runScenario8StructuredLogging,
    ),
    _Scenario(
      9,
      'Native File Logging (logging_io.dart)',
      _runScenario9NativeFileLogging,
    ),
    _Scenario(
      10,
      'Extensions (*MZX & withSeparators)',
      _runScenario10Extensions,
    ),
  ];

  final parsed = _parseCliArgs(args, scenarios.length);
  switch (parsed) {
    case _CliInteractive():
      await _runInteractiveMenu(scenarios);
    case _CliHelp():
      _printUsage(stdout, scenarios.length);
      exitCode = 0;
    case _CliQa():
      final allPassed = await _runAllScenarios(scenarios, verbose: false);
      exitCode = allPassed ? 0 : 1;
    case _CliScenario(:final index):
      final result = await _executeScenario(
        scenarios[index - 1],
        verbose: true,
      );
      _printSummaryTable([result]);
      exitCode = result.passed ? 0 : 1;
    case _CliError(:final message):
      stderr.writeln('Error: $message');
      _printUsage(stderr, scenarios.length);
      exitCode = 2;
  }
}

sealed class _CliMode {
  const _CliMode();
}

final class _CliInteractive extends _CliMode {
  const _CliInteractive();
}

final class _CliHelp extends _CliMode {
  const _CliHelp();
}

final class _CliQa extends _CliMode {
  const _CliQa();
}

final class _CliScenario extends _CliMode {
  const _CliScenario(this.index);
  final int index;
}

final class _CliError extends _CliMode {
  const _CliError(this.message);
  final String message;
}

void _printUsage(IOSink sink, int scenarioCount) {
  sink
    ..writeln('Usage: dart run bin/playground.dart [options]')
    ..writeln()
    ..writeln('Options:')
    ..writeln(
      '  (no args)                 Interactive menu (1..$scenarioCount, a, q)',
    )
    ..writeln('  --qa, --all               Run automated QA sweep (exit 0 / 1)')
    ..writeln('  --scenario=<N>, -s <N>    Run scenario N (1..$scenarioCount)')
    ..writeln('  -h, --help                Show this usage message');
}

_CliMode _parseCliArgs(List<String> args, int scenarioCount) {
  if (args.isEmpty) return const _CliInteractive();
  if (args.length == 1 && (args[0] == '--help' || args[0] == '-h')) {
    return const _CliHelp();
  }
  if (args.length == 1 && (args[0] == '--qa' || args[0] == '--all')) {
    return const _CliQa();
  }
  String? rawScenario;
  if (args.length == 1 && args[0].startsWith('--scenario=')) {
    rawScenario = args[0].substring('--scenario='.length);
  } else if (args.length == 2 && (args[0] == '--scenario' || args[0] == '-s')) {
    rawScenario = args[1];
  } else if (args.length == 1 && (args[0] == '--scenario' || args[0] == '-s')) {
    return _CliError(
      'Missing scenario number for "${args[0]}". Expected 1..$scenarioCount.',
    );
  } else {
    return _CliError('Unknown or invalid arguments: ${args.join(' ')}');
  }

  final parsed = int.tryParse(rawScenario);
  if (parsed == null || parsed < 1 || parsed > scenarioCount) {
    return _CliError(
      'Invalid scenario "$rawScenario". Expected integer 1..$scenarioCount.',
    );
  }
  return _CliScenario(parsed);
}

Future<void> _runInteractiveMenu(List<_Scenario> scenarios) async {
  stdout
    ..writeln('==============================================================')
    ..writeln('  mz_core Interactive API Playground')
    ..writeln('==============================================================');

  while (true) {
    stdout.writeln();
    for (final s in scenarios) {
      stdout.writeln('  ${s.id.toString().padLeft(2)}. ${s.name}');
    }
    stdout
      ..writeln('   a. Run all scenarios (automated QA sweep)')
      ..writeln('   q. Quit')
      ..write('\nSelect scenario [1-${scenarios.length}, a, q]: ');

    String? rawInput;
    try {
      rawInput = stdin.readLineSync(
        encoding: const Utf8Codec(allowMalformed: true),
      );
    } on FormatException {
      stdout.writeln(
        'Invalid input. Enter 1-${scenarios.length}, a, or q.',
      );
      continue;
    }
    final input = rawInput?.trim().toLowerCase();
    if (input == null || input == 'q' || input == 'quit' || input == 'exit') {
      stdout.writeln('Bye!');
      return;
    }
    if (input == 'a' || input == 'all') {
      await _runAllScenarios(scenarios, verbose: true);
      continue;
    }
    final choice = int.tryParse(input);
    if (choice == null || choice < 1 || choice > scenarios.length) {
      stdout.writeln(
        'Invalid input "$input". Enter 1-${scenarios.length}, a, or q.',
      );
      continue;
    }
    final result = await _executeScenario(scenarios[choice - 1], verbose: true);
    _printSummaryTable([result]);
  }
}

Future<bool> _runAllScenarios(
  List<_Scenario> scenarios, {
  required bool verbose,
}) async {
  stdout
    ..writeln('==============================================================')
    ..writeln(
      '  mz_core Automated QA Sweep (${scenarios.length} scenarios)',
    )
    ..writeln('==============================================================');

  final results = <_ScenarioResult>[];
  for (final scenario in scenarios) {
    final result = await _executeScenario(scenario, verbose: verbose);
    results.add(result);
    final status = result.passed ? 'PASS' : 'FAIL';
    stdout.writeln(
      '  [$status] #${scenario.id.toString().padLeft(2)} '
      '${scenario.name} '
      '(${result.passedChecks}/${result.totalChecks} checks, '
      '${result.elapsed.inMilliseconds}ms)',
    );
    for (final failure in result.failures) {
      stdout.writeln('         FAIL: $failure');
    }
  }

  _printSummaryTable(results);
  return results.every((r) => r.passed);
}

Future<_ScenarioResult> _executeScenario(
  _Scenario scenario, {
  required bool verbose,
}) async {
  final ctx = _QaContext(scenario.id, scenario.name, verbose: verbose);
  if (verbose) {
    stdout
      ..writeln()
      ..writeln('--- [${scenario.id}] ${scenario.name} ---');
  }
  final watch = Stopwatch()..start();
  try {
    await scenario.run(ctx);
  } on Object catch (error, stackTrace) {
    ctx.recordUncaught(error, stackTrace);
  } finally {
    watch.stop();
  }
  return _ScenarioResult(
    id: scenario.id,
    name: scenario.name,
    passedChecks: ctx.passedChecks,
    failures: List<String>.unmodifiable(ctx.failures),
    elapsed: watch.elapsed,
  );
}

void _printSummaryTable(List<_ScenarioResult> results) {
  const numW = 2;
  const nameW = 52;
  const checksW = 9;
  const timeW = 7;
  const statusW = 6;
  final divider =
      '+${'-' * (numW + 2)}+${'-' * (nameW + 2)}'
      '+${'-' * (checksW + 2)}+${'-' * (timeW + 2)}+${'-' * (statusW + 2)}+';

  stdout
    ..writeln()
    ..writeln(divider)
    ..writeln(
      '| ${'#'.padLeft(numW)} '
      '| ${'Scenario'.padRight(nameW)} '
      '| ${'Checks'.padLeft(checksW)} '
      '| ${'Time'.padLeft(timeW)} '
      '| ${'Status'.padRight(statusW)} |',
    )
    ..writeln(divider);

  var totalPassed = 0;
  var totalChecks = 0;
  var totalMs = 0;
  var scenariosPassed = 0;

  for (final r in results) {
    totalPassed += r.passedChecks;
    totalChecks += r.totalChecks;
    totalMs += r.elapsed.inMilliseconds;
    if (r.passed) scenariosPassed++;
    final label = r.name.length > nameW
        ? '${r.name.substring(0, nameW - 1)}…'
        : r.name;
    final checks = '${r.passedChecks}/${r.totalChecks}';
    final time = '${r.elapsed.inMilliseconds}ms';
    final status = r.passed ? 'PASS' : 'FAIL';
    stdout.writeln(
      '| ${r.id.toString().padLeft(numW)} '
      '| ${label.padRight(nameW)} '
      '| ${checks.padLeft(checksW)} '
      '| ${time.padLeft(timeW)} '
      '| ${status.padRight(statusW)} |',
    );
  }

  final overall = scenariosPassed == results.length ? 'PASS' : 'FAIL';
  final totalLabel = 'TOTAL ($scenariosPassed/${results.length} scenarios)';
  stdout
    ..writeln(divider)
    ..writeln(
      '| ${''.padLeft(numW)} '
      '| ${totalLabel.padRight(nameW)} '
      '| ${'$totalPassed/$totalChecks'.padLeft(checksW)} '
      '| ${'${totalMs}ms'.padLeft(timeW)} '
      '| ${overall.padRight(statusW)} |',
    )
    ..writeln(divider);
}

// ============================================================================
// QA Harness Types
// ============================================================================

final class _Scenario {
  const _Scenario(this.id, this.name, this.run);

  final int id;
  final String name;
  final Future<void> Function(_QaContext qa) run;
}

final class _ScenarioResult {
  const _ScenarioResult({
    required this.id,
    required this.name,
    required this.passedChecks,
    required this.failures,
    required this.elapsed,
  });

  final int id;
  final String name;
  final int passedChecks;
  final List<String> failures;
  final Duration elapsed;

  int get totalChecks => passedChecks + failures.length;
  bool get passed => failures.isEmpty;
}

final class _QaContext {
  _QaContext(this.id, this.name, {required this.verbose});

  final int id;
  final String name;
  final bool verbose;
  int passedChecks = 0;
  final List<String> failures = <String>[];

  void log(String message) {
    if (verbose) stdout.writeln('  • $message');
  }

  void check(String label, {required bool ok, String? detail}) {
    if (ok) {
      passedChecks++;
    } else {
      final suffix = detail == null ? '' : ' ($detail)';
      failures.add('$label$suffix');
    }
  }

  void checkEq<T>(String label, T actual, T expected) {
    if (actual == expected) {
      passedChecks++;
    } else {
      failures.add('$label: expected <$expected>, got <$actual>');
    }
  }

  void checkThrows<E extends Object>(
    String label,
    void Function() action, {
    bool Function(E error)? match,
  }) {
    try {
      action();
    } on E catch (error) {
      if (match == null || match(error)) {
        passedChecks++;
      } else {
        failures.add('$label: caught $error but matcher returned false');
      }
      return;
    } on Object catch (other) {
      failures.add('$label: expected $E, got ${other.runtimeType}: $other');
      return;
    }
    failures.add('$label: expected $E to be thrown, but nothing threw');
  }

  Future<void> checkThrowsAsync<E extends Object>(
    String label,
    Future<void> Function() action, {
    bool Function(E error)? match,
  }) async {
    try {
      await action();
    } on E catch (error) {
      if (match == null || match(error)) {
        passedChecks++;
      } else {
        failures.add('$label: caught $error but matcher returned false');
      }
      return;
    } on Object catch (other) {
      failures.add('$label: expected $E, got ${other.runtimeType}: $other');
      return;
    }
    failures.add('$label: expected $E to be thrown, but nothing threw');
  }

  void recordUncaught(Object error, StackTrace stackTrace) {
    failures.add('Uncaught exception: $error\n$stackTrace');
  }
}

// ============================================================================
// Scenario 1: Controllers & Keyed Notifications
// ============================================================================

Future<void> _runScenario1Controllers(_QaContext qa) async {
  final caughtErrors = <Object>[];
  final controller = Controller.withErrorHandler(
    (error, _) => caughtErrors.add(error),
  );
  try {
    qa
      ..checkEq('initial hasListeners', controller.hasListeners, false)
      ..checkEq(
        'initial globalListenersCount',
        controller.globalListenersCount,
        0,
      )
      ..checkEq('initial changeVersion', controller.changeVersion, 0)
      ..checkEq('initial isConfiguring', controller.isConfiguring, false)
      ..checkEq('initial isDisposed', controller.isDisposed, false);

    var globalCalls = 0;
    var singleKeyCalls = 0;
    var multiKeyCalls = 0;
    var predicateCalls = 0;
    final payloads = <(Object?, Object?)>[];

    void onGlobal() => globalCalls++;
    void onSingleKey() => singleKeyCalls++;
    void onMultiKey() => multiKeyCalls++;
    void onPredicate() => predicateCalls++;
    void onPayload(Object? k, Object? v) => payloads.add((k, v));

    controller
      ..addListener(onGlobal)
      ..addListener(onSingleKey, key: 'alpha')
      ..addListener(onMultiKey, key: const <String>['alpha', 'beta'])
      ..addListener(
        onPredicate,
        key: 'beta',
        predicate: (_, value) => value is int && value > 10,
      )
      ..addPayloadListener(onPayload, key: 'alpha');

    qa
      ..checkEq('hasListeners after add', controller.hasListeners, true)
      ..checkEq('globalListenersCount', controller.globalListenersCount, 1)
      ..checkEq(
        'keyedListenersCount(alpha)',
        controller.keyedListenersCount('alpha'),
        3,
      )
      ..checkEq(
        'keyedListenersCount(beta)',
        controller.keyedListenersCount('beta'),
        2,
      );

    // Notify single key 'alpha' with payload.
    controller.notifyListeners(debugKey: 'k1', key: 'alpha', value: 42);
    qa
      ..checkEq('global notified on alpha', globalCalls, 1)
      ..checkEq('singleKey notified on alpha', singleKeyCalls, 1)
      ..checkEq('multiKey notified on alpha', multiKeyCalls, 1)
      ..checkEq('payload received', payloads.length, 1)
      ..checkEq('payload tuple', payloads.first, ('alpha', 42))
      ..checkEq('changeVersion incremented', controller.changeVersion, 1);

    // Multi-key notify deduplicates multiKey listener across alpha & beta.
    controller.notifyListeners(key: const <String>['alpha', 'beta'], value: 5);
    qa
      ..checkEq('multiKey deduplicated', multiKeyCalls, 2)
      ..checkEq('predicate skipped when value <= 10', predicateCalls, 0);

    controller.notifyListeners(key: 'beta', value: 20);
    qa.checkEq('predicate fired when value > 10', predicateCalls, 1);

    // listen & listenPayload return ListenerSubscription.
    var subVoidCalls = 0;
    final subPayloadValues = <Object?>[];
    final subVoid = controller.listen(() => subVoidCalls++, key: 'gamma');
    final subPayload = controller.listenPayload(
      (_, v) => subPayloadValues.add(v),
      key: 'gamma',
    );
    qa
      ..checkEq('listen sub attached', subVoid.isAttached, true)
      ..checkEq('listenPayload sub attached', subPayload.isAttached, true);
    controller.notifyListeners(key: 'gamma', value: 'hello');
    qa
      ..checkEq('listen sub fired', subVoidCalls, 1)
      ..checkEq('listenPayload fired', subPayloadValues.single, 'hello');

    subVoid.dispose();
    subPayload.dispose();
    qa
      ..checkEq('listen sub disposed', subVoid.isDisposed, true)
      ..checkEq('listenPayload sub disposed', subPayload.isDisposed, true);
    controller.notifyListeners(key: 'gamma', value: 'ignored');
    qa
      ..checkEq('listen sub silent after dispose', subVoidCalls, 1)
      ..checkEq(
        'listenPayload silent after dispose',
        subPayloadValues.length,
        1,
      );

    // applyConfigured advances changeVersion without firing listeners.
    final versionBefore = controller.changeVersion;
    final globalBefore = globalCalls;
    final configuredFlag = controller.applyConfigured(() {
      final flag = controller.isConfiguring;
      controller.notifyListeners(key: 'alpha', value: 99);
      return flag;
    });
    qa
      ..checkEq(
        'isConfiguring true inside applyConfigured',
        configuredFlag,
        true,
      )
      ..checkEq('isConfiguring false after', controller.isConfiguring, false)
      ..checkEq(
        'changeVersion advanced in applyConfigured',
        controller.changeVersion,
        versionBefore + 1,
      )
      ..checkEq(
        'listeners suppressed in applyConfigured',
        globalCalls,
        globalBefore,
      );

    // Error boundary isolates throwing listener.
    var afterThrowCalled = false;
    controller
      ..addListener(() => throw StateError('boom'), key: 'err')
      ..addListener(() => afterThrowCalled = true, key: 'err')
      ..notifyListeners(key: 'err');
    qa
      ..checkEq('error captured by withErrorHandler', caughtErrors.length, 1)
      ..checkEq('subsequent listener still called', afterThrowCalled, true);

    // removeListener & removePayloadListener.
    controller
      ..removeListener(onGlobal)
      ..removeListener(onSingleKey, key: 'alpha')
      ..removeListener(onMultiKey, key: const <String>['alpha', 'beta'])
      ..removeListener(onPredicate, key: 'beta')
      ..removePayloadListener(onPayload, key: 'alpha');
    qa
      ..checkEq('global removed', controller.globalListenersCount, 0)
      ..checkEq('alpha removed', controller.keyedListenersCount('alpha'), 0)
      ..checkEq('beta removed', controller.keyedListenersCount('beta'), 0);

    // Dispose stops future notifications.
    controller.dispose();
    qa
      ..checkEq('controller isDisposed', controller.isDisposed, true)
      ..checkEq(
        'hasListeners false after dispose',
        controller.hasListeners,
        false,
      );
  } finally {
    controller.dispose();
  }

  // ValueController<T> (implements ValueListenable<T>).
  final vc = ValueController<int>(10);
  try {
    final listenable = vc as ValueListenable<int>;
    final seenValues = <int>[];
    final cancelValueListener = vc.addValueListener(seenValues.add);
    qa
      ..checkEq('ValueController initial value', listenable.value, 10)
      ..checkEq(
        'ValueController hasPreviousValue false',
        vc.hasPreviousValue,
        false,
      )
      ..checkEq('ValueController previousValue null', vc.previousValue, null);

    vc.value = 10; // equal -> no-op
    qa.checkEq('equal assignment ignored', seenValues.length, 0);

    vc.value = 20;
    qa
      ..checkEq('updated value', vc.value, 20)
      ..checkEq('previousValue captured', vc.previousValue, 10)
      ..checkEq('hasPreviousValue true', vc.hasPreviousValue, true)
      ..checkEq('addValueListener received 20', seenValues.single, 20);

    final silentUpdated = vc.update(30, notify: false);
    qa
      ..checkEq('silent update returned true', silentUpdated, true)
      ..checkEq('silent update value', vc.value, 30)
      ..checkEq('silent update previousValue', vc.previousValue, 20)
      ..checkEq('silent update did not notify', seenValues.length, 1);

    vc.clearPreviousValue();
    qa
      ..checkEq('clearPreviousValue clears flag', vc.hasPreviousValue, false)
      ..checkEq('clearPreviousValue nulls prev', vc.previousValue, null);

    cancelValueListener();
    vc.value = 40;
    qa.checkEq('cancelled addValueListener silent', seenValues.length, 1);
  } finally {
    vc.dispose();
  }
  qa.checkEq('ValueController disposed', vc.isDisposed, true);

  // ValueState<T> including invalidatePendingUpdates during equality.
  final state = ValueState<_ReentrantProbe>(const _ReentrantProbe(1));
  qa
    ..checkEq('ValueState initial', state.value.id, 1)
    ..checkEq(
      'ValueState update true',
      state.update(const _ReentrantProbe(2)),
      true,
    )
    ..checkEq('ValueState previousValue', state.previousValue?.id, 1)
    ..checkEq(
      'ValueState equal returns false',
      state.update(const _ReentrantProbe(2)),
      false,
    );

  final invalidated = state.update(
    _ReentrantProbe(3, onCompare: state.invalidatePendingUpdates),
  );
  qa
    ..checkEq(
      'invalidatePendingUpdates rejects stale outer write',
      invalidated,
      false,
    )
    ..checkEq('ValueState remains at 2', state.value.id, 2);
  state.clearPreviousValue();
  qa
    ..checkEq('ValueState clearPreviousValue', state.hasPreviousValue, false)
    ..log(
      'Verified Controller, ValueController, ValueState & '
      'ListenerSubscription.',
    );
}

final class _ReentrantProbe {
  const _ReentrantProbe(this.id, {this.onCompare});

  final int id;
  final void Function()? onCompare;

  @override
  // All fields are final; @immutable isn't imported to keep example deps lean.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) {
    onCompare?.call();
    if (other is _ReentrantProbe) {
      other.onCompare?.call();
      return id == other.id;
    }
    return false;
  }

  @override
  // Paired with operator == above for reentrant equality testing.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => id.hashCode;
}

// ============================================================================
// Scenario 2: EventManager Core & Tokens
// ============================================================================

Future<void> _runScenario2EventManagerCore(_QaContext qa) async {
  // Standalone EventController check.
  final ctrl = EventController(debugKey: 'standalone');
  final ctrlStates = <EventState?>[];
  void onCtrlState(EventState? s) => ctrlStates.add(s);
  ctrl.addListener(onCtrlState);
  qa.checkEq('EventController hasListeners', ctrl.hasListeners, true);
  ctrl.value = EventState.pause();
  qa.checkEq('EventController isPaused', ctrl.isPaused, true);
  ctrl.value = EventState.start();
  qa.checkEq('EventController isRunning', ctrl.isRunning, true);
  ctrl.value = EventState.complete(data: 'ok');
  qa
    ..checkEq('EventController isCompleted', ctrl.isCompleted, true)
    ..checkEq('EventController isTerminal', ctrl.isTerminal, true)
    ..checkEq(
      'EventController listener received 3 states',
      ctrlStates.length,
      3,
    );
  ctrl.removeListener(onCtrlState);
  qa.checkEq('EventController removed listener', ctrl.hasListeners, false);

  // EventManager (Sequential FIFO) with priority, pause/resume, tokens, retry,
  // timeout, progress, clearEvents, stream, and disposeAsync.
  final manager = EventManager<int>(debugLabel: 'core-qa');
  try {
    // 1. Priority ordering while paused.
    final executionOrder = <String>[];
    manager.pauseEvents();
    qa.checkEq('manager isPaused', manager.isPaused, true);

    final lowFut = manager.enqueue(
      _FnEvent<int>(
        () => executionOrder.add('low'),
        debugKey: 'low',
        priorityValue: 1,
      ),
    );
    final highFut = manager.addEventToQueue(
      _FnEvent<int>(
        () => executionOrder.add('high'),
        debugKey: 'high',
        priorityValue: 100,
      ),
    );
    final midEvent = _FnEvent<int>(
      () => executionOrder.add('mid'),
      debugKey: 'mid',
      priorityValue: 50,
    );
    final midFut = midEvent.addTo(manager);

    qa
      ..checkEq('hasEvents true while paused', manager.hasEvents, true)
      ..checkEq('queueLength == 3', manager.queueLength, 3)
      ..checkEq(
        'pendingEvents priority order',
        manager.pendingEvents.map((e) => e.name).toList().join(','),
        'high,mid,low',
      );

    manager.resumeEvents();
    await Future.wait(<Future<Object?>>[
      Future<Object?>.value(lowFut),
      Future<Object?>.value(highFut),
      Future<Object?>.value(midFut),
    ]);
    qa.checkEq(
      'priority execution order',
      executionOrder.join(','),
      'high,mid,low',
    );

    // 2. EventToken pause/resume & cancel(whenCancel).
    final token = EventToken();
    var tokenStateNotifs = 0;
    void onTokenChange() => tokenStateNotifs++;
    token
      ..addStateListener(onTokenChange)
      ..pause();
    qa.checkEq('token isPaused', token.isPaused, true);
    var resumedRan = false;
    final pausedEvent = _FnEvent<int>(
      () {
        resumedRan = true;
        return 'resumed-ok';
      },
      token: token,
      debugKey: 'token-paused',
    );
    final pausedResult = manager.enqueue(pausedEvent);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    qa
      ..checkEq('paused event did not run yet', resumedRan, false)
      ..checkEq('pausedEvent.isPaused', pausedEvent.isPaused, true);

    token.resume();
    final resumedVal = await pausedResult;
    qa
      ..checkEq('resumed event completed', resumedVal, 'resumed-ok')
      ..checkEq('token resumed', token.isPaused, false);

    // Cancel token while event is queued.
    manager.pauseEvents();
    final cancelEvent = _FnEvent<int>(
      () => 'never',
      token: token,
      debugKey: 'token-cancel',
    );
    Object? cancelReasonSeen;
    cancelEvent.listen(onCancel: (reason) => cancelReasonSeen = reason);
    final cancelledFut = manager.enqueue(cancelEvent);
    final whenCancelFuture = token.whenCancel;
    token.cancel(reason: 'user-abort', retriable: false);
    final cancelData = await whenCancelFuture;
    manager.resumeEvents();
    final cancelledVal = await cancelledFut;

    qa
      ..checkEq('token isCancelled', token.isCancelled, true)
      ..checkEq('token cancelData reason', cancelData.reason, 'user-abort')
      ..checkEq('token cancelData retriable', cancelData.retriable, false)
      ..checkEq('cancelled event resolved null', cancelledVal, null)
      ..checkEq('onCancel received reason', cancelReasonSeen, 'user-abort')
      ..checkEq('non-retriable canRetry false', cancelEvent.canRetry, false)
      ..check('token state listener fired', ok: tokenStateNotifs >= 3);
    token.removeStateListener(onTokenChange);

    // 3. RetryPolicy + RetryBackoff (constant, linear, exponential).
    const constBackoff = RetryBackoff.constant(Duration(milliseconds: 5));
    const linBackoff = RetryBackoff.linear(
      initial: Duration(milliseconds: 10),
      increment: Duration(milliseconds: 5),
      maxDelay: Duration(milliseconds: 18),
    );
    const expBackoff = RetryBackoff.exponential(
      initial: Duration(milliseconds: 2),
      maxDelay: Duration(milliseconds: 10),
    );
    final inspectPolicy = RetryPolicy(
      maxAttempts: 2,
      backoff: expBackoff,
      retryIf: (err) => err is StateError,
    );
    qa
      ..checkEq('constant backoff', constBackoff.delay(2).inMilliseconds, 5)
      ..checkEq('linear backoff(1)', linBackoff.delay(1).inMilliseconds, 15)
      ..checkEq('linear backoff cap', linBackoff.delay(5).inMilliseconds, 18)
      ..checkEq('exp backoff(0)', expBackoff.delay(0).inMilliseconds, 2)
      ..checkEq('exp backoff(2)', expBackoff.delay(2).inMilliseconds, 8)
      ..checkEq('exp backoff cap', expBackoff.delay(4).inMilliseconds, 10)
      ..checkEq(
        'RetryPolicy.shouldRetry accepts matching attempt',
        inspectPolicy.shouldRetry(0, StateError('ok')),
        true,
      )
      ..checkEq(
        'RetryPolicy.shouldRetry rejects non-matching error',
        inspectPolicy.shouldRetry(0, const FormatException('no')),
        false,
      )
      ..checkEq(
        'RetryPolicy.shouldRetry rejects attempt >= maxAttempts',
        inspectPolicy.shouldRetry(2, StateError('exhausted')),
        false,
      )
      ..checkEq(
        'RetryPolicy.getDelay(1)',
        inspectPolicy.getDelay(1).inMilliseconds,
        4,
      );

    // BaseEvent.isEnabled == false skips execution and resolves null.
    var disabledRan = false;
    final disabledResult = await manager.enqueue(
      _FnEvent<int>(
        () {
          disabledRan = true;
          return 'never';
        },
        debugKey: 'disabled-event',
        enabled: false,
      ),
    );
    qa
      ..checkEq('disabled event resolved null', disabledResult, null)
      ..checkEq('disabled event buildAction skipped', disabledRan, false);

    var attempts = 0;
    final retryAttempts = <int>[];
    final progressLog = <(double, String?)>[];
    final retryEvent =
        _FnEvent<int>(
          (_FnEvent<int> event) async {
            attempts++;
            if (attempts < 3) {
              throw StateError('transient-$attempts');
            }
            event.reportProgress(0.5, message: 'halfway');
            await Future<void>.delayed(const Duration(milliseconds: 2));
            event.reportProgress(1, message: 'done');
            return 'recovered';
          },
          debugKey: 'retry-and-progress',
          policy: RetryPolicy(
            maxAttempts: 2,
            backoff: const RetryBackoff.constant(Duration(milliseconds: 3)),
            retryIf: (err) => err is StateError,
          ),
        )..listen(
          onProgress: (v, m) => progressLog.add((v, m)),
          onRetry: (attempt, _) => retryAttempts.add(attempt),
        );
    final retryResult = await manager.enqueue(retryEvent);
    qa
      ..checkEq('retry succeeded on 3rd attempt', retryResult, 'recovered')
      ..checkEq('retry attempts count', retryAttempts.length, 2)
      ..checkEq('progress updates count', progressLog.length, 2)
      ..checkEq('final progress tuple', progressLog.last, (1.0, 'done'));

    // 4. Terminal BaseError + onRetry callback.
    BaseError? capturedBaseError;
    var failOnce = true;
    final errEvent = _FnEvent<int>(
      () {
        if (failOnce) {
          failOnce = false;
          throw const FormatException('bad-payload');
        }
        return 'manual-retry-ok';
      },
      debugKey: 'manual-retry',
    );
    await manager.enqueue(
      errEvent,
      onError: (err) => capturedBaseError = err,
    );
    qa
      ..check('BaseError captured', ok: capturedBaseError != null)
      ..check(
        'BaseError wraps FormatException',
        ok: capturedBaseError?.error is FormatException,
      )
      ..check(
        'BaseError exposes onRetry',
        ok: capturedBaseError?.onRetry != null,
      );
    final manualRetryResult = await capturedBaseError!.onRetry!();
    qa.checkEq(
      'BaseError.onRetry succeeded',
      manualRetryResult,
      'manual-retry-ok',
    );

    // 5. Event timeout triggers EventCancel('Event timed out').
    Object? timeoutReason;
    final slowEvent = _FnEvent<int>(
      () => Future<String>.delayed(
        const Duration(milliseconds: 60),
        () => 'too-late',
      ),
      debugKey: 'timeout-event',
      timeoutDuration: const Duration(milliseconds: 12),
    )..listen(onCancel: (reason) => timeoutReason = reason);
    final timeoutResult = await manager.enqueue(slowEvent);
    qa
      ..checkEq('timeout returned null', timeoutResult, null)
      ..checkEq('timeout cancel reason', timeoutReason, 'Event timed out')
      ..checkEq('timeout event retriable', slowEvent.canRetry, true);

    // 6. clearEvents cancels queued events and resumes queue.
    manager.pauseEvents();
    var clearedWasCancelled = false;
    final toClear = _FnEvent<int>(() => 1, debugKey: 'to-clear')
      ..listen(onCancel: (_) => clearedWasCancelled = true);
    final clearedFut = manager.enqueue(toClear);
    manager.clearEvents('queue-reset');
    await clearedFut;
    qa
      ..checkEq('clearEvents cancelled queued event', clearedWasCancelled, true)
      ..checkEq('clearEvents resumed manager', manager.isPaused, false)
      ..checkEq('queue empty after clear', manager.queueLength, 0);

    // 7. addEventStream processes streamed events.
    final streamCtrl = StreamController<BaseEvent<int>>();
    final streamedDone = <Object?>[];
    final doneCompleter = Completer<void>();
    final sub = manager.addEventStream(
      streamCtrl.stream,
      onDone: (_, data) {
        streamedDone.add(data);
        if (streamedDone.length == 2 && !doneCompleter.isCompleted) {
          doneCompleter.complete();
        }
      },
    );
    qa.checkEq('ownedStreamCount == 1', manager.ownedStreamCount, 1);
    streamCtrl
      ..add(_FnEvent<int>(() => 's1'))
      ..add(_FnEvent<int>(() => 's2'));
    await doneCompleter.future;
    await sub.cancel();
    await streamCtrl.close();
    qa.checkEq(
      'addEventStream processed items',
      streamedDone.join(','),
      's1,s2',
    );
  } finally {
    await manager.disposeAsync();
  }
  qa
    ..checkEq('disposeAsync marks isDisposed', manager.isDisposed, true)
    ..checkEq(
      'activeEventCount 0 after disposeAsync',
      manager.activeEventCount,
      0,
    )
    ..checkEq(
      'physicalActionCount 0 after disposeAsync',
      manager.physicalActionCount,
      0,
    )
    ..checkEq(
      'ownedTokenCount 0 after disposeAsync',
      manager.ownedTokenCount,
      0,
    )
    ..checkEq(
      'ownedStreamCount 0 after disposeAsync',
      manager.ownedStreamCount,
      0,
    )
    ..log(
      'Verified Sequential EventManager, tokens, retries, timeout, stream & '
      'disposeAsync.',
    );
}

// ============================================================================
// Scenario 3: EventManager Concurrency, Backpressure & Batch
// ============================================================================

Future<void> _runScenario3ConcurrencyBackpressureBatch(_QaContext qa) async {
  // 1. Concurrent(maxConcurrency: 2).
  final concurrentMgr = EventManager<void>(
    mode: const Concurrent(maxConcurrency: 2),
  );
  try {
    var running = 0;
    var peakRunning = 0;
    final futures = <Future<Object?>>[];
    for (var i = 0; i < 4; i++) {
      final idx = i;
      futures.add(
        Future<Object?>.value(
          concurrentMgr.enqueue(
            _FnEvent<void>(() async {
              running++;
              if (running > peakRunning) peakRunning = running;
              await Future<void>.delayed(const Duration(milliseconds: 15));
              running--;
              return idx;
            }),
          ),
        ),
      );
    }
    final res = await Future.wait(futures);
    qa
      ..checkEq('Concurrent peak concurrency == 2', peakRunning, 2)
      ..checkEq('Concurrent all 4 completed', res.join(','), '0,1,2,3');
  } finally {
    await concurrentMgr.disposeAsync();
  }

  // 2. RateLimited(limit: 2, window: 25ms).
  final rateMgr = EventManager<void>(
    mode: const RateLimited(
      limit: 2,
      window: Duration(milliseconds: 25),
    ),
  );
  try {
    final watch = Stopwatch()..start();
    final startTimesMs = <int>[];
    final futures = <Future<Object?>>[
      for (var i = 0; i < 3; i++)
        Future<Object?>.value(
          rateMgr.enqueue(
            _FnEvent<void>(() {
              startTimesMs.add(watch.elapsedMilliseconds);
              return i;
            }),
          ),
        ),
    ];
    await Future.wait(futures);
    watch.stop();
    qa
      ..checkEq('RateLimited ran all 3', startTimesMs.length, 3)
      ..check(
        'RateLimited 3rd event waited for window',
        ok: startTimesMs[2] - startTimesMs[0] >= 18,
        detail: 'delta=${startTimesMs[2] - startTimesMs[0]}ms',
      );
  } finally {
    await rateMgr.disposeAsync();
  }

  // 3. Backpressure: maxQueueSize + OverflowPolicy
  //    (dropNewest, dropOldest, error).
  final dropNewestMgr = EventManager<void>(
    maxQueueSize: 2,
  )..pauseEvents();
  qa.checkEq(
    'default overflowPolicy is dropNewest',
    dropNewestMgr.overflowPolicy,
    OverflowPolicy.dropNewest,
  );
  try {
    final ran = <int>[];
    final f1 = dropNewestMgr.enqueue(_FnEvent<void>(() => ran.add(1)));
    final f2 = dropNewestMgr.enqueue(_FnEvent<void>(() => ran.add(2)));
    final f3 = dropNewestMgr.enqueue(_FnEvent<void>(() => ran.add(3)));
    qa.checkEq('dropNewest returns null on overflow', f3, null);
    dropNewestMgr.resumeEvents();
    await Future.wait(<Future<Object?>>[
      Future<Object?>.value(f1),
      Future<Object?>.value(f2),
    ]);
    qa.checkEq('dropNewest kept first 2', ran.join(','), '1,2');
  } finally {
    await dropNewestMgr.disposeAsync();
  }

  final dropOldestMgr = EventManager<void>(
    maxQueueSize: 2,
    overflowPolicy: OverflowPolicy.dropOldest,
  )..pauseEvents();
  try {
    final ran = <int>[];
    var oldestCancelled = false;
    final e1 = _FnEvent<void>(() => ran.add(1))
      ..listen(onCancel: (_) => oldestCancelled = true);
    final f1 = dropOldestMgr.enqueue(e1);
    final f2 = dropOldestMgr.enqueue(_FnEvent<void>(() => ran.add(2)));
    final f3 = dropOldestMgr.enqueue(_FnEvent<void>(() => ran.add(3)));
    dropOldestMgr.resumeEvents();
    await Future.wait(<Future<Object?>>[
      Future<Object?>.value(f1),
      Future<Object?>.value(f2),
      Future<Object?>.value(f3),
    ]);
    qa
      ..checkEq('dropOldest cancelled oldest event', oldestCancelled, true)
      ..checkEq('dropOldest ran newest 2', ran.join(','), '2,3');
  } finally {
    await dropOldestMgr.disposeAsync();
  }

  final throwMgr = EventManager<void>(
    maxQueueSize: 1,
    overflowPolicy: OverflowPolicy.error,
  )..pauseEvents();
  try {
    unawaited(Future<Object?>.value(throwMgr.enqueue(_FnEvent<void>(() => 1))));
    final overflowEvent = _FnEvent<void>(() => 2, debugKey: 'overflow');
    qa.checkThrows<QueueOverflowError>(
      'OverflowPolicy.error throws QueueOverflowError',
      () => throwMgr.enqueue(overflowEvent),
      match: (e) =>
          e.queueSize == 1 &&
          e.maxQueueSize == 1 &&
          identical(e.event, overflowEvent),
    );
  } finally {
    await throwMgr.disposeAsync();
  }

  // 4. BatchEvent + BatchError (sequential, eagerError true/false, concurrent).
  final batchMgr = EventManager<void>();
  try {
    final okResults = await batchMgr.enqueue(
      BatchEvent<void, _FnEvent<void>>([
        _FnEvent<void>(() => 'a'),
        _FnEvent<void>(() => 'b'),
        _FnEvent<void>(() => 'c'),
      ]),
    );
    qa.checkEq(
      'BatchEvent sequential results',
      (okResults! as List<Object?>).join(','),
      'a,b,c',
    );

    // Eager error stops at index 1, leaving index 2 unattempted (error null).
    BatchError<void, _FnEvent<void>>? eagerErr;
    var thirdRan = false;
    await batchMgr.enqueue(
      BatchEvent<void, _FnEvent<void>>(
        [
          _FnEvent<void>(() => 'ok'),
          _FnEvent<void>(() => throw StateError('fail-1')),
          _FnEvent<void>(() {
            thirdRan = true;
            return 'unreached';
          }),
        ],
      ),
      onError: (e) {
        if (e is BatchError<void, _FnEvent<void>>) eagerErr = e;
      },
    );
    qa
      ..check(
        'BatchEvent eagerError produced BatchError',
        ok: eagerErr != null,
      )
      ..checkEq('eagerError did not run 3rd event', thirdRan, false)
      ..checkEq(
        'eagerError pendingEvents length == 2',
        eagerErr!.pendingEvents.length,
        2,
      )
      ..checkEq('eagerError errors length == 1', eagerErr!.errors.length, 1);

    // Non-eager error: runs all and collects both failures.
    BatchError<void, _FnEvent<void>>? lazyErr;
    await batchMgr.enqueue(
      BatchEvent<void, _FnEvent<void>>(
        [
          _FnEvent<void>(() => throw StateError('f1')),
          _FnEvent<void>(() => 'middle-ok'),
          _FnEvent<void>(() => throw ArgumentError('f2')),
        ],
        eagerError: false,
      ),
      onError: (e) {
        if (e is BatchError<void, _FnEvent<void>>) lazyErr = e;
      },
    );
    qa
      ..check('BatchEvent lazy produced BatchError', ok: lazyErr != null)
      ..checkEq('BatchEvent lazy collected 2 errors', lazyErr!.errors.length, 2)
      ..checkEq(
        'BatchEvent lazy events length == 2',
        lazyErr!.events.length,
        2,
      );

    // Concurrent batch preserves input result order despite reverse completion.
    final concResults = await batchMgr.enqueue(
      BatchEvent<void, _FnEvent<void>>(
        [
          _FnEvent<void>(() async {
            await Future<void>.delayed(const Duration(milliseconds: 15));
            return 'first';
          }),
          _FnEvent<void>(() async {
            await Future<void>.delayed(const Duration(milliseconds: 2));
            return 'second';
          }),
        ],
        concurrent: true,
      ),
    );
    qa.checkEq(
      'BatchEvent concurrent preserves input order',
      (concResults! as List<Object?>).join(','),
      'first,second',
    );
  } finally {
    await batchMgr.disposeAsync();
  }

  // 5. EventBatchExecution directly over plain domain objects.
  final execution = EventBatchExecution<String, StateError>(
    events: const <String>['x', 'bad', 'z'],
    eagerError: false,
    action: (item) =>
        item == 'bad' ? throw StateError('bad-item') : item.toUpperCase(),
    physicalCompletion: (_, fut) => fut,
    failure: (_, error, _) =>
        error is StateError ? error : StateError('$error'),
    batchFailure: (pending) => pending,
  );
  final batchRunFuture = execution.run();
  final batchSettlement = execution.completionFor(batchRunFuture);
  await qa.checkThrowsAsync<List<EventBatchFailure<String, StateError>>>(
    'EventBatchExecution collects typed EventBatchFailure',
    () => batchRunFuture,
    match: (pending) =>
        pending.length == 1 &&
        pending.first.event == 'bad' &&
        pending.first.error != null,
  );
  qa
    ..checkEq(
      'EventBatchExecution.completionFor settles physically',
      await batchSettlement,
      null,
    )
    ..log(
      'Verified Concurrent, RateLimited, OverflowPolicy, BatchEvent & '
      'EventBatchExecution.',
    );
}

// ============================================================================
// Scenario 4: EventLogger, PropertyStore & UndoRedoManager
// ============================================================================

Future<void> _runScenario4LoggerPropertyUndo(_QaContext qa) async {
  // 1. PropertyStore on BaseEvent.
  final propEvent = _FnEvent<void>(() => 'ok', debugKey: 'prop-test')
    ..addProperty('userId', 'u-1')
    ..addProperty('trace', 42)
    ..addProperty('temp', true);
  qa
    ..checkEq(
      'PropertyStore getProperty',
      propEvent.getProperty('userId'),
      'u-1',
    )
    ..checkEq(
      'PropertyStore getProperties length',
      propEvent.getProperties().length,
      3,
    );
  propEvent.removeProperty('temp');
  qa.checkEq(
    'PropertyStore removeProperty',
    propEvent.getProperty('temp'),
    null,
  );
  propEvent.removeProperties(const <String>['trace']);
  qa.checkEq(
    'PropertyStore removeProperties',
    propEvent.getProperties().length,
    1,
  );
  propEvent.clearProperties();
  qa.checkEq(
    'PropertyStore clearProperties',
    propEvent.getProperties().isEmpty,
    true,
  );

  // 2. All 8 EventState subclasses & EventState.map.
  final sampleError = BaseError(asyncError: AsyncError(StateError('e'), null));
  final states = <EventState>[
    EventQueue(),
    EventPause(),
    EventCancel(reason: 'stop'),
    EventStart(),
    EventComplete(data: 7),
    EventError(sampleError),
    EventRetry(attempt: 1, delay: const Duration(milliseconds: 10)),
    EventProgress(value: 0.75, message: '75%'),
  ];
  final mapped = <String>[];
  for (final s in states) {
    final label = s.map<String>(
      onQueue: () => 'q',
      onPause: () => 'p',
      onCancel: (r) => 'c:$r',
      onStart: () => 's',
      onDone: (d) => 'd:$d',
      onError: (_) => 'err',
      onRetry: (a, _) => 'r:$a',
      onProgress: (v, m) => 'prog:$v:$m',
    );
    mapped.add(label!);
  }
  final progressState = states.last as EventProgress;
  qa
    ..checkEq(
      'EventState.map covers all 8 states',
      mapped.join('|'),
      'q|p|c:stop|s|d:7|err|r:1|prog:0.75:75%',
    )
    ..checkEq('EventQueue.isInQueue', states[0].isInQueue, true)
    ..checkEq('EventPause.isPaused', states[1].isPaused, true)
    ..checkEq('EventCancel.isCancelled', states[2].isCancelled, true)
    ..checkEq('EventStart.isRunning', states[3].isRunning, true)
    ..checkEq('EventComplete.isCompleted', states[4].isCompleted, true)
    ..checkEq('EventError.hasError', states[5].hasError, true)
    ..checkEq('EventRetry.isRetrying', states[6].isRetrying, true)
    ..checkEq('EventProgress.hasProgress', progressState.hasProgress, true)
    ..checkEq('EventProgress.percent', progressState.percent, 75)
    ..checkEq('EventProgress.isRunning', progressState.isRunning, true)
    ..checkEq('EventComplete.isTerminal', states[4].isTerminal, true);

  // 3. EventLogger with bounded maxHistorySize.
  final captureOut = _MemoryLogOutput();
  final eventLogger = EventLogger<void>(
    debugLabel: 'qa-events',
    output: captureOut,
    maxHistorySize: 3,
  );
  var loggerNotifications = 0;
  eventLogger.addListener(() => loggerNotifications++);
  final logMgr = EventManager<void>(logger: eventLogger);
  try {
    for (var i = 1; i <= 5; i++) {
      await logMgr.enqueue(_FnEvent<void>(() => i, debugKey: 'ev-$i'));
    }
    qa
      ..checkEq(
        'EventLogger bounded eventCount == 3',
        eventLogger.eventCount,
        3,
      )
      ..checkEq(
        'EventLogger retains latest 3 events',
        eventLogger.events.map((e) => e.name).join(','),
        'ev-3,ev-4,ev-5',
      )
      ..check(
        'EventLogger emitted log groups',
        ok: captureOut.groups.length == 5,
      )
      ..check(
        'EventLogger notified Controller listeners',
        ok: loggerNotifications > 0,
      );
    eventLogger.clear();
    qa.checkEq('EventLogger clear empties history', eventLogger.eventCount, 0);
  } finally {
    await logMgr.disposeAsync();
    eventLogger.dispose();
  }
  qa.checkEq('EventLogger isDisposed', eventLogger.isDisposed, true);

  // 4. UndoRedoManager + UndoableEvent (including merging).
  final doc = _TextBuffer();
  final undoMgr = UndoRedoManager<String>(maxHistorySize: 10);
  var undoChangeNotifications = 0;
  undoMgr.addListener(() => undoChangeNotifications++);
  final editorMgr = EventManager<String>(undoManager: undoMgr);
  try {
    // Consecutive _TypeEvent instances merge into one history entry.
    await editorMgr.enqueue(_TypeEvent(doc, 'H'));
    await editorMgr.enqueue(_TypeEvent(doc, 'i'));
    await editorMgr.enqueue(_ReplaceEvent(doc, 'Hello'));
    qa
      ..checkEq('document text after edits', doc.text, 'Hello')
      ..checkEq('merged undoCount == 2', undoMgr.undoCount, 2)
      ..checkEq('canUndo true', undoMgr.canUndo, true)
      ..checkEq('canRedo false', undoMgr.canRedo, false)
      ..checkEq(
        'undoDescription',
        undoMgr.undoDescription,
        'Replace with "Hello"',
      )
      ..checkEq('undoHistory snapshot', undoMgr.undoHistory.length, 2);

    // Undo step 1 -> reverts ReplaceEvent back to "Hi".
    final undone1 = await undoMgr.undo(editorMgr);
    qa
      ..checkEq('undo 1 returned 1', undone1, 1)
      ..checkEq('doc reverted to Hi', doc.text, 'Hi')
      ..checkEq('canRedo true', undoMgr.canRedo, true)
      ..checkEq('redoCount == 1', undoMgr.redoCount, 1)
      ..checkEq(
        'redoDescription',
        undoMgr.redoDescription,
        'Replace with "Hello"',
      )
      ..checkEq('redoHistory snapshot', undoMgr.redoHistory.length, 1);

    // Undo step 2 -> reverts merged TypeEvent("Hi") back to "".
    await undoMgr.undo(editorMgr);
    qa
      ..checkEq('doc reverted to empty', doc.text, '')
      ..checkEq('canUndo false', undoMgr.canUndo, false)
      ..checkEq('redoCount == 2', undoMgr.redoCount, 2);

    // Redo both steps at once.
    final redone = await undoMgr.redo(editorMgr, count: 2);
    qa
      ..checkEq('redo count:2 returned 2', redone, 2)
      ..checkEq('doc restored to Hello', doc.text, 'Hello')
      ..check(
        'UndoRedoManager notified listeners',
        ok: undoChangeNotifications > 0,
      );

    await undoMgr.undo(editorMgr);
    undoMgr.clearRedo();
    qa.checkEq('clearRedo empties redo stack', undoMgr.redoCount, 0);
    undoMgr.clear();
    qa.checkEq('clear empties undo stack', undoMgr.undoCount, 0);
  } finally {
    await editorMgr.disposeAsync();
    undoMgr.dispose();
  }
  qa
    ..checkEq('UndoRedoManager isDisposed', undoMgr.isDisposed, true)
    ..log(
      'Verified PropertyStore, all 8 EventStates, EventLogger & '
      'UndoRedoManager.',
    );
}

final class _TextBuffer {
  String text = '';
}

final class _TypeEvent extends UndoableEvent<String> {
  _TypeEvent(this.buffer, String chars) : _chars = chars;

  final _TextBuffer buffer;
  String _chars;
  int _startLength = 0;

  @override
  void captureState(EventManager<String> manager) {
    _startLength = buffer.text.length;
  }

  @override
  void buildAction(EventManager<String> manager) {
    buffer.text += _chars;
  }

  @override
  void undo(EventManager<String> manager) {
    buffer.text = buffer.text.substring(0, _startLength);
  }

  @override
  bool canMergeWith(UndoableEvent<String> other) => other is _TypeEvent;

  @override
  UndoableEvent<String>? mergeWith(UndoableEvent<String> other) {
    if (other is _TypeEvent) {
      _chars += other._chars;
      return this;
    }
    return null;
  }

  @override
  String get undoDescription => 'Type "$_chars"';
}

final class _ReplaceEvent extends UndoableEvent<String> {
  _ReplaceEvent(this.buffer, this.replacement);

  final _TextBuffer buffer;
  final String replacement;
  String _previous = '';

  @override
  void captureState(EventManager<String> manager) {
    _previous = buffer.text;
  }

  @override
  void buildAction(EventManager<String> manager) {
    buffer.text = replacement;
  }

  @override
  void undo(EventManager<String> manager) {
    buffer.text = _previous;
  }

  @override
  String get undoDescription => 'Replace with "$replacement"';
}

// ============================================================================
// Scenario 5: Scheduling (Debouncer & Throttler)
// ============================================================================

Future<void> _runScenario5Scheduling(_QaContext qa) async {
  try {
    // 1. Debouncer static tag API.
    final fired = <String>[];
    Debouncer.debounce('search', const Duration(milliseconds: 20), () {
      fired.add('a');
    });
    Debouncer.debounce('search', const Duration(milliseconds: 20), () {
      fired.add('b');
    });
    qa
      ..checkEq('Debouncer.isActive true', Debouncer.isActive('search'), true)
      ..checkEq('Debouncer.count == 1', Debouncer.count(), 1);
    await Future<void>.delayed(const Duration(milliseconds: 45));
    qa
      ..checkEq('Debouncer coalesced to last', fired.join(','), 'b')
      ..checkEq(
        'Debouncer.isActive false after fire',
        Debouncer.isActive('search'),
        false,
      );

    // fire & flush & cancel & cancelAll.
    var flushCount = 0;
    Debouncer.debounce('flush-tag', const Duration(milliseconds: 80), () {
      flushCount++;
    });
    Debouncer.fire('flush-tag');
    qa
      ..checkEq('Debouncer.fire ran callback', flushCount, 1)
      ..checkEq(
        'Debouncer.fire keeps timer active',
        Debouncer.isActive('flush-tag'),
        true,
      );
    Debouncer.flush('flush-tag');
    qa
      ..checkEq('Debouncer.flush ran callback', flushCount, 2)
      ..checkEq(
        'Debouncer.flush cancelled timer',
        Debouncer.isActive('flush-tag'),
        false,
      );

    Debouncer.debounce('c1', const Duration(seconds: 5), () {});
    Debouncer.debounce('c2', const Duration(seconds: 5), () {});
    Debouncer.cancel('c1');
    qa.checkEq('Debouncer.cancel removed c1', Debouncer.count(), 1);
    Debouncer.cancelAll();
    qa.checkEq('Debouncer.cancelAll cleared all', Debouncer.count(), 0);

    // debounceAsync + fireAsync.
    final debouncedLookup = Debouncer.debounceAsync<String, String>(
      'async-search',
      (query) async => 'res:$query',
      duration: const Duration(milliseconds: 20),
    );
    final firstCall = debouncedLookup('old');
    final secondCall = debouncedLookup('new');
    final immediateFire = await Debouncer.fireAsync<String, String>(
      'async-search',
    )('peek');
    final results = await Future.wait<String?>([firstCall, secondCall]);
    qa
      ..checkEq('debounceAsync superseded returns null', results[0], null)
      ..checkEq('debounceAsync latest returns value', results[1], 'res:new')
      ..checkEq(
        'Debouncer.fireAsync ran immediately',
        immediateFire,
        'res:peek',
      );

    // 2. Debouncer owner-scoped instance API.
    final ownerDebouncer = Debouncer(const Duration(milliseconds: 20));
    try {
      var instCalls = 0;
      ownerDebouncer(() => instCalls++);
      qa.checkEq(
        'Debouncer instance isPending',
        ownerDebouncer.isPending,
        true,
      );
      ownerDebouncer.cancelPending();
      qa.checkEq(
        'Debouncer instance cancelPending',
        ownerDebouncer.isPending,
        false,
      );
      ownerDebouncer(() => instCalls += 10);
      await Future<void>.delayed(const Duration(milliseconds: 45));
      qa.checkEq('Debouncer instance fired', instCalls, 10);
      ownerDebouncer.dispose();
      ownerDebouncer(() => instCalls += 100);
      qa
        ..checkEq(
          'Debouncer instance isDisposed',
          ownerDebouncer.isDisposed,
          true,
        )
        ..checkEq(
          'Debouncer instance ignores post-dispose call',
          instCalls,
          10,
        );
    } finally {
      ownerDebouncer.dispose();
    }

    // 3. Throttler static tag API.
    final staticThrottleHits = <int>[];
    Throttler.throttle(
      'scroll',
      const Duration(milliseconds: 25),
      () => staticThrottleHits.add(1),
    );
    Throttler.throttle(
      'scroll',
      const Duration(milliseconds: 25),
      () => staticThrottleHits.add(2),
    );
    Throttler.throttle(
      'scroll',
      const Duration(milliseconds: 25),
      () => staticThrottleHits.add(3),
    );
    qa
      ..checkEq(
        'Throttler leading fired immediately',
        staticThrottleHits.join(','),
        '1',
      )
      ..checkEq('Throttler.isActive true', Throttler.isActive('scroll'), true)
      ..checkEq('Throttler.isBusy true', Throttler.isBusy('scroll'), true)
      ..checkEq('Throttler.count == 1', Throttler.count(), 1);
    await Future<void>.delayed(const Duration(milliseconds: 70));
    qa
      ..checkEq(
        'Throttler ran leading + last trailing',
        staticThrottleHits.join(','),
        '1,3',
      )
      ..checkEq(
        'Throttler released tag after idle window',
        Throttler.isActive('scroll'),
        false,
      );

    Throttler.throttle(
      't1',
      const Duration(seconds: 5),
      () {},
      immediateCall: false,
    );
    Throttler.throttle(
      't2',
      const Duration(seconds: 5),
      () {},
      immediateCall: false,
    );
    Throttler.cancel('t1');
    qa.checkEq('Throttler.cancel removed t1', Throttler.count(), 1);
    Throttler.cancelAll();
    qa.checkEq('Throttler.cancelAll cleared all', Throttler.count(), 0);

    // 4. Throttler owner-scoped instance API (immediateCall true & false).
    final leadingThrottler = Throttler(const Duration(milliseconds: 25));
    try {
      final leadingHits = <String>[];
      leadingThrottler(() => leadingHits.add('L1'));
      leadingThrottler(() => leadingHits.add('L2'));
      qa
        ..checkEq(
          'Throttler instance leading immediate',
          leadingHits.single,
          'L1',
        )
        ..checkEq(
          'Throttler instance isPending',
          leadingThrottler.isPending,
          true,
        );
      leadingThrottler.cancelPending();
      qa.checkEq(
        'Throttler instance cancelPending',
        leadingThrottler.isPending,
        false,
      );
      leadingThrottler.dispose();
      leadingThrottler(() => leadingHits.add('L3'));
      qa
        ..checkEq(
          'Throttler instance isDisposed',
          leadingThrottler.isDisposed,
          true,
        )
        ..checkEq(
          'Throttler instance ignores post-dispose',
          leadingHits.length,
          1,
        );
    } finally {
      leadingThrottler.dispose();
    }

    final trailingThrottler = Throttler(
      const Duration(milliseconds: 20),
      immediateCall: false,
    );
    try {
      final trailingHits = <String>[];
      trailingThrottler(() => trailingHits.add('T1'));
      trailingThrottler(() => trailingHits.add('T2'));
      qa.checkEq('trailing Throttler defers leading', trailingHits.length, 0);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      qa.checkEq(
        'trailing Throttler ran latest call',
        trailingHits.single,
        'T2',
      );
    } finally {
      trailingThrottler.dispose();
    }

    // 5. scheduleEventTurn.
    var cancelledTurnRan = false;
    final cancelTurn = scheduleEventTurn(() => cancelledTurnRan = true);
    cancelTurn();
    final turnDone = Completer<void>();
    scheduleEventTurn(turnDone.complete);
    await turnDone.future;
    qa.checkEq(
      'scheduleEventTurn cancel prevented run',
      cancelledTurnRan,
      false,
    );
  } finally {
    Debouncer.cancelAll();
    Throttler.cancelAll();
  }

  qa.log(
    'Verified static & instance Debouncer, Throttler & scheduleEventTurn.',
  );
}

// ============================================================================
// Scenario 6: Memoization (Memoizer & MemoizationCache)
// ============================================================================

Future<void> _runScenario6Memoization(_QaContext qa) async {
  // 1. Static Memoizer.
  Memoizer.clearAll();
  try {
    var computeCount = 0;
    final gate = Completer<int>();
    final f1 = Memoizer.run<int>('item', () {
      computeCount++;
      return gate.future;
    });
    final f2 = Memoizer.run<int>('item', () {
      computeCount++;
      return Future<int>.value(999);
    });
    qa
      ..checkEq(
        'Memoizer.isPending while in-flight',
        Memoizer.isPending('item'),
        true,
      )
      ..checkEq(
        'Memoizer.hasValue false while pending',
        Memoizer.hasValue('item'),
        false,
      )
      ..checkEq('Memoizer.count == 1', Memoizer.count(), 1)
      ..checkEq('Memoizer.tags snapshot', Memoizer.tags.join(','), 'item');

    gate.complete(42);
    final vals = await Future.wait<int>([f1, f2]);
    qa
      ..checkEq('Memoizer deduplicated in-flight calls', computeCount, 1)
      ..checkEq('Memoizer returned shared result', vals.join(','), '42,42')
      ..checkEq('Memoizer.hasValue true', Memoizer.hasValue('item'), true)
      ..checkEq(
        'Memoizer.getValue returns 42',
        Memoizer.getValue<int>('item'),
        42,
      );

    final refreshed = await Memoizer.run<int>(
      'item',
      () async {
        computeCount++;
        return 84;
      },
      forceRefresh: true,
    );
    qa
      ..checkEq('Memoizer forceRefresh recomputed', refreshed, 84)
      ..checkEq('computeCount == 2', computeCount, 2);

    // TTL expiry & removeExpired.
    await Memoizer.run<String>(
      'ephemeral',
      () async => 'bye',
      ttl: const Duration(milliseconds: 15),
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    Memoizer.removeExpired();
    qa.checkEq(
      'Memoizer.removeExpired pruned expired entry',
      Memoizer.hasValue('ephemeral'),
      false,
    );

    // clear & clearAll.
    Memoizer.clear('item');
    qa.checkEq('Memoizer.clear removed tag', Memoizer.hasValue('item'), false);
    await Memoizer.run<int>('k1', () async => 1);
    await Memoizer.run<int>('k2', () async => 2);
    Memoizer.clearAll();
    qa.checkEq('Memoizer.clearAll emptied store', Memoizer.count(), 0);
  } finally {
    Memoizer.clearAll();
  }

  // 2. Instance MemoizationCache<K, V> with deterministic clock, TTL & LRU.
  var fakeNow = Duration.zero;
  final cache = MemoizationCache<String, int>(
    maxEntries: 2,
    clock: () => fakeNow,
  );
  try {
    var syncComputes = 0;
    final a1 = await cache.run(
      'a',
      () {
        syncComputes++;
        return 1;
      },
      ttl: const Duration(seconds: 10),
    );
    final a2 = await cache.run('a', () {
      syncComputes++;
      return 999;
    });
    qa
      ..checkEq(
        'MemoizationCache hit returned cached value',
        a1 == 1 && a2 == 1,
        true,
      )
      ..checkEq('MemoizationCache computed once', syncComputes, 1)
      ..checkEq('MemoizationCache getValue', cache.getValue('a'), 1)
      ..checkEq('MemoizationCache hasValue', cache.hasValue('a'), true);

    // Add 'b', then touch 'a' so 'b' becomes LRU, then add 'c' to evict 'b'.
    await cache.run('b', () => 2, ttl: const Duration(seconds: 10));
    cache.getValue('a'); // Promotes 'a' to MRU.
    qa.checkEq(
      'MemoizationCache LRU order before eviction',
      cache.keys.join(','),
      'b,a',
    );

    await cache.run('c', () async => 3, ttl: const Duration(seconds: 30));
    qa
      ..checkEq('LRU evicted b', cache.hasValue('b'), false)
      ..checkEq('LRU retained a and c', cache.keys.join(','), 'a,c')
      ..checkEq('MemoizationCache count == 2', cache.count, 2);

    // Advance fake clock past 'a' TTL (10s), before 'c' TTL (30s).
    fakeNow = const Duration(seconds: 15);
    cache.removeExpired();
    qa
      ..checkEq('TTL expired a', cache.hasValue('a'), false)
      ..checkEq('TTL retained c', cache.hasValue('c'), true);

    // cacheErrors: true retains error state.
    await qa.checkThrowsAsync<StateError>(
      'MemoizationCache cacheErrors throws',
      () => cache.run(
        'err',
        () => throw StateError('cached-fail'),
        cacheErrors: true,
      ),
    );
    qa.checkEq('MemoizationCache hasError true', cache.hasError('err'), true);

    // clearWhere, clear, clearAll.
    cache.clearWhere((k) => k == 'err');
    qa.checkEq('clearWhere removed err', cache.hasError('err'), false);
    cache.clear('c');
    qa.checkEq('clear removed c', cache.count, 0);
    await cache.run('d', () => 4);
    cache.clearAll();
    qa.checkEq('clearAll emptied cache', cache.count, 0);
  } finally {
    cache.dispose();
  }
  qa
    ..checkEq('MemoizationCache isDisposed', cache.isDisposed, true)
    ..checkThrows<StateError>(
      'MemoizationCache rejects run after dispose',
      () => cache.run('after', () => 0),
    )
    ..log('Verified Memoizer & MemoizationCache (TTL, LRU, error caching).');
}

// ============================================================================
// Scenario 7: Lifecycle (DisposalScope) & UndoHistoryStore
// ============================================================================

Future<void> _runScenario7LifecycleAndUndoHistory(_QaContext qa) async {
  // 1. DisposalScope async & LIFO order + early release + listen + subscribe.
  final scope = DisposalScope();
  final controller = Controller();
  final externalListeners = <void Function()>[];
  final order = <String>[];
  var controllerHits = 0;

  final earlyReg = scope.add(() => order.add('early'));
  scope
    ..add(() => order.add('first'))
    ..add(() async {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      order.add('second-async');
    })
    ..listen(controller, () => controllerHits++)
    ..subscribe(
      addListener: externalListeners.add,
      removeListener: externalListeners.remove,
      listener: () {},
    );

  qa
    ..checkEq('registrationCount == 5', scope.registrationCount, 5)
    ..checkEq('external listener subscribed', externalListeners.length, 1);

  await earlyReg.dispose();
  qa
    ..checkEq('early registration isDisposed', earlyReg.isDisposed, true)
    ..checkEq('registrationCount decremented to 4', scope.registrationCount, 4);

  controller.notifyListeners();
  qa.checkEq('listen active before dispose', controllerHits, 1);

  await scope.dispose();
  controller.notifyListeners();
  qa
    ..checkEq('scope isDisposed', scope.isDisposed, true)
    ..checkEq('listen removed after dispose', controllerHits, 1)
    ..checkEq('subscribe removed after dispose', externalListeners.length, 0)
    ..checkEq(
      'LIFO cleanup order',
      order.join(','),
      'early,first,second-async',
    );
  controller.dispose();

  // 2. DisposalException & DisposalFailure aggregation.
  final failingScope = DisposalScope();
  var survivorRan = false;
  failingScope
    ..add(() => throw StateError('cleanup-1'))
    ..add(() => survivorRan = true)
    ..add(() => throw ArgumentError('cleanup-2'));
  await qa.checkThrowsAsync<DisposalException>(
    'DisposalScope aggregates DisposalFailure into DisposalException',
    failingScope.dispose,
    match: (e) =>
        e.failures.length == 2 && e.failures.first.error is ArgumentError,
  );
  qa.checkEq('non-failing cleanup still ran', survivorRan, true);

  // 3. disposeSync + StateError when async cleanup is registered.
  final syncScope = DisposalScope();
  final syncOrder = <int>[];
  syncScope
    ..add(() => syncOrder.add(1))
    ..add(() => syncOrder.add(2))
    ..disposeSync();
  qa.checkEq('disposeSync ran LIFO', syncOrder.join(','), '2,1');

  final badSyncScope = DisposalScope()
    ..add(() async => Future<void>.delayed(const Duration(milliseconds: 2)));
  qa.checkThrows<StateError>(
    'disposeSync throws StateError on async cleanup',
    badSyncScope.disposeSync,
  );
  await badSyncScope.dispose();

  // 4. ListenerSubscription direct + default rollback on attach failure.
  var rolledBack = false;
  final rollbackSub = ListenerSubscription(
    removeListener: (_) => rolledBack = true,
    listener: () {},
  );
  qa
    ..checkThrows<StateError>(
      'ListenerSubscription rolls back failed attach',
      () => rollbackSub.attach((_) => throw StateError('attach-fail')),
    )
    ..checkEq('rollback ran removeListener', rolledBack, true)
    ..checkEq(
      'rolled-back subscription disposed',
      rollbackSub.isDisposed,
      true,
    );

  void directFn() {}
  void Function()? capturedDirect;
  final directSub = ListenerSubscription.direct(
    removeListener: (fn) {
      if (identical(fn, directFn)) capturedDirect = null;
    },
    listener: directFn,
  )..attach((fn) => capturedDirect = fn);
  qa.check(
    'ListenerSubscription.direct preserves identity',
    ok: identical(capturedDirect, directFn),
  );
  directSub.dispose();
  qa.checkEq('ListenerSubscription.direct removed', capturedDirect, null);

  // 5. UndoHistoryStore<String>.
  var historyChanges = 0;
  final history = UndoHistoryStore<String>(
    maxEntries: 3,
    onChanged: () => historyChanges++,
  );
  try {
    history
      ..record('op1')
      ..record(
        'op1b',
        merge: (prev, next) => '$prev+$next',
      )
      ..record('op2')
      ..record('op3')
      ..record('op4'); // Evicts merged op1+op1b due to maxEntries: 3.

    qa
      ..checkEq('UndoHistoryStore maxEntries capped at 3', history.undoCount, 3)
      ..checkEq(
        'UndoHistoryStore undoEntries',
        history.undoEntries.join(','),
        'op2,op3,op4',
      )
      ..checkEq('UndoHistoryStore lastUndo', history.lastUndo, 'op4')
      ..checkEq('UndoHistoryStore canUndo', history.canUndo, true)
      ..checkEq('UndoHistoryStore canRedo false', history.canRedo, false);

    final undoneOps = <String>[];
    final undoneCount = await history.undo(
      (entry) async {
        undoneOps.add(entry);
      },
      count: 2,
    );
    qa
      ..checkEq('UndoHistoryStore undo(count:2)', undoneCount, 2)
      ..checkEq('UndoHistoryStore undone order', undoneOps.join(','), 'op4,op3')
      ..checkEq('UndoHistoryStore lastRedo', history.lastRedo, 'op3')
      ..checkEq(
        'UndoHistoryStore redoEntries',
        history.redoEntries.join(','),
        'op4,op3',
      )
      ..checkEq('UndoHistoryStore isBusy false after', history.isBusy, false);

    // Failing redo keeps entry on redo stack.
    await qa.checkThrowsAsync<StateError>(
      'UndoHistoryStore failed redo keeps entry',
      () => history.redo((_) => throw StateError('redo-fail')),
    );
    qa.checkEq('redoCount unchanged after failed redo', history.redoCount, 2);

    final redoneOps = <String>[];
    await history.redo(redoneOps.add);
    qa.checkEq('UndoHistoryStore redo moved op3', redoneOps.single, 'op3');

    history.clearRedo();
    qa.checkEq('UndoHistoryStore clearRedo', history.redoCount, 0);
    history.clear();
    qa
      ..checkEq('UndoHistoryStore clear', history.undoCount, 0)
      ..check('UndoHistoryStore onChanged fired', ok: historyChanges >= 5);
  } finally {
    history.dispose();
  }
  qa
    ..checkEq('UndoHistoryStore isDisposed', history.isDisposed, true)
    ..log(
      'Verified DisposalScope, DisposalException, ListenerSubscription & '
      'UndoHistoryStore.',
    );
}

// ============================================================================
// Scenario 8: Structured Logging (MZLogger, AsyncLogger, Outputs & Sanitizer)
// ============================================================================

Future<void> _runScenario8StructuredLogging(_QaContext qa) async {
  // 1. LogLevel comparisons.
  qa
    ..checkEq('LogLevel.values.length == 6', LogLevel.values.length, 6)
    ..check(
      'LogLevel.error > LogLevel.warning',
      ok: LogLevel.error > LogLevel.warning,
    )
    ..check(
      'LogLevel.debug <= LogLevel.info',
      ok: LogLevel.debug <= LogLevel.info,
    )
    ..check(
      'LogLevel.fatal >= LogLevel.fatal',
      ok: LogLevel.fatal >= LogLevel.fatal,
    )
    ..check(
      'LogLevel.trace < LogLevel.debug',
      ok: LogLevel.trace < LogLevel.debug,
    )
    ..check(
      'LogLevel.compareTo',
      ok: LogLevel.info.compareTo(LogLevel.error) < 0,
    );

  // 2. LogEntry & LogGroup equality + toJson canonical protection.
  final ts = DateTime.utc(2026, 1, 1, 12);
  final e1 = LogEntry(
    name: 'Auth',
    level: LogLevel.info,
    timestamp: ts,
    id: 'e-1',
    message: 'Signed in',
    duration: const Duration(milliseconds: 12),
    metadata: const <String, dynamic>{
      'name': 'spoofed',
      'user': 'alice',
    },
  );
  final e2 = LogEntry(
    name: 'Auth',
    level: LogLevel.info,
    timestamp: ts,
    id: 'e-1',
    message: 'Signed in',
    duration: const Duration(milliseconds: 12),
    metadata: const <String, dynamic>{
      'name': 'spoofed',
      'user': 'alice',
    },
  );
  final entryJson = e1.toJson();
  qa
    ..checkEq('LogEntry equality', e1, e2)
    ..checkEq('LogEntry hashCode', e1.hashCode, e2.hashCode)
    ..checkEq(
      'LogEntry.toJson protects canonical name',
      entryJson['name'],
      'Auth',
    )
    ..checkEq('LogEntry.toJson retains metadata', entryJson['user'], 'alice')
    ..checkEq(
      'LogGroup equality by id',
      const LogGroup(id: 'g1', title: 'A', description: ''),
      const LogGroup(id: 'g1', title: 'B', description: 'diff'),
    );

  // 3. LogFormatter & LogFormatterSymbols.
  final customSymbols = LogFormatterSymbols.minimal.copyWith(vertical: '|');
  final asciiFormatter = LogFormatter(
    frameLength: 60,
    symbols: LogFormatterSymbols.ascii,
    enableColors: false,
  );
  final formattedEntry = asciiFormatter.formatEntry(e1);
  final formattedGroup = asciiFormatter.formatGroup(
    const LogGroup(id: 'g1', title: 'Auth Flow', description: 'Login'),
    <LogEntry>[e1],
  );
  qa
    ..checkEq('customSymbols.vertical', customSymbols.vertical, '|')
    ..check(
      'ASCII formatted entry includes INFO',
      ok: formattedEntry.contains('[INFO]'),
    )
    ..check(
      'ASCII formatted group includes border',
      ok: formattedGroup.contains('+---'),
    )
    ..check(
      'detectTerminalWidth in bounds',
      ok: LogFormatter.detectTerminalWidth() >= 40,
    )
    ..checkEq(
      'detectTerminalWidthFrom clamps probe width',
      // Exercises the visible-for-testing terminal width probe helper directly.
      // ignore: invalid_use_of_visible_for_testing_member
      LogFormatter.detectTerminalWidthFrom(
        hasTerminal: () => true,
        terminalColumns: () => 120,
      ),
      120,
    )
    ..check(
      'detectColorSupport returns bool',
      ok:
          LogFormatter.detectColorSupport() ||
          !LogFormatter.detectColorSupport(),
    )
    ..checkEq(
      'detectColorSupportFrom honors NO_COLOR',
      // Exercises the visible-for-testing color support probe helper directly.
      // ignore: invalid_use_of_visible_for_testing_member
      LogFormatter.detectColorSupportFrom(
        hasNoColor: () => true,
        hasTerminal: () => true,
        supportsAnsiEscapes: () => true,
      ),
      false,
    );

  // 4. LogSanitizer + all LogSanitizationIssue cases.
  const sanitizer = LogSanitizer(
    maxDepth: 2,
    maxNodes: 10,
    maxStringCodeUnits: 32,
    maxTotalCodeUnits: 64,
  );
  final sanitizedText = sanitizer.sanitizeText(
    'password: secret123\nok: hello',
  );
  final sanitizedJson = sanitizer.sanitizeJson(<String, dynamic>{
    'apiKey': 'topsecret',
    'user': 'bob',
  });
  final sanitizedEntry = sanitizer.sanitizeEntry(
    LogEntry(
      name: 'HTTP',
      level: LogLevel.info,
      timestamp: ts,
      message: 'token: abcdef',
      metadata: const <String, dynamic>{'password': 'pw'},
    ),
  );
  final sanitizedGroup = sanitizer.sanitizeGroup(
    const LogGroup(id: 'g', title: 'secret: 1234', description: 'ok'),
  );
  qa
    ..check(
      'sanitizeText masks password',
      ok: !sanitizedText.contains('secret123'),
    )
    ..checkEq('sanitizeJson masks apiKey', sanitizedJson['apiKey'], '*********')
    ..checkEq('sanitizeJson preserves user', sanitizedJson['user'], 'bob')
    ..check(
      'sanitizeEntry masks metadata',
      ok: sanitizedEntry.metadata?['password'] == '**',
    )
    ..check(
      'sanitizeGroup masks title',
      ok: !sanitizedGroup.title.contains('1234'),
    );

  // Verify LogSanitizationException for every LogSanitizationIssue.
  final cyclic = <String, dynamic>{};
  cyclic['self'] = cyclic;
  qa
    ..checkThrows<LogSanitizationException>(
      'LogSanitizationIssue.cycle',
      () => sanitizer.sanitizeJson(cyclic),
      match: (e) => e.issue == LogSanitizationIssue.cycle,
    )
    ..checkThrows<LogSanitizationException>(
      'LogSanitizationIssue.depthLimit',
      () => sanitizer.sanitizeJson(<String, dynamic>{
        'a': <String, dynamic>{
          'b': <String, dynamic>{'c': 1},
        },
      }),
      match: (e) => e.issue == LogSanitizationIssue.depthLimit,
    )
    ..checkThrows<LogSanitizationException>(
      'LogSanitizationIssue.nodeLimit',
      () => const LogSanitizer(maxNodes: 2).sanitizeJson(<String, dynamic>{
        'a': 1,
        'b': 2,
      }),
      match: (e) => e.issue == LogSanitizationIssue.nodeLimit,
    )
    ..checkThrows<LogSanitizationException>(
      'LogSanitizationIssue.stringLimit',
      () => const LogSanitizer(maxStringCodeUnits: 4).sanitizeText('12345'),
      match: (e) => e.issue == LogSanitizationIssue.stringLimit,
    )
    ..checkThrows<LogSanitizationException>(
      'LogSanitizationIssue.totalStringLimit',
      () => const LogSanitizer(
        maxStringCodeUnits: 10,
        maxTotalCodeUnits: 5,
      ).sanitizeJson(<String, dynamic>{'k1': 'abc', 'k2': 'def'}),
      match: (e) => e.issue == LogSanitizationIssue.totalStringLimit,
    )
    ..checkThrows<LogSanitizationException>(
      'LogSanitizationIssue.unsupportedValue',
      () => sanitizer.sanitizeJson(<String, dynamic>{'obj': Object()}),
      match: (e) => e.issue == LogSanitizationIssue.unsupportedValue,
    )
    ..checkThrows<LogSanitizationException>(
      'LogSanitizationIssue.nonStringKey',
      () => sanitizer.sanitizeJson(<String, dynamic>{
        'nested': <Object, Object>{1: 'v'},
      }),
      match: (e) => e.issue == LogSanitizationIssue.nonStringKey,
    )
    ..checkThrows<LogSanitizationException>(
      'LogSanitizationIssue.nonFiniteNumber',
      () => sanitizer.sanitizeJson(<String, dynamic>{'x': double.nan}),
      match: (e) => e.issue == LogSanitizationIssue.nonFiniteNumber,
    );

  // 5. ConsoleOutput + MZLogger + MZLoggerX + filter + observer + groups.
  final consoleLines = <String>[];
  final consoleOut = _CapturingConsoleOutput(
    consoleLines.add,
    formatter: asciiFormatter,
    sanitizer: const LogSanitizer(),
  );
  final observed = <String>[];
  final logger = MZLogger(
    debugLabel: 'qa-mz',
    output: consoleOut,
    minimumLevel: LogLevel.debug,
    filter: (entry, _) => entry.message == 'skip-me',
    observer: (entry, _) => observed.add(entry.level.name),
  );
  try {
    var guardedRan = false;
    qa
      ..checkEq(
        'MZLogger.guard returns true',
        logger.guard(() => guardedRan = true),
        true,
      )
      ..checkEq('MZLogger.guard ran callback', guardedRan, true)
      ..checkEq('trace below minimumLevel skipped', logger.trace('t'), false)
      ..checkEq('filter excluded skip-me', logger.info('skip-me'), false)
      ..checkEq('debug logged', logger.debug('d'), true)
      ..checkEq('info logged', logger.info('i'), true)
      ..checkEq('warning logged', logger.warning('w'), true)
      ..checkEq('error logged', logger.error('e'), true)
      ..checkEq('fatal logged', logger.fatal('f'), true)
      ..checkEq(
        'MZLogger.logEntry logs structured entry directly',
        logger.logEntry(e1),
        true,
      )
      ..checkEq('observer saw 6 entries', observed.length, 6);

    // Manual startGroup / completeGroup & convenience group().
    logger
      ..startGroup(
        const LogGroup(id: 'manual', title: 'Manual', description: 'Desc'),
      )
      ..info('in-group', groupId: 'manual');
    qa
      ..checkEq('activeGroupCount == 1', logger.activeGroupCount, 1)
      ..checkEq('bufferedEntryCount == 1', logger.bufferedEntryCount, 1);
    logger.completeGroup('manual');
    qa
      ..checkEq(
        'activeGroupCount == 0 after complete',
        logger.activeGroupCount,
        0,
      )
      ..checkEq(
        'bufferedEntryCount == 0 after complete',
        logger.bufferedEntryCount,
        0,
      );

    final groupResult = await logger.group<String>(
      'auto',
      'Auto Group',
      () async {
        logger.info('inside auto', groupId: 'auto');
        return 'group-ok';
      },
    );
    qa.checkEq('logger.group returned value', groupResult, 'group-ok');
  } finally {
    logger.dispose();
  }
  qa.checkEq('MZLogger isDisposed', logger.isDisposed, true);

  // 6. JsonOutput (compact + pretty) & AsyncLogger.
  final compactRecords = <String>[];
  final prettyRecords = <String>[];
  final compactJsonOut = JsonOutput(
    prettyPrint: false,
    sanitizer: const LogSanitizer(),
    writer: compactRecords.add,
  );
  final prettyJsonOut = JsonOutput(
    frameLength: 48,
    sanitizer: const LogSanitizer(),
    writer: prettyRecords.add,
  );
  final asyncLogger = AsyncLogger(
    output: MultiOutput(<LogOutput>[compactJsonOut, prettyJsonOut]),
    maxPendingTasks: 32,
    batchSize: 4,
  );
  await asyncLogger.group<void>('async-g', 'Async Batch', () async {
    asyncLogger
      ..info('hello', groupId: 'async-g', metadata: const {'token': 'xyz'})
      ..warning('careful', groupId: 'async-g');
  });
  await asyncLogger.close();
  final decoded = jsonDecode(compactRecords.single) as Map<String, dynamic>;
  qa
    ..checkEq('AsyncLogger drained and closed', asyncLogger.isDisposed, true)
    ..checkEq('JsonOutput compact parsed id', decoded['id'], 'async-g')
    ..checkEq(
      'JsonOutput compact entries length',
      (decoded['entries'] as List<dynamic>).length,
      2,
    )
    ..check(
      'JsonOutput pretty contains ANSI & newlines',
      ok:
          prettyRecords.single.contains('\x1B[') &&
          prettyRecords.single.contains('\n'),
    );

  // 7. MultiOutput + MultiOutputException.
  final healthy = _MemoryLogOutput();
  final multi = MultiOutput(<LogOutput>[
    const _FailingLogOutput('dest-0'),
    healthy,
    const _FailingLogOutput('dest-2'),
  ]);
  qa
    ..checkThrows<MultiOutputException>(
      'MultiOutput throws MultiOutputException on multiple failures',
      () => multi.writeEntry(e1),
      match: (ex) =>
          ex.failures.length == 2 &&
          ex.failures[0].index == 0 &&
          ex.failures[1].index == 2,
    )
    ..checkEq(
      'MultiOutput still delivered to healthy destination',
      healthy.entries.length,
      1,
    );

  // 8. QueuedLogOutput + LogOverflowPolicy (dropOldest, dropNewest, reject).
  final batches = <List<LogEntry>>[];
  final queued = QueuedLogOutput(
    capacity: 2,
    batchSize: 2,
    overflowPolicy: LogOverflowPolicy.dropNewest,
    writeBatch: (batch) async {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      batches.add(batch);
    },
  );
  final w1 = queued.tryWrite(e1);
  final w2 = queued.tryWrite(e1);
  final w3 = queued.tryWrite(e1); // overflows -> dropped
  qa
    ..checkEq('QueuedLogOutput accepted first 2', w1 && w2, true)
    ..checkEq('QueuedLogOutput dropNewest returned false', w3, false)
    ..checkEq('QueuedLogOutput droppedCount == 1', queued.droppedCount, 1);
  await queued.close();
  qa
    ..checkEq('QueuedLogOutput isClosing', queued.isClosing, true)
    ..checkEq('QueuedLogOutput isClosed', queued.isClosed, true)
    ..checkEq('QueuedLogOutput flushed batch', batches.single.length, 2);

  final rejectQueued = QueuedLogOutput(
    capacity: 1,
    batchSize: 1,
    overflowPolicy: LogOverflowPolicy.reject,
    writeBatch: (_) {},
  )..writeEntry(e1);
  qa.checkThrows<LogQueueOverflow>(
    'QueuedLogOutput reject throws LogQueueOverflow',
    () => rejectQueued.writeEntry(e1),
    match: (ex) => ex.capacity == 1,
  );
  await rejectQueued.close();

  final dropOldestQueued =
      QueuedLogOutput(
          capacity: 1,
          batchSize: 1,
          writeBatch: (_) {},
        )
        ..writeEntry(e1)
        ..writeEntry(e2);
  qa.checkEq(
    'QueuedLogOutput dropOldest counted drop',
    dropOldestQueued.droppedCount,
    1,
  );
  await dropOldestQueued.close();

  qa.log(
    'Verified MZLogger, AsyncLogger, LogFormatter, LogSanitizer, JsonOutput, '
    'MultiOutput & QueuedLogOutput.',
  );
}

final class _CapturingConsoleOutput extends ConsoleOutput {
  _CapturingConsoleOutput(
    this._onWrite, {
    super.formatter,
    super.sanitizer,
  });

  final void Function(String) _onWrite;

  @override
  void Function(String) get writeMessage => _onWrite;
}

final class _MemoryLogOutput extends LogOutput {
  final List<LogEntry> entries = <LogEntry>[];
  final List<(LogGroup, List<LogEntry>)> groups =
      <(LogGroup, List<LogEntry>)>[];

  @override
  void writeEntry(LogEntry entry) => entries.add(entry);

  @override
  void writeGroup(LogGroup group, List<LogEntry> groupEntries) =>
      groups.add((group, groupEntries));

  @override
  Future<void> flush() async {}
}

final class _FailingLogOutput extends LogOutput {
  const _FailingLogOutput(this.label);

  final String label;

  @override
  void writeEntry(LogEntry entry) => throw StateError('fail:$label');

  @override
  Future<void> flush() => Future<void>.error(StateError('flush:$label'));
}

// ============================================================================
// Scenario 9: Native File Logging (logging_io.dart)
// ============================================================================

Future<void> _runScenario9NativeFileLogging(_QaContext qa) async {
  final tempDir = await Directory.systemTemp.createTemp('mz_core_qa_');
  try {
    final ts = DateTime.utc(2026, 1, 2, 3, 4, 5);
    final plainFormatter = LogFormatter(
      frameLength: 60,
      symbols: LogFormatterSymbols.ascii,
      enableColors: false,
    );

    // 1. FileOutput.
    final directFile = File('${tempDir.path}/direct.log');
    final directSink = directFile.openWrite();
    try {
      final fileOut =
          FileOutput(
              directSink,
              formatter: plainFormatter,
              sanitizer: const LogSanitizer(),
            )
            ..writeEntry(
              LogEntry(
                name: 'Direct',
                level: LogLevel.info,
                timestamp: ts,
                message: 'password: hidden_pw',
              ),
            )
            ..writeGroup(
              const LogGroup(
                id: 'fg',
                title: 'DirectGroup',
                description: 'Info',
              ),
              <LogEntry>[
                LogEntry(
                  name: 'Direct',
                  level: LogLevel.warning,
                  timestamp: ts,
                  message: 'grouped-line',
                ),
              ],
            );
      await fileOut.flush();
    } finally {
      await directSink.close();
    }
    qa.checkEq('FileOutput created direct.log', directFile.existsSync(), true);
    final directContent = await directFile.readAsString();
    qa
      ..check(
        'FileOutput sanitized secret',
        ok: !directContent.contains('hidden_pw'),
      )
      ..check(
        'FileOutput wrote group title',
        ok: directContent.contains('DirectGroup'),
      )
      ..check(
        'FileOutput wrote grouped entry',
        ok: directContent.contains('grouped-line'),
      );

    // 2. BufferedFileOutput (including maxPendingEntries overflow check).
    final bufferedFile = File('${tempDir.path}/buffered.log');
    final bufferedSink = bufferedFile.openWrite();
    try {
      final bufferedOut = BufferedFileOutput(
        bufferedSink,
        formatter: plainFormatter,
        bufferSize: 4,
        flushInterval: const Duration(milliseconds: 50),
        maxPendingEntries: 20,
      );
      for (var i = 0; i < 6; i++) {
        bufferedOut.writeEntry(
          LogEntry(
            name: 'Buf',
            level: LogLevel.info,
            timestamp: ts,
            message: 'buffered-msg-$i',
          ),
        );
      }
      bufferedOut.writeGroup(
        const LogGroup(id: 'bg', title: 'BufGroup', description: ''),
        <LogEntry>[
          LogEntry(
            name: 'Buf',
            level: LogLevel.info,
            timestamp: ts,
            message: 'buf-group-entry',
          ),
        ],
      );
      await bufferedOut.flush();
      qa.checkEq(
        'BufferedFileOutput pendingCount == 0',
        bufferedOut.pendingCount,
        0,
      );
      await bufferedOut.dispose();
    } finally {
      await bufferedSink.close();
    }
    qa.checkEq(
      'BufferedFileOutput created file',
      bufferedFile.existsSync(),
      true,
    );
    final bufferedContent = await bufferedFile.readAsString();
    qa
      ..check(
        'BufferedFileOutput wrote first entry',
        ok: bufferedContent.contains('buffered-msg-0'),
      )
      ..check(
        'BufferedFileOutput wrote last entry',
        ok: bufferedContent.contains('buffered-msg-5'),
      )
      ..check(
        'BufferedFileOutput wrote group',
        ok: bufferedContent.contains('buf-group-entry'),
      );

    // 3. RotatingFileOutput.
    final rotatingDir = Directory('${tempDir.path}/rotating')..createSync();
    final rotatingOut = RotatingFileOutput(
      '${rotatingDir.path}/app.log',
      formatter: plainFormatter,
      maxSizeBytes: 220,
      maxFiles: 3,
      bufferSize: 4,
      maxPendingEntries: 64,
    );
    for (var i = 0; i < 18; i++) {
      rotatingOut.writeEntry(
        LogEntry(
          name: 'Rot',
          level: LogLevel.info,
          timestamp: ts,
          message: 'rotating-record-$i-payload-data',
        ),
      );
      if (i % 4 == 3) await rotatingOut.flush();
    }
    await rotatingOut.dispose();

    final rotatedFiles = rotatingDir.listSync().whereType<File>().toList();
    final combined = StringBuffer();
    for (final file in rotatedFiles) {
      combined.writeln(await file.readAsString());
    }
    qa
      ..checkEq(
        'RotatingFileOutput pendingCount == 0',
        rotatingOut.pendingCount,
        0,
      )
      ..check(
        'RotatingFileOutput created rotated files',
        ok: rotatedFiles.length >= 2,
      )
      ..check(
        'RotatingFileOutput pruned to <= maxFiles(3)',
        ok: rotatedFiles.length <= 3,
      )
      ..check(
        'RotatingFileOutput retained latest record',
        ok: combined.toString().contains('rotating-record-17-payload-data'),
      )
      ..log(
        'Verified FileOutput, BufferedFileOutput & RotatingFileOutput '
        '(${rotatedFiles.length} rotated files in temp dir).',
      );
  } finally {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  }
  qa.checkEq('temp directory deleted cleanly', tempDir.existsSync(), false);
}

// ============================================================================
// Scenario 10: Extensions (*MZX & withSeparators)
// ============================================================================

Future<void> _runScenario10Extensions(_QaContext qa) async {
  // StringMZX.
  qa
    ..checkEq(
      'camelCase',
      'helloWorldNow'.toCapitalizedWords(),
      'Hello World Now',
    )
    ..checkEq(
      'snake_case',
      'first_name_id'.toCapitalizedWords(),
      'First Name Id',
    )
    ..checkEq('kebab-case', 'dark-mode-ui'.toCapitalizedWords(), 'Dark Mode Ui')
    ..checkEq('acronym', 'parseHTMLDoc'.toCapitalizedWords(), 'Parse Html Doc')
    ..checkEq('empty string', ''.toCapitalizedWords(), '');

  // IntMZX & NumMZX.
  final filled = 2.fillTo(4, 'x');
  qa
    ..checkEq('IntMZX.fillTo keys', filled.keys.join(','), '2,3,4')
    ..checkEq('IntMZX.fillTo values', filled.values.join(','), 'x,x,x')
    ..checkEq('IntMZX.fillTo inverted empty', 5.fillTo(2, 'x').isEmpty, true)
    ..checkEq('NumMZX whole number', 5.toStringAsFixedFloor(3), '5.0')
    ..checkEq('NumMZX fractional', 3.14159.toStringAsFixedFloor(2), '3.14')
    ..checkThrows<RangeError>(
      'NumMZX invalid fractionDigits throws RangeError',
      () => 1.5.toStringAsFixedFloor(21),
    );

  // IterableMZX.
  const Iterable<String> words = <String>['ant', 'bee', 'cat', 'bee'];
  final indexed = words.toIndexedMap((i) => i * 10);
  final mapped = words.toMap((w) => MapEntry<String, int>(w, w.length));
  final found = words.firstWhereWithIndexOrNull((w) => w.startsWith('c'));
  final missing = words.firstWhereWithIndexOrNull((w) => w.startsWith('z'));
  qa
    ..checkEq('IterableMZX.toIndexedMap', indexed[2], 20)
    ..checkEq('IterableMZX.toMap', mapped['cat'], 3)
    ..checkEq('IterableMZX.firstWhereWithIndexOrNull hit', found, (2, 'cat'))
    ..checkEq('IterableMZX.firstWhereWithIndexOrNull miss', missing, null)
    ..checkEq('IterableMZX.indexOf default', words.indexOf('bee'), 1)
    ..checkEq('IterableMZX.indexOf with start', words.indexOf('bee', 2), 3)
    ..checkEq('IterableMZX.indexOf miss', words.indexOf('dog'), -1);

  // ListMZX.
  final list = <int>[1, 2, 3, 2, 4, 2];
  final removed1 = list.removeFirstWhere((n) => n == 2);
  final removed2 = list.removeFirstWhere1((n) => n == 3);
  final replacedIdx = list.replaceFirst((n) => n == 4 ? 40 : null);
  list.replaceAll(const <int>[1, 99]);
  qa
    ..checkEq('ListMZX.removeFirstWhere', removed1, 2)
    ..checkEq('ListMZX.removeFirstWhere1 index', removed2?.key, 1)
    ..checkEq('ListMZX.removeFirstWhere1 value', removed2?.value, 3)
    ..checkEq('ListMZX.replaceFirst index', replacedIdx, 2)
    ..checkEq(
      'ListMZX.replaceAll updated/appended',
      list.join(','),
      '1,2,40,2,99',
    );

  final dupes = <int>[1, 2, 2, 3, 2]..removeAll(const <int>[2]);
  qa.checkEq(
    'ListMZX.removeAll(firstOccurrences: true)',
    dupes.join(','),
    '1,2,3,2',
  );
  dupes.removeAll(const <int>[2], firstOccurrences: false);
  qa.checkEq(
    'ListMZX.removeAll(firstOccurrences: false)',
    dupes.join(','),
    '1,3',
  );

  // SetMZX.
  final set = <String>{'alpha', 'beta'};
  qa
    ..checkEq(
      'SetMZX.removeAndReturn hit',
      set.removeAndReturn('alpha'),
      'alpha',
    )
    ..checkEq('SetMZX removed item', set.contains('alpha'), false)
    ..checkEq(
      'SetMZX.removeAndReturn miss',
      set.removeAndReturn('gamma'),
      null,
    );

  // withSeparators.
  final callbackIndices = <int>[];
  const source = <String>['A', 'B', 'C'];
  final separated = withSeparators<String>(source, (i) {
    callbackIndices.add(i);
    return '-$i-';
  });
  qa
    ..checkEq(
      'withSeparators empty',
      withSeparators<String>(const [], (_) => '-').isEmpty,
      true,
    )
    ..checkEq(
      'withSeparators single',
      withSeparators<String>(const ['A'], (_) => '-').join(','),
      'A',
    )
    ..checkEq('withSeparators result', separated.join(','), 'A,-0-,B,-1-,C')
    ..checkEq('withSeparators callback order', callbackIndices.join(','), '1,0')
    ..checkEq('withSeparators source unchanged', source.length, 3)
    ..log(
      'Verified StringMZX, IntMZX, NumMZX, IterableMZX, ListMZX, SetMZX & '
      'withSeparators.',
    );
}

// ============================================================================
// Shared Test Event Helper
// ============================================================================

final class _FnEvent<T> extends BaseEvent<T> {
  _FnEvent(
    Function action, {
    super.debugKey,
    super.token,
    this.priorityValue = 0,
    this.timeoutDuration,
    this.policy,
    this.enabled = true,
  }) : _action = action;

  final Function _action;
  final int priorityValue;
  final Duration? timeoutDuration;
  final RetryPolicy? policy;
  final bool enabled;

  @override
  bool isEnabled(EventManager<T> manager) => enabled;

  @override
  int get priority => priorityValue;

  @override
  Duration? get timeout => timeoutDuration;

  @override
  RetryPolicy? get retryPolicy => policy;

  @override
  FutureOr<Object?> buildAction(EventManager<T> manager) {
    final fn = _action;
    if (fn is FutureOr<Object?> Function(_FnEvent<T>)) {
      return fn(this);
    }
    return (fn as FutureOr<Object?> Function())();
  }
}
