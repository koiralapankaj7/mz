import 'dart:math';

/// Replaces every masked value; its length says nothing about the secret.
const String secretMask = '********';

/// Decides whether a key names a secret.
///
/// Structured fields and the keys found in text ask the same instance, so a
/// name is either sensitive everywhere or nowhere.
final class SecretKeys {
  /// Creates the rule for [fields], see `LogSanitizer.sensitiveFields`.
  factory SecretKeys(Set<String> fields) =>
      identical(fields, defaultFields) ? _defaultKeys : SecretKeys._(fields);

  SecretKeys._(Set<String> fields) {
    for (final field in fields) {
      final name = _join(field);
      if (name.isEmpty) {
        throw ArgumentError.value(
          fields,
          'sensitiveFields',
          'Sensitive field names must contain a letter or digit.',
        );
      }
      if (_abbreviations.contains(name)) {
        _words.add(name);
      } else if (defaultFields.contains(name)) {
        _stems.add(name);
      } else {
        _custom.add(name);
      }
    }
  }

  /// Names that are sensitive unless configured otherwise.
  static const Set<String> defaultFields = {
    'pass',
    'pwd',
    'secret',
    'token',
    'key',
    'credential',
    'cookie',
    'session',
    'sessid',
    'authorization',
    'oauth',
    'private',
    'signature',
    'bearer',
    'jwt',
    'csrf',
    'xsrf',
    ..._abbreviations,
  };

  /// Names too short to search for inside other words ("shipping", "side").
  static const Set<String> _abbreviations = {
    'auth',
    'cred',
    'creds',
    'cvc',
    'cvv',
    'otp',
    'pin',
    'pw',
    'sid',
    'sig',
    'ssn',
  };

  static final SecretKeys _defaultKeys = SecretKeys._(defaultFields);

  /// Harmless names that contain a default stem, as whole `_` separated words.
  /// "keyboard" also covers names it is only the start of.
  static final RegExp _harmless = RegExp(
    '_(?:key_?board|(?:'
    '(?:primary|foreign|public|sort|row|column|debug|pressed)_?keys?|'
    'key_?(?:word|frame|pad|note|stroke|code|event|down|up|press)s?|'
    'key_?pressed|monkeys?|donkeys?|turkeys?|hockey|jockeys?|whiskeys?|'
    '(?:token|key|session)_?counts?|token_?(?:limit|type)|'
    '(?:max|total)_?tokens|secretary|secretaries|'
    'pass(?:ed|es|ing|ive|age|engers?)|bypass(?:ed)?|compass'
    ')(?=_))',
  );

  static final RegExp _separators = RegExp(
    r'[\x00-\x2f\x3a-\x40\x5b-\x60\x7b-\x7f]+',
  );
  static final RegExp _wordEnds = RegExp(
    '[a-z0-9](?=[A-Z])|[A-Z](?=[A-Z][a-z])|[A-Za-z](?=[0-9])',
  );

  final _stems = <String>[];
  final _words = <String>[];
  final _custom = <String>[];

  /// Whether no name is sensitive.
  bool get isEmpty => _stems.isEmpty && _words.isEmpty && _custom.isEmpty;

  /// Whether [key] names a secret, whatever its casing and separators.
  bool matches(String key) {
    final joined = _join(key);
    if (_custom.any(joined.contains)) return true;
    if (!_stems.any(joined.contains) && !_words.any(joined.contains)) {
      return false;
    }
    final spaced = key
        .replaceAllMapped(_wordEnds, (end) => '${end[0]}_')
        .replaceAll(_separators, '_')
        .toLowerCase();
    final words = '_${spaced}_'.replaceAll('__', '_');
    if (_words.any((word) => words.contains('_${word}_'))) return true;
    // What stands on both sides of a harmless name must not join into a stem.
    final rest = words.replaceAll(_harmless, '\u00b7').replaceAll('_', '');
    return _stems.any(rest.contains);
  }

  static String _join(String name) =>
      String.fromCharCodes(name.codeUnits.where(_isWord)).toLowerCase();
}

/// Masks the value of every sensitive key in [text], in one pass.
String maskSecrets(String text, SecretKeys keys) =>
    keys.isEmpty || !_mayHoldPair.hasMatch(text)
    ? text
    : _SecretMasker(text, keys).mask();

final RegExp _mayHoldPair = RegExp('[:=]|%3|--|[Bb][Ee][Aa][Rr][Ee][Rr]');
final RegExp _space = RegExp(r'\s*');
final RegExp _nextSeparator = RegExp(r'[^\S\r\n]*[:=]');
final RegExp _letter = RegExp('[A-Za-z]');

/// A line break or tab in a JSON string, and what can divide a name: that or a
/// delimiter.
final RegExp _escapedBlank = RegExp(r'\\[nrt]');
final RegExp _divider = RegExp(r'[,;&?{}]|\\[nrt]');

/// Where a value can end. A blank or line break behind a backslash is found as
/// well, but goes on, see [_SecretMasker._endOf].
final RegExp _lineEnd = RegExp(r'[\r\n]');
final RegExp _wordEnd = RegExp(r'\\\s+|[\s"]');
final RegExp _argumentEnd = RegExp(r',\s|[\r\n"]');
final RegExp _urlValueEnd = RegExp(r'[\s"&#<>]');
final RegExp _addressEnd = RegExp(r'[\s"<>]');
final RegExp _pemLabel = RegExp(r'[A-Z\d ]*-----');
final RegExp _pemClose = RegExp('-----END');

/// The start of an option.
final RegExp _option = RegExp(r'[^\w\s",;&?{}\-]*--');

