/// @docImport 'package:mz_table/src/columns/mz_column_menu.dart';
/// @docImport 'package:mz_table/src/localizations/mz_table_localizations.dart';
library;

import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart';

// ============================================================================
// Value filter: an Excel-style checklist of a column's values
// ============================================================================
//
// A column's values with a search box, the number of rows of each,
// "(Select all)" and "(Blanks)". The table counts nothing: the app hands
// the counts in (MzTableFiltering.countsFor) when the checklist opens.
// This file holds its values and rules; the dialog that shows them is a
// slot in the Material adapter.

/// Configuration for a column's Excel-style value checklist filter
/// ([MzColumnMenu.checklist] and [MzColumnFilterDetails.checklist]).
///
/// Displays distinct column values alongside their row counts, a search box to
/// narrow the list, "(Select all)", and a combined "(Blanks)" entry for `null`
/// and whitespace-only strings.
///
/// Distinct values and their counts are supplied by the application via
/// [MzTableFiltering.countsFor] when the checklist opens and are listed in the
/// map's iteration order. Counting over rows kept by all other filters (but not
/// this column's own filter) ensures unchecked values remain listed with their
/// counts. When [MzTableFiltering.countsFor] is `null` or returns `null`, no
/// checklist is displayed.
///
/// Applying while a search query is active retains only the checked entries
/// among the visible search results; checking every listed value clears the
/// column's filter.
///
/// ```dart
/// const MzColumnMenu(
///   filterDialog: true,
///   checklist: MzValueChecklist(maxValues: 500),
/// )
/// ```
///
/// See also:
///
///  * [MzTableFiltering.countsFor], which supplies the value-to-count map.
///  * [MzColumnFilterDetails], which packages checklist state for filter UIs.
@immutable
class MzValueChecklist with Diagnosticable {
  /// Creates an [MzValueChecklist] with a maximum of [maxValues] distinct
  /// values.
  ///
  /// [maxValues] defaults to `1000` and must be greater than `0`.
  const MzValueChecklist({this.maxValues = 1000})
    : assert(maxValues > 0, 'maxValues must be positive');

  /// The maximum number of distinct values displayed in the checklist.
  ///
  /// Defaults to `1000`. Columns with more distinct values than [maxValues]
  /// fall back to the plain text "contains" filter field.
  final int maxValues;

  @override
  bool operator ==(Object other) =>
      other is MzValueChecklist && other.maxValues == maxValues;

  @override
  int get hashCode => Object.hash(MzValueChecklist, maxValues);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(IntProperty('maxValues', maxValues, defaultValue: 1000));
  }
}

/// State and callbacks for rendering a column's filter dialog or value
/// checklist.
///
/// ```dart
/// final details = MzColumnFilterDetails.of(
///   field,
///   title: 'Filter Status',
///   checklist: const MzValueChecklist(),
///   counts: const {'Open': 12, 'Closed': 5},
/// );
/// final entries = details.entries('(Blanks)');
/// ```
///
/// See also:
///
///  * [MzColumnFilterField], the corresponding descriptor for inline filter-row
///    inputs.
///  * [MzValueChecklist], which configures value-checklist behavior.
@immutable
class MzColumnFilterDetails {
  /// Creates an [MzColumnFilterDetails] for [column].
  const MzColumnFilterDetails({
    required this.column,
    required this.title,
    required this.query,
    required this.values,
    required this.checked,
    required this.format,
    required this.onChanged,
    this.counts,
    this.checklist,
  });

  /// Creates an [MzColumnFilterDetails] from [field] and localized [title].
  ///
  /// Populates [values] from [counts] (supplied by
  /// [MzTableFiltering.countsFor], preserving map iteration order, NaN as one
  /// value) only when both [checklist] and [counts] are non-null and there are
  /// no more values than [MzValueChecklist.maxValues]; otherwise [values] is
  /// `null`.
  /// Initializes [checked] from `field.input?.values` or all [values], and
  /// [format] from [MzColumn.format] or [MzColumn.defaultFormat].
  factory MzColumnFilterDetails.of(
    MzColumnFilterField field, {
    required String title,
    MzValueChecklist? checklist,
    Map<Object?, int>? counts,
  }) {
    final all = LinkedHashMap<Object?, int>(
      equals: (a, b) => a == b || _isNaN(a) && _isNaN(b),
      hashCode: (v) => _isNaN(v) ? 0 : v.hashCode,
    );
    counts?.forEach((v, n) => all[v] = (all[v] ?? 0) + n);
    final values =
        checklist != null && counts != null && all.length <= checklist.maxValues
        ? all.keys.toList()
        : null;
    return MzColumnFilterDetails(
      column: field.column,
      title: title,
      query: field.input?.text ?? '',
      values: values,
      checked: {...?(field.input?.values ?? values)},
      format: field.column.format ?? MzColumn.defaultFormat,
      onChanged: field.onChanged,
      counts: counts == null ? null : all,
      checklist: checklist,
    );
  }

  /// The column being filtered.
  final MzColumn column;

  /// The row counts for each distinct value in [values], or `null` when no
  /// counts were provided.
  final Map<Object?, int>? counts;

