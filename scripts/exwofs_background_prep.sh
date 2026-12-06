#!/bin/bash
#=======================================================================
# Prepare one DA cycle background, inflation and shared observations.
#
# Usage:
#   exwofs_background_prep.sh DA_RUNTIME_CONFIG ANALYSIS_TIME
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -eq 2 ]] ||
    die "Usage: $0 DA_RUNTIME_CONFIG ANALYSIS_TIME"

: "${HOMEwofs:?}"
: "${WOFS_PYTHON:?}"

RUNTIME_CONFIG="$(realpath -e "$1")"
ANALYSIS_TIME="$2"

READER="$HOMEwofs/ush/read_da_runtime_config.py"

CONFIG_EXPORTS="$(
    "$WOFS_PYTHON" "$READER" "$RUNTIME_CONFIG" \
        --format shell \
        --keys region DATAROOT DA_COM_DIR \
        DA_START_CDATE DA_END_CDATE \
        cycleinterval ENS_SIZE PRIOR_INF \
        PRIOR_INF_INITIAL PRIOR_INF_SD_INITIAL \
        DA_RADAR_INPUT_DIR DA_SAT_INPUT_DIR REAL_IC_COM_DIR \
        CDATE
)"

eval "$CONFIG_EXPORTS"

SCHEDULE="$(
    "$WOFS_PYTHON" "$READER" "$RUNTIME_CONFIG" \
        --format schedule \
        --start "$ANALYSIS_TIME" \
        --end "$ANALYSIS_TIME"
)"

SCHEDULE_VALUES="$(
    "$WOFS_PYTHON" -c '
import json
import sys

c = json.loads(sys.argv[1])[0]

print(
    int(c["first_cycle"]),
    int(c["final_cycle"]),
    c["previous_analysis_time"] or "NONE",
    c["next_analysis_time"] or "NONE"
)
' "$SCHEDULE"
)"

read -r FIRST_CYCLE FINAL_CYCLE \
    PREVIOUS_ANALYSIS_TIME NEXT_ANALYSIS_TIME \
    <<< "$SCHEDULE_VALUES"

[[ "$FIRST_CYCLE" == 0 || "$FIRST_CYCLE" == 1 ]] ||
    die "Invalid first-cycle indicator"

[[ "$PRIOR_INF" == 1 ]] ||
    die "This workflow currently requires PRIOR_INF=1"

CYCLE_DIR="$DA_COM_DIR/$ANALYSIS_TIME"

BACKGROUND_DIR="$CYCLE_DIR/BACKGROUND"
INFLATED_DIR="$CYCLE_DIR/BACKGROUND_INFLATED"

if [[ "$FIRST_CYCLE" == 1 ]]; then
    ASSIM_BACKGROUND_DIR="$BACKGROUND_DIR"
else
    ASSIM_BACKGROUND_DIR="$INFLATED_DIR"
fi

# CENTRAL_DA_RUNTIME_CONSUMERS_V1

REAL_IC_DIR="$REAL_IC_COM_DIR"

