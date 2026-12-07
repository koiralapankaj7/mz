#!/usr/bin/env python3
"""Merge multiple LCOV tracefiles deterministically in pure Python.

Replaces external `apt-get install lcov` + `lcov -a ...` with a zero-dependency,
cross-platform LCOV merger that sums line (`DA`), function (`FNDA`), and branch
(`BRDA`) hit counts per normalized source file (`SF`) and recomputes `LF`/`LH`,
`FNF`/`FNH`, and `BRF`/`BRH` totals.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass, field
import pathlib
import sys


@dataclass
class SourceRecord:
    """Coverage data accumulated for a single source file."""

    functions: dict[str, int] = field(default_factory=dict)
    fn_hits: dict[str, int] = field(default_factory=dict)
    lines: dict[int, int] = field(default_factory=dict)
    line_checksums: dict[int, str] = field(default_factory=dict)
    branches: dict[tuple[int, str, str], int | None] = field(
        default_factory=dict
    )


def _normalize_sf(raw_path: str) -> str:
    normalized = raw_path.replace("\\", "/").strip()
    while normalized.startswith("./"):
        normalized = normalized[2:]
    return normalized


def parse_lcov_text(
    text: str, records: dict[str, SourceRecord], test_names: list[str]
) -> None:
    """Parse LCOV text and accumulate into `records` in-place."""
    current_sf: str | None = None
    current_rec: SourceRecord | None = None

    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line:
            continue

        if line.startswith("TN:"):
            tn = line[3:]
            if tn and tn not in test_names:
                test_names.append(tn)
            continue

        if line.startswith("SF:"):
            current_sf = _normalize_sf(line[3:])
            current_rec = records.setdefault(current_sf, SourceRecord())
            continue

        if line == "end_of_record":
            current_sf = None
            current_rec = None
            continue

        if current_rec is None:
            continue

        if line.startswith("FN:"):
            body = line[3:]
            line_no_str, _, fn_name = body.partition(",")
            if fn_name:
                try:
                    line_no = int(line_no_str)
                except ValueError:
                    continue
                if fn_name not in current_rec.functions:
                    current_rec.functions[fn_name] = line_no
                    current_rec.fn_hits.setdefault(fn_name, 0)

        elif line.startswith("FNDA:"):
            body = line[5:]
            hits_str, _, fn_name = body.partition(",")
            if fn_name:
                try:
                    hits = int(hits_str)
                except ValueError:
                    continue
                current_rec.fn_hits[fn_name] = (
                    current_rec.fn_hits.get(fn_name, 0) + hits
                )

        elif line.startswith("DA:"):
            parts = line[3:].split(",")
            if len(parts) >= 2:
                try:
                    line_no = int(parts[0])
                    hits = int(parts[1])
                except ValueError:
                    continue
                current_rec.lines[line_no] = (
                    current_rec.lines.get(line_no, 0) + hits
                )
                if len(parts) >= 3 and parts[2]:
                    current_rec.line_checksums.setdefault(line_no, parts[2])

        elif line.startswith("BRDA:"):
            parts = line[5:].split(",")
            if len(parts) >= 4:
                try:
                    line_no = int(parts[0])
                except ValueError:
                    continue
                block = parts[1]
                branch = parts[2]
                taken_str = parts[3]
                key = (line_no, block, branch)
                if taken_str == "-":
                    current_rec.branches.setdefault(key, None)
                else:
                    try:
                        taken = int(taken_str)
                    except ValueError:
                        continue
                    prev = current_rec.branches.get(key)
                    current_rec.branches[key] = (
                        taken if prev is None else prev + taken
                    )


def format_lcov(
    records: dict[str, SourceRecord], test_names: list[str]
) -> str:
    """Serialize merged LCOV records deterministically."""
    out: list[str] = []
    if test_names:
        out.append(f"TN:{test_names[0]}")

    for sf in sorted(records):
        rec = records[sf]
        out.append(f"SF:{sf}")

        for fn_name in sorted(
            rec.functions, key=lambda n: (rec.functions[n], n)
        ):
            out.append(f"FN:{rec.functions[fn_name]},{fn_name}")
        for fn_name in sorted(
            rec.fn_hits, key=lambda n: (rec.functions.get(n, 0), n)
        ):
            out.append(f"FNDA:{rec.fn_hits[fn_name]},{fn_name}")
        if rec.functions or rec.fn_hits:
            fn_names = set(rec.functions) | set(rec.fn_hits)
            fn_hit = sum(1 for n in fn_names if rec.fn_hits.get(n, 0) > 0)
            out.append(f"FNF:{len(fn_names)}")
            out.append(f"FNH:{fn_hit}")

        for line_no, block, branch in sorted(
            rec.branches,
            key=lambda k: (
                k[0],
                int(k[1]) if k[1].isdigit() else 0,
                k[1],
                int(k[2]) if k[2].isdigit() else 0,
                k[2],
            ),
        ):
            val = rec.branches[(line_no, block, branch)]
            val_str = "-" if val is None else str(val)
            out.append(f"BRDA:{line_no},{block},{branch},{val_str}")
        if rec.branches:
            br_hit = sum(
                1 for v in rec.branches.values() if v is not None and v > 0
            )
            out.append(f"BRF:{len(rec.branches)}")
            out.append(f"BRH:{br_hit}")

        for line_no in sorted(rec.lines):
            hits = rec.lines[line_no]
            checksum = rec.line_checksums.get(line_no)
            if checksum:
                out.append(f"DA:{line_no},{hits},{checksum}")
            else:
                out.append(f"DA:{line_no},{hits}")

        out.append(f"LF:{len(rec.lines)}")
        out.append(f"LH:{sum(1 for h in rec.lines.values() if h > 0)}")
        out.append("end_of_record")

    return ("\n".join(out) + "\n") if out else ""


def merge_files(inputs: list[pathlib.Path], output: pathlib.Path) -> int:
    """Merge LCOV files from `inputs` and write `output`. Returns record count."""
    records: dict[str, SourceRecord] = {}
    test_names: list[str] = []

    expanded: list[pathlib.Path] = []
    for path in inputs:
        if path.is_dir():
            expanded.extend(sorted(path.rglob("*.info")))
        elif path.is_file():
            expanded.append(path)

    for path in expanded:
        text = path.read_text(encoding="utf-8", errors="replace")
        if text.strip():
            parse_lcov_text(text, records, test_names)

    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(format_lcov(records, test_names), encoding="utf-8")
    return len(records)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Merge multiple LCOV info files into one tracefile."
    )
    parser.add_argument(
        "--out",
        required=True,
        type=pathlib.Path,
        help="Destination merged lcov.info path.",
    )
    parser.add_argument(
        "--allow-empty",
        action="store_true",
        help="Exit 0 even when no LCOV records were found.",
    )
    parser.add_argument(
        "inputs",
        nargs="+",
        type=pathlib.Path,
        help="Input .info files or directories to search recursively.",
    )
    args = parser.parse_args(argv)

    count = merge_files(args.inputs, args.out)
    print(f"Merged {count} source file records into {args.out}")
    if count == 0 and not args.allow_empty:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
