#!/usr/bin/env python3
"""Dynamic change detection, test classification, and work-balanced shard planner.

Outputs GitHub Actions matrix JSON for:
  - analyze_packages / has_analyze
  - test_shards / has_tests
  - coverage_packages / has_coverage

Supports both monorepos (`packages/*/`) and single-package repos, plus optional
per-repo tuning via `.github/ci-test-config.json`.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass, field
import json
import math
import os
import pathlib
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from discover import (  # noqa: E402
    CiConfig,
    PackageInfo,
    TestFileInfo,
    discover_package_tests,
    discover_packages,
)
from impact import compute_impacted_tests  # noqa: E402

# Files outside `packages/<pkg>/` that require running all packages when changed.
_GLOBAL_CI_TRIGGERS = (
    ".github/workflows/ci.yml",
    ".github/workflows/dart-flutter-ci.yml",
    ".github/ci-test-config.json",
    "tool/ci/",
)


@dataclass
class WorkItem:
    """Single schedulable test work unit inside a runner shard."""

    kind: str  # "bundle" | "file" | "slice"
    weight: float
    files: list[str] = field(default_factory=list)
    config_file: str | None = None
    total_shards: int | None = None
    shard_index: int | None = None
    name_filter: str | None = None

    def to_dict(self) -> dict:
        data: dict = {"kind": self.kind, "weight": round(self.weight, 2)}
        if self.kind == "bundle":
            data["files"] = self.files
            if self.config_file:
                data["config_file"] = self.config_file
        elif self.kind == "file":
            data["file"] = self.files[0]
        elif self.kind == "slice":
            data["file"] = self.files[0]
            if self.total_shards is not None:
                data["total_shards"] = self.total_shards
                data["shard_index"] = self.shard_index
            if self.name_filter:
                data["name_filter"] = self.name_filter
        return data


def _git_changed_files(
    repo_root: pathlib.Path, base: str | None, head: str
) -> list[str] | None:
    if not base:
        return None
    try:
        out = subprocess.check_output(
            ["git", "diff", "--name-only", base, head],
            cwd=repo_root,
            text=True,
            stderr=subprocess.DEVNULL,
        )
        return [line.strip() for line in out.splitlines() if line.strip()]
    except subprocess.CalledProcessError:
        return None


def _select_global_packages(
    packages: list[PackageInfo],
    global_trigger_packages: list[str] | None,
) -> list[PackageInfo]:
    if not global_trigger_packages:
        return list(packages)
    allowed = set(global_trigger_packages)
    selected = [p for p in packages if p.name in allowed]
    return selected or list(packages)


def detect_package_scopes(
    repo_root: pathlib.Path,
    packages: list[PackageInfo],
    changed_files: list[str] | None,
    run_all: bool,
    global_trigger_packages: list[str] | None = None,
    exclude_tags: set[str] | None = None,
    ci_config: CiConfig | None = None,
    enable_tia: bool = False,
    tia_threshold: float = 0.65,
) -> tuple[list[PackageInfo], list[tuple[PackageInfo, str, list[str]]]]:
    """Return `(analyze_list, test_list)` where test entries are `(pkg, mode, targets)`."""
    if run_all or changed_files is None:
        selected = _select_global_packages(packages, global_trigger_packages)
        return selected, [(pkg, "full", []) for pkg in selected]

    for path in changed_files:
        if any(
            path == trig or path.startswith(trig)
            for trig in _GLOBAL_CI_TRIGGERS
        ):
            selected = _select_global_packages(
                packages, global_trigger_packages
            )
            return selected, [(pkg, "full", []) for pkg in selected]
        if path in (
            "pubspec.yaml",
            "pubspec.lock",
            "analysis_options.yaml",
        ) and not any(p.rel_path == "." for p in packages):
            selected = _select_global_packages(
                packages, global_trigger_packages
            )
            return selected, [(pkg, "full", []) for pkg in selected]

    pkg_by_rel = {p.rel_path: p for p in packages}
    pkg_changes: dict[str, list[str]] = {}

    for path in changed_files:
        norm = path.replace("\\", "/")
        parts = norm.split("/")
        if len(parts) >= 3 and parts[0] == "packages":
            rel_pkg = f"packages/{parts[1]}"
            if rel_pkg in pkg_by_rel:
                pkg_changes.setdefault(rel_pkg, []).append("/".join(parts[2:]))
                continue
        if "." in pkg_by_rel and not norm.startswith("packages/"):
            pkg_changes.setdefault(".", []).append(norm)

    analyze_pkgs: list[PackageInfo] = []
    test_pkgs: list[tuple[PackageInfo, str, list[str]]] = []

    for pkg in packages:
        rel_files = pkg_changes.get(pkg.rel_path)
        if not rel_files:
            continue

        pkg_dir = repo_root / pkg.rel_path
        needs_analyze = False
        needs_full_test = False
        changed_tests: set[str] = set()
        skills_changed = False

        for rel in rel_files:
            top = rel.split("/")[0]
            if rel in ("pubspec.yaml", "pubspec.lock", "dart_test.yaml"):
                needs_analyze = True
                needs_full_test = True
            elif rel == "analysis_options.yaml":
                needs_analyze = True
            elif top in ("lib", "bin"):
                needs_analyze = True
                needs_full_test = True
            elif top == "test":
                needs_analyze = True
                if rel.endswith("_test.dart") and (pkg_dir / rel).is_file():
                    changed_tests.add(rel)
                else:
                    needs_full_test = True
            elif top == "skills":
                skills_changed = True

        if needs_analyze:
            analyze_pkgs.append(pkg)

        if enable_tia and (needs_full_test or changed_tests or skills_changed):
            pkg_cfg = ci_config.packages.get(pkg.name, {}) if ci_config else {}
            discovered = discover_package_tests(
                pkg_root=pkg_dir,
                is_flutter=pkg.is_flutter,
                exclude_tags=exclude_tags or set(),
                pkg_config=pkg_cfg,
            )
            active_paths = {
                t.rel_path for t in discovered if t.excluded_reason is None
            }
            impact = compute_impacted_tests(
                pkg_root=pkg_dir,
                pkg_name=pkg.name,
                changed_rel_files=rel_files,
                active_test_paths=active_paths,
                full_threshold=tia_threshold,
            )
            if impact.mode == "full":
                test_pkgs.append((pkg, "full", []))
            elif impact.affected_tests:
                test_pkgs.append(
                    (pkg, "targeted", list(impact.affected_tests))
                )
            continue

        if needs_full_test:
            test_pkgs.append((pkg, "full", []))
        else:
            if skills_changed and (pkg_dir / "test/skill_test.dart").is_file():
                changed_tests.add("test/skill_test.dart")
            if changed_tests:
                test_pkgs.append((pkg, "targeted", sorted(changed_tests)))

    return analyze_pkgs, test_pkgs


def _pack_bundles(
    files: list[TestFileInfo],
    config_file: str | None,
    bundle_count: int,
    max_files_per_bundle: int,
) -> list[WorkItem]:
    if not files:
        return []
    min_needed = max(1, math.ceil(len(files) / max(1, max_files_per_bundle)))
    k = min(len(files), max(bundle_count, min_needed))

    bins: list[list[str]] = [[] for _ in range(k)]
    loads: list[float] = [0.0] * k
    for info in sorted(files, key=lambda f: f.weight, reverse=True):
        # Prefer bins under max_files_per_bundle, otherwise least loaded.
        eligible = [
            i for i in range(k) if len(bins[i]) < max_files_per_bundle
        ] or list(range(k))
        idx = min(eligible, key=lambda i: (loads[i], len(bins[i])))
        bins[idx].append(info.rel_path)
        loads[idx] += info.weight

    return [
        WorkItem(
            kind="bundle",
            weight=loads[i],
            files=sorted(bins[i]),
            config_file=config_file,
        )
        for i in range(k)
        if bins[i]
    ]


def build_package_work_units(
    pkg_root: pathlib.Path,
    pkg: PackageInfo,
    exclude_tags: set[str],
    ci_config: CiConfig,
    runner_count_hint: int,
    allowed_files: set[str] | None = None,
) -> list[WorkItem]:
    """Build balanced work items (slices, standalone files, and bundles)."""
    pkg_cfg = ci_config.packages.get(pkg.name, {})
    tests = discover_package_tests(
        pkg_root=pkg_root,
        is_flutter=pkg.is_flutter,
        exclude_tags=exclude_tags,
        pkg_config=pkg_cfg,
    )
    active = [
        t
        for t in tests
        if t.excluded_reason is None
        and (allowed_files is None or t.rel_path in allowed_files)
    ]
    if not active:
        return []

    by_rel = {t.rel_path: t for t in active}
    work_items: list[WorkItem] = []
    sliced_files: set[str] = set()

    # 1. Configured slices (e.g., giant monolithic fuzz/scale files).
    for entry in pkg_cfg.get("slices", ()):
        rel = entry["file"]
        if rel not in by_rel:
            continue
        sliced_files.add(rel)
        name_filter = entry.get("name")
        shards = entry.get("shards")
        if shards and int(shards) > 1:
            n = int(shards)
            weights = entry.get("weights")
            default_w = by_rel[rel].weight / n
            for idx in range(n):
                w = float(weights[idx]) if weights and idx < len(weights) else default_w
                work_items.append(
                    WorkItem(
                        kind="slice",
                        weight=w,
                        files=[rel],
                        total_shards=n,
                        shard_index=idx,
                        name_filter=name_filter,
                    )
                )
        else:
            w = float(entry.get("weight", by_rel[rel].weight))
            work_items.append(
                WorkItem(
                    kind="slice",
                    weight=w,
                    files=[rel],
                    name_filter=name_filter,
                )
            )

    # 2. Classify remaining active files into standalone vs bundleable (per config).
    bundle_groups: dict[str | None, list[TestFileInfo]] = {}
    for info in active:
        if info.rel_path in sliced_files:
            continue
        # Auto-slice unconfigured giant files when they exceed heavy_slice_threshold.
        if info.weight >= ci_config.heavy_slice_threshold and not any(
            r.startswith("pattern:") or r == "mirror_test"
            for r in info.standalone_reasons
        ):
            n = min(4, max(2, math.ceil(info.weight / 30.0)))
            for idx in range(n):
                work_items.append(
                    WorkItem(
                        kind="slice",
                        weight=info.weight / n,
                        files=[info.rel_path],
                        total_shards=n,
                        shard_index=idx,
                    )
                )
            continue

        if info.standalone:
            work_items.append(
                WorkItem(kind="file", weight=info.weight, files=[info.rel_path])
            )
        else:
            bundle_groups.setdefault(info.config_file, []).append(info)

    # 3. Bundle normal files into ~4 bundles per runner (amortizing VM + coverage).
    for cfg_file, group_files in sorted(
        bundle_groups.items(), key=lambda kv: kv[0] or ""
    ):
        total_group_w = sum(f.weight for f in group_files)
        if len(group_files) <= 2:
            for f in group_files:
                work_items.append(
                    WorkItem(kind="file", weight=f.weight, files=[f.rel_path])
                )
            continue

        # Target enough bundles to saturate 4 cores per runner without tiny 1-file bundles.
        by_weight = math.ceil(
            total_group_w / max(1.0, ci_config.bundle_target_weight)
        )
        desired = max(runner_count_hint * 4, by_weight)
        bundle_count = min(len(group_files) // 2, max(1, desired))
        work_items.extend(
            _pack_bundles(
                group_files,
                config_file=cfg_file,
                bundle_count=bundle_count,
                max_files_per_bundle=ci_config.max_files_per_bundle,
            )
        )

    return work_items


def estimate_package_total_weight(
    repo_root: pathlib.Path,
    pkg: PackageInfo,
    exclude_tags: set[str],
    ci_config: CiConfig,
) -> float:
    """Estimate total CPU cost for a package's full test suite."""
    pkg_root = repo_root / pkg.rel_path
    pkg_cfg = ci_config.packages.get(pkg.name, {})
    tests = discover_package_tests(
        pkg_root=pkg_root,
        is_flutter=pkg.is_flutter,
        exclude_tags=exclude_tags,
        pkg_config=pkg_cfg,
    )
    active = [t for t in tests if t.excluded_reason is None]
    by_rel = {t.rel_path: t for t in active}

    total = 0.0
    accounted: set[str] = set()
    for entry in pkg_cfg.get("slices", ()):
        rel = entry["file"]
        if rel not in by_rel:
            continue
        accounted.add(rel)
        if "weights" in entry:
            total += sum(float(w) for w in entry["weights"])
        elif "weight" in entry:
            total += float(entry["weight"])
        else:
            total += by_rel[rel].weight

    for t in active:
        if t.rel_path not in accounted:
            total += t.weight
    return total


