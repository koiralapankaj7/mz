# mz_collection measurement

No performance acceptance result yet. Use the package example in Chrome profile mode for diagnosis and release mode for acceptance. Record hardware, refresh rate, SDK, Chrome version, viewport/DPR and workload.

Record p50/p95/p99/worst operation and frame-work duration separately from presentation cadence. The first milestone establishes measurement infrastructure; feature-specific scenarios land alongside TDD implementation.

Existing exploratory benchmarks are retained under `test/benchmark`; they are not acceptance tests. The pagination library's benchmarks are in [pagination/](pagination/README.md).

Run `dart run benchmark/load.dart` for deterministic 1k/10k/100k insertion measurements with input allocation excluded. The runner validates inserted count, disposes each controller and discards one warmup. VM results are not Chrome frame results.

Run `dart run benchmark/features.dart` for grouped/sorted bulk admission, direct-reference stable-key lookup, collapse/expand, bulk diff and selection cleanup at 1k/10k/100k records. Each scenario discards one warmup, records five samples and checks ownership teardown after each cycle. The checks establish logical reference release, not a measured browser heap plateau. Run the fixture in an isolated timing window for meaningful comparisons; concurrent development timings are preliminary diagnostics only.


Run `dart run benchmark/placements.dart` to compare a grouped collection with five declared sections against a plain one at 100k items in 20 groups: bulk admission, 200 single adds and removes, and 199 single moves of an item to another group by `upsert` (each patched in place).

Run `dart run benchmark/sorted_sections.dart` (or compile it with `dart compile exe` for AOT) for a sorted group level at 100k items in 100 sections, in runs of ten sections that tie under the group sort and without ties, with and without a local item sort: bulk admission, then 50 each of single adds, removes, removals of a section's first item, prepends, moves to another section and new sections, all patched in place (a tied section whose first item changes moves among its ties).

Run `dart run benchmark/projection_sources.dart` for single-change latency of a `CollectionProjection` at 100k items in 100 sections: add, in-place update, remove, collapse and expand one section. Any `ProjectionReset` fails the run.

Run `dart run benchmark/batch.dart` to compare 100 and 1000 edits (in-place updates, or mixed adds, updates and removes) at 100k items, flat and in 100 sections, each notifying (before) against one `CollectionController.batch` (after), with a `CollectionProjection` and a listener that reads it after each notification. It prints the median time, notifications and projection resets.

Run `dart run benchmark/keyed_row_edits.dart` for the row edits of collection_view's `CollectionTableRows` and `CollectionEdits.remove` at 100k items: source positions by a scan (`indexWhere`) against `sourceIndexOf`, and single-row inserts and moves in source order by `insert`/`move` (rebuild) against `insertInSection` and a batched remove + `insertInSection` (patched in place).

## Release browser processing

Compile `benchmark/browser_processing.dart` with the selected Dart SDK using `dart compile js -O4 --no-source-maps -o <output>/main.dart.js benchmark/browser_processing.dart`, then copy `benchmark/web/index.html` into that output directory. Use the root Chrome processing runner in an isolated slot. The complete native/browser scenarios share `support/processing_workload.dart`; the browser uses ten warmups and 100 measured iterations per size. Setup/input allocation and teardown are outside each timed operation. Bulk admission/diff assertions are outside their timed calls; identity and collapse guards remain inside those timed operations, matching the original complete fixture. Each scenario emits cold, raw sample, p50/p95/p99/worst microseconds, declared count and iteration counts. The JSON workload is `direct-domain-collection-processing`; `remaining_operations` must be zero. Processing has no rendered frame cadence.

## Calibrated retained-owner heap fixture

Compile `benchmark/collection_lifecycle_web.dart` into a separate release-JavaScript directory with the same HTML shell. The root runner uses `--heap-soak --heap-workload domain-collections` and the existing primitive-only lifecycle hooks. It checks 128 original domain entities per cycle with captured payload callbacks in identity, loader, active search, sort, group, aggregation and listeners, plus link metadata. A real initial page load exercises the pagination adapter before bulk admission. Every cycle also checks direct identity, collapse/expand, diff and retired selection cleanup.

The fixture deliberately retains exactly nine roots: latest disposed controller/projection, six closed caller-owned managers (filter/sort/group/selection/aggregation/link), and a cleared borrowed source view. It never keeps an entity list or populated tree alive. The controller retains an empty closed root tombstone after terminal disposal; its original key/loader callbacks are released. Legacy standalone Node disposal/reuse is unchanged.

Cumulative registrations per cycle are `domain_entity=2`, `payload=1`, `node=9` (retired populated root and group nodes), `observer=8`, and one each of `controller`, `projection`, `filter`, `sort`, `group`, `selection`, `aggregate`, `link`, `source_view`. After forced collection the expected one current instance in each owner/view family remains visible in raw results; every surplus retired owner is a leak candidate. Entity/payload/node/observer families must reach zero. All definitions, data/key stores, projected positions, pagination states, selections, links and listeners are empty; eight owners report closed.

Calibration separately retains eight fully touched 64KiB buffers and then releases them. Weak storage prunes only dead probes and fails at 16,384 probes per family rather than silently evicting live observations. Probe registrations never decrease. Functional tests cannot force collection and therefore verify workload, registration counts and teardown state, not browser retention acceptance. Actual calibrated CDP capture, heap plateau and presentation budgets remain pending.


The initial root release Chrome baseline recorded 100k p95 grouped admission 23.2ms, stable identity lookup 9.7ms and bulk diff 27.9ms. These exceed an 8.33ms synchronous operation budget. The next source checkpoint removes redundant list/map copies, defers source-position-index allocation and builds requested section key indexes on demand. Mutation callback order/count remains characterized unchanged; index-read extraction counts intentionally decrease. Same-input/same-timing isolated recapture is required to measure this optimization; functional tests or compilation do not pass those budgets. No fixture scenarios or iteration counts were reduced.

## Separate source-mapped CPU attribution

Compile `benchmark/browser_processing_profile.dart` with Dart `compile js -O4` (retain its generated source map) into a separate directory and copy the HTML shell. The host registers synchronous `mzRunCollectionProcessing(): string`; it never runs the benchmark during startup. Root enables CPU sampling and tracing before invoking that hook through `--dart-benchmark --dart-processing-profile`.

The profile uses unchanged 1k/10k/100k workloads, ten warmups and 100 measured iterations. Marks are `mz.collection.<count>.<scenario>.<warmup|measured>.<iteration>.<start|end>`, with zero-based iterations within each phase. They occur immediately outside the Stopwatch interval. There are 2,640 markers in the complete workload, paired in iteration-major scenario order. Marker exceptions propagate after owned controller/projection/query resources are closed; functional contracts verify both start and end failures. Sampling/marking results are CPU attribution diagnostics, separate from the retained unprofiled timing artifact and heap measurements.

The measured optimization checkpoint reduced 100k p95 admission to 15.301ms, diff to 17.300ms and stable lookup to 0.101ms on root's isolated same-workload capture. Lookup meets 8.33ms there; bulk admission/diff remain above that synchronous budget. The optimized 125-cycle retained-owner heap check passed its scoped calibrated protocol. These processing/heap results do not establish rendered frame cadence or overall production acceptance.
