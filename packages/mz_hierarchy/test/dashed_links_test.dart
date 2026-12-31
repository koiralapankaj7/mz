import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';
import 'package:mz_hierarchy/src/edge_painter.dart';

import 'support/fuzz_seeds.dart';
import 'support/org_chart.dart';

/// Keeps the paths and paints of the links between branches.
final class _Links implements Canvas {
  final List<(Path, Paint)> drawn = <(Path, Paint)>[];

  @override
  void drawPath(Path path, Paint paint) => drawn.add((path, paint));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The link of two people in other branches, as [pattern] draws it.
(Path, Paint) _link(List<double> pattern, {double width = 2, double zoom = 1}) {
  final people = org(3, 2);
  final layout = MzHierarchyLayoutEngine.compute<Person>(
    itemCount: people.length,
    itemAt: (i) => people[i],
    keyOf: (p) => p.id,
    parentKeyOf: (p) => p.boss,
    secondaryParentKeysOf: (p) => p.id == 'c2_1' ? const ['c0'] : const [],
  );
  final links = _Links();
  MzHierarchyEdgePainter.paint(
    canvas: links,
    layout: layout,
    visibleWorldRect: const Rect.fromLTRB(-2000, -2000, 2000, 2000),
    style: MzHierarchyStyle(
      edgeStrokeWidth: 0,
      secondaryEdgeColor: const Color(0xFF000000),
      secondaryEdgeStrokeWidth: width,
      secondaryEdgeDashPattern: pattern,
    ),
    selectedKeys: const {},
    focusedKey: null,
    dropTargetKey: null,
    paintLodNodes: false,
    zoomScale: zoom,
  );
  return links.drawn.single;
}

/// The [line] cut into dashes one by one, as long as there is line left.
Path _cut(Path line, double dash, double gap) {
  final cut = Path();
  var next = 0.0;
  var walked = 0.0;
  for (final piece in line.computeMetrics()) {
    while (next < walked + piece.length) {
      final from = math.max<double>(0, next - walked);
      final to = math.min(piece.length, next + dash - walked);
      if (to >= from) {
        cut
          ..moveTo(
            piece.getTangentForOffset(from)!.position.dx,
            piece.getTangentForOffset(from)!.position.dy,
          )
          ..lineTo(
            piece.getTangentForOffset(to)!.position.dx,
            piece.getTangentForOffset(to)!.position.dy,
          );
      }
      if (next + dash > walked + piece.length) break;
      next += dash + gap;
    }
    walked += piece.length;
  }
  return cut;
}

/// How much of the chart around the middle of [line] is ink when [path] is
/// drawn, in square world pixels.
///
/// Seen from close by, so that dashes smaller than a pixel count for what they
/// cover.
Future<double> _ink(Path line, Path path, Paint paint) async {
  const closeness = 16.0;
  const side = 60.0;
  final pieces = line.computeMetrics().toList();
  final middle = pieces[pieces.length ~/ 2].getTangentForOffset(0)!.position;
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..scale(closeness)
    ..translate(side / 2 - middle.dx, side / 2 - middle.dy)
    ..drawPath(path, paint);
  final picture = recorder.endRecording();
  const pixels = side * closeness;
  final image = await picture.toImage(pixels.toInt(), pixels.toInt());
  picture.dispose();
  final bytes = (await image.toByteData())!;
  image.dispose();
  var ink = 0.0;
  for (var i = 3; i < bytes.lengthInBytes; i += 4) {
    ink += bytes.getUint8(i) / 255;
  }
  return ink / (closeness * closeness);
}

void main() {
  test('a pattern too fine to see is drawn as a line', () {
    final (line, _) = _link(const [1e9, 1]);
    for (final pattern in const [
      [1e-14, 1e-14],
      [1e-300, 1e-300],
      [0.3, 0.3],
    ]) {
      final (path, _) = _link(pattern);
      expect(
        path.computeMetrics().length,
        line.computeMetrics().length,
        reason: '$pattern',
      );
    }
  });

  test('a dash too short to see is a dot', () async {
    final (line, _) = _link(const [1e9, 1]);
    final (dots, paint) = _link(const [1e-14, 10]);
    final (short, _) = _link(const [0.01, 10]);
    final ink = await _ink(line, dots, paint);
    expect(ink, greaterThan(0));
    expect(ink, closeTo(await _ink(line, short, paint), ink * 0.05));
  });

  test('random patterns leave the ink of their dashes', () async {
    final (line, _) = _link(const [1e9, 1]);
    for (final seed in fuzzSeeds(80)) {
      final random = math.Random(seed);
      double upTo(double most) => 0.05 + random.nextDouble() * most;
      final most = random.nextBool() ? 0.8 : 8.0;
      final (dash, gap, width) = (upTo(most), upTo(most), 0.4 + upTo(3));
      final zoom = 0.5 + random.nextDouble() * 2;
      final (path, paint) = _link([dash, gap], width: width, zoom: zoom);
      final wanted = await _ink(
        line,
        _cut(line, dash, gap),
        Paint()
          ..strokeWidth = width
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
      expect(
        await _ink(line, path, paint),
        // Or a dash more or less at the end of what is looked at.
        closeTo(wanted, wanted * 0.05 + (dash + width) * width),
        reason: 'seed $seed: [$dash, $gap] $width wide at $zoom',
      );
    }
  });
}
