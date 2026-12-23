import 'dart:convert';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class InspectingFormatter extends LogFormatter {
  LogEntry? entry;
  LogGroup? group;
  List<LogEntry>? entries;
  @override
  String formatEntry(LogEntry entry) {
    this.entry = entry;
    return jsonEncode(entry.toJson());
  }

  @override
  String formatGroup(LogGroup group, List<LogEntry> entries) {
    this.group = group;
    this.entries = entries;
    return jsonEncode(entries.map((entry) => entry.toJson()).toList());
  }
}

class CapturingConsole extends ConsoleOutput {
  CapturingConsole({required super.formatter, required super.sanitizer});
  final messages = <String>[];
  @override
  void Function(String) get writeMessage => messages.add;
}

void main() {
  test('custom sensitive fields are case insensitive', () {
    const sanitizer = LogSanitizer(sensitiveFields: {'ApiToken'});
    expect(sanitizer.sanitizeJson({'APITOKEN': 'hidden'}), {
      'APITOKEN': '********',
    });
    expect(sanitizer.sanitizeText('apitoken: hidden'), 'apitoken: ********');
  });
  test('text masking keeps the indentation of a masked line', () {
    const sanitizer = LogSanitizer();
    expect(
      sanitizer.sanitizeText('{\n  password: abc\n  user: ada\n}'),
      '{\n  password: ********\n  user: ada\n}',
    );
    expect(sanitizer.sanitizeText('\tnote: token=1'), '\tnote: token=********');
  });
  test('JSON sanitizes sensitive text inside nested string values', () {
    const sanitizer = LogSanitizer();
    expect(
      sanitizer.sanitizeJson({
        'nested': [
          'password: hidden',
          {'message': 'token: abc'},
        ],
      }),
      {
        'nested': [
          'password: ********',
          {'message': 'token: ********'},
        ],
      },
    );
  });
  test('JSON entry message is sanitized as text', () {
    final writes = <String>[];
    JsonOutput(
      prettyPrint: false,
      sanitizer: const LogSanitizer(),
      writer: writes.add,
    ).writeEntry(
      LogEntry(
        name: 'request',
        level: LogLevel.info,
        timestamp: DateTime.utc(2026),
        message: 'password: hidden',
      ),
    );
    expect(
      (jsonDecode(writes.single) as Map)['message'],
      'password: ********',
    );
  });
  test('JSON group fields follow configured field sanitization', () {
    final writes = <String>[];
    JsonOutput(
      prettyPrint: false,
      sanitizer: const LogSanitizer(sensitiveFields: {'TITLE'}),
      writer: writes.add,
    ).writeGroup(
      const LogGroup(id: 'g', title: 'hidden', description: ''),
      [],
    );
    expect((jsonDecode(writes.single) as Map)['title'], '********');
  });
  test('entry sanitization preserves optional fields and caller state', () {
    final metadata = {
      'nested': {'password': 'hidden', 'visible': 2},
    };
    final original = LogEntry(
      name: 'password: hidden',
      level: LogLevel.warning,
      timestamp: DateTime.utc(2026),
      duration: const Duration(milliseconds: 5),
      color: 'color',
      metadata: metadata,
    );
    final result = const LogSanitizer().sanitizeEntry(original);
    expect(result.name, 'password: ********');
    expect((result.message, result.id), (null, null));
    expect(
      (result.level, result.timestamp, result.duration, result.color),
      (original.level, original.timestamp, original.duration, original.color),
    );
    expect(result.metadata, {
      'nested': {'password': '********', 'visible': 2},
    });
    expect((metadata['nested']! as Map)['password'], 'hidden');
    expect(original.name, 'password: hidden');
  });
  test('copies nested shared containers without changing their source', () {
    final shared = {'token': 'abc', 'message': 'password: hidden'};
    final source = {
      'a': shared,
      'b': [shared],
    };
    final result = const LogSanitizer().sanitizeJson(source);
    expect(result['a'], {
      'token': '********',
      'message': 'password: ********',
    });
    expect((result['b'] as List).single, result['a']);
    (result['a'] as Map)['token'] = 'changed';
    expect(shared['token'], 'abc');
    expect(((result['b'] as List).single as Map)['token'], '********');
  });
  test('configured entry and group field names mask display values', () {
    const sanitizer = LogSanitizer(
      sensitiveFields: {'NAME', 'EVENTID', 'TITLE'},
    );
    final entry = sanitizer.sanitizeEntry(
      LogEntry(
        name: 'hidden',
        id: 'abc',
        level: LogLevel.info,
        timestamp: DateTime.utc(2026),
      ),
    );
    final group = sanitizer.sanitizeGroup(
      const LogGroup(id: 'g', title: 'hidden', description: 'visible'),
    );
    expect(
      (entry.name, entry.id, group.title),
      ('********', '********', '********'),
    );
    expect((group.id, group.description), ('g', 'visible'));
  });
  test(
    'group sanitization applies text rules without changing identity source',
    () {
      const original = LogGroup(
        id: 'g',
        title: 'token: abc',
        description: 'password: hidden',
      );
      final sanitized = const LogSanitizer().sanitizeGroup(original);
      expect(
        (sanitized.id, sanitized.title, sanitized.description),
        ('g', 'token: ********', 'password: ********'),
      );
      expect(original.title, 'token: abc');
    },
  );
  test('empty field configuration preserves text and JSON values', () {
    const sanitizer = LogSanitizer(sensitiveFields: {});
    const source = {'password': 'hidden', 'message': 'token: abc'};
    expect(sanitizer.sanitizeJson(source), source);
    expect(sanitizer.sanitizeText('password: hidden'), 'password: hidden');
  });
  test('console entry formatter receives sanitized metadata and name', () {
    final formatter = InspectingFormatter();
    final output =
        CapturingConsole(
          formatter: formatter,
          sanitizer: const LogSanitizer(),
        )..writeEntry(
          LogEntry(
            name: 'token: abc',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026),
            metadata: const {'password': 'hidden'},
          ),
        );
    expect(formatter.entry!.name, 'token: ********');
    expect(formatter.entry!.metadata, {'password': '********'});
    expect(output.messages.single, isNot(contains('hidden')));
  });
  test('console group formatter receives sanitized title and entries', () {
    final formatter = InspectingFormatter();
    final output =
        CapturingConsole(
          formatter: formatter,
          sanitizer: const LogSanitizer(),
        )..writeGroup(
          const LogGroup(id: 'g', title: 'token: abc', description: ''),
          [
            LogEntry(
              name: 'entry',
              level: LogLevel.info,
              timestamp: DateTime.utc(2026),
              metadata: const {'password': 'hidden'},
            ),
          ],
        );
    expect(output.messages, hasLength(1));
    expect(formatter.group!.title, 'token: ********');
    expect(formatter.entries!.single.metadata, {'password': '********'});
  });
}
