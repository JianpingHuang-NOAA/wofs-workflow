#!/bin/bash
#=======================================================================
# Execute one WoFS DA cycle using existing computational components.
#
# Usage:
#   exwofs_da_cycling.sh DA_RUNTIME_CONFIG ANALYSIS_TIME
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
        lh lv u_sd v_sd w_sd t_sd td_sd qv_sd iseed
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
    die "This controller currently requires PRIOR_INF=1"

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
ENKF_DIR="$CYCLE_DIR/ENKF"
STATE_DIR="$CYCLE_DIR/STATE"

HHMM="${ANALYSIS_TIME:8:4}"

DBZ_FILE="$DA_RADAR_INPUT_DIR/$ANALYSIS_TIME/${HHMM}-dbzobs.nc"

LOG_DIR="$HOMEwofs/logs/da_cycling/$region/$ANALYSIS_TIME"

mkdir -p "$LOG_DIR"

if [[ "$FIRST_CYCLE" == 1 ]]; then
    mkdir -p "$CYCLE_DIR"
else
    [[ -d "$CYCLE_DIR" ]] ||
        die "Missing DA cycle directory"
fi

exec 9>"$CYCLE_DIR/.da_controller.lock"

flock -n 9 ||
    die "Another controller is running for this cycle"

# DA_RESTART_PROTECTION_V1

JOB_TRACK_DIR="$CYCLE_DIR/.child_jobs"

mkdir -p "$JOB_TRACK_DIR"

[[ ! -L "$JOB_TRACK_DIR" ]] ||
    die "Unexpected child-job tracking symlink"

# Reject unresolved submissions from an earlier controller.

