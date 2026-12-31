/// @docImport 'package:flutter/material.dart';
/// @docImport 'package:mz_table/src/columns/mz_column.dart';
/// @docImport 'package:mz_table/src/editing/mz_table_editing.dart';
/// @docImport 'package:mz_table/src/filtering/mz_value_checklist.dart';
/// @docImport 'package:mz_table/src/header/mz_table_header.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/selection/mz_checkbox_column.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_slots.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/footer/mz_table_status_bar.dart';

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;

/// Returns the ambient [TextScaler] from [context], normalized to
/// [TextScaler.noScaling] when unscaled to avoid asymmetric equality relayouts
/// in Flutter's [TextPainter] and `RenderEditable`.
@internal
TextScaler mzFieldTextScalerOf(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  return scaler == TextScaler.noScaling ? TextScaler.noScaling : scaler;
}

/// Returns the [TextDirection] of the first strong directional letter in
/// [text] (following Unicode's paragraph direction heuristic), or `null` if
/// [text] contains only digits, punctuation, or symbols.
@internal
TextDirection? mzTextDirectionOf(String text) {
  for (final c in text.runes) {
    if ((c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)) {
      return TextDirection.ltr;
    }
    if (c < 0xC0 || c == 0xD7 || c == 0xF7) continue;
    // Hebrew, Arabic, Syriac, Thaana, NKo, Samaritan, Mandaic and their
    // presentation forms, and the historic RTL scripts.
    if ((c >= 0x0590 && c <= 0x08FF) ||
        (c >= 0xFB1D && c <= 0xFDFF) ||
        (c >= 0xFE70 && c <= 0xFEFF) ||
        (c >= 0x10800 && c <= 0x10FFF) ||
        (c >= 0x1E800 && c <= 0x1EFFF)) {
      return TextDirection.rtl;
    }
    // Punctuation, symbols, combining marks, variation selectors and
    // full-width forms take no side.
    if ((c >= 0x0300 && c <= 0x036F) ||
        (c >= 0x2000 && c <= 0x2BFF) ||
        (c >= 0x3000 && c <= 0x303F) ||
        (c >= 0xFE00 && c <= 0xFE6F) ||
        (c >= 0xFF00 && c <= 0xFF20)) {
      continue;
    }
    return TextDirection.ltr;
  }
  return null;
}

/// Localized strings for the built-in UI chrome and accessibility semantics of
/// [MzTable].
///
/// Follows the pattern of [MaterialLocalizations]: widgets resolve strings via
/// [MzTableLocalizations.of], falling back to the English
/// [DefaultMzTableLocalizations] when no delegate is registered. Custom
/// translations are installed by adding a [LocalizationsDelegate] to the
/// application's `localizationsDelegates`, or overridden for a subtree with
/// [Localizations.override]. Consider extending [DefaultMzTableLocalizations]
/// rather than implementing this class directly so newly added strings inherit
/// English fallbacks without breaking subclasses.
///
/// ```dart
/// class SpanishTableLocalizations extends DefaultMzTableLocalizations {
///   const SpanishTableLocalizations();
///
///   @override
///   String get sortAscending => 'Ordenar ascendente';
///
///   @override
///   String get sortDescending => 'Ordenar descendente';
/// }
/// ```
///
/// See also:
///
///  * [DefaultMzTableLocalizations], which provides the default English
///    strings.
///  * [MzTableSemanticsLabels], which allows per-table overrides of screen
///    reader strings on [MzTableHeader.semanticsLabels].
///  * [MaterialLocalizations], the Material localization contract this class
///    complements.
abstract class MzTableLocalizations {
  /// Creates an [MzTableLocalizations] for const subclasses.
  const MzTableLocalizations();

  /// A [LocalizationsDelegate] that loads [DefaultMzTableLocalizations] for
  /// `en` locales.
  ///
  /// Registering this delegate is optional because [of] automatically falls
  /// back to [DefaultMzTableLocalizations] when no delegate is in scope.
  static const LocalizationsDelegate<MzTableLocalizations> delegate =
      _MzTableLocalizationsDelegate();

