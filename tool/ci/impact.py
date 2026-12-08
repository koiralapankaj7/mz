#!/usr/bin/env python3
"""Static Dart import/export/part graph for Test Impact Analysis (TIA).

Traces transitive reverse dependencies within a Dart/Flutter package so PR
runs can execute only the `*_test.dart` files reachable from changed source or
test-helper files, while falling back conservatively to full-suite execution on
config, asset, deleted-file, or high-blast-radius changes.

Handles Dart barrel files (`export 'src/...';`) via symbol-level barrel
pruning: direct `import` and `part`/`part of` edges always propagate
unconditionally, while re-export barrels only propagate to consumers that
reference at least one public symbol from an affected library (with automatic
conservative propagation for implicit `extension` declarations).
"""

from __future__ import annotations

from collections import deque
from dataclasses import dataclass
import pathlib
import posixpath
import re

# Matches single/double-quoted Dart string literals or comments so we strip
# comments without corrupting URI strings.
_COMMENT_OR_STRING_RE = re.compile(
    r"""
    (?P<string>
        r?'''[\s\S]*?''' |
        r?\"\"\"[\s\S]*?\"\"\" |
        r?'(?:\\.|[^'\\\n])*' |
        r?\"(?:\\.|[^\"\\\n])*\"
    )
    | (?P<comment>//[^\n]*|/\*[\s\S]*?\*/)
    """,
    re.VERBOSE,
)

# Matches Dart directive statements: import / export / part / part of / library.
_DIRECTIVE_RE = re.compile(
    r"""
    \b(?P<kind>import|export|part\s+of|part|library)\b
    (?P<body>[^;]*);
    """,
    re.VERBOSE,
)

_URI_LITERAL_RE = re.compile(r"""(['"])([^'"\n]+)\1""")
_LIB_NAME_RE = re.compile(r"^\s*([A-Za-z_][A-Za-z0-9_.]*)\s*$")

# Top-level public declarations (classes, mixins, enums, typedefs, extension
# types, top-level functions/getters/variables).
_PUBLIC_TYPE_DECL_RE = re.compile(
    r"^(?:abstract\s+|base\s+|interface\s+|final\s+|sealed\s+|mixin\s+)*"
    r"(?:class|mixin|enum|typedef|extension\s+type)\s+([A-Za-z][A-Za-z0-9_]*)\b",
    re.MULTILINE,
)
_PUBLIC_VALUE_DECL_RE = re.compile(
    r"^(?:const\s+|final\s+|late\s+|external\s+)*"
    r"(?:[A-Za-z_][A-Za-z0-9_<>,?.\s]*?\s+)?"
    r"(?:get\s+|set\s+)?([A-Za-z][A-Za-z0-9_]*)\s*(?:<[^>]*>)?\s*(?:\(|=>|=|;)",
    re.MULTILINE,
)
# Regular `extension` (not `extension type`) can be invoked implicitly without
# naming the extension in consumer code.
_IMPLICIT_EXTENSION_RE = re.compile(
    r"^\s*extension\s+(?!type\b)", re.MULTILINE
)
_IDENT_RE = re.compile(r"\b[A-Za-z_][A-Za-z0-9_]*\b")

_DART_KEYWORDS = frozenset({
    "abstract",
    "as",
    "assert",
    "async",
    "await",
    "base",
    "break",
    "case",
    "catch",
    "class",
    "const",
    "continue",
    "covariant",
    "default",
    "deferred",
    "do",
    "dynamic",
    "else",
    "enum",
    "export",
    "extends",
    "extension",
    "external",
    "factory",
    "false",
    "final",
    "finally",
    "for",
    "Function",
    "get",
    "hide",
    "if",
    "implements",
    "import",
    "in",
    "interface",
    "is",
    "late",
    "library",
    "mixin",
    "new",
    "null",
    "of",
    "on",
    "operator",
    "part",
    "required",
    "rethrow",
    "return",
    "sealed",
    "set",
    "show",
    "static",
    "super",
    "switch",
    "sync",
    "this",
    "throw",
    "true",
    "try",
    "typedef",
    "var",
    "void",
    "when",
    "while",
    "with",
    "yield",
})

