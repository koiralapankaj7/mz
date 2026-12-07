// MzSliverChildDelegate and its builder, list, and indexed forms: structure
// rules (structureChanged), key lookups, MzSliver.list groups, lazy direct
// entity building, and pinned footer drag rejection.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';

import '../support/item_moves.dart';
import '../support/test_rows.dart';

class _Entity {
  _Entity(this.id);
  final String id;
}

/// Minimal concrete subclass to verify base [MzSliverChildDelegate] defaults.
final class _MinimalDelegate extends MzSliverChildDelegate {
  const _MinimalDelegate();

  @override
  int get childCount => 1;

  @override
  Widget build(BuildContext context, int index) => const SizedBox();

  @override
  bool structureChanged(MzSliverChildDelegate oldDelegate) => false;
}

Widget _indexedHost(
  TestRowsDelegate data, {
  MzSliverLayout layout = const MzListLayout(),
  ScrollController? scroll,
  MzReorderConfig? reorder,
  GlobalKey<MzSliverState>? controller,
}) => MaterialApp(
  home: CustomScrollView(
    controller: scroll,
    slivers: [
      MzSliver(
        delegate: data,
        layout: layout,
        reorder: reorder,
        key: controller,
      ),
    ],
  ),
);

Widget _row(BuildContext _, int i) => SizedBox(height: 10, key: ValueKey(i));

MzSliverItemKind _kindOf(int _) => MzSliverItemKind.item;

MzSliverChildBuilderDelegate _builder({
  int itemCount = 2,
  Object? dataVersion,
  MzItemKindBuilder? itemKindBuilder,
  double? itemExtent,
  ChildIndexGetter? findChildIndexCallback,
}) => MzSliverChildBuilderDelegate(
  childCount: itemCount,
  builder: _row,
  dataVersion: dataVersion,
  itemKindBuilder: itemKindBuilder,
  itemExtent: itemExtent,
  findChildIndexCallback: findChildIndexCallback,
);