/// What separates an option from its value besides `:` and `=`: a blank, also
/// one of a JSON string, or in a printed list of arguments a quote and a comma.
/// A shell can also give the value as the input: `--password-stdin <<< x`.
final RegExp _optionGap = RegExp(
  r'\\[nrt]\s*|"?[,;&?})\]]*\s*(?:,(?=[\s"'
  "'"
  r'`\\])\s*|<<<[^\S\r\n]*)?',
);

/// What sets words of a value apart from the ones before them.
final RegExp _clauseEnd = RegExp(
  r'(?:[,;&?{}]|\\\s)(?=(?:[^,;&?{}:=\\]|\\(?!\s))*[A-Za-z\d\x80-\uffff])',
);

/// The blanks of JSON, also when it is the content of a JSON string.
const String _jsonBlanks = r'(?:\s|\\+[nrt])*';
final RegExp _onlyJsonBlanks = RegExp('^$_jsonBlanks\$');

/// A JSON value without quotes, when what follows is JSON as well.
final RegExp _jsonLiteral = RegExp(
  r'(?:-?\d[\d.eE+-]*|true|false|null)(?=[^\S\r\n]*(?:[\r\n]|$)|'
  '$_jsonBlanks'
  r'(?:[}\]](?!\w)|,'
  '$_jsonBlanks'
  r'(?:$|\}|\\*["'
  "'"
  '`])))',
);

/// What says for certain that a JSON string or container is over.
final RegExp _afterJson = RegExp(
  r'[^\S\r\n]*(?:[\r\n]|$)|'
  '$_jsonBlanks'
  r'(?:[;}\])]|,(?!'
  '$_jsonBlanks'
  r'\\*(["'
  "'"
  '`])[^"'
  "'"
  r'`\r\n]*\1(?!'
  '$_jsonBlanks'
  ':)))',
);

/// All blanks that follow, never fewer: two of these runs next to each other
/// would otherwise try every way to share a long one.
const String _allBlanks = r'[^\S\r\n]*(?![^\S\r\n])';

/// What says for certain that a quoted value in other text is over: a further
/// quoted text that only punctuation separates from it could still be a part.
final RegExp _afterQuoted = RegExp(
  '(?=[\\s,;}\\])]|\$)$_allBlanks(?:[}\\])]|[,;]?$_allBlanks(?:[\\r\\n]|\$|'
  r'(?![^\w\r\n}\])]*["'
  "'"
  r'`\\+])[^\s,;:=]))',
);

/// What says for certain that a quoted argument is over.
final RegExp _afterArgument = RegExp(r'[\s,;}\])]|$');

/// The tags and the anchor before a value in YAML. A word without a blank
/// behind it is matched as a whole, so that no word is read again.
const String _tags = r'(?:[!&]\S*(?:[^\S\r\n]+|$|(?=[\r\n])))*';
final RegExp _properties = RegExp(_tags);

/// What can stand between a name and its lines in YAML: tags, an anchor and the
/// sign for a block.
final RegExp _blockSign = RegExp(
  '[^\\S\\r\\n]*$_tags'
  r'(?:[|>][\d+-]*[^\S\r\n]*)?',
);

/// The start of a command whose output is the value, or a part of it, or is in
/// a file that the value names.
final RegExp _command = RegExp(r'[$<>]\(');

/// The start of a here-document, with the word that ends it, and what is not a
/// part of that word: its quotes and backslashes.
final RegExp _hereDocument = RegExp(
  r'<<-?[^\S\r\n]*((?:\\[^\r\n]|"[^"\r\n]*"|'
  r"'[^'\r\n]*'|"
  r'[^\s;&|<>()"'
  "'"
  r'\\])+)',
);
final RegExp _quoting = RegExp(r"""\\(.)|["']""");

/// The same as the value of an option, which `<<token>>` is not.
final RegExp _input = RegExp('${_hereDocument.pattern}(?!>>)(?![^\\s;&|<>()])');

/// The way to the next line that is not empty, with its blanks and the dash of
/// a list or the sign of a comment, and the way behind the comments.
final RegExp _nextLine = RegExp(
  r'(?:[^\S\r\n]*[\r\n])+([^\S\r\n]*)(?=\S)(-(?=\s|$))?(#)?'
  r'[^\r\n]*',
);
final RegExp _afterComments = RegExp(r'[\r\n](?=[^\S\r\n]*[^\s#])');

/// The blanks before a line, and the way to the name in it behind the dashes of
/// a list.
final RegExp _indent = RegExp(r'([^\S\r\n]*)(-[^\S\r\n]+)*');

/// How deep a line stands, in half blanks: an item of a list is deeper than a
/// name in the column of its dash, and as deep as the other items.
int _depth(Match line) => 2 * line[1]!.length + (line[2] == null ? 0 : 1);

const String _port =
    r':(?:[0-5]?\d{1,4}|6[0-4]\d{3}|65[0-4]\d\d|655[0-2]\d|6553[0-5])';

/// The end of a word, or of the sentence or the quoted text it is in.
const String _over =
    r'(?=\.?(?:\s|$)|[,;"'
    "'"
    r'`)\]}>\\])';

/// The host of a URL, when it is certain that no colon in it is a separator:
/// one with a port, or an IPv6 address.
final RegExp _host = RegExp(
  '(?:(?:[\\w.\\-]+|\\[[\\da-fA-F:.]+\\])$_port|'
  r'\[(?=[\da-fA-F:]*::|(?:[\da-fA-F]+:){6})[\da-fA-F:.]+\])'
  '(?:(?=[/?#])|$_over)',
);

