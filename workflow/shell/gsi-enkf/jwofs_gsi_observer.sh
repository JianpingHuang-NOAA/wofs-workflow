#!/bin/bash --login
#SBATCH --job-name=wofs_gsi_observer
#SBATCH --partition=u1-compute
#SBATCH --nodes=1
#SBATCH --ntasks=2
#SBATCH --cpus-per-task=2
#SBATCH --mem=16G
#SBATCH --time=00:15:00

#=======================================================================
# jwofs_gsi_observer.sh
#
# Purpose:
#   Execute one GSI observer task per ensemble member.
#
# Usage:
#   sbatch --array=1-N jwofs_gsi_observer.sh \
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

: "${SLURM_ARRAY_TASK_ID:?Slurm array task ID is required}"

export HOMEwofs="$(realpath -e "$HOMEwofs")"

RUNTIME_CONFIG="$(realpath -e "$1")"

ANALYSIS_TIME="$2"

BACKGROUND_DIR="$(realpath -e "$3")"

MEMBER="$SLURM_ARRAY_TASK_ID"

[[ -f "$RUNTIME_CONFIG" ]] || die \
    "Missing runtime configuration: $RUNTIME_CONFIG"

[[ -d "$BACKGROUND_DIR" ]] || die \
    "Missing background directory: $BACKGROUND_DIR"

#-----------------------------------------------------------------------
# Load GSI runtime environment.
#-----------------------------------------------------------------------

source "$HOMEwofs/ush/load_gsi_runtime_environment.sh"

set -u

export WOFS_PYTHON="${WOFS_PYTHON:-$HOMEwofs/python_env/bin/python3}"

export OMP_NUM_THREADS="${SLURM_CPUS_PER_TASK:-2}"

#-----------------------------------------------------------------------
# Execute member-specific J-job.
#-----------------------------------------------------------------------

echo "=================================================="
echo " WoFS GSI_OBSERVER Slurm task"
echo "=================================================="
echo "SLURM_JOB_ID      = $SLURM_JOB_ID"
echo "ARRAY_TASK_ID     = $SLURM_ARRAY_TASK_ID"
echo "ANALYSIS_TIME     = $ANALYSIS_TIME"
echo "MEMBER            = $MEMBER"
echo "MPI_TASKS         = $SLURM_NTASKS"
echo "OMP_NUM_THREADS   = $OMP_NUM_THREADS"
echo "RUNTIME_CONFIG    = $RUNTIME_CONFIG"
echo "BACKGROUND_DIR    = $BACKGROUND_DIR"
echo "=================================================="

exec "$HOMEwofs/jobs/JWOFS_GSI_OBSERVER" \
    "$RUNTIME_CONFIG" \
    "$ANALYSIS_TIME" \
    "$MEMBER" \
    "$BACKGROUND_DIR"
