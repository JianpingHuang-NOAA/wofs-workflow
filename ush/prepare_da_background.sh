#!/bin/bash
#=======================================================================
# prepare_da_background.sh
#
# Purpose:
#   Prepare the initial DA background ensemble from existing
#   WPS REAL IC products without duplicating large NetCDF files.
#
# Usage:
#   prepare_da_background.sh REAL_IC_DIR BACKGROUND_DIR ENS_SIZE
#
# Platform:
#   NOAA Ursa
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -eq 3 ]] || die \
    "Usage: $0 REAL_IC_DIR BACKGROUND_DIR ENS_SIZE"

REAL_IC_DIR="$(realpath -e "$1")"
BACKGROUND_DIR="$(realpath -m "$2")"
ENS_SIZE="$3"

[[ -d "$REAL_IC_DIR" ]] || die \
    "Missing REAL IC directory"

[[ "$ENS_SIZE" =~ ^[1-9][0-9]*$ ]] || die \
    "Invalid ensemble size"

(( ENS_SIZE <= 99 )) || die \
    "Ensemble size exceeds supported member numbering"

#-----------------------------------------------------------------------
# Confirm all source members before creating the background directory.
#-----------------------------------------------------------------------

for ((mem=1; mem<=ENS_SIZE; mem++)); do

    printf -v MEM2 '%02d' "$mem"

    SRC="$REAL_IC_DIR/mem${MEM2}/wrfinput_d01_ic"

    [[ -f "$SRC" && -r "$SRC" && -s "$SRC" ]] || \
        die "Missing source: $SRC"

done

#-----------------------------------------------------------------------
# Prepare background directory.
#-----------------------------------------------------------------------

[[ ! -e "$BACKGROUND_DIR" && ! -L "$BACKGROUND_DIR" ]] || \
    die "Background directory already exists: $BACKGROUND_DIR"

PARENT="$(dirname "$BACKGROUND_DIR")"

mkdir -p "$PARENT"

TMP_DIR="$(mktemp -d "$PARENT/.background.XXXXXXXX")"

trap 'rm -rf -- "$TMP_DIR"' EXIT

for ((mem=1; mem<=ENS_SIZE; mem++)); do

    printf -v MEM2 '%02d' "$mem"

    SRC="$REAL_IC_DIR/mem${MEM2}/wrfinput_d01_ic"

    ln -s "$SRC" "$TMP_DIR/wrfinput_d01.$mem"

    [[ -r "$TMP_DIR/wrfinput_d01.$mem" ]] || \
        die "Invalid background link for member $mem"

    echo "[PASS] Background member $MEM2"

done

#-----------------------------------------------------------------------
# Record background provenance.
#-----------------------------------------------------------------------

cat > "$TMP_DIR/BACKGROUND_SOURCE.txt" <<EOF
REAL_IC_DIR=$REAL_IC_DIR
ENS_SIZE=$ENS_SIZE
SOURCE_TYPE=WPS_REAL_IC
STAGING_METHOD=SYMLINK
EOF

chmod 2755 "$TMP_DIR"

mv -nT -- "$TMP_DIR" "$BACKGROUND_DIR"

[[ ! -e "$TMP_DIR" ]] || die \
    "Background publication failed"

trap - EXIT

echo "=================================================="
echo "[PASS] DA background ensemble prepared"
echo "REAL_IC_DIR    = $REAL_IC_DIR"
echo "BACKGROUND_DIR = $BACKGROUND_DIR"
echo "ENS_SIZE       = $ENS_SIZE"
echo "=================================================="
