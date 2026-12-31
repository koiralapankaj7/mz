// HighlightRules: the rule logic of mz_table's MzHighlightRules
// (mz_highlight_rules_test, mz_highlight_rules_apply_test,
// mz_table_view_highlight_rules_test), with the field statistics kept per
// change instead of read again over every row (review M5).

import 'dart:convert';
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, int? amount, DateTime? due, String note});

_Row _row(int i, {int? amount, DateTime? due, String note = ''}) =>
    (id: 'r$i', amount: amount ?? i, due: due, note: note);

/// Counts the values read.
int _reads = 0;

Object? _valueOf(_Row row, Object field) {
  _reads++;
  return switch (field) {
    'amount' => row.amount,
    'due' => row.due,
    'note' => row.note,
    _ => null,
  };
}

HighlightRules<_Row, String> _rules(
  List<_Row> rows,
  List<HighlightRule<String>> rules, {
  DateTime Function()? today,
  String? Function(_Row row, Object field)? textOf,
}) {
  final result = HighlightRules<_Row, String>(
    rows: () => rows,
    valueOf: _valueOf,
    rules: rules,
    today: today,
    textOf: textOf,
  );
  addTearDown(result.dispose);
  return result;
}

List<String> _styles(HighlightRules<_Row, String> rules, _Row row, Object f) =>
    [for (final rule in rules.rulesAt(row, f)) rule.style];

