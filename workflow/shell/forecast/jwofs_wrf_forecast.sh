#!/bin/bash --login
#SBATCH --job-name=wofs_wrf_forecast
#SBATCH --account=wofs
#SBATCH --partition=u1-compute
#SBATCH --qos=batch
#SBATCH --nodes=1
#SBATCH --ntasks=128
#SBATCH --cpus-per-task=1
#SBATCH --mem-per-cpu=2G
#SBATCH --time=00:30:00

#=======================================================================
# Script: jwofs_wrf_forecast.sh
#
# Purpose:
#   Slurm launcher for one WRF forecast ensemble member.
#
# Usage:
#   sbatch --array=1-18 jwofs_wrf_forecast.sh \
#       DA_RUNTIME_CONFIG ANALYSIS_TIME
#
# Platform: NOAA Ursa
#=======================================================================

set -eo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -eq 2 ]] ||
    die "Usage: $0 DA_RUNTIME_CONFIG ANALYSIS_TIME"

: "${HOMEwofs:?HOMEwofs must be exported}"

export HOMEwofs="$(realpath "$HOMEwofs")"

export DA_RUNTIME_CONFIG="$(realpath "$1")"

export ANALYSIS_TIME="$2"

export MEMBER="${SLURM_ARRAY_TASK_ID:?Slurm array task required}"

[[ -s "$DA_RUNTIME_CONFIG" ]] ||
    die "Missing runtime configuration"

[[ -x "$HOMEwofs/jobs/JWOFS_WRF_FORECAST" ]] ||
    die "Missing WRF forecast J-job"

#-----------------------------------------------------------------------
# 1. Load existing validated runtime environment.
#
# Reuse the GSI/EnKF runtime loader for the current development.
# WRF-specific runtime dependencies will be verified below.
#-----------------------------------------------------------------------

source "$HOMEwofs/ush/load_gsi_runtime_environment.sh"

set -u

: "${WOFS_PYTHON:?WOFS_PYTHON must be configured}"

[[ -x "$WOFS_PYTHON" ]] ||
    die "Invalid WOFS_PYTHON: $WOFS_PYTHON"

export EXECwofs="$HOMEwofs/exec"

export FIXwofs="$HOMEwofs/fix"

export WRF_NTASKS="${SLURM_NTASKS:?Missing Slurm task count}"

export WRF_MPI_TYPE="${WRF_MPI_TYPE:-pmi2}"

export OMP_NUM_THREADS=1

export LC_ALL=C

export TZ=UTC

#-----------------------------------------------------------------------
# 2. Check runtime executable dependencies.
#-----------------------------------------------------------------------

for executable in \
    "$EXECwofs/wrf.exe" \
    "$EXECwofs/update_wrf_bc.exe"
do

    [[ -x "$executable" ]] ||
        die "Missing executable: $executable"

    LDD_OUTPUT="$(ldd "$executable")" ||
        die "ldd failed: $executable"

    if grep -q "not found" <<< "$LDD_OUTPUT"; then

        echo "$LDD_OUTPUT"

        die "Unresolved runtime libraries: $executable"

    fi

done

#-----------------------------------------------------------------------
# 3. Print Slurm job information.
#-----------------------------------------------------------------------

echo "=================================================="
echo "JWOFS WRF FORECAST SLURM LAUNCHER"
echo "=================================================="
echo "Job ID:       $SLURM_JOB_ID"
echo "Array task:   $MEMBER"
echo "Node list:    ${SLURM_JOB_NODELIST:-unknown}"
echo "MPI tasks:    $WRF_NTASKS"
echo "MPI type:     $WRF_MPI_TYPE"
echo "HOMEwofs:     $HOMEwofs"
echo "Python:       $WOFS_PYTHON"
echo "Config:       $DA_RUNTIME_CONFIG"
echo "Analysis:     $ANALYSIS_TIME"
echo "=================================================="

date -u

#-----------------------------------------------------------------------
# 4. Execute NCO-style J-job.
#-----------------------------------------------------------------------

"$HOMEwofs/jobs/JWOFS_WRF_FORECAST" \
    "$DA_RUNTIME_CONFIG" \
    "$ANALYSIS_TIME" \
    "$MEMBER"

date -u

echo "JWOFS_WRF_FORECAST_LAUNCHER_SUCCESS"
