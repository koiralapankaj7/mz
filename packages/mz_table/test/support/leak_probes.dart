// Leak probes. Each leak test file turns on Flutter's leak tracker, which
// fails the file when an object it tracks (states, render objects, layers,
// notifiers, focus nodes, overlay entries, tickers, animation controllers,
// recognizers, ...) is made and not disposed. The probes check what stays
// reachable: weak references to what a table showed, freed while the
// table is still up once it stops showing them, and when the table goes.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker/leak_tracker.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';

/// Turns on the leak tracker for every test of the file: an object made
/// and not disposed fails the file's tear-down. Call it first in `main`.
///
/// What stays reachable is checked by the probes below instead of the
/// tracker's experimental not-GCed mode, which depends on when the VM
/// collects and does not say what holds an object.
void enableLeakTracking() {
  LeakTesting.enable();
  LeakTesting.settings = LeakTesting.settings
      .withTrackedAll()
      .withTracked(allNotDisposed: true)
      // The cells' icon sprites: a bounded, app-wide cache that disposes
      // the images it evicts.
      .withIgnored(notDisposed: {'Image': null});
}

Iterable<Object> _mounted(WidgetTester tester) sync* {
  for (final element in tester.allElements) {
    if (element is StatefulElement) yield element.state;
    if (element is RenderObjectElement) yield element.renderObject;
  }
}

/// Weak references to the states and render objects mounted now.
List<WeakReference<Object>> weakTree(WidgetTester tester) => [
  for (final object in _mounted(tester)) WeakReference(object),
];

/// Weak references to [objects]. Made outside the test's async body, whose
/// frame would otherwise keep the last object it iterated.
List<WeakReference<Object>> weakAll(Iterable<Object> objects) => [
  for (final object in objects) WeakReference(object),
];

/// Expects the objects of [probes] the tree no longer mounts to be freed.
Future<void> expectUnmountedFreed(
  WidgetTester tester,
  List<WeakReference<Object>> probes,
) async {
  final alive = await _survivors(tester, probes, unmountedOnly: true);
  expect(alive, isEmpty, reason: 'unmounted but still reachable');
}

/// Unmounts the test's widgets and expects the objects of [probes] to be
/// freed (all but the root view's, and those [except] allows).
Future<void> expectAllFreed(
  WidgetTester tester,
  List<WeakReference<Object>> probes, {
  bool Function(Object object)? except,
}) async {
  await tester.pumpWidget(const SizedBox());
  // Flutter 3.47 stores the last TextInputConnection in static
  // TextInput._instance._lastConnection without clearing it on close, which
  // retains Flutter's own EditableTextState after tester.enterText. Overwrite
  // that static slot with a throwaway no-op client before checking GC.
  TextInput.attach(
    _NoopTextInputClient(),
    const TextInputConfiguration(),
  ).close();
  final alive = await _survivors(
    tester,
    probes,
    unmountedOnly: true,
    except: except,
  );
  expect(alive, isEmpty, reason: 'unmounted but still reachable');
}

/// Expects every target of [probes] to be freed.
Future<void> expectFreed(
  WidgetTester tester,
  List<WeakReference<Object>> probes,
) async {
  final alive = await _survivors(tester, probes, unmountedOnly: false);
  expect(alive, isEmpty, reason: 'swapped out but still reachable');
}

/// The reachability barrier steps the forced collections count
/// ([forceGC]) at the start of each concurrent mark as well as at its end,
/// so two steps can be the end of a mark that was already running and the
/// start of the next: no mark that began after the probes were last read.
/// A mark running while [_alive] reads the targets keeps them, and two
/// steps keep the same phase from round to round, so a round would never
/// see a mark of its own. Three steps always hold one whole mark that
/// began after the last read: leak_tracker's [defaultNumberOfGcCycles].
const int _gcCycles = defaultNumberOfGcCycles;

/// Collects garbage until no target of [probes] is left (skipping mounted
/// ones when [unmountedOnly]), for a few rounds. Before each, the replies
/// to the platform messages sent so far arrive ([_settlePlatformMessages]);
/// between rounds a frame runs: Flutter lets go of parts of a removed
/// subtree (its text input connection, semantics nodes, last hit tests) a
/// frame or two after removing it.
Future<List<String>> _survivors(
  WidgetTester tester,
  List<WeakReference<Object>> probes, {
  required bool unmountedOnly,
  bool Function(Object object)? except,
}) async {
  // Parked rows unmount over the next frames.
  await tester.pumpAndSettle();
  for (var round = 0; ; round++) {
    await _settlePlatformMessages(tester);
    await tester.runAsync(() => forceGC(fullGcCycles: _gcCycles));
    final alive = _alive(
      tester,
      probes,
      unmountedOnly: unmountedOnly,
      except: except,
    );
    if (alive.isEmpty || round == 12) return alive;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

/// Waits until every platform message sent so far has its reply.
///
/// A pending reply holds what sent the message (a closed editor's text
/// input connection holds the editor). The engine answers in real time,
/// later under load, so this counts the pending messages rather than
/// waiting a fixed time; each reply completes in the test's zone on the
/// next pump.
Future<void> _settlePlatformMessages(WidgetTester tester) async {
  final messenger = tester.binding.defaultBinaryMessenger;
  // Only a guard against a message that is never answered.
  final guard = Stopwatch()..start();
  while (messenger.pendingMessageCount > 0) {
    expect(
      guard.elapsed,
      lessThan(const Duration(seconds: 30)),
      reason: 'a platform message got no reply',
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
}

List<String> _alive(
  WidgetTester tester,
  List<WeakReference<Object>> probes, {
  required bool unmountedOnly,
  bool Function(Object object)? except,
}) {
  final mounted = Set<Object>.identity();
  if (unmountedOnly) mounted.addAll(_mounted(tester));
  return [
    for (final probe in probes)
      if (probe.target case final target?
          when !mounted.contains(target) && !(except?.call(target) ?? false))
        _describe(target),
  ];
}

String _describe(Object object) => switch (object) {
  final RenderObject render => render.toStringShort(),
  final State<StatefulWidget> state => '${state.runtimeType}',
  _ => '${object.runtimeType}',
};

class _NoopTextInputClient with TextInputClient {
  @override
  TextEditingValue? get currentTextEditingValue => null;

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue value) {}

  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void connectionClosed() {}
}
