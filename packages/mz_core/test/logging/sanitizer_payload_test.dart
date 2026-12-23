import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class OpaquePayload {
  int calls = 0;
  int stringCalls = 0;
  @override
  String toString() {
    stringCalls++;
    return 'hidden';
  }

  Map<String, String> toJson() {
    calls++;
    return {'password': 'hidden'};
  }
}

void main() {
  test('cyclic payload fails without exhausting the call stack', () {
    final source = <String, dynamic>{};
    source['cycle'] = source;
    expect(
      () => const LogSanitizer().sanitizeJson(source),
      throwsA(isNot(isA<StackOverflowError>())),
    );
  });
  test('oversized payload is rejected rather than copied without a bound', () {
    expect(
      () => const LogSanitizer().sanitizeJson({
        'values': List<int>.filled(10001, 1),
      }),
      throwsException,
    );
  });
  test('opaque toJson cannot bypass sanitization', () {
    final opaque = OpaquePayload();
    final writes = <String>[];
    final output = JsonOutput(
      prettyPrint: false,
      sanitizer: const LogSanitizer(),
      writer: writes.add,
    );
    expect(
      () => output.writeEntry(
        LogEntry(
          name: 'request',
          level: LogLevel.info,
          timestamp: DateTime.utc(2026),
          metadata: {'payload': opaque},
        ),
      ),
      throwsException,
    );
    expect(opaque.calls, 0);
    expect(writes, isEmpty);
  });
  test('list and cross-container cycles produce explicit safe reasons', () {
    final values = <Object?>[];
    values.add(values);
    expect(
      () => const LogSanitizer().sanitizeJson({'values': values}),
      throwsA(
        isA<LogSanitizationException>().having(
          (error) => error.issue,
          'reason',
          LogSanitizationIssue.cycle,
        ),
      ),
    );
    final map = <String, dynamic>{'values': values};
    values
      ..clear()
      ..add(map);
    expect(
      () => const LogSanitizer().sanitizeJson(map),
      throwsA(
        isA<LogSanitizationException>().having(
          (error) => error.issue,
          'reason',
          LogSanitizationIssue.cycle,
        ),
      ),
    );
  });
  test('depth budget accepts its boundary and rejects the next value', () {
    const sanitizer = LogSanitizer(maxDepth: 1);
    expect(sanitizer.sanitizeJson({'value': 1}), {'value': 1});
    expect(
      () => sanitizer.sanitizeJson({
        'value': [1],
      }),
      throwsA(
        isA<LogSanitizationException>().having(
          (error) => error.issue,
          'reason',
          LogSanitizationIssue.depthLimit,
        ),
      ),
    );
    expect(const LogSanitizer(maxDepth: 0).sanitizeJson({}), isEmpty);
  });
  test('node budget counts the root and every visited value', () {
    const sanitizer = LogSanitizer(maxNodes: 3);
    expect(
      sanitizer.sanitizeJson({
        'values': [1],
      }),
      {
        'values': [1],
      },
    );
    expect(
      () => sanitizer.sanitizeJson({
        'values': [1, 2],
      }),
      throwsA(
        isA<LogSanitizationException>().having(
          (error) => error.issue,
          'reason',
          LogSanitizationIssue.nodeLimit,
        ),
      ),
    );
  });
  test('shared subtree occurrences consume separate budget', () {
    final shared = {'value': 1};
    expect(
      () => const LogSanitizer(
        maxNodes: 4,
      ).sanitizeJson({'a': shared, 'b': shared}),
      throwsA(
        isA<LogSanitizationException>().having(
          (error) => error.issue,
          'reason',
          LogSanitizationIssue.nodeLimit,
        ),
      ),
    );
    expect(
      const LogSanitizer(maxNodes: 5).sanitizeJson({'a': shared, 'b': shared}),
      {
        'a': {'value': 1},
        'b': {'value': 1},
      },
    );
  });
  test('sensitive subtrees are masked without traversal or conversion', () {
    final opaque = OpaquePayload();
    final cyclic = <Object?>[];
    cyclic.add(cyclic);
    final result = const LogSanitizer(
      maxNodes: 3,
    ).sanitizeJson({'password': opaque, 'token': cyclic});
    expect(result, {'password': '********', 'token': '********'});
    expect((opaque.calls, opaque.stringCalls), (0, 0));
  });
  test('non-string map keys are rejected without string conversion', () {
    final opaque = OpaquePayload();
    expect(
      () => const LogSanitizer().sanitizeJson({
        'nested': {opaque: 1},
      }),
      throwsA(
        isA<LogSanitizationException>().having(
          (error) => error.issue,
          'reason',
          LogSanitizationIssue.nonStringKey,
        ),
      ),
    );
    expect(opaque.stringCalls, 0);
  });
  for (final number in [double.nan, double.infinity, double.negativeInfinity]) {
    test('non-finite number $number is rejected', () {
      expect(
        () => const LogSanitizer().sanitizeJson({'value': number}),
        throwsA(
          isA<LogSanitizationException>().having(
            (error) => error.issue,
            'reason',
            LogSanitizationIssue.nonFiniteNumber,
          ),
        ),
      );
    });
  }
  test('invalid traversal limits are rejected', () {
    expect(
      () => const LogSanitizer(maxDepth: -1).sanitizeJson({}),
      throwsArgumentError,
    );
    expect(
      () => const LogSanitizer(maxNodes: 0).sanitizeJson({}),
      throwsArgumentError,
    );
  });
  test(
    'deep explicitly admitted tree copies without recursive call-stack use',
    () {
      Object? value = 1;
      for (var i = 0; i < 2000; i++) {
        value = [value];
      }
      final result = const LogSanitizer(
        maxDepth: 2001,
        maxNodes: 2002,
      ).sanitizeJson({'value': value});
      Object? copied = result['value'];
      for (var i = 0; i < 2000; i++) {
        copied = (copied! as List).single;
      }
      expect(copied, 1);
    },
  );
  test('failed traversal does not poison subsequent calls or alter input', () {
    final source = {
      'value': <Object>[1, OpaquePayload()],
    };
    const sanitizer = LogSanitizer();
    expect(
      () => sanitizer.sanitizeJson(source),
      throwsA(isA<LogSanitizationException>()),
    );
    expect((source['value']! as List).first, 1);
    expect(sanitizer.sanitizeJson({'password': 'hidden'}), {
      'password': '********',
    });
    expect(
      const LogSanitizationException(
        LogSanitizationIssue.unsupportedValue,
      ).toString(),
      'LogSanitizationException: unsupportedValue',
    );
  });
}
