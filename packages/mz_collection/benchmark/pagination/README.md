# Recovered paginator processing workload

Benchmarks of the pagination library (`package:mz_collection/pagination.dart`,
formerly the `mz_pagination` package). Run its disposal and soak checks with
`dart test benchmark/pagination/test`.

Both entrypoints use original Paginator.onStart/onComplete and real PageStore
append application over direct integer entities. Storage is cleared outside each
timed request, bounding retention to one page. Each size1/50/5000 has1000warmup
and5000measured requests; samples include admission, a completed fake loader
future, original completion and storage append. All explicit and owned-state
resources are verified disposed. This is processing, not rendered frame/FPS proof.

The schema identifies recovered-paginator-default-store. final_offset is the
original paginator's actual store-count offset (one page); final_server_offset
is caller-maintained consumed progress. Do not compare these as equal or claim
the original default computes CT2 consumed progress. Tests verify full workload
cardinality, storage count, caller progress and teardown. Chrome Stopwatch samples
can round to0; no zero-cost claim follows.

Run dart run benchmark/pagination/processing.dart (from packages/mz_collection) for native diagnostics or compile
browser_processing.dart with dart compile js -O4 for an isolated Chrome capture.
Coordinate captures with the root agent; none is accepted from concurrent load.

## Lifecycle and real nested rendering acceptance hosts

`support/lifecycle_soak.dart` exercises eight starts, five original response
applications, explicit failure/retry, scoped reset preserving another group's
cursor, two retired/stale completions and default/borrowed ownership per cycle.
Direct entity payloads are touched64KiB buffers. Closed default owners remain
rooted intentionally; their closed stores/state must be empty. Weak probes are
pruned only after actual collection and a live cap throws before a batch rather
than evicting live/uncollected records. Eight positive-control buffers touch
all524288 bytes; the checksum is2359296. Allocation/forced-GC runs are separate
from rendering runs. A native functional probe count is not GC evidence.

`lifecycle_web.dart` exposes the existing generic hooks returning JSON strings
for run/read and numeric bytes for retain. Workload `pagination` reports
cumulative completed_cycles, requests_started, responses_applied,
stale_responses_rejected, explicit_retries, borrowed_state_preserved,
remaining_operations/listeners, retained_disposed_owners and root_graph.
Root graph/probes expose registrations, capacity/live count, closed rooted
owners, rooted_store_items, control bytes/checksum and actual weak families:
payload, paginator, store, state, control. Held closed owner/state counts are
expected; payload/control survivors must reach zero after calibrated GC.
No payload correction or owner subtraction may disguise retained direct items.

`tool/pagination_lab/lib/rendered_acceptance_main.dart` exposes `mzRunPaginationFrames`.
Its real outer/group PaginationScope layers dispatch real PaginationTriggers
under original ConcurrentDispatch with caller group/extra metadata. Four groups
retain400 direct caller records with normal theme text and semantics; lazy
SliverLists paint only the mounted visible viewport. Six phases run manual,
automatic mounting, failure with a noninitial token, explicit trigger retry,
search and reset. Each phase records revision, exact expected visible mounted
row IDs, actual acknowledged painted IDs and all four store counts; incomplete
paint or unexpected outer-scope dispatch fails. Custom render probes acknowledge
only after actual child Text/background painting. They do not measure physical
presentation, and endOfFrame completion cannot establish120Hz delivery. External
trace, calibrated allocation, teardown and supported browser gates remain open.

The headed entrypoint loads licensed local Roboto2.137 under explicit Roboto
and PaginationRoboto aliases before publishing its browser hook. Font SHA256:
`79e851404657dac2106b3d22ad256d47824a9a5765458edb72c9102a45816d95`.
The local bootstrap configures `canvasKitBaseUrl: 'canvaskit/'`, avoiding a CDN
renderer dependency. Verify startup/font/asset provenance in the actual capture;
source configuration and widget tests alone cannot prove an offlineheaded run.

The action totals are incremented by instrumentation that delegates to the
original `onStart`, `applyResponse` and `onComplete` methods. They are not
inferred from completed-cycle multipliers. Read probes always include all five
families with zero for absent live targets; `registrations_by_family` records
cumulative observations independently of collection. Each completed cycle
registers payload1/store1/state2/paginator2. Exactly one closed default owner
and its owned trigger state are kept strongly reachable per cycle; the other
paginator, borrowed store and borrowed state must collect. After calibrated GC,
expected rooted paginator/state survivors equal completed_cycles, while
payload/store/control survivors are zero. Aggregate weak registrations equal
6*completed_cycles plus positive-control registrations. Rooted stores, state IDs,
loading owners and listeners must all be zero even while their owners are held.

The font byte/header contract is VM-only because mocked browser widget asset IO
stalled both ordinary and runAsync reads. The failed/hung logs remain in build;
this does not waive browser typography/startup acceptance. All seven real nested
rendering contracts and the seven playground contracts execute on Chrome.
The actual release entrypoint must prove its bundled font/alias and local renderer
startup in the headed capture; widget Ahem typography is not that proof.

`mzDisposePaginationRendering(): Promise<JSONString>` performs real `runApp`
unmount, waits for the completed frame and closes the controller. Its receipt is
`{unmounted, controller_disposed, rooted_items, remaining_listeners,
retained_trigger_callbacks, remaining_operations}`. The first two booleans come
from the root GlobalKey and controller lifecycle; all counts come from live
resource/registry getters. Additional internal guards check all four paginator,
store and state owners are closed and their state IDs/hints/mounted rows are
empty. The hook is exported only after the local font and initial frame are ready.
