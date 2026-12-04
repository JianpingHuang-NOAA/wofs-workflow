#!/bin/bash
#=======================================================================
# Submit the WoFS multi-cycle DA workflow.
#
# Usage:
#   submit_da_cycling.sh RUNTIME_CONFIG [START_TIME] [END_TIME]
#
# Optional environment:
#   DA_DRY_RUN=YES
#   DA_CONTROLLER_ACCOUNT=wofs
#   DA_CONTROLLER_PARTITION=u1-compute
#   DA_CONTROLLER_WALLTIME=02:00:00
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
    cd "$(dirname "${BASH_SOURCE[0]}")/../../.." &&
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

LAUNCHER="$HOMEwofs/workflow/shell/da/jwofs_da_cycling.sh"

[[ -x "$READER" && -x "$LAUNCHER" ]] ||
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
    die "Current controller requires PRIOR_INF=1"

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

DRY_RUN="${DA_DRY_RUN:-NO}"

[[ "$DRY_RUN" == YES || "$DRY_RUN" == NO ]] ||
    die "Invalid DA_DRY_RUN"

# Check development authorization before submitting any jobs.

if [[ "$DRY_RUN" == NO ]]; then

    for flag in \
        GSI_SCIENCE_CONFIG_CONFIRMED \
        GSI_ABI_INPUT_CONFIRMED \
        ENKF_SCIENCE_CONFIG_CONFIRMED
    do

        [[ "${!flag:-NO}" == YES ]] ||
            die "Required confirmation: $flag=YES"

    done

    if (( ${#CYCLES[@]} > 1 )); then

        [[ "${WRF_ALLOW_ANALYSIS_CANDIDATE:-NO}" == YES ]] ||
            die "WRF analysis-candidate authorization required"

    fi

fi

# CENTRAL_DA_RESOURCES_V1
source "$HOMEwofs/ush/load_da_resources.sh"

load_da_resources "$RUNTIME_CONFIG" controller ||
    die "Cannot load controller resources"

printf 'Controller resources: %s\n' "${DA_SBATCH_ARGS[*]}"

echo "=================================================="
echo "WOFS MULTI-CYCLE DA WORKFLOW"
echo "=================================================="
echo "Region:        $region"
echo "Case:          $CDATE"
echo "Start:         ${CYCLES[0]}"
echo "End:           ${CYCLES[$LAST_INDEX]}"
echo "Cycles:        ${#CYCLES[@]}"
echo "Ensemble size: $ENS_SIZE"
echo "Dry run:       $DRY_RUN"
echo "=================================================="

PREVIOUS_JOB_ID=""

if [[ "$DRY_RUN" == NO ]]; then

    SUBMISSION_DIR="$HOMEwofs/logs/da_cycling/$region"

    mkdir -p "$SUBMISSION_DIR"

    MANIFEST="$(mktemp \
        "$SUBMISSION_DIR/submission.${CDATE}.XXXXXXXX")"

    printf 'analysis_time\tjob_id\tdependency\tanalysis_only\n' \
        > "$MANIFEST"

    echo "Submission manifest: $MANIFEST"

fi

for ((i=0; i<${#CYCLES[@]}; i++)); do

    ANALYSIS_TIME="${CYCLES[$i]}"

    if (( i == LAST_INDEX )); then
        ANALYSIS_ONLY=YES
    else
        ANALYSIS_ONLY=NO
    fi

    if [[ "$DRY_RUN" == YES ]]; then

        printf '%s  analysis_only=%s\n' \
            "$ANALYSIS_TIME" "$ANALYSIS_ONLY"

        continue

    fi

    LOG_DIR="$HOMEwofs/logs/da_cycling/$region/$ANALYSIS_TIME"

    mkdir -p "$LOG_DIR"

    DEPENDENCY=()

    if [[ -n "$PREVIOUS_JOB_ID" ]]; then

        DEPENDENCY+=(
            "--dependency=afterok:$PREVIOUS_JOB_ID"
        )

    fi

    JOB_ID="$(
        export DA_ANALYSIS_ONLY="$ANALYSIS_ONLY"

        sbatch --parsable \
            --kill-on-invalid-dep=yes \
            --export=ALL \
            --account="${DA_CONTROLLER_ACCOUNT:-wofs}" \
            --partition="${DA_CONTROLLER_PARTITION:-u1-compute}" \
            "${DA_SBATCH_ARGS[@]}" \
            "${DEPENDENCY[@]}" \
            --job-name="da_${region}_${ANALYSIS_TIME}" \
            --output="$LOG_DIR/controller.%j.out" \
            --error="$LOG_DIR/controller.%j.err" \
            "$LAUNCHER" \
            "$RUNTIME_CONFIG" \
            "$ANALYSIS_TIME"
    )" || die "Submission failed at $ANALYSIS_TIME"

    JOB_ID="${JOB_ID%%;*}"

    [[ "$JOB_ID" =~ ^[0-9]+$ ]] ||
        die "Invalid Slurm job ID: $JOB_ID"

    printf '%s\t%s\t%s\t%s\n' \
        "$ANALYSIS_TIME" \
        "$JOB_ID" \
        "${PREVIOUS_JOB_ID:-none}" \
        "$ANALYSIS_ONLY" \
        >> "$MANIFEST"

    echo "Submitted $ANALYSIS_TIME: JOB_ID=$JOB_ID"

    PREVIOUS_JOB_ID="$JOB_ID"

done

if [[ "$DRY_RUN" == YES ]]; then

    echo "DA_SCHEDULE_DRY_RUN_SUCCESS"

else

    echo "DA_WORKFLOW_SUBMISSION_SUCCESS"
    echo "Manifest: $MANIFEST"

fi
