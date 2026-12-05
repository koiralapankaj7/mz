import 'package:mz_core/mz_core.dart';

/// Runs collection utilities without Flutter.
void main() {
  final values = Iterable.generate(3, (index) => index + 1);
  final indexed = values.toIndexedMap((index) => 'item $index');
  final separated = withSeparators(values, (index) => -index - 1);
  final nullable = <int?>{null, 1}..removeAndReturn(null);
  // Standalone example output is intentional.
  // ignore: avoid_print
  print('Indexed: $indexed; separated: $separated; nullable: $nullable');
}
