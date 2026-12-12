#!/bin/bash
#=======================================================================
# Script: publish_enkf_state.sh
#
# Purpose:
#   Publish persistent EnKF inflation and satellite bias state.
#
# Usage:
#   publish_enkf_state.sh ENKF_WORK_DIR STATE_DIR ANALYSIS_TIME
#
# Platform:
#   NOAA Ursa
#=======================================================================

set -euo pipefail

if [[ $# -ne 3 ]]; then
    echo "Usage: $0 ENKF_WORK_DIR STATE_DIR ANALYSIS_TIME"
    exit 1
fi

: "${WOFS_PYTHON:?WOFS_PYTHON is required}"

SOURCE_DIR="$(realpath -e "$1")"
STATE_DIR="$(realpath -m "$2")"
ANALYSIS_TIME="$3"

[[ "$ANALYSIS_TIME" =~ ^[0-9]{12}$ ]]

STATE_PARENT="$(dirname "$STATE_DIR")"

mkdir -p "$STATE_PARENT"

exec 9>"$STATE_PARENT/.state_publish.lock"
flock -x 9

if [[ -e "$STATE_DIR" || -L "$STATE_DIR" ]]; then
    echo "[ERROR] State directory already exists: $STATE_DIR"
    exit 1
fi

STATE_FILES=(prior_inf_d01.1 prior_inf_sd_d01.1)
BIAS_FILES=(satbias_ang.out satbias_out.int)
# Conventional-only EnKF may not produce satellite bias outputs.
# Retain the strict requirement for the normal ABI-enabled workflow.
case "${ENKF_EXPECT_ABI:-YES}" in
    YES) STATE_FILES+=("${BIAS_FILES[@]}") ;;
    NO)
        if [[ -e "$SOURCE_DIR/${BIAS_FILES[0]}" || -L "$SOURCE_DIR/${BIAS_FILES[0]}" ||
              -e "$SOURCE_DIR/${BIAS_FILES[1]}" || -L "$SOURCE_DIR/${BIAS_FILES[1]}" ]]; then
            STATE_FILES+=("${BIAS_FILES[@]}")
        else
            echo "[INFO] No satellite bias output for conventional-only EnKF"
        fi
        ;;
    *) echo "[ERROR] Invalid ENKF_EXPECT_ABI" >&2; exit 1 ;;
esac

#-----------------------------------------------------------------------
# 1. Validate required source files.
#-----------------------------------------------------------------------

for file in "${STATE_FILES[@]}"; do

    if [[ ! -s "$SOURCE_DIR/$file" ]]; then
        echo "[ERROR] Missing state file: $file"
        exit 1
    fi

done

#-----------------------------------------------------------------------
# 2. Stage physical copies.
#-----------------------------------------------------------------------

TMP_STATE=$(mktemp -d "$STATE_PARENT/.STATE.XXXXXXXX")

trap 'rm -rf -- "$TMP_STATE"' EXIT

for file in "${STATE_FILES[@]}"; do

    cp -L "$SOURCE_DIR/$file" "$TMP_STATE/$file"

    chmod u+rw "$TMP_STATE/$file"

    cmp -s "$SOURCE_DIR/$file" "$TMP_STATE/$file"

    echo "[PASS] Staged $file"

done

#-----------------------------------------------------------------------
# 3. Validate inflation and generate publication receipt.
#-----------------------------------------------------------------------

"$WOFS_PYTHON" - \
    "$TMP_STATE" "$SOURCE_DIR" "$ANALYSIS_TIME" <<'PY'
import sys
import json
from pathlib import Path

import numpy as np
from netCDF4 import Dataset

state = Path(sys.argv[1])
source = sys.argv[2]
analysis_time = sys.argv[3]

statistics = {}

for filename in (
    "prior_inf_d01.1",
    "prior_inf_sd_d01.1",
):

    total = 0
    minimum = np.inf
    maximum = -np.inf

    with Dataset(state / filename) as ds:

        for var in ds.variables.values():

            if not np.issubdtype(var.dtype, np.floating):
                continue

            a = np.ma.asarray(var[:])

            if np.any(np.ma.getmaskarray(a)):
                raise SystemExit(
                    f"[ERROR] Masked values: {filename}/{var.name}"
                )

            values = np.asarray(a.data)

            if not np.all(np.isfinite(values)):
                raise SystemExit(
                    f"[ERROR] Nonfinite values: {filename}/{var.name}"
                )

            total += values.size

            minimum = min(minimum, float(values.min()))
            maximum = max(maximum, float(values.max()))

    if total == 0 or minimum <= 0:
        raise SystemExit(
            f"[ERROR] Invalid inflation values: {filename}"
        )

    statistics[filename] = {
        "values": total,
        "minimum": minimum,
        "maximum": maximum,
    }

    print(
        f"[PASS] {filename}: "
        f"min={minimum:.6f}, max={maximum:.6f}"
    )

receipt = {
    "analysis_time": analysis_time,
    "source_directory": source,
    "status": "STATE_COMPLETE",
    "inflation_validated": True,
    "satellite_bias_reuse_confirmed": False,
    "inflation_statistics": statistics,
    "files": {
        p.name: p.stat().st_size
        for p in sorted(state.iterdir())
        if p.is_file()
    },
}

(state / "state_complete.json").write_text(
    json.dumps(receipt, indent=2) + "\n"
)

PY

#-----------------------------------------------------------------------
# 4. Publish state atomically.
#-----------------------------------------------------------------------

chmod 2755 "$TMP_STATE"

mv -nT "$TMP_STATE" "$STATE_DIR"

if [[ -e "$TMP_STATE" ]]; then
    echo "[ERROR] State publication failed"
    exit 1
fi

trap - EXIT

echo "[PASS] EnKF state published: $STATE_DIR"