  /// The checklist configuration, or `null` when showing a plain text filter
  /// box.
  final MzValueChecklist? checklist;

  /// The localized dialog title (typically from
  /// [MzTableLocalizations.filterTitle]).
  final String title;

  /// The current "contains" query text, or an empty string when unset.
  final String query;

  /// The distinct values offered by the checklist in application order, or
  /// `null` when a checklist is disabled or exceeds
  /// [MzValueChecklist.maxValues].
  final List<Object?>? values;

  /// The set of values currently kept by the filter.
  ///
  /// Contains all [values] when no value filter is active on [column].
  final Set<Object?> checked;

  /// Function formatting a column value into its display label.
  final String Function(Object? value) format;

  /// Callback reporting the updated [MzColumnFilterInput] for [column].
  ///
  /// Passing an empty input clears the column's filter.
  final ValueChanged<MzColumnFilterInput> onChanged;

  /// Builds the [MzColumnFilterInput] corresponding to [query] and [checked].
  ///
  /// When trimmed [query] is non-empty, returns a text filter. Otherwise, when
  /// [values] is non-null and at least one value is unchecked in [checked]
  /// (treating `double.nan` values as equal), returns a value-set filter with
  /// [checked]. Otherwise returns an empty input clearing the filter.
  MzColumnFilterInput inputOf(String query, Set<Object?> checked) {
    final (text, all) = (query.trim(), values);
    final allChecked =
        all != null && all.every((v) => mzFilterSetHas(checked, v));
    return MzColumnFilterInput(
      columnId: column.id,
      text: text.isEmpty ? null : text,
      values: text.isEmpty && all != null && !allChecked ? checked : null,
    );
  }

  /// Returns a new list of [MzValueChecklistEntry] items derived from [values]
  /// and [counts].
  ///
  /// All blank values (`null`, empty, or whitespace-only strings) are collapsed
  /// into a single leading entry labeled [blanksLabel] with summed counts,
  /// followed by the remaining formatted values in application order.
  List<MzValueChecklistEntry> entries(String blanksLabel) {
    final counts = this.counts ?? const <Object?, int>{};
    final (blanks, list) = (<Object?>[], <MzValueChecklistEntry>[]);
    var blankCount = 0;
    for (final v in values ?? const <Object?>[]) {
      final n = counts[v] ?? 0;
      if (mzIsBlankFilterValue(v)) {
        blanks.add(v);
        blankCount += n;
      } else {
        list.add(MzValueChecklistEntry(format(v), [v], n));
      }
    }
    if (blanks.isNotEmpty) {
      list.insert(0, MzValueChecklistEntry(blanksLabel, blanks, blankCount));
    }
    return list;
  }

  /// Computes the set of values kept when applying a checklist with [entries]
  /// currently narrowed to [shown] and selections in [checked].
  ///
  /// Returns a new set containing the values of every entry in [shown] where
  /// [MzValueChecklistEntry.isChecked] is `true`, or `null` when every value in
  /// [entries] is kept (indicating the column filter should be cleared).
  static Set<Object?>? kept(
    List<MzValueChecklistEntry> entries,
    List<MzValueChecklistEntry> shown,
    Set<Object?> checked,
  ) {
    final listed = entries.fold(0, (s, e) => s + e.values.length);
    final kept = {
      for (final e in shown)
        if (e.isChecked(checked)) ...e.values,
    };
    return kept.length == listed ? null : kept;
  }
}

/// Returns whether [set] contains [value], treating `double.nan` as equal.
@internal
bool mzFilterSetHas(Set<Object?> set, Object? value) =>
    _isNaN(value) ? set.any(_isNaN) : set.contains(value);

/// Removes [value] from [set], treating `double.nan` as equal.
@internal
void mzFilterSetRemove(Set<Object?> set, Object? value) =>
    _isNaN(value) ? set.removeWhere(_isNaN) : set.remove(value);

bool _isNaN(Object? value) => value is double && value.isNaN;

/// A single selectable row in an [MzValueChecklist].
///
/// Pairs a display [label] with the underlying [values] it represents (a single
/// value for normal items, or multiple blank values for "(Blanks)") and the
/// total row [count].
@immutable
class MzValueChecklistEntry {
  /// Creates an [MzValueChecklistEntry] with [label], [values], and [count].
  MzValueChecklistEntry(this.label, this.values, this.count)
    : _search = label.toLowerCase();

  /// The display text shown for this checklist entry.
  final String label;

  /// The underlying column values represented by this entry.
  final List<Object?> values;

  /// The number of rows matching [values].
  final int count;

  final String _search;

  /// Returns whether [label] contains the trimmed [query] in a case-insensitive
  /// comparison.
  bool matches(String query) => _search.contains(query.trim().toLowerCase());

  /// Returns whether any value in [values] is present in [checked], treating
  /// `double.nan` values as equal.
  bool isChecked(Set<Object?> checked) =>
      values.any((v) => mzFilterSetHas(checked, v));
}

/// Returns whether [value] belongs to the "(Blanks)" checklist entry (`null` or
/// a whitespace-only [String]).
@internal
bool mzIsBlankFilterValue(Object? value) =>
    value == null || (value is String && value.trim().isEmpty);
