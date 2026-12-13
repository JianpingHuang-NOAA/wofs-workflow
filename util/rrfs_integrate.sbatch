#!/bin/bash
#SBATCH -J rrfs_join
#SBATCH -A wofs
#SBATCH -p u1-compute
#SBATCH --ntasks=1
#SBATCH --mem=4G
#SBATCH --time=00:30:00
#SBATCH --array=1-30
#SBATCH -o rrfs_join_%A_%a.log
set -euo pipefail
: "${HOMEwofs:?}" "${COMOUT:?}" "${CDATE:?}" "${SLURM_ARRAY_TASK_ID:?}"
printf -v mem 'm%03d' "$SLURM_ARRAY_TASK_ID"
exec 9>"$COMOUT/.$mem.lock"
flock -n 9 || exit 75
exec "${PYTHON_BIN:-python3}" "$HOMEwofs/ush/rrfs_ic/integrate.py" "$COMOUT/$mem" "$SLURM_ARRAY_TASK_ID" "$CDATE"
