#!/usr/bin/env bash
#SBATCH --job-name=wofs_build_gsi
#SBATCH --account=wofs
#SBATCH --partition=u1-compute
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=8G
#SBATCH --time=00:30:00
#SBATCH --output=gsi_build_%j.out
#SBATCH --error=gsi_build_%j.err

#=======================================================================
# Script: build_gsi.sh
#
# Purpose:
#   Build and install WoFS GSI/EnKF executables on NOAA Ursa.
#
# Required:
#   Compiled WRF build directory.
#
# Optional:
#   HOMEwofs
#   WOFS_WRF_DIR
#   WRF_BUILD_DIR
#   WOFS_GSI_BUILD_DIR
#   EXECwofs
#
# Installation:
#   Physical copies, not symbolic links.
#=======================================================================

set -eo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

# ============================================================
# 1. Resolve workflow and build directories
# ============================================================

[[ -n "${SLURM_JOB_ID:-}" ]] ||
    die "Submit this script with sbatch."

# Slurm executes a spool copy of this script.
# Do not resolve HOMEwofs from BASH_SOURCE.

export HOMEwofs="${HOMEwofs:-${SLURM_SUBMIT_DIR}}"

HOMEwofs="$(cd "$HOMEwofs" && pwd -P)"

cd "$HOMEwofs"

GSI_SOURCE_DIR="$HOMEwofs/sorc/GSI"

export EXECwofs="${EXECwofs:-$HOMEwofs/exec}"

export WOFS_WRF_DIR="${WOFS_WRF_DIR:-${WRF_BUILD_DIR:-${WRF_BUILD:-}}}"

# Standalone build: use the latest centralized WRF build.

if [[ -z "$WOFS_WRF_DIR" ]]; then

    latest="$HOMEwofs/staging/latest_build_path.txt"

    [[ -s "$latest" ]] ||
        die "Set WOFS_WRF_DIR to a compiled WRF directory."

    export WOFS_WRF_DIR="$(cat "$latest")/WRF"

fi

[[ -d "$WOFS_WRF_DIR" ]] ||
    die "Missing WRF build directory: $WOFS_WRF_DIR"

export WOFS_WRF_DIR="$(realpath -e "$WOFS_WRF_DIR")"

mkdir -p "$HOMEwofs/staging"

export WOFS_GSI_BUILD_DIR="${WOFS_GSI_BUILD_DIR:-$HOMEwofs/staging/GSI_build_${SLURM_JOB_ID}}"

export WOFS_GSI_BUILD_DIR="$(realpath -m "$WOFS_GSI_BUILD_DIR")"

SOURCE_REAL="$(realpath -e "$GSI_SOURCE_DIR")"

case "$WOFS_GSI_BUILD_DIR/" in
    "$SOURCE_REAL/"*)
        die "GSI build directory cannot be inside the source repository."
        ;;
esac

if [[ -e "$WOFS_GSI_BUILD_DIR" ]]; then

    [[ -d "$WOFS_GSI_BUILD_DIR" ]] ||
        die "Invalid GSI build directory."

    [[ -z "$(ls -A "$WOFS_GSI_BUILD_DIR")" ]] ||
        die "GSI build directory is not empty."

else

    mkdir -p "$WOFS_GSI_BUILD_DIR"

fi

LOG_DIR="$WOFS_GSI_BUILD_DIR/build_logs"

mkdir -p "$LOG_DIR"

# ============================================================
# 2. Verify pinned GSI and WRF revisions
# ============================================================

EXPECTED_GSI_COMMIT="$(
    python3 - "$HOMEwofs/Externals.cfg" <<'PY'
import configparser
import sys

cfg = configparser.ConfigParser()
cfg.read(sys.argv[1])

print(cfg["GSI"]["hash"])
PY
)"

EXPECTED_WRF_COMMIT="$(
    python3 - "$HOMEwofs/Externals.cfg" <<'PY'
import configparser
import sys

cfg = configparser.ConfigParser()
cfg.read(sys.argv[1])

print(cfg["WRF"]["hash"])
PY
)"

GSI_COMMIT="$(git -C "$GSI_SOURCE_DIR" rev-parse HEAD)"

[[ "$GSI_COMMIT" == "$EXPECTED_GSI_COMMIT" ]] ||
    die "GSI source commit does not match Externals.cfg."

if [[ -s "$WOFS_WRF_DIR/source_commit.txt" ]]; then

    WRF_COMMIT="$(cat "$WOFS_WRF_DIR/source_commit.txt")"

    [[ "$WRF_COMMIT" == "$EXPECTED_WRF_COMMIT" ]] ||
        die "Compiled WRF commit does not match Externals.cfg."

else

    die "Missing WRF source_commit.txt in $WOFS_WRF_DIR"

fi

