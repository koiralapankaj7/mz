part of '../../../pagination.dart';

/// A growable, listenable store of paginated items.
///
/// Owned by a [Paginator]: each successful [Paginator.onComplete] appends (or
/// prepends, for leading-edge fetches) the response's items into this store
/// and notifies listeners. Listeners registered via [addListener] are notified
/// whenever the stored items change.
///
/// ```dart
/// final store = PageStore<String>()
///   ..addResponse(
///     const PageResponse(items: ['a', 'b'], nextToken: EndToken()),
///   );
/// for (final item in store.items) {
///   print(item);
/// }
/// ```
///
/// See also:
///
/// * [Paginator], which manages loading state and writes pages into a
///   [PageStore].
/// * [PageResponse], which supplies items to [addResponse].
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
  /// [prepend] defaults to `false` (appending to the end); when `true` (used
  /// for [PaginationEdge.leading] responses), items are inserted at the start
  /// instead.
  ///
  /// [isDirty] defaults to `true`. When `false`, items are still added without
  /// notifying listeners, allowing bulk seeding followed by a single
  /// [notifyListeners] call.
  ///
  /// [key] is reserved for future per-key storage and currently has no effect.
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
  /// [isDirty] defaults to `true`. When `false`, listeners are not notified
  /// immediately (for example, when followed by [addResponse] in the same
  /// turn).
  @mustCallSuper
  void clear({bool isDirty = true}) {
    if (isDisposed) return;
    _items.clear();
    if (isDirty) notifyListeners();
  }

  /// Permanently closes this store via [close] and releases stored items
  /// without notifying listeners.
  ///
  /// Idempotent when called more than once; disposed stores remain readable as
  /// empty and ignore subsequent [addResponse] or [clear] calls. A [Paginator]
  /// disposes only a store it created itself.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _items.clear();
    super.dispose();
    close();
  }

  /// The number of items currently stored.
  int get itemCount => _items.length;

  /// Whether the store contains no items.
  bool get isEmpty => _items.isEmpty;

  /// Whether the store contains at least one item.
  bool get isNotEmpty => !isEmpty;

  /// A read-only [Iterable] view of the stored items in insertion order
  /// (honoring [addResponse] prepends).
  ///
  /// The returned view reflects subsequent mutations. Callers iterating across
  /// asynchronous gaps should copy it with `toList()`.
  Iterable<T> get items => _view;
}
