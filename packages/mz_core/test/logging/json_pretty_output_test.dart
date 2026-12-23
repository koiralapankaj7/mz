import 'dart:convert';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

String plain(String output) => output.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '');

void main() {
  final entry = LogEntry(
    name: 'pretty',
    level: LogLevel.info,
    timestamp: DateTime.utc(2026),
    message:
        r'A long value: "quoted", escaped \" and brackets {[]} stay intact.',
    metadata: const {
      'key:with:"quotes"': 'value: with punctuation, whitespace and café 🚀',
      'negative': -123456789,
      'decimal': 1.5e-10,
      'boolean': false,
      'nullValue': null,
      'nested': {
        'empty': <Object>[],
        'object': <String, Object>{},
        'values': [true, null, 'a:b', 'line\nnext\t\\end'],
      },
    },
  );
  const group = LogGroup(id: 'g', title: 'Group', description: '');

  for (final width in [1, 12, 40, 80]) {
    for (final grouped in [false, true]) {
      test('width $width preserves ${grouped ? 'group' : 'entry'} JSON', () {
        final writes = <String>[];
        final output = JsonOutput(
          frameLength: width,
          colorize: true,
          writer: writes.add,
        );
        if (grouped) {
          output.writeGroup(group, [entry]);
        } else {
          output.writeEntry(entry);
        }
        expect(writes, hasLength(1));
        expect(writes.single, contains('\x1B['));
        final decoded = plain(writes.single);
        final expected = grouped
            ? {
                'id': 'g',
                'title': 'Group',
                'description': '',
                'entries': [entry.toJson()],
              }
            : entry.toJson();
        expect(jsonDecode(decoded), expected);
        for (final line in decoded.split('\n')) {
          if (line.length <= width) continue;
          // An overflowing line can contain only one intact scalar token.
          expect(line, line.trim());
          final scalar = jsonDecode(line);
          expect(scalar, isNot(isA<Map<Object?, Object?>>()));
          expect(scalar, isNot(isA<List<Object?>>()));
        }
      });
    }
  }

  test('width wraps between key and value and excludes ANSI sequences', () {
    final writes = <String>[];
    final short = LogEntry(
      name: 'x',
      level: LogLevel.info,
      timestamp: DateTime.utc(2026),
      metadata: const {'abcdefghij': 'klmnopqrst'},
    );
    JsonOutput(frameLength: 16, writer: writes.add).writeEntry(short);
    final decoded = plain(writes.single);
    expect(decoded, contains('"abcdefghij":\n'));
    expect(jsonDecode(decoded), short.toJson());
    expect(
      decoded
          .split('\n')
          .where((line) => line.contains('abcdefghij'))
          .single
          .length,
      lessThanOrEqualTo(16),
    );
  });

  for (final width in [0, -1]) {
    test('invalid pretty width $width rejects before writer delivery', () {
      final writes = <String>[];
      final output = JsonOutput(frameLength: width, writer: writes.add);
      expect(() => output.writeEntry(entry), throwsArgumentError);
      expect(() => output.writeGroup(group, [entry]), throwsArgumentError);
      expect(writes, isEmpty);
    });
  }

  test('compact output ignores pretty width', () {
    final writes = <String>[];
    JsonOutput(
      prettyPrint: false,
      frameLength: 0,
      writer: writes.add,
    ).writeEntry(entry);
    expect(writes.single, jsonEncode(entry.toJson()));
  });

  test('pretty output emits valid uncolored JSON by default', () {
    final writes = <String>[];
    JsonOutput(writer: writes.add)
      ..writeEntry(entry)
      ..writeGroup(group, [entry]);
    expect(writes, hasLength(2));
    for (final text in writes) {
      expect(text, isNot(contains('\x1B[')));
      expect(text, plain(text));
      expect(jsonDecode(text), isA<Map<String, Object?>>());
    }
  });

  test('pretty output with colorize: true includes ANSI syntax colors', () {
    final writes = <String>[];
    JsonOutput(colorize: true, writer: writes.add).writeEntry(entry);
    expect(writes.single, contains('\x1B['));
  });
}
