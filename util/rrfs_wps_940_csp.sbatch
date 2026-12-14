#!/bin/bash
#SBATCH --account=wofs
#SBATCH --job-name=rrfs940
#SBATCH --partition=u1-compute
#SBATCH --nodes=1
#SBATCH --ntasks=12
#SBATCH --mem=96G
#SBATCH --time=01:30:00
#SBATCH --array=1-30
#SBATCH --output=rrfs940_%A_%a.log
#SBATCH --error=rrfs940_%A_%a.err

set -eo pipefail

# ------------------------------------------------------------
# WoFS experimental RRFSDAS WPS initialization
# ------------------------------------------------------------

export HOMEwofs=$SLURM_SUBMIT_DIR

cd "$HOMEwofs"

source versions/build.ver

module purge
module use "$HOMEwofs/modulefiles"
module load ursa_wps

set -u

base=/scratch3/NCEPDEV/wofs/$USER/wofs-workflow-gsi-enkf-final

export EXECwofs=${WOFS_BASE:-$base}/exec

export WOFS_PYTHON=${PYTHON_BIN:-${WOFS_BASE:-$base}/python_env/bin/python3}

export USHwofs=$HOMEwofs/ush

export CDATE=2026121215
export WPS_STAGE=IC
export WPS_IC_SOURCE=RRFSDAS
export WPS_REGIONS=CSP
export region=CSP

export MEMBER=${SLURM_ARRAY_TASK_ID:?}

[[ $MEMBER =~ ^([1-9]|[12][0-9]|30)$ ]]

printf -v MEM2 '%02d' "$MEMBER"
printf -v mem 'm%03d' "$MEMBER"

printf -v name \
    'wrfnat_rrfsdas_newse_mem%04d_01.grib2' "$MEMBER"

export MEM2

export SENDCOM=YES
export METGRID_MPI_TASKS=12
export RRFS_RECORDS=940
export OMP_NUM_THREADS=1

ulimit -s unlimited

# ------------------------------------------------------------
# RRFSDAS input
# ------------------------------------------------------------

export RRFS_IC_DIR=${RRFS_COMOUT:?}

export RRFS_SINGLE_GRIB=$RRFS_IC_DIR/$mem/$name

published=$RRFS_IC_DIR/ModifyRRFSDASWorkflowTask/mem$MEM2/$name

echo "===== RRFSDAS WPS initialization ====="

date -u
hostname

echo "MEMBER=$MEMBER"
echo "MEM2=$MEM2"
echo "RRFS_SINGLE_GRIB=$RRFS_SINGLE_GRIB"

[[ -s "$RRFS_SINGLE_GRIB" ]]
[[ "$RRFS_SINGLE_GRIB" -ef "$published" ]]

grep -q "^2026121214 F01 2026-12-12_15 $mem " \
    "$RRFS_IC_DIR/$mem/IC_PREP_RRFS_SUCCESS"

grep -q '940 records.*f10m_core' \
    "$RRFS_IC_DIR/$mem/SURFACE_TRIAL.txt"

echo "RRFS940_INPUT_PASS $mem"

# ------------------------------------------------------------
# Member-specific working directories
# ------------------------------------------------------------

export COMOUT=${WPS_RUN:?}/mem$MEM2

export COMOUT_UNGRIB=$COMOUT/WPS/UNGRIB/IC/mem$MEM2

export COMOUT_METGRID=$COMOUT/CSP/WPS/IC/mem$MEM2

export WPS_CONFIG=$COMOUT/wps.yaml

domain=${1:?Provide CSP domain directory}