/// The start of a URL address that its grammar allows to be a user, with or
/// without a password, rather than a host, port and path.
final RegExp _userInfo = RegExp('[^/?#:@]*(?!$_port[/?#])[:@]');

/// A date with a time, or a complete time or duration such as `10:41:07`.
final RegExp _timestamp = RegExp(
  r'(?:(\d{4}-\d\d-\d\d[T ]\d\d:[0-5]\d(?::[0-5]\d)?)|'
  r'\d{1,2}:[0-5]\d:[0-5]\d)'
  r'(?:\.\d{3}(?:\d{3})?)?(?:Z|[+-]\d\d:?\d\d)?'
  '$_over',
);

/// The end of a source file name and a position in it, as in a stack trace.
const String _sourceEnd = '\\.(?:dart|js):\\d+:\\d+$_over';
final RegExp _sourcePosition = RegExp(_sourceEnd);

/// The same with the path before it, from the colon of `package:` on.
const Set<String> _libraries = {'package', 'dart'};
final RegExp _libraryPosition = RegExp(':[\\w./\\-]+$_sourceEnd');

const int _tab = 0x09;
const int _newline = 0x0a;
const int _return = 0x0d;
const int _blank = 0x20;
const int _doubleQuote = 0x22;
const int _hash = 0x23;
const int _dollar = 0x24;
const int _percent = 0x25;
const int _ampersand = 0x26;
const int _singleQuote = 0x27;
const int _openParenthesis = 0x28;
const int _closeParenthesis = 0x29;
const int _comma = 0x2c;
const int _dash = 0x2d;
const int _dot = 0x2e;
const int _zero = 0x30;
const int _nine = 0x39;
const int _colon = 0x3a;
const int _semicolon = 0x3b;
const int _less = 0x3c;
const int _equals = 0x3d;
const int _greater = 0x3e;
const int _question = 0x3f;
const int _at = 0x40;
const int _openBracket = 0x5b;
const int _backslash = 0x5c;
const int _closeBracket = 0x5d;
const int _underscore = 0x5f;
const int _backtick = 0x60;
const int _openBrace = 0x7b;
const int _closeBrace = 0x7d;

bool _isQuote(int char) =>
    char == _doubleQuote || char == _singleQuote || char == _backtick;

bool _isOpening(int char) =>
    char == _openParenthesis || char == _openBracket || char == _openBrace;

bool _isClosing(int char) =>
    char == _closeParenthesis || char == _closeBracket || char == _closeBrace;

bool _isDelimiter(int char) => switch (char) {
  _comma || _semicolon || _ampersand || _question => true,
  _openBrace || _closeBrace => true,
  _ => false,
};

bool _holdsDelimiter(String name) => name.codeUnits.any(_isDelimiter);

bool _isLetterOrDigit(int char) =>
    char >= _zero && char <= _nine ||
    (char | 0x20) >= 0x61 && (char | 0x20) <= 0x7a;

bool _isWord(int char) => char > 0x7f || _isLetterOrDigit(char);

bool _isInScheme(int char) =>
    _isLetterOrDigit(char) ||
    char == _underscore ||
    char == _dot ||
    char == _dash;

/// How many of the [backslashes] before a quote escape the quote itself, as in
/// JSON inside a JSON string: 0, 1, 3, 7 and so on. The ones before them are
/// escaped backslashes.
int _level(int backslashes) => ((backslashes + 1) & -(backslashes + 1)) - 1;

bool _isInWord(int char) => char > _blank && !_isDelimiter(char);

/// What the text of a shell script stands in.
enum _Shell { quotes, command, arithmetic }

/// Finds secrets by the names before them, from left to right.
///
/// A separator (`:`, `=` or one of them percent-encoded) gives a value to the
/// words before it, back to the last pair, line break or delimiter that has a
/// word behind it. Quotes and brackets directly before the separator belong to
/// the name with all that is in them, because `(session 5, bob): x` looks like
/// `(password, bob): x`. An option (`--password`) and the word `Bearer` need no
/// separator. The `\n` of a JSON string begins a word as a line break does, but
/// ends no name, because in `C:\new\token: x` it is none.
///
/// A value ends
///  * with its quotes, brackets or PEM block, unless what follows could still
///    be a part of it;
///  * with its parameter in a URL;
///  * with its word behind an option or `Bearer`, or at the next comma in a
///    printed list of arguments;
///  * behind the commands of a shell script that it has in it, `$(…)` and
///    `<(…)`, and the here-documents in them, or behind the here-document that
///    an option gets as its input;
///  * with the last line that is indented deeper than its name, or the last
///    item of its list, when it begins below its name or with the sign, a tag
///    or a comment of a YAML block;
///  * with its line in all other cases: hiding too much is a nuisance, hiding
///    too little is a leak. A line that ends with a colon, as in
///    `token at 10:41:07:`, names what stands below it as well.
///
/// The user and password of an address and the body of a private PEM block are
/// masked without a name.
///
/// Not masked is what no such name stands before: `password hunter2`,
/// `-p hunter2`, `<password>hunter2</password>`,
/// `{"name": "password", "value": "hunter2"}`, a here-document that a script
/// writes to a file with such a name, or the lines of a command behind the
/// first pattern of a `case` in it. Nor is what follows a colon that is no
/// separator for certain: in the host of a URL, in a date or complete time, and
/// in a position in a source file.
///
/// The work grows with the length of the text only. The scan never goes back:
/// it reads the words of a name once more, at their separator, and looks for an
/// end only when it has passed the last one it found. A value that is not over
/// for certain can hold further names, so the scan goes on inside it, and
/// [_replace] writes one mask for all that overlap.
final class _SecretMasker {
  _SecretMasker(this.text, this.keys);

