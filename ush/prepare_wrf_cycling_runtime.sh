#!/usr/bin/env bash
#=======================================================================
# Script: prepare_wrf_cycling_runtime.sh
#
# Purpose:
#   Prepare a private WRF cycling directory for one ensemble member.
#
#   1. Copy EnKF analysis to wrfinput_d01.
#   2. Copy mapped REAL BC to wrfbdy_d01.
#   3. Link validated WRF static files.
#   4. Copy boundary update configuration.
#   5. Generate member-specific WRF namelist.
#
# Platform: NOAA Ursa
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

[[ $# -eq 3 ]] || die \
    "Usage: $0 MEMBER ANALYSIS_DIR BC_ROOT"

MEMBER="$1"
ANALYSIS_DIR="$2"
BC_ROOT="$3"

# Required runtime environment.

: "${HOMEwofs:?HOMEwofs is required}"
: "${DATA:?DATA is required}"
: "${ANALYSIS_TIME:?ANALYSIS_TIME is required}"
: "${NEXT_ANALYSIS_TIME:?NEXT_ANALYSIS_TIME is required}"
: "${ENS_SIZE:?ENS_SIZE is required}"
: "${HRRRE_BCS:?HRRRE_BCS is required}"
: "${NLONS:?NLONS is required}"
: "${NLATS:?NLATS is required}"
: "${DTinner:?DTinner is required}"
: "${radt1:?radt1 is required}"
: "${WOFS_PYTHON:?WOFS_PYTHON is required}"

FIXwofs="${FIXwofs:-$HOMEwofs/fix}"
WRF_FIX="$FIXwofs/WRF"
WRF_STATIC_DIR="$WRF_FIX/run"

# Validate member number.

[[ "$MEMBER" =~ ^[0-9]{1,3}$ ]] ||
    die "Invalid member: $MEMBER"

MEMBER=$((10#$MEMBER))

[[ "$ENS_SIZE" =~ ^[1-9][0-9]*$ ]] ||
    die "Invalid ENS_SIZE"

[[ "$HRRRE_BCS" =~ ^[1-9][0-9]*$ ]] ||
    die "Invalid HRRRE_BCS"

(( MEMBER >= 1 && MEMBER <= ENS_SIZE )) ||
    die "Member outside ensemble range"

BC_MEMBER=$(( (MEMBER - 1) % HRRRE_BCS + 1 ))

printf -v MEM2 '%02d' "$MEMBER"
printf -v BC_MEM2 '%02d' "$BC_MEMBER"

# Define source files.

IC_FILE="$ANALYSIS_DIR/wrfinput_d01.$MEMBER"

BC_FILE="$BC_ROOT/mem${BC_MEM2}/wrfbdy_d01"

WRF_TEMPLATE="$WRF_FIX/namelist.input.member${MEMBER}"

DART_TEMPLATE="$HOMEwofs/parm/wrf_bc/input.nml.conv1"

NAMELIST_GENERATOR="$HOMEwofs/ush/prepare_wrf_cycling_namelist.py"

# Validate runtime inputs.

for file in \
    "$IC_FILE" \
    "$BC_FILE" \
    "$WRF_TEMPLATE" \
    "$DART_TEMPLATE" \
    "$NAMELIST_GENERATOR" \
    "$WRF_STATIC_DIR/LANDUSE.TBL"
do
    [[ -s "$file" ]] ||
        die "Missing or empty input: $file"
done

[[ -x "$WOFS_PYTHON" ]] ||
    die "Python executable unavailable: $WOFS_PYTHON"

[[ -d "$DATA" ]] ||
    die "Private DATA directory does not exist"

DATA="$(realpath "$DATA")"

cd "$DATA"

# Never overwrite existing runtime files.

for file in \
    wrfinput_d01 \
    wrfbdy_d01 \
    namelist.input \
    input.nml \
    wrfinput_mean \
    runtime_sources.txt
do
    [[ ! -e "$file" && ! -L "$file" ]] ||
        die "Runtime file already exists: $file"
done

echo "=================================================="
echo "Preparing WRF cycling runtime"
echo "=================================================="
echo "Member:         $MEM2"
echo "BC member:      $BC_MEM2"
echo "Analysis time:  $ANALYSIS_TIME"
echo "Next cycle:     $NEXT_ANALYSIS_TIME"
echo "DATA:           $DATA"
echo "IC source:      $IC_FILE"
echo "BC source:      $BC_FILE"
echo "WRF template:   $WRF_TEMPLATE"
echo "=================================================="

# Physical copies are required.
# The boundary update executable modifies wrfbdy_d01.

cp -L -- "$IC_FILE" wrfinput_d01
cp -L -- "$BC_FILE" wrfbdy_d01

chmod u+rw wrfinput_d01 wrfbdy_d01

# Link shared, read-only WRF runtime tables.

STATIC_COUNT=0

shopt -s nullglob

for file in "$WRF_STATIC_DIR"/*; do

    [[ -f "$file" ]] || continue

    name="$(basename "$file")"

    [[ ! -e "$name" && ! -L "$name" ]] ||
        die "Static file collision: $name"

    ln -s -- "$file" "$name"

    STATIC_COUNT=$((STATIC_COUNT + 1))

done

shopt -u nullglob

(( STATIC_COUNT > 0 )) ||
    die "No WRF static files staged"

# Preserve original DART boundary update configuration.

cp -L -- "$DART_TEMPLATE" input.nml

# Generate WRF namelist.
# NLONS/NLATS are unstaggered dimensions.
# WRF e_we/e_sn are staggered dimensions.

"$WOFS_PYTHON" "$NAMELIST_GENERATOR" \
    --template "$WRF_TEMPLATE" \
    --output "$DATA/namelist.input" \
    --start "$ANALYSIS_TIME" \
    --end "$NEXT_ANALYSIS_TIME" \
    --e-we "$((NLONS + 1))" \
    --e-sn "$((NLATS + 1))" \
    --time-step "$DTinner" \
    --radt "$radt1"

# Record runtime provenance.

cat > runtime_sources.txt <<EOF
member=$MEMBER
bc_member=$BC_MEMBER
analysis_time=$ANALYSIS_TIME
next_analysis_time=$NEXT_ANALYSIS_TIME
ic_source=$IC_FILE
bc_source=$BC_FILE
wrf_template=$WRF_TEMPLATE
dart_template=$DART_TEMPLATE
wrf_static_dir=$WRF_STATIC_DIR
static_file_count=$STATIC_COUNT
EOF

echo "Static files staged: $STATIC_COUNT"
echo "WRF_RUNTIME_PREPARATION_SUCCESS"
