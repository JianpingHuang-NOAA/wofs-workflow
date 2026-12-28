#!/usr/bin/env python3
"""Synthetic tests for the unified WoFS POST submission controller."""

import os
import shutil
import subprocess
import tempfile
import unittest

from pathlib import Path

HOME = Path(__file__).resolve().parents[1]
CYCLE = "202611021700"


class TestUnifiedPostSubmission(unittest.TestCase):

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(
            prefix="wofs_post_submission_test."
        )
        self.addCleanup(self.tmp.cleanup)

        self.base = Path(self.tmp.name)
        self.home = self.base / "workflow"
        self.tests = self.home / "tests"
        self.bin = self.base / "bin"
        self.work = self.base / "work"
        self.fcst = self.base / "fcst"
        self.com = self.base / "com"
        self.geo = self.base / "geo_em.d01.nc"
        self.trace = self.base / "submission_trace.txt"

        for directory in (
            self.tests,
            self.bin,
            self.work,
            self.fcst / CYCLE,
            self.com,
        ):
            directory.mkdir(parents=True)

        self.geo.write_text("synthetic geogrid")

        self.forecast_receipt = (
            self.fcst / CYCLE / "forecast_complete.json"
        )

        self.forecast_receipt.write_text(
            '{"status":"PASS"}'
        )

        self.controller = self.tests / "submit_post.sh"

        shutil.copy2(
            HOME / "tests/submit_post.sh",
            self.controller,
        )

        for stage, job in (
            ("summary", 1001),
            ("swath", 1002),
            ("web", 1003),
            ("plotting", 1004),
        ):
            self.make_executable(
                self.tests / f"submit_post_{stage}.sh",
                f"""#!/bin/bash
set -euo pipefail

printf '%s|%s|%s\\n' \\
    '{stage.upper()}' \\
    "${{POST_DEPENDENCY_JOB:-none}}" \\
    "$1" >> "$MOCK_TRACE"

if [[ "${{MOCK_FAIL_STAGE:-}}" == "{stage}" ]]; then
    exit 1
fi

echo "{stage.upper()}_JOB={job}"
""",
            )

        self.make_executable(
            self.bin / "sbatch",
            """#!/bin/bash
set -euo pipefail

printf 'SBATCH|%s\\n' "$*" >> "$MOCK_TRACE"

echo "1005;mockcluster"
""",
        )

        self.env = dict(
            os.environ,
            PATH=f"{self.bin}:{os.environ['PATH']}",
            HOMEwofs=str(self.home),
            POST_WORK=str(self.work),
            FCST_COM_DIR=str(self.fcst),
            POST_COM_DIR=str(self.com),
            PLOT_GEO=str(self.geo),
            SENDCOM="YES",
            KEEPDATA="NO",
            MOCK_TRACE=str(self.trace),
            MOCK_FAIL_STAGE="",
        )

        for key in (
            "POST_DEPENDENCY_JOB",
            "POST_SWATH_PUBLISH",
        ):
            self.env.pop(key, None)

    @staticmethod
    def make_executable(path, content):
        path.write_text(content)
        path.chmod(0o755)

    def submit(self, cycle=CYCLE, **overrides):
        return subprocess.run(
            ["bash", str(self.controller), cycle],
            env=dict(self.env, **overrides),
            capture_output=True,
            text=True,
        )

    def run_root(self):
        pointer = self.work / f"latest_post_{CYCLE}.txt"
        return Path(pointer.read_text().strip())

    def test_01_complete_dependency_chain(self):
        result = self.submit()

        self.assertEqual(
            result.returncode, 0,
            result.stdout + result.stderr,
        )

        trace = self.trace.read_text().splitlines()

        self.assertEqual(len(trace), 5)

        self.assertEqual(trace[:4], [
            f"SUMMARY|none|{CYCLE}",
            f"SWATH|1001|{CYCLE}",
            f"WEB|1002|{CYCLE}",
            f"PLOTTING|1002|{CYCLE}",
        ])

        self.assertIn(
            "--dependency=afterok:1003:1004",
            trace[4],
        )

        self.assertIn(
            "--kill-on-invalid-dep=yes",
            trace[4],
        )

        self.assertIn("FINAL_JOB=1005", result.stdout)

        self.assertIn(
            f"POST_UNIFIED_SUBMISSION_PASS {CYCLE}",
            result.stdout,
        )

    def test_02_job_inventory(self):
        result = self.submit()
        self.assertEqual(result.returncode, 0)

        root = self.run_root()

        self.assertEqual(
            (root / "jobs.tsv").read_text().splitlines(),
            [
                "STAGE\tJOB_ID",
                "SUMMARY\t1001",
                "SWATH\t1002",
                "WEB\t1003",
                "PLOTTING\t1004",
                "FINAL\t1005",
            ],
        )

        for stage, job in (
            ("summary", 1001),
            ("swath", 1002),
            ("web", 1003),
            ("plotting", 1004),
            ("final", 1005),
        ):
            self.assertEqual(
                (root / f"{stage}.id").read_text().strip(),
                str(job),
            )

        self.assertEqual(
            (root / "status.txt").read_text().strip(),
            "SUBMITTED",
        )

    def test_03_duplicate_submission_rejected(self):
        self.assertEqual(self.submit().returncode, 0)

        before = self.trace.read_text()

        result = self.submit()

        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.trace.read_text(), before)

    def test_04_missing_forecast_receipt(self):
        self.forecast_receipt.unlink()

        result = self.submit()

        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.trace.exists())

    def test_05_missing_geogrid(self):
        self.geo.unlink()

        result = self.submit()

        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.trace.exists())

    def test_06_existing_destination(self):
        destination = (
            self.com / "20261102/summary_files/1700"
        )
        destination.mkdir(parents=True)

        result = self.submit()

        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.trace.exists())

    def test_07_sendcom_no_rejected(self):
        result = self.submit(SENDCOM="NO")

        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.trace.exists())

    def test_08_invalid_cycle_rejected(self):
        result = self.submit(cycle="202611021715")

        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.trace.exists())

    def test_09_swath_submission_failure(self):
        result = self.submit(MOCK_FAIL_STAGE="swath")

        self.assertNotEqual(result.returncode, 0)

        trace = self.trace.read_text().splitlines()

        self.assertEqual(trace, [
            f"SUMMARY|none|{CYCLE}",
            f"SWATH|1001|{CYCLE}",
        ])

        self.assertEqual(
            (self.run_root() / "status.txt")
            .read_text().strip(),
            "SUBMISSION_FAILED",
        )

    def test_10_plotting_submission_failure(self):
        result = self.submit(MOCK_FAIL_STAGE="plotting")

        self.assertNotEqual(result.returncode, 0)

        trace = self.trace.read_text().splitlines()

        self.assertEqual(len(trace), 4)

        self.assertFalse(
            any(line.startswith("SBATCH|") for line in trace)
        )

        self.assertFalse(
            (self.run_root() / "final.id").exists()
        )

        self.assertEqual(
            (self.run_root() / "status.txt")
            .read_text().strip(),
            "SUBMISSION_FAILED",
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