  final String text;
  final SecretKeys keys;
  final _out = StringBuffer();

  // The end of the text that is written, which is the end of the last mask.
  int _written = 0;

  // Where the next name can begin: after the last separator or line break, and
  // behind a value also after the words of that value.
  int _pairStart = 0;
  int _valueStop = 0;
  int _valueWords = 0;

  // The current run without blanks or double quotes, for addresses, and the
  // word within it that no delimiter or separator divides, for options.
  int _runStart = 0;
  int _firstColon = -1;
  int _wordStart = 0;

  // The end of the last time that was stepped over.
  int _timeEnd = 0;

  // Where each end that was looked for comes next, and from where on.
  final _ends = <RegExp, (int, int)>{};

  // The results of [_lastOf]. Many values can stop at the same place, and what
  // is behind it can be long.
  final _lasts = <(int, RegExp, RegExp?), ({int last, bool isOver})>{};

  // The end of the last container and of the last here-document that is a value
  // itself. What begins in one ends with it or before.
  int _containerStop = 0;
  int _documentStop = 0;

  // The end of the strings without anything between them, for each one that was
  // read. The quote that ends one can begin another for a name in it.
  final _stringsStops = <int, int>{};

  // The last command or string of a shell script. What begins in one that never
  // ends has no end either.
  int _shellStart = 0;
  int _shellStop = 0;

  // The end of the outermost command or string that each one was found in. It
  // ends with that or before. In quotes, comments and here-documents nothing is
  // found: what looks like a command there can go on behind them.
  final _shellStops = <int, int>{};

  // The same for the commands of a value, and for the tags before one. Many
  // names in these can ask for the string behind them.
  final _commands = <int, ({int from, int stop})>{};
  ({int from, int stop}) _run = (from: 0, stop: 0);
  int _propertiesStop = 0;
  (int, int) _string = (-1, 0);

  // The end of the last block of indented lines and of the last sign or comment
  // that such a block can begin with, and each line that was looked at, by the
  // end of the one before it. Many names can ask for the same one.
  int _blockStop = 0;
  int _signStop = 0;
  final _lines = <int, Match?>{};

  // The end of the last line that was asked whether it names what is below.
  int _titleStop = 0;

  // The end of the text that was searched for the last `@` of an address.
  int _searched = 0;
  int _lastAt = -1;

  String mask() {
    var index = 0;
    while (index < text.length) {
      if (index >= _valueStop) _startPair(_valueWords);
      index = _step(index);
    }
    if (_written == 0) return text;
    _out.write(text.substring(_written));
    return _out.toString();
  }

  int _step(int index) {
    final char = text.codeUnitAt(index);
    switch (char) {
      case _newline || _return:
        _pairStart = index + 1;
        return _endWord(index);
      case _blank || _tab || _doubleQuote:
        return _endWord(index);
      // Inside a run these can be part of a URL.
      case _singleQuote || _backtick when index == _runStart:
        _startRun(index + 1);
      case _colon || _equals:
        return _separator(index, index + 1);
      case _percent when _isEncodedSeparator(index):
        return _separator(index, index + 3);
      case _dash when text.startsWith('-----BEGIN ', index):
        return _pemBlock(index);
      case _backslash when text.startsWith(_escapedBlank, index):
        return _endWord(index);
      case _dot:
        return _sourcePosition.matchAsPrefix(text, index)?.end ?? index + 1;
      case _at:
        return _address(index);
      case >= _zero && <= _nine when index == _runStart:
        return _time(index);
      case _ when _isDelimiter(char):
        return _endWord(index);
    }
    return index + 1;
  }

  void _startRun(int index) {
    _runStart = _wordStart = index;
    _firstColon = -1;
  }

  /// Lets no name begin before [index].
  void _startPair(int index) => _pairStart = max(_pairStart, index);

  /// Goes on at [index], in or behind a value.
  int _goOn(int index) {
    _startRun(index);
    return index;
  }

  /// Ends a word at the blank, quote or delimiter at [index]. An option and
  /// `Bearer` name what follows without a separator.
  int _endWord(int index) {
    final start = _wordStart;
    final isRun = start == _runStart;
    final char = text.codeUnitAt(index);
    final isDelimiter = _isDelimiter(char);
    if (char == _backslash) {
      _wordStart = index + 2;
    } else if (isDelimiter) {
      _wordStart = index + 1;
    } else {
      _startRun(index + 1);
    }
    if (start == index) return index + 1;
    final isOption =
        !_isLetterOrDigit(text.codeUnitAt(start)) &&
        _option.matchAsPrefix(text, start) != null;
    if (!isOption && (isDelimiter || !_isBearer(start, index))) {
      return index + 1;
    }
    final gap = _optionGap.matchAsPrefix(text, index)![0]!;
    final value = index + gap.length;
    if (value == text.length ||
        _isSeparator(value) && !gap.contains(_lineEnd) ||
        !keys.matches(text.substring(start, index))) {
      return index + 1;
    }
    // An option with something before it can also be a part of a longer name.
    final isWhole = !isOption || isRun && text.startsWith('--', start);
    return _maskValue(
      value,
      end: gap.contains(',') ? _argumentEnd : _wordEnd,
      isShell: true,
      isSure: isWhole && start >= _written && gap.trim().isEmpty,
    );
  }

