import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_sliver_example/shell/gallery_app.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';

/// A wide desktop view, so pages show with their side control panel.
const wideView = Size(1600, 1000);

/// Sizes the test view; reset after the test.
void setView(WidgetTester tester, Size size) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
}

/// Pumps the gallery on page [id] with small samples.
Future<GallerySettings> pumpPage(
  WidgetTester tester,
  String id, {
  int sampleCount = 1000,
  int stressCount = 1000,
  Size size = wideView,
}) async {
  setView(tester, size);
  final settings = GallerySettings(
    sampleCount: sampleCount,
    stressCount: stressCount,
  );
  addTearDown(settings.dispose);
  await tester.pumpWidget(
    GalleryApp(key: UniqueKey(), settings: settings, initialPageId: id),
  );
  await tester.pump();
  return settings;
}

/// The live demo of the open page.
Finder get demoArea => find.byKey(const ValueKey('demo-area'));

/// [matching] inside the live demo.
Finder inDemo(Finder matching) =>
    find.descendant(of: demoArea, matching: matching);

/// The demo's scroll view.
Finder get demoScrollView => inDemo(find.byType(CustomScrollView)).first;

/// Scrolls the control panel to [finder] and taps it.
Future<void> tapControl(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

/// Drags [handle] to [target] in small steps, like a pointer would.
Future<void> dragTo(WidgetTester tester, Finder handle, Offset target) async {
  final origin = tester.getCenter(handle);
  final gesture = await tester.startGesture(origin);
  await gesture.moveBy(const Offset(0, 20));
  await tester.pump();
  final start = origin + const Offset(0, 20);
  for (var i = 1; i <= 10; i++) {
    await gesture.moveTo(Offset.lerp(start, target, i / 10)!);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}