[[ "$REAL_IC_DIR" == /* ]] ||
    die "REAL_IC_COM_DIR must be absolute"

[[ "$DA_RADAR_INPUT_DIR" == /* ]] ||
    die "DA_RADAR_INPUT_DIR must be absolute"

[[ "$DA_SAT_INPUT_DIR" == /* ]] ||
    die "DA_SAT_INPUT_DIR must be absolute"

STATE_INPUT_DIR="$CYCLE_DIR/STATE_INPUT"

PREVIOUS_STATE_DIR="$DA_COM_DIR/$PREVIOUS_ANALYSIS_TIME/STATE"

GRID_REFL_DIR="$CYCLE_DIR/GRID_REFL"
HHMM="${ANALYSIS_TIME:8:4}"
DBZ_FILE="$DA_RADAR_INPUT_DIR/$ANALYSIS_TIME/${HHMM}-dbzobs.nc"
: "${DATA:?DATA is required}"
mkdir -p "$CYCLE_DIR"
exec 8>"$CYCLE_DIR/.background_prep.lock"
flock -n 8 || die "Another BACKGROUND_PREP is running"
[[ ! -e "$CYCLE_DIR/background_prep.complete" ]] || die "Cycle already prepared"

require_file() {
    [[ -s "$1" ]] || die "Missing required file: $1"
}

require_receipt() {

    "$WOFS_PYTHON" - "$1" "$2" "$3" <<'PY'
import json
import sys

filename, expected_status, expected_time = sys.argv[1:]

with open(filename) as f:
    info = json.load(f)

if info.get("status") != expected_status:
    raise RuntimeError(f"Invalid receipt status: {filename}")

actual_time = info.get(
    "analysis_time", info.get("valid_time")
)

if actual_time != expected_time:
    raise RuntimeError(f"Invalid receipt time: {filename}")

print("Receipt validated:", filename)
PY
}

require_members() {

    local directory="$1"
    local member

    for ((member=1; member<=ENS_SIZE; member++)); do

        require_file "$directory/wrfinput_d01.$member"

    done

    echo "Validated $ENS_SIZE member files: $directory"
}



if [[ "$FIRST_CYCLE" == 1 ]]; then

    if [[ ! -d "$BACKGROUND_DIR" ]]; then

        bash "$HOMEwofs/ush/prepare_da_background.sh" \
            "$REAL_IC_DIR" \
            "$BACKGROUND_DIR" \
            "$ENS_SIZE"

    fi

    require_file "$BACKGROUND_DIR/BACKGROUND_SOURCE.txt"

    grep -Fxq "ENS_SIZE=$ENS_SIZE" \
        "$BACKGROUND_DIR/BACKGROUND_SOURCE.txt" ||
        die "Incorrect initial background ensemble size"

    grep -Fxq "REAL_IC_DIR=$(realpath -e "$REAL_IC_DIR")" \
        "$BACKGROUND_DIR/BACKGROUND_SOURCE.txt" ||
        die "Incorrect initial background source"

else

    require_receipt \
        "$BACKGROUND_DIR/background_complete.json" \
        BACKGROUND_COMPLETE \
        "$ANALYSIS_TIME"

    require_receipt \
        "$PREVIOUS_STATE_DIR/state_complete.json" \
        STATE_COMPLETE \
        "$PREVIOUS_ANALYSIS_TIME"

    require_file "$PREVIOUS_STATE_DIR/prior_inf_d01.1"

    require_file "$PREVIOUS_STATE_DIR/prior_inf_sd_d01.1"

fi

require_members "$BACKGROUND_DIR"

# Stage one immutable observation snapshot per cycle, using the exact
# filenames expected by the existing GSI observation operators.
OBS_DIR="$CYCLE_DIR/OBS_INPUT"
if [[ ! -d "$OBS_DIR" ]]; then
    mkdir "$DATA/obs_input"
    cp -L -- "$DBZ_FILE" "$DATA/obs_input/dbzobs.nc"
    cp -L -- "$DA_RADAR_INPUT_DIR/$ANALYSIS_TIME/${HHMM}-vrobs.nc" "$DATA/obs_input/vrobs.nc"
    cp -L -- "$DA_SAT_INPUT_DIR/${HHMM}-cwpobs.nc" "$DATA/obs_input/cwpobs.nc"
    cp -L -- "$DA_SAT_INPUT_DIR/${HHMM}-goes.nc" "$DATA/obs_input/abig19.nc"
    for file in dbzobs.nc vrobs.nc cwpobs.nc abig19.nc; do
        require_file "$DATA/obs_input/$file"
    done
    obs_stage="$(mktemp -d "$CYCLE_DIR/.obs_input.XXXXXXXX")"
    cp -p -- "$DATA/obs_input/"*.nc "$obs_stage/"
    chmod a-w "$obs_stage/"*.nc
    chmod 2755 "$obs_stage"
    mv -nT -- "$obs_stage" "$OBS_DIR"
    [[ ! -e "$obs_stage" ]] || die "OBS_INPUT publication failed"
fi
for file in dbzobs.nc vrobs.nc cwpobs.nc abig19.nc; do
    require_file "$OBS_DIR/$file"
done
echo "DA_OBSERVATION_INPUTS_READY"

#-----------------------------------------------------------------------
# 2. Calculate original background mean.
#-----------------------------------------------------------------------

if [[ -s "$BACKGROUND_DIR/wrfinput_d01.ensmean" ]]; then

    echo "BACKGROUND_MEAN already exists"

else

    "$HOMEwofs/ush/prepare_da_background_mean.sh" \
        "$BACKGROUND_DIR" "$ENS_SIZE"

fi

require_file "$BACKGROUND_DIR/wrfinput_d01.ensmean"

#-----------------------------------------------------------------------
# 3. Apply prior adaptive inflation.
#-----------------------------------------------------------------------


if [[ "$FIRST_CYCLE" == 1 ]]; then

    if [[ -d "$STATE_INPUT_DIR" ]]; then

        echo "Existing initial inflation state found"

    else

        # CENTRAL_INITIAL_INFLATION_CONFIG_V1

        (

            "$HOMEwofs/ush/prepare_enkf_initial_state.sh" \
                "$ANALYSIS_TIME" \
                "$BACKGROUND_DIR" \
                "$STATE_INPUT_DIR" \
                "$RUNTIME_CONFIG"
        )

    fi

    require_file "$STATE_INPUT_DIR/initial_state.complete"

    grep -Fxq "analysis_time=$ANALYSIS_TIME" \
        "$STATE_INPUT_DIR/initial_state.complete" ||
        die "Incorrect initial inflation time"

    grep -Fxq "ensemble_size=$ENS_SIZE" \
        "$STATE_INPUT_DIR/initial_state.complete" ||
        die "Incorrect initial inflation ensemble size"

    grep -Fxq "background_dir=$BACKGROUND_DIR" \
        "$STATE_INPUT_DIR/initial_state.complete" ||
        die "Incorrect initial inflation background"

    grep -Fxq "status=COMPLETE" \
        "$STATE_INPUT_DIR/initial_state.complete" ||
        die "Initial inflation state is incomplete"

    require_file "$STATE_INPUT_DIR/prior_inf_d01.1"

    require_file "$STATE_INPUT_DIR/prior_inf_sd_d01.1"

    "$WOFS_PYTHON" - \
        "$STATE_INPUT_DIR/initial_state.complete" \
        "$PRIOR_INF_INITIAL" \
        "$PRIOR_INF_SD_INITIAL" <<'PY_RECEIPT'
import sys
import math
from pathlib import Path

filename, initial, sd_initial = sys.argv[1:]

values = {}

for line in Path(filename).read_text().splitlines():
    key, value = line.split("=", 1)

    if key in values:
        raise SystemExit(f"Duplicate receipt key: {key}")

    values[key] = value

def number(value):
    return float(value.replace("D", "E").replace("d", "e"))

for key, expected in (
    ("prior_inf_initial", initial),
    ("prior_inf_sd_initial", sd_initial),
):
    actual = number(values[key])

    if not math.isclose(
        actual,
        number(expected),
        rel_tol=0,
        abs_tol=1.e-10,
    ):
        raise SystemExit(f"Initial inflation receipt mismatch: {key}")

print("[PASS] Initial inflation receipt parameters verified")
PY_RECEIPT

    echo "DA_INITIAL_INFLATION_SUCCESS"

else

if [[ -d "$INFLATED_DIR" || -d "$STATE_INPUT_DIR" ]]; then

    echo "Existing inflation products found"

else

    "$HOMEwofs/ush/prepare_enkf_prior_state.sh" \
        "$RUNTIME_CONFIG" "$ANALYSIS_TIME"

fi

require_receipt \
    "$INFLATED_DIR/inflation_complete.json" \
    INFLATED_MEMBERS_COMPLETE \
    "$ANALYSIS_TIME"

require_receipt \
    "$STATE_INPUT_DIR/state_input_complete.json" \
    STATE_INPUT_COMPLETE \
    "$ANALYSIS_TIME"

require_members "$INFLATED_DIR"

require_file "$STATE_INPUT_DIR/prior_inf_d01.1"

require_file "$STATE_INPUT_DIR/prior_inf_sd_d01.1"

#-----------------------------------------------------------------------
# 4. Calculate inflated background mean.
#-----------------------------------------------------------------------

if [[ -s "$INFLATED_DIR/wrfinput_d01.ensmean" ]]; then

    echo "INFLATED_MEAN already exists"

else

    "$HOMEwofs/ush/prepare_da_background_mean.sh" \
        "$INFLATED_DIR" "$ENS_SIZE"

fi

require_file "$INFLATED_DIR/wrfinput_d01.ensmean"


fi

echo "DA_BACKGROUND_PREPARATION_SUCCESS"

#-----------------------------------------------------------------------
# GRID_REFL uses the inflated prior mean, not the EnKF analysis.
# Compute it once here for Step 4, avoiding a fifth scheduled job.
if [[ "$FIRST_CYCLE" == 0 && "$FINAL_CYCLE" == 0 && "${DA_ANALYSIS_ONLY:-NO}" != YES ]]; then
    if [[ ! -d "$GRID_REFL_DIR" ]]; then
        "$HOMEwofs/ush/prepare_grid_refl_obs.sh" "$ANALYSIS_TIME" "$OBS_DIR/dbzobs.nc" "$INFLATED_DIR"
    fi
    require_receipt "$GRID_REFL_DIR/grid_refl_complete.json" GRID_REFL_COMPLETE "$ANALYSIS_TIME"
    [[ -f "$GRID_REFL_DIR/refl_obs.txt" ]] || die "Missing GRID_REFL locations"
fi
printf 'analysis_time=%s\nbackground_dir=%s\nstatus=COMPLETE\n' "$ANALYSIS_TIME" "$(realpath -e "$ASSIM_BACKGROUND_DIR")" > "$DATA/background_prep.complete"
receipt="$(mktemp "$CYCLE_DIR/.background_prep.XXXXXXXX")"
cp -- "$DATA/background_prep.complete" "$receipt"
chmod 644 "$receipt"
mv -T -- "$receipt" "$CYCLE_DIR/background_prep.complete"
echo BACKGROUND_PREP_SUCCESS
