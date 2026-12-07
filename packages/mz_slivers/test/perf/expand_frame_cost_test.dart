// Cost of a keyed expand/collapse frame, shaped like the frame gate's
// expandTop / expandMid scenes (example/lib/frame_gate.dart): two header
// levels (every 1,000 and 50 rows), declared extents, rows keyed by item
// with a key lookup, and every frame collapses or expands one section of
// 49 rows near the top or in the middle of the view's list. The list
// reads its items as they show (an item section builder, a new data
// version per change). Prints the data change (outside the frame) and the
// frame (the list's update, its reads, layout and paint) per size.

@Tags(['perf'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

const double _extent = 48;
const int _sectionRows = 50;

MzSliverItemKind _kind(int item) => item % 1000 == 0
    ? const MzSliverItemKind.header(level: 0)
    : item % _sectionRows == 0
    ? const MzSliverItemKind.header(level: 1)
    : MzSliverItemKind.item;

class _Scene {
  _Scene(this.section);
  final int section;
  bool collapsed = false;

  int itemAt(int index) =>
      collapsed && index > section ? index + _sectionRows - 1 : index;

  /// The list index of [item], shown.
  int indexOf(int item) =>
      collapsed && item > section ? item - (_sectionRows - 1) : item;

  /// The section start of the item at [index]: its header's index, -1
  /// for a top-level header (as the gallery's frame gate scene says).
  int sectionOf(int index) {
    final item = itemAt(index);
    final kind = _kind(item);
    if (kind.isHeader && kind.level == 0) return -1;
    return indexOf(
      kind.isHeader ? item - item % 1000 : item - item % _sectionRows,
    );
  }

  int? indexOfKey(Key key) {
    final item = (key as ValueKey<int>).value;
    if (!collapsed || item <= section) return item;
    return item < section + _sectionRows ? null : item - (_sectionRows - 1);
  }
}

Future<void> _run(WidgetTester tester, int rows, {required bool mid}) async {
  final section = mid ? rows ~/ 2 + _sectionRows : _sectionRows;
  final scene = _Scene(section);
  var version = 0;
  final controller = ScrollController(
    initialScrollOffset: (section - 3) * _extent,
  );
  addTearDown(controller.dispose);
  Widget host() => Directionality(
    textDirection: TextDirection.ltr,
    child: CustomScrollView(
      controller: controller,
      slivers: [
        MzSliver(
          delegate: MzSliverChildBuilderDelegate(
            childCount: scene.collapsed ? rows - (_sectionRows - 1) : rows,
            itemKindBuilder: (i) => _kind(scene.itemAt(i)),
            itemSectionBuilder: scene.sectionOf,
            itemExtentBuilder: (_) => _extent,
            dataVersion: version,
            findChildIndexCallback: scene.indexOfKey,
            revisionBuilder: scene.itemAt,
            builder: (_, i) {
              final item = scene.itemAt(i);
              return SizedBox(
                key: ValueKey(item),
                height: _extent,
                child: Text('Row $item ${_kind(item)}'),
              );
            },
          ),
        ),
      ],
    ),
  );
  await tester.pumpWidget(host());
  const warm = 20;
  const rounds = 100;
  final edits = <int>[];
  final frames = <int>[];
  for (var r = 0; r < warm + rounds; r++) {
    final watch = Stopwatch()..start();
    scene.collapsed = !scene.collapsed;
    version++;
    final edit = watch.elapsedMicroseconds;
    watch.reset();
    await tester.pumpWidget(host());
    if (r == warm - 1) {
      debugMzSliverCounters = MzSliverCounters();
    }
    if (r >= warm) {
      edits.add(edit);
      frames.add(watch.elapsedMicroseconds);
    }
  }
  String stats(List<int> us) {
    final sorted = [...us]..sort();
    String at(double p) =>
        (sorted[(p * (sorted.length - 1)).round()] / 1000).toStringAsFixed(2);
    return 'p50 ${at(.5)} p95 ${at(.95)}';
  }

  debugPrint('$debugMzSliverCounters');
  debugMzSliverCounters = null;
  debugPrint(
    '${mid ? 'expandMid' : 'expandTop'} $rows: '
    'change ${stats(edits)} ms, frame ${stats(frames)} ms',
  );
}

void main() {
  for (final rows in [100000, 1000000]) {
    for (final mid in [false, true]) {
      testWidgets('${mid ? 'mid' : 'top'} $rows', (tester) async {
        await _run(tester, rows, mid: mid);
      });
    }
  }
}