# Always-include invariant tests that inspect `lib/` via filesystem scanning
# rather than importing every source file directly.
_LIB_SCAN_NAME_RE = re.compile(
    r"(?:^|/)(?:lib_[a-z0-9_]+_test|.*(?:hygiene|mirror|dartdoc|size)_test|"
    r"ledger_test|readme[a-z0-9_]*_test)\.dart$"
)
_LIB_SCAN_BODY_RE = re.compile(
    r"""\bDirectory\s*\([^)]*['"]lib['"]|\bFile\s*\([^)]*['"]lib/"""
)

# Files that always invalidate the entire test suite when changed.
_FULL_FALLBACK_FILES = frozenset({
    "pubspec.yaml",
    "pubspec.lock",
    "pubspec_overrides.yaml",
    "dart_test.yaml",
    "build.yaml",
    "l10n.yaml",
})


@dataclass(frozen=True)
class ImpactResult:
    """Result of test impact analysis for one package."""

    mode: str  # "targeted" | "full"
    affected_tests: tuple[str, ...]
    reason: str
    total_active_tests: int = 0


def _strip_comments(source: str) -> str:
    return _COMMENT_OR_STRING_RE.sub(
        lambda m: m.group("string") if m.group("string") is not None else " ",
        source,
    )


def _extract_public_symbols(cleaned: str) -> tuple[set[str], bool]:
    """Return `(public_symbols, has_implicit_extension)` for stripped Dart source."""
    syms: set[str] = set()
    for m in _PUBLIC_TYPE_DECL_RE.finditer(cleaned):
        name = m.group(1)
        if not name.startswith("_") and name not in _DART_KEYWORDS:
            syms.add(name)
    for m in _PUBLIC_VALUE_DECL_RE.finditer(cleaned):
        name = m.group(1)
        if not name.startswith("_") and name not in _DART_KEYWORDS:
            syms.add(name)
    has_ext = bool(_IMPLICIT_EXTENSION_RE.search(cleaned))
    return syms, has_ext


def _resolve_uri(
    uri: str,
    src_rel: str,
    pkg_name: str,
    known_files: set[str],
) -> str | None:
    uri = uri.strip()
    if not uri or uri.startswith("dart:"):
        return None

    if uri.startswith("package:"):
        prefix = f"package:{pkg_name}/"
        if not uri.startswith(prefix):
            return None
        candidate = posixpath.normpath(f"lib/{uri[len(prefix):]}")
        return candidate if candidate in known_files else None

    if "://" in uri:
        return None

    src_dir = posixpath.dirname(src_rel)
    joined = posixpath.join(src_dir, uri) if src_dir else uri
    candidate = posixpath.normpath(joined)
    return candidate if candidate in known_files else None


@dataclass
class PackageGraph:
    """Parsed Dart dependency graph for a single package."""

    import_rev: dict[str, set[str]]
    export_rev: dict[str, set[str]]
    part_links: dict[str, set[str]]
    public_symbols: dict[str, set[str]]
    has_implicit_extension: dict[str, bool]
    file_tokens: dict[str, set[str]]
    known_files: set[str]
    lib_scan_tests: set[str]


