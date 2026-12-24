#!/usr/bin/env python3
"""Regression tests for WRF forecast publication."""

import os
import sys
import json
import subprocess
import tempfile
from datetime import datetime, timedelta
from pathlib import Path

import numpy as np
from netCDF4 import Dataset


ROOT = Path(__file__).resolve().parents[1]
PUBLISHER = ROOT / "ush" / "publish_wrf_forecast.py"

TIME_FORMAT = "%Y-%m-%d_%H:%M:%S"
CYCLE_FORMAT = "%Y%m%d%H%M"

HISTORY_ERROR = (
    "Incomplete, duplicate, or unexpected WRF history output"
)

WOF_ERROR = (
    "Incomplete or duplicate five-minute wrfwof output"
)


def write_file(path, times):
    """Create a minimal WRF-compatible NetCDF file."""

    with Dataset(path, "w", format="NETCDF4") as ds:
        ds.createDimension("Time", len(times))
        ds.createDimension("DateStrLen", 19)

        var = ds.createVariable(
            "Times", "S1", ("Time", "DateStrLen")
        )

        var[:] = np.array(
            [list(t.strftime(TIME_FORMAT)) for t in times],
            dtype="S1",
        )


def create_forecast(data, start, end):
    """Create a complete synthetic forecast inventory."""

    data.mkdir(parents=True, exist_ok=True)

    for t in (start, end):
        write_file(
            data / f"wrfout_d01_{t.strftime(TIME_FORMAT)}",
            [t],
        )

    t = start

    while t <= end:
        write_file(
            data / f"wrfwof_d01_{t.strftime(TIME_FORMAT)}",
            [t],
        )
        t += timedelta(minutes=5)


def publish(data, output, start, end, member=1, size=1):
    """Execute the actual forecast publisher."""

    env = os.environ.copy()

    env.update(
        DATA=str(data),
        FORECAST_OUT=str(output),
        MEMBER=str(member),
        FCST_SIZE=str(size),
        WRF_START_TIME=start.strftime(CYCLE_FORMAT),
        WRF_END_TIME=end.strftime(CYCLE_FORMAT),
    )

    return subprocess.run(
        [sys.executable, str(PUBLISHER)],
        env=env,
        capture_output=True,
        text=True,
    )


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def check_success(result):
    require(
        result.returncode == 0,
        result.stdout + result.stderr,
    )


def check_failure(result, expected):
    require(
        result.returncode != 0,
        "Publisher unexpectedly accepted invalid output",
    )

    require(
        expected in result.stdout + result.stderr,
        result.stdout + result.stderr,
    )


def check_member(output, member, start, end):
    target = output / f"mem{member:02d}"
    receipt = target / "forecast_member.json"

    require(receipt.is_file(), "Missing member receipt")

    r = json.loads(receipt.read_text())

    require(
        r["status"] == "FORECAST_MEMBER_COMPLETE",
        "Invalid member status",
    )

    require(r["member"] == member, "Invalid member ID")

    require(
        r["initialization"] == start.strftime(CYCLE_FORMAT),
        "Invalid initialization",
    )

    require(
        r["end"] == end.strftime(CYCLE_FORMAT),
        "Invalid forecast end",
    )

    expected_wof = int(
        (end - start).total_seconds() // 300
    ) + 1

    require(
        len(list(target.glob("wrfout_d01_*"))) == 2,
        "Incorrect history file count",
    )

    require(
        len(list(target.glob("wrfwof_d01_*"))) == expected_wof,
        "Incorrect wrfwof file count",
    )

    require(
        len(r["files"]) == expected_wof + 2,
        "Incorrect receipt inventory",
    )

    require(
        all((target / name).is_file() for name in r["files"]),
        "Receipt references missing files",
    )


def check_ensemble(output, size):
    marker = output / "forecast_complete.json"

    require(marker.is_file(), "Missing ensemble marker")

    r = json.loads(marker.read_text())

    require(
        r["status"] == "FORECAST_COMPLETE",
        "Invalid ensemble status",
    )

    require(
        r["scientific_validation_complete"] is False,
        "Incorrect scientific validation status",
    )

    require(
        [m["member"] for m in r["members"]]
        == list(range(1, size + 1)),
        "Incorrect ensemble member inventory",
    )


