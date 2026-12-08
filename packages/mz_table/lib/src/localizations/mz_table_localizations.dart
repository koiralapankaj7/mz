/// @docImport 'package:material_ui/material_ui.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/footer/mz_table_status_bar.dart';

/// The text scaler of a table's text field around [context]: the
/// `MediaQuery`'s, with no scaling given as [TextScaler.noScaling] itself.
/// It normalizes a value around Flutter's one-way `TextScaler` equality.
///
/// `SystemTextScaler(1.0) == TextScaler.noScaling` is true, but
/// `TextScaler.noScaling == SystemTextScaler(1.0)` is false, and Flutter
/// compares the two in opposite orders:
///
/// - `TextPainter.textScaler`'s setter (flutter/lib/src/painting/
///   text_painter.dart:918) tests `value == _textScaler`, so a painter
///   that holds `noScaling` (a field's first build) keeps it when given
///   the system scaler;
/// - `RenderEditable.textScaler`'s setter (flutter/lib/src/rendering/
///   editable.dart:1040) tests its painter's [TextPainter.textScaler]
///   against the new value with the painter's on the left, which is then
///   `noScaling == SystemTextScaler`: false, so it marks the field for
///   layout on every build.
///
/// The table passes the `MediaQuery`'s instance unchanged otherwise; given
/// as `noScaling`, both compare equal and an equal build lays out nothing
/// (contract A5: every table build updates the cells on screen).
@internal
TextScaler mzFieldTextScalerOf(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  return scaler == TextScaler.noScaling ? TextScaler.noScaling : scaler;
}

/// The direction of [text]'s first strong letter (Unicode's rule for a
/// paragraph's own direction, as HTML's `dir="auto"`), or null when it has
/// none (digits, punctuation, symbols).
///
/// A built-in string laid out in its own direction keeps its punctuation
/// in place in a table of the other direction: English "Contains…" in an
/// RTL table, not "…Contains".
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

/// Strings of the table's built-in UI and semantics.
///
/// Follows `MaterialLocalizations`: looked up with [of], the English
/// [DefaultMzTableLocalizations] without a delegate in scope. Provide
/// translations by adding a [LocalizationsDelegate] of a subclass to the
/// app's `localizationsDelegates`; a [Localizations.override] changes them
/// for a subtree. Extend [DefaultMzTableLocalizations] rather than
/// implementing this class: strings added later then fall back to English
/// instead of breaking the build.
///
/// See also:
///
///  * [DefaultMzTableLocalizations], the English strings.
///  * [MaterialLocalizations], the Material strings this class sits beside.
abstract class MzTableLocalizations {
  /// Const constructor for subclasses.
  const MzTableLocalizations();

  /// Loads the English strings for `en` locales. Optional: [of] falls
  /// back to them without a delegate.
  static const LocalizationsDelegate<MzTableLocalizations> delegate =
      _MzTableLocalizationsDelegate();

