// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Incremental cell-text search across items and fields via [CellSearch].
library;

import 'dart:collection';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../controller/collection_controller.dart';
import '../core/core.dart';

/// A cell whose formatted text matched a [CellSearch] query.
@immutable
final class CellMatch {
  /// Creates a [CellMatch] for [field] of item [key] at row [index].
  const CellMatch({
    required this.index,
    required this.key,
    required this.field,
  });

  /// Zero-based position of the item among the searched rows.
  final int index;

  /// Stable key of the matching item.
  final String key;

  /// Identifier of the matching field (such as a column ID).
  final Object field;

  @override
  bool operator ==(Object other) =>
      other is CellMatch &&
      other.index == index &&
      other.key == key &&
      other.field == field;

  @override
  int get hashCode => Object.hash(index, key, field);

  @override
  String toString() => 'CellMatch($index, $key, $field)';
}

/// Half-open character range (`[start, end)`) of a query match inside cell
/// text.
typedef MatchRange = ({int start, int end});

/// Incremental find-in-grid search engine over formatted cell texts.
///
/// [search] collects every matching `(item, field)` cell in row-then-field
/// order, while [next] and [previous] cycle through [matches] with wraparound.
/// Supports plain-text substring matching (case-insensitive by default),
/// whole-word boundaries, and regular expressions.
///
/// Extracted cell texts are cached per item identity so incremental typing and
/// subsequent queries avoid re-reading unchanged items. Instances created via
/// [CellSearch.collection] subscribe to the collection and track inserts,
/// updates, removals, and sorts automatically; calling [dispose] detaches the
/// listener and clears cached text.
///
/// ```dart
/// final find = CellSearch<Order>.collection(
///   controller,
///   textOf: (order, field) => field == 'customer' ? order.customer : null,
/// )..search('acme', fields: const ['customer']);
/// final first = find.next();
/// find.dispose();
/// ```
///
/// See also:
///
/// * [CellMatch], which identifies each matching cell by row index, item key,
///   and field.
/// * [MatchRange], which [rangesIn] returns for highlighting matched
///   substrings.
class CellSearch<T> with ChangeListenable {
  /// Creates a [CellSearch] over the items returned by [rows] in iteration
  /// order.
  ///
  /// When items change externally, calling [refresh] re-scans replaced item
  /// objects; calling [invalidate] clears cached text for items mutated in
  /// place.
  CellSearch({
    required Iterable<T> Function() rows,
    required this.keyOf,
    required this.textOf,
  }) : _rows = rows,
       _collection = null;

  /// Creates a [CellSearch] subscribed to [collection]'s filtered items in
  /// their current display order.
  ///
  /// Tracks collection mutations incrementally. Calling [dispose] detaches
  /// from [collection] and releases cached text.
  CellSearch.collection(
    CollectionController<T> collection, {
    required this.textOf,
  }) : _rows = (() => collection.items),
       keyOf = collection.keyOf,
       _collection = collection,
       _serial = collection.changeSerial {
    collection.addChangeListener(_catchUp);
  }

  /// Callback that extracts the unique string key for an item.
  final String Function(T item) keyOf;

  /// Callback that returns the searchable display text for a given field of an
  /// item, or `null` when the cell has no text.
  final String? Function(T item, Object field) textOf;

  final Iterable<T> Function() _rows;
  final CollectionController<T>? _collection;

  // Collection change serial tracked by current matches.
  int _serial = 0;

  String _query = '';
  bool _caseSensitive = false;
  bool _wholeWord = false;
  bool _regex = false;
  List<Object> _fields = const [];

  // Map from field identifier to its index in _fields.
  final _fieldIndex = HashMap<Object, int>();
  int _limit = 10000;
  FormatException? _patternError;
  _Matcher? _matcher;
  bool _truncated = false;
  int _count = 0;

  // Text cache: one row slot per cached item (freed slots are recycled).
  int _capacity = 0;
  int _rowCount = 0;

  // Cached item and key (null when slot is free), indexed by row slot.
  List<T?> _items = [];
  List<String?> _keys = [];

  // Map from item key to cached row slot.
  final _rowOf = <String, int>{};
  final _freeRows = <int>[];

  // Field cache slot mapping and active field slot indices.
  final _slots = HashMap<Object, int>();
  List<int> _fieldSlots = const [];

  // Raw and case-folded texts per slot and row (_unread until fetched; _ascii
  // marks pure-ASCII strings folded on the fly).
  final _texts = <List<String?>>[];
  final _folded = <List<String?>>[];

  // Active raw and folded columns ordered to match _fields.
  List<List<String?>> _rawColumns = const [];
  List<List<String?>> _foldedColumns = const [];

