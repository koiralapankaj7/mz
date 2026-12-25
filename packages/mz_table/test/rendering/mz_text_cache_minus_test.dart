// From right to left the minus of a bare number would be painted behind it, as
// "36.34-". The painted text, an editor and a tooltip show it in front; what a
// screen reader reads and what the clipboard gets stay the text of the cell.

import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';

import '../support/clipboard_harness.dart';
import '../support/edit_harness.dart' show editorField;
import '../support/fuzz_seeds.dart';

const _mark = '\u200e';
const _style = TextStyle(
  fontFamily: 'Roboto',
  fontSize: 20,
  color: Color(0xFF000000),
);

Future<Uint8List> _bytes(ui.Image image) async {
  final data = await image.toByteData();
  image.dispose();
  return data!.buffer.asUint8List();
}

Future<Uint8List> _drawn(ui.Paragraph paragraph) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawParagraph(paragraph, Offset.zero);
  final picture = recorder.endRecording();
  final image = await picture.toImage(500, 40);
  picture.dispose();
  return _bytes(image);
}

// [parts] as the engine alone paints them from right to left.
ui.Paragraph _bare(List<String> parts) {
  final builder = ui.ParagraphBuilder(
    _style.getParagraphStyle(textDirection: .rtl),
  )..pushStyle(_style.getTextStyle());
  parts.forEach(builder.addText);
  final paragraph = builder.build()
    ..layout(const ui.ParagraphConstraints(width: double.infinity));
  return paragraph..layout(
    ui.ParagraphConstraints(width: paragraph.longestLine.ceilToDouble()),
  );
}

