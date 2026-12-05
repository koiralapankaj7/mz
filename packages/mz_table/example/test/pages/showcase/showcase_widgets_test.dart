// The real-world screens' dates: parseShowcaseDate (their date columns'
// parse) reads the text showcaseDate shows.

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';

void main() {
  test('parseShowcaseDate reads showcaseDate text and ISO dates', () {
    for (final date in [DateTime(2026, 1, 2), DateTime(2024, 2, 29)]) {
      expect(parseShowcaseDate(showcaseDate(date)), date);
    }
    expect(parseShowcaseDate(' jul 3 2023 '), DateTime(2023, 7, 3));
    expect(parseShowcaseDate('2026-10-22'), DateTime(2026, 10, 22));
    expect(parseShowcaseDate(''), isNull);
    for (final bad in ['Feb 30, 2026', 'Foo 01, 2026', 'soon']) {
      expect(() => parseShowcaseDate(bad), throwsFormatException, reason: bad);
    }
  });
}
