/// Whether standard output is attached to a process terminal (always `false`
/// on web).
bool get hasTerminal => false;

/// The default formatting width in non-terminal environments (`80`).
int get columns => 80;

/// Whether the output environment supports ANSI escape codes (always `false`
/// on web).
bool get supportsAnsi => false;

/// Whether the `NO_COLOR` environment variable is set (always `false` on web).
bool get hasNoColor => false;
