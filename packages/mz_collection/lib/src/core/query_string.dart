// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Query-string parsing shared by the snapshot `fromQueryString` factories.
///
/// The snapshots encode each id, key or value with [Uri.encodeComponent]
/// and join them with `,` (and `:` for sort directions). Decoding the whole
/// parameter first, as [Uri.splitQueryString] does, turns an encoded `,`
/// back into a separator and an encoded `%` into a malformed escape, so the
/// parameters are split here first and each part is decoded on its own.
library;

/// The parameters of [query] with decoded names and still-encoded values.
///
/// A name that is not properly encoded is skipped. A repeated name keeps
/// its last value, as in [Uri.splitQueryString].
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

/// Decodes one encoded part of a query parameter, or returns null when it
/// is not properly encoded.
String? decodeQueryPart(String part) {
  if (!_wellFormed.hasMatch(part)) return null;
  try {
    return Uri.decodeQueryComponent(part);
  } on FormatException {
    return null;
  }
}

/// ASCII text whose every `%` starts a two-digit hex escape.
/// [Uri.decodeQueryComponent] rejects raw non-ASCII with an [ArgumentError].
final _wellFormed = RegExp(r'^(?:[\x00-\x24\x26-\x7F]|%[0-9A-Fa-f]{2})*$');

/// The comma-separated parts of a still-encoded [value], each decoded;
/// parts that are not properly encoded are skipped.
List<String> decodeQueryList(String value) => [
  for (final part in value.split(',')) ?decodeQueryPart(part),
];
