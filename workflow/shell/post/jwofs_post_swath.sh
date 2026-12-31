#!/bin/bash --login
#SBATCH --job-name=wofs_post_swath
#SBATCH --account=wofs
#SBATCH --partition=u1-compute
#SBATCH --qos=batch
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=8
#SBATCH --mem=32G
#SBATCH --time=00:30:00

#=======================================================================
# Script: jwofs_post_swath.sh
#
# Purpose:
#   Run continuous and discrete swath postprocessing.
#
# Usage:
#   sbatch jwofs_post_swath.sh CYCLE RUN_ROOT [run|publish]
#
# Platform: NOAA Ursa
#=======================================================================

set -eo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -eq 2 || $# -eq 3 ]] ||
    die "Usage: $0 CYCLE RUN_ROOT [run|publish]"

cycle="$1"
root="$2"
phase="${3:-run}"

case "$phase" in
    run|publish)
        ;;
    *)
        die "Invalid SWATH phase: $phase"
        ;;
esac

: "${HOMEwofs:?HOMEwofs must be exported}"

export HOMEwofs="$(realpath -e "$HOMEwofs")"

[[ "$cycle" =~ ^[0-9]{10}(00|30)$ ]] ||
    die "Invalid POST cycle: $cycle"

[[ "$root" == /* && -d "$root" ]] ||
    die "Invalid POST run directory: $root"

root="$(realpath -e "$root")"

JJOB="$HOMEwofs/jobs/JWOFS_POST_SWATH"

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
echo "JWOFS POST SWATH SLURM LAUNCHER"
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

echo "JWOFS_POST_SWATH_LAUNCHER_SUCCESS"