  // Sentinel for an unread cell text entry.
  static const String _unread = '\u0000CellSearch.unread';

  // Sentinel for a pure-ASCII string whose raw text is folded on the fly.
  static const String _ascii = '\u0000CellSearch.ascii';

  // Cached row slots in the order last searched.
  List<int> _shown = const [];

  // Bitset of matched cells: bit (row * _fields.length + fieldIndex).
  Uint32List _hits = Uint32List(1);

  // Materialized match list; rebuilt lazily when _stale is true.
  _MatchList _matches = _MatchList.empty;
  bool _stale = false;

  // Whether cached texts were invalidated since the last full scan.
  bool _forgotten = false;

  // Active current match key/field and cached index into _matches.
  String? _currentKey;
  Object? _currentField;
  static const int _unknownIndex = -2;
  int _currentIndex = -1;

  /// Most recent search query string.
  String get query => _query;

  /// Whether the most recent search matched case-sensitively.
  bool get caseSensitive => _caseSensitive;

  /// Whether the most recent search restricted matches to whole words.
  bool get wholeWord => _wholeWord;

  /// Whether the most recent query was compiled as a regular expression.
  bool get regex => _regex;

  /// Unmodifiable list of fields searched by the most recent [search] call.
  List<Object> get fields => _fields;

  /// Parse error from an invalid regular-expression query, or `null` when
  /// valid or when [regex] is `false`.
  FormatException? get patternError => _patternError;

  /// Whether the most recent search stopped upon reaching its match `limit`.
  bool get truncated {
    _catchUpIfBehind();
    return _truncated;
  }

  /// Total number of currently matched cells.
  int get count {
    _catchUpIfBehind();
    if (_stale && (_collection?.hasMultiValueSections ?? false)) _reorder();
    return _count;
  }

  /// Unmodifiable list of matching cells in row-then-field order.
  List<CellMatch> get matches {
    _catchUpIfBehind();
    if (_stale) _reorder();
    return _matches;
  }

  /// Currently focused match, or `null` before [next] or [previous] is called
  /// or once that cell no longer matches.
  CellMatch? get current {
    final index = currentIndex;
    return index < 0 ? null : matches[index];
  }

  /// Zero-based index of [current] within [matches], or `-1` when no current
  /// match is active.
  int get currentIndex {
    final key = _currentKey;
    final field = _currentField;
    if (key == null || field == null) return -1;
    _catchUpIfBehind();
    if (_stale) _reorder();
    if (_currentIndex != _unknownIndex) return _currentIndex;
    if (!isMatch(key, field)) return _currentIndex = -1;
    final all = _matches;
    final fieldPlace = _fieldIndex[field]!;
    for (var i = 0; i < all.length; i++) {
      if (all.keys[i] == key && all.fieldAt(i) == fieldPlace) {
        return _currentIndex = i;
      }
    }
    return _currentIndex = -1;
  }

  /// Searches [fields] across all visible rows for [query], keeping at most
  /// [limit] matches.
  ///
  /// An empty [query] clears existing matches. When [caseSensitive] is `true`,
  /// letter casing must match; when [wholeWord] is `true`, matches cannot be
  /// adjacent to word characters; when [regex] is `true`, [query] is compiled
  /// as a [RegExp] (recording any [FormatException] in [patternError] and
  /// matching nothing). Always resets [current] to `null`. [limit] defaults to
  /// `10000`.
  ///
  /// **ReDoS caution:** Dart's [RegExp] uses a backtracking engine with no
  /// built-in per-match timeout. Patterns with nested quantifiers (such as
  /// `(a+)+$`) are rejected up front with a [FormatException] in
  /// [patternError] to avoid freezing the isolate; when accepting untrusted
  /// regular expressions, also consider bounding query complexity or length.
  void search(
    String query, {
    required Iterable<Object> fields,
    bool caseSensitive = false,
    bool wholeWord = false,
    bool regex = false,
    int limit = 10000,
  }) {
    ensureActive();
    RangeError.checkNotNegative(limit, 'limit');
    _catchUpIfBehind();
    final previous = _query;
    final searchFields = List<Object>.unmodifiable(fields);
    // The last matches are whole and current for these fields.
    final whole =
        _matcher != null &&
        !_truncated &&
        !_forgotten &&
        caseSensitive == _caseSensitive &&
        _sameFields(_fields, searchFields);
    // The same search again, or typing on: a plain query that contains
    // the last one matches only cells that matched it.
    final same =
        whole &&
        query == previous &&
        regex == _regex &&
        wholeWord == _wholeWord &&
        limit == _limit;
    final narrow =
        whole &&
        !regex &&
        !wholeWord &&
        !_regex &&
        !_wholeWord &&
        query.isNotEmpty &&
        (caseSensitive
            ? query.contains(previous)
            : query.toLowerCase().contains(previous.toLowerCase()));
    final reuse = (same || narrow) && _sameRows();
    _query = query;
    _caseSensitive = caseSensitive;
    _wholeWord = wholeWord;
    _regex = regex;
    _limit = limit;
    _currentKey = null;
    _currentField = null;
    _currentIndex = -1;
    if (same && reuse) {
      notifyChanged();
      return;
    }
    if (!_sameFields(_fields, searchFields)) _setFields(searchFields);
    _patternError = null;
    _matcher = null;
    if (query.isNotEmpty) {
      try {
        _matcher = _Matcher(
          query,
          caseSensitive: caseSensitive,
          wholeWord: wholeWord,
          regex: regex,
        );
      } on FormatException catch (error) {
        _patternError = error;
      }
    }
    if (reuse && _matcher != null) {
      _narrow();
    } else {
      _scan();
    }
    notifyChanged();
  }

