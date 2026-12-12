#!/bin/bash
#=======================================================================
# Purpose:
#   Prepare prior adaptive inflation for any WoFS DA cycle.
#
# Usage:
#   prepare_enkf_prior_state.sh DA_RUNTIME_CONFIG ANALYSIS_TIME
#
# Inputs:
#   Current BACKGROUND ensemble and ensemble mean
#   Previous EnKF STATE inflation files
#
# Outputs:
#   BACKGROUND_INFLATED
#   STATE_INPUT
#
# The original BACKGROUND and previous STATE remain unchanged.
#=======================================================================


set -eo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -eq 2 ]] || \
    die "Usage: $0 DA_RUNTIME_CONFIG ANALYSIS_TIME"

RUNTIME_CONFIG="$(realpath -e "$1")"
REQUESTED_TIME="$2"

: "${HOMEwofs:?HOMEwofs must be exported}"

export HOMEwofs="$(realpath -e "$HOMEwofs")"

EXPECTED_HOME="$HOMEwofs"

source "$HOMEwofs/ush/load_gsi_runtime_environment.sh"

set -u

# Honor the J-job setting (also support standalone legacy callers).
keepdata_requested="${KEEPDATA:-${data_keep:-NO}}"
case "${keepdata_requested^^}" in
    YES|NO) ;;
    *) echo "[ERROR] KEEPDATA must be YES or NO" >&2; exit 1 ;;
esac

export WOFS_PYTHON="${WOFS_PYTHON:-$HOMEwofs/python_env/bin/python3}"

[[ -x "$WOFS_PYTHON" ]] || die "Python unavailable"

#-----------------------------------------------------------------------
# 1. Read required values from the central runtime configuration.
#-----------------------------------------------------------------------

CONFIG_EXPORTS="$(
    "$WOFS_PYTHON" - "$RUNTIME_CONFIG" <<'PY'
import re
import shlex
import sys
from pathlib import Path

required = {
    "HOMEwofs", "DA_COM_DIR", "region",
    "DA_START_CDATE", "DA_END_CDATE",
    "cycleinterval", "ENS_SIZE",
    "NLONS", "NLATS", "NLEVS",
    "PRIOR_INF", "PRIOR_INF_INITIAL",
    "PRIOR_INF_SD_INITIAL", "PRIOR_INF_DAMPING",
    "PRIOR_INF_LOWER_BOUND",
    "PRIOR_INF_UPPER_BOUND",
    "PRIOR_INF_SD_LOWER_BOUND",
}

values = {}

for line in Path(sys.argv[1]).read_text().splitlines():
    match = re.fullmatch(
        r"export\s+([A-Za-z_][A-Za-z0-9_]*)='([^']*)'\s*",
        line.strip()
    )
    if not match:
        continue

    key, value = match.groups()

    if key not in required:
        continue

    if key in values:
        raise SystemExit(f"Duplicate configuration key: {key}")

    values[key] = value

missing = required - values.keys()

if missing:
    raise SystemExit(f"Missing configuration: {sorted(missing)}")

for key, value in values.items():
    print(f"export {key}={shlex.quote(value)}")
PY
)" || die "Runtime configuration parsing failed"

eval "$CONFIG_EXPORTS"

[[ "$HOMEwofs" == "$EXPECTED_HOME" ]] || \
    die "HOMEwofs configuration mismatch"

export ANALYSIS_TIME="$REQUESTED_TIME"
export NMEM_ENKF="$ENS_SIZE"

[[ "$PRIOR_INF" == 1 ]] || die "Prior inflation is disabled"

[[ "$ENS_SIZE" =~ ^[1-9][0-9]*$ ]] || \
    die "Invalid ensemble size"

[[ "${SLURM_NTASKS:-0}" -ge "$ENS_SIZE" ]] || \
    die "Slurm allocation must have at least ENS_SIZE tasks"

#-----------------------------------------------------------------------
# 2. Derive the previous analysis time.
#-----------------------------------------------------------------------

PREVIOUS_ANALYSIS_TIME="$(
    "$WOFS_PYTHON" - <<'PY'
import os
from datetime import datetime, timedelta

