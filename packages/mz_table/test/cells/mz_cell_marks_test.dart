import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/perf_harness.dart';
import '../support/table_harness.dart';

// MzCellMarks: a Listenable the rows listen to (formats, find marks,
// flashes, dirty marks, icons and data bars read in layout and paint, no
// row builds), only the
// rows of changedRowKeys lay out again, only markedColumns are asked, and
// a notification starts the flash, which fades out.

const _format = Color(0xFF00AA00);
const _flash = Color(0xFFAA0000);
const _dirty = Color(0xFF0000AA);

class _Marks extends ChangeNotifier implements MzCellMarks {
  Map<(Object, Object), MzCellStyle> formats = {};
  Map<(Object, Object), List<MzTextMark>> texts = {};
  Set<(Object, Object)> flashing = {};
  Set<(Object, Object)> dirty = {};
  Set<(Object, Object)> saving = {};
  Map<(Object, Object), MzCellIcon> icons = {};
  Map<(Object, Object), MzCellBar> bars = {};
  final asked = <Object>{};

  @override
  Iterable<Object>? changedRowKeys;

  @override
  Set<Object> get markedColumns => {'b'};

  @override
  MzCellStyle? formatAt(Object rowKey, Object columnId) {
    asked.add(columnId);
    return formats[(rowKey, columnId)];
  }

  @override
  List<MzTextMark>? textMarksAt(Object rowKey, Object columnId) =>
      texts[(rowKey, columnId)];

  @override
  bool flashesAt(Object rowKey, Object columnId) =>
      flashing.contains((rowKey, columnId));

  @override
  bool isDirtyAt(Object rowKey, Object columnId) =>
      dirty.contains((rowKey, columnId));

  @override
  bool isSavingAt(Object rowKey, Object columnId) =>
      saving.contains((rowKey, columnId));

  @override
  MzCellIcon? iconAt(Object rowKey, Object columnId) =>
      icons[(rowKey, columnId)];

  @override
  MzCellBar? barAt(Object rowKey, Object columnId) => bars[(rowKey, columnId)];

  @override
  TextStyle get matchStyle => MzCellMarks.defaultMatchStyle;

  @override
  TextStyle get currentMatchStyle => MzCellMarks.defaultCurrentMatchStyle;

  /// The texts and marks each [spanOf] call was given.
  final spans = <(String, List<MzTextMark>)>[];

  @override
  TextSpan spanOf(String text, List<MzTextMark> marks) {
    spans.add((text, marks));
    return const _SpanOf().spanOf(text, marks);
  }

  void changed([Iterable<Object>? rows]) {
    changedRowKeys = rows;
    notifyListeners();
  }
}

class _SpanOf extends MzCellMarks {
  const _SpanOf();

