import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/pinning/mz_pin_shadow.dart' show MzPinEdgePainter;
import 'package:mz_table/src/rendering/render_mz_table_row.dart'
    show MzTableRowRole;

import '../support/table_harness.dart';
import '../support/value_semantics.dart';

void main() {
  _run0(); // mz_pin_shadow
  _run1(); // mz_pin_shadow_scrolled_past
}

// ---- pinning/mz_pin_shadow_test.dart ----
// MzPinShadow as a value: the table compares shadows to decide whether its
// rows repaint, and theme animations interpolate them.

const _red = Color(0xffff0000);

void _painter(
  Canvas canvas,
  Rect rect,
  MzPinShadowSide side,
  double intensity, {
  required bool fadeRight,
}) {}

void _run0() {
  const shadow = MzPinShadow(
    color: _red,
    width: 8,
    appearDistance: 20,
    visibility: MzPinShadowVisibility.always,
    trailing: false,
    scrollArea: true,
  );

  test('copyWith replaces one field and compares by value', () {
    expectValueSemantics(
      shadow,
      shadow.copyWith(),
      changed: {
        'color': shadow.copyWith(color: const Color(0xff00ff00)),
        'width': shadow.copyWith(width: 9),
        'appearDistance': shadow.copyWith(appearDistance: 21),
        'visibility': shadow.copyWith(
          visibility: MzPinShadowVisibility.scrollable,
        ),
        'leading': shadow.copyWith(leading: false),
        'trailing': shadow.copyWith(trailing: true),
        'scrollArea': shadow.copyWith(scrollArea: false),
        'painter': shadow.copyWith(painter: _painter),
      },
    );
  });

  test('isVisible needs a side, a width and a color or a painter', () {
    expect(shadow.isVisible, isTrue);
    expect(MzPinShadow.none.isVisible, isFalse);
    expect(shadow.copyWith(width: 0).isVisible, isFalse);
    expect(shadow.copyWith(leading: false).isVisible, isFalse);
    expect(shadow.copyWith(color: const Color(0x00ff0000)).isVisible, isFalse);
    expect(
      shadow
          .copyWith(color: const Color(0x00ff0000), painter: _painter)
          .isVisible,
      isTrue,
    );
  });

  test('a lerp blends sizes and color, and switches the flags halfway', () {
    const other = MzPinShadow(width: 4, appearDistance: 10);
    final early = MzPinShadow.lerp(shadow, other, 0.25)!;
    expect(early.width, 7);
    expect(early.appearDistance, 17.5);
    expect(early.color, Color.lerp(_red, other.color, 0.25));
    expect(early.visibility, MzPinShadowVisibility.always);
    expect(early.trailing, isFalse);
    expect(early.scrollArea, isTrue);
    final late = MzPinShadow.lerp(shadow, other, 0.75)!;
    expect(late.visibility, MzPinShadowVisibility.scrolledUnder);
    expect(late.trailing, isTrue);
    expect(late.scrollArea, isFalse);
    // From nothing it fades in at its own size.
    final fading = MzPinShadow.lerp(null, shadow, 0.5)!;
    expect(fading.width, 8);
    expect(fading.color.a, closeTo(0.5, 0.01));
    expect(MzPinShadow.lerp(null, null, 0.5), isNull);
  });

  test('describes what differs from the defaults', () {
    final text = shadow.toDiagnosticsNode().toStringDeep();
    expect(text, contains('width: 8.0'));
    expect(text, contains('no trailing'));
    expect(text, contains('scrollArea'));
    expect(
      const MzPinShadow().toDiagnosticsNode().toStringDeep(),
      isNot(contains('width')),
    );
  });

  test('width and appear distance are checked', () {
    expect(() => MzPinShadow(width: -_red.a), throwsAssertionError);
    expect(() => MzPinShadow(appearDistance: _red.a - 1), throwsAssertionError);
  });
}

// ---- pinning/mz_pin_shadow_test.dart ----
// The fill of a stuck scrolled-past cell (MzColumnPin.leadingWhenScrolled
// Past) and the pin shadow beside the pinned columns: when it shows
// (MzPinShadowVisibility), a side turned off, a painter, and the theme
// turning it off.
//
// The 1:1 port of test/legacy/pinning/mz_pin_shadow_test.dart:
// the stand-alone MzCellRow with a row look is the one data row of a
// table whose theme gives the look (MzTableThemeData.color fills stuck
// scrolled-past cells, MzTablePinThemeData.shadow is the pin shadow); the
// sideways scroll is horizontalDetails' controller. The first and last
// legacy tests read the rows' look objects (deleted); here they read what
// the rows paint with the theme.

