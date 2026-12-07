#!/usr/bin/env python3
"""Package discovery and Dart/Flutter test classification utilities.

Shared by `plan.py` and `run_shard.py`. Works out-of-the-box for both
single-package repositories and monorepos (`packages/*/pubspec.yaml`), with
optional overrides in `.github/ci-test-config.json`.
"""

from __future__ import annotations

from dataclasses import dataclass, field
import json
import pathlib
import re

STANDALONE_TAGS = frozenset({
    "standalone",
    "no_bundle",
    "skip_very_good_optimization",
})

_FLUTTER_DEP_RE = re.compile(r"^\s*flutter\s*:", re.MULTILINE)
_PKG_NAME_RE = re.compile(r"^\s*name\s*:\s*([A-Za-z0-9_]+)", re.MULTILINE)

# Header-only annotations before the first declaration/import body.
_TEST_ON_RE = re.compile(r"""@TestOn\(\s*(['"])(.*?)\1\s*\)""", re.DOTALL)
_TAGS_RE = re.compile(r"""@Tags\(\s*\[(.*?)\]\s*\)""", re.DOTALL)
_STRING_LIT_RE = re.compile(r"""(['"])(.*?)\1""")

_SYNC_ZERO_ARG_MAIN_RE = re.compile(
    r"^(?:void\s+)?main\s*\(\s*\)\s*(?:\{|=>)", re.MULTILINE
)
_ASYNC_OR_ARGS_MAIN_RE = re.compile(
    r"^(?:Future\s*<[^>]*>\s+main\b|(?:void\s+)?main\s*\([^)\s]|"
    r"(?:void\s+)?main\s*\(\s*\)\s+async\b)",
    re.MULTILINE,
)

_STANDALONE_PATTERNS = (
    re.compile(r"\bforceGC\b"),
    re.compile(r"\bexpectAllFreed\b"),
    re.compile(r"\bexpectUnmountedFreed\b"),
    re.compile(r"\bexpectFreed\b"),
    re.compile(r"\bLeakTesting\.settings\s*="),
    re.compile(r"\bProcess\.(?:run|runSync|start)\b"),
    re.compile(r"\bdefineReflectiveSuite\b"),
    re.compile(r"\bgoldenFileComparator\b"),
    re.compile(r"\bPlatform\.script\b"),
    re.compile(r"\bHttpOverrides\.global\s*="),
)

_TEST_CALL_RE = re.compile(r"\b(?:test|testWidgets)\s*\(")
_FUZZ_SEEDS_RE = re.compile(r"\bfuzzSeeds\s*\(\s*(\d+)")


@dataclass(frozen=True)
class PackageInfo:
    """Metadata for a discoverable Dart or Flutter package."""

    name: str
    rel_path: str
    is_flutter: bool


@dataclass(frozen=True)
class TestFileInfo:
    """Classification and cost metadata for a single `*_test.dart` file."""

    rel_path: str
    weight: float
    standalone: bool
    config_file: str | None
    excluded_reason: str | None = None
    standalone_reasons: tuple[str, ...] = ()


@dataclass
class CiConfig:
    """Optional repository-level CI tuning loaded from JSON."""

    max_total_runners: int = 14
    min_shard_threshold: float = 55.0
    bundle_target_weight: float = 18.0
    max_files_per_bundle: int = 20
    heavy_slice_threshold: float = 45.0
    global_trigger_packages: list[str] = field(default_factory=list)
    packages: dict[str, dict] = field(default_factory=dict)

    @classmethod
    def load(cls, path: pathlib.Path | None) -> CiConfig:
        if path is None or not path.is_file():
            return cls()
        raw = json.loads(path.read_text(encoding="utf-8"))
        return cls(
            max_total_runners=int(raw.get("max_total_runners", 14)),
            min_shard_threshold=float(raw.get("min_shard_threshold", 55.0)),
            bundle_target_weight=float(raw.get("bundle_target_weight", 18.0)),
            max_files_per_bundle=int(raw.get("max_files_per_bundle", 20)),
            heavy_slice_threshold=float(raw.get("heavy_slice_threshold", 45.0)),
            global_trigger_packages=[
                str(p) for p in raw.get("global_trigger_packages", [])
            ],
            packages=dict(raw.get("packages", {})),
        )


def _read_pubspec_info(
    pkg_dir: pathlib.Path, rel_path: str, fallback_name: str
) -> PackageInfo:
    text = (pkg_dir / "pubspec.yaml").read_text(encoding="utf-8")
    name_match = _PKG_NAME_RE.search(text)
    name = name_match.group(1) if name_match else fallback_name
    is_flutter = bool(_FLUTTER_DEP_RE.search(text))
    return PackageInfo(name=name, rel_path=rel_path, is_flutter=is_flutter)


def discover_packages(repo_root: pathlib.Path) -> list[PackageInfo]:
    """Discover all Dart/Flutter packages in a monorepo or single-package repo."""
    packages: list[PackageInfo] = []

    packages_dir = repo_root / "packages"
    if packages_dir.is_dir():
        for child in sorted(packages_dir.iterdir()):
            if child.is_dir() and (child / "pubspec.yaml").is_file():
                packages.append(
                    _read_pubspec_info(
                        child, f"packages/{child.name}", child.name
                    )
                )

    root_pubspec = repo_root / "pubspec.yaml"
    if root_pubspec.is_file() and (
        (repo_root / "lib").is_dir() or (repo_root / "test").is_dir()
    ):
        root_pkg = _read_pubspec_info(
            repo_root, ".", repo_root.resolve().name
        )
        if all(p.rel_path != "." for p in packages):
            packages.insert(0, root_pkg)

    return packages


