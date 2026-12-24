/// @docImport 'package:mz_table/src/theme/mz_table_slots.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_width.dart';
import 'package:mz_table/src/editing/mz_cell_editor_theme.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart'
    show MzFilterInputKind;
import 'package:mz_table/src/localizations/mz_table_localizations.dart';

/// Preset value semantics and default behavior for an [MzColumn].
///
/// Analogous to [TextInputType] for text fields, an [MzColumnType] provides
/// default width, text alignment, display text, typed value extraction,
/// formatting, parsing, semantics text, filtering, validation, and cell editing
/// configuration. Any property explicitly configured on the [MzColumn] takes
/// precedence over the corresponding value on its [MzColumn.type].
///
/// Built-in factories cover common data types:
///
///  * [MzColumnType.number], which formats end-aligned numeric values.
///  * [MzColumnType.date], which formats calendar dates as ISO strings by
///    default.
///  * [MzColumnType.boolean], which paints centered check-mark indicators.
///  * [MzColumnType.choice], which selects values from a finite option list.
///
/// Each built-in type paints text directly without mounting a widget per cell,
/// sorts by its typed value, and supports inline editing when `editable: true`
/// is supplied (reporting committed values through [MzCellEditEnd]). Custom
/// types can be constructed directly with [MzColumnType.new] or by subclassing;
/// any field left `null` defers to the column's own default.
///
/// ```dart
/// MzColumn(
///   id: 'age',
///   title: 'Age',
///   type: MzColumnType.number(
///     value: (row) => people[row].age,
///     editable: true,
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzColumn.type], where a column type is attached.
///  * [MzTableEditing], which enables inline cell editing on a table.
///  * [MzTableThemeData.editorTheme], which themes built-in cell editors.
@immutable
class MzColumnType {
  /// Creates an [MzColumnType] with the given default column properties.
  const MzColumnType({
    this.width,
    this.textAlignment,
    this.text,
    this.value,
    this.format,
    this.parse,
    this.semanticsText,
    this.editor,
    this.editorKind,
    this.editValue,
    this.validate,
    this.filterKind,
  }) : rawEditValue = null;

  const MzColumnType._({
    this.width,
    this.textAlignment,
    this.text,
    this.value,
    this.format,
    this.parse,
    this.semanticsText,
    this.editor,
    this.editorKind,
    this.editValue,
    this.validate,
    this.filterKind,
    this.rawEditValue,
  });

