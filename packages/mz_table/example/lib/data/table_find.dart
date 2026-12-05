import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

/// One match of a [TableFind]: `start` to `end` of the text of the cell
/// in column `columnId` of the row at `index` (keyed `rowKey`).
typedef TableMatch = ({
  int index,
  Object rowKey,
  Object columnId,
  int start,
  int end,
});

/// Find in grid, in plain Dart: searches the text of the cells of the rows
/// a page shows, steps through the matches and marks them in the table as
/// its `cellMarks` (an [MzCellMarks]).
///
/// The 2.0 table finds nothing itself (collection_view's `CVTableFind` is
/// the data layer's); it paints the [textMarksAt] ranges and rebuilds only
/// the rows a step changed ([changedRowKeys]).
class TableFind<T> extends MzCellMarks with ChangeNotifier {
  /// A find over rows keyed by [keyOf], marked in [matchStyle] (the
  /// current match in [currentMatchStyle]).
  TableFind({
    required this.keyOf,
    this.matchStyle = MzCellMarks.defaultMatchStyle,
    this.currentMatchStyle = MzCellMarks.defaultCurrentMatchStyle,
  });

  /// The key of a row.
  final Object Function(T row) keyOf;

  @override
  TextStyle matchStyle;

  @override
  TextStyle currentMatchStyle;

  /// Updates the highlight styles (for example on a theme switch) and notifies
  /// listeners so every marked row repaints with the new styles.
  void updateStyles({
    required TextStyle matchStyle,
    required TextStyle currentMatchStyle,
  }) {
    if (matchStyle == this.matchStyle &&
        currentMatchStyle == this.currentMatchStyle) {
      return;
    }
    this.matchStyle = matchStyle;
    this.currentMatchStyle = currentMatchStyle;
    _changed = null;
    notifyListeners();
  }

  /// The last query searched.
  String get query => _query;
  String _query = '';

  /// Why the last regular expression did not parse; null when it did.
  String? get patternError => _patternError;
  String? _patternError;

  /// Every match, in row then column order.
  List<TableMatch> get matches => _matches;
  List<TableMatch> _matches = const [];

  /// The index in [matches] of the current match; -1 before a step.
  int get currentIndex => _current;
  int _current = -1;

  /// The current match, or null.
  TableMatch? get current => _current < 0 ? null : _matches[_current];

  Map<(Object, Object), List<MzTextMark>> _marks = const {};
  Set<Object> _columns = const {};
  Iterable<Object>? _changed;

  /// Finds [query] in the text of [columns] (their [MzColumn.text], else
  /// their formatted value) of [rows], at most [limit] matches. With
  /// [regex] the query is a pattern; with [wholeWord] a match stands
  /// between word boundaries.
  void search(
    List<T> rows,
    List<Object> columns,
    String query, {
    required String Function(Object columnId, int index, T row) textOf,
    bool caseSensitive = false,
    bool wholeWord = false,
    bool regex = false,
    int limit = 10000,
  }) {
    _query = query;
    _patternError = null;
    final found = <TableMatch>[];
    if (query.isNotEmpty) {
      var source = regex ? query : RegExp.escape(query);
      if (wholeWord) source = '\\b(?:$source)\\b';
      RegExp? pattern;
      try {
        pattern = RegExp(source, caseSensitive: caseSensitive);
      } on FormatException catch (e) {
        _patternError = e.message;
      }
      if (pattern != null) {
        search:
        for (final (index, row) in rows.indexed) {
          for (final column in columns) {
            final text = textOf(column, index, row);
            for (final m in pattern.allMatches(text)) {
              if (m.end == m.start) continue;
              found.add((
                index: index,
                rowKey: keyOf(row),
                columnId: column,
                start: m.start,
                end: m.end,
              ));
              if (found.length >= limit) break search;
            }
          }
        }
      }
    }
    _matches = List.unmodifiable(found);
    _current = -1;
    _changed = null;
    _mark();
  }

  /// Steps to the next match (wrapping); returns it.
  TableMatch? next() => _step(1);

  /// Steps to the previous match (wrapping); returns it.
  TableMatch? previous() => _step(-1);

  /// Forgets the query and the matches.
  void clear() => search(const [], const [], '', textOf: (_, _, _) => '');

  TableMatch? _step(int by) {
    if (_matches.isEmpty) return null;
    final old = current;
    _current = _current < 0
        ? (by > 0 ? 0 : _matches.length - 1)
        : (_current + by) % _matches.length;
    _changed = {?old?.rowKey, current!.rowKey};
    _mark();
    return current;
  }

  void _mark() {
    final marks = <(Object, Object), List<MzTextMark>>{};
    for (final (i, m) in _matches.indexed) {
      (marks[(m.rowKey, m.columnId)] ??= []).add(
        MzTextMark(m.start, m.end, current: i == _current),
      );
    }
    _marks = marks;
    _columns = {for (final m in _matches) m.columnId};
    notifyListeners();
  }

  @override
  Set<Object> get markedColumns => _columns;

  @override
  List<MzTextMark>? textMarksAt(Object rowKey, Object columnId) =>
      _marks[(rowKey, columnId)];

  @override
  Iterable<Object>? get changedRowKeys => _changed;
}
