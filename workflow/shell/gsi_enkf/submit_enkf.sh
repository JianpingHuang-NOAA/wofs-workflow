#!/bin/bash
#=======================================================================
# submit_enkf.sh
#
# Purpose:
#   Submit the WoFS EnKF job with an optional GSI array dependency.
#
# Usage:
#   submit_enkf.sh \
#       RUNTIME_CONFIG ANALYSIS_TIME BACKGROUND_DIR [GSI_JOB_ID]
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -ge 3 && $# -le 4 ]] || die \
    "Usage: $0 RUNTIME_CONFIG ANALYSIS_TIME BACKGROUND_DIR [GSI_JOB_ID]"

export HOMEwofs="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd -P)"

export WOFS_PYTHON="${WOFS_PYTHON:-$HOMEwofs/python_env/bin/python3}"

[[ -x "$WOFS_PYTHON" ]] || die \
    "Missing Python interpreter: $WOFS_PYTHON"

RUNTIME_CONFIG="$(realpath -e "$1")"

ANALYSIS_TIME="$2"

BACKGROUND_DIR="$(realpath -e "$3")"

GSI_JOB_ID="${4:-}"

[[ "$ANALYSIS_TIME" =~ ^[0-9]{12}$ ]] || die \
    "Invalid analysis time: $ANALYSIS_TIME"

[[ -d "$BACKGROUND_DIR" ]] || die \
    "Invalid background directory"

#-----------------------------------------------------------------------
# Read centralized runtime configuration.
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
    raise SystemExit(
        "Runtime configuration belongs to another worktree"
    )

nmem = int(values["ENS_SIZE"])

if not 1 <= nmem <= 99:
    raise SystemExit("Invalid ensemble size")

print(nmem, values["region"], values["DA_COM_DIR"])
PY
)" || die "Cannot read runtime configuration"

read -r ENS_SIZE REGION DA_COM_DIR <<< "$SETTINGS"

GSI_COMOUT="$DA_COM_DIR/$ANALYSIS_TIME/GSI_OBSERVER"

#-----------------------------------------------------------------------
# Prevent premature execution.
#-----------------------------------------------------------------------

[[ "${ENKF_SCIENCE_CONFIG_CONFIRMED:-NO}" == YES ]] || \
    die "EnKF scientific configuration has not been confirmed"

#-----------------------------------------------------------------------
# Confirm ensemble backgrounds.
#-----------------------------------------------------------------------

for ((mem=1; mem<=ENS_SIZE; mem++)); do

    file="$BACKGROUND_DIR/wrfinput_d01.$mem"

    [[ -f "$file" && -r "$file" && -s "$file" ]] || \
        die "Missing background: $file"

done

#-----------------------------------------------------------------------
# Configure GSI dependency.
#-----------------------------------------------------------------------

DEPENDENCY=()

if [[ -n "$GSI_JOB_ID" ]]; then

    [[ "$GSI_JOB_ID" =~ ^[0-9]+$ ]] || \
        die "Invalid GSI Slurm job ID: $GSI_JOB_ID"

    DEPENDENCY=(
        "--dependency=afterok:${GSI_JOB_ID}"
        "--kill-on-invalid-dep=yes"
    )

    echo "[INFO] Waiting for GSI array: $GSI_JOB_ID"

else

    echo "[INFO] Checking completed GSI ensemble"

    for ((mem=1; mem<=ENS_SIZE; mem++)); do

        diag="$GSI_COMOUT/diag_conv_ges.${ANALYSIS_TIME}.mem${mem}"

        receipt="$GSI_COMOUT/mem${mem}.complete"

        [[ -r "$diag" && -s "$diag" ]] || \
            die "Missing GSI diagnostic: $diag"

        [[ -r "$receipt" && -s "$receipt" ]] || \
            die "Missing GSI completion receipt: $receipt"

    done

    echo "[PASS] All GSI member inputs available"

fi

#-----------------------------------------------------------------------
# Configure Slurm logs and MPI resources.
#-----------------------------------------------------------------------

LOG_DIR="${ENKF_LOG_DIR:-$HOMEwofs/logs/enkf/$REGION/$ANALYSIS_TIME}"

mkdir -p "$LOG_DIR"

# CENTRAL_DA_RESOURCES_V1
source "$HOMEwofs/ush/load_da_resources.sh"

load_da_resources "$RUNTIME_CONFIG" enkf ||
    die "Cannot load EnKF resources"

printf 'EnKF resources: %s\n' "${DA_SBATCH_ARGS[*]}"

for arg in "${DA_SBATCH_ARGS[@]}"; do
    if [[ "$arg" == --ntasks=* ]]; then
        ENKF_NTASKS="${arg#*=}"
    fi
done

#-----------------------------------------------------------------------
# Submit EnKF job.
#-----------------------------------------------------------------------

JOB_ID="$(
    sbatch \
        --parsable \
        --export=ALL \
        "${DEPENDENCY[@]}" \
        "${DA_SBATCH_ARGS[@]}" \
        --job-name="enkf_${REGION}_${ANALYSIS_TIME}" \
        --output="$LOG_DIR/enkf_%j.out" \
        --error="$LOG_DIR/enkf_%j.err" \
        "$HOMEwofs/workflow/shell/gsi_enkf/jwofs_enkf.sh" \
        "$RUNTIME_CONFIG" \
        "$ANALYSIS_TIME" \
        "$BACKGROUND_DIR"
)"

echo "[PASS] ENKF job submitted"
echo "JOB_ID        = $JOB_ID"
echo "GSI_JOB_ID    = ${GSI_JOB_ID:-none}"
echo "REGION        = $REGION"
echo "ANALYSIS_TIME = $ANALYSIS_TIME"
echo "ENS_SIZE      = $ENS_SIZE"
echo "MPI_TASKS     = $ENKF_NTASKS"
echo "LOG_DIR       = $LOG_DIR"
