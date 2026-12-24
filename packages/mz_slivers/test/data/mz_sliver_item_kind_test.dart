import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_host.dart';
import '../support/test_rows.dart';

/// A custom layout that lays out as a list.
class _CustomList extends MzSliverLayout {
  const _CustomList(this.calls);

  /// Counts [computeLayout] calls.
  final List<void> calls;

  static const _list = MzListLayout();

  @override
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) {
    calls.add(null);
    return _list.computeLayout(
      constraints: constraints,
      textDirection: textDirection,
      itemCount: itemCount,
      items: items,
      sink: sink,
    );
  }

  @override
  bool shouldRelayout(_CustomList oldLayout) => false;
}

Widget _host(MzSliverChildDelegate data, MzSliverLayout layout) =>
    testHost([MzSliver(delegate: data, layout: layout)], scaffold: true);

MzSliverLayout _layout({required bool grid, double spacing = 2}) => grid
    ? MzGridLayout(
        padding: const EdgeInsets.fromLTRB(3, 5, 7, 11),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisExtent: 40,
          mainAxisSpacing: spacing,
        ),
      )
    : MzListLayout(
        spacing: spacing,
        padding: const EdgeInsets.fromLTRB(3, 5, 7, 11),
      );

void main() {
  group('MzSliverItemKind values', () {
    test('values compare by role, level, pinning, and format cleanly', () {
      const h1 = MzSliverItemKind.header(level: 1);
      const h1Unpinned = MzSliverItemKind.header(level: 1, pinned: false);
      const f1 = MzSliverItemKind.footer(level: 1);
      const f2 = MzSliverItemKind.footer(level: 2);
      const f2Unpinned = MzSliverItemKind.footer(level: 2, pinned: false);
      expect(h1, const MzSliverItemKind.header(level: 1));
      expect(h1.hashCode, const MzSliverItemKind.header(level: 1).hashCode);
      expect(h1, isNot(h1Unpinned));
      expect(h1, isNot(f1));
      expect(
        const MzSliverItemKind.itemAt(2),
        same(const MzSliverItemKind.itemAt(2)),
      );
      expect(
        const MzSliverItemKind.itemAt(70),
        const MzSliverItemKind.itemAt(70),
      );
      expect(const MzSliverItemKind.itemAt(0), isNot(MzSliverItemKind.item));
      expect(
        MzSliverItemKind.item.isItem && const MzSliverItemKind.itemAt(1).isItem,
        isTrue,
      );
      expect(MzSliverItemKind.item.level, isNull);
      const h2closing = MzSliverItemKind.header(level: 2, closes: 1);
      const f2closing = MzSliverItemKind.footer(level: 2, closes: 1);
      expect(h2closing.closes, 1);
      expect(h2closing, isNot(const MzSliverItemKind.header(level: 2)));
      expect(f2closing, isNot(f2));
      expect(
        '$h2closing',
        'MzSliverItemKind.header(level: 2, pinned: true, closes: 1)',
      );
      expect(
        '$f2closing',
        'MzSliverItemKind.footer(level: 2, pinned: true, closes: 1)',
      );
      for (final closes in [-1, 3]) {
        expect(
          () => MzSliverItemKind.header(level: 2, closes: closes),
          throwsAssertionError,
        );
        expect(
          () => MzSliverItemKind.footer(level: 2, closes: closes),
          throwsAssertionError,
        );
      }
      expect(f2.pinned, isTrue);
      expect(f2, isNot(f2Unpinned));
      expect(f2Unpinned.isFooter, isTrue);
      expect(MzSliverItemKind.item.toString(), 'MzSliverItemKind.item');
      expect(
        const MzSliverItemKind.itemAt(2).toString(),
        'MzSliverItemKind.itemAt(2)',
      );
      expect(
        const MzSliverItemKind.header(level: 0, pinned: false).toString(),
        contains('pinned: false'),
      );
      expect(f2Unpinned.toString(), contains('pinned: false'));
    });
  });

  group('metadata caching', () {
    for (final grid in [false, true]) {
      testWidgets('indexed geometry reuses pin flags grid=$grid', (
        tester,
      ) async {
        var metadataReads = 0;
        final data = testIndexed(
          itemCount: 10000,
          idAt: (i) => '$i',
          kindAt: (i) {
            metadataReads++;
            return i == 0
                ? TestRowKind.header
                : i == 9999
                ? TestRowKind.footer
                : TestRowKind.item;
          },
          sectionIdAt: (i) => i == 0 ? null : '0',
          extentAt: (_) => 40,
          itemBuilder: (_, i) => SizedBox(key: ValueKey('cell$i'), height: 40),
        );
        await tester.pumpWidget(_host(data, _layout(grid: grid)));
        metadataReads = 0;
        await tester.pumpWidget(_host(data, _layout(grid: grid, spacing: 4)));
        expect(metadataReads, lessThan(200));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        expect(find.byKey(const ValueKey('cell1')), findsNothing);
      });
    }

    testWidgets('indexed masonry geometry reuses pin flags', (tester) async {
      var metadataReads = 0;
      final data = testIndexed(
        itemCount: 10000,
        idAt: (i) => '$i',
        kindAt: (i) {
          metadataReads++;
          return i == 0 ? TestRowKind.header : TestRowKind.item;
        },
        sectionIdAt: (i) => i == 0 ? null : '0',
        extentAt: (i) => 40.0 + i % 3 * 10,
        itemBuilder: (_, i) => SizedBox(height: 40.0 + i % 3 * 10),
      );
      await tester.pumpWidget(
        _host(
          data,
          const MzMasonryLayout(
            gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
            ),
          ),
        ),
      );
      metadataReads = 0;
      await tester.pumpWidget(
        _host(
          data,
          const MzMasonryLayout(
            gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
            ),
            mainAxisSpacing: 4,
          ),
        ),
      );
      expect(metadataReads, lessThan(200));
      expect(tester.takeException(), isNull);
    });

    for (final grid in [false, true]) {
      testWidgets(
        'item data lays out again without resolving items grid=$grid',
        (tester) async {
          const count = 30;
          final visits = <int>[];
          TestRow item(int i) {
            visits.add(i);
            return switch (i) {
              0 => TestRow.header(
                id: '0',
                extent: 40,
                builder: (_) => const SizedBox(height: 40),
              ),
              29 => TestRow.footer(
                id: '29',
                parent: '0',
                extent: 40,
                builder: (_) => const SizedBox(height: 40),
              ),
              _ => TestRow.item(
                id: '$i',
                parent: '0',
                extent: 40,
                builder: (_) => const SizedBox(height: 40),
              ),
            };
          }

          final legacy = testRowsAt(itemCount: count, itemAt: item);
          await tester.pumpWidget(_host(legacy, _layout(grid: grid)));
          visits.clear();
          await tester.pumpWidget(
            _host(legacy, _layout(grid: grid, spacing: 4)),
          );
          expect(visits, isEmpty);
          final before = tester
              .renderObject<RenderSliver>(
                find.byType(MzSliver, skipOffstage: false),
              )
              .geometry!;
          await tester.pumpWidget(const SizedBox());
          final indexed = testIndexed(
            itemCount: count,
            idAt: (i) => '$i',
            kindAt: (i) => switch (i) {
              0 => TestRowKind.header,
              29 => TestRowKind.footer,
              _ => TestRowKind.item,
            },
            sectionIdAt: (i) => i == 0 ? null : '0',
            extentAt: (_) => 40,
            itemBuilder: (_, _) => const SizedBox(height: 40),
          );
          await tester.pumpWidget(
            _host(indexed, _layout(grid: grid, spacing: 4)),
          );
          final after = tester
              .renderObject<RenderSliver>(
                find.byType(MzSliver, skipOffstage: false),
              )
              .geometry!;
          expect(after.scrollExtent, before.scrollExtent);
          expect(after.paintExtent, before.paintExtent);
          expect(after.maxPaintExtent, before.maxPaintExtent);
          expect(after.layoutExtent, before.layoutExtent);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('custom and built-in layouts read kinds from the index', (
      tester,
    ) async {
      final calls = <void>[];
      for (final layout in [
        _CustomList(calls),
        const MzListLayout(spacing: 2),
      ]) {
        var reads = 0;
        final data = testIndexed(
          itemCount: 1000,
          idAt: (i) => '$i',
          kindAt: (_) {
            reads++;
            return TestRowKind.item;
          },
          extentAt: (_) => 40,
          itemBuilder: (_, _) => const SizedBox(height: 40),
        );
        await tester.pumpWidget(_host(data, layout));
        expect(reads, lessThan(1100));
        if (layout is _CustomList) expect(calls, hasLength(1));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('data revision refreshes pin metadata and empty geometry', (
      tester,
    ) async {
      MzSliverChildDelegate data({required bool pinned, required int count}) =>
          testIndexed(
            itemCount: count,
            dataVersion: (pinned, count),
            idAt: (i) => '$i',
            kindAt: (i) => pinned
                ? (i == 0 ? TestRowKind.header : TestRowKind.footer)
                : TestRowKind.item,
            sectionIdAt: (i) => pinned && i > 0 ? '0' : null,
            extentAt: (_) => 40,
            itemBuilder: (_, _) => const SizedBox(height: 40),
          );
      const layout = MzListLayout(padding: EdgeInsets.symmetric(vertical: 7));
      await tester.pumpWidget(_host(data(pinned: false, count: 2), layout));
      expect(
        tester
            .renderObject<RenderSliver>(
              find.byType(MzSliver, skipOffstage: false),
            )
            .geometry!
            .scrollExtent,
        94,
      );
      await tester.pumpWidget(_host(data(pinned: true, count: 2), layout));
      expect(
        tester
            .renderObject<RenderSliver>(
              find.byType(MzSliver, skipOffstage: false),
            )
            .geometry!
            .scrollExtent,
        80,
      );
      await tester.pumpWidget(_host(data(pinned: true, count: 0), layout));
      expect(
        tester
            .renderObject<RenderSliver>(
              find.byType(MzSliver, skipOffstage: false),
            )
            .geometry!
            .scrollExtent,
        0,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
