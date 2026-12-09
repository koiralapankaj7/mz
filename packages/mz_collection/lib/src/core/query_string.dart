// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Query-string parsing helpers shared by snapshot `fromQueryString`
/// factories.
///
/// Snapshot encoders encode each ID, key, or value with [Uri.encodeComponent]
/// and join them with `,` (and `:` for sort directions). Because
/// [Uri.splitQueryString] decodes the entire parameter value up front—turning
/// an encoded `,` back into a separator and an encoded `%` into a malformed
/// escape—these helpers split raw parameters first and decode each part
/// individually.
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

/// Splits a still-encoded comma-separated [value] and decodes each part.
///
/// Parts that are not properly percent-encoded are omitted from the returned
/// list.
List<String> decodeQueryList(String value) => [
  for (final part in value.split(',')) ?decodeQueryPart(part),
];