  /// Creates an [MzColumnType] configured for numeric values.
  ///
  /// Defaults to an [MzColumnWidth.fixed] width of `120`, end alignment
  /// ([AlignmentDirectional.centerEnd]), [MzCellEditorKind.number], and
  /// [MzFilterInputKind.number].
  ///
  /// Values returned by [value] are formatted with [format] when provided;
  /// otherwise fixed to [decimals] fractional digits (using [decimalSeparator])
  /// when [decimals] is non-null, or formatted with [MzColumn.defaultFormat]
  /// and [decimalSeparator]. Parsed text uses [parse] when provided, or
  /// [parseNumber] with [decimalSeparator] and [groupSeparator].
  ///
  /// When [editable] is `true`, builds an [MzCellTextEditor] configured with a
  /// signed decimal keyboard and optional [editorStyle]; when [parse] is
  /// `null`, attaches a [FilteringTextInputFormatter] permitting numeric
  /// characters and separators.
  ///
  /// The [decimals] argument must be `null` or in `0..20`. The
  /// [decimalSeparator] must be a single character, [groupSeparator] must be
  /// at most one character, and the two separators must differ.
  factory MzColumnType.number({
    required num? Function(int row) value,
    int? decimals,
    String Function(num value)? format,
    num? Function(String text)? parse,
    String decimalSeparator = '.',
    String groupSeparator = ',',
    bool editable = false,
    MzCellEditorStyle? editorStyle,
    Object? Function(int row, num? value)? validate,
  }) {
    assert(
      decimals == null || (decimals >= 0 && decimals <= 20),
      'decimals must be between 0 and 20',
    );
    assert(
      decimalSeparator.length == 1 &&
          groupSeparator.length <= 1 &&
          decimalSeparator != groupSeparator,
      'decimalSeparator must be one character and groupSeparator at most '
      'one, and they must differ',
    );
    final allowed = parse != null
        ? null
        : FilteringTextInputFormatter.allow(
            RegExp(
              [
                // U+2212 too: kept, not stripped from pasted text. And the
                // text of a value that is no number, as long as it is edited.
                '[0-9+eE\u2212-]|NaN|Infinity',
                RegExp.escape(decimalSeparator),
                if (groupSeparator.isNotEmpty) RegExp.escape(groupSeparator),
              ].join('|'),
            ),
          );
    String localized(String text) =>
        decimalSeparator == '.' ? text : text.replaceAll('.', decimalSeparator);
    String show(Object? v) => switch (v) {
      null => '',
      final num n when format != null => format(n),
      final num n when decimals != null => localized(
        n.toStringAsFixed(decimals),
      ),
      final num n => localized(
        MzColumn.defaultFormat(n is int ? n : n.toDouble()),
      ),
      _ => '$v',
    };
    num? read(String text) => parse != null
        ? parse(text)
        : parseNumber(
            text,
            decimalSeparator: decimalSeparator,
            groupSeparator: groupSeparator,
          );
    // The editor's text: the shown one, unless it rounds the value or cannot
    // be read back by the default parser; then every digit in localized
    // numeric form so an edit keeps precision and round-trips cleanly.
    String edit(Object? v) {
      final shown = show(v);
      if (v is! num || (v is double && !v.isFinite)) return shown;
      try {
        if (read(shown) == v) return shown;
      } on FormatException {
        // Custom format without custom parse: fall back to parseable text.
      }
      return localized(
        v is int
            ? '$v'
            : v == v.truncateToDouble() && v.abs() < 1e15
            ? v.toStringAsFixed(0)
            : '$v',
      );
    }

    return MzColumnType(
      width: const .fixed(120),
      textAlignment: AlignmentDirectional.centerEnd,
      text: (row) => show(value(row)),
      value: value,
      format: show,
      parse: read,
      editorKind: .number,
      filterKind: .number,
      // A custom parse reads back the formatted text directly; otherwise open
      // with parseable numeric text.
      editValue: parse == null ? edit : null,
      validate: validate == null ? null : (row, v) => validate(row, v as num?),
      editor: !editable
          ? null
          : (context, cell, draft) => MzCellTextEditor(
              cell: cell,
              draft: draft,
              editorStyle: editorStyle,
              kind: .number,
              keyboardType: const .numberWithOptions(
                decimal: true,
                signed: true,
              ),
              inputFormatters: [?allowed],
            ),
    );
  }

