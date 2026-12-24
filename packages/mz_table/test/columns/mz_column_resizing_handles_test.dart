// The resize handles of the new table (MzColumnResizing.vicinity): one box
// over the table whose grab zones run down each resizable column's edge,
// header and rows. In the header a zone takes every pointer; in the rows
// only the mouse, and the rows under it are hit as well. The hover line,
// the drag indicator over the whole table, band-aware zones, and the
// zones' yields to the fill handle and an open editor. Ported from
// test/legacy/columns/mz_column_resize_handle_test.dart, _touch, _scroll,
// _scrolled_past, _row, _drag, mz_column_resize_overlay_test.dart (the
// theme's values are columns/mz_column_resizing_test.dart), the resize
// cases of
// test/legacy/header/mz_header_bands_edges_test.dart,
// test/legacy/editing/mz_table_editing_fill_resize_test.dart and
// test/legacy/editing/mz_table_editing_resize_zone_test.dart.

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column_resizing_handles.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart' show MzTextCache;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart'
    show MzTableScrollbarStrip;
import 'package:mz_table/src/table/mz_table_scope.dart';

import '../support/edit_harness.dart';
import '../support/fuzz_seeds.dart';
import '../support/table_harness.dart';

const _line = BorderSide(color: Color(0xff0000ff), width: 2);
const _drag = BorderSide(color: Color(0xffff00ff), width: 2);

/// Columns a..e, 100 wide (40..400), and the app that keeps their widths.
class _App {
  _App({
    this.vicinity,
    this.theme = const MzColumnResizeThemeData(),
    this.ids = const ['a', 'b', 'c', 'd', 'e'],
    this.pins = const {},
  });

  final MzResizeVicinity? vicinity;
  final MzColumnResizeThemeData theme;
  final List<String> ids;
  final Map<String, MzColumnPin> pins;
  final events = <MzColumnResizeEvent>[];
  final taps = <int>[];
  late List<MzColumnNode> columns = [
    for (final id in ids)
      MzColumn(
        id: id,
        title: id.toUpperCase(),
        pin: pins[id] ?? MzColumnPin.none,
        width: switch (pins[id]) {
          MzColumnPin.leading ||
          MzColumnPin.trailing => const MzColumnWidth.fixed(100),
          _ => const MzColumnWidth.resizable(
            100,
            minExtent: 40,
            maxExtent: 400,
          ),
        },
        text: (i) => '$id$i',
      ),
  ];

  Widget build({
    MzTableNavigation? navigation,
    MzTableSelection? selection,
    MzTableEditing? editing,
    MzTableController? controller,
  }) => StatefulBuilder(
    builder: (context, setState) => MzTable.builder(
      rowCount: 30,
      rowKey: (i) => i,
      columns: columns,
      controller: controller,
      navigation: navigation,
      selection: selection,
      editing: editing,
      gestures: MzTableGestures(
        onRowTap: (d) {
          taps.add(d.index);
          return .forwarded;
        },
      ),
      columnResizing: MzColumnResizing(
        vicinity: vicinity,
        theme: theme,
        onResize: (event) {
          events.add(event);
          if (event is MzColumnResizeEnd) {
            setState(() => columns = event.applyTo(columns));
          }
        },
      ),
    ),
  );

  double widthOf(Object id) =>
      (_leaves(columns).firstWhere((c) => c.id == id).width
              as MzResizableColumnWidth)
          .initial;
}

List<MzColumn> _leaves(List<MzColumnNode> nodes) => [
  for (final node in nodes)
    if (node is MzColumn)
      node
    else
      ..._leaves((node as MzColumnGroup).children),
];

/// The middle of data row [row], at x.
Offset _inRow(WidgetTester tester, int row, double x) =>
    Offset(x, tester.getRect(dataRow(row)).center.dy);

/// The middle of the header row, at x.
Offset _inHeader(WidgetTester tester, double x) =>
    Offset(x, tester.getRect(headerRow()).center.dy);

Future<void> _dragFrom(
  WidgetTester tester,
  Offset from,
  double dx, {
  PointerDeviceKind kind = PointerDeviceKind.mouse,
}) async {
  final gesture = await tester.startGesture(from, kind: kind);
  await gesture.moveBy(Offset(dx.sign * 20, 0));
  await tester.pump();
  await gesture.moveBy(Offset(dx - dx.sign * 20, 0));
  await tester.pump();
  await gesture.up();
  await tester.pump(kDoubleTapTimeout);
}

MouseCursor? _cursor() =>
    RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

Future<TestGesture> _mouseAt(WidgetTester tester, Offset at) async {
  final mouse = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
    pointer: 1,
  );
  addTearDown(mouse.removePointer);
  // Brought in away from every zone, then over [at]: it hovers there.
  await mouse.addPointer(location: const Offset(590, 390));
  await tester.pump();
  await mouse.moveTo(at);
  await tester.pump();
  return mouse;
}

Finder get _handles => find.byType(MzResizeHandles);

class _Fr extends DefaultMzTableLocalizations {
  const _Fr();
  @override
  String resizeColumn(String label) => 'Redimensionner $label';
  @override
  String columnWidth(int pixels) => 'largeur ${formatCount(pixels)}';
  @override
  String formatCount(int count) => '<$count>';
}

class _FrDelegate extends LocalizationsDelegate<MzTableLocalizations> {
  const _FrDelegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture<MzTableLocalizations>(const _Fr());
  @override
  bool shouldReload(_FrDelegate old) => false;
}

