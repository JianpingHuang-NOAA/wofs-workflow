#!/bin/bash
#SBATCH -J wofs_ic_rrfs
#SBATCH -A wofs
#SBATCH -p u1-compute
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=16G
#SBATCH --time=01:00:00
#SBATCH --array=1-30
#SBATCH -o wofs_ic_rrfs_%A_%a.out
#SBATCH -e wofs_ic_rrfs_%A_%a.err

set -euo pipefail

# ------------------------------------------------------------
# WoFS workflow root and valid time
# ------------------------------------------------------------
if [[ ${RRFS_ENV:-ursa} == inherited && ${3:-} =~ ^(check|run)$ ]]; then
    HOMEwofs=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd -P)
fi
: "${HOMEwofs:?HOMEwofs must be set to the WoFS repository root}"
export HOMEwofs
export IC_PREP_STAGE=POST
export CDATE=${1:-${CDATE:-}}
[[ $CDATE =~ ^[0-9]{8}15$ && $(date -u -d "${CDATE:0:8}" +%Y%m%d) == "${CDATE:0:8}" ]] ||
    { echo "Expected a valid YYYYMMDD15 WoFS cycle" >&2; exit 2; }

# ------------------------------------------------------------
# SLURM ensemble member. Also support local check and run tests.
# ------------------------------------------------------------
action=${3:-batch}
case "$action" in
    batch)
        (( $# <= 1 )) || { echo "Usage: sbatch $0 [YYYYMMDD15]" >&2; exit 2; }
        : "${SLURM_ARRAY_TASK_ID:?SLURM_ARRAY_TASK_ID is required}"
        export MEMBER="$SLURM_ARRAY_TASK_ID"
        ;;
    check|run) export MEMBER="${2:?Specify member}" ;;
    *) echo 'Use sbatch to submit, or bash SCRIPT YYYYMMDD15 MEMBER check' >&2; exit 2 ;;
esac
if [[ $MEMBER == all && $action == check ]]; then
    members=({1..30})
elif [[ $MEMBER =~ ^0*([1-9]|[12][0-9]|30)$ ]]; then
    MEMBER=$((10#$MEMBER))
    members=("$MEMBER")
else
    echo 'Expected member 1 through 30' >&2
    exit 2
fi
if [[ -n ${RRFS_REFERENCE:-} ]]; then
    [[ $CDATE == 2026121215 && $MEMBER == 1 && $RRFS_REFERENCE == /* &&
       ${SLURM_ARRAY_TASK_COUNT:-1} == 1 ]] ||
        { echo 'Unset RRFS_REFERENCE except for 2026121215 member 1 alone' >&2; exit 2; }
fi

# ------------------------------------------------------------
# RRFSDAS F01 input and GRIB2 publication
# ------------------------------------------------------------
export USER="${USER:-$(id -un)}"
base=/scratch3/NCEPDEV/wofs/$USER
export RRFS_ROOT="${RRFS_ROOT:-$base/wofs_input/rrfs/v1.0}"
export DATAROOT="${RRFS_SCRATCH:-/scratch3/NCEPDEV/stmp/$USER/rrfs_ic_trials}"
export COMOUT="${RRFS_COMOUT:-$DATAROOT/com/wofs.${CDATE:0:8}/15/IC_PREP_RRFS}"

# ------------------------------------------------------------
# NCO runtime versions and Ursa module environment
# ------------------------------------------------------------
case "${RRFS_ENV:-ursa}" in
    ursa)
        source "$HOMEwofs/versions/run.ver"
        module use "$HOMEwofs/modulefiles"
        module load "${wofs_modulefile:?Missing wofs_modulefile in run.ver}"
        module load "${RRFS_ECCODES_MODULE:-eccodes/2.34.0}"
        export ECCODES_DIR="${ECCODES_ROOT:?Missing ECCODES_ROOT}"

        # Initialize the shared WoFS Python runtime before adding ecCodes.
        if [[ -z ${WOFS_PYTHON:-}${IC_PREP_PYTHON:-}${WOFS_PYTHON_ENV:-} ]]; then
            if [[ -n ${PYTHON_BIN:-} ]]; then
                export WOFS_PYTHON="$PYTHON_BIN"
            elif [[ ! -x $HOMEwofs/python_env/bin/python3 ]]; then
                export WOFS_PYTHON="${WOFS_BASE:-$base/wofs-workflow-gsi-enkf-final}/python_env/bin/python3"
            fi
        fi
        source "$HOMEwofs/ush/load_wofs_python.sh"
        lib=${RRFS_PYLIB:-$base/rrfsdas_util/python_libs}
        if [[ -d $lib ]]; then export PYTHONPATH="$lib"; fi
        ;;
    inherited)
        export WOFS_PYTHON="${PYTHON_BIN:-${WOFS_PYTHON:?Set PYTHON_BIN or WOFS_PYTHON}}"
        ;;
    *) echo 'Invalid RRFS_ENV' >&2; exit 2 ;;
esac

# ------------------------------------------------------------
# Optional input check or execute the GRIB2-only J-job
# ------------------------------------------------------------
if [[ $action == check ]]; then
    exec "$WOFS_PYTHON" "$HOMEwofs/ush/rrfs_ic/preflight.py" "${members[@]}"
fi
cd "$HOMEwofs"
exec /bin/bash "$HOMEwofs/J-jobs/JWOFS_IC_PREP_RRFS"
