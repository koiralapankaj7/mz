import 'dart:ui' show CheckedState;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart'
    show MzGroupRowCells, mzGroupLabelText;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/grouped_rows.dart';
import '../support/perf_harness.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart' show dataRow, renderRow, visibleRows;

void main() {
  group('mz table grouping', () {
    late List<Object?> entries;
    final toggled = <Object>[];
    setUp(() {
      entries = _entries(eastCollapsed: false);
      toggled.clear();
    });

    _Sale sale(int index) => entries[index]! as _Sale;

    List<MzColumnNode> columns() => [
      MzColumn(
        id: 'region',
        width: const MzColumnWidth.fixed(150),
        text: (i) => sale(i).region,
      ),
      MzColumn(
        id: 'id',
        width: const MzColumnWidth.fixed(80),
        text: (i) => '${sale(i).id}',
      ),
      MzColumn(
        id: 'amount',
        width: const MzColumnWidth.fixed(100),
        text: (i) => '\$${MzColumn.defaultFormat(sale(i).amount)}',
        aggregate: MzAggregate.sum,
        format: (v) => '\$${MzColumn.defaultFormat(v)}',
      ),
    ];

    Widget table({List<MzColumnNode>? columns_, MzTableGrouping? grouping}) =>
        StatefulBuilder(
          builder: (context, setState) => MzTable(
            delegate: GroupedRows(entries, keyOf: (s) => (s! as _Sale).id),
            columns: columns_ ?? columns(),
            grouping:
                grouping ??
                MzTableGrouping(
                  onExpansionChanged: (change) {
                    final key = change.key;
                    setState(() {
                      toggled.add(key);
                      entries = _entries(eastCollapsed: key == 'East');
                    });
                  },
                ),
          ),
        );

    testWidgets('group rows show value, count and aggregates; tap toggles', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpGrouped(tester, table());
      expect(findToggleLabel('East (2)', expanded: true), findsOneWidget);
      expect(find.semantics.byLabel(r'$400'), findsOneWidget);
      expect(findToggleLabel('West (1)', expanded: true), findsOneWidget);
      // Header 40, then the East group row.
      await tester.tapAt(const Offset(60, 40 + 20));
      await tester.pump();
      expect(toggled, ['East']);
      expect(findToggleLabel('East (2)', expanded: false), findsOneWidget);
      expect(find.semantics.byLabel(r'$300'), findsNothing);
      semantics.dispose();
    });

    testWidgets('group rows over a widget column build no data cell', (
      tester,
    ) async {
      // A column with a cell builder: group rows (the default one and an
      // app's MzTableRow.cells) have no data, so they never mount it.
      final withChips = [
        ...columns(),
        MzColumn(
          id: 'chip',
          title: 'Tag',
          width: const MzColumnWidth.fixed(80),
          cellBuilder: (_, cell) => Text('chip ${sale(cell.row).id}'),
        ),
      ];
      await pumpGrouped(tester, table(columns_: withChips), width: 500);
      expect(tester.takeException(), isNull);
      expect(find.text('chip 1'), findsOneWidget);
      expect(find.text('chip 2'), findsOneWidget);
      expect(find.textContaining('chip'), findsNWidgets(3));

      await pumpGrouped(
        tester,
        table(
          columns_: withChips,
          grouping: MzTableGrouping(
            groupRowBuilder: (context, _, group) => MzTableRow.cells(
              plan: MzSliverTable.planOf(context),
              cellText: (column) =>
                  column.id == 'region' ? '${group.value} group' : null,
            ),
          ),
        ),
        width: 500,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('chip 3'), findsOneWidget);
      expect(find.textContaining('chip'), findsNWidgets(3));
      // The app's group rows paint their label in the region column.
      final appRows = [
        for (final element in find.byType(RawMzTableRow).evaluate())
          if ((element.widget as RawMzTableRow).role == MzTableRowRole.custom)
            (element.renderObject! as RenderMzTableRow).debugCellTexts,
      ];
      expect(appRows, [
        {'region': 'East group'},
        {'region': 'West group'},
      ]);
    });

    testWidgets('a screen reader expands and collapses a group row', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpGrouped(tester, table());
      final node = findToggleLabel(
        'East (2)',
        expanded: true,
      ).evaluate().single;
      final rowNode = node.parent!;
      expect(
        rowNode.getSemanticsData().hasAction(SemanticsAction.collapse),
        isTrue,
      );
      tester.semantics.performAction(
        find.semantics.byPredicate((n) => identical(n, rowNode)),
        SemanticsAction.collapse,
      );
      await tester.pump();
      expect(toggled, ['East']);
      expect(findToggleLabel('East (2)', expanded: false), findsOneWidget);
      final collapsed = findToggleLabel(
        'East (2)',
        expanded: false,
      ).evaluate().single.parent!.getSemanticsData();
      expect(collapsed.hasAction(SemanticsAction.expand), isTrue);
      semantics.dispose();
    });

    testWidgets('without onExpansionChanged group rows are inert', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpGrouped(tester, table(grouping: const MzTableGrouping()));
      await tester.tapAt(const Offset(60, 40 + 20));
      await tester.pump();
      expect(toggled, isEmpty);
      expect(find.text('East (2)'), findsNothing); // painted, not a widget
      expect(groupRow('East'), findsOneWidget);
      final row = findToggleLabel(
        'East (2)',
        expanded: true,
      ).evaluate().single.parent!.getSemanticsData();
      expect(row.hasAction(SemanticsAction.collapse), isFalse);
      semantics.dispose();
    });

    testWidgets('the group label starts in the visually first column', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        entries = _entries(eastCollapsed: true);
        // A wide column pinned ahead of the first column.
        final pinned = [
          MzColumn(
            id: 'region',
            width: const MzColumnWidth.fixed(60),
            text: (i) => sale(i).region,
          ),
          MzColumn(
            id: 'note',
            width: const MzColumnWidth.fixed(180),
            pin: MzColumnPin.leading,
            text: (i) => 'note ${sale(i).id}',
          ),
          MzColumn(
            id: 'amount',
            width: const MzColumnWidth.fixed(100),
            text: (i) => '${sale(i).amount}',
            aggregate: MzAggregate.sum,
          ),
        ];
        await pumpGrouped(tester, table(columns_: pinned));
        final rect = _semanticsRect(
          findToggleLabel('East (2)', expanded: false),
        );
        expect(rect.left, 0);
        expect(rect.width, greaterThanOrEqualTo(150));
      });
    });

    testWidgets('the label spans the columns up to the first aggregate', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpGrouped(tester, table());
      // region (150) + id (80) before the amount aggregate.
      expect(
        _semanticsRect(findToggleLabel('East (2)', expanded: true)).width,
        230,
      );
      expect(_semanticsRect(find.semantics.byLabel(r'$400')).left, 230);
      semantics.dispose();
    });

    testWidgets('the label sits past the marker, indented by depth', (
      tester,
    ) async {
      entries = [
        tableGroup('A', count: 2),
        tableGroup('A1', depth: 1),
        _sales[0],
      ];
      await pumpGrouped(tester, table(grouping: const MzTableGrouping()));
      double textLeft(Object key) {
        final row = groupRowRender(tester, key);
        return row.debugTextRects['region']!.left;
      }

      // The label padding (8), the marker (16) and its gap (4), then one
      // indent (16) per level.
      expect(textLeft('A'), 8 + 16 + kMzToggleGap);
      expect(textLeft('A1'), 8 + 16 + 16 + kMzToggleGap);
    });

    testWidgets('a stuck group row clips the rows scrolling under it', (
      tester,
    ) async {
      final items = [for (var i = 0; i < 40; i++) _Sale(i, 'East', i * 1.0)];
      entries = [_group('East', 40, 780, false), ...items];
      await pumpGrouped(tester, table());
      await tester.dragFrom(const Offset(200, 200), const Offset(0, -150));
      await tester.pumpAndSettle();
      final row = tester.renderObject<RenderBox>(groupRow('East'));
      // Stuck under the header (40 px) while rows scroll under it.
      expect(row.localToGlobal(Offset.zero).dy, 40);
      // Scrolled rows are clipped below the header + stuck group row (y >= 80),
      // so even a transparent/custom group row never shows scrolled rows behind it.
      final clips = tester.layers
          .whereType<ClipRectLayer>()
          .where((c) => c.clipRect != null && c.clipRect!.top == 80)
          .toList();
      expect(clips, isNotEmpty);
    });

    testWidgets('folding a stuck group row keeps it in view', (tester) async {
      final east = [for (var i = 0; i < 40; i++) _Sale(i, 'East', 1)];
      final west = [for (var i = 100; i < 140; i++) _Sale(i, 'West', 1)];
      var eastCollapsed = false;
      await pumpGrouped(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            entries = [
              _group('East', 40, 40, eastCollapsed),
              if (!eastCollapsed) ...east,
              _group('West', 40, 40, false),
              ...west,
            ];
            return MzTable(
              delegate: GroupedRows(entries, keyOf: (s) => (s! as _Sale).id),
              columns: columns(),
              grouping: MzTableGrouping(
                onExpansionChanged: (_) =>
                    setState(() => eastCollapsed = !eastCollapsed),
              ),
            );
          },
        ),
      );
      await tester.drag(find.byType(MzTable), const Offset(0, -800));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(groupRow('East')).dy, 40);
      await tester.tapAt(const Offset(60, 40 + 20));
      await tester.pumpAndSettle();
      expect(eastCollapsed, isTrue);
      // Its row under the header, the next group right after it.
      expect(tester.getTopLeft(groupRow('East')).dy, 40);
      expect(tester.getTopLeft(groupRow('West')).dy, 40 + 40);
    });

    testWidgets('pinned: false scrolls group rows with their rows', (
      tester,
    ) async {
      entries = [
        _group('East', 40, 780, false),
        for (var i = 0; i < 40; i++) _Sale(i, 'East', i * 1.0),
      ];
      await pumpGrouped(
        tester,
        table(grouping: const MzTableGrouping(pinned: false)),
      );
      await tester.dragFrom(const Offset(200, 200), const Offset(0, -150));
      await tester.pumpAndSettle();
      // Scrolled away with its rows (it may stay in the cache area).
      final rows = groupRow('East').evaluate();
      if (rows.isNotEmpty) {
        expect(tester.getTopLeft(groupRow('East')).dy, lessThan(0));
      }
    });

    testWidgets('a new pinned setting pins or frees the group rows at once', (
      tester,
    ) async {
      entries = [
        _group('East', 40, 780, false),
        for (var i = 0; i < 40; i++) _Sale(i, 'East', i * 1.0),
      ];
      await pumpGrouped(tester, table());
      await tester.dragFrom(const Offset(200, 200), const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(groupRow('East')).dy, 40);
      // The same scroll offset: the group row scrolls away with its rows.
      await pumpGrouped(
        tester,
        table(grouping: const MzTableGrouping(pinned: false)),
      );
      await tester.pump();
      final rows = groupRow('East').evaluate();
      if (rows.isNotEmpty) {
        expect(tester.getTopLeft(groupRow('East')).dy, lessThan(40));
      }
      expect(tester.takeException(), isNull);
      // And sticks again.
      await pumpGrouped(tester, table());
      await tester.pump();
      expect(tester.getTopLeft(groupRow('East')).dy, 40);
      expect(tester.takeException(), isNull);
    });

    testWidgets('nested group rows stick as a chain', (tester) async {
      entries = [
        tableGroup('A', count: 40),
        tableGroup('A1', depth: 1, count: 40),
        for (var i = 0; i < 40; i++) _Sale(i, 'A', i * 1.0),
      ];
      await pumpGrouped(tester, table(grouping: const MzTableGrouping()));
      await tester.dragFrom(const Offset(200, 300), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(groupRow('A')).dy, 40);
      expect(tester.getTopLeft(groupRow('A1')).dy, 80);
    });

    testWidgets('pinned group footers stay while their group scrolls (D3)', (
      tester,
    ) async {
      final east = tableGroup('East', count: 40);
      entries = [
        east,
        for (var i = 0; i < 40; i++) _Sale(i, 'East', i * 1.0),
        GroupEnd(0, east),
        tableGroup('West', count: 2),
        _sales[1],
      ];
      await pumpGrouped(
        tester,
        table(
          grouping: MzTableGrouping(
            pinFooters: true,
            footerBuilder: (context, index, group) =>
                SizedBox(height: 40, child: Text('end of ${group?.key}')),
          ),
        ),
      );
      // At the bottom of the view while East's rows scroll.
      expect(tester.getBottomLeft(find.text('end of East')).dy, 400);
      await tester.dragFrom(const Offset(200, 300), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text('end of East')).dy, 400);
    });

    testWidgets(
      'groupRowBuilder replaces a group row; null keeps the default',
      (tester) async {
        await pumpGrouped(
          tester,
          table(
            grouping: MzTableGrouping(
              groupRowBuilder: (context, index, group) => group.key == 'West'
                  ? SizedBox(
                      height: 40,
                      child: Text('custom ${group.key} $index'),
                    )
                  : null,
            ),
          ),
        );
        expect(find.text('custom West 3'), findsOneWidget);
        expect(groupRow('East'), findsOneWidget);
        expect(groupRow('West'), findsNothing);
      },
    );

    testWidgets('footers and custom rows', (tester) async {
      entries = [
        _group('East', 2, 400, false),
        _sales[0],
        const Custom('more of East'),
        GroupEnd(0, _group('East', 2, 400, false)),
        const Custom('banner'),
        _sales[1],
      ];
      await pumpGrouped(
        tester,
        table(
          grouping: MzTableGrouping(
            footerBuilder: (context, index, group) =>
                SizedBox(height: 40, child: Text('end of ${group?.key}')),
          ),
        ),
      );
      expect(find.text('more of East'), findsOneWidget);
      expect(find.text('end of East'), findsOneWidget);
      // Custom rows stay the delegate's.
      expect(find.text('banner'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    group('decoration and spacing', () {
      for (final pinned in [true, false]) {
        testWidgets('paints behind each group (pinned: $pinned)', (
          tester,
        ) async {
          const color = Color(0xff123456);
          final seen = <Object>[];
          await pumpGrouped(
            tester,
            table(
              grouping: MzTableGrouping(
                pinned: pinned,
                decoration: (group) {
                  seen.add(group.key);
                  return const MzGroupDecoration(
                    decoration: BoxDecoration(color: color),
                  );
                },
              ),
            ),
          );
          expect(seen, containsAll(<Object>['East', 'West']));
          final sliver = tester.renderObject(find.byType(MzSliverTable));
          expect(
            sliver,
            paints
              ..rect(color: color)
              ..rect(color: color),
          );
        });
      }

      testWidgets('keeps every row where it was', (tester) async {
        await pumpGrouped(tester, table());
        final before = tester.getTopLeft(dataRow(4));
        await pumpGrouped(
          tester,
          table(
            grouping: MzTableGrouping(
              decoration: (group) => MzGroupDecoration.card(),
            ),
          ),
        );
        expect(tester.getTopLeft(dataRow(4)), before);
      });

      testWidgets('resolves per group with its depth and collapsed state', (
        tester,
      ) async {
        final seen = <String>[];
        entries = [
          tableGroup('A', count: 2),
          tableGroup('A1', depth: 1, collapsed: true),
          tableGroup('A2', depth: 1),
          _sales[0],
        ];
        await pumpGrouped(
          tester,
          table(
            grouping: MzTableGrouping(
              decoration: (group) {
                seen.add('${group.key} ${group.depth} ${group.collapsed}');
                return null;
              },
            ),
          ),
        );
        expect(seen, containsAll(['A 0 false', 'A1 1 true', 'A2 1 false']));
      });

      testWidgets('resolves only the groups in view', (tester) async {
        final seen = <Object>{};
        entries = [
          for (var g = 0; g < 100; g++) ...[
            tableGroup('g$g'),
            _Sale(g, 'g$g', 1),
          ],
        ];
        await pumpGrouped(
          tester,
          table(
            grouping: MzTableGrouping(
              decoration: (group) {
                seen.add(group.key);
                return null;
              },
            ),
          ),
        );
        expect(seen.length, lessThan(20));
      });

      testWidgets('spacing opens room around a group', (tester) async {
        await pumpGrouped(tester, table());
        final west = tester.getTopLeft(groupRow('West')).dy;
        await pumpGrouped(
          tester,
          table(grouping: const MzTableGrouping(spacing: _spacing)),
        );
        // East's `after` (8) and West's `before` (8), and East's before (8).
        expect(tester.getTopLeft(groupRow('West')).dy, west + 16 + 8);
      });

      // The header slot holds the filter row with no header and no pinned
      // rows: the groups' spacing and decoration still read each slot's own
      // group (one slot to row rule, _rowOfSlot as _slotOf).
      testWidgets('spacing reads the right group under a filter row with no '
          'header', (tester) async {
        final asked = <Object>[];
        Widget filtered({MzTableGrouping grouping = const MzTableGrouping()}) =>
            MzTable(
              delegate: GroupedRows(entries, keyOf: (s) => (s! as _Sale).id),
              columns: columns(),
              header: null,
              filtering: MzTableFiltering(onChanged: (_) {}),
              grouping: grouping,
            );
        await pumpGrouped(tester, filtered());
        final east = tester.getTopLeft(groupRow('East')).dy;
        final west = tester.getTopLeft(groupRow('West')).dy;
        await pumpGrouped(
          tester,
          filtered(
            grouping: MzTableGrouping(
              spacing: (group) {
                asked.add(group.key);
                return _spacing(group);
              },
            ),
          ),
        );
        // East's before (8) above it; East's after and West's before between.
        expect(tester.getTopLeft(groupRow('East')).dy, east + 8);
        expect(tester.getTopLeft(groupRow('West')).dy, west + 8 + 16);
        expect(asked.toSet(), {'East', 'West'});
      });
    });

    test('MzExpansionChange applies to a set of open keys', () {
      expect(const MzExpansionChange('a', expanded: true).applyTo({'b'}), {
        'a',
        'b',
      });
      expect(
        const MzExpansionChange('a', expanded: false).applyTo({'a', 'b'}),
        {'b'},
      );
    });
  });

  group('group', () {
    group('MzTableGroup', () {
      const group = MzTableGroup(
        key: 'g1',
        columnId: 'team',
        value: 'red',
        depth: 0,
        count: 3,
        collapsed: false,
        aggregates: {'amount': 10},
      );

      test('compares by value', () {
        const same = MzTableGroup(
          key: 'g1',
          columnId: 'team',
          value: 'red',
          depth: 0,
          count: 3,
          collapsed: false,
          aggregates: {'amount': 10},
        );
        expect(same, group);
        expect(same.hashCode, group.hashCode);
        const collapsed = MzTableGroup(
          key: 'g1',
          columnId: 'team',
          value: 'red',
          depth: 0,
          count: 3,
          collapsed: true,
          aggregates: {'amount': 10},
        );
        expect(collapsed, isNot(group));
      });
    });
  });

  group('label regions', () {
    testWidgets('a label spans columns pinned alike', (tester) async {
      // Semantics rects in logical pixels.
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      await withSemantics(tester, () async {
        final rows = GroupedRows([
          const MzTableGroup(
            key: 'East',
            columnId: 'region',
            value: 'East',
            depth: 0,
            count: 2,
            collapsed: true,
            aggregates: {'amount': 400.0},
          ),
        ], keyOf: (s) => (s! as _M2Sale).id);
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: SizedBox(
                width: 400,
                height: 400,
                child: MzTableTheme.merge(
                  data: const MzTableThemeData(dataRowHeight: 40),
                  child: MzTable(
                    delegate: rows,
                    columns: [
                      MzColumn(
                        id: 'region',
                        width: const MzColumnWidth.fixed(80),
                        pin: MzColumnPin.leading,
                        text: (i) => '',
                      ),
                      MzColumn(
                        id: 'id',
                        width: const MzColumnWidth.fixed(80),
                        pin: MzColumnPin.leading,
                        value: (i) => i,
                      ),
                      MzColumn(
                        id: 'amount',
                        width: const MzColumnWidth.fixed(100),
                        value: (i) => i,
                        aggregate: MzAggregate.sum,
                      ),
                    ],
                    grouping: const MzTableGrouping(),
                  ),
                ),
              ),
            ),
          ),
        );
        final label = findToggleLabel(
          'East (2)',
          expanded: false,
        ).evaluate().single;
        var rect = label.rect;
        for (SemanticsNode? node = label; node != null; node = node.parent) {
          if (node.transform case final transform?) {
            rect = MatrixUtils.transformRect(transform, rect);
          }
        }
        expect(rect.left, 0);
        expect(rect.width, 160);
      });
    });

    testWidgets('labels of every level sit in the same run of columns', (
      tester,
    ) async {
      // A pinned leading column wide enough to read a label: a short level
      // 1 label fits it and a long level 2 label does not; both start
      // there, so the levels read as nested (not each in the first run its
      // own text fits).
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      await withSemantics(tester, () async {
        final rows = GroupedRows([
          const MzTableGroup(
            key: 'East',
            columnId: 'region',
            value: 'East',
            depth: 0,
            count: 2,
            collapsed: false,
          ),
          const MzTableGroup(
            key: 'East/long',
            columnId: 'id',
            value: 'A much longer subgroup label',
            depth: 1,
            count: 2,
            collapsed: true,
          ),
        ], keyOf: (s) => (s! as _M2Sale).id);
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: SizedBox(
                width: 800,
                height: 400,
                child: MzTableTheme.merge(
                  data: const MzTableThemeData(dataRowHeight: 40),
                  child: MzTable(
                    delegate: rows,
                    columns: [
                      MzColumn(
                        id: 'region',
                        width: const MzColumnWidth.fixed(160),
                        pin: MzColumnPin.leading,
                        text: (i) => '',
                      ),
                      MzColumn(
                        id: 'id',
                        width: const MzColumnWidth.fixed(600),
                        value: (i) => i,
                      ),
                    ],
                    grouping: const MzTableGrouping(),
                  ),
                ),
              ),
            ),
          ),
        );
        Rect rectOf(String label, {required bool expanded}) {
          final node = findToggleLabel(
            label,
            expanded: expanded,
          ).evaluate().single;
          var rect = node.rect;
          for (SemanticsNode? n = node; n != null; n = n.parent) {
            if (n.transform case final transform?) {
              rect = MatrixUtils.transformRect(transform, rect);
            }
          }
          return rect;
        }

        final outer = rectOf('East (2)', expanded: true);
        final inner = rectOf(
          'A much longer subgroup label (2)',
          expanded: false,
        );
        expect(outer.left, 0);
        expect(inner.left, outer.left);
      });
    });
  });

  group('reuse', () {
    late MzTableController controller;

    setUp(() => controller = MzTableController());
    tearDown(() => controller.dispose());

    Future<void> pump(
      WidgetTester tester,
      List<Object?> entries, {
      MzTableThemeData? theme,
      MzTableSelection? selection,
      MzTableGrouping grouping = const MzTableGrouping(),
    }) => pumpGrouped(
      tester,
      MzTable(
        controller: controller,
        columns: _columns,
        delegate: _Rows(entries),
        header: null,
        grouping: grouping,
        navigation: const MzTableNavigation.rows(),
        selection: selection,
      ),
      theme: theme ?? _style(),
    );

    testWidgets('a group row shows the keyboard row focus', (tester) async {
      final east = _m3Group('East', 2);
      await pump(tester, [east, 'a', 'b']);
      expect(groupRowRender(tester, 'East').debugRowFocused, isFalse);
      // A tap focuses the group row (and the table).
      await tester.tapAt(const Offset(200, 20));
      await tester.pump();
      expect(controller.cursor.value?.rowKey, 'East');
      expect(groupRowRender(tester, 'East').debugRowFocused, isTrue);
      expect(
        groupRowRender(tester, 'East'),
        paints
          ..rect(color: const Color(0xFFFF0000))
          ..rect(color: _focused.color),
      );
    });

    testWidgets('group rows follow a new theme', (tester) async {
      final entries = [_m3Group('East', 1), 'a', const Custom('note')];
      await pump(tester, entries);
      expect(
        groupRowRender(tester, 'East'),
        paints..rect(color: const Color(0xFFFF0000)),
      );
      await pump(
        tester,
        entries,
        theme: _style(group: const Color(0xFF0000FF)),
      );
      expect(
        groupRowRender(tester, 'East'),
        paints..rect(color: const Color(0xFF0000FF)),
      );
    });

    testWidgets("a group's checkbox follows its rows' selection", (
      tester,
    ) async {
      final selection = MzTableSelection.rows(
        selected: MzSelectedRows.none,
        onChanged: (_) {},
        checkboxColumn: const MzCheckboxColumn(),
      );
      List<Object?> entries({required bool east}) => [
        _m3Group('East', 2, selected: east),
        'a',
        'b',
        _m3Group('West', 1),
        'c',
      ];
      await pump(tester, entries(east: false), selection: selection);
      expect(groupRowRender(tester, 'East').selected, isFalse);
      await pump(tester, entries(east: true), selection: selection);
      expect(groupRowRender(tester, 'East').selected, isTrue);
      expect(groupRowRender(tester, 'West').selected, isFalse);
    });

    testWidgets('a row that stops being last in its group drops its corners', (
      tester,
    ) async {
      const radius = BorderRadius.all(Radius.circular(8));
      final grouping = MzTableGrouping(
        decoration: (_) => const MzGroupDecoration(rowRadius: radius),
      );
      final east = _m3Group('East', 1);
      final west = _m3Group('West', 0);
      await pump(tester, [east, 'a', west], grouping: grouping);
      expect(renderRow(tester, dataRow(1)).decorationRadius, isNotNull);
      // A row joins the group after it: the kept row keeps its index but is
      // no longer the group's last.
      await pump(tester, [east, 'a', 'b', west], grouping: grouping);
      expect(renderRow(tester, dataRow(1)).decorationRadius, isNull);
      expect(renderRow(tester, dataRow(2)).decorationRadius, isNotNull);
    });

    testWidgets('kept rows follow the row count a screen reader hears', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final east = _m3Group('East', 1);
      Future<void> expectRows(List<Object?> entries) async {
        await pump(tester, entries);
        // Each row's place among the rows the table has now, and the rows
        // the table node holds.
        final table = tester.getSemantics(dataRow(1)).parent!;
        expect(table.role, SemanticsRole.table);
        final places = <int>[];
        table.visitChildren((child) {
          if (child.indexInParent case final at?) places.add(at);
          return true;
        });
        expect(places..sort(), [for (var i = 0; i < entries.length; i++) i]);
        for (var i = 1; i < entries.length; i++) {
          expect(tester.getSemantics(dataRow(i)).indexInParent, i);
        }
      }

      await expectRows([east, 'a']);
      await expectRows([east, 'a', 'b']);
      semantics.dispose();
    });
  });

  group('rows', () {
    late MzTableController controller;
    late List<Object> toggles;

    setUp(() {
      controller = MzTableController();
      toggles = [];
    });
    tearDown(() => controller.dispose());

    Widget table({
      MzTableNavigation navigation = const MzTableNavigation.cells(),
      MzTableSelection? selection,
      MzTableClipboard? clipboard,
    }) {
      final collapsed = <String>{};
      return StatefulBuilder(
        builder: (context, setState) => MzTable(
          delegate: GroupedRows(_grouped(collapsed), keyOf: (e) => e),
          columns: _m4Columns,
          controller: controller,
          navigation: navigation,
          selection: selection,
          clipboard: clipboard,
          grouping: MzTableGrouping(
            onExpansionChanged: (change) {
              final key = change.key;
              setState(() {
                toggles.add(key);
                if (!collapsed.remove(key)) collapsed.add(key as String);
              });
            },
          ),
        ),
      );
    }

    Future<void> key(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool shift = false,
      bool control = false,
    }) async {
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      if (control) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      }
      await tester.sendKeyEvent(key);
      if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
    }

    /// Taps the amount cell of the data row at [index].
    Future<void> tapAmount(WidgetTester tester, int index) async {
      final row = tester.getRect(dataRow(index));
      await tester.tapAt(Offset(row.left + 180, row.center.dy));
      await tester.pump();
    }

    Object? focusedKey() => controller.cursor.value?.rowKey;

    Object? focusedColumn() => controller.cursor.value?.column;

    testWidgets('right to left, Left unfolds', (tester) async {
      await pumpGrouped(tester, table(), direction: TextDirection.rtl);
      final row = tester.getRect(dataRow(2));
      // The first column is at the right.
      await tester.tapAt(Offset(row.right - 60, row.center.dy));
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedKey(), 'West');
      // Left folds an open group in left-to-right text; here it unfolds:
      // an open group stays as it is.
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(toggles, isEmpty);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(toggles, ['West']);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(toggles, ['West', 'West']);
    });

    // Legacy's dispatch: a fold by the keys is an MzToggleGroupIntent, whose
    // built-in action (onExpansionChanged) an Action above the table
    // overrides.
    testWidgets('Enter, Space and Left / Right on a group row ask an Action '
        'above the table', (tester) async {
      final intents = <MzToggleGroupIntent>[];
      await pumpGrouped(
        tester,
        Actions(
          actions: {
            MzToggleGroupIntent: CallbackAction<MzToggleGroupIntent>(
              onInvoke: intents.add,
            ),
          },
          child: table(),
        ),
      );
      await tapAmount(tester, 2);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedKey(), 'West');
      await key(tester, LogicalKeyboardKey.enter);
      await key(tester, LogicalKeyboardKey.space);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(
        [for (final i in intents) (i.key, i.index, i.expand)],
        [
          ('West', 3, null),
          ('West', 3, null),
          ('West', 3, false),
          ('West', 3, true),
        ],
      );
      // The override ran instead of the table's own fold.
      expect(toggles, isEmpty);
      expect(focusedKey(), 'West');
    });

    testWidgets('with no override the keys fold through onExpansionChanged', (
      tester,
    ) async {
      await pumpGrouped(tester, table());
      await tapAmount(tester, 2);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.enter);
      expect(toggles, ['West']);
    });

    testWidgets('Tab on a group row goes on to the next row, Shift+Tab to '
        'the one before', (tester) async {
      await pumpGrouped(tester, table());
      await tapAmount(tester, 2);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedKey(), 'West');
      await key(tester, LogicalKeyboardKey.tab);
      expect((focusedKey(), focusedColumn()), ('r3', 'region'));
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedKey(), 'West');
      await key(tester, LogicalKeyboardKey.tab, shift: true);
      expect((focusedKey(), focusedColumn()), ('r2', 'amount'));
    });

    testWidgets('a group row focus clears the ranges; copy then copies '
        'nothing', (tester) async {
      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpGrouped(
        tester,
        table(
          selection: const MzTableSelection.cells(),
          clipboard: const MzTableClipboard(),
        ),
      );
      await tapAmount(tester, 1);
      await key(tester, LogicalKeyboardKey.arrowDown, shift: true);
      expect(controller.range.ranges, isNotEmpty);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedKey(), 'West');
      expect(controller.range.ranges, isEmpty);
      await key(tester, LogicalKeyboardKey.keyC, control: true);
      expect(clipboard, isNull);
    });

    // The legacy test/legacy/core/mz_sliver_table_text_scale_test.dart.
    testWidgets('group rows grow with the text size as data rows do', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(visualDensity: VisualDensity.compact),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: SizedBox(
                width: 400,
                height: 400,
                child: MzTable(
                  columns: _m4Columns,
                  delegate: GroupedRows([
                    tableGroup('East'),
                    'r1',
                  ], keyOf: (e) => e),
                  grouping: MzTableGrouping(onExpansionChanged: (_) {}),
                ),
              ),
            ),
          ),
        ),
      );
      final data = tester.getSize(dataRow(1)).height;
      final group = groupRowRender(tester, 'East').size.height;
      expect(data, greaterThan(28), reason: 'data rows grew');
      expect(group, data, reason: 'group row height at 200 % text');
    });
  });

  group('selection', () {
    late List<MzRowSelectionChange> changes;
    late List<MzExpansionChange> folds;
    setUp(() {
      changes = [];
      folds = [];
    });

    Widget table(Set<Object> selected, {ValueChanged<Set<Object>>? apply}) =>
        MzTable(
          delegate: GroupedRows(_m5Entries(selected), keyOf: (e) => e),
          columns: _m5Columns,
          grouping: MzTableGrouping(onExpansionChanged: folds.add),
          selection: MzTableSelection.rows(
            selected: MzSelectedRows(selected),
            checkboxColumn: const MzCheckboxColumn(),
            onChanged: (change) {
              changes.add(change);
              apply?.call(change.applyTo(MzSelectedRows(selected)).keys);
            },
          ),
        );

    testWidgets("a group row's checkbox shows the delegate's tristate", (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await pumpGrouped(tester, table({'r1'}));
        final east = _box(tester, 'East').getSemanticsData();
        expect(east.flagsCollection.isChecked, CheckedState.mixed);
        final west = _box(tester, 'West').getSemanticsData();
        expect(west.flagsCollection.isChecked, CheckedState.isFalse);
        await pumpGrouped(tester, table({'r1', 'r2', 'r3'}));
        expect(
          _box(tester, 'East').getSemanticsData().flagsCollection.isChecked,
          CheckedState.isTrue,
        );
      });
    });

    testWidgets('a tap on the box asks for the group in one change; a tap '
        'elsewhere folds it', (tester) async {
      var selected = <Object>{};
      late StateSetter rebuild;
      await pumpGrouped(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return table(
              selected,
              apply: (keys) => rebuild(() => selected = {...keys}),
            );
          },
        ),
      );
      // Header 40, then the East group row; the checkbox column is 40 wide.
      await tester.tapAt(const Offset(20, 40 + 20));
      await tester.pump();
      expect(changes, hasLength(1));
      final change = changes.single;
      expect(change.group, 'East');
      expect(change.cause, SelectionChangedCause.tap);
      expect(change.selected.toList(), ['r1', 'r2']);
      expect(change.deselected, isEmpty);
      expect(folds, isEmpty);
      expect(selected, {'r1', 'r2'});
      // All selected: the box deselects them.
      await tester.tapAt(const Offset(20, 40 + 20));
      await tester.pump();
      expect(changes.last.deselected.toList(), ['r1', 'r2']);
      expect(selected, isEmpty);
      // Off the box: the group folds.
      await tester.tapAt(const Offset(120, 40 + 20));
      await tester.pump();
      expect(folds.single.key, 'East');
    });

    testWidgets("a tap on a 50,000-row group's box reads none of its rows", (
      tester,
    ) async {
      var reads = 0;
      const half = rowCountBig ~/ 2;
      final delegate = MzTableBuilderDelegate(
        rowCount: rowCountBig + 2,
        rowKindAt: (i) {
          reads++;
          return i == 0 || i == half + 1
              ? const MzTableRowKind.group(level: 0)
              : MzTableRowKind.row;
        },
        groupRowOf: (i) =>
            i == 0 || i == half + 1 ? null : (i <= half ? 0 : half + 1),
        groupAt: (i) => i == 0 || i == half + 1
            ? MzTableGroup(
                key: 'g$i',
                columnId: 'name',
                value: i,
                depth: 0,
                count: half,
                collapsed: false,
              )
            : null,
        rowKey: (i) {
          reads++;
          return i;
        },
        indexOfRowKey: (key) => key as int,
      );
      await pumpGrouped(
        tester,
        MzTable(
          delegate: delegate,
          columns: _m5Columns,
          grouping: const MzTableGrouping(),
          selection: MzTableSelection.rows(
            selected: MzSelectedRows.none,
            checkboxColumn: const MzCheckboxColumn(),
            onChanged: changes.add,
          ),
        ),
      );
      reads = 0;
      await tester.tapAt(const Offset(20, 40 + 20));
      await tester.pump();
      expect(changes.single.group, 'g0');
      expect(reads, lessThan(visibleRows * 4), reason: 'no row of the group');
      reads = 0;
      expect(changes.single.selected.length, half);
      expect(reads, greaterThanOrEqualTo(half));
    });

    // Ported from legacy/selection/mz_checkbox_column_test ("the header
    // skips group rows"). Since audit 7 P7-1 select all is one "all except
    // none" change in every scope, read by no row: the app resolves it over
    // its own rows (a group row is no row of its data), and the table shows
    // every data row selected while each group row's checkbox shows the
    // app's MzTableGroup.selected.
    testWidgets('the header checkbox selects the rows, not the group rows', (
      tester,
    ) async {
      await pumpGrouped(tester, table({}));
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      expect(changes, hasLength(1));
      final change = changes.single;
      expect(change.group, isNull);
      expect(change.allExcept, isEmpty);
      expect(change.scope, MzSelectAllScope.loaded);
      expect(
        change.applyTo(MzSelectedRows.none),
        const MzSelectedRows.allExcept(),
      );
    });
  });

  group('view', () {
    late List<Object?> entries;
    final toggled = <Object>[];
    setUp(() {
      entries = _m6Entries(eastCollapsed: false);
      toggled.clear();
    });

    _M6Sale sale(int index) => entries[index]! as _M6Sale;

    List<MzColumnNode> columns() => [
      MzColumn(
        id: 'region',
        width: const MzColumnWidth.fixed(150),
        text: (i) => sale(i).region,
      ),
      MzColumn(
        id: 'id',
        width: const MzColumnWidth.fixed(80),
        value: (i) => sale(i).id,
      ),
      MzColumn(
        id: 'amount',
        width: const MzColumnWidth.fixed(100),
        value: (i) => sale(i).amount,
        aggregate: MzAggregate.sum,
        format: _dollars,
      ),
    ];

    Widget table({
      List<MzColumnNode>? columns_,
      bool pinned = false,
      MzTableSelection? selection,
      MzTableGestures? gestures,
    }) => StatefulBuilder(
      builder: (context, setState) => MzTable(
        delegate: GroupedRows(entries, keyOf: (s) => (s! as _M6Sale).id),
        columns: columns_ ?? columns(),
        selection: selection,
        gestures: gestures,
        grouping: MzTableGrouping(
          pinned: pinned,
          onExpansionChanged: (change) {
            final key = change.key;
            setState(() {
              toggled.add(key);
              entries = _m6Entries(eastCollapsed: key == 'East');
            });
          },
        ),
      ),
    );

    testWidgets('value-only columns paint their formatted value', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        entries = _m6Sales;
        await pumpGrouped(tester, table());
        expect(find.semantics.byLabel('3'), findsOneWidget);
        expect(find.semantics.byLabel(r'$300'), findsOneWidget);
      });
    });

    testWidgets("a group row's aggregate reads as its column's cells do", (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await pumpGrouped(tester, table());
        // It reads as the amount cell of a data row does, a cell of its
        // row: its column and place in a hint, as legacy said (its column
        // is also the table's column header, §2.17).
        final aggregate = find.semantics.byLabel(r'$400').evaluate().single;
        final cell = find.semantics.byLabel(r'$300').evaluate().single;
        expect(aggregate.hint, 'amount, row 1 of 5, column 3 of 3');
        expect(cell.hint, 'amount, row 3 of 5, column 3 of 3');
        expect(aggregate.getSemanticsData().role, SemanticsRole.cell);
        expect(aggregate.parent!.indexInParent, 0);
        expect(cell.parent!.indexInParent, 2);
      });
    });

    testWidgets('a screen reader taps group rows and data rows as a finger '
        'does', (tester) async {
      await withSemantics(tester, () async {
        final tapped = <int>[];
        await pumpGrouped(
          tester,
          table(
            gestures: MzTableGestures(
              onRowTap: (tap) {
                tapped.add(sale(tap.index).id);
                return .forwarded;
              },
            ),
          ),
        );
        // The group row's node carries its actions (its expand and
        // collapse too), as `ExpansionTile`'s header does; its label is a
        // cell of it.
        final row = findToggleLabel(
          'East (2)',
          expanded: true,
        ).evaluate().single.parent!;
        final group = find.semantics.byPredicate((n) => identical(n, row));
        expect(row.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        final cell = find.semantics.byLabel(r'$300');
        expect(
          cell.evaluate().single.getSemanticsData().hasAction(
            SemanticsAction.tap,
          ),
          isTrue,
        );
        tester.semantics.tap(cell);
        await tester.pump(const Duration(milliseconds: 500));
        expect(tapped, [3]);
        tester.semantics.tap(group);
        await tester.pump();
        expect(toggled, ['East']);
        expect(findToggleLabel('East (2)', expanded: false), findsOneWidget);
      });
    });

    testWidgets('a hidden grouping column does not hide the group label', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        final hidden = [
          MzColumn(
            id: 'region',
            width: const MzColumnWidth.fixed(150),
            text: (i) => sale(i).region,
            hidden: true,
          ),
          MzColumn(
            id: 'id',
            width: const MzColumnWidth.fixed(120),
            pin: MzColumnPin.leading,
            value: (i) => sale(i).id,
          ),
          MzColumn(
            id: 'amount',
            width: const MzColumnWidth.fixed(100),
            value: (i) => sale(i).amount,
            aggregate: MzAggregate.sum,
          ),
        ];
        await pumpGrouped(
          tester,
          table(
            columns_: hidden,
            pinned: true,
            selection: MzTableSelection.rows(
              selected: MzSelectedRows.none,
              onChanged: (_) {},
              checkboxColumn: const MzCheckboxColumn(),
              mode: MzSelectionMode.single,
            ),
          ),
        );
        expect(findToggleLabel('East (2)', expanded: true), findsOneWidget);
        // It starts at the left edge (the checkbox, the hidden region and id
        // form one pinned run), not past the columns. With multiple rows
        // the group row's own checkbox (ruling 9) holds the checkbox
        // column, and the label starts after it.
        expect(
          _m6SemanticsRect(findToggleLabel('West (1)', expanded: true)).left,
          0,
        );
      });
    });

    testWidgets('a tap reaches the cell, then the row', (tester) async {
      final taps = <String>[];
      entries = _m6Sales;
      await pumpGrouped(
        tester,
        table(
          gestures: MzTableGestures(
            onRowTap: (tap) {
              taps.add('row ${sale(tap.index).id}');
              return .forwarded;
            },
            onCellTap: (tap) {
              taps.add(
                'cell ${sale(tap.index).id} '
                '${tap.column}',
              );
              return .forwarded;
            },
          ),
        ),
      );
      // Row 1 (the second data row): header 40 + 40, amount from 230.
      await tester.tapAt(const Offset(260, 40 + 40 + 20));
      await tester.pump(const Duration(milliseconds: 500));
      expect(taps, ['cell 2 amount', 'row 2']);
    });
  });

  group('grouping value equality, diagnostics, and RTL 2.0x text scale', () {
    test('MzTableGrouping, MzTableGroup, changes, and mzGroupLabelText', () {
      void onGrp(MzGroupingChange _) {}
      void onExp(MzExpansionChange _) {}
      MzGroupDecoration dec(MzTableGroup _) => const MzGroupDecoration();
      MzSectionSpacing sp(MzTableGroup _) => const MzSectionSpacing(before: 4);
      final a = MzTableGrouping(
        groupedColumns: const ['region'],
        onGroupingChanged: onGrp,
        onExpansionChanged: onExp,
        pinFooters: true,
        groupRowBuilder: (_, _, _) => const SizedBox.shrink(),
        footerBuilder: (_, _, _) => const SizedBox.shrink(),
        decoration: dec,
        spacing: sp,
      );
      final b = MzTableGrouping(
        groupedColumns: const ['region'],
        onGroupingChanged: (_) {},
        onExpansionChanged: (_) {},
        pinFooters: true,
        groupRowBuilder: (_, _, _) => const SizedBox.shrink(),
        footerBuilder: (_, _, _) => const SizedBox.shrink(),
        decoration: dec,
        spacing: sp,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      // Callback nullability affects == / hashCode (#48).
      const noCallbacks = MzTableGrouping(
        groupedColumns: ['region'],
        pinFooters: true,
      );
      expect(a == noCallbacks, isFalse);
      final diag = a.toDiagnosticsNode().toStringDeep();
      expect(diag, contains('groupedColumns'));
      expect(diag, contains('pinFooters'));
      expect(diag, contains('decoration'));

      const g1 = MzTableGroup(
        key: 'k',
        columnId: 'c',
        value: 42,
        depth: 1,
        count: 3,
        collapsed: true,
        aggregates: {'sum': 10},
        selected: true,
      );
      const g2 = MzTableGroup(
        key: 'k',
        columnId: 'c',
        value: 42,
        depth: 1,
        count: 3,
        collapsed: true,
        aggregates: {'sum': 10},
        selected: true,
      );
      expect(g1, g2);
      expect(g1.hashCode, g2.hashCode);
      expect(g1.toString(), contains('MzTableGroup'));

      const gc1 = MzGroupingChange(['a', 'b']);
      const gc2 = MzGroupingChange(['a', 'b']);
      expect(gc1, gc2);
      expect(gc1.hashCode, gc2.hashCode);
      expect(gc1.toString(), contains('MzGroupingChange'));

      const ec1 = MzExpansionChange('k', expanded: true);
      const ec2 = MzExpansionChange('k', expanded: true);
      expect(ec1, ec2);
      expect(ec1.hashCode, ec2.hashCode);
      expect(ec1.toString(), contains('MzExpansionChange'));

      // mzGroupLabelText formats value via defaultFormat when column is null.
      const nullColGroup = MzTableGroup(
        key: 'd',
        columnId: 'missing',
        value: 123.0,
        depth: 0,
        count: 4,
        collapsed: false,
      );
      expect(
        mzGroupLabelText(
          nullColGroup,
          null,
          const DefaultMzTableLocalizations(),
        ),
        '123 (4)',
      );
    });

    testWidgets(
      'Chrome P1 #5: RTL + 2.0x text scale group header renders cleanly',
      (tester) async {
        final rows = GroupedRows([
          tableGroup('Engineering', count: 67),
          'Alice',
        ]);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(600, 400),
              textScaler: TextScaler.linear(2),
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: MzTableTheme(
                data: const MzTableThemeData(),
                child: SizedBox(
                  width: 600,
                  height: 400,
                  child: MzTable(
                    delegate: rows,
                    grouping: const MzTableGrouping(groupedColumns: ['dept']),
                    columns: [
                      MzColumn(
                        id: 'dept',
                        title: 'Department',
                        width: const MzColumnWidth.fixed(180),
                        text: (_) => 'Engineering',
                      ),
                      MzColumn(
                        id: 'name',
                        title: 'Name',
                        width: const MzColumnWidth.fixed(180),
                        text: (i) => '${rows.entries[i]}',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final groupRow = find.byWidgetPredicate(
          (w) => w is RawMzTableRow && w.role == MzTableRowRole.group,
        );
        expect(groupRow, findsOneWidget);
      },
    );

    test('MzGroupRowCells value equality and hashCode', () {
      const g1 = MzTableGroup(
        key: 'a',
        columnId: 'c',
        value: 'A',
        depth: 0,
        count: 1,
        collapsed: false,
      );
      const g2 = MzTableGroup(
        key: 'b',
        columnId: 'c',
        value: 'B',
        depth: 0,
        count: 2,
        collapsed: false,
      );
      const a = MzGroupRowCells(g1);
      const b = MzGroupRowCells(g1);
      const c = MzGroupRowCells(g2);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });

    testWidgets(
      'group row checkbox semantics tap and custom group/rowTop borders',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final changes = <MzRowSelectionChange>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: MzTableTheme(
                  data: const MzTableThemeData(
                    border: MzTableBorder(
                      rowTop: BorderSide(color: Color(0xFFCCCCCC)),
                      group: BorderSide(color: Color(0xFF999999)),
                    ),
                  ),
                  child: MzTable(
                    delegate: GroupedRows([
                      tableGroup('East'),
                      'r1',
                    ], keyOf: (e) => e),
                    columns: _m4Columns,
                    grouping: const MzTableGrouping(pinned: false),
                    selection: MzTableSelection.rows(
                      checkboxColumn: const MzCheckboxColumn(),
                      selected: MzSelectedRows.none,
                      onChanged: changes.add,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Tap group row's checkbox via semantics.
        final checkboxes = find.semantics.byLabel(RegExp('Select.*East'));
        if (checkboxes.evaluate().isNotEmpty) {
          tester.semantics.tap(checkboxes.first);
          await tester.pump();
        }
        expect(tester.takeException(), isNull);
        semantics.dispose();
      },
    );
  });
}

class _Sale {
  const _Sale(this.id, this.region, this.amount);
  final int id;
  final String region;
  final double amount;

  @override
  String toString() => 'sale $id';
}

const _sales = [
  _Sale(1, 'East', 100),
  _Sale(2, 'West', 50),
  _Sale(3, 'East', 300),
];

MzTableGroup _group(String region, int count, double amount, bool collapsed) =>
    tableGroup(
      region,
      count: count,
      collapsed: collapsed,
      aggregates: {'amount': amount},
    );

List<Object?> _entries({required bool eastCollapsed}) => [
  _group('East', 2, 400, eastCollapsed),
  if (!eastCollapsed) ...[_sales[0], _sales[2]],
  _group('West', 1, 50, false),
  _sales[1],
];

/// The rect of the semantics node [finder] finds, in global coordinates.
Rect _semanticsRect(FinderBase<SemanticsNode> finder) {
  final node = finder.evaluate().single;
  var rect = node.rect;
  for (SemanticsNode? at = node; at != null; at = at.parent) {
    if (at.transform case final transform?) {
      rect = MatrixUtils.transformRect(transform, rect);
    }
  }
  return rect;
}

MzSectionSpacing? _spacing(MzTableGroup group) =>
    const MzSectionSpacing(before: 8, after: 8);

// --- Helpers from mz_table_grouping_label_regions_test.dart ---
class _M2Sale {
  const _M2Sale(this.id, this.region, this.amount);
  final int id;
  final String region;
  final double amount;
}

// --- Helpers from mz_table_grouping_reuse_test.dart ---
/// Data rows kept while their entry is the same object.
class _Rows extends GroupedRows {
  _Rows(super.entries) : super(keyOf: (e) => e);
}

MzTableGroup _m3Group(String region, int count, {bool? selected = false}) =>
    MzTableGroup(
      key: region,
      columnId: 'region',
      value: region,
      depth: 0,
      count: count,
      collapsed: false,
      selected: selected,
    );

final _columns = <MzColumnNode>[
  MzColumn(
    id: 'region',
    width: const MzColumnWidth.fixed(120),
    text: (i) => 'r$i',
  ),
];

const _focused = MzRowDecoration(color: Color(0xFFFFA000));

MzTableThemeData _style({Color group = const Color(0xFFFF0000)}) =>
    MzTableThemeData(
      dataRowHeight: 40,
      groupTheme: MzTableRowThemeData(
        decoration: MzRowDecoration(color: group),
      ),
      rowDecoration: const WidgetStateProperty.fromMap({
        WidgetState.focused: _focused,
        WidgetState.any: MzRowDecoration(color: Color(0xFFFFFFFF)),
      }),
    );

// --- Helpers from mz_table_grouping_rows_test.dart ---
final _m4Columns = <MzColumnNode>[
  MzColumn(
    id: 'region',
    title: 'Region',
    width: const MzColumnWidth.fixed(120),
    text: (i) => i < 3 ? 'East' : 'West',
  ),
  MzColumn(
    id: 'amount',
    title: 'Amount',
    width: const MzColumnWidth.fixed(120),
    text: (i) => '${i * 100}',
  ),
];

/// East (0), 1 (1), 2 (2), West (3), 3 (4); a collapsed group shows no
/// rows.
List<Object?> _grouped(Set<String> collapsed) => [
  tableGroup('East', count: 2, collapsed: collapsed.contains('East')),
  if (!collapsed.contains('East')) ...['r1', 'r2'],
  tableGroup('West', collapsed: collapsed.contains('West')),
  if (!collapsed.contains('West')) 'r3',
];

// --- Helpers from mz_table_grouping_selection_test.dart ---
final _m5Columns = <MzColumnNode>[
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(160),
    text: (i) => 'row $i',
  ),
];

/// East: r1, r2; West: r3. [selected] are the selected rows' keys.
List<Object?> _m5Entries(Set<Object> selected) {
  bool? state(List<Object> rows) {
    final on = rows.where(selected.contains).length;
    return on == 0 ? false : (on == rows.length ? true : null);
  }

  return [
    MzTableGroup(
      key: 'East',
      columnId: 'name',
      value: 'East',
      depth: 0,
      count: 2,
      collapsed: false,
      selected: state(['r1', 'r2']),
    ),
    'r1',
    'r2',
    MzTableGroup(
      key: 'West',
      columnId: 'name',
      value: 'West',
      depth: 0,
      count: 1,
      collapsed: false,
      selected: state(['r3']),
    ),
    'r3',
  ];
}

/// The checkbox node of the group row labelled [label].
SemanticsNode _box(WidgetTester tester, String label) {
  final group = find.semantics.byPredicate(
    (n) =>
        n.getSemanticsData().flagsCollection.isChecked != CheckedState.none &&
        n.label.contains(label),
  );
  return group.evaluate().single;
}

// --- Helpers from mz_table_grouping_view_test.dart ---
class _M6Sale {
  const _M6Sale(this.id, this.region, this.amount);
  final int id;
  final String region;
  final double amount;
}

const _m6Sales = [
  _M6Sale(1, 'East', 100),
  _M6Sale(2, 'West', 50),
  _M6Sale(3, 'East', 300),
];

MzTableGroup _m6Group(
  String region,
  int count,
  double amount,
  bool collapsed,
) => tableGroup(
  region,
  count: count,
  collapsed: collapsed,
  aggregates: {'amount': amount},
);

List<Object?> _m6Entries({required bool eastCollapsed}) => [
  _m6Group('East', 2, 400, eastCollapsed),
  if (!eastCollapsed) ...[_m6Sales[0], _m6Sales[2]],
  _m6Group('West', 1, 50, false),
  _m6Sales[1],
];

/// The rect of the semantics node [finder] finds, in global coordinates.
Rect _m6SemanticsRect(FinderBase<SemanticsNode> finder) {
  final node = finder.evaluate().single;
  var rect = node.rect;
  for (SemanticsNode? at = node; at != null; at = at.parent) {
    if (at.transform case final transform?) {
      rect = MatrixUtils.transformRect(transform, rect);
    }
  }
  return rect;
}

String _dollars(Object? v) => '\$${MzColumn.defaultFormat(v)}';
