// What the barest tables cost, counted (10 plain text columns, 1,000
// rows, 50 rows on screen): MzTable over keyed rows, MzTable(delegate:
// MzTableBuilderDelegate) (rows from a source by index) and MzSliverTable
// in an app's CustomScrollView (the legacy
// test/legacy/core/mz_table_barest_cost_test.dart, with its budgets: the
// new table may cost no more than the legacy one; the fixed row shape is
// one widget and one render box a row, with the sideways drag the
// table's own, so it fits them).
//
// The view is sized for 50 rows on each platform: desktop themes get the
// compact density (28 px rows, 32 px header), mobile ones 48 px.
//
// Run: flutter test test/table/mz_table_barest_cost_test.dart
// Prints the counts and asserts the budgets that must not move: nothing
// left to do after the mount frame, an idle frame does no work, and the
// rows mounted are the rows on screen plus the cache area; every other
// count against its budget (support/barest_cost_budgets.dart;
// UPDATE_COST_BUDGETS=1 prints the counts as budget lines).
// ignore_for_file: avoid_print, lines_longer_than_80_chars, cascade_invocations, prefer_const_constructors, unnecessary_lambdas, library_private_types_in_public_api

import 'dart:convert' show jsonEncode;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/barest_cost_budgets.dart';
import '../support/cost_probe.dart';

const rowCount = 1000;
const columnCount = 10;
const visibleRows = 50;

/// Desktop platforms get the compact density (MzTableDensity.compact).
bool get _desktop => switch (defaultTargetPlatform) {
  TargetPlatform.windows ||
  TargetPlatform.macOS ||
  TargetPlatform.linux => true,
  _ => false,
};

/// The default row height on this platform (MzTableDensity.compact on
/// desktop, MzTableThemeData.defaultRowHeight elsewhere).
double get rowHeight => _desktop ? 28 : 48;

/// The default header height on this platform.
double get headerHeight => _desktop ? 32 : 48;

String cellText(int row) => 'row $row';

final columns = <MzColumnNode>[
  for (var c = 0; c < columnCount; c++)
    MzColumn(id: 'c$c', title: 'Column $c', text: _texts[c]),
];

// Top-level text functions so the columns stay equal across builds.
String _t0(int r) => 'r$r c0';
String _t1(int r) => 'r$r c1';
String _t2(int r) => 'r$r c2';
String _t3(int r) => 'r$r c3';
String _t4(int r) => 'r$r c4';
String _t5(int r) => 'r$r c5';
String _t6(int r) => 'r$r c6';
String _t7(int r) => 'r$r c7';
String _t8(int r) => 'r$r c8';
String _t9(int r) => 'r$r c9';
const _texts = [_t0, _t1, _t2, _t3, _t4, _t5, _t6, _t7, _t8, _t9];

Object _keyOf(int r) => r;

int _indexOf(Object key) => key as int;

/// The legacy list delegate's rows: keyed, with a key index.
const data = MzTableBuilderDelegate(
  rowCount: rowCount,
  rowKey: _keyOf,
  indexOfRowKey: _indexOf,
);

/// Rows by index from a source, keyed.
const builderRows = MzTableBuilderDelegate(rowCount: rowCount, rowKey: _keyOf);

/// Pumps frames until none is scheduled (at most [max]); returns how many.
Future<int> settleFrames(WidgetTester tester, {int max = 300}) async {
  var frames = 0;
  while (tester.binding.hasScheduledFrame && frames < max) {
    await tester.pump(const Duration(milliseconds: 16));
    frames++;
  }
  return frames;
}

const _kinds = [
  'ChangeNotifier',
  'FocusNode',
  'ScrollController',
  'ScrollPosition',
  'GestureRecognizer',
  'Ticker',
  'AnimationController',
];

/// Runs [action] (one frame), then the frames until idle, and describes
/// what each cost.
Future<String> step(
  WidgetTester tester,
  String label,
  Future<void> Function() action, {
  bool detail = true,
  Map<String, int>? counts,
}) async {
  final out = StringBuffer();
  final work = FrameWork();
  final alloc = Allocations();
  await alloc.record(() => work.record(action));
  final after = FrameWork();
  final afterAlloc = Allocations();
  var frames = 0;
  await afterAlloc.record(
    () => after.record(() async => frames = await settleFrames(tester)),
  );
  void describe(String what, FrameWork w, Allocations a) {
    out.writeln(
      '$what: builds ${total(w.builds)}, layouts ${total(w.layouts)}, '
      'paints ${total(w.paints)}, objects created ${total(a.created)}',
    );
    if (!detail) return;
    if (w.builds.isNotEmpty) {
      out.writeln('  builds:\n${table(w.builds, limit: 30, indent: '      ')}');
    }
    if (w.layouts.isNotEmpty) {
      out.writeln(
        '  layouts:\n${table(w.layouts, limit: 30, indent: '      ')}',
      );
    }
    if (w.paints.isNotEmpty) {
      out.writeln('  paints:\n${table(w.paints, limit: 20, indent: '      ')}');
    }
    for (final kind in _kinds) {
      if (a.of(kind).isEmpty) continue;
      out.writeln('  created $kind: ${a.of(kind)}');
    }
  }

  counts?.addAll({
    '$label.builds': total(work.builds),
    '$label.layouts': total(work.layouts),
    '$label.paints': total(work.paints),
    '$label.frames': frames,
    '$label.settle':
        total(after.builds) + total(after.layouts) + total(after.paints),
  });
  describe('$label (1 frame)', work, alloc);
  out.writeln('$label: $frames more frames until idle');
  if (frames > 0) describe('$label (settle frames)', after, afterAlloc);
  return out.toString();
}

