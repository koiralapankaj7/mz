/// @docImport 'package:mz_table/src/filtering/mz_value_checklist.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/rows/mz_row_reordering.dart';

// ============================================================================
// Filtering: what people type per column, reported
// ============================================================================
//
// The table holds no filter: its filter row reports what was typed per
// column as an MzColumnFilterInput, and the app turns that into a real filter
// and gives the table the rows that pass.

/// The kind of filter control rendered for a column in the filter row.
///
/// Resolved per column by [MzTableFiltering.kindOf].
enum MzFilterInputKind {
  /// No filter input control.
  none,

  /// Free-form text filter input.
  text,

  /// Numeric filter input supporting values, comparisons (such as `>10`), or
  /// ranges (such as `1..5`).
  number,

  /// Date filter input supporting single dates, comparisons, or ranges, typed
  /// or picked.
  date,

  /// Multi-select set filter listing discrete candidate values.
  set,

  /// Boolean filter selecting any, true, or false values.
  boolean,
}

/// Filter update reported to [MzTableFiltering.onChanged] when the user edits a
/// column's filter control.
///
/// The [applyTo] helper produces an updated filter map for application state.
///
/// See also:
///
///  * [MzColumnFilterInput], the filter payload carried by [input].
///  * [MzTableFiltering], which configures column filtering on a table.
@immutable
class MzFilterChange {
  /// Creates an [MzFilterChange] carrying the updated column [input].
  const MzFilterChange(this.input);

  /// The updated filter value for [columnId].
  ///
  /// When [MzColumnFilterInput.isEmpty] is `true`, the filter for [columnId]
  /// is cleared.
  final MzColumnFilterInput input;

  /// The identifier of the column whose filter changed.
  Object get columnId => input.columnId;

  /// Returns a new map copied from [inputs] with [columnId] set to [input], or
  /// removed when [MzColumnFilterInput.isEmpty] is `true`.
  Map<Object, MzColumnFilterInput> applyTo(
    Map<Object, MzColumnFilterInput> inputs,
  ) => {
    for (final MapEntry(:key, :value) in inputs.entries)
      if (key != columnId) key: value,
    if (!input.isEmpty) columnId: input,
  };

  @override
  bool operator ==(Object other) =>
      other is MzFilterChange && other.input == input;

  @override
  int get hashCode => input.hashCode;

  @override
  String toString() => 'MzFilterChange($input)';
}

/// User-entered filter criteria for a single table column.
///
/// An input whose [isEmpty] getter returns `true` represents no active filter
/// for [columnId].
///
/// ```dart
/// const input = MzColumnFilterInput(
///   columnId: 'status',
///   values: {'Open', 'Pending'},
/// );
/// ```
///
/// See also:
///
///  * [MzFilterChange], which wraps an [MzColumnFilterInput] in
///    [MzTableFiltering.onChanged].
///  * [MzTableFiltering.inputs], which supplies active column inputs to the
///    table.
@immutable
final class MzColumnFilterInput {
  /// Creates an [MzColumnFilterInput] for [columnId].
  const MzColumnFilterInput({
    required this.columnId,
    this.text,
    this.values,
    this.min,
    this.max,
  });

  /// The identifier of the filtered column.
  final Object columnId;

  /// The raw text entered in the column's filter field, or `null` when unset.
  final String? text;

  /// The set of selected values for checklist, set, or boolean filters, or
  /// `null` when unset.
  ///
  /// A non-null empty set is distinct from `null` and leaves [isEmpty] as
  /// `false` so filtering out all values remains representable.
  final Set<Object?>? values;

  /// The inclusive lower bound of a picked range (such as a date range), or
  /// `null` when unbounded.
  final Object? min;

  /// The inclusive upper bound of a picked range (such as a date range), or
  /// `null` when unbounded.
  final Object? max;

  /// Whether this input contains no active criteria ([text] is `null` or empty
  /// and [values], [min], and [max] are all `null`).
  bool get isEmpty =>
      (text == null || text!.isEmpty) &&
      values == null &&
      min == null &&
      max == null;

