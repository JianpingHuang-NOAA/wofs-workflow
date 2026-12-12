#!/bin/bash
#=======================================================================
# Apply radar-based additive noise to a private WRF member IC.
#
# Usage:
#   apply_additive_noise.sh GRID_REFL_DIR MEMBER ANALYSIS_TIME
#
# Must be called from an allocated Slurm job.
#=======================================================================

set -euo pipefail

if [[ $# -ne 3 ]]; then
    echo "Usage: $0 GRID_REFL_DIR MEMBER ANALYSIS_TIME"
    exit 1
fi

: "${HOMEwofs:?}"
: "${DATA:?}"
: "${WOFS_PYTHON:?}"
: "${ENS_SIZE:?}"
: "${SLURM_JOB_ID:?}"

GRID_REFL_DIR="$(realpath -e "$1")"
MEMBER="$2"
ANALYSIS_TIME="$3"

[[ "$MEMBER" =~ ^[0-9]{1,3}$ ]]
[[ "$ANALYSIS_TIME" =~ ^[0-9]{12}$ ]]

MEMBER=$((10#$MEMBER))

(( MEMBER >= 1 && MEMBER <= ENS_SIZE ))

EXE="${EXECwofs:-$HOMEwofs/exec}/add_pert_where_high_refl.exe"

REFL_FILE="$GRID_REFL_DIR/refl_obs.txt"
RECEIPT="$GRID_REFL_DIR/grid_refl_complete.json"

test -x "$EXE"
test -f "$REFL_FILE"
test -s "$RECEIPT"

cd "$DATA"

test -s wrfinput_d01
test -w wrfinput_d01
test ! -L wrfinput_d01

if [[ -e refl_obs.txt || -e addnoise.output || \
      -e addnoise.err || -e additive_noise_complete.json ]]; then
    echo "[ERROR] Existing additive noise runtime files"
    exit 1
fi

# Preserve legacy physical parameters.
lh="${lh:-9000}"
lv="${lv:-3000}"

u_sd="${u_sd:-0.50}"
v_sd="${v_sd:-0.50}"
w_sd="${w_sd:-0.0}"

t_sd="${t_sd:-0.50}"
td_sd="${td_sd:-0.50}"
qv_sd="${qv_sd:-0.0}"

# Validate receipt, grid indices and reproducible random seed.
read -r NLOC ISEED < <(
    "$WOFS_PYTHON" - \
        "$RECEIPT" \
        "$REFL_FILE" \
        "$ANALYSIS_TIME" \
        "$MEMBER" \
        "$ENS_SIZE" <<'PY'
import sys
import os
import json
import math
from datetime import datetime, timezone
from netCDF4 import Dataset

receipt, refl_file, analysis_time, member, ens_size = sys.argv[1:]

member = int(member)
ens_size = int(ens_size)

with open(receipt) as f:
    info = json.load(f)

if info["status"] != "GRID_REFL_COMPLETE":
    raise RuntimeError("GRID_REFL is not complete")

if info["analysis_time"] != analysis_time:
    raise RuntimeError("GRID_REFL analysis time mismatch")

with Dataset("wrfinput_d01") as ds:
    nx = len(ds.dimensions["west_east"])
    ny = len(ds.dimensions["south_north"])
    nz = len(ds.dimensions["bottom_top"])

if info["grid_dimensions"] != [nx, ny, nz]:
    raise RuntimeError("GRID_REFL grid mismatch")

locations = set()

with open(refl_file) as f:
    for line in f:
        fields = line.split()

        if len(fields) != 4:
            raise RuntimeError("Invalid reflectivity record")

        i, j, k = map(int, fields[:3])
        dbz = float(fields[3])

        if not (1 <= i <= nx and
                1 <= j <= ny and
                1 <= k <= nz):
            raise RuntimeError("Invalid grid indices")

        if not math.isfinite(dbz):
            raise RuntimeError("Invalid reflectivity")

        if (i, j, k) in locations:
            raise RuntimeError("Duplicate reflectivity location")

        locations.add((i, j, k))

nloc = len(locations)

if nloc != info["noise_locations"]:
    raise RuntimeError("GRID_REFL location count mismatch")

if bool(nloc) != info["additive_noise_required"]:
    raise RuntimeError("GRID_REFL noise flag mismatch")

# Deterministic positive seed, distinct across members
# and cycle times for the current fixed ensemble size.
dt = datetime.strptime(
    analysis_time, "%Y%m%d%H%M"
).replace(tzinfo=timezone.utc)

epoch = datetime(2020, 1, 1, tzinfo=timezone.utc)

minutes = int((dt - epoch).total_seconds() // 60)

seed = minutes * ens_size + member

# Optional explicit seed for controlled reproducibility experiments.
# The normal per-cycle/per-member policy remains the default.
requested_seed = os.environ.get("WRF_ADDITIVE_NOISE_SEED", "")
if requested_seed:
    if not requested_seed.isascii() or not requested_seed.isdecimal():
        raise RuntimeError("WRF_ADDITIVE_NOISE_SEED must be a positive integer")
    seed = int(requested_seed)

if not 1 <= seed <= 2147483647:
    raise RuntimeError("Random seed outside integer range")

print(nloc, seed)
PY
)

echo "===== Additive noise configuration ====="
echo "MEMBER        = $MEMBER"
echo "ANALYSIS_TIME = $ANALYSIS_TIME"
echo "LOCATIONS     = $NLOC"
echo "ISEED         = $ISEED"
echo "lh            = $lh"
echo "lv            = $lv"
echo "u_sd          = $u_sd"
echo "v_sd          = $v_sd"
echo "w_sd          = $w_sd"
echo "t_sd          = $t_sd"
echo "td_sd         = $td_sd"
echo "qv_sd         = $qv_sd"

cp -L "$REFL_FILE" refl_obs.txt

export OMP_NUM_THREADS=1
export LC_ALL=C
export TZ=UTC

ulimit -s unlimited

if (( NLOC == 0 )); then

    echo "No qualifying reflectivity locations"
    echo "ADDITIVE_NOISE_SKIPPED"

    STATUS="NO_NOISE_REQUIRED"

else

    echo "===== Execute additive noise ====="

    srun --mpi="${WRF_MPI_TYPE:-pmi2}" \
        --ntasks=1 \
        --cpus-per-task=1 \
        "$EXE" \
        refl_obs.txt \
        wrfinput_d01 \
        "$lh" "$lv" \
        "$u_sd" "$v_sd" "$w_sd" \
        "$t_sd" "$td_sd" "$qv_sd" \
        "$ISEED" \
        > addnoise.output 2> addnoise.err

    grep -q 'FINISHED ADDITIVE NOISE' addnoise.output

    STATUS="ADDITIVE_NOISE_COMPLETE"

fi

# Confirm the modified IC is readable and finite.
"$WOFS_PYTHON" - \
    "$STATUS" "$ANALYSIS_TIME" "$MEMBER" \
    "$NLOC" "$ISEED" "$GRID_REFL_DIR" \
    "$lh" "$lv" \
    "$u_sd" "$v_sd" "$w_sd" \
    "$t_sd" "$td_sd" "$qv_sd" <<'PY'

import sys
import json
import numpy as np
from datetime import datetime
from netCDF4 import Dataset, chartostring

(status, analysis_time, member,
 nloc, seed, grid_refl_dir,
 lh, lv, u_sd, v_sd, w_sd,
 t_sd, td_sd, qv_sd) = sys.argv[1:]

expected_time = datetime.strptime(
    analysis_time, "%Y%m%d%H%M"
).strftime("%Y-%m-%d_%H:%M:%S")

with Dataset("wrfinput_d01") as ds:

    times = chartostring(ds.variables["Times"][:])

    if list(times) != [expected_time]:
        raise RuntimeError("WRF IC time mismatch")

    for name in ("U", "V", "W", "T", "P", "PB",
                 "PH", "PHB", "MU", "MUB", "QVAPOR"):

        a = ds.variables[name][:]

        if np.ma.is_masked(a):
            raise RuntimeError(f"Masked values in {name}")

        if not np.isfinite(a).all():
            raise RuntimeError(f"Nonfinite values in {name}")

        print(name, float(a.min()), float(a.max()))

receipt = {
    "status": status,
    "analysis_time": analysis_time,
    "member": int(member),
    "noise_locations": int(nloc),
    "random_seed": int(seed),
    "grid_refl_dir": grid_refl_dir,
    "parameters": {
        "lh": float(lh),
        "lv": float(lv),
        "u_sd": float(u_sd),
        "v_sd": float(v_sd),
        "w_sd": float(w_sd),
        "t_sd": float(t_sd),
        "td_sd": float(td_sd),
        "qv_sd": float(qv_sd)
    },
    "scientific_validation_complete": False
}

with open("additive_noise_complete.json", "w") as f:
    json.dump(receipt, f, indent=2)
    f.write("\n")

print(json.dumps(receipt, indent=2))
PY

echo "ADDITIVE_NOISE_SUCCESS"