def _find_flutter_test_config(
    pkg_root: pathlib.Path, test_rel_path: str
) -> str | None:
    resolved_root = pkg_root.resolve()
    test_root = resolved_root / "test"
    cur = (resolved_root / test_rel_path).parent
    while True:
        candidate = cur / "flutter_test_config.dart"
        if candidate.is_file():
            return str(candidate.relative_to(resolved_root)).replace("\\", "/")
        if cur == test_root or cur == cur.parent:
            break
        cur = cur.parent
    return None


def _is_vm_excluded(test_on_expr: str, host_os: str = "linux") -> bool:
    expr = test_on_expr.lower()
    if any(tok in expr for tok in ("browser", "chrome", "firefox", "safari")):
        if "vm" not in expr and "!" not in expr:
            return True
    if host_os == "linux":
        if ("mac-os" in expr or "windows" in expr) and "linux" not in expr:
            if "!" not in expr:
                return True
    return False


def estimate_weight(
    text: str,
    rel_path: str,
    is_flutter: bool,
    override_weights: dict[str, float] | None = None,
    standalone: bool = False,
) -> float:
    """Estimate single-core test execution cost in seconds-equivalent."""
    if override_weights and rel_path in override_weights:
        return float(override_weights[rel_path])

    lines = text.count("\n") + 1
    test_calls = len(_TEST_CALL_RE.findall(text))
    widget_tests = len(re.findall(r"\btestWidgets\s*\(", text))
    fuzz_total = sum(int(m) for m in _FUZZ_SEEDS_RE.findall(text))

    if is_flutter:
        fuzz_factor = 0.08 if widget_tests > 0 else 0.008
        base = (
            0.25
            + (lines / 450.0)
            + (test_calls * 0.045)
            + (min(fuzz_total, 200) * fuzz_factor)
        )
        if standalone:
            base += 1.5
    else:
        # Pure-Dart bundled tests run in ~4-6ms/test; standalone pays VM startup.
        base = (
            0.04
            + (lines / 2200.0)
            + (test_calls * 0.004)
            + (min(fuzz_total, 200) * 0.01)
        )
        if standalone:
            base += 1.5
    return round(max(0.15, base), 2)


def classify_test_file(
    pkg_root: pathlib.Path,
    rel_path: str,
    is_flutter: bool,
    exclude_tags: set[str],
    pkg_config: dict | None = None,
    host_os: str = "linux",
) -> TestFileInfo:
    """Inspect a `*_test.dart` file for exclusions, config scope, and bundling safety."""
    cfg = pkg_config or {}
    file_path = pkg_root / rel_path
    text = file_path.read_text(encoding="utf-8", errors="replace")

    # Inspect header before first import/export for @TestOn / @Tags.
    header = text[:4096]
    if test_on_m := _TEST_ON_RE.search(header):
        if _is_vm_excluded(test_on_m.group(2), host_os=host_os):
            return TestFileInfo(
                rel_path=rel_path,
                weight=0.0,
                standalone=True,
                config_file=None,
                excluded_reason=f"@TestOn({test_on_m.group(2)})",
            )

    file_tags: set[str] = set()
    if tags_m := _TAGS_RE.search(header):
        file_tags = {m[1] for m in _STRING_LIT_RE.findall(tags_m.group(1))}
        hit_excluded = file_tags & exclude_tags
        if hit_excluded:
            return TestFileInfo(
                rel_path=rel_path,
                weight=0.0,
                standalone=True,
                config_file=None,
                excluded_reason=f"@Tags({sorted(hit_excluded)})",
            )

    explicit_exclude = set(cfg.get("exclude", ()))
    if rel_path in explicit_exclude:
        return TestFileInfo(
            rel_path=rel_path,
            weight=0.0,
            standalone=True,
            config_file=None,
            excluded_reason="config exclude",
        )

    reasons: list[str] = []
    if file_tags & STANDALONE_TAGS:
        reasons.append(f"tag:{sorted(file_tags & STANDALONE_TAGS)}")
    if "// ci:standalone" in header:
        reasons.append("comment:ci:standalone")
    if rel_path in set(cfg.get("standalone", ())):
        reasons.append("config:standalone")
    if pathlib.Path(rel_path).name == "lib_mirror_test.dart":
        reasons.append("mirror_test")

    if _ASYNC_OR_ARGS_MAIN_RE.search(text) or not _SYNC_ZERO_ARG_MAIN_RE.search(
        text
    ):
        reasons.append("non_sync_zero_arg_main")

    for pat in _STANDALONE_PATTERNS:
        if pat.search(text):
            reasons.append(f"pattern:{pat.pattern}")

    config_file = (
        _find_flutter_test_config(pkg_root, rel_path) if is_flutter else None
    )
    weight = estimate_weight(
        text,
        rel_path,
        is_flutter,
        cfg.get("weights"),
        standalone=bool(reasons),
    )

    return TestFileInfo(
        rel_path=rel_path,
        weight=weight,
        standalone=bool(reasons),
        config_file=config_file,
        standalone_reasons=tuple(reasons),
    )


def discover_package_tests(
    pkg_root: pathlib.Path,
    is_flutter: bool,
    exclude_tags: set[str],
    pkg_config: dict | None = None,
    host_os: str = "linux",
) -> list[TestFileInfo]:
    """Discover and classify all `*_test.dart` files under `<pkg_root>/test`."""
    test_root = pkg_root / "test"
    if not test_root.is_dir():
        return []

    results: list[TestFileInfo] = []
    for path in sorted(test_root.rglob("*_test.dart")):
        rel = str(path.relative_to(pkg_root)).replace("\\", "/")
        results.append(
            classify_test_file(
                pkg_root=pkg_root,
                rel_path=rel,
                is_flutter=is_flutter,
                exclude_tags=exclude_tags,
                pkg_config=pkg_config,
                host_os=host_os,
            )
        )
    return results