  /// The strings in scope, or the English defaults.
  ///
  /// Below a table these are the strings the table was built with, also
  /// inside the dialogs, menus and sheets opened from it: they are carried
  /// into routes with [InheritedTheme.capture], as `showDialog` and
  /// `showMenu` carry the themes. So a [Localizations.override] around a
  /// table also reaches its dialogs, including the ones its slots open
  /// (`MzTableSlots.showDatePicker`).
  ///
  /// Inside the table itself the nearest [Localizations] apply, so a
  /// [Localizations.override] in a cell or an editor changes the strings
  /// below it. Inside a route opened from a table, whichever of the carried
  /// strings or a closer [Localizations.override] is nearer wins.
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
    if (scope != null && !closer) {
      return context
          .dependOnInheritedWidgetOfExactType<_MzTableStringsScope>()!
          .strings;
    }
    return Localizations.of<MzTableLocalizations>(
          context,
          MzTableLocalizations,
        ) ??
        context
            .dependOnInheritedWidgetOfExactType<_MzTableStringsScope>()
            ?.strings ??
        const DefaultMzTableLocalizations();
  }

  /// Marks the strings of [context] ([of]) for the routes opened from
  /// inside [child] ([InheritedTheme.capture]); [child] itself keeps
  /// reading the nearest [Localizations].
  @internal
  static Widget scope(BuildContext context, {required Widget child}) =>
      _MzTableStringsCapture(strings: of(context), child: child);

  /// Column menu: sort the column ascending.
  String get sortAscending;

  /// Column menu: sort the column descending.
  String get sortDescending;

  /// Column menu: remove the sort.
  String get clearSort;

  /// Column menu: open the filter dialog.
  String get filterMenuItem;

  /// Column menu: remove the column's filter.
  String get clearFilter;

  /// Column menu: group rows by [column].
  String groupBy(String column);

  /// Column menu: stop grouping by [column].
  String ungroup(String column);

  /// Column menu: pin the column to the leading side (the left in
  /// left-to-right text, the right in right-to-left text), so the text
  /// should not name a physical side.
  String get pinLeading;

  /// Column menu: pin the column to the trailing side (the right in
  /// left-to-right text, the left in right-to-left text), so the text
  /// should not name a physical side.
  String get pinTrailing;

  /// Column menu: unpin the column.
  String get unpin;

  /// Column menu: pin every column up to and including this one to the
  /// leading side.
  String get pinUpToHere;

  /// Column menu: unpin every leading column.
  String get unpinLeading;

  /// Column menu: fit the column's width to its content.
  String get autoFitWidth;

  /// Column menu: fit every column's width to its content.
  String get autoFitAllColumns;

  /// Column menu: share the table's width among the columns.
  String get sizeColumnsToFit;

  /// Column menu: hide the column.
  String get hideColumn;

  /// Column menu: minimize the column to a narrow strip.
  String get minimizeColumn;

  /// Column menu, and the tooltip of a minimized column's header: restore
  /// the column's width.
  String get restoreColumn;

  /// Column menu: open the column chooser.
  String get chooseColumnsMenuItem;

  /// Filter dialog title for [column].
  String filterTitle(String column);

  /// Filter dialog: hint of the "contains" text field.
  String get containsHint;

  /// Filter dialog: remove the filter.
  String get clear;

  /// Filter dialog: apply the filter.
  String get apply;

  // The strings below came after the first translations: each has an
  // English default here, so a translation written before them still
  // compiles (and shows English until it overrides them).

  /// Value filter (`MzValueChecklist`): hint of the box that narrows the
  /// listed values. English by default.
  String get filterSearchHint => 'Search';

  /// Value filter (`MzValueChecklist`): the entry that checks or clears
  /// every listed value. English by default.
  String get filterSelectAll => '(Select all)';

  /// Value filter (`MzValueChecklist`): the entry of the empty values
  /// (null and blank text). English by default.
  String get filterBlanks => '(Blanks)';

  /// Semantics: the selected state of a row, in the announcement of the
  /// keyboard's focused row on iOS (whose VoiceOver does not follow the
  /// focus). English by default.
  String get rowSelected => 'selected';

  /// Semantics: the header action that moves a column one place to the
  /// left on screen, with column reorder on. English by default.
  String get moveColumnLeft => 'Move left';

  /// Semantics: the header action that moves a column one place to the
  /// right on screen, with column reorder on. English by default.
  String get moveColumnRight => 'Move right';

  /// Announced to screen readers after a paste that left [count] cells
  /// unwritten (text a column does not parse, a value its validation
  /// refuses); each such cell shows its error. English by default.
  String pasteRejected(int count) => count == 1
      ? '${formatCount(1)} pasted cell was not accepted'
      : '${formatCount(count)} pasted cells were not accepted';

  /// A cell's validation warning (`MzValidation.warning`) as its tooltip
  /// and screen readers give it. English by default.
  String validationWarning(String message) => 'Warning: $message';

  /// A cell's validation info note (`MzValidation.info`) as its tooltip
  /// and screen readers give it. English by default.
  String validationInfo(String message) => 'Info: $message';

  /// Column chooser title.
  String get columns;

  /// Column chooser: close.
  String get done;

  /// Label of the totals row in exports.
  String get total;

  /// Filter row: semantics label of [column]'s filter input.
  String filterRowLabel(String column);

  /// Filter row: hint of a number filter input.
  String get numberFilterHint;

  /// Filter row: hint of a date filter input.
  String get dateFilterHint;

  /// Filter row: message of a number or date input whose text does not
  /// parse.
  String get invalidFilter;

  /// Filter row: a set or boolean filter that keeps every row.
  String get filterAll;

  /// Filter row: a set filter keeping [count] values.
  String filterSelected(int count);

  /// Filter row: boolean filter keeping true values.
  String get filterYes;

  /// Filter row: boolean filter keeping false values.
  String get filterNo;

  /// Semantics: a boolean cell that is checked.
  String get cellChecked;

  /// Semantics: a boolean cell that is not checked.
  String get cellNotChecked;

  /// Filter row: tooltip of the date range picker button.
  String get pickDateRange;

  /// Column panel: drag handle that reorders [column].
  String reorderColumn(String column);

  /// Column panel: tooltip of [column]'s pin choice.
  String pinColumn(String column);

  /// Group panel: hint shown while no column is grouped.
  String get groupPanelHint;

  /// Semantics: the select-all checkbox of a selection column.
  String get selectAllRows;

  /// The name of a checkbox column (`MzCheckboxColumn`) without a title,
  /// in the column chooser, the columns panel and the cell position
  /// screen readers announce.
  String get selectionColumnTitle;

  /// Semantics: the label of a row's checkbox in a checkbox column, for
  /// the row named [row] (the text of its first data column), so a screen
  /// reader moving down the column tells the rows apart.
  String selectRow(String row);

  /// The name people hear and see for a column without an
  /// `MzColumn.title` (one with only a header builder): never its id.
  String get untitledColumn;

  /// Semantics: the action of a column header that opens its column menu.
  String get columnMenu;

  /// Semantics: the hint of a resizable column's header cell, the column
  /// called [label]: the keys that resize it (Alt+Left and Alt+Right on
  /// the focused header cell, its increase and decrease actions); its
  /// value is the column's width ([columnWidth]).
  String resizeColumn(String label);

  /// Semantics: a resizable column's width, [pixels] logical pixels wide,
  /// in its header cell's value (and the value its increase and decrease
  /// actions lead to). Numbers through [formatCount].
  String columnWidth(int pixels);

  /// Semantics: the name of a collapsible column group that has no label,
  /// [columns] leaf columns under it. Numbers through [formatCount].
  String columnGroup(int columns);

  /// Semantics: the [number]th of the row's swipe actions labelled
  /// [label] (screen readers tell actions apart by their labels).
  /// Numbers through [formatCount].
  String numberedAction(String label, int number);

  /// Semantics: header value of a column sorted ascending.
  String get sortedAscending;

  /// Semantics: header value of a column sorted descending.
  String get sortedDescending;

  /// Semantics: header value of a column with an active filter.
  String get filtered;

  /// Semantics: tap hint of a sortable column header.
  String get sortHint;

  /// Semantics: hint of a body cell that edits (F2, Enter, or typing).
  String get editableCell;

  /// Semantics: hint of a body cell whose edit is currently saving.
  String get savingCell;

  /// Semantics: the action that opens an editable body cell's editor.
  String get editCell;

  /// Semantics: header value of a column's 1-based sort [index] while more
  /// than one column is sorted.
  String sortPriority(int index);

  /// Semantics label of an expandable group, tree or detail cell showing
  /// [label].
  String toggleLabel(String label, {required bool expanded});

  /// Quick filter field: hint text.
  String get quickFilterHint;

  /// Quick filter field: clear button.
  String get clearQuickFilter;

  /// Semantics label of a row that has not loaded yet
  /// (a `MzTableRowKind.placeholder` row).
  String get loadingRow;

  /// Closes a dialog without applying it.
  String get cancel;

  /// Semantics: the note of a cell (`MzColumn.noteOf`), read after its
  /// position.
  String cellNote(String note);

  /// Semantics: where a body cell is, read after its text: its column
  /// [header], 1-based [row] of [rowCount] and [column] of [columnCount].
  /// Also announced when the keyboard cell cursor moves on iOS, whose
  /// VoiceOver does not read the focused cell by itself.
  String cellPosition({
    required String header,
    required int row,
    required int rowCount,
    required int column,
    required int columnCount,
  });

  /// Semantics: label of the 1-based [row] of [rowCount].
  String rowPosition(int row, int rowCount);

  /// Semantics: label of the whole table, with its [rowCount] rows and
  /// [columnCount] visible columns.
  String tableSummary(int rowCount, int columnCount);

  /// Context menu: copy the cell, or the selected range or rows.
  String get copy;

  /// Context menu: the screen-reader label of the barrier that closes
  /// an open menu.
  String get dismissMenu;

  /// Context menu: copy with a header row.
  String get copyWithHeaders;

  /// Context menu: copy the whole row.
  String get copyRow;

  /// Pager: label of the page size choice.
  String get rowsPerPage;

  /// Pager: the rows shown, [first] to [last] (1-based) of [total].
  ///
  /// [totalIsApproximate] is true when [total] is an estimate (a lazy
  /// source that does not know its row count yet).
  String pageRange(
    int first,
    int last,
    int total, {
    bool totalIsApproximate = false,
  });

  /// Pager: first page button.
  String get firstPage;

  /// Pager: previous page button.
  String get previousPage;

  /// Pager: next page button.
  String get nextPage;

  /// Pager: last page button.
  String get lastPage;

  /// Status bar: number of rows.
  String rowCount(int count);

  /// Status bar: number of selected rows.
  String selectedRowCount(int count);

  /// Status bar: aggregate [name] of the selected range and its [value].
  String rangeAggregate(MzRangeAggregate name, String value);

  /// Group row: the default label of a group of [count] rows whose shared
  /// value reads [value].
  String groupLabel(String value, int count);

  /// A whole number: every default string that says a number (positions,
  /// counts, the pager's range, widths, the sort badge) writes it with
  /// this, so overriding it alone localizes the digits.
  String formatCount(int count);

  /// The header semantics words as [MzTableSemanticsLabels], every one
  /// set; a table merges its header's labels into them
  /// ([MzTableSemanticsLabels.merge]). A value: two reads are equal.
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