  bool _isBearer(int start, int end) =>
      end - 6 >= start &&
      text.substring(end - 6, end).toLowerCase() == 'bearer' &&
      text.codeUnitAt(end) != _doubleQuote;

  bool _isSeparator(int index) =>
      text.codeUnitAt(index) == _colon || text.codeUnitAt(index) == _equals;

  bool _isEncodedSeparator(int index) {
    if (index + 2 >= text.length || text.codeUnitAt(index + 1) != 0x33) {
      return false;
    }
    final last = text.codeUnitAt(index + 2) | 0x20;
    return last == 0x61 || last == 0x64;
  }

  int _separator(int index, int next) {
    final isColon = text.codeUnitAt(index) == _colon;
    if (isColon) {
      final scheme = _schemeAt(index);
      if (scheme.startsWith(_letter) &&
          text.startsWith('://', index) &&
          !keys.matches(scheme)) {
        return _urlAddress(index + 3);
      }
      if (_libraries.contains(scheme)) {
        final library = _libraryPosition.matchAsPrefix(text, index);
        if (library != null) return library.end;
      }
      if (_firstColon < 0) _firstColon = index;
    }
    final (:name, :quote, :isParameter) = _nameBefore(index);
    _startPair(next);
    _wordStart = next;
    if (!_isSecret(name)) return next;
    // Outside of quotes the name can also have ended at a delimiter in it.
    final isSure =
        index >= _written && (quote != null || !_holdsDelimiter(name));
    return next - index == 3 || !isColon && isParameter
        ? _maskValue(
            next,
            end: _urlValueEnd,
            isShell: !isColon,
            isSure: isSure,
          )
        : _maskValue(
            next,
            end: _lineEnd,
            isShell: !isColon && quote == null,
            keyQuote: quote,
            isSure: isSure,
          );
  }