def parse(value):
    if len(value) == 10:
        value += "00"
    return datetime.strptime(value, "%Y%m%d%H%M")

start = parse(os.environ["DA_START_CDATE"])
end = parse(os.environ["DA_END_CDATE"])
current = parse(os.environ["ANALYSIS_TIME"])

minutes = int(os.environ["cycleinterval"])

if minutes <= 0:
    raise SystemExit("Invalid cycling interval")

interval = timedelta(minutes=minutes)

if not start <= current <= end:
    raise SystemExit("Analysis time outside DA schedule")

if (current - start) % interval:
    raise SystemExit("Analysis time is not aligned with DA schedule")

if current == start:
    print("NONE")
else:
    print((current - interval).strftime("%Y%m%d%H%M"))
PY
)" || die "Unable to derive previous analysis time"

export PREVIOUS_ANALYSIS_TIME

CYCLE_DIR="$DA_COM_DIR/$ANALYSIS_TIME"

export BACKGROUND_DIR="$CYCLE_DIR/BACKGROUND"
# E4.37: The first cycle consumes the newly initialized state.
if [[ "$PREVIOUS_ANALYSIS_TIME" == NONE ]]; then
    export FIRST_CYCLE=1
    export PREVIOUS_STATE_DIR="$CYCLE_DIR/INITIAL_STATE"
else
    export FIRST_CYCLE=0
    export PREVIOUS_STATE_DIR="$DA_COM_DIR/$PREVIOUS_ANALYSIS_TIME/STATE"
fi
export INFLATED_DIR="$CYCLE_DIR/BACKGROUND_INFLATED"
export STATE_INPUT_DIR="$CYCLE_DIR/STATE_INPUT"

PRIOR_INF_EXE="$HOMEwofs/exec/prior_inf"
ENKF_TEMPLATE="$HOMEwofs/ush/wofs_enkf_wrf_namelist.sh"

[[ -x "$PRIOR_INF_EXE" ]] || die "Missing prior_inf executable"
[[ -s "$ENKF_TEMPLATE" ]] || die "Missing EnKF namelist template"

if [[ "$FIRST_CYCLE" == 1 ]]; then
    [[ -s "$BACKGROUND_DIR/BACKGROUND_SOURCE.txt" ]] ||
        die "Initial background publication incomplete"
else
    [[ -s "$BACKGROUND_DIR/background_complete.json" ]] ||
        die "Background publication incomplete"
fi

[[ -s "$BACKGROUND_DIR/wrfinput_d01.ensmean" ]] || \
    die "Missing background ensemble mean"

if [[ "$FIRST_CYCLE" == 1 ]]; then
    [[ -s "$PREVIOUS_STATE_DIR/initial_state.complete" ]] ||
        die "Initial inflation state incomplete"
else
    [[ -s "$PREVIOUS_STATE_DIR/state_complete.json" ]] ||
        die "Previous EnKF STATE incomplete"
fi

#-----------------------------------------------------------------------
# 3. Protect published directories.
#-----------------------------------------------------------------------

exec 9>"$CYCLE_DIR/.prior_inf.lock"
flock -n 9 || die "Prior inflation already running"

for directory in "$INFLATED_DIR" "$STATE_INPUT_DIR"; do
    [[ ! -e "$directory" && ! -L "$directory" ]] || \
        die "Output already exists: $directory"
done

"$WOFS_PYTHON" - <<'PY'
import json
import os
from pathlib import Path

bg = Path(os.environ["BACKGROUND_DIR"])
state = Path(os.environ["PREVIOUS_STATE_DIR"])

