// The system's settings for text reach the painted text as they reach `Text`.

import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/timeline.dart';

import '../support/fuzz_seeds.dart';
import '../support/table_harness.dart';

const _ambient = TextStyle(
  fontSize: 14,
  height: 1.43,
  fontFamily: 'Roboto',
  color: Color(0xFF000000),
);
const _text = 'mmm iii mmm';

// Regular and bold are of different widths, as in an app.
Future<void> _loadRoboto() async {
  final fonts =
      '${Directory(Platform.resolvedExecutable).parent.parent.parent.path}'
      '/material_fonts';
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Bold']) {
    final bytes = File('$fonts/Roboto-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Future<void> _show(
  WidgetTester tester,
  MediaQueryData media,
  Widget child, {
  Locale locale = const Locale('en'),
}) {
  tester.view
    ..physicalSize = const Size(2400, 400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MediaQuery(
      data: media,
      child: Localizations(
        locale: locale,
        delegates: const [DefaultWidgetsLocalizations.delegate],
        child: DefaultTextStyle(style: _ambient, child: child),
      ),
    ),
  );
}

// The size of the text the row paints in [column], its height in whole pixels
// as a `Text` takes it. A rect holds its height as the difference of two edges,
// which can be off by the last digits.
Size _painted(WidgetTester tester, Object column) {
  final size = rowsOf(
    tester,
    role: MzTableRowRole.data,
  ).single.debugTextRects[column]!.size;
  return Size(size.width, (size.height - 0.001).ceilToDouble());
}

Size _sizeOf(WidgetTester tester, Finder text) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: text, matching: find.byType(RichText)),
  );
  return Size(
    paragraph.getMaxIntrinsicWidth(double.infinity),
    paragraph.textSize.height,
  );
}

