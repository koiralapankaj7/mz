// Scrollbar placement (overlay, inside, outside), vertical span (table, body),
// horizontalBeforeFooter, verticalClearsPinnedRows, RTL, shrinkWrap, and
// dynamic placement switching without GlobalKey or controller errors.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart'
    show MzTableRowRole;
import 'package:mz_table/src/rows/raw_mz_table_row.dart' show RawMzTableRow;
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart'
    show MzTableScrollbarStrip;
import 'package:mz_table/src/table/mz_table.dart' show MzTableSurface;

final _desktop = TargetPlatformVariant.only(TargetPlatform.linux);
const _pinnedLine = BorderSide(color: Color(0xFF00FF00));
const _rowLine = BorderSide(color: Color(0xFF0000FF));
const _shadow = MzPinShadow(width: 3, visibility: MzPinShadowVisibility.always);

List<MzColumnNode> _columns({
  bool leadingPin = true,
  bool trailingPin = true,
  int bodyCount = 8,
}) => [
  if (leadingPin)
    MzColumn(
      id: 'lead',
      title: 'Lead',
      width: const MzColumnWidth.fixed(60),
      pin: MzColumnPin.leading,
      text: (i) => 'L$i',
    ),
  for (var c = 0; c < bodyCount; c++)
    MzColumn(
      id: 'c$c',
      title: 'C$c',
      width: const MzColumnWidth.fixed(100),
      text: (i) => 'r$i-c$c',
    ),
  if (trailingPin)
    MzColumn(
      id: 'trail',
      title: 'Trail',
      width: const MzColumnWidth.fixed(60),
      pin: MzColumnPin.trailing,
      text: (i) => 'T$i',
    ),
];

Widget _host(
  Widget child, {
  double width = 400,
  double height = 300,
  TextDirection textDirection = TextDirection.ltr,
}) => MaterialApp(
  home: Directionality(
    textDirection: textDirection,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: height, child: child),
    ),
  ),
);

Widget _table(
  MzTableScrollbars scrollbars, {
  int rowCount = 40,
  List<MzColumnNode>? columns,
  MzTableHeader? header = const MzTableHeader(height: 40),
  MzTableFooter? footer,
  MzTableBorder border = const MzTableBorder(
    pinned: _pinnedLine,
    row: _rowLine,
  ),
  ScrollController? horizontal,
  ScrollController? vertical,
  bool shrinkWrap = false,
  bool? primary = false,
  ShapeBorder? shape = const RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(8)),
    side: BorderSide(),
  ),
}) => MzTableTheme.merge(
  data: MzTableThemeData(
    dataRowHeight: 40,
    border: border,
    shape: shape,
    color: Colors.white,
    scrollbars: scrollbars,
    pinTheme: const MzTablePinThemeData(shadow: _shadow),
  ),
  child: MzTable.builder(
    rowCount: rowCount,
    rowKey: (i) => i,
    columns: columns ?? _columns(),
    header: header,
    footer: footer,
    shrinkWrap: shrinkWrap,
    primary: primary,
    horizontalDetails: ScrollableDetails.horizontal(controller: horizontal),
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
  ),
);

Finder get _strip => find.byType(MzTableScrollbarStrip);
Finder get _surface => find.byType(MzTableSurface);

/// Returns all vertical [ScrollbarPainter]s paired with their painting box.
List<(RenderCustomPaint, ScrollbarPainter)> _verticalPainters(
  WidgetTester tester,
) => [
  for (final box in tester.allRenderObjects.whereType<RenderCustomPaint>())
    if (box.foregroundPainter case final ScrollbarPainter painter
        when box.size.height > 100)
      (box, painter),
];

/// Returns the first interactive point on the vertical thumb in global coords.
Offset _verticalThumbCenter(RenderCustomPaint box, ScrollbarPainter painter) {
  for (var y = 0.0; y < box.size.height; y += 2) {
    for (var x = 0.0; x < box.size.width; x += 2) {
      final at = Offset(x, y);
      if (painter.hitTestOnlyThumbInteractive(at, PointerDeviceKind.mouse)) {
        return box.localToGlobal(at + const Offset(2, 6));
      }
    }
  }
  throw StateError('No vertical thumb found in ${box.size}');
}

