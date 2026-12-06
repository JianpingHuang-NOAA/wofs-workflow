#!/usr/bin/env bash
#=======================================================================
# Script: publish_da_background.sh
#
# Purpose:
#   Stage individual WRF cycling outputs and atomically publish
#   the complete next-cycle background ensemble.
#
# Usage:
#   publish_da_background.sh \
#       WRF_OUTPUT BACKGROUND_DIR MEMBER VALID_TIME
#
# Platform: NOAA Ursa
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -eq 4 ]] ||
    die "Usage: $0 WRF_OUTPUT BACKGROUND_DIR MEMBER VALID_TIME"

: "${ENS_SIZE:?ENS_SIZE is required}"
: "${WOFS_PYTHON:?WOFS_PYTHON is required}"
: "${WRF_START_TIME:?WRF_START_TIME is required}"
: "${region:?region is required}"

WRF_OUTPUT="$(realpath "$1")"
BACKGROUND_DIR="$(realpath -m "$2")"
MEMBER="$3"
VALID_TIME="$4"

[[ -s "$WRF_OUTPUT" ]] ||
    die "Missing WRF output: $WRF_OUTPUT"

[[ "$MEMBER" =~ ^[0-9]{1,3}$ ]] ||
    die "Invalid member"

[[ "$ENS_SIZE" =~ ^[1-9][0-9]*$ ]] ||
    die "Invalid ensemble size"

