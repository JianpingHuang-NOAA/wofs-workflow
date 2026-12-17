#!/usr/bin/env python3
#=======================================================================
# Purpose:
#   Generate a member-specific WRF cycling or forecast namelist.
#
#   Preserve original WoFS physics and dynamics while updating
#   integration times, grid dimensions and runtime settings.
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


def apply_time_step_policy(text, policy, time_step):
    if policy == "template":
        return text

    lines = text.splitlines(keepends=True)
    starts = [i for i, line in enumerate(lines)
              if re.fullmatch(r"[ \t]*&domains[ \t]*(?:!.*)?", line.rstrip("\r\n"), re.I)]
    if len(starts) != 1:
        raise ValueError("Expected one &domains group")
    start = starts[0]
    end = next(i for i in range(start + 1, len(lines))
               if re.fullmatch(r"[ \t]*/[ \t]*(?:!.*)?", lines[i].rstrip("\r\n")))
    group = "".join(lines[start+1:end])
    settings = {"use_adaptive_time_step": ".false."}
    if policy == "legacy":
        if not 2 <= time_step <= 20:
            raise ValueError("Legacy adaptive mode requires time_step between 2 and 20")
        settings = {
            "use_adaptive_time_step": ".true.",
            "step_to_output_time": ".true.",
            "max_step_increase_pct": 5,
            "starting_time_step": time_step,
            "max_time_step": 20,
            "min_time_step": 2,
        }
    for name, value in settings.items():
        pattern = rf"(?im)^[ \t]*{name}[ \t]*=[^\n]*$"
        if re.search(pattern, group):
            group = replace_parameter(group, name, value)
        else:
            group += f" {name} = {value},\n"
    return "".join(lines[:start+1]) + group + "".join(lines[end:])


def main():

    parser = argparse.ArgumentParser(
        description="Generate WoFS WRF runtime namelist"
    )

    parser.add_argument(
        "--mode",
        choices=("cycling", "forecast"),
        required=True
    )

    parser.add_argument("--template", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)

    parser.add_argument("--start", type=parse_time, required=True)
    parser.add_argument("--end", type=parse_time, required=True)

    parser.add_argument("--e-we", type=int, required=True)
    parser.add_argument("--e-sn", type=int, required=True)
    parser.add_argument("--time-step", type=int, required=True)
    parser.add_argument("--radt", type=int, required=True)

    parser.add_argument(
        "--history-interval",
        type=int,
        required=True
    )

    parser.add_argument(
        "--frames-per-outfile",
        type=int,
        default=1
    )

    parser.add_argument(
        "--auxhist2-interval",
        type=int,
        default=None
    )

    parser.add_argument(
        "--adaptive-time-step",
        choices=("legacy", "fixed", "template"),
        default=None,
        help="Default: legacy for cycling; template for forecast"
    )

    args = parser.parse_args()
    policy = args.adaptive_time_step or (
        "legacy" if args.mode == "cycling" else "template"
    )

    duration = (
        args.end - args.start
    ).total_seconds()

    if duration <= 0 or duration % 60 != 0:
        parser.error("Invalid integration interval")

    if min(args.e_we, args.e_sn) < 2:
        parser.error("Invalid grid dimensions")

    if args.time_step <= 0 or args.radt <= 0:
        parser.error("Invalid model time settings")

    if duration % args.time_step != 0:
        parser.error(
            "Integration interval must be divisible by time step"
        )

    if args.output.exists():
        parser.error(
            f"Output already exists: {args.output}"
        )

    interval = int(duration // 60)

    if args.history_interval <= 0:
        parser.error("Invalid history interval")

    if args.frames_per_outfile <= 0:
        parser.error("Invalid frames per output file")

    if interval % args.history_interval != 0:
        parser.error(
            "Integration duration must be divisible "
            "by history interval"
        )

    if args.history_interval * 60 % args.time_step != 0:
        parser.error(
            "History interval must be divisible by time step"
        )

    if args.auxhist2_interval is not None:
        if args.auxhist2_interval < 0:
            parser.error("Invalid auxhist2 interval")

    if args.mode == "cycling":
        if args.history_interval != interval:
            parser.error(
                "Cycling history interval must equal "
                "integration duration"
            )

        if args.frames_per_outfile != 1:
            parser.error(
                "Cycling requires one frame per output file"
            )

    run_days, remaining = divmod(interval, 1440)
    run_hours, run_minutes = divmod(remaining, 60)

    cycling_flag = (
        ".true."  # Historical WoFS forecast also uses cycling mode.
    )

    text = args.template.read_text()

    updates = {
        "run_days": run_days,
        "run_hours": run_hours,
        "run_minutes": run_minutes,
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

        "history_interval": args.history_interval,
        "frames_per_outfile": args.frames_per_outfile,

        "cycling": cycling_flag,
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

    if args.mode == "forecast":
        # Preserve the legacy run_minutes representation and two-domain arrays.
        updates.update(run_days=0, run_hours=0, run_minutes=interval,
                       e_we=f"{args.e_we}, 1", e_sn=f"{args.e_sn}, 1")
        for name in ("start_year", "start_month", "start_day", "start_hour",
                     "start_minute", "start_second", "end_year", "end_month",
                     "end_day", "end_hour", "end_minute", "end_second",
                     "frames_per_outfile"):
            updates[name] = f"2*{updates[name]}"
    for name, value in updates.items():
        text = replace_parameter(text, name, value)

    # Legacy sed replacements only affect parameters
    # that already exist in the member template.

    optional_updates = {
        "fine_input_stream": 0,
        "diag_print": 0,
    }

    if args.mode == "forecast":
        optional_updates.update(fine_input_stream="2*0", reset_interval1=5,
                                prec_acc_dt=5, ishallow=0,
                                i_parent_start="1, 1", j_parent_start="1, 1")
    if args.auxhist2_interval is not None:
        optional_updates["auxhist2_interval"] = (
            args.auxhist2_interval
        )
    elif args.mode == "cycling":
        optional_updates["auxhist2_interval"] = interval

    for name, value in optional_updates.items():
        text = replace_parameter(
            text, name, value, required=False
        )

    text = apply_time_step_policy(text, policy, args.time_step)

    args.output.parent.mkdir(
        parents=True, exist_ok=True
    )

    with args.output.open("x") as handle:
        handle.write(text)

    print(f"Mode:     {args.mode}")
    print(f"Template: {args.template}")
    print(f"Output:   {args.output}")
    print(f"Start:    {args.start}")
    print(f"End:      {args.end}")
    print(f"Duration: {interval} minutes")
    print(f"Time step: {args.time_step} seconds")
    print(f"History interval: {args.history_interval} minutes")
    print(f"Frames per outfile: {args.frames_per_outfile}")
    print(f"Cycling: {cycling_flag}")
    print(f"Grid:     {args.e_we} x {args.e_sn}")
    print(f"Time step policy: {policy}")
    print("NAMELIST_GENERATION_SUCCESS")


if __name__ == "__main__":
    main()
