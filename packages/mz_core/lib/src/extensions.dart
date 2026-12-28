/// Flutter-independent collection, numeric and text utilities.
library;

import 'dart:collection';

/// Extension methods for [Iterable] providing utility operations.
extension IterableMZX<T> on Iterable<T> {
  /// Converts this iterable into a map where keys are indices.
  ///
  /// The [value] function is called for each index to generate the map value.
  Map<int, V> toIndexedMap<V>(V Function(int index) value) {
    final map = <int, V>{};
    var index = 0;
    for (final _ in this) {
      map[index] = value(index);
      index++;
    }
    return map;
  }

  /// Converts this iterable into a map using the provided [value] function.
  ///
  /// If multiple elements produce the same key, the last one wins.
  Map<K, V> toMap<K, V>(MapEntry<K, V> Function(T e) value) {
    final map = <K, V>{};
    for (final element in this) {
      final entry = value(element);
      map[entry.key] = entry.value;
    }
    return map;
  }

  /// Finds the first element matching [test] and returns it with its index.
  ///
  /// Returns `(index, element)` for the first match, or `null` if none matches.
  (int, T)? firstWhereWithIndexOrNull(bool Function(T e) test) {
    var index = 0;
    for (final element in this) {
      if (test(element)) return (index, element);
      index++;
    }
    return null;
  }

  /// Returns the index of the first occurrence of [value], starting at [start].
  ///
  /// [start] defaults to `0`; negative values are clamped to `0`.
  /// Uses `element == value` matching Dart's [List.indexOf] convention.
  /// Returns `-1` if [value] is not found.
  int indexOf(Object? value, [int start = 0]) {
    final effectiveStart = start < 0 ? 0 : start;
    var index = 0;
    for (final element in this) {
      if (index >= effectiveStart && element == value) {
        return index;
      }
      index++;
    }
    return -1;
  }
}

/// Extension methods for [List] providing conditional removal, replacement,
/// and bulk mutation operations.
extension ListMZX<T> on List<T> {
  /// Removes the first element matching [test] and returns it.
  ///
  /// Returns `null` if no matching element is found.
  T? removeFirstWhere(bool Function(T e) test) {
    for (var i = 0; i < length; i++) {
      if (test(this[i])) {
        return removeAt(i);
      }
    }
    return null;
  }

  /// Removes the first element matching [test] and returns it with its index.
  ///
  /// Returns a [MapEntry] of `(index, element)`, or `null` if not found.
  MapEntry<int, T>? removeFirstWhere1(bool Function(T e) test) {
    for (var i = 0; i < length; i++) {
      if (test(this[i])) {
        return MapEntry(i, removeAt(i));
      }
    }
    return null;
  }

  /// Replaces the first element where [test] returns a non-null value.
  ///
  /// Returns the index of the replaced element, or `-1` if none matched.
  int replaceFirst(T? Function(T e) test) {
    for (var i = 0; i < length; i++) {
      final res = test(this[i]);
      if (res != null) {
        this[i] = res;
        return i;
      }
    }
    return -1;
  }

  /// Replaces or adds elements from [items] to this list.
  ///
  /// For each item in [items], if an equal element exists in this list,
  /// its first occurrence is replaced; otherwise the item is appended.
  ///
  /// Snapshots [items] once before modifying this list, so aliased and lazy
  /// inputs are safe. Runs in O(n + m) time for hashable elements.
  void replaceAll(Iterable<T> items) {
    final input = items.toList(growable: false);
    if (input.isEmpty) return;
    final firstIndex = HashMap<T, int>();
    for (var i = 0; i < length; i++) {
      firstIndex.putIfAbsent(this[i], () => i);
    }
    for (final value in input) {
      final index = firstIndex[value];
      if (index != null) {
        this[index] = value;
      } else {
        final newIndex = length;
        add(value);
        firstIndex[value] = newIndex;
      }
    }
  }

  /// Removes occurrences of [items] from this list in a single compaction pass.
  ///
  /// By default (`firstOccurrences: true`), removes one occurrence per
  /// occurrence in [items]. When [firstOccurrences] is `false`, every
  /// occurrence of each item in [items] is removed.
  ///
  /// Snapshots [items] once before removal so aliased and lazy inputs are safe.
  /// Preserves survivor order and does not write unmodifiable storage when no
  /// element matches. Runs in O(n + m) time for hashable elements.
  void removeAll(Iterable<T> items, {bool firstOccurrences = true}) {
    final input = items.toList(growable: false);
    if (input.isEmpty || isEmpty) return;
    if (firstOccurrences) {
      final counts = HashMap<T, int>();
      for (final item in input) {
        counts[item] = (counts[item] ?? 0) + 1;
      }
      if (!any(counts.containsKey)) return;
      removeWhere((element) {
        final remaining = counts[element];
        if (remaining == null || remaining == 0) return false;
        counts[element] = remaining - 1;
        return true;
      });
    } else {
      final toRemove = HashSet<T>.of(input);
      if (!any(toRemove.contains)) return;
      removeWhere(toRemove.contains);
    }
  }
}

