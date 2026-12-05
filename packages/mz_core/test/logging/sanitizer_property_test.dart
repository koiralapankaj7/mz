// Seeded random payloads for LogSanitizer: secrets under sensitive keys never
// survive, other payload values are copied unchanged, and inputs stay intact.
import 'dart:convert';
import 'dart:math';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

const _plainKeys = ['user', 'count', 'items', 'meta', 'Name', 'data_list'];
const _sensitiveKeys = [
  'password',
  'X-Api-Key',
  'accessToken',
  'SESSION',
  'client_secret',
  'Authorization',
];
const _plainWords = ['alpha', 'beta', 'gamma', 'delta', 'ok', 'done'];

class _Payload {
  _Payload(this.random);

  final Random random;
  final secrets = <String>[];
  var _nextSecret = 0;

  String secret() {
    final value = 'zq${_nextSecret++}xv';
    secrets.add(value);
    return value;
  }

  Object? plainValue(int depth) => switch (random.nextInt(depth > 3 ? 4 : 6)) {
    0 => _plainWords[random.nextInt(_plainWords.length)],
    1 => random.nextInt(1000),
    2 => random.nextBool(),
    3 => null,
    4 => map(depth + 1),
    _ => [for (var i = 0; i < random.nextInt(4); i++) plainValue(depth + 1)],
  };

  Object? sensitiveValue(int depth) => switch (random.nextInt(4)) {
    0 => secret(),
    1 => {
      'nested': secret(),
      'list': [secret()],
    },
    2 => [secret(), random.nextInt(9)],
    _ => 'Bearer ${secret()}',
  };

  Map<String, Object?> map(int depth) => {
    for (var i = 0; i < 1 + random.nextInt(4); i++)
      if (random.nextInt(4) == 0)
        _sensitiveKeys[random.nextInt(_sensitiveKeys.length)]: sensitiveValue(
          depth,
        )
      else
        '${_plainKeys[random.nextInt(_plainKeys.length)]}$i': plainValue(
          depth,
        ),
  };
}

String _keyFor(String secret) =>
    _sensitiveKeys[secret.length % _sensitiveKeys.length];

/// Plain values copied unchanged when no sensitive key is on their path.
void _expectPlainCopy(Object? source, Object? copy) {
  switch (source) {
    case final Map<String, Object?> map:
      expect(copy, isA<Map<String, Object?>>());
      final target = copy! as Map<String, Object?>;
      expect(target.keys, map.keys);
      for (final MapEntry(:key, :value) in map.entries) {
        if (_sensitiveKeys.any((s) => s == key)) continue;
        _expectPlainCopy(value, target[key]);
      }
    case final List<Object?> list:
      final target = copy! as List<Object?>;
      expect(target, hasLength(list.length));
      for (var i = 0; i < list.length; i++) {
        _expectPlainCopy(list[i], target[i]);
      }
    default:
      expect(copy, source);
  }
}

void main() {
  test('random payloads never leak secrets under sensitive keys', () {
    const sanitizer = LogSanitizer();
    var secrets = 0;
    for (final seed in fuzzSeeds(500)) {
      final payload = _Payload(Random(seed));
      final json = payload.map(0);
      final before = jsonEncode(json);
      final sanitized = sanitizer.sanitizeJson(json);
      final output = jsonEncode(sanitized);
      for (final secret in payload.secrets) {
        expect(output, isNot(contains(secret)), reason: 'seed $seed');
      }
      expect(jsonEncode(json), before, reason: 'seed $seed mutated input');
      _expectPlainCopy(json, sanitized);

      final entry = sanitizer.sanitizeEntry(
        LogEntry(
          name: 'request',
          level: LogLevel.info,
          timestamp: DateTime.utc(2026),
          message: [
            for (final secret in payload.secrets.take(3))
              '  ${_keyFor(secret)}: $secret',
          ].join('\n'),
          metadata: json,
        ),
      );
      final text = '${entry.message}${jsonEncode(entry.metadata)}';
      for (final secret in payload.secrets) {
        expect(text, isNot(contains(secret)), reason: 'seed $seed entry');
      }
      secrets += payload.secrets.length;
    }
    expect(secrets, greaterThan(200));
  });
}
