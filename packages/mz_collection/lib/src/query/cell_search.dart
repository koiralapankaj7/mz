// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Find in grid: the cells (item and field) whose text matches a query.
library;

import 'dart:collection';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../controller/collection_controller.dart';
import '../core/core.dart';

/// A cell whose text matched a [CellSearch] query.
@immutable
final class CellMatch {
  /// The match in [field] of the item keyed [key], the [index]th row.
  const CellMatch({
    required this.index,
    required this.key,
    required this.field,
  });

  /// The item's place among the rows searched, in their order.
  final int index;

  /// The item's key.
  final String key;

  /// The matching field (a column id).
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

/// Where a query matches inside a cell's text: `start` to `end`.
typedef MatchRange = ({int start, int end});

/// Find in grid: [search] collects the cells (an item and a field) whose
/// text matches a query, in row then field order, and [next] / [previous]
/// step through them.
///
/// A query matches as plain text (ignoring case unless `caseSensitive`),
/// as whole words only (`wholeWord`), or as a regular expression
/// (`regex`), in the given `fields`.
///
/// Each cell's text is read once ([textOf]) and kept while its item is the
/// same object, so another query, or the same query after a change, reads
/// only new and replaced items; a text with letters beyond ASCII is
/// lowercased once too (an ASCII one is compared ignoring case as it is).
/// A plain query that contains the last one (typing on) tests only the
/// cells that matched it, while the rows are the ones last searched (the
/// same objects in the same order). Over a collection
/// ([CellSearch.collection]) the matches follow its changes: an insert,
/// removal or update re-tests that item alone, a sort only reorders the
/// matches, and only a rebuild that changes which items are shown (a
/// filter, a new grouping) tests every item again, from the text cache.
/// The ordered [matches] are worked out when read after a change.
class CellSearch<T> with ChangeListenable {
  /// A search over the items [rows] returns, in their order. Call
  /// [refresh] after they change (items replaced by new objects are read
  /// again; call [invalidate] for items changed in place).
  CellSearch({
    required Iterable<T> Function() rows,
    required this.keyOf,
    required this.textOf,
  }) : _rows = rows,
       _collection = null;

  /// A search over [collection]'s shown items (its filters applied), in
  /// their order, that follows the collection's changes. [dispose] stops
  /// following.
  CellSearch.collection(
    CollectionController<T> collection, {
    required this.textOf,
  }) : _rows = (() => collection.items),
       keyOf = collection.keyOf,
       _collection = collection,
       _serial = collection.changeSerial {
    collection.addChangeListener(_catchUp);
  }

  /// The key of an item.
  final String Function(T item) keyOf;

  /// The text the cell of `field` shows for an item; null for none.
  final String? Function(T item, Object field) textOf;

  final Iterable<T> Function() _rows;
  final CollectionController<T>? _collection;

  /// The collection's change serial the matches follow.
  int _serial = 0;

  String _query = '';
  bool _caseSensitive = false;
  bool _wholeWord = false;
  bool _regex = false;
  List<Object> _fields = const [];

  /// The place of each of [_fields], by field.
  final _fieldIndex = HashMap<Object, int>();
  int _limit = 10000;
  FormatException? _patternError;
  _Matcher? _matcher;
  bool _truncated = false;
  int _count = 0;

  // The text cache: a row per item read, by a row number the item keeps
  // while it is cached (freed numbers are reused). The lists have room
  // for [_capacity] rows; [_rowCount] were ever taken.
  int _capacity = 0;
  int _rowCount = 0;

  /// The item, and its key (null for a free row), by row.
  List<T?> _items = [];
  List<String?> _keys = [];

  /// The row of each cached item, by key.
  final _rowOf = <String, int>{};
  final _freeRows = <int>[];

  /// The slot of each field's texts, by field, and the slots of [_fields].
  final _slots = HashMap<Object, int>();
  List<int> _fieldSlots = const [];

  /// The texts by slot then row, [_unread] until read: as read, and
  /// folded for a search that ignores case ([_ascii] for an ASCII text,
  /// compared as read with its capitals folded on the fly; else the text
  /// lowercased).
  final _texts = <List<String?>>[];
  final _folded = <List<String?>>[];

  /// [_texts] and [_folded] of [_fields], by field place.
  List<List<String?>> _rawColumns = const [];
  List<List<String?>> _foldedColumns = const [];

  /// Marks a text not read yet.
  static const String _unread = '\u0000CellSearch.unread';

  /// Marks a folded text that is the text as read (ASCII only).
  static const String _ascii = '\u0000CellSearch.ascii';