  /// Re-scans all rows using the current query and options.
  ///
  /// Preserves [current] if that cell still matches after the re-scan.
  void refresh() {
    ensureActive();
    _scan();
    notifyChanged();
  }

  /// Evicts cached cell texts for [keys] (or for every cached item when [keys]
  /// is `null`).
  ///
  /// Needed when items are mutated in place so a subsequent [refresh] re-reads
  /// their display text from [textOf].
  void invalidate([Iterable<String>? keys]) {
    if (keys == null) {
      for (var slot = 0; slot < _texts.length; slot++) {
        _texts[slot].fillRange(0, _rowCount, _unread);
        _folded[slot].fillRange(0, _rowCount, _unread);
      }
    } else {
      for (final key in keys) {
        if (_rowOf[key] case final row?) _forgetTexts(row);
      }
    }
    _forgotten = true;
  }

  /// Clears the active query, pattern error, current match, and match list.
  void clear() {
    ensureActive();
    if (_query.isEmpty && _count == 0) return;
    _query = '';
    _matcher = null;
    _patternError = null;
    _currentKey = null;
    _currentField = null;
    _currentIndex = -1;
    _clearMatches();
    notifyChanged();
  }

  /// Advances [current] to the next match (wrapping around) and returns it, or
  /// returns `null` when [matches] is empty.
  CellMatch? next() => _move(1);

  /// Moves [current] to the previous match (wrapping around) and returns it,
  /// or returns `null` when [matches] is empty.
  CellMatch? previous() => _move(-1);

  CellMatch? _move(int delta) {
    final all = matches;
    if (all.isEmpty) return null;
    final at = currentIndex;
    final index = at < 0
        ? (delta > 0 ? 0 : all.length - 1)
        : (at + delta) % all.length;
    final match = all[index];
    _currentKey = match.key;
    _currentField = match.field;
    _currentIndex = index;
    notifyChanged();
    return match;
  }

  /// Returns whether the cell for item [key] and [field] matched the active
  /// query.
  bool isMatch(String key, Object field) {
    _catchUpIfBehind();
    final row = _rowOf[key];
    final place = _fieldIndex[field];
    return row != null && place != null && _hit(row * _fields.length + place);
  }

  /// Returns whether the cell for item [key] and [field] is the [current]
  /// match.
  bool isCurrent(String key, Object field) =>
      _currentKey == key && _currentField == field && isMatch(key, field);

  /// Returns the ordered [MatchRange] spans matched by the active query inside
  /// [text], or an empty list when no query is active.
  List<MatchRange> rangesIn(String text) => _matcher?.ranges(text) ?? const [];

  bool _disposed = false;

  /// Permanently closes this search index via [close], detaches from the
  /// observed [CollectionController], clears all indexed cell caches and active
  /// match state, and removes all listeners.
  ///
  /// Idempotent when called more than once; the observed [CollectionController]
  /// remains open for its owner.
  @override
  void dispose() {
    if (!isDisposed) {
      close();
      return;
    }
    if (_disposed) return;
    _disposed = true;
    _collection?.removeChangeListener(_catchUp);
    _capacity = _rowCount = 0;
    _items = [];
    _keys = [];
    _rowOf.clear();
    _freeRows.clear();
    _texts.clear();
    _folded.clear();
    _rawColumns = _foldedColumns = const [];
    _shown = const [];
    _matcher = null;
    _currentKey = null;
    _currentField = null;
    _currentIndex = -1;
    _fields = const [];
    _fieldIndex.clear();
    _clearMatches();
    super.dispose();
  }

