import 'package:mz_table/mz_table.dart';

/// Read-out text for filter inputs, for the filtering pages' panels.
abstract final class FilterText {
  /// What a column's box holds, as a person would read it.
  static String describe(MzColumnFilterInput input) => [
    if (input.text case final text?) '"$text"',
    if (input.values case final values?) '{${values.join(', ')}}',
    if (input.min != null || input.max != null)
      '${_date(input.min)}..${_date(input.max)}',
  ].join(' ');

  static String _date(Object? value) => switch (value) {
    final DateTime d => d.toIso8601String().substring(0, 10),
    null => '',
    _ => '$value',
  };

  /// Every column filter of [filters], one per line.
  static String byColumn(Map<Object, MzColumnFilterInput> filters) {
    if (filters.isEmpty) return 'filters: {}';
    return [
      'filters:',
      for (final MapEntry(:key, :value) in filters.entries)
        '  $key: ${describe(value)}',
    ].join('\n');
  }
}