/// Extension methods for [Set] providing lookup-and-remove operations.
extension SetMZX<T> on Set<T> {
  /// Removes an element from the set and returns the stored equal element.
  ///
  /// Returns `null` if the element is not in the set (or if `null` itself was
  /// stored and removed).
  T? removeAndReturn(T element) {
    final found = lookup(element);
    if (found != null) {
      remove(element);
      return found;
    }
    if (element == null && contains(null)) {
      remove(null);
    }
    return null;
  }
}

/// Extension methods for [int] providing range map construction.
extension IntMZX on int {
  /// Creates a map with keys from this int to [index] (inclusive), filled with
  /// [value] (shared by reference across all keys).
  ///
  /// Returns an empty map if `this > index`. Safe at integer upper bounds.
  Map<int, T> fillTo<T>(int index, T value) {
    final map = <int, T>{};
    if (this > index) return map;
    for (var i = this; ; i++) {
      map[i] = value;
      if (i == index) break;
    }
    return map;
  }
}

/// Extension methods for [num] providing formatting utilities.
extension NumMZX on num {
  /// Converts this number to a string with adaptive decimal precision.
  ///
  /// Validates that [fractionDigits] is in `[0, 20]` (matching
  /// [num.toStringAsFixed]). If the number is finite with no fractional part,
  /// returns it with 1 decimal place; otherwise returns
  /// `toStringAsFixed(fractionDigits)`.
  String toStringAsFixedFloor(int fractionDigits) {
    RangeError.checkValueInInterval(fractionDigits, 0, 20, 'fractionDigits');
    if (isFinite && this % 1 == 0) {
      return toStringAsFixed(1);
    }
    return toStringAsFixed(fractionDigits);
  }
}

/// Extension methods for [String] providing text transformation utilities.
extension StringMZX on String {
  /// Converts this string to capitalized words format.
  ///
  /// Splits camelCase, PascalCase, snake_case, and kebab-case strings into
  /// separate words, then capitalizes the first Unicode scalar of each word
  /// while lowercasing the rest. Acronym runs stay grouped until the final
  /// capital before a lowercase letter.
  String toCapitalizedWords() {
    if (isEmpty) return this;

    final words = replaceAllMapped(
      _wordBoundary,
      (m) => ' ${m[0]}',
    ).replaceAll(_separators, ' ').trim().split(_whitespace);

    return words.map(_capitalizeWord).join(' ');
  }

  static String _capitalizeWord(String word) {
    if (word.isEmpty) return '';
    final firstLen = word.runes.first > 0xFFFF ? 2 : 1;
    return word.substring(0, firstLen).toUpperCase() +
        word.substring(firstLen).toLowerCase();
  }

  // A capital after a lowercase letter or digit, or the last capital of an
  // acronym followed by a lowercase letter.
  static final _wordBoundary = RegExp(
    r'(?<=[\p{Ll}\p{Nd}])\p{Lu}|(?<=\p{Lu})\p{Lu}(?=\p{Ll})',
    unicode: true,
  );
  static final _separators = RegExp('[-_]');
  static final _whitespace = RegExp(r'\s+');
}

/// Creates a growable list with generated values between source elements.
///
/// Source values are snapshotted once before any separator callback. Callbacks
/// run from highest preceding index to lowest (`length - 2` down to `0`).
/// Returned values stay in source order; source storage is never mutated.
List<T> withSeparators<T>(Iterable<T> source, T Function(int index) separator) {
  final values = source.toList(growable: false);
  if (values.isEmpty) return <T>[];
  if (values.length == 1) return <T>[values.first];
  final result = List<T>.filled(
    values.length * 2 - 1,
    values.first,
    growable: true,
  );
  for (var index = 0; index < values.length; index++) {
    result[index * 2] = values[index];
  }
  for (var index = values.length - 2; index >= 0; index--) {
    result[index * 2 + 1] = separator(index);
  }
  return result;
}