echo "=========================================="
echo "WoFS GSI/EnKF build on NOAA Ursa"
echo "=========================================="
echo "HOMEwofs:   $HOMEwofs"
echo "GSI source: $GSI_SOURCE_DIR"
echo "GSI commit: $GSI_COMMIT"
echo "WRF build:  $WOFS_WRF_DIR"
echo "WRF commit: $WRF_COMMIT"
echo "GSI build:  $WOFS_GSI_BUILD_DIR"
echo "EXECwofs:   $EXECwofs"
echo "Job ID:     $SLURM_JOB_ID"
echo "Start:      $(date)"
echo "=========================================="

# ============================================================
# 3. Verify compiled WRF dependencies
# ============================================================

WRF_FILES=(
    frame/module_internal_header_util.o
    frame/module_driver_constants.o
    frame/pack_utils.o
    frame/module_machine.o
    main/libwrflib.a
    external/io_int/libwrfio_int.a
    external/io_netcdf/libwrfio_nf.a
)

for file in "${WRF_FILES[@]}"; do

    [[ -s "$WOFS_WRF_DIR/$file" ]] ||
        die "Missing WRF dependency: $WOFS_WRF_DIR/$file"

    echo "[PASS] WRF dependency: $file"

done

# ============================================================
# 4. Extract a clean GSI source snapshot
# ============================================================

git -C "$GSI_SOURCE_DIR" archive "$GSI_COMMIT" |
    tar -xf - -C "$WOFS_GSI_BUILD_DIR"

printf '%s\n' "$GSI_COMMIT" \
    > "$WOFS_GSI_BUILD_DIR/source_commit.txt"

printf '%s\n' "$WRF_COMMIT" \
    > "$WOFS_GSI_BUILD_DIR/wrf_source_commit.txt"

printf '%s\n' "$WOFS_WRF_DIR" \
    > "$WOFS_GSI_BUILD_DIR/wrf_build_path.txt"

git -C "$HOMEwofs" rev-parse HEAD \
    > "$WOFS_GSI_BUILD_DIR/workflow_commit.txt"

cp -p "$HOMEwofs/Externals.cfg" "$LOG_DIR/"
cp -p "$HOMEwofs/versions/gsi.ver" "$LOG_DIR/"

echo "[PASS] Clean GSI source snapshot extracted"

# ============================================================
# 5. Load GSI compilation environment
# ============================================================

source "$HOMEwofs/ush/load_gsi_environment.sh"

module -t list 2>&1 | tee "$LOG_DIR/modules.log"

# ============================================================
# 6. Generate portable GSI configuration
# ============================================================

python3 - <<'PY'
from pathlib import Path
import os
import re

home = Path(os.environ["HOMEwofs"])
root = Path(os.environ["GSI_ROOT"])

template = (
    home / "parm/build/gsi/configure.gsi.ursa_intel.in"
)

text = template.read_text()

values = {
    "@GSI_CORE_DIR@": str(root / "dtc"),
    "@WRF_DIR@": os.environ["WRF_DIR"],
    "@NETCDF_C@": os.environ["NETCDF_C"],
    "@NETCDF_FORTRAN@": os.environ["NETCDF_FORTRAN"],
}

for token, value in values.items():

    if token not in text:
        raise SystemExit(f"Missing template token: {token}")

    text = text.replace(token, value)

if re.search(r"@[A-Z0-9_]+@", text):
    raise SystemExit("Unresolved configuration placeholders")

(root / "dtc/configure.gsi").write_text(text)

print("[PASS] Generated configure.gsi")
PY

cp "$HOMEwofs/parm/build/gsi/configure.omp.ursa_intel" \
    "$GSI_ROOT/dtc/configure.omp"

mkdir -p "$GSI_ROOT/dtc/include"
mkdir -p "$GSI_ROOT/dtc/lib"

cp -p "$GSI_ROOT/dtc/configure.gsi" "$LOG_DIR/"
cp -p "$GSI_ROOT/dtc/configure.omp" "$LOG_DIR/"

echo "[PASS] Ursa GSI configuration generated"

# ============================================================
# 7. Compilation helper
# ============================================================

run_make() {

    local label="$1"
    local directory="$2"
    shift 2

    local logfile="$LOG_DIR/${label}.log"

    echo "===== Compile $label ====="
    echo "Start: $(date)"
    echo "Log:   $logfile"

    if ! (
        cd "$directory"
        make -S "$@"
    ) > "$logfile" 2>&1; then

        tail -80 "$logfile"
        die "Compilation failed: $label"

    fi

    # Detect errors potentially ignored by legacy Makefiles.

    if grep -Ei \
        'Error [0-9]+ \(ignored\)|undefined reference|fatal error|command line error|error #[0-9]+' \
        "$logfile"; then

        die "Compiler or linker errors detected: $label"

    fi

    echo "[PASS] $label"
    echo "Finish: $(date)"

}

# ============================================================
# 8. Compile GSI libraries and GSI executable
# ============================================================

