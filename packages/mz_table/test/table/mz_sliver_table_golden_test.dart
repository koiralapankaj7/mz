// The pictures of the sliver table: the scenes of the legacy
// test/legacy/core/mz_sliver_table_golden_test.dart on the new table, an
// MzSliverTable under a pinned SliverAppBar in a CustomScrollView, with a
// group row every 8 rows, the same size, fonts, theme, columns and rows:
//
//   * sliver_plain     the header under the app bar, zebra rows
//   * sliver_scrolled  scrolled down and sideways: the header pinned under
//                      the app bar, a group row stuck under the header, two
//                      leading pinned columns
//   * sliver_rtl       the scrolled table right to left
//
// The pictures in test/goldens/linux/table_sliver_*.png are the legacy
// ones (test/legacy/goldens/linux/), byte for byte: the new table draws
// these scenes pixel for pixel as legacy did.
//
// The legacy table stuck the delegate's group rows; the new one sticks
// group rows under its grouping (no grouping: every row an item), so the
// scene's group rows come from MzTableGrouping.groupRowBuilder.

@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';

import '../support/goldens.dart';
import '../support/grouped_rows.dart' show groupStartsOf;

const _size = Size(560, 360);

const _customers = ['Avery', 'Blake', 'Casey', 'Devon', 'Emery', 'Finley'];
const _cities = ['Toronto', 'Calgary', 'Ottawa', 'Halifax'];

String _id(int i) => '#${1000 + i}';
String _customer(int i) => _customers[i % _customers.length];
String _city(int i) => _cities[i % _cities.length];
String _amount(int i) => '\$${(i * 379) % 5000}.00';
String _note(int i) => 'Delivery ${i % 7 + 1}';

const _columns = <MzColumnNode>[
  MzColumn(
    id: 'id',
    title: 'Order',
    width: MzColumnWidth.fixed(80),
    pin: MzColumnPin.leading,
    text: _id,
  ),
  MzColumn(
    id: 'customer',
    title: 'Customer',
    width: MzColumnWidth.fixed(110),
    pin: MzColumnPin.leading,
    text: _customer,
  ),
  MzColumn(
    id: 'city',
    title: 'City',
    width: MzColumnWidth.fixed(120),
    text: _city,
  ),
  MzColumn(
    id: 'amount',
    title: 'Amount',
    width: MzColumnWidth.fixed(110),
    cellStyle: MzCellStyle(alignment: Alignment.centerRight),
    text: _amount,
  ),
  MzColumn(
    id: 'note',
    title: 'Note',
    width: MzColumnWidth.fixed(160),
    text: _note,
  ),
];

MzTableRowKind _kindAt(int i) =>
    i % 8 == 0 ? const MzTableRowKind.group(level: 0) : MzTableRowKind.row;

final List<int> _starts = groupStartsOf(80, _kindAt);

/// A group row every 8 rows.
final _delegate = MzTableBuilderDelegate(
  rowCount: 80,
  rowKey: (i) => i,
  rowKindAt: _kindAt,
  groupRowOf: (i) => _starts[i] < 0 ? null : _starts[i],
  groupAt: (i) => i % 8 == 0
      ? MzTableGroup(
          key: i,
          columnId: 'city',
          value: i,
          depth: 0,
          count: 7,
          collapsed: false,
        )
      : null,
);

Widget _groupRow(BuildContext context, int index, MzTableGroup group) =>
    ColoredBox(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: SizedBox(
        height: 28,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 8),
            child: Text('Group ${index ~/ 8 + 1}'),
          ),
        ),
      ),
    );

Future<void> _loadFonts() async {
  final bytes = File('example/assets/Roboto-Regular.ttf').readAsBytesSync();
  final loader = FontLoader('Roboto')
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}

Future<void> _pump(
  WidgetTester tester, {
  TextDirection direction = TextDirection.ltr,
  double down = 0,
  double sideways = 0,
}) async {
  tester.view
    ..physicalSize = _size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final vertical = ScrollController();
  final horizontal = ScrollController();
  addTearDown(vertical.dispose);
  addTearDown(horizontal.dispose);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      builder: MzMaterialTableTheme.builder,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF1565C0),
        fontFamily: 'Roboto',
      ),
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: CustomScrollView(
            controller: vertical,
            slivers: [
              const SliverAppBar(pinned: true, title: Text('Orders')),
              MzSliverTable(
                delegate: _delegate,
                columns: _columns,
                itemExtent: 32,
                grouping: const MzTableGrouping(groupRowBuilder: _groupRow),
                horizontalDetails: ScrollableDetails.horizontal(
                  controller: horizontal,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  vertical.jumpTo(down);
  await tester.pump();
  horizontal.jumpTo(sideways);
  await tester.pumpAndSettle();
}

void _golden(String name, Future<void> Function(WidgetTester) body) =>
    testGolden(name, of: () => find.byType(CustomScrollView), (tester) async {
      await _loadFonts();
      await body(tester);
    });

void main() {
  _golden('sliver_plain', _pump);
  _golden(
    'sliver_scrolled',
    (tester) => _pump(tester, down: 420, sideways: 120),
  );
  _golden(
    'sliver_rtl',
    (tester) =>
        _pump(tester, direction: TextDirection.rtl, down: 420, sideways: 120),
  );
}
