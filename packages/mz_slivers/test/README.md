# Tests

Run from the package directory:

```sh
flutter test -x perf
```

- `perf` (`perf/`, `*_benchmark_test.dart`): timings reported in debug mode.
  Diagnostics, not frame-budget acceptance; their numbers vary with the
  machine.
- `golden` (`golden_test.dart`): exact images per host, in
  `goldens/<Platform.operatingSystem>/` (macos, linux), since hosts
  rasterize text differently (0.26-0.4% of pixels, more than a real 1 px
  line change). A host without its images skips them;
  `flutter test --update-goldens` writes the current host's.

Both tags are declared in `../dart_test.yaml`.

Mount pacing in every test reads a fake clock (`flutter_test_config.dart`,
`support/fake_mount_clock.dart`), so it does not depend on CPU load.

test/ mirrors lib/src file by file, by mz_table's mirror rules
(`lib_mirror_test.dart`): `data/`, `layout/`, `render/`, `reorder/` and
`widgets/` hold the tests of the `lib/src/` folder of the same name
(`debug_test.dart` tests `lib/src/debug.dart`), each named after the file it tests
(`render/render_mz_sliver_<topic>_test.dart` tests
`lib/src/render/render_mz_sliver.dart`; the drag tests are
`reorder/drag_engine_<topic>_test.dart`). A library tested only through
another's tests says where in `lib_mirror_test.dart`. `support/` holds the
helpers, `perf/` the timing diagnostics (their own test config, no leak
tracker), and the root the package-wide checks (hygiene, the line gates,
the mirror, the README snippet, goldens).

Layout tests drive a layout directly through
`support/layout_harness.dart` (a fake extent source and a recording sink)
and pin widget-level behaviour with a small `MzSliver`;
`layout/mz_sliver_layout_masonry_test.dart` checks `applyExtentChanges` against a
full `computeLayout` over 60 random seeds.

`widgets/sliver_model_based_test.dart` runs seeded random edits, resizes,
jumps and reveals on nested pinned sections (declared and measured extents,
with and without footers) and checks every step against a plain Dart model.
A failure names the seed and the steps; rerun one with
`--plain-name 'seed <n>'`. Its `ops` and `nested anchoring` groups add item
and header drags, animated reveals with data, extents or offset changed
mid-animation, and scroll anchoring under nested pinned chains. They run 4
seeds each; `FUZZ_TIMES=50` runs fifty times as many
(`support/fuzz_seeds.dart`).
