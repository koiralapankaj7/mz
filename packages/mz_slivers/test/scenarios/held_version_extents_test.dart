// Another extent builder for data of the same version: the rows a layout lays
// out say what they declare now, and one that declares another extent has them
// all read again, the first row on screen in place.
@TestOn('vm')
library;

// ignore_for_file: invalid_use_of_internal_member

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';

const _count = 1000;
const _viewport = 600.0;

typedef _Form = ({String name, MzSliverLayout layout, int header, int across});

final _forms = <_Form>[
  (name: 'a list', layout: const MzListLayout(), header: 0, across: 1),
  (
    name: 'a list under pinned headers',
    layout: const MzListLayout(),
    header: 40,
    across: 1,
  ),
  (
    name: 'a masonry',
    layout: MzMasonryLayout.count(crossAxisCount: 2),
    header: 0,
    across: 2,
  ),
];

void main() {
  for (final form in _forms) {
    late ScrollController controller;
    setUp(() => controller = ScrollController());
    tearDown(() => controller.dispose());

    bool isHeader(int i) => form.header > 0 && i % form.header == 0;

    Widget host(double? Function(int index) extentOf, {Object version = 0}) =>
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: _viewport,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  MzSliver(
                    layout: form.layout,
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: _count,
                      dataVersion: version,
                      itemKindBuilder: (i) => isHeader(i)
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemExtentBuilder: extentOf,
                      builder: (_, i) => const SizedBox(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    RenderMzSliver render(WidgetTester tester) =>
        tester.renderObject(find.byType(MzSliver));

    /// The tops of the rows on screen, those pinned away from their place left
    /// out.
    Map<int, double> tops(WidgetTester tester) => {
      for (final MapEntry(key: i, value: box) in render(
        tester,
      ).itemChildren.entries)
        if (box.localToGlobal(Offset.zero).dy case final top
            when !isHeader(i) &&
                top + box.size.height > (form.header > 0 ? 30 : 0) &&
                top < _viewport)
          i: top,
    };

    int firstWhole(Map<int, double> tops) => tops.entries
        .where((e) => e.value >= (form.header > 0 ? 30 : 0) - 1e-6)
        .map((e) => e.key)
        .reduce(math.min);

    double extentAt(double? Function(int) of, int i) => of(i)!;

    /// The offset of each item and the end, from the sum of the extents.
    List<double> offsets(double? Function(int) of) {
      final result = <double>[];
      var top = 0.0;
      for (var i = 0; i < _count;) {
        if (isHeader(i) || form.across == 1) {
          result.add(top);
          top += extentAt(of, i++);
          continue;
        }
        var row = 0.0;
        for (var c = 0; c < form.across && i < _count; c++, i++) {
          result.add(top);
          row = math.max(row, extentAt(of, i));
        }
        top += row;
      }
      return result..add(top);
    }

    testWidgets('${form.name}: a density switch lays every row out anew, the '
        'first one on screen in place', (tester) async {
      var reads = 0;
      double? Function(int) density(double extent) => (i) {
        reads++;
        return isHeader(i) ? 30 : extent;
      };
      await tester.pumpWidget(host(density(48)));
      controller.jumpTo(9615);
      await tester.pump();
      final before = tops(tester);
      final held = firstWhole(before);
      reads = 0;
      await tester.pumpWidget(host(density(24)));
      expect(reads, lessThan(_count + 200));
      expect(tops(tester)[held], closeTo(before[held]!, 1e-6));
      expect(
        controller.position.maxScrollExtent,
        offsets(density(24)).last - _viewport,
      );
      for (final MapEntry(key: i, value: box) in render(
        tester,
      ).itemChildren.entries) {
        expect(box.size.height, isHeader(i) ? 30 : 24);
      }
      // A view that jumps in the same frame goes where it jumps.
      controller.jumpTo(4000);
      await tester.pumpWidget(host(density(48)));
      expect(controller.offset, 4000);
    });

    testWidgets('${form.name}: an equal inline builder asks for the rows laid '
        'out alone', (tester) async {
      var reads = 0;
      double? Function(int) inline() => (i) {
        reads++;
        return isHeader(i) ? 30 : 40;
      };
      await tester.pumpWidget(host(inline()));
      for (final offset in [0.0, 4000.0, 4300.0]) {
        controller.jumpTo(offset);
        await tester.pump();
        reads = 0;
        await tester.pumpWidget(host(inline()));
        expect(reads, inInclusiveRange(1, 100), reason: 'at $offset');
      }
      controller.jumpTo(9000);
      await tester.pump();
      expect(reads, lessThan(200));
    });

    testWidgets('${form.name}: rows off screen that declare another extent '
        'show at it', (tester) async {
      for (final seed in fuzzSeeds(20)) {
        final random = math.Random(seed);
        final extents = [
          for (var i = 0; i < _count; i++)
            if (isHeader(i)) 30.0 else 20.0 + random.nextInt(60),
        ];
        double? Function(int) builder() {
          final now = [...extents];
          return (i) => now[i];
        }

        var current = builder();
        await tester.pumpWidget(host(current, version: seed));
        final log = <String>['seed $seed'];
        for (var step = 0; step < 12; step++) {
          if (random.nextBool()) {
            final from = random.nextInt(_count);
            final to = math.min(_count, from + 1 + random.nextInt(200));
            for (var i = from; i < to; i++) {
              if (!isHeader(i)) extents[i] = 20.0 + random.nextInt(60);
            }
            log.add('rows $from to $to');
            current = builder();
            final before = tops(tester);
            final held = firstWhole(before);
            final scrolled = controller.offset;
            await tester.pumpWidget(host(current, version: seed));
            final position = controller.position;
            if (scrolled > 0 &&
                position.pixels > 0 &&
                position.pixels < position.maxScrollExtent) {
              expect(
                tops(tester)[held],
                closeTo(before[held]!, 1e-6),
                reason: '$log: row $held moved',
              );
            }
          } else {
            final to = random.nextBool()
                ? controller.offset + random.nextInt(900) - 450
                : random.nextDouble() * controller.position.maxScrollExtent;
            controller.jumpTo(to.clamp(0, controller.position.maxScrollExtent));
            log.add('to ${controller.offset}');
            await tester.pump();
          }
          final shown = render(tester).itemChildren;
          final places = tops(tester);
          for (final MapEntry(key: i, value: box) in shown.entries) {
            if (form.across == 1) {
              expect(box.size.height, extents[i], reason: '$log: row $i');
            }
            final next = i + form.across;
            if (places[i] case final top? when places.containsKey(next)) {
              if (form.across == 1 && !isHeader(next)) {
                expect(
                  places[next]! - top,
                  closeTo(extents[i], 1e-6),
                  reason: '$log: row $next below $i',
                );
              }
            }
          }
          expect(tester.takeException(), isNull, reason: '$log');
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
}
