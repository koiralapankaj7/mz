@TestOn('browser')
library;

import 'package:mz_core/src/logging/log_terminal_stub.dart'
    if (dart.library.io) 'package:mz_core/src/logging/log_terminal_io.dart'
    as terminal;
import 'package:test/test.dart';

void main() {
  test('browser terminal defaults are plain and deterministic', () {
    expect(terminal.hasTerminal, isFalse);
    expect(terminal.columns, 80);
    expect(terminal.supportsAnsi, isFalse);
    expect(terminal.hasNoColor, isFalse);
  });
}
