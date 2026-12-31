import 'dart:collection';

/// A copy of [value] that holds only what JSON can hold, whatever [value] is.
///
/// Times are written in ISO 8601, enums by name, and an object as its `toJson`
/// or else its text. A container or an object inside itself becomes
/// `[Circular]`. What throws when it is read becomes the name of its type, so
/// no value can keep the rest of its log entry from being written.
Object? logValueOf(Object? value) =>
    _copyOf(value, HashSet.identity(), (value) => (value as dynamic).toJson());

/// The text of [value]. When it throws, that of all it holds, with the name of
/// its type for each object that throws.
String logTextOf(Object? value) {
  try {
    return value.toString();
  } on Object {
    return '${_copyOf(value, HashSet.identity(), _ownTextOf)}';
  }
}

/// The result of an event as metadata, `{data: result}`.
///
/// A text log shows its `toString`, which can leave out what `toJson` has.
final class ResultMetadata extends UnmodifiableMapBase<String, dynamic> {
  /// Holds [_data], with a text of its own when it is a copy.
  const ResultMetadata(this._data, [this._text]);

  final Object? _data;
  final String? _text;

  /// What the result shows in a text log.
  String get text => _text ?? logTextOf(_data);

  /// What the result is in a JSON log.
  Map<String, Object?> toJson() => {'data': logValueOf(_data)};

  @override
  Object? operator [](Object? key) => key == 'data' ? _data : null;

  @override
  Iterable<String> get keys => const ['data'];

  @override
  String toString() => '{data: $text}';
}

Object? _copyOf(
  Object? value,
  HashSet<Object> parents,
  Object? Function(Object value) contentOf,
) {
  if (value == null || value is String || value is bool) return value;
  if (value is num) return value.isFinite ? value : value.toString();
  if (value is DateTime) return value.toIso8601String();
  if (value is Enum) return value.name;
  if (value is Duration || value is Uri) return value.toString();
  if (!parents.add(value)) return '[Circular]';
  try {
    return switch (value) {
      Map() => <String, Object?>{
        for (final MapEntry(:key, :value) in value.entries)
          _ownTextOf(key): _copyOf(value, parents, contentOf),
      },
      Iterable() => <Object?>[
        for (final item in value) _copyOf(item, parents, contentOf),
      ],
      _ => _copyOf(contentOf(value), parents, contentOf),
    };
  } on Object {
    return _ownTextOf(value);
  } finally {
    parents.remove(value);
  }
}

String _ownTextOf(Object? value) {
  try {
    return value.toString();
  } on Object {
    return Error.safeToString(value);
  }
}
