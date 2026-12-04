#!/bin/bash
#=======================================================================
# Script: build_wrf_bc.sh
#
# Purpose:
#   Build the original DART WRF lateral boundary update utility.
#
# Platform:
#   NOAA Ursa
#
# Output:
#   $HOMEwofs/exec/update_wrf_bc.exe
#=======================================================================

set -eo pipefail

if [[ -n "${SLURM_JOB_ID:-}" ]]; then
    : "${HOMEwofs:?HOMEwofs must be exported before sbatch}"
else
    HOMEwofs="${HOMEwofs:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)}"
fi
HOMEwofs="$(realpath -e "$HOMEwofs")"
export HOMEwofs
[[ -s "$HOMEwofs/ush/load_gsi_runtime_environment.sh" ]] || exit 1

# Reuse the standardized Intel and NetCDF build environment.
source "$HOMEwofs/ush/load_gsi_runtime_environment.sh"

set -euo pipefail

SRC_DIR="$HOMEwofs/sorc/wrf_bc"
EXEC_DIR="${EXECwofs:-$HOMEwofs/exec}"

mkdir -p "$HOMEwofs/staging" "$EXEC_DIR"

if [[ -n "${WOFS_WRF_BC_BUILD_DIR:-}" ]]; then
    BUILD_DIR="$WOFS_WRF_BC_BUILD_DIR"
    mkdir -- "$BUILD_DIR"
else
    BUILD_DIR=$(mktemp -d "$HOMEwofs/staging/WRF_BC_build.XXXXXXXX")
fi

BUILD_LOG="$BUILD_DIR/build.log"

echo "===== WRF boundary update build ====="
echo "HOMEwofs:  $HOMEwofs"
echo "Source:    $SRC_DIR"
echo "Build:     $BUILD_DIR"
echo "Log:       $BUILD_LOG"

# Verify required compiler and NetCDF configuration.

FC="${WRF_BC_FC:-ifort}"

command -v "$FC"
command -v nf-config

# Preserve original sources.

cp -p "$SRC_DIR/"*.f90 "$BUILD_DIR/"
cp -p "$SRC_DIR/modules/"*.f90 "$BUILD_DIR/"

cd "$BUILD_DIR"

# Obtain NetCDF compiler and linker flags.

read -r -a NC_FFLAGS <<< "$(nf-config --fflags)"
read -r -a NC_FLIBS  <<< "$(nf-config --flibs)"

FFLAGS=(
    -O2
    -free
    -convert big_endian
    -assume byterecl
    -traceback
    -I.
)

SOURCES=(
    types_mod.f90
    utilities_mod.f90
    time_manager_mod.f90
    null_mpi_utilities_mod.f90
    module_couple_uv.f90
    module_netcdf_interface.f90
    module_timediff.f90
    update_wrf_bc.f90
)

(
    echo "===== Compiler ====="
    "$FC" --version

    echo
    echo "===== NetCDF configuration ====="
    nf-config --all

    echo
    echo "===== Compile Fortran sources ====="

    for src in "${SOURCES[@]}"; do
        echo "Compiling $src"

        "$FC" \
            "${FFLAGS[@]}" \
            "${NC_FFLAGS[@]}" \
            -c "$src" || exit 1
    done

    echo
    echo "===== Link executable ====="

    "$FC" \
        -o update_wrf_bc.exe \
        "${SOURCES[@]/%.f90/.o}" \
        -L"${NETCDF_FORTRAN}/lib" \
        -L"${NETCDF_C}/lib" \
        "${NC_FLIBS[@]}" || exit 1

    echo
    echo "===== Executable information ====="

    file update_wrf_bc.exe
    ldd update_wrf_bc.exe

) > "$BUILD_LOG" 2>&1 || {
    echo "ERROR: Compilation failed"
    tail -60 "$BUILD_LOG"
    exit 1
}

# Validate executable before installation.

[[ -x update_wrf_bc.exe ]] || {
    echo "ERROR: Executable was not generated"
    exit 1
}

if ldd update_wrf_bc.exe | grep -q 'not found'; then
    echo "ERROR: Unresolved shared libraries"
    ldd update_wrf_bc.exe
    exit 1
fi

# Preserve any existing executable.

if [[ -e "$EXEC_DIR/update_wrf_bc.exe" ]]; then
    cp -p "$EXEC_DIR/update_wrf_bc.exe" \
        "$BUILD_DIR/update_wrf_bc.previous.exe"
fi

# Install a physical executable, not a symbolic link.

install -m 755 update_wrf_bc.exe \
    "$EXEC_DIR/.update_wrf_bc.exe.$$"

mv -fT "$EXEC_DIR/.update_wrf_bc.exe.$$" \
    "$EXEC_DIR/update_wrf_bc.exe"

cmp update_wrf_bc.exe \
    "$EXEC_DIR/update_wrf_bc.exe"

sha256sum "$EXEC_DIR/update_wrf_bc.exe" \
    > "$BUILD_DIR/SHA256SUMS"

echo
echo "===== Build summary ====="

ls -lh "$EXEC_DIR/update_wrf_bc.exe"

cat "$BUILD_DIR/SHA256SUMS"

echo "Shared library validation: PASS"
echo "Physical executable installation: PASS"
echo "BUILD_LOG=$BUILD_LOG"
[[ -s "$EXEC_DIR/update_wrf_bc.exe" && ! -L "$EXEC_DIR/update_wrf_bc.exe" ]]
touch "$BUILD_DIR/BUILD_SUCCESS"
echo "BUILD_SUCCESS"