  @override
  Set<Object> get markedColumns => const {};

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

Widget _table(
  _Marks marks, {
  bool keyed = true,
  MzTableStyle? style,
  MzTableController? controller,
  MzTableNavigation? navigation,
}) => MzTableTheme(
  data: const MzTableThemeData(
    cellTheme: MzTableCellThemeData(
      flashColor: _flash,
      flashDuration: Duration(milliseconds: 400),
      color: WidgetStateMapper({MzTableState.dirty: _dirty}),
    ),
  ),
  child: MzTable.builder(
    rowCount: 6,
    rowKey: keyed ? (i) => i : null,
    indexOfRowKey: keyed ? (key) => key as int : null,
    itemExtent: 40,
    columns: [
      for (final id in ['a', 'b'])
        MzColumn(
          id: id,
          width: const MzColumnWidth.fixed(100),
          text: (i) => '$id value $i',
        ),
    ],
    cellMarks: marks,
    style: style,
    controller: controller,
    navigation: navigation,
  ),
);

/// The alpha of the theme's flash colour that [row] paints now, or null.
double? _flashAlpha(RenderObject row) {
  double? alpha;
  expect(
    row,
    paints..everything((method, args) {
      if (method == #drawRect && args[1] is Paint) {
        final c = (args[1] as Paint).color;
        // Paint keeps 32-bit floats.
        if ((c.r - _flash.r).abs() < 0.01 && c.g < 0.01 && c.b < 0.01) {
          alpha ??= c.a;
        }
      }
      return true;
    }),
  );
  return alpha;
}

RenderMzTableRow _row(WidgetTester tester, int index) => rowsOf(
  tester,
  role: MzTableRowRole.data,
).firstWhere((row) => row.index == index);

void main() {
  late _Marks marks;
  setUp(() => marks = _Marks());
  tearDown(() => marks.dispose());

  test('spanOf marks the ranges in the match styles', () {
    final span = const _SpanOf().spanOf('abcdef', const [
      MzTextMark(3, 5, current: true),
      MzTextMark(0, 1),
    ]);
    expect(span.toPlainText(), 'abcdef');
    final parts = span.children!.cast<TextSpan>();
    expect([for (final p in parts) p.text], ['a', 'bc', 'de', 'f']);
    expect(parts[0].style, MzCellMarks.defaultMatchStyle);
    expect(parts[2].style, MzCellMarks.defaultCurrentMatchStyle);
    expect(parts[1].style, isNull);
  });

  testWidgets('a format paints the cell, asking only the marked columns', (
    tester,
  ) async {
    marks.formats[(2, 'b')] = const MzCellStyle(
      background: WidgetStatePropertyAll(_format),
    );
    await pumpApp(tester, _table(marks));
    expect(marks.asked, {'b'});
    expect(_row(tester, 2), paints..rect(color: _format));
    expect(_row(tester, 1), isNot(paints..rect(color: _format)));
  });

  testWidgets('a dirty cell gets the theme dirty colour', (tester) async {
    marks.dirty.add((3, 'b'));
    await pumpApp(tester, _table(marks));
    expect(_row(tester, 3), paints..rect(color: _dirty));
  });

  // Ported from the legacy mz_merged_cells_looks_test ("icons and data
  // bars"): the assertions kept, read from the row's paint.
  testWidgets('an icon moves the text over and paints; a bar covers its '
      'fraction of the cell', (tester) async {
    const bar = Color(0xFF123456);
    const red = Color(0xFFFF0000);
    marks
      ..icons[(1, 'b')] = const MzCellIcon(Icons.arrow_upward, color: red)
      ..bars[(2, 'b')] = const MzCellBar(0.5, bar);
    await pumpApp(tester, _table(marks));
    // The x of each text the row paints (column b starts at 100).
    List<double> texts(int row) {
      final xs = <double>[];
      expect(
        _row(tester, row),
        paints..everything((method, args) {
          if (method == #drawParagraph) xs.add((args[1] as Offset).dx);
          return true;
        }),
      );
      return xs;
    }

    final plain = texts(3);
    final marked = texts(1);
    // The text moves over for the icon (16 + a 4 gap); the icon is the
    // first thing in its padding.
    expect(marked, [plain[0], plain[1] + 20, plain[1]]);
    // The bar covers half the cell, inset 2 px at each side.
    expect(
      _row(tester, 2),
      paints..rect(rect: const Rect.fromLTRB(102, 3, 150, 37), color: bar),
    );
    expect(_row(tester, 3), isNot(paints..rect(color: bar)));
  });

  testWidgets('right-to-left: the icon and the bar start at the right', (
    tester,
  ) async {
    const bar = Color(0xFF123456);
    marks
      ..icons[(1, 'b')] = const MzCellIcon(Icons.arrow_upward)
      ..bars[(1, 'b')] = const MzCellBar(0.25, bar);
    await pumpApp(tester, _table(marks), direction: TextDirection.rtl);
    // In RTL column b is the second from the right: 600 to 700 of 800.
    final row = _row(tester, 1);
    expect(
      row,
      paints..rect(rect: const Rect.fromLTRB(674, 3, 698, 37), color: bar),
    );
  });

  testWidgets('a find mark keeps the cell text', (tester) async {
    await pumpApp(tester, _table(marks));
    marks
      ..texts[(1, 'b')] = const [MzTextMark(2, 7)]
      ..changed([1]);
    await tester.pump();
    expect(_row(tester, 1).debugCellTexts['b'], 'b value 1');
  });

  testWidgets('a change builds no row and lays out only the named rows', (
    tester,
  ) async {
    await pumpApp(tester, _table(marks));
    final p = await measureFrame(tester, () async {
      marks
        ..formats[(4, 'b')] = const MzCellStyle(
          background: WidgetStatePropertyAll(_format),
        )
        ..changed([4]);
    }, rows: tableRows);
    expect(p.rowBuilds, 0);
    expect(p.rowLayouts, 1);
    expect(_row(tester, 4), paints..rect(color: _format));
    await tester.pumpAndSettle();
  });

  testWidgets('a flash fades out over the theme duration', (tester) async {
    await pumpApp(tester, _table(marks));
    marks
      ..flashing.add((2, 'b'))
      ..changed([2]);
    await tester.pump();
    double? flash() => _flashAlpha(_row(tester, 2));

    expect(flash(), closeTo(1, 0.01));
    await tester.pump(const Duration(milliseconds: 200));
    expect(flash(), closeTo(0.5, 0.05));
    // Mid-flash, only the flashing row repaints.
    final p = await measureFrame(
      tester,
      () async => tester.pump(const Duration(milliseconds: 50)),
      rows: tableRows,
      pumpAfter: false,
    );
    expect(p.rowBuilds, 0);
    expect(p.rowPaints, lessThanOrEqualTo(1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(flash(), isNull);
  });

  // Ported from the legacy mz_merged_cells_looks_test ("formats, text
  // marks and dirty marks"): the text marks of a cell reach its painted
  // span through spanOf (its styles are pinned by the spanOf test), and a
  // format's text style the cell's text.
  testWidgets('text marks paint through spanOf; a format styles the text', (
    tester,
  ) async {
    const green = Color(0xFF00FF00);
    marks
      ..formats[(1, 'b')] = const MzCellStyle(
        textStyle: WidgetStatePropertyAll(TextStyle(color: green)),
      )
      ..texts[(2, 'b')] = const [MzTextMark(0, 1), MzTextMark(1, 2)];
    await pumpApp(tester, _table(marks));
    expect(_row(tester, 1).debugTextStyles['b']!.color, green);
    expect(_row(tester, 2).debugTextStyles['b']!.color, isNot(green));
    expect(marks.spans, [
      ('b value 2', const [MzTextMark(0, 1), MzTextMark(1, 2)]),
    ]);
    expect(_row(tester, 2).debugCellTexts['b'], 'b value 2');
  });

  // Ported from the legacy "changed row keys rebuild only those rows" and
  // "a row a change leaves without marks ...": on the new table no row
  // builds, so the rows named lay out again and the others not; a
  // notification without keys lays out every shown row; a row whose mark
  // is cleared loses it and is not laid out by a later change of another
  // row.
  testWidgets('without changed keys every shown row lays out again; a '
      'cleared mark leaves its row alone after', (tester) async {
    marks.formats[(1, 'b')] = const MzCellStyle(
      background: WidgetStatePropertyAll(_format),
    );
    await pumpApp(tester, _table(marks));
    expect(_row(tester, 1), paints..rect(color: _format));
    Future<Probe> change([Iterable<Object>? rows]) =>
        measureFrame(tester, () async => marks.changed(rows), rows: tableRows);
    var p = await change();
    expect(p.rowBuilds, 0);
    expect(p.rowLayouts, 6);
    // Cleared: row 1 lays out once, without its mark.
    marks.formats.clear();
    p = await change([1]);
    expect(p.rowBuilds, 0);
    expect(p.rowLayouts, 1);
    expect(_row(tester, 1), isNot(paints..rect(color: _format)));
    marks.formats[(3, 'b')] = const MzCellStyle(
      background: WidgetStatePropertyAll(_format),
    );
    p = await change([3]);
    expect(p.rowLayouts, 1);
    expect(_row(tester, 3), paints..rect(color: _format));
    await tester.pumpAndSettle();
  });

  testWidgets('rows without a key have no marks', (tester) async {
    marks
      ..formats[(1, 'b')] = const MzCellStyle(
        background: WidgetStatePropertyAll(_format),
      )
      ..dirty.add((2, 'b'));
    await pumpApp(tester, _table(marks, keyed: false));
    expect(marks.asked, isEmpty);
    // A notification lays no row out.
    final p = await measureFrame(
      tester,
      () async => marks.changed(),
      rows: tableRows,
    );
    expect(p.rowLayouts, 0);
    expect(_row(tester, 1), isNot(paints..rect(color: _format)));
    expect(_row(tester, 2), isNot(paints..rect(color: _dirty)));
  });

  testWidgets('with reduced motion a flash does not show', (tester) async {
    await pumpApp(
      tester,
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: _table(marks),
        ),
      ),
    );
    marks
      ..flashing.add((2, 'b'))
      ..changed([2]);
    await tester.pump();
    expect(_flashAlpha(_row(tester, 2)), isNull);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  // Ported from the legacy "a flash blends under a focused cell's look":
  // the flash goes over the cell's resting fill and under its state look,
  // read from the pixels. The new table gives a cell style the row's
  // states (the focused row here); a cell's own focused state is the
  // stage-2 cell style row.
  testWidgets("a flash blends under a focused cell's look", (tester) async {
    const focused = Color(0x8000FF00);
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpApp(
      tester,
      _table(
        marks,
        controller: controller,
        navigation: const MzTableNavigation.rows(),
        style: MzTableStyle(
          cell: (column) => MzCellStyle.from(focusedBackground: focused),
        ),
      ),
    );
    await tester.tapAt(tester.getCenter(dataRow(1)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.cursor.value?.row, 1);
    marks
      ..flashing.add((1, 'b'))
      ..changed([1]);
    await tester.pump();
    final row = _row(tester, 1);
    expect(row.debugRowFocused, isTrue);
    RenderObject boundary = row;
    while (!boundary.isRepaintBoundary) {
      boundary = boundary.parent!;
    }
    final at = (boundary as RenderBox).globalToLocal(
      // Above the text (the test font paints solid glyphs).
      row.localToGlobal(const Offset(150, 4)),
    );
    late Color pixel;
    await tester.runAsync(() async {
      final image = await (boundary.debugLayer! as OffsetLayer).toImage(
        boundary.paintBounds,
      );
      final bytes = (await image.toByteData())!;
      final i = (at.dy.toInt() * image.width + at.dx.toInt()) * 4;
      pixel = Color.fromARGB(
        bytes.getUint8(i + 3),
        bytes.getUint8(i),
        bytes.getUint8(i + 1),
        bytes.getUint8(i + 2),
      );
      image.dispose();
    });
    // Half green over the flash's red (the flash over the look would show
    // red alone).
    final want = Color.alphaBlend(focused, _flash);
    for (final (got, expected) in [
      (pixel.r, want.r),
      (pixel.g, want.g),
      (pixel.b, want.b),
    ]) {
      expect(got, moreOrLessEquals(expected, epsilon: 1.5 / 255));
    }
    await tester.pumpAndSettle();
  });

  // Ported from the legacy "a flashing cell repaints its row while it
  // fades, with no row built": 100 rows, the flash moves in each frame's
  // paint of its row, and no row builds, also as it ends.
  testWidgets('a flashing cell repaints its row while it fades, with no row '
      'built', (tester) async {
    await pumpApp(
      tester,
      MzTableTheme(
        data: const MzTableThemeData(
          cellTheme: MzTableCellThemeData(
            flashColor: _flash,
            flashDuration: Duration(milliseconds: 500),
          ),
        ),
        child: MzTable.builder(
          rowCount: 100,
          rowKey: (i) => i,
          itemExtent: 40,
          columns: [
            MzColumn(
              id: 'b',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'r$i',
            ),
          ],
          cellMarks: marks,
        ),
      ),
    );
    marks
      ..flashing.add((3, 'b'))
      ..changed([3]);
    await tester.pump();
    final alphas = <double>[];
    final p = await measureFrames(tester, 3, (i) async {
      await tester.pump(const Duration(milliseconds: 92));
      alphas.add(_flashAlpha(_row(tester, 3))!);
    }, rows: tableRows);
    expect(p.rowBuilds, 0);
    expect(p.rowPaints, lessThanOrEqualTo(6));
    // About 100, 200 and 300 ms into 500: the fade moves.
    expect(alphas[0], moreOrLessEquals(0.8, epsilon: 0.05));
    expect(alphas[1], moreOrLessEquals(0.6, epsilon: 0.05));
    expect(alphas[2], moreOrLessEquals(0.4, epsilon: 0.05));
    final end = await measureFrame(
      tester,
      () async => tester.pump(const Duration(milliseconds: 600)),
      rows: tableRows,
    );
    expect(end.rowBuilds, 0);
    expect(_flashAlpha(_row(tester, 3)), isNull);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  test('MzTextMark, MzCellIcon, MzCellBar, and base MzCellMarks defaults', () {
    final one = [1].single;
    final m1 = MzTextMark(one, 4, current: true);
    final m2 = MzTextMark(one, 4, current: true);
    final m3 = MzTextMark(one, 4);
    expect(m1, m2);
    expect(m1.hashCode, m2.hashCode);
    expect(m1, isNot(m3));
    expect(m1.toString(), 'MzTextMark(1, 4, current)');
    expect(m3.toString(), 'MzTextMark(1, 4)');

    final i1 = MzCellIcon(Icons.star, color: Color(0xFFFFC100 + one));
    final i2 = MzCellIcon(Icons.star, color: Color(0xFFFFC100 + one));
    expect(i1, i2);
    expect(i1.hashCode, i2.hashCode);

    final b1 = MzCellBar(one * 0.5, Colors.blue);
    final b2 = MzCellBar(one * 0.5, Colors.blue);
    expect(b1, b2);
    expect(b1.hashCode, b2.hashCode);

    final base = _EmptyMarks();
    expect(base.formatAt(0, 'a'), isNull);
    expect(base.textMarksAt(0, 'a'), isNull);
    expect(base.flashesAt(0, 'a'), isFalse);
    expect(base.isDirtyAt(0, 'a'), isFalse);
    expect(base.iconAt(0, 'a'), isNull);
    expect(base.barAt(0, 'a'), isNull);
    expect(base.changedRowKeys, isNull);

    // Co-starting marks prioritize current: true over current: false.
    final span = base.spanOf('hello', const [
      MzTextMark(1, 4),
      MzTextMark(1, 4, current: true),
    ]);
    final marked = span.children!.whereType<TextSpan>().firstWhere(
      (s) => s.text == 'ell',
    );
    expect(
      marked.style?.backgroundColor,
      base.currentMatchStyle.backgroundColor,
    );
  });

  testWidgets(
    'MzCellMarksFlash handles negative duration, null swap mid-flash, '
    'and unmount',
    (tester) async {
      final marks = _Marks()..flashing = {(0, 'b')};
      addTearDown(marks.dispose);
      MzCellMarks? active = marks;
      var duration = const Duration(milliseconds: -10);
      late StateSetter rebuild;
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTableTheme(
              data: MzTableThemeData(
                cellTheme: MzTableCellThemeData(flashDuration: duration),
              ),
              child: MzTable.builder(
                rowCount: 2,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'b',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'b$i',
                  ),
                ],
                cellMarks: active,
              ),
            );
          },
        ),
      );
      // Negative duration must not throw or schedule infinite animation.
      marks.changed([0]);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Start a real flash, then clear cellMarks mid-flash -> ticker stops.
      rebuild(() => duration = const Duration(milliseconds: 400));
      await tester.pump();
      marks.changed([0]);
      await tester.pump(const Duration(milliseconds: 50));
      rebuild(() => active = null);
      await tester.pump();
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Unmount completely, then notify marks -> no error.
      await tester.pumpWidget(const SizedBox());
      marks.changed([0]);
    },
  );

  testWidgets(
    'isSavingAt defaults false, runs saving ticker only while saving, '
    'handles zero rows / null keys / period updates / style none',
    (tester) async {
      expect(_EmptyMarks().isSavingAt(0, 'b'), isFalse);

      final marks = _Marks();
      addTearDown(marks.dispose);
      MzCellMarks? active = marks;
      var rowCount = 3;
      var withKeys = true;
      var style = MzCellSavingStyle.line;
      var period = const Duration(milliseconds: 1000);
      late StateSetter rebuild;

      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTableTheme(
              data: MzTableThemeData(
                cellTheme: MzTableCellThemeData(
                  savingStyle: style,
                  savingPeriod: period,
                ),
              ),
              child: MzTable.builder(
                rowCount: rowCount,
                rowKey: withKeys ? (i) => i : null,
                columns: [
                  MzColumn(
                    id: 'b',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'b$i',
                  ),
                ],
                cellMarks: active,
              ),
            );
          },
        ),
      );

      // Zero tickers when nothing is saving.
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Mark (0, 'b') saving via marks -> ticker starts and repaints.
      marks
        ..saving = {(0, 'b')}
        ..changed([0]);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.binding.hasScheduledFrame, isTrue);