  /// Returns the [MzTableLocalizations] in effect for [context], falling back
  /// to `const DefaultMzTableLocalizations()` when none is registered.
  ///
  /// Captures the table's active strings via [InheritedTheme.capture] so
  /// routes opened from a table (dialogs, menus, side sheets, and slot pickers
  /// such as [MzTableSlots.showDatePicker]) inherit a surrounding
  /// [Localizations.override]. Inside a table or route, a nearer
  /// [Localizations.override] always takes precedence.
  static MzTableLocalizations of(BuildContext context) {
    final scope = context
        .getElementForInheritedWidgetOfExactType<_MzTableStringsScope>();
    var closer = false;
    if (scope != null) {
      context.visitAncestorElements((el) {
        if (identical(el, scope)) return false;
        if (el.widget is Localizations) {
          closer = true;
          return false;
        }
        return true;
      });
    }
    final nearest = scope != null && !closer
        ? null
        : Localizations.of<MzTableLocalizations>(context, MzTableLocalizations);
    return nearest ??
        context
            .dependOnInheritedWidgetOfExactType<_MzTableStringsScope>()
            ?.strings ??
        const DefaultMzTableLocalizations();
  }

  /// Captures the [MzTableLocalizations] of [context] for routes opened from
  /// within [child] while letting [child] itself continue reading the nearest
  /// [Localizations].
  @internal
  static Widget scope(BuildContext context, {required Widget child}) =>
      _MzTableStringsCapture(strings: of(context), child: child);

  /// The column menu label for sorting a column in ascending order.
  String get sortAscending;

  /// The column menu label for sorting a column in descending order.
  String get sortDescending;

  /// The column menu label for clearing the active sort on a column.
  String get clearSort;

  /// The column menu label for opening the column filter dialog.
  String get filterMenuItem;

  /// The column menu label for clearing the active filter on a column.
  String get clearFilter;

  /// Returns the column menu label for grouping rows by [column].
  String groupBy(String column);

  /// Returns the column menu label for removing grouping by [column].
  String ungroup(String column);

  /// The column menu label for pinning a column to the leading edge (left in
  /// LTR, right in RTL, so translations should avoid physical side names).
  String get pinLeading;

  /// The column menu label for pinning a column to the trailing edge (right in
  /// LTR, left in RTL, so translations should avoid physical side names).
  String get pinTrailing;

  /// The column menu label for unpinning a column.
  String get unpin;

  /// The column menu label for pinning every column up to and including the
  /// current column to the leading edge.
  String get pinUpToHere;

  /// The column menu label for unpinning all leading pinned columns.
  String get unpinLeading;

  /// The column menu label for sizing a single column to fit its content.
  String get autoFitWidth;

  /// The column menu label for sizing every column to fit its content.
  String get autoFitAllColumns;

  /// The column menu label for distributing the table width across columns.
  String get sizeColumnsToFit;

  /// The column menu label for hiding a column.
  String get hideColumn;

  /// The column menu label for minimizing a column to a narrow strip.
  String get minimizeColumn;

  /// The column menu label and header tooltip for restoring a minimized
  /// column's width.
  String get restoreColumn;

  /// The column menu label for opening the column visibility chooser.
  String get chooseColumnsMenuItem;

  /// Returns the filter dialog title for [column].
  String filterTitle(String column);

  /// The placeholder hint for the "contains" text filter field.
  String get containsHint;

  /// The filter dialog action label for clearing the filter.
  String get clear;

  /// The filter dialog action label for applying the filter.
  String get apply;

  // The strings below came after the first translations: each has an
  // English default here, so a translation written before them still
  // compiles (and shows English until it overrides them).

  /// The placeholder hint for the search input inside [MzValueChecklist].
  ///
  /// Defaults to `'Search'`.
  String get filterSearchHint => 'Search';

