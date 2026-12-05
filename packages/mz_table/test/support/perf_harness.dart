// Perf harness for either table (the legacy one or the new one): the
// 100,000-row data, and a probe that counts what one frame costs (element
// rebuilds, render layouts, real paints / picture recordings, text
// layouts, row-key and text callback calls). Which widgets and render
// objects are the table's rows is the one thing that differs between the
// two tables: a [RowTypes] tells it (the legacy table's are in
// test/legacy/support/row_counters.dart). The tables, their columns and
// their app are built by each table's own support files.
// ignore_for_file: avoid_print

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cost_probe.dart' show PaintRecordings;

const rowCountBig = 100000;

/// The rows of the scale guards: ten times [rowCountBig].
const rowCountHuge = 1000000;
const columnCountBig = 32;
const rowH = 30.0;
const viewSize = Size(1600, 900);

/// Which widgets and render objects of a table are its rows: what a
/// [Probe] and a `RowCounters` count as row builds, row layouts and row
/// paints, and the table's text-layout counters.
@immutable
final class RowTypes {
  const RowTypes({
    required this.isRow,
    required this.itemOf,
    required this.isRowRender,
    required this.rowRenderName,
    this.fittedTextLayouts,
    this.textCacheMisses,
  });

  /// Whether [Widget] is a row widget (one element per row).
  final bool Function(Widget widget) isRow;

  /// What a row widget ([isRow]) shows: its item or row key, null for a
  /// header row.
  final Object? Function(Widget row) itemOf;

  /// Whether a render object is a row's render box.
  final bool Function(RenderObject object) isRowRender;

  /// The runtime type name of the row render box, as layout logs name it.
  final String rowRenderName;

  /// The table's fitted-text layouts so far, if it counts them.
  final int Function()? fittedTextLayouts;

  /// The table's text-cache misses so far, if it counts them.
  final int Function()? textCacheMisses;
}

/// A mutable data row.
class PRow {
  PRow(this.id);
  final int id;

  /// Made when first read, so a million rows hold no lists.
  late final List<String> values = List<String>.generate(
    columnCountBig,
    (c) => '',
  );
  String at(int c) => values[c].isEmpty ? 'r$id c$c' : values[c];
}

/// Global call counters the column/key callbacks bump.
class Calls {
  static int text = 0;
  static int rowKey = 0;
  static void reset() {
    text = 0;
    rowKey = 0;
  }
}

/// The calls a table made into a delegate that counts them.
class DelegateCalls {
  int rowAt = 0;
  int rowKindAt = 0;
  int rowKey = 0;
  int rowKeyOf = 0;
  int indexOfRowKey = 0;

  void reset() {
    rowAt = rowKindAt = rowKey = rowKeyOf = indexOfRowKey = 0;
  }

  int get total => rowAt + rowKindAt + rowKey + rowKeyOf + indexOfRowKey;

  @override
  String toString() =>
      'rowAt=$rowAt rowKindAt=$rowKindAt rowKey=$rowKey rowKeyOf=$rowKeyOf '
      'indexOfRowKey=$indexOfRowKey';
}

Object rowKeyOf(PRow r) {
  Calls.rowKey++;
  return r.id;
}

final List<PRow> bigRows = List<PRow>.generate(rowCountBig, PRow.new);

/// [rowCountHuge] rows, made when first read.
final List<PRow> hugeRows = List<PRow>.generate(rowCountHuge, PRow.new);

/// What one or more frames cost, counting the rows [rows] tells.
class Probe {
  Probe(this.rows);

  final RowTypes rows;

  int builds = 0; // all element rebuilds
  int rowBuilds = 0; // row element rebuilds
  final rowBuildItems = <Object?>{};
  int layouts = 0; // all render layouts
  int rowLayouts = 0; // row render box layouts
  // Paints are picture recordings (PaintRecordings): a repaint boundary
  // the pipeline repaints alone counts, a clean one only composited again
  // does not.
  int paints = 0; // recordings of any render object
  int rowPaints = 0; // row render box recordings
  int fitted = 0; // fitted-text layouts
  int textMisses = 0; // text cache paragraph layouts
  int text = 0; // column text() calls
  int rowKey = 0; // rowKey() calls
  int frames = 0;
  final buildTypes = <String, int>{};
  final paintTypes = <String, int>{};
  final layoutTypes = <String, int>{};

  String top(Map<String, int> m, [int n = 6]) {
    final e = m.entries.toList()..sort((a, b) => b.value - a.value);
    return e.take(n).map((e) => '${e.key}:${e.value}').join(', ');
  }

  int _fitted0 = 0;
  int _miss0 = 0;

  void _start() {
    _fitted0 = rows.fittedTextLayouts?.call() ?? 0;
    _miss0 = rows.textCacheMisses?.call() ?? 0;
    Calls.reset();
  }

  void _stop() {
    fitted += (rows.fittedTextLayouts?.call() ?? 0) - _fitted0;
    textMisses += (rows.textCacheMisses?.call() ?? 0) - _miss0;
    text += Calls.text;
    rowKey += Calls.rowKey;
  }

