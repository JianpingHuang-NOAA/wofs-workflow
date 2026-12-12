#!/usr/bin/env python3
#=======================================================================
# Purpose:
#   Generate a member-specific WRF cycling namelist.
#
#   Preserve original WoFS physics and dynamics while updating
#   cycle times, grid dimensions and runtime settings.
#
# Platform: NOAA Ursa
#=======================================================================

import argparse
import re
from datetime import datetime
from pathlib import Path


def parse_time(value):
    if not re.fullmatch(r"\d{12}", value):
        raise argparse.ArgumentTypeError(
            "Expected YYYYMMDDHHMM"
        )

    try:
        return datetime.strptime(value, "%Y%m%d%H%M")
    except ValueError as exc:
        raise argparse.ArgumentTypeError(str(exc))


def replace_parameter(text, name, value, required=True):

    pattern = re.compile(
        rf"^([ \t]*{re.escape(name)}[ \t]*=)[^\n]*$",
        re.MULTILINE | re.IGNORECASE
    )

    matches = list(pattern.finditer(text))

    if not matches:
        if required:
            raise ValueError(
                f"Missing namelist parameter: {name}"
            )
        return text

    if len(matches) != 1:
        raise ValueError(
            f"Duplicate namelist parameter: {name}"
        )

    return pattern.sub(
        lambda m: f"{m.group(1)} {value},",
        text,
        count=1
    )


def main():

    parser = argparse.ArgumentParser()

    parser.add_argument("--template", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)

    parser.add_argument("--start", type=parse_time, required=True)
    parser.add_argument("--end", type=parse_time, required=True)

    parser.add_argument("--e-we", type=int, required=True)
    parser.add_argument("--e-sn", type=int, required=True)
    parser.add_argument("--time-step", type=int, required=True)
    parser.add_argument("--radt", type=int, required=True)

    args = parser.parse_args()

    duration = (
        args.end - args.start
    ).total_seconds()

    if duration <= 0 or duration % 60 != 0:
        parser.error("Invalid cycling interval")

    if min(args.e_we, args.e_sn) < 2:
        parser.error("Invalid grid dimensions")

    if args.time_step <= 0 or args.radt <= 0:
        parser.error("Invalid model time settings")

    if duration % args.time_step != 0:
        parser.error(
            "Cycling interval must be divisible by time step"
        )

    if args.output.exists():
        parser.error(
            f"Output already exists: {args.output}"
        )

    interval = int(duration // 60)

    text = args.template.read_text()

    updates = {
        "run_days": 0,
        "run_hours": 0,
        "run_minutes": interval,
        "run_seconds": 0,

        "start_year": args.start.year,
        "start_month": args.start.month,
        "start_day": args.start.day,
        "start_hour": args.start.hour,
        "start_minute": args.start.minute,
        "start_second": 0,

        "end_year": args.end.year,
        "end_month": args.end.month,
        "end_day": args.end.day,
        "end_hour": args.end.hour,
        "end_minute": args.end.minute,
        "end_second": 0,

        "history_interval": interval,
        "frames_per_outfile": 1,

        "cycling": ".true.",
        "restart": ".false.",

        "max_dom": 1,
        "e_we": args.e_we,
        "e_sn": args.e_sn,

        "time_step": args.time_step,
        "time_step_fract_num": 0,
        "time_step_fract_den": 1,

        "numtiles": 1,
        "nproc_x": -1,
        "nproc_y": -1,

        "parent_grid_ratio": "1, 5",
        "parent_time_step_ratio": "1, 5",

        "debug_level": 0,
        "radt": args.radt,
    }

    for name, value in updates.items():
        text = replace_parameter(text, name, value)

    # Legacy sed replacements only affect parameters
    # that already exist in the member template.

    optional_updates = {
        "fine_input_stream": 0,
        "auxhist2_interval": interval,
        "diag_print": 0,
    }

    for name, value in optional_updates.items():
        text = replace_parameter(
            text, name, value, required=False
        )

    args.output.parent.mkdir(
        parents=True, exist_ok=True
    )

    with args.output.open("x") as handle:
        handle.write(text)

    print(f"Template: {args.template}")
    print(f"Output:   {args.output}")
    print(f"Start:    {args.start}")
    print(f"End:      {args.end}")
    print(f"Interval: {interval} minutes")
    print(f"Grid:     {args.e_we} x {args.e_sn}")
    print("NAMELIST_GENERATION_SUCCESS")


if __name__ == "__main__":
    main()
