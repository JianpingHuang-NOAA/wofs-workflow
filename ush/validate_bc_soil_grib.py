#!/usr/bin/env python3
"""Validate the nine-level HRRR soil inventory required by WoFS."""

import argparse
import subprocess
import sys
from collections import Counter
from pathlib import Path


DEPTHS = (
    "0", "0.01", "0.04", "0.1", "0.3",
    "0.6", "1", "1.6", "3",
)

VARIABLES = ("TSOIL", "SOILW")

EXPECTED = Counter(
    (var, f"{depth}-{depth} m below ground")
    for var in VARIABLES
    for depth in DEPTHS
)


def validate_inventory(inventory):
    """Require exactly one record for each variable and depth."""

    actual = Counter()
    times = set()

    for line in inventory.splitlines():
        fields = line.strip().split(":")

        if len(fields) < 6:
            continue

        variable = fields[3]

        if variable not in VARIABLES:
            continue

        level = fields[4]

        actual[(variable, level)] += 1
        times.add((fields[2], fields[5]))

    missing = EXPECTED - actual
    unexpected = actual - EXPECTED

    errors = []

    for (variable, level), count in sorted(missing.items()):
        errors.append(
            f"Missing: {variable}: {level}: {count}"
        )

    for (variable, level), count in sorted(unexpected.items()):
        errors.append(
            f"Unexpected or duplicate: "
            f"{variable}: {level}: {count}"
        )

    if len(times) != 1:
        errors.append(
            f"Inconsistent soil record times: {sorted(times)}"
        )

    if errors:
        raise ValueError("\n".join(errors))

    return sum(actual.values())


def main():
    parser = argparse.ArgumentParser(
        description=__doc__
    )

    parser.add_argument(
        "grib_file",
        type=Path,
        help="Perturbed HRRR GRIB2 file",
    )

    args = parser.parse_args()

    try:
        path = args.grib_file

        if not path.is_file() or path.stat().st_size == 0:
            raise ValueError(f"Missing or empty GRIB2: {path}")

        result = subprocess.run(
            ["wgrib2", str(path.resolve()), "-s"],
            check=True,
            capture_output=True,
            text=True,
        )

        count = validate_inventory(result.stdout)

    except subprocess.CalledProcessError as exc:
        print(
            f"[ERROR] wgrib2 failed: {exc.stderr}",
            file=sys.stderr,
        )
        return 1

    except (OSError, ValueError) as exc:
        print(f"[ERROR] {exc}", file=sys.stderr)
        return 1

    print("[PASS] TSOIL: 9 unique required soil depths")
    print("[PASS] SOILW: 9 unique required soil depths")
    print(f"[PASS] Total soil records: {count}")
    print("[PASS] Soil record times are consistent")
    print("BC_SOIL_GRIB_VALIDATION_SUCCESS")

    return 0


if __name__ == "__main__":
    sys.exit(main())