  /// Creates an [MzColumnType] configured for [DateTime] values.
  ///
  /// Defaults to an [MzColumnWidth.fixed] width of `130`,
  /// [MzCellEditorKind.date], and [MzFilterInputKind.date].
  ///
  /// Values returned by [value] are formatted with [format] (defaulting to
  /// [isoDate]) and parsed with [parse] (defaulting to [parseIsoDate]). When
  /// [formatInEditor] is `false` (the default), editing starts from ISO
  /// `yyyy-MM-dd` text so [parseIsoDate] round-trips cleanly; when `true`,
  /// editing starts from the formatted display text.
  ///
  /// When the editor's text shows only the calendar day, a typed date changes
  /// the day and the cell keeps its time of day and time zone; a time other
  /// than midnight typed with it is taken as typed. Midnight itself cannot be
  /// typed there, as [parse] returns the same [DateTime] for it as for the day
  /// alone: for a column that edits times, give a [format] that shows them and
  /// set [formatInEditor]. A typed date then replaces the whole value.
  ///
  /// The day given is the day the cell then shows, also with a [format] that
  /// shows a UTC value in local time: the table finds out whether [format]
  /// writes one text for all of that day in local time or in UTC. When it does
  /// not (the text has a time of day, or shows a third zone), the cell shows
  /// the day [parse] reads in its text, or when [parse] cannot read it the day
  /// the value has in its own zone: such a [format] needs a [parse] that reads
  /// what it writes, unless it shows values as they are.
  ///
  /// A [format] that names no day (a month, a year) shows the month or year of
  /// the day given. That day is the one the value then has in its own zone,
  /// unless the cell would show another month or year for it; the editor opens
  /// on it again.
  ///
  /// When [editable] is `true`, builds an [MzCellDateEditor] that opens
  /// [MzTableSlots.showDatePicker] bounded by [firstDate] and [lastDate] when a
  /// picker slot is in scope, or falls back to typed input. When both
  /// [firstDate] and [lastDate] are non-null, [firstDate] must not be after
  /// [lastDate].
  factory MzColumnType.date({
    required DateTime? Function(int row) value,
    String Function(DateTime value)? format,
    DateTime? Function(String text)? parse,
    bool editable = false,
    MzCellEditorStyle? editorStyle,
    Object? Function(int row, DateTime? value)? validate,
    bool formatInEditor = false,
    DateTime? firstDate,
    DateTime? lastDate,
  }) {
    assert(
      firstDate == null || lastDate == null || !firstDate.isAfter(lastDate),
      'firstDate must not be after lastDate',
    );
    String show(Object? v) => switch (v) {
      final DateTime d => (format ?? isoDate)(d),
      null => '',
      _ => '$v',
    };
    final read = parse ?? parseIsoDate;
    return MzColumnType(
      width: const .fixed(130),
      text: (row) => show(value(row)),
      value: value,
      format: show,
      parse: read,
      editorKind: .date,
      filterKind: .date,
      // ISO dates in the editor, which [parseIsoDate] reads back, unless
      // the app's format is (with its parse).
      editValue: formatInEditor
          ? show
          : (v) => v is DateTime
                ? isoDate(mzShownDay(v, show, read))
                : v == null
                ? ''
                : '$v',
      validate: validate == null
          ? null
          : (row, v) => validate(row, v as DateTime?),
      editor: !editable
          ? null
          // A picker with one in scope (`MzTableSlots.showDatePicker`,
          // between [firstDate] and [lastDate]), else typed.
          : (context, cell, draft) => MzCellDateEditor(
              cell: cell,
              draft: draft,
              editorStyle: editorStyle,
              firstDate: firstDate,
              lastDate: lastDate,
            ),
    );
  }

  /// Creates an [MzColumnType] configured for boolean values.
  ///
  /// Defaults to an [MzColumnWidth.fixed] width of `80`, center alignment
  /// ([AlignmentDirectional.center]), [MzCellEditorKind.checkbox], and
  /// [MzFilterInputKind.boolean].
  ///
  /// Displays [checked] (defaulting to `'\u2713'`) for `true` and [unchecked]
  /// (defaulting to `''`) for `false` or `null`. Exposes `1` and `0` through
  /// [value] so sorting and aggregation work numerically, while [editValue]
  /// restores a `bool` for editing. Screen readers announce
  /// [MzTableLocalizations.cellChecked] or
  /// [MzTableLocalizations.cellNotChecked]. When [editable] is `true`, builds
  /// an [MzCellCheckboxEditor] styled with [editorStyle].
  factory MzColumnType.boolean({
    required bool? Function(int row) value,
    String checked = '\u2713',
    String unchecked = '',
    bool editable = false,
    MzCellEditorStyle? editorStyle,
    // The (row, value) shape of every validate.
    // ignore: avoid_positional_boolean_parameters
    Object? Function(int row, bool value)? validate,
  }) => MzColumnType._(
    width: const .fixed(80),
    textAlignment: AlignmentDirectional.center,
    text: (row) => (value(row) ?? false) ? checked : unchecked,
    semanticsText: (context, row) {
      final s = MzTableLocalizations.of(context);
      return (value(row) ?? false) ? s.cellChecked : s.cellNotChecked;
    },
    value: (row) => (value(row) ?? false) ? 1 : 0,
    rawEditValue: value,
    // Checks read back the bool an edit commits, not the 1 or 0 the
    // column sorts and adds up by; null stays null until toggled.
    editValue: (v) => v == null ? null : (v == 1 || v == true),
    format: (v) => v == 1 || v == true ? checked : unchecked,
    parse: (text) => parseBoolean(text, checked: checked, unchecked: unchecked),
    editorKind: .checkbox,
    filterKind: .boolean,
    validate: validate == null
        ? null
        : (row, v) => validate(row, v == true || v == 1),
    editor: !editable
        ? null
        : (context, cell, draft) => MzCellCheckboxEditor(
            cell: cell,
            draft: draft,
            editorStyle: editorStyle,
          ),
  );