  Object get _fields => (columnId, text, min, max);

  @override
  bool operator ==(Object other) =>
      other is MzColumnFilterInput &&
      other._fields == _fields &&
      setEquals(other.values, values);

  @override
  int get hashCode => Object.hash(
    _fields,
    values == null ? null : Object.hashAllUnordered(values!),
  );

  @override
  String toString() =>
      'MzColumnFilterInput($columnId'
      '${text != null ? ', text: $text' : ''}'
      '${values != null ? ', values: $values' : ''}'
      '${min != null ? ', min: $min' : ''}'
      '${max != null ? ', max: $max' : ''})';
}

/// Descriptor passed to [MzColumnFilterFieldBuilder] describing one column's
/// filter input box and its reporting callback.
@immutable
class MzColumnFilterField {
  /// Creates an [MzColumnFilterField] for [column] with the current [input].
  const MzColumnFilterField({
    required this.column,
    required this.kind,
    required this.input,
    required this.onChanged,
    required this.values,
    required this.label,
    this.invalid = false,
  });

  /// The column being filtered.
  final MzColumn column;

  /// The resolved filter input kind for [column].
  final MzFilterInputKind kind;

  /// The active filter input from [MzTableFiltering.inputs], or `null` when
  /// [column] is not currently filtered.
  final MzColumnFilterInput? input;

  /// Callback that reports a new [MzColumnFilterInput] for [column].
  final ValueChanged<MzColumnFilterInput> onChanged;

  /// Callback returning the candidate values for an [MzFilterInputKind.set]
  /// control from [MzTableFiltering.valuesFor], evaluated when the picker
  /// opens.
  final ValueGetter<List<Object?>?> values;

  /// The localized accessibility label announced by screen readers for this
  /// filter field.
  final String label;

  /// Whether the application marked [column]'s filter input as invalid in
  /// [MzTableFiltering.invalid].
  ///
  /// Defaults to `false`. When `true`, the control presents visual and semantic
  /// error feedback.
  final bool invalid;
}

/// Signature for callbacks passed to [MzTableFiltering.inputBuilder] that build
/// custom filter row controls.
///
/// Returning `null` falls back to the table's default control for [field],
/// allowing a builder to customize only specific columns or
/// [MzFilterInputKind]s.
typedef MzColumnFilterFieldBuilder = Widget? Function(
  BuildContext context,
  MzColumnFilterField field,
);

/// Configuration for per-column filtering in an [MzTable] or [MzSliverTable].
///
/// The table does not filter row data itself. Instead, each column's filter
/// control (in the pinned [filterRow] under the header or in a column menu
/// checklist) reports user changes through [onChanged]. The application stores
/// the active [inputs], filters its row source, and rebuilds the table with the
/// matching rows.
///
/// ```dart
/// MzTable.builder(
///   rowCount: visibleRows.length,
///   columns: columns,
///   filtering: MzTableFiltering(
///     inputs: inputs,
///     onChanged: (change) {
///       setState(() {
///         inputs = change.applyTo(inputs);
///         visibleRows = applyFilters(allRows, inputs);
///       });
///     },
///   ),
/// )
/// ```
///
/// Uncommitted text typed into a filter field is preserved on the table's
/// controller ([MzTableController.filterDraft]) across rebuilds and table
/// remounts sharing the same controller.
///
/// Keeping [inputs], [invalid], [inputFor], [inputBuilder], and [height] stable
/// when unchanged avoids unnecessary filter-row rebuilds.
///
/// See also:
///
///  * [MzValueChecklist], which configures Excel-style value checklists backed
///    by [countsFor].
///  * [MzColumnFilterInput], which represents a single column's filter state.
@immutable
class MzTableFiltering with Diagnosticable {
  /// Creates an [MzTableFiltering] configuration.
  ///
  /// When non-null, [height] must be positive and finite.
  const MzTableFiltering({
    this.onChanged,
    this.filterRow = true,
    this.inputs = const {},
    this.invalid = const {},
    this.inputFor,
    this.valuesFor,
    this.countsFor,
    this.inputBuilder,
    this.height,
  }) : assert(
         height == null || (height > 0 && height < double.infinity),
         'height must be finite and > 0',
       );