[[ $domain == /* ]]
[[ -s "$domain/realtime.cfg.20261212.CSP" ]]
[[ -f "$domain/WPS/GEOGRID/GEOGRID_SUCCESS" ]]
[[ -s "$domain/WPS/GEOGRID/geo_em.d01.nc" ]]

mkdir "$COMOUT"

echo "Output $COMOUT"

mkdir -p "$COMOUT/CSP/WPS"

mkdir -p "$COMOUT"/{ungrib,metgrid,real}

cp "$domain/realtime.cfg.20261212.CSP" \
    "$COMOUT/CSP/"

ln -s "$domain/WPS/GEOGRID" \
    "$COMOUT/CSP/WPS/GEOGRID"

# ------------------------------------------------------------
# Generate experimental WPS configuration
# ------------------------------------------------------------

"$WOFS_PYTHON" - "$EXECwofs" <<'PY'
import sys
import os
import yaml
from pathlib import Path

cfg = yaml.safe_load(
    Path("parm/wps/config.yaml").read_text()
)

for key in ("ungrib", "metgrid"):
    cfg[key]["table_dir"] = "parm/wps/tables"

cfg["real"]["static_dir"] = str(
    Path(sys.argv[1]).parent / "fix/WRF/run"
)

Path(os.environ["WPS_CONFIG"]).write_text(
    yaml.safe_dump(cfg, sort_keys=False)
)

print("RRFS940_CONFIG_PASS")
PY

# ------------------------------------------------------------
# UNGRIB
# ------------------------------------------------------------

echo "===== Execute UNGRIB ====="

export DATA=$COMOUT/ungrib

bash scripts/exwofs_wps_ungrib.sh

echo "RRFS940_UNGRIB_PASS $mem"

# ------------------------------------------------------------
# METGRID
# ------------------------------------------------------------

echo "===== Execute METGRID ====="

export DATA=$COMOUT/metgrid

bash scripts/exwofs_wps_metgrid.sh

echo "RRFS940_METGRID_PASS $mem"

# ------------------------------------------------------------
# Prepare REAL
# ------------------------------------------------------------

echo "===== Prepare REAL ====="

cd "$COMOUT/real"

"$WOFS_PYTHON" "$USHwofs/load_wps_real_config.py" \
    --homewofs "$HOMEwofs" \
    --comout "$COMOUT" \
    --cdate "$CDATE" \
    --region CSP \
    --stage IC \
    --member "$MEMBER" \
    --wps-config "$WPS_CONFIG"

met=met_em.d01.2026-12-12_15:00:00.nc

[[ -s "$met" ]]
[[ "$met" -ef "$COMOUT_METGRID/$met" ]]

# ------------------------------------------------------------
# Validate METGRID surface winds and configure E940B
# ------------------------------------------------------------

"$WOFS_PYTHON" - "$met" <<'PY'
import sys
import re
import os
from pathlib import Path
from netCDF4 import Dataset
import numpy as np

with Dataset(sys.argv[1]) as nc:

    for key in ("UU", "VV"):

        a = nc[key][0, 0]

        if (
            np.ma.is_masked(a)
            or not np.isfinite(a).all()
            or np.max(np.abs(a)) > 200
        ):
            raise ValueError("Invalid surface " + key)

        print(
            key,
            "min =", float(a.min()),
            "max =", float(a.max()),
            "mean =", float(a.mean())
        )

print("RRFS940_SURFACE_WIND_PASS")

p = Path("namelist.input")

s = p.read_text()

s, n = re.subn(
    r"(?im)^([ \t]*sfcp_to_sfcp\s*=\s*)\.(?:false|true)\.",
    r"\g<1>.true.",
    s
)

if n != 1:
    raise ValueError("Unexpected sfcp_to_sfcp configuration")

if re.search(
    r"(?im)^\s*use_surface\s*=\s*\.false\.",
    s
):
    raise ValueError("Unexpected use_surface setting")

tmp = Path("namelist.input.new")

tmp.write_text(s)

os.replace(tmp, p)

print("RRFS940_REAL_NAMELIST_PASS")
PY

grep -Ei \
'e_vert|num_metgrid|p_top_requested|hybrid_opt|interp_type|lagrange_order|sfcp_to_sfcp|use_surface' \
    namelist.input

# ------------------------------------------------------------
# Execute REAL
# ------------------------------------------------------------

echo "===== Execute REAL ====="

srun --mpi=pmi2 -n 1 "$EXECwofs/real.exe"

grep -q 'SUCCESS COMPLETE REAL_EM INIT' \
    rsl.out.0000

if grep -iE 'Missing surface|FATAL CALLED' \
    rsl.out.0000 rsl.error.0000
then
    echo "REAL surface fallback or fatal error"
    exit 1
fi

test -s wrfinput_d01

ls -lh wrfinput_d01

ncdump -h wrfinput_d01 > wrfinput.header

# ------------------------------------------------------------
# Validate WRF initial conditions
# ------------------------------------------------------------

"$WOFS_PYTHON" - <<'PY'
import numpy as np
from netCDF4 import Dataset

with Dataset("wrfinput_d01") as nc:

    expected = {
        "west_east": 300,
        "south_north": 300,
        "bottom_top": 50,
        "soil_layers_stag": 9
    }

    for key, size in expected.items():

        if len(nc.dimensions[key]) != size:
            raise ValueError(key)

        print("[PASS]", key, size)

    if nc["Times"][0].tobytes() != b"2026-12-12_15:00:00":
        raise ValueError("Incorrect WRF initialization time")

    fields = [
        "U", "V", "U10", "V10",
        "T", "P", "PB", "PSFC",
        "QVAPOR", "T2", "Q2",
        "SMOIS", "TSLB"
    ]

    for key in fields:

        a = nc[key][0]

        if (
            np.ma.is_masked(a)
            or not np.isfinite(a).all()
            or np.max(np.abs(a)) > 1e15
        ):
            raise ValueError(key)

        print(
            "[PASS]", key,
            "min =", float(a.min()),
            "max =", float(a.max())
        )

print("RRFS940_WRFINPUT_VALIDATION_PASS")
PY

sha256sum wrfinput_d01 > wrfinput_d01.sha256

touch REAL_SUCCESS

echo "RRFS940_REAL_PASS $mem $PWD/wrfinput_d01"

date -u