  Map<String, num> get summary => {
    'frames': frames,
    'builds': builds,
    'rowBuilds': rowBuilds,
    'layouts': layouts,
    'rowLayouts': rowLayouts,
    'paints': paints,
    'rowPaints': rowPaints,
    'fittedText': fitted,
    'textCacheMiss': textMisses,
    'text()': text,
    'rowKey()': rowKey,
  };

  @override
  String toString() => summary.entries
      .where((e) => e.value != 0 || e.key == 'frames')
      .map((e) => '${e.key}=${e.value}')
      .join(' ');

  /// Runs [run] with the hooks installed.
  Future<void> record(Future<void> Function() run) async {
    final print0 = debugPrint;
    debugOnRebuildDirtyWidget = (element, _) {
      builds++;
      final t = element.widget.runtimeType.toString();
      buildTypes[t] = (buildTypes[t] ?? 0) + 1;
      if (rows.isRow(element.widget)) {
        rowBuilds++;
        rowBuildItems.add(rows.itemOf(element.widget));
      }
    };
    debugPrintLayouts = true;
    debugPrint = (message, {wrapWidth}) {
      if (message != null && message.startsWith('Laying out')) {
        layouts++;
        final m = RegExp(r'(\w+)#').firstMatch(message.substring(10));
        if (m != null) {
          layoutTypes[m.group(1)!] = (layoutTypes[m.group(1)!] ?? 0) + 1;
        }
        if (message.contains(rows.rowRenderName)) rowLayouts++;
      }
    };
    // A row is never a repaint boundary, so its parent paints it each
    // time it records: the paint hook counts row recordings by row.
    debugOnProfilePaint = (object) {
      if (!rows.isRowRender(object)) return;
      assert(!object.isRepaintBoundary, 'a row painted alone goes uncounted');
      rowPaints++;
    };
    final recordings = PaintRecordings();
    _start();
    recordings.start();
    try {
      await run();
    } finally {
      recordings.stop();
      _stop();
      paints += recordings.total;
      for (final MapEntry(:key, :value) in recordings.byType.entries) {
        paintTypes[key] = (paintTypes[key] ?? 0) + value;
      }
      debugOnRebuildDirtyWidget = null;
      debugPrintLayouts = false;
      debugPrint = print0;
      debugOnProfilePaint = null;
    }
  }
}

/// Pumps one frame inside a probe of [rows].
Future<Probe> measureFrame(
  WidgetTester tester,
  Future<void> Function() action, {
  required RowTypes rows,
  bool pumpAfter = true,
}) async {
  final p = Probe(rows);
  await p.record(() async {
    await action();
    if (pumpAfter) await tester.pump();
    p.frames++;
  });
  return p;
}

/// Pumps [frames] frames, running [step] before each, and returns totals.
Future<Probe> measureFrames(
  WidgetTester tester,
  int frames,
  Future<void> Function(int i) step, {
  required RowTypes rows,
}) async {
  final p = Probe(rows);
  await p.record(() async {
    for (var i = 0; i < frames; i++) {
      await step(i);
      await tester.pump(const Duration(milliseconds: 8));
      p.frames++;
    }
  });
  return p;
}

/// A rebuildable host.
class Host extends StatefulWidget {
  const Host({required this.builder, super.key});
  final Widget Function(BuildContext context, HostState host) builder;
  @override
  State<Host> createState() => HostState();
}

class HostState extends State<Host> {
  void update([VoidCallback? fn]) => setState(fn ?? () {});
  @override
  Widget build(BuildContext context) => widget.builder(context, this);
}

void report(String name, Probe p, {int? visibleRows}) {
  final per = p.frames == 0 ? 1 : p.frames;
  print(
    'PERF $name: $p | per frame: '
    'rowBuilds=${(p.rowBuilds / per).toStringAsFixed(1)} '
    'rowLayouts=${(p.rowLayouts / per).toStringAsFixed(1)} '
    'rowPaints=${(p.rowPaints / per).toStringAsFixed(1)} '
    'fitted=${(p.fitted / per).toStringAsFixed(1)} '
    'text()=${(p.text / per).toStringAsFixed(1)}'
    '${visibleRows == null ? '' : ' (mounted rows $visibleRows)'}',
  );
  print('   builds: ${p.top(p.buildTypes)}');
  print('   layouts: ${p.top(p.layoutTypes)}');
  print('   paints: ${p.top(p.paintTypes)}');
}

/// Unmounts the app so a failed expectation leaves no tree for the leak
/// tracker (call before the expectations).
Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

/// The first scrollable of [axis] under [tester].
ScrollPosition scrollOf(WidgetTester tester, Axis axis) {
  for (final s in tester.stateList<ScrollableState>(find.byType(Scrollable))) {
    if (axisDirectionToAxis(s.axisDirection) == axis && s.position.hasPixels) {
      return s.position;
    }
  }
  throw StateError('no $axis scrollable');
}
