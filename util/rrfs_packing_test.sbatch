#!/bin/bash
#SBATCH -A wofs
#SBATCH -p u1-compute
#SBATCH -J rrfs_pack
#SBATCH --ntasks=1
#SBATCH --mem=8G
#SBATCH --time=04:00:00
#SBATCH -o rrfs_pack_%j.log
set -euo pipefail
: "${HOMEwofs:?}"
root=/scratch3/NCEPDEV/wofs/$USER
scratch=/scratch3/NCEPDEV/stmp/$USER
python=${PYTHON_BIN:-$root/wofs-workflow-gsi-enkf-final/python_env/bin/python3}
module load eccodes/2.34.0 wgrib2/3.1.3_wmo
export ECCODES_DIR="$ECCODES_ROOT"
export PYTHONPATH="${RRFS_PYLIB:-$root/rrfsdas_util/python_libs}"
export OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1
src=$scratch/rrfs_ensemble/2026121215/IC_PREP_RRFS/m001
out=$scratch/rrfs_ic_trials/packing_test/c3_$SLURM_JOB_ID
mkdir -p "$(dirname "$out")"
echo "Trial directory $out"
"$python" "$HOMEwofs/tests/rrfs_packing_test.py"
"$python" -u "$HOMEwofs/ush/rrfs_ic/packing.py" "$src" "$out" 2026121215
wgrib2 "$out"/wrfnat*.grib2 -s -packing -scaling > "$out/inventory.txt"
test "$(wc -l < "$out/inventory.txt")" -eq 938
echo "RRFS_PACKING_TRIAL_PASS $out"
