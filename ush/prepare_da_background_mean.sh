#!/bin/bash
#=======================================================================
# Script: prepare_da_background_mean.sh
#
# Purpose:
#   Compute the WRF background ensemble mean for WoFS DA.
#
# Usage:
#   prepare_da_background_mean.sh BACKGROUND_DIR ENS_SIZE
#
# Input:
#   BACKGROUND_DIR/wrfinput_d01.1 ... wrfinput_d01.N
#
# Output:
#   BACKGROUND_DIR/wrfinput_d01.ensmean
#
# Platform:
#   NOAA Ursa
#=======================================================================


set -eo pipefail

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 BACKGROUND_DIR ENS_SIZE"
    exit 1
fi

: "${HOMEwofs:?HOMEwofs must be exported before submission}"

export HOMEwofs="$(realpath -e "$HOMEwofs")"

BACKGROUND_DIR="$(realpath -e "$1")"
ENS_SIZE="$2"

source "$HOMEwofs/ush/load_gsi_runtime_environment.sh"

set -u

# Honor the J-job setting (also support standalone legacy callers).
keepdata_requested="${KEEPDATA:-${data_keep:-NO}}"
case "${keepdata_requested^^}" in
    YES|NO) ;;
    *) echo "[ERROR] KEEPDATA must be YES or NO" >&2; exit 1 ;;
esac

export WOFS_PYTHON="${WOFS_PYTHON:-$HOMEwofs/python_env/bin/python3}"
export OMP_NUM_THREADS=1
export LC_ALL=C
export TZ=UTC

AVERAGE_EXE="$HOMEwofs/exec/average_netcdf_files_parallel.x"

MEAN_FILE="$BACKGROUND_DIR/wrfinput_d01.ensmean"

FIELD_LIST=3

#-----------------------------------------------------------------------
# 1. Validate required inputs.
#-----------------------------------------------------------------------

[[ "$ENS_SIZE" =~ ^[1-9][0-9]{0,2}$ ]]
[[ -x "$AVERAGE_EXE" ]]
[[ -x "$WOFS_PYTHON" ]]

REQUIRED_TASKS=$((ENS_SIZE + 1))

if [[ "${SLURM_NTASKS:-0}" -lt "$REQUIRED_TASKS" ]]; then
    echo "[ERROR] Submit with --ntasks=$REQUIRED_TASKS"
    exit 1
fi

exec 9>"$BACKGROUND_DIR/.background_mean.lock"
flock -x 9

if [[ -e "$MEAN_FILE" || -L "$MEAN_FILE" ]]; then
    echo "[ERROR] Ensemble mean already exists: $MEAN_FILE"
    exit 1
fi

for mem in $(seq 1 "$ENS_SIZE"); do
    if [[ ! -s "$BACKGROUND_DIR/wrfinput_d01.$mem" ]]; then
        echo "[ERROR] Missing member: $mem"
        exit 1
    fi
done

WORK_DIR=$(mktemp -d "${DATA:?DATA is required}/mean.XXXXXXXX")

echo "=================================================="
echo " WoFS DA background ensemble mean"
echo "=================================================="
echo "Background directory : $BACKGROUND_DIR"
echo "Ensemble size        : $ENS_SIZE"
echo "MPI tasks            : $SLURM_NTASKS"
echo "Field list           : $FIELD_LIST"
echo "Work directory       : $WORK_DIR"
echo "Output file          : $MEAN_FILE"
echo "=================================================="

cd "$WORK_DIR"

#-----------------------------------------------------------------------
# 2. Stage three-digit member filenames.
#-----------------------------------------------------------------------

for mem in $(seq 1 "$ENS_SIZE"); do

    printf -v mem3 "%03d" "$mem"

    ln -s \
        "$BACKGROUND_DIR/wrfinput_d01.$mem" \
        "wrfinput.mem${mem3}"

done

#-----------------------------------------------------------------------
# 3. Create the physical output template.
#-----------------------------------------------------------------------

cp -L \
    "$BACKGROUND_DIR/wrfinput_d01.1" \
    "$WORK_DIR/wrfinput_d01.ensmean"

chmod u+rw "$WORK_DIR/wrfinput_d01.ensmean"

#-----------------------------------------------------------------------
# 4. Compute the ensemble mean.
#-----------------------------------------------------------------------

echo "===== Execute ensemble averaging ====="

srun --mpi=pmi2 --ntasks="$REQUIRED_TASKS" --cpus-per-task=1 \
    "$AVERAGE_EXE" \
    "$FIELD_LIST" \
    "$WORK_DIR" \
    "$WORK_DIR/wrfinput_d01.ensmean" \
    wrfinput.mem \
    "$ENS_SIZE" \
    > stdout_mean 2>&1 || {

        rc=$?
        tail -50 stdout_mean
        echo "[ERROR] Ensemble averaging failed: rc=$rc"
        exit "$rc"

    }

echo "[PASS] Ensemble averaging completed"

#-----------------------------------------------------------------------
# 5. Validate the generated ensemble mean.
#-----------------------------------------------------------------------

"$WOFS_PYTHON" - "$BACKGROUND_DIR" "$ENS_SIZE" <<'PY'
import sys
from pathlib import Path

import numpy as np
from netCDF4 import Dataset

background = Path(sys.argv[1])
ens_size = int(sys.argv[2])

names = ("U", "V", "T", "P", "PB", "QVAPOR")
with Dataset("wrfinput_d01.ensmean") as ds:
    indices = {name: tuple(n // 2 for n in ds.variables[name].shape) for name in names}
    actual = {name: float(ds.variables[name][indices[name]]) for name in names}
expected = dict.fromkeys(names, 0.0)
# Open each member once, not once per variable.
for mem in range(1, ens_size + 1):
    with Dataset(background / f"wrfinput_d01.{mem}") as src:
        for name in names:
            expected[name] += float(src.variables[name][indices[name]])
for name in names:
    expected[name] /= ens_size
    if not np.isclose(actual[name], expected[name], rtol=2.e-6, atol=1.e-6):
        raise SystemExit(f"[ERROR] {name}: actual={actual[name]}, expected={expected[name]}")
    print(f"[PASS] {name}: actual={actual[name]:.8g}, expected={expected[name]:.8g}")

print("[PASS] Ensemble mean NetCDF validation")

PY

#-----------------------------------------------------------------------
# 6. Publish the validated output.
#-----------------------------------------------------------------------

MEAN_STAGE="$(mktemp "$BACKGROUND_DIR/.ensmean.XXXXXXXX")"
if [[ "${keepdata_requested^^}" == YES ]]; then
    cp --reflink=auto -p "$WORK_DIR/wrfinput_d01.ensmean" "$MEAN_STAGE"
else
    mv -fT "$WORK_DIR/wrfinput_d01.ensmean" "$MEAN_STAGE"
fi
mv -nT "$MEAN_STAGE" "$MEAN_FILE"
cp -- stdout_mean "$BACKGROUND_DIR/ensemble_mean.log"

if [[ -e "$MEAN_STAGE" ]]; then
    echo "[ERROR] Ensemble mean publication failed"
    exit 1
fi

echo
echo "[PASS] Background ensemble mean published"

ls -lh "$MEAN_FILE"

echo "[INFO] Averaging log: $WORK_DIR/stdout_mean"