  /// The checklist entry label that toggles all listed values in
  /// [MzValueChecklist].
  ///
  /// Defaults to `'(Select all)'`.
  String get filterSelectAll => '(Select all)';

  /// The checklist entry label representing empty or `null` values in
  /// [MzValueChecklist].
  ///
  /// Defaults to `'(Blanks)'`.
  String get filterBlanks => '(Blanks)';

  /// What a value checklist says when its search leaves no value to list.
  ///
  /// Defaults to `'No matching values'`.
  String get filterNoMatches => 'No matching values';

  /// The semantic state label announced for a selected row on iOS VoiceOver
  /// when keyboard focus moves between rows.
  ///
  /// Defaults to `'selected'`.
  String get rowSelected => 'selected';

  /// The semantic header action label for moving a column one position left
  /// when column reordering is enabled.
  ///
  /// Defaults to `'Move left'`.
  String get moveColumnLeft => 'Move left';

  /// The semantic header action label for moving a column one position right
  /// when column reordering is enabled.
  ///
  /// Defaults to `'Move right'`.
  String get moveColumnRight => 'Move right';

  /// What a screen reader says for the drag handle of a row and for the header
  /// of the handle column (`MzRowReordering.showHandleColumn`).
  ///
  /// Defaults to `'Move row'`.
  String get moveRow => 'Move row';

  /// Returns the screen-reader announcement after a paste operation rejected
  /// [count] cells due to parse or validation failures.
  ///
  /// Defaults to English singular/plural phrasing formatted with
  /// [formatCount].
  String pasteRejected(int count) => count == 1
      ? '${formatCount(1)} pasted cell was not accepted'
      : '${formatCount(count)} pasted cells were not accepted';

  /// Returns the tooltip and screen-reader string for a cell's
  /// [MzValidation.warning] [message].
  ///
  /// Defaults to `'Warning: $message'`.
  String validationWarning(String message) => 'Warning: $message';

  /// Returns the tooltip and screen-reader string for a cell's
  /// [MzValidation.info] [message].
  ///
  /// Defaults to `'Info: $message'`.
  String validationInfo(String message) => 'Info: $message';

  /// The title of the column chooser dialog and columns panel.
  String get columns;

  /// The action label for closing the column chooser.
  String get done;

  /// The label for the totals summary row in exports.
  String get total;

  /// Returns the semantic label for [column]'s filter row input.
  String filterRowLabel(String column);

  /// The placeholder hint for numeric filter row inputs.
  String get numberFilterHint;

  /// The placeholder hint for date filter row inputs.
  String get dateFilterHint;

  /// The error message for a numeric or date filter whose text cannot be
  /// parsed.
  String get invalidFilter;

  /// The filter row label representing an unfiltered set or boolean column.
  String get filterAll;

  /// Returns the filter row label summarizing a set filter with [count]
  /// selected values.
  String filterSelected(int count);

  /// The filter row label for a boolean filter matching `true` values.
  String get filterYes;

  /// The filter row label for a boolean filter matching `false` values.
  String get filterNo;

  /// The semantic value announced for a checked boolean cell.
  String get cellChecked;

  /// The semantic value announced for an unchecked boolean cell.
  String get cellNotChecked;

  /// The tooltip for the date range picker button in a date filter input.
  String get pickDateRange;

  /// Returns the semantic drag-handle label for reordering [column] in the
  /// columns panel.
  String reorderColumn(String column);

  /// Returns the tooltip for the pin menu of [column] in the columns panel.
  String pinColumn(String column);

  /// The hint displayed in the group panel when no columns are grouped.
  String get groupPanelHint;

  /// The semantic label for the select-all checkbox in a selection column
  /// header.
  String get selectAllRows;

  /// The fallback column name for an untitled [MzCheckboxColumn] in the column
  /// chooser, columns panel, and screen-reader cell positions.
  String get selectionColumnTitle;