run_make \
    gsi_libraries \
    "$GSI_ROOT/lib/libsrc" \
    -f makefile_DTC

run_make \
    gsi \
    "$GSI_ROOT/src" \
    -f makefile_DTC

[[ -s "$GSI_ROOT/src/gsi.exe" ]] ||
    die "GSI executable was not produced."

[[ -s "$GSI_ROOT/src/libgsi.a" ]] ||
    die "GSI static library was not produced."

# ============================================================
# 9. Compile EnKF and inflation utilities
# ============================================================

run_make \
    enkf \
    "$GSI_ROOT/src/enkf" \
    -f Makefile_WRF

run_make \
    init_inf \
    "$GSI_ROOT/src/enkf" \
    -f Makefile4Init_WRF

run_make \
    prior_inf \
    "$GSI_ROOT/src/enkf" \
    -f Makefile4Inf_WRF

# ============================================================
# 10. Compile innovation mean utilities
# ============================================================

run_make \
    innov_mean \
    "$GSI_ROOT/util/Analysis_Utilities/read_diag" \
    -f makefile \
    innov_mean_conv.exe \
    innov_mean_radiance.exe

# ============================================================
# 11. Verify all six executables
# ============================================================

declare -A EXES=(
    [wofs_gsi]="src/gsi.exe"
    [wofs_enkf]="src/enkf/wrf_enkf"
    [init_inf]="src/enkf/init_inf"
    [prior_inf]="src/enkf/prior_inf"
    [innov_mean_conv.exe]="util/Analysis_Utilities/read_diag/innov_mean_conv.exe"
    [innov_mean_radiance.exe]="util/Analysis_Utilities/read_diag/innov_mean_radiance.exe"
)

NAMES=(
    wofs_gsi
    wofs_enkf
    init_inf
    prior_inf
    innov_mean_conv.exe
    innov_mean_radiance.exe
)

echo "===== Verify compiled executables ====="

for name in "${NAMES[@]}"; do

    src="$GSI_ROOT/${EXES[$name]}"

    [[ -s "$src" && -x "$src" ]] ||
        die "Invalid executable: $src"

    ldd "$src" > "$LOG_DIR/${name}.ldd"

    if grep -q 'not found' "$LOG_DIR/${name}.ldd"; then

        cat "$LOG_DIR/${name}.ldd"

        die "Missing shared libraries: $name"

    fi

    ls -lh "$src"

    echo "[PASS] $name"

done

# ============================================================
# 12. Stage physical executable copies
# ============================================================

STAGED_EXEC="$GSI_ROOT/install_exec"

mkdir -p "$STAGED_EXEC"

for name in "${NAMES[@]}"; do

    src="$GSI_ROOT/${EXES[$name]}"

    install -m 755 "$src" "$STAGED_EXEC/$name"

    cmp "$src" "$STAGED_EXEC/$name"

    [[ ! -L "$STAGED_EXEC/$name" ]]

done

# ============================================================
# 13. Install physical copies
# ============================================================

mkdir -p "$EXECwofs"

BACKUP="$GSI_ROOT/exec_backup"

mkdir -p "$BACKUP"

TEMP_DIR="$(mktemp -d "$EXECwofs/.gsi_install.XXXXXXXX")"

trap 'rm -rf -- "$TEMP_DIR"' EXIT

# Prepare every executable before changing the destination.

for name in "${NAMES[@]}"; do

    install -m 755 \
        "$STAGED_EXEC/$name" \
        "$TEMP_DIR/$name"

    cmp "$STAGED_EXEC/$name" "$TEMP_DIR/$name"

done

# Preserve existing files and symbolic links.

for name in "${NAMES[@]}"; do

    dst="$EXECwofs/$name"

    if [[ -e "$dst" || -L "$dst" ]]; then

        cp -a -- "$dst" "$BACKUP/$name"

    fi

done

# Replace destination files without following symbolic links.

for name in "${NAMES[@]}"; do

    mv -fT -- "$TEMP_DIR/$name" "$EXECwofs/$name"

    [[ -s "$EXECwofs/$name" ]]
    [[ -x "$EXECwofs/$name" ]]
    [[ ! -L "$EXECwofs/$name" ]]

    cmp "$STAGED_EXEC/$name" "$EXECwofs/$name"

    echo "[INSTALL] $EXECwofs/$name"

done

# ============================================================
# 14. Record build results
# ============================================================

(
    cd "$EXECwofs"

    sha256sum "${NAMES[@]}"

) > "$GSI_ROOT/executables.sha256"

touch "$GSI_ROOT/BUILD_SUCCESS"

echo "=========================================="
echo "[PASS] GSI/EnKF build completed"
echo "GSI build:   $GSI_ROOT"
echo "Executables: $EXECwofs"
echo "Backup:      $BACKUP"
echo "Logs:        $LOG_DIR"
echo "Finish:      $(date)"
echo "=========================================="