  /// Callback called when the user edits a column's filter input.
  ///
  /// Never called for programmatic changes to [inputs].
  final ValueChanged<MzFilterChange>? onChanged;

  /// Whether to display a pinned row of per-column filter inputs directly below
  /// the table header.
  ///
  /// Defaults to `true`.
  final bool filterRow;

  /// Active filter inputs keyed by column identifier.
  ///
  /// Defaults to an empty map. Populates each column's filter control and marks
  /// filtered columns in the table header.
  final Map<Object, MzColumnFilterInput> inputs;

  /// Column identifiers whose current filter text could not be parsed by the
  /// application (for example, `>x` in a numeric filter).
  ///
  /// Defaults to an empty set. Matching filter controls display an invalid
  /// visual and semantic state because the table does not parse filter syntax.
  final Set<Object> invalid;

  /// Function resolving the [MzFilterInputKind] for a column.
  ///
  /// When `null`, [kindOf] falls back to [MzColumn.filterKind], then
  /// [MzFilterInputKind.text] for data columns.
  final MzFilterInputKind Function(MzColumn column)? inputFor;

  /// Function returning the selectable option values for an
  /// [MzFilterInputKind.set] column.
  ///
  /// When `null` or returning `null`, no preset options are offered.
  final List<Object?>? Function(MzColumn column)? valuesFor;

  /// Function returning distinct values and row counts for a column's
  /// [MzValueChecklist].
  ///
  /// Evaluated once when a column's checklist opens. Applications typically
  /// count rows matching all filters except the column's own filter so
  /// unchecked values remain visible with accurate counts. When `null` or
  /// returning `null`, no value checklist is shown for that column.
  final Map<Object?, int>? Function(MzColumn column)? countsFor;

  /// Builder that overrides the default filter row widget for a column.
  ///
  /// Returning `null` for a column keeps the table's built-in filter widget.
  final MzColumnFilterFieldBuilder? inputBuilder;

  /// The height of the pinned filter row in logical pixels.
  ///
  /// Must be positive and finite when non-null. Defaults to
  /// [MzTableThemeData.filterRowHeight] when `null`.
  final double? height;

  /// Returns the effective [MzFilterInputKind] for [column].
  ///
  /// Built-in non-data utility columns (row numbers with a non-null
  /// [MzColumn.rowNumberStart] and the drag handle column
  /// [MzRowReordering.handleColumnId]) always resolve to
  /// [MzFilterInputKind.none]. Otherwise resolves [inputFor], then
  /// [MzColumn.filterKind], then [MzFilterInputKind.text] when
  /// [MzColumn.showsData] is `true`, and [MzFilterInputKind.none] otherwise.
  MzFilterInputKind kindOf(MzColumn column) =>
      column.rowNumberStart != null ||
          column.id == MzRowReordering.handleColumnId
      ? .none
      : inputFor?.call(column) ??
            column.filterKind ??
            (column.showsData ? .text : .none);

  /// Returns whether the column identified by [id] currently has a non-empty
  /// filter entry in [inputs].
  bool isFiltered(Object id) => !(inputs[id]?.isEmpty ?? true);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    void has(String n, Function? f) =>
        a(ObjectFlagProperty<Function>.has(n, f));
    a(DiagnosticsProperty('filterRow', filterRow, defaultValue: true));
    a(DiagnosticsProperty('inputs', inputs, defaultValue: const {}));
    a(IterableProperty('invalid', invalid, defaultValue: const {}));
    a(DoubleProperty('height', height, defaultValue: null));
    has('onChanged', onChanged);
    has('inputFor', inputFor);
    has('valuesFor', valuesFor);
    has('countsFor', countsFor);
    has('inputBuilder', inputBuilder);
  }
}