  /// What divides a name must not join the words on both sides of it into a
  /// harmless one, as in `public, key`, or into another one, as in `ok\npin`.
  /// The name as a whole counts as well, because `C:\token` holds no tab.
  bool _isSecret(String name) =>
      keys.matches(name) ||
      (_holdsDelimiter(name) || name.contains(r'\')) &&
          name.split(_divider).any(keys.matches);

  /// The name before the separator at [index].
  ///
  /// All words since the last delimiter count, because "password for bob: x"
  /// and "api key: x" name a secret as much as "password: x" does. Delimiters
  /// without a word behind them do not: `password?: x`, `{{password}}: x`.
  ///
  /// The `quote` is the one around a JSON key.
  ({String name, String? quote, bool isParameter}) _nameBefore(int index) {
    // The last word or quote, and the start of the quotes or brackets that end
    // the name with it.
    var last = -1;
    var start = -1;
    var depth = 0;
    for (var i = index - 1; i >= _pairStart; i--) {
      final char = text.codeUnitAt(i);
      if (_isClosing(char)) {
        depth++;
      } else if (depth > 0 && _isOpening(char)) {
        depth--;
        if (depth == 0 && last >= 0) {
          start = i;
          break;
        }
      } else if (last < 0 && (_isWord(char) || _isQuote(char))) {
        last = start = i;
        if (depth == 0) break;
      }
    }
    if (last < 0) return (name: '', quote: null, isParameter: false);
    String? quote;
    if (start == last && _isQuote(text.codeUnitAt(last))) {
      final level = _backslashesBefore(last, _pairStart);
      quote = text.substring(last - level, last + 1);
      final open = text
          .substring(_pairStart, last - level)
          .lastIndexOf(text[last]);
      start = _pairStart + (open < level ? 0 : open - level);
    }
    var first = start;
    while (first > _pairStart && !_isDelimiter(text.codeUnitAt(first - 1))) {
      first--;
    }
    final before = first == 0 ? 0 : text.codeUnitAt(first - 1);
    final name = text.substring(first, index);
    return (
      name: name,
      quote:
          quote != null &&
              text.substring(last + 1, index).trim().isEmpty &&
              _onlyJsonBlanks.hasMatch(text.substring(first, start))
          ? quote
          : null,
      isParameter:
          first > _runStart &&
          first > _written &&
          (before == _question || before == _ampersand) &&
          !_holdsDelimiter(name),
    );
  }

  /// Masks the user and password of `scheme://user:password@host`, and steps
  /// over a host that holds a colon, which a secret name before it must not
  /// turn into a separator.
  int _urlAddress(int start) {
    _firstColon = -1;
    var host = start;
    if (_userInfo.matchAsPrefix(text, start) != null) {
      final at = _atOfAddress(start);
      if (at > start) {
        final next = _maskAddress(start, at, from: start);
        if (next < at) return next;
        host = at + 1;
      }
    }
    return _host.matchAsPrefix(text, host)?.end ?? host;
  }

  /// Masks the password of `user:password@host`.
  int _address(int index) {
    final start = _firstColon + 1;
    _firstColon = -1;
    if (start == 0 || text.startsWith('mailto', start < 7 ? 0 : start - 7)) {
      return index + 1;
    }
    final at = _atOfAddress(index);
    return at > start ? _maskAddress(start, at, from: index) : index + 1;
  }

  /// The last `@` of the address that goes on at [index], because a password
  /// can hold one as well. Less than [index] when there is none.
  int _atOfAddress(int index) {
    if (index >= _searched) {
      _searched = _endOf(_addressEnd, index);
      _lastAt = index + text.substring(index, _searched).lastIndexOf('@');
    }
    return _lastAt;
  }

  /// Masks an address from [start] to [stop], and goes on [from] where a
  /// further pair can begin in it, as in `https://a.b,pin:1@2 3`.
  int _maskAddress(int start, int stop, {required int from}) {
    final isSure = start >= _written;
    _replace(start, stop);
    if (isSure) _endWords(start, stop);
    return _goOn(min(stop, _endOf(_divider, from)));
  }

  /// Steps over the time that begins at [index].
  ///
  /// Directly after a secret name `10:41:07` can as well be a value, so there
  /// only a date makes certain that it is a time.
  int _time(int index) {
    final time = _timestamp.matchAsPrefix(text, index);
    if (time == null || time[1] == null && keys.matches(_wordBefore(index))) {
      return index + 1;
    }
    return _timeEnd = time.end;
  }

  /// The word before [index], when neither a delimiter nor another time stands
  /// in between.
  String _wordBefore(int index) {
    final first = max(_pairStart, _timeEnd);
    var end = index;
    while (end > first && !_isWord(text.codeUnitAt(end - 1))) {
      if (_isDelimiter(text.codeUnitAt(--end))) return '';
    }
    var start = end;
    while (start > first && _isInWord(text.codeUnitAt(start - 1))) {
      start--;
    }
    return text.substring(start, end);
  }

  String _schemeAt(int end) {
    var start = end;
    while (start > _pairStart && _isInScheme(text.codeUnitAt(start - 1))) {
      start--;
    }
    return text.substring(start, end);
  }

  int _backslashesBefore(int index, int from) {
    var start = index;
    while (start > from && text.codeUnitAt(start - 1) == _backslash) {
      start--;
    }
    return index - start;
  }

  /// Masks the value that begins at or after [from], and returns where the scan
  /// goes on.
  ///
  /// A value whose syntax says that it is over ends there, any other one at
  /// [end]. A [keyQuote] means JSON, where literals and containers have an end
  /// of their own. In a shell script ([isShell]) a string can hold a command
  /// with further strings in it.
  ///
  /// What is not over for certain can hold the name of a further value, as in
  /// `Bearer token for bob: x`, so the scan goes on inside it. It is not
  /// [isSure] either that the value itself is no name when its own name is a
  /// part of another value, or stands in quotes or a list.
  int _maskValue(
    int from, {
    required RegExp end,
    required bool isShell,
    required bool isSure,
    String? keyQuote,
  }) {
    final isLine = end == _lineEnd;
    final start = isLine ? _space.matchAsPrefix(text, from)!.end : from;
    final content = isLine && keyQuote == null ? _behindTags(start) : start;
    final opening = _afterBackslashes(content);
    final first = opening < text.length ? text.codeUnitAt(opening) : 0;
    var stop = start;
    var isBlock = false;
    var isJoined = false;
    var quote = keyQuote;
    var rest = end;
    RegExp? after = keyQuote != null
        ? _afterJson
        : end == _argumentEnd
        ? _afterArgument
        : _afterQuoted;
    if (_isQuote(first)) {
      final level = _level(opening - content);
      quote = text.substring(opening - level, opening + 1);
      final isString = opening == content && first == _doubleQuote;
      stop = isShell && isString && !text.startsWith('""', opening + 1)
          ? _endOfShell(opening)
          : _endOfString(opening, level);
      if (keyQuote == null && level == 0) {
        final behind = _behindStrings(stop);
        isJoined = behind > stop;
        if (isJoined) quote = null;
        stop = behind;
      }
    } else if (isShell && text.startsWith(_input, start)) {
      stop = _endOfDocument(start);
    } else if (opening == content &&
        (first == _openBrace || first == _openBracket)) {
      stop = _closingBracket(opening);
      if (keyQuote == null) after = null;
    } else if (text.startsWith('-----BEGIN ', start)) {
      stop = _endOf(_pemClose, start);
      rest = _lineEnd;
      after = null;
    } else if (isLine) {
      final literal = keyQuote == null
          ? null
          : _jsonLiteral.matchAsPrefix(text, start);
      final block = literal == null ? _blockEnd(from, start) : null;
      isBlock = block != null;
      stop = literal?.end ?? block ?? start;
      if (literal == null) after = null;
    }
    var (:last, :isOver) = stop == start
        ? (last: _endOf(rest, start), isOver: false)
        : _lasts[(stop, rest, after)] ??= _lastOf(stop, rest, after);
    // A string has the commands in it to itself. The lines of a block do not
    // end one: `password:\n  $(cat <<EOF`.
    if (keyQuote == null && !isOver) {
      last = _behindCommands(isBlock ? start : stop, last, rest);
    }
    // A tag can also begin a plain text, which has the whole line: `!x "a" b`.
    // The names in that begin values of their own.
    if (content > start && last < _endOf(end, stop)) {
      last = _endOf(end, stop);
      isOver = false;
    }
    if (last > stop) quote = keyQuote;
    _replace(start, last, quote ?? '');
    if (isLine && last > _titleStop && last == _endOf(_lineEnd, from)) {
      _titleStop = last;
      if (text.substring(start, last).trimRight().endsWith(':')) {
        _maskValue(last, end: end, isShell: isShell, isSure: false);
      }
    }
    if (isSure && isOver) {
      // Joined strings can also be the ends of other ones, whose name is in the
      // first of these: `session: ' token: '''`.
      if (isJoined) {
        _valueStop = _valueWords = last;
        return _goOn(from);
      }
      _startPair(last);
      return _goOn(last);
    }
    if (isSure &&
        !isLine &&
        !_isBeforeSeparator(last) &&
        !keys.matches(text.substring(start, last))) {
      _endWords(start, last);
    }
    return _goOn(from);
  }

  /// Where a value ends whose syntax ends at [stop]: there when [after] says
  /// that it is over, or else at [end].
  ({int last, bool isOver}) _lastOf(int stop, RegExp end, RegExp? after) {
    final isOver = after?.matchAsPrefix(text, stop) != null;
    return (last: isOver ? stop : _endOf(end, stop), isOver: isOver);
  }

  /// The end of a value that would end at [last], when the commands in it from
  /// [index] on go on behind that. Many values can end there, and many names
  /// can stand in one run of commands.
  int _behindCommands(int index, int last, RegExp end) {
    if (_commands[last] case (
      :final from,
      :final stop,
    ) when from <= index) {
      return stop;
    }
    if (_run.from <= index && last <= _run.stop) return _run.stop;
    var stop = last;
    var command = _endOf(_command, index);
    while (command < stop) {
      final behind = _endOfShell(command);
      if (behind > stop) stop = _endOf(end, behind);
      command = _endOf(_command, behind);
    }
    _commands[last] = _run = (from: index, stop: stop);
    return stop;
  }

  /// The end of the string or the command that begins at [opening] in a shell
  /// script. In both of them other ones can begin, and in a command a
  /// here-document, which holds whatever it likes up to its last line.
  int _endOfShell(int opening) {
    if (_shellStops[opening] case final stop?) return stop;
    if (_shellStart <= opening && _shellStop == text.length) return _shellStop;
    _shellStart = opening;
    final openings = <int>[];
    final open = <_Shell>[];
    final documents = <String>[];
    var index = opening;
    while (index < text.length) {
      final char = text.codeUnitAt(index);
      final isInQuotes = open.lastOrNull == _Shell.quotes;
      switch (char) {
        case _backslash:
          index++;
        case _doubleQuote when isInQuotes:
          open.removeLast();
        case _doubleQuote:
          openings.add(index);
          open.add(_Shell.quotes);
        case _dollar when text.startsWith(r'$(', index):
          openings.add(index);
          index++;
          open.add(
            text.startsWith('(', index + 1)
                ? _Shell.arithmetic
                : _Shell.command,
          );
        case _ when isInQuotes:
          break;
        case _less || _greater when text.startsWith(_command, index):
          openings.add(index);
          index++;
          open.add(_Shell.command);
        case _openParenthesis:
          open.add(open.last);
        case _closeParenthesis:
          open.removeLast();
        case _singleQuote || _backtick:
          index = _closingQuote(index, 0) - 1;
        case _hash when text.codeUnitAt(index - 1) <= _blank:
          index = _endOf(_lineEnd, index) - 1;
        case _less when open.last == _Shell.command:
          if (text.startsWith('<<<', index)) {
            index += 2;
          } else if (_hereDocument.matchAsPrefix(text, index)
              case final document?) {
            documents.add(_wordOf(document));
            index = document.end - 1;
          }
        case _newline when documents.isNotEmpty:
          index = _behindDocuments(index + 1, documents) - 1;
          documents.clear();
      }
      index++;
      if (open.isEmpty) break;
    }
    _shellStop = min(index, text.length);
    for (final opening in openings) {
      _shellStops[opening] = _shellStop;
    }
    return _shellStop;
  }

  /// The end of the here-document whose sign is at [index].
  int _endOfDocument(int index) {
    if (index < _documentStop) return _documentStop;
    final word = _wordOf(_hereDocument.matchAsPrefix(text, index)!);
    final start = _endOf(_lineEnd, index) + 1;
    return _documentStop = _behindDocuments(start, [word]);
  }

  static String _wordOf(Match document) => document[1]!
      .replaceAllMapped(_quoting, (quoting) => quoting[1] ?? '')
      .trim();

  /// The end of the last line of the here-documents that begin at [start], one
  /// behind the other. [words] are their last lines.
  ///
  /// These can be indented, as the whole script can be.
  int _behindDocuments(int start, List<String> words) {
    var open = 0;
    var line = start;
    while (line < text.length) {
      final end = text.indexOf('\n', line);
      final stop = end < 0 ? text.length : end;
      if (text.substring(line, stop).trim() == words[open]) open++;
      if (open == words.length) return stop;
      line = stop + 1;
    }
    return text.length;
  }

  /// Where the value behind the tags and the anchor at [index] begins, when it
  /// has an end of its own.
  int _behindTags(int index) {
    if (index >= _propertiesStop) {
      _propertiesStop = _properties.matchAsPrefix(text, index)?.end ?? index;
    }
    final char = _propertiesStop < text.length
        ? text.codeUnitAt(_propertiesStop)
        : 0;
    return _isQuote(char) || char == _openBrace || char == _openBracket
        ? _propertiesStop
        : index;
  }

  int _endOfString(int opening, int level) {
    final (known, stop) = _string;
    if (known == opening) return stop;
    _string = (opening, _closingQuote(opening, level));
    return _string.$2;
  }

  /// The end of the strings that go on at [index] without anything between
  /// them. They are one text: a quote of YAML is written twice in a string,
  /// and a shell joins them.
  int _behindStrings(int index) {
    final openings = <int>[];
    var stop = index;
    while (stop < text.length && _isQuote(text.codeUnitAt(stop))) {
      if (_stringsStops[stop] case final known?) {
        stop = known;
        break;
      }
      openings.add(stop);
      final next = _endOfString(stop, 0);
      if (next == text.length && text[next - 1] != text[stop]) break;
      stop = next;
    }
    for (final opening in openings) {
      _stringsStops[opening] = stop;
    }
    return stop;
  }

  int _afterBackslashes(int index) {
    var end = index;
    while (end < text.length && text.codeUnitAt(end) == _backslash) {
      end++;
    }
    return end;
  }

  /// Lets no word of the value from [start] to [stop] be part of a name behind
  /// it, unless a delimiter sets it apart as in `?token=a;password: b`.
  void _endWords(int start, int stop) {
    final delimiter = text.substring(start, stop).lastIndexOf(_clauseEnd);
    _valueStop = stop;
    _valueWords = delimiter < 0 ? stop : start + delimiter + 1;
  }

  /// Whether the value that ends at [index] is the name of the next one, as in
  /// `Bearer token: x` and `Bearer token = x`.
  bool _isBeforeSeparator(int index) =>
      _isSeparator(index - 1) ||
      _nextSeparator.matchAsPrefix(text, index) != null;

  /// Where the next match of [end] from [index] on begins, or the end of the
  /// text.
  ///
  /// It is kept until the scan has passed it, so no text is searched again.
  int _endOf(RegExp end, int index) {
    if (_ends[end] case (
      final from,
      final stop,
    ) when from <= index && index <= stop) {
      return stop;
    }
    final match = end
        .allMatches(text, index)
        .where((match) => text.codeUnitAt(match.start) != _backslash)
        .firstOrNull;
    final stop = match?.start ?? text.length;
    _ends[end] = (index, stop);
    return stop;
  }

  /// The end of a value that begins at [start], below its name at [index] or
  /// with the sign, a tag or the comment of a YAML block.
  ///
  /// All its lines are deeper than the line of the name. A name behind the dash
  /// of a list can be deeper than its line; then they are deeper than the name
  /// as well, unless already the first one is not. A comment belongs to them
  /// when it is deeper or between them. A name in one that is not deeper can
  /// have further lines.
  int? _blockEnd(int index, int start) {
    if (start < _signStop) return _blockStop;
    final sign = _blockSign.matchAsPrefix(text, index)!.end;
    final below = _signStop = text.startsWith('#', sign)
        ? _endOf(_lineEnd, sign)
        : sign;
    final isInBlock = start < _blockStop;
    if (!isInBlock) _blockStop = below;
    var line = _lineBehind(below);
    if (line == null) return isInBlock ? _blockStop : null;
    final nameLine = text.lastIndexOf(_lineEnd, index - 1) + 1;
    final name = _indent.matchAsPrefix(text, nameLine)!;
    Match? behindComments(Match? line) =>
        line?[3] == null || line![1]!.length > name[1]!.length
        ? line
        : _lineBehind(_endOf(_afterComments, line.end));

    line = behindComments(isInBlock ? _lineBehind(_blockStop) : line);
    if (line == null) return isInBlock ? _blockStop : null;
    final depth = max(
      _depth(name),
      2 * min(name[0]!.length, line[1]!.length - 1),
    );
    while (line != null && _depth(line) > depth) {
      _blockStop = line.end;
      line = behindComments(_lineBehind(_blockStop));
    }
    return _blockStop == below ? null : _blockStop;
  }

  Match? _lineBehind(int end) =>
      _lines[end] ??= _nextLine.matchAsPrefix(text, end);

  /// Writes the mask, between a [quote] on each side, instead of the text from
  /// [start] to [stop]. What begins in the last mask only makes it longer.
  void _replace(int start, int stop, [String quote = '']) {
    if (start >= _written && stop > _written) {
      _out
        ..write(text.substring(_written, start))
        ..write(quote)
        ..write(secretMask)
        ..write(quote);
    }
    if (stop > _written) _written = stop;
  }

  /// The end of the string that the quote at [opening] begins: the next one of
  /// the same [level], or the next three of them when it begins with three.
  int _closingQuote(int opening, int level) {
    final quote = text[opening];
    final two = text.substring(opening - level, opening + 1) * 2;
    final more = text.startsWith(two, opening + 1) ? two : '';
    var from = opening + 1 + more.length;
    while (true) {
      final index = text.indexOf(quote, from);
      if (index < 0) return text.length;
      if (_level(_backslashesBefore(index, from)) == level &&
          text.startsWith(more, index + 1)) {
        return index + 1 + more.length;
      }
      from = index + 1;
    }
  }

  int _closingBracket(int opening) {
    if (opening < _containerStop) return _containerStop;
    var depth = 0;
    var escapes = 0;
    var index = opening;
    while (index < text.length) {
      final char = text.codeUnitAt(index);
      if (_isQuote(char)) {
        index = _closingQuote(index, _level(escapes));
        escapes = 0;
        continue;
      }
      escapes = char == _backslash ? escapes + 1 : 0;
      if (char == _openBrace || char == _openBracket) depth++;
      if (char == _closeBrace || char == _closeBracket) depth--;
      index++;
      if (depth == 0) return _containerStop = index;
    }
    return _containerStop = text.length;
  }

  /// A PEM block holds its secret between its two marker lines. A label that is
  /// none can hold one as well.
  ///
  /// A marker that begins no such block makes one word with the next one, which
  /// can be the rest of a label that was cut: `-----BEGIN KEY`.
  int _pemBlock(int index) {
    final label = index + 11;
    final close = text.indexOf('-----', label);
    if (close < 0 || !keys.matches(text.substring(label, close))) return label;
    final body = _pemLabel.matchAsPrefix(text, label)?.end ?? label;
    final stop = _endOf(_pemClose, body);
    _replace(body, stop);
    _startPair(stop);
    return _goOn(stop);
  }
}
