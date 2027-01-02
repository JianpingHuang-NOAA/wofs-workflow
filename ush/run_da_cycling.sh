#!/bin/bash
#=======================================================================
# Submit the WoFS multi-cycle DA workflow.
#
# Usage:
#   run_da_cycling.sh RUNTIME_CONFIG [START_TIME] [END_TIME]
#
# Optional environment:
#   DA_DRY_RUN=YES
#   DA_ACCOUNT=wofs
#   DA_PARTITION=u1-compute
#   DA_QOS=debug
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

# CENTRAL_DA_RUNTIME_CONSUMERS_V1

usage() {
    echo "Usage:"
    echo "  $0 RUNTIME_CONFIG [START_TIME] [END_TIME]"
    echo "  $0 --domain REGION [START_TIME] [END_TIME]"
    echo "  $0"
    echo
    echo "Automatic mode requires COMROOT and CDATE."
    echo "No-argument mode also requires region."
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    usage
    exit 0
fi

[[ $# -le 4 ]] || {
    usage
    exit 1
}

export HOMEwofs="$(
    cd "$(dirname "${BASH_SOURCE[0]}")/.." &&
    pwd -P
)"

export WOFS_PYTHON="${WOFS_PYTHON:-$HOMEwofs/python_env/bin/python3}"

[[ -x "$WOFS_PYTHON" ]] ||
    die "Missing Python environment"

REQUESTED_REGION=""
REQUESTED_CDATE=""
AUTO_CONFIG=NO

if [[ $# -eq 0 ]]; then

    REQUESTED_REGION="${region:?Export region first}"
    AUTO_CONFIG=YES

elif [[ "$1" == "--domain" ]]; then

    [[ $# -ge 2 ]] || die "Missing domain name"

    REQUESTED_REGION="$2"

    shift 2

    AUTO_CONFIG=YES

else

    [[ $# -le 3 ]] || die "Too many arguments"

fi

if [[ "$AUTO_CONFIG" == YES ]]; then

    : "${COMROOT:?Export COMROOT first}"
    : "${CDATE:?Export CDATE first}"

    [[ "$COMROOT" == /* ]] ||
        die "COMROOT must be absolute"

    [[ "$CDATE" =~ ^[0-9]{10}$ ]] ||
        die "CDATE must use YYYYMMDDHH"

    [[ "$REQUESTED_REGION" =~ ^[A-Za-z0-9_-]+$ ]] ||
        die "Invalid region name"

    REQUESTED_CDATE="$CDATE"

    CASE_PDY="${CDATE:0:8}"
    CASE_CYC="${CDATE:8:2}"

    CONFIG_PATH="${COMROOT%/}/wofs.${CASE_PDY}/${CASE_CYC}/${REQUESTED_REGION}/realtime.cfg.${CASE_PDY}.${REQUESTED_REGION}"

    [[ -s "$CONFIG_PATH" ]] ||
        die "Missing DOMAIN_SETUP runtime configuration: $CONFIG_PATH"

    # Normalize arguments to preserve the existing interface.
    set -- "$CONFIG_PATH" "$@"

fi

RUNTIME_CONFIG="$(realpath -e "$1")"

[[ -s "$RUNTIME_CONFIG" ]] ||
    die "Missing runtime configuration"

echo "Runtime configuration: $RUNTIME_CONFIG"

READER="$HOMEwofs/ush/read_da_runtime_config.py"

LAUNCHER_DIR="$HOMEwofs/workflow/shell/gsi-enkf"

[[ -x "$READER" && -x "$LAUNCHER_DIR/jwofs_background_prep.sh" ]] ||
    die "Missing DA workflow components"

CONFIG_EXPORTS="$(
    "$WOFS_PYTHON" "$READER" "$RUNTIME_CONFIG" \
        --format shell \
        --keys HOMEwofs region CDATE DA_COM_DIR \
        DA_START_CDATE DA_END_CDATE \
        ENS_SIZE PRIOR_INF \
        REAL_IC_COM_DIR REAL_BC_COM_DIR \
        DA_RADAR_INPUT_DIR DA_SAT_INPUT_DIR
)"

EXPECTED_HOME="$HOMEwofs"

eval "$CONFIG_EXPORTS"

[[ "$HOMEwofs" == "$EXPECTED_HOME" ]] ||
    die "Runtime configuration belongs to another checkout"

if [[ "$AUTO_CONFIG" == YES ]]; then

    [[ "$region" == "$REQUESTED_REGION" ]] ||
        die "Runtime configuration region mismatch"

    [[ "$CDATE" == "$REQUESTED_CDATE" ]] ||
        die "Runtime configuration case mismatch"

fi

for key in REAL_IC_COM_DIR REAL_BC_COM_DIR \
           DA_RADAR_INPUT_DIR DA_SAT_INPUT_DIR
do
    [[ "${!key}" == /* ]] ||
        die "Non-absolute runtime path: $key"
done

START_TIME="${2:-$DA_START_CDATE}"
END_TIME="${3:-$DA_END_CDATE}"

[[ "$PRIOR_INF" == 1 ]] ||
    die "Current workflow requires PRIOR_INF=1"

SCHEDULE="$(
    "$WOFS_PYTHON" "$READER" "$RUNTIME_CONFIG" \
        --format times \
        --start "$START_TIME" \
        --end "$END_TIME"
)"

mapfile -t CYCLES <<< "$SCHEDULE"

(( ${#CYCLES[@]} > 0 )) ||
    die "Empty DA schedule"

LAST_INDEX=$((${#CYCLES[@]} - 1))
ADVANCE_LAST="${DA_ADVANCE_LAST:-NO}"
[[ "$ADVANCE_LAST" == YES || "$ADVANCE_LAST" == NO ]] || die "Invalid DA_ADVANCE_LAST"
FINAL_CONFIGURED="$DA_END_CDATE"
[[ ${#FINAL_CONFIGURED} != 10 ]] || FINAL_CONFIGURED+=00
if [[ "$ADVANCE_LAST" == YES && "${CYCLES[$LAST_INDEX]}" == "$FINAL_CONFIGURED" ]]; then
    die "Cannot advance beyond configured DA_END_CDATE"
fi

DRY_RUN="${DA_DRY_RUN:-YES}"

[[ "$DRY_RUN" == YES || "$DRY_RUN" == NO ]] ||
    die "Invalid DA_DRY_RUN"

# Explicit selection is intended for archived cases with staged observations.
# Validate every requested cycle before submitting any jobs.
[[ -s "${DA_OBS_SELECTION_FILE:-}" ]] ||
    die "Explicit DA observation selection file is required"

if [[ -n "${DA_OBS_SELECTION_FILE:-}" ]]; then
    export DA_OBS_SELECTION_FILE="$(realpath -e -- "$DA_OBS_SELECTION_FILE")"
    parm_export="$("$WOFS_PYTHON" "$READER" "$RUNTIME_CONFIG" --format shell --keys PARMgsi)"
    eval "$parm_export"
    for time in "${CYCLES[@]}"; do
        "$WOFS_PYTHON" "$HOMEwofs/ush/prepare_da_observations.py" \
            "$DA_OBS_SELECTION_FILE" "$time" "$DA_RADAR_INPUT_DIR" \
            "$DA_SAT_INPUT_DIR" "$PARMgsi/wofs_gsiparm.anl"
    done
fi

# Check development authorization before submitting any jobs.

if [[ "$DRY_RUN" == NO ]]; then

    for flag in \
        GSI_SCIENCE_CONFIG_CONFIRMED \
        ENKF_SCIENCE_CONFIG_CONFIRMED
    do

        [[ "${!flag:-NO}" == YES ]] ||
            die "Required confirmation: $flag=YES"

    done

    if [[ -z "${DA_OBS_SELECTION_FILE:-}" ]]; then
        [[ "${GSI_ABI_INPUT_CONFIRMED:-NO}" == YES ]] || die "Required confirmation: GSI_ABI_INPUT_CONFIRMED=YES"
    fi

    if (( ${#CYCLES[@]} > 1 )) || [[ "$ADVANCE_LAST" == YES ]]; then

        [[ "${WRF_ALLOW_ANALYSIS_CANDIDATE:-NO}" == YES ]] ||
            die "WRF analysis-candidate authorization required"

    fi

fi

# DA_DEPENDENCY_PROTECTION_V1
# DA_RESTART_PROTECTION_V1
source "$HOMEwofs/ush/load_da_resources.sh"
# J-jobs own KEEPDATA defaults and cleanup. Reject invalid input before submission.
keepdata_requested="${KEEPDATA:-${data_keep:-NO}}"
case "${keepdata_requested^^}" in
    YES|NO) ;;
    *) die "KEEPDATA must be YES or NO" ;;
esac
export DA_ACCOUNT="${DA_ACCOUNT:-${DA_CONTROLLER_ACCOUNT:-wofs}}"
export DA_PARTITION="${DA_PARTITION:-${DA_CONTROLLER_PARTITION:-u1-compute}}"
export DA_QOS="${DA_QOS:-debug}"
[[ "$DA_COM_DIR" == /* && "$region" =~ ^[A-Za-z0-9_-]+$ && "$ENS_SIZE" =~ ^[1-9][0-9]?$ ]] || die "Invalid case configuration"
for cap in GSI_MAX_CONCURRENT WRF_MAX_CONCURRENT; do
    [[ -z "${!cap:-}" || "${!cap}" =~ ^[1-9][0-9]*$ ]] || die "Invalid $cap"
done
# Resolve all required resources before making any Slurm submissions.
for stage in background_prep_first background_prep_later gsi_observer enkf wrf_cycling; do
    load_da_resources "$RUNTIME_CONFIG" "$stage" || die "Invalid resources: $stage"
done
for stage in background_prep gsi_observer enkf wrf_cycling; do
    [[ -x "$LAUNCHER_DIR/jwofs_${stage}.sh" ]] || die "Missing launcher: $stage"
done
# Prevent accidental duplicate schedules. Mark each cycle before submission.
# On failure, preserve the manifest and markers; do not cancel or resubmit automatically.
if [[ "$DRY_RUN" == NO ]]; then
    mkdir -p "$DA_COM_DIR/.submissions"
    exec 9>"$DA_COM_DIR/.submissions/submit.lock"
    flock -n 9 || die "Another submission is in progress"
    for time in "${CYCLES[@]}"; do
        [[ ! -e "$DA_COM_DIR/.submissions/$time" ]] || die "Cycle already submitted: $time"
        [[ ! -e "$DA_COM_DIR/$time/background_prep.complete" ]] || die "Cycle already prepared: $time"
    done
    MANIFEST="$(mktemp "$DA_COM_DIR/.submissions/jobs.XXXXXXXX.tsv")"
    printf 'analysis_time\tstage\tjob_id\tdependency\n' > "$MANIFEST"
    echo "Manifest: $MANIFEST"
fi
# Slurm handles dependencies directly; no controller allocation or polling.
PREVIOUS_JOB_ID=""
submit_stage() {
    local stage="$1" resource="$2" array="$3"; shift 3
    local logdir="$HOMEwofs/logs/$stage/$region/$ANALYSIS_TIME"
    local -a args dep=() arr=()
    local id iarg
    load_da_resources "$RUNTIME_CONFIG" "$resource" || die "Cannot load $resource resources"
    if [[ "$stage" == background_prep && -n "${DA_BACKGROUND_PREP_WALLTIME:-}" ]]; then
        [[ "$DA_BACKGROUND_PREP_WALLTIME" =~ ^[0-9]{2,3}:[0-5][0-9]:[0-5][0-9]$ && "$DA_BACKGROUND_PREP_WALLTIME" != 00:00:00 ]] || die "Invalid DA_BACKGROUND_PREP_WALLTIME"
        for iarg in "${!DA_SBATCH_ARGS[@]}"; do
            if [[ "${DA_SBATCH_ARGS[$iarg]}" == --time=* ]]; then
                DA_SBATCH_ARGS[$iarg]="--time=$DA_BACKGROUND_PREP_WALLTIME"
            fi
        done
    fi
    [[ -z "$PREVIOUS_JOB_ID" ]] || dep=("--dependency=afterok:$PREVIOUS_JOB_ID" --kill-on-invalid-dep=yes)
    [[ -z "$array" ]] || arr=("--array=$array")
    local suffix='%j'; [[ -z "$array" ]] || suffix='%A_%a'
    args=(--parsable --export=ALL --account="$DA_ACCOUNT" --partition="$DA_PARTITION" --qos="$DA_QOS"
          "${DA_SBATCH_ARGS[@]}" "${dep[@]}" "${arr[@]}" --job-name="${stage}_${region}_${ANALYSIS_TIME}"
          --output="$logdir/${stage}_${suffix}.out" --error="$logdir/${stage}_${suffix}.err"
          "$LAUNCHER_DIR/jwofs_${stage}.sh" "$RUNTIME_CONFIG" "$ANALYSIS_TIME" "$@")
    if [[ "$DRY_RUN" == YES ]]; then
        printf '  %s: ' "$stage"; printf '%q ' sbatch "${args[@]}"; printf '\n'
        PREVIOUS_JOB_ID="DRY_${ANALYSIS_TIME}_${stage}"
        return
    fi
    mkdir -p "$logdir"
    printf '%s\t%s\tSUBMITTING\t%s\n' "$ANALYSIS_TIME" "$stage" "${PREVIOUS_JOB_ID:-none}" >> "$MANIFEST"
    id="$(sbatch "${args[@]}")" || die "Submission failed: $stage; review $MANIFEST"
    id="${id%%;*}"
    [[ "$id" =~ ^[0-9]+$ ]] || die "Unexpected Slurm job ID: $id"
    printf '%s\t%s\t%s\t%s\n' "$ANALYSIS_TIME" "$stage" "$id" "${PREVIOUS_JOB_ID:-none}" >> "$MANIFEST"
    echo "$ANALYSIS_TIME $stage JOB_ID=$id"
    PREVIOUS_JOB_ID="$id"
}
FIRST_CONFIGURED="$DA_START_CDATE"
[[ ${#FIRST_CONFIGURED} != 10 ]] || FIRST_CONFIGURED+=00
for ((i=0; i<${#CYCLES[@]}; i++)); do
    ANALYSIS_TIME="${CYCLES[$i]}"
    export DA_ANALYSIS_ONLY=NO
    if (( i == LAST_INDEX )) && [[ "$ADVANCE_LAST" == NO ]]; then export DA_ANALYSIS_ONLY=YES; fi
    if [[ "$DRY_RUN" == NO ]]; then
        (set -o noclobber; printf '%s\n' "$MANIFEST" > "$DA_COM_DIR/.submissions/$ANALYSIS_TIME") || die "Duplicate cycle submission"
    fi
    background="$DA_COM_DIR/$ANALYSIS_TIME/BACKGROUND_INFLATED"
    resource=background_prep_later
    if [[ "$ANALYSIS_TIME" == "$FIRST_CONFIGURED" ]]; then
        resource=background_prep_first
    fi
    echo "$ANALYSIS_TIME analysis_only=$DA_ANALYSIS_ONLY"
    submit_stage background_prep "$resource" ""
    submit_stage gsi_observer gsi_observer "1-$ENS_SIZE${GSI_MAX_CONCURRENT:+%$GSI_MAX_CONCURRENT}" "$background"
    submit_stage enkf enkf "" "$background"
    if [[ "$DA_ANALYSIS_ONLY" == NO ]]; then
        submit_stage wrf_cycling wrf_cycling "1-$ENS_SIZE${WRF_MAX_CONCURRENT:+%$WRF_MAX_CONCURRENT}"
    fi
done
if [[ "$DRY_RUN" == YES ]]; then
    echo DA_SCHEDULE_DRY_RUN_SUCCESS
else
    echo DA_WORKFLOW_SUBMISSION_SUCCESS
    echo "Manifest: $MANIFEST"
fi