def build_package_graph(pkg_root: pathlib.Path, pkg_name: str) -> PackageGraph:
    """Build direct import, barrel export, part, and symbol tables for a package."""
    dart_files: dict[str, pathlib.Path] = {}
    for top in ("lib", "bin", "test"):
        base = pkg_root / top
        if not base.is_dir():
            continue
        for path in base.rglob("*.dart"):
            if path.is_file():
                rel = str(path.relative_to(pkg_root)).replace("\\", "/")
                dart_files[rel] = path

    known = set(dart_files)
    import_rev: dict[str, set[str]] = {f: set() for f in known}
    export_rev: dict[str, set[str]] = {f: set() for f in known}
    part_links: dict[str, set[str]] = {f: set() for f in known}
    public_symbols: dict[str, set[str]] = {}
    has_implicit_ext: dict[str, bool] = {}
    file_tokens: dict[str, set[str]] = {}
    lib_scan_tests: set[str] = set()
    library_names: dict[str, str] = {}
    named_parts: list[tuple[str, str]] = []

    for rel, full_path in dart_files.items():
        try:
            raw = full_path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue

        if rel.startswith("test/") and rel.endswith("_test.dart"):
            if _LIB_SCAN_NAME_RE.search(rel) or _LIB_SCAN_BODY_RE.search(raw):
                lib_scan_tests.add(rel)

        cleaned = _strip_comments(raw)
        syms, is_ext = _extract_public_symbols(cleaned)
        public_symbols[rel] = syms
        has_implicit_ext[rel] = is_ext
        file_tokens[rel] = set(_IDENT_RE.findall(cleaned))

        for match in _DIRECTIVE_RE.finditer(cleaned):
            kind = " ".join(match.group("kind").split())
            body = match.group("body")

            if kind == "library":
                name_match = _LIB_NAME_RE.match(body)
                if name_match:
                    library_names[name_match.group(1)] = rel
                continue

            uris = [m.group(2) for m in _URI_LITERAL_RE.finditer(body)]
            if kind == "part of" and not uris:
                name_match = _LIB_NAME_RE.match(body)
                if name_match:
                    named_parts.append((rel, name_match.group(1)))
                continue

            for uri in uris:
                target = _resolve_uri(uri, rel, pkg_name, known)
                if target is None or target == rel:
                    continue
                if kind == "export":
                    export_rev.setdefault(target, set()).add(rel)
                elif kind in ("part", "part of"):
                    part_links.setdefault(target, set()).add(rel)
                    part_links.setdefault(rel, set()).add(target)
                else:
                    import_rev.setdefault(target, set()).add(rel)

    for part_rel, lib_name in named_parts:
        owner = library_names.get(lib_name)
        if owner and owner != part_rel:
            part_links.setdefault(owner, set()).add(part_rel)
            part_links.setdefault(part_rel, set()).add(owner)

    # Propagate symbols and implicit-extension flags across part <-> library groups.
    seen_group: set[str] = set()
    for f in known:
        if f in seen_group or not part_links.get(f):
            continue
        group: set[str] = set()
        stack = [f]
        while stack:
            cur = stack.pop()
            if cur in group:
                continue
            group.add(cur)
            stack.extend(part_links.get(cur, ()))
        seen_group.update(group)
        combined_syms: set[str] = set()
        combined_ext = False
        for member in group:
            combined_syms.update(public_symbols.get(member, set()))
            combined_ext = combined_ext or has_implicit_ext.get(member, False)
        for member in group:
            public_symbols[member] = set(combined_syms)
            has_implicit_ext[member] = combined_ext

    return PackageGraph(
        import_rev=import_rev,
        export_rev=export_rev,
        part_links=part_links,
        public_symbols=public_symbols,
        has_implicit_extension=has_implicit_ext,
        file_tokens=file_tokens,
        known_files=known,
        lib_scan_tests=lib_scan_tests,
    )


