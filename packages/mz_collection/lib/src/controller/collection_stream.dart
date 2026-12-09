// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Stream events applied to a [CollectionController] via
/// [CollectionController.bindEvents].
///
/// @docImport 'collection_controller.dart';
library;

import 'package:meta/meta.dart';

/// Sealed action emitted by a reactive repository, database change feed, or
/// WebSocket stream and applied to a [CollectionController] via
/// [CollectionController.bindEvents].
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
///
/// See also:
///
/// * [CollectionController.bindEvents], which consumes a stream of these
///   events.
/// * [CollectionController.bindStream], which binds a stream of full item
///   snapshots directly.
@immutable
sealed class CollectionStreamEvent<T> {
  /// Creates a [CollectionStreamEvent] for const subclasses.
  const CollectionStreamEvent();
}

/// A [CollectionStreamEvent] that replaces the collection contents with
/// [items].
///
/// When [diff] is `false` (the default), replaces items in the exact emitted
/// order via [CollectionController.replaceAll]. When [diff] is `true`, diffs
/// by key and patches incrementally via [CollectionController.applyDiff],
/// preserving expansion state.
final class CollectionStreamReplace<T> extends CollectionStreamEvent<T> {
  /// Creates a [CollectionStreamReplace] event containing [items].
  const CollectionStreamReplace(this.items, {this.diff = false});

  /// Full snapshot of items to apply.
  final Iterable<T> items;

  /// Whether to diff [items] by key instead of replacing the entire list.
  ///
  /// Defaults to `false`.
  final bool diff;
}

/// A [CollectionStreamEvent] that inserts new items or updates existing items
/// by key.
final class CollectionStreamUpsert<T> extends CollectionStreamEvent<T> {
  /// Creates a [CollectionStreamUpsert] event for [items].
  const CollectionStreamUpsert(this.items);

  /// Items to insert or update in the collection.
  final Iterable<T> items;
}

/// A [CollectionStreamEvent] that removes items matching [keys].
final class CollectionStreamRemove<T> extends CollectionStreamEvent<T> {
  /// Creates a [CollectionStreamRemove] event for [keys].
  const CollectionStreamRemove(this.keys);

  /// Keys of items to remove from the collection.
  final Iterable<String> keys;
}

/// A [CollectionStreamEvent] that applies both [upsert] and [remove] deltas in
/// a single atomic batch.
final class CollectionStreamDiff<T> extends CollectionStreamEvent<T> {
  /// Creates a [CollectionStreamDiff] event with [upsert] items and [remove]
  /// keys.
  const CollectionStreamDiff({
    this.upsert = const [],
    this.remove = const [],
  });

  /// Items to insert or update.
  ///
  /// Defaults to an empty list.
  final Iterable<T> upsert;

  /// Keys of items to remove.
  ///
  /// Defaults to an empty list.
  final Iterable<String> remove;
}

/// A [CollectionStreamEvent] that clears all items from the collection.
final class CollectionStreamClear<T> extends CollectionStreamEvent<T> {
  /// Creates a [CollectionStreamClear] event.
  const CollectionStreamClear();
}
