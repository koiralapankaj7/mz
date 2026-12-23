// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Spreadsheet-style series extrapolation via [fillSeries].
library;

import 'dart:math' as math;

/// Extrapolates the next [count] values continuing the sequence in [source].
///
/// [source] contains one row or column of cell texts in fill order (reversed
/// when dragging upward or leftward). Returns an empty list when [source] is
/// empty or [count] is not positive.
///
/// Supported sequence patterns, checked in order:
///
/// * Numbers continue their arithmetic step (`['1', '2']` -> `['3', '4']`); a
///   single number repeats, decimals preserve source precision, and whole
///   numbers of arbitrary length step exactly. Comma-grouped numbers
///   (`1,000`, `-12,345.5`) preserve grouping in the output.
/// * ISO calendar dates (`yyyy-MM-dd`) step by whole calendar months when
///   every source date advances by the same month count on the same day of the
///   month (or each month's last day), or otherwise by their day step (`1` day
///   for a single date).
/// * Full or three-letter English weekday and month names cycle while
///   preserving source casing.
/// * Texts sharing a common prefix with a numeric suffix (`'Item 9'` ->
///   `'Item 10'`) increment the suffix, preserving zero-padding and supporting
///   arbitrary-length integers.
/// * Any other input repeats [source] cyclically.
///
/// ```dart
/// fillSeries(['10', '20'], 3); // ['30', '40', '50']
/// fillSeries(['Mon', 'Tue'], 2); // ['Wed', 'Thu']
/// fillSeries(['Item 09'], 2); // ['Item 10', 'Item 11']
/// ```
List<String> fillSeries(List<String> source, int count) {
  if (count <= 0 || source.isEmpty) return const [];
  return _numbers(source, count) ??
      _dates(source, count) ??
      _names(source, count) ??
      _suffixed(source, count) ??
      [for (var i = 0; i < count; i++) source[i % source.length]];
}

// A number with `,` thousands groups and an optional `.` decimal part.
final _groupedNumber = RegExp(r'^[+-]?\d{1,3}(,\d{3})+(\.\d+)?$');

// A whole number, of any length.
final _wholeNumber = RegExp(r'^[+-]?\d+$');

List<String>? _numbers(List<String> source, int count) {
  // The texts without their thousands groups.
  final texts = <String>[];
  var grouped = false;
  for (final raw in source) {
    var text = raw.trim();
    if (_groupedNumber.hasMatch(text)) {
      grouped = true;
      text = text.replaceAll(',', '');
    } else {
      final parsed = num.tryParse(text);
      if (parsed == null || !parsed.isFinite) return null;
    }
    texts.add(text);
  }
  if (texts.length == 1) return List.filled(count, source.single.trim());
  String group(String text) =>
      grouped && !text.contains('e') && !text.contains('E')
      ? _withGroups(text)
      : text;
  // Whole numbers with a whole step continue exactly, however long.
  if (texts.every(_wholeNumber.hasMatch)) {
    final last = BigInt.parse(texts.last);
    final span = last - BigInt.parse(texts.first);
    final gaps = BigInt.from(texts.length - 1);
    if (span.remainder(gaps) == BigInt.zero) {
      final step = span ~/ gaps;
      // Preserve leading-zero padding when ungrouped inputs carry a shared
      // zero-padded width (e.g. ['007', '008'] -> ['009', '010']).
      var padWidth = 0;
      if (!grouped) {
        final digitLengths = [
          for (final t in texts)
            if (t.startsWith('+') || t.startsWith('-')) t.substring(1) else t,
        ];
        final anyLeadingZero = digitLengths.any(
          (d) => d.length > 1 && d.startsWith('0'),
        );
        if (anyLeadingZero) {
          padWidth = digitLengths.last.length;
        }
      }
      return [
        for (var i = 1; i <= count; i++)
          group(_suffix(last + step * BigInt.from(i), padWidth, padWidth > 0)),
      ];
    }
  }
  final values = [for (final text in texts) num.parse(text)];
  if (values.any((v) => !v.isFinite)) return null;
  final decimals = texts
      .map((t) => t.contains('.') ? t.split('.').last.length : 0)
      .fold<int>(0, math.max)
      .clamp(0, 20);
  final step = (values.last - values.first) / (values.length - 1);
  if (!step.isFinite) return null;
  String show(num value) =>
      decimals == 0 &&
          value.isFinite &&
          value.abs() <= 9007199254740992 &&
          step == step.roundToDouble()
      ? value.round().toString()
      : value.toStringAsFixed(decimals);
  final out = <String>[];
  for (var i = 1; i <= count; i++) {
    final next = values.last + step * i;
    if (!next.isFinite) return null;
    out.add(group(show(next)));
  }
  return out;
}

// Formats number (digits, an optional sign, and decimal part) with `,`
// thousands separators in its integer part.
String _withGroups(String number) {
  final sign = number.startsWith('-') ? '-' : '';
  final digits = number.substring(sign.length);
  final point = digits.indexOf('.');
  final whole = point < 0 ? digits : digits.substring(0, point);
  final out = StringBuffer(sign);
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) out.write(',');
    out.write(whole[i]);
  }
  if (point >= 0) out.write(digits.substring(point));
  return out.toString();
}