  void _setFields(List<Object> fields) {
    _fields = fields;
    _fieldIndex.clear();
    for (var f = 0; f < fields.length; f++) {
      _fieldIndex.putIfAbsent(fields[f], () => f);
    }
    _fieldSlots = [
      for (final field in fields)
        _slots.putIfAbsent(field, () {
          _texts.add(List<String?>.filled(_capacity, _unread));
          _folded.add(List<String?>.filled(_capacity, _unread));
          return _slots.length;
        }),
    ];
    _columns();
  }

  void _columns() {
    _rawColumns = [for (final slot in _fieldSlots) _texts[slot]];
    _foldedColumns = [for (final slot in _fieldSlots) _folded[slot]];
  }

  // Grows the backing row buffers to hold at least rows entries.
  void _reserve(int rows) {
    if (rows <= _capacity) return;
    final capacity = rows < 2 * _capacity ? 2 * _capacity : rows;
    List<E> grown<E>(List<E> list, E fill) =>
        List<E>.filled(capacity, fill)..setRange(0, _rowCount, list);
    _items = grown(_items, null);
    _keys = grown(_keys, null);
    for (var slot = 0; slot < _texts.length; slot++) {
      _texts[slot] = grown(_texts[slot], _unread);
      _folded[slot] = grown(_folded[slot], _unread);
    }
    _columns();
    _capacity = capacity;
    _hits = Uint32List(_hitWords)..setRange(0, _hits.length, _hits);
  }

  int get _hitWords => ((_capacity * _fields.length) >> 5) + 1;

  void _clearMatches() {
    _hits = Uint32List(_hitWords);
    _count = 0;
    _truncated = false;
    _matches = _MatchList.empty;
    _stale = false;
    _currentIndex = _unknownIndex;
  }

  bool _hit(int bit) => _hits[bit >> 5] & (1 << (bit & 31)) != 0;

  void _setHit(int bit) => _hits[bit >> 5] |= 1 << (bit & 31);

  void _clearHit(int bit) => _hits[bit >> 5] &= ~(1 << (bit & 31));

  // Reads and caches raw text for field slot f and row.
  String? _text(int f, int row) {
    final texts = _rawColumns[f];
    final text = texts[row];
    if (!identical(text, _unread)) return text;
    return texts[row] = textOf(_items[row] as T, _fields[f]);
  }

  // Returns case-folded text (or _ascii sentinel) for field slot f and row.
  String? _fold(int f, int row) {
    final folded = _foldedColumns[f];
    final fold = folded[row];
    if (!identical(fold, _unread)) return fold;
    final text = _text(f, row);
    return folded[row] = text == null
        ? null
        : _isAscii(text)
        ? _ascii
        : text.toLowerCase();
  }

