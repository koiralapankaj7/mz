#!/usr/bin/env python3
"""Unit tests for tool/ci scripts (discover, plan, run_shard, merge_lcov)."""

from __future__ import annotations

import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from discover import CiConfig, classify_test_file, discover_packages  # noqa: E402
from impact import compute_impacted_tests  # noqa: E402
from merge_lcov import merge_files  # noqa: E402
from plan import (  # noqa: E402
    WorkItem,
    allocate_runners,
    detect_package_scopes,
    pack_shards,
    plan_ci,
)
from run_shard import generate_bundle_file  # noqa: E402


class MergeLcovTests(unittest.TestCase):
    def test_merges_line_function_and_branch_counts(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            a = root / "a.info"
            b = root / "b.info"
            out = root / "merged.info"

            a.write_text(
                "TN:shard0\n"
                "SF:./lib/src/foo.dart\n"
                "FN:10,add\n"
                "FNDA:2,add\n"
                "FNF:1\n"
                "FNH:1\n"
                "BRDA:12,0,0,1\n"
                "BRDA:12,0,1,-\n"
                "DA:10,2\n"
                "DA:11,0\n"
                "LF:2\n"
                "LH:1\n"
                "end_of_record\n",
                encoding="utf-8",
            )
            b.write_text(
                "SF:lib\\src\\foo.dart\n"
                "FN:10,add\n"
                "FNDA:3,add\n"
                "BRDA:12,0,0,2\n"
                "BRDA:12,0,1,4\n"
                "DA:10,1\n"
                "DA:11,5\n"
                "end_of_record\n",
                encoding="utf-8",
            )

            count = merge_files([a, b], out)
            self.assertEqual(count, 1)
            merged = out.read_text(encoding="utf-8")
            self.assertIn("SF:lib/src/foo.dart\n", merged)
            self.assertIn("FNDA:5,add\n", merged)
            self.assertIn("DA:10,3\n", merged)
            self.assertIn("DA:11,5\n", merged)
            self.assertIn("BRDA:12,0,0,3\n", merged)
            self.assertIn("BRDA:12,0,1,4\n", merged)
            self.assertIn("BRF:2\nBRH:2\n", merged)
            self.assertIn("LF:2\nLH:2\n", merged)


class DiscoverAndPlanTests(unittest.TestCase):
    def test_discovers_monorepo_and_single_package_repos(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            single = pathlib.Path(tmp) / "single_pkg"
            (single / "lib").mkdir(parents=True)
            (single / "test").mkdir()
            (single / "pubspec.yaml").write_text(
                "name: my_app\ndependencies:\n  flutter:\n    sdk: flutter\n",
                encoding="utf-8",
            )
            pkgs = discover_packages(single)
            self.assertEqual(len(pkgs), 1)
            self.assertEqual(pkgs[0].name, "my_app")
            self.assertEqual(pkgs[0].rel_path, ".")
            self.assertTrue(pkgs[0].is_flutter)

    def test_classifies_exclusions_and_standalone_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pkg = pathlib.Path(tmp)
            (pkg / "test" / "sub").mkdir(parents=True)
            (pkg / "test" / "flutter_test_config.dart").write_text(
                "Future<void> testExecutable(Function m) async => m();\n",
                encoding="utf-8",
            )
            (pkg / "test" / "web_test.dart").write_text(
                "@TestOn('browser')\nlibrary;\nvoid main() {}\n",
                encoding="utf-8",
            )
            (pkg / "test" / "golden_test.dart").write_text(
                "@Tags(['golden'])\nlibrary;\nvoid main() {}\n",
                encoding="utf-8",
            )
            (pkg / "test" / "leak_test.dart").write_text(
                "void main() { expectAllFreed(); }\n",
                encoding="utf-8",
            )
            (pkg / "test" / "sub" / "normal_test.dart").write_text(
                "import 'package:flutter_test/flutter_test.dart';\n"
                "void main() { test('ok', () {}); }\n",
                encoding="utf-8",
            )

            web = classify_test_file(
                pkg, "test/web_test.dart", True, {"golden", "perf"}
            )
            self.assertIsNotNone(web.excluded_reason)

            golden = classify_test_file(
                pkg, "test/golden_test.dart", True, {"golden", "perf"}
            )
            self.assertIsNotNone(golden.excluded_reason)

            leak = classify_test_file(
                pkg, "test/leak_test.dart", True, {"golden", "perf"}
            )
            self.assertTrue(leak.standalone)

            normal = classify_test_file(
                pkg, "test/sub/normal_test.dart", True, {"golden", "perf"}
            )
            self.assertFalse(normal.standalone)
            self.assertEqual(normal.config_file, "test/flutter_test_config.dart")

    def test_detect_scopes_handles_targeted_full_and_ci_triggers(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = pathlib.Path(tmp)
            for name in ("pkg_a", "pkg_b"):
                p = repo / "packages" / name
                (p / "lib").mkdir(parents=True)
                (p / "test").mkdir()
                (p / "pubspec.yaml").write_text(
                    f"name: {name}\n", encoding="utf-8"
                )
                (p / "test" / "a_test.dart").write_text(
                    "void main() {}\n", encoding="utf-8"
                )

            pkgs = discover_packages(repo)
            an, ts = detect_package_scopes(
                repo, pkgs, ["packages/pkg_a/test/a_test.dart"], run_all=False
            )
            self.assertEqual([p.name for p in an], ["pkg_a"])
            self.assertEqual(len(ts), 1)
            self.assertEqual(ts[0][1], "targeted")
            self.assertEqual(ts[0][2], ["test/a_test.dart"])

            an2, ts2 = detect_package_scopes(
                repo, pkgs, ["tool/ci/plan.py"], run_all=False
            )
            self.assertEqual({p.name for p in an2}, {"pkg_a", "pkg_b"})
            self.assertTrue(all(m == "full" for _, m, _ in ts2))

    def test_pack_shards_balances_slices_and_bundles(self) -> None:
        items = [
            WorkItem(kind="slice", weight=32, files=["a.dart"], total_shards=2, shard_index=0),
            WorkItem(kind="slice", weight=32, files=["a.dart"], total_shards=2, shard_index=1),
            WorkItem(kind="slice", weight=30, files=["b.dart"], total_shards=2, shard_index=0),
            WorkItem(kind="slice", weight=30, files=["b.dart"], total_shards=2, shard_index=1),
            WorkItem(kind="bundle", weight=20, files=["c.dart"]),
            WorkItem(kind="bundle", weight=20, files=["d.dart"]),
        ]
        shards = pack_shards(items, 4)
        self.assertEqual(len(shards), 4)
        slice_counts = [
            sum(1 for w in sh if w.kind == "slice") for sh in shards
        ]
        self.assertEqual(slice_counts, [1, 1, 1, 1])

    def test_generate_bundle_file_wraps_flutter_test_config(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pkg = pathlib.Path(tmp)
            bundle_dir = pkg / ".dart_tool" / "ci_bundles"
            bundle_dir.mkdir(parents=True)
            rel = generate_bundle_file(
                pkg_root=pkg,
                bundle_dir=bundle_dir,
                bundle_idx=0,
                files=["test/a_test.dart", "test/b_test.dart"],
                config_file="test/flutter_test_config.dart",
                is_flutter=True,
            )
            self.assertEqual(rel, ".dart_tool/ci_bundles/bundle_0_test.dart")
            src = (pkg / rel).read_text(encoding="utf-8")
            self.assertIn("import '../../test/flutter_test_config.dart' as _ci_cfg;", src)
            self.assertIn("_ci_cfg.testExecutable", src)
            self.assertIn("group('test/a_test.dart', _t0.main);", src)
            self.assertIn("group('test/b_test.dart', _t1.main);", src)

    def test_repo_plan_covers_all_mz_packages(self) -> None:
        repo_root = pathlib.Path(__file__).resolve().parents[2]
        cfg = CiConfig.load(repo_root / ".github/ci-test-config.json")
        plan = plan_ci(
            repo_root=repo_root,
            base=None,
            head="HEAD",
            exclude_tags={"golden", "perf"},
            ci_config=cfg,
            run_all=True,
        )
        self.assertTrue(plan["has_analyze"])
        self.assertTrue(plan["has_tests"])
        self.assertTrue(plan["has_coverage"])
        self.assertLessEqual(len(plan["test_shards"]), cfg.max_total_runners)
        alloc = allocate_runners([], cfg)
        self.assertEqual(alloc, {})
        names = {s["name"] for s in plan["test_shards"]}
        self.assertEqual(names, {"mz_collection", "mz_slivers", "mz_table"})

    def test_global_trigger_packages_filter_global_runs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = pathlib.Path(tmp)
            for name in ("pkg_a", "pkg_b", "pkg_opt"):
                p = repo / "packages" / name
                (p / "lib").mkdir(parents=True)
                (p / "test").mkdir()
                (p / "pubspec.yaml").write_text(
                    f"name: {name}\n", encoding="utf-8"
                )
                (p / "test" / "a_test.dart").write_text(
                    "void main() {}\n", encoding="utf-8"
                )

            pkgs = discover_packages(repo)
            an, ts = detect_package_scopes(
                repo,
                pkgs,
                ["tool/ci/plan.py"],
                run_all=False,
                global_trigger_packages=["pkg_a", "pkg_b"],
            )
            self.assertEqual({p.name for p in an}, {"pkg_a", "pkg_b"})
            self.assertEqual({p.name for p, _, _ in ts}, {"pkg_a", "pkg_b"})

            # Direct changes to an excluded global package still run it.
            an_opt, ts_opt = detect_package_scopes(
                repo,
                pkgs,
                ["packages/pkg_opt/test/a_test.dart"],
                run_all=False,
                global_trigger_packages=["pkg_a", "pkg_b"],
            )
            self.assertEqual([p.name for p in an_opt], ["pkg_opt"])
            self.assertEqual([p.name for p, _, _ in ts_opt], ["pkg_opt"])

    def test_pack_shards_accounts_for_sequential_slice_plus_direct_wall(self) -> None:
        items = [
            WorkItem(kind="slice", weight=32, files=["s.dart"], total_shards=2, shard_index=0),
            WorkItem(kind="slice", weight=20, files=["s.dart"], total_shards=2, shard_index=1),
            WorkItem(kind="file", weight=33, files=["heavy_standalone.dart"]),
            WorkItem(kind="bundle", weight=18, files=["b1.dart"]),
        ]
        shards = pack_shards(items, 2)
        self.assertEqual(len(shards), 2)
        # 33s standalone should pair with the lighter 20s slice (20+33=53 < 32+33=65),
        # and the 18s bundle goes with the 32s slice (32+18=50 < 20+max(33,51/3)=53).
        by_files = [{w.files[0] for w in sh} for sh in shards]
        flat = [set(s) for s in by_files]
        self.assertTrue(
            {"s.dart", "heavy_standalone.dart"} in flat
            and {"s.dart", "b1.dart"} in flat,
            f"Unexpected shard grouping: {flat}",
        )


class ImpactAnalysisTests(unittest.TestCase):
    def _create_sample_pkg(self, root: pathlib.Path) -> pathlib.Path:
        pkg = root / "packages" / "demo_pkg"
        (pkg / "lib" / "src").mkdir(parents=True)
        (pkg / "test" / "support").mkdir(parents=True)
        (pkg / "pubspec.yaml").write_text("name: demo_pkg\n", encoding="utf-8")

        (pkg / "lib" / "demo_pkg.dart").write_text(
            "export 'src/alpha.dart';\n"
            "export 'src/beta.dart';\n"
            "export 'src/ext.dart';\n"
            "export 'src/part_host.dart';\n",
            encoding="utf-8",
        )
        (pkg / "lib" / "src" / "alpha.dart").write_text(
            "class AlphaWidget {}\n", encoding="utf-8"
        )
        (pkg / "lib" / "src" / "beta.dart").write_text(
            "class BetaWidget {}\n", encoding="utf-8"
        )
        (pkg / "lib" / "src" / "ext.dart").write_text(
            "extension StringHelpers on String { int get len => length; }\n",
            encoding="utf-8",
        )
        (pkg / "lib" / "src" / "part_host.dart").write_text(
            "part 'part_leaf.dart';\nclass HostModel {}\n", encoding="utf-8"
        )
        (pkg / "lib" / "src" / "part_leaf.dart").write_text(
            "part of 'part_host.dart';\nclass LeafPartSymbol {}\n",
            encoding="utf-8",
        )
        (pkg / "test" / "support" / "alpha_helper.dart").write_text(
            "import 'package:demo_pkg/demo_pkg.dart';\n"
            "AlphaWidget makeAlpha() => AlphaWidget();\n",
            encoding="utf-8",
        )
        (pkg / "test" / "alpha_test.dart").write_text(
            "import 'support/alpha_helper.dart';\n"
            "void main() { makeAlpha(); }\n",
            encoding="utf-8",
        )
        (pkg / "test" / "beta_test.dart").write_text(
            "import 'package:demo_pkg/demo_pkg.dart';\n"
            "void main() { BetaWidget(); }\n",
            encoding="utf-8",
        )
        (pkg / "test" / "part_test.dart").write_text(
            "import 'package:demo_pkg/demo_pkg.dart';\n"
            "void main() { LeafPartSymbol(); }\n",
            encoding="utf-8",
        )
        (pkg / "test" / "lib_hygiene_test.dart").write_text(
            "import 'dart:io';\n"
            "void main() { Directory('lib'); }\n",
            encoding="utf-8",
        )
        for i in range(6):
            (pkg / "test" / f"unrelated_{i}_test.dart").write_text(
                "import 'package:demo_pkg/demo_pkg.dart';\n"
                "void main() {}\n",
                encoding="utf-8",
            )
        return pkg

    def test_barrel_pruning_parts_extensions_and_fallbacks(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = pathlib.Path(tmp)
            pkg = self._create_sample_pkg(repo)
            active = {
                str(p.relative_to(pkg)).replace("\\", "/")
                for p in (pkg / "test").rglob("*_test.dart")
            }

            # 1. Editing alpha.dart hits alpha_test (via alpha_helper -> barrel) + lib_hygiene_test,
            #    NOT beta_test or unrelated_*_test!
            res_alpha = compute_impacted_tests(
                pkg, "demo_pkg", ["lib/src/alpha.dart"], active
            )
            self.assertEqual(res_alpha.mode, "targeted")
            self.assertEqual(
                set(res_alpha.affected_tests),
                {"test/alpha_test.dart", "test/lib_hygiene_test.dart"},
            )

            # 2. Editing a `part` file propagates through owning library + barrel.
            res_part = compute_impacted_tests(
                pkg, "demo_pkg", ["lib/src/part_leaf.dart"], active
            )
            self.assertEqual(res_part.mode, "targeted")
            self.assertEqual(
                set(res_part.affected_tests),
                {"test/part_test.dart", "test/lib_hygiene_test.dart"},
            )

            # 3. Editing an implicit extension file conservatively reaches barrel consumers -> full.
            res_ext = compute_impacted_tests(
                pkg, "demo_pkg", ["lib/src/ext.dart"], active
            )
            self.assertEqual(res_ext.mode, "full")

            # 4. Editing a test helper hits only tests importing that helper (no lib_hygiene).
            res_helper = compute_impacted_tests(
                pkg, "demo_pkg", ["test/support/alpha_helper.dart"], active
            )
            self.assertEqual(res_helper.mode, "targeted")
            self.assertEqual(
                set(res_helper.affected_tests), {"test/alpha_test.dart"}
            )

            # 5. Config / deleted files force full fallback.
            res_cfg = compute_impacted_tests(
                pkg, "demo_pkg", ["pubspec.yaml"], active
            )
            self.assertEqual(res_cfg.mode, "full")
            res_del = compute_impacted_tests(
                pkg, "demo_pkg", ["lib/src/removed.dart"], active
            )
            self.assertEqual(res_del.mode, "full")

    def test_plan_ci_bundles_large_targeted_tia_and_supports_skip_tests(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = pathlib.Path(tmp)
            pkg = self._create_sample_pkg(repo)
            # Create 6 test files importing alpha_helper so targeted bundling activates (>4 files).
            for i in range(6):
                (pkg / "test" / f"alpha_extra_{i}_test.dart").write_text(
                    "import 'support/alpha_helper.dart';\n"
                    "void main() { makeAlpha(); }\n",
                    encoding="utf-8",
                )
            pkgs = discover_packages(repo)
            an, ts = detect_package_scopes(
                repo,
                pkgs,
                ["packages/demo_pkg/test/support/alpha_helper.dart"],
                run_all=False,
                enable_tia=True,
                tia_threshold=0.95,
            )
            self.assertEqual([p.name for p in an], ["demo_pkg"])
            self.assertEqual(len(ts), 1)
            self.assertEqual(ts[0][1], "targeted")
            self.assertEqual(len(ts[0][2]), 7)

            # Verify skip_tests suppresses test_shards and coverage while keeping analyze.
            skipped = plan_ci(
                repo_root=repo,
                base=None,
                head="HEAD",
                exclude_tags={"golden", "perf"},
                ci_config=CiConfig(),
                run_all=True,
                skip_tests=True,
            )
            self.assertTrue(skipped["has_analyze"])
            self.assertFalse(skipped["has_tests"])
            self.assertFalse(skipped["has_coverage"])


if __name__ == "__main__":
    unittest.main()
