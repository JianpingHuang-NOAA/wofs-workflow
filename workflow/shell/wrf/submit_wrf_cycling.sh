#!/usr/bin/env bash
#=======================================================================
# Script: submit_wrf_cycling.sh
#
# Purpose:
#   Submit WRF cycling ensemble members on NOAA Ursa.
#
# Usage:
#   submit_wrf_cycling.sh \
#       DA_RUNTIME_CONFIG ANALYSIS_TIME [MEMBERS] [ENKF_JOB_ID]
#
# Examples:
#   MEMBERS=1       Single-member execution
#   MEMBERS=2-36    Remaining 35 members
#   MEMBERS=all     Complete ensemble
#
# Platform: NOAA Ursa
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -ge 2 && $# -le 4 ]] ||
    die "Usage: $0 DA_RUNTIME_CONFIG ANALYSIS_TIME [MEMBERS] [ENKF_JOB_ID]"

DA_RUNTIME_CONFIG="$(realpath "$1")"

ANALYSIS_TIME="$2"

MEMBERS="${3:-all}"

ENKF_JOB_ID="${4:-}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

export HOMEwofs="${HOMEwofs:-$(realpath "$SCRIPT_DIR/../../..")}"

export HOMEwofs="$(realpath "$HOMEwofs")"

: "${WOFS_PYTHON:?WOFS_PYTHON must be exported}"

[[ -x "$WOFS_PYTHON" ]] ||
    die "Invalid WOFS_PYTHON"

[[ -s "$DA_RUNTIME_CONFIG" ]] ||
    die "Missing runtime configuration"

[[ "$ANALYSIS_TIME" =~ ^[0-9]{12}$ ]] ||
    die "Invalid ANALYSIS_TIME"

LAUNCHER="$SCRIPT_DIR/jwofs_wrf_cycling.sh"

[[ -x "$LAUNCHER" ]] ||
    die "Missing Slurm launcher"

#-----------------------------------------------------------------------
# 1. Read ensemble size and region from runtime configuration.
#-----------------------------------------------------------------------

CONFIG_VALUES="$(
    "$WOFS_PYTHON" - "$DA_RUNTIME_CONFIG" <<'PY'
import re
import sys

values = {}

with open(sys.argv[1]) as f:

    for line in f:

        line = line.strip()

        match = re.fullmatch(
            r"export\s+(ENS_SIZE|region)="
            r"'([A-Za-z0-9_]+)'",
            line
        )

        if not match:
            match = re.fullmatch(
                r"setenv\s+(ENS_SIZE|region)"
                r"\s+([A-Za-z0-9_]+)",
                line
            )

        if match:

            key, value = match.groups()

            if key in values:
                raise SystemExit(
                    f"Duplicate variable: {key}"
                )

            values[key] = value

for key in ("ENS_SIZE", "region"):

    if key not in values:
        raise SystemExit(f"Missing variable: {key}")

ens_size = int(values["ENS_SIZE"])

if ens_size <= 0:
    raise SystemExit("Invalid ensemble size")

print(ens_size, values["region"])
PY
)" || die "Unable to read runtime configuration"

read -r ENS_SIZE REGION <<< "$CONFIG_VALUES"

#-----------------------------------------------------------------------
# 2. Validate selected ensemble members.
#-----------------------------------------------------------------------

if [[ "$MEMBERS" == "all" ]]; then

    MEMBERS="1-${ENS_SIZE}"

fi

"$WOFS_PYTHON" - "$MEMBERS" "$ENS_SIZE" <<'PY'
import re
import sys

selection = sys.argv[1]
ens_size = int(sys.argv[2])

members = set()

for item in selection.split(","):

    match = re.fullmatch(
        r"([1-9]\d*)(?:-([1-9]\d*))?",
        item
    )

    if not match:
        raise SystemExit(
            f"Invalid member selection: {item}"
        )

    first = int(match.group(1))
    last = int(match.group(2) or first)

    if not 1 <= first <= last <= ens_size:
        raise SystemExit(
            f"Member outside ensemble range: {item}"
        )

    for member in range(first, last + 1):

        if member in members:
            raise SystemExit(
                f"Duplicate member: {member}"
            )

        members.add(member)