  /// The default column width used when [MzColumn.width] is not explicitly set.
  final MzColumnWidth? width;

  /// The default text alignment used when the column sets no explicit
  /// alignment.
  final AlignmentGeometry? textAlignment;

  /// Callback that returns the display text for the cell at a given row index.
  final String Function(int row)? text;

  /// Callback that returns the typed value for sorting, filtering, grouping,
  /// and aggregation at a given row index.
  final Object? Function(int row)? value;

  /// Callback that formats a typed cell or aggregate value into display text.
  final String Function(Object? value)? format;

  /// Callback that parses edited or pasted text into a typed value.
  ///
  /// Typically throws a [FormatException] when the text cannot be parsed.
  final Object? Function(String text)? parse;

  /// Callback that returns screen-reader text for a cell in place of its
  /// visual text.
  final String? Function(BuildContext context, int row)? semanticsText;

  /// Builder that constructs the cell editor when a cell in this column enters
  /// edit mode ([MzColumn.editor]).
  ///
  /// Built-in factories populate this field when `editable: true` is passed.
  final MzCellEditorBuilder? editor;

  /// The default filter input kind used for columns of this type
  /// ([MzColumn.filterKind]).
  final MzFilterInputKind? filterKind;

  /// The editing kind associated with [editor] ([MzColumn.editorKind]).
  ///
  /// Determines keyboard shortcuts that act without opening an editor, such as
  /// toggling an [MzCellEditorKind.checkbox] cell with Space.
  final MzCellEditorKind? editorKind;

  /// Callback that converts a cell's stored or staged value into the initial
  /// value passed to [editor] ([MzColumn.editValue]).
  ///
  /// For example, numeric columns supply full unrounded digits, boolean
  /// columns convert `1`/`0` back to `bool`, and choice columns resolve the
  /// underlying option value rather than its display label.
  final Object? Function(Object? value)? editValue;

  /// Validator that checks a candidate value before an edit commits
  /// ([MzColumn.validate]).
  ///
  /// Returning `null` accepts the value; returning a [String] or an error
  /// [MzValidation] rejects it.
  final MzCellValidator? validate;

  /// Raw per-row value accessor used by inline editors when [value] performs a
  /// lossy conversion for sorting/filtering (e.g. boolean `1`/`0` or choice
  /// display labels).
  @internal
  final Object? Function(int row)? rawEditValue;

  /// Returns an [MzColumnType] configured for selecting from a finite list of
  /// [options].
  ///
  /// Defaults to an [MzColumnWidth.fixed] width of `140`,
  /// [MzCellEditorKind.choice], and [MzFilterInputKind.set]. Each option is
  /// rendered, sorted, and filtered by [labelOf] (or `'$option'` when [labelOf]
  /// is `null`; `''` for `null` values). Text input is parsed with
  /// [parseChoice], and when [editable] is `true`, builds an
  /// [MzCellChoiceEditor] styled with [editorStyle].
  static MzColumnType choice<V>({
    required V? Function(int row) value,
    required List<V> options,
    String Function(V value)? labelOf,
    bool editable = false,
    MzCellEditorStyle? editorStyle,
    Object? Function(int row, V? value)? validate,
  }) {
    String label(Object? v) => switch (v) {
      null => '',
      final V option => labelOf?.call(option) ?? '$option',
      _ => '$v',
    };
    return MzColumnType._(
      width: const .fixed(140),
      text: (row) => label(value(row)),
      value: (row) => label(value(row)),
      rawEditValue: value,
      // A value stands for itself, also when it is no option or reads as the
      // label of another; a text among values of another type is a label.
      editValue: (v) {
        if (v is V) return v;
        if (v is! String) return null;
        try {
          return parseChoice<V>(v, options, label);
        } on FormatException {
          return null;
        }
      },
      format: label,
      parse: (text) => parseChoice<V>(text, options, label),
      editorKind: .choice,
      filterKind: .set,
      validate: validate == null ? null : (row, v) => validate(row, v as V?),
      editor: !editable
          ? null
          : (context, cell, draft) => MzCellChoiceEditor<V>(
              cell: cell,
              draft: draft,
              editorStyle: editorStyle,
              options: options,
              labelOf: label,
            ),
    );
  }

