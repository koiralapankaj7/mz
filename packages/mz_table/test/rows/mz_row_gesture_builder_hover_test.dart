// A browser tells of a finger that was lifted with a hover event of kind touch
// (the engine's `pointerleave`). A finger does not hover: nothing in the table
// may stay lit after it. A mouse at the same place lights it.

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/fuzz_seeds.dart';
import '../support/timeline_harness.dart';

const Key _picture = ValueKey('picture');

void main() {
  Future<Uint8List> paint(WidgetTester tester) async {
    final box = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_picture),
    );
    final data = await tester.runAsync(() async {
      final image = await box.toImage();
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!.buffer.asUint8List();
    });
    return data!;
  }

  // The look changes under a mouse at [at], and not after a touch there.
  Future<void> expectMouseOnly(WidgetTester tester, Offset at) async {
    await tester.pumpAndSettle();
    final before = await paint(tester);
    for (final kind in [
      PointerDeviceKind.touch,
      PointerDeviceKind.invertedStylus,
      PointerDeviceKind.unknown,
    ]) {
      final device = 10 + kind.index;
      tester.binding
        ..handlePointerEvent(
          PointerAddedEvent(kind: kind, device: device, position: at),
        )
        ..handlePointerEvent(
          PointerHoverEvent(kind: kind, device: device, position: at),
        );
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(
        listEquals(await paint(tester), before),
        isTrue,
        reason: 'after a ${kind.name}',
      );
    }
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: at);
    await mouse.moveTo(at + const Offset(0.5, 0));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(listEquals(await paint(tester), before), isFalse, reason: 'a mouse');
    await mouse.removePointer();
    await tester.pumpAndSettle(const Duration(seconds: 1));
  }

  group('a table', () {
    final heard = <Object?>[];

    Future<void> pump(WidgetTester tester, {bool menu = false}) =>
        tester.pumpWidget(
          MaterialApp(
            home: RepaintBoundary(
              key: _picture,
              child: MzTable.builder(
                rowCount: 8,
                rowKey: (i) => i,
                itemExtent: 40,
                style: MzTableStyle(
                  row: (_) => MzRowStyle(
                    decoration: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.hovered)
                          ? const MzRowDecoration(color: Color(0xFFFFCC00))
                          : null,
                    ),
                  ),
                ),
                columns: [
                  for (final id in ['a', 'b'])
                    MzColumn(
                      id: id,
                      title: id,
                      width: const MzColumnWidth.resizable(200),
                      text: (i) => '$id$i',
                    ),
                ],
                columnResizing: MzColumnResizing(
                  onResize: (_) {},
                  theme: const MzColumnResizeThemeData(
                    hoverIndicator: BorderSide(
                      color: Color(0xFF00AA00),
                      width: 2,
                    ),
                  ),
                ),
                columnMenu: menu ? const MzColumnMenu() : null,
                gestures: MzTableGestures(onRowHover: heard.add),
              ),
            ),
          ),
        );

    testWidgets('its rows', (tester) async {
      await pump(tester);
      heard.clear();
      await expectMouseOnly(tester, const Offset(100, 200));
      expect(heard, hasLength(2), reason: 'the mouse came and went');
    });

    for (final seed in fuzzSeeds(20)) {
      testWidgets('follows the mouse alone, among touches ($seed)', (
        tester,
      ) async {
        final random = Random(seed);
        await pump(tester);
        heard.clear();
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(700, 580));
        int? model;
        final told = <Object?>[];
        for (var i = 0; i < 25; i++) {
          final row = random.nextInt(8);
          final at = Offset(20.0 + random.nextInt(360), 60 + 40.0 * row);
          if (random.nextBool()) {
            await mouse.moveTo(at);
            // A row is left before the next one is entered.
            if (model != row) told.addAll([if (model != null) null, row]);
            model = row;
          } else {
            tester.binding
              ..handlePointerEvent(PointerAddedEvent(device: 9, position: at))
              ..handlePointerEvent(PointerHoverEvent(device: 9, position: at));
          }
          await tester.pump();
          expect(heard, told, reason: 'step $i');
        }
        await mouse.removePointer();
        await tester.pumpAndSettle();
      });
    }

    testWidgets('its header cells', (tester) async {
      await pump(tester, menu: true);
      await expectMouseOnly(tester, const Offset(100, 20));
    });

    testWidgets('its resize handles', (tester) async {
      await pump(tester);
      await expectMouseOnly(tester, const Offset(199, 20));
    });
  });

  group('a timeline', () {
    const at = TimelineHarness.at;

    Future<void> pump(WidgetTester tester) => pumpTimeline(
      tester,
      rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
      around: (table) => RepaintBoundary(key: _picture, child: table),
      links: const [MzTimelineLink(from: 0, to: 2)],
    );

    testWidgets('its bars', (tester) async {
      await pump(tester);
      await expectMouseOnly(tester, at(DateTime(2026, 1, 7), 0));
    });

    testWidgets('its empty rows', (tester) async {
      await pump(tester);
      await expectMouseOnly(tester, at(DateTime(2026, 1, 7), 1));
    });

    testWidgets('its links', (tester) async {
      await pump(tester);
      // Down the line, which turns 8 pixels after the end of the bar.
      await expectMouseOnly(tester, at(DateTime(2026, 1, 12), 1, dx: 8));
    });
  });
}