/// The app around a table. The platform's own scrollbar is off: on desktop
/// its fade animation would add frames that are not the table's.
Widget host(Widget table) => MaterialApp(
  scrollBehavior: const MaterialScrollBehavior().copyWith(scrollbars: false),
  home: Material(child: table),
);

/// A mounted body (data) row.
Element bodyRow() => find
    .byWidgetPredicate(
      (w) => w is RawMzTableRow && w.role == MzTableRowRole.data,
    )
    .evaluate()
    .first;

Widget barest() => host(MzTable(columns: columns, delegate: data));

Widget barestBuilder() =>
    host(MzTable(columns: columns, delegate: builderRows));

Widget barestSliver() => host(
  CustomScrollView(
    slivers: [MzSliverTable(columns: columns, delegate: data)],
  ),
);

/// The vertical (rows) scroll position.
ScrollPosition verticalPosition(WidgetTester tester) {
  for (final state in tester.stateList<ScrollableState>(
    find.byType(Scrollable),
  )) {
    if (axisDirectionToAxis(state.axisDirection) == Axis.vertical) {
      return state.position;
    }
  }
  throw StateError('no vertical scrollable');
}

void setView(WidgetTester tester, {double width = 1300}) {
  tester.view
    ..physicalSize = Size(width, headerHeight + visibleRows * rowHeight)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Mounts [build], prints what it costs, scrolls and hovers it.
Future<void> report(
  WidgetTester tester,
  String name,
  Widget Function() build, {
  bool hover = true,
  bool semantics = true,
}) async {
  final out = StringBuffer('==== $name ====\n');
  // Every count is a budget ([_budgets]): what the table costs may not
  // grow.
  final counts = <String, int>{};
  // An empty app first: what the table adds is the difference.
  await tester.pumpWidget(host(const SizedBox.expand()));
  final baseElements = elementsByType();
  final baseRenders = rendersByType();
  final baseFocus = focusNodes();
  final baseMouse = mouseRegions();

  final mount = Allocations();
  final mountWork = FrameWork();
  await mount.record(() => mountWork.record(() => tester.pumpWidget(build())));
  out.writeln(
    'mount frame: builds ${total(mountWork.builds)}, layouts '
    '${total(mountWork.layouts)}, paints ${total(mountWork.paints)}',
  );
  // Frames after the mount until nothing is scheduled (rows filling in).
  final settle = FrameWork();
  final settleAlloc = Allocations();
  var frames = 0;
  await settleAlloc.record(
    () => settle.record(() async => frames = await settleFrames(tester)),
  );
  out.writeln(
    'frames until idle after mount: $frames (builds '
    '${total(settle.builds)}, layouts ${total(settle.layouts)}, paints '
    '${total(settle.paints)}, allocations ${total(settleAlloc.created)}); '
    '${idleState()}',
  );

  expect(frames, lessThanOrEqualTo(1), reason: 'frames after the mount');
  expect(
    [total(settle.builds), total(settle.layouts), total(settle.paints)],
    [0, 0, 0],
    reason: 'work after the mount frame',
  );

  final elements = diff(elementsByType(), baseElements);
  final renders = diff(rendersByType(), baseRenders);
  final rows = find
      .byWidgetPredicate((w) => w is RawMzTableRow, skipOffstage: false)
      .evaluate();
  counts.addAll({
    'mount.builds': total(mountWork.builds),
    'mount.layouts': total(mountWork.layouts),
    'mount.paints': total(mountWork.paints),
    'elements': total(elements),
    'renders': total(renders),
    'rows': rows.length,
    'focus': total(diff(focusNodes(), baseFocus)),
    'mouse': total(diff(mouseRegions(), baseMouse)),
    for (final kind in [..._kinds, 'Element', 'RenderObject', 'Layer'])
      'created.$kind': total(mount.of(kind)),
  });
  out
    ..writeln('mounted rows (header + body): ${rows.length}')
    ..writeln('elements added: ${total(elements)}')
    ..writeln(table(elements, limit: 60))
    ..writeln('render objects added: ${total(renders)}')
    ..writeln(table(renders, limit: 40))
    ..writeln('focus nodes added: ${diff(focusNodes(), baseFocus)}')
    ..writeln('mouse annotations added: ${diff(mouseRegions(), baseMouse)}')
    ..writeln('listener-ish objects created on mount:');
  for (final kind in [
    'ChangeNotifier',
    'FocusNode',
    'ScrollController',
    'ScrollPosition',
    'GestureRecognizer',
    'Ticker',
    'AnimationController',
  ]) {
    out
      ..writeln('  $kind: ${total(mount.of(kind))}')
      ..writeln(table(mount.of(kind), indent: '      '));
  }
  out
    ..writeln('  Elements created: ${total(mount.of('Element'))}')
    ..writeln('  RenderObjects created: ${total(mount.of('RenderObject'))}')
    ..writeln('  Layers created: ${total(mount.of('Layer'))}')
    ..writeln('  other: ${table(mount.of('other'), limit: 15)}');

  // One body row.
  final body = bodyRow();
  final rowElements = elementsByType(root: body);
  final rowRenders = rendersByType(root: body.findRenderObject());
  counts
    ..['rowElements'] = total(rowElements)
    ..['rowRenders'] = total(rowRenders);
  // The row widget's own subtree starts above its render object.
  out
    ..writeln('per body row: ${total(rowElements)} elements')
    ..writeln(table(rowElements))
    ..writeln('per body row: ${total(rowRenders)} render objects')
    ..writeln(table(rowRenders));
  // What sits between the sliver list and the row (the table's slot).
  final slotChain = <String>[];
  body.visitAncestorElements((e) {
    if (e.widget is RawMzTableRow) return true;
    final name = typeName(e.widget);
    if (name == 'MzSliver' || name == 'ListView' || name == 'SliverList') {
      return false;
    }
    slotChain.add(name);
    return slotChain.length < 30;
  });
  out.writeln('row ancestors up to the list: ${slotChain.join(' < ')}');

  // Idle: a frame with nothing to do.
  final idle = FrameWork();
  final idleAlloc = Allocations();
  await idleAlloc.record(() => idle.record(() => tester.pump()));
  out.writeln(
    'idle frame: builds ${total(idle.builds)}, layouts '
    '${total(idle.layouts)}, paints ${total(idle.paints)}, '
    'allocations ${total(idleAlloc.created)}; ${idleState()}',
  );

  expect(
    [total(idle.builds), total(idle.layouts), total(idle.paints)],
    [0, 0, 0],
    reason: 'an idle frame',
  );
  // The header, the rows on screen and the default cache area.
  expect(rows.length, lessThanOrEqualTo(1 + visibleRows + 10));

  final position = verticalPosition(tester);
  // Scroll by a few pixels: no row enters or leaves.
  out.write(
    await step(tester, 'scroll 5px', counts: counts, () async {
      position.jumpTo(position.pixels + 5);
      await tester.pump();
    }),
  );
  // Scroll by 10 rows: 10 rows enter, 10 leave.
  out.write(
    await step(tester, 'scroll 10 rows', counts: counts, () async {
      position.jumpTo(position.pixels + 10 * rowHeight);
      await tester.pump();
    }),
  );

  if (hover) {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: Offset(200, headerHeight + 200));
    await tester.pump();
    await settleFrames(tester);
    out
      ..write(
        await step(tester, 'hover cell to cell', counts: counts, () async {
          await gesture.moveTo(Offset(400, headerHeight + 200));
          await tester.pump();
        }),
      )
      ..write(
        await step(tester, 'hover row to row', counts: counts, () async {
          await gesture.moveTo(Offset(400, headerHeight + 200 + rowHeight));
          await tester.pump();
        }),
      );
    await gesture.moveTo(Offset(-10, -10));
    await tester.pump();
    await settleFrames(tester);
  }

  if (semantics) {
    final handle = tester.ensureSemantics();
    final on = FrameWork();
    await on.record(() => tester.pump());
    counts
      ..['semantics.nodes'] = semanticsNodes(tester)
      ..['semantics.builds'] = total(on.builds);
    out.writeln(
      'semantics on: ${semanticsNodes(tester)} semantics nodes; turning '
      'it on rebuilt ${total(on.builds)} widgets',
    );
    handle.dispose();
    await tester.pump();
  }
  print(out);
  if (Platform.environment.containsKey('UPDATE_COST_BUDGETS')) {
    print('BUDGET ${jsonEncode(name)}: ${jsonEncode(counts)},');
  }
  final budget = barestBudgets[name];
  expect(budget, isNotNull, reason: 'a budget for $name');
  for (final MapEntry(:key, :value) in counts.entries) {
    expect(value, lessThanOrEqualTo(budget![key]!), reason: '$name: $key');
  }
  await tester.pumpWidget(host(const SizedBox.expand()));
}

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    group('$platform', () {
      setUp(() => debugDefaultTargetPlatformOverride = platform);
      tearDown(() => debugDefaultTargetPlatformOverride = null);

      testWidgets('MzTable (data, columns)', (tester) async {
        setView(tester);
        await report(tester, 'MzTable $platform', barest);
        debugDefaultTargetPlatformOverride = null;
      });

      testWidgets('MzTable (builder delegate)', (tester) async {
        setView(tester);
        await report(tester, 'MzTable builder $platform', barestBuilder);
        debugDefaultTargetPlatformOverride = null;
      });

      testWidgets('MzSliverTable in a CustomScrollView', (tester) async {
        setView(tester);
        await report(tester, 'MzSliverTable $platform', barestSliver);
        debugDefaultTargetPlatformOverride = null;
      });
    });
  }
}
