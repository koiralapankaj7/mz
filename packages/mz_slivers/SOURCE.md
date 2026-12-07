# Source

The engine, its tests and the pinned-section lab come from the collection_view
stash `8adcc8b33489f3af874a25c003df58974c827329`: `lib/src/mz_sliver_list/`,
`test/src/mz_sliver_list/` and `demo/`. `CHANGELOG.md` lists what changed
since; this file only maps the original files.

## Engine

| Original (`lib/src/mz_sliver_list/`) | Now |
| --- | --- |
| `mz_sliver_list.dart` (library of `part` files) | removed; each part is a library, exported by `lib/mz_slivers.dart` |
| `mz_sliver_data.dart`, `mz_sliver_index.dart`, `mz_sliver_slot.dart` | `lib/src/data/` |
| `mz_sliver_layout.dart` | `lib/src/layout/mz_sliver_layout.dart` |
| `render_internals.dart` | `lib/src/render/render_mz_sliver.dart` |
| `render_parent_data.dart` | `lib/src/render/render_parent_data.dart` |
| `render_element.dart` | `lib/src/widgets/mz_sliver_element.dart` |
| `sliver_list.dart` | `lib/src/widgets/sliver.dart` (`MzSliverList` is `MzSliver`) |
| `reorder/internals.dart` | `lib/src/reorder/reorderable_item.dart` (`MzProxyDecorators` in `proxy_decorators.dart`) |
| `reorder/config.dart`, `controller.dart`, `handle.dart`, `types.dart` | `lib/src/reorder/` |
| `README.md`, `doc/` | `doc/guide.md`, `doc/custom_layout.md` (rewritten) |

New in this package: the section decoration, spacing and
skeleton values, `MzMasonryLayout` and the layout transition. The text
widgets written here (`MzText`, `MzTextCache`, `MzDeferredEditor`) moved
to mz_table (`lib/src/rendering/mz_text_cache.dart`), their only user, in 2026-11.

## Tests and example

The original tests keep their names under `test/` (including `benchmarks/`,
`perf/`, `reorder/` and the golden images), except that "slot" became
"item" in them (`section_slots_test.dart` is `section_items_test.dart`,
`reorder/reorderable_slot_test.dart` is `reorder/reorderable_item_test.dart`,
and so on), and the `sliver_list*` tests are `sliver*` after the widget's
rename to `MzSliver` (`sliver_list_test.dart` is `sliver_test.dart`);
only their imports changed.
`test/_helpers/editable_cell.dart` and `example/lib/widgets/editable_cell.dart`
copy the stash's `lib/src/editable_cell.dart`.
`example/lib/pinned_list_lab.dart` and
`example/lib/widgets/mz_pinned_section_list_view.dart` come from `demo/`.
