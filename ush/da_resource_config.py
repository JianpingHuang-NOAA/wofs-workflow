#!/usr/bin/env python3

"""Validate and resolve centralized WoFS DA resources."""

import re
import sys
from pathlib import Path

STAGES = {
    "controller": "CONTROLLER",
    "background_mean": "MEAN",
    "init_inf": "INIT_INF",
    "prior_inf": "PRIOR_INF",
    "gsi_observer": "GSI",
    "enkf": "ENKF",
    "grid_refl": "GRID_REFL",
    "wrf_cycling": "WRF_CYCLING",
    "wrf_forecast": "WRF_FORECAST",
}


def positive_int(value, label):
    if not re.fullmatch(r"[1-9][0-9]*", str(value)):
        raise ValueError(f"Invalid {label}: {value}")
    return int(value)


def validate(stage, resource, ensemble_size):

    nodes = positive_int(resource["nodes"], "nodes")

    tasks = positive_int(resource["ntasks"], "ntasks")

    cpus = positive_int(
        resource["cpus_per_task"], "cpus_per_task"
    )

    expected = {
        "controller": 1,
        "background_mean": ensemble_size + 1,
        "init_inf": ensemble_size,
        "prior_inf": ensemble_size,
        "grid_refl": 1,
    }

    if stage in expected and tasks != expected[stage]:
        raise ValueError(
            f"{stage}: requires {expected[stage]} MPI tasks"
        )

    if stage not in ("gsi_observer", "enkf") and cpus != 1:
        raise ValueError(f"{stage}: requires cpus_per_task=1")

    if stage in ("controller", "grid_refl") and nodes != 1:
        raise ValueError(f"{stage}: requires nodes=1")

    memory_keys = [
        key for key in ("memory", "memory_per_cpu")
        if key in resource
    ]

    if len(memory_keys) != 1:
        raise ValueError(
            f"{stage}: specify exactly one memory mode"
        )

    memory_key = memory_keys[0]

    required_memory_key = (
        "memory_per_cpu"
        if stage in ("wrf_cycling", "wrf_forecast")
        else "memory"
    )

    if memory_key != required_memory_key:
        raise ValueError(
            f"{stage}: requires {required_memory_key}"
        )

    memory = str(resource[memory_key])

    if not re.fullmatch(r"[1-9][0-9]*[KMGTP]?", memory):
        raise ValueError(f"{stage}: invalid memory")

    walltime = str(resource["walltime"])

    if not re.fullmatch(
        r"[0-9]{2,3}:[0-5][0-9]:[0-5][0-9]",
        walltime
    ):
        raise ValueError(f"{stage}: invalid walltime")

    if all(int(part) == 0 for part in walltime.split(":")):
        raise ValueError(f"{stage}: zero walltime")

    return {
        "NODES": str(nodes),
        "NTASKS": str(tasks),
        "CPUS_PER_TASK": str(cpus),
        "MEM_PER_CPU" if memory_key == "memory_per_cpu"
        else "MEMORY": memory,
        "WALLTIME": walltime,
    }


def resolve_resources(config, ensemble_size):

    ensemble_size = positive_int(
        ensemble_size, "ENS_SIZE"
    )

    if set(config) != set(STAGES):
        raise ValueError("Missing or unknown DA resource stages")

    result = {}

    for stage, prefix in STAGES.items():

        resource = dict(config[stage])

        tasks = resource["ntasks"]

        if tasks == "ensemble_size":
            resource["ntasks"] = ensemble_size

        elif tasks == "ensemble_plus_one":
            resource["ntasks"] = ensemble_size + 1

        resolved = validate(
            stage, resource, ensemble_size
        )

        for key, value in resolved.items():
            result[f"DA_{prefix}_{key}"] = value

    return result


def sbatch_arguments(values, stage):

    if stage in ("background_prep_first", "background_prep_later"):
        stages = (["background_mean", "init_inf", "prior_inf"] if stage.endswith("first")
                  else ["background_mean", "prior_inf", "background_mean", "grid_refl"])
        resources = [dict(arg[2:].split("=", 1) for arg in sbatch_arguments(values, item))
                     for item in stages]
        def memory_bytes(value):
            match = re.fullmatch(r"([1-9][0-9]*)([KMGTP]?)", value)
            return int(match[1]) * 1024 ** ("KMGTP".index(match[2]) + 1 if match[2] else 2)
        def seconds(value):
            h, m, s = map(int, value.split(":"))
            return h * 3600 + m * 60 + s
        duration = sum(seconds(r["time"]) for r in resources)
        memory = max((r["mem"] for r in resources), key=memory_bytes)
        return [f"--nodes={max(int(r['nodes']) for r in resources)}",
                f"--ntasks={max(int(r['ntasks']) for r in resources)}",
                "--cpus-per-task=1", f"--mem={memory}",
                f"--time={duration//3600:02d}:{duration//60%60:02d}:{duration%60:02d}"]


    if stage == "inflated_mean":
        stage = "background_mean"

    prefix = f"DA_{STAGES[stage]}_"

    def get(key):
        return values[prefix + key]

    resource = {
        "nodes": get("NODES"),
        "ntasks": get("NTASKS"),
        "cpus_per_task": get("CPUS_PER_TASK"),
        "walltime": get("WALLTIME"),
    }

    for suffix, key in (
        ("MEMORY", "memory"),
        ("MEM_PER_CPU", "memory_per_cpu"),
    ):
        if prefix + suffix in values:
            resource[key] = get(suffix)

    resolved = validate(
        stage, resource, int(values["ENS_SIZE"])
    )

    args = [
        "--nodes=" + resolved["NODES"],
        "--ntasks=" + resolved["NTASKS"],
        "--cpus-per-task=" + resolved["CPUS_PER_TASK"],
        "--time=" + resolved["WALLTIME"],
    ]

    if "MEMORY" in resolved:
        args.append("--mem=" + resolved["MEMORY"])
    else:
        args.append(
            "--mem-per-cpu=" + resolved["MEM_PER_CPU"]
        )

    return args


def main():

    from read_domain_runtime_config import read_domain_config

    if len(sys.argv) != 3:
        raise SystemExit(
            "Usage: da_resource_config.py CONFIG STAGE"
        )

    values = read_domain_config(Path(sys.argv[1]))

    home = Path(__file__).resolve().parents[1]

    if Path(values["HOMEwofs"]).resolve() != home:
        raise SystemExit(
            "Runtime configuration belongs to another checkout"
        )

    for arg in sbatch_arguments(values, sys.argv[2]):
        print(arg)


if __name__ == "__main__":
    main()
