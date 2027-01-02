#!/usr/bin/env python3
"""Regression tests for explicit WoFS DA observation preparation."""

import importlib.util
import os
import subprocess
import sys
import tempfile
import unittest

from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "ush/prepare_da_observations.py"
TEMPLATE = ROOT / "parm/gsi_enkf/wofs_gsiparm.anl"

sys.dont_write_bytecode = True

spec = importlib.util.spec_from_file_location(
    "prepare_da_observations", SCRIPT
)

da = importlib.util.module_from_spec(spec)
spec.loader.exec_module(da)


class TestDAObservations(unittest.TestCase):

    def setUp(self):

        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)

        self.root = Path(self.tmp.name)

        self.cycle = "202611021515"
        self.hhmm = self.cycle[-4:]

        self.radar = self.root / "radar"
        self.satellite = self.root / "satellite"
        self.conventional = self.root / "conventional"

        self.selection_file = self.root / "selection.txt"
        self.geoinfo = self.root / "geoinfo.csv"
        self.output = self.root / "OBS_INPUT"

        self.env = os.environ.copy()

        self.env.update({
            "DA_CONVENTIONAL_INPUT_DIR":
                str(self.conventional),
            "DA_OKMESO_GEOINFO":
                str(self.geoinfo),
            "GSI_ABI_INPUT_CONFIRMED": "YES",
        })

        self.sources = {
            "dbzobs.nc":
                self.radar / self.cycle /
                f"{self.hhmm}-dbzobs.nc",

            "vrobs.nc":
                self.radar / self.cycle /
                f"{self.hhmm}-vrobs.nc",

            "cwpobs.nc":
                self.satellite / self.cycle /
                f"{self.hhmm}-cwpobs.nc",

            "goes.nc":
                self.satellite / self.cycle /
                f"{self.hhmm}-goes.nc",

            "okmeso.mdf":
                self.conventional / self.cycle /
                "okmeso.mdf",

            "prepbufr":
                self.conventional / self.cycle /
                "prepbufr",

            "geoinfo.csv": self.geoinfo,
        }

        for name, path in self.sources.items():

            path.parent.mkdir(
                parents=True, exist_ok=True
            )

            path.write_bytes(
                f"Synthetic test data: {name}\n".encode()
            )

        self.select("dbz")


    def select(self, types, cycle=None):

        cycle = cycle or self.cycle

        self.selection_file.write_text(
            f"{cycle} {types}\n"
        )


    def run_prepare(self, success=True, message=None,
                    publish=True):

        cmd = [
            sys.executable,
            str(SCRIPT),
            str(self.selection_file),
            self.cycle,
            str(self.radar),
            str(self.satellite),
            str(TEMPLATE),
        ]

        if publish:
            cmd.append(str(self.output))

        result = subprocess.run(
            cmd,
            env=self.env,
            capture_output=True,
            text=True,
        )

        log = result.stdout + result.stderr

        if success:
            self.assertEqual(
                result.returncode, 0, log
            )
        else:
            self.assertNotEqual(
                result.returncode, 0, log
            )

        if message:
            self.assertIn(message, log)

        return log


    def test_01_dbz_only(self):

        self.select("dbz")
        self.run_prepare()

        self.assertEqual(
            (self.output / "selected.txt").read_text(),
            "dbzobs.nc\n"
        )


    def test_02_all_observation_types(self):

        self.select(
            "dbz vr cwp abi okmeso prepbufr"
        )

        self.run_prepare()

        selected = set(
            (self.output / "selected.txt")
            .read_text().splitlines()
        )

        self.assertEqual(
            selected, set(self.sources)
        )


    def test_03_missing_dbz_selection(self):

        self.select("vr cwp")

        self.run_prepare(
            success=False,
            message="DBZ is required"
        )


    def test_04_unknown_observation_type(self):

        self.select("dbz unknown")

        self.run_prepare(
            success=False,
            message="Invalid or duplicate selection"
        )


    def test_05_duplicate_observation_type(self):

        self.select("dbz dbz")

        self.run_prepare(
            success=False,
            message="Invalid or duplicate selection"
        )


    def test_06_duplicate_cycle(self):

        self.selection_file.write_text(
            f"{self.cycle} dbz\n"
            f"{self.cycle} dbz vr\n"
        )

        self.run_prepare(
            success=False,
            message="Invalid or duplicate selection"
        )


    def test_07_missing_cycle(self):

        self.select(
            "dbz", cycle="202611021500"
        )

        self.run_prepare(
            success=False,
            message="No observation selection"
        )


    def test_08_invalid_cycle(self):

        self.select(
            "dbz", cycle="202613021515"
        )

        self.run_prepare(success=False)


    def test_09_prepbufr_valid_time(self):

        self.select("dbz prepbufr")

        self.run_prepare()

        self.assertTrue(
            (self.output / "prepbufr").is_file()
        )


    def test_10_prepbufr_invalid_time(self):

        self.select(
            "dbz prepbufr",
            cycle="202611021530"
        )

        self.run_prepare(
            success=False,
            message="PREPBUFR requires HH:15"
        )


    def test_11_missing_selected_input(self):

        self.select("dbz vr")

        self.sources["vrobs.nc"].unlink()

        self.run_prepare(
            success=False,
            message="Missing selected observation"
        )

        self.assertFalse(self.output.exists())


    def test_12_empty_selected_input(self):

        self.sources["dbzobs.nc"].write_bytes(b"")

        self.run_prepare(
            success=False,
            message="Missing selected observation"
        )


    def test_13_abi_requires_confirmation(self):

        self.select("dbz abi")

        self.env["GSI_ABI_INPUT_CONFIRMED"] = "NO"

        self.run_prepare(
            success=False,
            message="ABI requires"
        )


    def test_14_abi_g16_namelist(self):

        self.select("dbz abi")

        self.run_prepare()

        namelist = (
            self.output / "gsiparm.anl"
        ).read_text()

        rows = [
            line.split()
            for line in namelist.splitlines()
            if line.strip().startswith("goes.nc")
        ]

        self.assertTrue(rows)

        for row in rows:
            self.assertEqual(row[2], "g16")
            self.assertEqual(row[3], "abi_g16")

        self.assertFalse(
            (self.output / "abig19.nc").exists()
        )


    def test_15_okmeso_metadata(self):

        self.select("dbz okmeso")

        self.run_prepare()

        self.assertTrue(
            (self.output / "okmeso.mdf").is_file()
        )

        self.assertTrue(
            (self.output / "geoinfo.csv").is_file()
        )


    def test_16_missing_okmeso_metadata(self):

        self.select("dbz okmeso")

        self.geoinfo.unlink()

        self.run_prepare(
            success=False,
            message="Invalid Mesonet metadata"
        )


    def test_17_missing_geoinfo_environment(self):

        self.select("dbz okmeso")

        self.env.pop("DA_OKMESO_GEOINFO", None)

        self.run_prepare(
            success=False,
            message="DA_OKMESO_GEOINFO is required"
        )


    def test_18_missing_conventional_environment(self):

        self.select("dbz prepbufr")

        self.env.pop(
            "DA_CONVENTIONAL_INPUT_DIR", None
        )

        self.run_prepare(
            success=False,
            message="DA_CONVENTIONAL_INPUT_DIR is required"
        )


    def test_19_multiple_okmeso_rows(self):

        namelist = da.filtered_namelist(
            TEMPLATE,
            {"dbzobs.nc", "okmeso.mdf"}
        )

        original = [
            line for line in
            TEMPLATE.read_text().splitlines()
            if line.strip().startswith("okmeso.mdf")
        ]

        filtered = [
            line for line in namelist.splitlines()
            if line.strip().startswith("okmeso.mdf")
        ]

        self.assertGreater(len(original), 1)

        self.assertEqual(filtered, original)


    def test_20_duplicate_namelist_row(self):

        template = self.root / "duplicate.anl"

        text = TEMPLATE.read_text()

        row = next(
            line for line in text.splitlines()
            if line.strip().startswith("dbzobs.nc")
        )

        text = text.replace(
            row, row + "\n" + row, 1
        )

        template.write_text(text)

        with self.assertRaisesRegex(
            ValueError,
            "Unexpected or duplicate"
        ):
            da.filtered_namelist(
                template, {"dbzobs.nc"}
            )


    def test_21_namelist_settings_preserved(self):

        selected = {"dbzobs.nc", "vrobs.nc"}

        original = TEMPLATE.read_text()

        filtered = da.filtered_namelist(
            TEMPLATE, selected
        )

        def split_table(text):

            lines = text.splitlines(keepends=True)

            a = next(
                i for i, line in enumerate(lines)
                if line.strip() == "OBS_INPUT::"
            )

            b = next(
                i for i in range(a + 1, len(lines))
                if lines[i].strip() == "::"
            )

            return lines[:a+1], lines[a+1:b], lines[b:]

        pre1, table1, post1 = split_table(original)
        pre2, table2, post2 = split_table(filtered)

        expected = [
            line for line in table1
            if not line.strip()
            or line.strip().startswith("!")
            or line.split()[0] in selected
        ]

        self.assertEqual(pre1, pre2)
        self.assertEqual(post1, post2)
        self.assertEqual(expected, table2)


    def test_22_snapshot_byte_identity(self):

        self.select(
            "dbz vr cwp abi okmeso prepbufr"
        )

        self.run_prepare()

        for name, src in self.sources.items():

            dst = self.output / name

            self.assertFalse(dst.is_symlink())

            self.assertEqual(
                src.read_bytes(),
                dst.read_bytes()
            )

            self.assertEqual(
                dst.stat().st_mode & 0o777,
                0o444
            )


    def test_23_snapshot_reuse(self):

        self.select("dbz vr cwp")

        self.run_prepare()

        before = {
            p.name: (p.stat().st_ino, p.read_bytes())
            for p in self.output.iterdir()
        }

        self.run_prepare(
            message="Existing observation snapshot reused"
        )

        after = {
            p.name: (p.stat().st_ino, p.read_bytes())
            for p in self.output.iterdir()
        }

        self.assertEqual(before, after)


    def test_24_changed_source_rejected(self):

        self.run_prepare()

        self.sources["dbzobs.nc"].write_bytes(
            b"Changed source observation"
        )

        self.run_prepare(
            success=False,
            message="Observation snapshot content mismatch"
        )


    def test_25_unexpected_snapshot_file(self):

        self.run_prepare()

        (self.output / "unexpected.txt").write_text(
            "Unexpected file"
        )

        self.run_prepare(
            success=False,
            message="inventory mismatch"
        )


    def test_26_modified_snapshot_metadata(self):

        self.run_prepare()

        target = self.output / "selected.txt"

        target.chmod(0o644)
        target.write_text("invalid.nc\n")

        self.run_prepare(
            success=False,
            message="metadata mismatch"
        )


    def test_27_flat_satellite_directory(self):

        self.select("dbz cwp abi")

        for name in ("cwpobs.nc", "goes.nc"):

            src = self.sources[name]
            src.rename(self.satellite / src.name)

        (self.satellite / self.cycle).rmdir()

        self.run_prepare()

        self.assertTrue(
            (self.output / "cwpobs.nc").is_file()
        )

        self.assertTrue(
            (self.output / "goes.nc").is_file()
        )


    def test_28_preflight_without_publication(self):

        self.select(
            "dbz vr cwp abi okmeso prepbufr"
        )

        self.run_prepare(publish=False)

        self.assertFalse(self.output.exists())


    def test_29_unselected_missing_input(self):

        self.select("dbz")

        for name, path in self.sources.items():

            if name != "dbzobs.nc":
                path.unlink()

        self.run_prepare()


    def test_30_snapshot_symlink_rejected(self):

        target = self.root / "other"
        target.mkdir()

        self.output.symlink_to(
            target, target_is_directory=True
        )

        self.run_prepare(
            success=False,
            message="Invalid observation snapshot"
        )


if __name__ == "__main__":

    unittest.main(verbosity=2)