void main() {
  setUpAll(() async {
    final font = File('example/assets/Roboto-Regular.ttf').readAsBytesSync();
    await (FontLoader(
      'Roboto',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });

  for (final seed in fuzzSeeds(20)) {
    test('only a number with a minus is held ($seed)', () async {
      final random = Random(seed);
      final cache = MzTextCache();
      addTearDown(cache.dispose);
      for (var i = 0; i < 12; i++) {
        final number = (random.nextDouble() * 10000).toStringAsFixed(
          random.nextInt(4),
        );
        final minus = random.nextBool() ? '-' : '\u2212';
        final (text, held) = switch (random.nextInt(9)) {
          0 => ('$minus$number', true),
          1 => ('$minus$number %', true),
          2 => ('$minus$number \u05d9\u05de\u05d9\u05dd', true),
          3 => ('$minus\$$number', true),
          8 => (number, false),
          4 => ('$_mark$minus$number', false),
          5 => ('- $number', false),
          6 => ('$minus\u05e9\u05dc\u05d5\u05dd', false),
          _ => ('\u05e9\u05dc\u05d5\u05dd $minus$number', false),
        };
        final (rtl, scaler) = (TextDirection.rtl, TextScaler.noScaling);
        final cut = random.nextInt(text.length);
        final parts = [text.substring(0, cut), text.substring(cut)];
        // As it is, and in parts like a text with a match of a search.
        for (final (painted, bare) in [
          (cache.paragraph(text, _style, rtl, scaler), [text]),
          (
            cache.span(
              TextSpan(children: [for (final p in parts) TextSpan(text: p)]),
              _style,
              rtl,
              scaler,
            ),
            parts,
          ),
        ]) {
          final wanted = _bare([if (held) _mark, ...bare]);
          expect(
            listEquals(await _drawn(painted.paragraph), await _drawn(wanted)),
            isTrue,
            reason: 'step $i: $bare',
          );
          wanted.dispose();
        }
      }
    });
  }

  test('from left to right a text is painted as it is', () {
    final cache = MzTextCache();
    addTearDown(cache.dispose);
    final line = cache.paragraph(
      '-36.34',
      _style,
      TextDirection.ltr,
      TextScaler.noScaling,
    );
    expect(line.paragraph.getPositionForOffset(const Offset(400, 5)).offset, 6);
  });

  group('a table from right to left', () {
    late MzTableController controller;

    // The number of the one row, in a typed and in a plain column, and its
    // total. With [marked] the app itself put the mark in front.
    Future<void> pump(WidgetTester tester, {required bool marked}) async {
      String text(num? value) => '${marked ? _mark : ''}$value';
      controller = MzTableController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Material(
              child: RepaintBoundary(
                key: const ValueKey('picture'),
                child: MzTable.builder(
                  key: UniqueKey(),
                  controller: controller,
                  rowCount: 1,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  navigation: const MzTableNavigation.cells(),
                  editing: MzTableEditing(onEdit: (_) {}),
                  clipboard: const MzTableClipboard(),
                  footer: const MzTableFooter.totals(
                    totals: {'typed': -36.34},
                  ),
                  columns: [
                    MzColumn(
                      id: 'typed',
                      type: MzColumnType.number(
                        value: (_) => -36.34,
                        format: marked ? text : null,
                        editable: true,
                      ),
                    ),
                    MzColumn(
                      id: 'plain',
                      text: marked ? (_) => text(-5) : null,
                      value: (_) => -5,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<Uint8List> picture(WidgetTester tester) async =>
        (await tester.runAsync(
          () async => _bytes(
            await tester
                .renderObject<RenderRepaintBoundary>(
                  find.byKey(const ValueKey('picture')),
                )
                .toImage(),
          ),
        ))!;

    testWidgets('paints cells and totals as with a mark of their own', (
      tester,
    ) async {
      await pump(tester, marked: true);
      final marked = await picture(tester);
      await pump(tester, marked: false);
      expect(listEquals(await picture(tester), marked), isTrue);
    });

    testWidgets('copies and reads the text of the cell', (tester) async {
      final clip = TestClipboard()..install(tester);
      final semantics = tester.ensureSemantics();
      await pump(tester, marked: false);
      final table = tester.getRect(find.byType(MzTable));
      await tester.tapAt(table.topRight + const Offset(-60, 60));
      controller.range.setRange(const MzCellRange(0, 'typed', 0, 'plain'));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      expect(clip.text, '-36.34\t-5');
      expect(find.bySemanticsLabel(RegExp(_mark)), findsNothing);
      semantics.dispose();
    });

    testWidgets('shows a cut number whole in the tooltip', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: MzTable.builder(
              rowCount: 1,
              itemExtent: 40,
              tooltips: const MzCellTooltips(overflow: true),
              columns: [
                MzColumn(
                  id: 'n',
                  width: const MzColumnWidth.fixed(60),
                  value: (_) => -1234567.5,
                ),
              ],
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      final table = tester.getRect(find.byType(MzTable));
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(table.topRight + const Offset(-30, 60));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(find.text('$_mark-1234567.50'), findsOneWidget);
    });

    testWidgets('sums a range in the status bar', (tester) async {
      controller = MzTableController();
      addTearDown(controller.dispose);
      controller.range.setRange(const MzCellRange(0, 'a', 1, 'a'));
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: MzTableStatusBar(
              controller: controller,
              delegate: const MzTableBuilderDelegate(rowCount: 5),
              items: [
                MzStatusItem.range(
                  aggregates: (_) => {MzRangeAggregate.sum: -1.5},
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Sum: $_mark-1.50'), findsOneWidget);
    });

    testWidgets('edits a number with its minus in front', (tester) async {
      await pump(tester, marked: false);
      final cell = tester.getRect(find.byType(MzTable));
      await tester.tapAt(cell.topRight + const Offset(-60, 60));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(cell.topRight + const Offset(-60, 60));
      await tester.pumpAndSettle();
      final field = tester.state<EditableTextState>(editorField).renderEditable;
      expect(field.plainText, '-36.34');
      Rect glyph(int i) => field
          .getBoxesForSelection(
            TextSelection(baseOffset: i, extentOffset: i + 1),
          )
          .single
          .toRect();
      expect(glyph(0).left, lessThan(glyph(1).left));
      expect(glyph(5).right, greaterThan(glyph(4).right));
    });
  });
}
