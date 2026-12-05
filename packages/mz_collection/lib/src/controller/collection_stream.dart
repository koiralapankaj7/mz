// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Stream events applied to a `CollectionController` via
/// `CollectionController.bindEvents`.
library;

import 'package:meta/meta.dart';

/// An action emitted by a reactive repository, database change feed, or
/// WebSocket stream and applied to a `CollectionController` via `bindEvents`.
///
/// ```dart
/// controller.bindEvents(
///   repo.actionStream.map((event) => switch (event) {
///     ItemsLoaded(:final items) => CollectionStreamReplace(items),
///     ItemSaved(:final item) => CollectionStreamUpsert([item]),
///     ItemDeleted(:final id) => CollectionStreamRemove([id]),
///     ItemsSynced(:final up, :final del) =>
///       CollectionStreamDiff(upsert: up, remove: del),
///     Cleared() => const CollectionStreamClear(),
///   }),
///   coalesce: const Duration(milliseconds: 8),
/// );
/// ```
@immutable
sealed class CollectionStreamEvent<T> {
  const CollectionStreamEvent();
}

/// Replaces the collection contents with [items].
///
/// When [diff] is `false` (default), replaces items in the exact emitted
/// order (`replaceAll`). When [diff] is `true`, diffs by key and patches
/// incrementally (`applyDiff`), preserving expansion and scroll position.
final class CollectionStreamReplace<T> extends CollectionStreamEvent<T> {
  /// Creates a replace event with [items].
  const CollectionStreamReplace(this.items, {this.diff = false});

  /// The full snapshot of items.
  final Iterable<T> items;

  /// Whether to diff [items] by key instead of replacing the entire list.
  final bool diff;
}

/// Inserts new items or updates existing items by key.
final class CollectionStreamUpsert<T> extends CollectionStreamEvent<T> {
  /// Creates an upsert event for [items].
  const CollectionStreamUpsert(this.items);

  /// Items to insert or update.
  final Iterable<T> items;
}

/// Removes items matching [keys].
final class CollectionStreamRemove<T> extends CollectionStreamEvent<T> {
  /// Creates a remove event for [keys].
  const CollectionStreamRemove(this.keys);

  /// Keys of items to remove.
  final Iterable<String> keys;
}

/// Applies both upserts and removals in a single atomic step.
final class CollectionStreamDiff<T> extends CollectionStreamEvent<T> {
  /// Creates a diff event with [upsert] items and [remove] keys.
  const CollectionStreamDiff({
    this.upsert = const [],
    this.remove = const [],
  });

  /// Items to insert or update.
  final Iterable<T> upsert;

  /// Keys of items to remove.
  final Iterable<String> remove;
}

/// Clears all items from the collection.
final class CollectionStreamClear<T> extends CollectionStreamEvent<T> {
  /// Creates a clear event.
  const CollectionStreamClear();
}