def allocate_runners(
    full_packages: list[tuple[PackageInfo, float]],
    ci_config: CiConfig,
) -> dict[str, int]:
    """Distribute runner budget across full-test packages proportionally to CPU work."""
    if not full_packages:
        return {}

    budget = max(len(full_packages), ci_config.max_total_runners)
    allocation: dict[str, int] = {}
    heavy: list[tuple[PackageInfo, float]] = []

    for pkg, weight in full_packages:
        if weight <= ci_config.min_shard_threshold:
            allocation[pkg.name] = 1
        else:
            heavy.append((pkg, weight))

    remaining = max(0, budget - sum(allocation.values()))
    if not heavy:
        return allocation

    if remaining <= len(heavy):
        for pkg, _ in heavy:
            allocation[pkg.name] = 1
        return allocation

    # Give each heavy package at least 2 runners, then split remainder by weight.
    total_heavy_w = sum(w for _, w in heavy)
    for pkg, weight in heavy:
        pkg_cfg = ci_config.packages.get(pkg.name, {})
        max_for_pkg = int(pkg_cfg.get("max_runners", budget))
        share = round(remaining * (weight / total_heavy_w))
        allocation[pkg.name] = max(2, min(max_for_pkg, share))

    # Trim if rounding exceeded remaining budget.
    while sum(allocation[p.name] for p, _ in heavy) > remaining:
        heaviest = max(heavy, key=lambda pw: allocation[pw[0].name])[0]
        if allocation[heaviest.name] <= 1:
            break
        allocation[heaviest.name] -= 1

    return allocation


