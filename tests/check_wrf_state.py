#!/usr/bin/env python3
"""Regression tests for WRF lateral boundary temporal coverage."""

import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from netCDF4 import Dataset


ROOT = Path(__file__).resolve().parents[1]
VALIDATOR = ROOT / "ush" / "check_wrf_state.py"

TIMES = [
    "2026-11-03_06:00:00",
    "2026-11-03_07:00:00",
    "2026-11-03_08:00:00",
]

ENDS = [
    "2026-11-03_07:00:00",
    "2026-11-03_08:00:00",
    "2026-11-03_09:00:00",
]

THIS_NAME = (
    "md___thisbdytimee_x_t_d_o_m_a_i_n_m_e_t_a_data_"
)

NEXT_NAME = (
    "md___nextbdytimee_x_t_d_o_m_a_i_n_m_e_t_a_data_"
)


def write_times(ds, name, values):
    """Write WRF-style character timestamp records."""

    var = ds.createVariable(
        name, "S1", ("Time", "DateStrLen")
    )

    var[:] = np.array(
        [list(value) for value in values],
        dtype="S1",
    )


def create_bc(path, times, starts=None, ends=None):
    """Create a minimal NetCDF boundary time fixture."""

    with Dataset(path, "w", format="NETCDF4") as ds:

        ds.createDimension("Time", len(times))
        ds.createDimension("DateStrLen", 19)

        write_times(ds, "Times", times)

        if starts is not None:
            write_times(ds, THIS_NAME, starts)

        if ends is not None:
            write_times(ds, NEXT_NAME, ends)


def run_case(
    root,
    name,
    times,
    starts,
    ends,
    start,
    end,
    expected_error=None,
):
    path = root / f"{name}.nc"

    create_bc(path, times, starts, ends)

    result = subprocess.run(
        [
            sys.executable,
            str(VALIDATOR),
            "--type", "bc",
            "--file", str(path),
            "--start", start,
            "--end", end,
        ],
        capture_output=True,
        text=True,
    )

    output = result.stdout + result.stderr

    if expected_error is None:
        passed = (
            result.returncode == 0
            and "WRF_STATE_VALIDATION_SUCCESS" in output
        )
    else:
        passed = (
            result.returncode != 0
            and expected_error in output
            and "WRF_STATE_VALIDATION_SUCCESS" not in output
        )

    if passed:
        print(f"[PASS] {name}")
    else:
        print(f"[FAIL] {name}")
        print(f"Return code: {result.returncode}")
        print(output)

    return passed


def main():

    cases = [
        (
            "BC01_end_at_last_times",
            TIMES, TIMES, ENDS,
            "202611030600", "202611030800",
            None,
        ),
        (
            "BC02_end_at_final_nextbdytime",
            TIMES, TIMES, ENDS,
            "202611030600", "202611030900",
            None,
        ),
        (
            "BC03_insufficient_coverage",
            TIMES, TIMES, ENDS,
            "202611030600", "202611031000",
            "BC does not cover integration interval",
        ),
        (
            "BC04_interval_gap",
            TIMES, TIMES,
            [
                "2026-11-03_06:30:00",
                ENDS[1],
                ENDS[2],
            ],
            "202611030600", "202611030900",
            "Non-contiguous BC intervals",
        ),
        (
            "BC05_nonpositive_duration",
            TIMES, TIMES,
            [TIMES[0], ENDS[1], ENDS[2]],
            "202611030600", "202611030900",
            "Invalid BC interval duration",
        ),
        (
            "BC06_inconsistent_thisbdytime",
            TIMES,
            [
                "2026-11-03_05:00:00",
                TIMES[1],
                TIMES[2],
            ],
            ENDS,
            "202611030600", "202611030900",
            "Inconsistent BC time metadata",
        ),
        (
            "BC07_legacy_valid_coverage",
            TIMES, None, None,
            "202611030600", "202611030800",
            None,
        ),
        (
            "BC08_legacy_insufficient_coverage",
            TIMES, None, None,
            "202611030600", "202611030900",
            "BC does not cover integration interval",
        ),
        (
            "BC09_incomplete_metadata",
            TIMES, TIMES, None,
            "202611030600", "202611030900",
            "Incomplete or ambiguous BC time metadata",
        ),
        (
            "BC10_start_before_coverage",
            TIMES, TIMES, ENDS,
            "202611030500", "202611030900",
            "BC does not cover integration interval",
        ),
        (
            "BC11_cross_utc_date_boundary",
            [
                "2026-11-02_23:00:00",
                "2026-11-03_00:00:00",
                "2026-11-03_01:00:00",
            ],
            [
                "2026-11-02_23:00:00",
                "2026-11-03_00:00:00",
                "2026-11-03_01:00:00",
            ],
            [
                "2026-11-03_00:00:00",
                "2026-11-03_01:00:00",
                "2026-11-03_02:00:00",
            ],
            "202611022330", "202611030200",
            None,
        ),
        (
            "BC12_nonmonotonic_times",
            [TIMES[0], TIMES[2], TIMES[1]],
            None, None,
            "202611030600", "202611030800",
            "Times are not strictly increasing",
        ),
    ]

    with tempfile.TemporaryDirectory(
        prefix="wofs_bc_validation_"
    ) as tmp:

        results = [
            run_case(Path(tmp), *case)
            for case in cases
        ]

    passed = sum(results)
    total = len(results)

    print()
    print(f"BC regression tests: {passed}/{total} passed")

    if passed != total:
        print("[FAIL] WRF_BC_REGRESSION_TESTS")
        return 1

    print("[PASS] WRF_BC_REGRESSION_TESTS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