  /// Returns the semantic label for the selection checkbox of the row
  /// identified by [row].
  String selectRow(String row);

  /// The fallback human-readable name for a column without [MzColumn.title]
  /// (never exposing its internal id).
  String get untitledColumn;

  /// The semantic action label on a column header that opens its column menu.
  String get columnMenu;

  /// Returns the semantic resize hint for a resizable column named [label]
  /// (describing keyboard resize shortcuts Alt+Left and Alt+Right).
  String resizeColumn(String label);

  /// Returns the semantic width description for a resizable column that is
  /// [pixels] logical pixels wide, formatting numbers with [formatCount].
  String columnWidth(int pixels);

  /// Returns the fallback semantic name for an unlabeled collapsible column
  /// group spanning [columns] leaf columns, formatting numbers with
  /// [formatCount].
  String columnGroup(int columns);

  /// Returns a disambiguated semantic label for the [number]th row swipe
  /// action labeled [label], formatting numbers with [formatCount].
  String numberedAction(String label, int number);

  /// The semantic header value for a column sorted in ascending order.
  String get sortedAscending;

  /// The semantic header value for a column sorted in descending order.
  String get sortedDescending;

  /// The semantic header value for a column with an active filter.
  String get filtered;

  /// The semantic tap hint for a sortable column header.
  String get sortHint;

  /// The semantic hint for an editable body cell.
  String get editableCell;

  /// The semantic hint for a body cell whose edit is currently saving.
  String get savingCell;

  /// The semantic action label that opens an editable body cell's editor.
  String get editCell;

  /// Returns the semantic header value for a column's one-based sort [index]
  /// during multi-column sorting.
  String sortPriority(int index);

  /// Returns the semantic label for an expandable group, tree, or detail
  /// toggle displaying [label] with state [expanded].
  String toggleLabel(String label, {required bool expanded});

  /// The placeholder hint for the quick-filter search field.
  String get quickFilterHint;

  /// The tooltip and semantic label for the quick-filter clear button.
  String get clearQuickFilter;

  /// The semantic label for an unloaded placeholder row
  /// ([MzTableRowKind.placeholder]).
  String get loadingRow;

  /// The action label for dismissing a dialog without applying changes.
  String get cancel;

  /// Returns the semantic description for a cell's [note] ([MzColumn.noteOf]),
  /// announced after its cell position.
  String cellNote(String note);

  /// Returns the semantic position description for a body cell, given its
  /// column [header] and one-based [row] of [rowCount] and [column] of
  /// [columnCount].
  ///
  /// Announced after the cell's text and also spoken when the keyboard cell
  /// cursor moves on iOS VoiceOver.
  String cellPosition({
    required String header,
    required int row,
    required int rowCount,
    required int column,
    required int columnCount,
  });

  /// Returns the semantic label for one-based [row] of [rowCount].
  String rowPosition(int row, int rowCount);

  /// Returns the semantic summary for the table with [rowCount] rows and
  /// [columnCount] visible columns.
  String tableSummary(int rowCount, int columnCount);

  /// The context menu label for copying the active cell, range, or selected
  /// rows.
  String get copy;

  /// The semantic label for the modal barrier that dismisses an open menu.
  String get dismissMenu;

  /// The context menu label for copying cells along with a header row.
  String get copyWithHeaders;

  /// The context menu label for copying an entire row.
  String get copyRow;

  /// The pager label beside the page-size dropdown.
  String get rowsPerPage;

  /// Returns the pager range label showing one-based rows [first] through
  /// [last] of [total].
  ///
  /// When [totalIsApproximate] is `true`, indicates that [total] is an
  /// estimate (for example, from a lazy data source).
  String pageRange(
    int first,
    int last,
    int total, {
    bool totalIsApproximate = false,
  });

  /// The pager tooltip for navigating to the first page.
  String get firstPage;

  /// The pager tooltip for navigating to the previous page.
  String get previousPage;

