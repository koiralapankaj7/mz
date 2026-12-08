# Modular Dart & Flutter CI Runner

Fast, reusable CI toolkit powering `.github/workflows/dart-flutter-ci.yml` for both **public** (unlimited free GitHub Actions minutes) and **private** (2,000 free Linux minutes/month) repositories:

- **Automatic `public` vs `private` preset (`mode: auto`)**:
  - **Public repos**: full parallelism (`max-runners: 14`), full sharded tests, and `--coverage` + Codecov on every PR and `main` push (`$0` cost).
  - **Private repos**: saves CI minutes automatically—Draft PRs run `Analyze` only; Ready PRs run symbol-pruned **Test Impact Analysis (TIA)** with bundled tests and `--no-coverage`; merges to `main` run the full sharded suite (`max-runners: 5`) + `--coverage` + Codecov.
- **Parallel Analyze & Test**: `analyze` and `test` both depend directly on `changes`, removing serialized upfront wait time.
- **Test Barrel Bundling (`run_shard.py`)**: Groups bundle-safe `*_test.dart` files into synthetic entrypoints under `.dart_tool/ci_bundles/` (outside `test/` so mirror/hygiene tests remain untouched), both for full shards and for multi-file TIA runs (`> 4` affected files).
- **Dart Import-Graph TIA (`impact.py`)**: Traces `import`, `export`, and `part`/`part of` reverse dependencies with symbol-level barrel pruning (and conservative fallbacks for extensions, `flutter_test_config.dart`, `pubspec.yaml`, deleted files, `lib/`-scanning hygiene/mirror tests, and `>= 65%` blast radius).
- **Automatic Standalone Detection (`discover.py`)**: Keeps `forceGC` / `expectAllFreed` / `LeakTesting.settings =`, `Process.run`, `defineReflectiveSuite`, `goldenFileComparator`, `Platform.script`, `HttpOverrides.global`, and `@Tags(['standalone'])` / `@Tags(['no_bundle'])` / `@Tags(['skip_very_good_optimization'])` unbundled.
- **Pure-Python LCOV Merge (`merge_lcov.py`)**: Merges shard `lcov.info` files in `<1s` without `apt-get install lcov`.

## Reusing in Another Flutter or Dart Repository

### Drop-In Workflow (Works Automatically for Public & Private Repos)

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:
    branches: [main]
    types: [opened, synchronize, reopened, ready_for_review]

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true

jobs:
  ci:
    uses: koiralapankaj7/mz/.github/workflows/dart-flutter-ci.yml@main
    with:
      flutter-version-file: .fvmrc # omit if tracking channel: stable
    secrets: inherit
```

*(Note: include `ready_for_review` in `pull_request.types` on private repos so tests run automatically when you convert a Draft PR to Ready for review. If your private repo does not enforce branch-protection status checks on docs-only PRs, you can also add `paths-ignore: ['**/*.md', 'doc/**', 'docs/**']` under `on.pull_request` and `on.push` to spend 0 minutes on doc edits.)*

### Optional Overrides

| Input | Default | Options |
|---|---|---|
| `mode` | `auto` | `auto`, `public`, `private` |
| `max-runners` | `0` *(auto: 14 public, 5 private)* | Any positive integer |
| `coverage-mode` | `auto` *(always public, main-only private)* | `auto`, `always`, `main-only`, `never` |
| `tia-mode` | `auto` *(never public, pr-only private)* | `auto`, `pr-only`, `never` |
| `skip-tests-on-draft` | `auto` *(false public, true private)* | `auto`, `true`, `false` |
| `enable-gate` | `true` | Set `false` if caller defines its own status check job |

### Monorepo Tuning

Repositories with `packages/*/pubspec.yaml` (and optional root package) are discovered automatically with zero config. Add an optional `.github/ci-test-config.json` to override test weights, define heavy regex/shard slices, or scope `global_trigger_packages`.

## Local Verification

```bash
python3 tool/ci/test_ci_tools.py -v
python3 tool/ci/plan.py --repo-root . --all
```
