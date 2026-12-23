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
        plain = RegExp(source, caseSensitive: caseSensitive);
      } on FormatException {
        expect(
          () => SafePattern.compile(source, caseSensitive: caseSensitive),
          throwsFormatException,
        );
        continue;
      }
      final safe = SafePattern.compile(source, caseSensitive: caseSensitive)!;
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

  test('patterns that make RegExp try every way finish at once', () {
    final watch = Stopwatch()..start();
    final text = '${'a' * 5000}!';
    for (final source in [
      r'^(a|aa)+$',
      r'(a+)+$',
      r'^(a|a?)+$',
      '(.*a){12}b',
      r'(\w*)*\d',
    ]) {
      final pattern = SafePattern.compile(source)!;
      expect(pattern.hasMatch(text), isFalse, reason: source);
      expect(pattern.allMatches(text), isEmpty, reason: source);
    }
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('finds an empty match that RegExp misses', () {
    // The empty alternative always matches. RegExp reports nothing here, in
    // Dart and in Node, so a random pattern like it can disagree.
    const source = '(([^]*?W^)|)';
    final safe = SafePattern.compile(source, caseSensitive: false)!;
    expect(_actual(safe, ''), [(0, 0)]);
  });

  test('counts the choices that RegExp may combine', () {
    num choices(String source) => SafePattern.compile(source)!.choices;
    expect(choices(r'^\d{4}-[ab]$'), 0);
    expect(choices('tor.*ice'), 1);
    expect(choices('open|closed'), 1);
    expect(choices('(a|b){3}'), 3);
    expect(choices('a+b+'), 2);
    expect(choices('(a+)+'), double.infinity);
    expect(choices('(a|aa)*'), double.infinity);
  });

  test('leaves looking around and referring back to RegExp', () {
    for (final source in ['a(?=b)', '(?!a)b', '(?<=a)b', '(?<!a)b', r'(a)\1']) {
      expect(SafePattern.compile(source), isNull, reason: source);
    }
    expect(SafePattern.compile(r'(?<n>a)\k<n>'), isNull);
  });

  test('refuses a pattern that unfolds without end', () {
    for (final source in ['((a{99}){99}){99}', '(a{0,999}){999}']) {
      expect(() => SafePattern.compile(source), throwsFormatException);
    }
    expect(SafePattern.compile('(){999999999}')!.hasMatch(''), isTrue);
  });
}
