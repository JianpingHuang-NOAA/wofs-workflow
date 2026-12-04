#!/bin/bash
#SBATCH --account=wofs
#SBATCH --partition=u1-compute
#SBATCH --qos=debug
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=4G
#SBATCH --time=00:05:00

#=======================================================================
# Generate radar reflectivity locations for WoFS additive noise.
#
# Usage:
#   prepare_grid_refl_obs.sh ANALYSIS_TIME DBZ_FILE BACKGROUND_DIR
#=======================================================================

set -euo pipefail

if [[ $# -ne 3 ]]; then
    echo "Usage: $0 ANALYSIS_TIME DBZ_FILE BACKGROUND_DIR"
    exit 1
fi

# HOMEwofs must be inherited from the submission environment.
: "${HOMEwofs:?HOMEwofs must be exported before submitting this job}"

export HOMEwofs="$(realpath -e "$HOMEwofs")"

if [[ ! -f "$HOMEwofs/ush/load_gsi_runtime_environment.sh" ]]; then
    echo "[ERROR] Invalid HOMEwofs: $HOMEwofs" >&2
    exit 1
fi

ANALYSIS_TIME="$1"
DBZ_FILE="$(realpath -e "$2")"
BACKGROUND_DIR="$(realpath -e "$3")"

[[ "$ANALYSIS_TIME" =~ ^[0-9]{12}$ ]]

DA_CYCLE_DIR="$(dirname "$BACKGROUND_DIR")"

[[ "$(basename "$DA_CYCLE_DIR")" == "$ANALYSIS_TIME" ]]

GRID_REFL_DIR="$DA_CYCLE_DIR/GRID_REFL"

set +u
source "$HOMEwofs/ush/load_gsi_runtime_environment.sh"
set -u

: "${WOFS_PYTHON:?WOFS_PYTHON is required}"

EXE="$HOMEwofs/exec/grid_refl_obs_gsi.exe"

MEAN_FILE="$BACKGROUND_DIR/wrfinput_d01.ensmean"

REFL_MIN="${REFL_MIN:-35}"
REFL_INNOV="${REFL_INNOV:-10}"

export OMP_NUM_THREADS=1
export LC_ALL=C
export TZ=UTC

ulimit -s unlimited

test -x "$EXE"
test -x "$WOFS_PYTHON"
test -s "$DBZ_FILE"
test -s "$MEAN_FILE"

exec 9>"$DA_CYCLE_DIR/.grid_refl.lock"
flock -x 9

if [[ -e "$GRID_REFL_DIR" ]]; then
    echo "[ERROR] Output already exists: $GRID_REFL_DIR"
    exit 1
fi

WORK_DIR="$(mktemp -d "$DA_CYCLE_DIR/.grid_refl.XXXXXXXX")"

echo "===== GRID_REFL configuration ====="
echo "ANALYSIS_TIME  = $ANALYSIS_TIME"
echo "DBZ_FILE       = $DBZ_FILE"
echo "MEAN_FILE      = $MEAN_FILE"
echo "REFL_MIN       = $REFL_MIN"
echo "REFL_INNOV     = $REFL_INNOV"
echo "WORK_DIR       = $WORK_DIR"
echo "GRID_REFL_DIR  = $GRID_REFL_DIR"

cd "$WORK_DIR"

ln -s "$DBZ_FILE" dbzobs.nc
ln -s "$MEAN_FILE" wrfinput_d01.ensmean

echo "===== Validate required NetCDF inputs ====="

"$WOFS_PYTHON" - <<'PY'
from netCDF4 import Dataset

with Dataset("dbzobs.nc") as ds:
    for name in ("lat", "lon", "height", "value"):
        if name not in ds.variables:
            raise RuntimeError(f"Missing radar variable: {name}")

    print("Radar observations:", len(ds.dimensions["index"]))

with Dataset("wrfinput_d01.ensmean") as ds:
    for name in ("XLAT", "XLONG", "PHB", "REFL_10CM"):
        if name not in ds.variables:
            raise RuntimeError(f"Missing WRF variable: {name}")

    for name in ("MAP_PROJ", "DX", "TRUELAT1",
                 "TRUELAT2", "STAND_LON"):
        if name not in ds.ncattrs():
            raise RuntimeError(f"Missing WRF attribute: {name}")

    print("WRF grid:",
          len(ds.dimensions["west_east"]),
          len(ds.dimensions["south_north"]),
          len(ds.dimensions["bottom_top"]))
PY

echo "===== Execute radar reflectivity gridding ====="

srun --mpi=pmi2 --ntasks=1 --cpus-per-task=1 \
    "$EXE" \
    dbzobs.nc \
    "$REFL_MIN" \
    "$REFL_INNOV" \
    wrfinput_d01.ensmean \
    > grid_refl.log 2> grid_refl.err

if grep -qi 'YOU SCREWED UP' grid_refl.log grid_refl.err; then
    echo "[ERROR] Legacy NetCDF error detected"
    exit 1
fi

grep -q 'Ending grid_refl' grid_refl.log

# An empty file is valid when no locations meet the thresholds.
test -f refl_obs.txt

echo "===== Validate and publish reflectivity locations ====="

"$WOFS_PYTHON" - \
    "$ANALYSIS_TIME" \
    "$DBZ_FILE" \
    "$MEAN_FILE" \
    "$REFL_MIN" \
    "$REFL_INNOV" <<'PY'

import sys
import json
import math
from netCDF4 import Dataset

analysis_time, dbz_file, mean_file, refl_min, refl_innov = sys.argv[1:]

refl_min = float(refl_min)
refl_innov = float(refl_innov)

with Dataset(mean_file) as ds:
    nx = len(ds.dimensions["west_east"])
    ny = len(ds.dimensions["south_north"])
    nz = len(ds.dimensions["bottom_top"])

locations = set()

with open("refl_obs.txt") as f:
    for lineno, line in enumerate(f, 1):
        fields = line.split()

        if len(fields) != 4:
            raise RuntimeError(f"Invalid record at line {lineno}")

        i, j, k = map(int, fields[:3])
        dbz = float(fields[3])

        if not (1 <= i <= nx and
                1 <= j <= ny and
                1 <= k <= nz):
            raise RuntimeError(f"Invalid grid index at line {lineno}")

        if not math.isfinite(dbz) or dbz <= refl_min:
            raise RuntimeError(f"Invalid reflectivity at line {lineno}")

        if (i, j, k) in locations:
            raise RuntimeError(f"Duplicate grid point at line {lineno}")

        locations.add((i, j, k))

receipt = {
    "status": "GRID_REFL_COMPLETE",
    "analysis_time": analysis_time,
    "radar_source": dbz_file,
    "background_mean": mean_file,
    "reflectivity_threshold_dbz": refl_min,
    "innovation_threshold_dbz": refl_innov,
    "grid_dimensions": [nx, ny, nz],
    "noise_locations": len(locations),
    "additive_noise_required": bool(locations),
    "scientific_validation_complete": False
}

with open("grid_refl_complete.json", "w") as f:
    json.dump(receipt, f, indent=2)
    f.write("\n")

print("Additive noise locations:", len(locations))
print(json.dumps(receipt, indent=2))
PY

# Remove only the temporary input links.
unlink dbzobs.nc
unlink wrfinput_d01.ensmean

chmod 2755 "$WORK_DIR"

cd "$DA_CYCLE_DIR"

mv -nT "$WORK_DIR" "$GRID_REFL_DIR"

test ! -e "$WORK_DIR"
test -f "$GRID_REFL_DIR/grid_refl_complete.json"

echo "GRID_REFL_DIR=$GRID_REFL_DIR"
echo "GRID_REFL_SUCCESS"
