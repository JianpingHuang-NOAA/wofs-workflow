#!/bin/bash --login
#SBATCH --job-name=wofs_post_summary
#SBATCH --account=wofs
#SBATCH --partition=u1-compute
#SBATCH --qos=batch
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=16
#SBATCH --mem=192G
#SBATCH --time=00:30:00

#=======================================================================
# Script: jwofs_post_summary.sh
#
# Purpose:
#   Run ensemble summary postprocessing.
#
# Usage:
#   sbatch jwofs_post_summary.sh PHASE CYCLE RUN_ROOT
#
# Platform: NOAA Ursa
#=======================================================================

set -eo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -eq 3 ]] ||
    die "Usage: $0 PHASE CYCLE RUN_ROOT"

phase="$1"
cycle="$2"
root="$3"

case "$phase" in
    hour)
        : "${SLURM_ARRAY_TASK_ID:?Slurm array task required}"
        ;;
    summary|final|compare|publish)
        ;;
    *)
        die "Invalid SUMMARY phase: $phase"
        ;;
esac

: "${HOMEwofs:?HOMEwofs must be exported}"

export HOMEwofs="$(realpath -e "$HOMEwofs")"

[[ "$cycle" =~ ^[0-9]{10}(00|30)$ ]] ||
    die "Invalid POST cycle: $cycle"

[[ "$root" == /* && -d "$root" ]] ||
    die "Invalid POST run directory: $root"

root="$(realpath -e "$root")"

JJOB="$HOMEwofs/jobs/JWOFS_POST_SUMMARY"

[[ -r "$JJOB" ]] ||
    die "Missing POST J-job: $JJOB"

#-----------------------------------------------------------------------
# 1. Load existing validated POST runtime environment.
#-----------------------------------------------------------------------

unset PYTHONHOME PYTHONPATH

export TZ=UTC

export PYTHONDONTWRITEBYTECODE=1
export PYTHONNOUSERSITE=1
export PYTHONUNBUFFERED=1

export OMP_NUM_THREADS=1
export OPENBLAS_NUM_THREADS=1
export MKL_NUM_THREADS=1
export NUMEXPR_NUM_THREADS=1
export OMP_MAX_ACTIVE_LEVELS=1

source "$HOMEwofs/ush/activate_post_python.sh" --activate

set -u



#-----------------------------------------------------------------------
# 2. Print Slurm job information.
#-----------------------------------------------------------------------

echo "=================================================="
echo "JWOFS POST SUMMARY SLURM LAUNCHER"
echo "=================================================="
echo "Job ID:       ${SLURM_JOB_ID:-unknown}"
echo "Array task:   ${SLURM_ARRAY_TASK_ID:-none}"
echo "Node list:    ${SLURM_JOB_NODELIST:-unknown}"
echo "CPU tasks:    ${SLURM_NTASKS:-1}"
echo "CPUs/task:    ${SLURM_CPUS_PER_TASK:-1}"
echo "HOMEwofs:     $HOMEwofs"
echo "Cycle:        $cycle"
echo "Phase:        $phase"
echo "Run root:     $root"
echo "=================================================="

date -u

#-----------------------------------------------------------------------
# 3. Execute NCO-style J-job.
#-----------------------------------------------------------------------

bash "$JJOB" "$@"

date -u

echo "JWOFS_POST_SUMMARY_LAUNCHER_SUCCESS"
