#!/usr/bin/env python3
"""Regression tests for complete HRRR BC soil profiles."""

from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "ush"))

from validate_bc_soil import validate_inventory

INIT = "2026110212"
LEAD = 3
VALID = "2026110215"

DEPTHS = (
    "0", "0.01", "0.04", "0.1", "0.3",
    "0.6", "1", "1.6", "3"
)


def make_inventory():
    lines = []

    for var in ("TSOIL", "SOILW"):
        for depth in DEPTHS:
            n = len(lines) + 1

            lines.append(
                f"{n}:{n * 100}:d={INIT}:{var}:"
                f"{depth} m below ground:"
                f"3 hour fcst:vt={VALID}"
            )

    return "\n".join(lines) + "\n"


class TestBCSoil(unittest.TestCase):

    def setUp(self):
        self.inventory = make_inventory()

    def test_complete_profiles(self):
        self.assertEqual(
            validate_inventory(
                self.inventory, INIT, LEAD
            ),
            VALID
        )

        # Equal-endpoint depth ranges are also valid.
        inventory = self.inventory

        for depth in DEPTHS:
            inventory = inventory.replace(
                f":{depth} m below ground:",
                f":{depth}-{depth} m below ground:"
            )

        self.assertEqual(
            validate_inventory(inventory, INIT, LEAD),
            VALID
        )

    def test_missing_record(self):
        inventory = "\n".join(
            self.inventory.splitlines()[1:]
        )

        with self.assertRaisesRegex(
            ValueError, "expected 1 record, found 0"
        ):
            validate_inventory(inventory, INIT, LEAD)

    def test_duplicate_record(self):
        inventory = (
            self.inventory
            + self.inventory.splitlines()[0]
            + "\n"
        )

        with self.assertRaisesRegex(
            ValueError, "expected 1 record, found 2"
        ):
            validate_inventory(inventory, INIT, LEAD)

    def test_wrong_initialization(self):
        inventory = self.inventory.replace(
            f"d={INIT}", "d=2026110211", 1
        )

        with self.assertRaisesRegex(
            ValueError, "Incorrect initialization"
        ):
            validate_inventory(inventory, INIT, LEAD)

    def test_wrong_valid_time(self):
        inventory = self.inventory.replace(
            f"vt={VALID}", "vt=2026110216", 1
        )

        with self.assertRaisesRegex(
            ValueError, "Incorrect valid time"
        ):
            validate_inventory(inventory, INIT, LEAD)

    def test_unexpected_depth(self):
        inventory = self.inventory.replace(
            ":0.04 m below ground:",
            ":0.05 m below ground:", 1
        )

        with self.assertRaisesRegex(
            ValueError, "Unexpected soil depth"
        ):
            validate_inventory(inventory, INIT, LEAD)

    def test_unexpected_layer(self):
        inventory = self.inventory.replace(
            ":0.04 m below ground:",
            ":0.04-0.1 m below ground:", 1
        )

        with self.assertRaisesRegex(
            ValueError, "Unexpected soil layer"
        ):
            validate_inventory(inventory, INIT, LEAD)

    def test_empty_inventory(self):
        with self.assertRaisesRegex(
            ValueError, "expected 1 record, found 0"
        ):
            validate_inventory("", INIT, LEAD)


if __name__ == "__main__":
    unittest.main(verbosity=2)