if os.environ["FIRST_CYCLE"] == "1":

    import math

    def read_receipt(path):
        result = {}
        for line in path.read_text().splitlines():
            key, value = line.split("=", 1)
            assert key not in result, key
            result[key] = value
        return result

    b = read_receipt(bg / "BACKGROUND_SOURCE.txt")
    s = read_receipt(state / "initial_state.complete")

    assert int(b["ENS_SIZE"]) == int(os.environ["ENS_SIZE"])

    assert s["status"] == "COMPLETE"
    assert s["analysis_time"] == os.environ["ANALYSIS_TIME"]
    assert int(s["ensemble_size"]) == int(os.environ["ENS_SIZE"])
    assert Path(s["background_dir"]).resolve() == bg.resolve()

    def number(value):
        return float(value.replace("D", "E").replace("d", "e"))

    for key, envkey in (
        ("prior_inf_initial", "PRIOR_INF_INITIAL"),
        ("prior_inf_sd_initial", "PRIOR_INF_SD_INITIAL"),
    ):
        assert math.isclose(
            number(s[key]),
            number(os.environ[envkey]),
            rel_tol=0,
            abs_tol=1.e-10,
        ), key

    print("[PASS] Initial inflation receipt validated")

else:

    b = json.loads((bg / "background_complete.json").read_text())
    s = json.loads((state / "state_complete.json").read_text())

    assert b["status"] == "BACKGROUND_COMPLETE"
    assert b["valid_time"] == os.environ["ANALYSIS_TIME"]
    assert b["region"] == os.environ["region"]
    assert b["ensemble_size"] == int(os.environ["ENS_SIZE"])
    assert b["completed_members"] == int(os.environ["ENS_SIZE"])

    assert s["status"] == "STATE_COMPLETE"
    assert s["analysis_time"] == os.environ["PREVIOUS_ANALYSIS_TIME"]
    assert s["inflation_validated"] is True

print("[PASS] Input publication receipts validated")
PY

#-----------------------------------------------------------------------
# 4. Prepare private writable runtime.
#-----------------------------------------------------------------------

WORK_DIR="$(mktemp -d "${DATA:?DATA is required}/prior_inf.XXXXXXXX")"

export WORK_DIR

echo "=================================================="
echo " WoFS prior adaptive inflation"
echo "=================================================="
echo "Region          : $region"
echo "Previous cycle  : $PREVIOUS_ANALYSIS_TIME"
echo "Current cycle   : $ANALYSIS_TIME"
echo "Ensemble size   : $ENS_SIZE"
echo "MPI tasks       : $SLURM_NTASKS"
echo "Damping         : $PRIOR_INF_DAMPING"
echo "Background      : $BACKGROUND_DIR"
echo "Previous STATE  : $PREVIOUS_STATE_DIR"
echo "Work directory  : $WORK_DIR"
echo "=================================================="

cd "$WORK_DIR"

for mem in $(seq 1 "$ENS_SIZE"); do
    input="$BACKGROUND_DIR/wrfinput_d01.$mem"

    [[ -s "$input" ]] || die "Missing member: $input"

    cp -L "$input" "wrfinput_d01.$mem"
    chmod u+rw "wrfinput_d01.$mem"
done

cp -L "$BACKGROUND_DIR/wrfinput_d01.ensmean" \
    wrfinput_d01.ensmean

for file in prior_inf_d01.1 prior_inf_sd_d01.1; do

    [[ -s "$PREVIOUS_STATE_DIR/$file" ]] || \
        die "Missing inflation file: $file"

    cp -L "$PREVIOUS_STATE_DIR/$file" "$file"
    chmod u+rw "$file"
done

echo "[PASS] Private ensemble and inflation state prepared"

#-----------------------------------------------------------------------
# 5. Generate the current-cycle EnKF namelist.
#-----------------------------------------------------------------------

export PDY="${ANALYSIS_TIME:0:8}"
export cyc="$((10#${ANALYSIS_TIME:8:2}))"
export subcyc="$((10#${ANALYSIS_TIME:10:2}))"

export COMIN="$WORK_DIR"

source "$ENKF_TEMPLATE"

printf '%s\n' "$enkf_namelist" > enkf.nml

# Apply central runtime values to the existing namelist template.

"$WOFS_PYTHON" - <<'PY'
import os
import re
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

    pattern = rf"(?im)^(\s*{parameter}\s*=)[^\n]*"

    text, count = re.subn(
        pattern,
        lambda m: f"{m.group(1)}{value},",
        text
    )

    if count != 1:
        raise SystemExit(f"Invalid namelist parameter: {parameter}")

path.write_text(text)

print("[PASS] Current-cycle inflation namelist generated")
PY