def compute_impacted_tests(
    pkg_root: pathlib.Path,
    pkg_name: str,
    changed_rel_files: list[str],
    active_test_paths: set[str],
    full_threshold: float = 0.65,
) -> ImpactResult:
    """Determine affected `*_test.dart` files for `changed_rel_files` in one package."""
    total_active = len(active_test_paths)
    if total_active == 0:
        return ImpactResult(
            mode="targeted",
            affected_tests=(),
            reason="no active tests",
            total_active_tests=0,
        )

    lib_changed = False
    skills_changed = False
    seed_files: set[str] = set()

    for rel in changed_rel_files:
        norm = rel.replace("\\", "/")
        top = norm.split("/")[0]
        base_name = posixpath.basename(norm)

        if norm in _FULL_FALLBACK_FILES:
            return ImpactResult(
                mode="full",
                affected_tests=(),
                reason=f"config file changed ({norm})",
                total_active_tests=total_active,
            )

        if base_name == "flutter_test_config.dart":
            return ImpactResult(
                mode="full",
                affected_tests=(),
                reason=f"test config hook changed ({norm})",
                total_active_tests=total_active,
            )

        if top == "skills":
            skills_changed = True
            continue

        if top not in ("lib", "bin", "test"):
            if top in ("assets", "fonts"):
                return ImpactResult(
                    mode="full",
                    affected_tests=(),
                    reason=f"asset changed ({norm})",
                    total_active_tests=total_active,
                )
            continue

        if not norm.endswith(".dart"):
            return ImpactResult(
                mode="full",
                affected_tests=(),
                reason=f"non-dart file under {top}/ changed ({norm})",
                total_active_tests=total_active,
            )

        if not (pkg_root / norm).is_file():
            return ImpactResult(
                mode="full",
                affected_tests=(),
                reason=f"deleted dart file ({norm})",
                total_active_tests=total_active,
            )

        if top in ("lib", "bin"):
            lib_changed = True
        seed_files.add(norm)

    if not seed_files:
        affected: set[str] = set()
        if skills_changed and "test/skill_test.dart" in active_test_paths:
            affected.add("test/skill_test.dart")
        return ImpactResult(
            mode="targeted",
            affected_tests=tuple(sorted(affected)),
            reason="skills/non-code only",
            total_active_tests=total_active,
        )

    graph = build_package_graph(pkg_root, pkg_name)

    visited: set[str] = set()
    queue: deque[str] = deque()
    for seed in seed_files:
        if seed in graph.known_files:
            visited.add(seed)
            queue.append(seed)

    while queue:
        cur = queue.popleft()

        # 1. Direct imports and part/library links always propagate.
        for dep in graph.import_rev.get(cur, ()):
            if dep not in visited:
                visited.add(dep)
                queue.append(dep)
        for peer in graph.part_links.get(cur, ()):
            if peer not in visited:
                visited.add(peer)
                queue.append(peer)

        # 2. Barrel re-exports propagate only to consumers mentioning a public
        # symbol of `cur` (or unconditionally if `cur` declares an extension
        # or exposes no parseable symbols).
        cur_syms = graph.public_symbols.get(cur, set())
        propagate_all = graph.has_implicit_extension.get(cur, False) or not cur_syms
        barrels_seen: set[str] = set()
        barrel_q: deque[str] = deque(graph.export_rev.get(cur, ()))
        while barrel_q:
            barrel = barrel_q.popleft()
            if barrel in barrels_seen:
                continue
            barrels_seen.add(barrel)
            for parent_barrel in graph.export_rev.get(barrel, ()):
                if parent_barrel not in barrels_seen:
                    barrel_q.append(parent_barrel)
            for consumer in graph.import_rev.get(barrel, ()):
                if consumer in visited:
                    continue
                if propagate_all or bool(
                    cur_syms & graph.file_tokens.get(consumer, set())
                ):
                    visited.add(consumer)
                    queue.append(consumer)

    impacted = {f for f in visited if f in active_test_paths}

    if lib_changed:
        # Always run filesystem-scanning invariant tests (hygiene, mirror, size, dartdoc).
        impacted.update(
            t for t in graph.lib_scan_tests if t in active_test_paths
        )

    if skills_changed and "test/skill_test.dart" in active_test_paths:
        impacted.add("test/skill_test.dart")

    # Safety net: if lib/bin changed and zero tests were reached, run full suite.
    if lib_changed and not impacted:
        return ImpactResult(
            mode="full",
            affected_tests=(),
            reason="lib change reached 0 tests (conservative fallback)",
            total_active_tests=total_active,
        )

    ratio = len(impacted) / total_active
    if ratio >= full_threshold and total_active > 6:
        return ImpactResult(
            mode="full",
            affected_tests=(),
            reason=(
                f"high blast radius ({len(impacted)}/{total_active} = "
                f"{ratio * 100:.0f}% >= {full_threshold * 100:.0f}%)"
            ),
            total_active_tests=total_active,
        )

    return ImpactResult(
        mode="targeted",
        affected_tests=tuple(sorted(impacted)),
        reason=f"tia selected {len(impacted)}/{total_active} test file(s)",
        total_active_tests=total_active,
    )