  /// The pager tooltip for navigating to the next page.
  String get nextPage;

  /// The pager tooltip for navigating to the last page.
  String get lastPage;

  /// Returns the status bar label displaying the total [count] of rows.
  String rowCount(int count);

  /// What the table says when a copy, cut or paste cannot act on cells picked
  /// far apart.
  String get severalSelections;

  /// Returns the status bar label displaying the [count] of selected rows.
  String selectedRowCount(int count);

  /// Returns the status bar label for range aggregate [name] with formatted
  /// [value].
  String rangeAggregate(MzRangeAggregate name, String value);

  /// Returns the default group header label for a group whose shared value is
  /// [value] containing [count] rows.
  String groupLabel(String value, int count);

  /// Formats a whole number [count] for display across built-in strings
  /// (counts, positions, pager ranges, widths, and sort badges).
  ///
  /// Overriding this method localizes numeric digits throughout all default
  /// strings.
  String formatCount(int count);

  /// The header and grid semantic strings packaged as an
  /// [MzTableSemanticsLabels] with every field populated.
  ///
  /// Tables merge [MzTableHeader.semanticsLabels] over this value via
  /// [MzTableSemanticsLabels.merge]. Because [MzTableSemanticsLabels]
  /// implements value equality, repeated reads on the same instance compare
  /// equal.
  MzTableSemanticsLabels get semanticsLabels => MzTableSemanticsLabels(
    sortedAscending: sortedAscending,
    sortedDescending: sortedDescending,
    filtered: filtered,
    sortHint: sortHint,
    sortPriority: sortPriority,
    cellPosition: cellPosition,
    rowPosition: rowPosition,
    tableSummary: tableSummary,
  );
}

/// Default English implementation of [MzTableLocalizations].
///
/// Subclasses can override individual getters or methods while inheriting
/// English fallbacks for all remaining strings.
///
/// See also:
///
///  * [MzTableLocalizations], the base interface for table localizations.
class DefaultMzTableLocalizations extends MzTableLocalizations {
  /// Creates a [DefaultMzTableLocalizations] providing English table strings.
  const DefaultMzTableLocalizations();

  /// Loads [DefaultMzTableLocalizations] synchronously for [locale] in a
  /// custom [LocalizationsDelegate], matching
  /// [DefaultMaterialLocalizations.load].
  static Future<MzTableLocalizations> load(Locale locale) =>
      SynchronousFuture<MzTableLocalizations>(
        const DefaultMzTableLocalizations(),
      );

  @override
  String get sortAscending => 'Sort ascending';

  @override
  String get sortDescending => 'Sort descending';

  @override
  String get clearSort => 'Clear sort';

  @override
  String get filterMenuItem => 'Filter…';

  @override
  String get clearFilter => 'Clear filter';

  @override
  String groupBy(String column) => 'Group by $column';

  @override
  String ungroup(String column) => 'Ungroup $column';

  @override
  String get pinLeading => 'Pin to start';

  @override
  String get pinTrailing => 'Pin to end';

  @override
  String get unpin => 'Unpin';

  @override
  String get pinUpToHere => 'Pin up to here';

  @override
  String get unpinLeading => 'Unpin leading columns';

  @override
  String get autoFitWidth => 'Auto-fit width';

  @override
  String get autoFitAllColumns => 'Auto-fit all columns';

  @override
  String get sizeColumnsToFit => 'Size columns to fit';

  @override
  String get hideColumn => 'Hide column';

  @override
  String get minimizeColumn => 'Minimize column';

  @override
  String get restoreColumn => 'Restore column';

  @override
  String get chooseColumnsMenuItem => 'Columns…';

  @override
  String filterTitle(String column) => 'Filter $column';

  @override
  String get containsHint => 'Contains…';

  @override
  String get clear => 'Clear';

  @override
  String get apply => 'Apply';

  @override
  String get columns => 'Columns';

  @override
  String get done => 'Done';

  @override
  String get total => 'Total';

