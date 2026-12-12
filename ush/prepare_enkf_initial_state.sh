#!/bin/bash
#=======================================================================
# Purpose:
#   Initialize the prior adaptive inflation state for the first
#   WoFS EnKF analysis cycle.
#
# Usage:
#   prepare_enkf_initial_state.sh \
#       ANALYSIS_TIME BACKGROUND_DIR STATE_INPUT_DIR DA_RUNTIME_CONFIG
#
# Outputs:
#   prior_inf_d01.1
#   prior_inf_sd_d01.1
#
# Platform:
#   NOAA Ursa
#=======================================================================


set -eo pipefail

if [[ $# -ne 4 ]]; then
    echo "Usage: $0 ANALYSIS_TIME BACKGROUND_DIR STATE_INPUT_DIR DA_RUNTIME_CONFIG"
    exit 1
fi

# HOMEwofs must be inherited from the Slurm submission environment.
: "${HOMEwofs:?HOMEwofs must be exported before submission}"

export HOMEwofs="$(realpath -e "$HOMEwofs")"

if [[ ! -r "$HOMEwofs/ush/load_gsi_runtime_environment.sh" ]]; then
    echo "[ERROR] Invalid HOMEwofs: $HOMEwofs"
    exit 1
fi

export ANALYSIS_TIME="$1"
export BACKGROUND_DIR="$(realpath -e "$2")"
export STATE_INPUT_DIR="$(realpath -m "$3")"

export DA_RUNTIME_CONFIG="$(realpath -e "$4")"

source "$HOMEwofs/ush/load_gsi_runtime_environment.sh"

set -u

export WOFS_PYTHON="${WOFS_PYTHON:-$HOMEwofs/python_env/bin/python3}"

# CENTRAL_INITIAL_INFLATION_CONFIG_V1

EXPECTED_HOME="$HOMEwofs"

CONFIG_EXPORTS="$(
    "$WOFS_PYTHON" \
        "$HOMEwofs/ush/read_da_runtime_config.py" \
        "$DA_RUNTIME_CONFIG" \
        --format shell \
        --keys HOMEwofs DA_COM_DIR DA_START_CDATE \
        ENS_SIZE NLONS NLATS NLEVS PRIOR_INF \
        PRIOR_INF_INITIAL PRIOR_INF_SD_INITIAL \
        PRIOR_INF_DAMPING PRIOR_INF_LOWER_BOUND \
        PRIOR_INF_UPPER_BOUND PRIOR_INF_SD_LOWER_BOUND
)"

eval "$CONFIG_EXPORTS"

[[ "$HOMEwofs" == "$EXPECTED_HOME" ]] || {
    echo "[ERROR] HOMEwofs configuration mismatch"
    exit 1
}

[[ "$ANALYSIS_TIME" == "$DA_START_CDATE" ]] || {
    echo "[ERROR] Initialization requires the first DA cycle"
    exit 1
}

[[ "$PRIOR_INF" == 1 ]] || {
    echo "[ERROR] Prior inflation is disabled"
    exit 1
}

for name in ENS_SIZE NLONS NLATS NLEVS; do

    [[ "${!name}" =~ ^[1-9][0-9]*$ ]] || {
        echo "[ERROR] Invalid configuration: $name=${!name}"
        exit 1
    }

done

[[ "${SLURM_NTASKS:-0}" -ge "$ENS_SIZE" ]] || {
    echo "[ERROR] Slurm allocation must have at least ENS_SIZE tasks"
    exit 1
}

EXPECTED_CYCLE="$DA_COM_DIR/$ANALYSIS_TIME"

[[ "$BACKGROUND_DIR" == "$(realpath -e "$EXPECTED_CYCLE/BACKGROUND")" ]] || {
    echo "[ERROR] Background directory mismatch"
    exit 1
}

# Accept the new INITIAL_STATE location and retain the standalone
# initialization interface for existing callers.
[[ "$STATE_INPUT_DIR" == "$(realpath -m "$EXPECTED_CYCLE/INITIAL_STATE")" ||
   "$STATE_INPUT_DIR" == "$(realpath -m "$EXPECTED_CYCLE/STATE_INPUT")" ]] || {
    echo "[ERROR] State input directory mismatch"
    exit 1
}

export NMEM_ENKF="$ENS_SIZE"

echo "[PASS] Central initial inflation configuration loaded"
echo "Runtime configuration: $DA_RUNTIME_CONFIG"
echo "Ensemble size: $ENS_SIZE"
echo "Grid dimensions: $NLONS x $NLATS x $NLEVS"
echo "Initial inflation: $PRIOR_INF_INITIAL"
echo "Initial inflation SD: $PRIOR_INF_SD_INITIAL"

export OMP_NUM_THREADS=1
export LC_ALL=C
export TZ=UTC

INIT_INF_EXE="$HOMEwofs/exec/init_inf"
ENKF_NAMELIST="$HOMEwofs/ush/wofs_enkf_wrf_namelist.sh"

[[ "$ANALYSIS_TIME" =~ ^[0-9]{12}$ ]]
[[ -x "$INIT_INF_EXE" ]]
[[ -s "$ENKF_NAMELIST" ]]
[[ -x "$WOFS_PYTHON" ]]

if [[ -e "$STATE_INPUT_DIR" || -L "$STATE_INPUT_DIR" ]]; then
    echo "[ERROR] State directory already exists: $STATE_INPUT_DIR"
    exit 1
fi

mkdir -p "$(dirname "$STATE_INPUT_DIR")"

WORK_DIR=$(mktemp -d \
    "${DATA:?DATA is required}/init_inf.XXXXXXXX")

echo "=================================================="
echo " WoFS EnKF initial inflation preparation"
echo "=================================================="
echo "Analysis time : $ANALYSIS_TIME"
echo "Members       : $NMEM_ENKF"
echo "Background    : $BACKGROUND_DIR"
echo "Work directory: $WORK_DIR"
echo "Output        : $STATE_INPUT_DIR"
echo "=================================================="

cd "$WORK_DIR"

#-----------------------------------------------------------------------
# 1. Link the existing ensemble background files.
#-----------------------------------------------------------------------

for mem in $(seq 1 "$NMEM_ENKF"); do

    input="$BACKGROUND_DIR/wrfinput_d01.$mem"

    if [[ ! -s "$input" ]]; then
        echo "[ERROR] Missing background: $input"
        exit 1
    fi

    ln -s "$input" "wrfinput_d01.$mem"

done

#-----------------------------------------------------------------------
# Stage the background ensemble mean.
#-----------------------------------------------------------------------

if [[ ! -s "$BACKGROUND_DIR/wrfinput_d01.ensmean" ]]; then
    echo "[ERROR] Missing background ensemble mean"
    exit 1
fi

ln -s \
    "$BACKGROUND_DIR/wrfinput_d01.ensmean" \
    "$WORK_DIR/wrfinput_d01.ensmean"

echo "[PASS] Background ensemble mean linked"

#-----------------------------------------------------------------------
# 2. Generate the reference EnKF namelist.
#-----------------------------------------------------------------------

export PDY="${ANALYSIS_TIME:0:8}"
export cyc="$((10#${ANALYSIS_TIME:8:2}))"
export subcyc="$((10#${ANALYSIS_TIME:10:2}))"

export COMIN="$WORK_DIR"

source "$ENKF_NAMELIST"

printf '%s\n' "$enkf_namelist" > enkf.nml

# Apply central configuration to the initial inflation namelist.

"$WOFS_PYTHON" - <<'PY_NML'
import os
import re
import math
from pathlib import Path

mapping = {
    "nlons": "NLONS",
    "nlats": "NLATS",
    "nlevs": "NLEVS",
    "nanals": "ENS_SIZE",
    "prior_inf": "PRIOR_INF",
    "prior_inf_initial": "PRIOR_INF_INITIAL",
    "prior_inf_sd_initial": "PRIOR_INF_SD_INITIAL",
    "prior_inf_damping": "PRIOR_INF_DAMPING",
    "prior_inf_lower_bound": "PRIOR_INF_LOWER_BOUND",
    "prior_inf_upper_bound": "PRIOR_INF_UPPER_BOUND",
    "prior_inf_sd_lower_bound": "PRIOR_INF_SD_LOWER_BOUND",
}

path = Path("enkf.nml")
text = path.read_text()

for parameter, key in mapping.items():

    value = os.environ[key]

    if not re.fullmatch(
        r"[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eEdD][+-]?\d+)?",
        value
    ):
        raise SystemExit(f"Invalid numeric parameter: {key}")

    numeric = float(value.replace("D", "E").replace("d", "e"))

    if not math.isfinite(numeric):
        raise SystemExit(f"Non-finite parameter: {key}")

    pattern = rf"(?im)^([ \t]*{parameter}[ \t]*=)[^\n]*"

    text, count = re.subn(
        pattern,
        lambda m: f"{m.group(1)}{value},",
        text,
    )

    if count != 1:
        raise SystemExit(f"Invalid namelist parameter: {parameter}")

def number(key):
    return float(
        os.environ[key].replace("D", "E").replace("d", "e")
    )

initial = number("PRIOR_INF_INITIAL")
sd_initial = number("PRIOR_INF_SD_INITIAL")
lower = number("PRIOR_INF_LOWER_BOUND")
upper = number("PRIOR_INF_UPPER_BOUND")
sd_lower = number("PRIOR_INF_SD_LOWER_BOUND")

if not 0 < lower <= initial <= upper:
    raise SystemExit("Invalid initial inflation bounds")

if not 0 < sd_lower <= sd_initial:
    raise SystemExit("Invalid initial inflation SD")

path.write_text(text)

print("[PASS] Initial inflation namelist generated")
PY_NML

#-----------------------------------------------------------------------
# 3. Execute the existing inflation initialization utility.
#-----------------------------------------------------------------------

echo "===== Execute init_inf ====="

srun --mpi=pmi2 --ntasks="$ENS_SIZE" --cpus-per-task=1 "$INIT_INF_EXE" \
    < enkf.nml \
    > init_inf.log \
    2> init_inf.err

echo "[PASS] init_inf executable completed"

#-----------------------------------------------------------------------
# 4. Validate the generated NetCDF inflation files.
#-----------------------------------------------------------------------

"$WOFS_PYTHON" - <<'PY'
from netCDF4 import Dataset
from pathlib import Path
import numpy as np
import os

def number(key):
    return float(
        os.environ[key].replace("D", "E").replace("d", "e")
    )

expected = {
    "prior_inf_d01.1": number("PRIOR_INF_INITIAL"),
    "prior_inf_sd_d01.1": number("PRIOR_INF_SD_INITIAL"),
}

for filename, initial in expected.items():

    path = Path(filename)

    if not path.is_file() or path.stat().st_size == 0:
        raise SystemExit(f"[ERROR] Missing output: {filename}")

    with Dataset(path) as ds:

        for name, size in {
            "west_east": int(os.environ["NLONS"]),
            "south_north": int(os.environ["NLATS"]),
            "bottom_top": int(os.environ["NLEVS"]),
        }.items():
            if len(ds.dimensions[name]) != size:
                raise SystemExit(f"[ERROR] Incorrect dimension: {name}")

        if not ds.variables:
            raise SystemExit(f"[ERROR] No variables: {filename}")

        for name, var in ds.variables.items():

            values = var[:]

            if np.ma.getmaskarray(values).any():
                raise SystemExit(f"[ERROR] Masked values: {name}")

            if not np.allclose(values, initial, rtol=0, atol=1.e-6):
                raise SystemExit(
                    f"[ERROR] Incorrect initial values: {filename}/{name}"
                )

        print(
            f"[PASS] {filename}: "
            f"{len(ds.variables)} variables, initial={initial}"
        )

PY

#-----------------------------------------------------------------------
# 5. Publish the initialized inflation state.
#-----------------------------------------------------------------------

PUBLISH_DIR=$(mktemp -d \
    "$(dirname "$STATE_INPUT_DIR")/.state_input.XXXXXXXX")

cp -p \
    prior_inf_d01.1 \
    prior_inf_sd_d01.1 \
    enkf.nml \
    init_inf.log \
    init_inf.err \
    "$PUBLISH_DIR/"

cat > "$PUBLISH_DIR/initial_state.complete" <<EOF
analysis_time=$ANALYSIS_TIME
ensemble_size=$NMEM_ENKF
background_dir=$BACKGROUND_DIR
prior_inf_initial=$PRIOR_INF_INITIAL
prior_inf_sd_initial=$PRIOR_INF_SD_INITIAL
nlons=$NLONS
nlats=$NLATS
nlevs=$NLEVS
runtime_config=$DA_RUNTIME_CONFIG
status=COMPLETE
EOF

chmod 2755 "$PUBLISH_DIR"

mv -nT "$PUBLISH_DIR" "$STATE_INPUT_DIR"

if [[ -e "$PUBLISH_DIR" ]]; then
    echo "[ERROR] State publication failed"
    exit 1
fi

echo
echo "[PASS] Initial inflation state published"

ls -lh "$STATE_INPUT_DIR"

echo "[INFO] Work directory retained: $WORK_DIR"
