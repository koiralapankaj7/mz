import 'dart:convert';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  final entry = LogEntry(
    name: 'JSON',
    level: LogLevel.info,
    timestamp: DateTime.utc(2026),
    message: 'line one\n"quoted"\t\\path',
    metadata: const {
      'nested': {
        'values': [1, true, null, 'Unicode: café 🚀'],
      },
    },
  );
  const group = LogGroup(id: 'g', title: 'Group', description: 'description');

  for (final grouped in [false, true]) {
    test('compact ${grouped ? 'group' : 'entry'} is one JSON record', () {
      final writes = <String>[];
      final output = JsonOutput(prettyPrint: false, writer: writes.add);
      if (grouped) {
        output.writeGroup(group, [entry]);
      } else {
        output.writeEntry(entry);
      }
      expect(writes, hasLength(1));
      expect(writes.single, isNot(contains('\n')));
      expect(writes.single, isNot(contains('\r')));
      expect(writes.single, isNot(contains('\x1B')));
      final expected = grouped
          ? {
              'id': group.id,
              'title': group.title,
              'description': group.description,
              'entries': [entry.toJson()],
            }
          : entry.toJson();
      expect(writes.single, jsonEncode(expected));
      expect(jsonDecode(writes.single), expected);
    });

    test('compact ${grouped ? 'group' : 'entry'} sanitizes nested data', () {
      final metadata = {
        'nested': {
          'password': 'hidden',
          'values': [
            {'token': 'abc', 'visible': 42},
          ],
        },
      };
      final sensitive = LogEntry(
        name: 'sanitized',
        level: LogLevel.info,
        timestamp: DateTime.utc(2026),
        metadata: metadata,
      );
      final writes = <String>[];
      final output = JsonOutput(
        prettyPrint: false,
        sanitizer: const LogSanitizer(),
        writer: writes.add,
      );
      if (grouped) {
        output.writeGroup(group, [sensitive]);
      } else {
        output.writeEntry(sensitive);
      }
      final decoded = jsonDecode(writes.single) as Map<String, dynamic>;
      final record = grouped
          ? (decoded['entries'] as List<dynamic>).single as Map<String, dynamic>
          : decoded;
      expect(record['nested'], {
        'password': '******',
        'values': [
          {'token': '***', 'visible': 42},
        ],
      });
      expect(writes.single, isNot(contains('\n')));
      expect((metadata['nested']! as Map)['password'], 'hidden');
      expect(writes.single, isNot(contains('hidden')));
    });
  }

  test('empty group remains a compact JSON record', () {
    final writes = <String>[];
    JsonOutput(prettyPrint: false, writer: writes.add).writeGroup(group, []);
    expect(
      writes.single,
      jsonEncode({
        'id': 'g',
        'title': 'Group',
        'description': 'description',
        'entries': <Object>[],
      }),
    );
  });

  test('writer failure propagates without a duplicate delivery', () {
    var calls = 0;
    final failure = StateError('writer failed');
    final output = JsonOutput(
      prettyPrint: false,
      writer: (_) {
        calls++;
        throw failure;
      },
    );
    expect(() => output.writeEntry(entry), throwsA(same(failure)));
    expect(calls, 1);
  });

  test('unsupported metadata fails before calling the writer', () {
    final writes = <String>[];
    final output = JsonOutput(prettyPrint: false, writer: writes.add);
    final invalid = LogEntry(
      name: 'invalid',
      level: LogLevel.info,
      timestamp: DateTime.utc(2026),
      metadata: const {'value': Object()},
    );
    expect(
      () => output.writeEntry(invalid),
      throwsA(isA<JsonUnsupportedObjectError>()),
    );
    expect(
      () => output.writeGroup(group, [invalid]),
      throwsA(isA<JsonUnsupportedObjectError>()),
    );
    expect(writes, isEmpty);
  });
}