void main() {
  setUpAll(_loadRoboto);

  for (final seed in fuzzSeeds(30)) {
    testWidgets('painted text has the size of a Text (seed $seed)', (
      tester,
    ) async {
      final random = Random(seed);
      T? maybe<T>(T Function() value) => random.nextBool() ? value() : null;
      TextStyle style() => TextStyle(
        fontSize: maybe(() => 10.0 + random.nextInt(8)),
        fontWeight: maybe(
          () => FontWeight.values[random.nextInt(FontWeight.values.length)],
        ),
        height: maybe(() => 1 + random.nextInt(6) / 4),
        letterSpacing: maybe(() => random.nextInt(4) / 2),
        wordSpacing: maybe(() => random.nextInt(4).toDouble()),
      );
      final theme = MzTableThemeData(
        dataRowHeight: 80,
        rowTextStyle: WidgetStatePropertyAll(maybe(style)),
      );
      final column = MzCellStyle(
        textStyle: WidgetStatePropertyAll(maybe(style)),
      );
      final format = MzCellStyle(
        textStyle: WidgetStatePropertyAll(maybe(style)),
      );
      final span = TextSpan(
        style: maybe(style),
        children: [
          TextSpan(text: 'mmm ', style: maybe(style)),
          TextSpan(text: 'iii mmm', style: maybe(style)),
        ],
      );
      final columns = [
        for (final (id, text, rich, build) in [
          ('painted', true, false, null),
          ('text', false, false, const Text(_text, key: ValueKey('t'))),
          ('rich', true, true, null),
          ('span', false, false, Text.rich(span, key: const ValueKey('s'))),
        ])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(600),
            text: text ? (_) => _text : null,
            richText: rich ? (_) => span : null,
            cellBuilder: build == null ? null : (_, _) => build,
            cellStyle: column,
            cellFormat: (_) => format,
          ),
      ];
      for (var step = 0; step < 4; step++) {
        final media = MediaQueryData(
          size: const Size(2400, 400),
          textScaler:
              maybe(() => const TextScaler.linear(1.5)) ?? TextScaler.noScaling,
          boldText: random.nextBool(),
          lineHeightScaleFactorOverride: maybe(() => 1.5),
          letterSpacingOverride: maybe(() => 3),
          wordSpacingOverride: maybe(() => 12),
        );
        await _show(
          tester,
          media,
          MzTableTheme(
            data: theme,
            child: MzTable.builder(rowCount: 1, header: null, columns: columns),
          ),
        );
        for (final (painted, key) in [('painted', 't'), ('rich', 's')]) {
          expect(
            _painted(tester, painted),
            within(
              distance: 0.05,
              from: _sizeOf(tester, find.byKey(ValueKey(key))),
            ),
            reason: '$painted at step $step under $media',
          );
        }
      }
    });
  }

  testWidgets('painted text takes the letter forms of the language', (
    tester,
  ) async {
    // Roboto draws this letter with a comma below in Romanian, else with a
    // cedilla.
    const letter = '\u015f';
    const shown = ValueKey('shown');
    Future<Uint8List> shot(String language, MzColumn column) async {
      await _show(
        tester,
        const MediaQueryData(size: Size(2400, 400)),
        locale: Locale(language),
        RepaintBoundary(
          key: shown,
          child: MzTable.builder(rowCount: 1, header: null, columns: [column]),
        ),
      );
      return (await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(shown))
            .toImage();
        final bytes = await image.toByteData();
        image.dispose();
        return bytes!.buffer.asUint8List();
      }))!;
    }

    for (final column in [
      MzColumn(id: 'painted', text: (_) => letter),
      MzColumn(id: 'text', cellBuilder: (_, _) => const Text(letter)),
    ]) {
      final english = await shot('en', column);
      expect(
        listEquals(await shot('ro', column), english),
        isFalse,
        reason: '${column.id}',
      );
      expect(await shot('en', column), english);
    }
  });

  testWidgets('a timeline paints its header and its bars in bold text', (
    tester,
  ) async {
    const shown = ValueKey('shown');
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 3),
      today: DateTime(2025),
      initialDate: DateTime(2026),
    );
    addTearDown(timeline.dispose);
    final table = MzTimeline(
      controller: timeline,
      child: MzTable.builder(
        rowCount: 1,
        controller: timeline,
        columns: [
          MzTimeline.column(
            controller: timeline,
            barOf: (_) => MzTimelineBar(
              start: DateTime(2026, 1, 2),
              end: DateTime(2026, 1, 20),
              label: _text,
            ),
          ),
        ],
      ),
    );
    Future<Uint8List> shot(Widget child, {required bool bold}) async {
      await _show(
        tester,
        MediaQueryData(size: const Size(2400, 400), boldText: bold),
        RepaintBoundary(key: shown, child: child),
      );
      return (await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(shown))
            .toImage();
        final bytes = await image.toByteData();
        image.dispose();
        return bytes!.buffer.asUint8List();
      }))!;
    }

    // The header fills the first 72 pixels, the bar the rest.
    const header = 72 * 2400 * 4;
    final regular = await shot(table, bold: false);
    final bold = await shot(table, bold: true);
    for (final (part, from, to) in [
      ('header', 0, header),
      ('bar', header, regular.length),
    ]) {
      expect(
        listEquals(bold.sublist(from, to), regular.sublist(from, to)),
        isFalse,
        reason: part,
      );
    }
    expect(await shot(table, bold: false), regular);

    // Outside a table the header lays its labels out itself.
    final alone = MzTimelineHeader(controller: timeline);
    final aloneRegular = await shot(alone, bold: false);
    expect(
      listEquals(await shot(alone, bold: true), aloneRegular),
      isFalse,
      reason: 'a header outside a table',
    );
  });

  testWidgets('a fit column is measured again for bold text', (tester) async {
    Future<double> widthWith({required bool bold}) async {
      await _show(
        tester,
        MediaQueryData(size: const Size(2400, 400), boldText: bold),
        MzTable.builder(
          rowCount: 1,
          header: null,
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fit(),
              text: (_) => _text * 4,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(rowsOf(tester).single.debugCells.single.text, _text * 4);
      return cellRect(tester, dataRow(0), 'a')!.width;
    }

    final regular = await widthWith(bold: false);
    expect(await widthWith(bold: true), greaterThan(regular));
    expect(await widthWith(bold: false), regular);
  });
}