void main() {
  group('structureChanged', () {
    test('rule 1: the same instance is unchanged', () {
      final a = _builder();
      expect(a.structureChanged(a), isFalse);
    });

    test('rule 2: another item count changed', () {
      expect(
        _builder(
          dataVersion: 1,
        ).structureChanged(_builder(itemCount: 3, dataVersion: 1)),
        isTrue,
      );
    });

    test('rule 3: no dataVersion, or another one, changed', () {
      expect(
        _builder(dataVersion: 1).structureChanged(_builder(dataVersion: 1)),
        isFalse,
      );
      expect(
        _builder(dataVersion: 1).structureChanged(_builder(dataVersion: 2)),
        isTrue,
      );
      expect(_builder(dataVersion: 1).structureChanged(_builder()), isTrue);
      expect(_builder().structureChanged(_builder(dataVersion: 1)), isTrue);
      // No version promises nothing: a new delegate is read again, as a
      // SliverList lays out again for a new delegate.
      expect(_builder().structureChanged(_builder()), isTrue);
    });

    test('rule 4: new closures under a held version are the same '
        'structure', () {
      // Closures written in build() are new on each rebuild.
      expect(
        _builder(
          itemKindBuilder: (_) => MzSliverItemKind.item,
          findChildIndexCallback: (_) => null,
          dataVersion: 1,
        ).structureChanged(
          _builder(
            itemKindBuilder: (_) => MzSliverItemKind.item,
            findChildIndexCallback: (_) => null,
            dataVersion: 1,
          ),
        ),
        isFalse,
      );
      expect(
        _builder(
          itemExtent: 10,
          dataVersion: 1,
        ).structureChanged(_builder(itemExtent: 20, dataVersion: 1)),
        isTrue,
      );
      expect(
        _builder(itemKindBuilder: _kindOf).structureChanged(_builder()),
        isTrue,
        reason: 'kinds given where there were none',
      );
      expect(
        MzSliverChildBuilderDelegate(
          childCount: 2,
          builder: _row,
          itemExtentBuilder: (_) => 10,
        ).structureChanged(_builder()),
        isTrue,
        reason: 'extents given where there were none',
      );
    });

    test('rule 2: another type of delegate changed', () {
      expect(
        MzSliverChildListDelegate(const [
          SizedBox(),
          SizedBox(),
        ]).structureChanged(_builder()),
        isTrue,
      );
    });
  });

  test('a builder delegate asserts its count and its extents', () {
    expect(
      () => MzSliverChildBuilderDelegate(childCount: -1, builder: _row),
      throwsAssertionError,
    );
    expect(
      () => MzSliverChildBuilderDelegate(
        childCount: 1,
        builder: _row,
        itemExtent: 10,
        itemExtentBuilder: (_) => 10,
      ),
      throwsAssertionError,
    );
  });

  test('a builder delegate looks keys up through its callback', () {
    expect(_builder().findChildIndexCallback, isNull);
    expect(_builder().findIndexByKey(const ValueKey(1)), isNull);
    final keyed = _builder(
      findChildIndexCallback: (key) => key == const ValueKey(1) ? 1 : null,
    );
    expect(keyed.findChildIndexCallback, isNotNull);
    expect(keyed.findIndexByKey(const ValueKey(1)), 1);
    expect(keyed.findIndexByKey(const ValueKey(5)), isNull);
  });

  test('a builder delegate reads kinds, extents and revisions', () {
    final data = MzSliverChildBuilderDelegate(
      childCount: 3,
      builder: _row,
      itemKindBuilder: (i) => i == 0
          ? const MzSliverItemKind.header(level: 0)
          : MzSliverItemKind.item,
      itemExtentBuilder: (i) => i == 0 ? 30 : null,
      revisionBuilder: (i) => 'r$i',
    );
    expect(data.kindOf(0), const MzSliverItemKind.header(level: 0));
    expect(data.kindOf(1), MzSliverItemKind.item);
    expect(data.extentOf(0), 30);
    expect(data.extentOf(1), isNull);
    expect(data.revisionOf(2), 'r2');
  });

  test('toString names the count and the version', () {
    expect(_builder(dataVersion: 3).toString(), contains('childCount: 2'));
    expect(_builder(dataVersion: 3).toString(), contains('dataVersion: 3'));
  });

  group('MzSliverChildListDelegate', () {
    const a = SizedBox(key: ValueKey('a'));
    const b = SizedBox(key: ValueKey('b'));

    test('flattens groups into rows with kinds and levels', () {
      final data = MzSliverChildListDelegate([
        const MzSliverGroup(
          header: MzSliverHeader(child: Text('h')),
          footer: MzSliverFooter(child: Text('f')),
          children: [
            a,
            MzSliverGroup(
              header: MzSliverHeader(pinned: false, child: Text('h2')),
              children: [b],
            ),
            SizedBox(),
          ],
        ),
        const SizedBox(),
      ]);
      expect(data.childCount, 7);
      expect(
        [for (var i = 0; i < 7; i++) data.kindOf(i)],
        [
          const MzSliverItemKind.header(level: 0),
          MzSliverItemKind.item,
          const MzSliverItemKind.header(level: 1, pinned: false),
          MzSliverItemKind.item,
          const MzSliverItemKind.itemAt(1),
          const MzSliverItemKind.footer(level: 0),
          // After a group, a plain child is at its own level again.
          const MzSliverItemKind.itemAt(0),
        ],
      );
      final index = MzSliverIndex.compileDelegate(data);
      expect(index.sectionOf(3), 2);
      expect(index.sectionOf(4), 0, reason: 'back in the outer group');
      expect(index.sectionOf(6), isNull, reason: 'the footer closed it');
      expect(data.sectionOf(1), 0);
      expect(data.sectionEndOf(1), 5);
      expect(data.dataVersion, isNotNull);

      final flat = MzSliverChildListDelegate(const [
        MzSliverHeader(child: Text('h')),
        SizedBox(),
        MzSliverFooter(child: Text('f')),
      ]);
      expect(flat.kindOf(0), const MzSliverItemKind.header(level: 0));
      expect(flat.kindOf(2), const MzSliverItemKind.footer(level: 0));
    });

    test('finds its children by key', () {
      final data = MzSliverChildListDelegate(const [a, b]);
      expect(data.findChildIndexCallback, isNotNull);
      expect(data.findIndexByKey(const ValueKey('b')), 1);
      expect(data.findIndexByKey(const ValueKey('c')), isNull);
    });

    test('a group is not a widget to build', () {
      expect(
        () => const MzSliverGroup(
          header: MzSliverHeader(child: SizedBox()),
          children: [],
        ).build(_FakeContext()),
        throwsFlutterError,
      );
    });
  });

  // A grouped builder of one item extent, told no section starts, reads
  // every kind once to index its items, not once more for each extent.
  test('compiling reads each kind once', () {
    for (final extentBuilder in [false, true]) {
      var kinds = 0;
      var extents = 0;
      final delegate = MzSliverChildBuilderDelegate(
        childCount: 1000,
        builder: _row,
        itemKindBuilder: (i) {
          kinds++;
          return i % 50 == 0
              ? const MzSliverItemKind.header(level: 0)
              : MzSliverItemKind.item;
        },
        itemExtent: extentBuilder ? null : 40,
        itemExtentBuilder: extentBuilder
            ? (i) {
                extents++;
                return i % 50 == 0 ? null : 40;
              }
            : null,
      );
      final index = MzSliverIndex.of(delegate);
      expect(kinds, 1000, reason: '$extentBuilder');
      expect(extents, extentBuilder ? 1000 : 0);
      for (final i in [0, 1, 49, 50, 999]) {
        expect(index.declaredExtentAt(i), delegate.extentOf(i));
      }
    }
  });

  test('base MzSliverChildDelegate defaults return plain ungrouped items', () {
    const delegate = _MinimalDelegate();
    expect(delegate.kindOf(0), MzSliverItemKind.item);
    expect(delegate.sectionOf(0), isNull);
    expect(delegate.sectionEndOf(0), isNull);
    expect(delegate.findChildIndexCallback, isNull);
    expect(delegate.dataVersion, isNull);
    expect(delegate.extentOf(0), isNull);
    expect(delegate.revisionOf(0), isNull);
  });

  group('indexed delegate', () {
    testWidgets(
      'indexed construction builds caller entities directly and lazily',
      (tester) async {
        final entities = List.generate(10000, (i) => _Entity('$i'));
        final built = <_Entity>[];
        final data = testIndexed(
          itemCount: entities.length,
          idAt: (i) => entities[i].id,
          extentAt: (_) => 40,
          itemBuilder: (context, i) {
            built.add(entities[i]);
            return SizedBox(height: 40, child: Text(entities[i].id));
          },
        );
        await tester.pumpWidget(_indexedHost(data));
        expect(built.length, lessThan(60));
        expect(
          built.every((item) => identical(item, entities[int.parse(item.id)])),
          isTrue,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('indexed nested pins preserve original grid geometry', (
      tester,
    ) async {
      final data = testIndexed(
        itemCount: 42,
        idAt: (i) => i == 0
            ? 'outer'
            : i == 1
            ? 'inner'
            : 'row$i',
        kindAt: (i) => i < 2 ? TestRowKind.header : TestRowKind.item,
        sectionIdAt: (i) => i == 0
            ? null
            : i == 1
            ? 'outer'
            : 'inner',
        extentAt: (_) => 40,
        itemBuilder: (_, i) => SizedBox(height: 40, child: Text('row$i')),
      );
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _indexedHost(
          data,
          scroll: scroll,
          layout: const MzGridLayout(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisExtent: 40,
            ),
          ),
        ),
      );
      scroll.jumpTo(200);
      await tester.pump();
      expect(tester.getTopLeft(find.text('row0')).dy, closeTo(0, 0.5));
      expect(tester.getTopLeft(find.text('row1')).dy, closeTo(40, 0.5));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('indexed footer pins, its list reading every row once', (
      tester,
    ) async {
      var reads = 0;
      TestRowsDelegate source() => testIndexed(
        itemCount: 10000,
        idAt: (i) {
          reads++;
          return '$i';
        },
        kindAt: (i) => i == 0
            ? TestRowKind.header
            : i == 9999
            ? TestRowKind.footer
            : TestRowKind.item,
        sectionIdAt: (i) => i == 0 ? null : '0',
        extentAt: (_) => 40,
        itemBuilder: (_, i) => SizedBox(height: 40, child: Text('row$i')),
      );
      await tester.pumpWidget(_indexedHost(source()));
      expect(reads, lessThan(10100));
      expect(tester.getTopLeft(find.text('row9999')).dy, closeTo(560, 0.5));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('indexed layout-only swaps preserve child builder lifetime', (
      tester,
    ) async {
      var builds = 0;
      final data = testIndexed(
        itemCount: 8,
        idAt: (i) => '$i',
        extentAt: (_) => 40,
        itemBuilder: (_, i) {
          builds++;
          return SizedBox(height: 40, child: Text('$i'));
        },
        dataVersion: 1,
      );
      await tester.pumpWidget(_indexedHost(data));
      final before = builds;
      await tester.pumpWidget(
        _indexedHost(
          data,
          layout: const MzGridLayout(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisExtent: 40,
            ),
          ),
        ),
      );
      expect(builds, before);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('indexed metadata keeps the list reorder and state lifecycle', (
      tester,
    ) async {
      final first = GlobalKey<MzSliverState>();
      final second = GlobalKey<MzSliverState>();
      final calls = <(int, int)>[];
      final data = testIndexed(
        itemCount: 5,
        idAt: (i) => '$i',
        extentAt: (_) => 40,
        itemBuilder: (_, i) => SizedBox(height: 40, child: Text('$i')),
      );
      final config = MzReorderConfig(
        onReorder: itemMoves((from, to) => calls.add((from, to))),
      );
      await tester.pumpWidget(
        _indexedHost(data, reorder: config, controller: first),
      );
      expect(first.currentState?.mounted ?? false, isTrue);
      first.currentState!.moveItem(0, 3);
      expect(calls, [(0, 3)]);
      await tester.pumpWidget(
        _indexedHost(data, reorder: config, controller: second),
      );
      expect(first.currentState, isNull);
      expect(second.currentState?.mounted ?? false, isTrue);
      await tester.pumpWidget(_indexedHost(data));
      expect(second.currentState, isNull);
      await tester.pumpWidget(
        _indexedHost(data, reorder: config, controller: first),
      );
      expect(first.currentState?.mounted ?? false, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(first.currentState, isNull);
    });

    test('indexed counts, key lookup, and itemAt public types validate', () {
      expect(
        () => testIndexed(
          itemCount: -1,
          idAt: (_) => '',
          itemBuilder: (_, _) => const SizedBox(),
        ),
        throwsAssertionError,
      );
      const kinds = [TestRowKind.header, TestRowKind.item, TestRowKind.footer];
      final data = testIndexed(
        itemCount: 3,
        idAt: (i) => 's$i',
        kindAt: (i) => kinds[i],
        sectionIdAt: (i) => i == 0 ? null : 's0',
        extentAt: (i) => 10.0 + i,
        itemBuilder: (_, i) => const SizedBox(),
      );
      expect(data.findIndexByKey(const ValueKey('s2')), 2);
      expect(data.findIndexByKey(const ValueKey(2)), isNull);
      expect(data.itemAt(0).kind, TestRowKind.header);
      expect(data.itemAt(1).kind, TestRowKind.item);
      expect(data.itemAt(2).kind, TestRowKind.footer);
      expect(data.itemAt(1).id, 's1');
      expect(data.itemAt(1).parent, 's0');
      expect(data.itemAt(2).extent, 12);
    });

    testWidgets(
      'a pinned footer over a row cannot be picked up when canDrag rejects it',
      (tester) async {
        final ids = ['H', for (var i = 0; i < 20; i++) 'i$i', 'H/f'];
        TestRowKind kind(String id) => id == 'H'
            ? TestRowKind.header
            : id == 'H/f'
            ? TestRowKind.footer
            : TestRowKind.item;
        final starts = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 400,
                child: CustomScrollView(
                  slivers: [
                    MzSliver(
                      reorder: MzReorderConfig(
                        longPressEnabled: true,
                        canDrag: (i) => kind(ids[i]) == TestRowKind.item,
                        onReorderStart: (i) => starts.add(ids[i]),
                        onReorder: (_) {},
                      ),
                      delegate: testIndexed(
                        itemCount: ids.length,
                        idAt: (i) => ids[i],
                        kindAt: (i) => kind(ids[i]),
                        sectionIdAt: (i) => ids[i] == 'H' ? null : 'H',
                        extentAt: (i) => ids[i] == 'H/f' ? 16 : 40,
                        itemBuilder: (_, i) => SizedBox(
                          height: ids[i] == 'H/f' ? 16 : 40,
                          child: Text(ids[i]),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        Future<void> longPress(Offset at) async {
          final gesture = await tester.startGesture(at);
          await tester.pump(const Duration(milliseconds: 600));
          await gesture.moveBy(const Offset(0, -30));
          await tester.pump(const Duration(milliseconds: 50));
          await gesture.up();
          await tester.pumpAndSettle();
        }

        // The footer pins over the bottom 16 px.
        await longPress(const Offset(150, 392));
        expect(starts, isEmpty);
        // A row still picks up.
        await longPress(tester.getCenter(find.text('i2')));
        expect(starts, ['i2']);
      },
    );
  });
}

class _FakeContext extends Fake implements BuildContext {}