  static bool _isAscii(String text) {
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) >= 0x80) return false;
    }
    return true;
  }

  // Tests whether matcher matches field slot f of row.
  bool _test(_Matcher matcher, int f, int row) {
    if (matcher.folds) {
      var folded = _foldedColumns[f][row];
      if (identical(folded, _unread)) folded = _fold(f, row);
      if (folded == null) return false;
      return identical(folded, _ascii)
          ? matcher.hasMatch(_rawColumns[f][row]!, fold: true)
          : matcher.hasMatch(folded, fold: false);
    }
    var text = _rawColumns[f][row];
    if (identical(text, _unread)) text = _text(f, row);
    return text != null && matcher.hasMatch(text, fold: false);
  }

  // Returns or allocates the cached row slot for item.
  int _rowFor(T item) {
    final key = keyOf(item);
    final row = _rowOf[key];
    if (row != null) {
      if (!identical(_items[row], item)) {
        _items[row] = item;
        _forgetTexts(row);
      }
      return row;
    }
    final int added;
    if (_freeRows.isNotEmpty) {
      added = _freeRows.removeLast();
    } else {
      if (_rowCount == _capacity) _reserve(_rowCount + 1);
      added = _rowCount++;
    }
    _items[added] = item;
    _keys[added] = key;
    return _rowOf[key] = added;
  }

  void _forgetTexts(int row) {
    for (var slot = 0; slot < _texts.length; slot++) {
      _texts[slot][row] = _unread;
      _folded[slot][row] = _unread;
    }
  }

  // Releases row back to the free list and clears its matches.
  void _freeRow(int row) {
    final width = _fields.length;
    for (var f = 0; f < width; f++) {
      if (_hit(row * width + f)) {
        _clearHit(row * width + f);
        _count--;
      }
    }
    _rowOf.remove(_keys[row]);
    _items[row] = null;
    _keys[row] = null;
    _forgetTexts(row);
    _freeRows.add(row);
  }

  // Returns whether visible rows match _shown in object identity and order.
  bool _sameRows() {
    if (_collection != null) {
      if (_stale) _reorder();
      return !_stale;
    }
    final shown = _shown;
    var index = 0;
    for (final item in _rows()) {
      if (index == shown.length ||
          _keys[shown[index]] == null ||
          !identical(_items[shown[index]], item)) {
        return false;
      }
      index++;
    }
    return index == shown.length;
  }

  // Scans every visible row in order using the text cache.
  void _scan() {
    _clearMatches();
    _forgotten = false;
    final matcher = _matcher;
    if (matcher == null) return;
    final rows = _rows();
    _reserve(_collection?.length ?? (rows is List<T> ? rows.length : 0));
    final width = _fields.length;
    final limit = _limit;
    final previous = _shown;
    final shown = <int>[];
    final cells = <int>[];
    final keys = <String>[];
    var index = 0;
    for (final item in rows) {
      var row = index < previous.length ? previous[index] : -1;
      if (row < 0 || _keys[row] == null || !identical(_items[row], item)) {
        row = _rowFor(item);
      }
      shown.add(row);
      for (var f = 0; f < width; f++) {
        if (!_test(matcher, f, row)) continue;
        if (cells.length == limit) {
          _truncated = true;
          break;
        }
        _setHit(row * width + f);
        cells.add(index * width + f);
        keys.add(_keys[row]!);
      }
      if (_truncated) break;
      index++;
    }
    _shown = shown;
    _count = cells.length;
    _matches = _MatchList(_fields, shown, cells, keys);
    // The cache keeps the rows read, and over a collection its other
    // items (a filter may show them again); cut short, the rest stay too.
    final cached = _rowOf.length;
    final collection = _collection;
    if (collection != null) {
      if (cached > collection.sourceItems.length) {
        for (var row = 0; row < _rowCount; row++) {
          final key = _keys[row];
          if (key != null && !collection.containsKey(key)) _freeRow(row);
        }
      }
    } else if (!_truncated && cached > shown.length) {
      final seen = Uint8List(_rowCount);
      for (final row in shown) {
        seen[row] = 1;
      }
      for (var row = 0; row < _rowCount; row++) {
        if (_keys[row] != null && seen[row] == 0) _freeRow(row);
      }
    }
  }

  // Narrows previous matches for an extended plain-text query.
  void _narrow() {
    final matcher = _matcher!;
    final width = _fields.length;
    final last = _matches;
    final shown = last.shown;
    final cells = <int>[];
    final keys = <String>[];
    final keptBits = <int>{};
    for (var i = 0; i < last.length; i++) {
      final cell = last.cells[i];
      final place = cell ~/ width;
      final f = cell - place * width;
      final row = shown[place];
      final bit = row * width + f;
      final hit = _test(matcher, f, row);
      if (hit && cells.length < _limit) {
        cells.add(cell);
        keys.add(last.keys[i]);
        keptBits.add(bit);
        continue;
      }
      if (hit) _truncated = true;
      if (!keptBits.contains(bit)) _clearHit(bit);
    }
    _count = cells.length;
    _matches = _MatchList(_fields, shown, cells, keys);
    _currentIndex = _unknownIndex;
  }

  // Rebuilds _matches in current row order after rows moved.
  void _reorder() {
    _stale = false;
    _currentIndex = _unknownIndex;
    if (_count == 0) {
      _matches = _MatchList.empty;
      return;
    }
    final width = _fields.length;
    final previous = _shown;
    final shown = <int>[];
    final cells = <int>[];
    final keys = <String>[];
    var index = 0;
    final limit = _limit;
    for (final item in _rows()) {
      var row = index < previous.length ? previous[index] : -1;
      if (row < 0 || _keys[row] == null || !identical(_items[row], item)) {
        final found = _rowOf[keyOf(item)];
        if (found == null || !identical(_items[found], item)) {
          // Not followed item by item: test every row.
          _scan();
          return;
        }
        row = found;
      }
      shown.add(row);
      final first = row * width;
      for (var f = 0; f < width; f++) {
        if (!_hit(first + f)) continue;
        if (cells.length == limit) {
          _truncated = true;
          break;
        }
        cells.add(index * width + f);
        keys.add(_keys[row]!);
      }
      if (_truncated) break;
      index++;
    }
    _shown = shown;
    _count = cells.length;
    _matches = _MatchList(_fields, shown, cells, keys);
  }

  // Re-tests item alone, optionally clearing cached texts when reread is true.
  bool _retest(T item, {required bool reread}) {
    final row = _rowFor(item);
    if (reread) _forgetTexts(row);
    final matcher = _matcher!;
    final width = _fields.length;
    var changed = false;
    for (var f = 0; f < width; f++) {
      final hit = _test(matcher, f, row);
      final bit = row * width + f;
      if (hit == _hit(bit)) continue;
      changed = true;
      if (hit) {
        _setHit(bit);
        _count++;
      } else {
        _clearHit(bit);
        _count--;
      }
    }
    return changed;
  }

  static bool _sameFields(List<Object>? a, List<Object> b) {
    if ((a?.length ?? 0) != b.length) return false;
    for (var i = 0; i < b.length; i++) {
      if (a![i] != b[i]) return false;
    }
    return true;
  }

  void _catchUpIfBehind() {
    if (_disposed) return;
    final collection = _collection;
    if (collection != null && collection.changeSerial != _serial) {
      _apply(collection);
    }
  }

  // Collection change listener applying deltas and notifying on match changes.
  void _catchUp() {
    final collection = _collection!;
    if (collection.changeSerial == _serial) return;
    if (_apply(collection)) notifyChanged();
  }

  // Applies collection deltas since _serial; returns whether matches changed.
  bool _apply(CollectionController<T> collection) {
    final changes = collection.changesSince(_serial);
    _serial = collection.changeSerial;
    if (_matcher == null) return false;
    if (changes == null) {
      _scan();
      return true;
    }
    final multiValue = collection.hasMultiValueSections;
    if (_truncated) {
      // When truncated at [_limit], handle in-place updates without rescanning
      // unless a match inside the truncated prefix was lost or gained, or
      // structural ordering/membership changed.
      var full = false;
      var changed = false;
      for (final change in changes) {
        switch (change) {
          case CollectionPagingChanged():
            break;
          case CollectionItemUpdated(replacement: (_, final Object? item))
              when item is T:
            final key = keyOf(item);
            final row = _rowOf[key];
            if (row == null) {
              // Row is past the truncated prefix: cannot alter the first
              // [_limit] matches.
              break;
            }
            if (_retest(item, reread: true)) {
              changed = true;
              if (_count != _limit) full = true;
            }
          default:
            full = true;
        }
        if (full) break;
      }
      if (full) {
        _scan();
        return true;
      }
      if (changed) {
        _stale = true;
        _currentIndex = _unknownIndex;
      }
      return changed;
    }
    var moved = false;
    var changed = false;
    var full = false;
    final removed = <String>{};
    for (final change in changes) {
      switch (change) {
        case CollectionRebuilt(cause: CollectionRebuildCause.sort):
        case CollectionSectionMoved():
          moved = true;
        case CollectionRebuilt(cause: CollectionRebuildCause.expansion):
        case CollectionExpansionChanged():
        case CollectionPagingChanged():
          break;
        case CollectionRebuilt():
          full = true;
        case CollectionItemRemoved(:final key?):
          if (multiValue) {
            full = true;
            break;
          }
          moved = true;
          removed.add(key);
          if (_rowOf[key] case final row?) {
            final width = _fields.length;
            for (var f = 0; f < width; f++) {
              if (!_hit(row * width + f)) continue;
              _clearHit(row * width + f);
              _count--;
              changed = true;
            }
          }
        case CollectionItemInserted(
              entry: (final Object? item,),
              :final isNew,
            )
            when item is T:
          if (multiValue) {
            full = true;
            break;
          }
          moved = true;
          removed.remove(keyOf(item));
          changed = _retest(item, reread: !isNew) || changed;
        case CollectionItemUpdated(replacement: (_, final Object? item))
            when item is T:
          final itemChanged = _retest(item, reread: true);
          if (itemChanged) {
            changed = true;
            if (multiValue) full = true;
          }
        case CollectionItemRemoved() ||
            CollectionItemInserted() ||
            CollectionItemUpdated():
          // Reported from outside the controller, without the item.
          full = true;
      }
      if (full) break;
    }
    if (full || _count > _limit) {
      _scan();
      return true;
    }
    // An item a filter hid stays in the cache: it may show again.
    for (final key in removed) {
      if (!collection.containsKey(key)) {
        if (_rowOf[key] case final row?) _freeRow(row);
      }
    }
    if (changed || moved) {
      _stale = true;
      _currentIndex = _unknownIndex;
    }
    return changed || moved;
  }
}

