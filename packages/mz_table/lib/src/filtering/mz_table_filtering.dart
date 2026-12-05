/// @docImport 'package:mz_table/src/filtering/mz_value_checklist.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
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
// column as an MzColumnFilterInput, and the app (collection_view:
// mz_collection's FilterManager) turns that into a real filter and gives
// the table the rows that pass.

/// Which input a column's filter box is.
enum MzFilterInputKind {
  /// No input.
  none,

  /// Free text.
  text,

  /// A number, a comparison (`>10`) or a range (`1..5`), typed.
  number,

  /// A date, a comparison or a range, typed or picked.
  date,

  /// Values ticked in a list.
  set,

  /// Any, yes or no.
  boolean,
}

/// What the user typed, ticked or picked in one column's filter box
/// ([MzTableFiltering.onChanged]), as `TextField.onChanged` tells its
/// text; [applyTo] puts it into the app's inputs.
@immutable
class MzFilterChange {
  /// The change of [input]'s column to [input].
  const MzFilterChange(this.input);

  /// The column's new filter value; empty ([MzColumnFilterInput.isEmpty])
  /// clears it.
  final MzColumnFilterInput input;

  /// The id of the filtered column.
  Object get columnId => input.columnId;

  /// [inputs] with this column's input replaced (removed when empty); a
  /// new map.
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

/// What was typed (or ticked, or picked) in one column's filter box; an
/// input with nothing in it ([isEmpty]) clears the column's filter.
@immutable
final class MzColumnFilterInput {
  /// The input of column [columnId].
  const MzColumnFilterInput({
    required this.columnId,
    this.text,
    this.values,
    this.min,
    this.max,
  });

  /// The id of the filtered column.
  final Object columnId;

  /// What was typed, as typed.
  final String? text;

  /// The values ticked in a list, or the value picked (yes / no).
  final Set<Object?>? values;

  /// The start of a picked range (a date range), or null.
  final Object? min;

  /// The end of a picked range, or null.
  final Object? max;

  /// Whether the input holds nothing: the column is not filtered.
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

/// One column's filter box: what it shows and where it reports, as
/// `FormField.builder` gets its `FormFieldState`.
@immutable
class MzColumnFilterField {
  /// The box of [column], showing [input].
  const MzColumnFilterField({
    required this.column,
    required this.kind,
    required this.input,
    required this.onChanged,
    required this.values,
    required this.label,
    this.invalid = false,
  });

  /// The filtered column.
  final MzColumn column;

  /// The kind of input.
  final MzFilterInputKind kind;

  /// What the box holds now ([MzTableFiltering.inputs]), or null.
  final MzColumnFilterInput? input;

  /// Reports a new input.
  final ValueChanged<MzColumnFilterInput> onChanged;

  /// The values a [MzFilterInputKind.set] box offers
  /// ([MzTableFiltering.valuesFor]), read when its list opens.
  final ValueGetter<List<Object?>?> values;

  /// What a screen reader calls the box.
  final String label;

  /// Whether the app could not read the box's text
  /// ([MzTableFiltering.invalid]): the box says so, to the eye and to
  /// screen readers.
  final bool invalid;
}

/// Builds a column's filter box ([MzTableFiltering.inputBuilder]); null
/// keeps the table's own box for it (a typed box for text, number and
/// date columns), so a builder may replace only some kinds, as
/// `MzMaterialTableSlots.filterInput` does.
typedef MzColumnFilterFieldBuilder = Widget? Function(
  BuildContext context,
  MzColumnFilterField field,
);

/// Filtering in a table ([MzSliverTable.filtering]): a [filterRow] of
/// inputs pinned under the header, one per column.
///
/// Follows `TextField(onChanged:)`: the table never filters its rows. Each
/// box reports what was typed in its column through [onChanged]; the app
/// keeps the inputs (and gives them back as [inputs], which the boxes show
/// and the header marks as filtered) and gives the table the rows that
/// pass:
///
/// ```dart
/// filtering: MzTableFiltering(
///   inputs: _inputs,
///   onChanged: (change) => setState(() {
///     _inputs = change.applyTo(_inputs);
///     _rows = _filter(_all, _inputs);
///   }),
/// ),
/// ```
///
/// The text being typed in a box is screen state, not the filter: it is
/// the table controller's draft for the column
/// ([MzTableController.filterDraft]), which outlives the box (a new table
/// over the same controller shows it), as an app's
/// `TextEditingController` outlives the `TextField` that shows it.
///
/// The boxes, the header and the value counts read [inputs], [invalid],
/// [inputFor], [inputBuilder] and [height] as the header builds: keep the
/// same objects while nothing changes (a new map or a new closure builds
/// the header again), as `SliverChildBuilderDelegate`'s builder. The
/// callbacks are read when the user acts.
///
/// collection_view's `CVTable` does this through mz_collection's filters.
@immutable
class MzTableFiltering with Diagnosticable {
  /// Filtering that reports to [onChanged].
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

  /// Told what the user typed, ticked or picked in a column's box, as
  /// `TextField.onChanged` is: never for [inputs] the app gives. Read when
  /// the user acts, not compared.
  final ValueChanged<MzFilterChange>? onChanged;

  /// Whether a row of inputs shows under the header.
  final bool filterRow;

  /// What each column's box holds, by column id; the header shows these
  /// columns as filtered.
  final Map<Object, MzColumnFilterInput> inputs;

  /// The columns whose input the app could not read (its parser refused
  /// the text, as `>x` in a number box): their boxes show that the filter
  /// is invalid. The table parses nothing, so only the app knows.
  final Set<Object> invalid;

  /// The kind of each column's box; the column's own
  /// ([MzColumn.filterKind]) when null, else text for a column that shows
  /// data.
  final MzFilterInputKind Function(MzColumn column)? inputFor;

  /// The values a [MzFilterInputKind.set] box of a column offers; none
  /// when null.
  final List<Object?>? Function(MzColumn column)? valuesFor;

  /// The values of a column with the number of rows of each, counted by
  /// the app over the rows every other filter keeps (counting is data:
  /// the table counts nothing); read when a value checklist opens
  /// ([MzValueChecklist]). Without it, or when it returns null, there is
  /// no checklist.
  final Map<Object?, int>? Function(MzColumn column)? countsFor;

  /// Builds a column's box in place of the default one (null for a column
  /// keeps the default).
  final MzColumnFilterFieldBuilder? inputBuilder;

  /// The filter row's height; the theme's filter row height when null.
  final double? height;

  /// The kind of [column]'s box: [inputFor]'s, else the column's own
  /// ([MzColumn.filterKind]), else text for a column that shows data.
  /// The table's own columns (row numbers, the selection's checkbox) get
  /// none: they hold no data to filter by.
  MzFilterInputKind kindOf(MzColumn column) =>
      column.rowNumberStart != null ||
          column.id == MzRowReordering.handleColumnId
      ? .none
      : inputFor?.call(column) ??
            column.filterKind ??
            (column.showsData ? .text : .none);

  /// Whether column [id] is filtered: its input holds something.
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
