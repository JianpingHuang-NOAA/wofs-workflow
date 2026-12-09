#!/bin/bash
#=======================================================================
# exwofs_enkf.sh
#
# Purpose:
#   Calculate ensemble-mean observation innovations,
#   execute the WoFS EnKF, and publish analyzed members.
#
# Scientific baseline:
#   Hongli Wang's WoFS v1.0 reference workflow.
#   Commit: 878c0e195f2f4541e8a8fa27ee81003fd3b10776
#
# Platform:
#   NOAA Ursa
#=======================================================================

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

stage_file() {
    local src="$1"
    local dst="$2"

    [[ -f "$src" && -r "$src" && -s "$src" ]] || \
        die "Missing or empty input: $src"

    cp -L -- "$src" "$dst"

    chmod u+rw "$dst"
}

#-----------------------------------------------------------------------
# 1. Initialize runtime environment.
#-----------------------------------------------------------------------

: "${DATA:?DATA is required}"
: "${ANALYSIS_TIME:?ANALYSIS_TIME is required}"
: "${NMEM_ENKF:?NMEM_ENKF is required}"
: "${BACKGROUND_DIR:?BACKGROUND_DIR is required}"
: "${GSI_COMOUT:?GSI_COMOUT is required}"
: "${ENKF_COMOUT:?ENKF_COMOUT is required}"
: "${DA_STATE_DIR:?DA_STATE_DIR is required}"
: "${ENKF_EXE:?ENKF_EXE is required}"
: "${pgmout:?pgmout is required}"

[[ "${ENKF_SCIENCE_CONFIG_CONFIRMED:-NO}" == YES ]] || \
    die "EnKF scientific configuration has not been confirmed"

[[ -n "${SLURM_JOB_ID:-}" ]] || \
    die "EnKF must run inside a Slurm allocation"

cd "$DATA"

export LC_ALL=C
export TZ=UTC

export ATP_ENABLED=0
export MALLOC_MMAP_MAX=0
export MALLOC_TRIM_THRESHOLD_=134217728

export OMP_STACKSIZE=500M
export KMP_STACKSIZE=1024m
export OMP_NUM_THREADS="${SLURM_CPUS_PER_TASK:-1}"

ulimit -s 512000

echo "=================================================="
echo " WoFS EnKF execution"
echo "=================================================="
echo "Analysis time : $ANALYSIS_TIME"
echo "Members       : $NMEM_ENKF"
echo "DATA          : $DATA"
echo "=================================================="

#-----------------------------------------------------------------------
# 2. Protect original ensemble backgrounds.
#
# The reference EnKF uses identical background and analysis
# filename prefixes. Physical private copies are required.
#-----------------------------------------------------------------------

echo "===== Stage ensemble backgrounds ====="

for ((mem=1; mem<=NMEM_ENKF; mem++)); do

    file="wrfinput_d01.$mem"

    stage_file "$BACKGROUND_DIR/$file" "$file"

    echo "[STAGED] $file"

done

#-----------------------------------------------------------------------
# 3. Stage EnKF fixed files.
#-----------------------------------------------------------------------

echo "===== Stage EnKF FIX files ====="

stage_file "$ANAVINFO" anavinfo

stage_file "$SATINFO" satinfo

stage_file "$CONVINFO" convinfo

stage_file "$OBSLOCINFO" obs_locinfo

# Stage satellite bias inputs for the initial EnKF analysis.
# Bias-state cycling will be integrated separately.

stage_file "$SATBIASINE" satbias_in

stage_file "$SATBIASPC" satbias_pc

stage_file "$FIXgsi/wofs_satbias_angle" satbias_angle

#-----------------------------------------------------------------------
# 4. Stage inflation state.
#
# Until initialization and cycling are confirmed, require
# an explicitly prepared state directory when PRIOR_INF=1.
#-----------------------------------------------------------------------

#-----------------------------------------------------------------------
# Stage the background ensemble mean.
#-----------------------------------------------------------------------

stage_file \
    "$BACKGROUND_DIR/wrfinput_d01.ensmean" \
    wrfinput_d01.ensmean

echo "[PASS] Background ensemble mean staged"

if [[ "$PRIOR_INF" == 1 ]]; then

    : "${ENKF_STATE_INPUT_DIR:?Inflation state directory is required}"

    stage_file \
        "$ENKF_STATE_INPUT_DIR/prior_inf_d01.1" \
        prior_inf_d01.1

    stage_file \
        "$ENKF_STATE_INPUT_DIR/prior_inf_sd_d01.1" \
        prior_inf_sd_d01.1

