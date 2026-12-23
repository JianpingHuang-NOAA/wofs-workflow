#!/usr/bin/env python3
#=======================================================================
# Script: check_wrf_state.py
#
# Purpose:
#   Validate WRF NetCDF files for both cycling and forecast.
#
# Supported file types:
#   ic      - WRF initial conditions
#   bc      - WRF lateral boundary conditions
#   output  - WRF history output
#
# Platform: NOAA Ursa
#=======================================================================

import argparse
from datetime import datetime
from pathlib import Path

import numpy as np
from netCDF4 import Dataset, chartostring


TIME_FORMAT = "%Y-%m-%d_%H:%M:%S"

STATE_VARIABLES = (
    "U", "V", "W", "T", "P", "PB",
    "PH", "PHB", "MU", "MUB", "QVAPOR"
)


def parse_time(value):
    return datetime.strptime(value, "%Y%m%d%H%M")


def read_times(ds):

    if "Times" not in ds.variables:
        raise ValueError("Missing Times variable")

    times = [
        datetime.strptime(str(t), TIME_FORMAT)
        for t in chartostring(ds.variables["Times"][:])
    ]

    if not times:
        raise ValueError("Empty Times variable")

    if any(a >= b for a, b in zip(times, times[1:])):
        raise ValueError("Times are not strictly increasing")

    return times


def check_dimensions(ds, nx, ny, nz):

    expected = {
        "west_east": nx,
        "south_north": ny,
        "bottom_top": nz,
        "west_east_stag": nx + 1,
        "south_north_stag": ny + 1,
        "bottom_top_stag": nz + 1,
    }

    for name, size in expected.items():

        if name not in ds.dimensions:
            raise ValueError(f"Missing dimension: {name}")

        actual = len(ds.dimensions[name])

        if actual != size:
            raise ValueError(
                f"Dimension mismatch: {name}: "
                f"{actual} != {size}"
            )


def check_state_variables(ds):

    for name in STATE_VARIABLES:

        if name not in ds.variables:
            raise ValueError(f"Missing variable: {name}")

        var = ds.variables[name]

        # Process one time record at a time to limit memory usage.

        records = (
            range(var.shape[0])
            if var.dimensions
            and var.dimensions[0] == "Time"
            else [None]
        )

        vmin = float("inf")
        vmax = float("-inf")

        for index in records:

            values = (
                var[:] if index is None
                else var[index, ...]
            )

            if np.ma.getmaskarray(values).any():
                raise ValueError(
                    f"Masked values: {name}"
                )

            if not np.isfinite(values).all():
                raise ValueError(
                    f"Nonfinite values: {name}"
                )

            vmin = min(vmin, float(values.min()))
            vmax = max(vmax, float(values.max()))

        print(
            f"{name:8s} "
            f"min={vmin:13.6g} "
            f"max={vmax:13.6g}"
        )


def main():

    parser = argparse.ArgumentParser(
        description="Validate WRF NetCDF state"
    )

    parser.add_argument(
        "--type",
        choices=("ic", "bc", "output"),
        required=True
    )

    parser.add_argument(
        "--file",
        type=Path,
        required=True
    )

    parser.add_argument(
        "--start",
        type=parse_time,
        required=True
    )

    parser.add_argument(
        "--end",
        type=parse_time
    )

    parser.add_argument("--nx", type=int)
    parser.add_argument("--ny", type=int)
    parser.add_argument("--nz", type=int)

    args = parser.parse_args()

    if not args.file.is_file():
        parser.error(f"Missing file: {args.file}")

    if args.type == "bc":

        if args.end is None:
            parser.error("BC validation requires --end")

        if args.end <= args.start:
            parser.error("Invalid BC validation interval")

    else:

        if any(
            n is None or n <= 0
            for n in (args.nx, args.ny, args.nz)
        ):
            parser.error(
                "IC/output validation requires "
                "--nx, --ny and --nz"
            )

    print(f"File: {args.file}")
    print(f"Type: {args.type}")

    try:

        with Dataset(args.file) as ds:

            times = read_times(ds)

            if args.type == "bc":

                # WRF Times records identify the beginning
                # of each lateral boundary forcing interval.
                # Use explicit interval metadata when available.
                from datetime import datetime
                from netCDF4 import chartostring

                this_names = [
                    name for name in ds.variables
                    if "thisbdytime" in name.lower()
                ]

                next_names = [
                    name for name in ds.variables
                    if "nextbdytime" in name.lower()
                ]

                coverage_start = times[0]
                coverage_end = times[-1]

                if this_names or next_names:

                    if len(this_names) != 1 or len(next_names) != 1:
                        raise ValueError(
                            "Incomplete or ambiguous BC time metadata"
                        )

                    def read_bc_metadata(name):
                        return [
                            datetime.strptime(
                                str(value).rstrip(chr(0) + " "),
                                "%Y-%m-%d_%H:%M:%S"
                            )
                            for value in chartostring(
                                ds.variables[name][:]
                            )
                        ]

                    starts = read_bc_metadata(this_names[0])
                    ends = read_bc_metadata(next_names[0])

                    if (
                        not starts
                        or len(starts) != len(ends)
                        or starts != times
                    ):
                        raise ValueError(
                            "Inconsistent BC time metadata"
                        )

                    if any(
                        end <= start
                        for start, end in zip(starts, ends)
                    ):
                        raise ValueError(
                            "Invalid BC interval duration"
                        )

                    if any(
                        ends[i] != starts[i + 1]
                        for i in range(len(starts) - 1)
                    ):
                        raise ValueError(
                            "Non-contiguous BC intervals"
                        )

                    coverage_start = starts[0]
                    coverage_end = ends[-1]

                print(f"BC coverage start: {coverage_start}")
                print(f"BC coverage end:   {coverage_end}")

                if not (
                    coverage_start <= args.start
                    < args.end <= coverage_end
                ):
                    raise ValueError(
                        "BC does not cover integration interval"
                    )

            else:

                check_dimensions(
                    ds, args.nx, args.ny, args.nz
                )

                if args.type == "ic":

                    if times != [args.start]:
                        raise ValueError(
                            f"Unexpected IC times: {times}"
                        )

                else:

                    if times[0] != args.start:
                        raise ValueError(
                            "Unexpected output start time"
                        )

                    if (
                        args.end is not None
                        and times[-1] != args.end
                    ):
                        raise ValueError(
                            "Unexpected output end time"
                        )

                check_state_variables(ds)

            print(f"First time: {times[0]}")
            print(f"Last time:  {times[-1]}")
            print(f"Records:    {len(times)}")

    except (OSError, ValueError, RuntimeError) as exc:

        raise SystemExit(f"[ERROR] {exc}")

    print("WRF_STATE_VALIDATION_SUCCESS")


if __name__ == "__main__":
    main()
