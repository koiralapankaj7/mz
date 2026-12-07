// Section decorations keep a painter per decoration they paint, as a
// RenderDecoratedBox keeps the one of its decoration: a scroll frame makes
// no painter for a section that stays on screen, and the painters of
// sections scrolled away are disposed with the paint that leaves them out,
// with no cap on how many pile up first.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_host.dart';

/// Counts the painters made and disposed for decorations of its kind.
class _Counts {
  int created = 0;
  int disposed = 0;
  int get live => created - disposed;
}

class _CountingDecoration extends Decoration {
  const _CountingDecoration(this.counts, this.color);

  final _Counts counts;
  final Color color;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) {
    counts.created++;
    return _CountingPainter(counts, color);
  }
}

class _CountingPainter extends BoxPainter {
  _CountingPainter(this.counts, this.color);

  final _Counts counts;
  final Color color;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    canvas.drawRect(offset & configuration.size!, Paint()..color = color);
  }

  @override
  void dispose() {
    counts.disposed++;
    super.dispose();
  }
}

/// [groups] groups of a 30-px header and five 40-px rows.
List<Widget> _groups(int groups) => [
  for (var g = 0; g < groups; g++)
    MzSliverGroup(
      header: MzSliverHeader(
        pinned: false,
        child: SizedBox(height: 30, child: Text('h$g')),
      ),
      children: [
        for (var r = 0; r < 5; r++)
          SizedBox(height: 40, child: Text('g$g r$r')),
      ],
    ),
];

void main() {
  testWidgets('one decoration for every section makes one painter however '
      'far the list scrolls', (tester) async {
    final counts = _Counts();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testHost([
        MzSliver.list(
          sectionDecoration: MzSectionDecoration(
            decoration: _CountingDecoration(counts, const Color(0xff2196f3)),
          ),
          children: _groups(60),
        ),
      ], controller: controller),
    );
    for (var frame = 0; frame < 60; frame++) {
      controller.jumpTo(controller.offset + 97);
      await tester.pump();
    }
    debugPrint('one decoration: created ${counts.created}');
    expect(counts.created, 1);
    expect(counts.disposed, 0);
  });

  testWidgets('a decoration per section: a painter per section on screen, '
      'made once while it stays, disposed as it scrolls away', (tester) async {
    final counts = _Counts();
    final decorations = <int, MzSectionDecoration>{};
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testHost([
        MzSliver.list(
          sectionDecoration: MzSectionDecoration.builder(
            (section) =>
                decorations[section.headerIndex] ??= MzSectionDecoration(
                  decoration: _CountingDecoration(
                    counts,
                    Color(
                      0xff000000 |
                          (section.headerIndex * 2654435761) & 0xffffff,
                    ),
                  ),
                ),
          ),
          children: _groups(60),
        ),
      ], controller: controller),
    );
    // A 600-px viewport shows at most four 230-px sections.
    var mostLive = counts.live;
    for (var frame = 0; frame < 120; frame++) {
      controller.jumpTo(controller.offset + 23);
      await tester.pump();
      if (counts.live > mostLive) mostLive = counts.live;
    }
    final seen = decorations.length;
    debugPrint(
      'per section: created ${counts.created}, sections seen $seen, '
      'most live $mostLive',
    );
    // Scrolling forward, each section's painter is made once.
    expect(counts.created, seen);
    expect(mostLive, lessThanOrEqualTo(4));
    expect(counts.live, lessThanOrEqualTo(4));
  });
}