fi

#-----------------------------------------------------------------------
# 5. Calculate ensemble-mean observation innovations.
#-----------------------------------------------------------------------

echo "===== Calculate ensemble-mean innovations ====="

OBSTYPES=(conv abi_g16 abi_g18 abi_g19)
if [[ "${ENKF_EXPECT_ABI:-YES}" == NO ]]; then
    OBSTYPES=(conv)
fi

for OBTYPE in "${OBSTYPES[@]}"; do

    export OBTYPE

    prefix="diag_${OBTYPE}_ges"

    available=0

    for ((mem=1; mem<=NMEM_ENKF; mem++)); do

        src="$GSI_COMOUT/${prefix}.${ANALYSIS_TIME}.mem${mem}"

        if [[ -f "$src" && -r "$src" && -s "$src" ]]; then

            available=$((available + 1))

        fi

    done

    echo "$OBTYPE: $available/$NMEM_ENKF diagnostics"

    if (( available == 0 )); then

        [[ "$OBTYPE" != conv ]] || \
            die "Missing conventional diagnostics"

        echo "[INFO] No $OBTYPE diagnostics available"

        continue

    fi

    if (( available != NMEM_ENKF )); then

        die "Incomplete ensemble diagnostics for $OBTYPE"

    fi

    # Select the innovation utility according to diagnostic format.

    if [[ "$OBTYPE" == conv ]]; then

        INNOV_EXE="$INNOV_MEAN_CONV_EXE"

    else

        INNOV_EXE="${ENKF_RADIANCE_INNOV_EXE:-$INNOV_MEAN_RADIANCE_EXE}"

    fi

    [[ -x "$INNOV_EXE" ]] || \
        die "Missing innovation executable: $INNOV_EXE"

    # Convert COM member numbering to three-digit numbering.

    for ((mem=1; mem<=NMEM_ENKF; mem++)); do

        member="$(printf '%03d' "$mem")"

        src="$GSI_COMOUT/${prefix}.${ANALYSIS_TIME}.mem${mem}"

        stage_file "$src" "${prefix}.mem${member}"

    done

    unset innov_namelist

    source "$INNOV_NAMELIST"

    [[ -n "${innov_namelist:-}" ]] || \
        die "Empty innovation namelist for $OBTYPE"

    printf '%s\n' "$innov_namelist" > namelist.innov

    cp namelist.innov "namelist.innov_${OBTYPE}"

    if "$INNOV_EXE" \
        > "diag_mean.${OBTYPE}.output" 2>&1
    then

        echo "[PASS] Innovation mean executable: $OBTYPE"

    else

        rc=$?

        echo "[ERROR] Innovation mean failed: $OBTYPE" >&2

        exit "$rc"

    fi

    [[ -s "${prefix}.ensmean" ]] || \
        die "Missing ensemble mean: ${prefix}.ensmean"

    echo "[PASS] Generated ${prefix}.ensmean"

done

#-----------------------------------------------------------------------
# 6. Generate EnKF namelist.
#
# COMIN MUST point to private DATA, not the original background
# directory, because the namelist uses COMIN as datapath.
#-----------------------------------------------------------------------

export COMIN="$DATA"
export PDY="${ANALYSIS_TIME:0:8}"

# Avoid Bash octal interpretation for hours 08 and 09.

export cyc="$((10#${ANALYSIS_TIME:8:2}))"
export subcyc="$((10#${ANALYSIS_TIME:10:2}))"

unset enkf_namelist

source "$ENKF_NAMELIST"

[[ -n "${enkf_namelist:-}" ]] || \
    die "Empty EnKF namelist"

printf '%s\n' "$enkf_namelist" > enkf.nml

echo "===== Generated EnKF namelist ====="

cat enkf.nml

#-----------------------------------------------------------------------
# 7. Execute EnKF.
#-----------------------------------------------------------------------

[[ -x "$ENKF_EXE" ]] || \
    die "Missing EnKF executable: $ENKF_EXE"

echo "===== Execute WoFS EnKF ====="

echo "MPI tasks   : ${SLURM_NTASKS:-unknown}"
echo "OMP threads : $OMP_NUM_THREADS"
echo "Output log  : $pgmout"

if srun --mpi=pmi2 "$ENKF_EXE" \
    < enkf.nml \
    > "$pgmout" \
    2> "$DATA/errfile"
then

    echo "[PASS] EnKF executable completed"

