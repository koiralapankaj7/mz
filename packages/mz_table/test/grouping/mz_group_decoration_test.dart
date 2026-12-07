// MzGroupDecoration as a value: MzTable.groupDecoration resolves one per
// group on every build, and the table repaints a group only when its
// resolved decoration differs, so each factory must give equal values for
// equal arguments. Also the gutter band's own painting, both directions.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSliver;
import 'package:mz_table/mz_table.dart';

import '../support/value_semantics.dart';

const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);

void main() {
  test('the factories give equal values for equal arguments', () {
    expectValueSemantics(
      MzGroupDecoration.rail(color: _red),
      MzGroupDecoration.rail(color: _red),
      changed: {
        'color': MzGroupDecoration.rail(color: _blue),
        'width': MzGroupDecoration.rail(color: _red, width: 4),
        'indent': MzGroupDecoration.rail(color: _red, indent: 8),
        'includeGroupRow': MzGroupDecoration.rail(
          color: _red,
          includeGroupRow: false,
        ),
        'rowInset': MzGroupDecoration.rail(
          color: _red,
          rowInset: const EdgeInsets.all(2),
        ),
        'followsDrag': MzGroupDecoration.rail(color: _red, followsDrag: false),
        'followsPin': MzGroupDecoration.rail(color: _red, followsPin: true),
        'borderOnTop': MzGroupDecoration.rail(color: _red, borderOnTop: false),
      },
    );
    expectValueSemantics(
      MzGroupDecoration.card(color: _red),
      MzGroupDecoration.card(color: _red),
      changed: {
        'color': MzGroupDecoration.card(color: _blue),
        'side': MzGroupDecoration.card(color: _red, side: const BorderSide()),
        'insetRows': MzGroupDecoration.card(color: _red, insetRows: false),
        'clipRows': MzGroupDecoration.card(color: _red, clipRows: false),
        'followsPin': MzGroupDecoration.card(color: _red, followsPin: true),
        'lineUnderGroupRow': MzGroupDecoration.card(
          color: _red,
          lineUnderGroupRow: false,
        ),
      },
    );
    expectValueSemantics(
      MzGroupDecoration.gutter(color: _red),
      MzGroupDecoration.gutter(color: _red),
      changed: {
        'color': MzGroupDecoration.gutter(color: _blue),
        'width': MzGroupDecoration.gutter(color: _red, width: 41),
        'side': MzGroupDecoration.gutter(color: _red, side: const BorderSide()),
        'followsPin': MzGroupDecoration.gutter(color: _red, followsPin: true),
        'rail': MzGroupDecoration.rail(color: _red),
      },
    );
    expect(
      MzGroupDecoration.card(color: _red, followsPin: true).section!.followsPin,
      isTrue,
    );
  });

  test('a card insets and clips its rows unless asked not to', () {
    final card = MzGroupDecoration.card(color: _red);
    expect(card.rowInset, card.margin);
    expect(card.rowRadius, const BorderRadius.all(Radius.circular(8)));
    expect(card.includeGroupRow, isFalse);
    final open = MzGroupDecoration.card(color: _red, clipRows: false);
    expect(open.rowInset, card.margin);
    expect(open.rowRadius, isNull);
    final flat = MzGroupDecoration.card(color: _red, insetRows: false);
    expect(flat.rowInset, isNull);
    expect(flat.rowRadius, isNull);
  });

  test('a gutter insets its rows past the band', () {
    final gutter = MzGroupDecoration.gutter(color: _red, width: 30, indent: 4);
    expect(gutter.rowInset, const EdgeInsetsDirectional.only(start: 34));
    expect(gutter.margin, const EdgeInsetsDirectional.only(start: 4));
    expect(
      MzGroupDecoration.gutter(color: _red, insetRows: false).rowInset,
      isNull,
    );
  });

  group('the gutter band', () {
    void Function(Canvas) paint(
      MzGroupDecoration group,
      TextDirection direction, {
      Size? size = const Size(200, 60),
    }) {
      final painter = group.decoration!.createBoxPainter();
      return (canvas) => painter.paint(
        canvas,
        const Offset(10, 20),
        ImageConfiguration(size: size, textDirection: direction),
      );
    }

    final lined = MzGroupDecoration.gutter(
      color: _red,
      width: 30,
      side: const BorderSide(color: _blue, width: 2),
    );

    test('runs along the start edge with its line on the inner side', () {
      expect(
        paint(lined, TextDirection.ltr),
        paints
          ..rect(rect: const Rect.fromLTWH(10, 20, 30, 60), color: _red)
          ..rect(rect: const Rect.fromLTWH(38, 20, 2, 60), color: _blue),
      );
      expect(
        paint(lined, TextDirection.rtl),
        paints
          ..rect(rect: const Rect.fromLTWH(180, 20, 30, 60), color: _red)
          ..rect(rect: const Rect.fromLTWH(180, 20, 2, 60), color: _blue),
      );
    });

    test('is no wider than the rect, and paints no line without one', () {
      final wide = paint(
        MzGroupDecoration.gutter(color: _red, width: 300),
        TextDirection.ltr,
      );
      expect(
        wide,
        paints..rect(rect: const Rect.fromLTWH(10, 20, 200, 60), color: _red),
      );
      expect(wide, paintsExactlyCountTimes(#drawRect, 1));
      expect(paint(lined, TextDirection.ltr, size: null), paintsNothing);
    });

    test('handles zero, NaN, and oversized border widths cleanly', () {
      expect(
        paint(
          MzGroupDecoration.gutter(color: _red, width: 0),
          TextDirection.ltr,
        ),
        paintsNothing,
      );
      expect(
        paint(
          MzGroupDecoration.gutter(color: _red, width: double.nan),
          TextDirection.ltr,
        ),
        paintsNothing,
      );
      expect(
        paint(
          MzGroupDecoration.gutter(
            color: _red,
            width: 10,
            side: const BorderSide(color: _blue, width: 50),
          ),
          TextDirection.ltr,
        ),
        paints
          ..rect(rect: const Rect.fromLTWH(10, 20, 10, 60), color: _red)
          ..rect(rect: const Rect.fromLTWH(10, 20, 10, 60), color: _blue),
      );
    });
  });

  test('describes what differs from the defaults', () {
    final text = MzGroupDecoration.card(
      color: _red,
      followsDrag: false,
      lineUnderGroupRow: false,
      borderOnTop: false,
    ).toDiagnosticsNode().toStringDeep();
    for (final part in [
      'decoration',
      'margin',
      'group row outside',
      'rowInset',
      'stays',
      'rowRadius',
      'no line under group row',
      'border under rows',
    ]) {
      expect(text, contains(part));
    }
    expect(
      const MzGroupDecoration().toDiagnosticsNode().toStringDeep(),
      isNot(contains('margin')),
    );
  });

  group('openBottom clipped followsPin card', () {
    test('sectionFor(openBottom: true) squares bottom corners and extends '
        'bottom border past clip edge in LTR and RTL', () {
      final card = MzGroupDecoration.card(
        color: _red,
        side: const BorderSide(color: _blue, width: 2),
        borderRadius: const BorderRadiusDirectional.horizontal(
          start: Radius.circular(16),
        ),
        margin: const EdgeInsetsDirectional.only(start: 48),
        followsPin: true,
      );
      final ltr = card.sectionFor(openBottom: true)!;
      final ltrBox = ltr.decoration as BoxDecoration;
      expect(
        ltrBox.borderRadius,
        const BorderRadius.only(topLeft: Radius.circular(16)),
      );
      expect(ltr.margin, const EdgeInsets.fromLTRB(48, 0, 0, -2));

      final rtl = card.sectionFor(
        openBottom: true,
        direction: TextDirection.rtl,
      )!;
      final rtlBox = rtl.decoration as BoxDecoration;
      expect(
        rtlBox.borderRadius,
        const BorderRadius.only(topRight: Radius.circular(16)),
      );
      expect(rtl.margin, const EdgeInsets.fromLTRB(0, 0, 48, -2));
    });

    testWidgets('continuing followsPin card leaves bottom corners square above '
        'table footer and restores bottom curve at the true end of the group', (
      tester,
    ) async {
      final vertical = ScrollController();
      addTearDown(vertical.dispose);
      const count = 20;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 260,
              child: MzTable(
                verticalDetails: ScrollableDetails.vertical(
                  controller: vertical,
                ),
                itemExtent: 48,
                delegate: MzTableBuilderDelegate(
                  rowCount: count + 1,
                  rowKindAt: (i) => i == 0
                      ? const MzTableRowKind.group(level: 0)
                      : MzTableRowKind.row,
                  groupRowOf: (i) => i == 0 ? null : 0,
                  groupAt: (i) => i == 0
                      ? const MzTableGroup(
                          key: 'approved',
                          columnId: 'status',
                          value: 'Approved',
                          depth: 0,
                          count: count,
                          collapsed: false,
                        )
                      : null,
                ),
                columns: [
                  MzColumn(
                    id: 'id',
                    title: 'ID',
                    width: const MzColumnWidth.fixed(180),
                    pin: MzColumnPin.leading,
                    text: (i) => 'EX$i',
                  ),
                  MzColumn(
                    id: 'status',
                    title: 'Status',
                    width: const MzColumnWidth.fixed(220),
                    text: (_) => 'Approved',
                  ),
                ],
                grouping: MzTableGrouping(
                  decoration: (_) => MzGroupDecoration.card(
                    color: const Color(0xffffffff),
                    side: const BorderSide(color: _blue),
                    borderRadius: const BorderRadiusDirectional.horizontal(
                      start: Radius.circular(16),
                    ),
                    margin: const EdgeInsetsDirectional.only(start: 48),
                    followsPin: true,
                  ),
                ),
                footer: MzTableFooter(
                  height: 48,
                  cellBuilder: (_, _) => const Text('20 Records'),
                ),
              ),
            ),
          ),
        ),
      );

      final sliver = tester
          .renderObjectList<RenderObject>(find.byType(MzSliver))
          .single;
      bool paintsCardRRect(
        bool Function(RRect r) check,
        Symbol method,
        List<dynamic> args,
      ) =>
          (method == #drawRRect || method == #drawDRRect) &&
          args.isNotEmpty &&
          args[0] is RRect &&
          check(args[0] as RRect);

      // At scroll=0 the group continues past the footer: painted RRect keeps
      // top-left 16px curve and squares bottom-left (0px), so no false bottom
      // curve closes mid-group above the footer.
      expect(
        sliver,
        paints..something(
          (m, a) => paintsCardRRect(
            (r) =>
                r.tlRadius == const Radius.circular(16) &&
                r.blRadius == Radius.zero,
            m,
            a,
          ),
        ),
      );
      expect(
        sliver,
        isNot(
          paints..something(
            (m, a) => paintsCardRRect(
              (r) => r.blRadius == const Radius.circular(16),
              m,
              a,
            ),
          ),
        ),
      );

      // Scroll to the bottom so the group's last row is fully above the footer:
      // the card restores its bottom-left 16px curve.
      vertical.jumpTo(vertical.position.maxScrollExtent);
      await tester.pump();
      expect(
        sliver,
        paints..something(
          (m, a) => paintsCardRRect(
            (r) =>
                r.tlRadius == const Radius.circular(16) &&
                r.blRadius == const Radius.circular(16),
            m,
            a,
          ),
        ),
      );
    });

    testWidgets(
      'pinned group footer closes card bottom corners instead of openBottom',
      (tester) async {
        final delegate = MzTableBuilderDelegate(
          rowCount: 14,
          rowKey: (i) => i,
          rowKindAt: (i) => switch (i) {
            0 => const MzTableRowKind.group(level: 0),
            13 => const MzTableRowKind.groupFooter(level: 0),
            _ => MzTableRowKind.row,
          },
          groupAt: (i) => i == 0 || i == 13
              ? const MzTableGroup(
                  key: 'g0',
                  columnId: 'name',
                  value: 'Alpha',
                  depth: 0,
                  collapsed: false,
                  count: 12,
                )
              : null,
          groupRowOf: (i) => i == 0 ? null : 0,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 220,
                child: MzTable(
                  delegate: delegate,
                  itemExtent: 36,
                  columns: [
                    MzColumn(
                      id: 'name',
                      title: 'Name',
                      width: const MzColumnWidth.fixed(360),
                      text: (i) => 'row $i',
                    ),
                  ],
                  grouping: MzTableGrouping(
                    pinFooters: true,
                    decoration: (_) => MzGroupDecoration.card(
                      color: const Color(0xffffffff),
                      side: const BorderSide(color: _blue),
                      borderRadius: BorderRadius.circular(12),
                      followsPin: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(MzSliver), findsOneWidget);
      },
    );
  });
}
