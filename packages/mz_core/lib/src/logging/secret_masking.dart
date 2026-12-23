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
      name.replaceAll(_separators, '').toLowerCase();
}

/// Masks the value of every sensitive key in [text], in one pass.
String maskSecrets(String text, SecretKeys keys) =>
    keys.isEmpty || !_mayHoldPair.hasMatch(text)
    ? text
    : _SecretMasker(text, keys).mask();

final RegExp _mayHoldPair = RegExp('[:=]|%3|--|[Bb][Ee][Aa][Rr][Ee][Rr]');
final RegExp _space = RegExp(r'\s*');
final RegExp _lineEnd = RegExp(r'[\r\n]');
final RegExp _wordEnd = RegExp(r'[\s"]');
final RegExp _urlValueEnd = RegExp(r'[\s"&#<>]');
final RegExp _addressEnd = RegExp(r'[\s"<>]');
final RegExp _jsonLiteral = RegExp(r'(?:-?\d[\d.eE+-]*|true|false|null)');
final RegExp _afterValue = RegExp(r'[\s,;}\])]|$');
final RegExp _nameBeforeEnd = RegExp(r'[\w.\-]');

/// Text before an `@` that a URL grammar allows to be a user and password,
/// rather than a host, port and path.
final RegExp _userInfo = RegExp(r'[^/?#:]*(?:$|:(?!\d*[/?#]))');

const int _tab = 0x09;
const int _newline = 0x0a;
const int _return = 0x0d;
const int _blank = 0x20;
const int _doubleQuote = 0x22;
const int _ampersand = 0x26;
const int _singleQuote = 0x27;
const int _comma = 0x2c;
const int _dash = 0x2d;
const int _colon = 0x3a;
const int _semicolon = 0x3b;
const int _equals = 0x3d;
const int _question = 0x3f;
const int _at = 0x40;
const int _openBracket = 0x5b;
const int _backslash = 0x5c;
const int _closeBracket = 0x5d;
const int _backtick = 0x60;
const int _openBrace = 0x7b;
const int _closeBrace = 0x7d;

bool _isQuote(int char) =>
    char == _doubleQuote || char == _singleQuote || char == _backtick;

bool _isDigit(int char) => char >= 0x30 && char <= 0x39;

/// Scans left to right and never looks again at text it has passed, so the
/// work grows with the length of the text only.
///
/// Where a value has no certain end the rest of its line is masked: hiding too
/// much is a nuisance, hiding too little is a leak.
final class _SecretMasker {
  _SecretMasker(this.text, this.keys);

  final String text;
  final SecretKeys keys;
  final _out = StringBuffer();

  int _written = 0;

  // Start of the text after the last separator, and after the last delimiter
  // within it: where the next key can begin.
  int _pairStart = 0;
  int _clauseStart = 0;

  // The current run without blanks or double quotes, for addresses and options.
  int _runStart = 0;
  int _firstColon = -1;
  int _addressStart = -1;

  String mask() {
    var index = 0;
    while (index < text.length) {
      index = _step(index);
    }
    if (_written == 0) return text;
    _out.write(text.substring(_written));
    return _out.toString();
  }

  int _step(int index) {
    switch (text.codeUnitAt(index)) {
      case _newline || _return:
        _pairStart = _clauseStart = index + 1;
        return _endRun(index);
      case _blank || _tab:
        return _endRun(index);
      case _doubleQuote:
        _startRun(index + 1);
      // Inside a run these can be part of a URL.
      case _singleQuote || _backtick when index == _runStart:
        _startRun(index + 1);
      case _comma ||
          _semicolon ||
          _ampersand ||
          _question ||
          _openBrace ||
          _closeBrace:
        _clauseStart = index + 1;
      case _colon || _equals:
        return _separator(index, index + 1);
      case 0x25 when _isEncodedSeparator(index):
        return _separator(index, index + 3);
      case _dash when text.startsWith('-----BEGIN ', index):
        return _pemBlock(index);
      case _at:
        return _address(index);
    }
    return index + 1;
  }

