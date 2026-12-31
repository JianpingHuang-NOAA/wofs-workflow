#!/usr/bin/env python3
"""Validate upstream GEFS METGRID inputs for WoFS BC_PREP REAL."""

import argparse
import re
from pathlib import Path

from netCDF4 import Dataset


EXPECTED_ATM_LEVELS = 32
EXPECTED_SOIL_LEVELS = 4

SOIL_DEPTHS = (
    "000010",
    "010040",
    "040100",
    "100200",
)

REQUIRED_FIELDS = tuple(
    prefix + depth
    for prefix in ("ST", "SM")
    for depth in SOIL_DEPTHS
)


def validate_metgrid(path, namelist=None):
    errors = []

    with Dataset(path) as ds:
        atm = len(ds.dimensions["num_metgrid_levels"])
        soil = int(ds.getncattr("NUM_METGRID_SOIL_LEVELS"))

        if atm != EXPECTED_ATM_LEVELS:
            errors.append(
                f"Atmospheric levels: {atm}; "
                f"expected {EXPECTED_ATM_LEVELS}"
            )

        if soil != EXPECTED_SOIL_LEVELS:
            errors.append(
                f"Soil levels: {soil}; "
                f"expected {EXPECTED_SOIL_LEVELS}"
            )

        for field in REQUIRED_FIELDS:
            if field not in ds.variables:
                errors.append(f"Missing soil field: {field}")

    if namelist is not None:
        text = Path(namelist).read_text()
        text = re.sub(r"!.*", "", text)

        for key, expected in (
            ("num_metgrid_levels", atm),
            ("num_metgrid_soil_levels", soil),
        ):
            matches = re.findall(
                rf"(?im)^\s*{key}\s*=\s*(\d+)",
                text,
            )

            if len(matches) != 1:
                errors.append(f"Invalid namelist setting: {key}")
            elif int(matches[0]) != expected:
                errors.append(
                    f"Namelist {key}={matches[0]}; "
                    f"METGRID={expected}"
                )

    if errors:
        raise ValueError("\n".join(errors))

    return atm, soil


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("metgrid")
    parser.add_argument("--namelist")
    args = parser.parse_args()

    try:
        atm, soil = validate_metgrid(
            args.metgrid, args.namelist
        )
    except Exception as exc:
        parser.exit(
            1,
            f"[FAIL] {args.metgrid}\n{exc}\n",
        )

    print(
        f"[PASS] {args.metgrid}: "
        f"ATM_LEVELS={atm} SOIL_LEVELS={soil} "
        f"SOIL_FIELDS={len(REQUIRED_FIELDS)}"
    )


if __name__ == "__main__":
    main()
