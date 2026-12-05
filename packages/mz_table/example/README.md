# mz_table example

`flutter run -d chrome` opens the feature gallery (`lib/main.dart` →
`lib/shell/`): a searchable page per mz_table feature with live controls.
Pages live in `lib/pages/<area>/`, sample data and the in-memory rows
source in `lib/data/`. [FEATURES.md](FEATURES.md) maps every public feature
to its page; the Composition pages show rows of the app's own in the
table's columns (`MzTableRow.cells`) and linked tables under one
`MzTableHorizontalScroll`.

`lib/frame_gate.dart` is the release web host of the table frame gate
(`python3 tool/gate.py --steps frames`, `tool/performance/frame_gate.mjs`).

The timeline's pages and benchmarks are in mz_timeline's own example
(`packages/mz_timeline/example`), which shows them in this gallery.
