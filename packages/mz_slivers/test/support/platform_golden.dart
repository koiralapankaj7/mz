import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The folder under `goldens/` that holds this host's images.
///
/// Text and anti-aliased edges rasterize a little differently on each host
/// (the Linux images differ from the macOS ones on about 0.3% of their
/// pixels, all on glyph edges), so each host keeps its own images and
/// compares them pixel for pixel. A tolerance wide enough to hide the host
/// difference would also hide a one-pixel line moving across the viewport
/// (360 px, 0.2% of an image), which is the size of change these tests are
/// for.
final String goldenPlatform = Platform.operatingSystem;

/// Matches the widget against `goldens/<host>/<name>.png`, exactly.
///
/// Regenerate after an intentional visual change with `--update-goldens`
/// on every host that has a folder (today `linux` and `macos`).
Matcher matchesPlatformGolden(String name) =>
    matchesGoldenFile('goldens/$goldenPlatform/$name.png');

/// Whether this host has no image [name] yet: such a test skips instead of
/// failing, and `--update-goldens` on that host writes the image. False
/// while images are being written.
bool platformGoldenMissing(String name) {
  if (autoUpdateGoldenFiles) return false;
  final comparator = goldenFileComparator;
  final base = comparator is LocalFileComparator
      ? comparator.basedir
      : Directory.current.uri.resolve('test/');
  final file = base.resolve('goldens/$goldenPlatform/$name.png');
  return !File.fromUri(file).existsSync();
}
