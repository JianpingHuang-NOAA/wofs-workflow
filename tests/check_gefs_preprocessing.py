#!/usr/bin/env python3
"""Regression tests for complete WoFS GEFS preprocessing."""

import csv
import os
import subprocess
import sys
import tempfile
import unittest
from collections import Counter
from pathlib import Path

from netCDF4 import Dataset

ROOT = Path(__file__).resolve().parents[1]
VALIDATOR = ROOT / "ush/validate_gefs_metgrid.py"
STAGER = ROOT / "ush/stage_wofs_retro_inputs.sh"

FIELDS = [
    prefix + depth
    for prefix in ("ST", "SM")
    for depth in (
        "000010", "010040", "040100", "100200"
    )
]


class TestGEFSMetgrid(unittest.TestCase):

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.file = self.root / "met_em.nc"
        self.nml = self.root / "namelist.input"

    def make_file(self, atm=32, soil=4, omit=None):

        with Dataset(self.file, "w") as ds:
            ds.createDimension("num_metgrid_levels", atm)
            ds.createDimension("Time", 1)
            ds.createDimension("south_north", 2)
            ds.createDimension("west_east", 2)

            ds.NUM_METGRID_SOIL_LEVELS = soil

            for field in FIELDS:
                if field == omit:
                    continue

                var = ds.createVariable(
                    field, "f4",
                    ("Time", "south_north", "west_east")
                )
                var[:] = 1.0

    def run_validator(self, success, message=None, nml=False):

        cmd = [sys.executable, str(VALIDATOR), str(self.file)]

        if nml:
            cmd.extend(["--namelist", str(self.nml)])

        result = subprocess.run(
            cmd, capture_output=True, text=True
        )

        output = result.stdout + result.stderr

        self.assertEqual(
            result.returncode == 0, success, output
        )

        if message:
            self.assertIn(message, output)

    def test_complete_metgrid(self):
        self.make_file()
        self.run_validator(True, "SOIL_FIELDS=8")

    def test_incomplete_atmosphere(self):
        self.make_file(atm=22)
        self.run_validator(False, "Atmospheric levels: 22")

    def test_incomplete_soil(self):
        self.make_file(soil=3)
        self.run_validator(False, "Soil levels: 3")

    def test_missing_soil_fields(self):
        for field in FIELDS:
            with self.subTest(field=field):
                self.make_file(omit=field)
                self.run_validator(
                    False, f"Missing soil field: {field}"
                )

    def test_compatible_namelist(self):
        self.make_file()
        self.nml.write_text(
            "&domains\n"
            "num_metgrid_levels = 32,\n"
            "num_metgrid_soil_levels = 4,\n"
            "/\n"
        )
        self.run_validator(True, nml=True)

    def test_incompatible_namelist(self):
        self.make_file()
        self.nml.write_text(
            "num_metgrid_levels = 22,\n"
            "num_metgrid_soil_levels = 3,\n"
        )
        self.run_validator(False, "Namelist", nml=True)

    def test_missing_namelist_setting(self):
        self.make_file()
        self.nml.write_text("num_metgrid_levels = 32,\n")
        self.run_validator(
            False, "Invalid namelist setting", nml=True
        )

    def test_missing_metgrid_file(self):
        self.run_validator(False, "[FAIL]")

    def test_invalid_netcdf(self):
        self.file.write_text("not a NetCDF file")
        self.run_validator(False, "[FAIL]")


class TestRetroStaging(unittest.TestCase):

    def setUp(self):

        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.archive = self.root / "archive"

        def create(relative):
            path = self.archive / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(path.name + "\n")

        for mem in range(1, 37):
            create(
                "hrrrdas/conus/wrfnat/grib2/2026110214/"
                f"hrrrdas_small_d02_202611021400f01_mem{mem:04d}"
            )

        create(
            "hrrrges_sfc/conus/2026110214/hrrr_2026110214f001"
        )

        for mem in range(1, 19):
            for lead in range(6, 37, 3):
                for part in ("a", "b"):
                    create(
                        "gefs/gefs_20261102/06/"
                        f"gep{mem:02d}.t06z.pgrb2{part}.0p50.f{lead:03d}"
                    )

        create("sst/nsst.20261101/rtgssthr_grb_0.083.grib2")

        for lead in range(26):
            for product in ("wrfnat", "wrfprs"):
                create(
                    "hrrr/hrrr.20261102/12/"
                    f"hrrr.t12z.{product}f{lead:02d}.grib2"
                )

    def stage(self):

        env = os.environ.copy()

        env.update(
            DATAROOT=str(self.root / "data"),
            ARCHIVE_ROOT=str(self.archive),
            STAGE_ROOT=str(self.root / "stage"),
            HRRR_FH_WIDTH="6",
            HRRR_WRFPRS_SRC=str(
                self.archive / "hrrr/hrrr.20261102/12"
            ),
        )

        return subprocess.run(
            ["bash", str(STAGER), "2026110215"],
            env=env, capture_output=True, text=True
        )

    def test_complete_inventory_and_repeat(self):

        result = self.stage()

        self.assertEqual(
            result.returncode, 0,
            result.stdout + result.stderr
        )

        root = self.root / "stage/2026110215"

        with (root / "staging_manifest.tsv").open() as f:
            rows = list(csv.DictReader(f, delimiter="\t"))

        self.assertEqual(
            Counter(r["CATEGORY"] for r in rows),
            {
                "HRRRDAS": 36,
                "HRRRGES_SFC": 1,
                "GEFS_a": 198,
                "GEFS_b": 198,
                "SST": 1,
                "HRRR_BC": 26,
                "HRRR_WRFPRS": 26,
            }
        )

        self.assertEqual(len(rows), 486)

        destinations = {r["DESTINATION"] for r in rows}
        self.assertEqual(len(destinations), 486)

        for row in rows:
            self.assertTrue(
                Path(row["DESTINATION"]).samefile(row["SOURCE"])
            )

        self.assertTrue((root / "STAGING_SUCCESS").is_file())

        result = self.stage()

        self.assertEqual(
            result.returncode, 0,
            result.stdout + result.stderr
        )

        self.assertIn("SKIPPED    = 486", result.stdout)

    def check_missing(self, part):

        missing = (
            self.archive / "gefs/gefs_20261102/06"
            / f"gep01.t06z.pgrb2{part}.0p50.f006"
        )

        missing.unlink()

        result = self.stage()

        self.assertNotEqual(result.returncode, 0)
        self.assertIn(str(missing), result.stderr)

        receipt = (
            self.root / "stage/2026110215/STAGING_SUCCESS"
        )

        self.assertFalse(receipt.exists())

    def test_missing_pgrb2a(self):
        self.check_missing("a")

    def test_missing_pgrb2b(self):
        self.check_missing("b")


if __name__ == "__main__":
    unittest.main(verbosity=2)