  @override
  String filterRowLabel(String column) => 'Filter $column';

  @override
  String get numberFilterHint => '=, <, >, a..b';

  @override
  String get dateFilterHint => 'yyyy-mm-dd, a..b';

  @override
  String get invalidFilter => 'Invalid filter';

  @override
  String get filterAll => 'All';

  @override
  String filterSelected(int count) => '${formatCount(count)} selected';

  @override
  String get filterYes => 'Yes';

  @override
  String get filterNo => 'No';

  @override
  String get cellChecked => 'checked';

  @override
  String get cellNotChecked => 'not checked';

  @override
  String get pickDateRange => 'Pick dates';

  @override
  String reorderColumn(String column) => 'Reorder $column';

  @override
  String pinColumn(String column) => 'Pin $column';

  @override
  String get groupPanelHint => 'Drag a column header here to group by it';

  @override
  String get selectAllRows => 'Select all rows';

  @override
  String get selectionColumnTitle => 'Select';

  @override
  String selectRow(String row) => 'Select $row';

  @override
  String get untitledColumn => 'Untitled column';

  @override
  String get columnMenu => 'Column menu';

  @override
  String resizeColumn(String label) => 'Alt+Left or Alt+Right resizes $label';

  @override
  String columnWidth(int pixels) => '${formatCount(pixels)} pixels wide';

  @override
  String columnGroup(int columns) =>
      'Column group, ${formatCount(columns)} '
      '${columns == 1 ? 'column' : 'columns'}';

  @override
  String numberedAction(String label, int number) =>
      '$label (${formatCount(number)})';

  @override
  String get sortedAscending => 'sorted ascending';

  @override
  String get sortedDescending => 'sorted descending';

  @override
  String get filtered => 'filtered';

  @override
  String get sortHint => 'sort';

  @override
  String get editableCell => 'editable';

  @override
  String get savingCell => 'saving';

  @override
  String get editCell => 'Edit';

  @override
  String sortPriority(int index) => 'sort priority ${formatCount(index)}';

  @override
  String get quickFilterHint => 'Search';

  @override
  String get clearQuickFilter => 'Clear search';

  @override
  String get copy => 'Copy';

  @override
  String get dismissMenu => 'Dismiss menu';

  @override
  String get copyWithHeaders => 'Copy with headers';

  @override
  String get copyRow => 'Copy row';

  @override
  String get rowsPerPage => 'Rows per page';

  @override
  String pageRange(
    int first,
    int last,
    int total, {
    bool totalIsApproximate = false,
  }) => total == 0
      ? '${formatCount(0)} of ${formatCount(0)}'
      : '${formatCount(first)}–${formatCount(last)} of '
            '${totalIsApproximate ? 'about ' : ''}${formatCount(total)}';

  @override
  String get firstPage => 'First page';

  @override
  String get previousPage => 'Previous page';

  @override
  String get nextPage => 'Next page';

  @override
  String get lastPage => 'Last page';

  @override
  String rowCount(int count) =>
      '${formatCount(count)} ${count == 1 ? 'row' : 'rows'}';

  @override
  String get severalSelections => "This can't be done on several selections";

  @override
  String selectedRowCount(int count) => '${formatCount(count)} selected';

  @override
  String groupLabel(String value, int count) =>
      '$value (${formatCount(count)})';

  @override
  String formatCount(int count) => '$count';

