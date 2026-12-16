#!/bin/bash --login
#SBATCH --job-name=post_qc
#SBATCH --account=wofs
#SBATCH --partition=u1-compute
#SBATCH --qos=batch
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=8G
#SBATCH --time=01:00:00

set -eo pipefail

: "${HOMEwofs:?}"
source "$HOMEwofs/ush/activate_post_python.sh" --activate

export OMP_NUM_THREADS=1
export OPENBLAS_NUM_THREADS=1
export MKL_NUM_THREADS=1
export PYTHONNOUSERSITE=1

unset PYTHONPATH PYTHONHOME

exec "$WOFS_PYTHON" \
    "$HOMEwofs/tests/check_post_summary.py" "$@"
