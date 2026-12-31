@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:mz_core/logging_io.dart';
import 'package:test/test.dart';

class JsonProbeFormatter extends LogFormatter {
  @override
  String formatEntry(LogEntry entry) => jsonEncode(entry.toJson());
  @override
  String formatGroup(LogGroup group, List<LogEntry> entries) => jsonEncode({
    'title': group.title,
    'description': group.description,
    'entries': entries.map((entry) => entry.toJson()).toList(),
  });
}

void main() {
  for (final kind in ['file', 'buffered', 'rotating']) {
    test('$kind output sanitizes formatter inputs', () async {
      final directory = await Directory.systemTemp.createTemp('mz-sanitizer-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/output.log');
      final sink = kind == 'rotating' ? null : file.openWrite();
      if (sink != null) addTearDown(sink.close);
      final formatter = JsonProbeFormatter();
      const sanitizer = LogSanitizer();
      final output = switch (kind) {
        'file' => FileOutput(sink!, formatter: formatter, sanitizer: sanitizer),
        'buffered' => BufferedFileOutput(
          sink!,
          formatter: formatter,
          sanitizer: sanitizer,
        ),
        _ => RotatingFileOutput(
          file.path,
          formatter: formatter,
          sanitizer: sanitizer,
        ),
      };
      if (output case BufferedFileOutput()) addTearDown(output.dispose);
      if (output case RotatingFileOutput()) addTearDown(output.dispose);
      final entry = LogEntry(
        name: 'token: abc',
        level: LogLevel.info,
        timestamp: DateTime.utc(2026),
        metadata: const {'password': 'hidden'},
      );
      output
        ..writeEntry(entry)
        ..writeGroup(
          const LogGroup(
            id: 'g',
            title: 'token: abc',
            description: 'password: hidden',
          ),
          [entry],
        );
      await output.flush();
      final lines = await file.readAsLines();
      expect(lines, hasLength(2));
      final decoded = lines.map((line) => jsonDecode(line) as Map).toList();
      expect(decoded.first['name'], 'token: ********');
      expect(decoded.first['password'], '********');
      expect(decoded.last['title'], 'token: ********');
      expect(decoded.last['description'], 'password: ********');
      expect(lines.join(), isNot(contains('hidden')));
      expect(entry.metadata!['password'], 'hidden');
    });
  }
}