#-----------------------------------------------------------------------
# 6. Execute prior inflation.
#-----------------------------------------------------------------------

export OMP_NUM_THREADS=1
export LC_ALL=C
export TZ=UTC
export ATP_ENABLED=0

ulimit -s unlimited

echo "===== Execute prior_inf ====="

srun --mpi=pmi2 \
    --ntasks="$ENS_SIZE" \
    --cpus-per-task=1 \
    "$PRIOR_INF_EXE" \
    > prior_inf.log \
    2> prior_inf.err

echo "[PASS] prior_inf executable completed"

#-----------------------------------------------------------------------
# 7. Validate inflation outputs.
#-----------------------------------------------------------------------

cmp -s prior_inf_sd_d01.1 \
    "$PREVIOUS_STATE_DIR/prior_inf_sd_d01.1" || \
    die "Inflation SD changed unexpectedly"

"$WOFS_PYTHON" - <<'PY'
import os
import numpy as np
from netCDF4 import Dataset

lower = float(os.environ["PRIOR_INF_LOWER_BOUND"])
upper = float(os.environ["PRIOR_INF_UPPER_BOUND"])

minimum = float("inf")
maximum = float("-inf")

with Dataset("prior_inf_d01.1") as ds:

    if not ds.variables:
        raise SystemExit("No inflation variables")

    for name, var in ds.variables.items():

        values = var[:]

        if np.ma.getmaskarray(values).any():
            raise SystemExit(f"Masked inflation: {name}")

        if not np.isfinite(values).all():
            raise SystemExit(f"Nonfinite inflation: {name}")

        minimum = min(minimum, float(values.min()))
        maximum = max(maximum, float(values.max()))

        if values.min() < lower - 1.e-6:
            raise SystemExit(f"Inflation below lower bound: {name}")

        if values.max() > upper + 1.e-6:
            raise SystemExit(f"Inflation above upper bound: {name}")

print(f"[PASS] Inflation minimum: {minimum}")
print(f"[PASS] Inflation maximum: {maximum}")

# Verify each inflated member remains a readable WRF state.

from datetime import datetime
from netCDF4 import chartostring

expected = datetime.strptime(
    os.environ["ANALYSIS_TIME"], "%Y%m%d%H%M"
).strftime("%Y-%m-%d_%H:%M:%S")

for mem in range(1, int(os.environ["ENS_SIZE"]) + 1):

    filename = f"wrfinput_d01.{mem}"

    with Dataset(filename) as ds:

        times = chartostring(ds.variables["Times"][:]).tolist()

        if times != [expected]:
            raise SystemExit(f"Incorrect valid time: {filename}")

        for name, size in {
            "west_east": int(os.environ["NLONS"]),
            "south_north": int(os.environ["NLATS"]),
            "bottom_top": int(os.environ["NLEVS"]),
        }.items():

            if len(ds.dimensions[name]) != size:
                raise SystemExit(f"Incorrect dimension: {filename}/{name}")

        for name in ("U", "V", "W", "T", "P", "QVAPOR"):

            values = ds.variables[name][:]

            if np.ma.getmaskarray(values).any():
                raise SystemExit(f"Masked values: {filename}/{name}")

            if not np.isfinite(values).all():
                raise SystemExit(f"Nonfinite values: {filename}/{name}")

print("[PASS] All inflated background members validated")
PY

echo "[PASS] Inflation SD preserved unchanged"

#-----------------------------------------------------------------------
# 8. Prepare publication directories.
#-----------------------------------------------------------------------

BG_STAGE="$(mktemp -d "$CYCLE_DIR/.inflated.XXXXXXXX")"
STATE_STAGE="$(mktemp -d "$CYCLE_DIR/.state_input.XXXXXXXX")"

export BG_STAGE STATE_STAGE

