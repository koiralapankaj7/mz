# Modular Dart & Flutter CI Runner

Zero-tradeoff CI acceleration toolkit powering `.github/workflows/dart-flutter-ci.yml`:

- **Parallel Analyze & Test**: `analyze` and `test` both depend directly on `changes`, removing serialized upfront wait time.
- **Test Barrel Bundling (`run_shard.py`)**: Groups bundle-safe `*_test.dart` files into synthetic entrypoint bundles under `.dart_tool/ci_bundles/` (outside `test/` so reflection/mirror tests remain untouched), compiling 1 isolate group per bundle instead of spawning hundreds of separate VM/tester instances under `--coverage`.
- **Automatic Standalone Detection (`discover.py`)**: Keeps leak-tracker (`forceGC` / `expectAllFreed` / `LeakTesting.settings =`), `Process.run`, `defineReflectiveSuite`, `goldenFileComparator`, `Platform.script`, `HttpOverrides.global`, and `@Tags(['standalone'])` / `@Tags(['no_bundle'])` / `@Tags(['skip_very_good_optimization'])` files unbundled and isolated.
- **Work-Balanced Runner Sharding (`plan.py`)**: Balances heavy file slices (shard-index or `--name` regex partitions) plus bundles/standalone files across up to `max_total_runners` runners by estimated wall-clock makespan, staying within GitHub's 20-runner free concurrency tier.
- **Pure-Python LCOV Merge (`merge_lcov.py`)**: Merges shard `lcov.info` files in seconds without `apt-get install lcov`, preserving per-package Codecov flags.

## Reusing in Another Flutter or Dart Repository

### Single-Package Repo (including FVM `.fvmrc`)

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:
    branches: [main]

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true

jobs:
  ci:
    uses: koiralapankaj7/mz/.github/workflows/dart-flutter-ci.yml@main
    with:
      flutter-version-file: .fvmrc # omit if tracking channel: stable
      max-runners: 10
    secrets: inherit
```

### Monorepo

Any repository with `packages/*/pubspec.yaml` (and optional root package) works automatically with zero config. Add an optional `.github/ci-test-config.json` to override weights, define heavy regex/shard slices, or scope `global_trigger_packages`.

## Local Verification

```bash
python3 tool/ci/test_ci_tools.py -v
python3 tool/ci/plan.py --repo-root . --all
```