def run_case(root, name, hours=3, mode="valid",
             expected_error=None, cross_midnight=False):

    data = root / name / "DATA"
    output = root / name / "COM"

    start = datetime(
        2026, 11, 2, 23 if cross_midnight else 17, 30
    )

    end = start + timedelta(hours=hours)

    create_forecast(data, start, end)

    initial = data / (
        f"wrfout_d01_{start.strftime(TIME_FORMAT)}"
    )

    terminal = data / (
        f"wrfout_d01_{end.strftime(TIME_FORMAT)}"
    )

    if mode == "missing_initial":
        initial.unlink()

    elif mode == "missing_terminal":
        terminal.unlink()

    elif mode == "duplicate_history":
        write_file(
            data / "wrfout_d01_duplicate",
            [start],
        )

    elif mode == "intermediate_history":
        write_file(
            data / "wrfout_d01_intermediate",
            [start + timedelta(hours=1)],
        )

    elif mode == "multiple_history":
        write_file(initial, [start, end])

    elif mode == "missing_wof":
        t = start + timedelta(minutes=5)
        (data / f"wrfwof_d01_{t.strftime(TIME_FORMAT)}").unlink()

    elif mode == "duplicate_wof":
        write_file(
            data / "wrfwof_d01_duplicate",
            [start],
        )

    elif mode == "outside_range":
        write_file(
            data / "wrfwof_d01_outside",
            [end + timedelta(minutes=5)],
        )

    size = 2 if mode in (
        "incomplete_ensemble",
        "complete_ensemble",
    ) else 1

    result = publish(
        data, output, start, end, member=1, size=size
    )

    if expected_error is not None:
        check_failure(result, expected_error)

        require(
            not (output / "mem01").exists(),
            "Invalid member was published",
        )

        require(
            not (output / "forecast_complete.json").exists(),
            "Invalid ensemble was marked complete",
        )

        return

    check_success(result)
    check_member(output, 1, start, end)

    if mode == "incomplete_ensemble":
        require(
            not (output / "forecast_complete.json").exists(),
            "Incomplete ensemble marked complete",
        )

    elif mode == "complete_ensemble":
        require(
            not (output / "forecast_complete.json").exists(),
            "Premature ensemble completion",
        )

        result = publish(
            data, output, start, end, member=2, size=2
        )

        check_success(result)
        check_member(output, 2, start, end)
        check_ensemble(output, 2)

    elif mode == "overwrite":
        check_ensemble(output, 1)

        receipt = output / "mem01" / "forecast_member.json"
        original = receipt.read_bytes()

        result = publish(data, output, start, end)

        check_failure(result, "FileExistsError")

        require(
            receipt.read_bytes() == original,
            "Existing member receipt was modified",
        )

        check_member(output, 1, start, end)
        check_ensemble(output, 1)

    else:
        check_ensemble(output, 1)


def main():

    cases = [
        dict(name="FP01_complete_3h"),
        dict(name="FP02_complete_6h", hours=6),

        dict(name="FP03_missing_initial_history",
             mode="missing_initial",
             expected_error=HISTORY_ERROR),

        dict(name="FP04_missing_terminal_history",
             mode="missing_terminal",
             expected_error=HISTORY_ERROR),

        dict(name="FP05_duplicate_history",
             mode="duplicate_history",
             expected_error=HISTORY_ERROR),

        dict(name="FP06_unexpected_history",
             mode="intermediate_history",
             expected_error=HISTORY_ERROR),

        dict(name="FP07_multiple_history_records",
             mode="multiple_history",
             expected_error="Expected one history record"),

        dict(name="FP08_missing_wof",
             mode="missing_wof",
             expected_error=WOF_ERROR),

        dict(name="FP09_duplicate_wof",
             mode="duplicate_wof",
             expected_error=WOF_ERROR),

        dict(name="FP10_outside_forecast_range",
             mode="outside_range",
             expected_error="Invalid forecast times"),

        dict(name="FP11_cross_midnight",
             cross_midnight=True),

        dict(name="FP12_incomplete_ensemble",
             mode="incomplete_ensemble"),

        dict(name="FP13_complete_ensemble",
             mode="complete_ensemble"),

        dict(name="FP14_reject_member_overwrite",
             mode="overwrite"),
    ]

    passed = 0

    with tempfile.TemporaryDirectory(
        prefix="wofs_forecast_publication_"
    ) as tmp:

        for case in cases:
            try:
                run_case(Path(tmp), **case)
                print(f"[PASS] {case['name']}")
                passed += 1

            except Exception as exc:
                print(f"[FAIL] {case['name']}: {exc}")

    total = len(cases)

    print()
    print(f"Forecast publication tests: {passed}/{total} passed")

    if passed != total:
        print("[FAIL] FORECAST_PUBLICATION_REGRESSION_TESTS")
        return 1

    print("[PASS] FORECAST_PUBLICATION_REGRESSION_TESTS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
