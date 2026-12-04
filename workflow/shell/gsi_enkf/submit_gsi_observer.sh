#!/bin/bash
#=======================================================================
# Purpose:
#   Submit the GSI_OBSERVER ensemble using the centralized ENS_SIZE.
#
# Usage:
#   submit_gsi_observer.sh \
#       RUNTIME_CONFIG ANALYSIS_TIME BACKGROUND_DIR
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -eq 3 ]] || die \
    "Usage: $0 RUNTIME_CONFIG ANALYSIS_TIME BACKGROUND_DIR"

export HOMEwofs="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd -P)"

export WOFS_PYTHON="${WOFS_PYTHON:-$HOMEwofs/python_env/bin/python3}"

[[ -x "$WOFS_PYTHON" ]] || die \
    "Missing Python interpreter: $WOFS_PYTHON"

RUNTIME_CONFIG="$(realpath -e "$1")"

ANALYSIS_TIME="$2"

BACKGROUND_DIR="$(realpath -e "$3")"

[[ "$ANALYSIS_TIME" =~ ^[0-9]{12}$ ]] || die \
    "Invalid analysis time: $ANALYSIS_TIME"

[[ -d "$BACKGROUND_DIR" ]] || die \
    "Invalid background directory"

#-----------------------------------------------------------------------
# Read ensemble size and domain from runtime configuration.
#-----------------------------------------------------------------------

SETTINGS="$(
    "$WOFS_PYTHON" - \
        "$HOMEwofs" "$RUNTIME_CONFIG" <<'PY'
import sys
from pathlib import Path

home = Path(sys.argv[1]).resolve()
config = Path(sys.argv[2])

sys.path.insert(0, str(home / "ush"))

from read_domain_runtime_config import read_domain_config

values = read_domain_config(config)

if Path(values["HOMEwofs"]).resolve() != home:
    raise SystemExit("Runtime configuration belongs to another worktree")

nmem = int(values["ENS_SIZE"])

if not 1 <= nmem <= 99:
    raise SystemExit("Invalid ensemble size")

print(nmem, values["region"])
PY
)" || die "Cannot read runtime configuration"

read -r ENS_SIZE REGION <<< "$SETTINGS"

#-----------------------------------------------------------------------
# Prevent premature execution.
#-----------------------------------------------------------------------

[[ "${GSI_SCIENCE_CONFIG_CONFIRMED:-NO}" == YES ]] || \
    die "GSI scientific configuration has not been confirmed"

#-----------------------------------------------------------------------
# Confirm ensemble backgrounds before submission.
#-----------------------------------------------------------------------

for ((mem=1; mem<=ENS_SIZE; mem++)); do

    file="$BACKGROUND_DIR/wrfinput_d01.$mem"

    [[ -f "$file" && -r "$file" && -s "$file" ]] || \
        die "Missing background: $file"

done

#-----------------------------------------------------------------------
# Submit the Slurm array.
#-----------------------------------------------------------------------

LOG_DIR="${GSI_LOG_DIR:-$HOMEwofs/logs/gsi_observer/$REGION/$ANALYSIS_TIME}"

mkdir -p "$LOG_DIR"

# CENTRAL_DA_RESOURCES_V1
source "$HOMEwofs/ush/load_da_resources.sh"

load_da_resources "$RUNTIME_CONFIG" gsi_observer ||
    die "Cannot load GSI resources"

printf 'GSI resources: %s\n' "${DA_SBATCH_ARGS[*]}"

JOB_ID="$(
    sbatch \
        --parsable \
        --export=ALL \
        "${DA_SBATCH_ARGS[@]}" \
        --array="1-${ENS_SIZE}" \
        --job-name="gsi_${REGION}_${ANALYSIS_TIME}" \
        --output="$LOG_DIR/gsi_%A_%a.out" \
        --error="$LOG_DIR/gsi_%A_%a.err" \
        "$HOMEwofs/workflow/shell/gsi_enkf/jwofs_gsi_observer.sh" \
        "$RUNTIME_CONFIG" \
        "$ANALYSIS_TIME" \
        "$BACKGROUND_DIR"
)"

echo "[PASS] GSI_OBSERVER array submitted"
echo "JOB_ID        = $JOB_ID"
echo "REGION        = $REGION"
echo "ANALYSIS_TIME = $ANALYSIS_TIME"
echo "ENS_SIZE      = $ENS_SIZE"
echo "LOG_DIR       = $LOG_DIR"
