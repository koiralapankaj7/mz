/// Browser output has no process terminal.
bool get hasTerminal => false;

/// Default formatting width in non-terminal environments.
int get columns => 80;

/// Browser output defaults to plain text.
bool get supportsAnsi => false;

/// Browsers have no process environment variables.
bool get hasNoColor => false;