for record in "$JOB_TRACK_DIR"/*.pending; do

    [[ -e "$record" ]] || continue

    echo "[ERROR] Unresolved child submission:"
    echo "$record"

    cat "$record"

    die "Resolve the previous child job before restarting"

done

# Record submission intent before contacting Slurm.

begin_child_submission() {

    local stage="$1"

    [[ "$stage" =~ ^[A-Za-z0-9_]+$ ]] ||
        die "Invalid child stage: $stage"

    local record="$JOB_TRACK_DIR/${stage}.pending"

    (
        set -o noclobber

        printf 'stage=%s\nanalysis_time=%s\ncontroller_job_id=%s\nstatus=SUBMITTING\n' \
            "$stage" \
            "$ANALYSIS_TIME" \
            "${SLURM_JOB_ID:-UNKNOWN}" \
            > "$record"

    ) || die "Cannot create submission record: $record"

}

# Record the child ID immediately after submission.

record_child_submission() {

    local stage="$1"
    local job_id="$2"

    [[ "$job_id" =~ ^[0-9]+$ ]] ||
        die "Invalid child job ID: $job_id"

    local record="$JOB_TRACK_DIR/${stage}.pending"

    printf 'job_id=%s\nstatus=SUBMITTED\n' \
        "$job_id" >> "$record"

    printf '%s\t%s\n' "$stage" "$job_id" \
        >> "$LOG_DIR/job_ids.tsv"

    echo "$stage JOB_ID=$job_id"

}

# Archive the submission record after successful Slurm completion.

complete_child_submission() {

    local stage="$1"
    local job_id="$2"

    local record="$JOB_TRACK_DIR/${stage}.pending"

    local completed="$JOB_TRACK_DIR/${stage}.${job_id}.complete"

    printf 'status=COMPLETED\n' >> "$record"

    mv -T -- "$record" "$completed"

    echo "[PASS] Child job record: $completed"

}



export HOMEwofs WOFS_PYTHON

export ENKF_STATE_INPUT_DIR="$STATE_INPUT_DIR"

echo "=================================================="
echo "WOFS DA CYCLING CONTROLLER"
echo "=================================================="
echo "Region:          $region"
echo "Analysis time:   $ANALYSIS_TIME"
echo "Previous cycle:  $PREVIOUS_ANALYSIS_TIME"
echo "Next cycle:      $NEXT_ANALYSIS_TIME"
echo "Ensemble size:   $ENS_SIZE"
echo "Prior inflation: $PRIOR_INF"
echo "Cycle directory: $CYCLE_DIR"
echo "REAL IC:         $REAL_IC_DIR"
echo "Radar input:     $DA_RADAR_INPUT_DIR"
echo "Satellite input: $DA_SAT_INPUT_DIR"
echo "Runtime config:  $RUNTIME_CONFIG"
echo "Log directory:   $LOG_DIR"
echo "=================================================="

#-----------------------------------------------------------------------
# Helper functions.
#-----------------------------------------------------------------------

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



# DA_DEPENDENCY_PROTECTION_V1

# DA_ACCOUNTING_AWK_COMPATIBILITY_V1


# DA_SLURM_MEMORY_ENVIRONMENT_V1
#
# Child jobs request their own Slurm memory resources.
# Do not propagate the controller's memory allocation.

unset SLURM_MEM_PER_CPU
unset SLURM_MEM_PER_GPU
unset SLURM_MEM_PER_NODE

echo "[PASS] Parent Slurm memory environment cleared"


wait_for_job() {

    local job_id="$1"
    local expected_tasks="$2"
    local stage="$3"

    local active
    local accounting
    local result
    local attempt

    local wait_limit="${DA_CHILD_WAIT_SECONDS:-5400}"
    local poll_interval="${DA_CHILD_POLL_SECONDS:-10}"

    local started
    local elapsed

    [[ "$job_id" =~ ^[0-9]+$ ]] ||
        die "Invalid Slurm job ID: $job_id"

    [[ "$expected_tasks" =~ ^[1-9][0-9]*$ ]] ||
        die "Invalid expected task count"

    [[ "$wait_limit" =~ ^[1-9][0-9]*$ ]] ||
        die "Invalid DA_CHILD_WAIT_SECONDS"

    [[ "$poll_interval" =~ ^[1-9][0-9]*$ ]] ||
        die "Invalid DA_CHILD_POLL_SECONDS"

    started="$(date +%s)"

    echo "=================================================="
    echo "Waiting for stage: $stage"
    echo "Slurm job ID:      $job_id"
    echo "Expected tasks:    $expected_tasks"
    echo "Wait limit:        $wait_limit seconds"
    echo "=================================================="

    #---------------------------------------------------------------
    # Wait until the submitted job or array leaves the queue.
    #---------------------------------------------------------------

    while true; do

        active="$(squeue -h -j "$job_id" -o '%i|%T|%r')" ||
            die "Unable to query Slurm job $job_id"

        [[ -n "$active" ]] || break

        elapsed=$(( $(date +%s) - started ))

        if (( elapsed >= wait_limit )); then

            printf '%s\n' "$active"

            echo "[ERROR] Child job wait limit exceeded" >&2
            echo "[ERROR] Stage: $stage" >&2
            echo "[ERROR] Job ID: $job_id" >&2

            # Do not cancel or overwrite the child automatically.
            # Preserve its job ID for controlled recovery.

            die "Child job requires manual review: $job_id"

        fi

        sleep "$poll_interval"

    done

    #---------------------------------------------------------------
    # Wait for Slurm accounting to register the final task states.
    #---------------------------------------------------------------

    for ((attempt=1; attempt<=30; attempt++)); do

        accounting="$(
            sacct -X -n -P -j "$job_id" \
                --format=JobID%40,State%30,ExitCode
        )" || die "Unable to query accounting for $job_id"

        result="$(
            printf '%s\n' "$accounting" |
                awk -F'|' \
                    -v id="$job_id" \
                    -v expected="$expected_tasks" '

                {
                    job = $1
                    state = $2
                    code = $3

                    gsub(/^[ \t]+|[ \t]+$/, "", job)
                    gsub(/^[ \t]+|[ \t]+$/, "", state)
                    gsub(/^[ \t]+|[ \t]+$/, "", code)

                    if (expected == 1 && job == id) {

                        task = 1

                    } else if (job ~ ("^" id "_[0-9]+$")) {

                        task = substr(job, length(id) + 2) + 0

                    } else {

                        next

                    }

                    if (task < 1 || task > expected) {

                        invalid++

                        next

                    }

                    seen[task]++

                    if (state == "COMPLETED" && code == "0:0") {

                        success[task]++

                    } else if (state ~ /^(FAILED|CANCELLED|TIMEOUT|NODE_FAIL|OUT_OF_MEMORY|BOOT_FAIL|DEADLINE|REVOKED|PREEMPTED)/) {

                        failed++

                    }

                }

                END {

                    complete = 0
                    duplicate = 0

                    for (i = 1; i <= expected; i++) {

                        if (seen[i] > 1) {

                            duplicate++

                        }

                        if (seen[i] == 1 && success[i] == 1) {

                            complete++

                        }

                    }

                    if (failed > 0 || invalid > 0 || duplicate > 0) {

                        print "FAILED"

                    } else if (complete == expected) {

                        print "SUCCESS"

                    } else {

                        print "WAIT"

                    }

                }'
        )"

        case "$result" in

            SUCCESS)

                echo "[PASS] $stage completed: $expected_tasks/$expected_tasks"

                return 0

                ;;

            FAILED)

                printf '%s\n' "$accounting"

                die "$stage failed accounting validation: $job_id"

                ;;

            WAIT)

                sleep 5

                ;;

            *)

                die "Unexpected accounting result: $result"

                ;;

        esac

    done

    printf '%s\n' "$accounting"

    die "$stage did not complete successfully: $job_id"

}


# CENTRAL_DA_RESOURCES_V1
source "$HOMEwofs/ush/load_da_resources.sh"

run_batch() {

    local stage="$1"
    local script="$2"

    shift 2

    local job_id

    local -a DA_SBATCH_ARGS=()

    load_da_resources "$RUNTIME_CONFIG" "$stage" ||
        die "Cannot load resources for $stage"

    printf 'Slurm resources: %s\n' "${DA_SBATCH_ARGS[*]}"

    echo "===== Submit $stage ====="

    begin_child_submission "$stage"

    job_id="$(
        sbatch --parsable \
            "${DA_SBATCH_ARGS[@]}" \
            --export=ALL \
            --job-name="${stage}_${region}_${HHMM}" \
            --output="$LOG_DIR/${stage}.%j.out" \
            --error="$LOG_DIR/${stage}.%j.err" \
            "$script" "$@"
    )" || die "Slurm submission failed: $stage"

    job_id="${job_id%%;*}"

    record_child_submission "$stage" "$job_id"

    wait_for_job "$job_id" 1 "$stage"

    complete_child_submission "$stage" "$job_id"

    echo "${stage}_SUCCESS"

}


#-----------------------------------------------------------------------
# 1. Validate current background and previous inflation state.
#-----------------------------------------------------------------------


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

require_file "$DBZ_FILE"

require_file \
    "$DA_RADAR_INPUT_DIR/$ANALYSIS_TIME/${HHMM}-vrobs.nc"

require_file \
    "$DA_SAT_INPUT_DIR/${HHMM}-cwpobs.nc"

require_file \
    "$DA_SAT_INPUT_DIR/${HHMM}-goes.nc"

echo "DA_OBSERVATION_INPUTS_READY"

#-----------------------------------------------------------------------
# 2. Calculate original background mean.
#-----------------------------------------------------------------------

if [[ -s "$BACKGROUND_DIR/wrfinput_d01.ensmean" ]]; then

    echo "BACKGROUND_MEAN already exists"

else

    run_batch background_mean \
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

            run_batch init_inf \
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

    run_batch prior_inf \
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

    run_batch inflated_mean \
        "$HOMEwofs/ush/prepare_da_background_mean.sh" \
        "$INFLATED_DIR" "$ENS_SIZE"

fi

require_file "$INFLATED_DIR/wrfinput_d01.ensmean"


fi

echo "DA_BACKGROUND_PREPARATION_SUCCESS"

#-----------------------------------------------------------------------
# Helper: wait for a submitted Slurm job or array.
#-----------------------------------------------------------------------



submit_and_wait() {

    local stage="$1"
    local expected_tasks="$2"
    local submit_script="$3"

    shift 3

    local output
    local job_id

    echo "===== Submit $stage ====="

    begin_child_submission "$stage"

    output="$(bash "$submit_script" "$@")" ||
        die "Submission failed: $stage"

    printf '%s\n' "$output"

    job_id="$(
        printf '%s\n' "$output" |
            awk -F'=' '
            $1 ~ /^[[:space:]]*(JOB_ID|WRF_CYCLING_JOB_ID)[[:space:]]*$/ {
                gsub(/[[:space:]]/, "", $2)
                split($2, parts, ";")
                print parts[1]
            }'
    )"

    [[ "$job_id" =~ ^[0-9]+$ ]] ||
        die "Invalid job ID for $stage: $job_id"

    record_child_submission "$stage" "$job_id"

    wait_for_job "$job_id" "$expected_tasks" "$stage"

    complete_child_submission "$stage" "$job_id"

    echo "${stage}_SUCCESS"

}

#-----------------------------------------------------------------------
# 5. Execute GSI observer.
#-----------------------------------------------------------------------

GSI_DIR="$CYCLE_DIR/GSI_OBSERVER"

check_gsi_products() {

    local member

    for ((member=1; member<=ENS_SIZE; member++)); do

        [[ -s "$GSI_DIR/diag_conv_ges.${ANALYSIS_TIME}.mem${member}" ]] ||
            return 1

        [[ -s "$GSI_DIR/diag_abi_g19_ges.${ANALYSIS_TIME}.mem${member}" ]] ||
            return 1

    done

    return 0

}

if check_gsi_products; then

    echo "Existing GSI products are available"

else

    # Do not automatically overwrite partial GSI results.
    if [[ -d "$GSI_DIR" ]] &&
       [[ -n "$(find "$GSI_DIR" -mindepth 1 -print -quit)" ]]; then

        die "Incomplete existing GSI products: $GSI_DIR"

    fi

    submit_and_wait \
        GSI_OBSERVER "$ENS_SIZE" \
        "$HOMEwofs/workflow/shell/gsi_enkf/submit_gsi_observer.sh" \
        "$RUNTIME_CONFIG" \
        "$ANALYSIS_TIME" \
        "$ASSIM_BACKGROUND_DIR"

fi

check_gsi_products ||
    die "Missing required GSI diagnostics"

echo "DA_GSI_OBSERVER_SUCCESS"

#-----------------------------------------------------------------------
# 6. Execute EnKF analysis and publish STATE.
#-----------------------------------------------------------------------

if [[ -d "$ENKF_DIR" || -d "$STATE_DIR" ]]; then

    echo "Existing EnKF products found"

else

    submit_and_wait \
        ENKF 1 \
        "$HOMEwofs/workflow/shell/gsi_enkf/submit_enkf.sh" \
        "$RUNTIME_CONFIG" \
        "$ANALYSIS_TIME" \
        "$ASSIM_BACKGROUND_DIR"

fi

require_receipt \
    "$ENKF_DIR/analysis_candidate.json" \
    ANALYSIS_CANDIDATE \
    "$ANALYSIS_TIME"

require_receipt \
    "$STATE_DIR/state_complete.json" \
    STATE_COMPLETE \
    "$ANALYSIS_TIME"

require_members "$ENKF_DIR"

require_file "$STATE_DIR/prior_inf_d01.1"

require_file "$STATE_DIR/prior_inf_sd_d01.1"

echo "DA_ENKF_SUCCESS"

#-----------------------------------------------------------------------
# 7. Stop after analysis if this is the final configured cycle
#    or if analysis-only execution has been explicitly requested.
#-----------------------------------------------------------------------

if [[ "$FINAL_CYCLE" == 1 ||
      "${DA_ANALYSIS_ONLY:-NO}" == YES ]]; then

    echo "DA analysis complete; WRF cycling not requested"

    echo "DA_CYCLE_SUCCESS"

    exit 0

fi

#-----------------------------------------------------------------------
# 8. Generate radar reflectivity locations.
#-----------------------------------------------------------------------

if [[ "$FIRST_CYCLE" == 0 ]]; then

if [[ -d "$GRID_REFL_DIR" ]]; then

    echo "Existing GRID_REFL products found"

else

    run_batch grid_refl \
        "$HOMEwofs/ush/prepare_grid_refl_obs.sh" \
        "$ANALYSIS_TIME" \
        "$DBZ_FILE" \
        "$INFLATED_DIR"

fi

require_receipt \
    "$GRID_REFL_DIR/grid_refl_complete.json" \
    GRID_REFL_COMPLETE \
    "$ANALYSIS_TIME"

# An empty reflectivity file is valid.
[[ -f "$GRID_REFL_DIR/refl_obs.txt" ]] ||
    die "Missing GRID_REFL locations"

echo "DA_GRID_REFL_SUCCESS"

else
    echo "First cycle: GRID_REFL not required"
fi

#-----------------------------------------------------------------------
# 9. Execute WRF cycling.
#-----------------------------------------------------------------------

NEXT_BACKGROUND_DIR="$DA_COM_DIR/$NEXT_ANALYSIS_TIME/BACKGROUND"

if [[ -d "$NEXT_BACKGROUND_DIR" ]]; then

    echo "Existing next-cycle background found"

else

    [[ ! -d "$DA_COM_DIR/$NEXT_ANALYSIS_TIME/.BACKGROUND.pending" ]] ||
        die "Partial next-cycle background requires recovery"

    submit_and_wait \
        WRF_CYCLING "$ENS_SIZE" \
        "$HOMEwofs/workflow/shell/wrf/submit_wrf_cycling.sh" \
        "$RUNTIME_CONFIG" \
        "$ANALYSIS_TIME" \
        "1-$ENS_SIZE"

fi

require_receipt \
    "$NEXT_BACKGROUND_DIR/background_complete.json" \
    BACKGROUND_COMPLETE \
    "$NEXT_ANALYSIS_TIME"

require_members "$NEXT_BACKGROUND_DIR"

echo "DA_WRF_CYCLING_SUCCESS"

echo "=================================================="
echo "DA_CYCLE_SUCCESS"
echo "Region:          $region"
echo "Analysis time:   $ANALYSIS_TIME"
echo "Next cycle:      $NEXT_ANALYSIS_TIME"
echo "Ensemble size:   $ENS_SIZE"
echo "Analysis:        $ENKF_DIR"
echo "Inflation state: $STATE_DIR"
echo "Next background: $NEXT_BACKGROUND_DIR"
echo "=================================================="