// Lazy unmodifiable ListBase<CellMatch> backed by packed cell indices and keys.
final class _MatchList extends ListBase<CellMatch> {
  _MatchList(this.fields, this.shown, this.cells, this.keys);

  static final empty = _MatchList(const [], const [], const [], const []);

  final List<Object> fields;

  // Searched row slots in row order.
  final List<int> shown;
  final List<int> cells;
  final List<String> keys;

  // Field index of match i.
  int fieldAt(int i) => cells[i] % fields.length;

  @override
  int get length => cells.length;

  @override
  set length(int value) => throw UnsupportedError('Unmodifiable list');

  @override
  CellMatch operator [](int index) => CellMatch(
    index: cells[index] ~/ fields.length,
    key: keys[index],
    field: fields[fieldAt(index)],
  );

  @override
  void operator []=(int index, CellMatch value) =>
      throw UnsupportedError('Unmodifiable list');
}

// Compiled search matcher for plain text or RegExp, with optional whole-word
// boundary checks.
final class _Matcher {
  _Matcher(
    String query, {
    required bool caseSensitive,
    required this.wholeWord,
    required bool regex,
  }) : _needle = regex || caseSensitive ? query : query.toLowerCase(),
       _lowers = !regex && !caseSensitive && _hasCase(query),
       _pattern = regex
           ? _compileSafeRegex(query, caseSensitive: caseSensitive)
           : null;