  @override
  String rangeAggregate(MzRangeAggregate name, String value) =>
      '${switch (name) {
        MzRangeAggregate.count => 'Count',
        MzRangeAggregate.sum => 'Sum',
        MzRangeAggregate.average => 'Average',
        MzRangeAggregate.min => 'Min',
        MzRangeAggregate.max => 'Max',
      }}: $value';

  @override
  String toggleLabel(String label, {required bool expanded}) =>
      '$label, ${expanded ? 'expanded' : 'collapsed'}';

  @override
  String get loadingRow => 'Loading';

  @override
  String get cancel => 'Cancel';

  @override
  String cellNote(String note) => 'Note: $note';

  @override
  String cellPosition({
    required String header,
    required int row,
    required int rowCount,
    required int column,
    required int columnCount,
  }) =>
      '$header, row ${formatCount(row)} of ${formatCount(rowCount)}, '
      'column ${formatCount(column)} of ${formatCount(columnCount)}';

  @override
  String rowPosition(int row, int rowCount) =>
      'Row ${formatCount(row)} of ${formatCount(rowCount)}';

  @override
  String tableSummary(int rowCount, int columnCount) =>
      'Table, ${formatCount(rowCount)} ${rowCount == 1 ? 'row' : 'rows'}, '
      '${formatCount(columnCount)} '
      '${columnCount == 1 ? 'column' : 'columns'}';
}

// Captures a table's active MzTableLocalizations so InheritedTheme.capture
// wraps routes opened from the table in _MzTableStringsScope without affecting
// lookups inside the table itself.
class _MzTableStringsCapture extends InheritedTheme {
  const _MzTableStringsCapture({required this.strings, required super.child});

  final MzTableLocalizations strings;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      _MzTableStringsScope(strings: strings, child: child);

  // Nothing depends on it; capture reads it without a dependency.
  @override
  bool updateShouldNotify(_MzTableStringsCapture oldWidget) => false;
}

// Exposes captured MzTableLocalizations inside routes opened from a table,
// propagating into nested routes opened from those routes.
class _MzTableStringsScope extends InheritedTheme {
  const _MzTableStringsScope({required this.strings, required super.child});

  final MzTableLocalizations strings;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      _MzTableStringsScope(strings: strings, child: child);

  @override
  bool updateShouldNotify(_MzTableStringsScope oldWidget) =>
      strings != oldWidget.strings;
}

class _MzTableLocalizationsDelegate
    extends LocalizationsDelegate<MzTableLocalizations> {
  const _MzTableLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'en';

  @override
  Future<MzTableLocalizations> load(Locale locale) =>
      DefaultMzTableLocalizations.load(locale);

  @override
  bool shouldReload(_MzTableLocalizationsDelegate old) => false;
}

/// Signature for a function that formats the semantic position of a body cell
/// for assistive technology.
///
/// See [MzTableSemanticsLabels.cellPosition].
typedef MzCellPositionLabel = String Function({
  required String header,
  required int row,
  required int rowCount,
  required int column,
  required int columnCount,
});

/// Per-table overrides for screen-reader labels announced for headers, rows,
/// cells, and the table summary.
///
/// Supplied to [MzTableHeader.semanticsLabels] and merged over
/// [MzTableLocalizations.semanticsLabels] via [merge]. Any field left `null`
/// preserves the active locale's string, analogous to how [TextStyle] merges
/// non-null fields over an inherited style.
///
/// ```dart
/// const MzTableHeader(
///   semanticsLabels: MzTableSemanticsLabels(
///     sortHint: 'Double tap to sort column',
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzTableLocalizations], which supplies the default localized strings
///    underlying these overrides.
///  * [MzTableHeader.semanticsLabels], where per-table overrides are attached.
@immutable
class MzTableSemanticsLabels with Diagnosticable {
  /// Creates an [MzTableSemanticsLabels] with optional semantic overrides.
  ///
  /// Any field left `null` inherits the corresponding string from
  /// [MzTableLocalizations].
  const MzTableSemanticsLabels({
    this.sortedAscending,
    this.sortedDescending,
    this.filtered,
    this.sortHint,
    this.sortPriority,
    this.cellPosition,
    this.rowPosition,
    this.tableSummary,
  });

  /// Function that formats the semantic position hint of a body cell (and the
  /// keyboard cell cursor announcement on iOS VoiceOver).
  final MzCellPositionLabel? cellPosition;

