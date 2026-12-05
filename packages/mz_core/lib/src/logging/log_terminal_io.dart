import 'dart:io';

/// Whether the process output is attached to a terminal.
bool get hasTerminal => stdout.hasTerminal;

/// Terminal column count when a terminal is available.
int get columns => stdout.terminalColumns;

/// Whether ANSI formatting is supported by the process output.
bool get supportsAnsi => stdout.supportsAnsiEscapes;

/// Whether the process requests plain text output (`NO_COLOR` non-empty).
bool get hasNoColor => (Platform.environment['NO_COLOR'] ?? '').isNotEmpty;