  static RegExp _compileSafeRegex(String query, {required bool caseSensitive}) {
    _rejectNestedQuantifiers(query);
    return RegExp(query, caseSensitive: caseSensitive);
  }

  // Rejects patterns with nested unbounded/repeated quantifiers (such as
  // `(a+)+`, `(a*)*`, `([a-z]+)+`, `(.*a){5}`) that cause exponential
  // backtracking in Dart's RegExp engine.
  static void _rejectNestedQuantifiers(String pattern) {
    final groupHasQuantifier = <bool>[];
    var inCharClass = false;
    var i = 0;
    while (i < pattern.length) {
      final ch = pattern.codeUnitAt(i);
      if (ch == 0x5C /* \ */ ) {
        i += 2;
        continue;
      }
      if (inCharClass) {
        if (ch == 0x5D /* ] */ ) inCharClass = false;
        i++;
        continue;
      }
      if (ch == 0x5B /* [ */ ) {
        inCharClass = true;
        i++;
        continue;
      }
      if (ch == 0x28 /* ( */ ) {
        groupHasQuantifier.add(false);
        i++;
        continue;
      }
      if (ch == 0x29 /* ) */ ) {
        final innerQuantified =
            groupHasQuantifier.isNotEmpty && groupHasQuantifier.removeLast();
        i++;
        final (quantified, nextIndex) = _readQuantifier(pattern, i);
        if (quantified) {
          if (innerQuantified) {
            throw FormatException(
              'Nested quantifiers may cause catastrophic backtracking',
              pattern,
              i,
            );
          }
          if (groupHasQuantifier.isNotEmpty) {
            groupHasQuantifier[groupHasQuantifier.length - 1] = true;
          }
          i = nextIndex;
        } else if (innerQuantified && groupHasQuantifier.isNotEmpty) {
          groupHasQuantifier[groupHasQuantifier.length - 1] = true;
        }
        continue;
      }
      final (quantified, nextIndex) = _readQuantifier(pattern, i);
      if (quantified) {
        if (groupHasQuantifier.isNotEmpty) {
          groupHasQuantifier[groupHasQuantifier.length - 1] = true;
        }
        i = nextIndex;
        continue;
      }
      i++;
    }
  }

  // Returns whether a repeating quantifier (`+`, `*`, or `{n,}` / `{n,m}` with
  // upper bound > 1) starts at [index], along with the index after it.
  static (bool, int) _readQuantifier(String pattern, int index) {
    if (index >= pattern.length) return (false, index);
    final ch = pattern.codeUnitAt(index);
    if (ch == 0x2B /* + */ || ch == 0x2A /* * */ ) {
      var next = index + 1;
      if (next < pattern.length && pattern.codeUnitAt(next) == 0x3F /* ? */ ) {
        next++;
      }
      return (true, next);
    }
    if (ch == 0x7B /* { */ ) {
      final close = pattern.indexOf('}', index + 1);
      if (close > index + 1) {
        final body = pattern.substring(index + 1, close);
        final comma = body.indexOf(',');
        if (comma >= 0) {
          final minStr = body.substring(0, comma);
          final maxStr = body.substring(comma + 1);
          final min = int.tryParse(minStr);
          final max = maxStr.isEmpty ? null : int.tryParse(maxStr);
          if (min != null && (max == null || max > 1)) {
            var next = close + 1;
            if (next < pattern.length &&
                pattern.codeUnitAt(next) == 0x3F /* ? */ ) {
              next++;
            }
            return (true, next);
          }
        } else {
          final exact = int.tryParse(body);
          if (exact != null && exact > 1) {
            return (true, close + 1);
          }
        }
      }
    }
    return (false, index);
  }

