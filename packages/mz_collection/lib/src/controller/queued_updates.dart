/// The updates of items that wait to be applied together.
library;

import 'package:meta/meta.dart';

import '../utils/list_utils.dart';

/// The updates that arrive faster than they can be shown, the latest one of
/// each item, until they are taken, and who is told that there are some.
@internal
final class QueuedUpdates<T> {
  // The latest update of each key; null until the first one.
  Map<String, T>? _items;

  // The emptied map of the last flush, reused by the next update.
  Map<String, T>? _spare;

  bool _isClosed = false;

  /// Called when an update is added while there is none ([requestFlush]).
  final flushRequestListeners = <void Function()>[];

  /// Whether they were to be applied while the structure was built in slices:
  /// they wait for its end.
  bool waitsForRebuild = false;

  /// The number of items with an update.
  int get length => _items?.length ?? 0;

  /// Adds [item] as the update of [key], unless [revisionOf] says that the one
  /// there is newer. Returns whether there was none for any key, which makes it
  /// time for [requestFlush].
  bool add(
    String key,
    T item,
    Comparable<Object?> Function(T item)? revisionOf,
  ) {
    final items = _items ??= _spare ?? <String, T>{};
    _spare = null;
    final isFirst = items.isEmpty;
    if (revisionOf != null &&
        items.containsKey(key) &&
        revisionOf(item).compareTo(revisionOf(items[key] as T)) < 0) {
      return isFirst;
    }
    items[key] = item;
    return isFirst;
  }

  /// Asks the listeners to have the updates applied.
  void requestFlush() =>
      callEach(flushRequestListeners, (listener) => listener());

  /// Returns the updates and leaves none. Give the map to [recycle] afterwards.
  Map<String, T> take() {
    final items = _items ?? <String, T>{};
    _items = null;
    return items;
  }

  /// Empties [taken] for the next updates.
  void recycle(Map<String, T> taken) {
    taken.clear();
    if (!_isClosed) _spare = taken;
  }

  /// Drops the updates and the listeners.
  void close() {
    _isClosed = true;
    _items = null;
    _spare = null;
    flushRequestListeners.clear();
  }
}
