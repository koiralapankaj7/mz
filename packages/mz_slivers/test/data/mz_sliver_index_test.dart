import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';

import '../support/fuzz_seeds.dart';
import '../support/index_tables.dart';
import '../support/test_rows.dart';

const MzSliverItemKind _item = MzSliverItemKind.item;
MzSliverItemKind _h(int level, {bool pinned = true}) =>
    MzSliverItemKind.header(level: level, pinned: pinned);
MzSliverItemKind _f(int level, {bool pinned = true}) =>
    MzSliverItemKind.footer(level: level, pinned: pinned);

MzSliverIndex _compileKinds(List<MzSliverItemKind> kinds) =>
    testIndex(itemCount: kinds.length, kindAt: (i) => kinds[i]);

/// A random nested list, as kinds and as the equivalent entries with ids.
(List<MzSliverItemKind>, List<TestRow>) _randomNestedList(int seed) {
  final random = math.Random(seed);
  final kinds = <MzSliverItemKind>[];
  final entries = <TestRow>[];
  Widget build(BuildContext _) => const SizedBox();
  void items(int count, MzSliverItemKind kind, String? section) {
    for (var i = 0; i < count; i++) {
      final id = '${entries.length}';
      kinds.add(kind);
      entries.add(TestRow.item(id: id, parent: section, builder: build));
    }
  }

  void group(int level, String? parent) {
    final pinned = random.nextInt(3) > 0;
    final id = '${entries.length}';
    kinds.add(_h(level, pinned: pinned));
    entries.add(
      pinned
          ? TestRow.header(id: id, parent: parent, builder: build)
          : TestRow.section(id: id, parent: parent, builder: build),
    );
    items(random.nextInt(4), _item, id);
    if (level < 3) {
      for (var g = random.nextInt(3); g > 0; g--) {
        group(level + 1, id);
      }
    }
    items(random.nextInt(3), MzSliverItemKind.itemAt(level + 1), id);
    if (pinned && random.nextBool()) {
      kinds.add(_f(level));
      entries.add(
        TestRow.footer(id: '${entries.length}', parent: id, builder: build),
      );
    }
  }

  for (var g = 1 + random.nextInt(4); g > 0; g--) {
    group(0, null);
    items(random.nextInt(3), _item, null);
  }
  return (kinds, entries);
}

void _sameIndex(MzSliverIndex actual, MzSliverIndex expected) {
  expect(actual.itemCount, expected.itemCount);
  expect(actual.flags, orderedEquals(expected.flags));
  expect(actual.depths, orderedEquals(expected.depths));
  expect(actual.parentIndex, orderedEquals(expected.parentIndex));
  expect(
    actual.declared.map((v) => v.isNaN ? 'unset' : v),
    orderedEquals(expected.declared.map((v) => v.isNaN ? 'unset' : v)),
  );
  expect(actual.pinnedIndicesSorted, expected.pinnedIndicesSorted);
  expect(actual.headerIndices, expected.headerIndices);
  expect(actual.headerBoundaries, expected.headerBoundaries);
  expect(actual.anchorOfFooter, expected.anchorOfFooter);
  expect(actual.footersByDepth, expected.footersByDepth);
  expect(actual.sortedFooterDepths, expected.sortedFooterDepths);
  expect(actual.maxPinDepth, expected.maxPinDepth);
  expect(actual.hasHeaders, expected.hasHeaders);
  expect(actual.hasFooters, expected.hasFooters);
}

TestRowsDelegate _nested(List<String> trace, {String? failingSelector}) =>
    testIndexed(
      itemCount: 1000,
      idAt: (i) {
        trace.add('id$i');
        if (failingSelector == 'id' && i == 3) throw StateError('id');
        return '$i';
      },
      kindAt: (i) {
        trace.add('kind$i');
        if (failingSelector == 'kind' && i == 3) throw StateError('kind');
        return switch (i % 100) {
          0 || 1 => TestRowKind.header,
          97 || 98 || 99 => TestRowKind.footer,
          _ => TestRowKind.item,
        };
      },
      sectionIdAt: (i) {
        trace.add('section$i');
        if (failingSelector == 'section' && i == 3) {
          throw StateError('section');
        }
        final base = i - i % 100;
        return switch (i % 100) {
          0 || 97 => null,
          1 || 99 => '$base',
          _ => '${base + 1}',
        };
      },
      extentAt: (i) {
        trace.add('extent$i');
        if (failingSelector == 'extent' && i == 3) throw StateError('extent');
        return i % 7 == 0 ? null : 32 + i % 3 * 8;
      },
      itemBuilder: (_, _) => throw StateError('compilation built widget'),
    );