  final bool wholeWord;
  final String _needle;

  // Whether texts require case folding (plain case-insensitive query with
  // cased characters).
  final bool _lowers;
  final RegExp? _pattern;

  // Fallback RegExp for Unicode texts whose lowercased length differs.
  RegExp? _folded;

  static bool _hasCase(String query) =>
      query.toLowerCase() != query || query.toUpperCase() != query;

  // Whether hasMatch expects folded text.
  bool get folds => _lowers;

  // Returns whether text matches this query (folding ASCII on the fly when
  // fold is true).
  bool hasMatch(String text, {required bool fold}) {
    if (text.isEmpty) return false;
    if (_pattern case final pattern?) {
      final first = pattern.firstMatch(text);
      if (first == null) return false;
      if (!wholeWord && first.end > first.start) return true;
      for (final match in pattern.allMatches(text)) {
        if (match.end > match.start &&
            (!wholeWord || _wholeAt(text, match.start, match.end))) {
          return true;
        }
      }
      return false;
    }
    if (!wholeWord) return _indexIn(text, 0, fold: fold) >= 0;
    final length = _needle.length;
    var from = 0;
    while (true) {
      final start = _indexIn(text, from, fold: fold);
      if (start < 0) return false;
      if (_wholeAt(text, start, start + length)) return true;
      from = start + 1;
    }
  }

  // Finds the first index of _needle in text starting at from, folding ASCII
  // uppercase code units in place when fold is true.
  int _indexIn(String text, int from, {required bool fold}) {
    final needle = _needle;
    final length = needle.length;
    final last = text.length - length;
    final first = needle.codeUnitAt(0);
    for (var i = from; i <= last; i++) {
      var unit = text.codeUnitAt(i);
      if (fold && unit >= 0x41 && unit <= 0x5a) unit |= 0x20;
      if (unit != first) continue;
      var j = 1;
      for (; j < length; j++) {
        unit = text.codeUnitAt(i + j);
        if (fold && unit >= 0x41 && unit <= 0x5a) unit |= 0x20;
        if (unit != needle.codeUnitAt(j)) break;
      }
      if (j == length) return i;
    }
    return -1;
  }

  List<MatchRange> ranges(String text) {
    if (_pattern case final pattern?) return _patternRanges(pattern, text);
    final haystack = _lowers ? text.toLowerCase() : text;
    if (haystack.length != text.length) {
      // Lowercasing moved the letters: match the original text instead.
      return _patternRanges(
        _folded ??= RegExp(RegExp.escape(_needle), caseSensitive: false),
        text,
      );
    }
    return _plainRanges(haystack);
  }

  List<MatchRange> _patternRanges(RegExp pattern, String text) => [
    for (final match in pattern.allMatches(text))
      if (match.end > match.start &&
          (!wholeWord || _wholeAt(text, match.start, match.end)))
        (start: match.start, end: match.end),
  ];

  List<MatchRange> _plainRanges(String haystack) {
    final ranges = <MatchRange>[];
    var from = 0;
    while (true) {
      final start = haystack.indexOf(_needle, from);
      if (start < 0) break;
      final end = start + _needle.length;
      if (!wholeWord || _wholeAt(haystack, start, end)) {
        ranges.add((start: start, end: end));
        from = end;
      } else {
        from = start + 1;
      }
    }
    return ranges;
  }

  // Returns whether text[start..end) lies on word boundaries.
  static bool _wholeAt(String text, int start, int end) =>
      (start == 0 || !_isWordUnit(text.codeUnitAt(start - 1))) &&
      (end == text.length || !_isWordUnit(text.codeUnitAt(end)));

  // Returns whether UTF-16 code unit is treated as a word character.
  static bool _isWordUnit(int unit) {
    if (unit < 0x80) {
      return (unit >= 0x30 && unit <= 0x39) ||
          (unit >= 0x41 && unit <= 0x5a) ||
          (unit >= 0x61 && unit <= 0x7a) ||
          unit == 0x5f;
    }
    if (unit < 0xc0) return unit == 0xaa || unit == 0xb5 || unit == 0xba;
    if (unit == 0xd7 || unit == 0xf7) return false;
    if (unit >= 0x2000 && unit <= 0x206f) return false;
    if (unit >= 0x3000 && unit <= 0x303f) return false;
    return unit != 0xfeff;
  }
}
