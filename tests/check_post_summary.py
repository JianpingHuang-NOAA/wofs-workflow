#!/usr/bin/env python3
"""Validate WoFS ensemble summary products."""

import argparse
import csv
import json
from datetime import datetime, timedelta
from pathlib import Path

import numpy as np
from netCDF4 import Dataset


def main():

    parser = argparse.ArgumentParser()

    parser.add_argument("--directory", required=True)
    parser.add_argument("--cycle", required=True)
    parser.add_argument("--expected", type=int, required=True)
    parser.add_argument("--output", required=True)

    args = parser.parse_args()

    root = Path(args.directory)
    output = Path(args.output)
    output.mkdir(parents=True, exist_ok=True)

    init = datetime.strptime(args.cycle, "%Y%m%d%H%M")

    files = sorted(root.glob("wofs_ALL_*.nc"))

    errors = []
    warnings = []
    rows = []
    reference_schema = None

    if len(files) != args.expected:
        errors.append(
            f"Expected {args.expected} files, found {len(files)}"
        )

    required_dims = {
        "ne": 18,
        "lat": 300,
        "lon": 300,
        "nz": 50,
        "ny": 20,
        "nx": 20,
        "NY": 300,
        "NX": 300,
    }

    # Broad diagnostic ranges, not final scientific thresholds.
    ranges = {
        "psfc": (500, 1100),
        "mslp": (850, 1100),
        "qv_2": (0, 0.05),
        "comp_dz": (-40, 100),
        "cape_sfc": (0, 12000),
        "cape_ml": (0, 12000),
        "cape_mu": (0, 12000),
        "cape_dd": (0, 12000),
        "cin_sfc": (-3000, 0),
        "cin_ml": (-3000, 0),
        "cin_mu": (-3000, 0),
        "rain": (0, 10),
        "hail": (0, 15),
        "hailcast": (0, 15),
        "pw": (0, 6),
        "temperature_snd": (-110, 60),
        "pressure_snd": (0, 1100),
    }

    for index in range(args.expected):

        valid = init + timedelta(minutes=5 * index)

        filename = (
            f"wofs_ALL_{index:02d}_"
            f"{init:%Y%m%d_%H%M}_"
            f"{valid:%H%M}.nc"
        )

        path = root / filename

        if not path.is_file():
            errors.append(f"Missing file: {filename}")
            continue

        try:

            with Dataset(path) as ds:

                for name, size in required_dims.items():

                    if (
                        name not in ds.dimensions
                        or len(ds.dimensions[name]) != size
                    ):
                        errors.append(
                            f"{filename}: invalid dimension {name}"
                        )

                schema = {
                    name: (
                        str(var.dtype),
                        var.dimensions,
                        var.shape,
                    )
                    for name, var in ds.variables.items()
                }

                if reference_schema is None:
                    reference_schema = schema

                elif schema != reference_schema:
                    errors.append(
                        f"{filename}: inconsistent variable schema"
                    )

                for name in ranges:

                    if name not in ds.variables:
                        errors.append(
                            f"{filename}: missing variable {name}"
                        )

                for name, var in ds.variables.items():

                    if np.dtype(var.dtype).kind not in "iuf":
                        continue

                    data = np.ma.asarray(var[:])

                    mask = np.ma.getmaskarray(data)
                    a = np.asarray(data.data)

                    nan = np.isnan(a)
                    inf = np.isinf(a)

                    finite = np.isfinite(a) & ~mask
                    values = a[finite]

                    nmask = int(mask.sum())
                    nnan = int((nan & ~mask).sum())
                    ninf = int((inf & ~mask).sum())

                    if values.size:

                        vmin = float(values.min())
                        vmax = float(values.max())
                        mean = float(
                            values.mean(dtype=np.float64)
                        )

                    else:
                        vmin = vmax = mean = None

                    outside = 0

                    if name in ranges and values.size:

                        lower, upper = ranges[name]

                        outside = int(
                            np.count_nonzero(
                                (values < lower)
                                | (values > upper)
                            )
                        )

                    if ninf:
                        errors.append(
                            f"{filename}: {name}: Inf={ninf}"
                        )

                    if nnan or nmask:
                        warnings.append(
                            f"{filename}: {name}: "
                            f"NaN={nnan}, masked={nmask}"
                        )

                    if not values.size:
                        warnings.append(
                            f"{filename}: {name}: no finite values"
                        )

                    if outside:
                        warnings.append(
                            f"{filename}: {name}: "
                            f"outside diagnostic range={outside}"
                        )

                    rows.append({
                        "file": filename,
                        "forecast_min": index * 5,
                        "variable": name,
                        "units": getattr(var, "units", ""),
                        "shape": str(a.shape),
                        "size": int(a.size),
                        "finite": int(values.size),
                        "masked": nmask,
                        "nan": nnan,
                        "inf": ninf,
                        "minimum": vmin,
                        "maximum": vmax,
                        "mean": mean,
                        "outside_range": outside,
                    })

            print(
                f"[CHECKED] {index + 1}/{args.expected} "
                f"{filename}",
                flush=True,
            )

        except Exception as exc:

            errors.append(f"{filename}: {exc}")

    csv_path = output / "variable_statistics.csv"

    if rows:

        with csv_path.open("w", newline="") as f:

            writer = csv.DictWriter(
                f, fieldnames=list(rows[0])
            )

            writer.writeheader()
            writer.writerows(rows)

    summary = {
        "cycle": args.cycle,
        "expected_files": args.expected,
        "actual_files": len(files),
        "variable_checks": len(rows),
        "total_nan": sum(r["nan"] for r in rows),
        "total_inf": sum(r["inf"] for r in rows),
        "total_masked": sum(r["masked"] for r in rows),
        "total_outside_range": sum(
            r["outside_range"] for r in rows
        ),
        "error_count": len(errors),
        "warning_count": len(warnings),
        "errors": errors,
        "warnings": warnings,
    }

    (output / "qc_summary.json").write_text(
        json.dumps(summary, indent=2) + "\n"
    )

    (output / "errors.txt").write_text(
        "\n".join(errors) + "\n"
    )

    (output / "warnings.txt").write_text(
        "\n".join(warnings) + "\n"
    )

    for key, value in summary.items():

        if key not in ("errors", "warnings"):
            print(f"{key}: {value}")

    if errors:
        print("POST_SUMMARY_QC_FAIL")
        return 1

    if warnings:
        print("POST_SUMMARY_QC_REVIEW_REQUIRED")
        return 2

    print("POST_SUMMARY_QC_PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
