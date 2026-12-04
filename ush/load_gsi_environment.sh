#!/bin/bash
#
# Load the WoFS GSI/EnKF build environment on NOAA Ursa.
# This script must be sourced.
#

export HOMEwofs="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

source "$HOMEwofs/versions/gsi.ver" || return 1

export GSI_ROOT="${WOFS_GSI_BUILD_DIR:-$HOMEwofs/sorc/GSI}"

export WRF_DIR="${WOFS_WRF_DIR:-${WRF_BUILD_DIR:-${WRF_BUILD:-}}}"

if [[ -z "$WRF_DIR" ]]; then
    echo "[ERROR] Compiled WRF directory is not specified"
    echo "Set WOFS_WRF_DIR or WRF_BUILD_DIR"
    return 1
fi

export gsi_root="$GSI_ROOT"
export wrf_dir="$WRF_DIR"

module purge || return 1

module load "intel-oneapi-compilers/${compiler_version}" || return 1
module load "intel-oneapi-mpi/${mpi_version}" || return 1
module load "cmake/${cmake_version}" || return 1
module load "hdf5/${hdf5_version}" || return 1
module load "netcdf-c/${netcdf_c_version}" || return 1
module load "netcdf-fortran/${netcdf_fortran_version}" || return 1
module load "parallel-netcdf/${pnetcdf_version}" || return 1
module load "libtirpc/${libtirpc_version}" || return 1
module load "intel-oneapi-mkl/${mkl_version}" || return 1

NETCDF_C="$(nc-config --prefix)" || return 1
NETCDF_FORTRAN="$(nf-config --prefix)" || return 1

export NETCDF_C NETCDF_FORTRAN

export NETCDF="$NETCDF_C"
export MPI_ROOT="${I_MPI_ROOT:-}"
export LAPACK_PATH="${MKLROOT:-}/lib/intel64"

export MACHINE="$machine"
export COMPILER="$compiler"
export COMPONENT="$component"

export LIBRARY_PATH="${NETCDF_FORTRAN}/lib:${NETCDF_C}/lib:${LIBRARY_PATH:-}"

export LD_LIBRARY_PATH="${NETCDF_FORTRAN}/lib:${NETCDF_C}/lib:${LD_LIBRARY_PATH:-}"

if [[ -n "${LIBTIRPC_ROOT:-}" ]]; then
    export LIBTIRPC_DIR="$LIBTIRPC_ROOT"
    export LIBTIRPC_INC="$LIBTIRPC_ROOT/include"
    export LIBTIRPC_LIB="$LIBTIRPC_ROOT/lib"
fi

for directory in \
    "$GSI_ROOT" \
    "$WRF_DIR" \
    "$NETCDF_C" \
    "$NETCDF_FORTRAN" \
    "$MPI_ROOT" \
    "$LAPACK_PATH"
do
    if [[ ! -d "$directory" ]]; then
        echo "[ERROR] Invalid directory: $directory"
        return 1
    fi
done

for compiler_cmd in ifort icc mpif90 fpp; do
    command -v "$compiler_cmd" >/dev/null || return 1
done

echo "===== GSI build environment ====="

echo "HOMEwofs       = $HOMEwofs"
echo "GSI_ROOT       = $GSI_ROOT"
echo "WRF_DIR        = $WRF_DIR"
echo "NETCDF_C       = $NETCDF_C"
echo "NETCDF_FORTRAN = $NETCDF_FORTRAN"
echo "MPI_ROOT       = $MPI_ROOT"
echo "LAPACK_PATH    = $LAPACK_PATH"

module list

echo "[PASS] GSI environment loaded"
