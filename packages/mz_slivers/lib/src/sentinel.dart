import 'package:flutter/foundation.dart';

/// Sentinel used by `copyWith` methods to distinguish an omitted optional
/// parameter from an explicit `null`.
@internal
const Object mzUnset = Object();

/// Resolves an optional `copyWith` parameter against [current] using [mzUnset].
@internal
T? mzOpt<T>(Object? value, T? current) =>
    identical(value, mzUnset) ? current : value as T?;