void main() {
  group('MzTableScrollbars value semantics & defaults', () {
    test('defaults match Flutter overlay standard', () {
      const bars = MzTableScrollbars();
      expect(bars.horizontalPlacement, MzScrollbarPlacement.overlay);
      expect(bars.verticalPlacement, MzScrollbarPlacement.overlay);
      expect(bars.horizontalSpan, MzScrollbarSpan.body);
      expect(bars.verticalSpan, MzScrollbarSpan.table);
      expect(bars.horizontalBeforeFooter, isTrue);
      expect(bars.verticalClearsPinnedRows, isTrue);
    });

    test(
      'copyWith, equality, hashCode, lerp, and diagnostics cover new fields',
      () {
        const a = MzTableScrollbars();
        final b = a.copyWith(
          horizontalPlacement: MzScrollbarPlacement.outside,
          verticalPlacement: MzScrollbarPlacement.inside,
          verticalSpan: MzScrollbarSpan.body,
          horizontalBeforeFooter: false,
          verticalClearsPinnedRows: false,
        );
        expect(b, isNot(a));
        expect(b.horizontalPlacement, MzScrollbarPlacement.outside);
        expect(b.verticalPlacement, MzScrollbarPlacement.inside);
        expect(b.verticalSpan, MzScrollbarSpan.body);
        expect(b.horizontalBeforeFooter, isFalse);
        expect(b.verticalClearsPinnedRows, isFalse);
        expect(b.copyWith(), b);
        expect(b.copyWith().hashCode, b.hashCode);

        expect(
          MzTableScrollbars.lerp(a, b, 0.25)!.horizontalPlacement,
          MzScrollbarPlacement.overlay,
        );
        expect(
          MzTableScrollbars.lerp(a, b, 0.75)!.horizontalPlacement,
          MzScrollbarPlacement.outside,
        );
        expect(
          MzTableScrollbars.lerp(a, b, 0.75)!.verticalSpan,
          MzScrollbarSpan.body,
        );

        final builder = DiagnosticPropertiesBuilder();
        b.debugFillProperties(builder);
        final names = builder.properties.map((p) => p.name).toSet();
        expect(
          names,
          containsAll([
            'horizontalPlacement',
            'verticalPlacement',
            'verticalSpan',
            'horizontalBeforeFooter',
            'verticalClearsPinnedRows',
          ]),
        );
      },
    );
  });

  group('horizontalPlacement', () {
    testWidgets(
      'overlay floats transparently over rows without painting gutter or lines',
      (tester) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                thumbVisibility: true,
                gutterColor: Color(0xFFFF0000),
              ),
              horizontal: horizontal,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final surface = tester.getRect(_surface);
        final strip = tester.getRect(_strip);
        expect(strip.bottom, surface.bottom);
        expect(strip.left, surface.left);
        expect(strip.width, surface.width);
        // Overlay strip does not paint gutterColor or gutterLines; rows paint
        // their own grid borders behind the thumb.
        expect(_strip, isNot(paints..rect(color: const Color(0xFFFF0000))));
        expect(_strip, isNot(paints..line(color: _pinnedLine.color)));
        expect(_strip, isNot(paints..line(color: _rowLine.color)));

        // Dragging the floating horizontal thumb scrolls the table.
        final gesture = await tester.startGesture(
          Offset(80, strip.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        await gesture.moveBy(const Offset(80, 0));
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pump();
        expect(horizontal.offset, greaterThan(0));
      },
      variant: _desktop,
    );

    testWidgets(
      'overlay respects horizontalBeforeFooter with a pinned footer',
      (tester) async {
        final footer = MzTableFooter(
          height: 36,
          cellBuilder: (_, _) => const Text('Total'),
        );
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(thumbVisibility: true),
              footer: footer,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final footerRect = tester.getRect(
          find.byWidgetPredicate(
            (w) => w is RawMzTableRow && w.role == MzTableRowRole.footer,
          ),
        );
        final stripBefore = tester.getRect(_strip);
        expect(stripBefore.bottom, closeTo(footerRect.top, 0.5));

        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                thumbVisibility: true,
                horizontalBeforeFooter: false,
              ),
              footer: footer,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final stripAfter = tester.getRect(_strip);
        expect(stripAfter.bottom, closeTo(300, 0.5));
      },
      variant: _desktop,
    );

    testWidgets(
      'inside reserves a strip inside surface with top border, gutter, and '
      'horizontalBeforeFooter order',
      (tester) async {
        final footer = MzTableFooter(
          height: 36,
          cellBuilder: (_, _) => const Text('Total'),
        );
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                horizontalPlacement: MzScrollbarPlacement.inside,
                gutterColor: Color(0xFFEEEEEE),
              ),
              footer: footer,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final surface = tester.getRect(_surface);
        final strip = tester.getRect(_strip);
        final footerRect = tester.getRect(
          find.byWidgetPredicate(
            (w) => w is RawMzTableRow && w.role == MzTableRowRole.footer,
          ),
        );
        expect(strip.bottom, closeTo(footerRect.top, 0.5));
        expect(footerRect.bottom, closeTo(surface.bottom, 0.5));
        // Inside strip paints gutterColor, top border line, and pinned
        // dividers.
        expect(
          _strip,
          paints
            ..rect(color: const Color(0xFFEEEEEE))
            ..line(
              p1: const Offset(0, 0.5),
              p2: const Offset(400, 0.5),
              color: _rowLine.color,
            ),
        );

        // With horizontalBeforeFooter: false, the strip sits below the footer.
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                horizontalPlacement: MzScrollbarPlacement.inside,
                horizontalBeforeFooter: false,
                gutterColor: Color(0xFFEEEEEE),
              ),
              footer: footer,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final stripAfter = tester.getRect(_strip);
        final footerAfter = tester.getRect(
          find.byWidgetPredicate(
            (w) => w is RawMzTableRow && w.role == MzTableRowRole.footer,
          ),
        );
        expect(stripAfter.top, closeTo(footerAfter.bottom, 0.5));
        expect(stripAfter.bottom, closeTo(surface.bottom, 0.5));
      },
      variant: _desktop,
    );

    testWidgets(
      'outside places the horizontal strip below MzTableSurface and collapses '
      'when columns fit',
      (tester) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                horizontalPlacement: MzScrollbarPlacement.outside,
                thumbVisibility: true,
              ),
              horizontal: horizontal,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final surface = tester.getRect(_surface);
        final strip = tester.getRect(_strip);
        expect(strip.height, 12);
        expect(surface.bottom, closeTo(300 - 12, 0.5));
        expect(strip.top, closeTo(surface.bottom, 0.5));
        expect(strip.bottom, closeTo(300, 0.5));
        // Outside strip does not paint pinned-column or row gutter lines.
        expect(_strip, isNot(paints..line(color: _pinnedLine.color)));
        expect(_strip, isNot(paints..line(color: _rowLine.color)));

        // Dragging outside horizontal thumb scrolls the table.
        final gesture = await tester.startGesture(
          Offset(80, strip.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        await gesture.moveBy(const Offset(80, 0));
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pump();
        expect(horizontal.offset, greaterThan(0));

        // When columns fit, the outside strip collapses to 0 height and
        // MzTableSurface reclaims the full 300px height.
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                horizontalPlacement: MzScrollbarPlacement.outside,
                thumbVisibility: true,
              ),
              columns: _columns(
                leadingPin: false,
                trailingPin: false,
                bodyCount: 2,
              ),
              horizontal: horizontal,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.getSize(_strip).height, 0);
        expect(tester.getSize(_surface).height, 300);
      },
      variant: _desktop,
    );
  });

  group('verticalPlacement & verticalSpan', () {
    testWidgets(
      'overlay + body insets vertical scrollbar before trailing pinned columns '
      'in LTR and RTL and drags smoothly',
      (tester) async {
        final vertical = ScrollController();
        addTearDown(vertical.dispose);
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                verticalSpan: MzScrollbarSpan.body,
                thumbVisibility: true,
              ),
              vertical: vertical,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final painters = _verticalPainters(tester);
        expect(painters, hasLength(1));
        final (box, painter) = painters.single;
        final boxRect = box.localToGlobal(Offset.zero) & box.size;
        final pad = painter.padding as EdgeInsets;
        expect(boxRect.right, closeTo(400 - 60, 0.5));
        expect(pad.top, closeTo(40, 0.5));

        final thumbPoint = _verticalThumbCenter(box, painter);
        // Thumb sits just left of the 60px trailing pinned column (x ~ 334).
        expect(thumbPoint.dx, lessThan(400 - 60));
        expect(thumbPoint.dx, greaterThan(400 - 60 - 20));

        final gesture = await tester.startGesture(
          thumbPoint,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        await gesture.moveBy(const Offset(0, 60));
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pump();
        expect(vertical.offset, greaterThan(0));

        // In RTL, trailing pinned column is on the left, so box starts at x=60.
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                verticalSpan: MzScrollbarSpan.body,
                thumbVisibility: true,
              ),
              vertical: vertical,
            ),
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pumpAndSettle();
        final (rtlBox, rtlPainter) = _verticalPainters(tester).single;
        final rtlRect = rtlBox.localToGlobal(Offset.zero) & rtlBox.size;
        expect(rtlRect.left, closeTo(60, 0.5));
        final rtlThumb = _verticalThumbCenter(rtlBox, rtlPainter);
        expect(rtlThumb.dx, greaterThanOrEqualTo(60));
        expect(rtlThumb.dx, lessThan(80));
      },
      variant: _desktop,
    );

    testWidgets('inside + table reserves a dedicated vertical gutter inside '
        'MzTableSurface and collapses when rows fit', (tester) async {
      final vertical = ScrollController();
      addTearDown(vertical.dispose);
      await tester.pumpWidget(
        _host(
          _table(
            const MzTableScrollbars(
              verticalPlacement: MzScrollbarPlacement.inside,
              thumbVisibility: true,
              gutterExtent: 14,
            ),
            vertical: vertical,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final surface = tester.getRect(_surface);
      final scrollView = tester.getRect(find.byType(CustomScrollView));
      expect(surface.width, 400);
      expect(scrollView.width, closeTo(400 - 14, 0.5));
      expect(scrollView.right, closeTo(surface.right - 14, 0.5));

      final (box, painter) = _verticalPainters(tester).single;
      final thumbPoint = _verticalThumbCenter(box, painter);
      expect(thumbPoint.dx, greaterThan(scrollView.right));
      final gesture = await tester.startGesture(
        thumbPoint,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      await gesture.moveBy(const Offset(0, 60));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pump();
      expect(vertical.offset, greaterThan(0));

      // When rows fit vertically, the gutter collapses and CustomScrollView
      // reclaims the full 400px width.
      await tester.pumpWidget(
        _host(
          _table(
            const MzTableScrollbars(
              verticalPlacement: MzScrollbarPlacement.inside,
              thumbVisibility: true,
              gutterExtent: 14,
            ),
            rowCount: 2,
            vertical: vertical,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(CustomScrollView)).width, 400);
    }, variant: _desktop);

    testWidgets(
      'inside + body places vertical gutter right before trailing pinned '
      'columns and falls back to table edge when no trailing pins exist',
      (tester) async {
        final vertical = ScrollController();
        addTearDown(vertical.dispose);
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                verticalPlacement: MzScrollbarPlacement.inside,
                verticalSpan: MzScrollbarSpan.body,
                thumbVisibility: true,
                gutterExtent: 14,
                gutterColor: Color(0xFFDDDDDD),
              ),
              vertical: vertical,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final (box, painter) = _verticalPainters(tester).single;
        final boxRect = box.localToGlobal(Offset.zero) & box.size;
        expect(boxRect.width, closeTo(14, 0.5));
        expect(boxRect.right, closeTo(400 - 60, 0.5));
        expect(boxRect.top, closeTo(40, 0.5));

        final thumbPoint = _verticalThumbCenter(box, painter);
        final gesture = await tester.startGesture(
          thumbPoint,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        await gesture.moveBy(const Offset(0, 60));
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pump();
        expect(vertical.offset, greaterThan(0));

        // Without trailing pinned columns, inside + body reserves space in the
        // Row at the table's trailing edge.
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                verticalPlacement: MzScrollbarPlacement.inside,
                verticalSpan: MzScrollbarSpan.body,
                thumbVisibility: true,
                gutterExtent: 14,
              ),
              columns: _columns(trailingPin: false),
              vertical: vertical,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byType(CustomScrollView)).width,
          closeTo(400 - 14, 0.5),
        );
      },
      variant: _desktop,
    );

    testWidgets(
      'outside places vertical gutter outside MzTableSurface in LTR and RTL',
      (tester) async {
        final vertical = ScrollController();
        addTearDown(vertical.dispose);
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                verticalPlacement: MzScrollbarPlacement.outside,
                thumbVisibility: true,
                gutterExtent: 14,
              ),
              vertical: vertical,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final surface = tester.getRect(_surface);
        expect(surface.width, closeTo(400 - 14, 0.5));
        final (box, painter) = _verticalPainters(tester).single;
        final gutterRect = box.localToGlobal(Offset.zero) & box.size;
        expect(gutterRect.left, closeTo(surface.right, 0.5));
        expect(gutterRect.width, closeTo(14, 0.5));

        final thumbPoint = _verticalThumbCenter(box, painter);
        final gesture = await tester.startGesture(
          thumbPoint,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        await gesture.moveBy(const Offset(0, 60));
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pump();
        expect(vertical.offset, greaterThan(0));

        // RTL: outside vertical gutter sits on the left of MzTableSurface.
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                verticalPlacement: MzScrollbarPlacement.outside,
                thumbVisibility: true,
                gutterExtent: 14,
              ),
              vertical: vertical,
            ),
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pumpAndSettle();
        final rtlSurface = tester.getRect(_surface);
        final rtlBox = _verticalPainters(tester).single.$1;
        final rtlGutter = rtlBox.localToGlobal(Offset.zero) & rtlBox.size;
        expect(rtlGutter.right, closeTo(rtlSurface.left, 0.5));
      },
      variant: _desktop,
    );

    testWidgets('verticalClearsPinnedRows controls header and footer insets', (
      tester,
    ) async {
      final footer = MzTableFooter(
        height: 36,
        cellBuilder: (_, _) => const Text('Total'),
      );
      await tester.pumpWidget(
        _host(
          _table(
            const MzTableScrollbars(thumbVisibility: true),
            footer: footer,
          ),
        ),
      );
      await tester.pumpAndSettle();
      var pad = _verticalPainters(tester).single.$2.padding as EdgeInsets;
      expect(pad.top, closeTo(40, 0.5));
      expect(pad.bottom, closeTo(36, 0.5));

      await tester.pumpWidget(
        _host(
          _table(
            const MzTableScrollbars(
              thumbVisibility: true,
              verticalClearsPinnedRows: false,
            ),
            footer: footer,
          ),
        ),
      );
      await tester.pumpAndSettle();
      pad = _verticalPainters(tester).single.$2.padding as EdgeInsets;
      expect(pad.top, 0);
      expect(pad.bottom, 0);
    }, variant: _desktop);
  });

  group('combinations & lifecycle', () {
    testWidgets(
      'both horizontal and vertical outside leave clean corner and surface '
      'bounds',
      (tester) async {
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                horizontalPlacement: MzScrollbarPlacement.outside,
                verticalPlacement: MzScrollbarPlacement.outside,
                thumbVisibility: true,
                gutterExtent: 14,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final surface = tester.getRect(_surface);
        final strip = tester.getRect(_strip);
        final vBox = _verticalPainters(tester).single.$1;
        final vRect = vBox.localToGlobal(Offset.zero) & vBox.size;

        expect(surface.width, closeTo(400 - 14, 0.5));
        expect(surface.height, closeTo(300 - 14, 0.5));
        expect(strip.width, closeTo(surface.width, 0.5));
        expect(strip.top, closeTo(surface.bottom, 0.5));
        expect(vRect.left, closeTo(surface.right, 0.5));
        expect(vRect.height, closeTo(surface.height, 0.5));
      },
      variant: _desktop,
    );

    testWidgets(
      'switching placements dynamically never throws duplicate GlobalKey or '
      'layout errors',
      (tester) async {
        for (final hp in MzScrollbarPlacement.values) {
          for (final vp in MzScrollbarPlacement.values) {
            for (final vs in MzScrollbarSpan.values) {
              await tester.pumpWidget(
                _host(
                  _table(
                    MzTableScrollbars(
                      horizontalPlacement: hp,
                      verticalPlacement: vp,
                      verticalSpan: vs,
                      thumbVisibility: true,
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
              // Both scrollbars stay synced and interactive after live
              // switches.
              final (vBox, vPainter) = _verticalPainters(tester).single;
              expect(
                () => _verticalThumbCenter(vBox, vPainter),
                returnsNormally,
              );
            }
          }
        }
      },
      variant: _desktop,
    );

    testWidgets(
      'shrinkWrap inside unbounded height works with outside/inside placements',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: SingleChildScrollView(
              child: _table(
                const MzTableScrollbars(
                  horizontalPlacement: MzScrollbarPlacement.outside,
                  verticalPlacement: MzScrollbarPlacement.outside,
                  thumbVisibility: true,
                ),
                rowCount: 4,
                shrinkWrap: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getRect(_strip).height, 12);
      },
      variant: _desktop,
    );
  });

  group('gutterSpacing & gutterDecoration', () {
    test('defaults, assertions, copyWith, lerp, equality, and diagnostics', () {
      const defaults = MzTableScrollbars();
      expect(defaults.gutterSpacing, 0);
      expect(defaults.gutterDecoration, isNull);
      expect(() => MzTableScrollbars(gutterSpacing: -1), throwsAssertionError);

      const decA = BoxDecoration(
        color: Color(0xFF000000),
        borderRadius: BorderRadius.all(Radius.circular(4)),
      );
      const decB = BoxDecoration(
        color: Color(0xFFFFFFFF),
        borderRadius: BorderRadius.all(Radius.circular(12)),
      );
      final a = defaults.copyWith(gutterSpacing: 4, gutterDecoration: decA);
      final b = defaults.copyWith(gutterSpacing: 12, gutterDecoration: decB);
      expect(a, isNot(equals(b)));
      expect(a.hashCode, isNot(equals(b.hashCode)));
      expect(
        a,
        equals(
          const MzTableScrollbars(gutterSpacing: 4, gutterDecoration: decA),
        ),
      );

      final mid = MzTableScrollbars.lerp(a, b, 0.5)!;
      expect(mid.gutterSpacing, closeTo(8, 0.001));
      final midDec = mid.gutterDecoration! as BoxDecoration;
      expect(
        midDec.borderRadius,
        equals(const BorderRadius.all(Radius.circular(8))),
      );

      final props = DiagnosticPropertiesBuilder();
      a.debugFillProperties(props);
      final names = props.properties.map((p) => p.name).toSet();
      expect(names, containsAll(['gutterSpacing', 'gutterDecoration']));
    });

    testWidgets(
      'gutterSpacing separates outside horizontal and vertical gutters from '
      'surface, aligns corner, and collapses to zero without overflow',
      (tester) async {
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                horizontalPlacement: MzScrollbarPlacement.outside,
                verticalPlacement: MzScrollbarPlacement.outside,
                thumbVisibility: true,
                gutterExtent: 14,
                gutterSpacing: 6,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final surface = tester.getRect(_surface);
        final strip = tester.getRect(_strip);
        final hBar = tester.getRect(
          find.descendant(
            of: _strip,
            matching: find.byWidgetPredicate((w) => w is RawScrollbar),
          ),
        );
        final vBox = _verticalPainters(tester).single.$1;
        final vRect = vBox.localToGlobal(Offset.zero) & vBox.size;

        expect(surface.width, closeTo(400 - 14 - 6, 0.5));
        expect(surface.height, closeTo(300 - 14 - 6, 0.5));
        expect(strip.width, closeTo(surface.width, 0.5));
        expect(hBar.top, closeTo(surface.bottom + 6, 0.5));
        expect(hBar.height, closeTo(14, 0.5));
        expect(vRect.left, closeTo(surface.right + 6, 0.5));
        expect(vRect.width, closeTo(14, 0.5));
        expect(vRect.height, closeTo(surface.height, 0.5));

        // RTL: vertical spacing sits between surface.left and vRect.right.
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                horizontalPlacement: MzScrollbarPlacement.outside,
                verticalPlacement: MzScrollbarPlacement.outside,
                thumbVisibility: true,
                gutterExtent: 14,
                gutterSpacing: 6,
              ),
            ),
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pumpAndSettle();
        final rtlSurface = tester.getRect(_surface);
        final rtlVBox = _verticalPainters(tester).single.$1;
        final rtlVRect = rtlVBox.localToGlobal(Offset.zero) & rtlVBox.size;
        expect(rtlVRect.right, closeTo(rtlSurface.left - 6, 0.5));

        // No overflow on either axis: both gutters and their spacing collapse.
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                horizontalPlacement: MzScrollbarPlacement.outside,
                verticalPlacement: MzScrollbarPlacement.outside,
                thumbVisibility: true,
                gutterExtent: 14,
                gutterSpacing: 6,
              ),
              columns: _columns(bodyCount: 1),
              rowCount: 2,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final collapsedSurface = tester.getRect(_surface);
        expect(collapsedSurface.width, closeTo(400, 0.5));
        expect(collapsedSurface.height, closeTo(300, 0.5));
      },
      variant: _desktop,
    );

    testWidgets('gutterSpacing is ignored for overlay and inside placements', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _table(
            const MzTableScrollbars(
              horizontalPlacement: MzScrollbarPlacement.inside,
              verticalPlacement: MzScrollbarPlacement.inside,
              thumbVisibility: true,
              gutterExtent: 14,
              gutterSpacing: 10,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final surface = tester.getRect(_surface);
      final strip = tester.getRect(_strip);
      expect(surface.width, closeTo(400, 0.5));
      expect(surface.height, closeTo(300, 0.5));
      expect(strip.height, closeTo(14, 0.5));
    }, variant: _desktop);

    testWidgets(
      'gutterDecoration paints on outside and inside gutters, overrides '
      'gutterColor, and is ignored in overlay mode',
      (tester) async {
        const pill = BoxDecoration(
          color: Color(0xFF112233),
          borderRadius: BorderRadius.all(Radius.circular(7)),
        );
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                horizontalPlacement: MzScrollbarPlacement.outside,
                verticalPlacement: MzScrollbarPlacement.outside,
                thumbVisibility: true,
                gutterExtent: 14,
                gutterSpacing: 4,
                gutterColor: Color(0xFFFF0000),
                gutterDecoration: pill,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final decorated = tester
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .where((w) => w.decoration == pill)
            .toList();
        expect(decorated, hasLength(2));
        expect(_strip, paints..rrect(color: const Color(0xFF112233)));

        // Inside placement also applies gutterDecoration.
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                horizontalPlacement: MzScrollbarPlacement.inside,
                verticalPlacement: MzScrollbarPlacement.inside,
                thumbVisibility: true,
                gutterExtent: 14,
                gutterDecoration: pill,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final insideDecorated = tester
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .where((w) => w.decoration == pill)
            .toList();
        expect(insideDecorated, hasLength(2));

        // Overlay ignores gutterDecoration.
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                thumbVisibility: true,
                gutterDecoration: pill,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final overlayDecorated = tester
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .where((w) => w.decoration == pill)
            .toList();
        expect(overlayDecorated, isEmpty);
      },
      variant: _desktop,
    );

    testWidgets(
      'Chrome P1 #4: overlay horizontal scrollbar never collides with header '
      'on tight viewports (1440x360, 1440x80, 200x300, 0x0)',
      (tester) async {
        for (final size in const [
          Size(1440, 360),
          Size(1440, 80),
          Size(200, 300),
          Size.zero,
        ]) {
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(size: size),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: MzTableTheme(
                  data: const MzTableThemeData(
                    scrollbars: MzTableScrollbars(thumbVisibility: true),
                  ),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: size.width,
                      height: size.height,
                      child: MzTable.builder(
                        rowCount: 20,
                        rowKey: (i) => i,
                        footer: MzTableFooter(
                          cellBuilder: (_, col) => Text(col.id.toString()),
                        ),
                        pinning: const MzTablePinning(
                          leadingRowCount: 4,
                          trailingRowCount: 2,
                        ),
                        columns: [
                          for (var i = 0; i < 12; i++)
                            MzColumn(
                              id: 'c$i',
                              title: 'Col $i',
                              width: const MzColumnWidth.fixed(200),
                              text: (r) => 'v$r-$i',
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final strips = find.byType(MzTableScrollbarStrip);
          if (strips.evaluate().isNotEmpty && size.height > 0) {
            final stripRect = tester.getRect(strips.first);
            final headerFinder = find.byWidgetPredicate(
              (w) => w is RawMzTableRow && w.role == MzTableRowRole.header,
            );
            if (headerFinder.evaluate().isNotEmpty && stripRect.height > 0) {
              final headerRect = tester.getRect(headerFinder.first);
              expect(
                stripRect.top,
                greaterThanOrEqualTo(headerRect.bottom - 0.5),
                reason:
                    'Overlay horizontal scrollbar ($stripRect) collided with '
                    'header ($headerRect) at viewport $size',
              );
            }
          }
        }
      },
      variant: _desktop,
    );
  });

  group('horizontal scrollbar track click', () {
    for (final placement in MzScrollbarPlacement.values) {
      testWidgets(
        'clicking body horizontal track pages forward and backward cleanly '
        'in ${placement.name} placement',
        (tester) async {
          final horizontal = ScrollController();
          addTearDown(horizontal.dispose);
          await tester.pumpWidget(
            _host(
              MzMaterialTableTheme(
                child: _table(
                  MzTableScrollbars(
                    horizontalPlacement: placement,
                    thumbVisibility: true,
                    trackVisibility: true,
                  ),
                  horizontal: horizontal,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final strip = tester.getRect(_strip);
          expect(horizontal.offset, 0);

          // Body track spans x = [60, 340] (between 60px leading and trailing
          // pins). At offset 0, the thumb is near x = 60, so clicking near
          // x = 320 hits the track to the right of the thumb -> pages forward.
          await tester.tapAt(
            Offset(320, strip.center.dy),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final pagedForward = horizontal.offset;
          expect(pagedForward, greaterThan(0));

          // Jump to end so thumb is near x = 340, then click near x = 80
          // (left of thumb) -> pages backward cleanly.
          horizontal.jumpTo(horizontal.position.maxScrollExtent);
          await tester.pumpAndSettle();
          final atEnd = horizontal.offset;
          await tester.tapAt(
            Offset(80, strip.center.dy),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(horizontal.offset, lessThan(atEnd));
        },
        variant: _desktop,
      );

      testWidgets(
        'clicking leading and trailing scroll-area horizontal tracks pages '
        'forward and backward cleanly in ${placement.name} placement',
        (tester) async {
          final body = ScrollController();
          final leading = ScrollController();
          final trailing = ScrollController();
          addTearDown(() {
            body.dispose();
            leading.dispose();
            trailing.dispose();
          });
          final cols = <MzColumnNode>[
            for (var i = 0; i < 4; i++)
              MzColumn(
                id: 'la$i',
                title: 'LA$i',
                width: const MzColumnWidth.fixed(90),
                pin: MzColumnPin.leadingScrollArea,
                text: (r) => 'la$i-$r',
              ),
            for (var i = 0; i < 6; i++)
              MzColumn(
                id: 'b$i',
                title: 'B$i',
                width: const MzColumnWidth.fixed(100),
                text: (r) => 'b$i-$r',
              ),
            for (var i = 0; i < 4; i++)
              MzColumn(
                id: 'ta$i',
                title: 'TA$i',
                width: const MzColumnWidth.fixed(90),
                pin: MzColumnPin.trailingScrollArea,
                text: (r) => 'ta$i-$r',
              ),
          ];
          await tester.pumpWidget(
            _host(
              MzTableTheme.merge(
                data: MzTableThemeData(
                  dataRowHeight: 40,
                  color: Colors.white,
                  scrollbars: MzTableScrollbars(
                    horizontalPlacement: placement,
                    thumbVisibility: true,
                    trackVisibility: true,
                  ),
                ),
                child: MzTable.builder(
                  rowCount: 20,
                  rowKey: (i) => i,
                  columns: cols,
                  pinning: const MzTablePinning(
                    leadingExtent: MzPinExtent.pixels(120),
                    trailingExtent: MzPinExtent.pixels(120),
                  ),
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: body,
                  ),
                  leadingAreaDetails: ScrollableDetails.horizontal(
                    controller: leading,
                  ),
                  trailingAreaDetails: ScrollableDetails.horizontal(
                    controller: trailing,
                  ),
                ),
              ),
              width: 500,
            ),
          );
          await tester.pumpAndSettle();
          final strip = tester.getRect(_strip);

          // Leading scroll area occupies x = [0, 120].
          await tester.tapAt(
            Offset(110, strip.center.dy),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(leading.offset, greaterThan(0));
          expect(body.offset, 0);

          leading.jumpTo(leading.position.maxScrollExtent);
          await tester.pumpAndSettle();
          final leadEnd = leading.offset;
          await tester.tapAt(
            Offset(10, strip.center.dy),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(leading.offset, lessThan(leadEnd));

          // Trailing scroll area occupies x = [380, 500].
          await tester.tapAt(
            Offset(490, strip.center.dy),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(trailing.offset, greaterThan(0));
          expect(body.offset, 0);

          trailing.jumpTo(trailing.position.maxScrollExtent);
          await tester.pumpAndSettle();
          final trailEnd = trailing.offset;
          await tester.tapAt(
            Offset(390, strip.center.dy),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(trailing.offset, lessThan(trailEnd));
        },
        variant: _desktop,
      );
    }

    testWidgets(
      'RTL horizontal track click pages forward on left and backward on right',
      (tester) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                thumbVisibility: true,
                trackVisibility: true,
              ),
              horizontal: horizontal,
            ),
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pumpAndSettle();
        final strip = tester.getRect(_strip);
        expect(horizontal.offset, 0);

        // In RTL, offset 0 puts the thumb at the right end of the body track
        // (near x = 340); clicking left (x = 80) pages forward.
        await tester.tapAt(
          Offset(80, strip.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(horizontal.offset, greaterThan(0));

        // At maxScrollExtent, thumb is at the left end (near x = 60); clicking
        // right (x = 320) pages backward.
        horizontal.jumpTo(horizontal.position.maxScrollExtent);
        await tester.pumpAndSettle();
        final atEnd = horizontal.offset;
        await tester.tapAt(
          Offset(320, strip.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(horizontal.offset, lessThan(atEnd));
      },
      variant: _desktop,
    );
  });

  group('vInsideBody overlap and pointer bleed', () {
    testWidgets('vInsideBody stops cleanly above inline horizontal strip when '
        'horizontalPlacement is inside', (tester) async {
      final footer = MzTableFooter(
        height: 36,
        cellBuilder: (_, _) => const Text('Total'),
      );
      await tester.pumpWidget(
        _host(
          _table(
            const MzTableScrollbars(
              horizontalPlacement: MzScrollbarPlacement.inside,
              verticalPlacement: MzScrollbarPlacement.inside,
              verticalSpan: MzScrollbarSpan.body,
              thumbVisibility: true,
              gutterExtent: 16,
              gutterColor: Color(0xFFDDDDDD),
            ),
            footer: footer,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final stripRect = tester.getRect(_strip);
      final vBox = _verticalPainters(tester).single.$1;
      final vRect = vBox.localToGlobal(Offset.zero) & vBox.size;
      expect(vRect.top, closeTo(40, 0.5));
      expect(vRect.bottom, closeTo(stripRect.top, 0.5));
      expect(vRect.bottom, lessThanOrEqualTo(stripRect.top + 0.5));

      // Without footer: still stops cleanly above the inline horizontal strip.
      await tester.pumpWidget(
        _host(
          _table(
            const MzTableScrollbars(
              horizontalPlacement: MzScrollbarPlacement.inside,
              verticalPlacement: MzScrollbarPlacement.inside,
              verticalSpan: MzScrollbarSpan.body,
              thumbVisibility: true,
              gutterExtent: 16,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final stripNoFooter = tester.getRect(_strip);
      final vBoxNoFooter = _verticalPainters(tester).single.$1;
      final vRectNoFooter =
          vBoxNoFooter.localToGlobal(Offset.zero) & vBoxNoFooter.size;
      expect(vRectNoFooter.bottom, closeTo(stripNoFooter.top, 0.5));
    }, variant: _desktop);

    testWidgets(
      'vInsideBody does not paint an opaque bar over header or footer when '
      'verticalClearsPinnedRows is false',
      (tester) async {
        final footer = MzTableFooter(
          height: 36,
          cellBuilder: (_, _) => const Text('Total'),
        );
        await tester.pumpWidget(
          _host(
            _table(
              const MzTableScrollbars(
                verticalPlacement: MzScrollbarPlacement.inside,
                verticalSpan: MzScrollbarSpan.body,
                verticalClearsPinnedRows: false,
                thumbVisibility: true,
                gutterExtent: 14,
                gutterColor: Color(0xFFDDDDDD),
              ),
              footer: footer,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final headerRect = tester.getRect(
          find.byWidgetPredicate(
            (w) => w is RawMzTableRow && w.role == MzTableRowRole.header,
          ),
        );
        final footerRect = tester.getRect(
          find.byWidgetPredicate(
            (w) => w is RawMzTableRow && w.role == MzTableRowRole.footer,
          ),
        );
        final vBox = _verticalPainters(tester).single.$1;
        final vRect = vBox.localToGlobal(Offset.zero) & vBox.size;
        expect(vRect.top, greaterThanOrEqualTo(headerRect.bottom - 0.5));
        expect(vRect.bottom, lessThanOrEqualTo(footerRect.top + 0.5));
      },
      variant: _desktop,
    );

    testWidgets(
      'opaque vInsideBody gutter absorbs pointer hits so hidden cells '
      'underneath cannot be clicked',
      (tester) async {
        final tapped = <Object>[];
        final vertical = ScrollController();
        addTearDown(vertical.dispose);
        await tester.pumpWidget(
          _host(
            MzTableTheme.merge(
              data: const MzTableThemeData(
                dataRowHeight: 40,
                color: Colors.white,
                scrollbars: MzTableScrollbars(
                  verticalPlacement: MzScrollbarPlacement.inside,
                  verticalSpan: MzScrollbarSpan.body,
                  thumbVisibility: true,
                  gutterExtent: 14,
                  gutterColor: Color(0xFFDDDDDD),
                ),
              ),
              child: MzTable.builder(
                rowCount: 40,
                rowKey: (i) => i,
                header: const MzTableHeader(height: 40),
                verticalDetails: ScrollableDetails.vertical(
                  controller: vertical,
                ),
                gestures: MzTableGestures(
                  onCellTap: (details) {
                    tapped.add(details.column!);
                    return .forwarded;
                  },
                ),
                columns: _columns(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final (vBox, vPainter) = _verticalPainters(tester).single;
        final vRect = vBox.localToGlobal(Offset.zero) & vBox.size;
        expect(vRect.width, closeTo(14, 0.5));
        expect(vRect.right, closeTo(400 - 60, 0.5));

        // Tap inside the opaque vInsideBody gutter (avoiding the thumb at top
        // so we hit the lower part of the gutter over a hidden body cell).
        await tester.tapAt(
          Offset(vRect.center.dx, vRect.bottom - 20),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(tapped, isEmpty);

        // Tapping a visible body cell to the left of the gutter still works.
        await tester.tapAt(
          Offset(vRect.left - 30, vRect.top + 20),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(tapped, hasLength(1));

        // Tapping the trailing pinned cell to the right of the gutter works.
        await tester.tapAt(
          Offset(vRect.right + 20, vRect.top + 20),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(tapped, hasLength(2));
        expect(tapped.last, 'trail');

        // Vertical thumb inside the opaque gutter remains draggable.
        final thumbPoint = _verticalThumbCenter(vBox, vPainter);
        final gesture = await tester.startGesture(
          thumbPoint,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        await gesture.moveBy(const Offset(0, 50));
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pump();
        expect(vertical.offset, greaterThan(0));
      },
      variant: _desktop,
    );
  });
}
