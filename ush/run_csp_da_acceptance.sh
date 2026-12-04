#!/bin/bash
#=======================================================================
# Step 16.13.5 / Step 16.14
#
# Integrated three-cycle CSP DA acceptance experiment.
#
# Platform: NOAA Ursa
# Case:     2026110215
# Domain:   CSP
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

export HOMEwofs="$(
    cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P
)"

cd "$HOMEwofs"

export CDATE=2026110215
export PDY="${CDATE:0:8}"
export cyc="${CDATE:8:2}"
export region=CSP

export DATAROOT="${DATAROOT:-/scratch3/NCEPDEV/stmp/$USER}"

export COMROOT="${COMROOT:-$DATAROOT/com/wofs/v1.0}"

export WOFS_PYTHON="${WOFS_PYTHON:-$HOMEwofs/python_env/bin/python3}"

START_TIME=202611021500
END_TIME=202611021530

COM_CASE="$COMROOT/wofs.$PDY/$cyc/$region"

SOURCE_CONFIG="$COM_CASE/realtime.cfg.$PDY.$region"

CONTROLLER="$HOMEwofs/scripts/exwofs_da_cycling.sh"

SUBMITTER="$HOMEwofs/workflow/shell/da/submit_da_cycling.sh"

#-----------------------------------------------------------------------
# 1. Confirm source integration.
#-----------------------------------------------------------------------

[[ -x "$WOFS_PYTHON" ]] ||
    die "Missing Python: $WOFS_PYTHON"

[[ -s "$SOURCE_CONFIG" ]] ||
    die "Missing runtime configuration: $SOURCE_CONFIG"

[[ -x "$SUBMITTER" ]] ||
    die "Missing DA submitter: $SUBMITTER"

for marker in \
    DA_DEPENDENCY_PROTECTION_V1 \
    DA_RESTART_PROTECTION_V1
do

    grep -qF "$marker" "$CONTROLLER" ||
        die "Required integration missing: $marker"

    echo "[PASS] $marker"

done

#-----------------------------------------------------------------------
# 2. Create an isolated acceptance experiment.
#-----------------------------------------------------------------------

ACCEPTANCE_BASE="$DATAROOT/da_acceptance/$CDATE/$region"

mkdir -p "$ACCEPTANCE_BASE"

ACCEPTANCE_ROOT="$(
    mktemp -d "$ACCEPTANCE_BASE/run.XXXXXXXX"
)"

export ACCEPTANCE_ROOT

export SOURCE_CONFIG

export ACCEPTANCE_CONFIG="$ACCEPTANCE_ROOT/realtime.cfg.$PDY.$region"

export ACCEPTANCE_DA_DIR="$ACCEPTANCE_ROOT/DA"

mkdir -p "$ACCEPTANCE_DA_DIR"

#-----------------------------------------------------------------------
# 3. Generate experiment-specific runtime configuration.
#
# Preserve all existing scientific parameters and input directories.
# Change only the DA output directory.
#-----------------------------------------------------------------------

"$WOFS_PYTHON" - <<'PY'
import os
import re

from pathlib import Path

source = Path(os.environ["SOURCE_CONFIG"])
target = Path(os.environ["ACCEPTANCE_CONFIG"])

da_dir = os.environ["ACCEPTANCE_DA_DIR"]

text = source.read_text()

pattern = r"^export DA_COM_DIR='[^']+'$"

if len(re.findall(pattern, text, re.MULTILINE)) != 1:
    raise RuntimeError(
        "Expected exactly one DA_COM_DIR assignment"
    )

updated = re.sub(
    pattern,
    f"export DA_COM_DIR='{da_dir}'",
    text,
    flags=re.MULTILINE,
)

target.write_text(updated)

print("[PASS] Acceptance configuration:", target)
print("[PASS] Isolated DA directory:", da_dir)
print("[PASS] Original configuration preserved")
PY

#-----------------------------------------------------------------------
# 4. Runtime settings.
#-----------------------------------------------------------------------

export GSI_SCIENCE_CONFIG_CONFIRMED=YES
export GSI_ABI_INPUT_CONFIRMED=YES
export ENKF_SCIENCE_CONFIG_CONFIRMED=YES

export WRF_ALLOW_ANALYSIS_CANDIDATE=YES

export WRF_CYCLING_TIME_STEP=15

export DA_CONTROLLER_ACCOUNT="${DA_CONTROLLER_ACCOUNT:-wofs}"
export DA_CONTROLLER_PARTITION="${DA_CONTROLLER_PARTITION:-u1-compute}"

export DA_CHILD_WAIT_SECONDS=5400
export DA_CHILD_POLL_SECONDS=10

#-----------------------------------------------------------------------
# 5. Experiment summary.
#-----------------------------------------------------------------------

echo
echo "=================================================="
echo "CSP DA ACCEPTANCE EXPERIMENT"
echo "=================================================="
echo "HOMEwofs:       $HOMEwofs"
echo "CDATE:          $CDATE"
echo "Domain:         $region"
echo "Start:          $START_TIME"
echo "End:            $END_TIME"
echo "Source config:  $SOURCE_CONFIG"
echo "Runtime config: $ACCEPTANCE_CONFIG"
echo "DA output:      $ACCEPTANCE_DA_DIR"
echo "=================================================="

#-----------------------------------------------------------------------
# 6. Submit the existing operational DA workflow.
#-----------------------------------------------------------------------

bash "$SUBMITTER" \
    "$ACCEPTANCE_CONFIG" \
    "$START_TIME" \
    "$END_TIME" \
    2>&1 | tee "$ACCEPTANCE_ROOT/submission.log"

echo
echo "ACCEPTANCE_ROOT=$ACCEPTANCE_ROOT"
echo "ACCEPTANCE_CONFIG=$ACCEPTANCE_CONFIG"
echo "ACCEPTANCE_DA_DIR=$ACCEPTANCE_DA_DIR"

echo "CSP_DA_ACCEPTANCE_SUBMISSION_SUCCESS"
