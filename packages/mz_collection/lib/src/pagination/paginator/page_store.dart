part of '../../../pagination.dart';

/// A growable, listenable store of paginated items.
///
/// Owned by a [Paginator]: each successful [Paginator.onComplete]
/// appends (or prepends, for leading-edge fetches) the response's
/// items into this store and notifies listeners. UI bound to the
/// store via [addListener] rebuilds when the contents
/// change.
///
/// {@tool snippet}
/// Read items in order with the standard [Iterable] API:
///
/// ```dart
/// final store = PageStore<User>()
///   ..addResponse(
///     PageResponse(items: [user1, user2], nextToken: const EndToken()),
///   );
/// for (final user in store.items) {
///   print(user.name);
/// }
/// ```
/// {@end-tool}
class PageStore<T> with ChangeListenable {
  final _items = <T>[];
  late final Iterable<T> _view = UnmodifiableListView(_items);
  bool _disposed = false;

  @override
  void addListener(ChangeListener listener) {
    if (isDisposed) return;
    super.addListener(listener);
  }

  /// Notifies all registered listeners that this store has changed.
  ///
  /// Useful after mutating with `isDirty: false` to deliver a single
  /// notification when bulk updates finish. Ignored after [dispose].
  void notifyListeners() => notifyChanged();

  /// Adds [response]'s items to the store.
  ///
  /// By default the items are appended to the end. Pass `prepend:
  /// true` (used internally for [PaginationEdge.leading] responses)
  /// to insert at the start instead.
  ///
  /// Pass `isDirty: false` to suppress the change notification — the
  /// items are still added, but listeners aren't called. Used during
  /// bulk seeding when the caller will notify once at the end.
  ///
  /// [key] is reserved for future per-key storage and has no effect
  /// today.
  void addResponse(
    PageResponse<T> response, {
    bool prepend = false,
    String? key,
    bool isDirty = true,
  }) {
    if (isDisposed) return;
    prepend
        ? _items.insertAll(0, response.items)
        : _items.addAll(response.items);
    if (isDirty) {
      notifyListeners();
    }
  }

  /// Removes all items from the store.
  ///
  /// Pass `isDirty: false` to suppress the change notification (e.g.,
  /// when the caller will follow up with [addResponse] in the same
  /// turn and only wants listeners to fire after the full transition).
  @mustCallSuper
  void clear({bool isDirty = true}) {
    if (isDisposed) return;
    _items.clear();
    if (isDirty) notifyListeners();
  }

  /// Releases direct entities without notifying retired listeners.
  ///
  /// Closed stores remain readable as empty; late responses cannot repopulate
  /// them. A paginator only closes a store it created itself.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _items.clear();
    super.dispose();
    close();
  }

  /// Total number of items currently in the store.
  int get itemCount => _items.length;

  /// Whether the store contains no items.
  bool get isEmpty => _items.isEmpty;

  /// Whether the store contains at least one item.
  bool get isNotEmpty => !isEmpty;

  /// Read-only [Iterable] view of the items in insertion order
  /// (with [addResponse] prepends honoured). The view reflects later changes.
  /// Copy with `toList()` when iteration must survive mutations across awaits.
  Iterable<T> get items => _view;
}
