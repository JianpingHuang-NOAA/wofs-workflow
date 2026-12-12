#!/usr/bin/env python3
"""Read WoFS DA runtime configuration and calculate cycle schedules."""

import argparse
import json
import re
import shlex

from datetime import datetime, timedelta
from pathlib import Path


def read_config(filename):

    config = {}

    for lineno, raw in enumerate(
        Path(filename).read_text().splitlines(), 1
    ):

        line = raw.strip()

        if not line or line.startswith("#"):
            continue

        match = re.fullmatch(
            r"export\s+([A-Za-z_][A-Za-z0-9_]*)='([^']*)'",
            line
        )

        if match is None:
            raise ValueError(
                f"Unsupported configuration syntax at line {lineno}"
            )

        name, value = match.groups()

        if name in config:
            raise ValueError(
                f"Duplicate configuration variable: {name}"
            )

        config[name] = value

    return config


def parse_time(value):

    if len(value) == 10:
        value += "00"

    if not re.fullmatch(r"[0-9]{12}", value):
        raise ValueError(f"Invalid cycle time: {value}")

    return datetime.strptime(value, "%Y%m%d%H%M")


def format_time(value):

    return value.strftime("%Y%m%d%H%M")


def get_schedule(config, start=None, end=None):

    first = parse_time(config["DA_START_CDATE"])
    last = parse_time(config["DA_END_CDATE"])

    interval = int(config["cycleinterval"])

    if interval <= 0:
        raise ValueError("cycleinterval must be positive")

    step = timedelta(minutes=interval)

    if last < first:
        raise ValueError("Invalid configured DA period")

    if (last - first) % step:
        raise ValueError("Configured end time is off-cycle")

    start = parse_time(start) if start else first
    end = parse_time(end) if end else last

    if not first <= start <= end <= last:
        raise ValueError("Requested period outside DA schedule")

    for value in (start, end):
        if (value - first) % step:
            raise ValueError("Requested time is off-cycle")

    cycles = []

    current = start

    while current <= end:

        next_time = current + step

        cycles.append({
            "analysis_time": format_time(current),
            "first_cycle": current == first,
            "final_cycle": current == last,
            "previous_analysis_time": (
                format_time(current - step)
                if current > first else None
            ),
            "next_analysis_time": (
                format_time(next_time)
                if next_time <= last else None
            )
        })

        current += step

    return cycles


def main():

    parser = argparse.ArgumentParser()

    parser.add_argument("config")

    parser.add_argument(
        "--format",
        choices=("json", "shell", "schedule", "times"),
        default="json"
    )

    parser.add_argument("--keys", nargs="+")
    parser.add_argument("--start")
    parser.add_argument("--end")

    args = parser.parse_args()

    config = read_config(args.config)

    method = config.get(
        "DA_BACKGROUND_MEAN_METHOD", "FORTRAN"
    ).upper()

    if method not in (
        "FORTRAN", "LEGACY_NCO", "NCO_EQUAL_WEIGHT"
    ):
        raise ValueError(
            f"Invalid DA_BACKGROUND_MEAN_METHOD: {method}"
        )

    config["DA_BACKGROUND_MEAN_METHOD"] = method

    required = (
        "HOMEwofs",
        "region",
        "DATAROOT",
        "DA_COM_DIR",
        "DA_START_CDATE",
        "DA_END_CDATE",
        "cycleinterval",
        "ENS_SIZE",
        "PRIOR_INF"
    )

    for key in required:

        if not config.get(key):
            raise ValueError(
                f"Missing configuration variable: {key}"
            )

    if int(config["ENS_SIZE"]) <= 0:
        raise ValueError("ENS_SIZE must be positive")

    if config["PRIOR_INF"] not in ("0", "1"):
        raise ValueError("Invalid PRIOR_INF")

    if args.format in ("schedule", "times"):

        cycles = get_schedule(
            config,
            args.start,
            args.end
        )

        if args.format == "schedule":
            print(json.dumps(cycles, indent=2))
        else:
            for cycle in cycles:
                print(cycle["analysis_time"])

        return

    if args.keys:

        selected = {
            key: config[key]
            for key in args.keys
        }

    else:

        selected = config

    if args.format == "shell":

        if not args.keys:
            parser.error("--format shell requires --keys")

        for key, value in selected.items():
            print(f"export {key}={shlex.quote(value)}")

    else:

        print(json.dumps(selected, indent=2))


if __name__ == "__main__":
    main()
