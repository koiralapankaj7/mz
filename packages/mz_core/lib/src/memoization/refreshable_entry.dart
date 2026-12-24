/// An entry of a cache whose place a refresh can take before it has ended.
///
/// A refresh that fails leaves the cache as if it had never begun. So it holds
/// on to the entry it took the place of, which can still get its own value,
/// until it has a value itself.
abstract base class RefreshableEntry<E extends RefreshableEntry<E>> {
  E? _replaced;
  E? _refresh;

  /// Whether this counts again when the refresh of it fails.
  bool get isReplaced => identical(_refresh?._replaced, this);

  /// This is a refresh of [entry].
  void replace(E? entry) {
    _replaced = entry;
    entry?._refresh = this as E;
  }

  /// This has a value, so that no older one counts again.
  void dropReplaced() => _replaced = null;

  /// This has failed. Returns the entry that counts in its place, if there is
  /// one, for this cache or for the refresh of this.
  E? leave() {
    final before = _replaced;
    if (isReplaced) _refresh!._replaced = before;
    before?._refresh = _refresh;
    _replaced = null;
    return before;
  }
}