void main() {
  group('semantics', () {
    testWidgets('a resizable header cell carries its width, the steps and '
        'the keys that resize it', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = _App();
      await pumpTable(tester, app.build());
      // The column header node says the label; its resize node, inside
      // it, carries the accessible label, width, and resize steps.
      final header = find.semantics.byLabel('B').evaluate().single;
      expect(header.getSemanticsData().role, SemanticsRole.columnHeader);
      final resize = find.semantics.byPredicate(
        (n) => n.label == 'Alt+Left or Alt+Right resizes B',
      );
      var node = resize.evaluate().single;
      expect(node.parent, same(header));
      expect(node.label, isNotEmpty);
      expect(node.hint, isNot(node.label));
      expect(node.hint, isEmpty);
      expect(node.value, '100 pixels wide');
      expect(node.increasedValue, '116 pixels wide');
      expect(node.decreasedValue, '84 pixels wide');
      tester.semantics.performAction(resize, SemanticsAction.increase);
      await tester.pump();
      expect(app.widthOf('b'), 116);
      node = resize.evaluate().single;
      expect(node.value, '116 pixels wide');
      // The zones are no nodes: the table holds the header and data rows.
      expect(find.semantics.byLabel(RegExp('^Resize')), findsNothing);
      semantics.dispose();
    });

    testWidgets(
      'every resize slider has a non-empty label distinct from hint',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await pumpTable(tester, _App().build());
          final sliders = find.semantics
              .byPredicate((n) {
                final data = n.getSemanticsData();
                return data.hasAction(SemanticsAction.increase) ||
                    data.hasAction(SemanticsAction.decrease);
              })
              .evaluate()
              .toList();
          expect(sliders, isNotEmpty);
          for (final slider in sliders) {
            final data = slider.getSemanticsData();
            expect(data.label, isNotEmpty);
            expect(data.hint, isNot(data.label));
          }
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets('the strings come from MzTableLocalizations', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpTable(
        tester,
        Builder(
          builder: (context) => Localizations.override(
            context: context,
            delegates: const [_FrDelegate()],
            child: _App().build(),
          ),
        ),
      );
      final header = find.semantics.byLabel('B').evaluate().single;
      final node = find.semantics
          .byPredicate((n) => n.label == 'Redimensionner B')
          .evaluate()
          .single;
      expect(node.parent, same(header));
      expect(node.hint, isEmpty);
      expect(node.value, 'largeur <100>');
      expect(node.increasedValue, 'largeur <116>');
      semantics.dispose();
    });
  });

  testWidgets('a mouse resizes from a data row, the header too', (
    tester,
  ) async {
    final app = _App();
    await pumpTable(tester, app.build());
    // b's trailing edge is at x 200.
    await _dragFrom(tester, _inRow(tester, 3, 197), 30);
    expect(app.widthOf('b'), 130);
    await _dragFrom(tester, _inHeader(tester, 97), 20);
    expect(app.widthOf('a'), 120);
  });

  testWidgets('a finger takes a zone only in the header', (tester) async {
    final app = _App();
    await pumpTable(tester, app.build());
    // In a data row a swipe from the edge is the rows' (it scrolls).
    await _dragFrom(
      tester,
      _inRow(tester, 3, 197),
      30,
      kind: PointerDeviceKind.touch,
    );
    expect(app.widthOf('b'), 100);
    expect(app.events, isEmpty);
    await _dragFrom(
      tester,
      _inHeader(tester, 197),
      30,
      kind: PointerDeviceKind.touch,
    );
    expect(app.widthOf('b'), 130);
  });

  // Ported from test/legacy/columns/mz_column_resizing_test.dart (there a
  // timeline made the header taller; mz_timeline's mz_timeline_table_test
  // keeps that case).
  testWidgets('a finger takes a zone all down a header a column made '
      'taller', (tester) async {
    final app = _App(ids: const ['a', 'b']);
    app.columns = [
      ...app.columns,
      // A header cell that declares its height, as a timeline's does.
      MzColumn(
        id: 'tall',
        width: const MzColumnWidth.fixed(300),
        headerExtent: 72,
        headerBuilder: (_) => const SizedBox.expand(),
        text: (i) => '$i',
      ),
    ];
    await pumpTable(tester, app.build());
    // The column's header height makes the header taller than the
    // theme's header height: a press low in it is still the header's.
    final header = tester.getRect(headerRow());
    expect(header.height, greaterThan(60));
    await _dragFrom(
      tester,
      Offset(197, header.bottom - 4),
      30,
      kind: PointerDeviceKind.touch,
    );
    expect(app.widthOf('b'), 130);
  });

  testWidgets('header vicinity has no zone in the rows', (tester) async {
    final app = _App(vicinity: MzResizeVicinity.header);
    await pumpTable(tester, app.build());
    await _dragFrom(tester, _inRow(tester, 3, 197), 30);
    expect(app.widthOf('b'), 100);
    await _dragFrom(tester, _inHeader(tester, 197), 30);
    expect(app.widthOf('b'), 130);
  });

  // Ported from legacy's resize theme (MzColumnResizeThemeData.vicinity):
  // the vicinity the settings leave null is the theme's; theirs wins.
  testWidgets("the theme's vicinity applies when the settings give none", (
    tester,
  ) async {
    final app = _App(
      theme: const MzColumnResizeThemeData(vicinity: MzResizeVicinity.header),
    );
    await pumpTable(tester, app.build());
    await _dragFrom(tester, _inRow(tester, 3, 197), 30);
    expect(app.widthOf('b'), 100);
    await _dragFrom(tester, _inHeader(tester, 197), 30);
    expect(app.widthOf('b'), 130);

    final over = _App(
      vicinity: MzResizeVicinity.column,
      theme: const MzColumnResizeThemeData(vicinity: MzResizeVicinity.header),
    );
    await pumpTable(tester, over.build());
    await _dragFrom(tester, _inRow(tester, 3, 197), 30);
    expect(over.widthOf('b'), 130);
  });

  testWidgets('a finger grabs 24 px inside the edge, a mouse 12', (
    tester,
  ) async {
    final app = _App();
    await pumpTable(tester, app.build());
    await _dragFrom(
      tester,
      _inHeader(tester, 200 - 20),
      40,
      kind: PointerDeviceKind.touch,
    );
    expect(app.widthOf('b'), 140, reason: 'touch, 20 px inside the edge');
    // b's edge is now at 240.
    await _dragFrom(tester, _inHeader(tester, 240 - 20), 40);
    expect(app.widthOf('b'), 140, reason: 'a mouse there does not resize');
    await _dragFrom(tester, _inHeader(tester, 240 - 4), 40);
    expect(app.widthOf('b'), 180, reason: 'a mouse at the edge does');
  });

  testWidgets("a mouse press on a row's zone is the zone's: no row tap, no "
      'cursor, and the rows below are hit as well', (tester) async {
    final app = _App();
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpTable(
      tester,
      app.build(
        controller: controller,
        navigation: const MzTableNavigation.cells(),
        selection: const MzTableSelection.cells(),
      ),
    );
    final at = _inRow(tester, 3, 197);
    final result = HitTestResult();
    tester.binding.hitTestInView(result, at, tester.view.viewId);
    expect(
      result.path.where((entry) => entry.target is RenderMzTableRow),
      isNotEmpty,
    );
    final mouse = await _mouseAt(tester, at);
    await mouse.down(at);
    // Held past the row's tap-down deadline: the zone won at once.
    await tester.pump(const Duration(milliseconds: 300));
    await mouse.up();
    await tester.pump(kDoubleTapTimeout);
    expect(app.taps, isEmpty);
    expect(controller.cursor.value, isNull);
    expect(controller.range.ranges, isEmpty);
    // A drag there resizes and selects no cells.
    await _dragFrom(tester, at, 30);
    expect(app.widthOf('b'), 130);
    expect(controller.range.ranges, isEmpty);
    expect(app.taps, isEmpty);
    // Beside the zone a click still reaches the row.
    await mouse.down(_inRow(tester, 3, 150));
    await mouse.up();
    await tester.pump(kDoubleTapTimeout);
    expect(app.taps, [3]);
  });

  testWidgets('a click or a double click on a zone starts no resize; a '
      'double click fits', (tester) async {
    final app = _App();
    await pumpTable(tester, app.build());
    final at = _inRow(tester, 3, 197);
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pump(kDoubleTapTimeout * 2);
    expect(app.events, isEmpty);
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pump(kDoubleTapTimeout * 2);
    final end = app.events.single as MzColumnResizeEnd;
    expect(end.reason, MzColumnResizeReason.fit);
    expect(end.columnId, 'b');
    expect(app.widthOf('b'), lessThan(100));
  });

  testWidgets('wheels over a row zone scroll the table', (tester) async {
    final app = _App(ids: [for (var i = 0; i < 9; i++) 'c$i']);
    await pumpTable(tester, app.build());
    final at = _inRow(tester, 3, 197);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: at, scrollDelta: const Offset(0, 60)),
    );
    await tester.pump();
    expect(tester.getRect(dataRow(10)).top, lessThan(330));
    // Sideways: the zones pass under the pointer and the scroll goes on.
    for (var i = 0; i < 20; i++) {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: _inRow(tester, 5, 160),
          scrollDelta: const Offset(10, 0),
        ),
      );
      await tester.pump();
    }
    expect(cellRect(tester, headerRow(), 'c0')!.left, -200);
    expect(app.events, isEmpty);
  });

  testWidgets('scrolled sideways, a zone is where its edge shows', (
    tester,
  ) async {
    final app = _App(ids: [for (var i = 0; i < 9; i++) 'c$i']);
    await pumpTable(tester, app.build());
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: _inRow(tester, 5, 160),
        scrollDelta: const Offset(100, 0),
      ),
    );
    await tester.pump();
    // c2's trailing edge (300 unscrolled) is now at x 200.
    await _dragFrom(tester, _inRow(tester, 2, 197), 30);
    expect(app.widthOf('c2'), 130);
  });

  for (final direction in TextDirection.values) {
    testWidgets('a stuck scrolled-past column is resized at the edge it '
        'shows (${direction.name})', (tester) async {
      final app = _App(
        ids: ['a', 's', 'b', 'c', 'd', 'e', 'f'],
        pins: {'s': MzColumnPin.leadingWhenScrolledPast},
      );
      await pumpTable(tester, app.build(), direction: direction);
      final rtl = direction == TextDirection.rtl;
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: _inRow(tester, 5, 300),
          scrollDelta: Offset(rtl ? -200 : 200, 0),
        ),
      );
      await tester.pump();
      // s sticks at the start, 0..100 (500..600 right to left).
      final edge = rtl ? 503.0 : 97.0;
      await _dragFrom(tester, _inRow(tester, 4, edge), rtl ? -30 : 30);
      expect(app.widthOf('s'), 130);
    });
  }

  group('zones over pinned columns', () {
    // In 600: l 100 | a, b (body 100..500) | t 100.
    _App pinned() => _App(
      ids: ['l', 'a', 'b', 'x', 'y', 'z', 't'],
      pins: {'l': MzColumnPin.leading, 't': MzColumnPin.trailing},
    );

    testWidgets('an edge under the trailing pins keeps the part that shows', (
      tester,
    ) async {
      final app = pinned();
      await pumpTable(tester, app.build());
      // y's edge is at 500 + ... : drag x (edge 400) to 402, then y.
      await _dragFrom(tester, _inRow(tester, 2, 397), 2);
      expect(app.widthOf('x'), 102);
      // y's edge (502) is 2 px under the trailing pin; its zone shows up
      // to 500.
      await _dragFrom(tester, _inRow(tester, 2, 497), -40);
      expect(app.widthOf('y'), 60);
    });

    testWidgets('a zone never reaches over the leading pins', (tester) async {
      final app = pinned();
      await pumpTable(tester, app.build());
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: _inRow(tester, 5, 300),
          scrollDelta: const Offset(98, 0),
        ),
      );
      await tester.pump();
      // a's edge 2 px into the body: its zone would reach back to 90.
      await _dragFrom(tester, _inRow(tester, 2, 97), 40);
      expect(app.widthOf('a'), 100);
      await _dragFrom(tester, _inRow(tester, 2, 101), 40);
      expect(app.widthOf('a'), 140);
    });
  });

  testWidgets('a mouse dragging a zone keeps the resize cursor until '
      'released', (tester) async {
    final app = _App();
    await pumpTable(tester, app.build());
    final at = _inRow(tester, 3, 197);
    final mouse = await _mouseAt(tester, at);
    expect(_cursor(), SystemMouseCursors.resizeColumn);
    await mouse.down(at);
    await tester.pump();
    await mouse.moveBy(const Offset(8, 0));
    expect(_cursor(), SystemMouseCursors.resizeColumn);
    await tester.pump();
    // Far from the edge (b at its minimum), the drag keeps the cursor.
    await mouse.moveBy(const Offset(-150, 60));
    await tester.pump();
    expect(_cursor(), SystemMouseCursors.resizeColumn);
    await mouse.up();
    await tester.pump(kDoubleTapTimeout);
    expect(app.widthOf('b'), 40);
    await mouse.moveTo(_inRow(tester, 3, 150));
    await tester.pump();
    expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
  });

  group('lines', () {
    testWidgets('the hover line runs down the whole column', (tester) async {
      final app = _App(
        theme: const MzColumnResizeThemeData(hoverIndicator: _line),
      );
      await pumpTable(tester, app.build());
      expect(_handles, isNot(paints..line()));
      final mouse = await _mouseAt(tester, _inRow(tester, 3, 197));
      expect(
        _handles,
        paints..line(p1: const Offset(199, 0), p2: const Offset(199, 400)),
      );
      await mouse.moveTo(_inRow(tester, 3, 150));
      await tester.pump();
      expect(_handles, isNot(paints..line()));
    });

    testWidgets('in header vicinity the hover line is the header', (
      tester,
    ) async {
      final app = _App(
        vicinity: MzResizeVicinity.header,
        theme: const MzColumnResizeThemeData(hoverIndicator: _line),
      );
      await pumpTable(tester, app.build());
      await _mouseAt(tester, _inHeader(tester, 197));
      final header = tester.getRect(headerRow());
      expect(
        _handles,
        paints..line(p1: const Offset(199, 0), p2: Offset(199, header.bottom)),
      );
    });

    testWidgets('BorderSide.none hides the hover line', (tester) async {
      final app = _App(
        theme: const MzColumnResizeThemeData(hoverIndicator: BorderSide.none),
      );
      await pumpTable(tester, app.build());
      await _mouseAt(tester, _inHeader(tester, 197));
      expect(_cursor(), SystemMouseCursors.resizeColumn);
      expect(_handles, isNot(paints..line()));
    });

    testWidgets('the drag indicator runs down the whole table while '
        'resizing', (tester) async {
      final app = _App(
        theme: const MzColumnResizeThemeData(
          hoverIndicator: BorderSide.none,
          indicator: _drag,
        ),
      );
      await pumpTable(tester, app.build());
      final gesture = await tester.startGesture(
        _inHeader(tester, 197),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();
      expect(
        _handles,
        paints..line(
          p1: const Offset(230, 0),
          p2: const Offset(230, 400),
          color: _drag.color,
        ),
      );
      await gesture.up();
      await tester.pump(kDoubleTapTimeout);
      expect(_handles, isNot(paints..line()));
    });
  });

  group('band-aware zones (spanned bands)', () {
    // A[a1, A1[a2]] | B[b1, b2]: a2's edge (200) closes A1 and A; a1's
    // (100) only its own cell; b1's (300) is inside B.
    List<MzColumnNode> columns(double Function(String) widthOf) {
      MzColumn leaf(String id) => MzColumn(
        id: id,
        title: id,
        width: MzColumnWidth.resizable(widthOf(id), minExtent: 40),
        text: (i) => '$id$i',
      );
      return [
        MzColumnGroup(
          id: 'A',
          label: 'A',
          children: [
            leaf('a1'),
            MzColumnGroup(id: 'A1', label: 'A1', children: [leaf('a2')]),
          ],
        ),
        MzColumnGroup(id: 'B', label: 'B', children: [leaf('b1'), leaf('b2')]),
      ];
    }

    Future<Map<String, double>> pump(WidgetTester tester) async {
      final widths = <String, double>{};
      double widthOf(String id) => widths[id] ?? 100;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) => MzTable.builder(
            rowCount: 5,
            columns: columns(widthOf),
            columnResizing: MzColumnResizing(
              theme: const MzColumnResizeThemeData(
                hoverIndicator: _line,
                indicator: _drag,
              ),
              onResize: (event) {
                if (event is! MzColumnResizeEnd) return;
                setState(() {
                  for (final MapEntry(:key, :value) in event.widths.entries) {
                    widths[key as String] = value;
                  }
                });
              },
            ),
          ),
        ),
        theme: const MzTableThemeData(
          dataRowHeight: 30,
          headerCellTheme: MzTableHeaderCellThemeData(
            bandLayout: MzBandLayout.spanned,
          ),
        ),
      );
      return widths;
    }

    /// The tops of the three header rows (two bands, the leaves).
    List<double> tops(WidgetTester tester) => [
      for (final row in rowsOf(tester))
        if (row.role != MzTableRowRole.data) row.localToGlobal(Offset.zero).dy,
    ];

    testWidgets('a zone and its lines start at the top of the outermost '
        'cell ending at its edge', (tester) async {
      await pump(tester);
      final top = tops(tester);
      expect(top, hasLength(3));
      final mouse = await _mouseAt(tester, _inRow(tester, 2, 298));
      expect(
        _handles,
        paints..line(p1: Offset(299, top[2]), p2: const Offset(299, 240)),
      );
      await mouse.moveTo(_inRow(tester, 2, 98));
      await tester.pump();
      expect(
        _handles,
        paints..line(p1: Offset(99, top[1]), p2: const Offset(99, 240)),
      );
      await mouse.moveTo(_inRow(tester, 2, 198));
      await tester.pump();
      expect(
        _handles,
        paints..line(p1: Offset(199, top[0]), p2: const Offset(199, 240)),
      );
      // Over A, above a1's cell, a1's edge is no grab zone.
      await mouse.moveTo(Offset(98, top[0] + 5));
      await tester.pump();
      expect(_handles, isNot(paints..line()));
      expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
    });

    testWidgets('the drag indicator starts there too', (tester) async {
      final widths = await pump(tester);
      final top = tops(tester);
      final gesture = await tester.startGesture(
        _inRow(tester, 2, 298),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump();
      expect(solutionOf(tester).widthById['b1'], 130);
      expect(
        _handles,
        paints
          ..line()
          ..line(
            p1: Offset(330, top[2]),
            p2: const Offset(330, 240),
            color: _drag.color,
          ),
      );
      await gesture.up();
      await tester.pump(kDoubleTapTimeout);
      expect(widths['b1'], 130);
    });
  });

  testWidgets(
    'level bands start interior column zones below merged group headers',
    (tester) async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 5,
          columns: [
            MzColumnGroup(
              id: 'A',
              label: 'A',
              children: [
                for (final id in ['a1', 'a2'])
                  MzColumn(
                    id: id,
                    title: id,
                    width: const MzColumnWidth.resizable(100),
                  ),
              ],
            ),
          ],
          columnResizing: MzColumnResizing(
            theme: const MzColumnResizeThemeData(hoverIndicator: _line),
            onResize: (_) {},
          ),
        ),
      );
      final headerTop = tester.getTopLeft(headerRow()).dy;
      final bottom = tester.getSize(find.byType(MzResizeHandles)).height;
      // Interior column a1 starts below merged group A.
      final mouse = await _mouseAt(tester, _inRow(tester, 2, 98));
      expect(
        _handles,
        paints..line(p1: Offset(99, headerTop), p2: Offset(99, bottom)),
      );
      // Group's trailing column a2 starts at top of A (y=0).
      await mouse.moveTo(_inRow(tester, 2, 198));
      await tester.pump();
      expect(
        _handles,
        paints..line(p1: const Offset(199, 0), p2: Offset(199, bottom)),
      );
    },
  );

  group('zones yield', () {
    testWidgets('to the fill handle: a drag from it fills, it does not '
        'resize', (tester) async {
      final fills = <MzCellFill>[];
      final app = _App();
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpTable(
        tester,
        app.build(
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          editing: MzTableEditing(onFill: fills.add),
        ),
      );
      controller.range
        ..startRange(1, 'a')
        ..extendRange(2, 'b');
      await tester.pump();
      final corner =
          cellRect(tester, dataRow(2), 'b')!.bottomRight - const Offset(1, 1);
      final mouse = await tester.startGesture(
        corner,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await mouse.moveTo(corner + const Offset(0, 20));
      await tester.pump();
      await mouse.moveTo(cellCenterOf(tester, 5, 'b') + const Offset(45, 0));
      await tester.pump();
      await mouse.up();
      await tester.pumpAndSettle();
      expect((fills.length, app.widthOf('b')), (1, 100.0));
    });

    for (final rtl in [false, true]) {
      testWidgets('to an open editor: a click near its end keeps the edit '
          "open${rtl ? ' (RTL)' : ''}", (tester) async {
        final app = _App();
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpTable(
          tester,
          app.build(
            controller: controller,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(editorFor: (_) => textEditor),
          ),
          direction: rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        controller.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 1,
          column: 'b',
          active: true,
        );
        await tester.pump();
        await tester.pump();
        final editor = find.byType(EditableText);
        expect(editor, findsOneWidget);
        final cell = cellRect(tester, dataRow(1), 'b')!;
        final end = rtl ? cell.left + 3 : cell.right - 3;
        final mouse = await _mouseAt(tester, Offset(end, cell.center.dy));
        expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
        await mouse.down(Offset(end, cell.center.dy));
        await tester.pump(const Duration(milliseconds: 20));
        await mouse.up();
        await tester.pumpAndSettle();
        expect(controller.cursor.value?.active, isTrue);
        expect(editor, findsOneWidget);
        expect(app.events, isEmpty);
        // The column's edge in another row still resizes.
        await _dragFrom(
          tester,
          Offset(end, cell.center.dy + 90),
          rtl ? -40 : 40,
        );
        expect(app.widthOf('b'), 140);
      });
    }

    testWidgets("not to the cursor's painted cell: a press at its end "
        'resizes, as legacy', (tester) async {
      final app = _App();
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpTable(
        tester,
        app.build(
          controller: controller,
          navigation: const MzTableNavigation.cells(),
        ),
      );
      controller.cursor.value = const MzCellPosition(
        row: 1,
        rowKey: 1,
        column: 'b',
        active: true,
      );
      await tester.pump();
      final cell = cellRect(tester, dataRow(1), 'b')!;
      final end = Offset(cell.right - 3, cell.center.dy);
      await _mouseAt(tester, end);
      expect(_cursor(), SystemMouseCursors.resizeColumn);
      await _dragFrom(tester, end, 40);
      expect(app.widthOf('b'), 140);
    });

    testWidgets('to the horizontal scrollbar: a drag on it at an edge '
        'scrolls the columns', (tester) async {
      final app = _App(ids: const ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']);
      await pumpTable(
        tester,
        app.build(),
        theme: const MzTableThemeData(
          dataRowHeight: 30,
          scrollbars: MzTableScrollbars(
            thumbVisibility: true,
            trackVisibility: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final strip = tester.getRect(find.byType(MzTableScrollbarStrip));
      final edge = Offset(200 - 3, strip.bottom - 4);
      await _mouseAt(tester, edge);
      expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
      final before = cellRect(tester, headerRow(), 'a')!.left;
      final gesture = await tester.startGesture(
        edge,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      await gesture.moveBy(const Offset(60, 0));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(app.events, isEmpty);
      expect(cellRect(tester, headerRow(), 'a')!.left, lessThan(before));
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });

  group('merged headers (levels) and merged body cells', () {
    testWidgets(
      'levels band layout does not trigger or paint resize lines inside a '
      'merged column group header',
      (tester) async {
        final widths = <String, double>{};
        double widthOf(String id) => widths[id] ?? 100;
        MzColumn leaf(String id) => MzColumn(
          id: id,
          title: id,
          width: MzColumnWidth.resizable(widthOf(id), minExtent: 40),
          text: (i) => '$id$i',
        );
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              rowCount: 4,
              columns: [
                MzColumnGroup(
                  id: 'G',
                  label: 'Merged Group',
                  children: [leaf('c1'), leaf('c2'), leaf('c3')],
                ),
                leaf('c4'),
              ],
              columnResizing: MzColumnResizing(
                theme: const MzColumnResizeThemeData(
                  hoverIndicator: _line,
                  indicator: _drag,
                ),
                onResize: (event) {
                  if (event is! MzColumnResizeEnd) return;
                  setState(() {
                    for (final MapEntry(:key, :value) in event.widths.entries) {
                      widths[key as String] = value;
                    }
                  });
                },
              ),
            ),
          ),
          theme: const MzTableThemeData(
            dataRowHeight: 30,
            bandTheme: MzTableRowThemeData(height: 30),
            headerCellTheme: MzTableHeaderCellThemeData(
              bandLayout: MzBandLayout.levels,
            ),
          ),
        );

        final bandTop = rowsOf(
          tester,
          role: MzTableRowRole.band,
        ).single.localToGlobal(Offset.zero).dy;
        final headerTop = tester.getTopLeft(headerRow()).dy;
        final bottom = tester.getSize(_handles).height;

        // Inside the merged group header 'G' at c1's edge (x=98, y=15):
        // no resize cursor, no hover line.
        final mouse = await _mouseAt(tester, Offset(98, bandTop + 15));
        expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
        expect(_handles, isNot(paints..line()));

        // At c1's leaf header edge (x=98, y=headerTop+15): resize activates,
        // and the hover line starts at headerTop (below 'G'), NOT bandTop.
        await mouse.moveTo(Offset(98, headerTop + 15));
        await tester.pump();
        expect(_cursor(), SystemMouseCursors.resizeColumn);
        expect(
          _handles,
          paints..line(p1: Offset(99, headerTop), p2: Offset(99, bottom)),
        );

        // At c3's edge (x=298, the trailing end of 'G'): hovering inside the
        // band row DOES activate resize and paints from bandTop (y=0).
        await mouse.moveTo(Offset(298, bandTop + 15));
        await tester.pump();
        expect(_cursor(), SystemMouseCursors.resizeColumn);
        expect(
          _handles,
          paints..line(p1: Offset(299, bandTop), p2: Offset(299, bottom)),
        );
      },
    );

    testWidgets(
      'merged body cells suppress resize hit testing in interior whitespace '
      'and segment hover/drag lines around merged rows while keeping start '
      'and end edges resizable',
      (tester) async {
        final widths = <String, double>{};
        double widthOf(String id) => widths[id] ?? 80;
        final ids = ['c0', 'c1', 'c2', 'c3', 'c4'];
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              rowCount: 4,
              columns: [
                for (final id in ids)
                  MzColumn(
                    id: id,
                    title: id,
                    width: MzColumnWidth.resizable(widthOf(id), minExtent: 40),
                    text: (i) => '$id-$i',
                  ),
              ],
              // Row 1 merges c1, c2, c3 (columns 1..3).
              mergedCells: MzMergedCells(
                columnSpan: (row, col) => row == 1 && col.id == 'c1' ? 3 : 1,
              ),
              columnResizing: MzColumnResizing(
                theme: const MzColumnResizeThemeData(
                  hoverIndicator: _line,
                  indicator: _drag,
                ),
                onResize: (event) {
                  if (event is! MzColumnResizeEnd) return;
                  setState(() {
                    for (final MapEntry(:key, :value) in event.widths.entries) {
                      widths[key as String] = value;
                    }
                  });
                },
              ),
            ),
          ),
          size: const Size(450, 220),
        );

        final row0 = tester.getRect(dataRow(0));
        final row1 = tester.getRect(dataRow(1));
        final bottom = tester.getSize(_handles).height;

        // 1) Interior whitespace of merged cell (row 1, c1 edge at x=160 and
        // c2 edge at x=240): no resize cursor, no hover line, drag does not
        // resize.
        final mouse = await _mouseAt(tester, Offset(158, row1.center.dy));
        expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
        expect(_handles, isNot(paints..line()));

        await mouse.moveTo(Offset(238, row1.center.dy));
        await tester.pump();
        expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
        expect(_handles, isNot(paints..line()));

        // 2) Beginning of merged cell (c0 edge at x=80) and end of merged
        // cell (c3 edge at x=320) DO trigger resize on row 1 and draw a
        // continuous full-height line.
        await mouse.moveTo(Offset(78, row1.center.dy));
        await tester.pump();
        expect(_cursor(), SystemMouseCursors.resizeColumn);
        expect(
          _handles,
          paints..line(p1: const Offset(79, 0), p2: Offset(79, bottom)),
        );

        await mouse.moveTo(Offset(318, row1.center.dy));
        await tester.pump();
        expect(_cursor(), SystemMouseCursors.resizeColumn);
        expect(
          _handles,
          paints..line(p1: const Offset(319, 0), p2: Offset(319, bottom)),
        );

        // 3) Hovering c1's edge on non-merged row 0 (x=158) activates resize
        // and segments the hover line cleanly AROUND merged row 1 (0..row1.top
        // and row1.bottom..bottom), never painting across row 1.
        await mouse.moveTo(Offset(158, row0.center.dy));
        await tester.pump();
        expect(_cursor(), SystemMouseCursors.resizeColumn);
        expect(
          _handles,
          paints
            ..line(p1: const Offset(159, 0), p2: Offset(159, row1.top))
            ..line(p1: Offset(159, row1.bottom), p2: Offset(159, bottom)),
        );

        // 4) Dragging c1 from row 0 also segments the active drag indicator
        // around merged row 1.
        final drag = await tester.startGesture(
          Offset(158, row0.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveBy(const Offset(20, 0));
        await tester.pump();
        expect(
          _handles,
          paints
            ..line(p1: const Offset(179, 0), p2: Offset(179, row1.top))
            ..line(p1: Offset(179, row1.bottom), p2: Offset(179, bottom))
            ..line(p1: const Offset(180, 0), p2: Offset(180, row1.top))
            ..line(p1: Offset(180, row1.bottom), p2: Offset(180, bottom)),
        );
        await drag.up();
        await tester.pump(kDoubleTapTimeout);
        expect(widthOf('c1'), 100);
      },
    );

    testWidgets(
      'full-width custom rows and open detail panels suppress resize trigger '
      'and segment resize lines around them',
      (tester) async {
        final widths = <String, double>{};
        double widthOf(String id) => widths[id] ?? 100;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              columns: [
                for (final id in ['a', 'b', 'c'])
                  MzColumn(
                    id: id,
                    title: id,
                    width: MzColumnWidth.resizable(widthOf(id), minExtent: 40),
                    text: (i) => '$id$i',
                  ),
              ],
              rowDetails: MzRowDetails(
                expanded: const {0},
                builder: (_, index) => const SizedBox(
                  height: 50,
                  child: Center(child: Text('detail-0')),
                ),
              ),
              columnResizing: MzColumnResizing(
                theme: const MzColumnResizeThemeData(hoverIndicator: _line),
                onResize: (event) {
                  if (event is! MzColumnResizeEnd) return;
                  setState(() {
                    for (final MapEntry(:key, :value) in event.widths.entries) {
                      widths[key as String] = value;
                    }
                  });
                },
              ),
            ),
          ),
          size: const Size(360, 220),
        );

        final detail = tester.getRect(find.text('detail-0'));
        final row0 = tester.getRect(dataRow(0));
        final row1 = tester.getRect(dataRow(1));
        final bottom = tester.getSize(_handles).height;

        // Inside the open detail panel at column a's edge (x=98): no resize.
        final mouse = await _mouseAt(tester, Offset(98, detail.center.dy));
        expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
        expect(_handles, isNot(paints..line()));

        // Hovering column a's edge on row 0 segments around the detail panel
        // [row0.bottom .. row1.top].
        await mouse.moveTo(Offset(98, row0.center.dy));
        await tester.pump();
        expect(_cursor(), SystemMouseCursors.resizeColumn);
        expect(
          _handles,
          paints
            ..line(p1: const Offset(99, 0), p2: Offset(99, row0.bottom))
            ..line(p1: Offset(99, row1.top), p2: Offset(99, bottom)),
        );
      },
    );

    testWidgets(
      'body column trailing edge tucked behind a trailing pinned column does '
      'not paint a resize line over the trailing pin',
      (tester) async {
        // Viewport 300 wide: body columns a(100), b(100), c(100) + trailing
        // pinned t(100). plainEnd = 200. Scroll horizontally by 95px so
        // c=[105,205]: c's trailing edge (205) is tucked 5px behind trailing
        // pin t=[200,300].
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 3,
            horizontalDetails: ScrollableDetails.horizontal(
              controller: horizontal,
            ),
            columns: const [
              MzColumn(
                id: 'a',
                title: 'A',
                width: MzColumnWidth.resizable(100, minExtent: 40),
              ),
              MzColumn(
                id: 'b',
                title: 'B',
                width: MzColumnWidth.resizable(100, minExtent: 40),
              ),
              MzColumn(
                id: 'c',
                title: 'C',
                width: MzColumnWidth.resizable(100, minExtent: 40),
              ),
              MzColumn(
                id: 't',
                title: 'T',
                pin: MzColumnPin.trailing,
                width: MzColumnWidth.fixed(100),
              ),
            ],
            columnResizing: MzColumnResizing(
              theme: const MzColumnResizeThemeData(hoverIndicator: _line),
              onResize: (_) {},
            ),
          ),
          size: const Size(300, 200),
        );
        horizontal.jumpTo(95);
        await tester.pump();
        // Hover at x = 197 (inside c's visible grab strip left of trailing pin
        // t): resize line must NOT paint over trailing pin t at x = 205.
        final mouse = await _mouseAt(tester, _inHeader(tester, 197));
        expect(_handles, isNot(paints..line()));
        // Now scroll by 100 so c's trailing edge is exactly at 200 (visible).
        horizontal.jumpTo(100);
        await tester.pump();
        await mouse.moveTo(_inHeader(tester, 197));
        await tester.pump();
        expect(_handles, paints..line());
      },
    );

    testWidgets(
      'filter row controls yield pointer clicks instead of starting resize',
      (tester) async {
        var tapped = 0;
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 3,
            columns: const [
              MzColumn(
                id: 'a',
                title: 'A',
                filterKind: MzFilterInputKind.text,
                width: MzColumnWidth.resizable(100, minExtent: 40),
              ),
              MzColumn(
                id: 'b',
                title: 'B',
                width: MzColumnWidth.resizable(100, minExtent: 40),
              ),
            ],
            filtering: MzTableFiltering(
              onChanged: (_) {},
              inputBuilder: (context, field) => Align(
                alignment: Alignment.centerRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => tapped++,
                  child: const SizedBox(
                    width: 16,
                    height: 30,
                    child: Icon(Icons.arrow_drop_down),
                  ),
                ),
              ),
            ),
            columnResizing: MzColumnResizing(
              vicinity: MzResizeVicinity.column,
              onResize: (_) {},
            ),
          ),
          size: const Size(300, 200),
        );
        final icon = tester.getRect(find.byIcon(Icons.arrow_drop_down));
        // Right edge of filter control sits inside column a's 12px resize zone.
        final tapAt = Offset(icon.right - 2, icon.center.dy);
        final mouse = await _mouseAt(tester, tapAt);
        expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
        await mouse.down(tapAt);
        await mouse.up();
        await tester.pumpAndSettle();
        expect(tapped, 1);
      },
    );

    testWidgets(
      'MzRowEditors.all yields pointer clicks on non-active edited cells',
      (tester) async {
        var bTapped = 0;
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 3,
            rowKey: (i) => i,
            controller: controller,
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                width: const MzColumnWidth.resizable(100, minExtent: 40),
                text: (i) => 'a$i',
                editor: (context, cell, draft) => const SizedBox.expand(),
              ),
              MzColumn(
                id: 'b',
                title: 'B',
                width: const MzColumnWidth.resizable(100, minExtent: 40),
                text: (i) => 'b$i',
                editor: (context, cell, draft) => Align(
                  alignment: Alignment.centerRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => bTapped++,
                    child: const SizedBox(
                      key: ValueKey('b-trail'),
                      width: 16,
                      height: 30,
                    ),
                  ),
                ),
              ),
            ],
            editing: MzTableEditing(
              mode: MzEditMode.row,
              rowEditors: MzRowEditors.all,
              onEdit: (_) {},
            ),
            columnResizing: MzColumnResizing(
              vicinity: MzResizeVicinity.column,
              onResize: (_) {},
            ),
          ),
          size: const Size(300, 200),
        );
        // Open editing on row 0, column 'a' so column 'b' is a non-active open
        // row editor.
        controller.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'a',
          active: true,
        );
        await tester.pump();
        final bTrail = tester.getRect(find.byKey(const ValueKey('b-trail')));
        final tapAt = Offset(bTrail.right - 2, bTrail.center.dy);
        final mouse = await _mouseAt(tester, tapAt);
        expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
        await mouse.down(tapAt);
        await mouse.up();
        await tester.pumpAndSettle();
        expect(bTapped, 1);
      },
    );

    testWidgets(
      'autoHeight bands align resize zone and hover line to laid-out heights',
      (tester) async {
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 3,
            header: const MzTableHeader(autoHeight: true),
            columns: const [
              MzColumnGroup(
                id: 'G',
                label: 'Very long group title that wraps onto multiple lines',
                children: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: MzColumnWidth.resizable(60, minExtent: 40),
                  ),
                  MzColumn(
                    id: 'b',
                    title: 'B',
                    width: MzColumnWidth.resizable(60, minExtent: 40),
                  ),
                ],
              ),
            ],
            columnResizing: MzColumnResizing(
              vicinity: MzResizeVicinity.header,
              theme: const MzColumnResizeThemeData(hoverIndicator: _line),
              onResize: (_) {},
            ),
          ),
          theme: const MzTableThemeData(
            bandTheme: MzTableRowThemeData(height: 24),
            headerTheme: MzTableRowThemeData(height: 30),
            headerCellTheme: MzTableHeaderCellThemeData(
              bandLayout: MzBandLayout.spanned,
            ),
          ),
          size: const Size(200, 320),
        );
        final band = rowsOf(tester)
            .firstWhere((r) => r.role == MzTableRowRole.band);
        final leaf = rowsOf(tester)
            .firstWhere((r) => r.role == MzTableRowRole.header);
        // Band grew taller than the declared 24px.
        expect(band.size.height, greaterThan(24));
        final leafTop = leaf.localToGlobal(Offset.zero).dy;
        final leafBottom = leafTop + leaf.size.height;
        // Hover column a's edge (x=58) inside the grown band (above leafTop):
        // must NOT trigger resize because group G spans a+b.
        final mouse = await _mouseAt(tester, Offset(58, leafTop - 4));
        expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
        // Hover column a's edge inside the leaf row (below leafTop):
        // hover line must start at laid-out leafTop and end at leafBottom.
        await mouse.moveTo(Offset(58, leafTop + 4));
        await tester.pump();
        expect(_cursor(), SystemMouseCursors.resizeColumn);
        expect(
          _handles,
          paints..line(p1: Offset(59, leafTop), p2: Offset(59, leafBottom)),
        );
      },
    );

    testWidgets(
      'right-click does not stick resize handle, hover clears on exit/unmount, '
      'and narrow column handle does not bleed into fixed neighbor',
      (tester) async {
        final events = <MzColumnResizeEvent>[];
        var resizable = true;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 3,
                columns: [
                  MzColumn(
                    id: 'fixed',
                    title: 'Fixed',
                    width: const MzColumnWidth.fixed(100),
                    actions: const {},
                    text: (i) => 'f$i',
                  ),
                  MzColumn(
                    id: 'narrow',
                    title: 'N',
                    width: const MzColumnWidth.resizable(16, minExtent: 10),
                    text: (i) => 'n$i',
                  ),
                  MzColumn(
                    id: 'wide',
                    title: 'Wide',
                    width: const MzColumnWidth.resizable(150),
                    text: (i) => 'w$i',
                  ),
                ],
                columnResizing: resizable
                    ? MzColumnResizing(onResize: events.add)
                    : null,
              );
            },
          ),
        );
        // Right-click on the narrow handle must not lock _pressed/_heldMouse.
        await tester.tapAt(
          const Offset(115, 15),
          buttons: kSecondaryMouseButton,
        );
        await tester.pump();
        expect(events, isEmpty);

        // Hover over fixed column's right edge (x=99, inside fixed 0..100):
        // narrow column (100..116) must NOT bleed backward into fixed (99).
        final mouse = await _mouseAt(tester, const Offset(99, 15));
        expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));

        // Hover over narrow column's right edge (x=115): shows hover guide.
        await mouse.moveTo(const Offset(115, 60));
        await tester.pump();
        expect(_cursor(), SystemMouseCursors.resizeColumn);
        final handlesRo = tester.renderObject<RenderMzResizeHandles>(_handles);
        expect(handlesRo.toStringDeep(), contains('hovered: narrow'));

        // Turning columnResizing off clears hover guide cleanly (Chrome #12).
        rebuild(() => resizable = false);
        await tester.pump();
        expect(_handles, findsNothing);

        // Re-enable and dispose without touching a handle (_gestures == null).
        rebuild(() => resizable = true);
        await tester.pump();
        expect(_handles, findsOneWidget);
      },
    );

    testWidgets('an edge under another pinned column takes no press', (
      tester,
    ) async {
      final resizes = <MzColumnResizeEvent>[];
      final sorted = <Object>[];
      // The pins are wider than the table: t covers l from 150 on.
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 4,
          columns: [
            for (final (id, pin) in [
              ('l', MzColumnPin.leading),
              ('t', MzColumnPin.trailing),
            ])
              MzColumn(
                id: id,
                title: id,
                pin: pin,
                width: const MzColumnWidth.resizable(250),
                text: (i) => '$id$i',
              ),
          ],
          columnResizing: MzColumnResizing(onResize: resizes.add),
          sorting: MzTableSorting(
            sortKeys: const [],
            onSort: (change) => sorted.add(change.columnId),
          ),
        ),
        size: const Size(400, 400),
      );
      await _mouseAt(tester, const Offset(248, 20));
      expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
      await tester.tapAt(const Offset(248, 20));
      await tester.pump(kDoubleTapTimeout);
      expect(sorted, ['t']);
      for (final y in [20.0, 72.0]) {
        await tester.dragFrom(
          Offset(248, y),
          const Offset(-40, 0),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
      }
      expect(resizes, isEmpty);
      await tester.dragFrom(
        const Offset(398, 20),
        const Offset(-40, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect({for (final resize in resizes) resize.columnId}, {'t'});
    });

    testWidgets('headerless table paints resize hover line across full body', (
      tester,
    ) async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 4,
          header: null,
          columns: [
            for (final id in ['a', 'b', 'c'])
              MzColumn(
                id: id,
                title: id,
                width: const MzColumnWidth.resizable(100),
                text: (i) => '$id$i',
              ),
          ],
          columnResizing: MzColumnResizing(
            theme: const MzColumnResizeThemeData(hoverIndicator: _line),
            onResize: (_) {},
          ),
        ),
      );
      await _mouseAt(tester, const Offset(98, 40));
      expect(_cursor(), SystemMouseCursors.resizeColumn);
      expect(
        _handles,
        paints..line(p1: const Offset(99, 0), p2: const Offset(99, 120)),
      );
    });

    testWidgets('standalone MzResizeHandles falls back to bandExtent without '
        'table node', (tester) async {
      final body = ViewportOffset.zero();
      addTearDown(body.dispose);
      final active = ValueNotifier<Object?>(null);
      addTearDown(active.dispose);
      final cache = MzTextCache();
      addTearDown(cache.dispose);
      final plan = MzColumnPlan(const [
        MzColumnGroup(
          id: 'G',
          label: 'G',
          children: [
            MzColumn(id: 'a1', width: MzColumnWidth.resizable(100)),
            MzColumn(id: 'a2', width: MzColumnWidth.resizable(100)),
          ],
        ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 200,
              child: MzTableScope(
                plan: plan,
                columns: plan.leaves,
                theme: const MzTableThemeData(),
                textCache: cache,
                textStyle: const TextStyle(fontSize: 14),
                textScaler: TextScaler.noScaling,
                horizontal: (body: body, leading: null, trailing: null),
                style: const MzTableStyle(),
                columnCacheExtent: 0,
                child: MzResizeHandles(
                  resizing: MzColumnResizing(
                    theme: const MzColumnResizeThemeData(hoverIndicator: _line),
                    onResize: (_) {},
                  ),
                  active: active,
                  header: 60,
                  bandExtent: 28,
                  bandLayout: MzBandLayout.levels,
                  onStart: (_, _, _) {},
                  onUpdate: (_, _) {},
                  onEnd: (_) {},
                  onFit: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await _mouseAt(tester, const Offset(98, 45));
      expect(
        _handles,
        paints..line(p1: const Offset(99, 28), p2: const Offset(99, 200)),
      );
    });

    test('the first pixel of a pinned column is its own, not that of the '
        'column it covers', () {
      const cols = [
        MzColumn(id: 'a', width: MzColumnWidth.fixed(150)),
        MzColumn(id: 'b', width: MzColumnWidth.fixed(150)),
        MzColumn(id: 'pin', width: MzColumnWidth.fixed(8), pin: .trailing),
      ];
      final plan = MzColumnPlan(cols);
      Object? at(double x, double scroll) => mzResizeZoneAt(
        plan.solve(300),
        plan.leavesById,
        x,
        300,
        zone: 12,
        resizes: (_) => true,
        minimized: (_) => false,
        scroll: scroll,
      );
      // Column b ends 4 px under the pinned one, which starts at 292.
      expect(at(291.5, 4), 'b');
      expect(at(292, 4), 'pin');
      // At the end of the scroll its edge is there.
      expect(at(292, 8), 'b');
      expect(at(292.5, 8), 'pin');
    });

    test('a zone is that of the column that ends there, else of the one that '
        'shows', () {
      for (final seed in fuzzSeeds(200)) {
        final random = Random(seed);
        final plan = MzColumnPlan([
          for (var i = 0; i < 7; i++)
            MzColumn(
              id: i,
              width: MzColumnWidth.fixed(
                (random.nextBool() ? 4 : 30) + random.nextInt(60).toDouble(),
              ),
              pin: MzColumnPin.values[random.nextInt(5)],
            ),
        ]);
        final width = 150 + random.nextInt(150).toDouble();
        final solution = plan.solve(width);
        final scroll = random.nextInt(200).toDouble();
        const zone = 12.0;
        for (var x = 0.0; x <= width; x += 0.5) {
          bool holds(Object id) {
            final (start, end) = solution.shownSpanOf(id, scroll: scroll)!;
            return end - start >= solution.widthById[id]! && x >= end - zone;
          }

          final shown = solution.shownColumnAt(x, scroll: scroll);
          final before = solution.shownColumnAt(x - 0.25, scroll: scroll);
          final ends =
              before != null &&
              solution.shownSpanOf(before, scroll: scroll)!.$2 == x;
          expect(
            mzResizeZoneAt(
              solution,
              plan.leavesById,
              x,
              width,
              zone: zone,
              resizes: (_) => true,
              minimized: (_) => false,
              scroll: scroll,
            ),
            ends && holds(before)
                ? before
                : shown != null && holds(shown)
                ? shown
                : null,
            reason: 'seed $seed, x $x, scroll $scroll, width $width',
          );
        }
      }
    });

    test(
      'mzResizeZoneAt caps minimized strip handle width to stripWidth / 3',
      () {
        const cols = [
          MzColumn(
            id: 'a',
            title: 'A',
            minimized: true,
            width: MzColumnWidth.resizable(120, minExtent: 40),
          ),
          MzColumn(
            id: 'b',
            title: 'B',
            width: MzColumnWidth.resizable(120, minExtent: 40),
          ),
        ];
        final plan = MzColumnPlan(
          cols,
          pinning: const MzTablePinning(minimizedExtent: 30),
        );
        final sol = plan.solve(300);
        // Strip is 0..30; requested zone is 24, capped to 30/3 = 10 -> 20..30.
        expect(
          mzResizeZoneAt(
            sol,
            plan.leavesById,
            15,
            300,
            zone: 24,
            resizes: (_) => true,
            minimized: (_) => false,
            isStrip: (id) => id == 'a',
          ),
          isNull,
        );
        expect(
          mzResizeZoneAt(
            sol,
            plan.leavesById,
            25,
            300,
            zone: 24,
            resizes: (_) => true,
            minimized: (_) => false,
            isStrip: (id) => id == 'a',
          ),
          'a',
        );
      },
    );

    testWidgets(
      'chain mode single tap on minimized strip (even inside handle zone) '
      'restores column instead of swallowing tap',
      (tester) async {
        final hidingEvents = <MzColumnHidingChange>[];
        var minimized = true;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 3,
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    minimized: minimized,
                    width: const MzColumnWidth.resizable(120, minExtent: 40),
                    text: (i) => 'a$i',
                  ),
                  MzColumn(
                    id: 'b',
                    title: 'B',
                    width: const MzColumnWidth.resizable(120, minExtent: 40),
                    text: (i) => 'b$i',
                  ),
                ],
                pinning: const MzTablePinning(minimizedExtent: 36),
                columnHiding: MzColumnHiding(
                  onChanged: (c) {
                    hidingEvents.add(c);
                    if (c is MzColumnMinimizeChange) {
                      setState(() => minimized = c.minimized);
                    }
                  },
                ),
                columnResizing: MzColumnResizing(
                  behavior: MzResizeBehavior.chain,
                  onResize: (_) {},
                ),
              );
            },
          ),
          size: const Size(300, 200),
        );

        // Single mouse tap inside the strip's trailing resize zone in header
        // (x = 34 of 0..36 strip).
        final headerCenter = cellRect(tester, headerRow(), 'a')!;
        final tapHeader = await tester.startGesture(
          Offset(headerCenter.right - 2, headerCenter.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await tapHeader.up();
        await tester.pumpAndSettle();
        expect(minimized, isFalse);
        expect(
          hidingEvents.last,
          const MzColumnMinimizeChange(['a'], minimized: false),
        );

        // Re-minimize and tap inside the strip's resize zone in a body row.
        rebuild(() => minimized = true);
        await tester.pump();
        hidingEvents.clear();
        final bodyCell = cellRect(tester, dataRow(0), 'a')!;
        final tapBody = await tester.startGesture(
          Offset(bodyCell.right - 2, bodyCell.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await tapBody.up();
        await tester.pumpAndSettle();
        expect(minimized, isFalse);
        expect(
          hidingEvents.last,
          const MzColumnMinimizeChange(['a'], minimized: false),
        );
      },
    );
  });
}