  /// Parses [text] into a boolean value.
  ///
  /// Trims whitespace and matches case-insensitively: returns `true` for
  /// [checked] or any value in [trueTexts], and `false` for [unchecked], empty
  /// text, or any value in [falseTexts]. Throws a [FormatException] for any
  /// other input.
  ///
  /// The [trueTexts] and [falseTexts] sets default to English and numeric
  /// literals (`{'true', 'yes', '1'}` and `{'false', 'no', '0'}`); custom
  /// lowercase sets can be supplied for other locales.
  static bool parseBoolean(
    String text, {
    String checked = '\u2713',
    String unchecked = '',
    Set<String> trueTexts = const {'true', 'yes', '1'},
    Set<String> falseTexts = const {'false', 'no', '0'},
  }) {
    final trimmed = text.trim().toLowerCase();
    if (trimmed == checked.trim().toLowerCase()) return true;
    if (trimmed == unchecked.trim().toLowerCase()) return false;
    if (trueTexts.contains(trimmed)) return true;
    if (trimmed.isEmpty || falseTexts.contains(trimmed)) return false;
    throw FormatException('Not a boolean: $text');
  }

  /// Parses [text] into the matching entry in [options], or `null` when [text]
  /// is empty or whitespace.
  ///
  /// Matches in order: exact trimmed label from [labelOf], exact `'$option'`
  /// string equality, and case-insensitive trimmed label from [labelOf].
  /// Throws a [FormatException] when no option matches.
  static V? parseChoice<V>(
    String text,
    List<V> options,
    String Function(V option) labelOf,
  ) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    for (final option in options) {
      if (labelOf(option).trim() == trimmed) return option;
    }
    // A String option committed as it is (the choice editor's pick).
    for (final option in options) {
      if ('$option' == text) return option;
    }
    final lower = trimmed.toLowerCase();
    for (final option in options) {
      if (labelOf(option).trim().toLowerCase() == lower) return option;
    }
    throw FormatException('Not an option: $text');
  }

  /// Parses [text] into a finite [num], or `null` when [text] is empty or
  /// whitespace.
  ///
  /// Accepts ASCII `-` and Unicode minus `−` (U+2212), [decimalSeparator], and
  /// optional [groupSeparator] between groups of three integer digits (such as
  /// `1,234.5`). An empty [groupSeparator] disallows digit grouping.
  ///
  /// Throws a [FormatException] for malformed input, non-finite values,
  /// hexadecimal literals, or misplaced group separators (for example, `'1,5'`
  /// throws under the default separators rather than parsing as `15`).
  ///
  /// The [decimalSeparator] must be a single character, [groupSeparator] must
  /// be at most one character, and the two separators must differ.
  static num? parseNumber(
    String text, {
    String decimalSeparator = '.',
    String groupSeparator = ',',
  }) {
    assert(
      decimalSeparator.length == 1 &&
          groupSeparator.length <= 1 &&
          decimalSeparator != groupSeparator,
      'decimalSeparator must be one character and groupSeparator at most '
      'one, and they must differ',
    );
    // U+2212, the minus sign some locales write (Swedish, Finnish).
    var trimmed = text.trim().replaceAll('\u2212', '-');
    if (trimmed.isEmpty) return null;
    Never invalid() => throw FormatException('Not a number: $text');
    if (groupSeparator.isNotEmpty && trimmed.contains(groupSeparator)) {
      final point = trimmed.indexOf(decimalSeparator);
      final whole = point < 0 ? trimmed : trimmed.substring(0, point);
      final fraction = point < 0 ? '' : trimmed.substring(point);
      final grouped = RegExp(
        '^[+-]?\\d{1,3}(${RegExp.escape(groupSeparator)}\\d{3})+\$',
      );
      if (fraction.contains(groupSeparator) || !grouped.hasMatch(whole)) {
        invalid();
      }
      trimmed = whole.replaceAll(groupSeparator, '') + fraction;
    }
    if (decimalSeparator != '.') {
      if (trimmed.contains('.')) invalid();
      trimmed = trimmed.replaceAll(decimalSeparator, '.');
    }
    // Decimal digits only: num.parse also reads NaN, Infinity and hex.
    if (!_decimal.hasMatch(trimmed)) invalid();
    final number = num.tryParse(trimmed);
    return number != null && number.isFinite ? number : invalid();
  }

  static final _decimal = RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$');

  /// Formats [date] as an ISO calendar date string (`yyyy-MM-dd`).
  static String isoDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// Parses an ISO date or timestamp string into a [DateTime], or `null` when
  /// [text] is empty or whitespace.
  ///
  /// Accepts `yyyy-MM-dd` and any format supported by [DateTime.parse], while
  /// rejecting out-of-range calendar dates and times (such as `'2026-02-30'` or
  /// `'25:00'`) that [DateTime.parse] would otherwise roll over. Throws a
  /// [FormatException] for invalid input.
  static DateTime? parseIsoDate(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final date = DateTime.tryParse(trimmed);
    if (date == null || !_inCalendar(trimmed, date)) {
      throw FormatException('Not a date: $text');
    }
    return date;
  }

  static final _isoParts = RegExp(
    r'^[+-]?(\d{4,6})-?(\d\d)-?(\d\d)'
    r'(?:[T ](\d\d)(?::?(\d\d)(?::?(\d\d)(?:[.,](\d+))?)?)?)?',
  );
  static final _isoZone = RegExp(r'(Z|[+-]\d\d(:?\d\d)?)$');

  // Checks that the calendar fields written in text match date without
  // rollover (when a zone offset or Z shifts the hour, compares the calendar
  // date in UTC).
  static bool _inCalendar(String text, DateTime date) {
    final match = _isoParts.firstMatch(text);
    if (match == null) return true;
    int? at(int group) => int.tryParse(match.group(group) ?? '');
    final month = at(2)!;
    final day = at(3)!;
    final hour = at(4);
    final fraction = match.group(7);
    final hasFraction =
        fraction != null && fraction.codeUnits.any((c) => c != 0x30);
    if (month < 1 ||
        month > 12 ||
        day < 1 ||
        day > 31 ||
        (hour ?? 0) > 24 ||
        (at(5) ?? 0) > 59 ||
        (at(6) ?? 0) > 59 ||
        (hour == 24 &&
            ((at(5) ?? 0) != 0 || (at(6) ?? 0) != 0 || hasFraction))) {
      return false;
    }
    // A zone suffix converts the time, possibly into another day.
    final zoned = _isoZone.hasMatch(text.substring(match.end));
    if (zoned || hour == 24) {
      return DateTime.utc(at(1)!, month, day).day == day;
    }
    return date.month == month && date.day == day;
  }
}

/// [date] moved to the calendar and clock of [clock], a date in UTC, in its own
/// zone.
///
/// A subclass of [DateTime], as one with a time zone is, stays one when its
/// [DateTime.add] makes another. A time that the clocks of the zone skip is the
/// one as far behind it, as [DateTime.new] has it.
@internal
DateTime mzOnClock(DateTime date, DateTime clock) {
  final plain = clock.copyWith(isUtc: date.isUtc);
  if (date.runtimeType == DateTime) return plain;
  DateTime from(DateTime date) =>
      date.add(clock.difference(date.copyWith(isUtc: true)));
  // It is as far away again when the clocks changed in between.
  final (once, twice) = (from(date), from(from(date)));
  if (twice.runtimeType != date.runtimeType) return plain;
  final isThere = twice.copyWith(isUtc: true) == clock;
  return isThere || twice.isAfter(once) ? twice : once;
}
