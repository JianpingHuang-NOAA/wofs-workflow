#!/bin/bash

#SBATCH --job-name=wofs_plotting
#SBATCH --account=wofs
#SBATCH --partition=u1-compute
#SBATCH --qos=batch
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=12
#SBATCH --mem=128G
#SBATCH --time=01:00:00

set -euo pipefail

# Usage:
# jwofs_plotting.sh CYCLE RUN_ROOT [run|publish]

if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "Usage: $0 CYCLE RUN_ROOT [run|publish]" >&2
    exit 2
fi

export PLOT_CYCLE="$1"
export PLOT_RUN_ROOT="$2"
export PLOT_PHASE="${3:-run}"

if [[ ! "$PLOT_CYCLE" =~ ^[0-9]{10}(00|30)$ ]]; then
    echo "ERROR: Invalid plotting cycle: $PLOT_CYCLE" >&2
    exit 2
fi

case "$PLOT_PHASE" in
    run|publish)
        ;;
    *)
        echo "ERROR: Invalid phase: $PLOT_PHASE" >&2
        exit 2
        ;;
esac

: "${HOMEwofs:?ERROR: HOMEwofs must be defined}"

if [[ ! -d "$PLOT_RUN_ROOT" ]]; then
    echo "ERROR: Missing run root: $PLOT_RUN_ROOT" >&2
    exit 1
fi

export PLOT_RUN_ROOT="$(realpath -e "$PLOT_RUN_ROOT")"

export TZ=UTC

unset PYTHONHOME PYTHONPATH

# Conda activation scripts may reference unset variables.
set +u
source "$HOMEwofs/ush/activate_post_python.sh" --activate
set -u

export POST_INSTALL="$(realpath -e \
    "$HOMEwofs/sorc/.post-install/current")"

export PYTHONPATH="$POST_INSTALL"

export MPLBACKEND=Agg
export PYTHONNOUSERSITE=1
export PYTHONUNBUFFERED=1
export CARTOPY_DATA_DIR="$HOMEwofs/fix/cartopy"
export PROJ_NETWORK=OFF

export OMP_NUM_THREADS=1
export OPENBLAS_NUM_THREADS=1
export MKL_NUM_THREADS=1
export NUMEXPR_NUM_THREADS=1

export PLOT_NPROC="${SLURM_CPUS_PER_TASK:-12}"

export MPLCONFIGDIR="$PLOT_RUN_ROOT/mplconfig/${SLURM_JOB_ID:-$$}"

mkdir -p "$MPLCONFIGDIR"

echo "===== WOFS POST PLOTTING ====="
echo "Start: $(date -u)"
echo "Host: $(hostname)"
echo "Job ID: ${SLURM_JOB_ID:-interactive}"
echo "Cycle: $PLOT_CYCLE"
echo "Phase: $PLOT_PHASE"
echo "Run root: $PLOT_RUN_ROOT"
echo "HOMEwofs: $HOMEwofs"
echo "POST_INSTALL: $POST_INSTALL"
echo "Python: $(command -v python)"
echo "Plot workers: $PLOT_NPROC"

python --version

python -c 'import wofs.scripts.run_post'

J_JOB="$HOMEwofs/jobs/JWOFS_PLOTTING"

if [[ ! -f "$J_JOB" ]]; then
    echo "ERROR: Missing J-job: $J_JOB" >&2
    exit 1
fi

bash "$J_JOB"

echo "End: $(date -u)"
echo "WOFS_PLOTTING_LAUNCHER_COMPLETE"
