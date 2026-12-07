// The header cell's drag source and its lifted copy (MzHeaderDraggable,
// MzHeaderDragFeedback): a mouse drags at once and a finger after a hold
// (D4); the copy is the cell's size, held at its middle. The moves they
// make are pinned by columns/mz_column_reordering_test.

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/header/mz_header_drag.dart';

const _column = MzColumn(id: 'a', title: 'A');

Widget _source(List<String> log, {required bool delayed}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: MzHeaderDraggable(
      data: _column.id,
      delayed: delayed,
      onPickedUp: (position) => log.add('picked up at $position'),
      onDragStarted: () => log.add('started'),
      feedback: const MzHeaderDragFeedback(
        width: 100,
        height: 30,
        color: Color(0xFFFFFFFF),
        shadowColor: Color(0x33000000),
        textDirection: TextDirection.ltr,
        style: TextStyle(),
        child: Text('copy'),
      ),
      child: const SizedBox(width: 100, height: 30),
    ),
  ),
);

void main() {
  testWidgets('a mouse drags at once; a finger does not', (tester) async {
    final log = <String>[];
    await tester.pumpWidget(_source(log, delayed: false));
    final finger = await tester.startGesture(const Offset(50, 15));
    await finger.moveBy(const Offset(40, 0));
    await tester.pump();
    await finger.up();
    expect(log, isEmpty);
    final mouse = await tester.startGesture(
      const Offset(50, 15),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(log, ['started', 'picked up at Offset(50.0, 15.0)']);
    // The copy: the cell's size, its middle under the pointer.
    expect(
      tester.getSize(find.byType(MzHeaderDragFeedback)),
      const Size(100, 30),
    );
    expect(tester.getCenter(find.text('copy')).dx, closeTo(90, 20));
    await mouse.up();
    await tester.pump();
  });

  testWidgets('a finger holds first; a mouse does not', (tester) async {
    final log = <String>[];
    await tester.pumpWidget(_source(log, delayed: true));
    final mouse = await tester.startGesture(
      const Offset(50, 15),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
    await mouse.up();
    expect(log, isEmpty);
    final finger = await tester.startGesture(const Offset(50, 15));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
    expect(log, ['started', 'picked up at Offset(50.0, 15.0)']);
    await finger.up();
    await tester.pump();
  });
}
