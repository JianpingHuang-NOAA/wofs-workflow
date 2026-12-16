#!/bin/bash --login
set -eo pipefail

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

exec bash "$HOMEwofs/jobs/JWOFS_POST_SWATH" "$@"