  /// The rows in the order last searched, by place.
  List<int> _shown = const [];

  /// The matched cells: bit `row * [_fields].length + field place`, for
  /// [_capacity] rows.
  Uint32List _hits = Uint32List(1);

  /// [matches]; stale after a change, until read.
  _MatchList _matches = _MatchList.empty;
  bool _stale = false;

  /// Whether texts were forgotten ([invalidate]) since the last full scan:
  /// a cell that did not match may match now.
  bool _forgotten = false;

  /// The current cell, by key and field, and its cached index in [_matches].
  String? _currentKey;
  Object? _currentField;
  static const int _unknownIndex = -2;
  int _currentIndex = -1;

  /// The last query.
  String get query => _query;

  /// Whether the last search told case apart.
  bool get caseSensitive => _caseSensitive;

  /// Whether the last search matched whole words only.
  bool get wholeWord => _wholeWord;

  /// Whether the last query was a regular expression.
  bool get regex => _regex;

  /// The fields the last search read.
  List<Object> get fields => _fields;

  /// Why the last query is not a valid regular expression; null when it
  /// is (or is not one).
  FormatException? get patternError => _patternError;

  /// Whether the search stopped at its limit: [matches] holds the first
  /// `limit` matches only.
  bool get truncated {
    _catchUpIfBehind();
    return _truncated;
  }

  /// How many cells match.
  int get count {
    _catchUpIfBehind();
    return _count;
  }

  /// The matches, in row then field order.
  List<CellMatch> get matches {
    _catchUpIfBehind();
    if (_stale) _reorder();
    return _matches;
  }

  /// The current match: null before [next] / [previous], or once its cell
  /// no longer matches.
  CellMatch? get current {
    final index = currentIndex;
    return index < 0 ? null : matches[index];
  }

  /// The place of [current] in [matches], or -1.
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

