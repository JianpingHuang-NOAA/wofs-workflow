#!/bin/bash
#SBATCH --account=wofs
#SBATCH --job-name=rrfs_ic_qc
#SBATCH --partition=u1-compute
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=24G
#SBATCH --time=00:30:00
#SBATCH --output=rrfs_ic_qc_%j.log
#SBATCH --error=rrfs_ic_qc_%j.err

set -euo pipefail

: "${WPS_RUN:?}"
: "${PYTHON_BIN:?}"

export OMP_NUM_THREADS=1
export OPENBLAS_NUM_THREADS=1

"$PYTHON_BIN" - <<'PY'
import os
import csv
import numpy as np
from pathlib import Path
from netCDF4 import Dataset

root = Path(os.environ["WPS_RUN"])

fields = [
    "U", "V", "W", "T", "P", "PB", "PH", "PHB",
    "QVAPOR", "QCLOUD", "QRAIN", "QICE",
    "QSNOW", "QGRAUP", "QNRAIN", "QNICE",
    "QNDROP", "PSFC", "T2", "Q2", "U10", "V10",
    "TSK", "SMOIS", "TSLB", "SH2O",
    "SNOW", "SNOWH", "LANDMASK", "HGT"
]

results = []
summary = []
errors = []

def read(nc, name):
    a = nc[name][0]

    if np.ma.is_masked(a):
        raise ValueError(f"Masked values in {name}")

    a = np.asarray(a, dtype=np.float64)

    if not np.isfinite(a).all():
        raise ValueError(f"Nonfinite values in {name}")

    if np.max(np.abs(a)) > 1.e15:
        raise ValueError(f"Suspected fill values in {name}")

    return a

for m in range(1, 31):

    mem = f"mem{m:02d}"

    path = root / mem / "real/wrfinput_d01"

    try:

        with Dataset(path) as nc:

            if nc["Times"][0].tobytes() != b"2026-12-12_15:00:00":
                raise ValueError("Incorrect time")

            for key, size in {
                "west_east": 300,
                "south_north": 300,
                "bottom_top": 50,
                "soil_layers_stag": 9
            }.items():

                if len(nc.dimensions[key]) != size:
                    raise ValueError(key)

            for name in fields:

                a = read(nc, name)

                results.append([
                    mem, name,
                    a.min(), a.max(),
                    a.mean(), a.std()
                ])

            p = read(nc, "P") + read(nc, "PB")

            theta = read(nc, "T") + 300.0

            if np.any(p <= 0):
                raise ValueError("Nonpositive pressure")

            temp = theta * (p / 100000.0)**(287.0/1004.0)

            height = (
                read(nc, "PH") + read(nc, "PHB")
            ) / 9.81

            u10 = read(nc, "U10")
            v10 = read(nc, "V10")

            speed = np.hypot(u10, v10)

            qv = read(nc, "QVAPOR")

            nbadp = np.count_nonzero(np.diff(p, axis=0) >= 0)

            nbadh = np.count_nonzero(
                np.diff(height, axis=0) <= 0
            )

            qke = "QKE" in nc.variables

            if qke:
                read(nc, "QKE")

            pbl = getattr(nc, "BL_PBL_PHYSICS", -1)

            if nbadp or nbadh:
                errors.append(
                    (mem, "Vertical monotonicity", nbadp, nbadh)
                )

            if qv.min() < 0:
                errors.append((mem, "Negative QVAPOR"))

            summary.append([
                mem, pbl, qke,
                p.min(), p.max(),
                temp.min(), temp.max(),
                speed.mean(), speed.max(),
                qv.min(), qv.max(),
                nbadp, nbadh
            ])

            print(
                f"{mem} "
                f"PBL={pbl} "
                f"QKE={str(qke):5s} "
                f"Pmin={p.min():8.2f} "
                f"Pmax={p.max():9.2f} "
                f"Tmin={temp.min():7.2f} "
                f"Tmax={temp.max():7.2f} "
                f"WS10max={speed.max():6.2f} "
                f"BadP={nbadp} BadH={nbadh}"
            )

    except Exception as exc:

        errors.append((mem, str(exc)))

        print("[FAIL]", mem, exc)

with (root / "wrfinput_field_statistics.csv").open(
    "w", newline=""
) as f:

    writer = csv.writer(f)

    writer.writerow([
        "member", "variable", "minimum",
        "maximum", "mean", "stddev"
    ])

    writer.writerows(results)

with (root / "wrfinput_ensemble_summary.csv").open(
    "w", newline=""
) as f:

    writer = csv.writer(f)

    writer.writerow([
        "member", "pbl", "qke",
        "pmin", "pmax", "tmin", "tmax",
        "wind10_mean", "wind10_max",
        "qvmin", "qvmax",
        "pressure_errors", "height_errors"
    ])

    writer.writerows(summary)

print("\n===== Ensemble QC summary =====")

print("Members examined:", len(summary))
print("QKE members:", sum(row[2] for row in summary))
print("Reported issues:", len(errors))

for error in errors:
    print("[REVIEW]", error)

if errors or len(summary) != 30:
    raise SystemExit(1)

print("RRFSDAS_WRFINPUT_30MEM_NUMERICAL_QC_PASS")

PY
