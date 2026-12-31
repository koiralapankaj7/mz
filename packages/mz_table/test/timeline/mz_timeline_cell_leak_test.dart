// Leak regression tests for MzTimelineEditableCell: concurrent mouse drag +
// touch hold and mid-drag unmount must not retain HardwareKeyboard handlers or
// keep cell States / RenderObjects reachable after unmount.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/leak_probes.dart';
import '../support/timeline_harness.dart';

void main() {
  enableLeakTracking();

  // `flutter_tester` does not reply to `SystemChannels.accessibility`
  // announcements, which would leave `pendingMessageCount > 0` during
  // `expectAllFreed`'s `_settlePlatformMessages` wait.
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility,
          (_) async => null,
        );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility,
          null,
        );
  });

  testWidgets(
    'concurrent mouse drag + touch hold does not leak Escape handler or '
    'retain cell State after unmount',
    (tester) async {
      await pumpTimeline(tester);
      final probes = weakTree(tester);
      final pos = TimelineHarness.at(DateTime(2026, 1, 8), 0);
      final mouse = await tester.startGesture(
        pos,
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(28, 0));
      await tester.pump();

      // Concurrent touch long-press on the same cell while mouse drag runs.
      final touch = await tester.startGesture(pos + const Offset(20, 0));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await touch.up();
      await mouse.up();
      await tester.pump();

      // After drag finishes, Escape handler must be completely unregistered.
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);

      // Unmount and verify GC reclaims every cell State and RenderObject
      // (HardwareKeyboard holds no leaked closure referencing cell State).
      await expectAllFreed(tester, probes);
    },
  );
}