  /// Searches [fields] of the rows for [query], keeping at most [limit]
  /// matches; an empty query clears the matches. With [caseSensitive]
  /// case counts; with [wholeWord] a match must not be part of a longer
  /// word (letters, digits and `_`); with [regex] the query is a regular
  /// expression (an invalid one matches nothing and sets [patternError]).
  /// Starts over without a [current] match.
  void search(
    String query, {
    required Iterable<Object> fields,
    bool caseSensitive = false,
    bool wholeWord = false,
    bool regex = false,
    int limit = 10000,
  }) {
    ensureActive();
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

  /// Searches the rows again with the last query and options, after they
  /// changed; the [current] match stays while its cell still matches.
  void refresh() {
    ensureActive();
    _scan();
    notifyChanged();
  }

  /// Forgets the texts read for [keys] (every item when null): for items
  /// changed in place, whose texts [refresh] would otherwise keep.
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

  /// Clears the query and the matches.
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

  /// Moves to the next match (wrapping) and returns it; null without
  /// matches.
  CellMatch? next() => _move(1);

  /// Moves to the previous match (wrapping) and returns it; null without
  /// matches.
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

  /// Whether the cell of item [key] in [field] matched.
  bool isMatch(String key, Object field) {
    _catchUpIfBehind();
    final row = _rowOf[key];
    final place = _fieldIndex[field];
    return row != null && place != null && _hit(row * _fields.length + place);
  }

  /// Whether that cell is the [current] match.
  bool isCurrent(String key, Object field) =>
      _currentKey == key && _currentField == field && isMatch(key, field);

  /// Where the last query matches in [text], in order; empty without a
  /// query.
  List<MatchRange> rangesIn(String text) => _matcher?.ranges(text) ?? const [];

  bool _disposed = false;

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

  /// Makes room for [rows] rows.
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

  /// The text of field place [f] for [row], read when first needed.
  String? _text(int f, int row) {
    final texts = _rawColumns[f];
    final text = texts[row];
    if (!identical(text, _unread)) return text;
    return texts[row] = textOf(_items[row] as T, _fields[f]);
  }

  /// [_text] folded ([_folded]), once.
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

  /// Whether [matcher] matches the text of field place [f] of [row].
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

  /// The cached row of [item]: its key's row (with [item] in it, its texts
  /// forgotten when it held another object), or a new one.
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

  /// Drops [row] from the cache, with its matches.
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

  /// Whether the rows are the ones [_shown] holds, the same objects in the
  /// same order (over a collection: whether its changes are all applied).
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

  /// Tests every row (from the text cache where it can), in order.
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

  /// Tests the last matches alone, for a query that contains the last one
  /// (their texts are cached and their rows are where they were).
  void _narrow() {
    final matcher = _matcher!;
    final width = _fields.length;
    final last = _matches;
    final shown = last.shown;
    final cells = <int>[];
    final keys = <String>[];
    for (var i = 0; i < last.length; i++) {
      final cell = last.cells[i];
      final place = cell ~/ width;
      final f = cell - place * width;
      final row = shown[place];
      final hit = _test(matcher, f, row);
      if (hit && cells.length < _limit) {
        cells.add(cell);
        keys.add(last.keys[i]);
        continue;
      }
      if (hit) _truncated = true;
      _clearHit(row * width + f);
    }
    _count = cells.length;
    _matches = _MatchList(_fields, shown, cells, keys);
    _currentIndex = _unknownIndex;
  }

  /// Lists the matches again in row order, after the rows moved.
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
        cells.add(index * width + f);
        keys.add(_keys[row]!);
      }
      index++;
    }
    _shown = shown;
    _matches = _MatchList(_fields, shown, cells, keys);
  }

  /// Re-tests [item] alone, its texts read again when [reread]; whether
  /// its matches changed.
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

  /// The collection's listener: applies its changes, then tells this
  /// search's listeners when the matches changed.
  void _catchUp() {
    final collection = _collection!;
    if (collection.changeSerial == _serial) return;
    if (_apply(collection)) notifyChanged();
  }

  /// Applies [collection]'s changes since [_serial]; whether the matches
  /// (or their order) changed.
  bool _apply(CollectionController<T> collection) {
    final changes = collection.changesSince(_serial);
    _serial = collection.changeSerial;
    if (_matcher == null) return false;
    if (changes == null || _truncated || collection.hasMultiValueSections) {
      _scan();
      return true;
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
          moved = true;
          removed.remove(keyOf(item));
          changed = _retest(item, reread: !isNew) || changed;
        case CollectionItemUpdated(replacement: (_, final Object? item))
            when item is T:
          changed = _retest(item, reread: true) || changed;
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

/// The matches of one search, made into [CellMatch]es as read: of each,
/// the cell (`place * fields.length + field place`, its row's place in
/// [shown]) and the key.
final class _MatchList extends ListBase<CellMatch> {
  _MatchList(this.fields, this.shown, this.cells, this.keys);

  static final empty = _MatchList(const [], const [], const [], const []);

  final List<Object> fields;

  /// The rows searched, by place.
  final List<int> shown;
  final List<int> cells;
  final List<String> keys;

  /// The field place of match [i].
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

/// A query compiled once per search: plain text (lowercased once when it
/// ignores case) or a regular expression, whole words or not.
final class _Matcher {
  _Matcher(
    String query, {
    required bool caseSensitive,
    required this.wholeWord,
    required bool regex,
  }) : _needle = regex || caseSensitive ? query : query.toLowerCase(),
       _lowers = !regex && !caseSensitive && _hasCase(query),
       _pattern = regex ? RegExp(query, caseSensitive: caseSensitive) : null;

  final bool wholeWord;
  final String _needle;

  /// Whether texts are lowercased to compare: the query ignores case and
  /// has letters (a query of digits compares as it is).
  final bool _lowers;
  final RegExp? _pattern;

  /// The case-insensitive plain query as a pattern, for text whose
  /// lowercase form has another length (a few Unicode letters).
  RegExp? _folded;

  static bool _hasCase(String query) =>
      query.toLowerCase() != query || query.toUpperCase() != query;

  /// Whether [hasMatch] takes texts folded: the query is plain, ignores
  /// case and has letters.
  bool get folds => _lowers;

  /// Whether [text] matches: with [fold] an ASCII text whose letters are
  /// compared lowercased, else (when [folds]) a lowercased text.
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

  /// Where the plain query first is in [text] from [from] on, or -1; with
  /// [fold] the text's ASCII capitals compare as small letters. A loop
  /// over code units: faster than [String.indexOf] in the VM, and no
  /// lowercased copy.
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

  /// Whether [start]..[end] of [text] is not part of a longer word.
  static bool _wholeAt(String text, int start, int end) =>
      (start == 0 || !_isWordUnit(text.codeUnitAt(start - 1))) &&
      (end == text.length || !_isWordUnit(text.codeUnitAt(end)));

  /// Letters, digits and `_`: ASCII ones, and other letters roughly (code
  /// units past Latin-1 punctuation, other than the multiplication and
  /// division signs and the general and CJK punctuation blocks).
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