  void _startRun(int index) {
    _runStart = index;
    _firstColon = _addressStart = -1;
  }

  /// `--password value` and `Bearer value` separate their value by a blank.
  int _endRun(int index) {
    final start = _runStart;
    _startRun(index + 1);
    final isOption = text.startsWith('--', start);
    final word = isOption ? start : index - 6;
    if (word < start || (!isOption && !_isBearer(word, index))) {
      return index + 1;
    }
    final value = _space.matchAsPrefix(text, index)!.end;
    if (value == text.length || !keys.matches(text.substring(word, index))) {
      return index + 1;
    }
    return _maskValue(value, end: _wordEnd);
  }

  bool _isBearer(int start, int end) =>
      text.substring(start, end).toLowerCase() == 'bearer';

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
      if (text.startsWith('://', index) && !keys.matches(_schemeAt(index))) {
        _addressStart = index + 3;
        return index + 3;
      }
      if (_firstColon < 0) _firstColon = index;
      if (_isClockOrPort(index)) return next;
    }
    final (:key, :quote) = _keyBefore(index);
    if (!keys.matches(key)) {
      _pairStart = _clauseStart = next;
      return next;
    }
    final isUrlValue =
        next - index == 3 ||
        !isColon &&
            _clauseStart > _runStart &&
            (text.codeUnitAt(_clauseStart - 1) == _question ||
                text.codeUnitAt(_clauseStart - 1) == _ampersand);
    return isUrlValue
        ? _maskValue(next, end: _urlValueEnd)
        : _maskValue(
            _space.matchAsPrefix(text, next)!.end,
            end: _lineEnd,
            keyQuote: quote,
          );
  }

  /// Whether the colon at [index] stands in a time such as `10:41` or before
  /// the port of a URL.
  bool _isClockOrPort(int index) {
    if (index + 1 >= text.length || !_isDigit(text.codeUnitAt(index + 1))) {
      return false;
    }
    if (_addressStart >= 0) return true;
    var start = index;
    while (start > _runStart && _isDigit(text.codeUnitAt(start - 1))) {
      start--;
    }
    if (start == index) return false;
    if (start == _runStart) return true;
    final before = text.codeUnitAt(start - 1);
    return before == _colon ||
        before == 0x54 /* T */ &&
            start - 2 >= _runStart &&
            _isDigit(text.codeUnitAt(start - 2));
  }

  String _schemeAt(int end) {
    var start = end;
    while (start > _pairStart &&
        _nameBeforeEnd.matchAsPrefix(text, start - 1) != null) {
      start--;
    }
    return text.substring(start, end);
  }

  /// The words before the separator at [index], and the quote around them.
  ///
  /// All words since the last delimiter count, because "password for bob: x"
  /// and "api key: x" name a secret as much as "password: x" does.
  ({String key, String? quote}) _keyBefore(int index) {
    var end = index;
    while (end > _pairStart && text.codeUnitAt(end - 1) <= _blank) {
      end--;
    }
    if (end - 1 > _pairStart && _isQuote(text.codeUnitAt(end - 1))) {
      final quote = text[end - 1];
      final level = _backslashesBefore(end - 1, _pairStart);
      final open = text.lastIndexOf(quote, end - 2) - level;
      final start = open < _pairStart ? _pairStart : open;
      final isWholeKey =
          start < _clauseStart ||
          text.substring(_clauseStart, start).trim().isEmpty;
      return (
        key: text.substring(start < _clauseStart ? start : _clauseStart, end),
        quote: isWholeKey ? '${r'\' * level}$quote' : null,
      );
    }
    return (
      key: _clauseStart < end ? text.substring(_clauseStart, end) : '',
      quote: null,
    );
  }

  int _backslashesBefore(int index, int from) {
    var start = index;
    while (start > from && text.codeUnitAt(start - 1) == _backslash) {
      start--;
    }
    return index - start;
  }

  /// Masks the value that begins at [start] and returns where it ends.
  ///
  /// A quoted value ends at its closing quote. Every other value runs to
  /// [end], except that a [keyQuote] means JSON, where literals and
  /// containers have an end of their own.
  int _maskValue(int start, {required RegExp end, String? keyQuote}) {
    var opening = start;
    while (opening < text.length && text.codeUnitAt(opening) == _backslash) {
      opening++;
    }
    var stop = start;
    String? quote;
    if (opening < text.length && _isQuote(text.codeUnitAt(opening))) {
      quote = text.substring(start, opening + 1);
      stop = _closingQuote(opening, opening - start);
    } else if (start < text.length &&
        (text.codeUnitAt(start) == _openBrace ||
            text.codeUnitAt(start) == _openBracket)) {
      stop = _closingBracket(start);
      if (keyQuote == null) stop = _find(end, stop);
      quote = keyQuote;
    } else if (keyQuote != null) {
      stop = _jsonLiteral.matchAsPrefix(text, start)?.end ?? start;
      quote = keyQuote;
    } else if (text.startsWith('-----BEGIN ', start)) {
      stop = _pemEnd(start);
    }
    if (stop == start || _afterValue.matchAsPrefix(text, stop) == null) {
      stop = _find(end, stop);
      if (keyQuote == null) quote = null;
    }
    return _replace(start, stop, '${quote ?? ''}$secretMask${quote ?? ''}');
  }

  int _find(RegExp pattern, int from) {
    final found = text.indexOf(pattern, from);
    return found < 0 ? text.length : found;
  }

  int _replace(int start, int stop, String replacement) {
    _out
      ..write(text.substring(_written, start))
      ..write(replacement);
    _written = _pairStart = _clauseStart = stop;
    _startRun(stop);
    return stop;
  }

  /// The end of the string whose opening quote at [opening] is escaped by
  /// [level] backslashes, as in JSON inside a JSON string.
  int _closingQuote(int opening, int level) {
    final quote = text[opening];
    var from = opening + 1;
    while (true) {
      final index = text.indexOf(quote, from);
      if (index < 0) return text.length;
      if (_backslashesBefore(index, from) % (2 * (level + 1)) == level) {
        return index + 1;
      }
      from = index + 1;
    }
  }

  int _closingBracket(int opening) {
    var depth = 0;
    var escapes = 0;
    var index = opening;
    while (index < text.length) {
      final char = text.codeUnitAt(index);
      if (_isQuote(char)) {
        index = _closingQuote(index, escapes);
        escapes = 0;
        continue;
      }
      escapes = char == _backslash ? escapes + 1 : 0;
      if (char == _openBrace || char == _openBracket) depth++;
      if (char == _closeBrace || char == _closeBracket) depth--;
      index++;
      if (depth == 0) return index;
    }
    return text.length;
  }

  /// A PEM block holds its secret between its two marker lines.
  int _pemBlock(int index) {
    final label = index + 11;
    final close = text.indexOf('-----', label);
    if (close < 0 || !keys.matches(text.substring(label, close))) return label;
    final body = close + 5;
    final end = text.indexOf('-----END', body);
    return _replace(body, end < 0 ? text.length : end, secretMask);
  }

  int _pemEnd(int start) {
    final end = text.indexOf('-----END', start);
    return end < 0 ? text.length : _find(_lineEnd, end);
  }

  /// Masks the user and password of `scheme://user:password@host` and the
  /// password of `user:password@host`.
  int _address(int index) {
    final last = text
        .substring(index, _find(_addressEnd, index))
        .lastIndexOf('@');
    final at = index + last;
    final isUrl = _addressStart >= 0;
    final start = isUrl ? _addressStart : _firstColon + 1;
    if (start == 0 || start >= at) return at + 1;
    final isSecret = isUrl
        ? _userInfo.matchAsPrefix(text.substring(start, at)) != null
        : !text.startsWith('mailto', _firstColon < 6 ? 0 : _firstColon - 6);
    return isSecret ? _replace(start, at, secretMask) + 1 : at + 1;
  }
}