else

    rc=$?

    echo "[ERROR] EnKF failed: rc=$rc" >&2

    exit "$rc"

fi

#-----------------------------------------------------------------------
# 8. Check analyzed ensemble files.
#
# Basic structural validation only. Scientific validation
# will be performed during the representative CSP case.
#-----------------------------------------------------------------------

echo "===== Check analyzed ensemble ====="

"$WOFS_PYTHON" - <<'PY'
import os
from pathlib import Path
from netCDF4 import Dataset

nmem = int(os.environ["NMEM_ENKF"])

for mem in range(1, nmem + 1):

    path = Path(f"wrfinput_d01.{mem}")

    if not path.is_file() or path.stat().st_size == 0:
        raise SystemExit(f"Missing analysis: {path}")

    with Dataset(path) as ds:

        for name in ("U", "V", "T", "P", "PB", "QVAPOR"):

            if name not in ds.variables:
                raise SystemExit(
                    f"{path}: missing variable {name}"
                )

    print(f"[PASS] Readable analysis candidate: {path}")

PY

#-----------------------------------------------------------------------
# 9. Publish analyzed ensemble.
#
# Stage the complete output directory on the same filesystem
# before making it visible to downstream WRF cycling.
#-----------------------------------------------------------------------

echo "===== Publish analyzed ensemble ====="

mkdir -p "$DA_CYCLE_DIR"

exec 9>"$DA_CYCLE_DIR/.enkf_publish.lock"

flock -n 9 || \
    die "Another EnKF task is publishing this cycle"

[[ ! -e "$ENKF_COMOUT" && ! -L "$ENKF_COMOUT" ]] || \
    die "EnKF output directory already exists: $ENKF_COMOUT"

PUBLISH_TMP="$(mktemp -d \
    "$DA_CYCLE_DIR/.ENKF.XXXXXXXX")"

trap 'rm -rf -- "$PUBLISH_TMP"' EXIT

for ((mem=1; mem<=NMEM_ENKF; mem++)); do

    file="wrfinput_d01.$mem"

    cp -- "$file" "$PUBLISH_TMP/$file"

    [[ -s "$PUBLISH_TMP/$file" ]] || \
        die "Failed to stage analysis: $file"

done

cp -- enkf.nml "$PUBLISH_TMP/"
# Legacy RUN_WOFS_RLT saves allobs_enkf for scientific evaluation.
[[ -f allobs_enkf ]] || die "Missing EnKF observation output: allobs_enkf"
cp -- allobs_enkf "$PUBLISH_TMP/"
for file in diag_mean.*.output; do
    [[ ! -f "$file" ]] || cp -- "$file" "$PUBLISH_TMP/"
done

cp -- "$pgmout" "$PUBLISH_TMP/"

cp -- "$DATA/errfile" "$PUBLISH_TMP/"

# Record execution provenance.
# This is not yet a complete DA cycling receipt because
# updated inflation and bias state publication is pending.

"$WOFS_PYTHON" - "$PUBLISH_TMP" <<'PY'
import json
import os
import sys
from pathlib import Path

out = Path(sys.argv[1])

receipt = {
    "analysis_time": os.environ["ANALYSIS_TIME"],
    "region": os.environ["region"],
    "ensemble_size": int(os.environ["NMEM_ENKF"]),
    "background_dir": os.environ["BACKGROUND_DIR"],
    "gsi_comout": os.environ["GSI_COMOUT"],
    "data": os.environ["DATA"],
    "status": "ANALYSIS_CANDIDATE",
    "cycling_ready": False,
}

(out / "analysis_candidate.json").write_text(
    json.dumps(receipt, indent=2) + "\n"
)
PY

chmod 2755 "$PUBLISH_TMP"

mv -nT -- "$PUBLISH_TMP" "$ENKF_COMOUT"

[[ ! -e "$PUBLISH_TMP" ]] || \
    die "EnKF publication failed"

trap - EXIT

echo "[PASS] Published $NMEM_ENKF analysis candidates"

echo "ENKF_COMOUT = $ENKF_COMOUT"

echo "[INFO] Inflation and bias state publication pending"

#-----------------------------------------------------------------------
# Publish persistent inflation and satellite bias state.
#-----------------------------------------------------------------------

"$HOMEwofs/ush/publish_enkf_state.sh" \
    "$DATA" \
    "$DA_STATE_DIR" \
    "$ANALYSIS_TIME"

echo "[PASS] EnKF execution script completed"