      // Changing savingPeriod while running updates controller duration.
      rebuild(() => period = const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isTrue);

      // Setting savingStyle.none stops and disposes the ticker immediately.
      rebuild(() => style = MzCellSavingStyle.none);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Re-enabling style resumes ticker for still-saving cell.
      rebuild(() => style = MzCellSavingStyle.line);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);

      // Clearing saving via marks stops the ticker with zero rebuilds.
      marks
        ..saving = {}
        ..changed([0]);
      // Wait out the flash animation (default 600ms) so only saving could tick.
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Null rowKey and empty rowCount paths in _scanMarksSaving.
      rebuild(() => withKeys = false);
      await tester.pump();
      marks.changed();
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      rebuild(() {
        withKeys = true;
        rowCount = 0;
      });
      await tester.pump();
      marks.changed();
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Drop cellMarks while saving -> cleans up cleanly.
      rebuild(() {
        rowCount = 2;
        period = const Duration(milliseconds: 800);
        active = marks;
      });
      await tester.pump();
      marks
        ..saving = {(0, 'b')}
        ..changed([0]);
      await tester.pump(const Duration(milliseconds: 50));
      rebuild(() => active = null);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Non-positive savingPeriod falls back gracefully without throwing.
      rebuild(() {
        active = marks;
        period = Duration.zero;
      });
      await tester.pump();
      marks
        ..saving = {(0, 'b')}
        ..changed([0]);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isTrue);
      marks
        ..saving = {}
        ..changed([0]);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Reparenting via GlobalKey exercises deactivate() and activate(), and
      // notifying marks while deactivated never touches inactive elements.
      final tableKey = GlobalKey();
      var wrapped = false;
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            final table = MzTable.builder(
              key: tableKey,
              rowCount: 2,
              rowKey: (i) => i,
              columns: [
                MzColumn(
                  id: 'b',
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => 'b$i',
                ),
              ],
              cellMarks: marks,
            );
            return wrapped ? SizedBox(child: table) : table;
          },
        ),
      );
      marks
        ..saving = {(0, 'b')}
        ..changed([0]);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
      rebuild(() => wrapped = true);
      await tester.pump();
      marks.changed([0]);
      await tester.pump();
      marks
        ..saving = {}
        ..changed([0]);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets(
    'disabling savingStyle or clearing editing.saving stops _savingController '
    'without premature dispose so captured/reparented rows never throw',
    (tester) async {
      final tableKey = GlobalKey();
      var style = MzCellSavingStyle.line;
      var saving = const <Object, Set<Object>>{
        0: {'b'},
      };
      var wrapped = false;
      late StateSetter rebuild;

      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            final table = MzTableTheme(
              data: MzTableThemeData(
                cellTheme: MzTableCellThemeData(savingStyle: style),
              ),
              child: MzTable.builder(
                key: tableKey,
                rowCount: 2,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'b',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'b$i',
                  ),
                ],
                editing: MzTableEditing(saving: saving),
              ),
            );
            return wrapped ? SizedBox(child: table) : table;
          },
        ),
      );

      await tester.pump(const Duration(milliseconds: 50));
      final capturedSaving = _row(tester, 0).scope.saving;
      expect(capturedSaving, isNotNull);
      expect(tester.binding.hasScheduledFrame, isTrue);

      // Clear editing.saving with cellMarks == null while reparenting -> must
      // NOT dispose _savingController mid-lifecycle.
      void noop() {}
      rebuild(() {
        saving = const {};
        wrapped = true;
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.binding.hasScheduledFrame, isFalse);
      capturedSaving!
        ..addListener(noop)
        ..removeListener(noop);

      // Re-activate saving, then switch savingStyle to none while reparenting.
      rebuild(
        () => saving = const {
          0: {'b'},
        },
      );
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);

      rebuild(() {
        style = MzCellSavingStyle.none;
        wrapped = false;
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(_row(tester, 0).scope.saving, isNull);
      // Still not disposed until table unmounts.
      capturedSaving
        ..addListener(noop)
        ..removeListener(noop);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'RenderMzTableRow.readCells picks up updated MzCellMarks.iconAt and barAt '
    'on parent rebuild without calling notifyListeners',
    (tester) async {
      const barColor = Color(0xFF123456);
      const red = Color(0xFFFF0000);
      const green = Color(0xFF00AA00);
      final reusedColumns = [
        for (final id in ['a', 'b'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(100),
            text: (i) => '$id value $i',
          ),
      ];
      late StateSetter rebuild;

      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTableTheme(
              data: const MzTableThemeData(
                cellTheme: MzTableCellThemeData(
                  flashColor: _flash,
                  flashDuration: Duration(milliseconds: 400),
                ),
              ),
              child: MzTable.builder(
                rowCount: 4,
                rowKey: (i) => i,
                indexOfRowKey: (k) => k as int,
                itemExtent: 40,
                columns: reusedColumns,
                cellMarks: marks,
              ),
            );
          },
        ),
      );

      List<double> paragraphXs(int row) {
        final xs = <double>[];
        expect(
          _row(tester, row),
          paints..everything((method, args) {
            if (method == #drawParagraph) xs.add((args[1] as Offset).dx);
            return true;
          }),
        );
        return xs;
      }

      final baseline = paragraphXs(1);
      expect(baseline.length, 2);

      // Mutate iconAt without notifyListeners() and rebuild parent with
      // identical columns and marks instances.
      marks.icons[(1, 'b')] = const MzCellIcon(Icons.arrow_upward, color: red);
      rebuild(() {});
      await tester.pump();

      // Icon paints and shifts column 'b' text by 20px (16 icon + 4 gap),
      // with zero flash ticker started.
      expect(paragraphXs(1), [baseline[0], baseline[1] + 20, baseline[1]]);
      expect(_flashAlpha(_row(tester, 1)), isNull);
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Updating icon to a different MzCellIcon and adding a bar also updates
      // without notifyListeners().
      marks
        ..icons[(1, 'b')] = const MzCellIcon(Icons.check, color: green)
        ..bars[(1, 'b')] = const MzCellBar(0.5, barColor);
      rebuild(() {});
      await tester.pump();
      expect(paragraphXs(1), [baseline[0], baseline[1] + 20, baseline[1]]);
      expect(
        _row(tester, 1),
        paints
          ..rect(rect: const Rect.fromLTRB(102, 3, 150, 37), color: barColor),
      );

      // Removing icon and bar without notifyListeners() restores baseline
      // layout.
      marks.icons.remove((1, 'b'));
      marks.bars.remove((1, 'b'));
      rebuild(() {});
      await tester.pump();
      expect(paragraphXs(1), baseline);
      expect(_row(tester, 1), isNot(paints..rect(color: barColor)));
    },
  );

  testWidgets(
    'inline MzTableStyle and paint-only theme rebuilds pick up MzCellMarks '
    'isSavingAt toggles via setState without notifyListeners',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        const saveColor = Color(0xFF0077CC);
        var flashColor = _flash;
        final reusedColumns = [
          for (final id in ['a', 'b'])
            MzColumn(
              id: id,
              width: const MzColumnWidth.fixed(100),
              text: (i) => '$id value $i',
            ),
        ];
        late StateSetter rebuild;

        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTableTheme(
                data: MzTableThemeData(
                  cellTheme: MzTableCellThemeData(
                    flashColor: flashColor,
                    savingColor: saveColor,
                    savingStyle: MzCellSavingStyle.line,
                    savingPeriod: const Duration(milliseconds: 600),
                  ),
                ),
                child: MzTable.builder(
                  rowCount: 4,
                  rowKey: (i) => i,
                  indexOfRowKey: (k) => k as int,
                  itemExtent: 40,
                  columns: reusedColumns,
                  cellMarks: marks,
                  // Inline MzTableStyle allocates fresh per build, exercising
                  // RenderMzTableRow._updateStyle before readCells().
                  style: MzTableStyle(cell: (_) => null),
                ),
              );
            },
          ),
        );

        List<Rect> savingRects(int row) {
          final rects = <Rect>[];
          expect(
            _row(tester, row),
            paints..everything((method, args) {
              if (method == #drawRect && args[1] is Paint) {
                final c = (args[1] as Paint).color;
                if ((c.r - saveColor.r).abs() < 0.02 &&
                    (c.g - saveColor.g).abs() < 0.02 &&
                    (c.b - saveColor.b).abs() < 0.02) {
                  rects.add(args[0] as Rect);
                }
              }
              return true;
            }),
          );
          return rects;
        }

        String cellHint(String label) => find.semantics
            .byLabel(label)
            .evaluate()
            .single
            .getSemanticsData()
            .hint;

        // Baseline: not saving.
        await tester.pumpAndSettle();
        expect(savingRects(1), isEmpty);
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(cellHint('b value 1'), isNot(contains('saving')));

        // Toggle isSavingAt false -> true via setState (no notifyListeners)
        // with inline MzTableStyle: paints, animates, and updates semantics.
        marks.saving = {(1, 'b')};
        rebuild(() {});
        await tester.pump();
        expect(savingRects(1), isNotEmpty);
        expect(tester.binding.hasScheduledFrame, isTrue);
        expect(cellHint('b value 1'), contains('saving'));

        final firstFrame = savingRects(1);
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.binding.hasScheduledFrame, isTrue);
        expect(savingRects(1), isNot(equals(firstFrame)));

        // Toggle isSavingAt true -> false via setState (no notifyListeners)
        // with inline MzTableStyle: clears, stops ticker, updates semantics.
        marks.saving = {};
        rebuild(() {});
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(savingRects(1), isEmpty);
        expect(cellHint('b value 1'), isNot(contains('saving')));

        // Also verify simultaneous paint-only theme change + isSavingAt toggle
        // (exercising _updateTheme before readCells).
        marks.saving = {(1, 'b')};
        rebuild(() => flashColor = const Color(0xFFBB0000));
        await tester.pump();
        expect(savingRects(1), isNotEmpty);
        expect(tester.binding.hasScheduledFrame, isTrue);
        expect(cellHint('b value 1'), contains('saving'));

        marks.saving = {};
        rebuild(() => flashColor = const Color(0xFFCC0000));
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(savingRects(1), isEmpty);
        expect(cellHint('b value 1'), isNot(contains('saving')));
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'fixed-height widget column applies MzCellMarks.formatAt textStyle and '
    'alignment on initial mount and after scrolling away and back',
    (tester) async {
      const customColor = Color(0xFFCC2244);
      const customStyle = TextStyle(
        color: customColor,
        fontWeight: FontWeight.w700,
      );
      marks.formats[(0, 'b')] = const MzCellStyle(
        textStyle: WidgetStatePropertyAll(customStyle),
        alignment: Alignment.centerRight,
      );
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await pumpApp(
        tester,
        SizedBox(
          width: 400,
          height: 200,
          child: MzTable.builder(
            rowCount: 40,
            rowKey: (i) => i,
            itemExtent: 40,
            verticalDetails: ScrollableDetails.vertical(controller: controller),
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                width: const MzColumnWidth.fixed(100),
                text: (i) => 'a$i',
              ),
              MzColumn(
                id: 'b',
                title: 'B',
                width: const MzColumnWidth.fixed(200),
                cellBuilder: (context, cell) =>
                    Text('w${cell.row}', key: ValueKey('cell_${cell.row}')),
              ),
            ],
            cellMarks: marks,
          ),
        ),
      );

      void verifyRow0Applied() {
        final cell0 = find.byKey(const ValueKey('cell_0'));
        expect(cell0, findsOneWidget);
        final resolved = DefaultTextStyle.of(tester.element(cell0)).style;
        expect(resolved.color, customColor);
        expect(resolved.fontWeight, FontWeight.w700);
        final box0 = cellRect(tester, dataRow(0), 'b')!;
        final widgetRect0 = tester.getRect(cell0);
        expect(widgetRect0.left, greaterThan(box0.center.dx));
        expect(widgetRect0.right, closeTo(box0.right, 16));

        // Unmarked row 1 keeps default style and does not align to the right.
        final cell1 = find.byKey(const ValueKey('cell_1'));
        expect(cell1, findsOneWidget);
        final style1 = DefaultTextStyle.of(tester.element(cell1)).style;
        expect(style1.color, isNot(customColor));
        final box1 = cellRect(tester, dataRow(1), 'b')!;
        expect(tester.getRect(cell1).left, lessThan(box1.center.dx));
      }

      // 1. Initial mount (header solved plan before data rows mounted).
      verifyRow0Applied();

      // 2. Scroll far enough to unmount row 0, then scroll back.
      controller.jumpTo(1200);
      await tester.pump();
      expect(find.byKey(const ValueKey('cell_0')), findsNothing);

      controller.jumpTo(0);
      await tester.pump();
      verifyRow0Applied();
    },
  );
}

class _EmptyMarks extends MzCellMarks {
  @override
  Set<Object> get markedColumns => const {};

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
