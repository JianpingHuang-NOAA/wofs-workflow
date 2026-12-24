#!/usr/bin/env bash
#=======================================================================
# Script: prepare_wrf_runtime.sh
#
# Purpose:
#   Prepare a private WRF cycling or forecast directory.
#
#   1. Copy member initial conditions to wrfinput_d01.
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
    "Usage: $0 MEMBER IC_DIR BC_ROOT"

MEMBER="$1"
IC_DIR="$2"
BC_ROOT="$3"

# Required runtime environment.

: "${HOMEwofs:?HOMEwofs is required}"
: "${DATA:?DATA is required}"
: "${WRF_MODE:?WRF_MODE is required}"
: "${WRF_START_TIME:?WRF_START_TIME is required}"
: "${WRF_END_TIME:?WRF_END_TIME is required}"
: "${ENS_SIZE:?ENS_SIZE is required}"
: "${HRRRE_BCS:?HRRRE_BCS is required}"
: "${WRF_E_WE:?WRF_E_WE is required}"
: "${WRF_E_SN:?WRF_E_SN is required}"
: "${WRF_TIME_STEP:?WRF_TIME_STEP is required}"
: "${WRF_RADT:?WRF_RADT is required}"
: "${WRF_HISTORY_INTERVAL:?WRF_HISTORY_INTERVAL is required}"
: "${WRF_FRAMES_PER_OUTFILE:?WRF_FRAMES_PER_OUTFILE is required}"
: "${WOFS_PYTHON:?WOFS_PYTHON is required}"

FIXwofs="${FIXwofs:-$HOMEwofs/fix}"
WRF_FIX="$FIXwofs/WRF"
WRF_STATIC_DIR="$WRF_FIX/run"

# Validate execution mode.

case "$WRF_MODE" in
    cycling|forecast)
        ;;
    *)
        die "Invalid WRF_MODE: $WRF_MODE"
        ;;
esac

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

IC_FILE="$IC_DIR/wrfinput_d01.$MEMBER"

BC_FILE="$BC_ROOT/mem${BC_MEM2}/wrfbdy_d01"

WRF_TEMPLATE="$WRF_FIX/namelist.input.member${MEMBER}"

DART_TEMPLATE="$HOMEwofs/parm/wrf_bc/input.nml.conv1"

if [[ "$WRF_MODE" == forecast ]]; then
    : "${WRF_FORECAST_TEMPLATE_DIR:?Forecast templates required}"
    : "${WRF_FORECAST_VARS:?Forecast variable list required}"
    : "${WRF_FORECAST_BC_NML:?Forecast boundary namelist required}"
    WRF_TEMPLATE="$WRF_FORECAST_TEMPLATE_DIR/namelist.input.member${MEMBER}"
    DART_TEMPLATE="$WRF_FORECAST_BC_NML"
    [[ -s "$WRF_FORECAST_VARS" ]] || die "Missing forecast variable list"
fi

NAMELIST_GENERATOR="$HOMEwofs/ush/prepare_wrf_namelist.py"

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
echo "Preparing WRF runtime"
echo "=================================================="
echo "Member:         $MEM2"
echo "BC member:      $BC_MEM2"
echo "Mode:           $WRF_MODE"
echo "Start time:     $WRF_START_TIME"
echo "End time:       $WRF_END_TIME"
echo "Time step:      $WRF_TIME_STEP"
echo "History interval: $WRF_HISTORY_INTERVAL"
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
if [[ "$WRF_MODE" == forecast ]]; then
    cp -L -- "$WRF_FORECAST_VARS" forecast_vars_d01.txt
fi

# Generate mode-specific WRF namelist.

NAMELIST_ARGS=(
    --mode "$WRF_MODE"
    --template "$WRF_TEMPLATE"
    --output "$DATA/namelist.input"
    --start "$WRF_START_TIME"
    --end "$WRF_END_TIME"
    --e-we "$WRF_E_WE"
    --e-sn "$WRF_E_SN"
    --time-step "$WRF_TIME_STEP"
    --radt "$WRF_RADT"
    --history-interval "$WRF_HISTORY_INTERVAL"
    --frames-per-outfile "$WRF_FRAMES_PER_OUTFILE"
)

if [[ -n "${WRF_ADAPTIVE_TIME_STEP_MODE:-}" ]]; then
    NAMELIST_ARGS+=(--adaptive-time-step "$WRF_ADAPTIVE_TIME_STEP_MODE")
fi

if [[ -n "${WRF_AUXHIST2_INTERVAL:-}" ]]; then

    NAMELIST_ARGS+=(
        --auxhist2-interval "$WRF_AUXHIST2_INTERVAL"
    )

fi

"$WOFS_PYTHON" "$NAMELIST_GENERATOR" "${NAMELIST_ARGS[@]}"

# Record runtime provenance.

cat > runtime_sources.txt <<EOF
member=$MEMBER
bc_member=$BC_MEMBER
wrf_mode=$WRF_MODE
wrf_start_time=$WRF_START_TIME
wrf_end_time=$WRF_END_TIME
wrf_time_step=$WRF_TIME_STEP
wrf_adaptive_time_step_mode=${WRF_ADAPTIVE_TIME_STEP_MODE:-default}
wrf_radt=$WRF_RADT
wrf_e_we=$WRF_E_WE
wrf_e_sn=$WRF_E_SN
wrf_history_interval=$WRF_HISTORY_INTERVAL
wrf_frames_per_outfile=$WRF_FRAMES_PER_OUTFILE
wrf_auxhist2_interval=${WRF_AUXHIST2_INTERVAL:-default}
ic_source=$IC_FILE
bc_source=$BC_FILE
wrf_template=$WRF_TEMPLATE
dart_template=$DART_TEMPLATE
wrf_static_dir=$WRF_STATIC_DIR
static_file_count=$STATIC_COUNT
EOF

echo "Static files staged: $STATIC_COUNT"
echo "WRF_RUNTIME_PREPARATION_SUCCESS"
