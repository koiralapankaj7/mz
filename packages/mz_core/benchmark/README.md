# mz_core benchmarks

Processing benchmarks for the Dart-only foundation. Each file is a standalone
entry point that prints machine-readable results (p50/p95/p99/worst and raw
samples). They measure processing cost only; they do not certify retained
memory or delivered frame rate.

| Benchmark | Measures |
| --- | --- |
| `async_logger_benchmark.dart` | AsyncLogger admission and event-loop delivery |
| `batch_execution_benchmark.dart` | Public batch execution including physical settlement |
| `disposal_benchmark.dart` | DisposalScope cleanup through physical completion |
| `extensions_benchmark.dart` | Indexed mapping and separator construction |
| `json_output_benchmark.dart` | Sanitized JSON formatting without destination I/O |
| `logging_benchmark.dart` | QueuedLogOutput submission/overflow and plain-text formatting |
| `memoization_benchmark.dart` | MemoizationCache hits and eviction registration |
| `native_logging_benchmark.dart` | Native processing and awaited file delivery |
| `scheduling_benchmark.dart` | Debounce/throttle registration and cancellation |
| `suite_benchmark.dart` | Unified AOT/JIT/Web microbenchmark suite across all foundation hot paths (median of 7 runs, `ns/op` & `ops/s`) |
| `undo_history_benchmark.dart` | Bounded record, undo and redo |
| `value_controller_benchmark.dart` | Silent, notifying and equal ValueController updates |

## Running

From the repository root, with the pinned Dart SDK:

```sh
dart run packages/mz_core/benchmark/scheduling_benchmark.dart
```

For Chrome processing results, compile with `dart compile js -O4` into a
directory under `.workspace-results/`, copy `web/index.html` next to
`main.dart.js`, and run `node tool/performance/chrome_trace.mjs
--dart-benchmark --app <dir> --output <dir>`.

## Lifecycle heap soaks

`event_lifecycle_soak_*.dart` (controllers, scopes, events, retries, streams)
and `logger_lifecycle_soak_*.dart` (loggers, groups, outputs) share the
fixtures in `support/`. The `_native` entries verify that every cycle drains
ownership; the `_web` entries expose commands to the Chrome heap runner:

```sh
dart compile js -O4 packages/mz_core/benchmark/event_lifecycle_soak_web.dart -o .workspace-results/lifecycle-heap-soak/main.dart.js
cp packages/mz_core/benchmark/web/index.html .workspace-results/lifecycle-heap-soak/index.html
node tool/performance/chrome_trace.mjs --app .workspace-results/lifecycle-heap-soak --output .workspace-results/chrome/lifecycle-heap-soak --heap-soak
```

Use `--heap-workload logging` for the logger soak. The runner detects a
deliberate 512 KiB retention control before measuring, then fails on surviving
weak-probe objects, more than 1 MiB growth or more than 1 KiB per-cycle slope.