print(f"Selected members: {len(members)}")
PY

#-----------------------------------------------------------------------
# 3. Development safeguard.
#-----------------------------------------------------------------------

[[ "${WRF_ALLOW_ANALYSIS_CANDIDATE:-NO}" == "YES" ]] ||
    die "Set WRF_ALLOW_ANALYSIS_CANDIDATE=YES"

#-----------------------------------------------------------------------
# 4. Slurm resource configuration.
#-----------------------------------------------------------------------

ACCOUNT="${WRF_ACCOUNT:-wofs}"

PARTITION="${WRF_PARTITION:-u1-compute}"

QOS="${WRF_QOS:-debug}"

# CENTRAL_DA_RESOURCES_V1
source "$HOMEwofs/ush/load_da_resources.sh"

load_da_resources "$DA_RUNTIME_CONFIG" wrf_cycling ||
    die "Cannot load WRF cycling resources"

for arg in "${DA_SBATCH_ARGS[@]}"; do
    case "$arg" in
        --ntasks=*) NTASKS="${arg#*=}" ;;
        --mem-per-cpu=*) MEM_PER_CPU="${arg#*=}" ;;
        --time=*) WALLTIME="${arg#*=}" ;;
    esac
done

LOG_DIR="${WRF_LOG_DIR:-$HOMEwofs/logs/wrf_cycling/$REGION/$ANALYSIS_TIME}"

mkdir -p "$LOG_DIR"

ARRAY_SPEC="$MEMBERS"

# Optional limit on simultaneous ensemble members.

if [[ -n "${WRF_MAX_CONCURRENT:-}" ]]; then

    [[ "$WRF_MAX_CONCURRENT" =~ ^[1-9][0-9]*$ ]] ||
        die "Invalid WRF_MAX_CONCURRENT"

    ARRAY_SPEC="${MEMBERS}%${WRF_MAX_CONCURRENT}"

fi

SBATCH_ARGS=(
    --parsable
    --export=ALL
    --account="$ACCOUNT"
    --partition="$PARTITION"
    --qos="$QOS"
    "${DA_SBATCH_ARGS[@]}"
    --array="$ARRAY_SPEC"
    --job-name="wrfcyc_${REGION}_${ANALYSIS_TIME}"
    --output="$LOG_DIR/wrf_cycling.%A_%a.out"
    --error="$LOG_DIR/wrf_cycling.%A_%a.err"
)

#-----------------------------------------------------------------------
# 5. Optional EnKF dependency.
#-----------------------------------------------------------------------

if [[ -n "$ENKF_JOB_ID" ]]; then

    [[ "$ENKF_JOB_ID" =~ ^[0-9]+$ ]] ||
        die "Invalid EnKF job ID"

    SBATCH_ARGS+=(
        --dependency="afterok:$ENKF_JOB_ID"
        --kill-on-invalid-dep=yes
    )

fi

#-----------------------------------------------------------------------
# 6. Submit WRF cycling.
#-----------------------------------------------------------------------

echo "=================================================="
echo "Submitting WRF cycling"
echo "=================================================="
echo "Region:       $REGION"
echo "Analysis:     $ANALYSIS_TIME"
echo "Ensemble:     $ENS_SIZE"
echo "Array:        $ARRAY_SPEC"
echo "MPI tasks:    $NTASKS"
echo "Account:      $ACCOUNT"
echo "Partition:    $PARTITION"
echo "QOS:          $QOS"
echo "Memory/CPU:   $MEM_PER_CPU"
echo "Wall time:    $WALLTIME"
echo "Dependency:   ${ENKF_JOB_ID:-none}"
echo "Log directory: $LOG_DIR"
echo "=================================================="

JOB_ID="$(
    sbatch "${SBATCH_ARGS[@]}" \
        "$LAUNCHER" \
        "$DA_RUNTIME_CONFIG" \
        "$ANALYSIS_TIME"
)" || die "Slurm submission failed"

echo "WRF_CYCLING_JOB_ID=$JOB_ID"
echo "WRF_CYCLING_SUBMISSION_SUCCESS"
