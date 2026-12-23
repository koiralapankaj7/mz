@TestOn('vm')
library;

import 'dart:io';

import 'package:mz_core/logging_io.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Work extends BaseEvent<void> {
  @override
  void buildAction(EventManager<void> manager) => throw StateError('offline');
}

void main() {
  for (final (name, open) in [
    ('FileOutput', (File file) => FileOutput(file.openWrite())),
    ('BufferedFileOutput', (File file) => BufferedFileOutput(file.openWrite())),
    ('RotatingFileOutput', (File file) => RotatingFileOutput(file.path)),
  ]) {
    test('$name can still lose a failure, so it is reported as well', () async {
      final directory = await Directory.systemTemp.createTemp('mz-output-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/output.log');
      final output = open(file);
      final reports = <Object>[];
      BaseError.onError = (_, error) => reports.add(error.error);
      addTearDown(() => BaseError.onError = BaseError.presentError);

      await EventManager<void>(
        logger: EventLogger(output: output),
      ).enqueue(_Work());
      expect(reports.single, isStateError);
      expect(file.existsSync() ? file.readAsStringSync() : '', isEmpty);

      await output.flush();
      expect(file.readAsStringSync(), contains('Bad state: offline'));
      switch (output) {
        case BufferedFileOutput(:final file):
          await output.dispose();
          await file.close();
        case FileOutput(:final file):
          await file.close();
        case RotatingFileOutput():
          await output.dispose();
      }
    });
  }
}
