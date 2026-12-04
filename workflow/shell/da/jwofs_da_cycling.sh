#!/bin/bash
#SBATCH --account=wofs
#SBATCH --partition=u1-compute
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=2G
#SBATCH --time=02:00:00

#=======================================================================
# Launch the WoFS single-cycle DA controller.
#
# Computational jobs are submitted separately by the controller.
#=======================================================================

set -euo pipefail

: "${HOMEwofs:?HOMEwofs must be exported}"
: "${WOFS_PYTHON:?WOFS_PYTHON must be exported}"

[[ $# -eq 2 ]] || {
    echo "Usage: $0 DA_RUNTIME_CONFIG ANALYSIS_TIME"
    exit 1
}

test -x "$HOMEwofs/jobs/JWOFS_DA_CYCLING"

"$HOMEwofs/jobs/JWOFS_DA_CYCLING" "$@"

echo "JWOFS_DA_CYCLING_LAUNCHER_SUCCESS"
