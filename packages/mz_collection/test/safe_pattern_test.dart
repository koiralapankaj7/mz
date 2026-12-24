import 'dart:math';

import 'package:mz_collection/src/query/safe_pattern.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

List<(int, int)> _expected(RegExp pattern, String text) => [
  for (final match in pattern.allMatches(text)) (match.start, match.end),
];

List<(int, int)> _actual(SafePattern pattern, String text) => [
  for (final (:start, :end) in pattern.allMatches(text)) (start, end),
];

void main() {
  /// A random pattern of [depth] nested groups.
  String pattern(Random random, int depth) {
    const units = [
      'a', 'b', 'A', '.', 'é', r'\w', r'\d', r'\s', r'\W', '[ab]', '[^a]', //
      '[a-c1]', r'[\]a]', '[]', '[^]', r'\.', r'\x61', r'\u0062', r'\t', ' ',
      '1', '-', ']', '}', 'ß', 'K', '{', '_',
    ];
    const edges = ['^', r'$', r'\b', r'\B'];
    const counts = ['*', '+', '?', '{2}', '{0,2}', '{1,}', '{0}', '{1,3}'];
    final out = StringBuffer();
    for (var i = random.nextInt(4); i >= 0; i--) {
      if (random.nextInt(8) == 0) {
        out.write(edges[random.nextInt(edges.length)]);
        continue;
      }
      if (depth > 0 && random.nextInt(6) == 0) {
        final open = ['(?=', '(?!', '(?<=', '(?<!'][random.nextInt(4)];
        out.write('$open${pattern(random, depth - 1)}');
        if (random.nextInt(3) == 0) out.write('|${pattern(random, depth - 1)}');
        out.write(')');
        continue;
      }
      if (depth > 0 && random.nextInt(2) == 0) {
        final open = ['(', '(?:', '(?<n$i$depth>'][random.nextInt(3)];
        out.write('$open${pattern(random, depth - 1)}');
        if (random.nextBool()) out.write('|${pattern(random, depth - 1)}');
        if (random.nextInt(6) == 0) out.write('|');
        out.write(')');
      } else {
        out.write(units[random.nextInt(units.length)]);
      }
      if (random.nextInt(5) < 2) {
        out.write(counts[random.nextInt(counts.length)]);
        if (random.nextInt(3) == 0) out.write('?');
      }
    }
    return out.toString();
  }

  String text(Random random) => [
    for (var i = random.nextInt(9); i > 0; i--)
      const [
        'a', 'b', 'c', 'A', '1', ' ', '.', 'é', 'É', '\n', '_', '-', ']', //
        '😀', 'ß', '\u212A', 'k', '{', '}', 'a', 'a', 'b',
      ][random.nextInt(22)],
  ].join();

  test('finds what RegExp finds, in random patterns and texts', () {
    var compared = 0;
    final seeds = fuzzSeeds(20000);
    for (final seed in seeds) {
      final random = Random(seed);
      final source = pattern(random, 3);
      final caseSensitive = random.nextBool();
      final RegExp plain;
      try {
        // The same pattern, spelled so that RegExp gets it right: it misses
        // matches around a lazy `[^]*?` before a `^`.
        plain = RegExp(
          source.replaceAll('[^]', r'(?:\d|\D)'),
          caseSensitive: caseSensitive,
        );
      } on FormatException {
        expect(
          () => SafePattern.compile(source, caseSensitive: caseSensitive),
          throwsFormatException,
        );
        continue;
      }
      final safe = SafePattern.compile(source, caseSensitive: caseSensitive);
      for (var i = 0; i < 6; i++) {
        final value = text(random);
        final reason = 'seed $seed: /$source/ in "$value"';
        expect(_actual(safe, value), _expected(plain, value), reason: reason);
        expect(safe.hasMatch(value), plain.hasMatch(value), reason: reason);
        if (!safe.matchesEmpty) {
          expect(
            plain.allMatches(value).every((match) => match.end > match.start),
            isTrue,
            reason: reason,
          );
        }
        compared++;
      }
    }
    expect(compared, greaterThan(seeds.length * 4));
  });

  test('a group with flags finds what the pattern with those flags does', () {
    // RegExp is no measure here: in Dart it misses this one.
    final missed = SafePattern.compile('(?i:a(?=1a|^b))1');
    expect(_actual(missed, 'a1A'), [(0, 2)]);

    for (final seed in fuzzSeeds(5000)) {
      final random = Random(seed);
      final source = pattern(random, 2);
      SafePattern compile(String source, {bool caseSensitive = true}) =>
          SafePattern.compile(source, caseSensitive: caseSensitive);
      final SafePattern insensitive;
      try {
        insensitive = compile(source, caseSensitive: false);
      } on FormatException {
        continue;
      }
      final any = source.replaceAll(RegExp(r'(?<!\\)\.'), '[^]');
      // A `^` in a class is none.
      final lines = source.replaceAllMapped(
        RegExp(r'\[(?:\\[^]|[^\]\\])*\]|[$^]'),
        (part) => switch (part[0]!) {
          '^' => r'(?<![^\n\r\u2028\u2029])',
          r'$' => r'(?![^\n\r\u2028\u2029])',
          final other => other,
        },
      );
      final pairs = [
        (compile('(?i:$source)'), insensitive),
        (compile('(?-i:$source)', caseSensitive: false), compile(source)),
        (compile('(?i:(?-i:$source))'), compile(source)),
        (compile('(?s:$source)'), compile(any)),
        (compile('(?m:$source)'), compile(lines)),
        (compile('(?m:(?-m:$source))'), compile(source)),
        (compile('(?i:k)(?:$source)'), compile('[kK](?:$source)')),
      ];
      for (var i = 0; i < 4; i++) {
        final value = text(random);
        for (final (index, (flagged, same)) in pairs.indexed) {
          expect(
            _actual(flagged, value),
            _actual(same, value),
            reason: 'seed $seed, pair $index: /$source/ in "$value"',
          );
        }
      }
    }
  });

  test('patterns that make RegExp try every way finish at once', () {
    final watch = Stopwatch()..start();
    final texts = ['${'a' * 5000}!', '${'да' * 60}!', '${'c€ ' * 60}.'];
    for (final source in [
      r'^(a|aa)+$',
      r'(a+)+$',
      r'^(a|a?)+$',
      '(.*a){12}b',
      r'(\w*)*\d',
      r'(?=a)(a+)+$',
      r'(?<!b)(a|aa)+$',
      r'(?=(a+)+$)a',
      r'(?!(a+)+!)a$',
      '(?<=number: (a+ ?)+);',
      '(?<=(?!(a+)+b)(a|aa)+);',
      r'(?i:(A|aa)+)$',
      r'(?i:(\w+ )*total)',
      r'(?m:^(\w+ ?)+$)',
      'x*y',
      'a*b',
      r'^(.*€)+$',
      r'^(.*а)+$',
      r'^(да|дада|дадада|дадададада)+$',
    ]) {
      final pattern = SafePattern.compile(source);
      for (final text in texts) {
        expect(pattern.hasMatch(text), isFalse, reason: source);
        expect(pattern.allMatches(text), isEmpty, reason: source);
      }
    }
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('finds a match behind many false starts at once', () {
    final watch = Stopwatch()..start();
    final text = '${'x' * 50000}z';
    for (final source in ['x*y|z', 'x+(?=y)|z', '(x|xx)+y|z']) {
      expect(_actual(SafePattern.compile(source), text), [(50000, 50001)]);
    }
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('finds the matches that RegExp misses', () {
    // In all of these the empty alternative matches. RegExp finds nothing in
    // Dart and in Node; Safari's engine finds these.
    for (final (source, text, expected) in [
      ('(([^]*?W^)|)', '', [(0, 0)]),
      ('a([^]*?b^|)', 'a', [(0, 1)]),
      (r'([ab]|a)(\B([^]*?{^\d|))*', '\n\na_', [(2, 3)]),
    ]) {
      final safe = SafePattern.compile(source);
      expect(_actual(safe, text), expected, reason: source);
    }
  });

  test('reads deeply nested and huge counts at once', () {
    final watch = Stopwatch()..start();
    String nested(int depth) => '${'(' * depth}a${')+' * depth}';
    expect(SafePattern.compile(nested(9)).hasMatch('xa'), isTrue);
    expect(() => SafePattern.compile(nested(60)), throwsFormatException);
    for (final source in [
      '((a{4294967296}){4294967296})',
      r'^a{20000,99999999999999999999999}$',
      '(a{0,999}){999}',
      r'(\b){4000000000}x',
      // More steps than a double can count.
      '${'(' * 18}a${'){9000000000000000000}' * 18}',
    ]) {
      expect(
        () => SafePattern.compile(source),
        throwsA(
          isFormatException.having(
            (error) => error.message,
            'message',
            contains('use lower counts'),
          ),
        ),
        reason: source,
      );
    }
    final counted = SafePattern.compile(r'^a{5000}$');
    expect(counted.hasMatch('a' * 5000), isTrue);
    expect(counted.hasMatch('a' * 4999), isFalse);
    expect(_actual(SafePattern.compile('(){999999999}'), 'a'), [
      (0, 0),
      (1, 1),
    ]);
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('groups can be as deep as a pattern is long', () {
    for (final (begin, end) in [
      ('(?:', ')'),
      ('(?i:', ')'),
      ('(?:(?:)', ')'),
    ]) {
      const depth = 100000;
      final pattern = SafePattern.compile(
        '${begin * depth}a${end * depth}b?',
        caseSensitive: false,
      );
      expect(pattern.hasMatch('xAx'), isTrue, reason: begin);
    }
    // Each group adds steps here.
    final pattern = SafePattern.compile('${'(' * 2000}a${')b?' * 2000}');
    expect(pattern.hasMatch('xabbx'), isTrue);
    expect(pattern.hasMatch('b'), isFalse);
  });

  test('says when a pattern is too long, however it is built', () {
    for (final source in [
      List.generate(200000, (i) => 'word$i').join('|'),
      '${'(?=' * 100000}a${')' * 100000}',
      '${'(?:' * 20000}a${')b' * 20000}',
      '${'(?:' * 20000}a${')*' * 20000}',
      'a' * 20000,
    ]) {
      expect(
        () => SafePattern.compile(source),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('${SafePattern.maxSize} steps'),
          ),
        ),
      );
    }
    final words = [for (var i = 0; i < 1000; i++) 'w${i}e'];
    final pattern = SafePattern.compile(words.join('|'));
    expect(pattern.allMatches('w998e w1000e w3e').toList(), [
      (start: 0, end: 5),
      (start: 13, end: 16),
    ]);
  });

  test('matches that are read in turns do not disturb each other', () {
    final random = Random(3);
    final source = [
      for (var i = 0; i < 16; i++)
        '(?=.{$i}[${'abcdefgh'[i % 8]}x]).{${i + 1}}',
    ].join('|');
    final pattern = SafePattern.compile(source);
    String text() => [
      for (var i = 0; i < 2000; i++) 'abcdefghx'[random.nextInt(9)],
    ].join();
    final texts = [for (var i = 0; i < 12; i++) text()];
    final plain = RegExp(source);
    final alone = [
      for (final t in texts)
        [for (final m in plain.allMatches(t)) (m.start, m.end)],
    ];
    final turns = [for (final t in texts) pattern.allMatches(t).iterator];
    final found = [for (final _ in texts) <(int, int)>[]];
    var left = true;
    while (left) {
      left = false;
      for (final (i, turn) in turns.indexed) {
        if (!turn.moveNext()) continue;
        found[i].add((turn.current.start, turn.current.end));
        left = true;
      }
    }
    expect(found, alone);
  });

  test('refuses a pattern that refers back to a group and says where', () {
    for (final (source, reference, at) in [
      (r'(\w+)\s+\1', r'\1', 8),
      (r'(?<n>a|b)\k<n>', r'\k<n>', 9),
      (r'(?=(\w+))\1!', r'\1', 9),
    ]) {
      expect(
        () => SafePattern.compile(source),
        throwsA(
          isFormatException
              .having(
                (error) => error.message,
                'message',
                startsWith('$reference refers back to the text of a group'),
              )
              .having((error) => error.offset, 'offset', at),
        ),
      );
    }
  });

  test('forgets what it has learned before that takes much memory', () {
    // Each place of an x in the last 60 characters is a state of its own.
    final pattern = SafePattern.compile('x.{60}y');
    final plain = RegExp('x.{60}y');
    final random = Random(5);
    for (var i = 0; i < 40; i++) {
      final text = [
        for (var i = 0; i < 2000; i++) 'abxy'[random.nextInt(4)],
      ].join();
      expect(_actual(pattern, text), _expected(plain, text));
    }
  });

  test('looks around in long texts', () {
    final text = '${'ab ' * 3000}abc';
    List<(int, int)> found(String source) =>
        _actual(SafePattern.compile(source), text);
    expect(found('ab(?=c)'), [(9000, 9002)]);
    expect(found('(?<! )ab'), [(0, 2)]);
    expect(found(r'(?=(?<= )ab(?!\s))\w+'), [(9000, 9003)]);
  });

  test('reads a control letter that is none as a backslash', () {
    final safe = SafePattern.compile(r'\c!');
    expect(_actual(safe, r'\c!'), _expected(RegExp(r'\c!'), r'\c!'));
    expect(safe.hasMatch(r'\c!'), isTrue);
  });
}
