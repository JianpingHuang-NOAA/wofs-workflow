#!/usr/bin/env python3
"""Resolve a forecast initialization and its runtime settings."""
import argparse
import os
import shlex
from datetime import timedelta
from pathlib import Path
from read_da_runtime_config import read_config, parse_time, format_time, get_schedule
from da_resource_config import sbatch_arguments

def scheduled_cycles(cfg):
    spinup = int(cfg.get("FCST_SPINUP_MINUTES", "120"))

    if spinup < 0:
        raise ValueError("Invalid forecast spin-up")

    first = parse_time(
        cfg["DA_START_CDATE"]
    ) + timedelta(minutes=spinup)

    return [
        row["analysis_time"]
        for row in get_schedule(cfg)
        if parse_time(row["analysis_time"]) >= first
        and parse_time(row["analysis_time"]).minute in (0, 30)
    ]


def resolve(cfg, cycle, development=False):
    start = parse_time(cycle)
    if start.minute not in (0, 30) or len(cycle) != 12:
        raise ValueError("Forecast initialization must be YYYYMMDDHHMM at :00 or :30")
    get_schedule(cfg, cycle, cycle)

    if not development and cycle not in scheduled_cycles(cfg):
        raise ValueError(
            "Forecast initialization outside production schedule"
        )
    size = int(cfg["FCST_SIZE"])
    if not 1 <= size <= int(cfg["ENS_SIZE"]):
        raise ValueError("Invalid FCST_SIZE")
    duration = int(cfg.get("FCST_MINUTES_00" if start.minute == 0 else "FCST_MINUTES_30",
                           "360" if start.minute == 0 else "180"))
    if duration <= 0:
        raise ValueError("Invalid forecast duration")
    return dict(WRF_START_TIME=cycle, WRF_END_TIME=format_time(start + timedelta(minutes=duration)),
                WRF_HISTORY_INTERVAL=str(duration), FCST_SIZE=str(size),
                WRF_TIME_STEP=cfg.get("ts", "15"))

def main():
    p = argparse.ArgumentParser()
    p.add_argument("config", type=Path)
    p.add_argument("cycle", nargs="?")
    p.add_argument("--schedule", action="store_true")
    p.add_argument("--resources", action="store_true")
    a = p.parse_args()
    cfg = read_config(a.config)
    if Path(cfg["HOMEwofs"]).resolve() != Path(__file__).resolve().parents[1]:
        p.error("Configuration belongs to another checkout")
    if a.schedule:
        if a.cycle or a.resources:
            p.error(
                "--schedule cannot be combined with cycle or --resources"
            )

        for cycle in scheduled_cycles(cfg):
            settings = resolve(cfg, cycle)

            print(
                cycle,
                settings["WRF_END_TIME"],
                settings["WRF_HISTORY_INTERVAL"]
            )

        return

    if not a.cycle:
        p.error(
            "cycle is required unless --schedule is specified"
        )

    values = resolve(
        cfg,
        a.cycle,
        development=(
            os.environ.get("WRF_FORECAST_DEVELOPMENT") == "YES"
        )
    )
    if a.resources:
        if a.cycle.endswith("00") and "WRF_FCORES" in cfg:
            cfg["DA_WRF_FORECAST_NTASKS"] = cfg["WRF_FCORES"]
        if a.cycle.endswith("30"):
            cfg["DA_WRF_FORECAST_NTASKS"] = cfg.get("FCST_NTASKS_30", "72")
        for arg in sbatch_arguments(cfg, "wrf_forecast"):
            print(arg)
    else:
        for key in ("DATAROOT", "CDATE", "region", "DA_COM_DIR", "FCST_COM_DIR",
                    "REAL_BC_COM_DIR", "ENS_SIZE", "HRRRE_BCS", "NLONS", "NLATS", "NLEVS", "radt1"):
            values[key] = cfg[key]
        for key, value in values.items():
            print(f"export {key}={shlex.quote(value)}")
if __name__ == "__main__":
    main()
