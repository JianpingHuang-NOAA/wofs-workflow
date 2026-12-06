#!/bin/bash --login
#SBATCH --job-name=wofs_enkf
#SBATCH --partition=u1-compute
#SBATCH --nodes=1
#SBATCH --ntasks=36
#SBATCH --cpus-per-task=1
#SBATCH --mem=300G
#SBATCH --time=00:30:00

#=======================================================================
# jwofs_enkf.sh
#
# Purpose:
#   Execute the WoFS ensemble Kalman filter for one analysis cycle.
#
# Usage:
#   sbatch jwofs_enkf.sh \
#       RUNTIME_CONFIG ANALYSIS_TIME BACKGROUND_DIR
#
# Platform:
#   NOAA Ursa
#=======================================================================

set -eo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -eq 3 ]] || die \
    "Usage: $0 RUNTIME_CONFIG ANALYSIS_TIME BACKGROUND_DIR"

: "${HOMEwofs:?HOMEwofs must be exported before submission}"

export HOMEwofs="$(realpath -e "$HOMEwofs")"

RUNTIME_CONFIG="$(realpath -e "$1")"

ANALYSIS_TIME="$2"

BACKGROUND_DIR="$(realpath -e "$3")"

[[ -f "$RUNTIME_CONFIG" ]] || die \
    "Missing runtime configuration: $RUNTIME_CONFIG"

[[ -d "$BACKGROUND_DIR" ]] || die \
    "Missing background directory: $BACKGROUND_DIR"

#-----------------------------------------------------------------------
# Load GSI/EnKF runtime environment.
#-----------------------------------------------------------------------

source "$HOMEwofs/ush/load_gsi_runtime_environment.sh"

set -u

export WOFS_PYTHON="${WOFS_PYTHON:-$HOMEwofs/python_env/bin/python3}"

export OMP_NUM_THREADS="${SLURM_CPUS_PER_TASK:-1}"

#-----------------------------------------------------------------------
# Execute EnKF J-job.
#-----------------------------------------------------------------------

echo "=================================================="
echo " WoFS ENKF Slurm task"
echo "=================================================="
echo "SLURM_JOB_ID    = $SLURM_JOB_ID"
echo "ANALYSIS_TIME   = $ANALYSIS_TIME"
echo "MPI_TASKS       = $SLURM_NTASKS"
echo "OMP_NUM_THREADS = $OMP_NUM_THREADS"
echo "RUNTIME_CONFIG  = $RUNTIME_CONFIG"
echo "BACKGROUND_DIR  = $BACKGROUND_DIR"
echo "=================================================="

exec "$HOMEwofs/jobs/JWOFS_ENKF" \
    "$RUNTIME_CONFIG" \
    "$ANALYSIS_TIME" \
    "$BACKGROUND_DIR"