const _fill = Color(0xffff0000);
const _shadow = Color(0x80000000);

List<MzColumnNode> _columns({
  bool painted = false,
  MzColumnPin first = MzColumnPin.leadingWhenScrolledPast,
}) => [
  for (final (id, width, pin) in [
    (first == MzColumnPin.leading ? 'pin' : 'scrolledPast', 80.0, first),
    for (var i = 0; i < 10; i++) ('b$i', 100.0, MzColumnPin.none),
  ])
    MzColumn(
      id: id,
      width: MzColumnWidth.fixed(width),
      pin: pin,
      text: painted ? (_) => id : null,
      cellBuilder: painted
          ? null
          : (context, cell) => Text(id, textDirection: TextDirection.ltr),
    ),
];

Future<ScrollController> _pump(
  WidgetTester tester, {
  required bool painted,
  MzPinShadow? shadow = const MzPinShadow(color: _shadow),
  MzColumnPin first = MzColumnPin.leadingWhenScrolledPast,
}) async {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 60,
          child: MzTableTheme.merge(
            data: MzTableThemeData(
              color: _fill,
              pinTheme: MzTablePinThemeData(shadow: shadow),
            ),
            child: MzTable.builder(
              rowCount: 1,
              header: null,
              itemExtent: 60,
              columns: _columns(painted: painted, first: first),
              horizontalDetails: ScrollableDetails.horizontal(
                controller: controller,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return controller;
}

RenderObject _row(WidgetTester tester) => tester.renderObject(dataRow(0));

void _run1() {
  testWidgets('MzTable fills stuck scrolled-past cells with its surface', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 400,
          height: 300,
          child: MzTableTheme.merge(
            data: const MzTableThemeData(color: _fill),
            child: MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              columns: _columns(painted: true),
              horizontalDetails: ScrollableDetails.horizontal(
                controller: controller,
              ),
            ),
          ),
        ),
      ),
    );
    controller.jumpTo(300);
    await tester.pump();
    final rows = rowsOf(tester, role: MzTableRowRole.data);
    expect(rows, isNotEmpty);
    for (final row in rows) {
      expect(
        row,
        paints
          ..rect(rect: Rect.fromLTWH(0, 0, 80, row.size.height), color: _fill),
      );
    }
  });

  for (final painted in [false, true]) {
    final kind = painted ? 'painted' : 'mounted';

    testWidgets('a stuck $kind scrolled-past cell is filled', (tester) async {
      final controller = await _pump(tester, painted: painted);
      expect(_row(tester), isNot(paints..rect(color: _fill)));

      controller.jumpTo(300);
      await tester.pump();
      expect(
        _row(tester),
        paints..rect(rect: const Rect.fromLTWH(0, 0, 80, 60), color: _fill),
      );
    });

    testWidgets('the pin shadow follows a stuck $kind scrolled-past cell', (
      tester,
    ) async {
      final controller = await _pump(tester, painted: painted);
      controller.jumpTo(300);
      await tester.pump();
      expect(
        _row(tester),
        paints
          ..rect(color: _fill)
          ..rect(rect: const Rect.fromLTWH(80, 0, 6, 60)),
      );
    });
  }

  testWidgets('MzPinShadow.none paints no shadow', (tester) async {
    final controller = await _pump(
      tester,
      painted: false,
      shadow: MzPinShadow.none,
    );
    controller.jumpTo(300);
    await tester.pump();
    expect(
      _row(tester),
      isNot(paints..rect(rect: const Rect.fromLTWH(80, 0, 6, 60))),
    );
    expect(MzPinShadow.none.isVisible, isFalse);
    expect(const MzPinShadow().isVisible, isTrue);
    expect(const MzPinShadow(width: 0).isVisible, isFalse);
  });

  group('pin shadow visibility', () {
    const strip = Rect.fromLTWH(80, 0, 6, 60);
    // A column pinned for good, so the leading region exists at scroll 0.
    const pinned = MzColumnPin.leading;

    testWidgets('scrolledUnder hides the leading shadow at the start', (
      tester,
    ) async {
      final controller = await _pump(tester, painted: false, first: pinned);
      expect(_row(tester), isNot(paints..rect(rect: strip)));
      controller.jumpTo(300);
      await tester.pump();
      expect(_row(tester), paints..rect(rect: strip));
    });

    testWidgets('scrollable shows it whenever the body can scroll', (
      tester,
    ) async {
      await _pump(
        tester,
        painted: false,
        first: pinned,
        shadow: const MzPinShadow(
          color: _shadow,
          visibility: MzPinShadowVisibility.scrollable,
        ),
      );
      expect(_row(tester), paints..rect(rect: strip));
    });

    testWidgets('a side can be turned off', (tester) async {
      final controller = await _pump(
        tester,
        painted: false,
        first: pinned,
        shadow: const MzPinShadow(color: _shadow, leading: false),
      );
      controller.jumpTo(300);
      await tester.pump();
      expect(_row(tester), isNot(paints..rect(rect: strip)));
    });

    testWidgets('a painter draws it instead of the gradient', (tester) async {
      final calls = <(MzPinShadowSide, double)>[];
      await _pump(
        tester,
        painted: false,
        first: pinned,
        shadow: MzPinShadow(
          visibility: MzPinShadowVisibility.always,
          painter: (canvas, rect, side, intensity, {required fadeRight}) {
            calls.add((side, intensity));
            canvas.drawRect(
              Rect.fromLTWH(rect.left, rect.top, 1, rect.height),
              Paint()..color = const Color(0xff000000),
            );
          },
        ),
      );
      expect(calls, contains((MzPinShadowSide.leading, 1.0)));
      expect(
        _row(tester),
        paints..rect(rect: const Rect.fromLTWH(80, 0, 1, 60)),
      );
    });
  });

  testWidgets('a theme turns the table pin shadow off', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Future<void> pump(MzTableThemeData theme) => tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 400,
          height: 300,
          child: MzTableTheme.merge(
            data: theme,
            child: MzTable.builder(
              rowCount: 1,
              rowKey: (i) => i,
              columns: _columns(first: MzColumnPin.leading),
              horizontalDetails: ScrollableDetails.horizontal(
                controller: controller,
              ),
            ),
          ),
        ),
      ),
    );
    // The default shadow shows beside the pin once the body scrolled.
    await pump(const MzTableThemeData());
    controller.jumpTo(300);
    await tester.pump();
    final strip = Rect.fromLTWH(
      80,
      0,
      6,
      renderRow(tester, dataRow(0)).size.height,
    );
    expect(_row(tester), paints..rect(rect: strip));
    await pump(
      const MzTableThemeData(
        pinTheme: MzTablePinThemeData(shadow: MzPinShadow.none),
      ),
    );
    expect(_row(tester), isNot(paints..rect(rect: strip)));
  });

  testWidgets(
    'trailingWhenScrolledPast clips plain body cells out of the stuck strip',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 60,
              child: MzTableTheme.merge(
                data: const MzTableThemeData(color: _fill),
                child: MzTable.builder(
                  rowCount: 1,
                  header: null,
                  itemExtent: 60,
                  columns: [
                    for (var i = 0; i < 4; i++)
                      MzColumn(
                        id: 'b$i',
                        width: const MzColumnWidth.fixed(100),
                        text: (_) => 'body$i',
                      ),
                    MzColumn(
                      id: 't1',
                      width: const MzColumnWidth.fixed(80),
                      pin: MzColumnPin.trailingWhenScrolledPast,
                      text: (_) => 't1',
                    ),
                    MzColumn(
                      id: 't2',
                      width: const MzColumnWidth.fixed(80),
                      pin: MzColumnPin.trailingWhenScrolledPast,
                      text: (_) => 't2',
                    ),
                  ],
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: controller,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      // At offset 0, t1 (x=400..480) and t2 (x=480..560) are both stuck at
      // the trailing edge (140..300), so plain body cells clip to 0..140.
      expect(
        _row(tester),
        paints..clipRect(rect: const Rect.fromLTWH(0, 0, 140, 60)),
      );
    },
  );

  test('MzPinShadow.lerp fades out to null and guards tight viewports', () {
    const shadow = MzPinShadow(color: _red, width: 12);
    final faded = MzPinShadow.lerp(shadow, null, 0.5)!;
    expect(faded.color.a, closeTo(0.5, 0.01));

    // Tight viewport: pins exceed width, bodyView clamped to 0 -> 0 strength.
    final tightPlan = MzColumnPlan(const [
      MzColumn(
        id: 'l',
        width: MzColumnWidth.fixed(120),
        pin: MzColumnPin.leading,
      ),
      MzColumn(
        id: 't',
        width: MzColumnWidth.fixed(80),
        pin: MzColumnPin.trailing,
      ),
    ]);
    final tightSol = tightPlan.solve(100);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final painter = MzPinEdgePainter()
      ..paint(
        () => canvas,
        const Rect.fromLTWH(0, 0, 100, 40),
        tightSol,
        shadow: shadow,
        line: null,
        rtl: false,
        body: double.nan,
        leading: 0,
        trailing: 0,
      )
      ..paint(
        () => canvas,
        const Rect.fromLTWH(0, 0, 100, 40),
        tightSol,
        shadow: const MzPinShadow(appearDistance: double.infinity),
        line: null,
        rtl: false,
        body: double.infinity,
        leading: 0,
        trailing: 0,
      )
      ..clear();

    // Unpinned solution clears cached shaders without painting.
    final unpinned = MzColumnPlan(const [
      MzColumn(id: 'b', width: MzColumnWidth.fixed(200)),
    ]).solve(100);
    painter.paint(
      () => canvas,
      const Rect.fromLTWH(0, 0, 100, 40),
      unpinned,
      shadow: shadow,
      line: null,
      rtl: false,
      body: 0,
      leading: 0,
      trailing: 0,
    );
    recorder.endRecording().dispose();
  });

  test('MzPinEdgePainter paints scroll-area inner pin edges', () {
    final plan = MzColumnPlan(
      const [
        MzColumn(
          id: 'l',
          width: MzColumnWidth.fixed(60),
          pin: MzColumnPin.leading,
        ),
        MzColumn(
          id: 'ls1',
          width: MzColumnWidth.fixed(100),
          pin: MzColumnPin.leadingScrollArea,
        ),
        MzColumn(
          id: 'ls2',
          width: MzColumnWidth.fixed(100),
          pin: MzColumnPin.leadingScrollArea,
        ),
        MzColumn(id: 'b', width: MzColumnWidth.fixed(300)),
        MzColumn(
          id: 'ts1',
          width: MzColumnWidth.fixed(100),
          pin: MzColumnPin.trailingScrollArea,
        ),
        MzColumn(
          id: 'ts2',
          width: MzColumnWidth.fixed(100),
          pin: MzColumnPin.trailingScrollArea,
        ),
        MzColumn(
          id: 't',
          width: MzColumnWidth.fixed(60),
          pin: MzColumnPin.trailing,
        ),
      ],
      pinning: const MzTablePinning(
        leadingExtent: MzPinExtent.pixels(120),
        trailingExtent: MzPinExtent.pixels(120),
      ),
    );
    final sol = plan.solve(500);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    MzPinEdgePainter()
      ..paint(
        () => canvas,
        const Rect.fromLTWH(0, 0, 500, 40),
        sol,
        shadow: const MzPinShadow(color: _red, width: 10, scrollArea: true),
        line: const BorderSide(),
        rtl: false,
        body: 50,
        leading: 40,
        trailing: 20,
      )
      ..clear();
    recorder.endRecording().dispose();
  });

  test('MzPinEdgePainter disposes overwritten and cleared shaders', () {
    final plan = MzColumnPlan(const [
      MzColumn(
        id: 'l',
        width: MzColumnWidth.fixed(60),
        pin: MzColumnPin.leading,
      ),
      MzColumn(id: 'b', width: MzColumnWidth.fixed(400)),
      MzColumn(
        id: 't',
        width: MzColumnWidth.fixed(60),
        pin: MzColumnPin.trailing,
      ),
    ]);
    final sol = plan.solve(240);
    final painter = MzPinEdgePainter();
    final captured = <ui.Shader>[];
    final canvas = _ShaderCapturingCanvas(captured);

    // Paint at scroll=4 (partial intensity) -> creates leading + trailing.
    painter.paint(
      () => canvas,
      const Rect.fromLTWH(0, 0, 240, 40),
      sol,
      shadow: const MzPinShadow(color: _red, width: 8),
      line: null,
      rtl: false,
      body: 4,
      leading: 0,
      trailing: 0,
    );
    expect(captured, hasLength(2));
    final firstLead = captured[0];
    final firstTrail = captured[1];
    expect(firstLead.debugDisposed, isFalse);
    expect(firstTrail.debugDisposed, isFalse);

    // Paint at scroll=8 -> overwrites leading slot (intensity changed);
    // previous leading shader must be disposed immediately.
    painter.paint(
      () => canvas,
      const Rect.fromLTWH(0, 0, 240, 40),
      sol,
      shadow: const MzPinShadow(color: _red, width: 8),
      line: null,
      rtl: false,
      body: 8,
      leading: 0,
      trailing: 0,
    );
    expect(firstLead.debugDisposed, isTrue);
    final secondLead = captured[2];
    expect(secondLead.debugDisposed, isFalse);

    // clear() disposes all remaining cached shaders.
    painter.clear();
    expect(secondLead.debugDisposed, isTrue);
    expect(firstTrail.debugDisposed, isTrue);
  });
}

class _ShaderCapturingCanvas implements Canvas {
  _ShaderCapturingCanvas(this.shaders);
  final List<ui.Shader> shaders;

  @override
  void drawRect(Rect rect, Paint paint) {
    if (paint.shader case final s?) shaders.add(s);
  }

  @override
  void noSuchMethod(Invocation invocation) {}
}