/// The errors [run] reports.
List<Object> _reportedBy(VoidCallback run) {
  final errors = <Object>[];
  final before = FlutterError.onError;
  FlutterError.onError = (details) => errors.add(details.exception);
  try {
    run();
  } finally {
    FlutterError.onError = before;
  }
  return errors;
}

void main() {
  test('indexed compilation preserves complete nested metadata and order', () {
    final oldTrace = <String>[];
    final oldData = _nested(oldTrace);
    final expected = testCompile(
      itemCount: oldData.itemCount,
      itemAt: oldData.itemAt,
    );
    final trace = <String>[];
    final actual = MzSliverIndex.of(_nested(trace));
    _sameIndex(actual, expected);
    // Each row's kind and extent are read once, and no row is built.
    for (final selector in ['id', 'kind', 'section', 'extent']) {
      expect(
        trace.where((t) => t.startsWith(selector)),
        hasLength(oldData.itemCount),
      );
    }
  });

  for (final selector in ['id', 'kind', 'section', 'extent']) {
    test('a $selector callback that throws costs that row its answer', () {
      final index = MzSliverIndex.of(_nested([]));
      late MzSliverIndex failed;
      final errors = _reportedBy(
        () => failed = MzSliverIndex.of(_nested([], failingSelector: selector)),
      );
      expect(errors, everyElement(isStateError));
      expect(errors, isNotEmpty);
      expect(failed.itemCount, index.itemCount);
      for (var i = 0; i < index.itemCount; i++) {
        if (i == 3) continue;
        expect(failed.declaredAt(i), index.declaredAt(i), reason: 'row $i');
      }
    });
  }

  test('a delegate compiles like its rows', () {
    final data = testRowsAt(
      itemCount: 30,
      itemAt: (i) => TestRow.item(id: '$i', builder: (_) => const SizedBox()),
    );
    final expected = testCompile(
      itemCount: data.itemCount,
      itemAt: data.itemAt,
    );
    _sameIndex(MzSliverIndex.of(data), expected);
  });

  test('empty/default selectors', () {
    for (final count in [0, 100]) {
      final data = testIndexed(
        itemCount: count,
        idAt: (i) => '$i',
        itemBuilder: (_, _) => throw StateError('widget built'),
      );
      final first = MzSliverIndex.of(data);
      final second = MzSliverIndex.of(data);
      _sameIndex(first, second);
      expect(first.flags, everyElement(0));
      expect(first.depths, everyElement(-1));
      expect(first.declared, everyElement(isNaN));
    }
  });

  test('section lookup reuse matches equal but non-identical parent ids', () {
    MzSliverIndex compile({required bool shareInstances}) {
      final shared = ['s0', 's1'];
      String section(int s) =>
          shareInstances ? shared[s] : String.fromCharCodes('s$s'.codeUnits);
      return MzSliverIndex.of(
        testIndexed(
          itemCount: 8,
          idAt: (i) => switch (i) {
            0 => 's0',
            4 => 's1',
            _ => 'item$i',
          },
          kindAt: (i) =>
              i == 0 || i == 4 ? TestRowKind.header : TestRowKind.item,
          sectionIdAt: (i) => switch (i) {
            0 => null,
            4 => section(0),
            < 4 => section(0),
            _ => section(1),
          },
          itemBuilder: (_, _) => const SizedBox(),
        ),
      );
    }

    final shared = compile(shareInstances: true);
    final fresh = compile(shareInstances: false);
    expect(fresh.parentIndex, shared.parentIndex);
    expect(fresh.depths, shared.depths);
    expect(shared.parentIndex, [-1, 0, 0, 0, 0, 4, 4, 4]);
  });

  group('footer sectionId', () {
    test('naming an TestRow is rejected', () {
      Widget b(BuildContext _) => const SizedBox();
      final items = <TestRow>[
        TestRow.header(id: 'h0', builder: b),
        TestRow.item(id: 'a', parent: 'h0', builder: b),
        TestRow.footer(id: 'f0', parent: 'h0', builder: b),
        TestRow.section(id: 's1', builder: b),
        TestRow.item(id: 'b', parent: 's1', builder: b),
        TestRow.footer(id: 'f1', parent: 's1', builder: b),
      ];
      final throwsSectionFooter = throwsA(
        isA<FlutterError>().having(
          (e) => e.message,
          'message',
          allOf(contains('footer at index 5'), contains('not pinned')),
        ),
      );
      expect(
        () => testCompile(itemCount: items.length, itemAt: (i) => items[i]),
        throwsSectionFooter,
      );
    });

    test('naming a header nested in an TestRow is accepted', () {
      Widget b(BuildContext _) => const SizedBox();
      final items = <TestRow>[
        TestRow.section(id: 's', builder: b),
        TestRow.header(id: 'h', parent: 's', builder: b),
        TestRow.item(id: 'a', parent: 'h', builder: b),
        TestRow.footer(id: 'f', parent: 'h', builder: b),
      ];
      final index = testCompile(
        itemCount: items.length,
        itemAt: (i) => items[i],
      );
      expect(index.debugTables()['anchorOfFooter'], {3: 1});
    });
  });

  test('a delegate compiles loose sections', () {
    const section = MzSliverItemKind.header(level: 0, pinned: false);
    final items = MzSliverIndex.of(
      testIndexed(
        itemCount: 4,
        idAt: (i) => const ['s', 'a', 'b', 't'][i],
        kindAt: (i) =>
            i == 0 || i == 3 ? TestRowKind.section : TestRowKind.item,
        sectionIdAt: (i) => i == 1 || i == 2 ? 's' : null,
        extentAt: (i) => i == 1 || i == 2 ? 20 : null,
        itemBuilder: (_, _) => const SizedBox(),
      ),
    );
    expect(items.hasLooseSections, isTrue);
    expect(items.kindAt(0), section);
    expect(items.kindAt(3), section);
    expect(items.sectionOf(1), 0);
    expect(items.declaredExtentAt(1), 20);
  });

  test('read access', () {
    final index = testCompile(
      itemCount: 5,
      itemAt: (i) => [
        TestRow.header(id: 'h', builder: (_) => const SizedBox()),
        TestRow.section(id: 's', parent: 'h', builder: (_) => const SizedBox()),
        TestRow.item(
          id: 'i',
          parent: 's',
          extent: 12,
          builder: (_) => const SizedBox(),
        ),
        TestRow.footer(id: 'f', parent: 'h', builder: (_) => const SizedBox()),
        TestRow.item(id: 'top', builder: (_) => const SizedBox()),
      ][i],
    );
    expect(index.itemCount, 5);
    expect(
      [for (var i = 0; i < 5; i++) index.kindAt(i)],
      [
        const MzSliverItemKind.header(level: 0),
        const MzSliverItemKind.header(level: 1, pinned: false),
        MzSliverItemKind.item,
        const MzSliverItemKind.footer(level: 0),
        MzSliverItemKind.item,
      ],
    );
    expect(
      [for (var i = 0; i < 5; i++) index.sectionOf(i)],
      [null, 0, 1, 0, null],
    );
    expect(
      [for (var i = 0; i < 5; i++) index.pinParentOf(i)],
      [null, 0, 0, 0, null],
    );
    expect(index.declaredExtentAt(2), 12);
    expect(index.declaredExtentAt(0), isNull);
    expect(
      index.toString(),
      endsWith('(itemCount: 5, headers: 1, footers: 1, loose sections: 1)'),
    );
    final flags = index.debugTables()['flags']! as List<int>;
    expect(() => flags[0] = 0, throwsUnsupportedError);
  });

  test('sectionStarts lists every section start, pinned or not', () {
    final index = testIndex(
      itemCount: 7,
      kindAt: (i) => const [
        MzSliverItemKind.header(level: 0),
        MzSliverItemKind.header(level: 1, pinned: false),
        MzSliverItemKind.item,
        MzSliverItemKind.footer(level: 1, pinned: false),
        MzSliverItemKind.header(level: 1),
        MzSliverItemKind.item,
        MzSliverItemKind.item,
      ][i],
    );
    expect(index.sectionStarts, [0, 1, 4]);
    expect(() => index.sectionStarts.add(5), throwsUnsupportedError);
    expect(testIndex(itemCount: 3).sectionStarts, isEmpty);
  });

  group('levels and loose footers', () {
    test('headers, level gaps, itemAt, and footers set parents/boundaries', () {
      final index = _compileKinds([
        _h(0),
        _h(1),
        _item,
        _h(1),
        _item,
        _h(0),
        _item,
      ]);
      expect(index.sectionOf(1), 0);
      expect(index.sectionOf(2), 1);
      expect(index.sectionOf(3), 0);
      expect(index.sectionOf(4), 3);
      expect(index.sectionOf(5), isNull);
      expect(index.sectionOf(6), 5);
      expect(index.nextHeaderBoundaryOf(1), 3);
      expect(index.nextHeaderBoundaryOf(3), 5);
      expect(index.nextHeaderBoundaryOf(0), 5);
      expect(index.kindAt(3), _h(1));
      expect(index.kindAt(4), _item);

      final gap = _compileKinds([_h(0), _h(2), _item, _h(1), _item]);
      expect(gap.sectionOf(1), 0);
      expect(gap.sectionOf(3), 0);
      expect(gap.sectionOf(4), 3);
      expect(gap.kindAt(1), _h(2));
      expect(gap.kindAt(3), _h(1));
      expect(gap.nextSectionBoundaryOf(1), 3);

      final at1 = _compileKinds([
        _h(0),
        _h(1),
        _item,
        const MzSliverItemKind.itemAt(1),
        _h(0),
      ]);
      expect(at1.sectionOf(2), 1);
      expect(at1.sectionOf(3), 0);
      expect(at1.pinParentOf(3), 0);

      final at0 = _compileKinds([
        _h(0),
        _h(1),
        _item,
        const MzSliverItemKind.itemAt(0),
      ]);
      expect(at0.sectionOf(3), isNull);
      expect(at0.pinParentOf(3), isNull);

      final footer = _compileKinds([_h(0), _h(1), _item, _f(0), _item]);
      expect(footer.anchorOfFooter, {3: 0});
      expect(footer.pinParentOf(3), 0);
      expect(footer.kindAt(3), _f(0));
      expect(footer.sectionOf(4), isNull);

      final orphan = _compileKinds([_h(1), _item, _f(0)]);
      expect(orphan.anchorOfFooter, isNull);
      expect(orphan.pinParentOf(2), isNull);
      expect(orphan.hasFooters, isTrue);

      expect(
        () => _compileKinds([_h(0, pinned: false), _item, _f(0)]),
        throwsA(isA<FlutterError>()),
      );
    });

    test('footers that do not pin close pinned and unpinned sections', () {
      final index = _compileKinds([
        _h(0),
        _item,
        _f(0, pinned: false),
        _item,
        _h(0),
        _item,
      ]);
      expect(index.isLooseFooter(2), isTrue);
      expect(index.flags[2], 0);
      expect(index.pinnedIndicesSorted, [0, 4]);
      expect(index.hasFooters, isFalse);
      expect(index.anchorOfFooter, isNull);
      expect(index.sectionOf(2), 0);
      expect(index.sectionOf(3), isNull);
      expect(index.kindAt(2), _f(0, pinned: false));
      expect(index.kindAt(2).toString(), contains('pinned: false'));
      expect(index.kindAt(2).isFooter, isTrue);

      final nested = _compileKinds([
        _h(0, pinned: false),
        _h(1, pinned: false),
        _item,
        _f(1, pinned: false),
        _item,
        _f(0, pinned: false),
      ]);
      expect(nested.sectionOf(3), 1);
      expect(nested.sectionOf(4), 0);
      expect(nested.sectionOf(5), 0);
      expect(nested.kindAt(5), _f(0, pinned: false));
      expect(nested.pinnedIndicesSorted, isEmpty);
    });

    test(
      'kinds compile to the same tables as entries with ids (200 seeds)',
      () {
        for (final seed in fuzzSeeds(200)) {
          final (kinds, entries) = _randomNestedList(seed);
          final byKinds = _compileKinds(kinds);
          final byIds = testCompile(
            itemCount: entries.length,
            itemAt: (i) => entries[i],
          );
          expect(
            byKinds.debugTables(),
            byIds.debugTables(),
            reason: 'seed $seed',
          );
          for (var i = 0; i < kinds.length; i++) {
            final kind = kinds[i];
            expect(
              byKinds.kindAt(i),
              kind.isItem ? _item : kind,
              reason: 'seed $seed entry $i',
            );
          }
        }
      },
    );
  });

  group('helpers, bounds, validation, and 10k sections', () {
    test('mzLowerBound and MzSectionSpace.fromGaps handle edge cases', () {
      expect(mzLowerBound(const [], 0), 0);
      expect(mzLowerBound(const [1, 3, 3, 7], 0), 0);
      expect(mzLowerBound(const [1, 3, 3, 7], 3), 1);
      expect(mzLowerBound(const [1, 3, 3, 7], 4), 3);
      expect(mzLowerBound(const [1, 3, 3, 7], 9), 4);
      expect(mzLowerBound(const [1, 3, 5, 7, 9], 5, 1, 4), 2);
      expect(mzLowerBound(const [1, 3, 5, 7, 9], 8, 1, 4), 4);

      expect(
        identical(MzSectionSpace.fromGaps(const {}), MzSectionSpace.empty),
        isTrue,
      );
      final space = MzSectionSpace.fromGaps({10: 12, 0: 4, 5: 8});
      expect(space.length, 3);
      expect(
        [space[0], space[3], space[5], space[10], space[11]],
        [4, 0, 8, 12, 0],
      );
      expect([space[5], space[0]], [8, 4]);
      expect(
        MzSectionSpace.same(
          space,
          MzSectionSpace.fromGaps({0: 4, 5: 8, 10: 12}),
        ),
        isTrue,
      );
      // Forward jump past the 4-step linear scan uses mzLowerBound.
      final many = MzSectionSpace.fromGaps({
        for (var i = 0; i < 12; i++) i * 10: i + 1.0,
      });
      expect(many[0], 1);
      expect(many[90], 10);

      // sectionEndOf trims trailing non-section items.
      final kinds = [
        _h(0),
        _item,
        _item,
        const MzSliverItemKind.itemAt(0),
        _item,
        _f(0),
      ];
      final index = testIndex(itemCount: kinds.length, kindAt: (i) => kinds[i]);
      expect(index.topLevelFooters, [5]);
      expect(index.sectionEndOf(0), 3);
    });

    test('_seek bounds check throws without poisoning cursor', () {
      final index = testIndex(
        itemCount: 10,
        kindAt: (i) => i % 5 == 0 ? _h(0) : _item,
        extentAt: (i) => i % 5 == 0 ? 32 : 48,
      );
      expect(() => index.flagsAt(-1), throwsRangeError);
      expect(() => index.flagsAt(10), throwsRangeError);
      expect(() => index.declaredAt(-5), throwsRangeError);
      expect(() => index.declaredAt(10), throwsRangeError);
      expect(
        [index.flagsAt(0), index.flagsAt(1), index.flagsAt(5)],
        [mzPinHeaderFlag, 0, mzPinHeaderFlag],
      );
      expect(index.isPinnedHeaderAt(0), isTrue);
      expect(index.isPinnedHeaderAt(1), isFalse);
      expect(index.isPinnedFooterAt(0), isFalse);
      final withFooter = _compileKinds([_h(0), _item, _f(0)]);
      expect(withFooter.flagsAt(2), mzPinFooterFlag);
      expect(withFooter.isPinnedFooterAt(2), isTrue);
      expect(withFooter.isPinnedHeaderAt(2), isFalse);
      expect([index.declaredAt(0), index.declaredAt(6)], [32, 48]);
    });

    test(
      'a negative, NaN or infinite extent is reported and measures its row',
      () {
        for (final bad in [
          -1.0,
          double.nan,
          double.infinity,
          double.negativeInfinity,
        ]) {
          final delegate = MzSliverChildBuilderDelegate(
            childCount: 3,
            itemExtentBuilder: (i) => i == 1 ? bad : 40,
            builder: (_, _) => const SizedBox(),
          );
          expect(() => delegate.extentOf(1), throwsAssertionError);
          late MzSliverIndex index;
          expect(_reportedBy(() => index = MzSliverIndex.of(delegate)), [
            isAssertionError,
          ]);
          expect(index.declared, [40, isNaN, 40]);
        }
      },
    );

    test('compiles 10,000 nested sections without hash-map blowup', () {
      const sections = 10000;
      const stride = 5;
      final index = testIndex(
        itemCount: sections * stride,
        kindAt: (i) => switch (i % stride) {
          0 => _h(0),
          1 => _h(1, pinned: (i ~/ stride).isEven),
          4 => _f(0),
          _ => _item,
        },
      );
      expect(index.sectionIndices.length, sections * 2);
      expect(index.headerIndices.length, sections + sections ~/ 2);
      expect(index.anchorOfFooter?.length, sections);
      expect(index.sectionParentAt(3), 1);
      expect(index.pinParentAt(3), 1);
      expect(index.sectionParentAt(8), 6);
      expect(index.pinParentAt(8), 5);
    });
  });
}