if [[ "$FIRST_CYCLE" == 1 ]]; then

    cp --reflink=auto -p \
        "$BACKGROUND_DIR/wrfinput_d01.ensmean" \
        "$BG_STAGE/wrfinput_d01.ensmean"

    cp -p "$BACKGROUND_DIR/ensemble_mean.log" \
        "$BG_STAGE/ensemble_mean.log"

    chmod u+w "$BG_STAGE/ensemble_mean.log"

    printf '%s\n' \
        "ENSEMBLE_MEAN_STAGE=PRE_INFLATION" \
        "ENSEMBLE_MEAN_SOURCE=$BACKGROUND_DIR/wrfinput_d01.ensmean" \
        >> "$BG_STAGE/ensemble_mean.log"

    cmp -s \
        "$BACKGROUND_DIR/wrfinput_d01.ensmean" \
        "$BG_STAGE/wrfinput_d01.ensmean" ||
        die "Pre-inflation mean changed"

    echo "[PASS] First-cycle pre-inflation mean preserved"

fi

for mem in $(seq 1 "$ENS_SIZE"); do
    if [[ "${keepdata_requested^^}" == YES ]]; then
        cp --reflink=auto -p "wrfinput_d01.$mem" "$BG_STAGE/"
    else
        # Move when possible to avoid an extra ensemble-sized copy.
        # BG_STAGE remains on failure for recovery.
        mv "wrfinput_d01.$mem" "$BG_STAGE/"
    fi
done

cp -p \
    prior_inf_d01.1 \
    prior_inf_sd_d01.1 \
    enkf.nml \
    prior_inf.log \
    prior_inf.err \
    "$STATE_STAGE/"

"$WOFS_PYTHON" - <<'PY'
import json
import os
from pathlib import Path

common = {
    "region": os.environ["region"],
    "analysis_time": os.environ["ANALYSIS_TIME"],
    "previous_analysis_time": os.environ["PREVIOUS_ANALYSIS_TIME"],
    "ensemble_size": int(os.environ["ENS_SIZE"]),
    "source_background": os.environ["BACKGROUND_DIR"],
    "source_state": os.environ["PREVIOUS_STATE_DIR"],
    "inflation_damping": float(os.environ["PRIOR_INF_DAMPING"]),
    "inflation_validated": True,
    "scientific_validation_complete": False,
}

background = {
    **common,
    "status": "INFLATED_MEMBERS_COMPLETE",
    "completed_members": int(os.environ["ENS_SIZE"]),
    "ensemble_mean_included": os.environ["FIRST_CYCLE"] == "1",
    "ensemble_mean_stage": (
        "PRE_INFLATION"
        if os.environ["FIRST_CYCLE"] == "1"
        else "PENDING"
    ),
    "state_input_dir": os.environ["STATE_INPUT_DIR"],
}

state = {
    **common,
    "status": "STATE_INPUT_COMPLETE",
    "inflation_sd_unchanged": True,
    "background_dir": os.environ["INFLATED_DIR"],
    "satellite_bias_reuse_confirmed": False,
}

for directory, filename, receipt in (
    ("BG_STAGE", "inflation_complete.json", background),
    ("STATE_STAGE", "state_input_complete.json", state),
):
    path = Path(os.environ[directory]) / filename
    path.write_text(json.dumps(receipt, indent=2) + "\n")
PY

chmod 2755 "$BG_STAGE" "$STATE_STAGE"

#-----------------------------------------------------------------------
# 9. Publish processed inflation and inflated members.
#-----------------------------------------------------------------------

mv -nT "$STATE_STAGE" "$STATE_INPUT_DIR"

[[ ! -e "$STATE_STAGE" ]] || \
    die "STATE_INPUT publication failed"

mv -nT "$BG_STAGE" "$INFLATED_DIR"

[[ ! -e "$BG_STAGE" ]] || \
    die "Inflated background publication failed"

echo
echo "[PASS] STATE_INPUT published"
echo "[PASS] BACKGROUND_INFLATED published"

echo "INFLATED_BACKGROUND=$INFLATED_DIR"
echo "STATE_INPUT=$STATE_INPUT_DIR"
if [[ "$FIRST_CYCLE" == 1 ]]; then
    echo "ENSEMBLE_MEAN_PRE_INFLATION_PRESERVED"
else
    echo "ENSEMBLE_MEAN_PENDING"
fi
echo "PRIOR_INFLATION_SUCCESS"

echo "[INFO] Work directory retained: $WORK_DIR"
