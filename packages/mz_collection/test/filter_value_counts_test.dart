// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

/// A row of a job cost table.
typedef _Line = ({String phase, String? vendor, int amount});

const _lines = <_Line>[
  (phase: 'Design', vendor: 'Acme', amount: 10),
  (phase: 'Design', vendor: 'Bolt', amount: 20),
  (phase: 'Build', vendor: 'Acme', amount: 30),
  (phase: 'Build', vendor: null, amount: 40),
  (phase: 'Build', vendor: 'Acme', amount: 50),
  (phase: 'Close', vendor: 'Bolt', amount: 60),
];

void main() {
  late Filter<_Line, String> phase;
  late Filter<_Line, String?> vendor;
  late Filter<_Line, int> bigger;
  late FilterManager<_Line> manager;

  setUp(() {
    phase = Filter<_Line, String>(
      id: 'phase',
      test: (line, value) => line.phase == value,
    );
    vendor = Filter<_Line, String?>(
      id: 'vendor',
      test: (line, value) => line.vendor == value,
    );
    bigger = Filter<_Line, int>(
      id: 'bigger',
      test: (line, value) => line.amount > value,
    );
    manager = FilterManager<_Line>(filters: [phase, vendor, bigger]);
  });

  tearDown(() => manager.dispose());

  group('FilterManager.countValues', () {
    test('counts every item while no filter is active', () {
      expect(manager.countValues(_lines, (line) => line.vendor), {
        'Acme': 3,
        'Bolt': 2,
        null: 1,
      });
    });

    test('counts the items the other filters keep, not its own', () {
      vendor.add('Acme');
      phase.add('Build');
      // Phase values ignore the phase filter: every phase keeps its count
      // among Acme's lines, so picking phases does not hide any.
      expect(manager.countValues(_lines, (l) => l.phase, except: 'phase'), {
        'Design': 1,
        'Build': 2,
      });
      // Vendor values ignore the vendor filter but follow the phase one.
      expect(manager.countValues(_lines, (l) => l.vendor, except: 'vendor'), {
        'Acme': 2,
        null: 1,
      });
      // Without an exception, every filter applies.
      expect(manager.countValues(_lines, (l) => l.vendor), {'Acme': 2});
    });

    test('an exception naming no filter counts with every filter', () {
      bigger.add(35);
      expect(manager.countValues(_lines, (l) => l.phase, except: 'nope'), {
        'Build': 2,
        'Close': 1,
      });
    });

    test('remote filters do not count locally', () {
      final remote = Filter<_Line, String>(
        id: 'remote',
        test: (line, value) => false,
        source: TransformSource.remote,
        values: const ['x'],
      );
      manager.add(remote);
      expect(manager.countValues(_lines, (l) => l.phase).values.sum, 6);
    });

    test('or mode keeps an item one of the other filters passes', () {
      final or = FilterManager<_Line>(
        filters: [phase, vendor, bigger],
        mode: CompositionMode.or,
      );
      addTearDown(or.dispose);
      phase.add('Design');
      bigger.add(55);
      // The phase filter is left out: only "amount over 55" is left.
      expect(or.countValues(_lines, (l) => l.phase, except: 'phase'), {
        'Close': 1,
      });
      // Every filter: Design's lines or the 60.
      expect(or.countValues(_lines, (l) => l.phase), {
        'Design': 2,
        'Close': 1,
      });
      // With the only active filter left out, every item counts.
      bigger.clear();
      expect(
        or.countValues(_lines, (l) => l.phase, except: 'phase').values.sum,
        6,
      );
    });

    test('a custom expression passes the left-out filter', () {
      phase.add('Build');
      vendor.add('Bolt');
      // (phase AND NOT vendor) OR bigger.
      manager.setExpression((phase.ref & ~vendor.ref) | bigger.ref);
      bigger.add(55);
      // All filters: Build lines not from Bolt, or the 60.
      expect(manager.countValues(_lines, (l) => l.amount), {
        30: 1,
        40: 1,
        50: 1,
        60: 1,
      });
      // Without the vendor filter it passes as an empty filter does in
      // an expression: every item passes it, so NOT vendor passes none
      // and only the 60 is left.
      expect(manager.countValues(_lines, (l) => l.amount, except: 'vendor'), {
        60: 1,
      });
      // Without the phase filter: lines not from Bolt, or the 60.
      expect(manager.countValues(_lines, (l) => l.vendor, except: 'phase'), {
        'Acme': 3,
        null: 1,
        'Bolt': 1,
      });
    });

    test('counts NaN as one value', () {
      expect(
        manager
            .countValues(_lines, (l) => l.amount > 30 ? 0 / 0 : l.amount)
            .entries
            .map((e) => ('${e.key}', e.value)),
        [('10', 1), ('20', 1), ('30', 1), ('NaN', 3)],
      );
    });

    test('reads each value once per kept item', () {
      var reads = 0;
      phase.add('Build');
      manager.countValues(_lines, (line) {
        reads++;
        return line.vendor;
      }, except: 'vendor');
      expect(reads, 3);
    });

    test('100k items are each read once at most', () {
      final many = [
        for (var i = 0; i < 100000; i++)
          (
            phase: 'P${i % 40}',
            vendor: i % 7 == 0 ? null : 'V${i % 300}',
            amount: i,
          ),
      ];
      phase.addAll(['P1', 'P2', 'P3']);
      bigger.add(1000);
      var reads = 0;
      final counts = manager.countValues(
        many,
        (line) {
          reads++;
          return line.vendor;
        },
        except: 'vendor',
      );
      expect(counts.values.sum, 7425);
      expect(reads, 7425, reason: 'only the items the other filters pass');
    });
  });
}

extension on Iterable<int> {
  int get sum => fold(0, (a, b) => a + b);
}