/// The English [MzTableLocalizations]; extend it to change single strings.
class DefaultMzTableLocalizations extends MzTableLocalizations {
  /// Creates the English strings.
  const DefaultMzTableLocalizations();

  /// Loads the English strings, for a [LocalizationsDelegate] of an app's
  /// own (compare [DefaultMaterialLocalizations.load]).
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

/// The [MzTableLocalizations] of a table, kept for the routes opened from
/// it.
///
/// [MzTableLocalizations.of] never reads it, so a [Localizations.override]
/// inside the table still applies there; [InheritedTheme.capture] finds it
/// and wraps the route's content in a [_MzTableStringsScope].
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

/// The [MzTableLocalizations] of a table inside a route opened from it,
/// which [MzTableLocalizations.of] reads first; carried on into the routes
/// opened from that route.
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

/// Builds the position of a body cell read by assistive technology; see
/// [MzTableSemanticsLabels.cellPosition].
typedef MzCellPositionLabel = String Function({
  required String header,
  required int row,
  required int rowCount,
  required int column,
  required int columnCount,
});

/// Words assistive technology reads for a table: header states, and the
/// position of rows and cells. The table takes them from
/// [MzTableLocalizations.semanticsLabels]; pass these to
/// `MzTableHeader.semanticsLabels` to override some of them for one table.
///
/// A field left null keeps the localizations' words, as a [TextStyle]'s
/// null fields keep the inherited style: `MzTableSemanticsLabels(sortHint:
/// 'x')` changes the sort hint only, and the other words stay those of the
/// app's locale ([merge]).
///
/// See also:
///
///  * [MzTableLocalizations], whose strings these default to; a
///    [Localizations.override] with a delegate of your own changes them for
///    a whole subtree.
@immutable
class MzTableSemanticsLabels with Diagnosticable {
  /// Creates the labels; a null one keeps the localizations' words.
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

