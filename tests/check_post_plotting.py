#!/usr/bin/env python3
"""Synthetic regression tests for WoFS plotting validation and cleanup."""

import json
import os
import subprocess
import sys
import tempfile
import unittest

from pathlib import Path

from PIL import Image

HOME = Path(__file__).resolve().parents[1]

sys.path.insert(0, str(HOME / "ush"))

import plotting_expected_inventory as expected
import post_plotting as plotting


class TestPlottingInventory(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        cls.reference = expected.load_reference(HOME)

        cls.names6, cls.domain6 = expected.expected_inventory(
            cls.reference, 360
        )

        cls.names3, cls.domain3 = expected.expected_inventory(
            cls.reference, 180
        )

    def test_01_six_hour_inventory(self):
        self.assertEqual(len(self.names6), 15530)
        self.assertEqual(len(self.domain6), 7)

        expected.validate_exact_inventory(
            self.names6, self.names6, "6-hour inventory"
        )

    def test_02_three_hour_inventory(self):
        self.assertEqual(len(self.names3), 7841)
        self.assertEqual(len(self.domain3), 7)

        expected.validate_exact_inventory(
            self.names3, self.names3, "3-hour inventory"
        )

    def test_03_duration_consistency(self):
        restricted = {
            name for name in self.names6
            if int(name.rsplit("_f", 1)[1][:-4]) <= 180
        }

        self.assertEqual(self.names3, restricted)
        self.assertEqual(self.domain3, self.domain6)

    def test_04_missing_product(self):
        actual = set(self.names6)
        actual.pop()

        with self.assertRaises(ValueError):
            expected.validate_exact_inventory(
                self.names6, actual, "Missing product"
            )

    def test_05_unexpected_product(self):
        actual = self.names6 | {"unexpected_f000.png"}

        with self.assertRaises(ValueError):
            expected.validate_exact_inventory(
                self.names6, actual, "Unexpected product"
            )

    def test_06_wrong_filename_same_count(self):
        actual = set(self.names3)
        actual.pop()
        actual.add("incorrect_f000.png")

        self.assertEqual(len(actual), len(self.names3))

        with self.assertRaises(ValueError):
            expected.validate_exact_inventory(
                self.names3, actual, "Incorrect filename"
            )

    def test_07_wrong_forecast_duration(self):
        with self.assertRaises(ValueError):
            expected.validate_exact_inventory(
                self.names3, self.names6, "Wrong duration"
            )

    def test_08_missing_domain_map(self):
        actual = set(self.domain6)
        actual.pop()

        with self.assertRaises(ValueError):
            expected.validate_exact_inventory(
                self.domain6, actual, "Missing domain map"
            )

    def test_09_unexpected_domain_map(self):
        actual = self.domain6 | {"unexpected_domain.png"}

        with self.assertRaises(ValueError):
            expected.validate_exact_inventory(
                self.domain6, actual, "Unexpected domain map"
            )


class TestPNGIntegrity(unittest.TestCase):

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)

        self.root = Path(self.tmp.name)
        self.png = self.root / "valid.png"

        Image.new("RGB", (32, 32), "white").save(self.png)

    def test_10_valid_png(self):
        plotting.validate_png(self.png)

    def test_11_corrupted_png(self):
        self.png.write_bytes(b"invalid PNG content")

        with self.assertRaises(Exception):
            plotting.validate_png(self.png)

    def test_12_empty_png(self):
        self.png.write_bytes(b"")

        with self.assertRaises(Exception):
            plotting.validate_png(self.png)

    def test_13_symlink_png(self):
        link = self.root / "link.png"
        link.symlink_to(self.png)

        with self.assertRaises(Exception):
            plotting.validate_png(link)


class TestPlottingCleanup(unittest.TestCase):

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)

        self.base = Path(self.tmp.name)
        self.cycle = "202611021700"

        self.work = self.base / "work"
        self.com = self.base / "com"

        self.root = (
            self.work / f"plotting.{self.cycle}.AbCd1234"
        )

        self.data = self.root / "DATA"
        self.products = self.data / "POST"

        self.published = (
            self.com / "20261102/image_files/1700"
        )

        self.receipt = (
            self.published / "plotting_complete.json"
        )

        self.products.mkdir(parents=True)
        self.published.mkdir(parents=True)
        (self.root / "logs").mkdir()

        (self.products / "temporary.png").write_text("test")
        (self.data / "run_config.yaml").write_text("test")
        (self.data / "plotting_inventory.json").write_text("{}")
        (self.root / "logs/job.log").write_text("test")

        (self.published / "published.png").write_text("test")

        self.receipt.write_text(json.dumps({
            "status": "PASS",
            "cycle": self.cycle,
        }))

        self.env = dict(
            os.environ,
            POST_WORK=str(self.work),
            POST_COM_DIR=str(self.com),
            SENDCOM="YES",
            KEEPDATA="NO",
        )

    def run_cleanup(self, **overrides):
        return subprocess.run(
            [
                "bash",
                str(HOME / "ush/cleanup_post_data.sh"),
                "plotting",
                self.cycle,
                str(self.root),
            ],
            env=dict(self.env, **overrides),
            capture_output=True,
            text=True,
        )

    def test_14_keepdata_yes(self):
        result = self.run_cleanup(KEEPDATA="YES")

        self.assertEqual(result.returncode, 0)
        self.assertTrue(self.products.is_dir())

    def test_15_sendcom_no(self):
        result = self.run_cleanup(SENDCOM="NO")

        self.assertEqual(result.returncode, 0)
        self.assertTrue(self.products.is_dir())

    def test_16_missing_receipt(self):
        self.receipt.unlink()

        result = self.run_cleanup()

        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(self.products.is_dir())

    def test_17_symlink_protection(self):
        self.products.rename(self.data / "POST_saved")

        self.products.symlink_to(
            self.published, target_is_directory=True
        )

        result = self.run_cleanup()

        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(
            (self.published / "published.png").is_file()
        )

    def test_18_successful_cleanup(self):
        result = self.run_cleanup()

        self.assertEqual(
            result.returncode, 0, result.stderr
        )

        self.assertFalse(self.products.exists())

        for path in (
            self.data / "run_config.yaml",
            self.data / "plotting_inventory.json",
            self.root / "logs/job.log",
            self.receipt,
            self.published / "published.png",
        ):
            self.assertTrue(path.is_file(), str(path))

    def test_19_idempotent_cleanup(self):
        self.assertEqual(self.run_cleanup().returncode, 0)
        self.assertEqual(self.run_cleanup().returncode, 0)
        self.assertTrue(self.receipt.is_file())


if __name__ == "__main__":
    unittest.main(verbosity=2)