def pack_shards(
    work_items: list[WorkItem], runner_count: int
) -> list[list[WorkItem]]:
    """Assign work items onto `runner_count` runners balancing wall-clock makespan."""
    if not work_items:
        return []
    r = max(1, min(runner_count, len(work_items)))
    shards: list[list[WorkItem]] = [[] for _ in range(r)]
    slice_sum: list[float] = [0.0] * r
    slice_cnt: list[int] = [0] * r
    direct_cpu: list[float] = [0.0] * r
    direct_max: list[float] = [0.0] * r
    total_cpu: list[float] = [0.0] * r

    slices = sorted(
        (w for w in work_items if w.kind == "slice"),
        key=lambda w: w.weight,
        reverse=True,
    )
    others = sorted(
        (w for w in work_items if w.kind != "slice"),
        key=lambda w: w.weight,
        reverse=True,
    )

    # Spread heavy slices evenly across runners by sequential slice sum & count.
    for item in slices:
        idx = min(
            range(r),
            key=lambda i: (slice_sum[i], slice_cnt[i], total_cpu[i]),
        )
        shards[idx].append(item)
        slice_sum[idx] += item.weight
        slice_cnt[idx] += 1
        total_cpu[idx] += item.weight

    # Pack bundles and standalone targets to minimize sequential slice + parallel direct wall time.
    for item in others:
        idx = min(
            range(r),
            key=lambda i: (
                slice_sum[i]
                + max(
                    max(direct_max[i], item.weight),
                    (direct_cpu[i] + item.weight) / 3.0,
                ),
                total_cpu[i] + item.weight,
            ),
        )
        shards[idx].append(item)
        direct_cpu[idx] += item.weight
        direct_max[idx] = max(direct_max[idx], item.weight)
        total_cpu[idx] += item.weight

    return [s for s in shards if s]