List<String>? _dates(List<String> source, int count) {
  final dates = <DateTime>[];
  for (final raw in source) {
    final text = raw.trim();
    if (!_isoDate.hasMatch(text)) return null;
    final date = DateTime.tryParse(text);
    if (date == null) return null;
    // Calendar arithmetic in UTC: no daylight saving shifts a day.
    dates.add(DateTime.utc(date.year, date.month, date.day));
  }
  final last = dates.last;
  final months = _monthStep(dates);
  if (months != null) {
    final endOfMonth = dates.every(_isLastDay);
    return [
      for (var i = 1; i <= count; i++)
        _isoText(_addMonths(last, months * i, endOfMonth: endOfMonth)),
    ];
  }
  final days = dates.length < 2
      ? 1
      : last.difference(dates.first).inDays ~/ (dates.length - 1);
  return [
    for (var i = 1; i <= count; i++)
      _isoText(DateTime.utc(last.year, last.month, last.day + days * i)),
  ];
}

final _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

// Returns the calendar-month step of dates (two or more dates on the same day
// of the month or each on its month's last day), or null otherwise.
int? _monthStep(List<DateTime> dates) {
  if (dates.length < 2) return null;
  int monthOf(DateTime date) => date.year * 12 + date.month - 1;
  final step = monthOf(dates[1]) - monthOf(dates[0]);
  if (step == 0) return null;
  final sameDay = dates.every((date) => date.day == dates.first.day);
  if (!sameDay && !dates.every(_isLastDay)) return null;
  for (var i = 1; i < dates.length; i++) {
    if (monthOf(dates[i]) - monthOf(dates[i - 1]) != step) return null;
  }
  return step;
}

bool _isLastDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day + 1).day == 1;

// Moves date by months calendar months, clamping to the target month's last
// day when shorter or when endOfMonth is true.
DateTime _addMonths(DateTime date, int months, {required bool endOfMonth}) {
  final lastDay = DateTime.utc(date.year, date.month + months + 1, 0).day;
  final day = endOfMonth || date.day > lastDay ? lastDay : date.day;
  return DateTime.utc(date.year, date.month + months, day);
}

String _isoText(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

const _weekdays = [
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
  'sunday',
];
const _months = [
  'january',
  'february',
  'march',
  'april',
  'may',
  'june',
  'july',
  'august',
  'september',
  'october',
  'november',
  'december',
];

List<String>? _names(List<String> source, int count) {
  for (final cycle in [_weekdays, _months]) {
    int? indexOf(String text) {
      final lower = text.trim().toLowerCase();
      for (var i = 0; i < cycle.length; i++) {
        if (cycle[i] == lower || cycle[i].substring(0, 3) == lower) return i;
      }
      return null;
    }

    final indexes = [for (final text in source) indexOf(text)];
    if (indexes.contains(null)) continue;
    final last = source.last.trim();
    final short = source.every((s) => s.trim().length == 3);
    String cased(String name) {
      final word = short ? name.substring(0, 3) : name;
      if (last == last.toUpperCase()) return word.toUpperCase();
      if (last[0] == last[0].toUpperCase()) {
        return '${word[0].toUpperCase()}${word.substring(1)}';
      }
      return word;
    }

    final int step;
    if (indexes.length < 2) {
      step = 1;
    } else {
      final n = cycle.length;
      var total = 0;
      for (var i = 1; i < indexes.length; i++) {
        var delta = (indexes[i]! - indexes[i - 1]!) % n;
        if (delta > n ~/ 2) delta -= n;
        total += delta;
      }
      step = total ~/ (indexes.length - 1);
    }
    return [
      for (var i = 1; i <= count; i++)
        cased(cycle[(indexes.last! + step * i) % cycle.length]),
    ];
  }
  return null;
}

List<String>? _suffixed(List<String> source, int count) {
  final pattern = RegExp(r'^(.*?)(\d+)$');
  final matches = [for (final text in source) pattern.firstMatch(text)];
  if (matches.contains(null)) return null;
  final prefix = matches.first!.group(1)!;
  if (matches.any((m) => m!.group(1) != prefix)) return null;
  // BigInt: the number may be longer than an int (an invoice number).
  final numbers = [for (final m in matches) BigInt.parse(m!.group(2)!)];
  final width = matches.last!.group(2)!.length;
  final padded = matches.last!.group(2)!.startsWith('0');
  final step = numbers.length < 2
      ? BigInt.one
      : (numbers.last - numbers.first) ~/ BigInt.from(numbers.length - 1);
  return [
    for (var i = 1; i <= count; i++)
      '$prefix${_suffix(numbers.last + step * BigInt.from(i), width, padded)}',
  ];
}

String _suffix(BigInt value, int width, bool padded) {
  if (!padded) return '$value';
  if (value.isNegative) {
    return '-${value.abs().toString().padLeft(width, '0')}';
  }
  return '$value'.padLeft(width, '0');
}
