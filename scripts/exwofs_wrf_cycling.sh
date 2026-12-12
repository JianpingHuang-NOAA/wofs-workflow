#!/usr/bin/env bash
#=======================================================================
# Script: exwofs_wrf_cycling.sh
#
# Purpose:
#   Execute one WRF ensemble member for DA cycling using shared
#   WRF runtime preparation, validation and execution utilities.
#
# Platform: NOAA Ursa
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

#-----------------------------------------------------------------------
# 1. Required runtime environment.
#-----------------------------------------------------------------------

for name in \
    HOMEwofs \
    DATA \
    MEMBER \
    ANALYSIS_DIR \
    BC_ROOT \
    BACKGROUND_COMOUT \
    WRF_MODE \
    WRF_START_TIME \
    WRF_END_TIME \
    WRF_TIME_STEP \
    WRF_RADT \
    WRF_HISTORY_INTERVAL \
    WRF_FRAMES_PER_OUTFILE \
    WRF_E_WE \
    WRF_E_SN \
    WRF_EXE \
    UPDATE_WRF_BC_EXE \
    WRF_NTASKS \
    WOFS_PYTHON \
    NOISE_FLAG \
    ENS_SIZE \
    NLONS \
    NLATS \
    NLEVS
do
    [[ -n "${!name:-}" ]] ||
        die "Missing runtime variable: $name"
done

[[ "$WRF_MODE" == "cycling" ]] ||
    die "Incorrect WRF_MODE: $WRF_MODE"

[[ -d "$DATA" ]] ||
    die "Missing DATA directory"

[[ -n "${SLURM_JOB_ID:-}" ]] ||
    die "Slurm allocation required"

CHECK_WRF="$HOMEwofs/ush/check_wrf_state.py"

cd "$DATA"

echo "=================================================="
echo "EXWOFS_WRF_CYCLING"
echo "=================================================="
echo "Member:       $MEMBER"
echo "Start time:   $WRF_START_TIME"
echo "End time:     $WRF_END_TIME"
echo "Time step:    $WRF_TIME_STEP"
echo "WRF tasks:    $WRF_NTASKS"
echo "DATA:         $DATA"
echo "=================================================="

#-----------------------------------------------------------------------
# 2. Prepare private WRF runtime.
#-----------------------------------------------------------------------

"$HOMEwofs/ush/prepare_wrf_runtime.sh" \
    "$MEMBER" \
    "$ANALYSIS_DIR" \
    "$BC_ROOT"

#-----------------------------------------------------------------------
# 3. Validate initial and boundary conditions.
#-----------------------------------------------------------------------

"$WOFS_PYTHON" "$CHECK_WRF" \
    --type ic \
    --file "$DATA/wrfinput_d01" \
    --start "$WRF_START_TIME" \
    --nx "$NLONS" \
    --ny "$NLATS" \
    --nz "$NLEVS"

"$WOFS_PYTHON" "$CHECK_WRF" \
    --type bc \
    --file "$DATA/wrfbdy_d01" \
    --start "$WRF_START_TIME" \
    --end "$WRF_END_TIME"

#-----------------------------------------------------------------------
# 4. Apply cycling perturbation policy.
#-----------------------------------------------------------------------

case "$NOISE_FLAG" in

    0)
        echo "Additive noise disabled for first cycle"
        ;;

    1)
        : "${GRID_REFL_DIR:?GRID_REFL_DIR is required}"

        "$HOMEwofs/ush/apply_additive_noise.sh" \
            "$GRID_REFL_DIR" \
            "$MEMBER" \
            "$WRF_START_TIME"

        ;;


    *)
        die "Invalid NOISE_FLAG: $NOISE_FLAG"
        ;;

esac

#-----------------------------------------------------------------------
# 5. Execute shared WRF runtime.
#-----------------------------------------------------------------------

"$HOMEwofs/ush/run_wrf.sh"

#-----------------------------------------------------------------------
# 6. Locate and validate next-cycle background.
#-----------------------------------------------------------------------

WRF_OUTPUT_TIME="$(
    "$WOFS_PYTHON" - "$WRF_END_TIME" <<'PY'
import sys
from datetime import datetime

print(
    datetime.strptime(
        sys.argv[1], "%Y%m%d%H%M"
    ).strftime("%Y-%m-%d_%H:%M:%S")
)
PY
)"

WRF_OUTPUT="$DATA/wrfout_d01_${WRF_OUTPUT_TIME}"

[[ -s "$WRF_OUTPUT" ]] ||
    die "Missing WRF output: $WRF_OUTPUT"

"$WOFS_PYTHON" "$CHECK_WRF" \
    --type output \
    --file "$WRF_OUTPUT" \
    --start "$WRF_END_TIME" \
    --end "$WRF_END_TIME" \
    --nx "$NLONS" \
    --ny "$NLATS" \
    --nz "$NLEVS"

#-----------------------------------------------------------------------
# 7. Stage validated member for ensemble publication.
#
# The publication utility will publish BACKGROUND only when
# all ensemble members have been staged successfully.
#-----------------------------------------------------------------------

# Publish essential member logs before DATA cleanup.
log_dir="$DA_CYCLE_DIR/WRF_CYCLING/mem$(printf '%02d' "$MEMBER")/$(basename "$DATA")"
mkdir -p "$(dirname "$log_dir")"
log_stage="$(mktemp -d "$(dirname "$log_dir")/.logs.XXXXXXXX")"
for file in rsl.out.0000 rsl.error.0000 OUTPUT.wrf OUTPUT.update_wrf_bc namelist.input; do
    [[ ! -f "$file" ]] || cp -p -- "$file" "$log_stage/"
done
mv -nT -- "$log_stage" "$log_dir"
[[ ! -e "$log_stage" ]] || die "WRF log publication failed"

"$HOMEwofs/ush/publish_da_background.sh" \
    "$WRF_OUTPUT" \
    "$BACKGROUND_COMOUT" \
    "$MEMBER" \
    "$WRF_END_TIME"

echo "=================================================="
echo "EXWOFS_WRF_CYCLING_SUCCESS"
echo "Member:     $MEMBER"
echo "Start time: $WRF_START_TIME"
echo "End time:   $WRF_END_TIME"
echo "Member output staged successfully"
echo "Target ensemble directory: $BACKGROUND_COMOUT"
echo "DATA:       $DATA"
echo "=================================================="
