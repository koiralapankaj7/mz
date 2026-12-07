# mz_sliver example gallery

An interactive gallery with one page per `mz_slivers` feature. Each page
shows a live sliver, a control panel for the feature's options and a short
description of what to try. The toolbar switches light / dark, LTR / RTL,
text scale and the generated sample size for every page.

```sh
flutter run -d chrome
```

`FEATURES.md` lists every public feature of the package and the page that
demonstrates it; the navigation search matches page titles and API names.

## Layout

| Path | Contents |
| --- | --- |
| `lib/main.dart` | Runs `GalleryApp` |
| `lib/shell/` | App, theme (`GalleryPalette` extension), settings, navigation, page frame and controls |
| `lib/data/` | Deterministic sample data: people, nested sections, file tree, feed, build counter |
| `lib/pages/<area>/` | The pages, grouped like the navigation (basics, layouts, decoration, sections, data, navigation, reorder, performance, text, state, platform, labs) |
| `lib/pinned_list_lab.dart`, `lib/widgets/` | The original pinned-section lab ported from the stash demo (see the package's `SOURCE.md`), shown as the Labs page |
| `lib/custom_benchmark.dart`, `lib/benchmark/` | The instrumented release web host for the repository's Chrome performance harness (see the repository's `tool/README.md`) |

## Tests

```sh
flutter test
```

`test/gallery_test.dart` opens every page from the shell, toggles every
switch and chip on small data, opens every page with no data and checks the
global toggles. `test/pages_behaviour_test.dart` covers page behaviour (tree
edits and drop-into, scroll anchoring, masonry reorder, deferred editors,
mount pacing, revision reuse, layout swaps, reveal, index edits).
