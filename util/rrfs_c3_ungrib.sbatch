#!/bin/bash
#SBATCH -A wofs
#SBATCH -p u1-compute
#SBATCH -J c3_ungrib
#SBATCH --ntasks=1
#SBATCH --mem=40G
#SBATCH --time=01:00:00
#SBATCH -o c3_ungrib_%j.log
set -eo pipefail
# sbatch util/rrfs_c3_ungrib.sbatch PACKDIR YYYYMMDD15 MEMBER
wf=${HOMEwofs:?Export HOMEwofs before submission}
runtime=${WOFS_BASE:-/scratch3/NCEPDEV/wofs/$USER/wofs-workflow-gsi-enkf-final}
src=${1:-${PACKDIR:?Supply the packing trial directory}}
cycle=${2:-${CDATE:?Supply the valid time YYYYMMDD15}}
member=${3:-${MEMBER:?Supply member 1 through 30}}
if [[ $# -gt 3 || ! $cycle =~ ^[0-9]{8}15$ || ! $member =~ ^0{0,3}([1-9]|[12][0-9]|30)$ ]]; then
    echo "Usage: sbatch $0 PACKDIR YYYYMMDD15 MEMBER(1-30)" >&2
    exit 2
fi
[[ $(date -u -d "${cycle:0:8}" +%Y%m%d) == "${cycle:0:8}" ]] || exit 2
valid=${cycle:0:4}-${cycle:4:2}-${cycle:6:2}_15
printf -v file 'wrfnat_rrfsdas_newse_mem%04d_01.grib2' "$((10#$member))"
src=$(cd "$src" && pwd -P)
root=${RRFS_TEST_ROOT:-$(dirname "$src")}
mkdir -p "$root"
work=$(cd "$root" && pwd -P)/ungrib_${SLURM_JOB_ID:?}
echo "Input $src/$file valid $valid UTC"
source "$wf/versions/build.ver"
module use "$wf/modulefiles"
module load ursa_wps
set -u
export OMP_NUM_THREADS=1
ulimit -s unlimited
cd "$src"
sha256sum -c SHA256SUMS
sha256sum -c "$file.sha256"
mkdir "$work"
echo "Working directory $work"
output=FILE:$valid
for mode in split single; do
    mkdir "$work/$mode"
    cd "$work/$mode"
    cp "$src/Vtable" .
    sed -e "s/@START_DATE@/$valid:00:00/g" -e "s/@END_DATE@/$valid:00:00/g" -e 's/@INTERVAL_SECONDS@/3600/g' -e 's/@OUT_FORMAT@/WPS/g' -e 's/@PREFIX@/FILE/g' "$wf/parm/wps/namelist.ungrib.template" > namelist.wps
    if [[ $mode == single ]]; then
        ln -s "$src/$file" GRIBFILE.AAA
    else
        ln -s "$src"/parts/GRIBFILE.AA{A..E} .
    fi
    echo "Testing $mode"
    srun -n 1 "${UNGRIB_EXE:-$runtime/exec/ungrib.exe}" > ungrib.stdout 2>&1 || { tail -50 ungrib.stdout; exit 1; }
    grep -qi 'Successful completion of ungrib' ungrib.stdout ungrib.log
    "${PYTHON_BIN:-$runtime/python_env/bin/python3}" "$wf/ush/rrfs_ic/inventory.py" "$output" "$valid"
    echo "C3_INVENTORY_PASS $mode"
done
cmp "$work/split/$output" "$work/single/$output"
echo C3_SINGLE_SPLIT_BITWISE_PASS