  /// Function that formats the semantic label for a one-based row position
  /// within the total row count.
  final String Function(int row, int rowCount)? rowPosition;

  /// Function that formats the semantic summary of the table from its row
  /// count and visible column count.
  final String Function(int rowCount, int columnCount)? tableSummary;

  /// The semantic header value for a column sorted in ascending order.
  final String? sortedAscending;

  /// The semantic header value for a column sorted in descending order.
  final String? sortedDescending;

  /// The semantic header value for a column with an active filter.
  final String? filtered;

  /// The semantic tap hint for a sortable column header.
  final String? sortHint;

  /// Function that formats the semantic header value for a column's one-based
  /// sort priority index during multi-column sorting.
  final String Function(int index)? sortPriority;

  /// Creates a copy of these semantic labels with the given fields replaced.
  ///
  /// Pass `null` explicitly for any field to clear it; omit it to preserve the
  /// existing value.
  MzTableSemanticsLabels copyWith({
    Object? sortedAscending = _unset,
    Object? sortedDescending = _unset,
    Object? filtered = _unset,
    Object? sortHint = _unset,
    Object? sortPriority = _unset,
    Object? cellPosition = _unset,
    Object? rowPosition = _unset,
    Object? tableSummary = _unset,
  }) => MzTableSemanticsLabels(
    sortedAscending: _opt(sortedAscending, this.sortedAscending),
    sortedDescending: _opt(sortedDescending, this.sortedDescending),
    filtered: _opt(filtered, this.filtered),
    sortHint: _opt(sortHint, this.sortHint),
    sortPriority: _opt(sortPriority, this.sortPriority),
    cellPosition: _opt(cellPosition, this.cellPosition),
    rowPosition: _opt(rowPosition, this.rowPosition),
    tableSummary: _opt(tableSummary, this.tableSummary),
  );

  /// Returns a new [MzTableSemanticsLabels] with the non-null fields of
  /// [other] layered over these labels.
  ///
  /// Returns `this` when [other] is `null`.
  MzTableSemanticsLabels merge(MzTableSemanticsLabels? other) => other == null
      ? this
      : MzTableSemanticsLabels(
          sortedAscending: other.sortedAscending ?? sortedAscending,
          sortedDescending: other.sortedDescending ?? sortedDescending,
          filtered: other.filtered ?? filtered,
          sortHint: other.sortHint ?? sortHint,
          sortPriority: other.sortPriority ?? sortPriority,
          cellPosition: other.cellPosition ?? cellPosition,
          rowPosition: other.rowPosition ?? rowPosition,
          tableSummary: other.tableSummary ?? tableSummary,
        );

  @override
  bool operator ==(Object other) =>
      other is MzTableSemanticsLabels &&
      other.sortedAscending == sortedAscending &&
      other.sortedDescending == sortedDescending &&
      other.filtered == filtered &&
      other.sortHint == sortHint &&
      other.sortPriority == sortPriority &&
      other.cellPosition == cellPosition &&
      other.rowPosition == rowPosition &&
      other.tableSummary == tableSummary;

  @override
  int get hashCode => Object.hash(
    sortedAscending,
    sortedDescending,
    filtered,
    sortHint,
    sortPriority,
    cellPosition,
    rowPosition,
    tableSummary,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(ObjectFlagProperty<Function>.has('cellPosition', cellPosition))
      ..add(ObjectFlagProperty<Function>.has('rowPosition', rowPosition))
      ..add(ObjectFlagProperty<Function>.has('tableSummary', tableSummary))
      ..add(
        StringProperty('sortedAscending', sortedAscending, defaultValue: null),
      )
      ..add(
        StringProperty(
          'sortedDescending',
          sortedDescending,
          defaultValue: null,
        ),
      )
      ..add(StringProperty('filtered', filtered, defaultValue: null))
      ..add(StringProperty('sortHint', sortHint, defaultValue: null))
      ..add(ObjectFlagProperty<Function>.has('sortPriority', sortPriority));
  }
}
