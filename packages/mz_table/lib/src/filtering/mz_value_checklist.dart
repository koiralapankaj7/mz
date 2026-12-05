/// @docImport 'package:mz_table/src/localizations/mz_table_localizations.dart';
library;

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
// Material slot (stage 7).

/// The Excel-style value filter of a column (`MzColumnMenu.checklist`,
/// [MzColumnFilterDetails.checklist]): the column's values, each with the
/// number of rows that have it, a search box that narrows the list,
/// "(Select all)" and "(Blanks)" (null and blank text as one entry).
///
/// The values and their counts come from the app: the table asks
/// `MzTableFiltering.countsFor` once, when the checklist opens, and lists
/// what it returns in the order the map gives (counting and ordering are
/// data; the table counts and sorts nothing). An app counts over the rows
/// every other filter keeps but not the column's own, so a value the user
/// unchecks keeps its count and stays in the list. Without `countsFor`, or
/// when it returns null for the column, there is no checklist.
///
/// As in Excel, applying while the search box has text keeps the checked
/// values it shows and drops the rest; checking every listed value removes
/// the column's filter.
@immutable
class MzValueChecklist with Diagnosticable {
  /// Creates value filter settings.
  const MzValueChecklist({this.maxValues = 1000})
    : assert(maxValues > 0, 'maxValues must be positive');

  /// The most distinct values listed; a column with more gets the
  /// "contains" field instead.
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

/// What a column's filter box or value checklist shows and where it
/// reports, as `MzColumnFilterField` is for a filter row box.
@immutable
class MzColumnFilterDetails {
  /// Creates filter details.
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

  /// The details of [field]'s box with [checklist] over the app's
  /// [counts] (`MzTableFiltering.countsFor`, read once as it opens), in
  /// the app's order, up to [MzValueChecklist.maxValues] values; [title]
  /// is its localized title (`MzTableLocalizations.filterTitle`).
  factory MzColumnFilterDetails.of(
    MzColumnFilterField field, {
    required String title,
    MzValueChecklist? checklist,
    Map<Object?, int>? counts,
  }) {
    final values =
        checklist != null &&
            counts != null &&
            counts.length <= checklist.maxValues
        ? counts.keys.toList()
        : null;
    return MzColumnFilterDetails(
      column: field.column,
      title: title,
      query: field.input?.text ?? '',
      values: values,
      checked: {...?(field.input?.values ?? values)},
      format: field.column.format ?? MzColumn.defaultFormat,
      onChanged: field.onChanged,
      counts: counts,
      checklist: checklist,
    );
  }

  /// The filtered column.
  final MzColumn column;

  /// The number of rows with each of [values], counted over the rows
  /// every other filter keeps (not this column's own); null without a
  /// [checklist].
  final Map<Object?, int>? counts;

  /// The value filter shown: a search box over [values], each with its
  /// count, "(Select all)" and "(Blanks)". Null for the plain box.
  final MzValueChecklist? checklist;

  /// Localized title.
  final String title;

  /// The active "contains" text, or empty.
  final String query;

  /// Distinct values of the column in the app's order, or null when there
  /// are too many to offer as a checklist.
  final List<Object?>? values;

  /// The values the active filter keeps (all [values] without a values
  /// filter).
  final Set<Object?> checked;

  /// Display text of a value.
  final String Function(Object? value) format;

  /// Reports the column's new filter input (an empty one clears it).
  final ValueChanged<MzColumnFilterInput> onChanged;

  /// The input a form with [query] and [checked] describes: the text when
  /// it is not blank, else the kept values when some are unchecked, else
  /// an empty input (no filter).
  MzColumnFilterInput inputOf(String query, Set<Object?> checked) {
    final (text, all) = (query.trim(), values);
    final allChecked =
        all != null && all.every((v) => _containsValue(checked, v));
    return MzColumnFilterInput(
      columnId: column.id,
      text: text.isEmpty ? null : text,
      values: text.isEmpty && all != null && !allChecked ? checked : null,
    );
  }

  /// The checklist's entries: "(Blanks)" ([blanksLabel], every blank
  /// value as one, [mzIsBlankFilterValue]) first, then the values in the
  /// app's order, each with its count.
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

  /// The values a checklist of [entries] showing [shown] keeps, with
  /// [checked] checked: the checked ones among the shown ones, or null
  /// (no filter) when every listed value is kept.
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

bool _containsValue(Set<Object?> set, Object? value) =>
    value is double && value.isNaN
    ? set.any((v) => v is double && v.isNaN)
    : set.contains(value);

/// One entry of a value checklist: its [label], the [values] it stands
/// for (several for "(Blanks)") and the rows that have them ([count]).
@immutable
class MzValueChecklistEntry {
  /// An entry of [values] labelled [label].
  MzValueChecklistEntry(this.label, this.values, this.count)
    : _search = label.toLowerCase();

  /// What the entry shows.
  final String label;

  /// The values it stands for.
  final List<Object?> values;

  /// The rows with them.
  final int count;

  final String _search;

  /// Whether the search box's [query] shows this entry (its label holds
  /// the trimmed query, in any case).
  bool matches(String query) => _search.contains(query.trim().toLowerCase());

  /// Whether any value of the entry is among [checked].
  bool isChecked(Set<Object?> checked) =>
      values.any((v) => _containsValue(checked, v));
}

/// Whether [value] is listed as "(Blanks)": null or blank text.
@internal
bool mzIsBlankFilterValue(Object? value) =>
    value == null || (value is String && value.trim().isEmpty);
