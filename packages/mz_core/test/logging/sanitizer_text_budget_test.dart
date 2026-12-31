import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  test('oversized plain text is rejected before transformation', () {
    expect(
      () => const LogSanitizer().sanitizeText('x' * 65537),
      throwsException,
    );
  });
  test('oversized sensitive value is rejected before mask allocation', () {
    expect(
      () => const LogSanitizer().sanitizeJson({'password': 'x' * 65537}),
      throwsException,
    );
  });
  test('repeated strings are bounded across a small structured payload', () {
    final text = 'x' * 65536;
    expect(
      () => const LogSanitizer().sanitizeJson({
        'values': List<String>.filled(17, text),
      }),
      throwsException,
    );
  });
  test('plain text accepts exact per-string boundary', () {
    const sanitizer = LogSanitizer(maxStringCodeUnits: 3, maxTotalCodeUnits: 3);
    expect(sanitizer.sanitizeText('abc'), 'abc');
    expect(
      () => sanitizer.sanitizeText('abcd'),
      rejects(LogSanitizationIssue.stringLimit),
    );
  });
  test('UTF-16 units count surrogate pairs as two', () {
    expect(const LogSanitizer(maxStringCodeUnits: 2).sanitizeText('🚀'), '🚀');
    expect(
      () => const LogSanitizer(maxStringCodeUnits: 1).sanitizeText('🚀'),
      rejects(LogSanitizationIssue.stringLimit),
    );
  });
  test('structured total counts keys and values at exact boundary', () {
    const sanitizer = LogSanitizer(maxStringCodeUnits: 4, maxTotalCodeUnits: 3);
    expect(sanitizer.sanitizeJson({'a': 'bc'}), {'a': 'bc'});
    expect(
      () => sanitizer.sanitizeJson({'a': 'bcd'}),
      rejects(LogSanitizationIssue.totalStringLimit),
    );
  });
  test('map keys must fit the per-string limit', () {
    expect(
      () => const LogSanitizer(maxStringCodeUnits: 3).sanitizeJson({'abcd': 1}),
      rejects(LogSanitizationIssue.stringLimit),
    );
  });
  test('masked strings count their original input length', () {
    const sanitizer = LogSanitizer(maxTotalCodeUnits: 12);
    expect(sanitizer.sanitizeJson({'password': 'abcd'}), {
      'password': '********',
    });
    expect(
      () => const LogSanitizer(
        maxTotalCodeUnits: 11,
      ).sanitizeJson({'password': 'abcd'}),
      rejects(LogSanitizationIssue.totalStringLimit),
    );
  });
  test('repeated string occurrences each consume the total budget', () {
    const sanitizer = LogSanitizer(maxTotalCodeUnits: 4);
    expect(
      sanitizer.sanitizeJson({
        'v': ['a', 'bb'],
      }),
      {
        'v': ['a', 'bb'],
      },
    );
    expect(
      () => sanitizer.sanitizeJson({
        'v': ['bb', 'bb'],
      }),
      rejects(LogSanitizationIssue.totalStringLimit),
    );
  });
  test('entry fields and metadata share one text budget', () {
    final entry = LogEntry(
      name: 'n',
      message: 'xy',
      level: LogLevel.info,
      timestamp: DateTime.utc(2026),
      metadata: const {'v': 'abc'},
    );
    expect(
      const LogSanitizer(maxTotalCodeUnits: 7).sanitizeEntry(entry).metadata,
      {'v': 'abc'},
    );
    expect(
      () => const LogSanitizer(maxTotalCodeUnits: 6).sanitizeEntry(entry),
      rejects(LogSanitizationIssue.totalStringLimit),
    );
  });
  test('group fields share one text budget', () {
    const group = LogGroup(id: 'g', title: 'ab', description: 'xyz');
    expect(
      const LogSanitizer(maxTotalCodeUnits: 6).sanitizeGroup(group).title,
      'ab',
    );
    expect(
      () => const LogSanitizer(maxTotalCodeUnits: 5).sanitizeGroup(group),
      rejects(LogSanitizationIssue.totalStringLimit),
    );
  });
  test('masked subtrees do not inspect their internal strings', () {
    final source = {
      'password': {'value': 'x' * 65537},
    };
    expect(const LogSanitizer(maxTotalCodeUnits: 8).sanitizeJson(source), {
      'password': '********',
    });
  });
  test('invalid and zero budgets have explicit behavior', () {
    expect(
      () => const LogSanitizer(maxStringCodeUnits: -1).sanitizeText(''),
      throwsArgumentError,
    );
    expect(
      () => const LogSanitizer(maxTotalCodeUnits: -1).sanitizeJson({}),
      throwsArgumentError,
    );
    const zero = LogSanitizer(maxStringCodeUnits: 0, maxTotalCodeUnits: 0);
    expect(zero.sanitizeText(''), '');
    expect(zero.sanitizeJson({'': ''}), {'': ''});
    expect(
      () => zero.sanitizeText('x'),
      rejects(LogSanitizationIssue.stringLimit),
    );
  });
  test('budget resets after rejection and does not change input', () {
    const sanitizer = LogSanitizer(maxTotalCodeUnits: 3);
    final source = {'a': 'abc'};
    expect(
      () => sanitizer.sanitizeJson(source),
      rejects(LogSanitizationIssue.totalStringLimit),
    );
    expect(source, {'a': 'abc'});
    expect(sanitizer.sanitizeJson({'a': 'bc'}), {'a': 'bc'});
  });
  test('JSON rejects oversized strings before writer delivery', () {
    final writes = <String>[];
    final entry = LogEntry(
      name: 'request',
      level: LogLevel.info,
      timestamp: DateTime.utc(2026),
      metadata: {'data': 'x' * 65},
    );
    final output = JsonOutput(
      prettyPrint: false,
      sanitizer: const LogSanitizer(maxStringCodeUnits: 64),
      writer: writes.add,
    );
    expect(
      () => output.writeEntry(entry),
      rejects(LogSanitizationIssue.stringLimit),
    );
    expect(
      () => output.writeGroup(
        const LogGroup(id: 'g', title: 'g', description: ''),
        [entry],
      ),
      rejects(LogSanitizationIssue.stringLimit),
    );
    expect(writes, isEmpty);
  });
}

Matcher rejects(LogSanitizationIssue issue) => throwsA(
  isA<LogSanitizationException>().having(
    (error) => error.issue,
    'reason',
    issue,
  ),
);
