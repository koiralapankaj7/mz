// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// How the snapshots are written to and read from the query of a URL.
///
/// The value of a parameter is a list, with a comma between its parts. A router
/// that takes a query apart and writes it again decodes and encodes each value
/// as a whole, so an encoded comma can be one that divides. What is no divider
/// has a backslash before it, which a router keeps.
library;

/// Extracts parameters from [query] with decoded names and still-encoded
/// values.
///
/// Parameter names that are not properly percent-encoded are skipped. When a
/// name appears more than once, the last value wins, matching
/// [Uri.splitQueryString].
Map<String, String> rawQueryParameters(String query) {
  final params = <String, String>{};
  if (query.isEmpty) return params;
  for (final pair in query.split('&')) {
    if (pair.isEmpty) continue;
    final separator = pair.indexOf('=');
    final rawKey = separator < 0 ? pair : pair.substring(0, separator);
    final key = decodeQueryPart(rawKey);
    if (key == null || key.isEmpty) continue;
    params[key] = separator < 0 ? '' : pair.substring(separator + 1);
  }
  return params;
}

/// Decodes one percent-encoded [part] of a query parameter, or returns `null`
/// when [part] is not properly encoded.
String? decodeQueryPart(String part) {
  if (!_wellFormed.hasMatch(part)) return null;
  try {
    return Uri.decodeQueryComponent(part);
  } on FormatException {
    return null;
  }
}

// ASCII text whose every `%` starts a two-digit hex escape.
// Uri.decodeQueryComponent rejects raw non-ASCII with an ArgumentError.
final _wellFormed = RegExp(r'^(?:[\x00-\x24\x26-\x7F]|%[0-9A-Fa-f]{2})*$');

/// Writes [parts] as the value of a query parameter, see [readQueryList].
///
/// A colon stays as it is: a query can hold one.
String writeQueryList(Iterable<String?> parts) => [
  for (final part in parts)
    Uri.encodeComponent(
      part == null ? _null : _escape(part),
    ).replaceAll('%3A', ':'),
].join(',');

/// Reads the still-encoded [value] of a query parameter that [writeQueryList]
/// wrote, also when a router has written it again.
///
/// Parts that are not properly percent-encoded are left out.
List<String?> readQueryList(String value) {
  final parts = value.split(',').map(decodeQueryPart).nonNulls;
  // Where a comma is as it was written, an encoded one never divides: version
  // 0.1 had no backslash before it.
  final texts = value.contains(',') ? parts : parts.expand(_split);
  return [
    for (final text in texts)
      if (text == _null) null else _unescape(text),
  ];
}

const _null = r'\0';

String _escape(String part) =>
    part.replaceAllMapped(RegExp(r'[\\,]'), (char) => '\\${char[0]}');

String _unescape(String text) =>
    text.replaceAllMapped(RegExp(r'\\([\\,])'), (char) => char[1]!);

// The parts of a decoded [list], with their backslashes.
Iterable<String> _split(String list) sync* {
  var start = 0;
  for (var i = 0; i < list.length; i++) {
    if (list[i] == r'\') {
      i++;
    } else if (list[i] == ',') {
      yield list.substring(start, i);
      start = i + 1;
    }
  }
  yield list.substring(start);
}
