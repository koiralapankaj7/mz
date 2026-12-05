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

/// The kind of value an [MzColumn] shows (`MzColumn.type`): the defaults of
/// its width, alignment, text, value and parsing. The column's own settings
/// win over the type's.
///
/// As `TextInputType` names a field's kind of input for its keyboard
/// (services/text_input.dart): a value the column reads its defaults from.
/// The ready-made types are [MzColumnType.number], [MzColumnType.date],
/// [MzColumnType.boolean] and [choice]; each
/// paints its text (no widget per cell), sorts by the typed value and
/// aligns as the type expects. With `editable: true` each also edits
/// (`MzTableEditing`) through the editor of its kind ([editor],
/// [editorKind]): numbers and dates through a text editor, yes / no
/// through a checkbox, choices through a list of the options, each in
/// its `editorStyle` (over the theme's `MzTableThemeData.editorTheme`).
/// The table reports what the user commits (`MzCellEditEnd`); the app
/// writes it.
///
/// ```dart
/// MzColumn(
///   id: 'age',
///   title: 'Age',
///   type: MzColumnType.number(value: (row) => people[row].age),
/// )
/// ```
///
/// An app's own kind of value is an [MzColumnType] made with the default
/// constructor (or a subclass): every setting it leaves null keeps the
/// column's default.
@immutable
class MzColumnType {
  /// A type of the given defaults.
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
  });

  /// Numbers: at the end of the cell, [decimals] places or [format]'s
  /// text, read back by [parse] (else [parseNumber] with the separators).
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
                // U+2212 too: kept, not stripped from pasted text.
                '[0-9+eE\u2212-]',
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

  /// Dates: [format]'s text (ISO dates by default), read back by [parse].
  /// With [editable], edited through the date picker in scope
  /// (`MzTableSlots.showDatePicker`, between [firstDate] and [lastDate]),
  /// else typed.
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
                ? isoDate(v)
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

  /// Yes or no: [checked] or [unchecked], centered; sorts and adds up as 1
  /// and 0. Screen readers hear the table's localized checked / not-checked
  /// label (`MzTableLocalizations.cellChecked` / `cellNotChecked`).
  factory MzColumnType.boolean({
    required bool? Function(int row) value,
    String checked = '\u2713',
    String unchecked = '',
    bool editable = false,
    MzCellEditorStyle? editorStyle,
    // The (row, value) shape of every validate.
    // ignore: avoid_positional_boolean_parameters
    Object? Function(int row, bool value)? validate,
  }) => MzColumnType(
    width: const .fixed(80),
    textAlignment: AlignmentDirectional.center,
    text: (row) => (value(row) ?? false) ? checked : unchecked,
    semanticsText: (context, row) {
      final s = MzTableLocalizations.of(context);
      return (value(row) ?? false) ? s.cellChecked : s.cellNotChecked;
    },
    value: (row) => (value(row) ?? false) ? 1 : 0,
    // Checks read back the bool an edit commits, not the 1 or 0 the
    // column sorts and adds up by.
    editValue: (v) => v == 1 || v == true,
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

  /// The column's width when it sets none.
  final MzColumnWidth? width;

  /// Where the column's text sits when it sets no alignment.
  final AlignmentGeometry? textAlignment;

  /// The text of the cell of row `row`.
  final String Function(int row)? text;

  /// The typed value of row `row`, which the column sorts and adds up by.
  final Object? Function(int row)? value;

  /// The text of a value.
  final String Function(Object? value)? format;

  /// The value a text reads back as; null when it is not one.
  final Object? Function(String text)? parse;

  /// What screen readers hear for a cell, in place of its text.
  final String? Function(BuildContext context, int row)? semanticsText;

  /// The editor of the type's cells (`MzColumn.editor`), built in the cell
  /// of the table's open edit. The factories set it with `editable: true`.
  final MzCellEditorBuilder? editor;

  /// The kind of filter box the type's columns get
  /// (`MzColumn.filterKind`).
  final MzFilterInputKind? filterKind;

  /// What kind of value [editor] edits (`MzColumn.editorKind`): Space
  /// toggles a [MzCellEditorKind.checkbox] cell without opening it.
  final MzCellEditorKind? editorKind;

  /// What an editor starts from for a cell's value (`MzColumn.editValue`),
  /// when it is not the value itself: a text editor's text (every digit
  /// of a number its format rounds, an ISO date), a yes / no cell's
  /// `bool` (not the 1 or 0 it sorts by), a choice cell's option (not the
  /// label it sorts by).
  final Object? Function(Object? value)? editValue;

  /// Checks a value an editor commits (`MzColumn.validate`): null accepts
  /// it, a `String` or an error `MzValidation` refuses it.
  final MzCellValidator? validate;

  /// One of [options], shown by [labelOf] (else its text); sorts and
  /// filters by the label.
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
    return MzColumnType(
      width: const .fixed(140),
      text: (row) => label(value(row)),
      value: (row) => label(value(row)),
      // Checks read back the option an edit commits, not the label the
      // column sorts and filters by; a value that is no option starts
      // from none.
      editValue: (v) {
        if (v is V && options.contains(v)) return v;
        try {
          return parseChoice<V>('${v ?? ''}', options, label);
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

  /// Parses a boolean cell's text: [checked] (what
  /// [MzColumnType.boolean] shows for true) or one of [trueTexts] is true;
  /// [unchecked], one of [falseTexts] or empty text is false
  /// (case-insensitive, trimmed). Throws a
  /// [FormatException] for other text.
  ///
  /// [trueTexts] and [falseTexts] default to the English and numeric
  /// spellings; pass lower-case words of other languages to accept them
  /// too.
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

  /// Parses a choice cell's text into the option whose [labelOf] (what
  /// [choice] shows) matches it, trimmed and then ignoring case, or whose
  /// own text is [text] (a String option as it is); empty text is null.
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

  /// Parses a number written with [decimalSeparator] and, optionally,
  /// [groupSeparator] between groups of three digits (`1,234.5`); empty
  /// text is null. The minus sign may be `-` or `−` (U+2212).
  ///
  /// Throws a [FormatException] for other text, including group
  /// separators out of place: with the defaults `1,5` is an error, not
  /// 15, so a value typed with a comma as the decimal separator is never
  /// read as another number. Pass `decimalSeparator: ','` and
  /// `groupSeparator: '.'` to read `1.234,5`; an empty [groupSeparator]
  /// accepts no grouping.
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

  /// `yyyy-MM-dd`.
  static String isoDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// Parses `yyyy-MM-dd` (or any [DateTime.parse] text); empty text is
  /// null. Throws a [FormatException] for other text, including dates and
  /// times outside the calendar (`2026-02-30`, `25:00`), which
  /// [DateTime.parse] would roll over into another day.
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

  /// Whether the fields written in [text] are the ones [date] holds (an
  /// offset or `Z` moves the hour, so only the date is compared then).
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