void main() {
  setUp(() => _reads = 0);

  test('edits notify once per change, and not for no change', () {
    const first = HighlightRule(
      field: 'amount',
      condition: HighlightCondition.value(
        ValueFilter.compare(ValueOperator.greaterThan, 10),
      ),
      style: 'red',
    );
    final rules = _rules(const [], [first]);
    var notified = 0;
    rules.addChangeListener(() => notified++);
    const second = HighlightRule(
      field: 'note',
      condition: HighlightCondition.value(ValueFilter.blank()),
      style: 'bold',
    );
    rules.add(second);
    expect(notified, 1);
    expect(rules.rules.last, second);
    rules.move(1, 0);
    expect(notified, 2);
    expect(rules.rules.first, second);
    rules.rules = [...rules.rules];
    expect(notified, 2, reason: 'the same rules');
    expect(rules.removeAt(0).field, 'note');
    expect(notified, 3);
    expect(() => rules.rules.add(second), throwsUnsupportedError);
    rules
      ..insert(0, second)
      ..replace(0, first)
      ..reset();
    expect(rules.rules, [first]);
  });

  test('value conditions, priority, stopIfTrue and row rules', () {
    final rows = [_row(1, note: 'Overdue'), _row(20), _row(30)];
    final rules = _rules(rows, [
      const HighlightRule(
        field: 'amount',
        condition: HighlightCondition.value(
          ValueFilter.compare(ValueOperator.greaterThan, 25),
        ),
        style: 'big',
        stopIfTrue: true,
      ),
      const HighlightRule(
        field: 'amount',
        condition: HighlightCondition.value(
          ValueFilter.range(min: 10, max: 40),
        ),
        style: 'mid',
      ),
      HighlightRule(
        field: 'note',
        condition: HighlightCondition.value(ValueFilter.contains('due')),
        style: 'row',
        wholeRow: true,
      ),
      HighlightRule(
        condition: HighlightCondition.value(
          ValueFilter.where((_, item) => (item! as _Row).id == 'r20'),
        ),
        style: 'where',
      ),
      const HighlightRule(
        field: 'amount',
        condition: HighlightCondition.value(ValueFilter.blank()),
        style: 'off',
        enabled: false,
      ),
    ]);
    expect(_styles(rules, rows[0], 'amount'), ['row']);
    expect(_styles(rules, rows[0], 'note'), ['row']);
    expect(_styles(rules, rows[1], 'amount'), ['mid', 'where']);
    expect(_styles(rules, rows[1], 'note'), ['where']);
    expect(_styles(rules, rows[2], 'amount'), ['big'], reason: 'stopIfTrue');
  });

  test('text conditions read the shown text when given', () {
    final rows = [_row(1200)];
    final cond = HighlightCondition.value(ValueFilter.startsWith('1,2'));
    final rule = HighlightRule(field: 'amount', condition: cond, style: 'x');
    expect(_rules(rows, [rule]).rulesAt(rows[0], 'amount'), isEmpty);
    final shown = _rules(rows, [rule], textOf: (row, field) => '1,200.00');
    expect(shown.rulesAt(rows[0], 'amount'), [rule]);
  });

  group('withinDays', () {
    // Today is 2026-03-10 at 23:30: the time of day does not count.
    DateTime today() => DateTime(2026, 3, 10, 23, 30);
    final rows = [
      for (final (i, day) in [
        (0, DateTime(2026, 3, 3)),
        (1, DateTime(2026, 3, 9, 8)),
        (2, DateTime(2026, 3, 10, 0, 1)),
        (3, DateTime(2026, 3, 17, 23, 59)),
        (4, DateTime(2026, 3, 18)),
        (5, DateTime(2026, 2, 28)),
      ])
        _row(i, due: day),
      _row(6),
    ];
    List<bool> hits(int days) {
      final rules = _rules(rows, [
        HighlightRule(
          field: 'due',
          condition: HighlightCondition.withinDays(days),
          style: 'x',
        ),
      ], today: today);
      return [for (final row in rows) rules.rulesAt(row, 'due').isNotEmpty];
    }

    test('ahead counts today and the next days, by calendar day', () {
      expect(hits(7), [false, false, true, true, false, false, false]);
    });

    test('back counts the past days and today', () {
      expect(hits(-7), [true, true, true, false, false, false, false]);
    });

    test('a UTC date is its own calendar day (review M8)', () {
      final utc = [_row(0, due: DateTime.utc(2026, 3, 10))];
      final rules = _rules(utc, [
        const HighlightRule(
          field: 'due',
          condition: HighlightCondition.withinDays(0),
          style: 'x',
        ),
      ], today: today);
      expect(rules.rulesAt(utc[0], 'due'), hasLength(1));
    });
  });

  test('top, bottom, averages and data bars over the field', () {
    final rows = [
      for (var i = 1; i <= 10; i++) _row(i),
      _row(0, amount: -1),
      (id: 'none', amount: null, due: null, note: ''),
    ];
    HighlightRules<_Row, String> of(HighlightCondition condition) => _rules(
      rows,
      [HighlightRule(field: 'amount', condition: condition, style: 'x')],
    );
    List<String> hitIds(HighlightCondition condition) {
      final rules = of(condition);
      return [
        for (final row in rows)
          if (rules.rulesAt(row, 'amount').isNotEmpty) row.id,
      ];
    }

    expect(hitIds(const HighlightCondition.top(3)), ['r8', 'r9', 'r10']);
    expect(hitIds(const HighlightCondition.bottom(2)), ['r1', 'r0']);
    expect(hitIds(const HighlightCondition.top(20, percent: true)), [
      'r9',
      'r10',
    ]);
    expect(hitIds(const HighlightCondition.top(0)), isEmpty);
    // Average of -1, 1..10 is 54 / 11 = 4.9.
    expect(hitIds(const HighlightCondition.aboveAverage()), [
      'r5',
      'r6',
      'r7',
      'r8',
      'r9',
      'r10',
    ]);
    expect(hitIds(const HighlightCondition.belowAverage()), hasLength(5));
    final bars = of(const HighlightCondition.aboveAverage());
    expect(bars.barFraction(rows[9], 'amount'), 1);
    expect(bars.barFraction(rows[10], 'amount'), 0);
    expect(bars.barFraction(rows[4], 'amount'), closeTo(6 / 11, 1e-9));
    expect(bars.barFraction(rows[11], 'amount'), isNull);
  });

  group('over a collection', () {
    late CollectionController<_Row> collection;
    late FilterManager<_Row> filters;
    late FieldFilter<_Row> amount;
    late HighlightRules<_Row, String> rules;

    setUp(() {
      amount = FieldFilter<_Row>(id: 'amount', valueOf: (r) => r.amount);
      filters = FilterManager<_Row>(filters: [amount]);
      collection = CollectionController<_Row>(
        keyOf: (r) => r.id,
        filter: filters,
      )..addAll([for (var i = 1; i <= 1000; i++) _row(i)]);
      rules = HighlightRules<_Row, String>.collection(
        collection,
        valueOf: _valueOf,
        rules: const [
          HighlightRule(
            field: 'amount',
            condition: HighlightCondition.top(1),
            style: 'top',
          ),
        ],
      );
    });

    tearDown(() {
      rules.dispose();
      collection.dispose();
      filters.dispose();
    });

    bool isTop(String key) =>
        rules.rulesAt(collection[key]!, 'amount').isNotEmpty;

    test('an edit moves the statistics by one value (review M5)', () {
      expect(isTop('r1000'), isTrue);
      var notified = 0;
      rules.addChangeListener(() => notified++);
      _reads = 0;
      collection.update('r5', (r) => _row(5, amount: 5000));
      // The old and new value of the one item, not 1000 rows.
      expect(_reads, 2);
      expect(notified, 1, reason: 'other cells may restyle');
      expect(isTop('r5'), isTrue);
      expect(isTop('r1000'), isFalse);
      _reads = 0;
      collection
        ..add(_row(2000, amount: 9000))
        ..remove('r2000');
      expect(_reads, 2);
      collection.remove('r5');
      expect(isTop('r1000'), isTrue);
    });

    test('a filter works the statistics out again', () {
      expect(isTop('r1000'), isTrue);
      amount.add(const ValueFilter.compare(ValueOperator.lessThan, 500));
      expect(isTop('r499'), isTrue);
      expect(isTop('r498'), isFalse);
    });

    test('a sort reads nothing', () {
      final sort = SortManager<_Row>(
        options: [
          ValueSortOption<_Row, String>(
            id: 'id',
            sortIdentifier: (r) => r.id,
          ),
        ],
      );
      addTearDown(sort.dispose);
      expect(isTop('r1000'), isTrue);
      collection.attachSort(sort);
      expect(isTop('r1000'), isTrue);
      _reads = 0;
      sort.toggleOrder();
      expect(isTop('r1000'), isTrue);
      expect(_reads, 1, reason: "the one cell's value");
    });
  });

  test('the average forgets a number that was put right', () {
    for (final seed in fuzzSeeds(200)) {
      final random = Random(seed);
      final values = <int, num>{
        for (var i = 0; i < 8; i++) i: random.nextInt(20),
      };
      final collection = CollectionController<int>(keyOf: (i) => '$i')
        ..addAll(values.keys);
      final rules = HighlightRules<int, String>.collection(
        collection,
        valueOf: (i, _) => values[i],
        rules: const [
          HighlightRule(
            field: 'value',
            condition: HighlightCondition.aboveAverage(),
            style: 'high',
          ),
        ],
      );
      addTearDown(() {
        rules.dispose();
        collection.dispose();
      });
      List<int> high() => [
        for (final i in collection.items)
          if (rules.rulesAt(i, 'value').isNotEmpty) i,
      ];
      expect(high(), isNotNull);
      // Items are their own keys here, so a change removes and adds one.
      void type(int i, num value) {
        collection.remove('$i');
        values[i] = value;
        collection.add(i);
        high();
      }

      for (var step = 0; step < 20; step++) {
        final i = random.nextInt(8);
        type(i, [1e22, -1e300, 1e16, double.maxFinite][random.nextInt(4)]);
        type(i, random.nextInt(20));
        final average = values.values.reduce((a, b) => a + b) / 8;
        expect(high().toSet(), {
          for (final MapEntry(:key, :value) in values.entries)
            if (value > average) key,
        }, reason: 'seed $seed');
      }
    }
  });

  test('JSON round trip, and the JSON mz_table wrote', () {
    bool even(Object? value, Object? item) => value is int && value.isEven;
    final rules = <HighlightRule<String>>[
      const HighlightRule(
        field: 'amount',
        condition: HighlightCondition.value(
          ValueFilter.compare(ValueOperator.greaterThan, 10),
        ),
        style: 'red',
        stopIfTrue: true,
        label: 'Big',
      ),
      HighlightRule(
        field: 'due',
        condition: HighlightCondition.value(
          ValueFilter.compare(ValueOperator.lessThan, DateTime(2026)),
        ),
        style: 'amber',
        wholeRow: true,
        enabled: false,
      ),
      const HighlightRule(
        field: 7,
        condition: HighlightCondition.top(10, percent: true),
        style: 'x',
      ),
      const HighlightRule(
        field: 'a',
        condition: HighlightCondition.bottom(3),
        style: 'x',
      ),
      const HighlightRule(
        field: 'a',
        condition: HighlightCondition.belowAverage(),
        style: 'x',
      ),
      const HighlightRule(
        field: 'a',
        condition: HighlightCondition.withinDays(-3),
        style: 'x',
      ),
      HighlightRule(
        condition: HighlightCondition.value(
          ValueFilter.where(even, name: 'even'),
        ),
        style: 'row',
      ),
    ];
    final json = jsonDecode(
      jsonEncode(_rules(const [], rules).toJson((style) => style)),
    );
    expect(
      HighlightRules.rulesFromJson<String>(
        json,
        styleFromJson: (json) => json! as String,
        names: {'even': even},
      ),
      rules,
    );
    // A name without its test, an object field and a bad rule drop out.
    expect(
      HighlightRules.rulesFromJson<String>(
        json,
        styleFromJson: (json) => '$json',
      ),
      hasLength(rules.length - 1),
    );
    expect(
      _rules(const [], [
        const HighlightRule(
          field: #symbol,
          condition: HighlightCondition.top(1),
          style: 'x',
        ),
      ]).toJson((s) => s),
      isEmpty,
    );
    // MzHighlightRules JSON.
    final legacy = HighlightRules.rulesFromJson<Object?>(
      [
        {
          'column': 'due',
          'when': {
            'between': [
              {'date': DateTime(2026).toIso8601String()},
              {'date': DateTime(2026, 2).toIso8601String()},
            ],
          },
          'style': {'background': 0xffff0000},
        },
        {
          'column': 'note',
          'when': {'contains': 'late'},
          'row': true,
          'style': <String, Object?>{},
        },
        {'column': 'x', 'when': 'bad'},
      ],
      styleFromJson: (json) => json,
    );
    expect(legacy, hasLength(2));
    expect(
      legacy.first.condition,
      HighlightCondition.value(
        ValueFilter.range(min: DateTime(2026), max: DateTime(2026, 2)),
      ),
    );
    expect(legacy.first.style, {'background': 0xffff0000});
    expect(legacy.last.wholeRow, isTrue);
  });

  test("a row rule (no field) is tested once per row object, for the row's "
      'first cell', () {
    var tests = 0;
    final rows = [_row(1), _row(2)];
    final rules = _rules(rows, [
      HighlightRule(
        condition: HighlightCondition.value(
          ValueFilter.where((_, item) {
            tests++;
            return (item! as _Row).id == 'r2';
          }),
        ),
        style: 'row',
      ),
    ]);
    for (final row in rows) {
      for (final field in ['amount', 'due', 'note']) {
        final want = row.id == 'r2' ? ['row'] : <String>[];
        expect(_styles(rules, row, field), want);
      }
    }
    expect(tests, 2);
    // A new object for a row (an update) is tested again; so is any row
    // after refresh (a change in place) or new rules.
    _styles(rules, _row(1), 'amount');
    expect(tests, 3);
    rules.refresh();
    _styles(rules, rows[1], 'amount');
    _styles(rules, rows[1], 'due');
    expect(tests, 4);
  });

  group('R3-4: mutable items moving across groups in one batch', () {
    test('non-adjacent Removed/Inserted pairs for >= 2 mutable items moving '
        'across groups keep stats exact with zero ghost values', () {
      var reads = 0;
      final group = GroupManager<_MutableRow>(
        options: [
          GroupOption<_MutableRow, String>(
            id: 'group',
            valueBuilder: (r) => r.group,
          ),
        ],
      );
      final m1 = _MutableRow('m1', 'A', 100);
      final m2 = _MutableRow('m2', 'A', 200);
      final bystanders = [
        for (var i = 0; i < 10; i++) _MutableRow('a$i', 'A', 10),
        for (var i = 0; i < 14; i++) _MutableRow('b$i', 'B', 10),
        for (var i = 0; i < 13; i++) _MutableRow('c$i', 'C', 10),
        _MutableRow('c_max', 'C', 20),
      ];
      final controller = CollectionController<_MutableRow>(
        keyOf: (r) => r.id,
        group: group,
      )..addAll([m1, m2, ...bystanders]);
      final rules = HighlightRules<_MutableRow, String>.collection(
        controller,
        valueOf: (row, _) {
          reads++;
          return row.score;
        },
        rules: const [
          HighlightRule(
            field: 'score',
            condition: HighlightCondition.aboveAverage(),
            style: 'above',
          ),
          HighlightRule(
            field: 'score',
            condition: HighlightCondition.top(1),
            style: 'top',
          ),
          HighlightRule(
            field: 'score',
            condition: HighlightCondition.bottom(1),
            style: 'bottom',
          ),
        ],
      );
      addTearDown(() {
        rules.dispose();
        controller.dispose();
        group.close();
      });

      final maxBystander = bystanders.last; // score 20
      final tenBystander = bystanders.first; // score 10

      // Prime stats: [10 x 37, 20, 100, 200], avg = 17.25, max = 200.
      expect(rules.barFraction(m2, 'score'), 1.0);
      expect(rules.barFraction(maxBystander, 'score'), closeTo(20 / 200, 1e-9));
      expect(
        [for (final r in rules.rulesAt(tenBystander, 'score')) r.style],
        ['bottom'],
      );

      late List<CollectionChange> observedChanges;
      void captureChanges() => observedChanges = [...controller.changes];
      controller.addChangeListener(captureChanges);
      addTearDown(() => controller.removeChangeListener(captureChanges));

      // Remove m1 & m2 together, mutate both in place (both group and score
      // drop sharply), and re-insert both in one batch so the merged change
      // list is [Removed(A, m2), Removed(A, m1), Inserted(B, m1),
      // Inserted(C, m2)] — non-adjacent same-object pairs with no rebuild.
      reads = 0;
      controller.batch(() {
        controller.removeAll(['m1', 'm2']);
        m1
          ..group = 'B'
          ..score = 2;
        m2
          ..group = 'C'
          ..score = 4;
        controller.addAll([m1, m2]);
      });

      expect(
        observedChanges.map((c) => c.runtimeType).toList(),
        [
          CollectionItemRemoved,
          CollectionItemRemoved,
          CollectionItemInserted,
          CollectionItemInserted,
        ],
      );
      expect(reads, 0, reason: 'stats invalidated lazily with zero reads');

      // New scores = [2, 4, 10 x 37, 20]: sum = 396, count = 40, avg = 9.9,
      // min = 2, max = 20. If ghost 100/200 lingered in _stats.sorted,
      // barFraction(maxBystander) would be 0.1 instead of 1.0 and score=10
      // would not be aboveAverage.
      expect(rules.barFraction(maxBystander, 'score'), closeTo(1.0, 1e-9));
      expect(rules.barFraction(tenBystander, 'score'), closeTo(10 / 20, 1e-9));
      expect(rules.barFraction(m1, 'score'), closeTo(2 / 20, 1e-9));
      expect(rules.barFraction(m2, 'score'), closeTo(4 / 20, 1e-9));
      expect(
        [for (final r in rules.rulesAt(maxBystander, 'score')) r.style],
        ['above', 'top'],
      );
      expect(
        [for (final r in rules.rulesAt(tenBystander, 'score')) r.style],
        ['above'],
      );
      expect(
        [for (final r in rules.rulesAt(m1, 'score')) r.style],
        ['bottom'],
      );
      expect(
        [for (final r in rules.rulesAt(m2, 'score')) r.style],
        isEmpty,
      );
    });

    test('batch moving >= 2 mutable items across groups via remove/add and '
        're-sorting via update keeps average, min, max and barFraction '
        'exact', () {
      var reads = 0;
      final group = GroupManager<_MutableRow>(
        options: [
          GroupOption<_MutableRow, String>(
            id: 'group',
            valueBuilder: (r) => r.group,
          ),
        ],
      );
      final sort = SortManager<_MutableRow>(
        options: [
          ValueSortOption<_MutableRow, int>(
            id: 'score',
            sortIdentifier: (r) => r.score,
          ),
        ],
      );
      final m1 = _MutableRow('m1', 'A', 50);
      final m2 = _MutableRow('m2', 'A', 60);
      final m3 = _MutableRow('m3', 'B', 10);
      final keepA = _MutableRow('a0', 'A', 12);
      final keepB = _MutableRow('b_max', 'B', 30);
      final bystanders = [
        keepA,
        for (var i = 1; i < 12; i++) _MutableRow('a$i', 'A', 12),
        for (var i = 0; i < 12; i++) _MutableRow('b$i', 'B', 12),
        keepB,
        for (var i = 0; i < 12; i++) _MutableRow('c$i', 'C', 12),
      ];
      final controller = CollectionController<_MutableRow>(
        keyOf: (r) => r.id,
        group: group,
        sort: sort,
      )..addAll([m1, m2, m3, ...bystanders]);
      final rules = HighlightRules<_MutableRow, String>.collection(
        controller,
        valueOf: (row, _) {
          reads++;
          return row.score;
        },
        rules: const [
          HighlightRule(
            field: 'score',
            condition: HighlightCondition.aboveAverage(),
            style: 'above',
          ),
          HighlightRule(
            field: 'score',
            condition: HighlightCondition.top(1),
            style: 'top',
          ),
          HighlightRule(
            field: 'score',
            condition: HighlightCondition.bottom(1),
            style: 'bottom',
          ),
        ],
      );
      addTearDown(() {
        rules.dispose();
        controller.dispose();
        group.close();
        sort.close();
      });

      // Prime stats: [10, 12 x 36, 30, 50, 60], max = 60.
      expect(rules.barFraction(m2, 'score'), 1.0);
      expect(rules.barFraction(keepB, 'score'), closeTo(30 / 60, 1e-9));

      late List<CollectionChange> observedChanges;
      void captureChanges() => observedChanges = [...controller.changes];
      controller.addChangeListener(captureChanges);
      addTearDown(() => controller.removeChangeListener(captureChanges));

      // Move m1, m2, and m3 across existing groups in one batch (all removals
      // precede all insertions -> non-adjacent same-object move pairs).
      reads = 0;
      controller.batch(() {
        controller
          ..remove('m1')
          ..remove('m2')
          ..remove('m3');
        m1
          ..group = 'C'
          ..score = 4;
        m2
          ..group = 'B'
          ..score = 6;
        m3
          ..group = 'A'
          ..score = 20;
        controller
          ..add(m1)
          ..add(m2)
          ..add(m3);
      });

      expect(observedChanges.whereType<CollectionRebuilt>(), isEmpty);
      expect(
        observedChanges
            .where((c) => c is! CollectionSectionMoved)
            .map((c) => c.runtimeType)
            .toList(),
        [
          CollectionItemRemoved,
          CollectionItemRemoved,
          CollectionItemRemoved,
          CollectionItemInserted,
          CollectionItemInserted,
          CollectionItemInserted,
        ],
      );
      expect(reads, 0, reason: 'stats invalidated lazily with zero reads');

      // New scores = [4, 6, 12 x 36, 20, 30]: sum = 492, count = 40,
      // avg = 12.3, min = 4, max = 30.
      expect(rules.barFraction(keepB, 'score'), closeTo(1.0, 1e-9));
      expect(rules.barFraction(m3, 'score'), closeTo(20 / 30, 1e-9));
      expect(rules.barFraction(m2, 'score'), closeTo(6 / 30, 1e-9));
      expect(rules.barFraction(m1, 'score'), closeTo(4 / 30, 1e-9));
      expect(
        [for (final r in rules.rulesAt(keepB, 'score')) r.style],
        ['above', 'top'],
      );
      expect(
        [for (final r in rules.rulesAt(m3, 'score')) r.style],
        ['above'],
      );
      expect(
        [for (final r in rules.rulesAt(keepA, 'score')) r.style],
        isEmpty,
      );
      expect(
        [for (final r in rules.rulesAt(m2, 'score')) r.style],
        isEmpty,
      );
      expect(
        [for (final r in rules.rulesAt(m1, 'score')) r.style],
        ['bottom'],
      );

      // Also verify in-place sort moves of >= 2 mutable items via update() in
      // one batch stay exact with zero ghost values.
      reads = 0;
      controller.batch(() {
        m1.score = 100;
        m2.score = 200;
        controller
          ..update('m1', (item) => item)
          ..update('m2', (item) => item);
      });
      expect(observedChanges.whereType<CollectionRebuilt>(), isEmpty);
      expect(reads, 0);
      expect(rules.barFraction(m2, 'score'), closeTo(1.0, 1e-9));
      expect(rules.barFraction(keepB, 'score'), closeTo(30 / 200, 1e-9));
      expect(
        [for (final r in rules.rulesAt(m2, 'score')) r.style],
        ['above', 'top'],
      );
    });
  });

  group('Round-9 Blocker 3: earlier listener reading rulesAt/barFraction', () {
    test('listener registered before HighlightRules calling rulesAt() during '
        'controller.add() does not suppress HighlightRules notification', () {
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll([_row(1, amount: 10), _row(2, amount: 20)]);
      late HighlightRules<_Row, String> rules;
      var earlierRan = false;
      List<String>? seenDuringEarlyListener;

      // Register listener BEFORE HighlightRules.collection!
      controller.addChangeListener(() {
        earlierRan = true;
        seenDuringEarlyListener = _styles(
          rules,
          controller['r2']!,
          'amount',
        );
      });

      rules = HighlightRules<_Row, String>.collection(
        controller,
        valueOf: _valueOf,
        rules: const [
          HighlightRule(
            field: 'amount',
            condition: HighlightCondition.top(1),
            style: 'top',
          ),
        ],
      );
      addTearDown(() {
        rules.dispose();
        controller.dispose();
      });

      // Prime field statistics.
      expect(_styles(rules, controller['r2']!, 'amount'), ['top']);

      var rulesNotified = 0;
      rules.addChangeListener(() => rulesNotified++);

      // Adding a new maximum changes field stats. Earlier listener reads
      // rulesAt() before HighlightRules._catchUp runs.
      controller.add(_row(3, amount: 100));

      expect(earlierRan, isTrue);
      expect(seenDuringEarlyListener, isEmpty);
      expect(rulesNotified, 1);
      expect(_styles(rules, controller['r3']!, 'amount'), ['top']);
    });

    test(
      'listener registered before HighlightRules calling barFraction() '
      'during controller.add() does not suppress HighlightRules notification',
      () {
        final controller = CollectionController<_Row>(keyOf: (r) => r.id)
          ..addAll([_row(1, amount: 10), _row(2, amount: 20)]);
        late HighlightRules<_Row, String> rules;
        double? seenFraction;

        controller.addChangeListener(() {
          seenFraction = rules.barFraction(controller['r2']!, 'amount');
        });

        rules = HighlightRules<_Row, String>.collection(
          controller,
          valueOf: _valueOf,
          rules: const [
            HighlightRule(
              field: 'amount',
              condition: HighlightCondition.aboveAverage(),
              style: 'above',
            ),
          ],
        );
        addTearDown(() {
          rules.dispose();
          controller.dispose();
        });

        // Prime field statistics via barFraction.
        expect(rules.barFraction(controller['r2']!, 'amount'), 1.0);

        var rulesNotified = 0;
        rules.addChangeListener(() => rulesNotified++);

        controller.add(_row(3, amount: 100));

        expect(seenFraction, closeTo(20 / 100, 1e-9));
        expect(rulesNotified, 1);
      },
    );

    test('does not notify when all field-reading rules are disabled', () {
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll([_row(1, amount: 10), _row(2, amount: 20)]);
      late HighlightRules<_Row, String> rules;

      controller.addChangeListener(() {
        rules.barFraction(controller['r2']!, 'amount');
      });

      rules = HighlightRules<_Row, String>.collection(
        controller,
        valueOf: _valueOf,
        rules: const [
          HighlightRule(
            field: 'amount',
            condition: HighlightCondition.top(1),
            style: 'top',
            enabled: false,
          ),
          HighlightRule(
            field: 'amount',
            condition: HighlightCondition.value(
              ValueFilter.compare(ValueOperator.greaterThan, 5),
            ),
            style: 'gt5',
          ),
        ],
      );
      addTearDown(() {
        rules.dispose();
        controller.dispose();
      });

      // Prime stats via barFraction.
      expect(rules.barFraction(controller['r2']!, 'amount'), 1.0);

      var rulesNotified = 0;
      rules.addChangeListener(() => rulesNotified++);

      controller.add(_row(3, amount: 100));
      expect(rulesNotified, 0);
    });

    test('earlier listener calling rulesAt() then rules.refresh() does not '
        'double-notify when _catchUp runs', () {
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll([_row(1, amount: 10), _row(2, amount: 20)]);
      late HighlightRules<_Row, String> rules;

      controller.addChangeListener(() {
        rules.rulesAt(controller['r2']!, 'amount');
        rules.refresh();
      });

      rules = HighlightRules<_Row, String>.collection(
        controller,
        valueOf: _valueOf,
        rules: const [
          HighlightRule(
            field: 'amount',
            condition: HighlightCondition.top(1),
            style: 'top',
          ),
        ],
      );
      addTearDown(() {
        rules.dispose();
        controller.dispose();
      });

      expect(_styles(rules, controller['r2']!, 'amount'), ['top']);

      var rulesNotified = 0;
      rules.addChangeListener(() => rulesNotified++);

      controller.add(_row(3, amount: 100));
      expect(rulesNotified, 1);
    });
  });
}

class _MutableRow {
  _MutableRow(this.id, this.group, this.score);

  final String id;
  String group;
  int score;
}
