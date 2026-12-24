import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The folder under test/goldens/ that holds this host's images.
///
/// Text and anti-aliased edges rasterize a little differently on each host,
/// so each host keeps its own images and compares them pixel for pixel, as
/// mz_slivers' goldens do (its test/support/platform_golden.dart): a
/// tolerance wide enough to hide the host difference would also hide a
/// one-pixel line moving.
final String goldenPlatform = Platform.operatingSystem;

/// The image of the golden test [name] on this host, from a test file one
/// folder below test/.
String _goldenPath(String name) => '../goldens/$goldenPlatform/table_$name.png';

/// Whether this host has no image of the golden test [name] yet: the test
/// skips (and the gate's golden step counts it as skipped, not passed);
/// `flutter test -t golden --update-goldens` on the host writes the
/// image. False while images are being written.
bool _goldenMissing(String name) {
  if (autoUpdateGoldenFiles) return false;
  final comparator = goldenFileComparator;
  final base = comparator is LocalFileComparator
      ? comparator.basedir
      : Directory.current.uri.resolve('test/table/');
  return !File.fromUri(base.resolve(_goldenPath(name))).existsSync();
}

/// The golden test [name]: runs [body], then matches what [of] finds
/// against `test/goldens/<host>/table_<name>.png`, exactly. Skipped on a host
/// without the image ([_goldenMissing]).
void testGolden(
  String name,
  Future<void> Function(WidgetTester tester) body, {
  required Finder Function() of,
}) {
  testWidgets(name, (tester) async {
    await body(tester);
    await expectLater(of(), matchesGoldenFile(_goldenPath(name)));
  }, skip: _goldenMissing(name));
}