def plan_ci(
    repo_root: pathlib.Path,
    base: str | None,
    head: str,
    exclude_tags: set[str],
    ci_config: CiConfig,
    run_all: bool = False,
    enable_tia: bool = False,
    tia_threshold: float = 0.65,
    skip_tests: bool = False,
) -> dict:
    """Compute analyze, test shard, and coverage matrices for GitHub Actions."""
    packages = discover_packages(repo_root)
    changed_files = (
        None if run_all else _git_changed_files(repo_root, base, head)
    )
    analyze_pkgs, test_pkgs = detect_package_scopes(
        repo_root=repo_root,
        packages=packages,
        changed_files=changed_files,
        run_all=run_all,
        global_trigger_packages=ci_config.global_trigger_packages,
        exclude_tags=exclude_tags,
        ci_config=ci_config,
        enable_tia=enable_tia,
        tia_threshold=tia_threshold,
    )

    analyze_matrix = [
        {"name": p.name, "path": p.rel_path, "is_flutter": p.is_flutter}
        for p in analyze_pkgs
    ]

    if skip_tests:
        return {
            "analyze_packages": analyze_matrix,
            "has_analyze": bool(analyze_matrix),
            "test_shards": [],
            "has_tests": False,
            "coverage_packages": [],
            "has_coverage": False,
        }

    full_with_weights = [
        (
            pkg,
            estimate_package_total_weight(
                repo_root, pkg, exclude_tags, ci_config
            ),
        )
        for pkg, mode, _ in test_pkgs
        if mode == "full"
    ]
    runner_alloc = allocate_runners(full_with_weights, ci_config)

    test_shards: list[dict] = []
    coverage_packages: list[dict] = []

    for pkg, mode, targets in test_pkgs:
        if mode == "targeted":
            if len(targets) > 4:
                items = build_package_work_units(
                    pkg_root=repo_root / pkg.rel_path,
                    pkg=pkg,
                    exclude_tags=exclude_tags,
                    ci_config=ci_config,
                    runner_count_hint=1,
                    allowed_files=set(targets),
                )
                if not items:
                    continue
                test_shards.append({
                    "name": pkg.name,
                    "path": pkg.rel_path,
                    "is_flutter": pkg.is_flutter,
                    "mode": "targeted",
                    "shard_label": f"targeted ({len(targets)} files)",
                    "shard_index": 0,
                    "total_shards": 1,
                    "exclude_tags": sorted(exclude_tags),
                    "targets": [],
                    "tasks": [item.to_dict() for item in items],
                })
            else:
                test_shards.append({
                    "name": pkg.name,
                    "path": pkg.rel_path,
                    "is_flutter": pkg.is_flutter,
                    "mode": "targeted",
                    "shard_label": "targeted",
                    "shard_index": 0,
                    "total_shards": 1,
                    "exclude_tags": sorted(exclude_tags),
                    "targets": targets,
                    "tasks": [],
                })
            continue

        runners = runner_alloc.get(pkg.name, 1)
        items = build_package_work_units(
            pkg_root=repo_root / pkg.rel_path,
            pkg=pkg,
            exclude_tags=exclude_tags,
            ci_config=ci_config,
            runner_count_hint=runners,
        )
        packed = pack_shards(items, runners)
        total_shards = len(packed)
        if total_shards == 0:
            continue

        coverage_packages.append({
            "name": pkg.name,
            "path": pkg.rel_path,
            "total_shards": total_shards,
        })

        for idx, shard_items in enumerate(packed):
            label = (
                "full"
                if total_shards == 1
                else f"shard {idx + 1}/{total_shards}"
            )
            test_shards.append({
                "name": pkg.name,
                "path": pkg.rel_path,
                "is_flutter": pkg.is_flutter,
                "mode": "full",
                "shard_label": label,
                "shard_index": idx,
                "total_shards": total_shards,
                "exclude_tags": sorted(exclude_tags),
                "targets": [],
                "tasks": [item.to_dict() for item in shard_items],
            })

    return {
        "analyze_packages": analyze_matrix,
        "has_analyze": bool(analyze_matrix),
        "test_shards": test_shards,
        "has_tests": bool(test_shards),
        "coverage_packages": coverage_packages,
        "has_coverage": bool(coverage_packages),
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Plan parallel analyze and sharded test matrices."
    )
    parser.add_argument("--repo-root", type=pathlib.Path, default=pathlib.Path("."))
    parser.add_argument("--base", default="")
    parser.add_argument("--head", default="HEAD")
    parser.add_argument("--exclude-tags", default="golden,perf")
    parser.add_argument(
        "--config",
        type=pathlib.Path,
        default=pathlib.Path(".github/ci-test-config.json"),
    )
    parser.add_argument("--max-runners", type=int, default=0)
    parser.add_argument("--all", action="store_true")
    parser.add_argument(
        "--tia",
        action="store_true",
        help="Use Dart import-graph Test Impact Analysis on changed files.",
    )
    parser.add_argument(
        "--tia-threshold",
        type=float,
        default=0.65,
        help="Promote TIA to full sharded suite when impacted ratio >= threshold.",
    )
    parser.add_argument(
        "--skip-tests",
        action="store_true",
        help="Plan analyze only (e.g. draft PRs on private repos).",
    )
    parser.add_argument("--github-output", type=pathlib.Path, default=None)
    args = parser.parse_args(argv)

    repo_root = args.repo_root.resolve()
    config_path = (
        args.config if args.config.is_absolute() else repo_root / args.config
    )
    ci_config = CiConfig.load(config_path)
    if args.max_runners > 0:
        ci_config.max_total_runners = args.max_runners

    exclude_tags = {
        t.strip()
        for t in args.exclude_tags.replace("||", ",").split(",")
        if t.strip()
    }
    plan = plan_ci(
        repo_root=repo_root,
        base=args.base or None,
        head=args.head,
        exclude_tags=exclude_tags,
        ci_config=ci_config,
        run_all=args.all,
        enable_tia=args.tia,
        tia_threshold=args.tia_threshold,
        skip_tests=args.skip_tests,
    )

    if args.github_output:
        with args.github_output.open("a", encoding="utf-8") as f:
            f.write(
                f"analyze_packages={json.dumps(plan['analyze_packages'])}\n"
            )
            f.write(
                f"has_analyze={'true' if plan['has_analyze'] else 'false'}\n"
            )
            f.write(f"test_shards={json.dumps(plan['test_shards'])}\n")
            f.write(f"has_tests={'true' if plan['has_tests'] else 'false'}\n")
            f.write(
                f"coverage_packages={json.dumps(plan['coverage_packages'])}\n"
            )
            f.write(
                f"has_coverage={'true' if plan['has_coverage'] else 'false'}\n"
            )

    print("Analyze packages:", json.dumps(plan["analyze_packages"]))
    print(f"Planned {len(plan['test_shards'])} test shard(s):")
    for shard in plan["test_shards"]:
        w = sum(t.get("weight", 0) for t in shard["tasks"])
        print(
            f"  - {shard['name']} ({shard['shard_label']}): "
            f"{len(shard['tasks'])} task(s), est_cpu={w:.1f}s"
        )
    print("Coverage packages:", json.dumps(plan["coverage_packages"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