  /// Hint of a body cell (read after its text) and the announcement of
  /// the keyboard cell cursor on iOS: its column header and 1-based row
  /// and column of the counts.
  final MzCellPositionLabel? cellPosition;

  /// Label of a row: its 1-based position of the row count.
  final String Function(int row, int rowCount)? rowPosition;

  /// Label of the table: its row and visible column counts.
  final String Function(int rowCount, int columnCount)? tableSummary;

  /// Value of the column header sorted ascending.
  final String? sortedAscending;

  /// Value of the column header sorted descending.
  final String? sortedDescending;

  /// Value of a column header with an active filter.
  final String? filtered;

  /// Tap hint of a sortable column header ("double tap to sort").
  final String? sortHint;

  /// Value of a column header's 1-based sort index while more than one
  /// column is sorted.
  final String Function(int index)? sortPriority;

  /// These labels with the given ones replaced.
  MzTableSemanticsLabels copyWith({
    String? sortedAscending,
    String? sortedDescending,
    String? filtered,
    String? sortHint,
    String Function(int index)? sortPriority,
    MzCellPositionLabel? cellPosition,
    String Function(int row, int rowCount)? rowPosition,
    String Function(int rowCount, int columnCount)? tableSummary,
  }) => MzTableSemanticsLabels(
    sortedAscending: sortedAscending ?? this.sortedAscending,
    sortedDescending: sortedDescending ?? this.sortedDescending,
    filtered: filtered ?? this.filtered,
    sortHint: sortHint ?? this.sortHint,
    sortPriority: sortPriority ?? this.sortPriority,
    cellPosition: cellPosition ?? this.cellPosition,
    rowPosition: rowPosition ?? this.rowPosition,
    tableSummary: tableSummary ?? this.tableSummary,
  );

  /// These labels with [other]'s set (non-null) ones in their place; these
  /// when [other] is null. The table merges a header's labels into the
  /// localizations' ones ([MzTableLocalizations.semanticsLabels]).
  MzTableSemanticsLabels merge(MzTableSemanticsLabels? other) => other == null
      ? this
      : copyWith(
          sortedAscending: other.sortedAscending,
          sortedDescending: other.sortedDescending,
          filtered: other.filtered,
          sortHint: other.sortHint,
          sortPriority: other.sortPriority,
          cellPosition: other.cellPosition,
          rowPosition: other.rowPosition,
          tableSummary: other.tableSummary,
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
