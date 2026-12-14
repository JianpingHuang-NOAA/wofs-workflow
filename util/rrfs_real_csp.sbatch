#!/bin/bash
#SBATCH --account=wofs
#SBATCH --job-name=rrfs_real
#SBATCH --partition=u1-compute
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=32G
#SBATCH --time=00:30:00
#SBATCH --output=rrfs_real_%j.log
#SBATCH --error=rrfs_real_%j.err

set -eo pipefail

: "${HOMEwofs:?}"
: "${WOFS_BASE:?}"
: "${WPS_TRIAL:?}"

cd "$HOMEwofs"

source versions/build.ver

module purge
module use "$HOMEwofs/modulefiles"
module load ursa_wps

set -u

export OMP_NUM_THREADS=1

ulimit -s unlimited

REAL_EXE=$WOFS_BASE/exec/real.exe
SOURCE=$WPS_TRIAL/real
WORK=$WPS_TRIAL/real_${SLURM_JOB_ID}

echo "===== RRFSDAS REAL acceptance test ====="

date -u
hostname

echo "SOURCE=$SOURCE"
echo "WORK=$WORK"
echo "REAL_EXE=$REAL_EXE"

[[ -x "$REAL_EXE" ]]
[[ -s "$SOURCE/namelist.input" ]]

mkdir "$WORK"

cp -a "$SOURCE/." "$WORK/"

cd "$WORK"

echo "===== Check METGRID input ====="

METFILE=met_em.d01.2026-12-12_15:00:00.nc

test -s "$METFILE"

ls -lh "$METFILE"

echo "===== Check REAL namelist ====="

grep -Ei \
'e_vert|num_metgrid|p_top_requested|hybrid_opt|interp_type|lagrange_order' \
    namelist.input

echo "===== Execute REAL ====="

srun --mpi=pmi2 -n 1 "$REAL_EXE" || {
    echo "REAL_EXECUTION_FAILED"
    tail -n 100 rsl.error.0000 || true
    tail -n 100 rsl.out.0000 || true
    exit 1
}

echo "===== Validate REAL completion ====="

grep -q 'SUCCESS COMPLETE REAL_EM INIT' \
    rsl.out.0000 rsl.error.0000 || {
    echo "REAL_COMPLETION_MARKER_MISSING"
    exit 1
}

test -s wrfinput_d01

ls -lh wrfinput_d01

ncdump -h wrfinput_d01 > wrfinput.header

echo "===== WRF dimensions ====="

grep -E \
'^[[:space:]]*(west_east|south_north|bottom_top|soil_layers_stag)[[:space:]]*=' \
    wrfinput.header

echo "RRFS_REAL_CSP_MEMBER001_PASS"

date -u
