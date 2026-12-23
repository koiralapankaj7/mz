import 'dart:math';

import 'package:mz_collection/src/query/safe_pattern.dart';
import 'package:test/test.dart';

const _seeds = int.fromEnvironment('FUZZ_SEEDS', defaultValue: 20000);
const _from = int.fromEnvironment('FUZZ_FROM');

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
    for (var seed = _from; seed < _from + _seeds; seed++) {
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
      final safe = SafePattern.compile(
        source,
        caseSensitive: caseSensitive,
        plainLength: -1,
      );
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
    expect(compared, greaterThan(_seeds * 4));
  });

  test('a group with flags finds what the pattern with those flags does', () {
    // RegExp is no measure here: in Dart it misses this one.
    final missed = SafePattern.compile('(?i:a(?=1a|^b))1');
    expect(_actual(missed, 'a1A'), [(0, 2)]);

    for (var seed = _from; seed < _from + _seeds ~/ 4; seed++) {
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
      final safe = SafePattern.compile(source, plainLength: -1);
      expect(_actual(safe, text), expected, reason: source);
    }
  });

  test('leaves a text to RegExp where that has few ways to try', () {
    int longest(String source) => SafePattern.compile(source).plainLength;
    for (final source in [
      'zzz',
      r'^\d{4}-[ab]$',
      'open|closed',
      'e.{0,100}zq',
      'a.{0,2000}zq',
      '[a-z ]{10,80}!',
    ]) {
      expect(longest(source), greaterThan(1000000), reason: source);
    }
    for (final (source, text) in [
      ('tor.*ice', 'a' * 100),
      (r'\w+ \w+ \w+', 'a' * 20),
      (r'\w+\w+ \w+', 'a' * 10),
      ('(a+)+', 'a' * 10),
      ('(a|aa)*', 'a' * 10),
      (r'(?=(a+)+$)a', 'a' * 10),
      ('(?<=number: (a+ ?)+);', 'a' * 20),
      ('(?i:a)', ''),
      (r'(\w?){30}!', 'warehouse'),
      (r'(\d?){20}x', '1234567890'),
      ('(a?){30}b', 'aa'),
      ('.{0,300}.{0,300}!', 'a' * 100),
      ('.{0,200}.{500}!', 'a' * 100),
      ('[a-z ]{1,60}[a-z ]{1,60}!', 'a' * 100),
      (r'[\w.]{1,30}[\w.-]{1,30}@', 'a' * 100),
    ]) {
      expect(longest(source), lessThan(text.length), reason: source);
    }
  });

  test('reads deeply nested and huge counts at once', () {
    final watch = Stopwatch()..start();
    String nested(int depth) => '${'(' * depth}a${')+' * depth}';
    expect(SafePattern.compile(nested(9)).hasMatch('xa'), isTrue);
    expect(() => SafePattern.compile(nested(60)), throwsFormatException);
    final counted = SafePattern.compile('((a{4294967296}){4294967296})');
    expect(counted.hasMatch('aaa'), isFalse);
    expect(
      () => SafePattern.compile(
        r'^(?m:^(?<=z*[^y]+?\s{15,30})a$){2,}a{2,}z{15,30}(;?)\2;x',
      ),
      throwsFormatException,
    );
    final huge = SafePattern.compile(r'^a{20000,99999999999999999999999}$');
    expect(huge.hasMatch('a' * 20001), isTrue);
    expect(huge.hasMatch('a' * 19999), isFalse);
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('matches that are read in turns do not disturb each other', () {
    final random = Random(3);
    final source = [
      for (var i = 0; i < 16; i++)
        '(?=.{$i}[${'abcdefgh'[i % 8]}x]).{${i + 1}}',
    ].join('|');
    final pattern = SafePattern.compile(source, plainLength: -1);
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

  test('refuses what only RegExp can match in too many ways', () {
    for (final source in [
      r'(\w+)+\1',
      r'(\w+ ?){8}\1!',
      r'(a?){30}(b)\2',
      r'(a|aa){60}(c)\2',
      r'\w{1,1500}\w{1,1500}!',
      '.{0,9000}.{1500}!',
      r'^(\w?){24}-(\d)\2$',
      r'(\b){4000000000}x',
      r'(\w)(\1+)+!',
      r'(\w)?(\1+)+!',
      r'(?:(a)|b)(\1+)+!',
      r'(?<n>.)(\k<n>+ ?)+$',
      r'(a)(\1|\1)*!',
      r'(\w)\1*\1*\1*\1*\1*\1*\1*\1*!',
      r'(?<=(\w+ ?)+)(x)\2',
      r'(?m:^(\w+ ?)+$)(x)\2',
      r'^Delivery address: (\w+ ?)+(;)\2$',
      r'(.{5,}[ ,]?)+(;)\2',
      r'^Delivery address: (.{1,9}){1,9}(;?)\2$',
      r'.+.{2,}.{2,}(;?)\1',
      r'(.+я )+(;?)\2$',
      r'^(?:(?i:\xb5)|μ)+(;?)\1x',
      r'^(.{20,}[ ,]?)+(;)\2$',
      r'^(.{15,30})+(;)\2$',
      r'^(\w+,){9999999}\1',
      r'(\w+)(\w+)(\w+)(\w+)\1',
      '${'x' * 500}(a|aa)+(b)\\2',
    ]) {
      expect(() => SafePattern.compile(source), throwsFormatException);
    }
    for (final (source, text) in [
      (r'(a|b)+c\1', 'abaca'),
      (r'(foo|bar)+ (\w)\2', 'foobar xx'),
      ('(?i:a|b)+c', 'aBc'),
      (r'(\w+)\s+(\w+)\s+\1\s+\2', 'a b a b'),
      (r'^.{0,9000}$', 'hello'),
      (r'(red|green|blue)+\1', 'redblueblue'),
      (r'(\w)\1{2,}', 'zaaa'),
      (r'(?=(\w+))\1!', 'ab!'),
      ('(?:${'(?:' * 40}a${'){2147483647}' * 40}){0}(;?)\\1', ''),
      (r'([а-я]+) \1', 'да да'),
      (r'^\s*(\S+)\s+(\S+)\s+\1\s*$', 'a b a'),
      (r'([а-яё]+)\s+([а-яё]+)\s+\1', 'да нет да'),
      (r'^(\w+) (\w+) (\w+) (\w+) (\w+) (\w+) \1', 'a b c d e f a'),
      (r'<(\w+)[^>]*>.*?</\1>', '<b class="x">bold</b>'),
      (
        r'^(\d+)-(\d+)-(\d+)T(\d+):(\d+):(\d+) \1$',
        '2026-12-23T10:41:07 2026',
      ),
      (r'(\w+)[ ,]+(\w+)[ ,]+(\w+)[ ,]+\1', 'a, b, c, a'),
      ('(?i:(ab|cd|ef)+)x', 'abCDx'),
      (r'(?i:[a-z0-9._-]+@[a-z0-9-]+(\.[a-z]{2,})+)', 'A.b@c-d.co.uk'),
      (r'^(\d+)-(\d+)T(\d+):(\d+):(\d+) \1$', '2026-12T10:41:07 2026'),
      (r'(?i:error)( \w+)( \w+)( \w+)( \w+)( \w+)\5', 'ERROR a b c d e e'),
    ]) {
      expect(SafePattern.compile(source).hasMatch(text), isTrue);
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

  test('a pattern that only RegExp can match still finds its matches', () {
    for (final (source, text, expected) in [
      (r'(\w+) \1', 'say it it', [(4, 9)]),
      (r'(?<n>a|b)\k<n>', 'abb', [(1, 3)]),
      ('(?i:a)b', 'Ab aB', [(0, 2)]),
      (r'^.{0,9000}$', 'hello', [(0, 5)]),
      (r'(\w+)\s+(\w+)\s+\1\s+\2', 'a b a b', [(0, 7)]),
      ('((a{99}){99}){99}', 'aaa', const <(int, int)>[]),
      ('(){999999999}', 'a', [(0, 0), (1, 1)]),
    ]) {
      expect(_actual(SafePattern.compile(source), text), expected);
      final long = text.padRight(300, '#');
      expect(
        _actual(SafePattern.compile(source), long),
        _expected(RegExp(source), long),
        reason: source,
      );
    }
  });

  test('refuses a pattern that only RegExp can match and that could take '
      'long', () {
    for (final source in ['(a{0,999}){999}', r'(a+)+\1', r'(\w*)*\1$']) {
      expect(() => SafePattern.compile(source), throwsFormatException);
    }
  });

  test('reads a control letter that is none as a backslash', () {
    final safe = SafePattern.compile(r'\c!', plainLength: -1);
    expect(_actual(safe, r'\c!'), _expected(RegExp(r'\c!'), r'\c!'));
    expect(safe.hasMatch(r'\c!'), isTrue);
  });
}
