#!/usr/bin/env python3
"""Validate complete WoFS HRRR boundary-condition soil profiles."""

import argparse
from collections import Counter
from datetime import datetime, timedelta
from decimal import Decimal
from pathlib import Path
import re
import subprocess
import sys


DEPTHS = tuple(
    Decimal(x) for x in
    ("0", "0.01", "0.04", "0.1", "0.3",
     "0.6", "1", "1.6", "3")
)

VARIABLES = ("TSOIL", "SOILW")

NUMBER = r"[0-9]+(?:\.[0-9]+)?"

LEVEL_PATTERN = re.compile(
    rf"({NUMBER})(?:-({NUMBER}))? m below ground"
)


def validate_inventory(text, init, lead):

    initial = datetime.strptime(init, "%Y%m%d%H")
    valid = (initial + timedelta(hours=lead)).strftime(
        "%Y%m%d%H"
    )

    expected = {
        (var, depth)
        for var in VARIABLES
        for depth in DEPTHS
    }

    counts = Counter()
    errors = []

    for line in text.splitlines():

        fields = line.split(":")

        if len(fields) < 5:
            continue

        var = fields[3]

        if var not in VARIABLES:
            continue

        match = LEVEL_PATTERN.fullmatch(fields[4])

        if not match:
            errors.append(f"Invalid soil level: {line}")
            continue

        first = Decimal(match.group(1))
        second = Decimal(match.group(2) or match.group(1))

        if first != second:
            errors.append(f"Unexpected soil layer: {line}")
            continue

        if fields[2] != f"d={init}":
            errors.append(f"Incorrect initialization: {line}")

        if f"vt={valid}" not in fields:
            errors.append(f"Incorrect valid time: {line}")

        key = (var, first)

        if key not in expected:
            errors.append(f"Unexpected soil depth: {line}")
            continue

        counts[key] += 1

    for var, depth in sorted(expected):

        count = counts[(var, depth)]

        if count != 1:
            errors.append(
                f"{var} at {depth} m: "
                f"expected 1 record, found {count}"
            )

    if errors:
        raise ValueError("\n".join(errors))

    return valid


def main():

    parser = argparse.ArgumentParser(description=__doc__)

    source = parser.add_mutually_exclusive_group(
        required=True
    )

    source.add_argument("--grib", type=Path)
    source.add_argument("--inventory", type=Path)

    parser.add_argument("--init", required=True)
    parser.add_argument("--lead", type=int, required=True)

    args = parser.parse_args()

    try:

        if args.grib:

            if not args.grib.is_file():
                raise ValueError(f"Missing file: {args.grib}")

            inventory = subprocess.run(
                [
                    "wgrib2",
                    str(args.grib),
                    "-match", ":(TSOIL|SOILW):",
                    "-s",
                    "-vt",
                ],
                check=True,
                capture_output=True,
                text=True,
            ).stdout

        else:

            inventory = args.inventory.read_text()

        valid = validate_inventory(
            inventory, args.init, args.lead
        )

    except (ValueError, OSError,
            subprocess.CalledProcessError) as exc:

        print(f"[FAIL] Soil profile validation: {exc}",
              file=sys.stderr)

        return 1

    print("[PASS] Nine soil temperature levels")
    print("[PASS] Nine soil moisture levels")
    print("[PASS] No duplicate soil records")
    print(f"[PASS] Soil valid time: {valid}")

    return 0


if __name__ == "__main__":
    sys.exit(main())