MEMBER=$((10#$MEMBER))

(( MEMBER >= 1 && MEMBER <= ENS_SIZE )) ||
    die "Member outside ensemble range"

[[ "$VALID_TIME" =~ ^[0-9]{12}$ ]] ||
    die "Invalid background valid time"

[[ "$(basename "$BACKGROUND_DIR")" == "BACKGROUND" ]] ||
    die "Invalid background directory name"

PARENT_DIR="$(dirname "$BACKGROUND_DIR")"

[[ "$(basename "$PARENT_DIR")" == "$VALID_TIME" ]] ||
    die "Background directory time mismatch"

STAGE_DIR="$PARENT_DIR/.BACKGROUND.pending"

LOCK_FILE="$PARENT_DIR/.background_publish.lock"

mkdir -p "$PARENT_DIR"

#-----------------------------------------------------------------------
# 1. Acquire publication lock.
#-----------------------------------------------------------------------

exec 9>"$LOCK_FILE"

flock -x 9

[[ ! -e "$BACKGROUND_DIR" && ! -L "$BACKGROUND_DIR" ]] ||
    die "BACKGROUND already published: $BACKGROUND_DIR"

mkdir -p "$STAGE_DIR/receipts"

chmod 2755 "$STAGE_DIR" "$STAGE_DIR/receipts"

MEMBER_FILE="$STAGE_DIR/wrfinput_d01.$MEMBER"

RECEIPT="$STAGE_DIR/receipts/member${MEMBER}.json"

[[ ! -e "$MEMBER_FILE" && ! -L "$MEMBER_FILE" ]] ||
    die "Member already staged: $MEMBER_FILE"

[[ ! -e "$RECEIPT" && ! -L "$RECEIPT" ]] ||
    die "Member receipt already exists: $RECEIPT"

#-----------------------------------------------------------------------
# 2. Copy validated WRF output into temporary member staging.
#-----------------------------------------------------------------------

TEMP_DIR="$(mktemp -d "$PARENT_DIR/.member${MEMBER}.XXXXXXXX")"

trap 'rm -rf -- "$TEMP_DIR"' EXIT

TEMP_FILE="$TEMP_DIR/wrfinput_d01.$MEMBER"

TEMP_RECEIPT="$TEMP_DIR/member${MEMBER}.json"

cp -L -- "$WRF_OUTPUT" "$TEMP_FILE"

chmod 644 "$TEMP_FILE"

# The copy must succeed and match size; the NetCDF time/structure is
# checked below. Avoid rereading both large files for every member.
[[ "$(stat -c %s -- "$WRF_OUTPUT")" == "$(stat -c %s -- "$TEMP_FILE")" ]] ||
    die "Background copy size mismatch"

#-----------------------------------------------------------------------
# 3. Validate time and create member completion receipt.
#-----------------------------------------------------------------------

"$WOFS_PYTHON" - \
    "$TEMP_FILE" \
    "$TEMP_RECEIPT" \
    "$MEMBER" \
    "$VALID_TIME" \
    "$WRF_START_TIME" \
    "$region" \
    "$WRF_OUTPUT" \
    "$ENS_SIZE" <<'PY'
import json
import sys
from datetime import datetime
from pathlib import Path

from netCDF4 import Dataset, chartostring

(
    filename,
    receipt,
    member,
    valid_time,
    start_time,
    region,
    source,
    ens_size,
) = sys.argv[1:]

expected = datetime.strptime(
    valid_time, "%Y%m%d%H%M"
).strftime("%Y-%m-%d_%H:%M:%S")

with Dataset(filename) as ds:

    times = chartostring(ds.variables["Times"][:])

    if len(times) != 1 or str(times[0]) != expected:
        raise SystemExit(
            f"Unexpected background time: {times}"
        )

metadata = {
    "status": "MEMBER_COMPLETE",
    "member": int(member),
    "ensemble_size": int(ens_size),
    "region": region,
    "source_analysis_time": start_time,
    "valid_time": valid_time,
    "source_file": source,
    "file_size": Path(filename).stat().st_size,
}

with open(receipt, "x") as f:
    json.dump(metadata, f, indent=2)
    f.write("\n")

print(f"Background member {member}: validated")
PY

# Publish member file first, then its completion receipt.

mv -nT -- "$TEMP_FILE" "$MEMBER_FILE"

mv -nT -- "$TEMP_RECEIPT" "$RECEIPT"

echo "BACKGROUND_MEMBER_STAGED=$MEMBER"

#-----------------------------------------------------------------------
# 4. Check ensemble completeness.
#-----------------------------------------------------------------------

COMPLETE_COUNT=0

for (( m=1; m<=ENS_SIZE; m++ )); do

    if [[ -s "$STAGE_DIR/wrfinput_d01.$m" &&
          -s "$STAGE_DIR/receipts/member${m}.json" ]]; then

        COMPLETE_COUNT=$((COMPLETE_COUNT + 1))

    fi

done

echo "Background members staged: $COMPLETE_COUNT/$ENS_SIZE"

if (( COMPLETE_COUNT < ENS_SIZE )); then

    echo "BACKGROUND_ENSEMBLE_PENDING"

    exit 0

fi

#-----------------------------------------------------------------------
# 5. Validate all member receipts.
#-----------------------------------------------------------------------

"$WOFS_PYTHON" - \
    "$STAGE_DIR" \
    "$ENS_SIZE" \
    "$VALID_TIME" \
    "$WRF_START_TIME" \
    "$region" <<'PY'
import json
import sys
from pathlib import Path

stage = Path(sys.argv[1])
ens_size = int(sys.argv[2])
valid_time = sys.argv[3]
start_time = sys.argv[4]
region = sys.argv[5]

expected_files = {
    f"wrfinput_d01.{m}"
    for m in range(1, ens_size + 1)
}

actual_files = {
    p.name
    for p in stage.glob("wrfinput_d01.*")
}

if actual_files != expected_files:
    raise SystemExit("Background member inventory mismatch")

expected_receipts = {
    f"member{m}.json"
    for m in range(1, ens_size + 1)
}

actual_receipts = {
    p.name
    for p in (stage / "receipts").glob("*.json")
}

if actual_receipts != expected_receipts:
    raise SystemExit("Background receipt inventory mismatch")

members = []

for member in range(1, ens_size + 1):

    filename = stage / f"wrfinput_d01.{member}"

    receipt = stage / "receipts" / f"member{member}.json"

    with receipt.open() as f:
        metadata = json.load(f)

    expected = {
        "status": "MEMBER_COMPLETE",
        "member": member,
        "ensemble_size": ens_size,
        "valid_time": valid_time,
        "source_analysis_time": start_time,
        "region": region,
        "file_size": filename.stat().st_size,
    }

    for key, value in expected.items():

        if metadata.get(key) != value:

            raise SystemExit(
                f"Member {member}: receipt mismatch: {key}"
            )

    members.append({
        "member": member,
        "filename": filename.name,
        "file_size": filename.stat().st_size,
    })

summary = {
    "status": "BACKGROUND_COMPLETE",
    "region": region,
    "source_analysis_time": start_time,
    "valid_time": valid_time,
    "ensemble_size": ens_size,
    "completed_members": ens_size,
    "ensemble_mean_included": False,
    "scientific_validation_complete": False,
    "members": members,
}

with (stage / "background_complete.json").open("x") as f:

    json.dump(summary, f, indent=2)
    f.write("\n")

print("All background member receipts: PASS")
PY

#-----------------------------------------------------------------------
# 6. Atomically publish complete ensemble.
#-----------------------------------------------------------------------

mv -nT -- "$STAGE_DIR" "$BACKGROUND_DIR"

[[ -s "$BACKGROUND_DIR/background_complete.json" &&
   ! -e "$STAGE_DIR" ]] ||
    die "Atomic background publication failed"

echo "BACKGROUND_ENSEMBLE_COMPLETE"
echo "BACKGROUND_DIR=$BACKGROUND_DIR"
echo "ENSEMBLE_SIZE=$ENS_SIZE"
echo "VALID_TIME=$VALID_TIME"
echo "BACKGROUND_PUBLICATION_SUCCESS"
