#!/bin/bash
#=======================================================================
# Build WoFS DART radar gridding and additive noise utilities.
# Platform: NOAA Ursa
#=======================================================================

set -euo pipefail

if [[ -n "${SLURM_JOB_ID:-}" ]]; then
    : "${HOMEwofs:?HOMEwofs must be exported before sbatch}"
else
    HOMEwofs="${HOMEwofs:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)}"
fi
HOMEwofs="$(realpath -e "$HOMEwofs")"
export HOMEwofs
[[ -s "$HOMEwofs/ush/load_gsi_runtime_environment.sh" ]] || exit 1

set +u
source "$HOMEwofs/ush/load_gsi_runtime_environment.sh"
set -u

SRC="$HOMEwofs/sorc/dart_utils"

export EXECwofs="${EXECwofs:-$HOMEwofs/exec}"

FC="${DART_FC:-ifort}"

command -v "$FC"

: "${NETCDF_C:?NETCDF_C is required}"
: "${NETCDF_FORTRAN:?NETCDF_FORTRAN is required}"

mkdir -p "$HOMEwofs/staging" "$EXECwofs"

if [[ -n "${WOFS_DART_BUILD_DIR:-}" ]]; then
    BUILD_DIR="$WOFS_DART_BUILD_DIR"
    mkdir -- "$BUILD_DIR"
else
    BUILD_DIR="$(mktemp -d "$HOMEwofs/staging/DART_UTILS_build.XXXXXXXX")"
fi

echo "===== DART utilities build ====="
echo "HOMEwofs  = $HOMEwofs"
echo "SRC       = $SRC"
echo "BUILD_DIR = $BUILD_DIR"
echo "EXECwofs  = $EXECwofs"
echo "FC        = $FC"

"$FC" --version

(
    cd "$SRC"
    sha256sum -c SHA256SUMS
)

cd "$BUILD_DIR"

FFLAGS=(
    -O3
    -xHost
    -qopenmp
    -assume byterecl
    -convert big_endian
    -extend-source
    -free
    -fpp
    -I"$NETCDF_FORTRAN/include"
    -I"$NETCDF_C/include"
    -I"$BUILD_DIR"
)

LIBS=(
    -L"$NETCDF_FORTRAN/lib"
    -lnetcdff
    -L"$NETCDF_C/lib"
    -lnetcdf
    -lm
)

compile_module() {
    local name="$1"

    echo "[BUILD] $name.f90"

    "$FC" "${FFLAGS[@]}" \
        -c "$SRC/modules/$name.f90" \
        -o "$name.o"
}

echo "===== Compile shared modules ====="

compile_module types_mod
compile_module utilities_mod
compile_module random_seq_mod
compile_module module_map_utils
compile_module f2kcli
compile_module time_manager_mod
compile_module null_mpi_utilities_mod

echo "===== Build radar gridding executable ====="

"$FC" "${FFLAGS[@]}" \
    "$SRC/grid_refl_obs.f90" \
    types_mod.o \
    f2kcli.o \
    module_map_utils.o \
    "${LIBS[@]}" \
    -o grid_refl_obs_gsi.exe

echo "===== Build additive noise executable ====="

"$FC" "${FFLAGS[@]}" \
    "$SRC/add_pert_where_high_refl.f90" \
    types_mod.o \
    f2kcli.o \
    utilities_mod.o \
    random_seq_mod.o \
    time_manager_mod.o \
    null_mpi_utilities_mod.o \
    "${LIBS[@]}" \
    -o add_pert_where_high_refl.exe

echo "===== Validate executables ====="

EXES=(
    grid_refl_obs_gsi.exe
    add_pert_where_high_refl.exe
)

for exe in "${EXES[@]}"; do

    test -s "$BUILD_DIR/$exe"
    test -x "$BUILD_DIR/$exe"

    file "$BUILD_DIR/$exe"

    ldd "$BUILD_DIR/$exe" > "$BUILD_DIR/$exe.ldd"

    if grep -q 'not found' "$BUILD_DIR/$exe.ldd"; then
        cat "$BUILD_DIR/$exe.ldd"
        echo "[ERROR] Unresolved library dependencies"
        exit 1
    fi

    if [[ -e "$EXECwofs/$exe" || -L "$EXECwofs/$exe" ]]; then
        echo "[ERROR] Executable already exists: $EXECwofs/$exe"
        exit 1
    fi

    echo "[PASS] $exe"

done

echo "===== Install physical executables ====="

for exe in "${EXES[@]}"; do

    install -m 755 "$BUILD_DIR/$exe" "$EXECwofs/$exe"

    cmp "$BUILD_DIR/$exe" "$EXECwofs/$exe"

done

ls -lh \
    "$EXECwofs/grid_refl_obs_gsi.exe" \
    "$EXECwofs/add_pert_where_high_refl.exe"

sha256sum \
    "$EXECwofs/grid_refl_obs_gsi.exe" \
    "$EXECwofs/add_pert_where_high_refl.exe"

touch "$BUILD_DIR/BUILD_SUCCESS"

echo "BUILD_DIR=$BUILD_DIR"
echo "DART_UTILS_BUILD_SUCCESS"
