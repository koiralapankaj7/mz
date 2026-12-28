// ignore_for_file: invalid_use_of_internal_member, tests sliver layout count

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSliver;
import 'package:mz_slivers/src/render/render_mz_sliver.dart'
    show RenderMzSliver;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/grouped_rows.dart';
import '../support/table_harness.dart';

void main() {
  group('mz group rows', () {
    group('row inset', () {
      testWidgets('insets the rows of a card, not its group row', (
        tester,
      ) async {
        await pumpGrouped(
          tester,
          _table(
            (group) => group.key == 'East'
                ? MzGroupDecoration.card(color: _blue)
                : null,
          ),
        );
        const card = EdgeInsets.symmetric(horizontal: 8);
        expect(_row(tester, 1).decorationInset, card);
        expect(_row(tester, 2).decorationInset, card);
        expect(groupRowRender(tester, 'East').decorationInset, isNull);
        expect(_row(tester, 4).decorationInset, isNull);
        expect(groupRowRender(tester, 'West').decorationInset, isNull);
      });

      testWidgets('covers the group row with includeGroupRow; only the start '
          'and end apply', (tester) async {
        await pumpGrouped(
          tester,
          _table(
            (_) => const MzGroupDecoration(
              rowInset: EdgeInsets.fromLTRB(4, 9, 6, 9),
            ),
          ),
        );
        const inset = EdgeInsets.only(left: 4, right: 6);
        expect(groupRowRender(tester, 'East').decorationInset, inset);
        expect(_row(tester, 1).decorationInset, inset);
      });

      testWidgets('nested groups inherit or replace it, in right to left', (
        tester,
      ) async {
        await pumpGrouped(
          tester,
          _table(
            entries: [
              tableGroup('East', count: 2),
              tableGroup('Q1', depth: 1),
              'a',
              tableGroup('Q2', depth: 1),
              'b',
            ],
            (group) => switch (group.key) {
              'East' => const MzGroupDecoration(
                rowInset: EdgeInsetsDirectional.only(start: 12),
              ),
              'Q2' => const MzGroupDecoration(
                rowInset: EdgeInsetsDirectional.only(start: 24, end: 4),
              ),
              _ => null,
            },
          ),
          direction: TextDirection.rtl,
        );
        // Right to left: start is the right.
        const outer = EdgeInsets.only(right: 12);
        expect(groupRowRender(tester, 'Q1').decorationInset, outer);
        expect(_row(tester, 2).decorationInset, outer);
        // Q2's own inset covers its group row (includeGroupRow).
        const inner = EdgeInsets.only(left: 4, right: 24);
        expect(groupRowRender(tester, 'Q2').decorationInset, inner);
        expect(_row(tester, 4).decorationInset, inner);
      });

      testWidgets('keeps the row paint inside the card', (tester) async {
        await pumpGrouped(
          tester,
          _table(
            (_) => MzGroupDecoration.card(clipRows: false),
            style: MzTableStyle(
              row: (_) => const MzRowStyle(
                decoration: WidgetStatePropertyAll(
                  MzRowDecoration(color: _red),
                ),
              ),
            ),
          ),
        );
        expect(
          _row(tester, 1),
          paints..rect(rect: const Rect.fromLTRB(8, 0, 392, 40), color: _red),
        );
      });

      testWidgets('pads custom rows and detail panels', (tester) async {
        await pumpGrouped(
          tester,
          _table(
            entries: [
              tableGroup('East', count: 2),
              'e1',
              const Custom('banner'),
            ],
            (_) => MzGroupDecoration.card(),
            details: MzRowDetails(
              expanded: const {'e1'},
              onExpansionChanged: (_) {},
              builder: (_, _) =>
                  const SizedBox(height: 20, child: Text('more')),
            ),
          ),
        );
        expect(tester.getTopLeft(find.text('banner')).dx, 8);
        expect(tester.getTopLeft(find.text('more')).dx, 8);
      });

      testWidgets(
        'keeps MzTableRow.cells custom rows aligned with table columns '
        'inside a card',
        (tester) async {
          final entries = <Object?>[
            tableGroup('East', count: 2),
            const Custom('sub'),
            'e1',
          ];
          final delegate = _CellsCustomRows(entries);
          await pumpGrouped(
            tester,
            MzTable(
              delegate: delegate,
              columns: _columns,
              grouping: MzTableGrouping(
                pinned: false,
                decoration: (_) => MzGroupDecoration.card(
                  margin: const EdgeInsetsDirectional.only(start: 48, end: 8),
                ),
              ),
            ),
          );
          final subRow = renderRow(
            tester,
            find.ancestor(
              of: find.text('sub-col0'),
              matching: find.byType(MzTableRow),
            ),
          );
          // Columns stay at table x-coordinates (not shifted by 48px), while
          // the row carries the card's inset and top corner radius.
          expect(subRow.localToGlobal(Offset.zero).dx, 0);
          expect(
            subRow.decorationInset,
            const EdgeInsets.only(left: 48, right: 8),
          );
          expect(
            subRow.decorationRadius,
            const BorderRadius.only(
              topLeft: Radius.circular(8),
              topRight: Radius.circular(8),
            ),
          );
          expect(
            tester.getTopLeft(find.text('sub-col1')).dx,
            moreOrLessEquals(120, epsilon: 16),
          );
        },
      );

      testWidgets(
        'default group row label aligns at start even when column 0 is numeric',
        (tester) async {
          final columns = <MzColumnNode>[
            MzColumn(
              id: 'num',
              title: '#',
              numeric: true,
              width: const MzColumnWidth.fixed(200),
              text: (i) => '$i',
            ),
            MzColumn(
              id: 'name',
              title: 'Name',
              width: const MzColumnWidth.fixed(160),
              text: (i) => 'row $i',
            ),
          ];
          await pumpGrouped(
            tester,
            MzTable(
              delegate: GroupedRows([
                tableGroup('East'),
                'e1',
              ], keyOf: (e) => e),
              columns: columns,
              grouping: const MzTableGrouping(pinned: false),
            ),
          );
          final groupRender = groupRowRender(tester, 'East');
          // Painted group text starts near the toggle on the left, not
          // right-aligned to the end of the 200px numeric column.
          final offsets = <double>[];
          expect(
            groupRender,
            paints..everything((method, args) {
              if (method == #drawParagraph) {
                offsets.add((args[1] as Offset).dx);
              }
              return true;
            }),
          );
          expect(offsets, isNotEmpty);
          expect(offsets.first, inInclusiveRange(20, 60));
        },
      );
    });

    group('card corners', () {
      const r = Radius.circular(8);

      testWidgets('round the first and last rows of each card', (tester) async {
        await pumpGrouped(tester, _table((_) => MzGroupDecoration.card()));
        expect(
          _row(tester, 1).decorationRadius,
          const BorderRadius.only(topLeft: r, topRight: r),
        );
        expect(
          _row(tester, 2).decorationRadius,
          const BorderRadius.only(bottomLeft: r, bottomRight: r),
        );
        expect(_row(tester, 4).decorationRadius, const BorderRadius.all(r));
        expect(groupRowRender(tester, 'East').decorationRadius, isNull);
      });

      testWidgets('clip the row paint to the corners', (tester) async {
        await pumpGrouped(
          tester,
          _table(
            (_) => MzGroupDecoration.card(),
            style: MzTableStyle(
              row: (_) => const MzRowStyle(
                decoration: WidgetStatePropertyAll(
                  MzRowDecoration(color: _red),
                ),
              ),
            ),
          ),
        );
        expect(
          _row(tester, 1),
          paints
            ..clipRRect(
              rrect: RRect.fromRectAndCorners(
                const Rect.fromLTRB(8, 0, 392, 40),
                topLeft: r,
                topRight: r,
              ),
            )
            ..rect(rect: const Rect.fromLTRB(8, 0, 392, 40), color: _red),
        );
      });

      testWidgets('stay square when off or not a card', (tester) async {
        await pumpGrouped(
          tester,
          _table((_) => MzGroupDecoration.card(clipRows: false)),
        );
        expect(_row(tester, 1).decorationRadius, isNull);
        await pumpGrouped(
          tester,
          _table((_) => const MzGroupDecoration(decoration: BoxDecoration())),
        );
        expect(_row(tester, 1).decorationRadius, isNull);
        expect(_row(tester, 1), isNot(paints..clipRRect()));
      });

      testWidgets(
        'clips the last row bottom line inside rounded card corners',
        (tester) async {
          const cardRadius = BorderRadius.all(Radius.circular(16));
          await pumpGrouped(
            tester,
            _table(
              (_) => MzGroupDecoration.card(
                color: const Color(0xffffffff),
                borderRadius: cardRadius,
              ),
            ),
            theme: _lined(),
          );
          // Row 2 is the last row of East: its bottom row line must be painted
          // inside a clipRRect matching its bottom rounded corners.
          expect(
            _row(tester, 2),
            paints
              ..clipRRect(
                rrect: RRect.fromRectAndCorners(
                  const Rect.fromLTRB(8, 0, 392, 40),
                  bottomLeft: const Radius.circular(16),
                  bottomRight: const Radius.circular(16),
                ),
              )
              ..rect(rect: const Rect.fromLTRB(8, 39, 392, 40), color: _green),
          );
        },
      );
    });

    group('lineUnderGroupRow', () {
      testWidgets('keeps the group row line by default, inside the inset', (
        tester,
      ) async {
        await pumpGrouped(
          tester,
          _table((_) => MzGroupDecoration.card()),
          theme: _lined(),
        );
        expect(groupRowRender(tester, 'East').lines, isNull);
        expect(_row(tester, 1).lines, isNull);
        expect(
          _row(tester, 1),
          paints
            ..rect(rect: const Rect.fromLTRB(8, 39, 392, 40), color: _green),
        );
      });

      testWidgets('drops it over rows, keeps it on empty groups', (
        tester,
      ) async {
        await pumpGrouped(
          tester,
          _table(
            entries: [..._entries, tableGroup('North', count: 0)],
            (_) => MzGroupDecoration.card(lineUnderGroupRow: false),
          ),
          theme: _lined(),
        );
        expect(groupRowRender(tester, 'East').lines, (top: null, bottom: null));
        expect(
          groupRowRender(tester, 'East'),
          isNot(paints..rect(color: _green)),
        );
        expect(groupRowRender(tester, 'West').lines?.bottom, isNull);
        // The row under it draws no line above; its own stays.
        expect(_row(tester, 1).lines, (
          top: null,
          bottom: _lined().border!.row,
        ));
        expect(groupRowRender(tester, 'North').lines, isNull);
      });

      testWidgets("with skipFirst drops the first row's top line", (
        tester,
      ) async {
        Future<void> pump({required bool lineUnder}) => pumpGrouped(
          tester,
          _table((_) => MzGroupDecoration.card(lineUnderGroupRow: lineUnder)),
          theme: _lined(skipFirst: true),
        );
        await pump(lineUnder: true);
        expect(_row(tester, 1), paints..rect(color: _green));
        await pump(lineUnder: false);
        // East's first row, under its group row: no line.
        expect(_row(tester, 1).lines, (top: null, bottom: null));
        expect(_row(tester, 1), isNot(paints..rect(color: _green)));
        // The second row, and West's group row under East's last row, keep
        // theirs.
        expect(_row(tester, 2), paints..rect(color: _green));
        expect(groupRowRender(tester, 'West'), paints..rect(color: _green));
      });
    });

    testWidgets('the group border paints over a selected row', (tester) async {
      final (fill, border) = await _paintOrder(tester, borderOnTop: true);
      expect(fill, isNonNegative);
      expect(border, greaterThan(fill));
    });

    testWidgets('borderOnTop false paints it behind the rows', (tester) async {
      final (fill, border) = await _paintOrder(tester, borderOnTop: false);
      expect(fill, isNonNegative);
      expect(border, isNonNegative);
      expect(border, lessThan(fill));
    });

    testWidgets("a group row takes the border's group lines", (tester) async {
      const group = BorderSide(color: _blue, width: 2);
      await pumpGrouped(
        tester,
        _table((_) => null),
        theme: _lined(group: group),
      );
      expect(
        groupRowRender(tester, 'East'),
        paints..rect(rect: const Rect.fromLTRB(0, 38, 400, 40), color: _blue),
      );
      expect(_row(tester, 1), isNot(paints..rect(color: _blue)));
      // With skipFirst each row draws the line above it: the row under a
      // group row draws the group's.
      await pumpGrouped(
        tester,
        _table((_) => null),
        theme: _lined(skipFirst: true, group: group),
      );
      expect(_row(tester, 1).lines, (top: group, bottom: null));
      expect(_row(tester, 2).lines, isNull);
    });
  });

  testWidgets('the label of a group row goes to another column with the pin '
      'that a narrow table releases, and back', (tester) async {
    MzColumn column(
      String id, {
      MzColumnPin pin = MzColumnPin.none,
      bool sums = false,
    }) => MzColumn(
      id: id,
      text: (_) => id,
      width: const MzColumnWidth.fixed(150),
      pin: pin,
      aggregate: sums ? MzAggregate.sum : null,
    );
    final table = MzTable(
      delegate: GroupedRows([tableGroup('East'), 'e1'], keyOf: (e) => e),
      columns: [
        column('name'),
        column('amount', sums: true),
        column('region', pin: MzColumnPin.leading),
      ],
      grouping: const MzTableGrouping(pinned: false),
      pinning: const MzTablePinning(
        budget: MzPinBudget(
          keepOutermost: false,
          minBody: MzPinExtent.pixels(300),
        ),
      ),
    );
    Future<List<Object>> labelled(double width) async {
      await pumpGrouped(tester, table, width: width);
      return [
        for (final MapEntry(:key, :value) in _groupRow(
          tester,
        ).debugCellTexts.entries)
          if (value.contains('East')) key,
      ];
    }

    expect(await labelled(460), ['region']);
    expect(await labelled(440), ['name']);
    expect(await labelled(460), ['region']);
  });

  group('app data', () {
    testWidgets('a group renamed by the app shows its new label', (
      tester,
    ) async {
      await tester.pumpWidget(const _Host());
      expect(_groupRow(tester).label, contains('Bob'));
      final host = tester.state<_HostState>(find.byType(_Host));
      // ignore: invalid_use_of_protected_member, the test calls it as the class does
      host.setState(() => host.owner = 'Robert');
      await tester.pump();
      expect(_groupRow(tester).label, contains('Robert'));
    });

    testWidgets("the group checkbox follows the app's selection", (
      tester,
    ) async {
      await tester.pumpWidget(const _Host());
      expect(_groupRow(tester).selected, false);
      final host = tester.state<_HostState>(find.byType(_Host));
      // ignore: invalid_use_of_protected_member, the test calls it as the class does
      host.setState(() => host.selected = {'k1', 'k2'});
      await tester.pump();
      expect(rowsOf(tester, role: MzTableRowRole.data).first.selected, true);
      expect(_groupRow(tester).selected, true);
    });

    testWidgets(
      'MzGroupRowSlot clears stale _foldAsked on rebuild and guards key swap; '
      'nested group borders and pinned theme.color paint cleanly',
      (tester) async {
        final entries = <Object?>[
          const MzTableGroup(
            key: 'outer',
            columnId: 'a',
            value: 'Outer',
            depth: 0,
            count: 2,
            collapsed: false,
          ),
          const MzTableGroup(
            key: 'inner',
            columnId: 'b',
            value: 'Inner',
            depth: 1,
            count: 1,
            collapsed: false,
          ),
          'r0',
          const MzTableGroup(
            key: 'outer2',
            columnId: 'a',
            value: 'Outer2',
            depth: 0,
            count: 1,
            collapsed: false,
          ),
          'r1',
        ];
        final delegate = GroupedRows(entries);
        var skipFirst = true;
        var collapsed = false;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  entries[0] = MzTableGroup(
                    key: collapsed ? 'outer-swapped' : 'outer',
                    columnId: 'a',
                    value: 'Outer',
                    depth: 0,
                    count: 2,
                    collapsed: collapsed,
                  );
                  return MzTableTheme(
                    data: MzTableThemeData(
                      color: const Color(0xFFFFFFFF),
                      border: MzTableBorder(
                        row: const BorderSide(),
                        rowTop: const BorderSide(),
                        group: const BorderSide(width: 2),
                        groupTop: const BorderSide(width: 2),
                        skipFirst: skipFirst,
                      ),
                    ),
                    child: MzTable(
                      delegate: delegate,
                      grouping: MzTableGrouping(
                        groupedColumns: const ['a', 'b'],
                        onExpansionChanged: (_) {},
                        decoration: (_) => const MzGroupDecoration(
                          lineUnderGroupRow: false,
                          rowRadius: BorderRadius.all(Radius.circular(8)),
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'a',
                          width: const MzColumnWidth.fixed(120),
                          text: (i) => '${entries[i]}',
                        ),
                        MzColumn(
                          id: 'b',
                          width: const MzColumnWidth.fixed(120),
                          text: (i) => '${entries[i]}',
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Tap group row 0 to trigger _foldAsked without toggling (app ignores),
        // then rebuild with skipFirst: false and swapped key.
        await tester.tap(
          find.byWidgetPredicate(
            (w) =>
                w is RawMzTableRow &&
                w.role == MzTableRowRole.group &&
                w.index == 0,
          ),
        );
        await tester.pump();
        // Rebuild without changing collapsed while asked is true -> hits
        // the unchanged-collapse guard (onSaid clears _foldAsked).
        rebuild(() => skipFirst = false);
        await tester.pump();
        rebuild(() => collapsed = true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'nested empty group row directly after a lineUnderGroupRow: false parent '
      'keeps its bottom group border',
      (tester) async {
        const groupSide = BorderSide(color: _blue, width: 2);
        await pumpGrouped(
          tester,
          _table(
            entries: [
              tableGroup('Outer'),
              tableGroup('EmptyInner', depth: 1, count: 0),
            ],
            (_) => MzGroupDecoration.card(lineUnderGroupRow: false),
          ),
          theme: _lined(group: groupSide),
        );
        final inner = groupRowRender(tester, 'EmptyInner');
        expect(inner.lines, (top: null, bottom: groupSide));
      },
    );

    testWidgets(
      'memoized grouping decoration and spacing builders avoid spurious full '
      'sliver relayouts on unrelated table rebuilds and update when changed',
      (tester) async {
        MzGroupDecoration? decA(MzTableGroup g) =>
            MzGroupDecoration.card(color: _blue);
        MzGroupDecoration? decB(MzTableGroup g) =>
            MzGroupDecoration.card(color: _red);
        MzSectionSpacing? spA(MzTableGroup g) =>
            const MzSectionSpacing(before: 4, after: 8);
        MzSectionSpacing? spB(MzTableGroup g) =>
            const MzSectionSpacing(before: 12, after: 16);

        var dec = decA;
        var sp = spA;
        var dir = TextDirection.ltr;
        var tick = 0;
        late StateSetter rebuild;
        final delegate = GroupedRows(_entries, keyOf: (e) => e);

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return Directionality(
                  textDirection: dir,
                  child: SizedBox(
                    width: 400,
                    height: 300,
                    child: MzTable(
                      delegate: delegate,
                      columns: _columns,
                      semanticsId: 't$tick',
                      grouping: MzTableGrouping(
                        pinned: false,
                        decoration: dec,
                        spacing: sp,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );

        final sliver = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        final decObj1 = sliver.sectionDecoration;
        final spObj1 = sliver.sectionSpacing;
        final westTopBefore = tester
            .getTopLeft(
              find.byWidgetPredicate(
                (w) =>
                    w is RawMzTableRow &&
                    w.role == MzTableRowRole.group &&
                    w.index == 3,
              ),
            )
            .dy;
        expect(decObj1, isNotNull);
        expect(spObj1, isNotNull);

        // Unrelated table rebuild with identical decoration/spacing callbacks
        // must keep identical builder instances and avoid marking sliver dirty.
        rebuild(() => tick++);
        await tester.pump();
        expect(sliver.sectionDecoration, same(decObj1));
        expect(sliver.sectionSpacing, same(spObj1));
        expect(sliver.debugNeedsLayout, isFalse);

        // Changing TextDirection refreshes sectionDecoration (not spacing).
        rebuild(() => dir = TextDirection.rtl);
        await tester.pump();
        expect(sliver.sectionDecoration, isNot(same(decObj1)));
        expect(sliver.sectionSpacing, same(spObj1));

        // Swapping decoration and spacing callbacks refreshes both and shifts
        // section layout positions to the new spacing.
        rebuild(() {
          dec = decB;
          sp = spB;
        });
        await tester.pump();
        expect(sliver.sectionSpacing, isNot(same(spObj1)));
        final westTopAfter = tester
            .getTopLeft(
              find.byWidgetPredicate(
                (w) =>
                    w is RawMzTableRow &&
                    w.role == MzTableRowRole.group &&
                    w.index == 3,
              ),
            )
            .dy;
        expect(westTopAfter, greaterThan(westTopBefore));
      },
    );
  });
}

const _blue = Color(0xff0000ff);
const _red = Color(0xffff0000);
const _green = Color(0xff00ff00);

final _columns = <MzColumnNode>[
  MzColumn(
    id: 'region',
    width: const MzColumnWidth.fixed(120),
    text: (i) => 'r$i',
  ),
  MzColumn(id: 'id', width: const MzColumnWidth.fixed(80), text: (i) => '#$i'),
];

/// Header 0-40, East (0) 40-80, 1 80-120, 2 120-160, West (3) 160-200,
/// 4 200-240.
final _entries = <Object?>[
  tableGroup('East', count: 2),
  'e1',
  'e2',
  tableGroup('West'),
  'w1',
];

Widget _table(
  MzGroupDecorationBuilder decoration, {
  List<Object?>? entries,
  MzTableStyle? style,
  MzRowDetails? details,
}) => MzTable(
  delegate: GroupedRows(entries ?? _entries, keyOf: (e) => e),
  columns: _columns,
  style: style,
  rowDetails: details,
  grouping: MzTableGrouping(pinned: false, decoration: decoration),
);

RenderMzTableRow _row(WidgetTester tester, int index) =>
    renderRow(tester, dataRow(index));

MzTableThemeData _lined({bool skipFirst = false, BorderSide? group}) =>
    MzTableThemeData(
      dataRowHeight: 40,
      headerTheme: const MzTableRowThemeData(height: 40),
      border: MzTableBorder(
        row: const BorderSide(color: _green),
        skipFirst: skipFirst,
        group: group,
      ),
    );

/// Where the selected row's fill and the group card's border paint, in
/// call order: (fill index, border index). Ported from
/// legacy/grouping/mz_group_decoration_border_test.
Future<(int, int)> _paintOrder(
  WidgetTester tester, {
  required bool borderOnTop,
}) async {
  const fillColor = Color(0xFF00FF00);
  const borderColor = Color(0xFFFF0000);
  await pumpGrouped(
    tester,
    MzTableTheme.merge(
      data: const MzTableThemeData(
        rowDecoration: WidgetStateProperty.fromMap({
          WidgetState.selected: MzRowDecoration(color: fillColor),
        }),
      ),
      child: MzTable(
        header: null,
        columns: _columns,
        delegate: GroupedRows([
          tableGroup('A', count: 2),
          'a1',
          'a2',
        ], keyOf: (e) => e),
        grouping: MzTableGrouping(
          decoration: (_) => MzGroupDecoration(
            decoration: const BoxDecoration(
              border: Border.fromBorderSide(
                BorderSide(color: borderColor, width: 2),
              ),
            ),
            borderOnTop: borderOnTop,
          ),
        ),
        selection: MzTableSelection.rows(
          selected: const MzSelectedRows({'a1'}),
          onChanged: (_) {},
        ),
      ),
    ),
  );
  var call = 0;
  var fill = -1;
  var border = -1;
  expect(
    tester.renderObject(find.byType(MzTable)),
    paints..everything((method, args) {
      for (final arg in args) {
        if (arg is! Paint) continue;
        final color = arg.color.toARGB32();
        if (color == fillColor.toARGB32()) fill = call;
        if (color == borderColor.toARGB32()) border = call;
      }
      call++;
      return true;
    }),
  );
  return (fill, border);
}

class _CellsCustomRows extends GroupedRows {
  _CellsCustomRows(super.entries) : super(keyOf: (e) => e);

  @override
  Widget buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => MzTableRow.cells(
    plan: MzSliverTable.planOf(context),
    height: 40,
    cellBuilder: (_, column) => Text(
      column.id == 'region' ? 'sub-col0' : 'sub-col1',
      textDirection: TextDirection.ltr,
    ),
  );
}

// --- Helpers from mz_group_rows_app_data_test.dart ---
class _Host extends StatefulWidget {
  const _Host();
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  String owner = 'Bob';
  Set<Object> selected = {};
  // 0: group A, 1: r1, 2: r2, 3: group B, 4: r3
  late final List<MzColumnNode> columns = [
    MzColumn(
      id: 'name',
      title: 'Name',
      width: const MzColumnWidth.fixed(120),
      text: (i) => 'r$i',
    ),
  ];

  bool? _groupSelected(List<int> rows) {
    final n = rows.where((r) => selected.contains('k$r')).length;
    return n == 0 ? false : (n == rows.length ? true : null);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: SizedBox(
        width: 400,
        height: 400,
        child: MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: 5,
            rowKey: (i) => i == 0 ? 'gA' : (i == 3 ? 'gB' : 'k$i'),
            rowKindAt: (i) => i == 0 || i == 3
                ? const MzTableRowKind.group(level: 0)
                : MzTableRowKind.row,
            groupRowOf: (i) => i < 3 ? 0 : 3,
            groupAt: (i) => switch (i) {
              0 => MzTableGroup(
                key: 'gA',
                columnId: 'name',
                value: owner,
                depth: 0,
                count: 2,
                collapsed: false,
                selected: _groupSelected([1, 2]),
              ),
              3 => MzTableGroup(
                key: 'gB',
                columnId: 'name',
                value: 'Zed',
                depth: 0,
                count: 1,
                collapsed: false,
                selected: _groupSelected([4]),
              ),
              _ => null,
            },
          ),
          itemExtent: 30,
          columns: columns,
          grouping: const MzTableGrouping(pinned: false),
          selection: MzTableSelection.rows(
            selected: MzSelectedRows(selected),
            checkboxColumn: const MzCheckboxColumn(),
            onChanged: (change) => setState(
              () => selected = change.applyTo(MzSelectedRows(selected)).keys,
            ),
          ),
        ),
      ),
    ),
  );
}

RenderMzTableRow _groupRow(WidgetTester tester) =>
    rowsOf(tester, role: MzTableRowRole.group).first;
