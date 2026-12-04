#!/usr/bin/env bash
#=======================================================================
# Script: run_wrf.sh
#
# Purpose:
#   Shared WRF execution utility for cycling and forecast.
#
#   1. Update lateral boundary conditions.
#   2. Execute WRF integration.
#   3. Verify successful WRF completion.
#
# Prerequisites:
#   Private runtime directory prepared.
#   IC and BC validated.
#   Required perturbations applied by caller.
#
# Platform: NOAA Ursa
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

#-----------------------------------------------------------------------
# 1. Required runtime environment.
#-----------------------------------------------------------------------

for name in \
    DATA \
    WRF_MODE \
    WRF_START_TIME \
    WRF_END_TIME \
    WRF_EXE \
    UPDATE_WRF_BC_EXE \
    WRF_NTASKS \
    WOFS_PYTHON
do
    [[ -n "${!name:-}" ]] ||
        die "Missing environment variable: $name"
done

case "$WRF_MODE" in
    cycling|forecast)
        ;;
    *)
        die "Invalid WRF_MODE: $WRF_MODE"
        ;;
esac

[[ -d "$DATA" ]] ||
    die "Missing DATA directory"

[[ -x "$WRF_EXE" ]] ||
    die "Missing WRF executable"

[[ -x "$UPDATE_WRF_BC_EXE" ]] ||
    die "Missing boundary update executable"

[[ -n "${SLURM_JOB_ID:-}" ]] ||
    die "Slurm allocation required"

[[ "$WRF_NTASKS" =~ ^[1-9][0-9]*$ ]] ||
    die "Invalid WRF_NTASKS"

[[ "${SLURM_NTASKS:-0}" -eq "$WRF_NTASKS" ]] ||
    die "Slurm task count mismatch"

export OMP_NUM_THREADS=1
export LC_ALL=C
export TZ=UTC

WRF_MPI_TYPE="${WRF_MPI_TYPE:-pmi2}"

ulimit -s unlimited

cd "$DATA"

#-----------------------------------------------------------------------
# 2. Validate private runtime files.
#-----------------------------------------------------------------------

for file in \
    wrfinput_d01 \
    wrfbdy_d01 \
    namelist.input \
    input.nml
do
    [[ -s "$file" ]] ||
        die "Missing runtime file: $file"

    [[ ! -L "$file" ]] ||
        die "Runtime file must not be a symlink: $file"
done

[[ -w wrfinput_d01 ]] ||
    die "Initial condition file is not writable"

[[ -w wrfbdy_d01 ]] ||
    die "Boundary file is not writable"

# Prevent accidental reruns in an existing working directory.

for file in \
    OUTPUT.update_wrf_bc \
    OUTPUT.wrf \
    rsl.out.0000 \
    rsl.error.0000
do
    [[ ! -e "$file" && ! -L "$file" ]] ||
        die "Previous execution file exists: $file"
done

echo "=================================================="
echo "RUN_WRF"
echo "=================================================="
echo "Mode:       $WRF_MODE"
echo "Start time: $WRF_START_TIME"
echo "End time:   $WRF_END_TIME"
echo "MPI type:   $WRF_MPI_TYPE"
echo "MPI tasks:  $WRF_NTASKS"
echo "DATA:       $DATA"
echo "=================================================="

#-----------------------------------------------------------------------
# 3. Update lateral boundary conditions.
#-----------------------------------------------------------------------


# DA_SLURM_MEMORY_ENVIRONMENT_V1
#
# WRF runs inside an existing Slurm allocation.
# Resolve conflicting inherited memory environment variables.
# The allocation itself is not changed.

echo "===== Slurm memory environment ====="

echo "SLURM_MEM_PER_CPU=${SLURM_MEM_PER_CPU:-UNSET}"
echo "SLURM_MEM_PER_GPU=${SLURM_MEM_PER_GPU:-UNSET}"
echo "SLURM_MEM_PER_NODE=${SLURM_MEM_PER_NODE:-UNSET}"

memory_count=0

for memory_var in \
    SLURM_MEM_PER_CPU \
    SLURM_MEM_PER_GPU \
    SLURM_MEM_PER_NODE
do
    if [[ -n "${!memory_var:-}" ]]; then
        memory_count=$((memory_count + 1))
    fi
done

if (( memory_count > 1 )); then

    echo "[WARNING] Conflicting Slurm memory variables"

    unset SLURM_MEM_PER_CPU
    unset SLURM_MEM_PER_GPU
    unset SLURM_MEM_PER_NODE

    echo "[PASS] Conflicting memory variables cleared"

fi


echo "Starting WRF boundary update"
date -u

srun \
    --mpi="$WRF_MPI_TYPE" \
    --ntasks=1 \
    --cpus-per-task=1 \
    "$UPDATE_WRF_BC_EXE" \
    > OUTPUT.update_wrf_bc 2>&1 ||
    die "Boundary update failed: $DATA/OUTPUT.update_wrf_bc"

[[ -s wrfbdy_d01 ]] ||
    die "Updated boundary file is missing"

"$WOFS_PYTHON" - <<'PY'
from netCDF4 import Dataset

with Dataset("wrfbdy_d01") as ds:

    if "Times" not in ds.variables:
        raise SystemExit(
            "Updated BC is missing Times"
        )

print("Updated boundary file is readable")
PY

echo "UPDATE_WRF_BC_EXECUTION_SUCCESS"

date -u

#-----------------------------------------------------------------------
# 4. Execute WRF integration.
#-----------------------------------------------------------------------

echo "Starting WRF integration"

date -u

srun \
    --mpi="$WRF_MPI_TYPE" \
    --ntasks="$WRF_NTASKS" \
    --cpus-per-task=1 \
    "$WRF_EXE" \
    > OUTPUT.wrf 2>&1 ||
    die "WRF execution failed: $DATA/OUTPUT.wrf"

#-----------------------------------------------------------------------
# 5. Verify successful WRF completion.
#-----------------------------------------------------------------------

[[ -s rsl.out.0000 ]] ||
    die "Missing WRF master log"

grep -q "SUCCESS COMPLETE WRF" rsl.out.0000 ||
    die "WRF completion marker not found"

date -u

echo "WRF_EXECUTION_SUCCESS"
echo "RUN_WRF_SUCCESS"
